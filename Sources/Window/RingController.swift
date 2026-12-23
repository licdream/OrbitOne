//
//  RingController.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  闭环的生命周期：装配 → 绽放 → 交互 → 收起。
//  面板与图层只创建一次并复用，重复展开的代价 ≈ 换几张位图 + 一次 CA 动画。
//

import AppKit

final class RingController: NSObject, RingSceneDelegate {
    static let shared = RingController()

    private var panel: RingPanel?
    private var effectView: NSVisualEffectView?
    private let scene = RingSceneView(frame: .zero)
    private var items: [RingItem] = []
    private var layout: RingLayout?
    private var maskedLayoutKey = ""

    private(set) var isVisible = false
    private var isDismissing = false

    /// 仅用于开发期自检
    var debugWindow: NSWindow? { panel }

    /// 悬停到快捷键扇区后记下的待发送槽位；松手时才真正发送
    private var pendingShortcutSlot: Int?
    /// 开发期：打印悬停判定过程
    static var traceHover: Bool {
        #if DEV_TOOLS
        CommandLine.arguments.contains("--trace-hover")
        #else
        false
        #endif
    }

    /// 进行中的发送数：归零时才把键盘焦点收回环，避免并发时提前抢回
    private var pendingSends = 0

    private var keyMonitor: Any?
    private var outsideClickMonitor: Any?

    private override init() {
        super.init()
        scene.delegate = self
    }

    // MARK: - 展开

    func show(at screenPoint: CGPoint) {
        guard !isVisible, !isDismissing else { return }

        let settings = Settings.shared
        guard let screen = screen(containing: screenPoint) else { return }
        let visibleFrame = screen.visibleFrame
        let budget = min(visibleFrame.width, visibleFrame.height) - 16

        let capacity = RingSizer.maxFittingCount(
            screenHeight: budget,
            innerRadius: settings.innerRadius,
            outerRadius: settings.outerRadius
        )
        let candidates = RingComposer.items(maxItems: settings.maxItems)
        guard !candidates.isEmpty else { return }

        items = Array(candidates.prefix(min(candidates.count, capacity)))
        let metrics = RingSizer.metrics(
            count: items.count,
            innerRadius: settings.innerRadius,
            outerRadius: settings.outerRadius
        )
        let layout = RingLayout(count: items.count, metrics: metrics)
        self.layout = layout

        let theme = RingTheme.resolve(appearance: NSApp.effectiveAppearance)
        let scale = screen.backingScaleFactor

        ensurePanel(layout: layout, theme: theme, scale: scale)
        // 初始不选中：鼠标还在中心，没有任何扇区被指向
        scene.configure(items: items, layout: layout, theme: theme, selectedIndex: nil, scale: scale)
        scene.resetVisualState()
        positionPanel(anchor: screenPoint, canvas: metrics.canvasSize, in: visibleFrame)

        pendingShortcutSlot = nil
        pendingSends = 0
        isVisible = true
        isDismissing = false

        panel?.orderFrontRegardless()
        panel?.makeKey()
        panel?.makeFirstResponder(scene)
        scene.playBloom()
        installMonitors()
    }

    // MARK: - 收起

    func dismiss(activate: Bool) {
        guard isVisible, !isDismissing else { return }
        isDismissing = true
        // 环已经关了，「再次按下关闭」的等待状态随之作废
        HotkeyCenter.shared.cancelArmedClose()
        removeMonitors()

        let item = scene.selectedIndex.flatMap { items.indices.contains($0) ? items[$0] : nil }

        // 快捷键扇区：推迟到面板关闭之后发送。
        // 松开触发键的这一刻修饰键才是真的松开，发出去的才是干净的组合键；
        // 悬停当时发送会带上仍按着的 ⌘，变成「⌘F11」这种没有绑定的组合。
        var shortcutToDeliver: KeyShortcut?
        if activate,
           let slot = pendingShortcutSlot ?? slot(at: scene.selectedIndex ?? -1),
           let shortcut = SectorSettings.shared.activeShortcut(at: slot) {
            shortcutToDeliver = shortcut
            if Self.traceHover { NSLog("OrbitOne: 松手 → 发送 %@", shortcut.combinationDisplay) }
        } else if activate, let item {
            if let app = item.app, app.isTerminated {
                // 展开期间被退出：不重新拉起
            } else {
                Settings.shared.lastActivatedBundleID = item.id
                AppCatalog.activate(item)
            }
        }
        pendingShortcutSlot = nil

        scene.playCollapse { [weak self] in
            guard let self else { return }
            self.panel?.orderOut(nil)
            self.isVisible = false
            self.isDismissing = false
            self.scene.resetVisualState()

            if let shortcut = shortcutToDeliver {
                // 面板已让出焦点，稍等一下让前台应用真正拿回键盘焦点再投递
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                    self?.deliverShortcut(shortcut)
                }
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.prewarm()
            }
        }
    }

    /// 面板已关闭后的发送路径：不需要再处理键盘焦点
    private func deliverShortcut(_ shortcut: KeyShortcut) {
        if shortcut.isBareSystemFunctionKey {
            SystemKeySender.send(keyCode: shortcut.keyCode)
        } else {
            ShortcutSender.send(shortcut)
        }
    }

    /// 触发键（长按的修饰键）松开：激活当前选中项
    func triggerReleased() {
        dismiss(activate: true)
    }

    // MARK: - 面板

    private func ensurePanel(layout: RingLayout, theme: RingTheme, scale: CGFloat) {
        let canvas = layout.metrics.canvasSize
        let size = CGSize(width: canvas, height: canvas)

        if panel == nil {
            let panel = RingPanel(size: size)
            let container = NSView(frame: CGRect(origin: .zero, size: size))
            container.wantsLayer = true

            let effect = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.material = theme.isDark ? .hudWindow : .popover
            effect.autoresizingMask = [.width, .height]
            if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
                || ProcessInfo.processInfo.environment["ORBITONE_NO_BLUR"] != nil {
                effect.isHidden = true
            }
            container.addSubview(effect)

            scene.frame = CGRect(origin: .zero, size: size)
            container.addSubview(scene)

            panel.contentView = container
            self.panel = panel
            self.effectView = effect
            maskedLayoutKey = ""
        } else if let panel, abs(panel.frame.width - canvas) > 0.5 {
            panel.setContentSize(NSSize(width: canvas, height: canvas))
            panel.contentView?.setFrameSize(NSSize(width: canvas, height: canvas))
            effectView?.setFrameSize(NSSize(width: canvas, height: canvas))
            scene.frame = CGRect(origin: .zero, size: size)
        }

        effectView?.material = theme.isDark ? .hudWindow : .popover

        let maskKey = "\(layout.count)|\(Int(layout.metrics.innerRadius))|\(Int(layout.metrics.outerRadius))|\(Int(scale * 100))"
        if maskKey != maskedLayoutKey {
            maskedLayoutKey = maskKey
            if let mask = RingMaskRenderer.mask(layout: layout, scale: scale) {
                effectView?.maskImage = NSImage(
                    cgImage: mask,
                    size: NSSize(width: canvas, height: canvas)
                )
            }
        }
    }

    private func positionPanel(anchor: CGPoint, canvas: CGFloat, in visibleFrame: CGRect) {
        let half = canvas / 2
        let x = min(max(anchor.x - half, visibleFrame.minX), visibleFrame.maxX - canvas)
        let y = min(max(anchor.y - half, visibleFrame.minY), visibleFrame.maxY - canvas)
        panel?.setFrame(CGRect(x: x, y: y, width: canvas, height: canvas), display: false)
    }

    private func screen(containing point: CGPoint) -> NSScreen? {
        if let match = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            return match
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    // MARK: - 选中

    /// 按键是否命中某个扇区的快捷键
    private func shortcutSelection(for event: NSEvent) -> Int? {
        let sectors = SectorSettings.shared
        for slot in sectors.shortcutSlots {
            guard let shortcut = sectors.activeShortcut(at: slot), shortcut.matches(event: event) else { continue }
            if let index = items.firstIndex(where: { $0.slot == slot }) {
                return index
            }
            if items.indices.contains(slot) {
                return slot
            }
        }
        return nil
    }

    private func select(_ index: Int?, animated: Bool = true) {
        if let index, !items.indices.contains(index) { return }
        scene.setSelectedIndex(index, animated: animated)
    }

    private func step(_ delta: Int) {
        guard !items.isEmpty else { return }
        guard let current = scene.selectedIndex else {
            select(delta >= 0 ? 0 : items.count - 1)
            return
        }
        select((current + delta + items.count) % items.count)
    }

    private func matchingIndex(prefix: Character) -> Int? {
        guard !items.isEmpty else { return nil }
        let start = scene.selectedIndex ?? -1
        for offset in 1...items.count {
            let index = (start + offset + items.count) % items.count
            if items[index].name.lowercased().hasPrefix(String(prefix)) {
                return index
            }
        }
        return nil
    }

    // MARK: - RingSceneDelegate

    func ringScene(_ scene: RingSceneView, didHover index: Int?) {
        // 诊断：真实鼠标路径是否走到这里（开发期保留，便于定位「悬停无反应」）
        if Self.traceHover, index != scene.selectedIndex {
            NSLog("OrbitOne: didHover index=%@", index.map(String.init) ?? "nil")
        }
        guard isVisible, !isDismissing else { return }
        // 鼠标在中心或空白处 → index 为 nil → 清除选中
        select(index)

        // 移到「配了快捷键」的扇区：只记下待发送的槽位，**不在这里发送**。
        //
        // 关键：呼出环时触发键（默认 ⌘）仍然按着，此时发出去的会是「⌘F11」，
        // 而「⌘F11」没有任何系统绑定，显示桌面之类的动作永远不会触发。
        // 所以推迟到松开触发键的那一刻——那时修饰键已经真的松开，发出去的才是干净的组合键。
        guard let index, let slot = slot(at: index),
              SectorSettings.shared.activeShortcut(at: slot) != nil else {
            if pendingShortcutSlot != nil, Self.traceHover {
                NSLog("OrbitOne: 离开快捷键扇区，取消待发送")
            }
            pendingShortcutSlot = nil
            return
        }

        if pendingShortcutSlot != slot {
            pendingShortcutSlot = slot
            if Self.traceHover {
                NSLog("OrbitOne: 悬停命中槽位 %d（松手后发送）", slot)
            }
        }
    }

    /// 发送之前先把键盘焦点还给前台应用：
    /// 面板是 key window 时，post 到 HID 层的按键会被面板自己接走，
    /// 系统级动作（F11 显示桌面）和应用快捷键都收不到。
    private func sendShortcut(_ shortcut: KeyShortcut) {
        guard let panel else {
            ShortcutSender.send(shortcut)
            return
        }

        // 面板是 key window 时，注入的按键会落到环自己身上，所以先交还焦点；
        // 等按键真正发出去之后再收回（多个请求并发时只让最后一个恢复）。
        pendingSends += 1
        panel.resignKey()

        let finish = { [weak self] in
            guard let self else { return }
            self.pendingSends = max(0, self.pendingSends - 1)
            guard self.pendingSends == 0, self.isVisible, !self.isDismissing else { return }
            self.panel?.makeKey()
        }

        if shortcut.isBareSystemFunctionKey {
            // 系统键要起子进程，只有等它真按下去之后才能收回焦点
            SystemKeySender.send(keyCode: shortcut.keyCode, completion: finish)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                ShortcutSender.send(shortcut)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    finish()
                }
            }
        }
    }

    /// 开发期：直接对某个槽位触发一次「悬停 + 松手」，用来验证按键真的发出去了
    func debugHoverSlot(_ slot: Int) {
        guard isVisible, SectorSettings.shared.activeShortcut(at: slot) != nil else { return }
        if let index = items.firstIndex(where: { $0.slot == slot }) {
            scene.setSelectedIndex(index, animated: false)
        }
        pendingShortcutSlot = slot
        dismiss(activate: true)
    }

    private func slot(at index: Int) -> Int? {
        guard items.indices.contains(index) else { return nil }
        let slot = items[index].slot
        return slot >= 0 ? slot : index
    }

    func ringScene(_ scene: RingSceneView, didClick index: Int) {
        select(index, animated: false)
        dismiss(activate: true)
    }

    func ringScene(_ scene: RingSceneView, didRightClick index: Int, atScreenPoint point: CGPoint) {
        select(index, animated: false)
        guard items.indices.contains(index) else { return }
        contextMenu(for: index).popUp(positioning: nil, at: point, in: nil)
    }

    func ringSceneDidClickBackground(_ scene: RingSceneView) {
        dismiss(activate: false)
    }

    func ringSceneMouseExited(_ scene: RingSceneView) {
        // 鼠标离开整个面板：不再指向任何扇区
        guard isVisible, !isDismissing else { return }
        select(nil)
    }

    func ringScene(_ scene: RingSceneView, didPressKey event: NSEvent) {
        // 「发送快捷键」模式的扇区，在环内按对应键可直接选中
        if let index = shortcutSelection(for: event) {
            select(index)
            return
        }

        switch event.keyCode {
        case 53: // esc
            dismiss(activate: false)
        case 36, 76: // return / enter
            dismiss(activate: true)
        case 48: // tab
            step(event.modifierFlags.contains(.shift) ? -1 : 1)
        case 123, 125: // ← ↓
            step(-1)
        case 124, 126: // → ↑
            step(1)
        default:
            guard let characters = event.charactersIgnoringModifiers?.lowercased(),
                  let first = characters.first else { return }
            if let digit = Int(characters), digit >= 1, digit <= items.count {
                select(digit - 1)
                return
            }
            if let index = matchingIndex(prefix: first) {
                select(index)
            }
        }
    }

    private func contextMenu(for index: Int) -> NSMenu {
        let item = items[index]
        let menu = NSMenu()

        func add(_ title: String, _ action: Selector) {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.tag = index
            menu.addItem(entry)
        }

        add(L10n.t("打开", "Open"), #selector(menuOpen(_:)))
        add(L10n.t("隐藏", "Hide"), #selector(menuHide(_:)))
        menu.addItem(.separator())
        add(L10n.t("在 Finder 中显示", "Reveal in Finder"), #selector(menuReveal(_:)))
        menu.addItem(.separator())
        add(L10n.t("退出 \(item.name)", "Quit \(item.name)"), #selector(menuQuit(_:)))
        add(L10n.t("强制退出", "Force Quit"), #selector(menuForceQuit(_:)))
        return menu
    }

    @objc private func menuOpen(_ sender: NSMenuItem) {
        guard items.indices.contains(sender.tag) else { return }
        select(sender.tag, animated: false)
        dismiss(activate: true)
    }

    @objc private func menuHide(_ sender: NSMenuItem) {
        guard items.indices.contains(sender.tag) else { return }
        items[sender.tag].app?.hide()
        dismiss(activate: false)
    }

    @objc private func menuReveal(_ sender: NSMenuItem) {
        guard items.indices.contains(sender.tag), let url = items[sender.tag].bundleURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
        dismiss(activate: false)
    }

    @objc private func menuQuit(_ sender: NSMenuItem) {
        guard items.indices.contains(sender.tag) else { return }
        items[sender.tag].app?.terminate()
        dismiss(activate: false)
    }

    @objc private func menuForceQuit(_ sender: NSMenuItem) {
        guard items.indices.contains(sender.tag) else { return }
        items[sender.tag].app?.forceTerminate()
        dismiss(activate: false)
    }

    // MARK: - 事件监听

    private func installMonitors() {
        removeMonitors()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.isVisible else { return event }
            self.ringScene(self.scene, didPressKey: event)
            return nil
        }

        // 点击闭环之外的任何地方即收起（全局监听不会拦截图中的点击）
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            self?.dismiss(activate: false)
        }
    }

    private func removeMonitors() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    // MARK: - 预热

    /// 把「下一次展开」需要的东西先算好：环体位图（后台）、每格合成图（主线程，量很小）。
    func prewarm() {
        let settings = Settings.shared
        let items = RingComposer.items(maxItems: settings.maxItems)
        guard !items.isEmpty else { return }

        let layout = RingLayout(
            count: items.count,
            metrics: RingSizer.metrics(
                count: items.count,
                innerRadius: settings.innerRadius,
                outerRadius: settings.outerRadius
            )
        )
        let theme = RingTheme.resolve(appearance: NSApp.effectiveAppearance)
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let cellMetrics = CellMetrics(
            cellArcWidth: layout.cellArcWidth,
            cellThickness: layout.metrics.thickness
        )

        for (index, item) in items.enumerated() {
            let icon = IconStore.shared.icon(
                for: item,
                pointSize: cellMetrics.iconSize,
                scale: scale
            )
            _ = CellRenderer.cell(
                layout: layout,
                index: index,
                itemID: item.id,
                name: item.name,
                icon: icon,
                badge: SectorBadge.text(forSlot: item.slot),
                theme: theme,
                scale: scale,
                selected: false
            )
        }

        let count = items.count
        let innerRadius = settings.innerRadius
        let outerRadius = settings.outerRadius
        DispatchQueue.global(qos: .utility).async {
            RingMaskRenderer.prewarm(
                count: count,
                innerRadius: innerRadius,
                outerRadius: outerRadius,
                scale: scale
            )
        }
    }

    // MARK: - 设置变更

    func invalidateRenderCaches() {
        CellRenderer.purge()
        IconStore.shared.purge()
        maskedLayoutKey = ""
        layout = nil
    }
}
