//
//  Bitmap.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  离屏位图与缓存基础设施。所有静态图像（环体、图标、文字）只栅格化一次。
//

import AppKit
import CoreGraphics

enum Bitmap {
    /// 创建一张离屏位图，并挂上一个「y 向下」的 NSGraphicsContext。
    ///
    /// 这样调用方可以使用与 `NSView.isFlipped == true` 一致的坐标写作路径，
    /// 产出的 CGImage 直接作为 `CALayer.contents` 时方向正确。
    static func withFlippedContext(
        size: CGSize,
        scale: CGFloat,
        _ body: (CGContext) -> Void
    ) -> CGImage? {
        let pixelWidth = Int((size.width * scale).rounded(.up))
        let pixelHeight = Int((size.height * scale).rounded(.up))
        guard pixelWidth > 0, pixelHeight > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: pixelWidth,
                height: pixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              )
        else { return nil }

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high
        // 显式翻转 CTM：之后所有绘制（路径、图像、文字）都按「y 向下」的直觉坐标写作。
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)

        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        body(ctx)
        NSGraphicsContext.current = previous

        return ctx.makeImage()
    }

    /// 在「y 向下」的上下文里绘制一张 CGImage，保持其原始朝向。
    /// （直接用 `CGContext.draw` 会被上下文翻转成上下颠倒。）
    static func draw(
        _ image: CGImage,
        in rect: CGRect,
        context ctx: CGContext,
        quality: CGInterpolationQuality = .high
    ) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = quality
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        ctx.restoreGState()
    }
}

/// 带容量上限的极简 LRU 图像缓存。
/// 键为字符串，值为 `CGImage`；超过容量时丢弃最久未使用的条目。
final class ImageCache {
    private var storage: [String: CGImage] = [:]
    private var order: [String] = []
    private let capacity: Int

    init(capacity: Int) {
        self.capacity = max(capacity, 1)
    }

    func image(for key: String) -> CGImage? {
        guard let image = storage[key] else { return nil }
        if let index = order.firstIndex(of: key) {
            order.remove(at: index)
        }
        order.append(key)
        return image
    }

    func store(_ image: CGImage, for key: String) {
        if storage[key] == nil {
            order.append(key)
            while order.count > capacity {
                let evicted = order.removeFirst()
                storage.removeValue(forKey: evicted)
            }
        }
        storage[key] = image
    }

    func removeAll() {
        storage.removeAll(keepingCapacity: true)
        order.removeAll(keepingCapacity: true)
    }
}
