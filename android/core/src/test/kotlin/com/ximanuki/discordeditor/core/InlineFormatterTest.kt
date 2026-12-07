package com.ximanuki.discordeditor.core

import org.junit.jupiter.api.DisplayName
import org.junit.jupiter.api.Nested
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.Arguments
import org.junit.jupiter.params.provider.EnumSource
import org.junit.jupiter.params.provider.MethodSource
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class InlineFormatterTest {
    @Nested
    @DisplayName("Inline toggle: wrap & unwrap")
    inner class WrapUnwrap {
        @ParameterizedTest(name = "wrap {0}")
        @MethodSource("com.ximanuki.discordeditor.core.InlineFormatterTest#wrapped")
        fun wrapsSelection(style: InlineStyle, expected: String) {
            assertEquals(expected, toggled(style, "say [hello] world"))
        }

        @ParameterizedTest(name = "unwrap exact {0}")
        @MethodSource("com.ximanuki.discordeditor.core.InlineFormatterTest#wrapped")
        fun unwrapsExactSelection(style: InlineStyle, input: String) {
            assertEquals("say [hello] world", toggled(style, input))
        }

        @ParameterizedTest(name = "unwrap incl. markers {0}")
        @MethodSource("com.ximanuki.discordeditor.core.InlineFormatterTest#markersSelected")
        fun unwrapsSelectionIncludingMarkers(style: InlineStyle, input: String) {
            assertEquals("say [hello] world", toggled(style, input))
        }

        @Test
        fun `spoiler unwraps when the selection includes the pipes`() {
            val text = "say ||hello|| world"
            val edit = InlineFormatter.toggle(InlineStyle.SPOILER, text, text.rangeOf("||hello||"))
            assertEquals("say hello world", edit.text)
            assertEquals("hello", edit.selectedText())
        }

        @Test
        fun `spoiler wraps and unwraps with pipes`() {
            val text = "結末は 犯人 です"
            val selection = text.rangeOf("犯人")
            val wrapped = InlineFormatter.toggle(InlineStyle.SPOILER, text, selection)
            assertEquals("結末は ||犯人|| です", wrapped.text)
            assertEquals("犯人", wrapped.selectedText())
            assertTrue(InlineFormatter.isActive(InlineStyle.SPOILER, wrapped.text, wrapped.selection))
            val unwrapped = InlineFormatter.toggle(InlineStyle.SPOILER, wrapped.text, wrapped.selection)
            assertEquals(text, unwrapped.text)
            assertEquals(selection, unwrapped.selection)
        }

        @Test
        fun `unwraps when the caret is inside the markers`() {
            assertEquals("a hel|lo b", toggled(InlineStyle.BOLD, "a **hel|lo** b"))
            assertEquals("do|ne", toggled(InlineStyle.STRIKETHROUGH, "~~do|ne~~"))
            assertEquals("run sw|ift test now", toggled(InlineStyle.CODE, "run `sw|ift test` now"))
            assertEquals("ab|c", toggled(InlineStyle.ITALIC, "*ab|c*"))
        }

        @Test
        fun `unwraps the whole span when a partial selection lies inside it`() {
            assertEquals("hello [world]", toggled(InlineStyle.BOLD, "**hello [world]**"))
        }

        @Test
        fun `caret with no markers inserts an empty pair with the caret inside`() {
            assertEquals("abc **|**", toggled(InlineStyle.BOLD, "abc |"))
            assertEquals("`|`", toggled(InlineStyle.CODE, "|"))
            assertEquals("|", toggled(InlineStyle.BOLD, "**|**"))
        }

        @Test
        fun `keeps leading and trailing whitespace and newlines outside markers`() {
            assertEquals("**[hello]** world", toggled(InlineStyle.BOLD, "[hello ]world"))
            assertEquals("  **[hi]**", toggled(InlineStyle.BOLD, "[  hi]"))
            assertEquals("*[hello]*\nworld", toggled(InlineStyle.ITALIC, "[hello\n]world"))
            assertEquals("x __[日本語]__ \ny", toggled(InlineStyle.UNDERLINE, "x[ 日本語 \n]y"))
            assertEquals("　**[全角]**　", toggled(InlineStyle.BOLD, "[　全角　]"))
        }

        @ParameterizedTest(name = "round trip {0}")
        @EnumSource(InlineStyle::class)
        fun roundTrip(style: InlineStyle) {
            val original = Marked.parse("前の文 [ここを強調] 後の文")
            val once = InlineFormatter.toggle(style, original.text, original.selection)
            val twice = InlineFormatter.toggle(style, once.text, once.selection)
            assertEquals(original.text, twice.text)
            assertEquals(original.selection, twice.selection)
        }

        @Test
        fun `code wraps text containing backticks with double backticks`() {
            val m = Marked.parse("[a`b]")
            assertEquals("`` a`b ``", InlineFormatter.toggle(InlineStyle.CODE, m.text, m.selection).text)
        }
    }

    @Nested
    @DisplayName("Inline toggle: nested formatting")
    inner class Nesting {
        @Test
        fun `removing bold from bold-underline leaves underline`() {
            assertEquals("__[text]__", toggled(InlineStyle.BOLD, "**__[text]__**"))
        }

        @Test
        fun `removing underline from bold-underline leaves bold`() {
            assertEquals("**[text]**", toggled(InlineStyle.UNDERLINE, "**__[text]__**"))
        }

        @Test
        fun `selection including nested markers removes only the requested pair`() {
            assertEquals("[**text**]", toggled(InlineStyle.UNDERLINE, "[**__text__**]"))
            assertEquals("[__text__]", toggled(InlineStyle.BOLD, "[**__text__**]"))
        }

        @Test
        fun `caret inside nested span removes only the requested style`() {
            assertEquals("__te|xt__", toggled(InlineStyle.BOLD, "**__te|xt__**"))
            assertEquals("**te|xt**", toggled(InlineStyle.UNDERLINE, "**__te|xt__**"))
        }

        @Test
        fun `bold and italic share a triple-star run`() {
            assertEquals("***[x]***", toggled(InlineStyle.ITALIC, "**[x]**"))
            assertEquals("**[x]**", toggled(InlineStyle.ITALIC, "***[x]***"))
            assertEquals("*[x]*", toggled(InlineStyle.BOLD, "***[x]***"))
            assertEquals("***[x]***", toggled(InlineStyle.BOLD, "*[x]*"))
        }

        @Test
        fun `adding a style inside an existing one nests cleanly`() {
            assertEquals("**__[text]__**", toggled(InlineStyle.UNDERLINE, "**[text]**"))
            val spoilerBold = "||**秘密**||"
            val edit = InlineFormatter.toggle(InlineStyle.BOLD, spoilerBold, spoilerBold.rangeOf("秘密"))
            assertEquals("||秘密||", edit.text)
        }

        @Test
        fun `active styles reflect nesting around the selection`() {
            val m = Marked.parse("**__[text]__**")
            assertEquals(setOf(InlineStyle.BOLD, InlineStyle.UNDERLINE), InlineFormatter.activeStyles(m.text, m.selection))
            val caret = Marked.parse("~~**ab|c**~~ d")
            assertEquals(setOf(InlineStyle.BOLD, InlineStyle.STRIKETHROUGH), InlineFormatter.activeStyles(caret.text, caret.selection))
            val plain = Marked.parse("plain [text]")
            assertTrue(InlineFormatter.activeStyles(plain.text, plain.selection).isEmpty())
        }

        @Test
        fun `intra-word underscores are not italic markers`() {
            val m = Marked.parse("snake_ca|se_name")
            assertFalse(InlineFormatter.isActive(InlineStyle.ITALIC, m.text, m.selection))
        }
    }

    @Nested
    @DisplayName("Inline toggle: multi-line selections")
    inner class MultiLine {
        @Test
        fun `wraps each non-empty line separately`() {
            assertEquals("**[a**\n**b]**", toggled(InlineStyle.BOLD, "[a\nb]"))
            assertEquals("*[one*\n\n*two]*", toggled(InlineStyle.ITALIC, "[one\n\ntwo]"))
        }

        @Test
        fun `unwraps when every line is already wrapped`() {
            assertEquals("[a\nb]", toggled(InlineStyle.BOLD, "**[a**\n**b]**"))
            assertEquals("[a\nb]", toggled(InlineStyle.BOLD, "[**a**\n**b**]"))
        }

        @Test
        fun `mixed lines get wrapped only where missing`() {
            assertEquals("[**a**\n**b]**", toggled(InlineStyle.BOLD, "[**a**\nb]"))
        }

        @Test
        fun `multi-line selection keeps the trailing newline outside the markers`() {
            assertEquals("**[日本**\n**語**\n]", toggled(InlineStyle.BOLD, "[日本\n語\n]"))
        }
    }

    @Nested
    @DisplayName("Clear formatting")
    inner class Clear {
        @Test
        fun `strips markers inside and around the selection`() {
            assertEquals("[a and b]", command(FormattingCommand.ClearFormatting, "[**a** and __b__]"))
            assertEquals("[x]", command(FormattingCommand.ClearFormatting, "**__[x]__**"))
        }

        @Test
        fun `strips markers around the caret`() {
            assertEquals("a|b", command(FormattingCommand.ClearFormatting, "**~~a|b~~**"))
        }

        @Test
        fun `strips ANSI escape sequences in the selection`() {
            val text = "\u001B[31mred\u001B[0m"
            assertEquals("red", InlineFormatter.clearFormatting(text, EditorSelection(0, text.length)).text)
        }
    }

    companion object {
        @JvmStatic
        fun wrapped(): List<Arguments> = listOf(
            Arguments.of(InlineStyle.BOLD, "say **[hello]** world"),
            Arguments.of(InlineStyle.ITALIC, "say *[hello]* world"),
            Arguments.of(InlineStyle.UNDERLINE, "say __[hello]__ world"),
            Arguments.of(InlineStyle.STRIKETHROUGH, "say ~~[hello]~~ world"),
            Arguments.of(InlineStyle.CODE, "say `[hello]` world"),
        )

        @JvmStatic
        fun markersSelected(): List<Arguments> = listOf(
            Arguments.of(InlineStyle.BOLD, "say [**hello**] world"),
            Arguments.of(InlineStyle.ITALIC, "say [*hello*] world"),
            Arguments.of(InlineStyle.UNDERLINE, "say [__hello__] world"),
            Arguments.of(InlineStyle.STRIKETHROUGH, "say [~~hello~~] world"),
            Arguments.of(InlineStyle.CODE, "say [`hello`] world"),
        )
    }
}
