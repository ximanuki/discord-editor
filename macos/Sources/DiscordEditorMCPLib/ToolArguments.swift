import Foundation

/// The arguments cannot be interpreted at all (wrong type, missing required key, unknown key, value outside an enum,
/// malformed UUID / ISO 8601 / time zone, contradictory options). Reported as JSON-RPC error `-32602`.
public struct MCPInvalidParams: Error, Equatable, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
}

/// The arguments are well-formed but the operation cannot be carried out on this text / library
/// (target not found, offsets past the end, corrupted `library.json`, unknown entry id…).
/// Reported as a tool result with `isError: true` so the calling model can read it and retry.
public struct MCPToolFailure: Error, Equatable, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
}

/// Typed, strict access to a `tools/call` `arguments` object. `null` counts as "not given".
struct ToolArguments {
    let values: [String: JSONValue]

    init(_ raw: JSONValue?, allowed: Set<String>) throws {
        switch raw {
        case nil, .null?:
            values = [:]
        case .object(let object)?:
            let unknown = object.keys.filter { !allowed.contains($0) }.sorted()
            guard unknown.isEmpty else {
                throw MCPInvalidParams("unknown argument(s): \(unknown.joined(separator: ", ")); allowed: \(allowed.sorted().joined(separator: ", "))")
            }
            values = object.filter { !$0.value.isNull }
        case let other?:
            throw MCPInvalidParams("arguments must be an object, got \(other.typeName)")
        }
    }

    func has(_ key: String) -> Bool { values[key] != nil }

    func raw(_ key: String) -> JSONValue? { values[key] }

    func string(_ key: String) throws -> String? {
        guard let value = values[key] else { return nil }
        guard let string = value.stringValue else { throw MCPInvalidParams("'\(key)' must be a string, got \(value.typeName)") }
        return string
    }

    func requiredString(_ key: String) throws -> String {
        guard let string = try string(key) else { throw MCPInvalidParams("missing required argument '\(key)' (string)") }
        return string
    }

    func int(_ key: String) throws -> Int64? {
        guard let value = values[key] else { return nil }
        guard let int = value.int64Value else { throw MCPInvalidParams("'\(key)' must be an integer, got \(value.compactString())") }
        return int
    }

    func bool(_ key: String) throws -> Bool? {
        guard let value = values[key] else { return nil }
        guard let bool = value.boolValue else { throw MCPInvalidParams("'\(key)' must be a boolean, got \(value.typeName)") }
        return bool
    }

    func stringArray(_ key: String) throws -> [String]? {
        guard let value = values[key] else { return nil }
        guard let array = value.arrayValue else { throw MCPInvalidParams("'\(key)' must be an array of strings, got \(value.typeName)") }
        return try array.map { element in
            guard let string = element.stringValue else { throw MCPInvalidParams("'\(key)' must contain only strings") }
            return string
        }
    }

    func choice<T>(_ key: String, _ options: KeyValuePairs<String, T>) throws -> T? {
        guard let string = try string(key) else { return nil }
        guard let match = options.first(where: { $0.key == string }) else {
            throw MCPInvalidParams("'\(key)' must be one of: \(options.map(\.key).joined(separator: ", ")); got \"\(string)\"")
        }
        return match.value
    }

    func uuid(_ key: String) throws -> UUID? {
        guard let string = try string(key) else { return nil }
        guard let uuid = UUID(uuidString: string.trimmingCharacters(in: .whitespaces)) else {
            throw MCPInvalidParams("'\(key)' must be a UUID string, got \"\(string)\"")
        }
        return uuid
    }
}
