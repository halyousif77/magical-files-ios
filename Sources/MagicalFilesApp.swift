import SwiftUI
import WebKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        NotificationManager.shared.setup()
        return true
    }
}

@main
struct MagicalFilesApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        WebView(url: URL(string: "https://magical-files.netlify.app")!)
            .ignoresSafeArea(.all)
            .statusBarHidden(false)
    }
}

struct WebView: UIViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.websiteDataStore = .default()

        // Inject layout fixes: full-screen safe areas, iPhone-fit viewport,
        // scrollable notifications dialog, and hide the web-push button
        // (native app notifications replace it).
        let css = """
        :root { --mf-safe-top: env(safe-area-inset-top); }
        html, body { width: 100%; max-width: 100%; overflow-x: hidden; }
        body { padding-top: env(safe-area-inset-top); padding-bottom: env(safe-area-inset-bottom); }
        header.top { padding-top: calc(env(safe-area-inset-top) + 8px); }
        dialog { max-height: 88dvh; overflow-y: auto; -webkit-overflow-scrolling: touch; }
        #bellDialog { max-height: 88dvh; overflow-y: auto; }
        #bellList { max-height: 50dvh; overflow-y: auto; -webkit-overflow-scrolling: touch; }
        img, table { max-width: 100%; }
        * { -webkit-text-size-adjust: 100%; }
        """
        let js = """
        (function() {
          var meta = document.querySelector('meta[name=viewport]');
          if (!meta) { meta = document.createElement('meta'); meta.name = 'viewport'; document.head.appendChild(meta); }
          meta.content = 'width=device-width, initial-scale=1, viewport-fit=cover';
          var style = document.createElement('style');
          style.textContent = `\(css)`;
          document.head.appendChild(style);
          var noteText = 'إشعارات التطبيق مفعّلة من داخل التطبيق نفسه، وتصلك عند رفع أي ملف جديد.';
          function fixPush() {
            var btn = document.getElementById('pushBtn');
            var note = document.getElementById('pushNote');
            if (btn && btn.style.display !== 'none') btn.style.display = 'none';
            if (note && note.textContent !== noteText) note.textContent = noteText;
          }
          fixPush();
          var pending = false;
          new MutationObserver(function() {
            if (pending) return;
            pending = true;
            setTimeout(function() { pending = false; fixPush(); }, 500);
          }).observe(document.body, {childList: true, subtree: true});
        })();
        """
        let script = WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        config.userContentController.addUserScript(script)

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.backgroundColor = UIColor(red: 0.12, green: 0.16, blue: 0.27, alpha: 1)
        webView.scrollView.backgroundColor = webView.backgroundColor
        // Safari-like user agent so Google sign-in does not reject the web view.
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.reload(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
        context.coordinator.webView = webView

        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        weak var webView: WKWebView?
        private var popupWebView: WKWebView?
        private var popupController: UIViewController?

        @objc func reload(_ sender: UIRefreshControl) {
            webView?.reload()
            sender.endRefreshing()
        }

        // Present popups (Google sign-in) in a real modal web view that shares
        // the same configuration/process pool, so the OAuth callback can
        // post back to the main page instead of landing on a white screen.
        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            guard let url = navigationAction.request.url,
                  url.scheme == "http" || url.scheme == "https" else {
                if let url = navigationAction.request.url { UIApplication.shared.open(url) }
                return nil
            }
            let popup = WKWebView(frame: .zero, configuration: configuration)
            popup.navigationDelegate = self
            popup.uiDelegate = self
            popup.customUserAgent = webView.customUserAgent
            popupWebView = popup

            let controller = UIViewController()
            controller.view.backgroundColor = .systemBackground
            popup.translatesAutoresizingMaskIntoConstraints = false
            controller.view.addSubview(popup)
            NSLayoutConstraint.activate([
                popup.topAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.topAnchor),
                popup.bottomAnchor.constraint(equalTo: controller.view.bottomAnchor),
                popup.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor),
                popup.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor)
            ])
            let close = UIButton(type: .system)
            close.setTitle("إغلاق", for: .normal)
            close.addTarget(self, action: #selector(closePopup), for: .touchUpInside)
            controller.navigationItem.rightBarButtonItem = UIBarButtonItem(customView: close)
            let nav = UINavigationController(rootViewController: controller)
            nav.modalPresentationStyle = .pageSheet
            popupController = nav
            webView.window?.rootViewController?.present(nav, animated: true)
            return popup
        }

        @objc func closePopup() {
            popupController?.dismiss(animated: true)
            popupController = nil
            popupWebView = nil
        }

        func webViewDidClose(_ webView: WKWebView) {
            if webView === popupWebView { closePopup() }
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let url = navigationAction.request.url,
               let scheme = url.scheme,
               scheme != "http", scheme != "https", scheme != "about", scheme != "blob", scheme != "data" {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
