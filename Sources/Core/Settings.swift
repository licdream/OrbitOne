//
//  Settings.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//

import AppKit
import CoreGraphics

/// 触发键（长按呼出）。除四个单键外，还支持任意修饰键组合。
enum TriggerModifier: String, CaseIterable {
    case option
    case control
    case command
    case shift
    /// 自定义组合：具体修饰键存在 `Settings.customTriggerFlags`
    case custom

    var flag: CGEventFlags {
        switch self {
        case .option: return .maskAlternate
        case .control: return .maskControl
        case .command: return .maskCommand
        case .shift: return .maskShift
        case .custom: return []
        }
    }

    var symbol: String {
        switch self {
        case .option: return "⌥"
        case .control: return "⌃"
        case .command: return "⌘"
        case .shift: return "⇧"
        case .custom: return L10n.t("组合键", "combo")
        }
    }

    var displayName: String {
        switch self {
        case .option: return L10n.t("Option ⌥", "Option ⌥")
        case .control: return L10n.t("Control ⌃", "Control ⌃")
        case .command: return L10n.t("Command ⌘", "Command ⌘")
        case .shift: return L10n.t("Shift ⇧", "Shift ⇧")
        case .custom: return L10n.t("自定义组合…", "Custom combo…")
        }
    }

    /// 自定义组合只支持单次长按：双击判定依赖「同一个键的快按/再按」，
    /// 组合键松开是逐个释放的，语义会含糊，所以直接不支持。
    var supportsDoublePress: Bool { self != .custom }

    /// 参与判定的修饰键集合
    static let modifierMask: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]

    /// 同一套修饰键的 NSEvent 表示（录制控件用）
    static let matchFlags: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    /// 设置界面里的四个开关，顺序固定为 ⌃ ⌥ ⇧ ⌘
    static let modifierChoices: [(symbol: String, flag: CGEventFlags)] = [
        ("⌃", .maskControl),
        ("⌥", .maskAlternate),
        ("⇧", .maskShift),
        ("⌘", .maskCommand)
    ]

    /// 自定义组合的初始值：⌃⌥，与系统快捷键冲突的概率低
    static let defaultCustomFlags: CGEventFlags = [.maskControl, .maskAlternate]

    /// 修饰键集合转符号串，例如 ⌃⌥
    static func symbols(for flags: CGEventFlags) -> String {
        var text = ""
        for choice in modifierChoices where flags.contains(choice.flag) {
            text += choice.symbol
        }
        return text
    }
}

/// 环的关闭方式
enum RingCloseBehavior: String, CaseIterable {
    /// 松开触发键就关闭（默认）
    case onRelease
    /// 松开后保持展开，再次按下触发键才关闭
    case pressAgain

    var displayName: String {
        switch self {
        case .onRelease: return L10n.t("松开触发键", "On release")
        case .pressAgain: return L10n.t("再次按下触发键", "Press again")
        }
    }
}

/// 用户偏好。写入 UserDefaults，变更时广播通知，各组件按需重算缓存。
final class Settings {
    static let shared = Settings()
    static let didChange = Notification.Name("OrbitOne.SettingsDidChange")

    private let defaults = UserDefaults.standard

    private enum Key {
        static let trigger = "triggerModifier"
        static let maxItems = "maxItems"
        static let outerRadius = "outerRadius"
        static let innerRadius = "innerRadius"
        /// 旧版本的唯一尺寸键，只用于迁移
        static let legacyMidRadius = "midRadius"
        static let launchAtLogin = "launchAtLogin"
        static let lastActivated = "lastActivatedBundleID"
        static let hasSeenHint = "hasSeenPermissionHint"
        static let doublePress = "requiresDoublePress"
        static let customTrigger = "customTriggerFlags"
        static let customTriggerKey = "customTriggerKeyCode"
        static let customTriggerKeyLabel = "customTriggerKeyLabel"
        static let ringCloseBehavior = "ringCloseBehavior"
        static let longPressThreshold = "longPressThreshold"
    }

    /// 长按触发键
    var triggerModifier: TriggerModifier {
        didSet {
            defaults.set(triggerModifier.rawValue, forKey: Key.trigger)
            broadcast()
        }
    }

    /// 自定义组合用到的修饰键（仅 `triggerModifier == .custom` 时参与判定）
    var customTriggerFlags: CGEventFlags = TriggerModifier.defaultCustomFlags {
        didSet {
            // 空组合会让「任意按键」都算触发，必须挡住
            guard !customTriggerFlags.intersection(TriggerModifier.modifierMask).isEmpty else {
                customTriggerFlags = TriggerModifier.defaultCustomFlags
                return
            }
            defaults.set(Int(customTriggerFlags.rawValue), forKey: Key.customTrigger)
            broadcast()
        }
    }

    /// 自定义组合里的普通按键（nil = 纯修饰键组合）
    private(set) var customTriggerKeyCode: UInt16?

    /// 该按键的显示名（"K" / "F5" / "Space"），与 keyCode 一起存，避免反查
    private(set) var customTriggerKeyLabel: String?

    /// 写入自定义组合。修饰键必填，普通键可选。
    func setCustomTrigger(flags: CGEventFlags, keyCode: UInt16?, keyLabel: String?) {
        customTriggerKeyCode = keyCode
        customTriggerKeyLabel = keyLabel
        defaults.set(keyCode.map { Int($0) } ?? -1, forKey: Key.customTriggerKey)
        defaults.set(keyLabel, forKey: Key.customTriggerKeyLabel)
        // 赋值本身会触发 didSet，里面负责校验与广播
        customTriggerFlags = flags
    }

    /// 当前触发键里的普通按键（仅自定义模式生效）
    var triggerKeyCode: UInt16? {
        triggerModifier == .custom ? customTriggerKeyCode : nil
    }

    /// 当前实际生效的触发修饰键
    var triggerFlags: CGEventFlags {
        triggerModifier == .custom ? customTriggerFlags : triggerModifier.flag
    }

    /// 触发键的符号串，例如 ⌃⌥ / ⌃⌥K
    var triggerSymbol: String {
        guard triggerModifier == .custom else { return triggerModifier.symbol }
        var text = TriggerModifier.symbols(for: customTriggerFlags)
        if let label = customTriggerKeyLabel { text += label }
        return text
    }

    /// 双击模式是否可用
    var supportsDoublePress: Bool { triggerModifier.supportsDoublePress }

    /// 实际生效的双击模式：自定义组合永远按单次长按处理
    var effectiveDoublePress: Bool { requiresDoublePress && supportsDoublePress }

    /// 闭环中最多显示的应用数量
    var maxItems: Int {
        didSet {
            maxItems = min(max(maxItems, 6), 18)
            defaults.set(maxItems, forKey: Key.maxItems)
            broadcast()
        }
    }

    private var storedOuterRadius: CGFloat
    private var storedInnerRadius: CGFloat

    /// 圆环外半径（设置界面按直径呈现）
    var outerRadius: CGFloat {
        get { storedOuterRadius }
        set { normalize(outer: newValue, inner: storedInnerRadius, movedOuter: true) }
    }

    /// 圆环内半径（洞的半径）
    var innerRadius: CGFloat {
        get { storedInnerRadius }
        set { normalize(outer: storedOuterRadius, inner: newValue, movedOuter: false) }
    }

    /// 环壁厚度（派生值）
    var ringThickness: CGFloat { storedOuterRadius - storedInnerRadius }

    /// 两个半径互相约束：任何一边越界都推另一边，保证壁厚不小于下限。
    private func normalize(outer: CGFloat, inner: CGFloat, movedOuter: Bool) {
        var o = min(max(outer, RingSizer.minOuterRadius), RingSizer.maxOuterRadius)
        var i = min(max(inner, RingSizer.minInnerRadius), RingSizer.maxInnerRadius)

        if i > o - RingSizer.minThickness {
            if movedOuter {
                // 拖外径：壁厚不足时向内收内径
                i = max(RingSizer.minInnerRadius, o - RingSizer.minThickness)
            } else {
                // 拖内径：壁厚不足时向外推外径
                o = min(RingSizer.maxOuterRadius, i + RingSizer.minThickness)
                i = min(i, o - RingSizer.minThickness)
            }
        }

        guard o != storedOuterRadius || i != storedInnerRadius else { return }
        storedOuterRadius = o
        storedInnerRadius = i
        persistRingSize()
        broadcast()
    }

    private func persistRingSize() {
        defaults.set(Double(storedOuterRadius), forKey: Key.outerRadius)
        defaults.set(Double(storedInnerRadius), forKey: Key.innerRadius)
    }

    /// true = 快按两次并按住第二次；false = 单次长按
    var requiresDoublePress: Bool {
        didSet {
            defaults.set(requiresDoublePress, forKey: Key.doublePress)
            broadcast()
        }
    }

    /// 环的关闭方式
    var ringCloseBehavior: RingCloseBehavior {
        didSet {
            defaults.set(ringCloseBehavior.rawValue, forKey: Key.ringCloseBehavior)
            broadcast()
        }
    }

    /// 长按阈值的可调范围（毫秒）
    static let minThreshold: Double = 60
    static let maxThreshold: Double = 400
    /// 长按阈值的默认值，「恢复」按钮回到这里
    static let defaultThreshold: Double = 170

    /// 长按阈值（毫秒）：按住多久才算触发。越小越灵敏，也越容易误触。
    var longPressThreshold: Double = Settings.defaultThreshold {
        didSet {
            longPressThreshold = min(max(longPressThreshold, Self.minThreshold), Self.maxThreshold)
            defaults.set(longPressThreshold, forKey: Key.longPressThreshold)
            broadcast()
        }
    }

    /// 用于菜单/提示的统一文案
    var triggerDescription: String {
        let symbol = triggerSymbol
        return effectiveDoublePress
            ? L10n.t("双击 \(symbol) 并按住", "double-tap \(symbol) and hold")
            : L10n.t("长按 \(symbol)", "hold \(symbol)")
    }

    /// 上一次通过闭环激活的应用，下次展开时优先选中
    var lastActivatedBundleID: String? {
        get { defaults.string(forKey: Key.lastActivated) }
        set { defaults.set(newValue, forKey: Key.lastActivated) }
    }

    var hasSeenPermissionHint: Bool {
        get { defaults.bool(forKey: Key.hasSeenHint) }
        set { defaults.set(newValue, forKey: Key.hasSeenHint) }
    }

    private init() {
        let raw = defaults.string(forKey: Key.trigger) ?? TriggerModifier.option.rawValue
        triggerModifier = TriggerModifier(rawValue: raw) ?? .option

        if let stored = defaults.object(forKey: Key.customTrigger) as? Int {
            customTriggerFlags = CGEventFlags(rawValue: UInt64(stored))
        }
        if let raw = defaults.object(forKey: Key.customTriggerKey) as? Int, raw >= 0 {
            customTriggerKeyCode = UInt16(raw)
            customTriggerKeyLabel = defaults.string(forKey: Key.customTriggerKeyLabel)
        }

        let items = defaults.integer(forKey: Key.maxItems)
        maxItems = items == 0 ? 12 : min(max(items, 6), 18)

        var outer = RingSizer.defaultOuterRadius
        var inner = RingSizer.defaultInnerRadius

        let savedOuter = defaults.double(forKey: Key.outerRadius)
        let savedInner = defaults.double(forKey: Key.innerRadius)
        let legacyMid = defaults.double(forKey: Key.legacyMidRadius)

        if savedOuter > 0, savedInner > 0 {
            outer = CGFloat(savedOuter)
            inner = CGFloat(savedInner)
        } else if legacyMid > 0 {
            // 老配置只存了中径：用旧的比例还原成内/外半径，视觉不变
            let thickness = RingSizer.legacyThickness(forMidRadius: CGFloat(legacyMid))
            outer = CGFloat(legacyMid) + thickness / 2
            inner = CGFloat(legacyMid) - thickness / 2
        }

        outer = min(max(outer, RingSizer.minOuterRadius), RingSizer.maxOuterRadius)
        inner = min(
            max(inner, RingSizer.minInnerRadius),
            min(RingSizer.maxInnerRadius, outer - RingSizer.minThickness)
        )

        storedOuterRadius = outer
        storedInnerRadius = inner

        // 迁移结果要立刻落盘，之后就不再依赖旧键
        if savedOuter <= 0 || savedInner <= 0 {
            defaults.set(Double(outer), forKey: Key.outerRadius)
            defaults.set(Double(inner), forKey: Key.innerRadius)
        }

        requiresDoublePress = defaults.bool(forKey: Key.doublePress)
        let close = defaults.string(forKey: Key.ringCloseBehavior) ?? RingCloseBehavior.onRelease.rawValue
        ringCloseBehavior = RingCloseBehavior(rawValue: close) ?? .onRelease

        let threshold = defaults.double(forKey: Key.longPressThreshold)
        longPressThreshold = threshold > 0
            ? min(max(threshold, Self.minThreshold), Self.maxThreshold)
            : Self.defaultThreshold
    }

    private func broadcast() {
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}

// MARK: - 可访问性权限

enum Accessibility {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    @discardableResult
    static func requestIfNeeded() -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func openSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        if let url { NSWorkspace.shared.open(url) }
    }
}
