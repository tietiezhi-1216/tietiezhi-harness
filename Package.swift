// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "TietiezhiHarness",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "TietiezhiHarnessCore",
            targets: ["TietiezhiHarnessCore"]
        ),
        .executable(
            name: "TietiezhiHarness",
            targets: ["TietiezhiHarness"]
        ),
    ],
    targets: [
        .target(
            name: "TietiezhiHarnessCore",
            path: "Sources/TietiezhiHarnessCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
        .executableTarget(
            name: "TietiezhiHarness",
            dependencies: ["TietiezhiHarnessCore"],
            path: "Sources/TietiezhiHarness"
        ),
        .testTarget(
            name: "TietiezhiHarnessTests",
            dependencies: ["TietiezhiHarnessCore"],
            path: "Tests/TietiezhiHarnessTests"
        ),
    ]
)
