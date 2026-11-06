//
//  SystemKeySender.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/5.
//  Co-authored by DeepSeek.
//
//  系统功能键（F1–F12，且不带修饰键）的发送通道。
//
//  为什么不用 CGEvent：这类键的动作（显示桌面、调度中心、音量…）由 macOS 在
//  WindowServer 层处理，合成事件会被直接忽略——HID / annotated / postToPid 都试过。
//  System Events 走的是辅助功能注入，系统会当成真实按键处理。
//
//  为什么不用 NSAppleScript 直接跑：它需要在有事件循环的线程里执行，
//  放在后台 GCD 队列里第一次能跑通，之后会卡住（Apple Event 应答没人处理），
//  表现就是「第一次生效，后面全不响应」。改用 /usr/bin/osascript 子进程，
//  每次都是干净进程，不会互相拖死。
//
//  代价：首次会弹「自动化」授权（允许 OrbitOne 控制 System Events），
//  单次延迟约 100–300 ms。
//

import AppKit

enum SystemKeySender {
    /// 串行队列：等待子进程结束会阻塞，不能占用主线程（否则环会卡住）
    private static let queue = DispatchQueue(label: "com.lichang.orbitone.system-key")

    /// 已经弹过权限提示，避免每次失败都弹
    private static var hasWarned = false
    /// 用 System Events 发送一次按键（无修饰键）。
    /// 走主线程的 NSAppleScript：不启子进程，省掉 150–300 ms 的进程启动开销；
    /// AppleScript 需要事件循环应答，主线程本来就有 run loop。
    static func send(keyCode: UInt16, completion: (() -> Void)? = nil) {
        let work = {
            let started = CFAbsoluteTimeGetCurrent()
            var errorInfo: NSDictionary?
            NSAppleScript(source: "tell application \"System Events\" to key code \(keyCode)")?
                .executeAndReturnError(&errorInfo)
            let cost = (CFAbsoluteTimeGetCurrent() - started) * 1000

            if let errorInfo {
                NSLog("OrbitOne: System Events 注入失败 %@", "\(errorInfo)")
                let code = (errorInfo[NSAppleScript.errorNumber] as? Int) ?? 0
                if code == -1743 || code == -10004 {
                    presentAutomationAlertIfNeeded()
                }
            } else {
                NSLog("OrbitOne: System Events 注入成功 key=%d（%.0f ms）", keyCode, cost)
            }
            completion?()
        }

        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    private static func presentAutomationAlertIfNeeded() {
        guard !hasWarned else { return }
        hasWarned = true

        let alert = NSAlert()
        alert.messageText = L10n.t("需要「自动化」权限", "Automation permission required")
        alert.informativeText = L10n.t(
            "发送系统功能键（F11 显示桌面等）需要允许 OrbitOne 控制「系统事件」。请到 系统设置 → 隐私与安全性 → 自动化 里勾选。",
            "Sending system function keys (F11 Show Desktop, etc.) requires allowing OrbitOne to control System Events. Enable it in System Settings → Privacy & Security → Automation."
        )
        alert.addButton(withTitle: L10n.t("打开系统设置", "Open System Settings"))
        alert.addButton(withTitle: L10n.t("好", "OK"))
        if alert.runModal() == .alertFirstButtonReturn {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
