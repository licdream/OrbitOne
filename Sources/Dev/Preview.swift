//
//  Preview.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  开发期工具（不参与运行期路径）：
//    --render <path> [count] [--dark]   把闭环离屏渲染成 PNG，便于检查视觉效果
//    --bench                            输出各路渲染的耗时，用来守住性能预算
//

#if DEV_TOOLS
import AppKit
import CoreImage

enum DevPreview {
    // MARK: - 离屏渲染

    static func render(path: String, count: Int, dark: Bool) {
        prepareApp()

        let items = RingComposer.items(maxItems: count)
        guard !items.isEmpty else {
            print("没有可用的运行中应用")
            return
        }

        let settings = Settings.shared
        let metrics = RingSizer.metrics(
            count: items.count,
            innerRadius: settings.innerRadius,
            outerRadius: settings.outerRadius
        )
        let layout = RingLayout(count: items.count, metrics: metrics)
        let theme: RingTheme = dark ? .dark : .light
        let scale: CGFloat = 2
        let canvas = metrics.canvasSize
        let size = CGSize(width: canvas, height: canvas)

        let wallpaper = drawWallpaper(size: size, scale: scale, dark: dark)
        let backdrop = wallpaper.flatMap { blur($0, radius: 30) } ?? wallpaper
        let selected = min(1, items.count - 1)

        let image = Bitmap.withFlippedContext(size: size, scale: scale) { ctx in
            if let backdrop {
                Bitmap.draw(backdrop, in: CGRect(origin: .zero, size: size), context: ctx)
            }
            for (index, item) in items.enumerated() {
                let icon = IconStore.shared.icon(
                    for: item,
                    pointSize: CellMetrics(cellArcWidth: layout.cellArcWidth, cellThickness: layout.metrics.thickness).iconSize,
                    scale: scale
                )
                guard let cell = CellRenderer.cell(
                    layout: layout,
                    index: index,
                    itemID: item.id,
                    name: item.name,
                    icon: icon,
                    badge: SectorBadge.text(forSlot: item.slot),
                    theme: theme,
                    scale: scale,
                    selected: index == selected
                ) else { continue }
                Bitmap.draw(cell.image, in: cell.frame, context: ctx)
            }

            // 与应用内完全一致：复用 HubTitleRenderer 的描边文字
            if let title = HubTitleRenderer.image(
                text: items[selected].name,
                fontSize: max(9, min(CellStyle.hubTitleFontSize, metrics.hubRadius * 0.15)),
                fill: theme.hubTitle,
                stroke: CGColor(gray: theme.isDark ? 0 : 1, alpha: theme.isDark ? 0.6 : 0.95),
                isDark: theme.isDark,
                scale: scale
            ) {
                let w = CGFloat(title.width) / scale
                let h = CGFloat(title.height) / scale
                Bitmap.draw(
                    title,
                    in: CGRect(x: layout.center.x - w / 2, y: layout.center.y - h / 2, width: w, height: h),
                    context: ctx
                )
            }
        }

        guard let image else {
            print("渲染失败")
            return
        }
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            print("PNG 编码失败")
            return
        }
        do {
            try data.write(to: URL(fileURLWithPath: path))
            print("已渲染 \(items.count) 格闭环 → \(path)  (\(Int(canvas))×\(Int(canvas)) pt @\(Int(scale))x)")
        } catch {
            print("写入失败: \(error.localizedDescription)")
        }
    }

    private static func prepareApp() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    // MARK: - 背景

    private static func drawWallpaper(size: CGSize, scale: CGFloat, dark: Bool) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let top = dark
            ? CGColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 1)
            : CGColor(red: 0.97, green: 0.95, blue: 0.96, alpha: 1)
        let bottom = dark
            ? CGColor(red: 0.16, green: 0.17, blue: 0.21, alpha: 1)
            : CGColor(red: 0.90, green: 0.93, blue: 0.98, alpha: 1)

        return Bitmap.withFlippedContext(size: size, scale: scale) { ctx in
            if let gradient = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1]) {
                ctx.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: size.width, y: size.height),
                    options: []
                )
            }

            let blobs: [(CGPoint, CGFloat, CGColor)] = [
                (CGPoint(x: size.width * 0.22, y: size.height * 0.72), size.width * 0.42,
                 CGColor(red: 0.98, green: 0.62, blue: 0.66, alpha: dark ? 0.30 : 0.55)),
                (CGPoint(x: size.width * 0.82, y: size.height * 0.30), size.width * 0.38,
                 CGColor(red: 0.55, green: 0.72, blue: 0.98, alpha: dark ? 0.28 : 0.45)),
                (CGPoint(x: size.width * 0.55, y: size.height * 0.06), size.width * 0.30,
                 CGColor(red: 0.98, green: 0.85, blue: 0.62, alpha: dark ? 0.18 : 0.35))
            ]

            for (center, radius, color) in blobs {
                let clear = color.copy(alpha: 0) ?? color
                if let gradient = CGGradient(colorsSpace: space, colors: [color, clear] as CFArray, locations: [0, 1]) {
                    ctx.drawRadialGradient(
                        gradient,
                        startCenter: center,
                        startRadius: 0,
                        endCenter: center,
                        endRadius: radius,
                        options: []
                    )
                }
            }
        }
    }

    private static func blur(_ image: CGImage, radius: CGFloat) -> CGImage? {
        let input = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage else { return nil }
        let context = CIContext(options: [.useSoftwareRenderer: false])
        return context.createCGImage(output, from: input.extent)
    }

    // MARK: - 性能基准

    static func bench(iterations: Int = 60) {
        prepareApp()

        print("OrbitOne 渲染基准 · 2x · 迭代 \(iterations) 次\n")

        let items = RingComposer.items(maxItems: 12)
        guard let first = items.first else {
            print("没有可用的运行中应用")
            return
        }

        print("单格合成（扇区背景 + 描边 + 图标 + 名称，无缓存）")
        for count in [8, 12, 16] {
            let metrics = RingSizer.metrics(count: count)
            let layout = RingLayout(count: count, metrics: metrics)
            let icon = IconStore.shared.icon(
                for: first,
                pointSize: CellMetrics(cellArcWidth: layout.cellArcWidth, cellThickness: layout.metrics.thickness).iconSize,
                scale: 2
            )
            _ = CellRenderer.render(
                layout: layout, index: 0, name: first.name, icon: icon,
                theme: .light, scale: 2, selected: false
            )
            let time = measure(iterations) {
                _ = CellRenderer.render(
                    layout: layout, index: 0, name: first.name, icon: icon,
                    theme: .light, scale: 2, selected: false
                )
            }
            print(String(
                format: "  %2d 格  %.2f ms/格   → 整圈约 %.1f ms",
                count, time, time * Double(count)
            ))
        }

        print("\n全局资产")
        let metrics = RingSizer.metrics(count: 12)
        let layout = RingLayout(count: 12, metrics: metrics)
        let maskTime = measure(iterations) {
            _ = RingMaskRenderer.renderMask(layout: layout, scale: 2)
        }
        print(String(format: "  毛玻璃遮罩绘制 %.2f ms（只发生一次）", maskTime))

        print("\n命中测试（纯数学，O(1)）")
        var hits = 0
        let pointCount = 200_000
        let start = CFAbsoluteTimeGetCurrent()
        for index in 0..<pointCount {
            let angle = Double(index % 360) * .pi / 180
            let point = CGPoint(
                x: layout.center.x + cos(angle) * 150,
                y: layout.center.y + sin(angle) * 150
            )
            if layout.hitIndex(point) != nil { hits += 1 }
        }
        let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1e6 / Double(pointCount)
        print(String(format: "  %.3f µs/次（%d 次命中）", elapsed, hits))

        print("\n缓存命中后（真实展开的稳态路径）")
        _ = CellRenderer.cell(
            layout: layout, index: 0, itemID: first.id, name: first.name,
            icon: nil, theme: .light, scale: 2, selected: false
        )
        let cachedTime = measure(2000) {
            _ = CellRenderer.cell(
                layout: layout, index: 0, itemID: first.id, name: first.name,
                icon: nil, theme: .light, scale: 2, selected: false
            )
        }
        print(String(format: "  单格取用 %.4f ms/次", cachedTime))
    }

    private static func measure(_ iterations: Int, _ body: () -> Void) -> Double {
        let start = CFAbsoluteTimeGetCurrent()
        for _ in 0..<iterations { body() }
        return (CFAbsoluteTimeGetCurrent() - start) * 1000 / Double(iterations)
    }
}

// MARK: - 窗口层树导出（仅 --demo 自检用）

extension DevPreview {
    /// 把窗口内容视图的图层树直接渲染成 PNG（不含窗口服务器合成的毛玻璃）。
    static func dumpWindow(_ window: NSWindow, to path: String) {
        guard let view = window.contentView, let layer = view.layer else { return }
        let scale = window.backingScaleFactor
        let size = view.bounds.size
        guard let ctx = CGContext(
            data: nil,
            width: Int(size.width * scale),
            height: Int(size.height * scale),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return }
        ctx.scaleBy(x: scale, y: scale)
        layer.render(in: ctx)
        guard let image = ctx.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }
}
#endif
