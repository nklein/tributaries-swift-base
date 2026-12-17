// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "tributaries-swift-base",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "SwiftBaseComponents", targets: ["SwiftBaseComponents"]),
        .executable(name: "swift-base", targets: ["SwiftBase"]),
    ],
    dependencies: [
        // The protocol: serving, registering, subscribing. It brings the generated
        // protocol code from the Buf Schema Registry, which
        // .swiftpm/configuration/registries.json tells SwiftPM how to find.
        .package(url: "https://github.com/nklein/tributaries-swift-kit.git", exact: "0.5.20261217"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.6.0"),
    ],
    targets: [
        // The components' logic: dots, trails, history, axes, and slices. No UI, no gRPC.
        .target(name: "SwiftBaseCore"),
        // The components: specs, models and sinks, and their views (macOS and iOS).
        .target(
            name: "SwiftBaseComponents",
            dependencies: [
                "SwiftBaseCore",
                .product(name: "TributariesKit", package: "tributaries-swift-kit"),
                .product(name: "TributariesUI", package: "tributaries-swift-kit"),
            ]
        ),
        // The standalone app: the command line, and a window per instance.
        .executableTarget(
            name: "SwiftBase",
            dependencies: [
                "SwiftBaseComponents",
                .product(name: "TributariesKit", package: "tributaries-swift-kit"),
                .product(name: "TributariesUI", package: "tributaries-swift-kit"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "Logging", package: "swift-log"),
            ]
        ),
        .testTarget(name: "SwiftBaseCoreTests", dependencies: ["SwiftBaseCore"]),
        .testTarget(
            name: "SwiftBaseComponentsTests",
            dependencies: [
                "SwiftBaseComponents", "SwiftBaseCore",
                .product(name: "TributariesKit", package: "tributaries-swift-kit"),
                .product(name: "TributariesUI", package: "tributaries-swift-kit"),
            ]
        ),
    ]
)
