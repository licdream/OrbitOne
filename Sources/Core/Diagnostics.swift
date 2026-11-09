//
//  Diagnostics.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  权限与事件监听自检。长按无反应时，先跑 `--doctor`：
//  把「系统授权状态」和「进程实际拿到的能力」分开看，避免被系统设置里的勾选状态误导。
//

import AppKit
import CoreGraphics

enum Diagnostics {
    /// 输入监控（ListenEvent）：被动监听键盘事件需要它
    static var listenAccess: Bool { CGPreflightListenEventAccess() }

    /// 发送合成事件（PostEvent）：剪贴板回填等需要它
    static var postAccess: Bool { CGPreflightPostEventAccess() }

    /// 供菜单弹窗复用的一行摘要
    static var conciseSummary: String {
        let ax = Accessibility.isTrusted ? "✅" : "❌"
        let tap = HotkeyCenter.shared.isRunning && HotkeyCenter.shared.lastStartSucceeded ? "✅" : "❌"
        return """
        辅助功能权限：\(ax)
        事件监听：\(tap)
        输入监控：\(listenAccess ? "✅" : "—（非必需）")
        触发键：\(Settings.shared.triggerSymbol)（\(Settings.shared.effectiveDoublePress ? "双击按住" : "长按")）
        """
    }

    /// 扇区快捷键的实际注册与目标解析情况（必须在 App 进程里调用才有意义）
    static var shortcutSummary: String {
        let sectors = SectorSettings.shared
        guard !sectors.shortcutSlots.isEmpty else {
            return L10n.t("扇区快捷键：未设置", "Sector shortcuts: none")
        }
        let lines = sectors.shortcutSlots.compactMap { slot -> String? in
            guard let shortcut = sectors.shortcut(at: slot) else { return nil }
            let bundleID = sectors.pinnedBundleID(at: slot) ?? shortcut.targetBundleID
            let name = bundleID.flatMap { AppCatalog.item(bundleID: $0)?.name }
                ?? L10n.t("按槽位当前位置解析", "resolved by slot position")
            return "\(shortcut.display)  →  \(name)"
        }
        return L10n.t("扇区快捷键：", "Sector shortcuts:") + "\n" + lines.joined(separator: "\n")
    }

    @discardableResult
    static func run() -> Bool {
        let bundleID = Bundle.main.bundleIdentifier ?? "(无 bundle id)"
        let executable = Bundle.main.executablePath ?? CommandLine.arguments[0]

        print("OrbitOne 诊断")
        print("  Bundle ID            \(bundleID)")
        print("  可执行文件            \(executable)")
        print("  macOS               \(ProcessInfo.processInfo.operatingSystemVersionString)")
        print("")
        print("系统授权（进程实际生效的能力，不是系统设置里的勾选状态）")
        print("  辅助功能 Accessibility   \(Accessibility.isTrusted ? "✅ 已授权" : "❌ 未授权")")
        print("  输入监控 ListenEvent     \(listenAccess ? "✅ 已授权" : "❌ 未授权（被动监听才需要）")")
        print("  发送事件 PostEvent       \(postAccess ? "✅ 已授权" : "❌ 未授权")")
        print("")

        let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
        var created = false
        if let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, _, event, _ in Unmanaged.passUnretained(event) },
            userInfo: nil
        ) {
            created = true
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        print("事件监听（active / defaultTap）  \(created ? "✅ 可创建" : "❌ 创建失败")")
        print("")
        print("当前触发键            \(Settings.shared.triggerSymbol)（\(Settings.shared.effectiveDoublePress ? "双击按住" : "长按") \(Int(Settings.shared.longPressThreshold)) ms）")
        print("运行中的可切换应用      \(RingComposer.items(maxItems: 40).count) 个")
        print("")
        let sectors = SectorSettings.shared
        if sectors.shortcutSlots.isEmpty {
            print("扇区快捷键            未设置")
        } else {
            print("扇区快捷键")
            for slot in sectors.shortcutSlots {
                guard let shortcut = sectors.shortcut(at: slot) else { continue }
                let bundleID = sectors.pinnedBundleID(at: slot) ?? shortcut.targetBundleID
                let target = bundleID.flatMap { AppCatalog.item(bundleID: $0)?.name }
                    ?? "（按槽位当前位置解析）"
                print("  槽位 \(slot + 1)  \(shortcut.display)  → \(target)")
            }
        }
        return Accessibility.isTrusted && created
    }
}
