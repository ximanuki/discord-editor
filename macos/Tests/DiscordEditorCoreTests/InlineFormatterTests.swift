import Foundation
import Testing
@testable import DiscordEditorCore

@Suite("Inline toggle: wrap & unwrap")
struct InlineToggleTests {
    @Test("Wraps plain selection with every inline marker", arguments: [
        (InlineStyle.bold, "say **[hello]** world"),
        (.italic, "say *[hello]* world"),
        (.underline, "say __[hello]__ world"),
        (.strikethrough, "say ~~[hello]~~ world"),
        (.code, "say `[hello]` world"),
    ])
    func wrapsSelection(style: InlineStyle, expected: String) {
        #expect(toggled(style, "say [hello] world") == expected)
    }

    @Test("Spoiler wraps and unwraps with ||")
    func spoilerWrap() {
        let text = "結末は 犯人 です"
        let ns = text as NSString
        let selection = EditorSelection(ns.range(of: "犯人"))
        let wrapped = InlineFormatter.toggle(.spoiler, in: text, selection: selection)
        #expect(wrapped.text == "結末は ||犯人|| です")
        #expect((wrapped.text as NSString).substring(with: wrapped.selection.nsRange) == "犯人")
        #expect(InlineFormatter.isActive(.spoiler, in: wrapped.text, selection: wrapped.selection))
        let unwrapped = InlineFormatter.toggle(.spoiler, in: wrapped.text, selection: wrapped.selection)
        #expect(unwrapped.text == text)
        #expect(unwrapped.selection == selection)
    }

    @Test("Unwraps when the exact inner text is selected", arguments: [
        (InlineStyle.bold, "say **[hello]** world"),
        (.italic, "say *[hello]* world"),
        (.underline, "say __[hello]__ world"),
        (.strikethrough, "say ~~[hello]~~ world"),
        (.code, "say `[hello]` world"),
    ])
    func unwrapsExactSelection(style: InlineStyle, input: String) {
        #expect(toggled(style, input) == "say [hello] world")
    }

    @Test("Unwraps when the selection includes the markers", arguments: [
        (InlineStyle.bold, "say [**hello**] world"),
        (.italic, "say [*hello*] world"),
        (.underline, "say [__hello__] world"),
        (.strikethrough, "say [~~hello~~] world"),
        (.code, "say [`hello`] world"),
    ])
    func unwrapsSelectionIncludingMarkers(style: InlineStyle, input: String) {
        #expect(toggled(style, input) == "say [hello] world")
    }

    @Test("Unwraps when the caret is inside the markers")
    func unwrapsCaretInside() {
        #expect(toggled(.bold, "a **hel|lo** b") == "a hel|lo b")
        #expect(toggled(.strikethrough, "~~do|ne~~") == "do|ne")
        #expect(toggled(.code, "run `sw|ift test` now") == "run sw|ift test now")
        #expect(toggled(.italic, "*ab|c*") == "ab|c")
    }

    @Test("Unwraps the whole span when a partial selection lies inside it")
    func unwrapsPartialInside() {
        #expect(toggled(.bold, "**hello [world]**") == "hello [world]")
    }

    @Test("Caret with no markers inserts an empty pair with the caret inside")
    func insertsEmptyPair() {
        #expect(toggled(.bold, "abc |") == "abc **|**")
        #expect(toggled(.code, "|") == "`|`")
        #expect(toggled(.bold, "**|**") == "|")
    }

    @Test("Keeps leading/trailing whitespace and newlines outside markers")
    func preservesWhitespace() {
        #expect(toggled(.bold, "[hello ]world") == "**[hello]** world")
        #expect(toggled(.bold, "[  hi]") == "  **[hi]**")
        #expect(toggled(.italic, "[hello\n]world") == "*[hello]*\nworld")
        #expect(toggled(.underline, "x[ 日本語 \n]y") == "x __[日本語]__ \ny")
    }

    @Test("Round-trips wrap → unwrap to the original text and selection")
    func roundTrip() {
        for style in InlineStyle.allCases {
            let original = Marked("前の文 [ここを強調] 後の文")
            let once = InlineFormatter.toggle(style, in: original.text, selection: original.selection)
            let twice = InlineFormatter.toggle(style, in: once.text, selection: once.selection)
            #expect(twice.text == original.text, "style \(style)")
            #expect(twice.selection == original.selection, "style \(style)")
        }
    }

    @Test("Code wraps text containing backticks with double backticks")
    func codeWithBackticks() {
        let m = Marked("[a`b]")
        let edit = InlineFormatter.toggle(.code, in: m.text, selection: m.selection)
        #expect(edit.text == "`` a`b ``")
    }
}

@Suite("Inline toggle: nested formatting")
struct NestedToggleTests {
    @Test("Removing bold from **__text__** leaves __text__")
    func removeOuterBold() {
        #expect(toggled(.bold, "**__[text]__**") == "__[text]__")
    }

    @Test("Removing underline from **__text__** leaves **text**")
    func removeInnerUnderline() {
        #expect(toggled(.underline, "**__[text]__**") == "**[text]**")
    }

    @Test("Selection including nested markers removes only the requested pair")
    func removeWithMarkersSelected() {
        #expect(toggled(.underline, "[**__text__**]") == "[**text**]")
        #expect(toggled(.bold, "[**__text__**]") == "[__text__]")
    }

    @Test("Caret inside nested span removes only the requested style")
    func caretNested() {
        #expect(toggled(.bold, "**__te|xt__**") == "__te|xt__")
        #expect(toggled(.underline, "**__te|xt__**") == "**te|xt**")
    }

    @Test("Bold + italic share a *** run")
    func boldItalicRun() {
        #expect(toggled(.italic, "**[x]**") == "***[x]***")
        #expect(toggled(.italic, "***[x]***") == "**[x]**")
        #expect(toggled(.bold, "***[x]***") == "*[x]*")
        #expect(toggled(.bold, "*[x]*") == "***[x]***")
    }

    @Test("Adding a style inside an existing one nests cleanly")
    func addNested() {
        #expect(toggled(.underline, "**[text]**") == "**__[text]__**")
        let spoilerBold = "||**秘密**||"
        let ns = spoilerBold as NSString
        let edit = InlineFormatter.toggle(.bold, in: spoilerBold, selection: EditorSelection(ns.range(of: "秘密")))
        #expect(edit.text == "||秘密||")
    }

    @Test("Active styles reflect nesting around the selection")
    func activeStyles() {
        let m = Marked("**__[text]__**")
        #expect(InlineFormatter.activeStyles(in: m.text, selection: m.selection) == [.bold, .underline])
        let caret = Marked("~~**ab|c**~~ d")
        #expect(InlineFormatter.activeStyles(in: caret.text, selection: caret.selection) == [.bold, .strikethrough])
        let plain = Marked("plain [text]")
        #expect(InlineFormatter.activeStyles(in: plain.text, selection: plain.selection).isEmpty)
    }

    @Test("Intra-word underscores are not italic markers")
    func snakeCase() {
        let m = Marked("snake_ca|se_name")
        #expect(!InlineFormatter.isActive(.italic, in: m.text, selection: m.selection))
    }
}

@Suite("Inline toggle: multi-line selections")
struct MultiLineInlineTests {
    @Test("Wraps each non-empty line separately")
    func wrapsEachLine() {
        #expect(toggled(.bold, "[a\nb]") == "**[a**\n**b]**")
        #expect(toggled(.italic, "[one\n\ntwo]") == "*[one*\n\n*two]*")
    }

    @Test("Unwraps when every line is already wrapped")
    func unwrapsEachLine() {
        #expect(toggled(.bold, "**[a**\n**b]**") == "[a\nb]")
        #expect(toggled(.bold, "[**a**\n**b**]") == "[a\nb]")
    }

    @Test("Mixed lines get wrapped only where missing")
    func mixedLines() {
        #expect(toggled(.bold, "[**a**\nb]") == "[**a**\n**b]**")
    }
}

@Suite("Clear formatting")
struct ClearFormattingTests {
    @Test("Strips markers inside and around the selection")
    func strips() {
        #expect(command(.clearFormatting, "[**a** and __b__]") == "[a and b]")
        #expect(command(.clearFormatting, "**__[x]__**") == "[x]")
    }

    @Test("Strips ANSI escape sequences in the selection")
    func stripsANSI() {
        let text = "\u{1B}[31mred\u{1B}[0m"
        let edit = InlineFormatter.clearFormatting(in: text, selection: EditorSelection(location: 0, length: (text as NSString).length))
        #expect(edit.text == "red")
    }
}
