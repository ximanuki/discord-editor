package com.ximanuki.discordeditor.core

/**
 * Marked-text helper (same notation as the macOS tests): `[` and `]` mark the selection, `|` marks a caret.
 * e.g. `"say [hello] world"` → text "say hello world", selection {4, 5}.
 */
data class Marked(val text: String, val selection: EditorSelection) {
    override fun toString(): String {
        val before = text.substring(0, selection.location)
        val inner = text.substring(selection.location, selection.end)
        val after = text.substring(selection.end)
        return if (selection.isEmpty) "$before|$after" else "$before[$inner]$after"
    }

    companion object {
        fun parse(marked: String): Marked {
            val out = StringBuilder()
            var start: Int? = null
            var end: Int? = null
            for (ch in marked) {
                when {
                    ch == '[' && start == null -> start = out.length
                    ch == ']' && start != null && end == null -> end = out.length
                    ch == '|' && start == null -> { start = out.length; end = out.length }
                    else -> out.append(ch)
                }
            }
            val s = start ?: out.length
            val e = end ?: s
            return Marked(out.toString(), EditorSelection(s, e - s))
        }

        fun of(edit: TextEdit) = Marked(edit.text, edit.selection)
    }
}

fun toggled(style: InlineStyle, marked: String): String {
    val m = Marked.parse(marked)
    return Marked.of(InlineFormatter.toggle(style, m.text, m.selection)).toString()
}

fun lineToggled(prefix: LinePrefix, marked: String): String {
    val m = Marked.parse(marked)
    return Marked.of(LineFormatter.toggle(prefix, m.text, m.selection)).toString()
}

fun command(command: FormattingCommand, marked: String): String {
    val m = Marked.parse(marked)
    return Marked.of(FormattingEngine.apply(command, m.text, m.selection)).toString()
}

fun String.rangeOf(needle: String): EditorSelection {
    val start = indexOf(needle)
    require(start >= 0) { "'$needle' not found" }
    return EditorSelection(start, needle.length)
}

fun TextEdit.selectedText(): String = text.substring(selection.location, selection.end)
