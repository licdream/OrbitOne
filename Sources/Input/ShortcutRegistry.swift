//
//  ShortcutRegistry.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  把「扇区配置里的快捷键」注册成系统级热键，并在配置变化时重建。
//  触发时按当时的扇区组合解析目标应用——所以换 App 不需要重新注册。
//

import AppKit

final class ShortcutRegistry {
    static let shared = ShortcutRegistry()

    /// 是否把扇区快捷键注册成系统级热键（按下直接启动应用）。
    /// 当前的产品行为是：快捷键只作为扇区上的提示，环展开时按下选中对应格子，
    /// 不在任何地方全局启动应用。需要恢复「按下即打开」时把这里改成 true。
    let launchesApp = false

    private var observer: NSObjectProtocol?
    private var settingsObserver: NSObjectProtocol?

    private init() {}

    func start() {
        reload()
        observer = NotificationCenter.default.addObserver(
            forName: SectorSettings.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reload()
        }
        // 开关状态、快捷键名称变化都要重建（名称影响环上图标，不影响注册，但统一处理更省心）
        settingsObserver = NotificationCenter.default.addObserver(
            forName: Settings.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reload()
        }
    }

    func reload() {
        GlobalHotKeyCenter.shared.unregisterAll()

        guard launchesApp else {
            NSLog("OrbitOne: 扇区快捷键仅作提示，不注册全局热键")
            return
        }

        let sectors = SectorSettings.shared
        NSLog("OrbitOne: 重建扇区快捷键，共 %d 个槽位 %@",
              sectors.shortcutSlots.count, "\(sectors.shortcutSlots)")
        for slot in sectors.shortcutSlots {
            guard let shortcut = sectors.shortcut(at: slot) else { continue }
            let ok = GlobalHotKeyCenter.shared.register(id: UInt32(slot + 1), shortcut: shortcut) { [weak self] in
                self?.activate(slot: slot)
            }
            if !ok {
                NSLog("OrbitOne: 槽位 %d 的 %@ 注册失败（可能被系统或其他应用占用）", slot, shortcut.display)
            }
        }
    }

    /// 按键监听兜底：Carbon 热键匹配不上的组合（典型是方向键带的 fn 位）走这里。
    /// 返回 true 表示这条按键已被某个扇区快捷键消费。
    @discardableResult
    func handleMonitoredKey(_ event: NSEvent) -> Bool {
        guard launchesApp else { return false }
        // 不带修饰键的功能键（例如单按 F11）也要能命中，所以这里不按修饰键提前排除
        guard event.type == .keyDown, !event.isARepeat else { return false }

        let sectors = SectorSettings.shared
        for slot in sectors.shortcutSlots {
            guard let shortcut = sectors.shortcut(at: slot), shortcut.matches(event: event) else { continue }
            NSLog("OrbitOne: 快捷键（监听兜底）激活槽位 %d", slot)
            activate(slot: slot)
            return true
        }
        return false
    }

    /// 同一次按键可能被 Carbon 与监听同时命中，这里做一次去重
    private var lastActivation: (slot: Int, at: CFTimeInterval) = (-1, 0)

    private func activate(slot: Int) {
        let now = CFAbsoluteTimeGetCurrent()
        if lastActivation.slot == slot, now - lastActivation.at < 0.3 {
            NSLog("OrbitOne: 忽略重复触发（槽位 %d）", slot)
            return
        }
        lastActivation = (slot, now)

        guard let shortcut = SectorSettings.shared.shortcut(at: slot) else { return }
        // 目标解析优先级：扇区固定的 App → 录制时的 App → 环上对应槽位的当前占用者。
        // 前两者与运行中的应用列表无关，快捷键不会「漂移」到别的应用。
        let sectors = SectorSettings.shared
        let bundleID = sectors.pinnedBundleID(at: slot) ?? shortcut.targetBundleID

        let target: RingItem?
        if let bundleID {
            target = AppCatalog.item(bundleID: bundleID, slot: slot)
        } else {
            let items = RingComposer.items(maxItems: Settings.shared.maxItems)
            target = items.first { $0.slot == slot } ?? (items.indices.contains(slot) ? items[slot] : nil)
        }

        guard let target else {
            NSLog("OrbitOne: 快捷键命中槽位 %d，但该槽位没有可用应用", slot)
            return
        }
        Settings.shared.lastActivatedBundleID = target.id
        NSLog("OrbitOne: 快捷键激活槽位 %d → %@", slot, target.name)
        AppCatalog.activate(target)
    }
}
