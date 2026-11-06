// swift-tools-version: 5.9
//
// Package.swift
// OrbitOne
//
// Created by lichang. Co-authored by DeepSeek.
//
// 用 Xcode 直接打开这个文件即可获得完整的开发/调试体验；
// 或者用 `swift build -c release` 产出可执行文件（不含 .app 包裹）。
//

import PackageDescription

let package = Package(
    name: "OrbitOne",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "OrbitOne", targets: ["OrbitOne"])
    ],
    targets: [
        .executableTarget(
            name: "OrbitOne",
            path: "Sources"
        )
    ]
)
