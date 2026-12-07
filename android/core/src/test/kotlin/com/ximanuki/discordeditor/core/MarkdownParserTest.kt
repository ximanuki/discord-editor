package com.ximanuki.discordeditor.core

import com.ximanuki.discordeditor.core.InlineNode.Bold
import com.ximanuki.discordeditor.core.InlineNode.Code
import com.ximanuki.discordeditor.core.InlineNode.Italic
import com.ximanuki.discordeditor.core.InlineNode.Link
import com.ximanuki.discordeditor.core.InlineNode.Spoiler
import com.ximanuki.discordeditor.core.InlineNode.Strikethrough
import com.ximanuki.discordeditor.core.InlineNode.Text
import com.ximanuki.discordeditor.core.InlineNode.Timestamp
import com.ximanuki.discordeditor.core.InlineNode.Underline
import org.junit.jupiter.api.Nested
import org.junit.jupiter.api.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class MarkdownParserTest {
    private fun inline(s: String) = MarkdownParser.parseInline(s)

    @Nested
    inner class Inline {
        @Test
        fun `basic inline styles`() {
            assertEquals(listOf(Bold(listOf(Text("b")))), inline("**b**"))
            assertEquals(listOf(Italic(listOf(Text("i")))), inline("*i*"))
            assertEquals(listOf(Italic(listOf(Text("i")))), inline("_i_"))
            assertEquals(listOf(Underline(listOf(Text("u")))), inline("__u__"))
            assertEquals(listOf(Strikethrough(listOf(Text("s")))), inline("~~s~~"))
            assertEquals(listOf(Spoiler(listOf(Text("秘密")))), inline("||秘密||"))
            assertEquals(listOf(Code("a*b*")), inline("`a*b*`"))
            assertEquals(listOf(Code("a`b")), inline("`` a`b ``"))
        }

        @Test
        fun `mixed text and nesting`() {
            assertEquals(listOf(Text("a "), Bold(listOf(Underline(listOf(Text("b"))))), Text(" c")), inline("a **__b__** c"))
            assertEquals(listOf(Bold(listOf(Italic(listOf(Text("x")))))), inline("***x***"))
            assertEquals(listOf(Italic(listOf(Text("a "), Bold(listOf(Text("b"))), Text(" c")))), inline("*a **b** c*"))
            assertEquals(listOf(Bold(listOf(Text("bold "), Italic(listOf(Text("it")))))), inline("**bold *it***"))
            assertEquals(listOf(Spoiler(listOf(Bold(listOf(Text("ネタ"))), Text("バレ")))), inline("||**ネタ**バレ||"))
        }

        @Test
        fun `spans flatten nested styles`() {
            assertEquals(
                listOf(StyledSpan("x "), StyledSpan("y", setOf(InlineStyle.SPOILER, InlineStyle.BOLD)), StyledSpan(" z")),
                MarkdownParser.spans(inline("x ||**y**|| z")),
            )
        }

        @Test
        fun `unclosed or spaced markers stay literal`() {
            assertEquals(listOf(Text("2 * 3 * 4")), inline("2 * 3 * 4"))
            assertEquals(listOf(Text("**open")), inline("**open"))
            assertEquals(listOf(Text("snake_case_name")), inline("snake_case_name"))
            assertEquals(listOf(Text("*not*")), inline("\\*not\\*"))
        }

        @Test
        fun `masked links and autolinks`() {
            assertEquals(listOf(Link(listOf(Text("公式")), "https://discord.com")), inline("[公式](https://discord.com)"))
            assertEquals(listOf(Link(listOf(Bold(listOf(Text("b")))), "https://x.dev/a")), inline("[**b**](https://x.dev/a)"))
            assertEquals(
                listOf(Text("see "), Link(listOf(Text("https://example.com")), "https://example.com"), Text(".")),
                inline("see https://example.com."),
            )
            assertEquals(listOf(Text("[x](notaurl)")), inline("[x](notaurl)"))
            assertEquals(listOf(Link(listOf(Text("a")), "https://x.dev")), inline("[a](<https://x.dev>)"))
        }

        @Test
        fun `timestamp tags with and without style`() {
            assertEquals(listOf(Timestamp(1_797_076_800, TimestampStyle.LONG_DATE_TIME)), inline("<t:1797076800:F>"))
            assertEquals(listOf(Timestamp(1_797_076_800, TimestampStyle.SHORT_DATE_TIME)), inline("<t:1797076800>"))
            assertEquals(listOf(Text("at "), Timestamp(0, TimestampStyle.RELATIVE), Text("!")), inline("at <t:0:R>!"))
            assertEquals(listOf(Text("<t:12:Q>")), inline("<t:12:Q>"))
            assertEquals(listOf(Timestamp(-5, TimestampStyle.SHORT_TIME)), inline("<t:-5:t>"))
            for (style in TimestampStyle.entries) {
                assertEquals(listOf(Timestamp(5, style)), inline("<t:5:${style.code}>"))
            }
        }

        @Test
        fun `emoji and Japanese survive grapheme-based parsing`() {
            assertEquals(listOf(Bold(listOf(Text("👨‍👩‍👧家族🇯🇵")))), inline("**👨‍👩‍👧家族🇯🇵**"))
            assertEquals("👨‍👩‍👧", inline("||👨‍👩‍👧||").single().plainText)
        }
    }

    @Nested
    inner class Blocks {
        @Test
        fun `headings subtext and lists`() {
            assertEquals(
                listOf(
                    BlockNode.Heading(1, listOf(Text("H1"))),
                    BlockNode.Heading(2, listOf(Text("H2"))),
                    BlockNode.Heading(3, listOf(Text("H3"))),
                    BlockNode.Subtext(listOf(Text("small"))),
                    BlockNode.BulletItem(listOf(Text("item"))),
                    BlockNode.NumberedItem(2, listOf(Text("second"))),
                    BlockNode.Paragraph(listOf(Text("plain"))),
                    BlockNode.Blank,
                    BlockNode.Paragraph(listOf(Text("#nospace"))),
                ),
                MarkdownParser.parse("# H1\n## H2\n### H3\n-# small\n- item\n2. second\nplain\n\n#nospace"),
            )
        }

        @Test
        fun `single-line quotes group consecutive lines and allow headings inside`() {
            assertEquals(
                listOf(
                    BlockNode.Quote(listOf(BlockNode.Heading(1, listOf(Text("見出し"))), BlockNode.Paragraph(listOf(Bold(listOf(Text("太字"))))))),
                    BlockNode.Paragraph(listOf(Text("after"))),
                ),
                MarkdownParser.parse("> # 見出し\n> **太字**\nafter"),
            )
        }

        @Test
        fun `triple quote quotes the rest of the message`() {
            assertEquals(
                listOf(
                    BlockNode.Paragraph(listOf(Text("before"))),
                    BlockNode.Quote(listOf(BlockNode.Paragraph(listOf(Text("a"))), BlockNode.Paragraph(listOf(Text("b"))))),
                ),
                MarkdownParser.parse("before\n>>> a\nb"),
            )
        }

        @Test
        fun `fenced code blocks keep raw content`() {
            assertEquals(
                listOf(BlockNode.CodeBlock("swift", "let **a** = 1"), BlockNode.CodeBlock("", "one-liner")),
                MarkdownParser.parse("```swift\nlet **a** = 1\n```\n```one-liner```"),
            )
        }

        @Test
        fun `ansi blocks are parsed into coloured spans`() {
            assertEquals(
                listOf(
                    BlockNode.AnsiBlock(
                        listOf(
                            AnsiSpan("OK", AnsiStyle(foreground = AnsiForeground.GREEN, bold = true)),
                            AnsiSpan(" done", AnsiStyle.PLAIN),
                        ),
                    ),
                ),
                MarkdownParser.parse("```ansi\n\u001B[1;32mOK\u001B[0m done\n```"),
            )
        }

        @Test
        fun `unclosed fence is treated as text`() {
            assertEquals(
                listOf(BlockNode.Paragraph(listOf(Text("```"))), BlockNode.Paragraph(listOf(Text("not closed")))),
                MarkdownParser.parse("```\nnot closed"),
            )
        }

        @Test
        fun `demo content parses every showcased feature`() {
            val blocks = MarkdownParser.parse(DemoContent.text)
            assertTrue(blocks.any { it is BlockNode.Heading && it.level == 1 })
            assertTrue(blocks.any { it is BlockNode.Subtext })
            assertTrue(blocks.any { b -> b is BlockNode.AnsiBlock && b.spans.any { it.style.foreground == AnsiForeground.PINK } })
            assertTrue(blocks.any { b -> b is BlockNode.AnsiBlock && b.spans.any { it.style.background == AnsiBackground.INDIGO } })
            assertTrue(blocks.any { b -> b is BlockNode.Quote && b.toString().contains("Spoiler") })
            val all = blocks.toString()
            for (needle in listOf("Bold", "Italic", "Underline", "Strikethrough", "Timestamp", "Link(")) {
                assertTrue(all.contains(needle), "missing $needle")
            }
            assertEquals(2, blocks.count { it == BlockNode.Blank })
        }
    }

    @Nested
    inner class State {
        @Test
        fun `demo selection reports spoiler as active`() {
            val state = FormattingEngine.state(DemoContent.text, DemoContent.selection)
            assertEquals(setOf(InlineStyle.SPOILER), state.inline)
            assertEquals(setOf(LinePrefix.QUOTE), state.lines)
            assertFalse(state.inCodeBlock)
            assertEquals("当日までヒミツ", DemoContent.text.substring(DemoContent.selection.location, DemoContent.selection.end))
        }

        @Test
        fun `inside an ansi block reports the active ANSI style`() {
            val state = FormattingEngine.state("```ansi\n\u001B[1;35mpink\u001B[0m\n```", EditorSelection.caret(16))
            assertTrue(state.inAnsiBlock)
            assertEquals(AnsiStyle(foreground = AnsiForeground.PINK, bold = true), state.ansiStyle)
            assertTrue(state.inline.isEmpty())
        }

        @Test
        fun `heading level link and timestamp are reported`() {
            val state = FormattingEngine.state("## [a](https://x.dev)", EditorSelection.caret(5))
            assertEquals(2, state.headingLevel)
            assertEquals("https://x.dev", state.link?.url)
            assertTrue(FormattingEngine.state("x <t:1:R>", EditorSelection.caret(4)).onTimestamp)
            assertNull(FormattingEngine.state("plain", EditorSelection.caret(1)).headingLevel)
        }
    }
}
