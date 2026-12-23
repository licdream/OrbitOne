//
//  AppDelegate.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//

import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    /// 开发期开关：跳过长按监听（发布版恒为 false，`--no-tap` 只在 --dev 构建生效）
    static var tapDisabled: Bool {
        #if DEV_TOOLS
        CommandLine.arguments.contains("--no-tap")
        #else
        false
        #endif
    }

    #if DEV_TOOLS
    /// 开发期文件触发器
    private var fileTriggerTimer: Timer?
    #endif

    private var statusItem: NSStatusItem?
    private var settingsObserver: NSObjectProtocol?
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        buildStatusItem()
        // 开发期：--no-tap 跳过事件监听，用来排查「热键与 CGEventTap 的相互影响」
        if !Self.tapDisabled { wireHotkey() }
        ShortcutRegistry.shared.start()
        AppCatalog.prewarm()
        startPermissionWatchdog()

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            RingController.shared.prewarm()
        }

        settingsObserver = NotificationCenter.default.addObserver(
            forName: Settings.didChange,
            object: nil,
            queue: .main
        ) { _ in
            RingController.shared.invalidateRenderCaches()
        }

        if !Accessibility.isTrusted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.promptForAccessibilityIfNeeded()
            }
        }

        #if DEV_TOOLS
        if CommandLine.arguments.contains("--demo") {
            runDemo()
        }

        if let index = CommandLine.arguments.firstIndex(of: "--hover-slot"),
           CommandLine.arguments.indices.contains(index + 1),
           let slot = Int(CommandLine.arguments[index + 1]) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                RingController.shared.debugHoverSlot(slot)
            }
        }

        runSettingsDumpIfRequested()
        startFileTriggerWatcherIfNeeded()
        #endif
    }

    #if DEV_TOOLS

    /// 开发钩子（仅在存在 `/tmp/orbitone-watch` 时启用）：
    /// 往 `/tmp/orbitone-demo` 写一个槽位号，就模拟一次「展开闭环 + 悬停到该槽位」。
    ///
    /// 为什么不用命令行参数：自动化授权按「责任进程」归属，只有 LaunchServices
    /// （双击 / open / 登录项）启动的实例才归属到 OrbitOne 自己；而 `open --args`
    /// 传参并不可靠（实测参数丢失）。用文件当触发器，就能同时满足「正确启动方式」和「可控输入」。
    /// 用常驻监听而不是一次性读取，是为了在一个实例里反复触发——重启进程验证会被
    /// LaunchServices 的「复用正在退出的实例」干扰，测出来的失败是假的。
    private func startFileTriggerWatcherIfNeeded() {
        guard FileManager.default.fileExists(atPath: "/tmp/orbitone-watch") else { return }

        NSLog("OrbitOne: 文件触发器已启用")
        fileTriggerTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { _ in
            let path = "/tmp/orbitone-demo"
            guard let raw = try? String(contentsOfFile: path, encoding: .utf8) else { return }
            try? FileManager.default.removeItem(atPath: path)

            let slot = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            RingController.shared.dismiss(activate: false)

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                let frame = NSScreen.main?.visibleFrame ?? .zero
                RingController.shared.show(at: CGPoint(x: frame.midX, y: frame.midY))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                    RingController.shared.debugHoverSlot(slot)
                }
            }
        }
    }

    #endif

    func applicationWillTerminate(_ notification: Notification) {
        #if DEV_TOOLS
        fileTriggerTimer?.invalidate()
        #endif
        HotkeyCenter.shared.stop()
        permissionTimer?.invalidate()
        if let settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        syncListenerIfPossible()
    }

    // MARK: - 监听自愈

    /// 授权是「运行时才生效」的：用户在系统设置里勾上前，启动时创建的 tap 已经失败了。
    /// 这里每 2 秒探一次，一旦权限到位就自动重建监听；建成后停表。
    private func startPermissionWatchdog() {
        permissionTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.syncListenerIfPossible()
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    private func syncListenerIfPossible() {
        guard !Self.tapDisabled else { return }
        guard Accessibility.isTrusted else { return }
        if !HotkeyCenter.shared.isRunning {
            wireHotkey()
        }
        if HotkeyCenter.shared.isRunning, HotkeyCenter.shared.lastStartSucceeded {
            permissionTimer?.invalidate()
            permissionTimer = nil
        }
    }

    // MARK: - 状态栏

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = NSImage(
                systemSymbolName: "circle.hexagongrid.circle",
                accessibilityDescription: "OrbitOne"
            )
            image?.isTemplate = true
            button.image = image
            button.toolTip = L10n.t(
                "\(Settings.shared.triggerDescription) 呼出闭环",
                "\(Settings.shared.triggerDescription) to open the ring"
            )
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let showItem = NSMenuItem(
            title: L10n.t(
                "展开闭环（\(Settings.shared.triggerDescription)）",
                "Open ring (\(Settings.shared.triggerDescription))"
            ),
            action: #selector(showRing),
            keyEquivalent: ""
        )
        showItem.target = self
        menu.addItem(showItem)
        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: L10n.t("设置…", "Settings…"),
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let sectorItem = NSMenuItem(
            title: L10n.t("扇区设置…", "Sectors…"),
            action: #selector(openSectorSettings),
            keyEquivalent: ""
        )
        sectorItem.target = self
        menu.addItem(sectorItem)

        let trusted = Accessibility.isTrusted
        let listening = HotkeyCenter.shared.isRunning && HotkeyCenter.shared.lastStartSucceeded
        let statusTitle: String
        if trusted && listening {
            statusTitle = L10n.t("监听：正常", "Listener: active")
        } else if trusted {
            statusTitle = L10n.t("监听：未启动（点击修复）", "Listener: down (click to fix)")
        } else {
            statusTitle = L10n.t("辅助功能未生效（点击授权）", "Accessibility not effective (click)")
        }
        let statusEntry = NSMenuItem(title: statusTitle, action: #selector(handlePermission), keyEquivalent: "")
        statusEntry.target = self
        menu.addItem(statusEntry)

        let restart = NSMenuItem(
            title: L10n.t("重新开始监听", "Restart listener"),
            action: #selector(restartHotkey),
            keyEquivalent: ""
        )
        restart.target = self
        menu.addItem(restart)

        let doctor = NSMenuItem(
            title: L10n.t("权限自检…", "Diagnostics…"),
            action: #selector(runDoctor),
            keyEquivalent: ""
        )
        doctor.target = self
        menu.addItem(doctor)

        menu.addItem(.separator())
        let quit = NSMenuItem(
            title: L10n.t("退出 OrbitOne", "Quit OrbitOne"),
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)
    }

    // MARK: - 热键

    private func wireHotkey() {
        HotkeyCenter.shared.onTrigger = { point in
            RingController.shared.show(at: point)
        }
        HotkeyCenter.shared.onTriggerRelease = {
            RingController.shared.triggerReleased()
        }
        HotkeyCenter.shared.start()
    }

    // MARK: - Actions

    @objc private func showRing() {
        RingController.shared.show(at: NSEvent.mouseLocation)
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func openSectorSettings() {
        SettingsWindowController.shared.show(tab: 1)
    }

    @objc private func handlePermission() {
        if Accessibility.isTrusted {
            HotkeyCenter.shared.stop()
            wireHotkey()
            if HotkeyCenter.shared.lastStartSucceeded {
                let alert = NSAlert()
                alert.messageText = L10n.t("监听已就绪", "Listener is ready")
                alert.informativeText = L10n.t(
                    "触发方式：\(Settings.shared.triggerDescription)。在鼠标处选择应用，松开即切换。",
                    "Trigger: \(Settings.shared.triggerDescription). Pick an app, release to switch."
                )
                alert.runModal()
            } else {
                showListenerFailure()
            }
        } else {
            // 把本 App 加入辅助功能列表并弹出系统授权对话框
            Accessibility.requestIfNeeded()
            Accessibility.openSettings()
        }
    }

    @objc private func restartHotkey() {
        HotkeyCenter.shared.stop()
        wireHotkey()
        if !Accessibility.isTrusted {
            Accessibility.requestIfNeeded()
            Accessibility.openSettings()
        } else if !HotkeyCenter.shared.lastStartSucceeded {
            showListenerFailure()
        }
    }

    @objc private func runDoctor() {
        let alert = NSAlert()
        alert.messageText = L10n.t("OrbitOne 权限自检", "OrbitOne diagnostics")
        alert.informativeText = Diagnostics.conciseSummary + "\n\n" + Diagnostics.shortcutSummary + "\n\n" + L10n.t(
            "「辅助功能」必须是 ✅，否则收不到全局按键。若系统设置里已勾选但仍显示 ❌，说明授权绑定的是旧版本 App：用列表里的「−」删除 OrbitOne，再把 build/OrbitOne.app 拖回去重新添加（ad-hoc 签名的 App 每次重新构建都要做这一步）。",
            "Accessibility must be ✅. If it is ticked in System Settings yet shows ❌ here, the grant belongs to an older build: remove OrbitOne with “−” and add build/OrbitOne.app again. Ad-hoc signed builds need this after every rebuild."
        )
        alert.addButton(withTitle: L10n.t("打开系统设置", "Open System Settings"))
        alert.addButton(withTitle: L10n.t("好", "OK"))
        if alert.runModal() == .alertFirstButtonReturn {
            Accessibility.openSettings()
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - 首次启动提示

    private func promptForAccessibilityIfNeeded() {
        guard !Accessibility.isTrusted else { return }
        guard !Settings.shared.hasSeenPermissionHint else { return }

        let alert = NSAlert()
        alert.messageText = L10n.t("需要辅助功能权限", "Accessibility permission required")
        alert.informativeText = L10n.t(
            "OrbitOne 通过全局按键监听实现「\(Settings.shared.triggerDescription)」呼出。\n\n请到 系统设置 → 隐私与安全性 → 辅助功能 勾选 OrbitOne。若列表里已有 OrbitOne 且已勾选却仍无反应，请用「−」删除后重新添加本 App —— 每次重新构建后都需要这样做。",
            "OrbitOne listens for \(Settings.shared.triggerDescription) system-wide.\n\nEnable OrbitOne under System Settings → Privacy & Security → Accessibility. If it is already listed and ticked but nothing happens, remove it with “−” and add this app again — this is required after every rebuild."
        )
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = L10n.t("不再提醒", "Don't remind again")
        alert.addButton(withTitle: L10n.t("打开系统设置", "Open System Settings"))
        alert.addButton(withTitle: L10n.t("稍后", "Later"))

        let response = alert.runModal()
        if alert.suppressionButton?.state == .on {
            Settings.shared.hasSeenPermissionHint = true
        }
        if response == .alertFirstButtonReturn {
            Accessibility.requestIfNeeded()
            Accessibility.openSettings()
        }
    }

    private func showListenerFailure() {
        let alert = NSAlert()
        alert.messageText = L10n.t("事件监听创建失败", "Could not create the event tap")
        alert.informativeText = Diagnostics.conciseSummary
        alert.addButton(withTitle: L10n.t("打开系统设置", "Open System Settings"))
        alert.addButton(withTitle: L10n.t("好", "OK"))
        if alert.runModal() == .alertFirstButtonReturn {
            Accessibility.openSettings()
        }
    }

    #if DEV_TOOLS
    /// 开发期：把设置窗口某一栏导出成 PNG
    private func runSettingsDumpIfRequested() {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--dump-settings"),
              arguments.indices.contains(index + 1) else { return }
        let path = arguments[index + 1]
        let tab = arguments.contains("--tab-sectors") ? 1 : (arguments.contains("--tab-about") ? 2 : 0)

        // 开发期：塞一个固定扇区 + 一个快捷键，用来检查编辑态渲染
        if arguments.contains("--seed-sectors") {
            SectorSettings.shared.setPinnedBundleID("com.apple.Safari", at: 0)
            SectorSettings.shared.setShortcut(
                KeyShortcut(
                    keyCode: 18,
                    carbonModifiers: UInt32(controlKey | optionKey),
                    modifierSymbols: "⌃⌥",
                    keyLabel: "1",
                    targetBundleID: "com.apple.Safari"
                ),
                at: 0
            )
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            SettingsWindowController.shared.show(tab: tab)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if let window = SettingsWindowController.shared.window {
                DevPreview.dumpWindow(window, to: path)
                NSLog("OrbitOne: dumped settings window to \(path)")
            }
            if arguments.contains("--seed-sectors") {
                SectorSettings.shared.setPinnedBundleID(nil, at: 0)
                SectorSettings.shared.setShortcut(nil, at: 0)
            }
            NSApp.terminate(nil)
        }
    }

    // MARK: - Demo

    /// 开发期自检：在屏幕中央展开闭环，几秒后自动退出。
    private func runDemo() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let frame = NSScreen.main?.visibleFrame ?? .zero
            RingController.shared.show(at: CGPoint(x: frame.midX, y: frame.midY))
        }
        if let index = CommandLine.arguments.firstIndex(of: "--dump"),
           CommandLine.arguments.indices.contains(index + 1) {
            let path = CommandLine.arguments[index + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                if let window = RingController.shared.debugWindow {
                    DevPreview.dumpWindow(window, to: path)
                    NSLog("OrbitOne: dumped ring window to \(path)")
                }
            }
        }
        if let index = CommandLine.arguments.firstIndex(of: "--demo-seconds"),
           CommandLine.arguments.indices.contains(index + 1),
           let seconds = Double(CommandLine.arguments[index + 1]) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                NSApp.terminate(nil)
            }
        }
    }
    #endif
}
