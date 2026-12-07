package com.ximanuki.discordeditor.core

import org.junit.jupiter.api.Nested
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.Timeout
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.EnumSource
import org.junit.jupiter.params.provider.ValueSource
import java.util.concurrent.TimeUnit
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Regression suite: CRLF used to hang line iteration on macOS; every test here must terminate quickly. */
@Timeout(value = 10, unit = TimeUnit.SECONDS)
class LineEndingAndUnicodeTest {
    private val crlf = "intro\r\n```ansi\r\n\u001B[31mred\u001B[0m\r\n```\r\n**bold** tail\r\nlast"

    @Nested
    inner class Crlf {
        @Test
        fun `fencedBlocks terminates and reports exact ranges on CRLF`() {
            val blocks = CodeBlockFormatter.fencedBlocks(crlf)
            assertEquals(1, blocks.size)
            assertTrue(blocks[0].isAnsi)
            assertEquals("\u001B[31mred\u001B[0m", crlf.substring(blocks[0].contentRange))
            assertEquals("```ansi\r\n", crlf.substring(blocks[0].openRange))
            assertEquals("\r\n```", crlf.substring(blocks[0].closeRange))
        }

        @Test
        fun `fencedBlocks handles lone CR and trailing CRLF`() {
            assertEquals(1, CodeBlockFormatter.fencedBlocks("```\rcode\r```").size)
            assertTrue(CodeBlockFormatter.fencedBlocks("a\r\n\r\n").isEmpty())
        }

        @Test
        fun `touchedLineRanges iterates CRLF lines`() {
            val ns = "a\r\nbb\r\nccc"
            assertEquals(listOf("a", "bb", "ccc"), ns.touchedLineRanges(EditorSelection(0, ns.length)).map { ns.substring(it) })
            // Selection ending right after a CRLF does not touch the next line.
            assertEquals(listOf("a"), ns.touchedLineRanges(EditorSelection(0, 3)).map { ns.substring(it) })
        }

        @Test
        fun `lineBounds on the LF of a CRLF pair belongs to the terminated line`() {
            val ns = "ab\r\ncd"
            assertEquals(LineBounds(Range16(0, 2), 4), ns.lineBounds(3))
            assertEquals(LineBounds(Range16(0, 2), 4), ns.lineBounds(2))
            assertEquals(LineBounds(Range16(4, 2), 6), ns.lineBounds(4))
            assertEquals(LineBounds(Range16(7, 0), 7), "ab\r\ncd\n".lineBounds(7))
        }

        @Test
        fun `formatting state terminates on CRLF`() {
            assertTrue(FormattingEngine.state(crlf, crlf.rangeOf("red")).inAnsiBlock)
            assertEquals(setOf(InlineStyle.BOLD), FormattingEngine.state(crlf, crlf.rangeOf("bold")).inline)
        }

        @Test
        fun `inline toggle on CRLF text`() {
            val text = "one\r\ntwo"
            val all = InlineFormatter.toggle(InlineStyle.BOLD, text, EditorSelection(0, text.length))
            assertEquals("**one**\r\n**two**", all.text)
            assertEquals(text, InlineFormatter.toggle(InlineStyle.BOLD, all.text, all.selection).text)
        }

        @Test
        fun `line toggle on CRLF text`() {
            val text = "one\r\ntwo"
            assertEquals("- one\r\n- two", LineFormatter.toggle(LinePrefix.BULLET, text, EditorSelection(0, text.length)).text)
            assertEquals("```\none\r\ntwo\n```", CodeBlockFormatter.toggle(text, EditorSelection(0, text.length)).text)
        }

        @Test
        fun `normalisation at boundaries parser and library decode`() {
            assertEquals("a\nb\nc\n", LineEndings.normalize("a\r\nb\rc\n"))
            assertEquals(
                listOf(BlockNode.Heading(1, listOf(InlineNode.Text("H"))), BlockNode.Paragraph(listOf(InlineNode.Text("x")))),
                MarkdownParser.parse("# H\r\nx"),
            )
            val json = """{"schemaVersion":1,"items":[{"id":"11111111-2222-3333-4444-555555555555","kind":"draft","title":"t","content":"a\r\nb","tags":[],"pinned":false,"updatedAt":"2026-12-07T12:00:00Z"}]}"""
            assertEquals("a\nb", LibraryCodec.decode(json).items[0].content)
        }

        @Test
        fun `normalising an input value maps the selection`() {
            val edit = LineEndings.normalize("ab\r\ncd\r\nef", EditorSelection(4, 4))
            assertEquals("ab\ncd\nef", edit.text)
            assertEquals("cd\n", edit.selectedText())
        }
    }

    @Nested
    inner class UnicodeSeparators {
        @ParameterizedTest
        @ValueSource(strings = ["\u0085", " ", " ", "\r\n", "\r"])
        fun `normalize converts NEL LS PS CRLF CR to LF`(separator: String) {
            val text = "a${separator}b${separator}c"
            assertTrue(LineEndings.needsNormalization(text))
            assertEquals("a\nb\nc", LineEndings.normalize(text))
            assertFalse(LineEndings.needsNormalization("a\nb"))
        }

        @Test
        fun `parser and editor agree on line breaks for U+2028 and U+2029`() {
            val blocks = MarkdownParser.parse("# 見出し 本文 > 引用")
            assertEquals(MarkdownParser.parse("# 見出し\n本文\n> 引用"), blocks)
            assertTrue(blocks.size >= 3)
        }

        @Test
        fun `line terminator check covers every separator`() {
            for (c in listOf('\n', '\r', '\u0085', ' ', ' ')) assertTrue(c.isLineTerminator())
            assertFalse(' '.isLineTerminator())
        }

        @ParameterizedTest
        @ValueSource(strings = ["\u0085", " ", " "])
        fun `line iteration over unicode separators never loops`(separator: String) {
            val text = "a${separator}bb${separator}${separator}c$separator"
            val lines = text.touchedLineRanges(EditorSelection(0, text.length)).map { text.substring(it) }
            assertEquals(listOf("a", "bb", "", "c"), lines)
            assertEquals(listOf("- a", "- bb", "", "- c", ""), LineFormatter.toggle(LinePrefix.BULLET, text, EditorSelection(0, text.length)).text.split(separator))
            CodeBlockFormatter.fencedBlocks(text) // terminates
        }

        @Test
        fun `library decode normalises U+2028`() {
            val json = """{"schemaVersion":1,"items":[{"id":"11111111-2222-3333-4444-555555555555","kind":"draft","title":"t","content":"a b c","tags":[],"pinned":false,"updatedAt":"2026-12-07T12:00:00Z"}]}"""
            assertEquals("a\nb\nc", LibraryCodec.decode(json).items[0].content)
            val escaped = """{"schemaVersion":1,"items":[{"id":"11111111-2222-3333-4444-555555555555","kind":"draft","title":"t","content":"a\u2028b\r\nc","tags":[],"pinned":false,"updatedAt":"2026-12-07T12:00:00Z"}]}"""
            assertEquals("a\nb\nc", LibraryCodec.decode(escaped).items[0].content)
        }
    }

    @Nested
    inner class SurrogatePairs {
        private val family = "👨‍👩‍👧" // ZWJ sequence: 8 UTF-16 units
        private val flag = "🇯🇵" // regional indicator pair: 4 UTF-16 units

        @Test
        fun `snapping moves edges outward to grapheme boundaries`() {
            val text = "前$family${flag}後"
            // Start inside the family emoji, end inside the flag.
            val sel = EditorSelection(2, 1 + family.length + 1)
            val snapped = Graphemes.snapOutward(text, sel)
            assertEquals(EditorSelection(1, family.length + flag.length), snapped)
            assertEquals(EditorSelection(0, 1), Graphemes.snapOutward(text, EditorSelection(0, 1)))
            assertEquals(EditorSelection.caret(1), Graphemes.snapOutward(text, EditorSelection.caret(2)))
        }

        @ParameterizedTest(name = "{0}")
        @EnumSource(InlineStyle::class)
        fun `inline toggles never split emoji`(style: InlineStyle) {
            val text = "絵文字$family と $flag です"
            for (start in 0..text.length) {
                for (end in start..text.length) {
                    val edit = FormattingEngine.apply(FormattingCommand.Inline(style), text, EditorSelection(start, end - start))
                    assertFalse(Graphemes.hasLoneSurrogate(edit.text), "split at [$start,$end): ${edit.text}")
                    assertTrue(edit.text.contains(family) && edit.text.contains(flag), "cluster broken at [$start,$end): ${edit.text}")
                }
            }
        }

        @Test
        fun `ANSI link timestamp and line commands keep pairs intact`() {
            val text = "a${family}b"
            val mid = EditorSelection(2, 3) // inside the ZWJ sequence
            val commands = listOf(
                FormattingCommand.Ansi(AnsiStyle(foreground = AnsiForeground.RED)),
                FormattingCommand.Link("https://x.dev", null),
                FormattingCommand.Timestamp(1, TimestampStyle.RELATIVE),
                FormattingCommand.Line(LinePrefix.QUOTE),
                FormattingCommand.ClearFormatting,
                FormattingCommand.CodeBlock,
            )
            for (cmd in commands) {
                val edit = FormattingEngine.apply(cmd, text, mid)
                assertFalse(Graphemes.hasLoneSurrogate(edit.text), "$cmd -> ${edit.text}")
                assertFalse(Graphemes.hasLoneSurrogate(edit.selectedText()), "$cmd selection")
            }
            assertEquals("a**$family**b", FormattingEngine.apply(FormattingCommand.Inline(InlineStyle.BOLD), text, mid).text)
        }

        @Test
        fun `Japanese text and emoji wrap cleanly`() {
            val text = "今日は🎮ゲーム"
            val edit = FormattingEngine.apply(FormattingCommand.Inline(InlineStyle.SPOILER), text, EditorSelection(3, 1))
            assertEquals("今日は||🎮||ゲーム", edit.text)
            assertEquals("🎮", edit.selectedText())
        }

        @Test
        fun `lone surrogate detector`() {
            assertTrue(Graphemes.hasLoneSurrogate("a\uD83C"))
            assertTrue(Graphemes.hasLoneSurrogate("\uDFAEb"))
            assertFalse(Graphemes.hasLoneSurrogate("🎮日本"))
            assertEquals(listOf("a", family, flag, "日"), Graphemes.clusters("a$family${flag}日"))
        }
    }

    @Nested
    inner class FloatingBar {
        @Test
        fun `side preference from neighbouring blank-line flags`() {
            assertEquals(FloatingBarPlacement.Side.BELOW, FloatingBarPlacement.preferredSide(false, true))
            assertEquals(FloatingBarPlacement.Side.ABOVE, FloatingBarPlacement.preferredSide(false, false))
            assertEquals(FloatingBarPlacement.Side.ABOVE, FloatingBarPlacement.preferredSide(true, true))
            assertEquals(FloatingBarPlacement.Side.ABOVE, FloatingBarPlacement.preferredSide(true, false))
        }

        @Test
        fun `blank-line flags read the logical lines around the selection`() {
            val text = "one\nsel here\n\nnext"
            val sel = text.rangeOf("here")
            assertEquals(FloatingBarPlacement.Flags(false, true), FloatingBarPlacement.adjacentLinesBlank(text, sel))
            assertEquals(FloatingBarPlacement.Side.BELOW, FloatingBarPlacement.preferredSide(text, sel))
            assertEquals(FloatingBarPlacement.Flags(true, false), FloatingBarPlacement.adjacentLinesBlank("top\nmid", EditorSelection.caret(1)))
            assertEquals(FloatingBarPlacement.Flags(false, true), FloatingBarPlacement.adjacentLinesBlank("a\nlast", EditorSelection(2, 4)))
            assertEquals(FloatingBarPlacement.Flags(false, true), FloatingBarPlacement.adjacentLinesBlank("a\nlast\n", EditorSelection(2, 4)))
            assertEquals(FloatingBarPlacement.Flags(true, true), FloatingBarPlacement.adjacentLinesBlank("  \nx\n\t", EditorSelection.caret(3)))
        }

        @Test
        fun `demo selection prefers the blank space below the quote`() {
            assertEquals(FloatingBarPlacement.Side.BELOW, FloatingBarPlacement.preferredSide(DemoContent.text, DemoContent.selection))
        }
    }
}
