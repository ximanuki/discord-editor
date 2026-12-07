import Foundation
import Testing
@testable import DiscordEditorCore

/// Regression: `\r\n` line endings used to hang line iteration (infinite loop).
@Suite("CRLF line endings", .timeLimit(.minutes(1)))
struct CRLFTests {
    let crlf = "intro\r\n```ansi\r\n\u{1B}[31mred\u{1B}[0m\r\n```\r\n**bold** tail\r\nlast"

    @Test("fencedBlocks terminates and reports exact ranges on CRLF")
    func fencedBlocks() {
        let blocks = CodeBlockFormatter.fencedBlocks(in: crlf)
        #expect(blocks.count == 1)
        let ns = crlf as NSString
        #expect(blocks[0].isANSI)
        #expect(ns.substring(with: blocks[0].contentRange) == "\u{1B}[31mred\u{1B}[0m")
        #expect(ns.substring(with: blocks[0].openRange) == "```ansi\r\n")
        #expect(ns.substring(with: blocks[0].closeRange) == "\r\n```")
    }

    @Test("fencedBlocks handles lone CR and trailing CRLF")
    func loneCR() {
        #expect(CodeBlockFormatter.fencedBlocks(in: "```\rcode\r```").count == 1)
        #expect(CodeBlockFormatter.fencedBlocks(in: "a\r\n\r\n").isEmpty)
    }

    @Test("touchedLineRanges iterates CRLF lines")
    func touchedLines() {
        let ns = "a\r\nbb\r\nccc" as NSString
        let ranges = ns.touchedLineRanges(for: EditorSelection(location: 0, length: ns.length))
        #expect(ranges.map { ns.substring(with: $0) } == ["a", "bb", "ccc"])
        // Selection ending right after a CRLF does not touch the next line.
        let partial = ns.touchedLineRanges(for: EditorSelection(location: 0, length: 3))
        #expect(partial.map { ns.substring(with: $0) } == ["a"])
    }

    @Test("FormattingEngine.state terminates on CRLF")
    func state() {
        let ns = crlf as NSString
        let state = FormattingEngine.state(for: crlf, selection: EditorSelection(ns.range(of: "red")))
        #expect(state.inANSIBlock)
        let bold = FormattingEngine.state(for: crlf, selection: EditorSelection(ns.range(of: "bold")))
        #expect(bold.inline == [.bold])
    }

    @Test("Inline toggle on CRLF text")
    func inlineToggle() {
        let text = "one\r\ntwo"
        let all = InlineFormatter.toggle(.bold, in: text, selection: EditorSelection(location: 0, length: (text as NSString).length))
        #expect(all.text == "**one**\r\n**two**")
        let back = InlineFormatter.toggle(.bold, in: all.text, selection: all.selection)
        #expect(back.text == text)
    }

    @Test("Line toggle on CRLF text")
    func lineToggle() {
        let text = "one\r\ntwo"
        let edit = LineFormatter.toggle(.bullet, in: text, selection: EditorSelection(location: 0, length: (text as NSString).length))
        #expect(edit.text == "- one\r\n- two")
        let code = CodeBlockFormatter.toggle(in: text, selection: EditorSelection(location: 0, length: (text as NSString).length))
        #expect(code.text == "```\none\r\ntwo\n```")
    }

    @Test("Normalisation at boundaries: parser and library decode")
    func normalisation() throws {
        #expect(LineEndings.normalize("a\r\nb\rc\n") == "a\nb\nc\n")
        #expect(MarkdownParser.parse("# H\r\nx") == [.heading(level: 1, [.text("H")]), .paragraph([.text("x")])])
        let json = #"{"schemaVersion":1,"items":[{"id":"11111111-2222-3333-4444-555555555555","kind":"draft","title":"t","content":"a\r\nb","tags":[],"pinned":false,"updatedAt":"2026-12-07T12:00:00Z"}]}"#
        #expect(try LibraryStore.decode(Data(json.utf8)).items[0].content == "a\nb")
    }
}
