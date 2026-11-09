//
//  TriggerRecorderView.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/9.
//  Co-authored by DeepSeek.
//
//  触发键录制控件：点击后按下修饰键组合（⌃⌥ / ⌃⌥⇧ …），全部松开即写入。
//  只接受修饰键——触发键的含义是「按住这个组合呼出环」，
//  普通字母键会长按自动重复，既会误触也没法定义「按住」的边界。
//

import AppKit

final class TriggerRecorderView: NSView {
    /// 录制完成时回调：修饰键集合 + 可选的普通按键
    var onChange: ((CGEventFlags, UInt16?, String?) -> Void)?

    var combo: CGEventFlags = TriggerModifier.defaultCustomFlags {
        didSet { needsDisplay = true }
    }

    /// 组合里的普通按键（nil = 纯修饰键）
    var keyCode: UInt16? {
        didSet { needsDisplay = true }
    }

    var keyLabel: String? {
        didSet { needsDisplay = true }
    }

    /// 录制期间暂停全局热键：否则按住组合超过阈值，环会真的弹出来打断录制
    private var isRecording = false {
        didSet {
            HotkeyCenter.shared.isSuspended = isRecording
            needsDisplay = true
        }
    }

    /// 录制中实时按住的组合
    private var liveFlags: CGEventFlags = []

    /// 录制中刚按下的普通键
    private var liveKeyLabel: String?

    private var notice: String? {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 168, height: 26)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    deinit {
        // 视图被销毁（切 tab / 关窗口）时别把全局热键留在暂停状态
        if isRecording { HotkeyCenter.shared.isSuspended = false }
    }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)

        (isRecording
            ? NSColor.controlAccentColor.withAlphaComponent(0.12)
            : NSColor.controlBackgroundColor).setFill()
        path.fill()

        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = isRecording ? 1.5 : 1
        path.stroke()

        let text: String
        let color: NSColor
        if isRecording {
            if let notice {
                (text, color) = (notice, .systemOrange)
            } else if liveFlags.isEmpty && liveKeyLabel == nil {
                (text, color) = (L10n.t("按下组合键…", "Press a combo…"), .controlAccentColor)
            } else {
                (text, color) = (
                    TriggerModifier.symbols(for: liveFlags) + (liveKeyLabel ?? ""),
                    .controlAccentColor
                )
            }
        } else {
            let symbol = TriggerModifier.symbols(for: combo) + (keyLabel ?? "")
            (text, color) = symbol.isEmpty
                ? (L10n.t("点击录制", "Click to record"), .secondaryLabelColor)
                : (symbol, .labelColor)
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: color
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(
            at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2),
            withAttributes: attributes
        )
    }

    // MARK: - 事件

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        notice = nil
        liveFlags = []
        liveKeyLabel = nil
        isRecording = true
    }

    override func flagsChanged(with event: NSEvent) {
        guard isRecording else {
            super.flagsChanged(with: event)
            return
        }

        let current = event.modifierFlags.intersection(TriggerModifier.matchFlags)
        if current.isEmpty {
            // 全部松开：以「松开前按住的那套修饰键」完成录制（不按键时的纯修饰键组合）
            if !liveFlags.isEmpty, liveKeyLabel == nil {
                finish(with: liveFlags, keyCode: nil, keyLabel: nil)
            }
        } else {
            liveFlags = CGEventFlags(rawValue: UInt64(current.rawValue))
                .intersection(TriggerModifier.modifierMask)
            notice = nil
            needsDisplay = true
        }
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 53 { // esc
            cancel()
            return
        }

        // 普通键必须配至少一个修饰键，否则会与日常输入冲突
        let current = event.modifierFlags.intersection(TriggerModifier.matchFlags)
        guard !current.isEmpty else {
            notice = L10n.t("需要至少一个修饰键", "Needs a modifier")
            return
        }

        let label = KeyShortcut.keyLabel(for: event)
        guard !label.isEmpty else { return }

        let flags = CGEventFlags(rawValue: UInt64(current.rawValue))
            .intersection(TriggerModifier.modifierMask)
        liveFlags = flags
        liveKeyLabel = label
        finish(with: flags, keyCode: event.keyCode, keyLabel: label)
    }

    override func resignFirstResponder() -> Bool {
        if isRecording { cancel() }
        return super.resignFirstResponder()
    }

    private func finish(with flags: CGEventFlags, keyCode: UInt16?, keyLabel: String?) {
        isRecording = false
        liveFlags = []
        liveKeyLabel = nil
        notice = nil
        combo = flags
        self.keyCode = keyCode
        self.keyLabel = keyLabel
        onChange?(flags, keyCode, keyLabel)
        window?.makeFirstResponder(nil)
    }

    private func cancel() {
        isRecording = false
        liveFlags = []
        liveKeyLabel = nil
        notice = nil
        window?.makeFirstResponder(nil)
    }
}
