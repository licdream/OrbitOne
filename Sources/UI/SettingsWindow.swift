//
//  SettingsWindow.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  设置分为三栏：常规 / 扇区 / 关于。
//  「扇区」页左边是真实渲染的闭环预览，右边编辑所选扇区（固定 App、全局快捷键）。
//

import AppKit
import ServiceManagement

// MARK: - 扇区页

final class SectorPane: NSView {
    private let preview = RingPreviewView()
    private let editor = SectorEditorView()
    private let emptyLabel = NSTextField(labelWithString: L10n.t(
        "没有可显示的应用",
        "No apps to show"
    ))
    private let hintLabel = NSTextField(labelWithString: L10n.t(
        "点击预览中的扇区即可编辑；未配置的扇区按名称自动填充运行中的应用。",
        "Click a sector to edit it. Unconfigured sectors auto-fill with running apps."
    ))

    private var items: [RingItem] = []
    private var ringLayout: RingLayout?
    private var selected = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        buildUI()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildUI()
    }

    private func buildUI() {
        preview.onSelectSector = { [weak self] index in
            guard let self else { return }
            self.selected = index
            self.preview.select(index)
            self.loadEditor(at: index)
        }
        editor.onChange = { [weak self] in
            self?.reload(keepSelection: true)
        }

        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.isHidden = true

        hintLabel.font = NSFont.systemFont(ofSize: 10.5)
        hintLabel.textColor = .tertiaryLabelColor

        for view in [preview, editor, emptyLabel, hintLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        NSLayoutConstraint.activate([
            preview.leadingAnchor.constraint(equalTo: leadingAnchor),
            preview.topAnchor.constraint(equalTo: topAnchor),
            preview.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -22),
            preview.trailingAnchor.constraint(equalTo: editor.leadingAnchor, constant: -24),

            editor.trailingAnchor.constraint(equalTo: trailingAnchor),
            editor.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            editor.widthAnchor.constraint(equalToConstant: 300),

            emptyLabel.centerXAnchor.constraint(equalTo: preview.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: preview.centerYAnchor),

            hintLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            hintLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4)
        ])
    }

    func reload(keepSelection: Bool = true) {
        let settings = Settings.shared
        var previousSelection = selected

        // 开发期：--select-slot N 用来直接打开某个扇区的编辑面板（截图检查用）
        if let index = CommandLine.arguments.firstIndex(of: "--select-slot"),
           CommandLine.arguments.indices.contains(index + 1),
           let slot = Int(CommandLine.arguments[index + 1]) {
            previousSelection = slot
        }
        items = RingComposer.items(maxItems: settings.maxItems)

        emptyLabel.isHidden = !items.isEmpty
        preview.isHidden = items.isEmpty

        guard !items.isEmpty else {
            editor.isHidden = true
            return
        }
        editor.isHidden = false

        let metrics = RingSizer.metrics(
            count: items.count,
            innerRadius: settings.innerRadius,
            outerRadius: settings.outerRadius
        )
        let layout = RingLayout(count: items.count, metrics: metrics)
        ringLayout = layout

        if keepSelection, previousSelection < items.count {
            selected = previousSelection
        } else {
            selected = min(selected, items.count - 1)
        }

        let theme = RingTheme.resolve(appearance: NSApp.effectiveAppearance)
        preview.reload(
            items: items,
            layout: layout,
            theme: theme,
            selected: selected,
            scale: window?.backingScaleFactor ?? 2
        )
        loadEditor(at: selected)
    }

    /// 编辑面板按「环上的位置」显示，配置写到 RingItem 带的真实槽位：
    /// 自动填充的环出现空位时，两者会不一样
    private func loadEditor(at index: Int) {
        guard items.indices.contains(index) else { return }
        let item = items[index]
        editor.load(position: index + 1, slot: item.slot >= 0 ? item.slot : index, item: item)
    }
}

// MARK: - 设置窗口

final class SettingsWindowController: NSWindowController {
    static let shared: SettingsWindowController = {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 940, height: 640),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "OrbitOne"
        window.minSize = NSSize(width: 900, height: 600)
        window.isReleasedWhenClosed = false
        window.center()
        let controller = SettingsWindowController(window: window)
        controller.buildUI()
        return controller
    }()

    private let tabBar = NSSegmentedControl(
        labels: [L10n.t("常规", "General"), L10n.t("扇区", "Sectors"), L10n.t("关于", "About")],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )
    private let container = NSView()
    private var generalView: NSView!
    private var sectorPane: SectorPane!
    private var aboutView: NSView!

    private let triggerPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let itemsPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    /// 环的关闭方式：松开关闭 / 再次按下触发键关闭
    private let closeModePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    /// 触发速度：按住多久才算触发（毫秒）
    private let speedSlider = NSSlider(
        value: Settings.shared.longPressThreshold,
        minValue: Settings.minThreshold,
        maxValue: Settings.maxThreshold,
        target: nil,
        action: nil
    )
    private let speedLabel = NSTextField(labelWithString: "")
    private let outerSlider = NSSlider(
        value: Double(Settings.shared.outerRadius * 2),
        minValue: Double(RingSizer.minOuterRadius * 2),
        maxValue: Double(RingSizer.maxOuterRadius * 2),
        target: nil,
        action: nil
    )
    private let outerLabel = NSTextField(labelWithString: "")
    private let innerSlider = NSSlider(
        value: Double(Settings.shared.innerRadius * 2),
        minValue: Double(RingSizer.minInnerRadius * 2),
        maxValue: Double(RingSizer.maxInnerRadius * 2),
        target: nil,
        action: nil
    )
    private let innerLabel = NSTextField(labelWithString: "")
    /// 三个拖拽项各自的「恢复默认」按钮
    private let speedResetButton = NSButton(title: "", target: nil, action: nil)
    private let outerResetButton = NSButton(title: "", target: nil, action: nil)
    private let innerResetButton = NSButton(title: "", target: nil, action: nil)
    private let thicknessLabel = NSTextField(labelWithString: "")
    private let launchCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let doublePressCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    /// 组合键录制控件（点击后按下修饰键组合）
    private let triggerRecorder = TriggerRecorderView()
    /// 录制控件所在的行；非自定义模式时整行隐藏
    private var comboRow: NSGridRow?
    private let permissionLabel = NSTextField(labelWithString: "")

    private var observers: [NSObjectProtocol] = []

    // MARK: - 构建

    private func buildUI() {
        guard let window, let content = window.contentView else { return }

        tabBar.target = self
        tabBar.action = #selector(tabChanged)
        tabBar.selectedSegment = 0
        tabBar.translatesAutoresizingMaskIntoConstraints = false

        container.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(tabBar)
        content.addSubview(container)

        NSLayoutConstraint.activate([
            tabBar.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            tabBar.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            container.topAnchor.constraint(equalTo: tabBar.bottomAnchor, constant: 16),
            container.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            container.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            container.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20)
        ])

        generalView = buildGeneralView()
        sectorPane = SectorPane()
        aboutView = buildAboutView()

        showTab(0)

        observers.append(NotificationCenter.default.addObserver(
            forName: Settings.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refresh()
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: SectorSettings.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            self?.sectorPane.reload()
        })
    }

    private func buildGeneralView() -> NSView {
        triggerPopup.addItems(withTitles: TriggerModifier.allCases.map { triggerTitle(for: $0) })
        triggerPopup.target = self
        triggerPopup.action = #selector(triggerChanged)

        speedSlider.target = self
        speedSlider.action = #selector(speedChanged)
        speedSlider.isContinuous = true
        speedSlider.toolTip = L10n.t(
            "按住多久才展开：越小越灵敏，也越容易误触（60–400 ms）",
            "How long to hold before opening: smaller is snappier but easier to trigger by accident (60–400 ms)"
        )

        closeModePopup.addItems(withTitles: RingCloseBehavior.allCases.map(\.displayName))
        closeModePopup.target = self
        closeModePopup.action = #selector(closeBehaviorChanged)
        closeModePopup.toolTip = L10n.t(
            "环的关闭方式：松开触发键即关闭，或再按一次触发键才关闭",
            "How the ring closes: on trigger release, or on pressing the trigger again"
        )

        itemsPopup.addItems(withTitles: ["8", "10", "12", "14", "16", "18"])
        itemsPopup.target = self
        itemsPopup.action = #selector(itemsChanged)

        for slider in [outerSlider, innerSlider] {
            slider.target = self
            slider.isContinuous = true
        }
        outerSlider.action = #selector(outerSizeChanged)
        innerSlider.action = #selector(innerSizeChanged)
        thicknessLabel.font = NSFont.systemFont(ofSize: 10)
        thicknessLabel.textColor = .tertiaryLabelColor

        configureResetButton(
            speedResetButton,
            action: #selector(resetSpeed),
            toolTip: L10n.t(
                "恢复默认 \(Int(Settings.defaultThreshold)) ms",
                "Reset to \(Int(Settings.defaultThreshold)) ms"
            )
        )
        configureResetButton(
            outerResetButton,
            action: #selector(resetOuterDiameter),
            toolTip: L10n.t(
                "恢复默认 \(Int(RingSizer.defaultOuterRadius * 2)) pt",
                "Reset to \(Int(RingSizer.defaultOuterRadius * 2)) pt"
            )
        )
        configureResetButton(
            innerResetButton,
            action: #selector(resetInnerDiameter),
            toolTip: L10n.t(
                "恢复默认 \(Int(RingSizer.defaultInnerRadius * 2)) pt",
                "Reset to \(Int(RingSizer.defaultInnerRadius * 2)) pt"
            )
        )

        doublePressCheckbox.title = L10n.t(
            "快按两次并按住才触发（防误触）",
            "Require double-tap and hold"
        )
        doublePressCheckbox.target = self
        doublePressCheckbox.action = #selector(doublePressChanged)

        launchCheckbox.title = L10n.t("登录时启动", "Launch at login")
        launchCheckbox.target = self
        launchCheckbox.action = #selector(launchChanged)

        triggerRecorder.onChange = { [weak self] flags, keyCode, keyLabel in
            Settings.shared.setCustomTrigger(flags: flags, keyCode: keyCode, keyLabel: keyLabel)
            self?.refresh()
        }

        let permissionButton = NSButton(
            title: L10n.t("系统设置", "System Settings"),
            target: self,
            action: #selector(openPermission)
        )
        permissionButton.bezelStyle = .rounded

        let grid = NSGridView(views: [
            [label(L10n.t("触发键", "Trigger")), triggerPopup],
            [label(" "), doublePressCheckbox],
            [label(L10n.t("组合键", "Combo")), triggerRecorder],
            [label(L10n.t("关闭方式", "Close ring")), closeModePopup],
            [label(L10n.t("触发速度", "Hold time")), sliderRow(speedSlider, speedLabel, speedResetButton)],
            [label(L10n.t("显示数量", "Sectors")), itemsPopup],
            [label(L10n.t("外直径", "Outer diameter")), sliderRow(outerSlider, outerLabel, outerResetButton)],
            [label(L10n.t("内直径", "Inner diameter")), sliderRow(innerSlider, innerLabel, innerResetButton)],
            [label(" "), thicknessLabel],
            [label(" "), launchCheckbox],
            [label(L10n.t("辅助功能权限", "Accessibility")), permissionRow(permissionButton)]
        ])
        comboRow = grid.row(at: 2)
        grid.rowSpacing = 14
        grid.columnSpacing = 12
        // 固定标签列，剩余宽度全给右侧控件：否则多余空间会被两列平分，滑块被压短
        grid.column(at: 0).width = 112
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .fill
        grid.translatesAutoresizingMaskIntoConstraints = false

        let wrapper = NSView()
        wrapper.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
            grid.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor, constant: -16),
            grid.widthAnchor.constraint(equalToConstant: 520)
        ])
        return wrapper
    }

    private func buildAboutView() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView(image: NSApp.applicationIconImage)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 76).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 76).isActive = true

        let name = NSTextField(labelWithString: "OrbitOne")
        name.font = NSFont.systemFont(ofSize: 20, weight: .semibold)

        let version = NSTextField(labelWithString: L10n.t("版本 1.0 · 闭环应用切换器", "Version 1.0 · radial app switcher"))
        version.font = NSFont.systemFont(ofSize: 11)
        version.textColor = .secondaryLabelColor

        let author = NSTextField(labelWithString: L10n.t("作者 lichang · 协作 DeepSeek", "by lichang · with DeepSeek"))
        author.font = NSFont.systemFont(ofSize: 11)
        author.textColor = .secondaryLabelColor

        let diagnostics = NSButton(
            title: L10n.t("权限自检…", "Diagnostics…"),
            target: self,
            action: #selector(runDiagnostics)
        )
        diagnostics.bezelStyle = .rounded

        let license = NSTextField(wrappingLabelWithString: L10n.t(
            "PolyForm Noncommercial License 1.0.0 · 仅限非商业用途，须保留署名。",
            "PolyForm Noncommercial License 1.0.0 · noncommercial use only, attribution required."
        ))
        license.font = NSFont.systemFont(ofSize: 10)
        license.textColor = .tertiaryLabelColor
        license.alignment = .center
        license.translatesAutoresizingMaskIntoConstraints = false
        license.widthAnchor.constraint(equalToConstant: 420).isActive = true

        for view in [iconView, name, version, author, diagnostics, license] {
            stack.addArrangedSubview(view)
        }
        stack.setCustomSpacing(16, after: iconView)
        stack.setCustomSpacing(18, after: author)

        let wrapper = NSView()
        wrapper.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor, constant: -10)
        ])
        return wrapper
    }

    private func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.alignment = .right
        return field
    }

    /// 滑块行：滑块 + 数值 + 「恢复」按钮
    private func sliderRow(_ slider: NSSlider, _ valueLabel: NSTextField, _ resetButton: NSButton) -> NSView {
        let stack = NSStackView(views: [slider, valueLabel, resetButton])
        stack.orientation = .horizontal
        stack.spacing = 10
        valueLabel.widthAnchor.constraint(equalToConstant: 70).isActive = true
        valueLabel.alignment = .right
        return stack
    }

    /// 拖拽项的「恢复」按钮：小号圆角，工具提示写清目标值
    private func configureResetButton(_ button: NSButton, action: Selector, toolTip: String) {
        button.title = L10n.t("恢复", "Reset")
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = NSFont.systemFont(ofSize: 11)
        button.target = self
        button.action = action
        button.toolTip = toolTip
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    private func permissionRow(_ button: NSButton) -> NSView {
        let stack = NSStackView(views: [permissionLabel, button])
        stack.orientation = .horizontal
        stack.spacing = 10
        permissionLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return stack
    }

    // MARK: - 切换

    @objc private func tabChanged() {
        showTab(tabBar.selectedSegment)
    }

    private func showTab(_ index: Int) {
        container.subviews.forEach { $0.removeFromSuperview() }
        let view: NSView
        switch index {
        case 1: view = sectorPane
        case 2: view = aboutView
        default: view = generalView
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        refresh()
        if index == 1 {
            sectorPane.reload()
        }
    }

    // MARK: - 刷新

    func show(tab: Int = 0) {
        refresh()
        tabBar.selectedSegment = tab
        showTab(tab)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func refresh() {
        let settings = Settings.shared
        triggerPopup.selectItem(at: TriggerModifier.allCases.firstIndex(of: settings.triggerModifier) ?? 0)
        let titles = ["8", "10", "12", "14", "16", "18"]
        if let index = titles.firstIndex(of: String(settings.maxItems)) {
            itemsPopup.selectItem(at: index)
        }
        syncSizeControls()
        syncTriggerControls()
        if let closeIndex = RingCloseBehavior.allCases.firstIndex(of: settings.ringCloseBehavior) {
            closeModePopup.selectItem(at: closeIndex)
        }
        speedSlider.doubleValue = settings.longPressThreshold
        speedLabel.stringValue = "\(Int(settings.longPressThreshold)) ms"
        speedResetButton.isEnabled = abs(settings.longPressThreshold - Settings.defaultThreshold) > 0.5
        launchCheckbox.state = LaunchAtLogin.isEnabled ? .on : .off
        permissionLabel.stringValue = Accessibility.isTrusted
            ? L10n.t("已授权", "Granted")
            : L10n.t("未授权", "Not granted")
        permissionLabel.textColor = Accessibility.isTrusted ? .systemGreen : .systemOrange
    }

    // MARK: - Actions

    @objc private func triggerChanged() {
        let index = triggerPopup.indexOfSelectedItem
        guard TriggerModifier.allCases.indices.contains(index) else { return }
        let selected = TriggerModifier.allCases[index]
        Settings.shared.triggerModifier = selected

        // 自定义组合不支持「快按两次并按住」，切换时直接关掉，避免留下一个不生效的勾选
        if !selected.supportsDoublePress {
            Settings.shared.requiresDoublePress = false
        }
        refresh()
    }

    /// 下拉标题：自定义项要把当前勾选的组合显示出来
    private func triggerTitle(for modifier: TriggerModifier) -> String {
        switch modifier {
        case .command:
            return modifier.displayName + L10n.t("（与系统快捷键冲突）", " (conflicts with shortcuts)")
        case .custom:
            // 带普通键时也要显示出来，例如 ⌃⌥K
            let symbol = TriggerModifier.symbols(for: Settings.shared.customTriggerFlags)
                + (Settings.shared.customTriggerKeyLabel ?? "")
            return L10n.t("自定义组合（\(symbol)）", "Custom combo (\(symbol))")
        default:
            return modifier.displayName
        }
    }

    /// 同步触发键相关的三处 UI：组合行显隐、开关状态、双击可用性
    private func syncTriggerControls() {
        let settings = Settings.shared
        let isCustom = settings.triggerModifier == .custom

        comboRow?.isHidden = !isCustom
        triggerRecorder.combo = settings.customTriggerFlags
        triggerRecorder.keyCode = settings.customTriggerKeyCode
        triggerRecorder.keyLabel = settings.customTriggerKeyLabel

        doublePressCheckbox.isEnabled = settings.supportsDoublePress
        doublePressCheckbox.state = settings.effectiveDoublePress ? .on : .off
        doublePressCheckbox.toolTip = settings.supportsDoublePress
            ? nil
            : L10n.t("自定义组合只支持单次长按", "Custom combos only support long-press")

        if let customIndex = TriggerModifier.allCases.firstIndex(of: .custom) {
            triggerPopup.item(at: customIndex)?.title = triggerTitle(for: .custom)
        }
    }

    @objc private func speedChanged() {
        Settings.shared.longPressThreshold = speedSlider.doubleValue
        speedLabel.stringValue = "\(Int(Settings.shared.longPressThreshold)) ms"
        speedResetButton.isEnabled = abs(Settings.shared.longPressThreshold - Settings.defaultThreshold) > 0.5
    }

    @objc private func resetSpeed() {
        Settings.shared.longPressThreshold = Settings.defaultThreshold
        refresh()
    }

    @objc private func closeBehaviorChanged() {
        let index = closeModePopup.indexOfSelectedItem
        guard RingCloseBehavior.allCases.indices.contains(index) else { return }
        Settings.shared.ringCloseBehavior = RingCloseBehavior.allCases[index]
    }

    @objc private func itemsChanged() {
        guard let title = itemsPopup.selectedItem?.title, let value = Int(title) else { return }
        Settings.shared.maxItems = value
        RingController.shared.invalidateRenderCaches()
        sectorPane.reload(keepSelection: false)
    }

    @objc private func outerSizeChanged() {
        Settings.shared.outerRadius = CGFloat(outerSlider.doubleValue / 2)
        applySizeChange()
    }

    @objc private func innerSizeChanged() {
        Settings.shared.innerRadius = CGFloat(innerSlider.doubleValue / 2)
        applySizeChange()
    }

    /// 只恢复自己这一项；两个半径互相约束，必要时由 Settings 推出另一边
    @objc private func resetOuterDiameter() {
        Settings.shared.outerRadius = RingSizer.defaultOuterRadius
        applySizeChange()
    }

    @objc private func resetInnerDiameter() {
        Settings.shared.innerRadius = RingSizer.defaultInnerRadius
        applySizeChange()
    }

    /// 两个半径互相约束，拖一个可能改动另一个，所以统一从 Settings 回读
    private func applySizeChange() {
        syncSizeControls()
        RingController.shared.invalidateRenderCaches()
        sectorPane.reload()
    }

    private func syncSizeControls() {
        let settings = Settings.shared
        outerSlider.doubleValue = Double(RingSizer.diameter(radius: settings.outerRadius))
        innerSlider.doubleValue = Double(RingSizer.diameter(radius: settings.innerRadius))
        outerLabel.stringValue = "\(Int(RingSizer.diameter(radius: settings.outerRadius))) pt"
        innerLabel.stringValue = "\(Int(RingSizer.diameter(radius: settings.innerRadius))) pt"
        thicknessLabel.stringValue = L10n.t(
            "环壁厚度 \(Int(settings.ringThickness)) pt",
            "Wall thickness \(Int(settings.ringThickness)) pt"
        )
        outerResetButton.isEnabled = abs(settings.outerRadius - RingSizer.defaultOuterRadius) > 0.5
        innerResetButton.isEnabled = abs(settings.innerRadius - RingSizer.defaultInnerRadius) > 0.5
    }

    @objc private func doublePressChanged() {
        Settings.shared.requiresDoublePress = doublePressCheckbox.state == .on
    }

    @objc private func launchChanged() {
        LaunchAtLogin.setEnabled(launchCheckbox.state == .on)
        refresh()
    }

    @objc private func openPermission() {
        Accessibility.openSettings()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.refresh()
        }
    }

    @objc private func runDiagnostics() {
        let alert = NSAlert()
        alert.messageText = L10n.t("OrbitOne 权限自检", "OrbitOne diagnostics")
        alert.informativeText = Diagnostics.conciseSummary + "\n\n" + Diagnostics.shortcutSummary
        alert.addButton(withTitle: L10n.t("打开系统设置", "Open System Settings"))
        alert.addButton(withTitle: L10n.t("好", "OK"))
        if alert.runModal() == .alertFirstButtonReturn {
            Accessibility.openSettings()
        }
    }
}

// MARK: - 登录项

enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("OrbitOne: launch at login failed – \(error.localizedDescription)")
        }
    }
}
