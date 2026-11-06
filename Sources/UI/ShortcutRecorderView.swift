//
//  ShortcutRecorderView.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  快捷键录制控件：点击进入录制，按下组合键即写入，esc 取消。
//

import AppKit

final class ShortcutRecorderView: NSView {
    var onChange: ((KeyShortcut?) -> Void)?

    var shortcut: KeyShortcut? {
        didSet { needsDisplay = true }
    }

    private var isRecording = false {
        didSet { needsDisplay = true }
    }

    /// 录制时的提示（例如「需要修饰键」），下一次按键或重新录制时清除
    private var notice: String? {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 160, height: 26)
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
                text = notice
                color = .systemOrange
            } else {
                text = L10n.t("请按下组合键…", "Press keys…")
                color = .controlAccentColor
            }
        } else if let shortcut {
            text = shortcut.display
            color = .labelColor
        } else {
            text = L10n.t("点击录制", "Click to record")
            color = .secondaryLabelColor
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: color
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let point = CGPoint(
            x: (bounds.width - size.width) / 2,
            y: (bounds.height - size.height) / 2
        )
        (text as NSString).draw(at: point, withAttributes: attributes)
    }

    // MARK: - 事件

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        notice = nil
        isRecording = true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 53 { // esc
            isRecording = false
            notice = nil
            window?.makeFirstResponder(nil)
            return
        }
        guard let captured = KeyShortcut.from(event: event) else {
            // 单个字符键会把全系统的输入都抢走，必须配修饰键；功能键（F1–F20）可以单独用
            if KeyShortcut.rejectsBareKey(event) {
                notice = L10n.t("需要修饰键", "Needs a modifier")
            }
            return
        }
        isRecording = false
        notice = nil
        shortcut = captured
        onChange?(captured)
        window?.makeFirstResponder(nil)
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        notice = nil
        return super.resignFirstResponder()
    }
}
