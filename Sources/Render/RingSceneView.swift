//
//  RingSceneView.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  「一层」渲染视图：
//    · 每一格 = 一个 CALayer，内容是「扇区背景 + 图标 + 名称」的合成位图
//    · 阴影   = 一张只有阴影的图，压在格子下面
//    · 中心   = 两个 CATextLayer（没有圆盘底板）
//
//  展开是「直接出图」：不缩放、不旋转、不飞入、不逐个弹出。
//  选中切换只换两张位图（缓存命中），没有任何逐帧工作。
//

import AppKit
import QuartzCore

protocol RingSceneDelegate: AnyObject {
    func ringScene(_ scene: RingSceneView, didHover index: Int?)
    func ringScene(_ scene: RingSceneView, didClick index: Int)
    func ringScene(_ scene: RingSceneView, didRightClick index: Int, atScreenPoint point: CGPoint)
    func ringScene(_ scene: RingSceneView, didPressKey event: NSEvent)
    func ringSceneDidClickBackground(_ scene: RingSceneView)
    func ringSceneMouseExited(_ scene: RingSceneView)
}

final class RingSceneView: NSView {
    weak var delegate: RingSceneDelegate?

    private(set) var layout: RingLayout?
    private(set) var items: [RingItem] = []
    /// nil = 没有任何扇区被选中（鼠标在中心/空白处时的合法状态）
    private(set) var selectedIndex: Int?
    private(set) var theme: RingTheme = .light
    private var scale: CGFloat = 2

    private var cellLayers: [CALayer] = []
    /// 中心应用名：承载「描边文字」位图
    private let hubTitleLayer = CALayer()
    private var hubFontSize: CGFloat = CellStyle.hubTitleFontSize
    private var contentToken = ""

    /// 预览用：整层等比缩放（1 = 原尺寸）
    var renderScale: CGFloat = 1 {
        didSet {
            layer?.transform = CATransform3DMakeScale(renderScale, renderScale, 1)
        }
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    // MARK: - 初始化

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        guard let root = layer else { return }
        root.masksToBounds = false
        root.allowsEdgeAntialiasing = true

        hubTitleLayer.contentsGravity = .resize
        hubTitleLayer.masksToBounds = false
        root.addSublayer(hubTitleLayer)
    }

    // MARK: - 配置

    /// 装配一次展开所需的所有图层。
    /// 若配置未变化（同样的应用、几何、主题），只处理选中态差异。
    func configure(
        items: [RingItem],
        layout: RingLayout,
        theme: RingTheme,
        selectedIndex: Int?,
        scale: CGFloat
    ) {
        self.scale = scale
        self.theme = theme

        let token = "\(layout.count)|\(Int(layout.metrics.innerRadius))|\(Int(layout.metrics.outerRadius))|\(layout.metrics.gapDegrees)|\(theme.isDark ? 1 : 0)|\(Int(scale * 100))|"
            + items.map(\.id).joined(separator: ",")
        let needsRebuild = token != contentToken
        let clamped: Int? = selectedIndex.flatMap { items.indices.contains($0) ? $0 : nil }
        let previous = self.selectedIndex

        self.items = items
        self.layout = layout
        self.selectedIndex = clamped

        if needsRebuild {
            contentToken = token
            rebuild()
        } else if previous != clamped {
            applySelection(from: previous, to: clamped)
        }

        layoutHub()
    }

    private func rebuild() {
        guard let layout, let root = layer else { return }
        let canvas = layout.metrics.canvasSize
        frame = CGRect(x: frame.origin.x, y: frame.origin.y, width: canvas, height: canvas)

        // 复用图层池，新增的插在中心文字之下
        while cellLayers.count < items.count {
            let cell = CALayer()
            cell.contentsGravity = .resize
            cell.masksToBounds = false
            cell.allowsEdgeAntialiasing = true
            root.insertSublayer(cell, below: hubTitleLayer)
            cellLayers.append(cell)
        }
        for index in 0..<cellLayers.count {
            if index >= items.count {
                cellLayers[index].isHidden = true
            }
        }

        for index in 0..<items.count {
            let cell = cellLayers[index]
            guard let rendered = renderCell(index: index, selected: index == selectedIndex) else {
                cell.isHidden = true
                continue
            }
            cell.isHidden = false
            cell.frame = rendered.frame
            cell.contentsScale = scale
            cell.contents = rendered.image
        }

        // 中心字号跟着环的大小走
        hubFontSize = max(9, min(CellStyle.hubTitleFontSize, layout.metrics.hubRadius * 0.15))
        // 亮色主题用白晕 + 深色字；暗色主题反过来
        hubTitleLayer.shadowColor = CGColor(gray: theme.isDark ? 0 : 1, alpha: 1)
    }

    private func renderCell(index: Int, selected: Bool) -> RenderedCell? {
        guard let layout, items.indices.contains(index) else { return nil }
        let item = items[index]
        let icon = IconStore.shared.icon(
            for: item,
            pointSize: CellMetrics(cellArcWidth: layout.cellArcWidth, cellThickness: layout.metrics.thickness).iconSize,
            scale: scale
        )
        return CellRenderer.cell(
            layout: layout,
            index: index,
            itemID: item.id,
            name: item.name,
            icon: icon,
            badge: SectorBadge.text(forSlot: item.slot),
            theme: theme,
            scale: scale,
            selected: selected
        )
    }

    private func layoutHub() {
        guard let layout else { return }
        let center = layout.center
        // 配了快捷键的扇区：中心也只显示快捷键，不显示应用名
        let title: String? = selectedIndex.flatMap { index -> String? in
            guard items.indices.contains(index) else { return nil }
            let item = items[index]
            if let badge = SectorBadge.text(forSlot: item.slot) {
                return badge
            }
            return item.name
        }

        guard let title, !title.isEmpty,
              let image = HubTitleRenderer.image(
                text: title,
                fontSize: hubFontSize,
                fill: theme.hubTitle,
                // 深色壁纸靠反色描边把字形托出来
                stroke: CGColor(
                    gray: theme.isDark ? 0 : 1,
                    alpha: theme.isDark ? 0.6 : 0.95
                ),
                isDark: theme.isDark,
                scale: scale
              )
        else {
            hubTitleLayer.contents = nil
            return
        }

        let size = CGSize(
            width: CGFloat(image.width) / scale,
            height: CGFloat(image.height) / scale
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hubTitleLayer.contentsScale = scale
        hubTitleLayer.contents = image
        hubTitleLayer.frame = CGRect(
            x: center.x - size.width / 2,
            y: center.y - size.height / 2,
            width: size.width,
            height: size.height
        )
        CATransaction.commit()
    }

    // MARK: - 选中态

    /// 传 nil 表示清除选中（鼠标停在中心时就是这种状态）
    func setSelectedIndex(_ index: Int?, animated: Bool) {
        let target: Int? = index.flatMap { items.indices.contains($0) ? $0 : nil }
        guard target != selectedIndex else { return }
        let previous = selectedIndex
        selectedIndex = target
        layoutHub()
        applySelection(from: previous, to: target)
    }

    /// 只换两张位图：旧的恢复普通态，新的换成选中态。
    private func applySelection(from previous: Int?, to current: Int?) {
        if let previous, previous != current,
           cellLayers.indices.contains(previous),
           let rendered = renderCell(index: previous, selected: false) {
            cellLayers[previous].contents = rendered.image
        }
        if let current,
           cellLayers.indices.contains(current),
           let rendered = renderCell(index: current, selected: true) {
            cellLayers[current].contents = rendered.image
        }
    }

    // MARK: - 展开 / 收起（直接展示，无动画）

    func playBloom() {
        guard let root = layer else { return }
        root.transform = CATransform3DMakeScale(renderScale, renderScale, 1)
        root.opacity = 1
        hubTitleLayer.opacity = 1
    }

    func playCollapse(completion: @escaping () -> Void) {
        completion()
    }

    func resetVisualState() {
        guard let root = layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.transform = CATransform3DMakeScale(renderScale, renderScale, 1)
        root.opacity = 1
        hubTitleLayer.opacity = 1
        CATransaction.commit()
    }

    // MARK: - 交互

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: bounds,
                options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
        )
    }

    /// 预览缩放后，AppKit 的事件坐标仍是未缩放的视图坐标，需要映射回去
    private func logicalPoint(_ point: CGPoint) -> CGPoint {
        guard renderScale != 1 else { return point }
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        return CGPoint(
            x: c.x + (point.x - c.x) / renderScale,
            y: c.y + (point.y - c.y) / renderScale
        )
    }

    override func mouseMoved(with event: NSEvent) {
        let point = logicalPoint(convert(event.locationInWindow, from: nil))
        delegate?.ringScene(self, didHover: layout?.hitIndex(point))
    }

    override func mouseExited(with event: NSEvent) {
        delegate?.ringSceneMouseExited(self)
    }

    override func mouseDown(with event: NSEvent) {
        let point = logicalPoint(convert(event.locationInWindow, from: nil))
        if let index = layout?.hitIndex(point) {
            delegate?.ringScene(self, didClick: index)
        } else {
            delegate?.ringSceneDidClickBackground(self)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = logicalPoint(convert(event.locationInWindow, from: nil))
        guard let index = layout?.hitIndex(point) else {
            delegate?.ringSceneDidClickBackground(self)
            return
        }
        let screenPoint = window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
        delegate?.ringScene(self, didRightClick: index, atScreenPoint: screenPoint)
    }

    override func keyDown(with event: NSEvent) {
        delegate?.ringScene(self, didPressKey: event)
    }
}
