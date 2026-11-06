//
//  Theme.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  配色与内容度量。颜色在此一次性解析成 CGColor，绘制路径上不再触碰 NSColor。
//

import AppKit
import CoreGraphics

struct RingTheme {
    let isDark: Bool

    /// 环体填充（自上而下的三段渐变）
    let fillStops: [CGColor]
    let fillLocations: [CGFloat]
    /// 格与格之间的缝
    let separator: CGColor
    /// 外边缘高光
    let outerRim: CGColor
    /// 内边缘暗边
    let innerRim: CGColor
    /// 顶部高光弧
    let topSheen: CGColor

    /// 中心圆盘
    let hubStops: [CGColor]
    let hubStroke: CGColor

    /// 选中态
    let accent: CGColor
    let highlightFill: CGColor
    let highlightStroke: CGColor

    /// 文字
    let label: CGColor
    let labelDim: CGColor
    let hubTitle: CGColor

    static let light = RingTheme(
        isDark: false,
        fillStops: [
            cg(NSColor(calibratedWhite: 1.0, alpha: 0.96)),
            cg(NSColor(calibratedWhite: 1.0, alpha: 0.90)),
            cg(NSColor(calibratedWhite: 0.97, alpha: 0.82))
        ],
        fillLocations: [0, 0.52, 1],
        separator: cg(NSColor(calibratedWhite: 0.0, alpha: 0.055)),
        outerRim: cg(NSColor(calibratedWhite: 1.0, alpha: 0.75)),
        innerRim: cg(NSColor(calibratedWhite: 0.0, alpha: 0.12)),
        topSheen: cg(NSColor(calibratedWhite: 1.0, alpha: 0.55)),
        hubStops: [
            cg(NSColor(calibratedWhite: 1.0, alpha: 0.70)),
            cg(NSColor(calibratedWhite: 0.98, alpha: 0.42))
        ],
        hubStroke: cg(NSColor(calibratedWhite: 0.0, alpha: 0.08)),
        accent: cg(NSColor(srgbRed: 0.16, green: 0.47, blue: 1.0, alpha: 1.0)),
        highlightFill: cg(NSColor(srgbRed: 0.16, green: 0.47, blue: 1.0, alpha: 0.10)),
        highlightStroke: cg(NSColor(srgbRed: 0.16, green: 0.47, blue: 1.0, alpha: 0.55)),
        label: cg(NSColor(calibratedWhite: 0.22, alpha: 1)),
        labelDim: cg(NSColor(calibratedWhite: 0.38, alpha: 1)),
        hubTitle: cg(NSColor(calibratedWhite: 0.16, alpha: 1))
    )

    static let dark = RingTheme(
        isDark: true,
        fillStops: [
            cg(NSColor(calibratedWhite: 1.0, alpha: 0.26)),
            cg(NSColor(calibratedWhite: 1.0, alpha: 0.18)),
            cg(NSColor(calibratedWhite: 1.0, alpha: 0.13))
        ],
        fillLocations: [0, 0.52, 1],
        separator: cg(NSColor(calibratedWhite: 0.0, alpha: 0.34)),
        outerRim: cg(NSColor(calibratedWhite: 1.0, alpha: 0.26)),
        innerRim: cg(NSColor(calibratedWhite: 0.0, alpha: 0.30)),
        topSheen: cg(NSColor(calibratedWhite: 1.0, alpha: 0.22)),
        hubStops: [
            cg(NSColor(calibratedWhite: 1.0, alpha: 0.16)),
            cg(NSColor(calibratedWhite: 1.0, alpha: 0.07))
        ],
        hubStroke: cg(NSColor(calibratedWhite: 1.0, alpha: 0.12)),
        accent: cg(NSColor(srgbRed: 0.30, green: 0.62, blue: 1.0, alpha: 1.0)),
        highlightFill: cg(NSColor(srgbRed: 0.30, green: 0.62, blue: 1.0, alpha: 0.18)),
        highlightStroke: cg(NSColor(srgbRed: 0.45, green: 0.72, blue: 1.0, alpha: 0.75)),
        label: cg(NSColor(calibratedWhite: 0.90, alpha: 1)),
        labelDim: cg(NSColor(calibratedWhite: 0.75, alpha: 1)),
        hubTitle: cg(NSColor(calibratedWhite: 0.96, alpha: 1))
    )

    static func resolve(isDark: Bool) -> RingTheme { isDark ? .dark : .light }

    static func resolve(appearance: NSAppearance) -> RingTheme {
        let match = appearance.bestMatch(from: [.aqua, .darkAqua])
        return resolve(isDark: match == .darkAqua)
    }

    @inline(__always)
    static func cg(_ color: NSColor) -> CGColor {
        color.usingColorSpace(.sRGB)?.cgColor ?? color.cgColor
    }
}

// MARK: - 内容度量

/// 单格内容的度量。同时受两条边约束：
/// 弧宽决定图标/文字能多宽，环壁厚度决定图标+名称能不能竖向塞进格子。
/// 两条都不满足时按比例缩小，而不是溢出格边。
struct CellMetrics {
    let iconSize: CGFloat
    let nameFontSize: CGFloat
    let spacing: CGFloat
    let contentWidth: CGFloat

    var contentHeight: CGFloat { iconSize + spacing + nameFontSize + 3 }

    init(cellArcWidth: CGFloat, cellThickness: CGFloat = RingSizer.defaultOuterRadius - RingSizer.defaultInnerRadius) {
        let width = max(cellArcWidth, 24)
        var icon = min(CellStyle.maxIconSize, max(15, width * 0.50))
        var font = min(CellStyle.maxNameFontSize, max(6.5, width * 0.15))
        var gap = max(2, min(5, icon * 0.14))

        // 竖向容量：留出上下各 5pt 的呼吸空间
        let usable = max(cellThickness - 10, 18)
        let natural = icon + gap + font + 3
        if natural > usable {
            let factor = usable / natural
            icon = max(10, icon * factor)
            font = max(6, font * factor)
            gap = max(1.5, gap * factor)
        }

        iconSize = icon
        nameFontSize = font
        spacing = gap
        contentWidth = min(CellStyle.maxContentWidth, max(26, width - 12))
    }
}

enum CellStyle {
    /// 各种上限——环够大时就用这些值，变小则按比例收缩
    static let maxIconSize: CGFloat = 36
    static let maxNameFontSize: CGFloat = 10
    static let maxContentWidth: CGFloat = 86
    static let maxCornerRadius: CGFloat = 11

    /// 每格位图需要为自身投影多留的边距
    static let shadowPadding: CGFloat = 12

    /// 中心文字（无底板，仅文字）的最大字号
    static let hubTitleFontSize: CGFloat = 13
}

// MARK: - 轻量本地化

enum L10n {
    static let isChinese: Bool = {
        let lang = Locale.preferredLanguages.first ?? "en"
        return lang.hasPrefix("zh")
    }()

    @inline(__always)
    static func t(_ zh: String, _ en: String) -> String { isChinese ? zh : en }
}
