//
//  GlobalHotKeyCenter.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  槽位快捷键用 Carbon 的 RegisterEventHotKey 注册。
//  相比 CGEventTap：不需要辅助功能权限、不会被安全输入拦截、系统层面分发，开销可忽略。
//

import AppKit
import Carbon.HIToolbox

final class GlobalHotKeyCenter {
    static let shared = GlobalHotKeyCenter()

    private var registrations: [UInt32: EventHotKeyRef] = [:]
    private var actions: [UInt32: () -> Void] = [:]
    private var handler: EventHandlerRef?

    private init() {}

    /// 注册一个全局快捷键。`id` 由调用方保证唯一。
    @discardableResult
    func register(id: UInt32, shortcut: KeyShortcut, action: @escaping () -> Void) -> Bool {
        installHandlerIfNeeded()
        unregister(id: id)

        let hotKeyID = EventHotKeyID(signature: OSType(0x4F_52_42_31), id: id) // 'ORB1'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode),
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else {
            NSLog(
                "OrbitOne: 注册快捷键失败 id=%u code=%u mods=%u status=%d",
                id, shortcut.keyCode, shortcut.carbonModifiers, status
            )
            return false
        }
        NSLog(
            "OrbitOne: 注册快捷键 id=%u code=%u mods=%u",
            id, shortcut.keyCode, shortcut.carbonModifiers
        )

        registrations[id] = ref
        actions[id] = action
        return true
    }

    func isRegistered(id: UInt32) -> Bool {
        registrations[id] != nil
    }

    func unregister(id: UInt32) {
        if let ref = registrations.removeValue(forKey: id) {
            UnregisterEventHotKey(ref)
        }
        actions.removeValue(forKey: id)
    }

    func unregisterAll() {
        for (_, ref) in registrations {
            UnregisterEventHotKey(ref)
        }
        registrations.removeAll()
        actions.removeAll()
    }

    // MARK: - Carbon 事件

    /// 供 C 回调使用
    fileprivate func fire(id: UInt32) {
        actions[id]?()
    }

    private func installHandlerIfNeeded() {
        guard handler == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let pointer = Unmanaged.passUnretained(self).toOpaque()

        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else {
                    NSLog("OrbitOne: 读取热键 ID 失败 status=%d", status)
                    return OSStatus(eventNotHandledErr)
                }
                let center = Unmanaged<GlobalHotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    center.fire(id: hotKeyID.id)
                }
                return noErr
            },
            1,
            &eventType,
            pointer,
            &handler
        )
        NSLog("OrbitOne: 安装热键事件处理器 status=%d", handlerStatus)
    }
}
