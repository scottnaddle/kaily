// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HAIlyMacCore",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "HAIlyMacCore",
            targets: ["HAIlyMacCore"]
        )
    ],
    dependencies: [
        .package(path: "../HangulKeyboardCore")
    ],
    targets: [
        .target(
            name: "HAIlyMacCore",
            dependencies: ["HangulKeyboardCore"]
        ),
        .testTarget(
            name: "HAIlyMacCoreTests",
            dependencies: ["HAIlyMacCore"]
        )
    ]
)
