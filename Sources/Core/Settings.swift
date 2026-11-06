//
//  Settings.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//

import AppKit
import CoreGraphics

/// 触发键（长按呼出）
enum TriggerModifier: String, CaseIterable {
    case option
    case control
    case command
    case shift

    var flag: CGEventFlags {
        switch self {
        case .option: return .maskAlternate
        case .control: return .maskControl
        case .command: return .maskCommand
        case .shift: return .maskShift
        }
    }

    var symbol: String {
        switch self {
        case .option: return "⌥"
        case .control: return "⌃"
        case .command: return "⌘"
        case .shift: return "⇧"
        }
    }

    var displayName: String {
        switch self {
        case .option: return L10n.t("Option ⌥", "Option ⌥")
        case .control: return L10n.t("Control ⌃", "Control ⌃")
        case .command: return L10n.t("Command ⌘", "Command ⌘")
        case .shift: return L10n.t("Shift ⇧", "Shift ⇧")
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
    }

    /// 长按触发键
    var triggerModifier: TriggerModifier {
        didSet {
            defaults.set(triggerModifier.rawValue, forKey: Key.trigger)
            broadcast()
        }
    }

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

    /// 长按阈值（毫秒）
    var longPressThreshold: Double = 170

    /// 用于菜单/提示的统一文案
    var triggerDescription: String {
        let symbol = triggerModifier.symbol
        return requiresDoublePress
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
