//
//  RingMaskRenderer.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  环体本身没有全局资产：背景与投影都在每一格自己的位图里（见 CellRenderer）。
//  这里只剩一件事——给 NSVisualEffectView 用的毛玻璃遮罩：
//  所有扇区路径取并集，填成纯白，作为 maskImage。
//

import AppKit
import CoreGraphics

enum RingMaskRenderer {
    private static let cache = ImageCache(capacity: 2)
    private static let lock = NSLock()

    static func mask(layout: RingLayout, scale: CGFloat) -> CGImage? {
        let key = "mask|\(layout.count)|\(Int(layout.metrics.innerRadius * 10))|\(Int(layout.metrics.outerRadius * 10))|\(layout.metrics.gapDegrees)|\(Int(scale * 100))"

        lock.lock()
        let cached = cache.image(for: key)
        lock.unlock()
        if let cached { return cached }

        let image = renderMask(layout: layout, scale: scale)
        if let image {
            lock.lock()
            cache.store(image, for: key)
            lock.unlock()
        }
        return image
    }

    /// 无缓存路径（基准用）
    static func renderMask(layout: RingLayout, scale: CGFloat) -> CGImage? {
        let size = layout.metrics.canvasSize
        return Bitmap.withFlippedContext(size: CGSize(width: size, height: size), scale: scale) { ctx in
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            for index in 0..<layout.count {
                ctx.addPath(layout.cellPath(index, corner: layout.cornerRadius))
                ctx.fillPath()
            }
        }
    }

    /// 后台预热
    static func prewarm(count: Int, innerRadius: CGFloat, outerRadius: CGFloat, scale: CGFloat) {
        let layout = RingLayout(
            count: count,
            metrics: RingSizer.metrics(
                count: count,
                innerRadius: innerRadius,
                outerRadius: outerRadius
            )
        )
        _ = mask(layout: layout, scale: scale)
    }
}
