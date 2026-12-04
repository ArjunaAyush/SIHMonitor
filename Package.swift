// swift-tools-version: 6.0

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
            dependencies: ["SIHMonitorCore"]
        ),
        .testTarget(
            name: "SIHMonitorCoreTests",
            dependencies: ["SIHMonitorCore"]
        )
    ]
)
