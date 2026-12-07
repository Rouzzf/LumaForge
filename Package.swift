// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LumaForge",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "LumaCore", targets: ["LumaCore"]),
        .library(name: "LumaLocalization", targets: ["LumaLocalization"]),
        .library(name: "LumaRender", targets: ["LumaRender"]),
        .library(name: "LumaAudio", targets: ["LumaAudio"]),
        .library(name: "LumaVideo", targets: ["LumaVideo"]),
        .library(name: "LumaPlugins", targets: ["LumaPlugins"]),
        .library(name: "LumaAI", targets: ["LumaAI"]),
        .executable(name: "LumaForge", targets: ["LumaForge"])
    ],
    targets: [
        .target(
            name: "LumaCore",
            dependencies: []
        ),
        .target(
            name: "LumaLocalization",
            dependencies: [],
            resources: [
                .process("Resources")
            ]
        ),
        .target(
            name: "LumaRender",
            dependencies: ["LumaCore"]
        ),
        .target(
            name: "LumaAudio",
            dependencies: ["LumaCore"]
        ),
        .target(
            name: "LumaVideo",
            dependencies: ["LumaCore", "LumaRender", "LumaAudio"]
        ),
        .target(
            name: "LumaAI",
            dependencies: [
                "LumaCore",
                "LumaLocalization",
                "LumaRender",
                "LumaAudio",
                "LumaVideo"
            ]
        ),
        .target(
            name: "LumaPlugins",
            dependencies: [
                "LumaCore",
                "LumaRender",
                "LumaAudio",
                "LumaVideo",
                "LumaLocalization",
                "LumaAI"
            ]
        ),
        .executableTarget(
            name: "LumaForge",
            dependencies: [
                "LumaCore",
                "LumaLocalization",
                "LumaRender",
                "LumaAudio",
                "LumaVideo",
                "LumaPlugins",
                "LumaAI"
            ]
        ),
        .testTarget(
            name: "LumaForgeTests",
            dependencies: [
                "LumaCore",
                "LumaLocalization",
                "LumaRender",
                "LumaAudio",
                "LumaVideo",
                "LumaPlugins",
                "LumaAI"
            ]
        )
    ]
)
