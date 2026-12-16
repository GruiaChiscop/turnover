// swift-tools-version: 6.2
// SPDX-License-Identifier: GPL-3.0-or-later
// A developer's test app, apart from TurnOver's own package: nothing here ships. See README.md.
import PackageDescription

let package = Package(
    name: "AccessibilityLab",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "AccessibilityLab", swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
