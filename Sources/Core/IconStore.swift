//
//  IconStore.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//

import AppKit

/// 应用图标缓存。`NSRunningApplication.icon` 首次访问会走 XPC，
/// 因此只在展开时取一次，之后完全命中内存缓存。
final class IconStore {
    static let shared = IconStore()

    private let cache = ImageCache(capacity: 96)
    private let lock = NSLock()
    private let fallback: NSImage = NSImage(
        systemSymbolName: "app.dashed",
        accessibilityDescription: nil
    ) ?? NSImage(size: NSSize(width: 64, height: 64))

    private init() {}

    /// 运行中的应用、或固定扇区（未运行）的 App 都可以取图标
    func icon(for item: RingItem, pointSize: CGFloat, scale: CGFloat) -> CGImage? {
        let key = "\(item.id)|\(Int(pointSize * 2))"
        lock.lock()
        let cached = cache.image(for: key)
        lock.unlock()
        if let cached { return cached }

        let source: NSImage = {
            if let app = item.app, !app.isTerminated, let icon = app.icon {
                return icon
            }
            if let url = item.bundleURL {
                return NSWorkspace.shared.icon(forFile: url.path)
            }
            return fallback
        }()

        let side = pointSize
        let image = Bitmap.withFlippedContext(size: CGSize(width: side, height: side), scale: scale) { _ in
            source.draw(
                in: NSRect(x: 0, y: 0, width: side, height: side),
                from: NSRect(origin: .zero, size: source.size),
                operation: .sourceOver,
                fraction: 1,
                respectFlipped: true,
                hints: [.interpolation: NSImageInterpolation.high.rawValue]
            )
        }

        if let image {
            lock.lock()
            cache.store(image, for: key)
            lock.unlock()
        }
        return image
    }

    func purge() {
        lock.lock()
        cache.removeAll()
        lock.unlock()
    }
}
