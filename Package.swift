// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "AssetKit",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "AssetKit",
            targets: ["AssetKit"]
        ),
        .executable(
            name: "xactool",
            targets: ["xactool"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/tayloraswift/swift-png", from: "4.5.0"),
        .package(url: "https://github.com/swiftlang/swift-subprocess", from: "1.0.3"),
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
        .package(url: "https://github.com/xtool-org/xtool-rs-libs", .upToNextMinor(from: "0.3.0")),
    ],
    targets: [
        .target(
            name: "CLZFSE",
            path: "Sources/CLZFSE",
            exclude: ["LICENSE", "UPSTREAM.md"],
            publicHeadersPath: "include"
        ),
        .target(
            name: "AssetKit",
            dependencies: [
                .product(name: "PNG", package: "swift-png"),
                .product(name: "XToolRaster", package: "xtool-rs-libs"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                "CLZFSE",
            ]
        ),
        .executableTarget(
            name: "xactool",
            dependencies: ["AssetKit"]
        ),
        .testTarget(
            name: "AssetKitTests",
            dependencies: [
                "AssetKit",
                "CLZFSE",
                .product(name: "Subprocess", package: "swift-subprocess"),
            ],
            resources: [
                .copy("Fixtures"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
