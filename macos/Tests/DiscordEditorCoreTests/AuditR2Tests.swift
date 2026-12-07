import Foundation
import Testing
@testable import DiscordEditorCore

/// Regressions from the R2 blind code audit.
@Suite("Unicode line separators", .timeLimit(.minutes(1)))
struct UnicodeLineSeparatorTests {
    @Test("normalize converts NEL, LS and PS to LF", arguments: ["\u{0085}", "\u{2028}", "\u{2029}", "\r\n", "\r"])
    func normalize(separator: String) {
        let text = "a" + separator + "b" + separator + "c"
        #expect(LineEndings.needsNormalization(text))
        #expect(LineEndings.normalize(text) == "a\nb\nc")
        #expect(!LineEndings.needsNormalization("a\nb"))
    }

    @Test("Parser and editor agree on line breaks for U+2028 / U+2029")
    func parserAgrees() {
        let text = "# 見出し\u{2028}本文\u{2029}> 引用"
        let blocks = MarkdownParser.parse(text)
        #expect(blocks == MarkdownParser.parse("# 見出し\n本文\n> 引用"))
        #expect(blocks.count >= 3)
    }

    @Test("isNewline covers every separator NSString breaks lines on")
    func isNewline() {
        for unit: unichar in [0x0A, 0x0D, 0x85, 0x2028, 0x2029] { #expect(unit.isNewline) }
        #expect(!unichar(0x20).isNewline)
    }

    @Test("Library decode normalises U+2028")
    func libraryDecode() throws {
        let json = #"{"schemaVersion":1,"items":[{"id":"11111111-2222-3333-4444-555555555555","kind":"draft","title":"t","content":"a\u2028b\u2029c","tags":[],"pinned":false,"updatedAt":"2026-12-07T12:00:00Z"}]}"#
        #expect(try LibraryStore.decode(Data(json.utf8)).items[0].content == "a\nb\nc")
    }
}

@Suite("Timestamp tag boundaries")
struct TimestampBoundaryTests {
    let text = "開始：<t:1796644800:F> です"
    var tag: NSRange { (text as NSString).range(of: "<t:1796644800:F>") }

    @Test("Caret exactly at the tag start replaces the tag instead of duplicating it")
    func caretAtStart() {
        let edit = TimestampTag.insert(unix: 1796648400, style: .relative, in: text, selection: .caret(tag.location))
        #expect(edit.text == "開始：<t:1796648400:R> です")
        #expect(TimestampTag.enclosingTag(in: text, selection: .caret(tag.location)) == tag)
    }

    @Test("Caret strictly inside replaces; caret after the closing > inserts a new tag")
    func insideAndAfter() {
        #expect(TimestampTag.enclosingTag(in: text, selection: .caret(tag.location + 4)) == tag)
        let after = tag.location + tag.length
        #expect(TimestampTag.enclosingTag(in: text, selection: .caret(after)) == nil)
        let edit = TimestampTag.insert(unix: 1796648400, style: .relative, in: text, selection: .caret(after))
        #expect(edit.text == "開始：<t:1796644800:F><t:1796648400:R> です")
    }
}

@Suite("ANSI inside other fenced blocks")
struct ANSIFenceTests {
    @Test("Colouring inside ```js switches the fence to ansi without nesting")
    func switchesLanguage() {
        let text = "```js\nconst a = 1\n```"
        let ns = text as NSString
        let target = ns.range(of: "const")
        let edit = ANSIFormatter.apply(ANSIStyle(foreground: .red), in: text, selection: EditorSelection(target))
        #expect(edit.text == "```ansi\n\u{1B}[31mconst\u{1B}[0m a = 1\n```")
        #expect((edit.text as NSString).substring(with: edit.selection.nsRange) == "const")
        #expect(CodeBlockFormatter.fencedBlocks(in: edit.text).count == 1)
    }

    @Test("A selection on a fence line is left unchanged (no nested fence)")
    func fenceLineNoOp() {
        let text = "```js\nx\n```"
        let edit = ANSIFormatter.apply(ANSIStyle(foreground: .red), in: text, selection: EditorSelection(location: 0, length: 5))
        #expect(edit.text == text)
    }

    @Test("Bare ``` block gains the ansi tag")
    func bareFence() {
        let text = "```\nhi\n```"
        let edit = ANSIFormatter.apply(ANSIStyle(foreground: .green), in: text, selection: EditorSelection((text as NSString).range(of: "hi")))
        #expect(edit.text == "```ansi\n\u{1B}[32mhi\u{1B}[0m\n```")
    }
}

@Suite("Floating bar placement")
struct FloatingBarPlacementTests {
    @Test("Side preference from neighbouring blank-line flags", arguments: [
        (false, true, FloatingBarPlacement.Side.below),
        (false, false, .above),
        (true, true, .above),
        (true, false, .above),
    ])
    func preference(above: Bool, below: Bool, expected: FloatingBarPlacement.Side) {
        #expect(FloatingBarPlacement.preferredSide(lineAboveIsBlank: above, lineBelowIsBlank: below) == expected)
    }

    @Test("Blank-line flags read the logical lines around the selection")
    func flags() {
        let text = "one\nsel here\n\nnext"
        let sel = EditorSelection((text as NSString).range(of: "here"))
        #expect(FloatingBarPlacement.adjacentLinesBlank(in: text, selection: sel) == (false, true))
        #expect(FloatingBarPlacement.preferredSide(in: text, selection: sel) == .below)
        // First line: nothing above counts as blank → above.
        #expect(FloatingBarPlacement.adjacentLinesBlank(in: "top\nmid", selection: .caret(1)) == (true, false))
        // Last line without / with a trailing newline: nothing below counts as blank.
        #expect(FloatingBarPlacement.adjacentLinesBlank(in: "a\nlast", selection: EditorSelection(location: 2, length: 4)) == (false, true))
        #expect(FloatingBarPlacement.adjacentLinesBlank(in: "a\nlast\n", selection: EditorSelection(location: 2, length: 4)) == (false, true))
        // Whitespace-only neighbours are blank.
        #expect(FloatingBarPlacement.adjacentLinesBlank(in: "  \nx\n\t", selection: .caret(3)) == (true, true))
    }

    @Test("Demo selection prefers the blank space below the quote")
    func demo() {
        #expect(FloatingBarPlacement.preferredSide(in: DemoContent.text, selection: DemoContent.selection) == .below)
    }
}
