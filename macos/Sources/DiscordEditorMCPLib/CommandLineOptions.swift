import DiscordEditorCore
import Foundation

/// `DiscordEditorMCP [--library <path>] [--version] [--help]`
public struct CommandLineOptions: Equatable, Sendable {
    public enum Action: Equatable, Sendable { case serve, version, help }

    public static let libraryEnvironmentKey = "DISCORD_EDITOR_LIBRARY_PATH"

    public var action: Action
    public var libraryPath: String?

    public static let usage = """
    DiscordEditorMCP \(MCPServer.version) — offline MCP server (stdio) for Discord Editor

    USAGE:
      DiscordEditorMCP [--library <path>] [--version] [--help]

    OPTIONS:
      --library <path>  library.json to read/write. Resolution order:
                        --library > $\(libraryEnvironmentKey) > ~/Library/Application Support/DiscordEditor/library.json
      --version         Print the version and exit.
      --help            Print this help and exit.

    The server speaks newline-delimited JSON-RPC 2.0 on stdin/stdout (MCP protocol 2025-03-26 / 2024-11-05).
    Diagnostics go to stderr only. No network access.
    """

    public init(action: Action = .serve, libraryPath: String? = nil) {
        self.action = action
        self.libraryPath = libraryPath
    }

    public struct ParseError: Error, Equatable, Sendable { public var message: String }

    public static func parse(_ arguments: [String]) throws -> CommandLineOptions {
        var options = CommandLineOptions()
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--help", "-h":
                options.action = .help
            case "--version", "-V":
                if options.action != .help { options.action = .version }
            case "--library":
                guard index + 1 < arguments.count, !arguments[index + 1].isEmpty else {
                    throw ParseError(message: "--library needs a path")
                }
                options.libraryPath = arguments[index + 1]
                index += 1
            default:
                if argument.hasPrefix("--library=") {
                    let value = String(argument.dropFirst("--library=".count))
                    guard !value.isEmpty else { throw ParseError(message: "--library needs a path") }
                    options.libraryPath = value
                } else {
                    throw ParseError(message: "unknown argument: \(argument)")
                }
            }
            index += 1
        }
        return options
    }

    /// `--library` ＞ `DISCORD_EDITOR_LIBRARY_PATH` ＞ `LibraryStore.defaultURL()`. `~` is expanded.
    public func resolvedLibraryURL(environment: [String: String], currentDirectory: String = FileManager.default.currentDirectoryPath) -> URL {
        let candidate = libraryPath ?? environment[Self.libraryEnvironmentKey].flatMap { $0.isEmpty ? nil : $0 }
        guard let candidate else { return LibraryStore.defaultURL() }
        let expanded = (candidate as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded).standardizedFileURL }
        return URL(fileURLWithPath: currentDirectory).appendingPathComponent(expanded).standardizedFileURL
    }
}
