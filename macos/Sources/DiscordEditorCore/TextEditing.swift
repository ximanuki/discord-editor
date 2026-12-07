import Foundation

/// A selection expressed in UTF-16 code units, matching `NSRange` semantics used by `NSTextView`.
public struct EditorSelection: Equatable, Hashable, Sendable, CustomStringConvertible {
    public var location: Int
    public var length: Int

    public init(location: Int, length: Int = 0) {
        self.location = max(0, location)
        self.length = max(0, length)
    }

    public init(_ range: NSRange) {
        self.init(location: range.location, length: range.length)
    }

    public static func caret(_ location: Int) -> EditorSelection { EditorSelection(location: location, length: 0) }

    public var end: Int { location + length }
    public var isEmpty: Bool { length == 0 }
    public var nsRange: NSRange { NSRange(location: location, length: length) }
    public var description: String { "{\(location), \(length)}" }

    /// Clamps the selection so it fits inside a text with the given UTF-16 length.
    public func clamped(toLength total: Int) -> EditorSelection {
        let start = min(max(0, location), total)
        let stop = min(max(start, end), total)
        return EditorSelection(location: start, length: stop - start)
    }
}

/// The result of a formatting operation: the full new text plus the selection that should follow it.
public struct TextEdit: Equatable, Sendable {
    public var text: String
    public var selection: EditorSelection

    public init(text: String, selection: EditorSelection) {
        self.text = text
        self.selection = selection
    }
}

/// A single replacement in UTF-16 coordinates of the *original* text.
struct Replacement: Equatable, Sendable {
    var range: NSRange
    var text: String

    static func insert(_ text: String, at location: Int) -> Replacement {
        Replacement(range: NSRange(location: location, length: 0), text: text)
    }

    static func delete(_ range: NSRange) -> Replacement {
        Replacement(range: range, text: "")
    }

    var delta: Int { (text as NSString).length - range.length }
}

enum EditApplier {
    /// Applies non-overlapping replacements (any order) and maps the old selection into the new text.
    /// The start of the selection sticks *after* insertions made exactly at it; the end sticks *before* them,
    /// so wrapping `[a, b)` with markers keeps exactly the wrapped content selected.
    static func apply(_ replacements: [Replacement], to text: String, selection: EditorSelection, override: EditorSelection? = nil) -> TextEdit {
        let sorted = normalized(replacements)
        let result = NSMutableString(string: text)
        for replacement in sorted.reversed() {
            result.replaceCharacters(in: replacement.range, with: replacement.text)
        }
        let newText = result as String
        let newSelection: EditorSelection
        if let override {
            newSelection = override
        } else {
            let start = map(selection.location, through: sorted, stickAfterInsertion: true)
            var end = map(selection.end, through: sorted, stickAfterInsertion: selection.isEmpty)
            if end < start { end = start }
            newSelection = EditorSelection(location: start, length: end - start)
        }
        return TextEdit(text: newText, selection: newSelection.clamped(toLength: result.length))
    }

    static func normalized(_ replacements: [Replacement]) -> [Replacement] {
        // Remove exact duplicates, sort by location (insertions before deletions at same location).
        var seen = Set<String>()
        var unique: [Replacement] = []
        for replacement in replacements {
            let key = "\(replacement.range.location):\(replacement.range.length):\(replacement.text)"
            if seen.insert(key).inserted { unique.append(replacement) }
        }
        return unique.sorted {
            if $0.range.location != $1.range.location { return $0.range.location < $1.range.location }
            return $0.range.length < $1.range.length
        }
    }

    static func map(_ position: Int, through replacements: [Replacement], stickAfterInsertion: Bool) -> Int {
        var delta = 0
        for replacement in replacements {
            let range = replacement.range
            if range.length == 0 {
                if range.location < position || (range.location == position && stickAfterInsertion) {
                    delta += (replacement.text as NSString).length
                }
            } else if range.location + range.length <= position {
                delta += replacement.delta
            } else if range.location < position {
                // Position falls inside a replaced range: collapse to the start of that range.
                return range.location + delta
            }
        }
        return position + delta
    }
}

extension NSString {
    func unichar(at index: Int) -> unichar? {
        guard index >= 0, index < length else { return nil }
        return character(at: index)
    }

    /// Range of the line containing `index` without its trailing newline.
    func lineContentRange(at index: Int) -> NSRange {
        let safe = min(max(0, index), length)
        var start = 0
        var end = 0
        var contentsEnd = 0
        getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: safe, length: 0))
        return NSRange(location: start, length: contentsEnd - start)
    }

    /// Content range of the line at `index` plus the location just past its terminator (`\n`, `\r\n` or `\r`).
    func lineBounds(at index: Int) -> (content: NSRange, end: Int) {
        let safe = min(max(0, index), length)
        var start = 0
        var end = 0
        var contentsEnd = 0
        getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: safe, length: 0))
        return (NSRange(location: start, length: contentsEnd - start), end)
    }

    /// Content ranges (without newlines) for every line touched by the selection.
    /// A non-empty selection that ends exactly at the start of a line does not touch that line.
    func touchedLineRanges(for selection: EditorSelection) -> [NSRange] {
        var ranges: [NSRange] = []
        var effectiveEnd = min(selection.end, length)
        if selection.length > 0, effectiveEnd > selection.location, character(at: effectiveEnd - 1).isNewline {
            effectiveEnd -= 1
            if effectiveEnd > selection.location, character(at: effectiveEnd) == 0x0A, character(at: effectiveEnd - 1) == 0x0D {
                effectiveEnd -= 1
            }
        }
        var cursor = min(selection.location, length)
        while true {
            let (line, next) = lineBounds(at: cursor)
            ranges.append(line)
            // Advance past the real terminator; stop at the end of text or past the selection.
            if next <= cursor || line.location + line.length >= length { break }
            if next > effectiveEnd { break }
            cursor = next
        }
        return ranges
    }
}

/// Line-ending normalisation applied at every input boundary (typing/paste, library load).
public enum LineEndings {
    /// UTF-16 units that NSString treats as line breaks but Discord's Markdown does not: CR, NEL, LS, PS.
    static let foreignBreaks: Set<UInt16> = [0x0D, 0x85, 0x2028, 0x2029]

    /// True when the text contains a line break other than `\n`.
    public static func needsNormalization(_ text: String) -> Bool {
        // Note: "\r\n" is a single Character in Swift, so check UTF-16 units.
        text.utf16.contains { foreignBreaks.contains($0) }
    }

    /// Converts `\r\n`, lone `\r`, U+0085, U+2028 and U+2029 to `\n`.
    public static func normalize(_ text: String) -> String {
        guard needsNormalization(text) else { return text }
        return text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{0085}", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{2029}", with: "\n")
    }
}

extension unichar {
    var isWhitespaceOrNewline: Bool { self == 0x20 || self == 0x09 || self == 0x0A || self == 0x0D || self == 0x3000 }
    var isNewline: Bool { self == 0x0A || self == 0x0D || self == 0x85 || self == 0x2028 || self == 0x2029 }
}

/// Chooses which side of the selection the floating format bar should sit on, so it covers blank space
/// rather than the neighbouring text.
public enum FloatingBarPlacement {
    public enum Side: Equatable, Sendable { case above, below }

    /// Below only when the line above has text and the line below is blank (or the document ends);
    /// otherwise above (the conventional side).
    public static func preferredSide(lineAboveIsBlank: Bool, lineBelowIsBlank: Bool) -> Side {
        (!lineAboveIsBlank && lineBelowIsBlank) ? .below : .above
    }

    /// Whether the logical lines immediately above the first and below the last selected line are blank.
    /// A missing line (start / end of the document) counts as blank.
    public static func adjacentLinesBlank(in text: String, selection: EditorSelection) -> (above: Bool, below: Bool) {
        let ns = text as NSString
        let selection = selection.clamped(toLength: ns.length)
        func isBlank(_ range: NSRange) -> Bool {
            ns.substring(with: range).trimmingCharacters(in: .whitespaces).isEmpty
        }
        let first = ns.lineBounds(at: selection.location).content
        let above = first.location == 0 ? true : isBlank(ns.lineBounds(at: first.location - 1).content)
        let lastIndex = selection.isEmpty ? selection.location : max(selection.location, selection.end - 1)
        let (last, next) = ns.lineBounds(at: lastIndex)
        let below: Bool
        if next <= last.location + last.length { below = true } // no terminator: last line of the document
        else if next >= ns.length { below = true }               // trailing newline: empty final line
        else { below = isBlank(ns.lineBounds(at: next).content) }
        return (above, below)
    }

    public static func preferredSide(in text: String, selection: EditorSelection) -> Side {
        let flags = adjacentLinesBlank(in: text, selection: selection)
        return preferredSide(lineAboveIsBlank: flags.above, lineBelowIsBlank: flags.below)
    }
}
