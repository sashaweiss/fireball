// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "FireballServer",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FireballCore", targets: ["FireballCore"]),
        .executable(name: "fireball", targets: ["fireball"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.102.0"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0"),
    ],
    targets: [
        .target(
            name: "FireballCore",
            dependencies: [
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOHTTP1", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
            ],
            resources: [.embedInCode("public")],
            plugins: ["EmbedText"],
        ),
        .executableTarget(name: "embed-text"),
        .plugin(
            name: "EmbedText",
            capability: .buildTool(),
            dependencies: ["embed-text"],
        ),
        .executableTarget(name: "version-generator"),
        .plugin(
            name: "VersionPlugin",
            capability: .buildTool(),
            dependencies: ["version-generator"],
        ),
        .executableTarget(
            name: "fireball",
            dependencies: [
                "FireballCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            plugins: ["VersionPlugin"],
        ),
        .testTarget(
            name: "FireballCoreTests",
            dependencies: ["FireballCore"],
            resources: [.copy("Fixtures")],
        ),
    ],
)
