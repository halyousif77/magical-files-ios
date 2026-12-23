import Foundation
import UserNotifications
import BackgroundTasks
import UIKit

/// Native in-app notification system for Magical Files.
/// Polls the site's public /api/files endpoint and posts a local
/// notification for every newly uploaded file. Does not depend on
/// web push / the browser.
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()
    static let bgTaskId = "com.halyousif77.magicalfiles.refresh"

    private let filesURL = URL(string: "https://magical-files.netlify.app/api/files")!
    private let seenKey = "mf_seen_file_ids"
    private var foregroundTimer: Timer?

    // MARK: Setup

    func setup() {
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.bgTaskId, using: nil) { task in
            self.handleBackgroundRefresh(task as! BGAppRefreshTask)
        }
        scheduleBackgroundRefresh()
        checkForNewFiles()
        startForegroundPolling()
    }

    // MARK: Background refresh

    func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.bgTaskId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func handleBackgroundRefresh(_ task: BGAppRefreshTask) {
        scheduleBackgroundRefresh()
        let work = Task {
            await checkForNewFilesAsync()
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = { work.cancel() }
    }

    // MARK: Foreground polling (while the app is open)

    private func startForegroundPolling() {
        foregroundTimer?.invalidate()
        foregroundTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.checkForNewFiles()
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.checkForNewFiles()
            self?.scheduleBackgroundRefresh()
        }
    }

    // MARK: Checking

    func checkForNewFiles() {
        Task { await checkForNewFilesAsync() }
    }

    private struct FileItem: Decodable {
        let id: String?
        let drive_file_id: String?
        let original_name: String?
        let version_number: String?
        let remark: String?
        var key: String { id ?? drive_file_id ?? original_name ?? UUID().uuidString }
    }
    private struct FilesResponse: Decodable { let files: [FileItem] }

    private func checkForNewFilesAsync() async {
        do {
            var request = URLRequest(url: filesURL)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, _) = try await URLSession.shared.data(for: request)
            let files = try JSONDecoder().decode(FilesResponse.self, from: data).files

            let defaults = UserDefaults.standard
            guard let seenArray = defaults.array(forKey: seenKey) as? [String] else {
                // First run: remember current files without notifying.
                defaults.set(files.map(\.key), forKey: seenKey)
                return
            }
            let seen = Set(seenArray)
            let newFiles = files.filter { !seen.contains($0.key) }
            if !newFiles.isEmpty {
                defaults.set(files.map(\.key), forKey: seenKey)
                for file in newFiles.prefix(5) {
                    postNotification(for: file)
                }
                if newFiles.count > 5 {
                    postSummaryNotification(count: newFiles.count)
                }
            }
        } catch {
            // Silent: will retry on next poll / background refresh.
        }
    }

    // MARK: Posting

    private func postNotification(for file: FileItem) {
        let content = UNMutableNotificationContent()
        content.title = "Magical Files"
        var body = "انرفع ملف جديد: \(file.original_name ?? "ملف")"
        if let v = file.version_number, !v.isEmpty { body += " (الإصدار \(v))" }
        if let r = file.remark, !r.isEmpty { body += "\n\(r)" }
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: "mf-\(file.key)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    private func postSummaryNotification(count: Int) {
        let content = UNMutableNotificationContent()
        content.title = "Magical Files"
        content.body = "انرفع \(count) ملفات جديدة في الموقع"
        content.sound = .default
        let req = UNNotificationRequest(identifier: "mf-summary-\(Date().timeIntervalSince1970)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    // Show notifications even while the app is in the foreground.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .badge])
    }
}
