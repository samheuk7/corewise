// swift-tools-version: 6.0
//
// Test-only package. Corewise.app and corewised are still built by build.sh (swiftc, no SwiftPM).
// This manifest compiles the hardware-free decision logic straight from Sources/Shared so it can be
// unit-tested with `swift test`, without SMC access, root or a real fan.
//
// To put another file under test, add it to `coreSources` below. It must not touch SMC/CSMC
// and may only depend on files already listed here.

import PackageDescription

let coreSources = [
    "Model.swift",
    "Machine.swift",
    "Policy.swift",
    "ChargePolicy.swift",
    "FanControl.swift",
    "DaemonNotice.swift",
    "Translation.swift",
]

let package = Package(
    name: "CorewiseCore",
    platforms: [.macOS(.v15)],
    targets: [
        .target(
            name: "CorewiseCore",
            path: "Sources/Shared",
            sources: coreSources,
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Internet monitor: used only by the app, never compiled into the root daemon.
        .target(
            name: "CorewiseInternet",
            path: "Sources/Internet",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Cleanup and maintenance tools: used only by the app, never compiled into the root daemon.
        .target(
            name: "CorewiseCleanup",
            path: "Sources/Cleanup",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "CorewiseCleanupTests",
            dependencies: ["CorewiseCleanup"],
            path: "Tests/CorewiseCleanupTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "CorewiseInternetTests",
            dependencies: ["CorewiseInternet"],
            path: "Tests/CorewiseInternetTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "CorewiseCoreTests",
            dependencies: ["CorewiseCore"],
            path: "Tests/CorewiseCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
