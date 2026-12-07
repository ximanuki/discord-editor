package com.ximanuki.discordeditor.core

import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.regex.Pattern
import kotlin.math.abs
import kotlin.math.floor

/** Discord timestamp display styles (`<t:UNIX:STYLE>`). */
enum class TimestampStyle(val code: String, val japaneseLabel: String) {
    SHORT_TIME("t", "時刻・短"),
    LONG_TIME("T", "時刻・秒つき"),
    SHORT_DATE("d", "日付・短"),
    LONG_DATE("D", "日付・長"),
    SHORT_DATE_TIME("f", "短い日時"),
    LONG_DATE_TIME("F", "曜日つき日時"),
    RELATIVE("R", "相対時間・定番");

    companion object {
        /** Order used by the Timestamp Picker (relative first — the most common choice). */
        val pickerOrder: List<TimestampStyle> =
            listOf(RELATIVE, SHORT_DATE_TIME, LONG_DATE_TIME, SHORT_DATE, LONG_DATE, SHORT_TIME, LONG_TIME)

        fun fromCode(code: String): TimestampStyle? = entries.firstOrNull { it.code == code }
    }
}

/** Inline Discord Markdown nodes. */
sealed interface InlineNode {
    data class Text(val text: String) : InlineNode
    data class Bold(val children: List<InlineNode>) : InlineNode
    data class Italic(val children: List<InlineNode>) : InlineNode
    data class Underline(val children: List<InlineNode>) : InlineNode
    data class Strikethrough(val children: List<InlineNode>) : InlineNode
    data class Spoiler(val children: List<InlineNode>) : InlineNode
    data class Code(val code: String) : InlineNode
    data class Link(val label: List<InlineNode>, val url: String) : InlineNode
    data class Timestamp(val unix: Long, val style: TimestampStyle) : InlineNode

    /** The visible plain text of this node. */
    val plainText: String
        get() = when (this) {
            is Text -> text
            is Code -> code
            is Bold -> children.joinToString("") { it.plainText }
            is Italic -> children.joinToString("") { it.plainText }
            is Underline -> children.joinToString("") { it.plainText }
            is Strikethrough -> children.joinToString("") { it.plainText }
            is Spoiler -> children.joinToString("") { it.plainText }
            is Link -> label.joinToString("") { it.plainText }
            is Timestamp -> "<t:$unix:${style.code}>"
        }
}

/** Block-level Discord Markdown nodes. Each non-container block represents one source line. */
sealed interface BlockNode {
    data class Paragraph(val inlines: List<InlineNode>) : BlockNode
    data class Heading(val level: Int, val inlines: List<InlineNode>) : BlockNode
    data class Subtext(val inlines: List<InlineNode>) : BlockNode
    data class Quote(val blocks: List<BlockNode>) : BlockNode
    data class BulletItem(val inlines: List<InlineNode>) : BlockNode
    data class NumberedItem(val number: Int, val inlines: List<InlineNode>) : BlockNode
    data class CodeBlock(val language: String, val code: String) : BlockNode
    data class AnsiBlock(val spans: List<AnsiSpan>) : BlockNode
    data object Blank : BlockNode
}

/** A flat, style-annotated text span — handy for tests and simple renderers. */
data class StyledSpan(
    val text: String,
    val styles: Set<InlineStyle> = emptySet(),
    val link: String? = null,
    val timestamp: TimestampStyle? = null,
)

/** Grapheme helpers mirroring Swift `Character` properties. */
private fun String.cp(): Int = if (isEmpty()) 0 else codePointAt(0)
private fun String.gIsWhitespace(): Boolean = isNotEmpty() && (Character.isWhitespace(cp()) || Character.isSpaceChar(cp()))
private fun String.gIsLetter(): Boolean = isNotEmpty() && Character.isLetter(cp())
private fun String.gIsNumber(): Boolean = isNotEmpty() && isNumberCodePoint(cp())
private fun String.gIsAsciiDigit(): Boolean = length == 1 && this[0] in '0'..'9'

object MarkdownParser {
    // MARK: Blocks

    fun parse(text: String): List<BlockNode> {
        val lines = LineEndings.normalize(text).split("\n")
        return parseLines(lines, allowQuotes = true)
    }

    internal fun parseLines(lines: List<String>, allowQuotes: Boolean): List<BlockNode> {
        val blocks = mutableListOf<BlockNode>()
        var index = 0
        while (index < lines.size) {
            val line = lines[index]

            // Fenced code block.
            if (line.startsWith("```")) {
                val rest = line.substring(3)
                val close = rest.indexOf("```")
                if (close >= 0 && rest.isNotEmpty()) {
                    // Single-line ```code```
                    blocks.add(BlockNode.CodeBlock("", rest.substring(0, close)))
                    index += 1
                    continue
                }
                val language = rest.trimHorizontalWhitespace()
                if (isFenceLanguage(language)) {
                    var closeIndex = -1
                    for (j in (index + 1) until lines.size) {
                        if (lines[j].trimHorizontalWhitespace() == "```") { closeIndex = j; break }
                    }
                    if (closeIndex >= 0) {
                        val code = lines.subList(index + 1, closeIndex).joinToString("\n")
                        if (language.lowercase() == "ansi") {
                            blocks.add(BlockNode.AnsiBlock(AnsiParser.parse(code)))
                        } else {
                            blocks.add(BlockNode.CodeBlock(language, code))
                        }
                        index = closeIndex + 1
                        continue
                    }
                }
            }

            if (allowQuotes) {
                if (line.startsWith(">>> ") || line == ">>>") {
                    val inner = lines.subList(index, lines.size).toMutableList()
                    inner[0] = if (line == ">>>") "" else line.substring(4)
                    blocks.add(BlockNode.Quote(parseLines(inner, allowQuotes = false)))
                    return blocks
                }
                if (line.startsWith("> ") || line == ">") {
                    val inner = mutableListOf<String>()
                    var cursor = index
                    while (cursor < lines.size && (lines[cursor].startsWith("> ") || lines[cursor] == ">")) {
                        inner.add(if (lines[cursor] == ">") "" else lines[cursor].substring(2))
                        cursor += 1
                    }
                    blocks.add(BlockNode.Quote(parseLines(inner, allowQuotes = false)))
                    index = cursor
                    continue
                }
            }

            blocks.add(parseLine(line))
            index += 1
        }
        return blocks
    }

    internal fun parseLine(line: String): BlockNode {
        if (line.trimHorizontalWhitespace().isEmpty()) return BlockNode.Blank
        if (line.startsWith("### ")) return BlockNode.Heading(3, parseInline(line.substring(4)))
        if (line.startsWith("## ")) return BlockNode.Heading(2, parseInline(line.substring(3)))
        if (line.startsWith("# ")) return BlockNode.Heading(1, parseInline(line.substring(2)))
        if (line.startsWith("-# ")) return BlockNode.Subtext(parseInline(line.substring(3)))
        if (line.startsWith("- ") || line.startsWith("* ")) return BlockNode.BulletItem(parseInline(line.substring(2)))
        LineInfo.numberedPrefixLength(line)?.let { length ->
            val number = line.substring(0, length - 2).toIntOrNull() ?: 1
            return BlockNode.NumberedItem(number, parseInline(line.substring(length)))
        }
        return BlockNode.Paragraph(parseInline(line))
    }

    // MARK: Inline

    fun parseInline(text: String): List<InlineNode> = parseInline(Graphemes.clusters(text))

    private val escapable = setOf("*", "_", "~", "|", "`", "\\", "[", "]", "(", ")", "<", ">", "#", "-")

    private fun parseInline(c: List<String>): List<InlineNode> {
        val nodes = mutableListOf<InlineNode>()
        val buffer = StringBuilder()
        var i = 0

        fun flush() {
            if (buffer.isEmpty()) return
            val last = nodes.lastOrNull()
            if (last is InlineNode.Text) nodes[nodes.size - 1] = InlineNode.Text(last.text + buffer) else nodes.add(InlineNode.Text(buffer.toString()))
            buffer.setLength(0)
        }

        fun emit(node: InlineNode) {
            flush()
            nodes.add(node)
        }

        while (i < c.size) {
            val ch = c[i]

            if (ch == "\\" && i + 1 < c.size && c[i + 1] in escapable) {
                buffer.append(c[i + 1])
                i += 2
                continue
            }

            if (ch == "`") {
                val run = runLength(c, i, "`")
                if (run <= 2) {
                    val close = findSequence(c, "`".repeat(run), i + run, skipCode = false)
                    if (close != null && close > i + run) {
                        var code = c.subList(i + run, close).joinToString("")
                        if (run == 2) code = code.trimHorizontalWhitespace()
                        emit(InlineNode.Code(code))
                        i = close + run
                        continue
                    }
                }
            }

            if (ch == "<") {
                val parsed = parseTimestamp(c, i)
                if (parsed != null) { emit(parsed.first); i = parsed.second; continue }
            }

            if (ch == "[") {
                val parsed = parseMaskedLink(c, i)
                if (parsed != null) { emit(parsed.first); i = parsed.second; continue }
            }

            if (ch == "h" && (i == 0 || !(c[i - 1].gIsLetter() || c[i - 1].gIsNumber()))) {
                val parsed = parseAutolink(c, i)
                if (parsed != null) { emit(parsed.first); i = parsed.second; continue }
            }

            if (ch == "|" && at(c, i + 1) == "|") {
                val close = findSequence(c, "||", i + 2, skipCode = true)
                if (close != null && close > i + 2) {
                    emit(InlineNode.Spoiler(parseInline(c.subList(i + 2, close))))
                    i = close + 2
                    continue
                }
            }

            if (ch == "~" && at(c, i + 1) == "~") {
                val close = findSequence(c, "~~", i + 2, skipCode = true)
                if (close != null && close > i + 2) {
                    emit(InlineNode.Strikethrough(parseInline(c.subList(i + 2, close))))
                    i = close + 2
                    continue
                }
            }

            if (ch == "*" || ch == "_") {
                val run = runLength(c, i, ch)
                if (run >= 3) {
                    val close = findRun(c, ch, minimum = 3, from = i + 3)
                    if (close != null && close > i + 3) {
                        val inner = parseInline(c.subList(i + 3, close))
                        emit(if (ch == "*") InlineNode.Bold(listOf(InlineNode.Italic(inner))) else InlineNode.Underline(listOf(InlineNode.Italic(inner))))
                        i = close + 3
                        continue
                    }
                }
                if (run >= 2) {
                    val close = findDouble(c, ch, i + 2)
                    if (close != null && close > i + 2) {
                        val inner = parseInline(c.subList(i + 2, close))
                        emit(if (ch == "*") InlineNode.Bold(inner) else InlineNode.Underline(inner))
                        i = close + 2
                        continue
                    }
                }
                if (run == 1) {
                    val next = at(c, i + 1)
                    if (next != null && !next.gIsWhitespace() &&
                        (ch == "*" || i == 0 || !(c[i - 1].gIsLetter() || c[i - 1].gIsNumber()))
                    ) {
                        val close = findSingle(c, ch, i + 1)
                        if (close != null && close > i + 1) {
                            emit(InlineNode.Italic(parseInline(c.subList(i + 1, close))))
                            i = close + 1
                            continue
                        }
                    }
                }
                // Literal run.
                buffer.append(ch.repeat(run))
                i += run
                continue
            }

            buffer.append(ch)
            i += 1
        }
        flush()
        return nodes
    }

    private fun at(c: List<String>, i: Int): String? = if (i >= 0 && i < c.size) c[i] else null

    private fun runLength(c: List<String>, i: Int, ch: String): Int {
        var n = 0
        while (i + n < c.size && c[i + n] == ch) n++
        return n
    }

    /** Finds `sequence` starting at or after `from`, optionally jumping over inline code spans. */
    private fun findSequence(c: List<String>, sequence: String, from: Int, skipCode: Boolean): Int? {
        val seq = Graphemes.clusters(sequence)
        var j = from
        while (j + seq.size <= c.size) {
            if (c[j] == "\\") { j += 2; continue }
            if (skipCode && c[j] == "`") {
                val close = findSequence(c, "`", j + 1, skipCode = false)
                if (close != null) { j = close + 1; continue }
            }
            if (c.subList(j, j + seq.size) == seq) return j
            j += 1
        }
        return null
    }

    private fun skipCodeSpan(c: List<String>, j: Int): Int? =
        if (c[j] == "`") findSequence(c, "`", j + 1, skipCode = false)?.let { it + 1 } else null

    private fun findRun(c: List<String>, ch: String, minimum: Int, from: Int): Int? {
        var j = from
        while (j < c.size) {
            if (c[j] == "\\") { j += 2; continue }
            val skipped = skipCodeSpan(c, j)
            if (skipped != null) { j = skipped; continue }
            if (c[j] == ch) {
                val n = runLength(c, j, ch)
                if (n >= minimum) return j + n - minimum
                j += n
                continue
            }
            j += 1
        }
        return null
    }

    /** Closing `**` / `__`: a run of at least two; when the run is three long, the closing pair is its *last* two characters. */
    private fun findDouble(c: List<String>, ch: String, from: Int, closingLast: Boolean = true): Int? {
        var j = from
        while (j < c.size) {
            if (c[j] == "\\") { j += 2; continue }
            val skipped = skipCodeSpan(c, j)
            if (skipped != null) { j = skipped; continue }
            if (c[j] == ch) {
                val n = runLength(c, j, ch)
                if (n >= 2) return if (n == 3 && closingLast) j + 1 else j
                j += n
                continue
            }
            j += 1
        }
        return null
    }

    /** Closing single `*` / `_` that is not part of a longer run and not preceded by whitespace. */
    private fun findSingle(c: List<String>, ch: String, from: Int): Int? {
        var j = from
        while (j < c.size) {
            if (c[j] == "\\") { j += 2; continue }
            val skipped = skipCodeSpan(c, j)
            if (skipped != null) { j = skipped; continue }
            if (c[j] == ch) {
                val n = runLength(c, j, ch)
                if (n == 1 && !c[j - 1].gIsWhitespace()) {
                    val next = at(c, j + 1)
                    if (ch == "_" && next != null && (next.gIsLetter() || next.gIsNumber())) { j += 1; continue }
                    return j
                }
                if (n == 3) return j + 2 // `*a **b***` — the last star closes the italic
                // Skip a nested bold/underline span entirely.
                if (n == 2) {
                    val close = findDouble(c, ch, j + 2, closingLast = false)
                    if (close != null) { j = close + 2; continue }
                }
                j += n
                continue
            }
            j += 1
        }
        return null
    }

    private fun parseTimestamp(c: List<String>, i: Int): Pair<InlineNode, Int>? {
        if (at(c, i + 1) != "t" || at(c, i + 2) != ":") return null
        var j = i + 3
        val digits = StringBuilder()
        if (at(c, j) == "-") { digits.append("-"); j += 1 }
        while (true) {
            val ch = at(c, j) ?: break
            if (!ch.gIsAsciiDigit()) break
            digits.append(ch)
            j += 1
        }
        val unix = digits.toString().toLongOrNull()?.takeIf { it in TimestampTag.SAFE_RANGE } ?: return null
        var style = TimestampStyle.SHORT_DATE_TIME
        if (at(c, j) == ":") {
            val s = at(c, j + 1) ?: return null
            style = TimestampStyle.fromCode(s) ?: return null
            j += 2
        }
        if (at(c, j) != ">") return null
        return InlineNode.Timestamp(unix, style) to (j + 1)
    }

    private fun parseMaskedLink(c: List<String>, i: Int): Pair<InlineNode, Int>? {
        val closeBracket = findSequence(c, "](", i + 1, skipCode = true) ?: return null
        val label = c.subList(i + 1, closeBracket)
        if ("\n" in label || "[" in label) return null
        var j = closeBracket + 2
        val url = StringBuilder()
        while (true) {
            val ch = at(c, j) ?: break
            if (ch == ")" || ch.gIsWhitespace()) break
            url.append(ch)
            j += 1
        }
        if (at(c, j) != ")") return null
        var link = url.toString()
        if (link.startsWith("<") && link.endsWith(">") && link.length >= 2) link = link.substring(1, link.length - 1)
        if (!LinkFormatter.isWebUrl(link)) return null
        return InlineNode.Link(parseInline(label), link) to (j + 1)
    }

    private fun parseAutolink(c: List<String>, i: Int): Pair<InlineNode, Int>? {
        val head = c.subList(i, minOf(c.size, i + 8)).joinToString("")
        if (!head.startsWith("https://") && !head.startsWith("http://")) return null
        var j = i
        val url = mutableListOf<String>()
        while (true) {
            val ch = at(c, j) ?: break
            if (ch.gIsWhitespace() || ch == "<" || ch == ">" || ch == "|") break
            url.add(ch)
            j += 1
        }
        while (url.isNotEmpty() && url.last() in setOf(".", ",", "!", "?", ")")) { url.removeAt(url.size - 1); j -= 1 }
        val link = url.joinToString("")
        if (!LinkFormatter.isWebUrl(link)) return null
        return InlineNode.Link(listOf(InlineNode.Text(link)), link) to j
    }

    // MARK: Flattening

    /** Flattens inline nodes into styled spans. */
    fun spans(nodes: List<InlineNode>, styles: Set<InlineStyle> = emptySet(), link: String? = null): List<StyledSpan> {
        val result = mutableListOf<StyledSpan>()
        for (node in nodes) {
            when (node) {
                is InlineNode.Text -> result.add(StyledSpan(node.text, styles, link))
                is InlineNode.Bold -> result += spans(node.children, styles + InlineStyle.BOLD, link)
                is InlineNode.Italic -> result += spans(node.children, styles + InlineStyle.ITALIC, link)
                is InlineNode.Underline -> result += spans(node.children, styles + InlineStyle.UNDERLINE, link)
                is InlineNode.Strikethrough -> result += spans(node.children, styles + InlineStyle.STRIKETHROUGH, link)
                is InlineNode.Spoiler -> result += spans(node.children, styles + InlineStyle.SPOILER, link)
                is InlineNode.Code -> result.add(StyledSpan(node.code, styles + InlineStyle.CODE, link))
                is InlineNode.Link -> result += spans(node.label, styles, node.url)
                is InlineNode.Timestamp -> result.add(StyledSpan("${node.unix}", styles, link, node.style))
            }
        }
        return result
    }
}

/** Formats Discord timestamps the way the Japanese Discord client does (`Locale.JAPANESE`). */
object DiscordTimestampFormatter {
    private val japanese: Locale = Locale.JAPAN

    private fun pattern(style: TimestampStyle): String = when (style) {
        TimestampStyle.SHORT_TIME -> "H:mm"
        TimestampStyle.LONG_TIME -> "H:mm:ss"
        TimestampStyle.SHORT_DATE -> "yyyy/MM/dd"
        TimestampStyle.LONG_DATE -> "yyyy年M月d日"
        TimestampStyle.SHORT_DATE_TIME -> "yyyy年M月d日 H:mm"
        TimestampStyle.LONG_DATE_TIME -> "yyyy年M月d日EEEE H:mm"
        TimestampStyle.RELATIVE -> error("relative has no pattern")
    }

    /** Never throws: values Discord cannot display fall back to the raw tag text. */
    fun format(unix: Long, style: TimestampStyle, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): String =
        runCatching {
            require(unix in TimestampTag.SAFE_RANGE)
            val date = Instant.ofEpochSecond(unix)
            if (style == TimestampStyle.RELATIVE) relative(date, now)
            else DateTimeFormatter.ofPattern(pattern(style), japanese).format(ZonedDateTime.ofInstant(date, zone))
        }.getOrElse { TimestampTag.make(unix, style) }

    internal fun relative(date: Instant, now: Instant): String {
        val seconds = (date.toEpochMilli() - now.toEpochMilli()) / 1000.0
        val magnitude = abs(seconds)
        val suffix = if (seconds >= 0) "後" else "前"
        fun round(x: Double): Int = floor(x + 0.5).toInt() // Swift `.rounded()` for non-negative values
        val value: Int
        val unit: String
        when {
            magnitude < 45 -> return if (seconds >= 0) "数秒後" else "数秒前"
            magnitude < 45 * 60 -> { value = round(magnitude / 60); unit = "分" }
            magnitude < 22 * 3600 -> { value = round(magnitude / 3600); unit = "時間" }
            magnitude < 26 * 86400 -> { value = round(magnitude / 86400); unit = "日" }
            magnitude < 320 * 86400 -> { value = maxOf(1, round(magnitude / (30 * 86400))); unit = "か月" }
            else -> { value = maxOf(1, round(magnitude / (365 * 86400))); unit = "年" }
        }
        return "${maxOf(1, value)}$unit$suffix"
    }

    /** Full date with weekday shown on tap / hover, e.g. `2026年12月7日 月曜日 21:00`. */
    fun tooltip(unix: Long, zone: ZoneId = ZoneId.systemDefault()): String =
        runCatching {
            require(unix in TimestampTag.SAFE_RANGE)
            DateTimeFormatter.ofPattern("yyyy年M月d日 EEEE H:mm", japanese).format(ZonedDateTime.ofInstant(Instant.ofEpochSecond(unix), zone))
        }.getOrElse { "<t:$unix>" }
}

/** Builds and inserts Discord timestamp tags (`<t:UNIX:STYLE>`). */
object TimestampTag {
    /** Discord (JavaScript `Date`) only renders ±8.64e15 ms, i.e. ±8.64e12 seconds; anything else stays plain text. */
    const val MAX_ABS_SECONDS: Long = 8_640_000_000_000L
    val SAFE_RANGE: LongRange = -MAX_ABS_SECONDS..MAX_ABS_SECONDS

    // ASCII digits only, matching the parser; no Pattern flags (see docs/ANDROID-REGEX-AUDIT.md).
    private val tagPattern = Pattern.compile("<t:-?[0-9]+(?::[tTdDfFR])?>")

    fun make(unix: Long, style: TimestampStyle): String = "<t:$unix:${style.code}>"

    fun make(date: Instant, style: TimestampStyle): String = make(Math.floorDiv(date.toEpochMilli(), 1000L), style)

    /** UTF-16 ranges of every timestamp tag in the text. */
    fun ranges(text: String): List<Range16> {
        val matcher = tagPattern.matcher(text)
        val result = mutableListOf<Range16>()
        while (matcher.find()) result.add(Range16(matcher.start(), matcher.end() - matcher.start()))
        return result
    }

    /**
     * The tag that the picker edits for this selection: a selection inside a tag, or a caret at its start
     * or strictly inside it. A caret right after the closing `>` is not "in" the tag (a new tag goes there).
     */
    fun enclosingTag(text: String, selection: EditorSelection): Range16? = ranges(text).firstOrNull { range ->
        if (selection.location < range.location || selection.end > range.end) return@firstOrNull false
        !(selection.isEmpty && selection.location == range.end)
    }

    /** The tag under the selection parsed back into `(unix, style)`, for pre-filling the picker. */
    fun enclosingTimestamp(text: String, selection: EditorSelection): InlineNode.Timestamp? {
        val range = enclosingTag(text, selection) ?: return null
        return MarkdownParser.parseInline(text.substring(range)).singleOrNull() as? InlineNode.Timestamp
    }

    /** Inserts a tag at the caret, replacing the selection — or replacing the tag the caret is inside. */
    fun insert(unix: Long, style: TimestampStyle, text: String, selection: EditorSelection): TextEdit {
        val sel = selection.clamped(text.length)
        val tag = make(unix, style)
        val range = enclosingTag(text, sel) ?: sel.range
        val caret = range.location + tag.length
        return EditApplier.apply(listOf(Replacement(range, tag)), text, sel, EditorSelection.caret(caret))
    }
}

/** Quick presets offered by the Timestamp Picker. */
enum class TimestampPreset(val label: String) {
    NOW("今"),
    PLUS_ONE_HOUR("+1時間"),
    PLUS_THREE_HOURS("+3時間"),
    TOMORROW_EVENING("明日 21:00");

    fun date(now: Instant, zone: ZoneId = ZoneId.systemDefault()): Instant = when (this) {
        NOW -> now
        PLUS_ONE_HOUR -> now.plusSeconds(3600)
        PLUS_THREE_HOURS -> now.plusSeconds(3 * 3600)
        TOMORROW_EVENING -> ZonedDateTime.ofInstant(now, zone).plusDays(1)
            .withHour(21).withMinute(0).withSecond(0).withNano(0).toInstant()
    }
}
