//
//  ShortcutSender.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/5.
//  Co-authored by DeepSeek.
//
//  把「扇区绑定的快捷键」原样发给前台应用。
//  环是非激活面板，展开时前台仍是原来的应用，所以这里 post 出去的按键会被它收到。
//
//  注意：发送需要「辅助功能」授权（CGEvent.post 到 HID 层）。
//

import AppKit
import Carbon.HIToolbox

enum ShortcutSender {
    /// 发送一次组合键（按下 + 抬起），投到 HID 层。
    ///
    /// 不用 `postToPid`：那只把按键塞给某个 App，系统级动作（F11 显示桌面、⌘⌥D 等）
    /// 由 WindowServer 处理，投给进程就完全失效了。
    /// 代价是「环展开时面板是 key window」会把按键接走，所以调用前必须让面板先 resignKey。
    static func send(_ shortcut: KeyShortcut) {
        // 系统功能键（F11 显示桌面等）走 System Events，合成事件对它们无效
        if shortcut.isBareSystemFunctionKey {
            NSLog("OrbitOne: 发送系统功能键 %@", shortcut.combinationDisplay)
            SystemKeySender.send(keyCode: shortcut.keyCode)
            return
        }

        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: shortcut.keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: shortcut.keyCode, keyDown: false)
        else { return }

        let flags = shortcut.cgEventFlags
        down.flags = flags
        up.flags = flags

        down.post(tap: .cghidEventTap)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            up.post(tap: .cghidEventTap)
        }
        NSLog("OrbitOne: 发送快捷键 %@", shortcut.combinationDisplay)
    }
}

extension KeyShortcut {
    /// Carbon 修饰位 → CGEvent 标志（发送按键时用）
    var cgEventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if carbonModifiers & UInt32(cmdKey) != 0 { flags.insert(.maskCommand) }
        if carbonModifiers & UInt32(optionKey) != 0 { flags.insert(.maskAlternate) }
        if carbonModifiers & UInt32(controlKey) != 0 { flags.insert(.maskControl) }
        if carbonModifiers & UInt32(shiftKey) != 0 { flags.insert(.maskShift) }
        return flags
    }
}
