package com.ximanuki.discordeditor.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.sp
import com.ximanuki.discordeditor.core.TimestampTag

/**
 * Raw-Markdown tinting for the editor. Markers are dimmed and line prefixes tinted without changing the text,
 * and every invisible ESC (0x1B) byte is shown as a small `ESC` badge so ANSI blocks are readable and never
 * render as an empty / missing glyph. The offset mapping keeps the caret and selection exact.
 */
class EditorSyntaxTransformation(
    private val marker: Color = Color(0xFF6D6F78),
    private val prefix: Color = Color(0xFF8C95F7),
    private val timestamp: Color = Color(0xFF5FB3F9),
    private val escape: Color = Color(0xFFE17FB5),
) : VisualTransformation {
    // Only the MULTILINE inline flag is used: Android's ICU regex rejects some flags (docs/ANDROID-REGEX-AUDIT.md). [^\s\p{Z}] and
    // [0-9] instead of \S and \d keep whitespace / digit matching identical on ART (ICU) and the desktop JVM.
    private val inlineMarkers = Regex("""\*\*\*|\*\*|__|~~|\|\||(?<![\\*\p{L}\p{N}_])\*(?=[^\s\p{Z}])|(?<=[^\s\p{Z}])\*(?![*\p{L}\p{N}_])|`+""")
    private val linePrefix = Regex("""(?m)^(?:(?:>>> |> )?(?:#{1,3} |-# |- |\* |[0-9]{1,9}\. )|>>> |> )""")
    private val timestampTag = Regex("""<t:(-?[0-9]+)(?::[tTdDfFR])?>""")
    private val linkTail = Regex("""\]\((<?https?://[^\s\p{Z})]+>?)\)""")
    private val fence = Regex("""(?m)^```[\p{L}\p{N}_+-]*$""")
    private val sgrTail = Regex("""\[[0-9;]*m""")

    override fun filter(text: AnnotatedString): TransformedText {
        val source = text.text
        val escPositions = source.indices.filter { source[it] == '\u001B' }
        val shown = if (escPositions.isEmpty()) source else source.replace("\u001B", BADGE)
        val styled = AnnotatedString.Builder(shown).apply {
            fun mark(range: IntRange, style: SpanStyle) = addStyle(style, range.first, range.last + 1)
            fence.findAll(shown).forEach { mark(it.range, SpanStyle(color = prefix, fontWeight = FontWeight.SemiBold)) }
            linePrefix.findAll(shown).forEach { mark(it.range, SpanStyle(color = prefix, fontWeight = FontWeight.SemiBold)) }
            inlineMarkers.findAll(shown).forEach { mark(it.range, SpanStyle(color = marker)) }
            // Same rule as the preview parser: only tags Discord can render are tinted.
            timestampTag.findAll(shown)
                .filter { m -> m.groupValues[1].toLongOrNull()?.let { it in TimestampTag.SAFE_RANGE } == true }
                .forEach { mark(it.range, SpanStyle(color = timestamp)) }
            linkTail.findAll(shown).forEach { mark(it.range, SpanStyle(color = marker)) }
            // Badge positions come from the real ESC offsets only: literal text such as "ESCAPE" is never badged.
            escPositions.forEachIndexed { k, original ->
                val at = original + k * (BADGE.length - 1)
                val tail = sgrTail.matchAt(shown, at + BADGE.length)
                val end = tail?.range?.last?.plus(1) ?: (at + BADGE.length)
                addStyle(SpanStyle(color = escape, fontFamily = FontFamily.Monospace, fontSize = 11.sp, background = ESC_BACKGROUND), at, end)
            }
        }.toAnnotatedString()
        if (escPositions.isEmpty()) return TransformedText(styled, OffsetMapping.Identity)
        return TransformedText(styled, EscapeOffsetMapping(escPositions, source.length))
    }

    /** Each ESC (1 unit) is displayed as [BADGE] (3 units). */
    internal class EscapeOffsetMapping(private val escapes: List<Int>, private val sourceLength: Int) : OffsetMapping {
        private val extra = BADGE.length - 1

        override fun originalToTransformed(offset: Int): Int {
            val before = escapes.count { it < offset }
            return offset + before * extra
        }

        override fun transformedToOriginal(offset: Int): Int {
            var k = 0
            for (p in escapes) {
                val start = p + k * extra
                if (offset <= start) return (offset - k * extra).coerceIn(0, sourceLength)
                if (offset < start + BADGE.length) return p
                k++
            }
            return (offset - k * extra).coerceIn(0, sourceLength)
        }
    }

    override fun equals(other: Any?): Boolean = other is EditorSyntaxTransformation
    override fun hashCode(): Int = 1

    companion object {
        const val BADGE = "ESC"
        internal val ESC_BACKGROUND = Color(0x26E17FB5)
    }
}
