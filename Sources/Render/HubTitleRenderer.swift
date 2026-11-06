//
//  HubTitleRenderer.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  环中心的应用名：描边文字。
//  中心没有底板，深色壁纸上纯深色字会糊掉，所以给字形加一圈反色描边
//  （亮色主题 = 深字 + 白描边；暗色主题 = 白字 + 深描边）。
//

import AppKit
import CoreGraphics

enum HubTitleRenderer {
    private static let cache = ImageCache(capacity: 32)
    private static let lock = NSLock()

    /// 可见描边宽度（字形外侧），按字号取
    private static func outlinePoints(fontSize: CGFloat) -> CGFloat {
        max(0.7, fontSize * 0.075)
    }

    static func image(
        text: String,
        fontSize: CGFloat,
        fill: CGColor,
        stroke: CGColor,
        isDark: Bool,
        scale: CGFloat
    ) -> CGImage? {
        guard !text.isEmpty else { return nil }

        let key = "\(text)|\(Int(fontSize * 10))|\(Int(scale * 100))|\(isDark ? 1 : 0)"
        lock.lock()
        let cached = cache.image(for: key)
        lock.unlock()
        if let cached { return cached }

        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let outline = outlinePoints(fontSize: fontSize)

        let fillAttributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(cgColor: fill) ?? .labelColor
        ]
        // strokeWidth 为正 = 只描边不填充；线宽是字号的百分比，描边以字形轮廓为中心，
        // 所以想在外侧得到 outline pt，需要两倍线宽。
        let strokeAttributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .strokeColor: NSColor(cgColor: stroke) ?? .white,
            .strokeWidth: (outline * 2 / fontSize) * 100
        ]

        let textSize = (text as NSString).size(withAttributes: fillAttributes)
        let padding = outline + 1
        let canvas = CGSize(
            width: ceil(textSize.width) + padding * 2,
            height: ceil(textSize.height) + padding * 2
        )
        guard canvas.width > 0, canvas.height > 0 else { return nil }

        let origin = CGPoint(x: padding, y: padding)
        let image = Bitmap.withFlippedContext(size: canvas, scale: scale) { _ in
            // 第一遍：只画描边（会比字形外扩一圈）
            (text as NSString).draw(at: origin, withAttributes: strokeAttributes)
            // 第二遍：填回字形本体，盖掉描边的内半边，字不会被描边吃瘦
            (text as NSString).draw(at: origin, withAttributes: fillAttributes)
        }

        if let image {
            lock.lock()
            cache.store(image, for: key)
            lock.unlock()
        }
        return image
    }

    static func purge() {
        lock.lock()
        cache.removeAll()
        lock.unlock()
    }
}
