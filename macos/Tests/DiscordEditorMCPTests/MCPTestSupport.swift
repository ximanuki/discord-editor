import DiscordEditorCore
@testable import DiscordEditorMCPLib
import Foundation

/// 2026-12-07 21:00 JST — fixed clock so previews are deterministic.
let fixedNow = Date(timeIntervalSince1970: 1_796_644_800)
let tokyo = TimeZone(identifier: "Asia/Tokyo")!

func temporaryLibraryURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("DiscordEditorMCPTests-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("library.json")
}

func makeServer(libraryURL: URL = temporaryLibraryURL()) -> MCPServer {
    MCPServer(context: ToolContext(libraryURL: libraryURL, now: { fixedNow }, defaultTimeZone: tokyo))
}

extension MCPServer {
    /// Sends one request line and decodes the response line.
    func request(_ method: String, params: JSONValue? = nil, id: JSONValue = 1) -> JSONValue {
        var message: [String: JSONValue] = ["jsonrpc": "2.0", "id": id, "method": .string(method)]
        if let params { message["params"] = params }
        guard let line = handle(line: JSONValue.object(message).compactString()) else { return .null }
        return (try? JSONValue.parse(line)) ?? .null
    }

    /// Calls a tool and returns (payload decoded from the text content, isError, raw text).
    func callTool(_ name: String, _ arguments: JSONValue) -> (payload: JSONValue, isError: Bool, text: String, response: JSONValue) {
        let response = request("tools/call", params: ["name": .string(name), "arguments": arguments])
        let text = response["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        let isError = response["result"]?["isError"]?.boolValue ?? false
        return ((try? JSONValue.parse(text)) ?? .null, isError, text, response)
    }
}
