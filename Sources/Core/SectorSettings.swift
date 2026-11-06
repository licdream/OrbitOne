//
//  SectorSettings.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  扇区的个性化配置：把某个槽位固定到指定 App，或给它绑定一个全局快捷键。
//  以「槽位下标 → 配置」的稀疏字典存在 UserDefaults 里，
//  槽位没有配置时回落到「按名称排序的运行中应用」的动态填充。
//

import AppKit
import Carbon.HIToolbox

/// 一条全局快捷键（Carbon 表示 + 展示用的文案）
struct KeyShortcut: Codable, Equatable {
    var keyCode: UInt16
    /// Carbon 修饰键：cmdKey / optionKey / controlKey / shiftKey 的组合
    var carbonModifiers: UInt32
    /// 修饰键字形，例如 "⌃⌥"
    var modifierSymbols: String
    /// 主键的可读名，例如 "1" / "K" / "F5"
    var keyLabel: String
    /// 自定义显示名称（留空则用「修饰键 + 键名」）。显示在环的图标位与设置里。
    var customLabel: String?

    /// 录制时那个扇区里显示的应用。按下后直接打开它——
    /// 自动填充扇区的占用者会随运行中的应用变化，只按槽位下标解析会「漂移」到别的 App。
    var targetBundleID: String?

    /// 纯组合键文案，例如 "⌃⌥F5"
    var combinationDisplay: String { modifierSymbols + keyLabel }

    /// 展示用名称：优先自定义，否则用组合键
    var display: String {
        if let customLabel, !customLabel.trimmingCharacters(in: .whitespaces).isEmpty {
            return customLabel
        }
        return combinationDisplay
    }

    var isValid: Bool {
        // 只有修饰键不算有效快捷键；功能键可以单独注册（例如单按 F11）
        !keyLabel.isEmpty && (carbonModifiers != 0 || Self.isFunctionKey(keyCode))
    }

    /// 组合键是否相同（忽略目标应用）
    func hasSameCombination(as other: KeyShortcut) -> Bool {
        keyCode == other.keyCode && carbonModifiers == other.carbonModifiers
    }

    /// 不带修饰键的系统功能键（F1–F12）：动作由 macOS 处理，需要走 System Events
    var isBareSystemFunctionKey: Bool {
        carbonModifiers == 0 && Self.isSystemFunctionKey(keyCode)
    }

    /// 参与匹配的修饰键（只保留 Carbon 支持的四个）
    static let matchMask: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    /// 这条快捷键是否匹配一次按键事件。
    ///
    /// 方向键 / 功能键的事件里会带上 `.function`（fn）位，
    /// 而 Carbon 热键要求修饰键完全相等 —— 于是表现成「注册成功但永远不触发」。
    /// 比对前先把 fn、数字键盘等无关标志裁掉，并交给监听兜底路径使用。
    func matches(event: NSEvent) -> Bool {
        guard event.keyCode == keyCode else { return false }
        let flags = event.modifierFlags.intersection(Self.matchMask)
        return flags == Self.eventFlags(carbon: carbonModifiers)
    }

    static func eventFlags(carbon: UInt32) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if carbon & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if carbon & UInt32(optionKey) != 0 { flags.insert(.option) }
        if carbon & UInt32(controlKey) != 0 { flags.insert(.control) }
        if carbon & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        return flags
    }

    /// 功能键（F1–F20）可以不带修饰键直接注册
    static let functionKeyCodes: Set<UInt16> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, // F1–F12
        105, 107, 113, 106, 64, 79, 80, 90                     // F13–F20
    ]

    static func isFunctionKey(_ keyCode: UInt16) -> Bool {
        functionKeyCodes.contains(keyCode)
    }

    /// F1–F12 的虚拟键码，按顺序排列（设置界面按钮列表用）
    static let functionKeysF1ToF12: [UInt16] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111
    ]

    /// Carbon 修饰位 → 字形（⌃⌥⇧⌘）
    static func symbols(carbon: UInt32) -> String {
        var symbols = ""
        if carbon & UInt32(controlKey) != 0 { symbols += "⌃" }
        if carbon & UInt32(optionKey) != 0 { symbols += "⌥" }
        if carbon & UInt32(shiftKey) != 0 { symbols += "⇧" }
        if carbon & UInt32(cmdKey) != 0 { symbols += "⌘" }
        return symbols
    }

    /// F1–F12 是系统功能键（亮度 / 媒体 / 显示桌面），单按很容易被系统先吃掉
    static let systemFunctionKeyCodes: Set<UInt16> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111
    ]

    static func isSystemFunctionKey(_ keyCode: UInt16) -> Bool {
        systemFunctionKeyCodes.contains(keyCode)
    }
}

/// 扇区的动作类型：启动应用，或发送一条快捷键——二选一
enum SectorMode: String, Codable {
    case app
    case shortcut
}

/// 单个槽位的配置
struct SectorSetting: Codable, Equatable {
    var bundleID: String?
    var shortcut: KeyShortcut?
    /// 这个扇区是「启动应用」还是「发送快捷键」
    var mode: SectorMode

    init(bundleID: String? = nil, shortcut: KeyShortcut? = nil, mode: SectorMode = .app) {
        self.bundleID = bundleID
        self.shortcut = shortcut
        self.mode = mode
    }

    var isEmpty: Bool { bundleID == nil && shortcut == nil && mode == .app }

    // 旧配置没有 mode 字段：已经配了快捷键的，升级后按「快捷键」处理，避免行为突变
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try container.decodeIfPresent(String.self, forKey: .bundleID)
        shortcut = try container.decodeIfPresent(KeyShortcut.self, forKey: .shortcut)
        let stored = try container.decodeIfPresent(SectorMode.self, forKey: .mode)
        mode = stored ?? (shortcut != nil ? .shortcut : .app)
    }
}

final class SectorSettings {
    static let shared = SectorSettings()
    static let didChange = Notification.Name("OrbitOne.SectorSettingsDidChange")

    private let defaults = UserDefaults.standard
    private let storageKey = "sectorSettings"

    private(set) var settings: [Int: SectorSetting] = [:]

    private init() {
        load()
    }

    // MARK: - 读取

    func setting(at slot: Int) -> SectorSetting {
        settings[slot] ?? SectorSetting()
    }

    func pinnedBundleID(at slot: Int) -> String? {
        settings[slot]?.bundleID
    }

    func shortcut(at slot: Int) -> KeyShortcut? {
        settings[slot]?.shortcut
    }

    func mode(at slot: Int) -> SectorMode {
        settings[slot]?.mode ?? .app
    }

    func setMode(_ mode: SectorMode, at slot: Int) {
        mutate(slot) { $0.mode = mode }
    }

    /// 生效的快捷键：只有「快捷键」模式且配置有效才算数
    func activeShortcut(at slot: Int) -> KeyShortcut? {
        guard mode(at: slot) == .shortcut,
              let shortcut = settings[slot]?.shortcut,
              shortcut.isValid else { return nil }
        return shortcut
    }

    /// 「快捷键」模式下已配置的槽位
    var shortcutSlots: [Int] {
        settings.compactMap { slot, _ in
            activeShortcut(at: slot) != nil ? slot : nil
        }.sorted()
    }

    // MARK: - 写入

    func setPinnedBundleID(_ bundleID: String?, at slot: Int) {
        mutate(slot) { setting in
            setting.bundleID = bundleID
            // 快捷键的目标跟着扇区走：固定时同步，「恢复自动」时清掉旧快照，
            // 避免旧 App 在新应用退出后又被快捷键拉起来
            if setting.shortcut != nil {
                setting.shortcut?.targetBundleID = bundleID
            }
        }
    }

    func setShortcut(_ shortcut: KeyShortcut?, at slot: Int) {
        mutate(slot) { $0.shortcut = shortcut }
    }

    /// 某个快捷键是否已被别的槽位占用（只比组合键，目标应用不算）
    func slotUsingShortcut(_ shortcut: KeyShortcut, excluding slot: Int) -> Int? {
        for (otherSlot, setting) in settings
        where otherSlot != slot
            && setting.mode == .shortcut
            && setting.shortcut?.hasSameCombination(as: shortcut) == true {
            return otherSlot
        }
        return nil
    }

    private func mutate(_ slot: Int, _ body: (inout SectorSetting) -> Void) {
        var setting = settings[slot] ?? SectorSetting()
        body(&setting)
        if setting.isEmpty {
            settings.removeValue(forKey: slot)
        } else {
            settings[slot] = setting
        }
        save()
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    // MARK: - 持久化

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([String: SectorSetting].self, from: data)
        else { return }
        var result: [Int: SectorSetting] = [:]
        for (key, value) in decoded {
            if let slot = Int(key) {
                result[slot] = value
            }
        }
        settings = result
    }

    private func save() {
        let encoded = Dictionary(uniqueKeysWithValues: settings.map { (String($0.key), $0.value) })
        guard let data = try? JSONEncoder().encode(encoded) else { return }
        defaults.set(data, forKey: storageKey)
    }
}

// MARK: - 环上的快捷键标签

/// 环里「图标位」要显示的快捷键名称。开关关闭或该槽位没有快捷键时返回 nil。
enum SectorBadge {
    static func text(forSlot slot: Int) -> String? {
        guard slot >= 0 else { return nil }
        return SectorSettings.shared.activeShortcut(at: slot)?.display
    }
}

// MARK: - 键盘事件 → 快捷键

extension KeyShortcut {
    /// 从一次按键事件生成快捷键。
    /// - 按住修饰键时返回 nil；
    /// - 没有任何修饰键时只接受功能键（F1–F20），否则会抢走全系统的普通输入。
    static func from(event: NSEvent) -> KeyShortcut? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var carbon: UInt32 = 0
        var symbols = ""
        if flags.contains(.control) { carbon |= UInt32(controlKey); symbols += "⌃" }
        if flags.contains(.option) { carbon |= UInt32(optionKey); symbols += "⌥" }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey); symbols += "⇧" }
        if flags.contains(.command) { carbon |= UInt32(cmdKey); symbols += "⌘" }

        let label = keyLabel(for: event)
        guard !label.isEmpty else { return nil }

        guard carbon != 0 || isFunctionKey(event.keyCode) else { return nil }

        return KeyShortcut(
            keyCode: event.keyCode,
            carbonModifiers: carbon,
            modifierSymbols: symbols,
            keyLabel: label,
            targetBundleID: nil
        )
    }

    /// 录制时这个组合键是否合法（用于给「需要修饰键」的反馈）
    static func rejectsBareKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        return flags.isEmpty && !isFunctionKey(event.keyCode)
    }

    private static func keyLabel(for event: NSEvent) -> String {
        if let special = specialKeyLabels[event.keyCode] {
            return special
        }
        if let characters = event.charactersIgnoringModifiers, !characters.isEmpty {
            return characters.uppercased()
        }
        return ""
    }

    private static let specialKeyLabels: [UInt16: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16",
        64: "F17", 79: "F18", 80: "F19", 90: "F20"
    ]
}
