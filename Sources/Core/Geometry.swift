//
//  Geometry.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  闭环圆环的几何与命中测试。全部为纯值类型 / 内联数学，不产生堆分配。
//

import CoreGraphics
import Foundation

// MARK: - 圆环度量

/// 闭环圆环的静态度量。
///
/// 约定：角度以「12 点方向为 0°、顺时针为正」表示（`logical` 角度）。
/// 画布坐标系为 y 向下，因此 `polar` 中 y 取负。
struct RingMetrics {
    /// 内半径
    var innerRadius: CGFloat
    /// 外半径
    var outerRadius: CGFloat
    /// 中心圆盘半径（用于放置当前应用名）
    var hubRadius: CGFloat
    /// 相邻单元之间的角度缝隙
    var gapDegrees: Double

    /// 圆环中径 —— 卡片内容（图标 / 文字）的锚定半径
    var midRadius: CGFloat { (innerRadius + outerRadius) / 2 }
    /// 环壁厚度
    var thickness: CGFloat { outerRadius - innerRadius }
    /// 需要绘制的正方形画布边长（含阴影留白）
    var canvasSize: CGFloat { (outerRadius + RingMetrics.shadowPadding) * 2 }

    /// 绘制阴影 / 光晕所需的外扩留白
    static let shadowPadding: CGFloat = 58
}

// MARK: - 布局

/// 一次展开所使用的完整几何布局。纯计算，可跨线程传递。
struct RingLayout {
    let count: Int
    let metrics: RingMetrics

    init(count: Int, metrics: RingMetrics) {
        self.count = max(count, 1)
        self.metrics = metrics
    }

    /// 每个单元占用的角度
    var step: Double { 360.0 / Double(count) }

    var center: CGPoint {
        CGPoint(x: metrics.canvasSize / 2, y: metrics.canvasSize / 2)
    }

    /// 第 i 个单元的中心角（0° = 12 点，顺时针）
    @inline(__always)
    func centerAngle(_ index: Int) -> Double { Double(index) * step }

    /// 逻辑角度 → 画布坐标
    @inline(__always)
    func polar(_ angleDegrees: Double, _ radius: CGFloat) -> CGPoint {
        let radians = angleDegrees * .pi / 180
        return CGPoint(
            x: center.x + radius * CGFloat(sin(radians)),
            y: center.y - radius * CGFloat(cos(radians))
        )
    }

    /// 第 i 个单元内容的锚点（中径处）
    @inline(__always)
    func cellCenter(_ index: Int) -> CGPoint {
        polar(centerAngle(index), metrics.midRadius)
    }

    /// 单格在中径处的弧长（用于判断内容是否放得下）
    var cellArcWidth: CGFloat {
        CGFloat(step * .pi / 180) * metrics.midRadius
    }

    /// 圆角半径随弧宽缩放，小环不会显得「过圆」
    var cornerRadius: CGFloat {
        min(CellStyle.maxCornerRadius, max(4, cellArcWidth * 0.16))
    }

    /// 闭环环体路径（环形外轮廓，用于阴影 / 遮罩）
    func annulusPath() -> CGPath {
        let path = CGMutablePath()
        path.addEllipse(in: circleRect(radius: metrics.outerRadius))
        path.addEllipse(in: circleRect(radius: metrics.innerRadius))
        return path
    }

    func hubPath() -> CGPath {
        CGPath(ellipseIn: circleRect(radius: metrics.hubRadius), transform: nil)
    }

    func circleRect(radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }

    // MARK: 单元路径

    /// 生成一个带圆角的环形扇区（闭环圆环中的一个「格」）。
    ///
    /// 结构：外弧 → 圆角 → 径向内边 → 圆角 → 内弧（反向） → 圆角 → 径向外边 → 圆角。
    /// 四个角使用二次贝塞尔近似 90° 圆角（在 10pt 量级下与真圆弧不可分辨，但更快）。
    func cellPath(_ index: Int, corner: CGFloat, inset: CGFloat = 0) -> CGPath {
        let path = CGMutablePath()

        let halfStep = step / 2
        let halfGap = min(metrics.gapDegrees, step * 0.45) / 2
        let a0 = centerAngle(index) - halfStep + halfGap
        let a1 = centerAngle(index) + halfStep - halfGap

        let outer = metrics.outerRadius - inset
        let inner = metrics.innerRadius + inset
        guard outer > inner else { return path }

        let thickness = outer - inner
        let c = min(corner, thickness / 2 - 0.5, arcCornerLimit(a0: a0, a1: a1, radius: inner))
        guard c > 0.5 else {
            // 退化情形：直接给一个环形扇区，不做圆角
            addPlainSector(to: path, a0: a0, a1: a1, inner: inner, outer: outer)
            return path
        }

        // 圆角换算成角度：弧长 = c
        let dOuter = c / outer * 180 / .pi
        let dInner = c / inner * 180 / .pi

        // 弧段端点（已按圆角缩短）
        let vOuterStart = polar(a0 + dOuter, outer)
        let vInnerEnd = polar(a1 - dInner, inner)

        // 径向内边上的圆角切点
        let pOuterStart = polar(a0, outer - c)
        let pOuterEnd = polar(a1, outer - c)
        let pInnerStart = polar(a0, inner + c)
        let pInnerEnd = polar(a1, inner + c)

        // 尖角位置，作为二次贝塞尔的控制点
        let tipOuterStart = polar(a0, outer)
        let tipOuterEnd = polar(a1, outer)
        let tipInnerStart = polar(a0, inner)
        let tipInnerEnd = polar(a1, inner)

        path.move(to: vOuterStart)
        path.addArc(
            center: center,
            radius: outer,
            startAngle: rad(a0 + dOuter - 90),
            endAngle: rad(a1 - dOuter - 90),
            clockwise: false
        )
        path.addQuadCurve(to: pOuterEnd, control: tipOuterEnd)
        path.addLine(to: pInnerEnd)
        path.addQuadCurve(to: vInnerEnd, control: tipInnerEnd)
        path.addArc(
            center: center,
            radius: inner,
            startAngle: rad(a1 - dInner - 90),
            endAngle: rad(a0 + dInner - 90),
            clockwise: true
        )
        path.addQuadCurve(to: pInnerStart, control: tipInnerStart)
        path.addLine(to: pOuterStart)
        path.addQuadCurve(to: vOuterStart, control: tipOuterStart)
        path.closeSubpath()
        return path
    }

    @inline(__always)
    private func rad(_ degrees: Double) -> CGFloat { CGFloat(degrees * .pi / 180) }

    private func arcCornerLimit(a0: Double, a1: Double, radius: CGFloat) -> CGFloat {
        // 圆角不能吃掉超过 40% 的可用弧长
        CGFloat((a1 - a0) * .pi / 180) * radius * 0.4
    }

    private func addPlainSector(to path: CGMutablePath, a0: Double, a1: Double, inner: CGFloat, outer: CGFloat) {
        path.move(to: polar(a0, outer))
        path.addArc(
            center: center,
            radius: outer,
            startAngle: rad(a0 - 90),
            endAngle: rad(a1 - 90),
            clockwise: false
        )
        path.addLine(to: polar(a1, inner))
        path.addArc(
            center: center,
            radius: inner,
            startAngle: rad(a1 - 90),
            endAngle: rad(a0 - 90),
            clockwise: true
        )
        path.closeSubpath()
    }

    // MARK: 命中测试

    /// 命中测试：O(1) 的极坐标反解，不做任何视图层级遍历。
    func hitIndex(_ point: CGPoint) -> Int? {
        let dx = point.x - center.x
        let dy = point.y - center.y
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance >= metrics.innerRadius - 10, distance <= metrics.outerRadius + 10 else {
            return nil
        }
        var angle = atan2(dx, -dy) * 180 / .pi
        if angle < 0 { angle += 360 }
        let raw = (angle / step).rounded()
        let index = Int(raw) % count
        return index < 0 ? index + count : index
    }

}

// MARK: - 尺寸策略

/// 根据应用数量推导圆环尺寸：保证每一格的弧长足够放下图标与文字，
/// 使闭环在任何数量下都不会显得拥挤。
/// 尺寸策略：内半径与外半径是两个独立的旋钮（设置界面里以直径呈现）。
///
/// 需要守住三条约束：
/// 1. 环壁不能薄过 `minThickness`，否则图标与文字放不下；
/// 2. 每格弧长要放得下内容，格数多时按比例整体放大（保持用户设定的内/外比例）；
/// 3. 画布不能超出屏幕，由 `maxFittingCount` 反向削格数兜底。
enum RingSizer {
    /// 默认值：中径 152、壁厚 94（与旧版本视觉一致）
    static let defaultOuterRadius: CGFloat = 199
    static let defaultInnerRadius: CGFloat = 105

    static let minOuterRadius: CGFloat = 120
    static let maxOuterRadius: CGFloat = 216
    static let minInnerRadius: CGFloat = 46
    static let maxInnerRadius: CGFloat = 170

    /// 环壁最薄厚度：再薄就放不下「图标 + 名称」了
    static let minThickness: CGFloat = 44

    /// 一格至少需要多宽（低于这个值就没法放内容了）。
    /// 有了自适应内容度量，这个下限可以放得比之前低很多。
    static let minCellWidth: CGFloat = 46
    static let gapDegrees: Double = 1.7

    /// 旧版本用「中径 × 固定比例」推导厚度，仅用于把老配置迁移成内/外半径
    static func legacyThickness(forMidRadius mid: CGFloat) -> CGFloat {
        min(max(mid * 0.62, 50), 118)
    }

    /// 直径（设置界面显示用）
    static func diameter(radius: CGFloat) -> CGFloat { radius * 2 }

    static func metrics(
        count: Int,
        innerRadius: CGFloat = defaultInnerRadius,
        outerRadius: CGFloat = defaultOuterRadius,
        minCellWidth: CGFloat = RingSizer.minCellWidth,
        gapDegrees: Double = RingSizer.gapDegrees
    ) -> RingMetrics {
        let n = max(count, 1)
        let stepRad = 2 * Double.pi / Double(n)
        let gapRad = gapDegrees * .pi / 180
        let usable = max(stepRad - gapRad, 0.001)
        let required = CGFloat(minCellWidth / usable)

        // 先把用户输入夹到合法区间，保证壁厚下限
        // （内径上限同时受 maxInnerRadius 与外径夹取后的可用空间限制）
        let innerCeiling = min(maxInnerRadius, maxOuterRadius - minThickness)
        var inner = min(max(innerRadius, minInnerRadius), innerCeiling)
        var outer = min(max(outerRadius, inner + minThickness), maxOuterRadius)

        // 格数太多放不下时按比例放大整体，内/外比例保持不变
        let mid = (inner + outer) / 2
        if mid < required {
            let factor = required / mid
            inner *= factor
            outer *= factor
        }

        return RingMetrics(
            innerRadius: inner,
            outerRadius: outer,
            hubRadius: max(inner - 12, 20),
            gapDegrees: gapDegrees
        )
    }

    /// 在给定屏幕高度下最多能容纳多少格（避免环超出屏幕）
    static func maxFittingCount(
        screenHeight: CGFloat,
        innerRadius: CGFloat,
        outerRadius: CGFloat
    ) -> Int {
        var count = 30
        while count > 3 {
            let m = metrics(count: count, innerRadius: innerRadius, outerRadius: outerRadius)
            if m.canvasSize <= screenHeight { return count }
            count -= 1
        }
        return 3
    }
}
