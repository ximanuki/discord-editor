package com.ximanuki.discordeditor.core

/** Discord inline styles that are expressed with symmetric markers. */
enum class InlineStyle(val marker: String, val label: String) {
    BOLD("**", "B"),
    ITALIC("*", "I"),
    UNDERLINE("__", "U"),
    STRIKETHROUGH("~~", "S"),
    SPOILER("||", "伏"),
    CODE("`", "</>"),
}

/** A recognised marker token inside the text. */
internal data class MarkerToken(val style: InlineStyle, val range: Range16)

/** A run of identical marker characters, e.g. `***` or `~~`. */
internal data class MarkerRun(val character: Char, val range: Range16, val styles: List<InlineStyle>)

internal object MarkerGrammar {
    const val STAR = '*'
    const val UNDERSCORE = '_'
    const val TILDE = '~'
    const val PIPE = '|'
    const val BACKTICK = '`'
    const val BACKSLASH = '\\'

    fun isMarkerCharacter(c: Char): Boolean =
        c == STAR || c == UNDERSCORE || c == TILDE || c == PIPE || c == BACKTICK

    /** Decomposes a run of `count` identical marker characters into styles (inner-most first). */
    fun styles(character: Char, count: Int): List<InlineStyle>? = when {
        character == STAR && count == 1 -> listOf(InlineStyle.ITALIC)
        character == STAR && count == 2 -> listOf(InlineStyle.BOLD)
        character == STAR && count == 3 -> listOf(InlineStyle.BOLD, InlineStyle.ITALIC)
        character == UNDERSCORE && count == 1 -> listOf(InlineStyle.ITALIC)
        character == UNDERSCORE && count == 2 -> listOf(InlineStyle.UNDERLINE)
        character == UNDERSCORE && count == 3 -> listOf(InlineStyle.UNDERLINE, InlineStyle.ITALIC)
        character == TILDE && count == 2 -> listOf(InlineStyle.STRIKETHROUGH)
        character == PIPE && count == 2 -> listOf(InlineStyle.SPOILER)
        character == BACKTICK && count == 1 -> listOf(InlineStyle.CODE)
        else -> null
    }

    fun markerLength(style: InlineStyle): Int = when (style) {
        InlineStyle.ITALIC, InlineStyle.CODE -> 1
        else -> 2
    }

    /** Tokens found by walking *outward* from `position` towards the left. Inner-most first. */
    fun leftTokens(ns: String, endingAt: Int, limit: Int): List<MarkerToken> {
        val tokens = mutableListOf<MarkerToken>()
        var pos = endingAt
        while (pos > limit) {
            val c = ns.charOrNull(pos - 1) ?: break
            if (!isMarkerCharacter(c)) break
            var start = pos - 1
            while (start - 1 >= limit && ns.charOrNull(start - 1) == c) start--
            if (start - 1 >= limit && ns.charOrNull(start - 1) == BACKSLASH) break
            val styles = styles(c, pos - start) ?: break
            var cursor = pos
            for (style in styles) {
                val len = markerLength(style)
                tokens.add(MarkerToken(style, Range16(cursor - len, len)))
                cursor -= len
            }
            pos = start
        }
        return tokens
    }

    /** Tokens found by walking outward from `position` towards the right. Inner-most first. */
    fun rightTokens(ns: String, startingAt: Int, limit: Int): List<MarkerToken> {
        val tokens = mutableListOf<MarkerToken>()
        var pos = startingAt
        while (pos < limit) {
            val c = ns.charOrNull(pos) ?: break
            if (!isMarkerCharacter(c)) break
            var end = pos + 1
            while (end < limit && ns.charOrNull(end) == c) end++
            val styles = styles(c, end - pos) ?: break
            var cursor = pos
            for (style in styles) {
                val len = markerLength(style)
                tokens.add(MarkerToken(style, Range16(cursor, len)))
                cursor += len
            }
            pos = end
        }
        return tokens
    }

    /** Tokens found walking *inward* from the selection start. Outer-most first. */
    fun leadingInnerTokens(ns: String, from: Int, limit: Int): List<MarkerToken> {
        val tokens = mutableListOf<MarkerToken>()
        var pos = from
        while (pos < limit) {
            val c = ns.charOrNull(pos) ?: break
            if (!isMarkerCharacter(c)) break
            var end = pos + 1
            while (end < limit && ns.charOrNull(end) == c) end++
            val styles = styles(c, end - pos) ?: break
            var cursor = pos
            for (style in styles.asReversed()) {
                val len = markerLength(style)
                tokens.add(MarkerToken(style, Range16(cursor, len)))
                cursor += len
            }
            pos = end
        }
        return tokens
    }

    /** Tokens found walking inward from the selection end. Outer-most first. */
    fun trailingInnerTokens(ns: String, from: Int, limit: Int): List<MarkerToken> {
        val tokens = mutableListOf<MarkerToken>()
        var pos = from
        while (pos > limit) {
            val c = ns.charOrNull(pos - 1) ?: break
            if (!isMarkerCharacter(c)) break
            var start = pos - 1
            while (start - 1 >= limit && ns.charOrNull(start - 1) == c) start--
            val styles = styles(c, pos - start) ?: break
            var cursor = pos
            for (style in styles.asReversed()) {
                val len = markerLength(style)
                tokens.add(MarkerToken(style, Range16(cursor - len, len)))
                cursor -= len
            }
            pos = start
        }
        return tokens
    }

    /** Finds the first depth at which both sides carry `style`, requiring every shallower depth to match too. */
    fun matchingPair(left: List<MarkerToken>, right: List<MarkerToken>, style: InlineStyle): Pair<MarkerToken, MarkerToken>? {
        for (index in 0 until minOf(left.size, right.size)) {
            if (left[index].style != right[index].style) return null
            if (left[index].style == style) return left[index] to right[index]
        }
        return null
    }

    /** `CharacterSet.alphanumerics` membership for a single UTF-16 unit (letters, marks, numbers). */
    fun isWordCharacter(c: Char): Boolean {
        if (Character.isLetterOrDigit(c)) return true
        return when (Character.getType(c).toByte()) {
            Character.NON_SPACING_MARK, Character.ENCLOSING_MARK, Character.COMBINING_SPACING_MARK,
            Character.LETTER_NUMBER, Character.OTHER_NUMBER -> true
            else -> false
        }
    }

    /** All marker runs on a line, skipping escaped characters and the contents of inline code spans. */
    fun runs(ns: String, line: Range16): List<MarkerRun> {
        val runs = mutableListOf<MarkerRun>()
        var index = line.location
        val end = line.end
        var inCode = false
        while (index < end) {
            val c = ns.charOrNull(index) ?: break
            if (c == BACKSLASH) { index += 2; continue }
            if (!isMarkerCharacter(c)) { index += 1; continue }
            var stop = index + 1
            while (stop < end && ns.charOrNull(stop) == c) stop++
            val count = stop - index
            val styles = styles(c, count)
            if (c == BACKTICK && count == 1) {
                inCode = !inCode
                runs.add(MarkerRun(c, Range16(index, 1), listOf(InlineStyle.CODE)))
            } else if (!inCode && styles != null) {
                // A lone `*` bullet at line start followed by a space is not a marker.
                val isBullet = c == STAR && count == 1 && index == line.location && ns.charOrNull(stop) == ' '
                val spaced = (ns.charOrNull(index - 1)?.isWhitespaceOrNewline() ?: true) &&
                    (ns.charOrNull(stop)?.isWhitespaceOrNewline() ?: true) && index > line.location
                val intraword = c == UNDERSCORE && count == 1 &&
                    (ns.charOrNull(index - 1)?.let(::isWordCharacter) ?: false) &&
                    (ns.charOrNull(stop)?.let(::isWordCharacter) ?: false)
                if (!isBullet && !spaced && !intraword) {
                    runs.add(MarkerRun(c, Range16(index, count), styles))
                }
            }
            index = stop
        }
        return runs
    }
}

/** The plan describing how a toggle would modify the text. */
internal data class InlinePlan(
    val kind: Kind,
    val replacements: List<Replacement>,
    val selectionOverride: EditorSelection? = null,
) {
    enum class Kind { UNWRAP_OUTSIDE, UNWRAP_INSIDE, UNWRAP_ENCLOSING, WRAP, INSERT_EMPTY }

    val isUnwrap: Boolean get() = kind == Kind.UNWRAP_OUTSIDE || kind == Kind.UNWRAP_INSIDE || kind == Kind.UNWRAP_ENCLOSING
}

/** Smart, nesting-aware toggling of Discord inline markers. */
object InlineFormatter {
    /** Toggles `style` for the selection: wraps plain text, unwraps already-formatted text, preserves other nested markers. */
    fun toggle(style: InlineStyle, text: String, selection: EditorSelection): TextEdit {
        val sel = selection.clamped(text.length)
        val segments = segmentsForSelection(text, sel)
        if (segments.size <= 1) {
            val plan = plan(style, text, segments.firstOrNull() ?: sel, sel)
            return EditApplier.apply(plan.replacements, text, sel, plan.selectionOverride)
        }
        // Multi-line: treat every non-empty line segment independently but decide wrap/unwrap collectively.
        val plans = segments.map { plan(style, text, it, it) }
        val allOn = plans.all { it.isUnwrap }
        val replacements = plans.filter { it.isUnwrap == allOn }.flatMap { it.replacements }
        return EditApplier.apply(replacements, text, sel)
    }

    /** Whether the given style is currently applied to the selection / caret. */
    fun isActive(style: InlineStyle, text: String, selection: EditorSelection): Boolean {
        val sel = selection.clamped(text.length)
        val segments = segmentsForSelection(text, sel)
        if (segments.size <= 1) return plan(style, text, segments.firstOrNull() ?: sel, sel).isUnwrap
        return segments.all { plan(style, text, it, it).isUnwrap }
    }

    /** All inline styles active at the selection. */
    fun activeStyles(text: String, selection: EditorSelection): Set<InlineStyle> =
        InlineStyle.entries.filter { isActive(it, text, selection) }.toSet()

    /** Removes every inline marker (and ANSI SGR sequence) inside the selection, plus markers wrapping it. */
    fun clearFormatting(text: String, selection: EditorSelection): TextEdit {
        val sel = selection.clamped(text.length)
        val replacements = mutableListOf<Replacement>()

        // Markers directly wrapping the selection (all matching depths).
        val line = text.lineContentRange(sel.location)
        val left = MarkerGrammar.leftTokens(text, sel.location, line.location)
        val lineEnd = text.lineContentRange(sel.end)
        val right = MarkerGrammar.rightTokens(text, sel.end, lineEnd.end)
        for (index in 0 until minOf(left.size, right.size)) {
            if (left[index].style == right[index].style) {
                replacements.add(Replacement.delete(left[index].range))
                replacements.add(Replacement.delete(right[index].range))
            }
        }
        if (sel.isEmpty) {
            // Caret: unwrap every enclosing pair on the line.
            for (style in InlineStyle.entries) {
                enclosingPair(style, text, sel)?.let { (open, close) ->
                    replacements.add(Replacement.delete(open.range))
                    replacements.add(Replacement.delete(close.range))
                }
            }
        } else {
            for (lineRange in text.touchedLineRanges(sel)) {
                val clipped = lineRange.intersection(sel.range)
                if (clipped.length <= 0) continue
                for (run in MarkerGrammar.runs(text, lineRange)) {
                    val inter = run.range.intersection(clipped)
                    if (inter.length == run.range.length) replacements.add(Replacement.delete(run.range))
                }
            }
            // ANSI escape sequences.
            for (range in AnsiParser.sgrRanges(text.substring(sel.range))) {
                replacements.add(Replacement.delete(Range16(range.location + sel.location, range.length)))
            }
        }
        return EditApplier.apply(removeOverlaps(replacements), text, sel)
    }

    // MARK: - Planning

    internal fun segmentsForSelection(ns: String, selection: EditorSelection): List<EditorSelection> {
        if (selection.length <= 0) return listOf(selection)
        val lines = ns.touchedLineRanges(selection)
        if (lines.size <= 1) return listOf(selection)
        val segments = mutableListOf<EditorSelection>()
        for (line in lines) {
            val inter = line.intersection(selection.range)
            val trimmed = trimWhitespace(ns, shrinkMarkers(ns, trimWhitespace(ns, inter)))
            if (trimmed.length > 0) segments.add(EditorSelection(trimmed))
        }
        return segments.ifEmpty { listOf(selection) }
    }

    /** Shrinks a range past marker runs at its edges so per-line segments land on the content. */
    internal fun shrinkMarkers(ns: String, range: Range16): Range16 {
        var start = range.location
        var end = range.end
        while (start < end && MarkerGrammar.isMarkerCharacter(ns[start])) start++
        while (end > start && MarkerGrammar.isMarkerCharacter(ns[end - 1])) end--
        return if (start < end) Range16(start, end - start) else range
    }

    internal fun trimWhitespace(ns: String, range: Range16): Range16 {
        var start = range.location
        var end = range.end
        while (start < end && ns[start].isWhitespaceOrNewline()) start++
        while (end > start && ns[end - 1].isWhitespaceOrNewline()) end--
        return Range16(start, end - start)
    }

    internal fun plan(style: InlineStyle, ns: String, segment: EditorSelection, original: EditorSelection): InlinePlan {
        val line = ns.lineContentRange(segment.location)
        val lineEnd = ns.lineContentRange(segment.end).end

        // 1. Selection includes the markers themselves: `[**text**]`.
        if (segment.length > 0) {
            val leading = MarkerGrammar.leadingInnerTokens(ns, segment.location, segment.end)
            val consumed = leading.sumOf { it.range.length }
            val trailing = MarkerGrammar.trailingInnerTokens(ns, segment.end, segment.location + consumed)
            val pair = MarkerGrammar.matchingPair(leading, trailing, style)
            if (pair != null && pair.first.range.end <= pair.second.range.location) {
                return InlinePlan(
                    InlinePlan.Kind.UNWRAP_INSIDE,
                    listOf(Replacement.delete(pair.first.range), Replacement.delete(pair.second.range)),
                )
            }
        }

        // 2. Markers directly surround the selection / caret: `**[text]**`.
        val left = MarkerGrammar.leftTokens(ns, segment.location, line.location)
        val right = MarkerGrammar.rightTokens(ns, segment.end, lineEnd)
        MarkerGrammar.matchingPair(left, right, style)?.let { (open, close) ->
            return InlinePlan(InlinePlan.Kind.UNWRAP_OUTSIDE, listOf(Replacement.delete(open.range), Replacement.delete(close.range)))
        }

        // 3. Caret or partial selection inside a formatted span: `**te|xt**`.
        enclosingPair(style, ns, segment)?.let { (open, close) ->
            return InlinePlan(InlinePlan.Kind.UNWRAP_ENCLOSING, listOf(Replacement.delete(open.range), Replacement.delete(close.range)))
        }

        // 4. Wrap, keeping leading/trailing whitespace and newlines outside the markers.
        val marker = style.marker
        val core = trimWhitespace(ns, segment.range)
        if (core.length == 0) {
            val at = if (segment.isEmpty) segment.location else segment.end
            return InlinePlan(
                InlinePlan.Kind.INSERT_EMPTY,
                listOf(Replacement.insert(marker + marker, at)),
                EditorSelection.caret(at + marker.length),
            )
        }
        var open = marker
        var close = marker
        if (style == InlineStyle.CODE && ns.substring(core).contains('`')) {
            open = "`` "
            close = " ``"
        }
        val replacements = listOf(Replacement.insert(open, core.location), Replacement.insert(close, core.end))
        val override = if (segment == original) EditorSelection(core.location + open.length, core.length) else null
        return InlinePlan(InlinePlan.Kind.WRAP, replacements, override)
    }

    /** Finds the innermost pair of `style` markers on the line that encloses the segment. */
    internal fun enclosingPair(style: InlineStyle, ns: String, segment: EditorSelection): Pair<MarkerToken, MarkerToken>? {
        val line = ns.lineContentRange(segment.location)
        if (segment.end > line.end) return null
        val occurrences = MarkerGrammar.runs(ns, line)
            .filter { style in it.styles }
            .map { MarkerToken(style, Range16(it.range.location, MarkerGrammar.markerLength(style))) }
        var index = 0
        while (index + 1 < occurrences.size) {
            val open = occurrences[index]
            val close = occurrences[index + 1]
            if (open.range.end <= segment.location && close.range.location >= segment.end) return open to close
            index += 2
        }
        return null
    }

    internal fun removeOverlaps(replacements: List<Replacement>): List<Replacement> {
        val result = mutableListOf<Replacement>()
        for (replacement in EditApplier.normalized(replacements)) {
            val last = result.lastOrNull()
            if (last != null && last.range.intersection(replacement.range).length > 0) {
                // Merge overlapping deletions.
                result[result.size - 1] = Replacement.delete(last.range.union(replacement.range))
                continue
            }
            result.add(replacement)
        }
        return result
    }
}
