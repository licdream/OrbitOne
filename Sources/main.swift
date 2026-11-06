//
//  main.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//

import AppKit

let arguments = CommandLine.arguments

// 开发期：离屏渲染 / 性能基准
if let index = arguments.firstIndex(of: "--render") {
    let path = arguments.indices.contains(index + 1) ? arguments[index + 1] : "/tmp/orbitone-ring.png"
    var count = 12
    if arguments.indices.contains(index + 2), let value = Int(arguments[index + 2]) {
        count = value
    }
    DevPreview.render(path: path, count: count, dark: arguments.contains("--dark"))
    exit(0)
}

if arguments.contains("--bench") {
    DevPreview.bench()
    exit(0)
}

if let index = arguments.firstIndex(of: "--hotkey-test") {
    let code = arguments.indices.contains(index + 1) ? (UInt16(arguments[index + 1]) ?? 25) : 25
    let rawModifiers = arguments.indices.contains(index + 2) ? arguments[index + 2] : "ctrl+opt"
    guard let mods = HotKeySelfTest.parseModifiers(rawModifiers) else {
        print("修饰键写法要像 ctrl+opt / cmd / shift+ctrl")
        exit(2)
    }
    let application = NSApplication.shared
    let delegate = HotKeyTestDelegate(keyCode: code, carbonModifiers: mods)
    application.delegate = delegate
    application.setActivationPolicy(.prohibited)
    application.run()
    exit(0)
}

if let index = arguments.firstIndex(of: "--post-key") {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let code = arguments.indices.contains(index + 1) ? (UInt16(arguments[index + 1]) ?? 25) : 25
    let rawModifiers = arguments.indices.contains(index + 2) ? arguments[index + 2] : "ctrl+opt"
    guard let mods = HotKeySelfTest.parseModifiers(rawModifiers) else { exit(2) }
    print("发送 \(rawModifiers) + keyCode \(code)")
    HotKeySelfTest.post(keyCode: code, flags: HotKeySelfTest.eventFlags(from: mods))
    RunLoop.main.run(until: Date().addingTimeInterval(1.2))
    exit(0)
}

if let index = arguments.firstIndex(of: "--post-key") {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let code = arguments.indices.contains(index + 1) ? (UInt16(arguments[index + 1]) ?? 25) : 25
    let rawModifiers = arguments.indices.contains(index + 2) ? arguments[index + 2] : "ctrl+opt"
    guard let mods = HotKeySelfTest.parseModifiers(rawModifiers) else { exit(2) }
    print("发送 \(rawModifiers) + keyCode \(code)")
    HotKeySelfTest.post(keyCode: code, flags: HotKeySelfTest.eventFlags(from: mods))
    RunLoop.main.run(until: Date().addingTimeInterval(1.2))
    exit(0)
}

if let index = arguments.firstIndex(of: "--post-flags") {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let raw = arguments.indices.contains(index + 1) ? arguments[index + 1] : "cmd"
    guard let mods = HotKeySelfTest.parseModifiers(raw) else { exit(2) }
    let flags = HotKeySelfTest.eventFlags(from: mods)
    let hold = arguments.indices.contains(index + 2) ? (Double(arguments[index + 2]) ?? 0.9) : 0.9
    let source = CGEventSource(stateID: .hidSystemState)
    let modifierKeyCode = HotKeySelfTest.modifierKeyCode(for: mods)
    let down = CGEvent(keyboardEventSource: source, virtualKey: modifierKeyCode, keyDown: true)
    down?.type = .flagsChanged
    down?.flags = flags
    down?.post(tap: .cghidEventTap)
    print("按住 \(raw) \(hold)s")
    RunLoop.main.run(until: Date().addingTimeInterval(hold))
    let up = CGEvent(keyboardEventSource: source, virtualKey: modifierKeyCode, keyDown: false)
    up?.type = .flagsChanged
    up?.flags = []
    up?.post(tap: .cghidEventTap)
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    exit(0)
}

if let index = arguments.firstIndex(of: "--post-flags") {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let raw = arguments.indices.contains(index + 1) ? arguments[index + 1] : "cmd"
    guard let mods = HotKeySelfTest.parseModifiers(raw) else { exit(2) }
    let flags = HotKeySelfTest.eventFlags(from: mods)
    let hold = arguments.indices.contains(index + 2) ? (Double(arguments[index + 2]) ?? 0.9) : 0.9
    let source = CGEventSource(stateID: .hidSystemState)
    let modifierKeyCode = HotKeySelfTest.modifierKeyCode(for: mods)
    let down = CGEvent(keyboardEventSource: source, virtualKey: modifierKeyCode, keyDown: true)
    down?.type = .flagsChanged
    down?.flags = flags
    down?.post(tap: .cghidEventTap)
    print("按住 \(raw) \(hold)s")
    RunLoop.main.run(until: Date().addingTimeInterval(hold))
    let up = CGEvent(keyboardEventSource: source, virtualKey: modifierKeyCode, keyDown: false)
    up?.type = .flagsChanged
    up?.flags = []
    up?.post(tap: .cghidEventTap)
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    exit(0)
}

if let index = arguments.firstIndex(of: "--post-double") {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let raw = arguments.indices.contains(index + 1) ? arguments[index + 1] : "cmd"
    guard let mods = HotKeySelfTest.parseModifiers(raw) else { exit(2) }
    HotKeySelfTest.postDoubleTap(
        flags: HotKeySelfTest.eventFlags(from: mods),
        modifierKeyCode: HotKeySelfTest.modifierKeyCode(for: mods)
    )
    RunLoop.main.run(until: Date().addingTimeInterval(1.2))
    exit(0)
}

if arguments.contains("--doctor") {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    Diagnostics.run()
    exit(0)
}

let application = NSApplication.shared
let appDelegate = AppDelegate()
application.delegate = appDelegate
application.setActivationPolicy(.accessory)
application.run()
