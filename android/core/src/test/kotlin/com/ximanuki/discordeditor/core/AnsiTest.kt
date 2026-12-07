package com.ximanuki.discordeditor.core

import org.junit.jupiter.api.Nested
import org.junit.jupiter.api.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class AnsiTest {
    @Nested
    inner class Builder {
        @Test
        fun `exposes Discord's 8 foreground and 8 background colours`() {
            assertEquals((30..37).toList(), AnsiForeground.entries.map { it.code })
            assertEquals((40..47).toList(), AnsiBackground.entries.map { it.code })
            assertEquals(listOf("Gray", "Red", "Green", "Yellow", "Blue", "Pink", "Cyan", "White"), AnsiForeground.entries.map { it.englishName })
            assertEquals("#dc322f", AnsiForeground.RED.color.hexString)
            assertEquals("#6c71c4", AnsiBackground.INDIGO.color.hexString)
            assertEquals(0xFFDC322F.toInt(), AnsiForeground.RED.color.argb)
        }

        @Test
        fun `builds escape sequences with a real ESC byte`() {
            assertEquals("\u001B[31m", AnsiStyle(foreground = AnsiForeground.RED).escapeSequence)
            assertEquals("\u001B[1;34m", AnsiStyle(foreground = AnsiForeground.BLUE, bold = true).escapeSequence)
            assertEquals(
                "\u001B[1;4;37;45m",
                AnsiStyle(AnsiForeground.WHITE, AnsiBackground.INDIGO, bold = true, underline = true).escapeSequence,
            )
            assertEquals("\u001B[0m", AnsiStyle.PLAIN.escapeSequence)
            assertEquals(0x1B.toByte(), AnsiStyle(foreground = AnsiForeground.RED).escapeSequence.toByteArray(Charsets.UTF_8).first())
            assertEquals("ESC[1;31m", AnsiStyle(foreground = AnsiForeground.RED, bold = true).readableSequence)
        }

        @Test
        fun `wraps a selection outside any block in a fenced ansi block`() {
            val m = Marked.parse("注意: [重要] です")
            val edit = AnsiFormatter.apply(AnsiStyle(foreground = AnsiForeground.RED, bold = true), m.text, m.selection)
            assertEquals("注意: \n```ansi\n\u001B[1;31m重要\u001B[0m\n```\n です", edit.text)
            assertEquals("重要", edit.selectedText())
            val blocks = CodeBlockFormatter.fencedBlocks(edit.text)
            assertTrue(blocks.size == 1 && blocks[0].isAnsi)
        }

        @Test
        fun `whole-line selection produces a clean fenced block`() {
            val edit = AnsiFormatter.apply(AnsiStyle(foreground = AnsiForeground.GREEN), "ok", EditorSelection(0, 2))
            assertEquals("```ansi\n\u001B[32mok\u001B[0m\n```", edit.text)
        }

        @Test
        fun `inside an existing ansi block wraps only the selection with SGR and reset`() {
            val text = "```ansi\nhello world\n```"
            val edit = AnsiFormatter.apply(AnsiStyle(foreground = AnsiForeground.CYAN), text, text.rangeOf("world"))
            assertEquals("```ansi\nhello \u001B[36mworld\u001B[0m\n```", edit.text)
            assertEquals(AnsiStyle(foreground = AnsiForeground.CYAN), AnsiFormatter.activeStyle(edit.text, edit.selection))
        }

        @Test
        fun `reset strips SGR sequences inside the selection`() {
            val text = "```ansi\n\u001B[1;31mred\u001B[0m text\n```"
            val edit = AnsiFormatter.reset(text, EditorSelection(8, text.length - 8 - 4))
            assertEquals("```ansi\nred text\n```", edit.text)
        }

        @Test
        fun `reset at a caret inside an ansi block inserts ESC 0m`() {
            assertEquals("```ansi\na\u001B[0mb\n```", AnsiFormatter.reset("```ansi\nab\n```", EditorSelection.caret(9)).text)
        }

        @Test
        fun `reset at a caret outside an ansi block is a no-op`() {
            assertEquals("plain", AnsiFormatter.reset("plain", EditorSelection.caret(2)).text)
        }
    }

    @Nested
    inner class FenceSafety {
        @Test
        fun `colouring inside a js fence switches the fence to ansi without nesting`() {
            val text = "```js\nconst a = 1\n```"
            val edit = AnsiFormatter.apply(AnsiStyle(foreground = AnsiForeground.RED), text, text.rangeOf("const"))
            assertEquals("```ansi\n\u001B[31mconst\u001B[0m a = 1\n```", edit.text)
            assertEquals("const", edit.selectedText())
            assertEquals(1, CodeBlockFormatter.fencedBlocks(edit.text).size)
        }

        @Test
        fun `a selection on a fence line is left unchanged`() {
            val text = "```js\nx\n```"
            assertEquals(text, AnsiFormatter.apply(AnsiStyle(foreground = AnsiForeground.RED), text, EditorSelection(0, 5)).text)
        }

        @Test
        fun `bare fence gains the ansi tag`() {
            val text = "```\nhi\n```"
            assertEquals("```ansi\n\u001B[32mhi\u001B[0m\n```", AnsiFormatter.apply(AnsiStyle(foreground = AnsiForeground.GREEN), text, text.rangeOf("hi")).text)
        }

        @Test
        fun `caret inside an ansi block inserts sequence and reset with the caret between`() {
            val text = "```ansi\nab\n```"
            val edit = FormattingEngine.apply(FormattingCommand.Ansi(AnsiStyle(foreground = AnsiForeground.PINK)), text, EditorSelection.caret(9))
            assertEquals("```ansi\na\u001B[35m\u001B[0mb\n```", edit.text)
            assertEquals(EditorSelection.caret(9 + 5), edit.selection)
        }
    }

    @Nested
    inner class Parser {
        @Test
        fun `parses colours bold underline and reset into spans`() {
            val spans = AnsiParser.parse("plain \u001B[1;31mbold red\u001B[0m \u001B[4;32;40munder\u001B[0m")
            assertEquals(
                listOf(
                    AnsiSpan("plain ", AnsiStyle.PLAIN),
                    AnsiSpan("bold red", AnsiStyle(foreground = AnsiForeground.RED, bold = true)),
                    AnsiSpan(" ", AnsiStyle.PLAIN),
                    AnsiSpan("under", AnsiStyle(AnsiForeground.GREEN, AnsiBackground.FIREFLY_DARK_BLUE, underline = true)),
                ),
                spans,
            )
        }

        @Test
        fun `styles accumulate until reset and ESC m is a reset`() {
            val spans = AnsiParser.parse("\u001B[31mA\u001B[1mB\u001B[mC")
            assertEquals(listOf("A", "B", "C"), spans.map { it.text })
            assertEquals(AnsiStyle(foreground = AnsiForeground.RED, bold = true), spans[1].style)
            assertEquals(AnsiStyle.PLAIN, spans[2].style)
        }

        @Test
        fun `default colour codes 39 and 49 clear fg and bg`() {
            val spans = AnsiParser.parse("\u001B[33;44mX\u001B[39mY\u001B[49mZ")
            assertEquals(AnsiStyle(background = AnsiBackground.GRAY), spans[1].style)
            assertEquals(AnsiStyle.PLAIN, spans[2].style)
        }

        @Test
        fun `22 and 24 clear bold and underline`() {
            val spans = AnsiParser.parse("\u001B[1;4mX\u001B[22mY\u001B[24mZ")
            assertEquals(AnsiStyle(underline = true), spans[1].style)
            assertEquals(AnsiStyle.PLAIN, spans[2].style)
        }

        @Test
        fun `malformed sequences stay literal and Japanese text survives`() {
            val spans = AnsiParser.parse("\u001B[31x日本語")
            assertEquals(1, spans.size)
            assertEquals("\u001B[31x日本語", spans[0].text)
            assertEquals("色付き", AnsiParser.stripped("\u001B[35m色付き\u001B[0m"))
            assertEquals("👨‍👩‍👧🇯🇵", AnsiParser.stripped("\u001B[31m👨‍👩‍👧\u001B[0m🇯🇵"))
        }

        @Test
        fun `finds SGR ranges`() {
            assertEquals(listOf(Range16(1, 7), Range16(9, 4)), AnsiParser.sgrRanges("a\u001B[1;31mb\u001B[0m"))
        }
    }
}
