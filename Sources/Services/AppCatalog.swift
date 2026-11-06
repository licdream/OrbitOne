//
//  AppCatalog.swift
//  OrbitOne
//
//  Created by lichang on 2026/11/4.
//  Co-authored by DeepSeek.
//

import AppKit

/// 闭环中的一格。
/// `app` 为 nil 表示这是一个「固定扇区」：应用当前没在运行，点它会启动。
struct RingItem {
    let id: String
    let name: String
    let app: NSRunningApplication?
    let bundleURL: URL?
    /// 这个格子来自 SectorSettings 里的哪个槽位；-1 表示不在环上
    var slot: Int = -1

    var isRunning: Bool {
        guard let app else { return false }
        return !app.isTerminated
    }
}

enum AppCatalog {
    /// 正在运行的普通应用（有 UI、非自身），按名称排序
    static func runningApps() -> [NSRunningApplication] {
        let ownBundleID = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { app in
                app.activationPolicy == .regular
                    && !app.isTerminated
                    && app.bundleIdentifier != ownBundleID
            }
            .sorted { lhs, rhs in
                let l = lhs.localizedName ?? ""
                let r = rhs.localizedName ?? ""
                return l.localizedStandardCompare(r) == .orderedAscending
            }
    }

    /// 用 bundle id 解析出一个 RingItem（运行中优先，否则按路径构造）
    static func item(bundleID: String, slot: Int = -1) -> RingItem? {
        if let running = runningApps().first(where: { $0.bundleIdentifier == bundleID }) {
            return RingItem(
                id: bundleID,
                name: running.localizedName ?? bundleID,
                app: running,
                bundleURL: running.bundleURL,
                slot: slot
            )
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        let name = FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
        return RingItem(id: bundleID, name: name, app: nil, bundleURL: url, slot: slot)
    }

    /// 预热点：启动后把图标抓进缓存，避免首次展开时走 XPC
    static func prewarm() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            for app in runningApps() {
                _ = app.icon
            }
        }
    }

    static func activate(_ item: RingItem) {
        if let app = item.app, !app.isTerminated {
            if app.isHidden { app.unhide() }
            if #available(macOS 14.0, *) {
                _ = app.activate(options: [.activateAllWindows])
            } else {
                _ = app.activate(options: [.activateIgnoringOtherApps, .activateAllWindows])
            }
            return
        }
        guard let url = item.bundleURL else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration, completionHandler: nil)
    }
}

// MARK: - 槽位组合

/// 把「用户固定的扇区配置」和「当前运行的应用」合成一圈。
/// 预览与真实展开共用这一个函数，所以所见即所得。
enum RingComposer {
    static func items(maxItems: Int, sectors: SectorSettings = .shared) -> [RingItem] {
        guard maxItems > 0 else { return [] }

        var result: [RingItem] = []
        var usedBundleIDs = Set<String>()

        // 先按槽位顺序放固定扇区
        var pending: [Int: RingItem] = [:]
        for slot in 0..<maxItems {
            guard let bundleID = sectors.pinnedBundleID(at: slot) else { continue }
            if let item = AppCatalog.item(bundleID: bundleID, slot: slot) {
                pending[slot] = item
                usedBundleIDs.insert(bundleID)
            }
        }

        let dynamic = AppCatalog.runningApps().filter { app in
            guard let bundleID = app.bundleIdentifier else { return false }
            return !usedBundleIDs.contains(bundleID)
        }
        var dynamicIndex = 0

        for slot in 0..<maxItems {
            if let pinned = pending[slot] {
                result.append(pinned)
                continue
            }
            guard dynamicIndex < dynamic.count else { continue }
            let app = dynamic[dynamicIndex]
            dynamicIndex += 1
            result.append(
                RingItem(
                    id: app.bundleIdentifier ?? app.bundleURL?.path ?? String(app.processIdentifier),
                    name: app.localizedName ?? "Unknown",
                    app: app,
                    bundleURL: app.bundleURL,
                    slot: slot
                )
            )
        }

        return result
    }
}
