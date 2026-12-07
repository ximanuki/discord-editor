package com.ximanuki.discordeditor.core

/** Line-level Discord prefixes. */
enum class LinePrefix(val marker: String, val label: String) {
    HEADING1("# ", "H1"),
    HEADING2("## ", "H2"),
    HEADING3("### ", "H3"),
    SUBTEXT("-# ", "-#"),
    QUOTE("> ", ">"),
    BULLET("- ", "•"),
    NUMBERED("1. ", "1.");

    /** Quote is an independent outer layer; every other prefix is mutually exclusive with the rest. */
    val isQuote: Boolean get() = this == QUOTE
}

/** The parsed prefix structure of a single line. */
data class LineInfo(
    /** Length (UTF-16) of a leading `> ` / `>>> ` quote marker, 0 when absent. */
    val quoteLength: Int,
    /** The mutually-exclusive block prefix after the quote marker. */
    val prefix: LinePrefix?,
    /** Length (UTF-16) of that prefix (e.g. `12. ` is 4). */
    val prefixLength: Int,
) {
    val isQuoted: Boolean get() = quoteLength > 0
    val contentOffset: Int get() = quoteLength + prefixLength

    companion object {
        private val candidates = listOf(
            LinePrefix.HEADING3 to "### ", LinePrefix.HEADING2 to "## ", LinePrefix.HEADING1 to "# ",
            LinePrefix.SUBTEXT to "-# ", LinePrefix.BULLET to "- ", LinePrefix.BULLET to "* ",
        )

        fun parse(line: String): LineInfo {
            val quoteLength = when {
                line.startsWith(">>> ") -> 4
                line.startsWith("> ") -> 2
                line == ">" -> 1
                else -> 0
            }
            val rest = line.substring(quoteLength)
            for ((prefix, marker) in candidates) {
                if (rest.startsWith(marker)) return LineInfo(quoteLength, prefix, marker.length)
            }
            numberedPrefixLength(rest)?.let { return LineInfo(quoteLength, LinePrefix.NUMBERED, it) }
            return LineInfo(quoteLength, null, 0)
        }

        fun numberedPrefixLength(text: String): Int? {
            var digits = 0
            while (digits < text.length && text[digits] in '0'..'9') digits++
            if (digits == 0 || digits > 9) return null
            if (text.length < digits + 2 || text[digits] != '.' || text[digits + 1] != ' ') return null
            return digits + 2
        }
    }
}

object LineFormatter {
    /** Toggles / switches a line prefix on every line touched by the selection. */
    fun toggle(target: LinePrefix, text: String, selection: EditorSelection): TextEdit {
        val sel = selection.clamped(text.length)
        val allLines = text.touchedLineRanges(sel)
        val nonEmpty = allLines.filter { InlineFormatter.trimWhitespace(text, it).length > 0 }
        val lines = nonEmpty.ifEmpty { allLines }
        val infos = lines.map { LineInfo.parse(text.substring(it)) }

        val replacements = mutableListOf<Replacement>()
        if (target.isQuote) {
            val allOn = infos.all { it.isQuoted }
            for ((line, info) in lines.zip(infos)) {
                if (allOn) {
                    replacements.add(Replacement.delete(Range16(line.location, info.quoteLength)))
                } else if (!info.isQuoted) {
                    replacements.add(Replacement.insert(target.marker, line.location))
                }
            }
        } else {
            val allOn = infos.all { it.prefix == target }
            var number = 1
            for ((line, info) in lines.zip(infos)) {
                val prefixRange = Range16(line.location + info.quoteLength, info.prefixLength)
                if (allOn) {
                    replacements.add(Replacement.delete(prefixRange))
                } else {
                    val marker = if (target == LinePrefix.NUMBERED) "$number. " else target.marker
                    number += 1
                    if (info.prefix == target && target != LinePrefix.NUMBERED) continue
                    replacements.add(Replacement(prefixRange, marker))
                }
            }
        }
        return EditApplier.apply(replacements, text, sel)
    }

    /** Cycles heading level on the caret line: none → H1 → H2 → H3 → none. */
    fun cycleHeading(text: String, selection: EditorSelection): TextEdit {
        val line = text.lineContentRange(minOf(selection.location, text.length))
        val info = LineInfo.parse(text.substring(line))
        val target = when (info.prefix) {
            LinePrefix.HEADING1 -> LinePrefix.HEADING2
            LinePrefix.HEADING2 -> LinePrefix.HEADING3
            LinePrefix.HEADING3 -> LinePrefix.HEADING3 // toggling the same prefix removes it
            else -> LinePrefix.HEADING1
        }
        return toggle(target, text, selection)
    }

    /** The prefix shared by every touched line (for toolbar highlighting). */
    fun activePrefixes(text: String, selection: EditorSelection): Set<LinePrefix> {
        val sel = selection.clamped(text.length)
        val infos = text.touchedLineRanges(sel).map { LineInfo.parse(text.substring(it)) }
        val result = mutableSetOf<LinePrefix>()
        if (infos.isNotEmpty() && infos.all { it.isQuoted }) result.add(LinePrefix.QUOTE)
        val first = infos.firstOrNull()?.prefix
        if (first != null && infos.all { it.prefix == first }) result.add(first)
        if (CodeBlockFormatter.enclosingBlock(text, sel) != null) result.remove(LinePrefix.QUOTE)
        return result
    }
}

/** A fenced code block located in the text. */
data class FencedBlock(
    /** Full range of the opening fence line including its newline. */
    val openRange: Range16,
    /** Full range of the closing fence line (including the preceding newline). */
    val closeRange: Range16,
    /** Range of the code content between the fences. */
    val contentRange: Range16,
    val language: String,
) {
    val isAnsi: Boolean get() = language.lowercase() == "ansi"
}

internal fun isFenceLanguage(lang: String): Boolean = Graphemes.clusters(lang).all { cluster ->
    val cp = cluster.codePointAt(0)
    Character.isLetter(cp) || isNumberCodePoint(cp) || cluster == "+" || cluster == "-" || cluster == "_"
}

/** Swift `Character.isNumber`: decimal digits, letter numbers and other numbers. */
internal fun isNumberCodePoint(cp: Int): Boolean = when (Character.getType(cp).toByte()) {
    Character.DECIMAL_DIGIT_NUMBER, Character.LETTER_NUMBER, Character.OTHER_NUMBER -> true
    else -> false
}

object CodeBlockFormatter {
    /** All fenced blocks in the text (```` ```lang ```` … ```` ``` ````). */
    fun fencedBlocks(text: String): List<FencedBlock> {
        val blocks = mutableListOf<FencedBlock>()
        var openLine: LineBounds? = null
        var previousContentEnd = 0
        var language = ""
        var index = 0
        while (index <= text.length) {
            val (line, lineEnd) = text.lineBounds(index)
            val content = text.substring(line)
            val open = openLine
            if (open != null) {
                if (content.trimHorizontalWhitespace() == "```") {
                    // Terminator lengths come from the text itself, so `\r\n` documents work too.
                    val openFull = Range16(open.content.location, open.end - open.content.location)
                    val contentStart = open.end
                    val closeStart = maxOf(contentStart, previousContentEnd)
                    val contentRange = Range16(contentStart, maxOf(0, previousContentEnd - contentStart))
                    val closeRange = Range16(closeStart, line.end - closeStart)
                    blocks.add(FencedBlock(openFull, closeRange, contentRange, language))
                    openLine = null
                }
            } else if (content.startsWith("```")) {
                val lang = content.substring(3).trimHorizontalWhitespace()
                if (isFenceLanguage(lang)) {
                    openLine = LineBounds(line, lineEnd)
                    language = lang
                }
            }
            previousContentEnd = line.end
            if (lineEnd <= index || line.end >= text.length) break
            index = lineEnd
        }
        return blocks
    }

    fun enclosingBlock(text: String, selection: EditorSelection): FencedBlock? = fencedBlocks(text).firstOrNull { block ->
        selection.location >= block.openRange.location && selection.end <= block.closeRange.end
    }

    /** Toggles a fenced code block around the touched lines, or removes the fences of the enclosing block. */
    fun toggle(text: String, selection: EditorSelection, language: String = ""): TextEdit {
        val sel = selection.clamped(text.length)
        enclosingBlock(text, sel)?.let { block ->
            return EditApplier.apply(listOf(Replacement.delete(block.openRange), Replacement.delete(block.closeRange)), text, sel)
        }
        val lines = text.touchedLineRanges(sel)
        val first = lines.firstOrNull() ?: return TextEdit(text, sel)
        val last = lines.last()
        val start = first.location
        val end = last.end
        if (start == end) {
            val insertion = "```$language\n\n```"
            return EditApplier.apply(
                listOf(Replacement.insert(insertion, start)), text, sel,
                EditorSelection.caret(start + "```$language\n".length),
            )
        }
        return EditApplier.apply(listOf(Replacement.insert("```$language\n", start), Replacement.insert("\n```", end)), text, sel)
    }
}

/** Masked link `[label](url)`. */
data class MaskedLink(val label: String, val url: String, val range: Range16)

object LinkFormatter {
    // Explicit ASCII case variants instead of (?i), and \p{Z} next to \s, so ART (ICU) and the desktop JVM agree.
    private val webUrl = Regex("^([hH][tT][tT][pP][sS]?)://([^/?#\\s\\p{Z}]+)(.*)$")
    // No Pattern flags: Android's ICU-backed regex rejects the Unicode character-class flag at compile time
    // (crashed on launch). \p{Z} explicitly stops the URL at Unicode spaces such as U+3000.
    internal val maskedLinkPattern: java.util.regex.Pattern = java.util.regex.Pattern.compile(
        """\[([^\[\]\n]*)\]\((<?https?://[^\s\p{Z})]+>?)\)""",
    )

    /** Whether the string looks like an absolute http(s) URL suitable for a masked link. */
    fun isWebUrl(candidate: String): Boolean {
        val trimmed = candidate.trim { it.isWhitespace() || Character.isSpaceChar(it) }
        if (trimmed.isEmpty() || trimmed.any { it.isWhitespace() || Character.isSpaceChar(it) }) return false
        val match = webUrl.matchEntire(trimmed) ?: return false
        // Strip userinfo and port to get the host.
        val authority = match.groupValues[2].substringAfterLast('@')
        val host = if (authority.startsWith("[")) authority.substringBefore(']') + "]" else authority.substringBefore(':')
        return host.isNotEmpty() && host != "[]"
    }

    /** All masked links in the text. */
    fun links(text: String): List<MaskedLink> {
        val matcher = maskedLinkPattern.matcher(text)
        val result = mutableListOf<MaskedLink>()
        while (matcher.find()) {
            var url = matcher.group(2)
            if (url.startsWith("<") && url.endsWith(">")) url = url.substring(1, url.length - 1)
            result.add(MaskedLink(matcher.group(1), url, Range16(matcher.start(), matcher.end() - matcher.start())))
        }
        return result
    }

    /** The masked link touched by the selection or caret, if any. */
    fun link(text: String, selection: EditorSelection): MaskedLink? = links(text).firstOrNull { link ->
        selection.location >= link.range.location && selection.end <= link.range.end
    }

    /**
     * Inserts a new masked link or replaces the link under the selection.
     * When [label] is null or empty, the selected text (or existing label / URL) is used.
     */
    fun apply(url: String, label: String?, text: String, selection: EditorSelection): TextEdit {
        val sel = selection.clamped(text.length)
        val cleanUrl = url.trim()
        link(text, sel)?.let { existing ->
            val newLabel = if (!label.isNullOrEmpty()) label else existing.label
            val replacement = "[$newLabel]($cleanUrl)"
            val override = EditorSelection(existing.range.location + 1, newLabel.length)
            return EditApplier.apply(listOf(Replacement(existing.range, replacement)), text, sel, override)
        }
        val core = InlineFormatter.trimWhitespace(text, sel.range)
        val selected = text.substring(core)
        val finalLabel = when {
            !label.isNullOrEmpty() -> label
            selected.isNotEmpty() -> selected
            else -> cleanUrl
        }
        val replacement = "[$finalLabel]($cleanUrl)"
        val location = if (core.length > 0) core.location else sel.location
        val range = if (core.length > 0) core else Range16(sel.location, 0)
        val override = EditorSelection(location + 1, finalLabel.length)
        return EditApplier.apply(listOf(Replacement(range, replacement)), text, sel, override)
    }

    /** Removes the masked link under the selection, keeping its label. */
    fun unlink(text: String, selection: EditorSelection): TextEdit {
        val existing = link(text, selection) ?: return TextEdit(text, selection)
        val override = EditorSelection(existing.range.location, existing.label.length)
        return EditApplier.apply(listOf(Replacement(existing.range, existing.label)), text, selection, override)
    }
}
