import DiscordEditorCore
import Foundation

/// Selection resolution and Core → JSON conversion shared by the tools.
extension DiscordEditorTools {
    enum DefaultSelection { case wholeText, caretAtEnd }

    /// `start`/`end` (UTF-16) ＞ `target` (+ `occurrence`) ＞ the default.
    static func resolveSelection(in text: String, _ args: ToolArguments, defaultSelection: DefaultSelection) throws -> EditorSelection {
        let ns = text as NSString
        let length = ns.length
        let start = try args.int("start")
        let end = try args.int("end")
        let target = try args.string("target")
        let occurrence = try args.int("occurrence")

        if start != nil || end != nil {
            guard target == nil, occurrence == nil else { throw MCPInvalidParams("use either start/end or target, not both") }
            let s = start ?? end!
            let e = end ?? start!
            guard s >= 0, e >= 0 else { throw MCPInvalidParams("start/end must be >= 0") }
            guard s <= e else { throw MCPInvalidParams("start (\(s)) must be <= end (\(e))") }
            guard e <= Int64(length) else {
                throw MCPToolFailure("選択範囲がテキストの外です: end=\(e)、テキスト長は UTF-16 で \(length) です。 / Selection end \(e) is past the text length \(length) (UTF-16 code units).")
            }
            try requireGraphemeBoundary(Int(s), name: start != nil ? "start" : "end", in: ns)
            if e != s { try requireGraphemeBoundary(Int(e), name: "end", in: ns) }
            return EditorSelection(location: Int(s), length: Int(e - s))
        }
        if let target {
            guard !target.isEmpty else { throw MCPInvalidParams("'target' must not be empty") }
            if let occurrence, occurrence < 1 { throw MCPInvalidParams("'occurrence' must be >= 1") }
            var matches: [NSRange] = []
            var searchRange = NSRange(location: 0, length: length)
            while searchRange.length > 0 {
                let found = ns.range(of: target, options: [.literal], range: searchRange)
                guard found.location != NSNotFound else { break }
                matches.append(found)
                let next = found.location + max(found.length, 1)
                searchRange = NSRange(location: next, length: length - next)
            }
            guard !matches.isEmpty else {
                throw MCPToolFailure("target \"\(target)\" がテキスト内に見つかりません。テキストは変更していません。 / target not found; nothing changed.")
            }
            if let occurrence {
                guard occurrence <= Int64(matches.count) else {
                    throw MCPToolFailure("target \"\(target)\" は \(matches.count) 箇所しかありません（occurrence=\(occurrence)）。 / only \(matches.count) occurrence(s).")
                }
                return try graphemeAligned(matches[Int(occurrence) - 1], target: target, in: ns)
            }
            guard matches.count == 1 else {
                let offsets = matches.map { "\($0.location)" }.joined(separator: ", ")
                throw MCPToolFailure("target \"\(target)\" が \(matches.count) 箇所（UTF-16 開始位置: \(offsets)）にあり、どれか決められません。occurrence（1 始まり）か start/end で指定してください。テキストは変更していません。 / ambiguous target; pass occurrence or start/end.")
            }
            return try graphemeAligned(matches[0], target: target, in: ns)
        }
        if occurrence != nil { throw MCPInvalidParams("'occurrence' needs 'target'") }
        switch defaultSelection {
        case .wholeText: return EditorSelection(location: 0, length: length)
        case .caretAtEnd: return .caret(length)
        }
    }

    /// Rejects a UTF-16 offset that falls inside a surrogate pair or a grapheme cluster (combining marks,
    /// ZWJ sequences, flags, CRLF). Passing it on would let Core split the cluster and emit U+FFFD.
    static func requireGraphemeBoundary(_ position: Int, name: String, in ns: NSString) throws {
        guard position > 0, position < ns.length else { return }
        let cluster = ns.rangeOfComposedCharacterSequence(at: position)
        guard cluster.location != position else { return }
        let before = cluster.location
        let after = cluster.location + cluster.length
        let character = ns.substring(with: cluster)
        throw MCPInvalidParams(
            "'\(name)'=\(position) は文字 \"\(character)\"（UTF-16 \(before)..<\(after)）の途中を指しています。サロゲートペアや結合文字を分断しないよう、境界の \(before) か \(after) を指定してください。絵文字を含む場合は start/end より target 指定をおすすめします。"
                + " / '\(name)'=\(position) falls inside the character \"\(character)\" (UTF-16 \(before)..<\(after)); use the boundary \(before) or \(after), or pass 'target' instead of offsets for text with emoji."
        )
    }

    /// A `target` match must also start and end on grapheme boundaries (e.g. "🇯" inside the flag "🇯🇵").
    static func graphemeAligned(_ range: NSRange, target: String, in ns: NSString) throws -> EditorSelection {
        try requireGraphemeBoundary(range.location, name: "target start", in: ns)
        try requireGraphemeBoundary(range.location + range.length, name: "target end", in: ns)
        return EditorSelection(range)
    }

    static func selectionJSON(_ selection: EditorSelection, in text: String) -> JSONValue {
        let ns = text as NSString
        let clamped = selection.clamped(toLength: ns.length)
        return [
            "start": JSONValue(clamped.location),
            "end": JSONValue(clamped.end),
            "length": JSONValue(clamped.length),
            "selectedText": .string(ns.substring(with: clamped.nsRange)),
        ]
    }

    static func characterCountJSON(_ text: String) -> JSONValue {
        func limitJSON(_ limit: MessageLimit) -> JSONValue {
            let count = CharacterCounter.evaluate(text, limit: limit)
            let status: String = switch count.status {
            case .normal: "normal"
            case .warning: "warning"
            case .over: "over"
            }
            return [
                "limit": JSONValue(limit.value),
                "remaining": JSONValue(count.remaining),
                "withinLimit": .bool(count.isWithinLimit),
                "status": .string(status),
                "display": .string(count.display),
            ]
        }
        let count = CharacterCounter.count(text)
        return [
            "count": JSONValue(count),
            "unicodeScalars": JSONValue(count),
            "utf16Length": JSONValue((text as NSString).length),
            "withinStandard2000": .bool(count <= MessageLimit.standard.value),
            "withinNitro4000": .bool(count <= MessageLimit.nitro.value),
            "limit2000": limitJSON(.standard),
            "limit4000": limitJSON(.nitro),
        ]
    }

    static func stateJSON(_ state: FormattingState) -> JSONValue {
        [
            "inline": .array(InlineStyle.allCases.filter(state.inline.contains).map { .string($0.rawValue) }),
            "lines": .array(LinePrefix.allCases.filter(state.lines.contains).map { .string($0.rawValue) }),
            "headingLevel": state.headingLevel.map(JSONValue.init) ?? .null,
            "inCodeBlock": .bool(state.inCodeBlock),
            "inANSIBlock": .bool(state.inANSIBlock),
            "ansiStyle": state.ansiStyle.map(ansiStyleJSON) ?? .null,
            "link": state.link.map { link in
                [
                    "label": .string(link.label),
                    "url": .string(link.url),
                    "start": JSONValue(link.range.location),
                    "end": JSONValue(link.range.location + link.range.length),
                ]
            } ?? .null,
        ]
    }

    static func ansiStyleJSON(_ style: ANSIStyle) -> JSONValue {
        [
            "foreground": style.foreground.map { color in
                ["name": .string(foregroundNames[ANSIForeground.allCases.firstIndex(of: color)!]), "code": JSONValue(color.code),
                 "japaneseName": .string(color.japaneseName), "hex": .string(color.color.hexString)]
            } ?? .null,
            "background": style.background.map { color in
                ["name": .string(backgroundNames[ANSIBackground.allCases.firstIndex(of: color)!]), "code": JSONValue(color.code),
                 "japaneseName": .string(color.japaneseName), "hex": .string(color.color.hexString)]
            } ?? .null,
            "bold": .bool(style.bold),
            "underline": .bool(style.underline),
            "sgrCodes": .array(style.codes.map(JSONValue.init)),
        ]
    }

    static func ansiSpanJSON(_ span: ANSISpan) -> JSONValue {
        guard case .object(var object) = ansiStyleJSON(span.style) else { return .null }
        object["text"] = .string(span.text)
        object.removeValue(forKey: "sgrCodes")
        return .object(object)
    }

    /// Spans of every ```ansi block in the text (for a quick check of what was coloured).
    static func ansiBlocks(in text: String) -> [JSONValue] {
        func collect(_ blocks: [BlockNode]) -> [JSONValue] {
            blocks.flatMap { block -> [JSONValue] in
                switch block {
                case .ansiBlock(let spans): return [.array(spans.map(ansiSpanJSON))]
                case .quote(let children): return collect(children)
                default: return []
                }
            }
        }
        return collect(MarkdownParser.parse(text))
    }

    static func inlineJSON(_ node: InlineNode, now: Date, timeZone: TimeZone) -> JSONValue {
        func container(_ type: String, _ children: [InlineNode]) -> JSONValue {
            ["type": .string(type), "children": .array(children.map { inlineJSON($0, now: now, timeZone: timeZone) }), "plainText": .string(node.plainText)]
        }
        switch node {
        case .text(let text): return ["type": "text", "text": .string(text)]
        case .bold(let children): return container("bold", children)
        case .italic(let children): return container("italic", children)
        case .underline(let children): return container("underline", children)
        case .strikethrough(let children): return container("strikethrough", children)
        case .spoiler(let children): return container("spoiler", children)
        case .code(let code): return ["type": "code", "text": .string(code)]
        case .link(let label, let url):
            return ["type": "link", "url": .string(url), "children": .array(label.map { inlineJSON($0, now: now, timeZone: timeZone) }), "plainText": .string(node.plainText)]
        case .timestamp(let unix, let style):
            var object: [String: JSONValue] = ["type": "timestamp", "unix": .int(unix), "style": .string(style.rawValue), "tag": .string(TimestampTag.make(unix: unix, style: style))]
            // Discord (JavaScript Date) cannot render values beyond ±8.64e12 s.
            if abs(unix) <= 8_640_000_000_000 {
                object["preview"] = .string(DiscordTimestampFormatter.format(unix: unix, style: style, now: now, timeZone: timeZone))
            }
            return .object(object)
        }
    }

    static func blockJSON(_ block: BlockNode, now: Date, timeZone: TimeZone) -> JSONValue {
        func inlines(_ type: String, _ nodes: [InlineNode], extra: [String: JSONValue] = [:]) -> JSONValue {
            var object: [String: JSONValue] = [
                "type": .string(type),
                "inlines": .array(nodes.map { inlineJSON($0, now: now, timeZone: timeZone) }),
                "plainText": .string(nodes.map(\.plainText).joined()),
            ]
            object.merge(extra) { _, new in new }
            return .object(object)
        }
        switch block {
        case .paragraph(let nodes): return inlines("paragraph", nodes)
        case .heading(let level, let nodes): return inlines("heading", nodes, extra: ["level": JSONValue(level)])
        case .subtext(let nodes): return inlines("subtext", nodes)
        case .bulletItem(let nodes): return inlines("bulletItem", nodes)
        case .numberedItem(let number, let nodes): return inlines("numberedItem", nodes, extra: ["number": JSONValue(number)])
        case .quote(let children):
            return ["type": "quote", "children": .array(children.map { blockJSON($0, now: now, timeZone: timeZone) })]
        case .codeBlock(let language, let code):
            return ["type": "codeBlock", "language": .string(language), "code": .string(code), "plainText": .string(code)]
        case .ansiBlock(let spans):
            return ["type": "ansiBlock", "spans": .array(spans.map(ansiSpanJSON)), "plainText": .string(spans.map(\.text).joined())]
        case .blank:
            return ["type": "blank"]
        }
    }
}
