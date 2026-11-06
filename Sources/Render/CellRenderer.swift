//
//  CellRenderer.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  **每一格都是自包含的**：扇区背景 + 描边 + 图标 + 应用名，一次性画进一张位图。
//
//  这样不再需要「整圈背景」和「中心圆盘」两张额外图层——
//  环 = N 个独立的格子，格子之间只靠缝隙分隔。展开时把位图直接贴上去即可，
//  没有「背景先出现、图标后飞入」的分层观感。
//

import AppKit
import CoreGraphics

/// 一格的渲染结果：位图 + 它在画布中的位置
struct RenderedCell {
    let image: CGImage
    let frame: CGRect
}

enum CellRenderer {
    private static let cache = ImageCache(capacity: 48)
    private static let lock = NSLock()


    /// 带缓存：同一应用、同一槽位、同一尺寸与配色只合成一次。
    static func cell(
        layout: RingLayout,
        index: Int,
        itemID: String,
        name: String,
        icon: CGImage?,
        badge: String? = nil,
        theme: RingTheme,
        scale: CGFloat,
        selected: Bool
    ) -> RenderedCell? {
        let key = cacheKey(
            layout: layout,
            index: index,
            itemID: itemID,
            badge: badge,
            scale: scale,
            theme: theme,
            selected: selected
        )

        lock.lock()
        let cached = cache.image(for: key)
        lock.unlock()
        if let cached, let frame = cachedFrame(layout: layout, index: index) {
            return RenderedCell(image: cached, frame: frame)
        }

        let rendered = render(
            layout: layout,
            index: index,
            name: name,
            icon: icon,
            badge: badge,
            theme: theme,
            scale: scale,
            selected: selected
        )
        if let rendered {
            lock.lock()
            cache.store(rendered.image, for: key)
            lock.unlock()
        }
        return rendered
    }

    // MARK: - 绘制

    /// 跳过缓存的合成路径（供性能基准使用）
    static func render(
        layout: RingLayout,
        index: Int,
        name: String,
        icon: CGImage?,
        badge: String? = nil,
        theme: RingTheme,
        scale: CGFloat,
        selected: Bool
    ) -> RenderedCell? {
        let sector = layout.cellPath(index, corner: layout.cornerRadius)
        // 位图要比扇区大一圈，装下自己的投影
        let box = sector.boundingBoxOfPath
            .insetBy(dx: -(1.5 + CellStyle.shadowPadding), dy: -(1.5 + CellStyle.shadowPadding))
            .integral
        guard box.width > 1, box.height > 1 else { return nil }

        guard let image = Bitmap.withFlippedContext(size: box.size, scale: scale, { ctx in
            // 把画布坐标平移到位图坐标
            ctx.translateBy(x: -box.minX, y: -box.minY)

            // 0) 这一格自己的投影：只保留扇区之外的部分，不会压在自己身上。
            //    每格独立投影，所以整个环不再需要一张「阴影圆环」。
            ctx.saveGState()
            let outside = CGMutablePath()
            outside.addRect(box)
            outside.addPath(sector)
            ctx.addPath(outside)
            ctx.clip(using: .evenOdd)
            ctx.setShadow(
                offset: CGSize(width: 0, height: theme.isDark ? 3 : 2),
                blur: theme.isDark ? 9 : 7,
                color: CGColor(gray: 0, alpha: theme.isDark ? 0.55 : 0.20)
            )
            ctx.setFillColor(CGColor(gray: 0.5, alpha: 1))
            ctx.addPath(sector)
            ctx.fillPath()
            ctx.restoreGState()

            // 1) 扇区填充：沿用同一条竖向渐变，
            //    相邻格取到的是渐变的相邻区段，因此整圈看起来仍是连续的。
            ctx.saveGState()
            ctx.addPath(sector)
            ctx.clip()
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: theme.fillStops as CFArray,
                locations: theme.fillLocations
            ) {
                let center = layout.center
                ctx.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: center.y - layout.metrics.outerRadius),
                    end: CGPoint(x: 0, y: center.y + layout.metrics.outerRadius),
                    options: []
                )
            }
            if selected {
                ctx.setFillColor(theme.highlightFill)
                ctx.addRect(box)
                ctx.fillPath()
            }
            ctx.restoreGState()

            // 2) 边缘：选中态换成强调色描边
            ctx.addPath(sector)
            ctx.setLineWidth(selected ? 1.6 : 0.8)
            ctx.setStrokeColor(selected ? theme.highlightStroke : theme.separator)
            ctx.strokePath()

            // 3) 图标与应用名（始终正向）
            drawContent(
                ctx: ctx,
                layout: layout,
                index: index,
                name: name,
                icon: icon,
                badge: badge,
                theme: theme
            )
        }) else { return nil }

        return RenderedCell(image: image, frame: box)
    }

    private static func drawContent(
        ctx: CGContext,
        layout: RingLayout,
        index: Int,
        name: String,
        icon: CGImage?,
        badge: String?,
        theme: RingTheme
    ) {
        let anchor = layout.cellCenter(index)
        let metrics = CellMetrics(cellArcWidth: layout.cellArcWidth, cellThickness: layout.metrics.thickness)
        let width = metrics.contentWidth
        let top = anchor.y - metrics.contentHeight / 2

        // 配了快捷键的扇区：整格只显示快捷键，图标与应用名都不画
        if let badge, !badge.isEmpty {
            drawBadge(
                badge,
                in: CGRect(
                    x: anchor.x - width / 2,
                    y: anchor.y - metrics.contentHeight / 2,
                    width: width,
                    height: metrics.contentHeight
                ),
                color: theme.label,
                ctx: ctx
            )
            return
        }

        if let icon {
            Bitmap.draw(
                icon,
                in: CGRect(
                    x: anchor.x - metrics.iconSize / 2,
                    y: top,
                    width: metrics.iconSize,
                    height: metrics.iconSize
                ),
                context: ctx
            )
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: metrics.nameFontSize, weight: .medium),
            .foregroundColor: NSColor(cgColor: theme.label) ?? .labelColor,
            .paragraphStyle: paragraph
        ]
        let labelRect = CGRect(
            x: anchor.x - width / 2,
            y: top + metrics.iconSize + metrics.spacing,
            width: width,
            height: metrics.nameFontSize + 3
        )
        (name as NSString).draw(
            with: labelRect,
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: attributes,
            context: nil
        )
    }

    /// 图标位里的快捷键文字：按宽度收缩字号，再不行就截断
    private static func drawBadge(_ text: String, in rect: CGRect, color: CGColor, ctx: CGContext) {
        var fontSize = min(rect.height * 0.62, 19)
        var font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        var size = (text as NSString).size(withAttributes: [.font: font])
        while size.width > rect.width && fontSize > 7 {
            fontSize -= 0.5
            font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
            size = (text as NSString).size(withAttributes: [.font: font])
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(cgColor: color) ?? .labelColor,
            .paragraphStyle: paragraph
        ]
        let drawRect = CGRect(
            x: rect.minX,
            y: rect.midY - size.height / 2,
            width: rect.width,
            height: size.height + 2
        )
        (text as NSString).draw(
            with: drawRect,
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: attributes,
            context: nil
        )
    }

    // MARK: - 辅助

    /// 位图在画布中的位置（含投影留白），render 与命中缓存两条路径必须一致
    private static func cachedFrame(layout: RingLayout, index: Int) -> CGRect? {
        layout.cellPath(index, corner: layout.cornerRadius)
            .boundingBoxOfPath
            .insetBy(dx: -(1.5 + CellStyle.shadowPadding), dy: -(1.5 + CellStyle.shadowPadding))
            .integral
    }

    private static func cacheKey(
        layout: RingLayout,
        index: Int,
        itemID: String,
        badge: String?,
        scale: CGFloat,
        theme: RingTheme,
        selected: Bool
    ) -> String {
        let m = layout.metrics
        let content = CellMetrics(cellArcWidth: layout.cellArcWidth, cellThickness: layout.metrics.thickness)
        return "\(index)|\(layout.count)|\(Int(m.innerRadius * 10))|\(Int(m.outerRadius * 10))|\(m.gapDegrees)|\(Int(scale * 100))|\(theme.isDark ? 1 : 0)|\(selected ? 1 : 0)|\(Int(content.iconSize * 10))|\(Int(content.nameFontSize * 10))|\(badge ?? "-")|\(itemID)"
    }

    static func purge() {
        lock.lock()
        cache.removeAll()
        lock.unlock()
    }
}
