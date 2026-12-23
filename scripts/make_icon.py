#!/usr/bin/env python3
"""Generate the 1024x1024 app icon (pure stdlib PNG writer)."""
import struct
import zlib
import os

S = 1024
pixels = bytearray(S * S * 3)


def set_px(x, y, r, g, b):
    if 0 <= x < S and 0 <= y < S:
        i = (y * S + x) * 3
        pixels[i:i + 3] = bytes((r, g, b))


def rounded_rect(x0, y0, x1, y1, rad, color):
    for y in range(y0, y1):
        for x in range(x0, x1):
            dx = max(x0 + rad - x, 0, x - (x1 - rad - 1))
            dy = max(y0 + rad - y, 0, y - (y1 - rad - 1))
            if dx * dx + dy * dy <= rad * rad:
                set_px(x, y, *color)


# Purple gradient background
for y in range(S):
    t = y / S
    r, g, b = int(88 + 60 * t), int(40 + 20 * t), int(180 - 40 * t)
    for x in range(S):
        set_px(x, y, r, g, b)

# Folder
rounded_rect(212, 300, 520, 430, 50, (255, 183, 71))
rounded_rect(212, 360, 812, 760, 60, (255, 209, 102))
rounded_rect(212, 420, 812, 760, 60, (255, 224, 138))

# Sparkles (diamonds)
for cx, cy, rad in [(760, 240, 70), (250, 220, 45), (850, 430, 40)]:
    for y in range(cy - rad, cy + rad):
        for x in range(cx - rad, cx + rad):
            if abs(x - cx) + abs(y - cy) <= rad // 2 or (
                abs(x - cx) <= rad // 6 or abs(y - cy) <= rad // 6
            ) and abs(x - cx) + abs(y - cy) <= rad:
                set_px(x, y, 255, 255, 255)


def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


raw = b"".join(b"\x00" + bytes(pixels[y * S * 3:(y + 1) * S * 3]) for y in range(S))
png = b"\x89PNG\r\n\x1a\n"
png += chunk(b"IHDR", struct.pack(">IIBBBBB", S, S, 8, 2, 0, 0, 0))
png += chunk(b"IDAT", zlib.compress(raw, 6))
png += chunk(b"IEND", b"")

out = os.path.join(os.path.dirname(__file__), "..",
                   "Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png")
with open(os.path.normpath(out), "wb") as f:
    f.write(png)
print("icon written", len(png), "bytes")
