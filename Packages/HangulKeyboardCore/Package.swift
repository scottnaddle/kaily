// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HangulKeyboardCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "HangulKeyboardCore",
            targets: ["HangulKeyboardCore"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/Meapri/libhangul-swift", branch: "main")
    ],
    targets: [
        .target(
            name: "HangulKeyboardCore",
            dependencies: [
                .product(name: "LibHangul", package: "libhangul-swift")
            ]
        ),
        .testTarget(
            name: "HangulKeyboardCoreTests",
            dependencies: ["HangulKeyboardCore"]
        )
    ]
)
