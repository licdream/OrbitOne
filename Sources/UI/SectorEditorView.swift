//
//  SectorEditorView.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  右侧扇区编辑面板：固定 App、恢复自动、绑定全局快捷键。
//

import AppKit
import Carbon.HIToolbox
import UniformTypeIdentifiers

final class SectorEditorView: NSView, NSTextFieldDelegate {
    /// 配置发生变化（需要刷新预览）
    var onChange: (() -> Void)?

    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let slotLabel = NSTextField(labelWithString: "")
    private let pickButton = NSButton(title: L10n.t("选择应用…", "Choose app…"), target: nil, action: nil)
    private let resetButton = NSButton(title: L10n.t("恢复自动", "Use auto"), target: nil, action: nil)
    private let recorder = ShortcutRecorderView()
    private let clearShortcutButton = NSButton(title: L10n.t("清除", "Clear"), target: nil, action: nil)
    /// 这个扇区的动作：启动应用 / 发送快捷键（二选一）
    private let modeControl = NSSegmentedControl(
        labels: [L10n.t("启动应用", "Launch app"), L10n.t("发送快捷键", "Send shortcut")],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )
    /// 快捷键在环上的显示名称（留空用组合键）
    private let nameField = NSTextField(string: "")
    /// 触发时机提示：快捷键是在松开触发键后发送，不是悬停即发
    private let releaseHint = NSTextField(wrappingLabelWithString: L10n.t(
        "快捷键在「松开触发键」后才发送：移到扇区只是选中它，松手时才真正按下这组键。",
        "The shortcut fires when you release the trigger key: hovering only selects the sector."
    ))

    /// 两块内容按模式互斥显示
    private var appSection: NSView!
    private var shortcutSection: NSView!

    /// 修饰键开关（⌃ ⌥ ⇧ ⌘），与功能键按钮配合点出组合
    private var modifierButtons: [NSButton] = []
    /// F1–F12 按钮
    private var functionKeyButtons: [NSButton] = []

    private var slot = 0
    private var item: RingItem?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        buildUI()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildUI()
    }

    // MARK: - 构建

    private func buildUI() {
        wantsLayer = true

        slotLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        slotLabel.textColor = .secondaryLabelColor

        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 34).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 34).isActive = true

        nameLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingTail

        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor

        let nameStack = NSStackView(views: [nameLabel, statusLabel])
        nameStack.orientation = .vertical
        nameStack.spacing = 2
        nameStack.alignment = .leading

        let appRow = NSStackView(views: [iconView, nameStack])
        appRow.orientation = .horizontal
        appRow.spacing = 10
        appRow.alignment = .centerY

        pickButton.target = self
        pickButton.action = #selector(pickApp)
        pickButton.bezelStyle = .rounded
        resetButton.target = self
        resetButton.action = #selector(resetPinned)
        resetButton.bezelStyle = .rounded

        let appButtons = NSStackView(views: [pickButton, resetButton])
        appButtons.orientation = .horizontal
        appButtons.spacing = 8
        appButtons.alignment = .centerY

        recorder.onChange = { [weak self] shortcut in
            guard let self, let shortcut else { return }
            self.applyShortcut(shortcut)
        }
        recorder.translatesAutoresizingMaskIntoConstraints = false
        recorder.heightAnchor.constraint(equalToConstant: 26).isActive = true

        clearShortcutButton.target = self
        clearShortcutButton.action = #selector(clearShortcut)
        clearShortcutButton.bezelStyle = .rounded

        let shortcutRow = NSStackView(views: [recorder, clearShortcutButton])
        shortcutRow.orientation = .horizontal
        shortcutRow.spacing = 8
        shortcutRow.alignment = .centerY

        nameField.delegate = self
        nameField.font = NSFont.systemFont(ofSize: 12)
        nameField.placeholderString = L10n.t("默认使用组合键", "Defaults to the key combo")
        nameField.translatesAutoresizingMaskIntoConstraints = false
        nameField.widthAnchor.constraint(equalToConstant: 180).isActive = true

        let nameLabel = NSTextField(labelWithString: L10n.t("显示名称", "Label"))
        nameLabel.font = NSFont.systemFont(ofSize: 11)
        nameLabel.textColor = .secondaryLabelColor

        let nameRow = NSStackView(views: [nameLabel, nameField])
        nameRow.orientation = .horizontal
        nameRow.spacing = 8
        nameRow.alignment = .centerY

        let functionKeys = buildFunctionKeyPicker()

        releaseHint.font = NSFont.systemFont(ofSize: 10.5)
        releaseHint.textColor = .secondaryLabelColor
        releaseHint.translatesAutoresizingMaskIntoConstraints = false
        releaseHint.widthAnchor.constraint(equalToConstant: 268).isActive = true

        modeControl.target = self
        modeControl.action = #selector(modeChanged)
        modeControl.segmentStyle = .rounded

        let modeLabel = NSTextField(labelWithString: L10n.t("动作", "Action"))
        modeLabel.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        modeLabel.textColor = .tertiaryLabelColor

        let modeRow = vstack([modeLabel, modeControl])

        appSection = section(
            title: L10n.t("应用", "App"),
            content: vstack([appRow, appButtons])
        )
        shortcutSection = section(
            title: L10n.t("快捷键", "Shortcut"),
            content: vstack([
                shortcutRow,
                nameRow,
                functionKeys,
                hint(L10n.t(
                    "这个扇区只显示快捷键名称，不显示图标与应用名。F1–F12 请点按钮选取。",
                    "This sector shows only the shortcut name, no icon or app name. Pick F1–F12 from the buttons."
                )),
                releaseHint
            ])
        )

        let stack = vstack([slotLabel, modeRow, appSection, shortcutSection])
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor)
        ])
    }

    /// 修饰键开关 + F1–F12 按钮列表
    private func buildFunctionKeyPicker() -> NSView {
        let modifierTitles = ["⌃", "⌥", "⇧", "⌘"]
        let modifierValues: [UInt32] = [
            UInt32(controlKey), UInt32(optionKey), UInt32(shiftKey), UInt32(cmdKey)
        ]
        modifierButtons = modifierValues.enumerated().map { index, _ in
            let button = NSButton(
                title: modifierTitles[index],
                target: self,
                action: #selector(modifierToggled)
            )
            button.setButtonType(.pushOnPushOff)
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: 34).isActive = true
            button.tag = index
            return button
        }

        let modifierRow = NSStackView(views: modifierButtons)
        modifierRow.orientation = .horizontal
        modifierRow.spacing = 6
        modifierRow.alignment = .centerY

        functionKeyButtons = (0..<12).map { index in
            let button = NSButton(
                title: "F\(index + 1)",
                target: self,
                action: #selector(functionKeyClicked(_:))
            )
            button.setButtonType(.pushOnPushOff)
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.font = NSFont.systemFont(ofSize: 10, weight: .medium)
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: 38).isActive = true
            button.tag = index
            return button
        }

        var keyRows: [NSView] = []
        for start in stride(from: 0, to: 12, by: 6) {
            let row = NSStackView(views: Array(functionKeyButtons[start..<start + 6]))
            row.orientation = .horizontal
            row.spacing = 5
            row.alignment = .centerY
            keyRows.append(row)
        }

        let keysStack = NSStackView(views: keyRows)
        keysStack.orientation = .vertical
        keysStack.spacing = 6
        keysStack.alignment = .leading

        let caption = NSTextField(labelWithString: L10n.t("功能键", "Function keys"))
        caption.font = NSFont.systemFont(ofSize: 10)
        caption.textColor = .tertiaryLabelColor

        let stack = NSStackView(views: [caption, modifierRow, keysStack])
        stack.orientation = .vertical
        stack.spacing = 6
        stack.alignment = .leading
        return stack
    }

    private func vstack(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.spacing = 10
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    private func section(title: String, content: NSView) -> NSView {
        let header = NSTextField(labelWithString: title.uppercased())
        header.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        header.textColor = .tertiaryLabelColor

        let box = NSStackView(views: [header, content])
        box.orientation = .vertical
        box.spacing = 8
        box.alignment = .leading
        box.translatesAutoresizingMaskIntoConstraints = false
        return box
    }

    private func hint(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = NSFont.systemFont(ofSize: 10.5)
        label.textColor = .tertiaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 268).isActive = true
        return label
    }

    // MARK: - 内容

    func load(position: Int, slot: Int, item: RingItem?) {
        self.slot = slot
        self.item = item

        // 标签用环上的位置，配置写到真实的槽位：两者只会在自动填充的环出现空位时才不同
        slotLabel.stringValue = L10n.t("扇区 \(position)", "Sector \(position)")

        let pinned = SectorSettings.shared.pinnedBundleID(at: slot)
        if let item {
            nameLabel.stringValue = item.name
            statusLabel.stringValue = pinned == nil
                ? L10n.t("自动填充（运行中应用）", "Automatic (running apps)")
                : (item.isRunning
                    ? L10n.t("固定扇区 · 运行中", "Pinned · running")
                    : L10n.t("固定扇区 · 未运行，点击将启动", "Pinned · not running, click launches"))
        } else {
            nameLabel.stringValue = L10n.t("（空槽位）", "(empty slot)")
            statusLabel.stringValue = ""
        }

        if let item,
           let cgImage = IconStore.shared.icon(for: item, pointSize: 34, scale: window?.backingScaleFactor ?? 2) {
            iconView.image = NSImage(cgImage: cgImage, size: NSSize(width: 34, height: 34))
        } else {
            iconView.image = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)
        }

        resetButton.isEnabled = pinned != nil

        let shortcut = SectorSettings.shared.shortcut(at: slot)
        recorder.shortcut = shortcut
        clearShortcutButton.isEnabled = shortcut != nil
        syncShortcutControls(shortcut)


        let mode = SectorSettings.shared.mode(at: slot)
        modeControl.selectedSegment = mode == .shortcut ? 1 : 0
        applyMode(mode)
        nameField.isEnabled = shortcut != nil
        nameField.stringValue = shortcut?.customLabel ?? ""
        nameField.placeholderString = shortcut?.combinationDisplay
            ?? L10n.t("默认使用组合键", "Defaults to the key combo")

        if shortcut == nil {
            clearShortcutButton.title = L10n.t("清除", "Clear")
        }
    }

    // MARK: - 动作

    /// 切换「启动应用 / 发送快捷键」，两块内容互斥显示
    @objc private func modeChanged() {
        let mode: SectorMode = modeControl.selectedSegment == 1 ? .shortcut : .app
        SectorSettings.shared.setMode(mode, at: slot)
        applyMode(mode)
        onChange?()
    }

    private func applyMode(_ mode: SectorMode) {
        appSection?.isHidden = mode != .app
        shortcutSection?.isHidden = mode != .shortcut
    }

    @objc private func pickApp() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = L10n.t("固定到扇区", "Pin to sector")
        panel.message = L10n.t("选择一个应用固定到这个扇区", "Pick an app to pin to this sector")

        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url,
                  let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
            SectorSettings.shared.setPinnedBundleID(bundleID, at: self.slot)
            self.onChange?()
        }
    }

    @objc private func resetPinned() {
        SectorSettings.shared.setPinnedBundleID(nil, at: slot)
        onChange?()
    }

    private func applyShortcut(_ shortcut: KeyShortcut) {
        defer { syncShortcutControls(SectorSettings.shared.shortcut(at: slot)) }

        if let occupied = SectorSettings.shared.slotUsingShortcut(shortcut, excluding: slot) {
            let alert = NSAlert()
            alert.messageText = L10n.t("快捷键已被占用", "Shortcut already used")
            alert.informativeText = L10n.t(
                "扇区 \(occupied + 1) 已经使用了 \(shortcut.display)，请换一个。",
                "Sector \(occupied + 1) already uses \(shortcut.display)."
            )
            alert.runModal()
            recorder.shortcut = SectorSettings.shared.shortcut(at: slot)
            return
        }

        // 把当时这一格的应用记进快捷键：自动填充扇区的占用者会变，只靠槽位下标会「漂移」
        var captured = shortcut
        captured.targetBundleID = SectorSettings.shared.pinnedBundleID(at: slot) ?? item?.id
        SectorSettings.shared.setShortcut(captured, at: slot)

        // 系统层面可能被别的 App 占用（只在「按下即启动」模式下才有注册）
        if ShortcutRegistry.shared.launchesApp,
           !GlobalHotKeyCenter.shared.isRegistered(id: UInt32(slot + 1)) {
            SectorSettings.shared.setShortcut(nil, at: slot)
            recorder.shortcut = SectorSettings.shared.shortcut(at: slot)
            clearShortcutButton.isEnabled = false

            let alert = NSAlert()
            alert.messageText = L10n.t("快捷键被系统占用", "Shortcut unavailable")
            alert.informativeText = L10n.t(
                "\(shortcut.display) 已被其他应用或系统占用，请换一个组合。",
                "\(shortcut.display) is already taken by another app or the system."
            )
            alert.runModal()
            return
        }

        clearShortcutButton.isEnabled = true
        onChange?()
    }

    /// 名称失焦或回车：写入自定义名称（空字符串表示恢复默认）
    func controlTextDidEndEditing(_ obj: Notification) {
        guard (obj.object as? NSTextField) === nameField else { return }
        guard var shortcut = SectorSettings.shared.shortcut(at: slot) else { return }
        let trimmed = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        shortcut.customLabel = trimmed.isEmpty ? nil : trimmed
        SectorSettings.shared.setShortcut(shortcut, at: slot)
        RingController.shared.invalidateRenderCaches()
        onChange?()
    }

    // MARK: - 功能键按钮

    @objc private func modifierToggled() {
        // 只切换选中态，真正写入要等点某个功能键
    }

    @objc private func functionKeyClicked(_ sender: NSButton) {
        let index = sender.tag
        guard KeyShortcut.functionKeysF1ToF12.indices.contains(index) else { return }
        let carbon = selectedCarbonModifiers()
        let shortcut = KeyShortcut(
            keyCode: KeyShortcut.functionKeysF1ToF12[index],
            carbonModifiers: carbon,
            modifierSymbols: KeyShortcut.symbols(carbon: carbon),
            keyLabel: "F\(index + 1)"
        )
        recorder.shortcut = shortcut
        applyShortcut(shortcut)
    }

    private func selectedCarbonModifiers() -> UInt32 {
        var carbon: UInt32 = 0
        for button in modifierButtons where button.state == .on {
            switch button.tag {
            case 0: carbon |= UInt32(controlKey)
            case 1: carbon |= UInt32(optionKey)
            case 2: carbon |= UInt32(shiftKey)
            case 3: carbon |= UInt32(cmdKey)
            default: break
            }
        }
        return carbon
    }

    /// 把当前快捷键回填到修饰键开关与功能键按钮上
    private func syncShortcutControls(_ shortcut: KeyShortcut?) {
        let carbon = shortcut?.carbonModifiers ?? 0
        for button in modifierButtons {
            let mask: UInt32
            switch button.tag {
            case 0: mask = UInt32(controlKey)
            case 1: mask = UInt32(optionKey)
            case 2: mask = UInt32(shiftKey)
            default: mask = UInt32(cmdKey)
            }
            button.state = (carbon & mask) != 0 ? .on : .off
        }
        for (index, button) in functionKeyButtons.enumerated() {
            let isCurrent = shortcut?.keyCode == KeyShortcut.functionKeysF1ToF12[index]
            button.state = isCurrent ? .on : .off
        }
    }

    @objc private func clearShortcut() {
        SectorSettings.shared.setShortcut(nil, at: slot)
        recorder.shortcut = nil
        clearShortcutButton.isEnabled = false
        syncShortcutControls(nil)
        onChange?()
    }
}
