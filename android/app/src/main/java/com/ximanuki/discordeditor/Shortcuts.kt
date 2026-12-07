package com.ximanuki.discordeditor

import androidx.compose.ui.input.key.Key
import com.ximanuki.discordeditor.core.FormattingCommand
import com.ximanuki.discordeditor.core.InlineStyle
import com.ximanuki.discordeditor.core.LinePrefix

/** What a hardware-keyboard chord does in the editor. */
sealed interface ShortcutAction {
    data class Format(val command: FormattingCommand) : ShortcutAction
    data object OpenLink : ShortcutAction
    data object OpenAnsi : ShortcutAction
    data object OpenTimestamp : ShortcutAction
    data object Copy : ShortcutAction
}

/**
 * `Ctrl` (Android / PC keyboards) or `Meta` (`⌘` on Mac-style keyboards) chords, mirroring the macOS app.
 * Attached only to the editor field, so drawer search / rename fields keep their own key handling.
 */
object Shortcuts {
    fun resolve(key: Key, ctrlOrMeta: Boolean, shift: Boolean, alt: Boolean = false): ShortcutAction? {
        if (!ctrlOrMeta) return null
        fun f(command: FormattingCommand) = ShortcutAction.Format(command)
        return when {
            alt && key == Key.C -> f(FormattingCommand.CodeBlock)
            shift -> when (key) {
                Key.X -> f(FormattingCommand.Inline(InlineStyle.STRIKETHROUGH))
                Key.S -> f(FormattingCommand.Inline(InlineStyle.SPOILER))
                Key.A -> ShortcutAction.OpenAnsi
                Key.T -> ShortcutAction.OpenTimestamp
                Key.C -> ShortcutAction.Copy
                Key.Period -> f(FormattingCommand.Line(LinePrefix.QUOTE))
                Key.L -> f(FormattingCommand.Line(LinePrefix.BULLET))
                else -> null
            }
            else -> when (key) {
                Key.B -> f(FormattingCommand.Inline(InlineStyle.BOLD))
                Key.I -> f(FormattingCommand.Inline(InlineStyle.ITALIC))
                Key.U -> f(FormattingCommand.Inline(InlineStyle.UNDERLINE))
                Key.E -> f(FormattingCommand.Inline(InlineStyle.CODE))
                Key.K -> ShortcutAction.OpenLink
                Key.One -> f(FormattingCommand.Line(LinePrefix.HEADING1))
                Key.Two -> f(FormattingCommand.Line(LinePrefix.HEADING2))
                Key.Three -> f(FormattingCommand.Line(LinePrefix.HEADING3))
                Key.Zero -> f(FormattingCommand.Line(LinePrefix.SUBTEXT))
                else -> null
            }
        }
    }

    /** Cheatsheet rows (label, chord) for the overflow help. */
    val cheatsheet: List<Pair<String, String>> = listOf(
        "太字" to "Ctrl/⌘ B", "斜体" to "Ctrl/⌘ I", "下線" to "Ctrl/⌘ U", "取り消し線" to "Ctrl/⌘ ⇧ X",
        "伏せ字" to "Ctrl/⌘ ⇧ S", "コード" to "Ctrl/⌘ E", "リンク" to "Ctrl/⌘ K", "見出し 1/2/3" to "Ctrl/⌘ 1/2/3",
        "サブテキスト" to "Ctrl/⌘ 0", "ANSI カラー" to "Ctrl/⌘ ⇧ A", "日時スタンプ" to "Ctrl/⌘ ⇧ T", "コピー" to "Ctrl/⌘ ⇧ C",
    )
}
