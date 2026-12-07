import Foundation
import Testing
@testable import DiscordEditorCore

@Suite("Discord Markdown parser — inline")
struct InlineParserTests {
    @Test("Basic inline styles")
    func basics() {
        #expect(MarkdownParser.parseInline("**b**") == [.bold([.text("b")])])
        #expect(MarkdownParser.parseInline("*i*") == [.italic([.text("i")])])
        #expect(MarkdownParser.parseInline("_i_") == [.italic([.text("i")])])
        #expect(MarkdownParser.parseInline("__u__") == [.underline([.text("u")])])
        #expect(MarkdownParser.parseInline("~~s~~") == [.strikethrough([.text("s")])])
        #expect(MarkdownParser.parseInline("||秘密||") == [.spoiler([.text("秘密")])])
        #expect(MarkdownParser.parseInline("`a*b*`") == [.code("a*b*")])
    }

    @Test("Mixed text and nesting")
    func nesting() {
        #expect(MarkdownParser.parseInline("a **__b__** c") == [.text("a "), .bold([.underline([.text("b")])]), .text(" c")])
        #expect(MarkdownParser.parseInline("***x***") == [.bold([.italic([.text("x")])])])
        #expect(MarkdownParser.parseInline("*a **b** c*") == [.italic([.text("a "), .bold([.text("b")]), .text(" c")])])
        #expect(MarkdownParser.parseInline("**bold *it***") == [.bold([.text("bold "), .italic([.text("it")])])])
        #expect(MarkdownParser.parseInline("||**ネタ**バレ||") == [.spoiler([.bold([.text("ネタ")]), .text("バレ")])])
    }

    @Test("Spans flatten nested styles")
    func spans() {
        let spans = MarkdownParser.spans(MarkdownParser.parseInline("x ||**y**|| z"))
        #expect(spans == [
            StyledSpan(text: "x "),
            StyledSpan(text: "y", styles: [.spoiler, .bold]),
            StyledSpan(text: " z"),
        ])
    }

    @Test("Unclosed or spaced markers stay literal")
    func literals() {
        #expect(MarkdownParser.parseInline("2 * 3 * 4") == [.text("2 * 3 * 4")])
        #expect(MarkdownParser.parseInline("**open") == [.text("**open")])
        #expect(MarkdownParser.parseInline("snake_case_name") == [.text("snake_case_name")])
        #expect(MarkdownParser.parseInline("\\*not\\*") == [.text("*not*")])
    }

    @Test("Masked links and autolinks")
    func links() {
        #expect(MarkdownParser.parseInline("[公式](https://discord.com)") == [.link(label: [.text("公式")], url: "https://discord.com")])
        #expect(MarkdownParser.parseInline("[**b**](https://x.dev/a)") == [.link(label: [.bold([.text("b")])], url: "https://x.dev/a")])
        #expect(MarkdownParser.parseInline("see https://example.com.") == [.text("see "), .link(label: [.text("https://example.com")], url: "https://example.com"), .text(".")])
        #expect(MarkdownParser.parseInline("[x](notaurl)") == [.text("[x](notaurl)")])
    }

    @Test("Timestamp tags with and without style")
    func timestamps() {
        #expect(MarkdownParser.parseInline("<t:1797076800:F>") == [.timestamp(unix: 1_797_076_800, style: .longDateTime)])
        #expect(MarkdownParser.parseInline("<t:1797076800>") == [.timestamp(unix: 1_797_076_800, style: .shortDateTime)])
        #expect(MarkdownParser.parseInline("at <t:0:R>!") == [.text("at "), .timestamp(unix: 0, style: .relative), .text("!")])
        #expect(MarkdownParser.parseInline("<t:12:Q>") == [.text("<t:12:Q>")])
        for style in TimestampStyle.allCases {
            #expect(MarkdownParser.parseInline("<t:5:\(style.rawValue)>") == [.timestamp(unix: 5, style: style)])
        }
    }
}

@Suite("Discord Markdown parser — blocks")
struct BlockParserTests {
    @Test("Headings, subtext and lists")
    func lineBlocks() {
        let blocks = MarkdownParser.parse("# H1\n## H2\n### H3\n-# small\n- item\n2. second\nplain\n\n#nospace")
        #expect(blocks == [
            .heading(level: 1, [.text("H1")]),
            .heading(level: 2, [.text("H2")]),
            .heading(level: 3, [.text("H3")]),
            .subtext([.text("small")]),
            .bulletItem([.text("item")]),
            .numberedItem(number: 2, [.text("second")]),
            .paragraph([.text("plain")]),
            .blank,
            .paragraph([.text("#nospace")]),
        ])
    }

    @Test("Single-line quotes group consecutive lines and allow headings inside")
    func quotes() {
        let blocks = MarkdownParser.parse("> # 見出し\n> **太字**\nafter")
        #expect(blocks == [
            .quote([.heading(level: 1, [.text("見出し")]), .paragraph([.bold([.text("太字")])])]),
            .paragraph([.text("after")]),
        ])
    }

    @Test(">>> quotes the rest of the message")
    func multiQuote() {
        let blocks = MarkdownParser.parse("before\n>>> a\nb")
        #expect(blocks == [.paragraph([.text("before")]), .quote([.paragraph([.text("a")]), .paragraph([.text("b")])])])
    }

    @Test("Fenced code blocks keep raw content")
    func codeBlocks() {
        let blocks = MarkdownParser.parse("```swift\nlet **a** = 1\n```\n```one-liner```")
        #expect(blocks == [.codeBlock(language: "swift", code: "let **a** = 1"), .codeBlock(language: "", code: "one-liner")])
    }

    @Test("ansi blocks are parsed into coloured spans")
    func ansiBlock() {
        let blocks = MarkdownParser.parse("```ansi\n\u{1B}[1;32mOK\u{1B}[0m done\n```")
        #expect(blocks == [.ansiBlock([
            ANSISpan(text: "OK", style: ANSIStyle(foreground: .green, bold: true)),
            ANSISpan(text: " done", style: .plain),
        ])])
    }

    @Test("Unclosed fence is treated as text")
    func unclosedFence() {
        #expect(MarkdownParser.parse("```\nnot closed") == [.paragraph([.text("```")]), .paragraph([.text("not closed")])])
    }

    @Test("Demo content parses every showcased feature")
    func demoContent() {
        let blocks = MarkdownParser.parse(DemoContent.text)
        #expect(blocks.contains { if case .heading(1, _) = $0 { true } else { false } })
        #expect(blocks.contains { if case .subtext = $0 { true } else { false } })
        #expect(blocks.contains { if case .ansiBlock(let spans) = $0 { spans.contains { $0.style.foreground == .pink } } else { false } })
        #expect(blocks.contains { if case .quote(let inner) = $0 { "\(inner)".contains("spoiler") } else { false } })
        let all = "\(blocks)"
        #expect(all.contains("bold") && all.contains("italic") && all.contains("underline") && all.contains("strikethrough"))
        #expect(all.contains("timestamp") && all.contains("link"))
    }
}

@Suite("Timestamp formatting (ja_JP)")
struct TimestampFormatterTests {
    let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    let unix: Int64 = 1_797_076_800 // 2026-12-12 21:00 JST (Saturday)

    @Test("Absolute styles render in Japanese")
    func absolute() {
        let f = { (style: TimestampStyle) in DiscordTimestampFormatter.format(unix: self.unix, style: style, timeZone: self.tokyo) }
        #expect(f(.shortTime) == "21:00")
        #expect(f(.longTime) == "21:00:00")
        #expect(f(.shortDate) == "2026/12/12")
        #expect(f(.longDate) == "2026年12月12日")
        #expect(f(.shortDateTime) == "2026年12月12日 21:00")
        #expect(f(.longDateTime) == "2026年12月12日土曜日 21:00")
    }

    @Test("Relative style counts forward and backward")
    func relative() {
        let now = DemoContent.now
        #expect(DiscordTimestampFormatter.format(unix: unix, style: .relative, now: now) == "5日後")
        #expect(DiscordTimestampFormatter.format(unix: Int64(now.timeIntervalSince1970) - 3 * 3600, style: .relative, now: now) == "3時間前")
        #expect(DiscordTimestampFormatter.format(unix: Int64(now.timeIntervalSince1970) + 10, style: .relative, now: now) == "数秒後")
    }
}

@Suite("Formatting state")
struct FormattingStateTests {
    @Test("Demo selection reports spoiler as active")
    func demoState() {
        let state = FormattingEngine.state(for: DemoContent.text, selection: DemoContent.selection)
        #expect(state.inline == [.spoiler])
        #expect(state.lines == [.quote])
        #expect(!state.inCodeBlock)
    }

    @Test("Inside an ansi block reports the active ANSI style")
    func ansiState() {
        let text = "```ansi\n\u{1B}[1;35mpink\u{1B}[0m\n```"
        let state = FormattingEngine.state(for: text, selection: .caret(16))
        #expect(state.inANSIBlock)
        #expect(state.ansiStyle == ANSIStyle(foreground: .pink, bold: true))
        #expect(state.inline.isEmpty)
    }

    @Test("Heading level and link are reported")
    func headingAndLink() {
        let state = FormattingEngine.state(for: "## [a](https://x.dev)", selection: .caret(5))
        #expect(state.headingLevel == 2)
        #expect(state.link?.url == "https://x.dev")
    }
}
