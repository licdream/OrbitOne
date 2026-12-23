//
//  HotKeySelfTest.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  开发期自检：注册一个 Carbon 热键，然后合成按键，看回调是否真的被调用。
//  用来区分三种失败：
//    1. 注册就失败（被系统/别的 App 占用）；
//    2. 注册成功但系统不派发（组合被系统快捷键吃掉）；
//    3. 派发了但动作失败（扇区解析/激活出错）。
//
//  注意：必须跑完整的 NSApplication 事件循环。只转 CFRunLoop 的话，
//  Carbon 热键事件虽然进了进程队列，但没有 NSApplication 去取，回调永远不会被调用
//  ——这会把「自检脚本写错了」误判成「功能坏了」。
//
//  用法：OrbitOne --hotkey-test [keyCode] [cmd|opt|ctrl|shift 的组合，用 + 连接]
//  例：  OrbitOne --hotkey-test 25 ctrl+opt     注册并测试 ⌃⌥9
//        OrbitOne --hotkey-test 103 none       注册并测试单按 F11（无修饰键）
//

#if DEV_TOOLS
import AppKit
import Carbon.HIToolbox

enum HotKeySelfTest {
    /// 合成一次按键（HID 层注入，会走系统热键匹配）。
    /// 修饰键单独发 flagsChanged，尽量还原真实按键序列——热键匹配看的是「按下瞬间的修饰键状态」。
    /// 修饰键对应的虚拟键码（右侧）
    static func modifierKeyCode(for carbon: UInt32) -> CGKeyCode {
        if carbon & UInt32(cmdKey) != 0 { return 54 }      // 右 Command
        if carbon & UInt32(optionKey) != 0 { return 61 }   // 右 Option
        if carbon & UInt32(controlKey) != 0 { return 62 }  // 右 Control
        return 60                                          // 右 Shift
    }

    static func post(keyCode: UInt16, flags: CGEventFlags, modifierKeyCode: CGKeyCode = 54) {
        let source = CGEventSource(stateID: .hidSystemState)

        let modifiersDown = CGEvent(keyboardEventSource: source, virtualKey: modifierKeyCode, keyDown: true)
        modifiersDown?.type = .flagsChanged
        modifiersDown?.flags = flags
        modifiersDown?.post(tap: .cghidEventTap)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
            down?.flags = flags
            down?.post(tap: .cghidEventTap)

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
                up?.flags = flags
                up?.post(tap: .cghidEventTap)

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    let modifiersUp = CGEvent(keyboardEventSource: source, virtualKey: modifierKeyCode, keyDown: false)
                    modifiersUp?.type = .flagsChanged
                    modifiersUp?.flags = []
                    modifiersUp?.post(tap: .cghidEventTap)
                }
            }
        }
    }

    /// 模拟「快按一次 + 第二次按住」，全部在同一个进程里精确定时
    static func postDoubleTap(flags: CGEventFlags, modifierKeyCode: CGKeyCode = 54) {
        let source = CGEventSource(stateID: .hidSystemState)

        func post(_ down: Bool) {
            let event = CGEvent(keyboardEventSource: source, virtualKey: modifierKeyCode, keyDown: down)
            event?.type = .flagsChanged
            event?.flags = down ? flags : []
            event?.post(tap: .cghidEventTap)
        }

        post(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { post(false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { post(true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.72) { post(false) }
    }

    static func eventFlags(from carbon: UInt32) -> CGEventFlags {
        var flags: CGEventFlags = []
        if carbon & UInt32(cmdKey) != 0 { flags.insert(.maskCommand) }
        if carbon & UInt32(optionKey) != 0 { flags.insert(.maskAlternate) }
        if carbon & UInt32(controlKey) != 0 { flags.insert(.maskControl) }
        if carbon & UInt32(shiftKey) != 0 { flags.insert(.maskShift) }
        return flags
    }

    /// 解析 "ctrl+opt" 这样的描述；"none" 表示不带修饰键（测功能键用）
    static func parseModifiers(_ raw: String) -> UInt32? {
        var result: UInt32 = 0
        for part in raw.lowercased().split(separator: "+") {
            switch part {
            case "cmd", "command", "⌘": result |= UInt32(cmdKey)
            case "opt", "option", "⌥": result |= UInt32(optionKey)
            case "ctrl", "control", "⌃": result |= UInt32(controlKey)
            case "shift", "⇧": result |= UInt32(shiftKey)
            case "none", "bare": continue
            default: return nil
            }
        }
        return result
    }
}

/// 用真实的 NSApplication 事件循环跑一次热键自检
final class HotKeyTestDelegate: NSObject, NSApplicationDelegate {
    private let keyCode: UInt16
    private let carbonModifiers: UInt32
    private var fired = 0

    init(keyCode: UInt16, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let registered = GlobalHotKeyCenter.shared.register(id: 999, shortcut: KeyShortcut(
            keyCode: keyCode,
            carbonModifiers: carbonModifiers,
            modifierSymbols: "self",
            keyLabel: "test"
        )) { [weak self] in
            self?.fired += 1
            NSLog("OrbitOne: 自检热键回调被调用")
        }

        print("注册结果             \(registered ? "✅ 成功" : "❌ 失败（被占用）")")
        print("keyCode             \(keyCode)")
        print("carbonModifiers     \(carbonModifiers)")
        print("发送事件权限          \(Diagnostics.postAccess ? "✅" : "❌")")

        guard registered else {
            NSApp.terminate(nil)
            return
        }

        let selfPosting = !CommandLine.arguments.contains("--no-post")
        if selfPosting {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                HotKeySelfTest.post(
                    keyCode: self.keyCode,
                    flags: HotKeySelfTest.eventFlags(from: self.carbonModifiers)
                )
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) {
            print("监听结束，回调次数 \(self.fired)")
            NSApp.terminate(nil)
        }


    }
}
#endif
