import Foundation

/// JSON-RPC 2.0 error codes used by the server.
public enum JSONRPCErrorCode {
    public static let parseError: Int64 = -32700
    public static let invalidRequest: Int64 = -32600
    public static let methodNotFound: Int64 = -32601
    public static let invalidParams: Int64 = -32602
    public static let internalError: Int64 = -32603
}

/// A Model Context Protocol server over newline-delimited JSON-RPC 2.0 (stdio transport).
///
/// The server is transport-agnostic: `handle(line:)` takes one input line and returns the line to write
/// to stdout (or `nil` for notifications), so it can be unit-tested in-process.
/// It never touches the network and only reads/writes the library file given in `ToolContext`.
public final class MCPServer {
    public static let name = "discord-editor-mcp"
    public static let version = "0.2.0"
    /// Newest first. An unknown client version is answered with the newest one (MCP version negotiation).
    public static let supportedProtocolVersions = ["2025-03-26", "2024-11-05"]

    public let tools: DiscordEditorTools
    public private(set) var negotiatedProtocolVersion: String?
    public private(set) var clientInitialized = false

    public init(context: ToolContext) {
        self.tools = DiscordEditorTools(context: context)
    }

    // MARK: Line handling

    /// Handles one newline-delimited message. Returns a single-line JSON response, or `nil` when nothing
    /// must be written (notifications, client responses, blank lines).
    public func handle(line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let message: JSONValue
        do {
            message = try JSONValue.parse(trimmed)
        } catch {
            return Self.errorResponse(id: .null, code: JSONRPCErrorCode.parseError, message: "Parse error: invalid JSON").compactString()
        }
        if case .array(let batch) = message {
            guard !batch.isEmpty else {
                return Self.errorResponse(id: .null, code: JSONRPCErrorCode.invalidRequest, message: "Invalid Request: empty batch").compactString()
            }
            let responses = batch.compactMap(handle(message:))
            return responses.isEmpty ? nil : JSONValue.array(responses).compactString()
        }
        return handle(message: message)?.compactString()
    }

    /// Handles one decoded JSON-RPC message (request, notification or a stray client response).
    public func handle(message: JSONValue) -> JSONValue? {
        guard let object = message.objectValue else {
            return Self.errorResponse(id: .null, code: JSONRPCErrorCode.invalidRequest, message: "Invalid Request: a JSON-RPC message must be an object")
        }
        let hasID = object.keys.contains("id")
        let id = object["id"] ?? .null
        guard let method = object["method"]?.stringValue else {
            // A response sent by the client (we never send requests) or garbage without a method.
            if object["result"] != nil || object["error"] != nil { return nil }
            return hasID ? Self.errorResponse(id: id, code: JSONRPCErrorCode.invalidRequest, message: "Invalid Request: missing method") : nil
        }
        guard object["jsonrpc"]?.stringValue == "2.0" else {
            return hasID ? Self.errorResponse(id: id, code: JSONRPCErrorCode.invalidRequest, message: "Invalid Request: jsonrpc must be \"2.0\"") : nil
        }
        guard hasID else {
            handleNotification(method: method)
            return nil
        }
        switch id {
        case .string, .int, .double: break
        default:
            return Self.errorResponse(id: .null, code: JSONRPCErrorCode.invalidRequest, message: "Invalid Request: id must be a string or a number")
        }
        let params = object["params"]
        if let params, params.objectValue == nil, !params.isNull {
            return Self.errorResponse(id: id, code: JSONRPCErrorCode.invalidParams, message: "Invalid params: params must be an object")
        }
        do {
            return Self.resultResponse(id: id, result: try dispatch(method: method, params: params ?? .null))
        } catch let error as MCPInvalidParams {
            return Self.errorResponse(id: id, code: JSONRPCErrorCode.invalidParams, message: "Invalid params: \(error.message)")
        } catch let error as MethodNotFound {
            return Self.errorResponse(id: id, code: JSONRPCErrorCode.methodNotFound, message: "Method not found: \(error.method)")
        } catch {
            return Self.errorResponse(id: id, code: JSONRPCErrorCode.internalError, message: "Internal error: \(error)")
        }
    }

    private struct MethodNotFound: Error { var method: String }

    private func handleNotification(method: String) {
        if method == "notifications/initialized" { clientInitialized = true }
        // notifications/cancelled and any other notification: requests run synchronously, nothing to do.
    }

    private func dispatch(method: String, params: JSONValue) throws -> JSONValue {
        switch method {
        case "initialize":
            return initialize(params: params)
        case "ping":
            return .object([:])
        case "tools/list":
            return ["tools": .array(DiscordEditorTools.definitions)]
        case "tools/call":
            guard let name = params["name"]?.stringValue else {
                throw MCPInvalidParams("tools/call requires a string 'name'")
            }
            let outcome = try tools.call(name: name, arguments: params["arguments"])
            return Self.toolResult(outcome)
        default:
            throw MethodNotFound(method: method)
        }
    }

    private func initialize(params: JSONValue) -> JSONValue {
        let requested = params["protocolVersion"]?.stringValue
        let version = requested.flatMap { Self.supportedProtocolVersions.contains($0) ? $0 : nil } ?? Self.supportedProtocolVersions[0]
        negotiatedProtocolVersion = version
        return [
            "protocolVersion": .string(version),
            "capabilities": ["tools": .object([:])],
            "serverInfo": ["name": .string(Self.name), "version": .string(Self.version)],
            "instructions": .string(
                "Offline Discord Markdown tools backed by DiscordEditorCore. Offsets are UTF-16 code units (JavaScript String indices). "
                    + "Tool results are JSON text. library_* tools read/write the shared library.json (schemaVersion 1)."
            ),
        ]
    }

    // MARK: Response builders

    public static func toolResult(_ outcome: Result<JSONValue, MCPToolFailure>) -> JSONValue {
        switch outcome {
        case .success(let payload):
            return ["content": [["type": "text", "text": .string(payload.compactString())]], "isError": false]
        case .failure(let failure):
            return ["content": [["type": "text", "text": .string(failure.message)]], "isError": true]
        }
    }

    static func resultResponse(id: JSONValue, result: JSONValue) -> JSONValue {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    static func errorResponse(id: JSONValue, code: Int64, message: String) -> JSONValue {
        ["jsonrpc": "2.0", "id": id, "error": ["code": .int(code), "message": .string(message)]]
    }
}
