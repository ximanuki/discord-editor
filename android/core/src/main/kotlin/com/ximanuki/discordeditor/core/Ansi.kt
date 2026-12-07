package com.ximanuki.discordeditor.core

import java.util.regex.Pattern

/** An sRGB colour as a hex triple, independent of any UI framework. */
data class HexColor(val rgb: Int) {
    val red: Int get() = (rgb shr 16) and 0xFF
    val green: Int get() = (rgb shr 8) and 0xFF
    val blue: Int get() = rgb and 0xFF

    /** `0xFFRRGGBB`, ready for `androidx.compose.ui.graphics.Color(Long)` / `Color(Int)`. */
    val argb: Int get() = (0xFF shl 24) or (rgb and 0xFFFFFF)
    val hexString: String get() = "#%02x%02x%02x".format(red, green, blue)

    override fun toString(): String = hexString
}

/** Discord's eight supported ANSI foreground colours (SGR 30–37). */
enum class AnsiForeground(val code: Int, val englishName: String, val japaneseName: String, val color: HexColor) {
    GRAY(30, "Gray", "グレー", HexColor(0x4F545C)),
    RED(31, "Red", "赤", HexColor(0xDC322F)),
    GREEN(32, "Green", "緑", HexColor(0x859900)),
    YELLOW(33, "Yellow", "黄", HexColor(0xB58900)),
    BLUE(34, "Blue", "青", HexColor(0x268BD2)),
    PINK(35, "Pink", "ピンク", HexColor(0xD33682)),
    CYAN(36, "Cyan", "シアン", HexColor(0x2AA198)),
    WHITE(37, "White", "白", HexColor(0xFFFFFF));

    companion object {
        fun fromCode(code: Int): AnsiForeground? = entries.firstOrNull { it.code == code }
    }
}

/** Discord's eight supported ANSI background colours (SGR 40–47). */
enum class AnsiBackground(val code: Int, val englishName: String, val japaneseName: String, val color: HexColor) {
    FIREFLY_DARK_BLUE(40, "Firefly Dark Blue", "紺", HexColor(0x002B36)),
    ORANGE(41, "Orange", "橙", HexColor(0xCB4B16)),
    MARBLE_BLUE(42, "Marble Blue", "灰青", HexColor(0x586E75)),
    GRAYISH_TURQUOISE(43, "Greyish Turquoise", "青緑灰", HexColor(0x657B83)),
    GRAY(44, "Gray", "灰", HexColor(0x839496)),
    INDIGO(45, "Indigo", "藍", HexColor(0x6C71C4)),
    LIGHT_GRAY(46, "Light Gray", "薄灰", HexColor(0x93A1A1)),
    WHITE(47, "White", "白", HexColor(0xFDF6E3));

    companion object {
        fun fromCode(code: Int): AnsiBackground? = entries.firstOrNull { it.code == code }
    }
}

/** A combination of SGR attributes Discord understands. */
data class AnsiStyle(
    val foreground: AnsiForeground? = null,
    val background: AnsiBackground? = null,
    val bold: Boolean = false,
    val underline: Boolean = false,
) {
    val isPlain: Boolean get() = this == PLAIN

    /** SGR parameter list, e.g. `[1, 4, 31, 40]`. */
    val codes: List<Int>
        get() {
            val codes = mutableListOf<Int>()
            if (bold) codes.add(1)
            if (underline) codes.add(4)
            foreground?.let { codes.add(it.code) }
            background?.let { codes.add(it.code) }
            return codes.ifEmpty { listOf(0) }
        }

    /** The escape sequence using a real ESC (0x1B) byte, e.g. `"\u001B[1;31m"`. */
    val escapeSequence: String get() = Ansi.ESCAPE + "[" + codes.joinToString(";") + "m"

    /** Human-readable form for UI previews, e.g. `ESC[1;31m`. */
    val readableSequence: String get() = "ESC[" + codes.joinToString(";") + "m"

    companion object {
        val PLAIN = AnsiStyle()
    }
}

object Ansi {
    const val ESCAPE = "\u001B"
    const val RESET = "\u001B[0m"
}

/** A run of text sharing one ANSI style. */
data class AnsiSpan(val text: String, val style: AnsiStyle = AnsiStyle.PLAIN)

/** Parses Discord-flavoured ANSI SGR sequences (`ESC [ params m`). */
object AnsiParser {
    private val sgrPattern = Pattern.compile("\u001B\\[[0-9;]*m")
    private val sgrParamsPattern = Pattern.compile("\u001B\\[([0-9;]*)m")

    fun parse(text: String): List<AnsiSpan> {
        val spans = mutableListOf<AnsiSpan>()
        var style = AnsiStyle.PLAIN
        val buffer = StringBuilder()
        val scalars = text.codePoints().toArray()
        var index = 0

        fun flush() {
            if (buffer.isEmpty()) return
            val last = spans.lastOrNull()
            if (last != null && last.style == style) {
                spans[spans.size - 1] = last.copy(text = last.text + buffer)
            } else {
                spans.add(AnsiSpan(buffer.toString(), style))
            }
            buffer.setLength(0)
        }

        while (index < scalars.size) {
            val scalar = scalars[index]
            if (scalar == 0x1B && index + 1 < scalars.size && scalars[index + 1] == '['.code) {
                var cursor = index + 2
                val params = StringBuilder()
                var valid = false
                while (cursor < scalars.size) {
                    val c = scalars[cursor]
                    if (c == 'm'.code) { valid = true; break }
                    if (c in 0x30..0x39 || c == ';'.code) { params.appendCodePoint(c); cursor++; continue }
                    break
                }
                if (valid) {
                    flush()
                    style = apply(params.toString(), style)
                    index = cursor + 1
                    continue
                }
            }
            buffer.appendCodePoint(scalar)
            index++
        }
        flush()
        return spans
    }

    internal fun apply(params: String, current: AnsiStyle): AnsiStyle {
        var style = current
        val codes = if (params.isEmpty()) listOf(0) else params.split(";").map { it.toIntOrNull() ?: 0 }
        for (code in codes) {
            style = when (code) {
                0 -> AnsiStyle.PLAIN
                1 -> style.copy(bold = true)
                4 -> style.copy(underline = true)
                22 -> style.copy(bold = false)
                24 -> style.copy(underline = false)
                in 30..37 -> style.copy(foreground = AnsiForeground.fromCode(code))
                39 -> style.copy(foreground = null)
                in 40..47 -> style.copy(background = AnsiBackground.fromCode(code))
                49 -> style.copy(background = null)
                else -> style
            }
        }
        return style
    }

    /** UTF-16 ranges of every SGR sequence in the text. */
    fun sgrRanges(text: String): List<Range16> {
        val matcher = sgrPattern.matcher(text)
        val result = mutableListOf<Range16>()
        while (matcher.find()) result.add(Range16(matcher.start(), matcher.end() - matcher.start()))
        return result
    }

    /** The text with every SGR sequence removed. */
    fun stripped(text: String): String = parse(text).joinToString("") { it.text }

    internal fun paramsMatcher(text: String) = sgrParamsPattern.matcher(text)
}

/** Builds ANSI-coloured text for Discord's ```` ```ansi ```` blocks. */
object AnsiFormatter {
    /**
     * Applies a colour/style to the selection.
     * Inside an existing ```` ```ansi ```` block the selection is wrapped with `ESC[..m … ESC[0m`;
     * otherwise the selection is placed inside a new fenced ansi block. A non-`ansi` fence is switched to `ansi`
     * instead of nesting a second fence.
     */
    fun apply(style: AnsiStyle, text: String, selection: EditorSelection): TextEdit {
        val sel = selection.clamped(text.length)
        val sequence = style.escapeSequence
        val seqLength = sequence.length

        val block = CodeBlockFormatter.enclosingBlock(text, sel)
        if (block != null) {
            // Never nest a new fence inside an existing one.
            if (sel.location < block.contentRange.location || sel.end > block.contentRange.end) return TextEdit(text, sel)
            val replacements = mutableListOf<Replacement>()
            var shift = 0
            if (!block.isAnsi) {
                val openLine = text.lineBounds(block.openRange.location).content
                val languageRange = Range16(openLine.location + 3, maxOf(0, openLine.length - 3))
                replacements.add(Replacement(languageRange, "ansi"))
                shift = 4 - languageRange.length
            }
            if (sel.isEmpty) {
                replacements.add(Replacement.insert(sequence + Ansi.RESET, sel.location))
                return EditApplier.apply(replacements, text, sel, EditorSelection.caret(sel.location + shift + seqLength))
            }
            val core = InlineFormatter.trimWhitespace(text, sel.range)
            replacements.add(Replacement.insert(sequence, core.location))
            replacements.add(Replacement.insert(Ansi.RESET, core.end))
            return EditApplier.apply(replacements, text, sel, EditorSelection(core.location + shift + seqLength, core.length))
        }

        // New fenced block.
        val core = if (sel.isEmpty) sel.range else InlineFormatter.trimWhitespace(text, sel.range)
        val selected = text.substring(core)
        val atLineStart = core.location == 0 || text[core.location - 1] == '\n'
        val endIndex = core.end
        val atLineEnd = endIndex >= text.length || text[endIndex] == '\n'
        val opening = (if (atLineStart) "" else "\n") + "```ansi\n" + sequence
        val closing = Ansi.RESET + "\n```" + (if (atLineEnd) "" else "\n")
        val replacement = opening + selected + closing
        val override = EditorSelection(core.location + opening.length, core.length)
        return EditApplier.apply(listOf(Replacement(core, replacement)), text, sel, override)
    }

    /** Removes SGR sequences inside the selection, or inserts a reset at the caret inside an ansi block. */
    fun reset(text: String, selection: EditorSelection): TextEdit {
        val sel = selection.clamped(text.length)
        if (sel.isEmpty) {
            val block = CodeBlockFormatter.enclosingBlock(text, sel)
            if (block == null || !block.isAnsi) return TextEdit(text, sel)
            return EditApplier.apply(
                listOf(Replacement.insert(Ansi.RESET, sel.location)), text, sel,
                EditorSelection.caret(sel.location + Ansi.RESET.length),
            )
        }
        val sub = text.substring(sel.range)
        val replacements = AnsiParser.sgrRanges(sub).map { Replacement.delete(Range16(it.location + sel.location, it.length)) }
        return EditApplier.apply(replacements, text, sel)
    }

    /** The ANSI style in effect at the caret / selection start inside an ansi block. */
    fun activeStyle(text: String, selection: EditorSelection): AnsiStyle? {
        val block = CodeBlockFormatter.enclosingBlock(text, selection) ?: return null
        if (!block.isAnsi) return null
        val start = block.contentRange.location
        val upTo = maxOf(start, minOf(selection.location, block.contentRange.end))
        val prefix = text.substring(start, upTo)
        var style = AnsiStyle.PLAIN
        val matcher = AnsiParser.paramsMatcher(prefix)
        while (matcher.find()) style = AnsiParser.apply(matcher.group(1), style)
        return style
    }
}
