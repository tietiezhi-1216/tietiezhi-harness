// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "TietiezhiHarness",
    platforms: [
        .macOS(.v26),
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
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.99.6"),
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
            dependencies: [
                "TietiezhiHarnessCore",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ],
            path: "Sources/TietiezhiHarness",
            resources: [
                .copy("Resources/VendorLogos"),
                .copy("Resources/Brand"),
                .copy("Resources/AgentAvatars"),
                .copy("Resources/MaterialFolderIcons"),
            ]
        ),
        .testTarget(
            name: "TietiezhiHarnessTests",
            dependencies: ["TietiezhiHarnessCore"],
            path: "Tests/TietiezhiHarnessTests"
        ),
    ]
)
