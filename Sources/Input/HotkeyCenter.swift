//
//  HotkeyCenter.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//
//  全局「长按修饰键」检测。
//
//  这里刻意**不用 CGEventTap**：active tap（.defaultTap）会抢先吃掉按键，
//  导致同一进程注册的 Carbon 全局热键（扇区快捷键）收不到事件。
//  改为 NSEvent 的全局/本地监听：被动、不可吞事件，只依赖辅助功能权限，
//  也不再需要「输入监控」。
//

import AppKit
import CoreGraphics

private func orbitModifierCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let center = Unmanaged<HotkeyCenter>.fromOpaque(refcon).takeUnretainedValue()
    if type == .flagsChanged {
        center.handleTapEvent(event)
    }
    return Unmanaged.passUnretained(event)
}

final class HotkeyCenter {
    static let shared = HotkeyCenter()

    /// 开发期：打印所有经过监听的按键，用来判断「事件没到」还是「热键没匹配」
    static var traceKeys: Bool {
        #if DEV_TOOLS
        CommandLine.arguments.contains("--trace-keys")
        #else
        false
        #endif
    }

    /// 设置里录制触发键时置 true：按住组合不该真的把环呼出来
    var isSuspended = false

    /// 「再次按下关闭」模式：松开后已置位，等下一次按下把环关掉
    private var armedForClose = false

    /// 关闭之后的短暂屏蔽：避免同一次按键流又把环重新长按展开
    private var suppressUntil: CFAbsoluteTime = 0

    /// 环被其他方式关闭（esc / 点击 / 切换应用）时调用，避免下次按下触发键被当成「关闭」
    func cancelArmedClose() {
        armedForClose = false
    }

    /// 长按达到阈值：在鼠标位置展开闭环
    var onTrigger: ((CGPoint) -> Void)?
    /// 长按后松开：激活当前选中项
    var onTriggerRelease: (() -> Void)?

    private var modifierTap: CFMachPort?
    private var modifierSource: CFRunLoopSource?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var isHeld = false
    private var didFire = false
    private var otherKeyDuringHold = false
    /// 长按计时令牌：任何需要取消长按的动作都让它自增
    private var holdToken = 0
    /// 双按窗口令牌
    private var armToken = 0
    private var pressStartedAt: CFTimeInterval = 0
    /// 已识别一次「快按」，正在等第二次按下
    private var isArmedForSecondPress = false
    private var armedAt: CFTimeInterval = 0
    /// 当前这次按下是不是「双击模式里的第二下」
    private var pressWasArmedSecond = false

    /// 第一次按下最长持续时间（超过就不算「快按」）
    private let doubleTapMaxPress: CFTimeInterval = 0.30
    /// 松开到第二次按下之间允许的最大间隔
    private let doubleTapMaxGap: CFTimeInterval = 0.38

    private init() {}

    var isRunning: Bool { modifierTap != nil }

    /// 上一次 start() 是否成功建立监听
    private(set) var lastStartSucceeded = false

    @discardableResult
    func start() -> Bool {
        guard modifierTap == nil else { return true }

        guard Accessibility.isTrusted else {
            lastStartSucceeded = false
            NSLog("OrbitOne: 未授权辅助功能，无法监听按键")
            return false
        }

        // 修饰键用 active tap：active tap 才能保证一定收得到，而它只订阅 flagsChanged，
        // 不碰 keyDown —— keyDown 一旦被 tap 订阅，Carbon 全局热键就再也匹配不上。
        let mask = 1 << CGEventType.flagsChanged.rawValue
        var tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: orbitModifierCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        if tap == nil {
            tap = CGEvent.tapCreate(
                tap: .cghidEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: CGEventMask(mask),
                callback: orbitModifierCallback,
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            )
        }

        if let tap {
            modifierTap = tap
            modifierSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            if let modifierSource {
                CFRunLoopAddSource(CFRunLoopGetMain(), modifierSource, .commonModes)
            }
            CGEvent.tapEnable(tap: tap, enable: true)
        }

        // 普通按键走 NSEvent 监听：被动、不吞事件，用来给 Carbon 匹配不上的组合做兜底
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            self?.process(event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            self?.process(event)
            return event
        }

        lastStartSucceeded = tap != nil
        NSLog(
            "OrbitOne: 事件监听已启动（修饰键 tap=%@，按键监听=%@）",
            tap != nil ? "on" : "off",
            globalMonitor != nil ? "on" : "off"
        )
        return lastStartSucceeded
    }

    func stop() {
        if let modifierTap {
            CGEvent.tapEnable(tap: modifierTap, enable: false)
        }
        if let modifierSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), modifierSource, .commonModes)
        }
        modifierTap = nil
        modifierSource = nil
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        isHeld = false
        didFire = false
        holdToken += 1
        armToken += 1
    }

    // MARK: - 事件

    /// tap 回调（只有 flagsChanged）
    /// 供事件 tap 回调与自检使用
    func handleTapEvent(_ event: CGEvent) {
        guard !isSuspended else { return }
        if Self.traceKeys {
            NSLog("OrbitOne: flagsChanged flags=%llu", event.flags.rawValue)
        }
        handleFlags(event.flags)
    }

    func process(_ event: NSEvent) {
        guard CFAbsoluteTimeGetCurrent() >= suppressUntil else { return }
        switch event.type {
        case .keyDown:
            if Self.traceKeys {
                NSLog("OrbitOne: keyDown code=%d flags=%llu", event.keyCode, event.modifierFlags.rawValue)
            }
            // Carbon 热键匹配不上时（方向键等），由监听兜底
            ShortcutRegistry.shared.handleMonitoredKey(event)

            // 组合键带普通键：按键按下才开始计时（修饰键在 handleFlags 里只负责「就绪」）
            if let triggerCode = Settings.shared.triggerKeyCode {
                guard !event.isARepeat,
                      event.keyCode == triggerCode,
                      modifiersMatch(event),
                      !isHeld else { return }
                beginHold()
                return
            }

            // 纯修饰键模式：按住期间按了别的键 → 取消（避免影响正常快捷键）
            if isHeld && !didFire {
                otherKeyDuringHold = true
                holdToken += 1
            }
        case .keyUp:
            guard let triggerCode = Settings.shared.triggerKeyCode,
                  event.keyCode == triggerCode else { return }
            releaseHold()
        default:
            break
        }
    }

    /// 事件的修饰键是否与触发键完全相等
    private func modifiersMatch(_ event: NSEvent) -> Bool {
        let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
            .intersection(TriggerModifier.modifierMask)
        return flags == Settings.shared.triggerFlags
    }

    /// 组合键带普通键时的开始：修饰键已就绪，按键按下即计时
    private func beginHold() {
        isHeld = true
        didFire = false
        otherKeyDuringHold = false
        pressWasArmedSecond = false
        pressStartedAt = CFAbsoluteTimeGetCurrent()
        armHold()
    }

    /// 结束按住状态；已触发过就按「关闭方式」决定是否立刻关闭
    private func releaseHold() {
        guard isHeld else { return }
        isHeld = false
        holdToken += 1
        guard didFire else { return }
        finishHold()
    }

    /// 长按已经触发过，现在松手了
    private func finishHold() {
        didFire = false
        pressWasArmedSecond = false

        guard Settings.shared.ringCloseBehavior == .pressAgain else {
            onTriggerRelease?()
            return
        }

        // 保持展开，等下一次按下触发键
        armedForClose = true
        NSLog("OrbitOne: 松开后保持展开，再次按下触发键关闭")
    }

    private func handleFlags(_ flags: CGEventFlags) {
        // 触发键可能是单个修饰键，也可能是组合（⌃⌥ 之类），统一按位掩码比对
        let trigger = Settings.shared.triggerFlags
        guard !trigger.isEmpty else { return }
        let pressed = flags.contains(trigger)
        let now = CFAbsoluteTimeGetCurrent()
        guard now >= suppressUntil else { return }
        // 自定义组合不支持「快按两次并按住」，这里已是实际生效值
        let doubleMode = Settings.shared.effectiveDoublePress

        if pressed {
            // 「再次按下关闭」：这一次按下只负责关掉已经展开的环
            if armedForClose, Settings.shared.ringCloseBehavior == .pressAgain {
                armedForClose = false
                isHeld = false
                didFire = false
                holdToken += 1
                suppressUntil = now + 0.4
                NSLog("OrbitOne: 再次按下触发键 → 关闭")
                onTriggerRelease?()
                return
            }

            // 带普通键的组合：计时从按键按下开始，修饰键按下只是「就绪」
            guard Settings.shared.triggerKeyCode == nil else { return }
            guard !isHeld else { return }
            // 修饰键必须与触发键**完全相等**：多按一个不算，少按一个也不算
            let modifiers = flags.intersection(TriggerModifier.modifierMask)
            guard modifiers == trigger else { return }

            isHeld = true
            didFire = false
            otherKeyDuringHold = false
            pressStartedAt = now

            if doubleMode {
                // 只有「刚快按过一次」且在窗口内，这一下才被当作触发开始
                if isArmedForSecondPress, now - armedAt <= doubleTapMaxGap {
                    isArmedForSecondPress = false
                    armToken += 1
                    pressWasArmedSecond = true
                    armHold()
                } else {
                    pressWasArmedSecond = false
                }
            } else {
                pressWasArmedSecond = false
                armHold()
            }
        } else {
            guard isHeld else { return }
            // 带普通键的组合：先松开修饰键也算结束
            if Settings.shared.triggerKeyCode != nil {
                releaseHold()
                return
            }
            let heldDuration = now - pressStartedAt
            isHeld = false
            holdToken += 1

            if didFire {
                finishHold()
                return
            }

            guard doubleMode else { return }

            // 第二次按下如果没按住（很快松开），不再重新武装，避免三连击也触发
            if pressWasArmedSecond {
                pressWasArmedSecond = false
                isArmedForSecondPress = false
                return
            }

            // 第一次按下：必须够快，且期间没按别的键，才算一次「快按」
            if heldDuration <= doubleTapMaxPress, !otherKeyDuringHold {
                isArmedForSecondPress = true
                armedAt = now
                armToken += 1
                let token = armToken
                DispatchQueue.main.asyncAfter(deadline: .now() + doubleTapMaxGap) { [weak self] in
                    guard let self, self.armToken == token else { return }
                    self.isArmedForSecondPress = false
                }
            } else {
                isArmedForSecondPress = false
            }
        }
    }

    /// 开始计长按：达到阈值才真正展开
    private func armHold() {
        holdToken += 1
        let token = holdToken
        let threshold = Settings.shared.longPressThreshold / 1000

        DispatchQueue.main.asyncAfter(deadline: .now() + threshold) { [weak self] in
            guard let self, self.isHeld, !self.otherKeyDuringHold, self.holdToken == token else { return }
            self.didFire = true
            NSLog(
                "OrbitOne: 触发（%@ %@）",
                Settings.shared.effectiveDoublePress ? "双击按住" : "长按",
                Settings.shared.triggerSymbol
            )
            self.onTrigger?(NSEvent.mouseLocation)
        }
    }
}
