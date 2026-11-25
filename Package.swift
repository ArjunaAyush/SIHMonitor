// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "SIHMonitor",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "SIHMonitorCore",
            targets: ["SIHMonitorCore"]
        ),
        .executable(
            name: "SIHMonitorApp",
            targets: ["SIHMonitorApp"]
        )
    ],
    targets: [
        .target(
            name: "SIHMonitorCore"
        ),
        .executableTarget(
            name: "SIHMonitorApp",
            dependencies: ["SIHMonitorCore"],
            swiftSettings: [
                .defaultIsolation(MainActor.self)
            ]
        ),
        .testTarget(
            name: "SIHMonitorCoreTests",
            dependencies: ["SIHMonitorCore"]
        )
    ]
)
