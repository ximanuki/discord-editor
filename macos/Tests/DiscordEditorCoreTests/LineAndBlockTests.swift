import Foundation
import Testing
@testable import DiscordEditorCore

@Suite("Line prefix toggles")
struct LinePrefixTests {
    @Test("Adds each prefix to a single line", arguments: [
        (LinePrefix.heading1, "# |Title"),
        (.heading2, "## |Title"),
        (.heading3, "### |Title"),
        (.subtext, "-# |Title"),
        (.quote, "> |Title"),
        (.bullet, "- |Title"),
        (.numbered, "1. |Title"),
    ])
    func addsPrefix(prefix: LinePrefix, expected: String) {
        #expect(lineToggled(prefix, "|Title") == expected)
    }

    @Test("Toggling the same prefix removes it", arguments: [
        (LinePrefix.heading1, "# Ti|tle"),
        (.heading2, "## Ti|tle"),
        (.heading3, "### Ti|tle"),
        (.subtext, "-# Ti|tle"),
        (.quote, "> Ti|tle"),
        (.bullet, "- Ti|tle"),
        (.numbered, "1. Ti|tle"),
    ])
    func removesPrefix(prefix: LinePrefix, input: String) {
        #expect(lineToggled(prefix, input) == "Ti|tle")
    }

    @Test("Switches between mutually exclusive prefixes")
    func switchesPrefix() {
        #expect(lineToggled(.heading3, "## Ti|tle") == "### Ti|tle")
        #expect(lineToggled(.heading1, "### Ti|tle") == "# Ti|tle")
        #expect(lineToggled(.subtext, "# Ti|tle") == "-# Ti|tle")
        #expect(lineToggled(.bullet, "-# no|te") == "- no|te")
        #expect(lineToggled(.numbered, "- it|em") == "1. it|em")
    }

    @Test("Quote is an independent outer layer")
    func quoteLayer() {
        #expect(lineToggled(.quote, "## Ti|tle") == "> ## Ti|tle")
        #expect(lineToggled(.quote, "> ## Ti|tle") == "## Ti|tle")
        #expect(lineToggled(.heading3, "> ## Ti|tle") == "> ### Ti|tle")
    }

    @Test("Applies across every touched line of a multi-line selection")
    func multiLine() {
        #expect(lineToggled(.bullet, "[a\nb]") == "- [a\n- b]")
        #expect(lineToggled(.bullet, "[- a\n- b]") == "[a\nb]")
        #expect(lineToggled(.quote, "x[a\nb]") == "> x[a\n> b]")
        #expect(lineToggled(.numbered, "[a\nb\nc]") == "1. [a\n2. b\n3. c]")
        #expect(lineToggled(.heading1, "[# a\nb]") == "[# a\n# b]")
    }

    @Test("Skips blank lines inside a multi-line selection")
    func skipsBlankLines() {
        #expect(lineToggled(.bullet, "[a\n\nb]") == "- [a\n\n- b]")
    }

    @Test("A selection ending at the start of a line does not touch that line")
    func selectionEndingAtLineStart() {
        #expect(lineToggled(.heading2, "[a\n]b") == "## [a\n]b")
    }

    @Test("Heading cycle: none → H1 → H2 → H3 → none")
    func cycleHeading() {
        var edit = TextEdit(text: "Title", selection: .caret(0))
        var seen: [String] = []
        for _ in 0..<4 {
            edit = LineFormatter.cycleHeading(in: edit.text, selection: edit.selection)
            seen.append(edit.text)
        }
        #expect(seen == ["# Title", "## Title", "### Title", "Title"])
    }

    @Test("Active line prefixes")
    func activePrefixes() {
        #expect(LineFormatter.activePrefixes(in: "> ## Ti", selection: .caret(5)) == [.quote, .heading2])
        #expect(LineFormatter.activePrefixes(in: "-# small", selection: .caret(3)) == [.subtext])
    }

    @Test("LineInfo parses numbered prefixes and quotes")
    func lineInfo() {
        #expect(LineInfo.parse("12. item").prefix == .numbered)
        #expect(LineInfo.parse("12. item").prefixLength == 4)
        #expect(LineInfo.parse(">>> quote").quoteLength == 4)
        #expect(LineInfo.parse("#hashtag").prefix == nil)
    }
}

@Suite("Fenced code blocks")
struct CodeBlockTests {
    @Test("Wraps touched lines in a fence and removes it again")
    func toggleFence() {
        let m = Marked("[let x = 1\nprint(x)]")
        let wrapped = CodeBlockFormatter.toggle(in: m.text, selection: m.selection)
        #expect(wrapped.text == "```\nlet x = 1\nprint(x)\n```")
        #expect(CodeBlockFormatter.enclosingBlock(in: wrapped.text, selection: wrapped.selection) != nil)
        let unwrapped = CodeBlockFormatter.toggle(in: wrapped.text, selection: wrapped.selection)
        #expect(unwrapped.text == m.text)
    }

    @Test("Empty line inserts an empty fence with the caret inside")
    func emptyFence() {
        #expect(command(.codeBlock, "a\n|") == "a\n```\n|\n```")
    }

    @Test("Detects fenced blocks with languages")
    func detectsBlocks() {
        let text = "intro\n```swift\nlet a = 1\n```\n```ansi\n\u{1B}[31mx\u{1B}[0m\n```"
        let blocks = CodeBlockFormatter.fencedBlocks(in: text)
        #expect(blocks.count == 2)
        #expect(blocks[0].language == "swift")
        #expect((text as NSString).substring(with: blocks[0].contentRange) == "let a = 1")
        #expect(blocks[1].isANSI)
    }
}

@Suite("Masked links")
struct LinkTests {
    @Test("Wraps the selected label in a masked link and selects the label")
    func insertsLink() {
        let m = Marked("see [docs] now")
        let edit = LinkFormatter.apply(url: "https://a.dev/x", label: nil, in: m.text, selection: m.selection)
        #expect(edit.text == "see [docs](https://a.dev/x) now")
        #expect((edit.text as NSString).substring(with: edit.selection.nsRange) == "docs")
    }

    @Test("Inserts url as label at an empty caret")
    func insertsAtCaret() {
        let m = Marked("go |")
        let edit = LinkFormatter.apply(url: "https://discord.com", label: nil, in: m.text, selection: m.selection)
        #expect(edit.text == "go [https://discord.com](https://discord.com)")
    }

    @Test("Uses an explicit label when provided")
    func explicitLabel() {
        let m = Marked("|")
        let edit = LinkFormatter.apply(url: "https://example.com", label: "公式サイト", in: m.text, selection: m.selection)
        #expect(edit.text == "[公式サイト](https://example.com)")
    }

    @Test("Replaces the URL of the link under the caret, keeping the label")
    func replacesExisting() {
        let text = "a [docs](https://old.dev) b"
        let caret = EditorSelection.caret(4)
        #expect(LinkFormatter.link(in: text, selection: caret)?.url == "https://old.dev")
        let edit = LinkFormatter.apply(url: "https://new.dev", label: nil, in: text, selection: caret)
        #expect(edit.text == "a [docs](https://new.dev) b")
        let relabeled = LinkFormatter.apply(url: "https://new.dev", label: "資料", in: edit.text, selection: .caret(4))
        #expect(relabeled.text == "a [資料](https://new.dev) b")
    }

    @Test("Unlink keeps the label")
    func unlink() {
        let edit = LinkFormatter.unlink(in: "x [docs](https://a.dev) y", selection: .caret(4))
        #expect(edit.text == "x docs y")
    }

    @Test("Validates http/https URLs for clipboard prefill")
    func validatesURL() {
        #expect(LinkFormatter.isWebURL("https://discord.com/channels/1"))
        #expect(LinkFormatter.isWebURL("  http://example.com  "))
        #expect(!LinkFormatter.isWebURL("ftp://example.com"))
        #expect(!LinkFormatter.isWebURL("hello world"))
        #expect(!LinkFormatter.isWebURL("https://"))
    }
}
