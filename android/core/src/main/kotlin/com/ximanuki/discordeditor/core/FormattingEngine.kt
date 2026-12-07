package com.ximanuki.discordeditor.core

import java.time.Instant

/** Every text-transforming command the editor exposes (ribbon, selection pill and hardware shortcuts). */
sealed interface FormattingCommand {
    data class Inline(val style: InlineStyle) : FormattingCommand
    data class Line(val prefix: LinePrefix) : FormattingCommand
    data object CycleHeading : FormattingCommand
    data object CodeBlock : FormattingCommand
    data class Link(val url: String, val label: String?) : FormattingCommand
    data object Unlink : FormattingCommand
    data class Ansi(val style: AnsiStyle) : FormattingCommand
    data object AnsiReset : FormattingCommand
    data object ClearFormatting : FormattingCommand
    data class Timestamp(val unix: Long, val style: TimestampStyle) : FormattingCommand
}

/** Aggregated formatting state of a selection, used to highlight toggle buttons. */
data class FormattingState(
    val inline: Set<InlineStyle> = emptySet(),
    val lines: Set<LinePrefix> = emptySet(),
    val inCodeBlock: Boolean = false,
    val inAnsiBlock: Boolean = false,
    val ansiStyle: AnsiStyle? = null,
    val link: MaskedLink? = null,
    val onTimestamp: Boolean = false,
) {
    val headingLevel: Int?
        get() = when {
            LinePrefix.HEADING1 in lines -> 1
            LinePrefix.HEADING2 in lines -> 2
            LinePrefix.HEADING3 in lines -> 3
            else -> null
        }

    companion object {
        val EMPTY = FormattingState()
    }
}

object FormattingEngine {
    /**
     * Applies a command. The selection is first snapped outward to grapheme-cluster boundaries so that
     * surrogate pairs, ZWJ sequences and flags are never split (Compose may report any UTF-16 offset).
     */
    fun apply(command: FormattingCommand, text: String, selection: EditorSelection): TextEdit {
        val sel = Graphemes.snapOutward(text, selection)
        return when (command) {
            is FormattingCommand.Inline -> InlineFormatter.toggle(command.style, text, sel)
            is FormattingCommand.Line -> LineFormatter.toggle(command.prefix, text, sel)
            FormattingCommand.CycleHeading -> LineFormatter.cycleHeading(text, sel)
            FormattingCommand.CodeBlock -> CodeBlockFormatter.toggle(text, sel)
            is FormattingCommand.Link -> LinkFormatter.apply(command.url, command.label, text, sel)
            FormattingCommand.Unlink -> LinkFormatter.unlink(text, sel)
            is FormattingCommand.Ansi -> AnsiFormatter.apply(command.style, text, sel)
            FormattingCommand.AnsiReset -> AnsiFormatter.reset(text, sel)
            FormattingCommand.ClearFormatting -> InlineFormatter.clearFormatting(text, sel)
            is FormattingCommand.Timestamp -> TimestampTag.insert(command.unix, command.style, text, sel)
        }
    }

    fun state(text: String, selection: EditorSelection): FormattingState {
        val sel = Graphemes.snapOutward(text, selection.clamped(text.length))
        val block = CodeBlockFormatter.enclosingBlock(text, sel)
        val inBlock = block != null
        return FormattingState(
            inline = if (inBlock) emptySet() else InlineFormatter.activeStyles(text, sel),
            lines = if (inBlock) emptySet() else LineFormatter.activePrefixes(text, sel),
            inCodeBlock = inBlock,
            inAnsiBlock = block?.isAnsi ?: false,
            ansiStyle = AnsiFormatter.activeStyle(text, sel),
            link = LinkFormatter.link(text, sel),
            onTimestamp = TimestampTag.enclosingTag(text, sel) != null,
        )
    }
}

/** Deterministic demo content used by `--demo` launches, screenshot tests and unit tests (same as macOS). */
object DemoContent {
    /** 2026-12-07 21:00 JST — the fixed "now" for demo mode. */
    val now: Instant = Instant.ofEpochSecond(1_796_644_800)

    /** 2026-12-12 21:00 JST */
    const val EVENT_UNIX: Long = 1_797_076_800

    const val TITLE = "週末オフ会のお知らせ"

    val text: String
        get() {
            val esc = "\u001B"
            return listOf(
                "# 🎮 週末オフ会のお知らせ",
                "**12月12日（土）** に、*ゆるっと* オンラインのオフ会を開催します！",
                "__集合場所__ はいつものボイスチャンネル。~~金曜開催~~ → 土曜に変更です。",
                "開始：<t:$EVENT_UNIX:F>（<t:$EVENT_UNIX:R>）",
                "> 景品の中身は ||当日までヒミツ|| です 🎁",
                "",
                "",
                "詳細は [イベントページ](https://example.com/event) をチェック。",
                "```ansi",
                "$esc[1;35m■ 参加枠$esc[0m  $esc[32m残り 8 名$esc[0m",
                "$esc[1;33m■ 締切$esc[0m    $esc[31m12/11 23:59$esc[0m",
                "$esc[4;36m■ 持ち物$esc[0m  $esc[37;45m マイク推奨 $esc[0m",
                "```",
                "-# 途中参加・途中退出も大歓迎です。質問はこのスレッドへ。",
            ).joinToString("\n")
        }

    /** The pre-selected span (the spoiler text) so the selection pill and `伏` highlight are visible. */
    val selection: EditorSelection
        get() {
            val start = text.indexOf("当日までヒミツ")
            return EditorSelection(start, "当日までヒミツ".length)
        }
}
