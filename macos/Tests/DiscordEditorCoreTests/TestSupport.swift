import Foundation
@testable import DiscordEditorCore

/// Marked-text helper: `[` and `]` mark the selection, `|` marks a caret.
/// e.g. `"say [hello] world"` → text "say hello world", selection {4, 5}.
struct Marked: Equatable, CustomStringConvertible {
    var text: String
    var selection: EditorSelection

    init(_ marked: String) {
        var out = ""
        var start: Int?
        var end: Int?
        var utf16 = 0
        for ch in marked {
            switch ch {
            case "[" where start == nil: start = utf16
            case "]" where start != nil && end == nil: end = utf16
            case "|" where start == nil: start = utf16; end = utf16
            default:
                out.append(ch)
                utf16 += String(ch).utf16.count
            }
        }
        text = out
        let s = start ?? utf16
        let e = end ?? s
        selection = EditorSelection(location: s, length: e - s)
    }

    init(edit: TextEdit) {
        text = edit.text
        selection = edit.selection
    }

    /// Renders back to the marked notation.
    var description: String {
        let ns = text as NSString
        let before = ns.substring(to: selection.location)
        let inner = ns.substring(with: selection.nsRange)
        let after = ns.substring(from: selection.end)
        return selection.isEmpty ? before + "|" + after : before + "[" + inner + "]" + after
    }
}

func toggled(_ style: InlineStyle, _ marked: String) -> String {
    let m = Marked(marked)
    return Marked(edit: InlineFormatter.toggle(style, in: m.text, selection: m.selection)).description
}

func lineToggled(_ prefix: LinePrefix, _ marked: String) -> String {
    let m = Marked(marked)
    return Marked(edit: LineFormatter.toggle(prefix, in: m.text, selection: m.selection)).description
}

func command(_ command: FormattingCommand, _ marked: String) -> String {
    let m = Marked(marked)
    return Marked(edit: FormattingEngine.apply(command, to: m.text, selection: m.selection)).description
}
