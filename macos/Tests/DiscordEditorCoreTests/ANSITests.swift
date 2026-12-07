import Foundation
import Testing
@testable import DiscordEditorCore

@Suite("ANSI SGR builder")
struct ANSIBuilderTests {
    @Test("Exposes Discord's 8 foreground and 8 background colours")
    func palette() {
        #expect(ANSIForeground.allCases.map(\.code) == Array(30...37))
        #expect(ANSIBackground.allCases.map(\.code) == Array(40...47))
        #expect(ANSIForeground.allCases.map(\.name) == ["Gray", "Red", "Green", "Yellow", "Blue", "Pink", "Cyan", "White"])
        #expect(ANSIForeground.red.color.hexString == "#dc322f")
        #expect(ANSIBackground.indigo.color.hexString == "#6c71c4")
    }

    @Test("Builds escape sequences with a real ESC byte")
    func sequences() {
        #expect(ANSIStyle(foreground: .red).escapeSequence == "\u{1B}[31m")
        #expect(ANSIStyle(foreground: .blue, bold: true).escapeSequence == "\u{1B}[1;34m")
        #expect(ANSIStyle(foreground: .white, background: .indigo, bold: true, underline: true).escapeSequence == "\u{1B}[1;4;37;45m")
        #expect(ANSIStyle.plain.escapeSequence == "\u{1B}[0m")
        #expect(ANSIStyle(foreground: .red).escapeSequence.utf8.first == 0x1B)
    }

    @Test("Wraps a selection outside any block in a fenced ansi block")
    func wrapsInNewBlock() {
        let m = Marked("注意: [重要] です")
        let edit = ANSIFormatter.apply(ANSIStyle(foreground: .red, bold: true), in: m.text, selection: m.selection)
        #expect(edit.text == "注意: \n```ansi\n\u{1B}[1;31m重要\u{1B}[0m\n```\n です")
        #expect((edit.text as NSString).substring(with: edit.selection.nsRange) == "重要")
        let blocks = CodeBlockFormatter.fencedBlocks(in: edit.text)
        #expect(blocks.count == 1 && blocks[0].isANSI)
    }

    @Test("Whole-line selection produces a clean fenced block")
    func wrapsWholeLine() {
        let edit = ANSIFormatter.apply(ANSIStyle(foreground: .green), in: "ok", selection: EditorSelection(location: 0, length: 2))
        #expect(edit.text == "```ansi\n\u{1B}[32mok\u{1B}[0m\n```")
    }

    @Test("Inside an existing ansi block wraps only the selection with SGR + reset")
    func wrapsInsideBlock() {
        let text = "```ansi\nhello world\n```"
        let ns = text as NSString
        let selection = EditorSelection(ns.range(of: "world"))
        let edit = ANSIFormatter.apply(ANSIStyle(foreground: .cyan), in: text, selection: selection)
        #expect(edit.text == "```ansi\nhello \u{1B}[36mworld\u{1B}[0m\n```")
        #expect(ANSIFormatter.activeStyle(in: edit.text, selection: edit.selection) == ANSIStyle(foreground: .cyan))
    }

    @Test("Reset strips SGR sequences inside the selection")
    func resetStrips() {
        let text = "```ansi\n\u{1B}[1;31mred\u{1B}[0m text\n```"
        let ns = text as NSString
        let selection = EditorSelection(location: 8, length: ns.length - 8 - 4)
        let edit = ANSIFormatter.reset(in: text, selection: selection)
        #expect(edit.text == "```ansi\nred text\n```")
    }

    @Test("Reset at a caret inside an ansi block inserts ESC[0m")
    func resetInsertsAtCaret() {
        let edit = ANSIFormatter.reset(in: "```ansi\nab\n```", selection: .caret(9))
        #expect(edit.text == "```ansi\na\u{1B}[0mb\n```")
    }
}

@Suite("ANSI SGR parser")
struct ANSIParserTests {
    @Test("Parses colours, bold, underline and reset into spans")
    func parsesSpans() {
        let input = "plain \u{1B}[1;31mbold red\u{1B}[0m \u{1B}[4;32;40munder\u{1B}[0m"
        let spans = ANSIParser.parse(input)
        #expect(spans == [
            ANSISpan(text: "plain ", style: .plain),
            ANSISpan(text: "bold red", style: ANSIStyle(foreground: .red, bold: true)),
            ANSISpan(text: " ", style: .plain),
            ANSISpan(text: "under", style: ANSIStyle(foreground: .green, background: .fireflyDarkBlue, underline: true)),
        ])
    }

    @Test("Styles accumulate until reset; ESC[m is a reset")
    func accumulates() {
        let spans = ANSIParser.parse("\u{1B}[31mA\u{1B}[1mB\u{1B}[mC")
        #expect(spans.map(\.text) == ["A", "B", "C"])
        #expect(spans[1].style == ANSIStyle(foreground: .red, bold: true))
        #expect(spans[2].style == .plain)
    }

    @Test("Default colour codes 39/49 clear fg/bg")
    func defaults() {
        let spans = ANSIParser.parse("\u{1B}[33;44mX\u{1B}[39mY\u{1B}[49mZ")
        #expect(spans[1].style == ANSIStyle(background: .gray))
        #expect(spans[2].style == .plain)
    }

    @Test("Malformed sequences stay literal and Japanese text survives")
    func malformed() {
        let spans = ANSIParser.parse("\u{1B}[31x日本語")
        #expect(spans.count == 1)
        #expect(spans[0].text == "\u{1B}[31x日本語")
        #expect(ANSIParser.stripped("\u{1B}[35m色付き\u{1B}[0m") == "色付き")
    }

    @Test("Finds SGR ranges")
    func ranges() {
        let ranges = ANSIParser.sgrRanges(in: "a\u{1B}[1;31mb\u{1B}[0m")
        #expect(ranges == [NSRange(location: 1, length: 7), NSRange(location: 9, length: 4)])
    }
}
