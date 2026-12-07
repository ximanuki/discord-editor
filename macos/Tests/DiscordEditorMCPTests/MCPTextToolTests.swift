import DiscordEditorCore
@testable import DiscordEditorMCPLib
import Foundation
import Testing

@Suite("format_selection")
struct FormatSelectionToolTests {
    let server = makeServer()

    @Test func removingBoldKeepsNestedUnderline() {
        let result = server.callTool("format_selection", ["text": "**__太字と下線__**", "command": "bold", "target": "太字と下線"])
        #expect(!result.isError)
        #expect(result.payload["text"] == "__太字と下線__")
        #expect(result.payload["activeStyles"]?["inline"] == ["underline"])
        #expect(result.payload["selection"]?["selectedText"] == "太字と下線")
    }

    @Test func matchesCoreForEveryInlineAndLineCommand() {
        let text = "前置き 日本語と👍絵文字 後ろ"
        let selection = EditorSelection((text as NSString).range(of: "日本語と👍絵文字"))
        let commands: [(String, FormattingCommand)] = [
            ("bold", .inline(.bold)), ("italic", .inline(.italic)), ("underline", .inline(.underline)),
            ("strikethrough", .inline(.strikethrough)), ("spoiler", .inline(.spoiler)), ("code", .inline(.code)),
            ("heading1", .line(.heading1)), ("heading2", .line(.heading2)), ("heading3", .line(.heading3)),
            ("cycle_heading", .cycleHeading), ("subtext", .line(.subtext)), ("quote", .line(.quote)),
            ("bullet", .line(.bullet)), ("numbered", .line(.numbered)), ("code_block", .codeBlock),
            ("clear_formatting", .clearFormatting),
        ]
        for (name, command) in commands {
            let expected = FormattingEngine.apply(command, to: text, selection: selection)
            let result = server.callTool("format_selection", ["text": .string(text), "command": .string(name), "start": JSONValue(selection.location), "end": JSONValue(selection.end)])
            #expect(result.payload["text"] == .string(expected.text), "\(name)")
            #expect(result.payload["selection"]?["start"] == JSONValue(expected.selection.location), "\(name)")
            #expect(result.payload["selection"]?["end"] == JSONValue(expected.selection.end), "\(name)")
        }
    }

    @Test func togglesBoldOnAndOffAroundEmoji() {
        let on = server.callTool("format_selection", ["text": "😀ok", "command": "bold"])
        #expect(on.payload["text"] == "**😀ok**")
        #expect(on.payload["activeStyles"]?["inline"] == ["bold"])
        let off = server.callTool("format_selection", ["text": "**😀ok**", "command": "bold", "target": "😀ok"])
        #expect(off.payload["text"] == "😀ok")
    }

    @Test func headingReportsLevelAndLines() {
        let result = server.callTool("format_selection", ["text": "タイトル", "command": "heading2", "start": 0])
        #expect(result.payload["text"] == "## タイトル")
        #expect(result.payload["activeStyles"]?["headingLevel"] == 2)
        #expect(result.payload["activeStyles"]?["lines"] == ["heading2"])
    }

    @Test func linkAndUnlink() {
        let linked = server.callTool("format_selection", ["text": "詳細は資料へ", "command": "link", "target": "資料", "url": "https://example.com/doc"])
        #expect(linked.payload["text"] == "詳細は[資料](https://example.com/doc)へ")
        #expect(linked.payload["activeStyles"]?["link"]?["url"] == "https://example.com/doc")
        let unlinked = server.callTool("format_selection", ["text": "詳細は[資料](https://example.com/doc)へ", "command": "unlink", "target": "資料"])
        #expect(unlinked.payload["text"] == "詳細は資料へ")
        #expect(server.callTool("format_selection", ["text": "a", "command": "link"]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("format_selection", ["text": "a", "command": "link", "url": "ftp://x"]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("format_selection", ["text": "a", "command": "bold", "url": "https://x.dev"]).response["error"]?["code"] == .int(-32602))
    }

    @Test func ambiguousOrMissingTargetIsToolErrorAndOccurrenceResolves() {
        let text = "猫と猫"
        let ambiguous = server.callTool("format_selection", ["text": .string(text), "command": "bold", "target": "猫"])
        #expect(ambiguous.isError)
        #expect(ambiguous.text.contains("2 箇所"))
        let missing = server.callTool("format_selection", ["text": .string(text), "command": "bold", "target": "犬"])
        #expect(missing.isError)
        let second = server.callTool("format_selection", ["text": .string(text), "command": "bold", "target": "猫", "occurrence": 2])
        #expect(second.payload["text"] == "猫と**猫**")
        #expect(server.callTool("format_selection", ["text": .string(text), "command": "bold", "target": "猫", "occurrence": 3]).isError)
    }

    @Test func offsetsPastTheEndAreToolErrors() {
        let result = server.callTool("format_selection", ["text": "abc", "command": "bold", "start": 0, "end": 10])
        #expect(result.isError)
        #expect(result.response["error"] == nil)
    }

    @Test func characterCountUsesUnicodeScalars() {
        let result = server.callTool("format_selection", ["text": .string(String(repeating: "あ", count: 1999)), "command": "italic"])
        // 1999 + 2 markers = 2001 scalars: over the 2,000 limit, within Nitro.
        #expect(result.payload["characterCount"]?["count"] == 2001)
        #expect(result.payload["characterCount"]?["withinStandard2000"] == false)
        #expect(result.payload["characterCount"]?["withinNitro4000"] == true)
        #expect(result.payload["characterCount"]?["limit2000"]?["status"] == "over")
    }
}

@Suite("apply_ansi_color")
struct ApplyANSIColorToolTests {
    let server = makeServer()

    @Test func newBlockContainsRealEscBytes() throws {
        let result = server.callTool("apply_ansi_color", ["text": "赤い文字", "foreground": "red", "bold": true])
        #expect(!result.isError)
        let text = try #require(result.payload["text"]?.stringValue)
        #expect(text == "```ansi\n\u{1B}[1;31m赤い文字\u{1B}[0m\n```")
        #expect(text.unicodeScalars.contains("\u{1B}"))
        #expect(result.payload["escapeSequence"] == .string("\u{1B}[1;31m"))
        #expect(result.payload["hasEscByte"] == true)
        #expect(result.payload["note"]?.stringValue?.contains("PC") == true)
    }

    @Test func sgrCodesAndNamesAreEquivalent() {
        let byName = server.callTool("apply_ansi_color", ["text": "x", "foreground": "cyan", "background": "fireflyDarkBlue", "underline": true])
        let byCode = server.callTool("apply_ansi_color", ["text": "x", "foreground": 36, "background": 40, "underline": true])
        #expect(byName.payload["text"] == byCode.payload["text"])
        #expect(byName.payload["escapeSequence"] == .string("\u{1B}[4;36;40m"))
    }

    @Test func insideExistingBlockWrapsSelection() {
        let text = "```ansi\n普通 強調\n```"
        let result = server.callTool("apply_ansi_color", ["text": .string(text), "target": "強調", "foreground": "yellow"])
        #expect(result.payload["text"] == .string("```ansi\n普通 \u{1B}[33m強調\u{1B}[0m\n```"))
        #expect(result.payload["ansiSpans"]?.arrayValue?.first?.arrayValue?.last?["foreground"]?["name"] == "yellow")
    }

    @Test func resetRemovesEscapes() {
        let text = "```ansi\n\u{1B}[31m赤\u{1B}[0m\n```"
        let result = server.callTool("apply_ansi_color", ["text": .string(text), "reset": true])
        #expect(result.payload["text"] == "```ansi\n赤\n```")
        #expect(result.payload["hasEscByte"] == false)
    }

    @Test func invalidColourArgumentsAreMinus32602() {
        #expect(server.callTool("apply_ansi_color", ["text": "x"]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("apply_ansi_color", ["text": "x", "foreground": 38]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("apply_ansi_color", ["text": "x", "background": "red"]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("apply_ansi_color", ["text": "x", "reset": true, "bold": true]).response["error"]?["code"] == .int(-32602))
    }
}

@Suite("format_timestamp")
struct FormatTimestampToolTests {
    let server = makeServer()

    @Test func buildsTagAndAllSevenPreviews() throws {
        let result = server.callTool("format_timestamp", ["unix": 1_797_076_800, "timeZone": "Asia/Tokyo"])
        #expect(result.payload["tag"] == "<t:1797076800:F>")
        #expect(result.payload["formattedPreview"] == "2026年12月12日土曜日 21:00")
        let all = try #require(result.payload["allStyles"]?.arrayValue)
        #expect(all.count == 7)
        #expect(all.first?["style"] == "R")
        #expect(all.first?["preview"] == "5日後")
        #expect(Set(all.compactMap { $0["style"]?.stringValue }) == Set(["t", "T", "d", "D", "f", "F", "R"]))
    }

    @Test func iso8601AndPresetsMatchCore() {
        let iso = server.callTool("format_timestamp", ["iso8601": "2026-12-12T21:00:00+09:00", "style": "R"])
        #expect(iso.payload["tag"] == "<t:1797076800:R>")
        let now = server.callTool("format_timestamp", ["preset": "now", "style": "t"])
        #expect(now.payload["unix"] == .int(1_796_644_800))
        let tomorrow = server.callTool("format_timestamp", ["preset": "tomorrow_21", "timeZone": "Asia/Tokyo"])
        #expect(tomorrow.payload["unix"] == .int(1_796_644_800 + 86_400))
        #expect(server.callTool("format_timestamp", [:]).payload["tag"] == "<t:1796644800:F>")
    }

    @Test func insertsIntoTextAndReplacesEnclosingTag() {
        let appended = server.callTool("format_timestamp", ["unix": 1_797_076_800, "style": "R", "text": "開始："])
        #expect(appended.payload["text"] == "開始：<t:1797076800:R>")
        let replaced = server.callTool("format_timestamp", ["unix": 1_797_076_800, "style": "f", "text": "開始 <t:1:R> です", "start": 5])
        #expect(replaced.payload["text"] == "開始 <t:1797076800:f> です")
        #expect(replaced.payload["replacedExistingTag"] == "<t:1:R>")
    }

    @Test func invalidTimestampArgumentsAreMinus32602() {
        #expect(server.callTool("format_timestamp", ["unix": 1, "preset": "now"]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("format_timestamp", ["iso8601": "来週"]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("format_timestamp", ["style": "X"]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("format_timestamp", ["timeZone": "Mars/Base"]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("format_timestamp", ["unix": 9_000_000_000_000]).response["error"]?["code"] == .int(-32602))
        #expect(server.callTool("format_timestamp", ["start": 0]).response["error"]?["code"] == .int(-32602))
    }
}

@Suite("parse_markdown")
struct ParseMarkdownToolTests {
    let server = makeServer()

    @Test func structuresEveryBlockKind() throws {
        let text = "# 見出し\r\n**太字** と [リンク](https://a.dev) <t:1797076800:R>\n-# 小さな文字\n> 引用\n- 箇条\n2. 番号\n```swift\nlet a = 1\n```\n```ansi\n\u{1B}[1;31m赤\u{1B}[0m 普通\n```\n"
        let result = server.callTool("parse_markdown", ["text": .string(text), "timeZone": "Asia/Tokyo"])
        #expect(!result.isError)
        #expect(result.payload["lineEndingsNormalized"] == true)
        #expect(result.payload["normalizedText"]?.stringValue?.contains("\r") == false)
        let blocks = try #require(result.payload["blocks"]?.arrayValue)
        let types = blocks.compactMap { $0["type"]?.stringValue }
        for expected in ["heading", "paragraph", "subtext", "quote", "bulletItem", "numberedItem", "codeBlock", "ansiBlock"] {
            #expect(types.contains(expected), "\(expected) in \(types)")
        }
        #expect(blocks[0]["level"] == 1)
        #expect(blocks[0]["plainText"] == "見出し")
        let inlines = try #require(blocks[1]["inlines"]?.arrayValue)
        #expect(inlines.contains { $0["type"] == "bold" && $0["plainText"] == "太字" })
        #expect(inlines.contains { $0["type"] == "link" && $0["url"] == "https://a.dev" })
        #expect(inlines.contains { $0["type"] == "timestamp" && $0["preview"] == "5日後" })
        let ansi = try #require(blocks.first { $0["type"] == "ansiBlock" })
        #expect(ansi["spans"]?.arrayValue?.first?["foreground"]?["code"] == 31)
        #expect(ansi["spans"]?.arrayValue?.first?["bold"] == true)
        #expect(ansi["plainText"] == "赤 普通")
        #expect(result.payload["characterCount"]?["unicodeScalars"] == JSONValue(LineEndings.normalize(text).unicodeScalars.count))
    }

    @Test func demoContentParsesLikeCore() {
        let result = server.callTool("parse_markdown", ["text": .string(DemoContent.text)])
        #expect(result.payload["blockCount"] == JSONValue(MarkdownParser.parse(DemoContent.text).count))
    }
}

@Suite("UTF-16 offsets must not split surrogate pairs or grapheme clusters")
struct GraphemeBoundaryTests {
    let server = makeServer()

    private func code(_ result: (payload: JSONValue, isError: Bool, text: String, response: JSONValue)) -> JSONValue? {
        result.response["error"]?["code"]
    }

    @Test func formatSelectionRejectsHalfAnEmoji() {
        // "a😀b": a=0, 😀=1..<3 (surrogate pair), b=3
        let half1 = server.callTool("format_selection", ["text": "a😀b", "command": "bold", "start": 1, "end": 2])
        #expect(code(half1) == .int(-32602))
        #expect(half1.response["error"]?["message"]?.stringValue?.contains("1..<3") == true)
        #expect(code(server.callTool("format_selection", ["text": "a😀b", "command": "bold", "start": 2, "end": 3])) == .int(-32602))
        let whole = server.callTool("format_selection", ["text": "a😀b", "command": "bold", "start": 1, "end": 3])
        #expect(!whole.isError)
        #expect(whole.payload["text"] == "a**😀**b")
    }

    @Test func applyANSIColorRejectsHalfAnEmoji() {
        #expect(code(server.callTool("apply_ansi_color", ["text": "a😀b", "foreground": "red", "start": 2, "end": 4])) == .int(-32602))
    }

    @Test func formatTimestampRejectsCaretInsideAnEmoji() {
        #expect(code(server.callTool("format_timestamp", ["unix": 0, "text": "a😀b", "start": 2])) == .int(-32602))
        let after = server.callTool("format_timestamp", ["unix": 0, "text": "a😀b", "start": 3])
        #expect(!after.isError)
        #expect(after.payload["text"] == "a😀<t:0:F>b")
    }

    @Test func flagsZWJAndCombiningSequencesAreOneCluster() {
        // 🇯🇵 = 1..<5 (two regional indicators); 3 is a surrogate boundary but inside the flag.
        #expect(code(server.callTool("format_selection", ["text": "a🇯🇵b", "command": "bold", "start": 3])) == .int(-32602))
        #expect(code(server.callTool("format_timestamp", ["unix": 0, "text": "a🇯🇵b", "start": 3])) == .int(-32602))
        // 👨‍👩‍👧 (ZWJ family) = 1..<9; 3 is after the first person.
        #expect(code(server.callTool("format_selection", ["text": "a👨‍👩‍👧b", "command": "italic", "start": 1, "end": 3])) == .int(-32602))
        // が = か + U+3099 (combining voiced mark), 1..<3.
        #expect(code(server.callTool("format_selection", ["text": "aか\u{3099}b", "command": "bold", "start": 1, "end": 2])) == .int(-32602))
        let flag = server.callTool("format_selection", ["text": "a🇯🇵b", "command": "bold", "start": 1, "end": 5])
        #expect(flag.payload["text"] == "a**🇯🇵**b")
    }

    @Test func targetMatchesMustAlsoBeWholeClusters() {
        // A lone regional indicator matches literally inside the flag but would split it.
        #expect(code(server.callTool("format_selection", ["text": "a🇯🇵b", "command": "bold", "target": "🇯"])) == .int(-32602))
        let emoji = server.callTool("format_selection", ["text": "a😀b", "command": "spoiler", "target": "😀"])
        #expect(emoji.payload["text"] == "a||😀||b")
    }
}
