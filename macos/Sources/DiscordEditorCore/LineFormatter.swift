import Foundation

/// Line-level Discord prefixes.
public enum LinePrefix: String, CaseIterable, Sendable, Codable {
    case heading1
    case heading2
    case heading3
    case subtext
    case quote
    case bullet
    case numbered

    public var marker: String {
        switch self {
        case .heading1: "# "
        case .heading2: "## "
        case .heading3: "### "
        case .subtext: "-# "
        case .quote: "> "
        case .bullet: "- "
        case .numbered: "1. "
        }
    }

    public var label: String {
        switch self {
        case .heading1: "H1"
        case .heading2: "H2"
        case .heading3: "H3"
        case .subtext: "-#"
        case .quote: ">"
        case .bullet: "•"
        case .numbered: "1."
        }
    }

    /// Quote is an independent outer layer; every other prefix is mutually exclusive with the rest.
    public var isQuote: Bool { self == .quote }
}

/// The parsed prefix structure of a single line.
public struct LineInfo: Equatable, Sendable {
    /// Length (UTF-16) of a leading `> ` / `>>> ` quote marker, 0 when absent.
    public var quoteLength: Int
    public var isQuoted: Bool { quoteLength > 0 }
    /// The mutually-exclusive block prefix after the quote marker.
    public var prefix: LinePrefix?
    /// Length (UTF-16) of that prefix (e.g. `12. ` is 4).
    public var prefixLength: Int

    public var contentOffset: Int { quoteLength + prefixLength }

    public static func parse(_ line: String) -> LineInfo {
        let ns = line as NSString
        var quoteLength = 0
        if line.hasPrefix(">>> ") { quoteLength = 4 }
        else if line.hasPrefix("> ") { quoteLength = 2 }
        else if line == ">" { quoteLength = 1 }
        let rest = ns.substring(from: quoteLength)
        let candidates: [(LinePrefix, String)] = [
            (.heading3, "### "), (.heading2, "## "), (.heading1, "# "),
            (.subtext, "-# "), (.bullet, "- "), (.bullet, "* "),
        ]
        for (prefix, marker) in candidates where rest.hasPrefix(marker) {
            return LineInfo(quoteLength: quoteLength, prefix: prefix, prefixLength: (marker as NSString).length)
        }
        if let numberLength = numberedPrefixLength(rest) {
            return LineInfo(quoteLength: quoteLength, prefix: .numbered, prefixLength: numberLength)
        }
        return LineInfo(quoteLength: quoteLength, prefix: nil, prefixLength: 0)
    }

    static func numberedPrefixLength(_ text: String) -> Int? {
        var digits = 0
        for scalar in text.unicodeScalars {
            if scalar.value >= 0x30 && scalar.value <= 0x39 { digits += 1; continue }
            break
        }
        guard digits > 0, digits <= 9 else { return nil }
        let ns = text as NSString
        guard ns.length >= digits + 2,
              ns.character(at: digits) == 0x2E, ns.character(at: digits + 1) == 0x20 else { return nil }
        return digits + 2
    }
}

public enum LineFormatter {
    /// Toggles / switches a line prefix on every line touched by the selection.
    public static func toggle(_ target: LinePrefix, in text: String, selection: EditorSelection) -> TextEdit {
        let ns = text as NSString
        let selection = selection.clamped(toLength: ns.length)
        let allLines = ns.touchedLineRanges(for: selection)
        let nonEmpty = allLines.filter { InlineFormatter.trimWhitespace(ns, range: $0).length > 0 }
        let lines = nonEmpty.isEmpty ? allLines : nonEmpty
        let infos = lines.map { LineInfo.parse(ns.substring(with: $0)) }

        var replacements: [Replacement] = []
        if target.isQuote {
            let allOn = infos.allSatisfy(\.isQuoted)
            for (line, info) in zip(lines, infos) {
                if allOn {
                    replacements.append(.delete(NSRange(location: line.location, length: info.quoteLength)))
                } else if !info.isQuoted {
                    replacements.append(.insert(target.marker, at: line.location))
                }
            }
        } else {
            let allOn = infos.allSatisfy { $0.prefix == target }
            var number = 1
            for (line, info) in zip(lines, infos) {
                let prefixRange = NSRange(location: line.location + info.quoteLength, length: info.prefixLength)
                if allOn {
                    replacements.append(.delete(prefixRange))
                } else {
                    let marker = target == .numbered ? "\(number). " : target.marker
                    number += 1
                    if info.prefix == target && target != .numbered { continue }
                    replacements.append(Replacement(range: prefixRange, text: marker))
                }
            }
        }
        return EditApplier.apply(replacements, to: text, selection: selection)
    }

    /// Cycles heading level on the caret line: none → H1 → H2 → H3 → none.
    public static func cycleHeading(in text: String, selection: EditorSelection) -> TextEdit {
        let ns = text as NSString
        let line = ns.lineContentRange(at: min(selection.location, ns.length))
        let info = LineInfo.parse(ns.substring(with: line))
        let target: LinePrefix
        switch info.prefix {
        case .heading1: target = .heading2
        case .heading2: target = .heading3
        case .heading3: target = .heading3 // toggling the same prefix removes it
        default: target = .heading1
        }
        return toggle(target, in: text, selection: selection)
    }

    /// The prefix shared by every touched line (for toolbar highlighting).
    public static func activePrefixes(in text: String, selection: EditorSelection) -> Set<LinePrefix> {
        let ns = text as NSString
        let selection = selection.clamped(toLength: ns.length)
        let lines = ns.touchedLineRanges(for: selection)
        let infos = lines.map { LineInfo.parse(ns.substring(with: $0)) }
        var result = Set<LinePrefix>()
        if !infos.isEmpty, infos.allSatisfy(\.isQuoted) { result.insert(.quote) }
        if let first = infos.first?.prefix, infos.allSatisfy({ $0.prefix == first }) { result.insert(first) }
        if CodeBlockFormatter.enclosingBlock(in: text, selection: selection) != nil {
            result.remove(.quote)
        }
        return result
    }
}

/// A fenced code block located in the text.
public struct FencedBlock: Equatable, Sendable {
    /// Full range of the opening fence line including its newline.
    public var openRange: NSRange
    /// Full range of the closing fence line (including the preceding newline).
    public var closeRange: NSRange
    /// Range of the code content between the fences.
    public var contentRange: NSRange
    public var language: String

    public var isANSI: Bool { language.lowercased() == "ansi" }
}

public enum CodeBlockFormatter {
    /// All fenced blocks in the text (```` ```lang ```` … ```` ``` ````).
    public static func fencedBlocks(in text: String) -> [FencedBlock] {
        let ns = text as NSString
        var blocks: [FencedBlock] = []
        var openLine: (content: NSRange, end: Int)?
        var previousContentEnd = 0
        var language = ""
        var index = 0
        while index <= ns.length {
            let (line, lineEnd) = ns.lineBounds(at: index)
            let content = ns.substring(with: line)
            if let open = openLine {
                if content.trimmingCharacters(in: .whitespaces) == "```" {
                    // Terminator lengths come from the text itself, so `\r\n` documents work too.
                    let openFull = NSRange(location: open.content.location, length: open.end - open.content.location)
                    let contentStart = open.end
                    let closeStart = max(contentStart, previousContentEnd)
                    let contentRange = NSRange(location: contentStart, length: max(0, previousContentEnd - contentStart))
                    let closeRange = NSRange(location: closeStart, length: line.location + line.length - closeStart)
                    blocks.append(FencedBlock(openRange: openFull, closeRange: closeRange, contentRange: contentRange, language: language))
                    openLine = nil
                }
            } else if content.hasPrefix("```") {
                let lang = String(content.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                if lang.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "+" || $0 == "-" || $0 == "_" }) {
                    openLine = (line, lineEnd)
                    language = lang
                }
            }
            previousContentEnd = line.location + line.length
            if lineEnd <= index || line.location + line.length >= ns.length { break }
            index = lineEnd
        }
        return blocks
    }

    public static func enclosingBlock(in text: String, selection: EditorSelection) -> FencedBlock? {
        fencedBlocks(in: text).first { block in
            let start = block.openRange.location
            let end = block.closeRange.location + block.closeRange.length
            return selection.location >= start && selection.end <= end
        }
    }

    /// Toggles a fenced code block around the touched lines, or removes the fences of the enclosing block.
    public static func toggle(in text: String, selection: EditorSelection, language: String = "") -> TextEdit {
        let ns = text as NSString
        let selection = selection.clamped(toLength: ns.length)
        if let block = enclosingBlock(in: text, selection: selection) {
            return EditApplier.apply([.delete(block.openRange), .delete(block.closeRange)], to: text, selection: selection)
        }
        let lines = ns.touchedLineRanges(for: selection)
        guard let first = lines.first, let last = lines.last else { return TextEdit(text: text, selection: selection) }
        let start = first.location
        let end = last.location + last.length
        if start == end {
            let insertion = "```\(language)\n\n```"
            return EditApplier.apply([.insert(insertion, at: start)], to: text, selection: selection,
                                     override: .caret(start + ("```\(language)\n" as NSString).length))
        }
        return EditApplier.apply(
            [.insert("```\(language)\n", at: start), .insert("\n```", at: end)],
            to: text,
            selection: selection
        )
    }
}

/// Masked link `[label](url)` support.
public struct MaskedLink: Equatable, Sendable {
    public var label: String
    public var url: String
    public var range: NSRange
}

public enum LinkFormatter {
    /// Whether the string looks like an absolute http(s) URL suitable for a masked link.
    public static func isWebURL(_ candidate: String) -> Bool {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: { $0.isWhitespace }),
              let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty else { return false }
        return true
    }

    /// All masked links in the text.
    public static func links(in text: String) -> [MaskedLink] {
        let ns = text as NSString
        guard let regex = try? NSRegularExpression(pattern: #"\[([^\[\]\n]*)\]\((<?https?://[^\s)]+>?)\)"#) else { return [] }
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
            var url = ns.substring(with: match.range(at: 2))
            if url.hasPrefix("<") && url.hasSuffix(">") { url = String(url.dropFirst().dropLast()) }
            return MaskedLink(label: ns.substring(with: match.range(at: 1)), url: url, range: match.range)
        }
    }

    /// The masked link touched by the selection or caret, if any.
    public static func link(in text: String, selection: EditorSelection) -> MaskedLink? {
        links(in: text).first { link in
            selection.location >= link.range.location && selection.end <= link.range.location + link.range.length
        }
    }

    /// Inserts a new masked link or replaces the link under the selection.
    /// - Parameters:
    ///   - label: Desired label; when `nil`, the selected text (or existing label / URL) is used.
    public static func apply(url rawURL: String, label: String?, in text: String, selection: EditorSelection) -> TextEdit {
        let ns = text as NSString
        let selection = selection.clamped(toLength: ns.length)
        let url = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = link(in: text, selection: selection) {
            let newLabel = (label?.isEmpty == false ? label! : existing.label)
            let replacement = "[\(newLabel)](\(url))"
            let override = EditorSelection(location: existing.range.location + 1, length: (newLabel as NSString).length)
            return EditApplier.apply([Replacement(range: existing.range, text: replacement)], to: text, selection: selection, override: override)
        }
        let core = InlineFormatter.trimWhitespace(ns, range: selection.nsRange)
        let selected = ns.substring(with: core)
        let finalLabel: String
        if let label, !label.isEmpty { finalLabel = label }
        else if !selected.isEmpty { finalLabel = selected }
        else { finalLabel = url }
        let replacement = "[\(finalLabel)](\(url))"
        let location = core.length > 0 ? core.location : selection.location
        let range = core.length > 0 ? core : NSRange(location: selection.location, length: 0)
        let override = EditorSelection(location: location + 1, length: (finalLabel as NSString).length)
        return EditApplier.apply([Replacement(range: range, text: replacement)], to: text, selection: selection, override: override)
    }

    /// Removes the masked link under the selection, keeping its label.
    public static func unlink(in text: String, selection: EditorSelection) -> TextEdit {
        guard let existing = link(in: text, selection: selection) else { return TextEdit(text: text, selection: selection) }
        let override = EditorSelection(location: existing.range.location, length: (existing.label as NSString).length)
        return EditApplier.apply([Replacement(range: existing.range, text: existing.label)], to: text, selection: selection, override: override)
    }
}
