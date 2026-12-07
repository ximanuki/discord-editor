import Foundation

/// An sRGB colour as a hex triple, independent of any UI framework.
public struct HexColor: Equatable, Hashable, Sendable, CustomStringConvertible {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(hex: UInt32) {
        red = UInt8((hex >> 16) & 0xFF)
        green = UInt8((hex >> 8) & 0xFF)
        blue = UInt8(hex & 0xFF)
    }

    public var hexString: String { String(format: "#%02x%02x%02x", red, green, blue) }
    public var description: String { hexString }
}

/// Discord's eight supported ANSI foreground colours (SGR 30–37).
public enum ANSIForeground: Int, CaseIterable, Sendable, Codable, Identifiable {
    case gray = 30, red, green, yellow, blue, pink, cyan, white

    public var id: Int { rawValue }
    public var code: Int { rawValue }

    public var name: String {
        switch self {
        case .gray: "Gray"
        case .red: "Red"
        case .green: "Green"
        case .yellow: "Yellow"
        case .blue: "Blue"
        case .pink: "Pink"
        case .cyan: "Cyan"
        case .white: "White"
        }
    }

    public var japaneseName: String {
        switch self {
        case .gray: "グレー"
        case .red: "赤"
        case .green: "緑"
        case .yellow: "黄"
        case .blue: "青"
        case .pink: "ピンク"
        case .cyan: "シアン"
        case .white: "白"
        }
    }

    /// The colour Discord's client renders for this code.
    public var color: HexColor {
        switch self {
        case .gray: HexColor(hex: 0x4F545C)
        case .red: HexColor(hex: 0xDC322F)
        case .green: HexColor(hex: 0x859900)
        case .yellow: HexColor(hex: 0xB58900)
        case .blue: HexColor(hex: 0x268BD2)
        case .pink: HexColor(hex: 0xD33682)
        case .cyan: HexColor(hex: 0x2AA198)
        case .white: HexColor(hex: 0xFFFFFF)
        }
    }
}

/// Discord's eight supported ANSI background colours (SGR 40–47).
public enum ANSIBackground: Int, CaseIterable, Sendable, Codable, Identifiable {
    case fireflyDarkBlue = 40, orange, marbleBlue, grayishTurquoise, gray, indigo, lightGray, white

    public var id: Int { rawValue }
    public var code: Int { rawValue }

    public var name: String {
        switch self {
        case .fireflyDarkBlue: "Firefly Dark Blue"
        case .orange: "Orange"
        case .marbleBlue: "Marble Blue"
        case .grayishTurquoise: "Greyish Turquoise"
        case .gray: "Gray"
        case .indigo: "Indigo"
        case .lightGray: "Light Gray"
        case .white: "White"
        }
    }

    public var japaneseName: String {
        switch self {
        case .fireflyDarkBlue: "紺"
        case .orange: "橙"
        case .marbleBlue: "灰青"
        case .grayishTurquoise: "青緑灰"
        case .gray: "灰"
        case .indigo: "藍"
        case .lightGray: "薄灰"
        case .white: "白"
        }
    }

    public var color: HexColor {
        switch self {
        case .fireflyDarkBlue: HexColor(hex: 0x002B36)
        case .orange: HexColor(hex: 0xCB4B16)
        case .marbleBlue: HexColor(hex: 0x586E75)
        case .grayishTurquoise: HexColor(hex: 0x657B83)
        case .gray: HexColor(hex: 0x839496)
        case .indigo: HexColor(hex: 0x6C71C4)
        case .lightGray: HexColor(hex: 0x93A1A1)
        case .white: HexColor(hex: 0xFDF6E3)
        }
    }
}

/// A combination of SGR attributes Discord understands.
public struct ANSIStyle: Equatable, Hashable, Sendable, Codable {
    public var foreground: ANSIForeground?
    public var background: ANSIBackground?
    public var bold: Bool
    public var underline: Bool

    public init(foreground: ANSIForeground? = nil, background: ANSIBackground? = nil, bold: Bool = false, underline: Bool = false) {
        self.foreground = foreground
        self.background = background
        self.bold = bold
        self.underline = underline
    }

    public static let plain = ANSIStyle()
    public var isPlain: Bool { self == .plain }

    /// SGR parameter list, e.g. `[1, 4, 31, 40]`.
    public var codes: [Int] {
        var codes: [Int] = []
        if bold { codes.append(1) }
        if underline { codes.append(4) }
        if let foreground { codes.append(foreground.code) }
        if let background { codes.append(background.code) }
        return codes.isEmpty ? [0] : codes
    }

    /// The escape sequence using a real ESC (0x1B) byte, e.g. `"\u{1B}[1;31m"`.
    public var escapeSequence: String { ANSI.escape + "[" + codes.map(String.init).joined(separator: ";") + "m" }
}

public enum ANSI {
    public static let escape = "\u{1B}"
    public static let reset = "\u{1B}[0m"
}

/// A run of text sharing one ANSI style.
public struct ANSISpan: Equatable, Sendable {
    public var text: String
    public var style: ANSIStyle

    public init(text: String, style: ANSIStyle = .plain) {
        self.text = text
        self.style = style
    }
}

/// Parses Discord-flavoured ANSI SGR sequences (`ESC [ params m`).
public enum ANSIParser {
    public static func parse(_ text: String) -> [ANSISpan] {
        var spans: [ANSISpan] = []
        var style = ANSIStyle.plain
        var buffer = ""
        let scalars = Array(text.unicodeScalars)
        var index = 0

        func flush() {
            guard !buffer.isEmpty else { return }
            if let last = spans.last, last.style == style {
                spans[spans.count - 1].text += buffer
            } else {
                spans.append(ANSISpan(text: buffer, style: style))
            }
            buffer = ""
        }

        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == "\u{1B}", index + 1 < scalars.count, scalars[index + 1] == "[" {
                var cursor = index + 2
                var params = ""
                var valid = false
                while cursor < scalars.count {
                    let c = scalars[cursor]
                    if c == "m" { valid = true; break }
                    if (c.value >= 0x30 && c.value <= 0x39) || c == ";" { params.unicodeScalars.append(c); cursor += 1; continue }
                    break
                }
                if valid {
                    flush()
                    style = apply(params: params, to: style)
                    index = cursor + 1
                    continue
                }
            }
            buffer.unicodeScalars.append(scalar)
            index += 1
        }
        flush()
        return spans
    }

    static func apply(params: String, to current: ANSIStyle) -> ANSIStyle {
        var style = current
        let codes = params.isEmpty ? [0] : params.split(separator: ";", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
        for code in codes {
            switch code {
            case 0: style = .plain
            case 1: style.bold = true
            case 4: style.underline = true
            case 22: style.bold = false
            case 24: style.underline = false
            case 30...37: style.foreground = ANSIForeground(rawValue: code)
            case 39: style.foreground = nil
            case 40...47: style.background = ANSIBackground(rawValue: code)
            case 49: style.background = nil
            default: break
            }
        }
        return style
    }

    /// UTF-16 ranges of every SGR sequence in the text.
    public static func sgrRanges(in text: String) -> [NSRange] {
        guard let regex = try? NSRegularExpression(pattern: "\u{1B}\\[[0-9;]*m") else { return [] }
        return regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range)
    }

    /// The text with every SGR sequence removed.
    public static func stripped(_ text: String) -> String {
        parse(text).map(\.text).joined()
    }
}

/// Builds ANSI-coloured text for Discord's ```` ```ansi ```` blocks.
public enum ANSIFormatter {
    /// Applies a colour/style to the selection.
    /// Inside an existing ```` ```ansi ```` block the selection is wrapped with `ESC[..m … ESC[0m`;
    /// otherwise the selection is placed inside a new fenced ansi block.
    public static func apply(_ style: ANSIStyle, in text: String, selection: EditorSelection) -> TextEdit {
        let ns = text as NSString
        let selection = selection.clamped(toLength: ns.length)
        let sequence = style.escapeSequence
        let seqLength = (sequence as NSString).length

        if let block = CodeBlockFormatter.enclosingBlock(in: text, selection: selection) {
            // Never nest a new fence inside an existing one.
            guard selection.location >= block.contentRange.location,
                  selection.end <= block.contentRange.location + block.contentRange.length else {
                return TextEdit(text: text, selection: selection)
            }
            // A non-ansi block (```` ```js ````) is switched to ```` ```ansi ```` so the colour renders.
            var replacements: [Replacement] = []
            var shift = 0
            if !block.isANSI {
                let openLine = ns.lineBounds(at: block.openRange.location).content
                let languageRange = NSRange(location: openLine.location + 3, length: max(0, openLine.length - 3))
                replacements.append(Replacement(range: languageRange, text: "ansi"))
                shift = 4 - languageRange.length
            }
            if selection.isEmpty {
                replacements.append(.insert(sequence + ANSI.reset, at: selection.location))
                return EditApplier.apply(replacements, to: text, selection: selection,
                                         override: .caret(selection.location + shift + seqLength))
            }
            let core = InlineFormatter.trimWhitespace(ns, range: selection.nsRange)
            replacements.append(.insert(sequence, at: core.location))
            replacements.append(.insert(ANSI.reset, at: core.location + core.length))
            return EditApplier.apply(
                replacements,
                to: text,
                selection: selection,
                override: EditorSelection(location: core.location + shift + seqLength, length: core.length)
            )
        }

        // New fenced block.
        let core = selection.isEmpty ? selection.nsRange : InlineFormatter.trimWhitespace(ns, range: selection.nsRange)
        let selected = ns.substring(with: core)
        let atLineStart = core.location == 0 || ns.character(at: core.location - 1) == 0x0A
        let endIndex = core.location + core.length
        let atLineEnd = endIndex >= ns.length || ns.character(at: endIndex) == 0x0A
        let opening = (atLineStart ? "" : "\n") + "```ansi\n" + sequence
        let closing = ANSI.reset + "\n```" + (atLineEnd ? "" : "\n")
        let replacement = opening + selected + closing
        let override = EditorSelection(location: core.location + (opening as NSString).length, length: core.length)
        return EditApplier.apply([Replacement(range: core, text: replacement)], to: text, selection: selection, override: override)
    }

    /// Removes SGR sequences inside the selection, or inserts a reset at the caret inside an ansi block.
    public static func reset(in text: String, selection: EditorSelection) -> TextEdit {
        let ns = text as NSString
        let selection = selection.clamped(toLength: ns.length)
        if selection.isEmpty {
            guard let block = CodeBlockFormatter.enclosingBlock(in: text, selection: selection), block.isANSI else {
                return TextEdit(text: text, selection: selection)
            }
            return EditApplier.apply([.insert(ANSI.reset, at: selection.location)], to: text, selection: selection,
                                     override: .caret(selection.location + (ANSI.reset as NSString).length))
        }
        let sub = ns.substring(with: selection.nsRange)
        let replacements = ANSIParser.sgrRanges(in: sub).map {
            Replacement.delete(NSRange(location: $0.location + selection.location, length: $0.length))
        }
        return EditApplier.apply(replacements, to: text, selection: selection)
    }

    /// The ANSI style in effect at the caret / selection start inside an ansi block.
    public static func activeStyle(in text: String, selection: EditorSelection) -> ANSIStyle? {
        guard let block = CodeBlockFormatter.enclosingBlock(in: text, selection: selection), block.isANSI else { return nil }
        let ns = text as NSString
        let start = block.contentRange.location
        let upTo = max(start, min(selection.location, block.contentRange.location + block.contentRange.length))
        let prefix = ns.substring(with: NSRange(location: start, length: upTo - start))
        var style = ANSIStyle.plain
        if let regex = try? NSRegularExpression(pattern: "\u{1B}\\[([0-9;]*)m") {
            let pns = prefix as NSString
            for match in regex.matches(in: prefix, range: NSRange(location: 0, length: pns.length)) {
                style = ANSIParser.apply(params: pns.substring(with: match.range(at: 1)), to: style)
            }
        }
        return style
    }
}
