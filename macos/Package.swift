// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DiscordEditor",
    defaultLocalization: "ja",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DiscordEditorCore", targets: ["DiscordEditorCore"]),
        .executable(name: "DiscordEditorApp", targets: ["DiscordEditorApp"]),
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
    ],
    swiftLanguageModes: [.v6]
)
