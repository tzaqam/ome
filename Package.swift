// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Ome",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "OmeCore", targets: ["OmeCore"]),
        .executable(name: "ome-dev", targets: ["OmeDev"]),
        .executable(name: "OmeShim", targets: ["OmeShim"]),
        .executable(name: "OmeMenuBar", targets: ["OmeMenuBar"]),
        .library(name: "OmeUI", targets: ["OmeUI"]),
        .library(name: "OmeAgent", targets: ["OmeAgent"]),
        .library(name: "OmeShimKit", targets: ["OmeShimKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.9.6"),
    ],
    targets: [
        .target(
            name: "OmeCore",
            resources: [.copy("Resources/scrcpy-server")]
        ),
        .target(
            name: "OmeUI",
            dependencies: ["OmeCore"]
        ),
        .executableTarget(
            name: "OmeDev",
            dependencies: ["OmeCore", "OmeUI"]
        ),
        .target(
            name: "OmeShimKit",
            dependencies: ["OmeCore", "OmeUI"]
        ),
        .executableTarget(
            name: "OmeShim",
            dependencies: ["OmeShimKit"]
        ),
        .target(
            name: "OmeAgent",
            dependencies: ["OmeCore", "OmeUI", .product(name: "Sparkle", package: "Sparkle")]
        ),
        .executableTarget(
            name: "OmeMenuBar",
            dependencies: ["OmeAgent"]
        ),
        .testTarget(
            name: "OmeCoreTests",
            dependencies: ["OmeCore"],
            resources: [.process("Fixtures")]
        ),
    ]
)
