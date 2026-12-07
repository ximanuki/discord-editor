import Foundation

/// Discord inline styles that are expressed with symmetric markers.
public enum InlineStyle: String, CaseIterable, Sendable, Codable {
    case bold
    case italic
    case underline
    case strikethrough
    case spoiler
    case code

    /// The canonical marker inserted when wrapping.
    public var marker: String {
        switch self {
        case .bold: "**"
        case .italic: "*"
        case .underline: "__"
        case .strikethrough: "~~"
        case .spoiler: "||"
        case .code: "`"
        }
    }

    /// Short Japanese label used by toolbars.
    public var label: String {
        switch self {
        case .bold: "B"
        case .italic: "I"
        case .underline: "U"
        case .strikethrough: "S"
        case .spoiler: "伏"
        case .code: "</>"
        }
    }
}

/// A recognised marker token inside the text.
struct MarkerToken: Equatable {
    var style: InlineStyle
    var range: NSRange
}

/// A run of identical marker characters, e.g. `***` or `~~`.
struct MarkerRun {
    var character: unichar
    var range: NSRange
    /// Styles contained in this run, inner-most first (closest to the wrapped text).
    var styles: [InlineStyle]
}

enum MarkerGrammar {
    static let star: unichar = 0x2A   // *
    static let underscore: unichar = 0x5F // _
    static let tilde: unichar = 0x7E  // ~
    static let pipe: unichar = 0x7C   // |
    static let backtick: unichar = 0x60 // `
    static let backslash: unichar = 0x5C

    static func isMarkerCharacter(_ c: unichar) -> Bool {
        c == star || c == underscore || c == tilde || c == pipe || c == backtick
    }

    /// Decomposes a run of `count` identical marker characters into styles (inner-most first).
    static func styles(for character: unichar, count: Int) -> [InlineStyle]? {
        switch (character, count) {
        case (star, 1): [.italic]
        case (star, 2): [.bold]
        case (star, 3): [.bold, .italic]
        case (underscore, 1): [.italic]
        case (underscore, 2): [.underline]
        case (underscore, 3): [.underline, .italic]
        case (tilde, 2): [.strikethrough]
        case (pipe, 2): [.spoiler]
        case (backtick, 1): [.code]
        default: nil
        }
    }

    static func markerLength(_ style: InlineStyle) -> Int {
        switch style {
        case .italic, .code: 1
        default: 2
        }
    }

    /// Tokens found by walking *outward* from `position` towards the left (before the selection).
    /// Returned inner-most first.
    static func leftTokens(in ns: NSString, endingAt position: Int, limit: Int) -> [MarkerToken] {
        var tokens: [MarkerToken] = []
        var pos = position
        while pos > limit, let c = ns.unichar(at: pos - 1), isMarkerCharacter(c) {
            var start = pos - 1
            while start - 1 >= limit, ns.unichar(at: start - 1) == c { start -= 1 }
            if start - 1 >= limit, ns.unichar(at: start - 1) == backslash { break }
            guard let styles = styles(for: c, count: pos - start) else { break }
            var cursor = pos
            for style in styles {
                let len = markerLength(style)
                tokens.append(MarkerToken(style: style, range: NSRange(location: cursor - len, length: len)))
                cursor -= len
            }
            pos = start
        }
        return tokens
    }

    /// Tokens found by walking outward from `position` towards the right (after the selection). Inner-most first.
    static func rightTokens(in ns: NSString, startingAt position: Int, limit: Int) -> [MarkerToken] {
        var tokens: [MarkerToken] = []
        var pos = position
        while pos < limit, let c = ns.unichar(at: pos), isMarkerCharacter(c) {
            var end = pos + 1
            while end < limit, ns.unichar(at: end) == c { end += 1 }
            guard let styles = styles(for: c, count: end - pos) else { break }
            var cursor = pos
            for style in styles {
                let len = markerLength(style)
                tokens.append(MarkerToken(style: style, range: NSRange(location: cursor, length: len)))
                cursor += len
            }
            pos = end
        }
        return tokens
    }

    /// Tokens found walking *inward* from the selection start. Outer-most first.
    static func leadingInnerTokens(in ns: NSString, from start: Int, limit: Int) -> [MarkerToken] {
        var tokens: [MarkerToken] = []
        var pos = start
        while pos < limit, let c = ns.unichar(at: pos), isMarkerCharacter(c) {
            var end = pos + 1
            while end < limit, ns.unichar(at: end) == c { end += 1 }
            guard let styles = styles(for: c, count: end - pos) else { break }
            // styles are inner-most first; walking inward we meet the outer-most first.
            var cursor = pos
            for style in styles.reversed() {
                let len = markerLength(style)
                tokens.append(MarkerToken(style: style, range: NSRange(location: cursor, length: len)))
                cursor += len
            }
            pos = end
        }
        return tokens
    }

    /// Tokens found walking inward from the selection end. Outer-most first.
    static func trailingInnerTokens(in ns: NSString, from end: Int, limit: Int) -> [MarkerToken] {
        var tokens: [MarkerToken] = []
        var pos = end
        while pos > limit, let c = ns.unichar(at: pos - 1), isMarkerCharacter(c) {
            var start = pos - 1
            while start - 1 >= limit, ns.unichar(at: start - 1) == c { start -= 1 }
            guard let styles = styles(for: c, count: pos - start) else { break }
            var cursor = pos
            for style in styles.reversed() {
                let len = markerLength(style)
                tokens.append(MarkerToken(style: style, range: NSRange(location: cursor - len, length: len)))
                cursor -= len
            }
            pos = start
        }
        return tokens
    }

    /// Finds the first depth at which both sides carry `style`, requiring every shallower depth to match too.
    static func matchingPair(_ left: [MarkerToken], _ right: [MarkerToken], style: InlineStyle) -> (MarkerToken, MarkerToken)? {
        for index in 0..<min(left.count, right.count) {
            guard left[index].style == right[index].style else { return nil }
            if left[index].style == style { return (left[index], right[index]) }
        }
        return nil
    }

    static func isWordCharacter(_ c: unichar) -> Bool {
        guard let scalar = UnicodeScalar(c) else { return false }
        return CharacterSet.alphanumerics.contains(scalar)
    }

    /// All marker runs on a line, skipping escaped characters and the contents of inline code spans.
    static func runs(in ns: NSString, line: NSRange) -> [MarkerRun] {
        var runs: [MarkerRun] = []
        var index = line.location
        let end = line.location + line.length
        var inCode = false
        while index < end {
            guard let c = ns.unichar(at: index) else { break }
            if c == backslash { index += 2; continue }
            guard isMarkerCharacter(c) else { index += 1; continue }
            var stop = index + 1
            while stop < end, ns.unichar(at: stop) == c { stop += 1 }
            let count = stop - index
            if c == backtick, count == 1 {
                inCode.toggle()
                runs.append(MarkerRun(character: c, range: NSRange(location: index, length: 1), styles: [.code]))
            } else if !inCode, let styles = styles(for: c, count: count) {
                // A lone `*`/`-` style bullet at line start followed by a space is not a marker.
                let isBullet = c == star && count == 1 && index == line.location && ns.unichar(at: stop) == 0x20
                let spaced = (ns.unichar(at: index - 1)?.isWhitespaceOrNewline ?? true) && (ns.unichar(at: stop)?.isWhitespaceOrNewline ?? true) && index > line.location
                let intraword = c == underscore && count == 1
                    && (ns.unichar(at: index - 1).map(isWordCharacter) ?? false)
                    && (ns.unichar(at: stop).map(isWordCharacter) ?? false)
                if !isBullet && !spaced && !intraword {
                    runs.append(MarkerRun(character: c, range: NSRange(location: index, length: count), styles: styles))
                }
            }
            index = stop
        }
        return runs
    }
}

/// The plan describing how a toggle would modify the text.
struct InlinePlan {
    enum Kind { case unwrapOutside, unwrapInside, unwrapEnclosing, wrap, insertEmpty }
    var kind: Kind
    var replacements: [Replacement]
    var selectionOverride: EditorSelection?

    var isUnwrap: Bool { kind == .unwrapOutside || kind == .unwrapInside || kind == .unwrapEnclosing }
}

/// Smart, nesting-aware toggling of Discord inline markers.
public enum InlineFormatter {
    /// Toggles `style` for the selection: wraps plain text, unwraps already-formatted text, preserves other nested markers.
    public static func toggle(_ style: InlineStyle, in text: String, selection: EditorSelection) -> TextEdit {
        let ns = text as NSString
        let selection = selection.clamped(toLength: ns.length)
        let segments = segmentsForSelection(ns, selection: selection)

        if segments.count <= 1 {
            let plan = self.plan(style, ns: ns, segment: segments.first ?? selection, original: selection)
            return EditApplier.apply(plan.replacements, to: text, selection: selection, override: plan.selectionOverride)
        }

        // Multi-line: treat every non-empty line segment independently but decide wrap/unwrap collectively.
        let plans = segments.map { plan(style, ns: ns, segment: $0, original: $0) }
        let allOn = plans.allSatisfy(\.isUnwrap)
        var replacements: [Replacement] = []
        for plan in plans where plan.isUnwrap == allOn {
            replacements.append(contentsOf: plan.replacements)
        }
        return EditApplier.apply(replacements, to: text, selection: selection)
    }

    /// Whether the given style is currently applied to the selection / caret.
    public static func isActive(_ style: InlineStyle, in text: String, selection: EditorSelection) -> Bool {
        let ns = text as NSString
        let selection = selection.clamped(toLength: ns.length)
        let segments = segmentsForSelection(ns, selection: selection)
        if segments.count <= 1 {
            return plan(style, ns: ns, segment: segments.first ?? selection, original: selection).isUnwrap
        }
        return segments.allSatisfy { plan(style, ns: ns, segment: $0, original: $0).isUnwrap }
    }

    /// All inline styles active at the selection.
    public static func activeStyles(in text: String, selection: EditorSelection) -> Set<InlineStyle> {
        Set(InlineStyle.allCases.filter { isActive($0, in: text, selection: selection) })
    }

    /// Removes every inline marker (and ANSI SGR sequence) inside the selection, plus markers wrapping it.
    public static func clearFormatting(in text: String, selection: EditorSelection) -> TextEdit {
        let ns = text as NSString
        let selection = selection.clamped(toLength: ns.length)
        var replacements: [Replacement] = []

        // Markers directly wrapping the selection (all matching depths).
        let line = ns.lineContentRange(at: selection.location)
        let left = MarkerGrammar.leftTokens(in: ns, endingAt: selection.location, limit: line.location)
        let lineEnd = ns.lineContentRange(at: selection.end)
        let right = MarkerGrammar.rightTokens(in: ns, startingAt: selection.end, limit: lineEnd.location + lineEnd.length)
        for index in 0..<min(left.count, right.count) where left[index].style == right[index].style {
            replacements.append(.delete(left[index].range))
            replacements.append(.delete(right[index].range))
        }
        if selection.isEmpty {
            // Caret: unwrap every enclosing pair on the line.
            for style in InlineStyle.allCases {
                if let pair = enclosingPair(style, ns: ns, segment: selection) {
                    replacements.append(.delete(pair.0.range))
                    replacements.append(.delete(pair.1.range))
                }
            }
        } else {
            for lineRange in ns.touchedLineRanges(for: selection) {
                let clipped = NSIntersectionRange(lineRange, selection.nsRange)
                guard clipped.length > 0 else { continue }
                for run in MarkerGrammar.runs(in: ns, line: lineRange) {
                    let inter = NSIntersectionRange(run.range, clipped)
                    if inter.length == run.range.length {
                        replacements.append(.delete(run.range))
                    }
                }
            }
            // ANSI escape sequences.
            for range in ANSIParser.sgrRanges(in: ns.substring(with: selection.nsRange)) {
                replacements.append(.delete(NSRange(location: range.location + selection.location, length: range.length)))
            }
        }
        return EditApplier.apply(removeOverlaps(replacements), to: text, selection: selection)
    }

    // MARK: - Planning

    static func segmentsForSelection(_ ns: NSString, selection: EditorSelection) -> [EditorSelection] {
        guard selection.length > 0 else { return [selection] }
        let lines = ns.touchedLineRanges(for: selection)
        guard lines.count > 1 else { return [selection] }
        var segments: [EditorSelection] = []
        for line in lines {
            let inter = NSIntersectionRange(line, selection.nsRange)
            let trimmed = trimWhitespace(ns, range: shrinkMarkers(ns, range: trimWhitespace(ns, range: inter)))
            if trimmed.length > 0 { segments.append(EditorSelection(trimmed)) }
        }
        return segments.isEmpty ? [selection] : segments
    }

    /// Shrinks a range past marker runs at its edges so per-line segments land on the content.
    static func shrinkMarkers(_ ns: NSString, range: NSRange) -> NSRange {
        var start = range.location
        var end = range.location + range.length
        while start < end, MarkerGrammar.isMarkerCharacter(ns.character(at: start)) { start += 1 }
        while end > start, MarkerGrammar.isMarkerCharacter(ns.character(at: end - 1)) { end -= 1 }
        return start < end ? NSRange(location: start, length: end - start) : range
    }

    static func trimWhitespace(_ ns: NSString, range: NSRange) -> NSRange {
        var start = range.location
        var end = range.location + range.length
        while start < end, ns.character(at: start).isWhitespaceOrNewline { start += 1 }
        while end > start, ns.character(at: end - 1).isWhitespaceOrNewline { end -= 1 }
        return NSRange(location: start, length: end - start)
    }

    static func plan(_ style: InlineStyle, ns: NSString, segment: EditorSelection, original: EditorSelection) -> InlinePlan {
        let line = ns.lineContentRange(at: segment.location)
        let lineEndRange = ns.lineContentRange(at: segment.end)
        let lineEnd = lineEndRange.location + lineEndRange.length

        // 1. Selection includes the markers themselves: `[**text**]`.
        if segment.length > 0 {
            let leading = MarkerGrammar.leadingInnerTokens(in: ns, from: segment.location, limit: segment.end)
            let consumed = leading.reduce(0) { $0 + $1.range.length }
            let trailing = MarkerGrammar.trailingInnerTokens(in: ns, from: segment.end, limit: segment.location + consumed)
            if let pair = MarkerGrammar.matchingPair(leading, trailing, style: style),
               pair.0.range.location + pair.0.range.length <= pair.1.range.location {
                return InlinePlan(kind: .unwrapInside, replacements: [.delete(pair.0.range), .delete(pair.1.range)])
            }
        }

        // 2. Markers directly surround the selection / caret: `**[text]**`.
        let left = MarkerGrammar.leftTokens(in: ns, endingAt: segment.location, limit: line.location)
        let right = MarkerGrammar.rightTokens(in: ns, startingAt: segment.end, limit: lineEnd)
        if let pair = MarkerGrammar.matchingPair(left, right, style: style) {
            return InlinePlan(kind: .unwrapOutside, replacements: [.delete(pair.0.range), .delete(pair.1.range)])
        }

        // 3. Caret or partial selection inside a formatted span: `**te|xt**`.
        if let pair = enclosingPair(style, ns: ns, segment: segment) {
            return InlinePlan(kind: .unwrapEnclosing, replacements: [.delete(pair.0.range), .delete(pair.1.range)])
        }

        // 4. Wrap, keeping leading/trailing whitespace and newlines outside the markers.
        let marker = style.marker
        let markerLength = (marker as NSString).length
        let core = trimWhitespace(ns, range: segment.nsRange)
        if core.length == 0 {
            let at = segment.isEmpty ? segment.location : segment.end
            return InlinePlan(
                kind: .insertEmpty,
                replacements: [.insert(marker + marker, at: at)],
                selectionOverride: .caret(at + markerLength)
            )
        }
        var open = marker
        var close = marker
        if style == .code, ns.substring(with: core).contains("`") {
            open = "`` "
            close = " ``"
        }
        let replacements: [Replacement] = [
            .insert(open, at: core.location),
            .insert(close, at: core.location + core.length),
        ]
        let override = segment == original
            ? EditorSelection(location: core.location + (open as NSString).length, length: core.length)
            : nil
        return InlinePlan(kind: .wrap, replacements: replacements, selectionOverride: override)
    }

    /// Finds the innermost pair of `style` markers on the line that encloses the segment.
    static func enclosingPair(_ style: InlineStyle, ns: NSString, segment: EditorSelection) -> (MarkerToken, MarkerToken)? {
        let line = ns.lineContentRange(at: segment.location)
        guard segment.end <= line.location + line.length else { return nil }
        var occurrences: [MarkerToken] = []
        for run in MarkerGrammar.runs(in: ns, line: line) where run.styles.contains(style) {
            let len = MarkerGrammar.markerLength(style)
            occurrences.append(MarkerToken(style: style, range: NSRange(location: run.range.location, length: len)))
        }
        var index = 0
        while index + 1 < occurrences.count {
            let open = occurrences[index]
            let close = occurrences[index + 1]
            if open.range.location + open.range.length <= segment.location && close.range.location >= segment.end {
                return (open, close)
            }
            index += 2
        }
        return nil
    }

    static func removeOverlaps(_ replacements: [Replacement]) -> [Replacement] {
        var result: [Replacement] = []
        for replacement in EditApplier.normalized(replacements) {
            if let last = result.last, NSIntersectionRange(last.range, replacement.range).length > 0 {
                // merge overlapping deletions
                let union = NSUnionRange(last.range, replacement.range)
                result[result.count - 1] = .delete(union)
                continue
            }
            result.append(replacement)
        }
        return result
    }
}
