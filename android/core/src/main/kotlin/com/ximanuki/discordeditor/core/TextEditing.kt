package com.ximanuki.discordeditor.core

import java.text.BreakIterator

/**
 * A UTF-16 range (`NSRange` semantics). Every offset in the core is expressed in UTF-16 code units,
 * which is exactly what `String` indices and Compose `TextRange` use on Android and what `NSString` uses on macOS.
 */
data class Range16(val location: Int, val length: Int) {
    val end: Int get() = location + length

    fun intersection(other: Range16): Range16 {
        val start = maxOf(location, other.location)
        val stop = minOf(end, other.end)
        return if (stop <= start) Range16(0, 0) else Range16(start, stop - start)
    }

    fun union(other: Range16): Range16 {
        val start = minOf(location, other.location)
        val stop = maxOf(end, other.end)
        return Range16(start, stop - start)
    }

    override fun toString(): String = "{$location, $length}"
}

/** A selection expressed in UTF-16 code units. */
data class EditorSelection(val location: Int, val length: Int = 0) {
    constructor(range: Range16) : this(range.location, range.length)

    init {
        require(location >= 0 && length >= 0) { "negative selection $location/$length" }
    }

    val end: Int get() = location + length
    val isEmpty: Boolean get() = length == 0
    val range: Range16 get() = Range16(location, length)

    /** Clamps the selection so it fits inside a text with the given UTF-16 length. */
    fun clamped(total: Int): EditorSelection {
        val start = location.coerceIn(0, total)
        val stop = maxOf(start, end).coerceAtMost(total)
        return EditorSelection(start, stop - start)
    }

    override fun toString(): String = "{$location, $length}"

    companion object {
        fun caret(location: Int) = EditorSelection(maxOf(0, location), 0)

        /** Builds a selection from possibly reversed / negative bounds (e.g. a backwards drag). */
        fun between(a: Int, b: Int): EditorSelection {
            val start = maxOf(0, minOf(a, b))
            return EditorSelection(start, maxOf(0, maxOf(a, b) - start))
        }
    }
}

/** The result of a formatting operation: the full new text plus the selection that should follow it. */
data class TextEdit(val text: String, val selection: EditorSelection)

/** A single replacement in UTF-16 coordinates of the *original* text. */
internal data class Replacement(val range: Range16, val text: String) {
    val delta: Int get() = text.length - range.length

    companion object {
        fun insert(text: String, at: Int) = Replacement(Range16(at, 0), text)
        fun delete(range: Range16) = Replacement(range, "")
    }
}

internal object EditApplier {
    /**
     * Applies non-overlapping replacements (any order) and maps the old selection into the new text.
     * The start of the selection sticks *after* insertions made exactly at it; the end sticks *before* them,
     * so wrapping `[a, b)` with markers keeps exactly the wrapped content selected.
     */
    fun apply(
        replacements: List<Replacement>,
        text: String,
        selection: EditorSelection,
        override: EditorSelection? = null,
    ): TextEdit {
        val sorted = normalized(replacements)
        val result = StringBuilder(text)
        for (replacement in sorted.asReversed()) {
            result.replace(replacement.range.location, replacement.range.end, replacement.text)
        }
        val newSelection = override ?: run {
            val start = map(selection.location, sorted, stickAfterInsertion = true)
            var end = map(selection.end, sorted, stickAfterInsertion = selection.isEmpty)
            if (end < start) end = start
            EditorSelection(start, end - start)
        }
        return TextEdit(result.toString(), newSelection.clamped(result.length))
    }

    /** Removes exact duplicates and sorts by location (insertions before deletions at the same location). */
    fun normalized(replacements: List<Replacement>): List<Replacement> =
        replacements.distinct().sortedWith(compareBy({ it.range.location }, { it.range.length }))

    fun map(position: Int, replacements: List<Replacement>, stickAfterInsertion: Boolean): Int {
        var delta = 0
        for (replacement in replacements) {
            val range = replacement.range
            if (range.length == 0) {
                if (range.location < position || (range.location == position && stickAfterInsertion)) {
                    delta += replacement.text.length
                }
            } else if (range.end <= position) {
                delta += replacement.delta
            } else if (range.location < position) {
                // Position falls inside a replaced range: collapse to the start of that range.
                return range.location + delta
            }
        }
        return position + delta
    }
}

// MARK: - NSString-compatible line helpers

internal fun Char.isLineTerminator(): Boolean =
    this == '\n' || this == '\r' || this == '\u0085' || this == ' ' || this == ' '

/** Mirrors Swift `unichar.isWhitespaceOrNewline` (space, tab, LF, CR, ideographic space). */
internal fun Char.isWhitespaceOrNewline(): Boolean =
    this == ' ' || this == '\t' || this == '\n' || this == '\r' || this == '　'

internal fun String.charOrNull(index: Int): Char? = if (index in indices) this[index] else null

internal fun String.substring(range: Range16): String = substring(range.location, range.end)

/** Result of `NSString.getLineStart(_:end:contentsEnd:for:)`. */
internal data class LineBounds(val content: Range16, val end: Int)

/**
 * Content range of the line at `index` plus the location just past its terminator
 * (`\n`, `\r\n`, `\r`, U+0085, U+2028 or U+2029) — identical to `NSString.lineBounds(at:)` in the macOS core.
 */
internal fun String.lineBounds(index: Int): LineBounds {
    val safe = index.coerceIn(0, length)
    // An index on the `\n` of a `\r\n` pair belongs to the line that the pair terminates.
    var probe = safe
    if (probe < length && this[probe] == '\n' && probe > 0 && this[probe - 1] == '\r') probe -= 1
    var start = probe
    while (start > 0 && !this[start - 1].isLineTerminator()) start--
    var contentsEnd = start
    while (contentsEnd < length && !this[contentsEnd].isLineTerminator()) contentsEnd++
    val end = when {
        contentsEnd >= length -> length
        this[contentsEnd] == '\r' && contentsEnd + 1 < length && this[contentsEnd + 1] == '\n' -> contentsEnd + 2
        else -> contentsEnd + 1
    }
    return LineBounds(Range16(start, contentsEnd - start), end)
}

/** Range of the line containing `index` without its trailing newline. */
internal fun String.lineContentRange(index: Int): Range16 = lineBounds(index).content

/**
 * Content ranges (without newlines) for every line touched by the selection.
 * A non-empty selection that ends exactly at the start of a line does not touch that line.
 */
internal fun String.touchedLineRanges(selection: EditorSelection): List<Range16> {
    val ranges = mutableListOf<Range16>()
    var effectiveEnd = minOf(selection.end, length)
    if (selection.length > 0 && effectiveEnd > selection.location && this[effectiveEnd - 1].isLineTerminator()) {
        effectiveEnd -= 1
        if (effectiveEnd > selection.location && this[effectiveEnd] == '\n' && this[effectiveEnd - 1] == '\r') {
            effectiveEnd -= 1
        }
    }
    var cursor = minOf(selection.location, length)
    while (true) {
        val (line, next) = lineBounds(cursor)
        ranges.add(line)
        // Advance past the real terminator; stop at the end of text or past the selection.
        if (next <= cursor || line.end >= length) break
        if (next > effectiveEnd) break
        cursor = next
    }
    return ranges
}

/** Swift `.whitespaces` (Unicode Zs + tab). */
internal fun Char.isHorizontalWhitespace(): Boolean = this == '\t' || Character.getType(this) == Character.SPACE_SEPARATOR.toInt()

internal fun String.trimHorizontalWhitespace(): String = trim { it.isHorizontalWhitespace() }

/** Line-ending normalisation applied at every input boundary (typing/paste, library load, parser). */
object LineEndings {
    private val foreignBreaks = setOf('\r', '\u0085', ' ', ' ')

    /** True when the text contains a line break other than `\n`. */
    fun needsNormalization(text: String): Boolean = text.any { it in foreignBreaks }

    /** Converts `\r\n`, lone `\r`, U+0085, U+2028 and U+2029 to `\n`. */
    fun normalize(text: String): String {
        if (!needsNormalization(text)) return text
        return text.replace("\r\n", "\n")
            .replace('\r', '\n')
            .replace('\u0085', '\n')
            .replace(' ', '\n')
            .replace(' ', '\n')
    }

    /**
     * Normalises an input value and maps a selection through it (each `\r\n` collapses to one unit),
     * so the caret never lands between a removed `\r` and its `\n`.
     */
    fun normalize(text: String, selection: EditorSelection): TextEdit {
        if (!needsNormalization(text)) return TextEdit(text, selection)
        fun mapOffset(offset: Int): Int {
            var removed = 0
            var i = 0
            val limit = offset.coerceIn(0, text.length)
            while (i < limit) {
                if (text[i] == '\r' && i + 1 < text.length && text[i + 1] == '\n') {
                    // The `\r` of a CRLF pair disappears; an offset between `\r` and `\n` maps onto the `\n`.
                    removed += 1
                }
                i++
            }
            return limit - removed
        }
        val normalized = normalize(text)
        val start = mapOffset(selection.location)
        val end = mapOffset(selection.end)
        return TextEdit(normalized, EditorSelection.between(start, end).clamped(normalized.length))
    }
}

/**
 * Grapheme-cluster safety for UTF-16 editing boundaries.
 *
 * Compose (like `NSTextView`) reports selections in UTF-16 units. A selection edge that falls inside a surrogate pair,
 * a ZWJ emoji sequence or a regional-indicator flag would make formatting split the cluster and leave lone surrogates,
 * so every command first snaps its selection *outward* to the nearest grapheme boundaries.
 */
object Graphemes {
    private fun iterator(text: String): BreakIterator = BreakIterator.getCharacterInstance().also { it.setText(text) }

    /** Snaps the start backward and the end forward to grapheme-cluster boundaries. */
    fun snapOutward(text: String, selection: EditorSelection): EditorSelection {
        val clamped = selection.clamped(text.length)
        if (text.isEmpty()) return clamped
        val it = iterator(text)
        var start = clamped.location
        var end = clamped.end
        if (start in 1 until text.length && !it.isBoundary(start)) start = it.preceding(start)
        if (clamped.isEmpty) return EditorSelection.caret(start)
        if (end in 1 until text.length && !it.isBoundary(end)) end = it.following(end)
        if (end < start) end = start
        return EditorSelection(start, end - start)
    }

    /** Splits text into extended grapheme clusters. */
    fun clusters(text: String): List<String> {
        if (text.isEmpty()) return emptyList()
        val it = iterator(text)
        val result = ArrayList<String>(text.length)
        var start = it.first()
        var end = it.next()
        while (end != BreakIterator.DONE) {
            result.add(text.substring(start, end))
            start = end
            end = it.next()
        }
        return result
    }

    /** True when the text contains an unpaired UTF-16 surrogate. */
    fun hasLoneSurrogate(text: String): Boolean {
        var i = 0
        while (i < text.length) {
            val c = text[i]
            if (Character.isHighSurrogate(c)) {
                if (i + 1 >= text.length || !Character.isLowSurrogate(text[i + 1])) return true
                i += 2
                continue
            }
            if (Character.isLowSurrogate(c)) return true
            i++
        }
        return false
    }
}

/**
 * Chooses which side of the selection a floating format bar should sit on, so it covers blank space
 * rather than the neighbouring text (shared with the macOS floating bar).
 */
object FloatingBarPlacement {
    enum class Side { ABOVE, BELOW }

    data class Flags(val above: Boolean, val below: Boolean)

    /** Below only when the line above has text and the line below is blank (or the document ends); otherwise above. */
    fun preferredSide(lineAboveIsBlank: Boolean, lineBelowIsBlank: Boolean): Side =
        if (!lineAboveIsBlank && lineBelowIsBlank) Side.BELOW else Side.ABOVE

    /** Whether the logical lines immediately above the first and below the last selected line are blank. */
    fun adjacentLinesBlank(text: String, selection: EditorSelection): Flags {
        val sel = selection.clamped(text.length)
        fun isBlank(range: Range16) = text.substring(range).trimHorizontalWhitespace().isEmpty()
        val first = text.lineBounds(sel.location).content
        val above = if (first.location == 0) true else isBlank(text.lineBounds(first.location - 1).content)
        val lastIndex = if (sel.isEmpty) sel.location else maxOf(sel.location, sel.end - 1)
        val (last, next) = text.lineBounds(lastIndex)
        val below = when {
            next <= last.end -> true
            next >= text.length -> true
            else -> isBlank(text.lineBounds(next).content)
        }
        return Flags(above, below)
    }

    fun preferredSide(text: String, selection: EditorSelection): Side {
        val flags = adjacentLinesBlank(text, selection)
        return preferredSide(flags.above, flags.below)
    }
}
