import DiscordEditorCore
import Foundation

/// Everything a tool needs from the outside world. Injected so tests never touch the real library or clock.
public struct ToolContext: Sendable {
    public var libraryURL: URL
    public var now: @Sendable () -> Date
    public var defaultTimeZone: TimeZone

    public init(libraryURL: URL, now: @escaping @Sendable () -> Date = { Date() }, defaultTimeZone: TimeZone = .current) {
        self.libraryURL = libraryURL
        self.now = now
        self.defaultTimeZone = defaultTimeZone
    }
}

/// The seven MCP tools. Each one is a thin adapter over `DiscordEditorCore`; no formatting logic lives here.
public struct DiscordEditorTools: Sendable {
    public let context: ToolContext

    public init(context: ToolContext) {
        self.context = context
    }

    /// Runs a tool. Throws `MCPInvalidParams` (→ JSON-RPC -32602) for unusable arguments or an unknown tool;
    /// returns `.failure` (→ `isError: true`) when the operation itself cannot be done.
    public func call(name: String, arguments: JSONValue?) throws -> Result<JSONValue, MCPToolFailure> {
        do {
            let payload: JSONValue
            switch name {
            case "format_selection": payload = try formatSelection(arguments)
            case "apply_ansi_color": payload = try applyANSIColor(arguments)
            case "format_timestamp": payload = try formatTimestamp(arguments)
            case "parse_markdown": payload = try parseMarkdown(arguments)
            case "library_list": payload = try libraryList(arguments)
            case "library_save": payload = try librarySave(arguments)
            case "library_delete": payload = try libraryDelete(arguments)
            default: throw MCPInvalidParams("unknown tool '\(name)'; available: \(Self.toolNames.joined(separator: ", "))")
            }
            return .success(payload)
        } catch let failure as MCPToolFailure {
            return .failure(failure)
        }
    }

    // MARK: format_selection

    private static let selectionKeys: Set<String> = ["start", "end", "target", "occurrence"]

    func formatSelection(_ raw: JSONValue?) throws -> JSONValue {
        let args = try ToolArguments(raw, allowed: Self.selectionKeys.union(["text", "command", "url", "label"]))
        let text = try args.requiredString("text")
        guard let commandName = try args.string("command") else { throw MCPInvalidParams("missing required argument 'command' (string)") }
        guard Self.formatCommands.contains(commandName) else {
            throw MCPInvalidParams("'command' must be one of: \(Self.formatCommands.joined(separator: ", ")); got \"\(commandName)\"")
        }
        let url = try args.string("url")
        let label = try args.string("label")
        if commandName != "link", url != nil || label != nil {
            throw MCPInvalidParams("'url' and 'label' are only valid with command 'link'")
        }
        let command: FormattingCommand
        switch commandName {
        case "bold": command = .inline(.bold)
        case "italic": command = .inline(.italic)
        case "underline": command = .inline(.underline)
        case "strikethrough": command = .inline(.strikethrough)
        case "spoiler": command = .inline(.spoiler)
        case "code": command = .inline(.code)
        case "heading1": command = .line(.heading1)
        case "heading2": command = .line(.heading2)
        case "heading3": command = .line(.heading3)
        case "cycle_heading": command = .cycleHeading
        case "subtext": command = .line(.subtext)
        case "quote": command = .line(.quote)
        case "bullet": command = .line(.bullet)
        case "numbered": command = .line(.numbered)
        case "code_block": command = .codeBlock
        case "unlink": command = .unlink
        case "clear_formatting": command = .clearFormatting
        case "link":
            guard let url else { throw MCPInvalidParams("command 'link' requires 'url'") }
            guard LinkFormatter.isWebURL(url) else { throw MCPInvalidParams("'url' must be an absolute http(s) URL without spaces, got \"\(url)\"") }
            command = .link(url: url, label: label)
        default:
            throw MCPInvalidParams("unsupported command \(commandName)")
        }
        let selection = try Self.resolveSelection(in: text, args, defaultSelection: .wholeText)
        let edit = FormattingEngine.apply(command, to: text, selection: selection)
        return [
            "command": .string(commandName),
            "changed": .bool(edit.text != text),
            "text": .string(edit.text),
            "selection": Self.selectionJSON(edit.selection, in: edit.text),
            "activeStyles": Self.stateJSON(FormattingEngine.state(for: edit.text, selection: edit.selection)),
            "characterCount": Self.characterCountJSON(edit.text),
        ]
    }

    // MARK: apply_ansi_color

    func applyANSIColor(_ raw: JSONValue?) throws -> JSONValue {
        let args = try ToolArguments(raw, allowed: Self.selectionKeys.union(["text", "foreground", "background", "bold", "underline", "reset"]))
        let text = try args.requiredString("text")
        let reset = try args.bool("reset") ?? false
        let foreground = try Self.parseForeground(args.raw("foreground"))
        let background = try Self.parseBackground(args.raw("background"))
        let style = ANSIStyle(foreground: foreground, background: background, bold: try args.bool("bold") ?? false, underline: try args.bool("underline") ?? false)
        if reset, !style.isPlain {
            throw MCPInvalidParams("'reset: true' cannot be combined with foreground/background/bold/underline")
        }
        if !reset, style.isPlain {
            throw MCPInvalidParams("give at least one of foreground, background, bold: true, underline: true — or reset: true")
        }
        let selection = try Self.resolveSelection(in: text, args, defaultSelection: .wholeText)
        let edit = reset ? ANSIFormatter.reset(in: text, selection: selection) : ANSIFormatter.apply(style, in: text, selection: selection)
        let sequence = reset ? ANSI.reset : style.escapeSequence
        var payload: [String: JSONValue] = [
            "changed": .bool(edit.text != text),
            "text": .string(edit.text),
            "selection": Self.selectionJSON(edit.selection, in: edit.text),
            "escapeSequence": .string(sequence),
            "escapeSequenceVisible": .string(sequence.replacingOccurrences(of: ANSI.escape, with: "\\u001B")),
            "hasEscByte": .bool(edit.text.unicodeScalars.contains("\u{1B}")),
            "style": reset ? .null : Self.ansiStyleJSON(style),
            "ansiSpans": .array(Self.ansiBlocks(in: edit.text)),
            "note": "ANSI カラーは PC（デスクトップ）版・Web 版 Discord でのみ着色されます。モバイル版では色なしの等幅テキストとして表示されます。 / ANSI colours render only on Discord desktop and web; mobile shows plain monospace text.",
            "characterCount": Self.characterCountJSON(edit.text),
        ]
        if edit.text == text {
            payload["warning"] = reset
                ? "選択範囲に ANSI エスケープがないため変更していません。 / No ANSI escape in the selection; nothing changed."
                : "選択範囲がコードブロックの境界をまたぐため変更していません。 / The selection crosses a code block boundary; nothing changed."
        }
        return .object(payload)
    }

    static func parseForeground(_ value: JSONValue?) throws -> ANSIForeground? {
        guard let value else { return nil }
        if let code = value.int64Value {
            guard let color = ANSIForeground(rawValue: Int(clamping: code)) else { throw MCPInvalidParams("'foreground' SGR code must be 30-37, got \(code)") }
            return color
        }
        if let name = value.stringValue {
            if let index = foregroundNames.firstIndex(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                return ANSIForeground.allCases[index]
            }
            if let code = Int(name), let color = ANSIForeground(rawValue: code) { return color }
            throw MCPInvalidParams("'foreground' must be one of \(foregroundNames.joined(separator: ", ")) or 30-37, got \"\(name)\"")
        }
        throw MCPInvalidParams("'foreground' must be a colour name or an integer, got \(value.typeName)")
    }

    static func parseBackground(_ value: JSONValue?) throws -> ANSIBackground? {
        guard let value else { return nil }
        if let code = value.int64Value {
            guard let color = ANSIBackground(rawValue: Int(clamping: code)) else { throw MCPInvalidParams("'background' SGR code must be 40-47, got \(code)") }
            return color
        }
        if let name = value.stringValue {
            if let index = backgroundNames.firstIndex(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                return ANSIBackground.allCases[index]
            }
            if let code = Int(name), let color = ANSIBackground(rawValue: code) { return color }
            throw MCPInvalidParams("'background' must be one of \(backgroundNames.joined(separator: ", ")) or 40-47, got \"\(name)\"")
        }
        throw MCPInvalidParams("'background' must be a colour name or an integer, got \(value.typeName)")
    }

    // MARK: format_timestamp

    func formatTimestamp(_ raw: JSONValue?) throws -> JSONValue {
        let args = try ToolArguments(raw, allowed: Self.selectionKeys.union(["unix", "iso8601", "preset", "style", "timeZone", "text"]))
        let timeZone = try resolveTimeZone(args)
        let style = try args.choice("style", [
            "t": TimestampStyle.shortTime, "T": .longTime, "d": .shortDate, "D": .longDate,
            "f": .shortDateTime, "F": .longDateTime, "R": .relative,
        ]) ?? .longDateTime
        let sources = ["unix", "iso8601", "preset"].filter(args.has)
        guard sources.count <= 1 else { throw MCPInvalidParams("give only one of unix, iso8601, preset (got \(sources.joined(separator: ", ")))") }
        let now = context.now()
        let unix: Int64
        let source: String
        if let value = try args.int("unix") {
            unix = value
            source = "unix"
        } else if let iso = try args.string("iso8601") {
            guard let date = Self.parseISO8601(iso) else {
                throw MCPInvalidParams("'iso8601' must be an ISO 8601 date-time with offset (e.g. 2026-12-12T21:00:00+09:00), got \"\(iso)\"")
            }
            unix = Int64(date.timeIntervalSince1970.rounded(.down))
            source = "iso8601"
        } else {
            let preset = try args.choice("preset", [
                "now": TimestampPreset.now, "plus_1h": .plusOneHour, "plus_3h": .plusThreeHours, "tomorrow_21": .tomorrowEvening,
            ]) ?? .now
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            unix = Int64(preset.date(from: now, calendar: calendar).timeIntervalSince1970.rounded(.down))
            source = "preset:" + (try args.string("preset") ?? "now")
        }
        guard abs(unix) <= 8_640_000_000_000 else {
            throw MCPInvalidParams("'unix' must be within ±8640000000000 seconds (the range Discord can render), got \(unix)")
        }
        let date = Date(timeIntervalSince1970: TimeInterval(unix))
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.timeZone = timeZone
        var payload: [String: JSONValue] = [
            "tag": .string(TimestampTag.make(unix: unix, style: style)),
            "unix": .int(unix),
            "style": .string(style.rawValue),
            "styleLabel": .string(style.japaneseLabel),
            "source": .string(source),
            "timeZone": .string(timeZone.identifier),
            "iso8601": .string(isoFormatter.string(from: date)),
            "formattedPreview": .string(DiscordTimestampFormatter.format(unix: unix, style: style, now: now, timeZone: timeZone)),
            "tooltip": .string(DiscordTimestampFormatter.tooltip(unix: unix, timeZone: timeZone)),
            "allStyles": .array(TimestampStyle.pickerOrder.map { option in
                [
                    "style": .string(option.rawValue),
                    "label": .string(option.japaneseLabel),
                    "tag": .string(TimestampTag.make(unix: unix, style: option)),
                    "preview": .string(DiscordTimestampFormatter.format(unix: unix, style: option, now: now, timeZone: timeZone)),
                ]
            }),
        ]
        if let text = try args.string("text") {
            let selection = try Self.resolveSelection(in: text, args, defaultSelection: .caretAtEnd)
            let replacing = TimestampTag.enclosingTag(in: text, selection: selection)
            let edit = TimestampTag.insert(unix: unix, style: style, in: text, selection: selection)
            payload["text"] = .string(edit.text)
            payload["selection"] = Self.selectionJSON(edit.selection, in: edit.text)
            payload["replacedExistingTag"] = replacing.map { .string((text as NSString).substring(with: $0)) } ?? .null
            payload["characterCount"] = Self.characterCountJSON(edit.text)
        } else if Self.selectionKeys.contains(where: args.has) {
            throw MCPInvalidParams("start/end/target/occurrence need 'text'")
        }
        return .object(payload)
    }

    private func resolveTimeZone(_ args: ToolArguments) throws -> TimeZone {
        guard let identifier = try args.string("timeZone") else { return context.defaultTimeZone }
        guard let zone = TimeZone(identifier: identifier) else {
            throw MCPInvalidParams("'timeZone' must be an IANA time zone ID such as Asia/Tokyo, got \"\(identifier)\"")
        }
        return zone
    }

    static func parseISO8601(_ string: String) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: trimmed) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: trimmed)
    }

    // MARK: parse_markdown

    func parseMarkdown(_ raw: JSONValue?) throws -> JSONValue {
        let args = try ToolArguments(raw, allowed: ["text", "timeZone"])
        let text = try args.requiredString("text")
        let timeZone = try resolveTimeZone(args)
        let now = context.now()
        let normalized = LineEndings.normalize(text)
        let blocks = MarkdownParser.parse(normalized)
        return [
            "normalizedText": .string(normalized),
            "lineEndingsNormalized": .bool(normalized != text),
            "characterCount": Self.characterCountJSON(normalized),
            "blockCount": JSONValue(blocks.count),
            "blocks": .array(blocks.map { Self.blockJSON($0, now: now, timeZone: timeZone) }),
            "timeZone": .string(timeZone.identifier),
        ]
    }
}
