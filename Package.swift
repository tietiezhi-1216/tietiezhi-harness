// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "TietiezhiHarness",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "TietiezhiHarness", targets: ["TietiezhiHarness"]),
    ],
    targets: [
        .executableTarget(
            name: "TietiezhiHarness",
            path: "Sources/TietiezhiHarness",
            resources: [
                .copy("Resources/Sounds"),
            ]
        ),
    ]
)
