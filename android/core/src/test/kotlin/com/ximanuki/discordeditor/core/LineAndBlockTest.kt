package com.ximanuki.discordeditor.core

import org.junit.jupiter.api.Nested
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.Arguments
import org.junit.jupiter.params.provider.MethodSource
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class LineAndBlockTest {
    @Nested
    inner class LinePrefixes {
        @ParameterizedTest(name = "adds {0}")
        @MethodSource("com.ximanuki.discordeditor.core.LineAndBlockTest#added")
        fun addsPrefix(prefix: LinePrefix, expected: String) {
            assertEquals(expected, lineToggled(prefix, "|Title"))
        }

        @ParameterizedTest(name = "removes {0}")
        @MethodSource("com.ximanuki.discordeditor.core.LineAndBlockTest#present")
        fun removesPrefix(prefix: LinePrefix, input: String) {
            assertEquals("Ti|tle", lineToggled(prefix, input))
        }

        @Test
        fun `switches between mutually exclusive prefixes`() {
            assertEquals("### Ti|tle", lineToggled(LinePrefix.HEADING3, "## Ti|tle"))
            assertEquals("# Ti|tle", lineToggled(LinePrefix.HEADING1, "### Ti|tle"))
            assertEquals("-# Ti|tle", lineToggled(LinePrefix.SUBTEXT, "# Ti|tle"))
            assertEquals("- no|te", lineToggled(LinePrefix.BULLET, "-# no|te"))
            assertEquals("1. it|em", lineToggled(LinePrefix.NUMBERED, "- it|em"))
        }

        @Test
        fun `quote is an independent outer layer`() {
            assertEquals("> ## Ti|tle", lineToggled(LinePrefix.QUOTE, "## Ti|tle"))
            assertEquals("## Ti|tle", lineToggled(LinePrefix.QUOTE, "> ## Ti|tle"))
            assertEquals("> ### Ti|tle", lineToggled(LinePrefix.HEADING3, "> ## Ti|tle"))
        }

        @Test
        fun `applies across every touched line of a multi-line selection`() {
            assertEquals("- [a\n- b]", lineToggled(LinePrefix.BULLET, "[a\nb]"))
            assertEquals("[a\nb]", lineToggled(LinePrefix.BULLET, "[- a\n- b]"))
            assertEquals("> x[a\n> b]", lineToggled(LinePrefix.QUOTE, "x[a\nb]"))
            assertEquals("1. [a\n2. b\n3. c]", lineToggled(LinePrefix.NUMBERED, "[a\nb\nc]"))
            assertEquals("[# a\n# b]", lineToggled(LinePrefix.HEADING1, "[# a\nb]"))
        }

        @Test
        fun `skips blank lines inside a multi-line selection`() {
            assertEquals("- [a\n\n- b]", lineToggled(LinePrefix.BULLET, "[a\n\nb]"))
        }

        @Test
        fun `a selection ending at the start of a line does not touch that line`() {
            assertEquals("## [a\n]b", lineToggled(LinePrefix.HEADING2, "[a\n]b"))
        }

        @Test
        fun `heading cycle none H1 H2 H3 none`() {
            var edit = TextEdit("Title", EditorSelection.caret(0))
            val seen = mutableListOf<String>()
            repeat(4) {
                edit = LineFormatter.cycleHeading(edit.text, edit.selection)
                seen.add(edit.text)
            }
            assertEquals(listOf("# Title", "## Title", "### Title", "Title"), seen)
        }

        @Test
        fun `active line prefixes`() {
            assertEquals(setOf(LinePrefix.QUOTE, LinePrefix.HEADING2), LineFormatter.activePrefixes("> ## Ti", EditorSelection.caret(5)))
            assertEquals(setOf(LinePrefix.SUBTEXT), LineFormatter.activePrefixes("-# small", EditorSelection.caret(3)))
        }

        @Test
        fun `LineInfo parses numbered prefixes and quotes`() {
            assertEquals(LinePrefix.NUMBERED, LineInfo.parse("12. item").prefix)
            assertEquals(4, LineInfo.parse("12. item").prefixLength)
            assertEquals(4, LineInfo.parse(">>> quote").quoteLength)
            assertNull(LineInfo.parse("#hashtag").prefix)
        }
    }

    @Nested
    inner class FencedCodeBlocks {
        @Test
        fun `wraps touched lines in a fence and removes it again`() {
            val m = Marked.parse("[let x = 1\nprint(x)]")
            val wrapped = CodeBlockFormatter.toggle(m.text, m.selection)
            assertEquals("```\nlet x = 1\nprint(x)\n```", wrapped.text)
            assertNotNull(CodeBlockFormatter.enclosingBlock(wrapped.text, wrapped.selection))
            val unwrapped = CodeBlockFormatter.toggle(wrapped.text, wrapped.selection)
            assertEquals(m.text, unwrapped.text)
        }

        @Test
        fun `empty line inserts an empty fence with the caret inside`() {
            assertEquals("a\n```\n|\n```", command(FormattingCommand.CodeBlock, "a\n|"))
        }

        @Test
        fun `detects fenced blocks with languages`() {
            val text = "intro\n```swift\nlet a = 1\n```\n```ansi\n\u001B[31mx\u001B[0m\n```"
            val blocks = CodeBlockFormatter.fencedBlocks(text)
            assertEquals(2, blocks.size)
            assertEquals("swift", blocks[0].language)
            assertEquals("let a = 1", text.substring(blocks[0].contentRange.location, blocks[0].contentRange.end))
            assertTrue(blocks[1].isAnsi)
        }
    }

    @Nested
    inner class MaskedLinks {
        @Test
        fun `wraps the selected label in a masked link and selects the label`() {
            val m = Marked.parse("see [docs] now")
            val edit = LinkFormatter.apply("https://a.dev/x", null, m.text, m.selection)
            assertEquals("see [docs](https://a.dev/x) now", edit.text)
            assertEquals("docs", edit.selectedText())
        }

        @Test
        fun `inserts url as label at an empty caret`() {
            val m = Marked.parse("go |")
            assertEquals("go [https://discord.com](https://discord.com)", LinkFormatter.apply("https://discord.com", null, m.text, m.selection).text)
        }

        @Test
        fun `uses an explicit label when provided`() {
            val m = Marked.parse("|")
            assertEquals("[公式サイト](https://example.com)", LinkFormatter.apply("https://example.com", "公式サイト", m.text, m.selection).text)
        }

        @Test
        fun `replaces the URL of the link under the caret keeping the label`() {
            val text = "a [docs](https://old.dev) b"
            val caret = EditorSelection.caret(4)
            assertEquals("https://old.dev", LinkFormatter.link(text, caret)?.url)
            val edit = LinkFormatter.apply("https://new.dev", null, text, caret)
            assertEquals("a [docs](https://new.dev) b", edit.text)
            val relabeled = LinkFormatter.apply("https://new.dev", "資料", edit.text, EditorSelection.caret(4))
            assertEquals("a [資料](https://new.dev) b", relabeled.text)
        }

        @Test
        fun `unlink keeps the label`() {
            assertEquals("x docs y", LinkFormatter.unlink("x [docs](https://a.dev) y", EditorSelection.caret(4)).text)
        }

        @Test
        fun `validates http and https URLs for clipboard prefill`() {
            assertTrue(LinkFormatter.isWebUrl("https://discord.com/channels/1"))
            assertTrue(LinkFormatter.isWebUrl("  http://example.com  "))
            assertTrue(LinkFormatter.isWebUrl("HTTPS://Example.com:8443/a?b=c#d"))
            assertFalse(LinkFormatter.isWebUrl("ftp://example.com"))
            assertFalse(LinkFormatter.isWebUrl("hello world"))
            assertFalse(LinkFormatter.isWebUrl("https://"))
            assertFalse(LinkFormatter.isWebUrl("https:// example.com"))
            assertFalse(LinkFormatter.isWebUrl(""))
        }

        @Test
        fun `link pattern compiles without flags Android ICU rejects`() {
            // Regression: UNICODE_CHARACTER_CLASS made Pattern.compile throw on Android ART at launch.
            val pattern = LinkFormatter.maskedLinkPattern
            assertEquals(0, pattern.flags() and java.util.regex.Pattern.UNICODE_CHARACTER_CLASS)
            assertEquals(0, pattern.flags() and java.util.regex.Pattern.CANON_EQ)
            assertEquals(0, pattern.flags())
        }

        @Test
        fun `finds masked links with Japanese labels and stops the URL at Unicode spaces`() {
            val text = "見て\u3000[資料](https://a.dev/日本)\u3000次 [壊れ](https://b.dev\u3000x) [b](<https://c.dev>)"
            val links = LinkFormatter.links(text)
            assertEquals(listOf("資料" to "https://a.dev/日本", "b" to "https://c.dev"), links.map { it.label to it.url })
            assertEquals("[資料](https://a.dev/日本)", text.substring(links[0].range.location, links[0].range.end))
            assertTrue(LinkFormatter.links("[x](https://a.dev\u00A0y)").isEmpty())
            assertEquals("https://old.dev", LinkFormatter.link("前\u3000[ラベル](https://old.dev)", EditorSelection.caret(4))?.url)
        }

        /**
         * Static scan of every Android main source (`:core` and `:app`).
         *
         * Why a source scan: this suite runs on the desktop JVM (OpenJDK `java.util.regex`), which accepts
         * `UNICODE_CHARACTER_CLASS`, `CANON_EQ` and the embedded `(?U)` flag. Android's ART runtime compiles
         * `java.util.regex.Pattern` with ICU instead and throws `IllegalArgumentException` for them — the
         * launch crash once caused by `LinkFormatter`. A JVM test therefore cannot reproduce that failure;
         * banning the flags at the source level (plus the Robolectric reflection test in `:app`,
         * see docs/ANDROID-REGEX-AUDIT.md) is what keeps it from coming back.
         */
        @Test
        fun `no ICU-incompatible regex flags remain in Android main sources`() {
            val roots = listOf(java.io.File("src/main"), java.io.File("../app/src/main"))
            roots.forEach { assertTrue(it.isDirectory, "missing source root ${it.absolutePath}") }
            val bannedTokens = listOf("UNICODE_CHARACTER_CLASS", "CANON_EQ", "RegexOption.CANON_EQ")
            // `(?U)` alone or combined with other inline flags: `(?iU)`, `(?mU)`, `(?U-i)`, `(?-iU)` …
            val embeddedUnicodeFlag = Regex("""\(\?[idmsuxa-zA-Z-]*U""")
            val files = roots.flatMap { root ->
                root.walkTopDown().filter { it.isFile && (it.extension == "kt" || it.extension == "java") }.toList()
            }
            assertTrue(files.size >= 20, "expected the :core and :app sources, found ${files.size} files")
            val offenders = files.flatMap { file ->
                file.readLines().withIndex().flatMap { (index, line) ->
                    val where = "${file.path}:${index + 1}"
                    bannedTokens.filter { it in line }.map { "$where: $it" } +
                        embeddedUnicodeFlag.findAll(line).map { "$where: ${it.value}" }.toList()
                }
            }
            assertEquals(emptyList(), offenders)
        }

        @Test
        fun `embedded Unicode flag detector catches combined inline flags`() {
            val embeddedUnicodeFlag = Regex("""\(\?[idmsuxa-zA-Z-]*U""")
            listOf("(?U)\\w", "(?iU)x", "(?mU)^a", "(?U-i)b", "(?-iU)c", "(?imsxU)d").forEach {
                assertTrue(embeddedUnicodeFlag.containsMatchIn(it), it)
            }
            listOf("(?i)x", "(?m)^a", "(?:abc)", "(?<![a])b", "(?=x)", "(?<name>y)", "\\p{Lu}").forEach {
                assertFalse(embeddedUnicodeFlag.containsMatchIn(it), it)
            }
        }

        @Test
        fun `link command goes through the engine`() {
            val m = Marked.parse("見る [詳細] へ")
            val edit = FormattingEngine.apply(FormattingCommand.Link("https://x.dev", null), m.text, m.selection)
            assertEquals("見る [詳細](https://x.dev) へ", edit.text)
            assertEquals("見る 詳細 へ", FormattingEngine.apply(FormattingCommand.Unlink, edit.text, EditorSelection.caret(4)).text)
        }
    }

    companion object {
        @JvmStatic
        fun added(): List<Arguments> = listOf(
            Arguments.of(LinePrefix.HEADING1, "# |Title"),
            Arguments.of(LinePrefix.HEADING2, "## |Title"),
            Arguments.of(LinePrefix.HEADING3, "### |Title"),
            Arguments.of(LinePrefix.SUBTEXT, "-# |Title"),
            Arguments.of(LinePrefix.QUOTE, "> |Title"),
            Arguments.of(LinePrefix.BULLET, "- |Title"),
            Arguments.of(LinePrefix.NUMBERED, "1. |Title"),
        )

        @JvmStatic
        fun present(): List<Arguments> = listOf(
            Arguments.of(LinePrefix.HEADING1, "# Ti|tle"),
            Arguments.of(LinePrefix.HEADING2, "## Ti|tle"),
            Arguments.of(LinePrefix.HEADING3, "### Ti|tle"),
            Arguments.of(LinePrefix.SUBTEXT, "-# Ti|tle"),
            Arguments.of(LinePrefix.QUOTE, "> Ti|tle"),
            Arguments.of(LinePrefix.BULLET, "- Ti|tle"),
            Arguments.of(LinePrefix.NUMBERED, "1. Ti|tle"),
        )
    }
}
