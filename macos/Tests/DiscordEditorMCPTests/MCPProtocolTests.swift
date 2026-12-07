import DiscordEditorCore
@testable import DiscordEditorMCPLib
import Foundation
import Testing

@Suite("MCP JSON-RPC protocol")
struct MCPProtocolTests {
    @Test func initializeNegotiatesBothSupportedVersions() {
        for version in ["2025-03-26", "2024-11-05"] {
            let response = makeServer().request("initialize", params: ["protocolVersion": .string(version), "capabilities": [:], "clientInfo": ["name": "t", "version": "1"]])
            #expect(response["result"]?["protocolVersion"] == .string(version))
            #expect(response["result"]?["capabilities"] == ["tools": [:]])
            #expect(response["result"]?["serverInfo"] == ["name": "discord-editor-mcp", "version": "0.2.0"])
            #expect(response["jsonrpc"] == "2.0")
            #expect(response["id"] == 1)
        }
    }

    @Test func unknownProtocolVersionFallsBackToNewest() {
        let response = makeServer().request("initialize", params: ["protocolVersion": "1999-01-01"])
        #expect(response["result"]?["protocolVersion"] == "2025-03-26")
    }

    @Test func notificationsProduceNoOutput() {
        let server = makeServer()
        #expect(server.handle(line: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        #expect(server.clientInitialized)
        #expect(server.handle(line: #"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":3}}"#) == nil)
        // Even an unknown method gets no reply when it is a notification.
        #expect(server.handle(line: #"{"jsonrpc":"2.0","method":"does/not/exist"}"#) == nil)
        #expect(server.handle(line: "   ") == nil)
    }

    @Test func pingReturnsEmptyObject() {
        let response = makeServer().request("ping", id: "abc")
        #expect(response["result"] == [:])
        #expect(response["id"] == "abc")
    }

    @Test func malformedJSONIsParseError() {
        let line = makeServer().handle(line: "{not json")
        let response = try? JSONValue.parse(line ?? "")
        #expect(response?["error"]?["code"] == .int(-32700))
        #expect(response?["id"] == .null)
    }

    @Test func unknownMethodIsMethodNotFound() {
        #expect(makeServer().request("resources/list")["error"]?["code"] == .int(-32601))
    }

    @Test func invalidRequestsAreRejected() throws {
        let server = makeServer()
        let missingVersion = try JSONValue.parse(server.handle(line: #"{"id":1,"method":"ping"}"#) ?? "")
        #expect(missingVersion["error"]?["code"] == .int(-32600))
        let nullID = try JSONValue.parse(server.handle(line: #"{"jsonrpc":"2.0","id":null,"method":"ping"}"#) ?? "")
        #expect(nullID["error"]?["code"] == .int(-32600))
        let scalar = try JSONValue.parse(server.handle(line: "42") ?? "")
        #expect(scalar["error"]?["code"] == .int(-32600))
        // A response from the client is ignored.
        #expect(server.handle(line: #"{"jsonrpc":"2.0","id":9,"result":{}}"#) == nil)
    }

    @Test func batchRequestsReturnAnArrayWithoutNotifications() throws {
        let line = makeServer().handle(line: #"[{"jsonrpc":"2.0","id":1,"method":"ping"},{"jsonrpc":"2.0","method":"notifications/initialized"},{"jsonrpc":"2.0","id":2,"method":"x"}]"#)
        let responses = try #require(try JSONValue.parse(line ?? "").arrayValue)
        #expect(responses.count == 2)
        #expect(responses[0]["result"] == [:])
        #expect(responses[1]["error"]?["code"] == .int(-32601))
    }

    @Test func responsesAreSingleLines() {
        let server = makeServer()
        let line = server.handle(line: ##"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"parse_markdown","arguments":{"text":"# 見出し\n本文\n```ansi\n\u001b[31m赤\u001b[0m\n```"}}}"##)
        #expect(line != nil)
        #expect(line?.contains("\n") == false)
    }

    @Test func toolsListHasSevenStrictSchemas() throws {
        let tools = try #require(makeServer().request("tools/list")["result"]?["tools"]?.arrayValue)
        #expect(tools.compactMap { $0["name"]?.stringValue } == DiscordEditorTools.toolNames)
        #expect(tools.count == 7)
        for tool in tools {
            #expect(tool["description"]?.stringValue?.isEmpty == false)
            #expect(tool["inputSchema"]?["type"] == "object")
            #expect(tool["inputSchema"]?["additionalProperties"] == false)
        }
        let format = try #require(tools.first { $0["name"] == "format_selection" })
        #expect(format["inputSchema"]?["required"] == ["text", "command"])
        #expect(format["inputSchema"]?["properties"]?["command"]?["enum"]?.arrayValue?.count == 18)
    }

    @Test func invalidToolParamsAreMinus32602() {
        let server = makeServer()
        #expect(server.request("tools/call", params: ["arguments": [:]])["error"]?["code"] == .int(-32602))
        #expect(server.request("tools/call", params: ["name": "nope", "arguments": [:]])["error"]?["code"] == .int(-32602))
        #expect(server.callTool("format_selection", ["text": 1, "command": "bold"]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("format_selection", ["text": "a"]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("format_selection", ["text": "a", "command": "blink"]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("format_selection", ["text": "a", "command": "bold", "typo": true]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("format_selection", ["text": "abc", "command": "bold", "start": 2, "end": 1]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("library_delete", ["id": "not-a-uuid"]).response["error"]?["code"] == .int(-32602))
        #expect(server.request("tools/call", params: "x")["error"]?["code"] == .int(-32602))
    }

    @Test func jsonValueKeepsBooleansIntegersAndDoublesApart() throws {
        let value = try JSONValue.parse(#"{"b":true,"i":1797076800,"d":1.5,"z":0,"n":null,"s":"\u001b[31m"}"#)
        #expect(value["b"] == .bool(true))
        #expect(value["i"] == .int(1_797_076_800))
        #expect(value["d"] == .double(1.5))
        #expect(value["z"] == .int(0))
        #expect(value["n"] == .null)
        #expect(value["s"]?.stringValue?.unicodeScalars.first == "\u{1B}")
        #expect(JSONValue.double(3.0).int64Value == 3)
        #expect(JSONValue.double(3.5).int64Value == nil)
    }
}

@Suite("MCP command line")
struct MCPCommandLineTests {
    @Test func parsesOptions() throws {
        #expect(try CommandLineOptions.parse([]) == CommandLineOptions())
        #expect(try CommandLineOptions.parse(["--library", "/tmp/a.json"]).libraryPath == "/tmp/a.json")
        #expect(try CommandLineOptions.parse(["--library=/tmp/b.json"]).libraryPath == "/tmp/b.json")
        #expect(try CommandLineOptions.parse(["--version"]).action == .version)
        #expect(try CommandLineOptions.parse(["--version", "--help"]).action == .help)
        #expect(throws: CommandLineOptions.ParseError.self) { try CommandLineOptions.parse(["--library"]) }
        #expect(throws: CommandLineOptions.ParseError.self) { try CommandLineOptions.parse(["--bogus"]) }
    }

    @Test func libraryPathResolutionOrder() {
        let env = [CommandLineOptions.libraryEnvironmentKey: "/env/library.json"]
        #expect(CommandLineOptions(libraryPath: "/flag/library.json").resolvedLibraryURL(environment: env).path == "/flag/library.json")
        #expect(CommandLineOptions().resolvedLibraryURL(environment: env).path == "/env/library.json")
        #expect(CommandLineOptions().resolvedLibraryURL(environment: [:]) == LibraryStore.defaultURL())
        #expect(CommandLineOptions().resolvedLibraryURL(environment: [CommandLineOptions.libraryEnvironmentKey: ""]) == LibraryStore.defaultURL())
        #expect(CommandLineOptions(libraryPath: "rel/l.json").resolvedLibraryURL(environment: [:], currentDirectory: "/work").path == "/work/rel/l.json")
    }
}
