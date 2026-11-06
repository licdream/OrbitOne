//
//  RingPreviewView.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  设置页里的「同款闭环」预览：直接复用 RingSceneView，
//  所以渲染管线、扇区排版、选中态与真实展开完全一致，没有任何第二套实现。
//

import AppKit

final class RingPreviewView: NSView, RingSceneDelegate {
    var onSelectSector: ((Int) -> Void)?

    private let ring = RingSceneView(frame: .zero)
    private var ringLayout: RingLayout?
    private var currentScale: CGFloat = 2

    override var isFlipped: Bool { true }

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
        layer?.masksToBounds = true
        layer?.cornerRadius = 12
        ring.delegate = self
        addSubview(ring)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        NSColor.separatorColor.withAlphaComponent(0.6).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    // MARK: - 内容

    func reload(items: [RingItem], layout: RingLayout, theme: RingTheme, selected: Int, scale: CGFloat) {
        ringLayout = layout
        currentScale = scale
        ring.configure(
            items: items,
            layout: layout,
            theme: theme,
            selectedIndex: selected,
            scale: scale
        )
        ring.playBloom()
        layoutRing()
    }

    func select(_ index: Int) {
        ring.setSelectedIndex(index, animated: false)
    }

    override func layout() {
        super.layout()
        layoutRing()
    }

    /// 环按画布原尺寸绘制，超出预览区时整层等比缩小（命中测试在 SceneView 里做反变换）
    private func layoutRing() {
        guard let layout = ringLayout else { return }
        let canvas = layout.metrics.canvasSize
        ring.frame = CGRect(
            x: (bounds.width - canvas) / 2,
            y: (bounds.height - canvas) / 2,
            width: canvas,
            height: canvas
        )
        let fit = min(1, min(bounds.width, bounds.height - 8) / canvas)
        ring.renderScale = fit
    }

    // MARK: - RingSceneDelegate

    func ringScene(_ scene: RingSceneView, didHover index: Int?) {
        // 预览不跟随悬停，避免编辑目标随鼠标乱跳
    }

    func ringScene(_ scene: RingSceneView, didClick index: Int) {
        onSelectSector?(index)
    }

    func ringScene(_ scene: RingSceneView, didRightClick index: Int, atScreenPoint point: CGPoint) {}

    func ringScene(_ scene: RingSceneView, didPressKey event: NSEvent) {}

    func ringSceneDidClickBackground(_ scene: RingSceneView) {}

    func ringSceneMouseExited(_ scene: RingSceneView) {}
}
