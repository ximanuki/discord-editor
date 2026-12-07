import Foundation

/// Discord timestamp display styles (`<t:UNIX:STYLE>`).
public enum TimestampStyle: String, CaseIterable, Sendable, Codable {
    case shortTime = "t"
    case longTime = "T"
    case shortDate = "d"
    case longDate = "D"
    case shortDateTime = "f"
    case longDateTime = "F"
    case relative = "R"
}

/// Inline Discord Markdown nodes.
public indirect enum InlineNode: Equatable, Sendable {
    case text(String)
    case bold([InlineNode])
    case italic([InlineNode])
    case underline([InlineNode])
    case strikethrough([InlineNode])
    case spoiler([InlineNode])
    case code(String)
    case link(label: [InlineNode], url: String)
    case timestamp(unix: Int64, style: TimestampStyle)

    /// The visible plain text of this node.
    public var plainText: String {
        switch self {
        case .text(let s), .code(let s): s
        case .bold(let c), .italic(let c), .underline(let c), .strikethrough(let c), .spoiler(let c):
            c.map(\.plainText).joined()
        case .link(let label, _): label.map(\.plainText).joined()
        case .timestamp(let unix, let style): "<t:\(unix):\(style.rawValue)>"
        }
    }
}

/// Block-level Discord Markdown nodes. Each non-container block represents one source line.
public indirect enum BlockNode: Equatable, Sendable {
    case paragraph([InlineNode])
    case heading(level: Int, [InlineNode])
    case subtext([InlineNode])
    case quote([BlockNode])
    case bulletItem([InlineNode])
    case numberedItem(number: Int, [InlineNode])
    case codeBlock(language: String, code: String)
    case ansiBlock([ANSISpan])
    case blank
}

/// A flat, style-annotated text span — handy for tests and simple renderers.
public struct StyledSpan: Equatable, Sendable {
    public var text: String
    public var styles: Set<InlineStyle>
    public var link: String?
    public var timestamp: TimestampStyle?

    public init(text: String, styles: Set<InlineStyle> = [], link: String? = nil, timestamp: TimestampStyle? = nil) {
        self.text = text
        self.styles = styles
        self.link = link
        self.timestamp = timestamp
    }
}

public enum MarkdownParser {
    // MARK: Blocks

    public static func parse(_ text: String) -> [BlockNode] {
        let normalized = LineEndings.normalize(text)
        let lines = normalized.components(separatedBy: "\n")
        return parseLines(lines[...], allowQuotes: true)
    }

    static func parseLines(_ lines: ArraySlice<String>, allowQuotes: Bool) -> [BlockNode] {
        var blocks: [BlockNode] = []
        var index = lines.startIndex
        while index < lines.endIndex {
            let line = lines[index]

            // Fenced code block.
            if line.hasPrefix("```") {
                let rest = String(line.dropFirst(3))
                if let close = rest.range(of: "```"), !rest.isEmpty {
                    // Single-line ```code```
                    let code = String(rest[rest.startIndex..<close.lowerBound])
                    blocks.append(.codeBlock(language: "", code: code))
                    index += 1
                    continue
                }
                let language = rest.trimmingCharacters(in: .whitespaces)
                if language.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "+" || $0 == "-" || $0 == "_" }),
                   let closeIndex = lines[(index + 1)...].firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "```" }) {
                    let code = lines[(index + 1)..<closeIndex].joined(separator: "\n")
                    if language.lowercased() == "ansi" {
                        blocks.append(.ansiBlock(ANSIParser.parse(code)))
                    } else {
                        blocks.append(.codeBlock(language: language, code: code))
                    }
                    index = closeIndex + 1
                    continue
                }
            }

            if allowQuotes {
                if line.hasPrefix(">>> ") || line == ">>>" {
                    var inner = Array(lines[index...])
                    inner[0] = line == ">>>" ? "" : String(line.dropFirst(4))
                    blocks.append(.quote(parseLines(inner[...], allowQuotes: false)))
                    return blocks
                }
                if line.hasPrefix("> ") || line == ">" {
                    var inner: [String] = []
                    var cursor = index
                    while cursor < lines.endIndex, lines[cursor].hasPrefix("> ") || lines[cursor] == ">" {
                        inner.append(lines[cursor] == ">" ? "" : String(lines[cursor].dropFirst(2)))
                        cursor += 1
                    }
                    blocks.append(.quote(parseLines(inner[...], allowQuotes: false)))
                    index = cursor
                    continue
                }
            }

            blocks.append(parseLine(line))
            index += 1
        }
        return blocks
    }

    static func parseLine(_ line: String) -> BlockNode {
        if line.trimmingCharacters(in: .whitespaces).isEmpty { return .blank }
        if line.hasPrefix("### ") { return .heading(level: 3, parseInline(String(line.dropFirst(4)))) }
        if line.hasPrefix("## ") { return .heading(level: 2, parseInline(String(line.dropFirst(3)))) }
        if line.hasPrefix("# ") { return .heading(level: 1, parseInline(String(line.dropFirst(2)))) }
        if line.hasPrefix("-# ") { return .subtext(parseInline(String(line.dropFirst(3)))) }
        if line.hasPrefix("- ") || line.hasPrefix("* ") { return .bulletItem(parseInline(String(line.dropFirst(2)))) }
        if let length = LineInfo.numberedPrefixLength(line) {
            let number = Int(line.prefix(length - 2)) ?? 1
            return .numberedItem(number: number, parseInline(String(line.dropFirst(length))))
        }
        return .paragraph(parseInline(line))
    }

    // MARK: Inline

    public static func parseInline(_ text: String) -> [InlineNode] {
        parseInline(Array(text))
    }

    static let escapable: Set<Character> = ["*", "_", "~", "|", "`", "\\", "[", "]", "(", ")", "<", ">", "#", "-"]

    static func parseInline(_ c: [Character]) -> [InlineNode] {
        var nodes: [InlineNode] = []
        var buffer = ""
        var i = 0

        func flush() {
            guard !buffer.isEmpty else { return }
            if case .text(let existing)? = nodes.last {
                nodes[nodes.count - 1] = .text(existing + buffer)
            } else {
                nodes.append(.text(buffer))
            }
            buffer = ""
        }

        func emit(_ node: InlineNode) {
            flush()
            nodes.append(node)
        }

        while i < c.count {
            let ch = c[i]

            if ch == "\\", i + 1 < c.count, escapable.contains(c[i + 1]) {
                buffer.append(c[i + 1])
                i += 2
                continue
            }

            if ch == "`" {
                let run = runLength(c, i, "`")
                if run <= 2, let close = findSequence(c, String(repeating: "`", count: run), from: i + run, skipCode: false),
                   close > i + run {
                    var code = String(c[(i + run)..<close])
                    if run == 2 { code = code.trimmingCharacters(in: .whitespaces) }
                    emit(.code(code))
                    i = close + run
                    continue
                }
            }

            if ch == "<", let (node, end) = parseTimestamp(c, i) {
                emit(node)
                i = end
                continue
            }

            if ch == "[", let (node, end) = parseMaskedLink(c, i) {
                emit(node)
                i = end
                continue
            }

            if ch == "h", (i == 0 || !(c[i - 1].isLetter || c[i - 1].isNumber)), let (node, end) = parseAutolink(c, i) {
                emit(node)
                i = end
                continue
            }

            if ch == "|", at(c, i + 1) == "|",
               let close = findSequence(c, "||", from: i + 2, skipCode: true), close > i + 2 {
                emit(.spoiler(parseInline(Array(c[(i + 2)..<close]))))
                i = close + 2
                continue
            }

            if ch == "~", at(c, i + 1) == "~",
               let close = findSequence(c, "~~", from: i + 2, skipCode: true), close > i + 2 {
                emit(.strikethrough(parseInline(Array(c[(i + 2)..<close]))))
                i = close + 2
                continue
            }

            if ch == "*" || ch == "_" {
                let run = runLength(c, i, ch)
                if run >= 3, let close = findRun(c, ch, minimum: 3, from: i + 3), close > i + 3 {
                    let inner = parseInline(Array(c[(i + 3)..<close]))
                    emit(ch == "*" ? .bold([.italic(inner)]) : .underline([.italic(inner)]))
                    i = close + 3
                    continue
                }
                if run >= 2, let close = findDouble(c, ch, from: i + 2), close > i + 2 {
                    let inner = parseInline(Array(c[(i + 2)..<close]))
                    emit(ch == "*" ? .bold(inner) : .underline(inner))
                    i = close + 2
                    continue
                }
                if run == 1, let next = at(c, i + 1), !next.isWhitespace,
                   ch == "*" || i == 0 || !(c[i - 1].isLetter || c[i - 1].isNumber),
                   let close = findSingle(c, ch, from: i + 1), close > i + 1 {
                    emit(.italic(parseInline(Array(c[(i + 1)..<close]))))
                    i = close + 1
                    continue
                }
                // Literal run.
                buffer.append(contentsOf: String(repeating: ch, count: run))
                i += run
                continue
            }

            buffer.append(ch)
            i += 1
        }
        flush()
        return nodes
    }

    static func at(_ c: [Character], _ i: Int) -> Character? { i >= 0 && i < c.count ? c[i] : nil }

    static func runLength(_ c: [Character], _ i: Int, _ ch: Character) -> Int {
        var n = 0
        while i + n < c.count, c[i + n] == ch { n += 1 }
        return n
    }

    /// Finds `sequence` starting at or after `from`, optionally jumping over inline code spans.
    static func findSequence(_ c: [Character], _ sequence: String, from: Int, skipCode: Bool) -> Int? {
        let seq = Array(sequence)
        var j = from
        while j + seq.count <= c.count {
            if c[j] == "\\" { j += 2; continue }
            if skipCode, c[j] == "`", let close = findSequence(c, "`", from: j + 1, skipCode: false) {
                j = close + 1
                continue
            }
            if Array(c[j..<(j + seq.count)]) == seq { return j }
            j += 1
        }
        return nil
    }

    static func findRun(_ c: [Character], _ ch: Character, minimum: Int, from: Int) -> Int? {
        var j = from
        while j < c.count {
            if c[j] == "\\" { j += 2; continue }
            if c[j] == "`", let close = findSequence(c, "`", from: j + 1, skipCode: false) { j = close + 1; continue }
            if c[j] == ch {
                let n = runLength(c, j, ch)
                if n >= minimum { return j + n - minimum }
                j += n
                continue
            }
            j += 1
        }
        return nil
    }

    /// Closing `**` / `__`: a run of at least two; when the run is longer, the closing pair is its *last* two characters.
    static func findDouble(_ c: [Character], _ ch: Character, from: Int, closingLast: Bool = true) -> Int? {
        var j = from
        while j < c.count {
            if c[j] == "\\" { j += 2; continue }
            if c[j] == "`", let close = findSequence(c, "`", from: j + 1, skipCode: false) { j = close + 1; continue }
            if c[j] == ch {
                let n = runLength(c, j, ch)
                if n >= 2 {
                    // If the inner text opened a single-char italic that this run also closes, prefer the last two.
                    return n == 3 && closingLast ? j + 1 : j
                }
                j += n
                continue
            }
            j += 1
        }
        return nil
    }

    /// Closing single `*` / `_` that is not part of a longer run and not preceded by whitespace.
    static func findSingle(_ c: [Character], _ ch: Character, from: Int) -> Int? {
        var j = from
        while j < c.count {
            if c[j] == "\\" { j += 2; continue }
            if c[j] == "`", let close = findSequence(c, "`", from: j + 1, skipCode: false) { j = close + 1; continue }
            if c[j] == ch {
                let n = runLength(c, j, ch)
                if n == 1, !(c[j - 1].isWhitespace) {
                    if ch == "_", let next = at(c, j + 1), next.isLetter || next.isNumber { j += 1; continue }
                    return j
                }
                if n == 3 { return j + 2 } // `*a **b***` — the last star closes the italic
                // Skip a nested bold/underline span entirely.
                if n == 2, let close = findDouble(c, ch, from: j + 2, closingLast: false) { j = close + 2; continue }
                j += n
                continue
            }
            j += 1
        }
        return nil
    }

    static func parseTimestamp(_ c: [Character], _ i: Int) -> (InlineNode, Int)? {
        guard at(c, i + 1) == "t", at(c, i + 2) == ":" else { return nil }
        var j = i + 3
        var digits = ""
        if at(c, j) == "-" { digits.append("-"); j += 1 }
        while let ch = at(c, j), ch.isASCII, ch.isNumber { digits.append(ch); j += 1 }
        guard let unix = Int64(digits) else { return nil }
        var style = TimestampStyle.shortDateTime
        if at(c, j) == ":" {
            guard let s = at(c, j + 1), let parsed = TimestampStyle(rawValue: String(s)) else { return nil }
            style = parsed
            j += 2
        }
        guard at(c, j) == ">" else { return nil }
        return (.timestamp(unix: unix, style: style), j + 1)
    }

    static func parseMaskedLink(_ c: [Character], _ i: Int) -> (InlineNode, Int)? {
        guard let closeBracket = findSequence(c, "](", from: i + 1, skipCode: true) else { return nil }
        let label = Array(c[(i + 1)..<closeBracket])
        guard !label.contains("\n"), !label.contains("[") else { return nil }
        var j = closeBracket + 2
        var url = ""
        while let ch = at(c, j), ch != ")", !ch.isWhitespace { url.append(ch); j += 1 }
        guard at(c, j) == ")" else { return nil }
        if url.hasPrefix("<") && url.hasSuffix(">") { url = String(url.dropFirst().dropLast()) }
        guard LinkFormatter.isWebURL(url) else { return nil }
        return (.link(label: parseInline(label), url: url), j + 1)
    }

    static func parseAutolink(_ c: [Character], _ i: Int) -> (InlineNode, Int)? {
        let head = String(c[i..<min(c.count, i + 8)])
        guard head.hasPrefix("https://") || head.hasPrefix("http://") else { return nil }
        var j = i
        var url = ""
        while let ch = at(c, j), !ch.isWhitespace, ch != "<", ch != ">", ch != "|" { url.append(ch); j += 1 }
        while let last = url.last, ".,!?)".contains(last) { url.removeLast(); j -= 1 }
        guard LinkFormatter.isWebURL(url) else { return nil }
        return (.link(label: [.text(url)], url: url), j)
    }

    // MARK: Flattening

    /// Flattens inline nodes into styled spans.
    public static func spans(_ nodes: [InlineNode], styles: Set<InlineStyle> = [], link: String? = nil) -> [StyledSpan] {
        var result: [StyledSpan] = []
        for node in nodes {
            switch node {
            case .text(let text):
                result.append(StyledSpan(text: text, styles: styles, link: link))
            case .bold(let children):
                result += spans(children, styles: styles.union([.bold]), link: link)
            case .italic(let children):
                result += spans(children, styles: styles.union([.italic]), link: link)
            case .underline(let children):
                result += spans(children, styles: styles.union([.underline]), link: link)
            case .strikethrough(let children):
                result += spans(children, styles: styles.union([.strikethrough]), link: link)
            case .spoiler(let children):
                result += spans(children, styles: styles.union([.spoiler]), link: link)
            case .code(let code):
                result.append(StyledSpan(text: code, styles: styles.union([.code]), link: link))
            case .link(let label, let url):
                result += spans(label, styles: styles, link: url)
            case .timestamp(let unix, let style):
                result.append(StyledSpan(text: "\(unix)", styles: styles, link: link, timestamp: style))
            }
        }
        return result
    }
}

/// Formats Discord timestamps the way the Japanese Discord client does.
public enum DiscordTimestampFormatter {
    public static func format(unix: Int64, style: TimestampStyle, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(unix))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        switch style {
        case .shortTime: formatter.dateFormat = "H:mm"
        case .longTime: formatter.dateFormat = "H:mm:ss"
        case .shortDate: formatter.dateFormat = "yyyy/MM/dd"
        case .longDate: formatter.dateFormat = "yyyy年M月d日"
        case .shortDateTime: formatter.dateFormat = "yyyy年M月d日 H:mm"
        case .longDateTime: formatter.dateFormat = "yyyy年M月d日EEEE H:mm"
        case .relative: return relative(date, now: now)
        }
        return formatter.string(from: date)
    }

    static func relative(_ date: Date, now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        let magnitude = abs(seconds)
        let suffix = seconds >= 0 ? "後" : "前"
        let value: Int
        let unit: String
        switch magnitude {
        case ..<45: return seconds >= 0 ? "数秒後" : "数秒前"
        case ..<(45 * 60): value = Int((magnitude / 60).rounded()); unit = "分"
        case ..<(22 * 3600): value = Int((magnitude / 3600).rounded()); unit = "時間"
        case ..<(26 * 86400): value = Int((magnitude / 86400).rounded()); unit = "日"
        case ..<(320 * 86400): value = max(1, Int((magnitude / (30 * 86400)).rounded())); unit = "か月"
        default: value = max(1, Int((magnitude / (365 * 86400)).rounded())); unit = "年"
        }
        return "\(max(1, value))\(unit)\(suffix)"
    }
}

extension TimestampStyle {
    /// Order used by the Timestamp Picker (relative first — the most common choice).
    public static let pickerOrder: [TimestampStyle] = [.relative, .shortDateTime, .longDateTime, .shortDate, .longDate, .shortTime, .longTime]

    /// Japanese description shown in the picker.
    public var japaneseLabel: String {
        switch self {
        case .relative: "相対時間・定番"
        case .shortDateTime: "短い日時"
        case .longDateTime: "曜日つき日時"
        case .shortDate: "日付・短"
        case .longDate: "日付・長"
        case .shortTime: "時刻・短"
        case .longTime: "時刻・秒つき"
        }
    }
}

/// Builds and inserts Discord timestamp tags (`<t:UNIX:STYLE>`).
public enum TimestampTag {
    public static func make(unix: Int64, style: TimestampStyle) -> String {
        "<t:\(unix):\(style.rawValue)>"
    }

    public static func make(date: Date, style: TimestampStyle) -> String {
        make(unix: Int64(date.timeIntervalSince1970.rounded(.down)), style: style)
    }

    /// UTF-16 ranges of every timestamp tag in the text.
    public static func ranges(in text: String) -> [NSRange] {
        guard let regex = try? NSRegularExpression(pattern: #"<t:-?\d+(?::[tTdDfFR])?>"#) else { return [] }
        return regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range)
    }

    /// The tag that the picker edits for this selection: a selection inside a tag, or a caret at its start
    /// or strictly inside it. A caret right after the closing `>` is not "in" the tag (a new tag goes there).
    public static func enclosingTag(in text: String, selection: EditorSelection) -> NSRange? {
        ranges(in: text).first { range in
            let end = range.location + range.length
            guard selection.location >= range.location, selection.end <= end else { return false }
            return !(selection.isEmpty && selection.location == end)
        }
    }

    /// Inserts a tag at the caret, replacing the selection — or replacing the tag the caret is inside.
    public static func insert(unix: Int64, style: TimestampStyle, in text: String, selection: EditorSelection) -> TextEdit {
        let ns = text as NSString
        let selection = selection.clamped(toLength: ns.length)
        let tag = make(unix: unix, style: style)
        var range = selection.nsRange
        if let existing = enclosingTag(in: text, selection: selection) {
            range = existing
        }
        let caret = range.location + (tag as NSString).length
        return EditApplier.apply([Replacement(range: range, text: tag)], to: text, selection: selection, override: .caret(caret))
    }
}

/// Quick presets offered by the Timestamp Picker.
public enum TimestampPreset: String, CaseIterable, Sendable, Identifiable {
    case now
    case plusOneHour
    case plusThreeHours
    case tomorrowEvening

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .now: "今"
        case .plusOneHour: "+1時間"
        case .plusThreeHours: "+3時間"
        case .tomorrowEvening: "明日 21:00"
        }
    }

    public func date(from now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .now: return now
        case .plusOneHour: return now.addingTimeInterval(3600)
        case .plusThreeHours: return now.addingTimeInterval(3 * 3600)
        case .tomorrowEvening:
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86400)
            return calendar.date(bySettingHour: 21, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        }
    }
}

extension DiscordTimestampFormatter {
    /// Hover tooltip, e.g. `2026年12月7日 月曜日 21:00`.
    public static func tooltip(unix: Int64, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy年M月d日 EEEE H:mm"
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(unix)))
    }
}
