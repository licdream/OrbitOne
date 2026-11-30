//
//  make-icon.swift
//  OrbitOne
//
//  用 Core Graphics 离线渲染应用图标，不依赖设计软件。
//
//  用法：
//    swift scripts/make-icon.swift            → 生成 Resources/AppIcon.icns + build/icon/*.png
//    swift scripts/make-icon.swift out        → 只导 PNG 到 out/
//
//  设计：macOS 圆角矩形底 + 闭环扇区环，与 App 内的视觉语言一致；
//  顶部一格用主色高亮，代表「当前选中」。
//

import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - 参数

/// Apple 的 macOS 图标网格：824 内容区 + 圆角 185，居中放在 1024 画布上
let canvas: CGFloat = 1024
let contentInset: CGFloat = 100
let contentSize: CGFloat = canvas - contentInset * 2
let squircleRadius: CGFloat = 185

let sectorCount = 10
let gapDegrees: CGFloat = 4.2
let outerRadius: CGFloat = 300
let innerRadius: CGFloat = 172
let cornerRadius: CGFloat = 13
let accentIndex = 0

// MARK: - 颜色

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

let bgTop = color(0x333A4C)
let bgBottom = color(0x101320)
let accent = color(0x3D7BFF)
let accentLight = color(0x82B4FF)
let accentDeep = color(0x1E4FE0)

// MARK: - 路径

/// 环形扇区（带圆角）：外弧 → 径向边 → 内弧 → 径向边
func sectorPath(
    center: CGPoint,
    outer: CGFloat,
    inner: CGFloat,
    start: CGFloat,
    end: CGFloat,
    corner: CGFloat
) -> CGPath {
    let path = CGMutablePath()
    // 圆角在弧上的角位移
    let outerTrim = corner / outer
    let innerTrim = corner / inner

    func point(_ radius: CGFloat, _ angle: CGFloat) -> CGPoint {
        CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
    }

    let a1 = start + outerTrim
    let a2 = end - outerTrim
    let i1 = start + innerTrim
    let i2 = end - innerTrim

    path.move(to: point(outer, a1))
    path.addArc(
        center: center,
        radius: outer,
        startAngle: a1,
        endAngle: a2,
        clockwise: false
    )
    // 外弧结束后的角
    path.addQuadCurve(to: point(outer - corner, end), control: point(outer, end))
    path.addLine(to: point(inner + corner, end))
    path.addQuadCurve(to: point(inner, i2), control: point(inner, end))
    path.addArc(
        center: center,
        radius: inner,
        startAngle: i2,
        endAngle: i1,
        clockwise: true
    )
    path.addQuadCurve(to: point(inner + corner, start), control: point(inner, start))
    path.addLine(to: point(outer - corner, start))
    path.addQuadCurve(to: point(outer, a1), control: point(outer, start))
    path.closeSubpath()
    return path
}

/// 逻辑角度：0° = 12 点，顺时针为正 → Core Graphics 角度（y 向上）
func cgAngle(_ logicalDegrees: CGFloat) -> CGFloat {
    (90 - logicalDegrees) * .pi / 180
}

// MARK: - 渲染

func renderIcon(pixels: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setAllowsAntialiasing(true)
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(pixels) / canvas, y: CGFloat(pixels) / canvas)

    let rect = CGRect(
        x: contentInset,
        y: contentInset,
        width: contentSize,
        height: contentSize
    )
    let squircle = CGPath(
        roundedRect: rect,
        cornerWidth: squircleRadius,
        cornerHeight: squircleRadius,
        transform: nil
    )

    // 底：上浅下深
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    let bg = CGGradient(
        colorsSpace: space,
        colors: [bgTop, bgBottom] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(
        bg,
        start: CGPoint(x: 0, y: rect.maxY),
        end: CGPoint(x: 0, y: rect.minY),
        options: []
    )

    // 环后方的冷色光晕
    let glow = CGGradient(
        colorsSpace: space,
        colors: [color(0x3D7BFF, 0.30), color(0x3D7BFF, 0.0)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: 512, y: 528),
        startRadius: 0,
        endCenter: CGPoint(x: 512, y: 528),
        endRadius: 430,
        options: []
    )

    // 顶部一道柔光，避免纯平
    let sheen = CGGradient(
        colorsSpace: space,
        colors: [color(0xFFFFFF, 0.10), color(0xFFFFFF, 0.0)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(
        sheen,
        start: CGPoint(x: 200, y: canvas),
        end: CGPoint(x: 640, y: 340),
        options: []
    )
    ctx.restoreGState()

    // 环
    let center = CGPoint(x: 512, y: 512)
    let step = 360 / CGFloat(sectorCount)
    let cellFill = CGGradient(
        colorsSpace: space,
        colors: [color(0xFFFFFF, 0.97), color(0xDCE4F2, 0.86)] as CFArray,
        locations: [0, 1]
    )!
    let accentFill = CGGradient(
        colorsSpace: space,
        colors: [accentLight, accentDeep] as CFArray,
        locations: [0, 1]
    )!
    let ringBounds = CGRect(x: 512 - outerRadius, y: 512 - outerRadius, width: outerRadius * 2, height: outerRadius * 2)

    // 环的所有笔触（含高亮格的外发光）都裁在圆角矩形内，图标外侧必须完全透明
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    for index in 0..<sectorCount {
        // 逻辑角度顺时针增长，转成 CG 角度后是递减的：
        // 起止对调，保证弧总是走最短的那一段
        let startLogical = CGFloat(index) * step + gapDegrees / 2
        let endLogical = CGFloat(index + 1) * step - gapDegrees / 2
        let path = sectorPath(
            center: center,
            outer: outerRadius,
            inner: innerRadius,
            start: cgAngle(endLogical),
            end: cgAngle(startLogical),
            corner: cornerRadius
        )

        let isAccent = index == accentIndex

        // 第一步：不打剪裁地铺一层底色，顺带把阴影投出去
        ctx.saveGState()
        ctx.addPath(path)
        if isAccent {
            ctx.setShadow(
                offset: CGSize(width: 0, height: -4),
                blur: 26,
                color: color(0x0A0D16, 0.5)
            )
            ctx.setFillColor(accent)
            ctx.fillPath()

            ctx.addPath(path)
            ctx.setShadow(offset: .zero, blur: 40, color: color(0x4D8BFF, 0.75))
            ctx.setFillColor(accent)
            ctx.fillPath()
        } else {
            ctx.setShadow(
                offset: CGSize(width: 0, height: -7),
                blur: 28,
                color: color(0x05070D, 0.6)
            )
            ctx.setFillColor(color(0xD8DEEA, 1))
            ctx.fillPath()
        }
        ctx.restoreGState()

        // 第二步：剪裁到格子内，填渐变（以及浅色格的内描边）
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.drawLinearGradient(
            isAccent ? accentFill : cellFill,
            start: CGPoint(x: 0, y: ringBounds.maxY),
            end: CGPoint(x: 0, y: ringBounds.minY),
            options: []
        )
        if !isAccent {
            // 内描边：让浅色格在深底上有厚度
            ctx.addPath(path)
            ctx.setStrokeColor(color(0xFFFFFF, 0.4))
            ctx.setLineWidth(3)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }
    ctx.restoreGState()

    // 圆角矩形内描边
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(color(0xFFFFFF, 0.12))
    ctx.setLineWidth(2.5)
    ctx.strokePath()
    ctx.restoreGState()

    return ctx.makeImage()!
}

// MARK: - 输出

func writePNG(_ image: CGImage, to url: URL) {
    let dest = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    )!
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

/// 尺寸阶梯：放到一张透明画布上，方便一眼看小尺寸效果
func renderLadder(_ sizes: [Int]) -> CGImage {
    let gap: CGFloat = 24
    let width = sizes.reduce(CGFloat(0)) { $0 + CGFloat($1) + gap } + gap
    let height = CGFloat(sizes.max() ?? 0) + gap * 2
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: Int(width),
        height: Int(height),
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setFillColor(color(0x8A8F98, 0.18))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    var x = gap
    for size in sizes {
        let image = renderIcon(pixels: size)
        ctx.draw(image, in: CGRect(x: x, y: (height - CGFloat(size)) / 2, width: CGFloat(size), height: CGFloat(size)))
        x += CGFloat(size) + gap
    }
    return ctx.makeImage()!
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let args = Array(CommandLine.arguments.dropFirst())
let resourcesDir = args.first.map { URL(fileURLWithPath: $0) } ?? root.appendingPathComponent("Resources")
let buildDir = root.appendingPathComponent("build/icon")

try? FileManager.default.createDirectory(at: resourcesDir, withIntermediateDirectories: true)
try? FileManager.default.createDirectory(at: buildDir, withIntermediateDirectories: true)

// 1024 母版
let master = renderIcon(pixels: 1024)
writePNG(master, to: buildDir.appendingPathComponent("icon-1024.png"))
writePNG(master, to: root.appendingPathComponent("docs/icon-1024.png"))

// .iconset → .icns
let iconset = buildDir.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let variants: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024)
]
for (name, size) in variants {
    writePNG(renderIcon(pixels: size), to: iconset.appendingPathComponent("\(name).png"))
}

let icns = resourcesDir.appendingPathComponent("AppIcon.icns")
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", icns.path]
try iconutil.run()
iconutil.waitUntilExit()

writePNG(renderLadder([256, 128, 64, 32, 16]), to: buildDir.appendingPathComponent("sizes.png"))

print("icon → \(icns.path)")
print("preview → \(buildDir.appendingPathComponent("sizes.png").path)")
