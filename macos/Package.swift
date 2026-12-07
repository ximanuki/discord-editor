// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DiscordEditor",
    defaultLocalization: "ja",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DiscordEditorCore", targets: ["DiscordEditorCore"]),
        .executable(name: "DiscordEditorApp", targets: ["DiscordEditorApp"]),
        .library(name: "DiscordEditorMCPLib", targets: ["DiscordEditorMCPLib"]),
        .executable(name: "DiscordEditorMCP", targets: ["DiscordEditorMCP"]),
    ],
    targets: [
        .target(
            name: "DiscordEditorCore",
            swiftSettings: [.enableUpcomingFeature("ExistentialAny")]
        ),
        .executableTarget(
            name: "DiscordEditorApp",
            dependencies: ["DiscordEditorCore"],
            swiftSettings: [.enableUpcomingFeature("ExistentialAny")]
        ),
        .testTarget(
            name: "DiscordEditorCoreTests",
            dependencies: ["DiscordEditorCore"]
        ),
        // Local stdio MCP server. Separate from the GUI target: it links only DiscordEditorCore.
        .target(
            name: "DiscordEditorMCPLib",
            dependencies: ["DiscordEditorCore"],
            swiftSettings: [.enableUpcomingFeature("ExistentialAny")]
        ),
        .executableTarget(
            name: "DiscordEditorMCP",
            dependencies: ["DiscordEditorMCPLib"],
            swiftSettings: [.enableUpcomingFeature("ExistentialAny")]
        ),
        .testTarget(
            name: "DiscordEditorMCPTests",
            dependencies: ["DiscordEditorMCPLib", "DiscordEditorCore"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
