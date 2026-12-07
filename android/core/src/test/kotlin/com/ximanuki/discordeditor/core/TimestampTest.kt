package com.ximanuki.discordeditor.core

import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.Arguments
import org.junit.jupiter.params.provider.EnumSource
import org.junit.jupiter.params.provider.MethodSource
import java.time.Instant
import java.time.ZoneId
import kotlin.test.assertEquals
import kotlin.test.assertNull

class TimestampTest {
    private val tokyo = ZoneId.of("Asia/Tokyo")

    /** 2026-12-07 21:00 JST (Monday) */
    private val unix = 1_796_644_800L

    @Test
    fun `picker offers all 7 official styles relative first`() {
        assertEquals(listOf("R", "f", "F", "d", "D", "t", "T"), TimestampStyle.pickerOrder.map { it.code })
        assertEquals(TimestampStyle.entries.toSet(), TimestampStyle.pickerOrder.toSet())
        assertEquals("相対時間・定番", TimestampStyle.RELATIVE.japaneseLabel)
        assertEquals(
            listOf("相対時間・定番", "短い日時", "曜日つき日時", "日付・短", "日付・長", "時刻・短", "時刻・秒つき"),
            TimestampStyle.pickerOrder.map { it.japaneseLabel },
        )
    }

    @ParameterizedTest
    @EnumSource(TimestampStyle::class)
    fun `generates the tag and parses it back for every style`(style: TimestampStyle) {
        val tag = TimestampTag.make(unix, style)
        assertEquals("<t:1796644800:${style.code}>", tag)
        assertEquals(listOf(InlineNode.Timestamp(unix, style)), MarkdownParser.parseInline(tag))
        assertEquals(tag, TimestampTag.make(Instant.ofEpochMilli(1_796_644_800_900), style))
    }

    @ParameterizedTest(name = "{0} -> {1}")
    @MethodSource("com.ximanuki.discordeditor.core.TimestampTest#formats")
    fun `formats every style in Japanese`(style: TimestampStyle, expected: String) {
        val now = Instant.ofEpochSecond(unix - 2 * 3600)
        assertEquals(expected, DiscordTimestampFormatter.format(unix, style, now, tokyo))
    }

    @Test
    fun `absolute styles for the demo event (Saturday)`() {
        val event = 1_797_076_800L
        val f = { s: TimestampStyle -> DiscordTimestampFormatter.format(event, s, zone = tokyo) }
        assertEquals("21:00", f(TimestampStyle.SHORT_TIME))
        assertEquals("21:00:00", f(TimestampStyle.LONG_TIME))
        assertEquals("2026/12/12", f(TimestampStyle.SHORT_DATE))
        assertEquals("2026年12月12日", f(TimestampStyle.LONG_DATE))
        assertEquals("2026年12月12日 21:00", f(TimestampStyle.SHORT_DATE_TIME))
        assertEquals("2026年12月12日土曜日 21:00", f(TimestampStyle.LONG_DATE_TIME))
    }

    @Test
    fun `relative style counts forward and backward`() {
        val now = DemoContent.now
        assertEquals("5日後", DiscordTimestampFormatter.format(1_797_076_800, TimestampStyle.RELATIVE, now))
        assertEquals("3時間前", DiscordTimestampFormatter.format(now.epochSecond - 3 * 3600, TimestampStyle.RELATIVE, now))
        assertEquals("数秒後", DiscordTimestampFormatter.format(now.epochSecond + 10, TimestampStyle.RELATIVE, now))
        assertEquals("数秒前", DiscordTimestampFormatter.format(now.epochSecond - 10, TimestampStyle.RELATIVE, now))
        assertEquals("30分後", DiscordTimestampFormatter.format(now.epochSecond + 1800, TimestampStyle.RELATIVE, now))
        assertEquals("2か月後", DiscordTimestampFormatter.format(now.epochSecond + 60 * 86400, TimestampStyle.RELATIVE, now))
        assertEquals("1年前", DiscordTimestampFormatter.format(now.epochSecond - 400 * 86400L, TimestampStyle.RELATIVE, now))
    }

    @Test
    fun `tooltip shows the full Japanese date with weekday`() {
        assertEquals("2026年12月7日 月曜日 21:00", DiscordTimestampFormatter.tooltip(unix, tokyo))
    }

    @Test
    fun `inserts at the caret and places the caret after the tag`() {
        val m = Marked.parse("開始：|")
        assertEquals("開始：<t:1796644800:R>|", Marked.of(TimestampTag.insert(unix, TimestampStyle.RELATIVE, m.text, m.selection)).toString())
    }

    @Test
    fun `replaces the current selection`() {
        assertEquals("at <t:1796644800:f>| ok", command(FormattingCommand.Timestamp(unix, TimestampStyle.SHORT_DATE_TIME), "at [noon] ok"))
    }

    @Test
    fun `replaces the tag under the caret instead of nesting a new one`() {
        assertEquals("x <t:1796644800:D> y", TimestampTag.insert(unix, TimestampStyle.LONG_DATE, "x <t:1:R> y", EditorSelection.caret(5)).text)
    }

    @Test
    fun `caret exactly at the tag start replaces the tag`() {
        val text = "開始：<t:1796644800:F> です"
        val tag = text.rangeOf("<t:1796644800:F>")
        assertEquals("開始：<t:1796648400:R> です", TimestampTag.insert(1_796_648_400, TimestampStyle.RELATIVE, text, EditorSelection.caret(tag.location)).text)
        assertEquals(tag.range, TimestampTag.enclosingTag(text, EditorSelection.caret(tag.location)))
    }

    @Test
    fun `caret strictly inside replaces and caret after the closing bracket inserts a new tag`() {
        val text = "開始：<t:1796644800:F> です"
        val tag = text.rangeOf("<t:1796644800:F>")
        assertEquals(tag.range, TimestampTag.enclosingTag(text, EditorSelection.caret(tag.location + 4)))
        assertNull(TimestampTag.enclosingTag(text, EditorSelection.caret(tag.end)))
        assertEquals(
            "開始：<t:1796644800:F><t:1796648400:R> です",
            TimestampTag.insert(1_796_648_400, TimestampStyle.RELATIVE, text, EditorSelection.caret(tag.end)).text,
        )
        assertEquals(InlineNode.Timestamp(1_796_644_800, TimestampStyle.LONG_DATE_TIME), TimestampTag.enclosingTimestamp(text, EditorSelection.caret(tag.location + 2)))
    }

    @Test
    fun `presets now plus one hour plus three hours tomorrow 21_00`() {
        val now = Instant.ofEpochSecond(1_796_612_400) // 2026-12-07 12:00 JST
        assertEquals(now, TimestampPreset.NOW.date(now, tokyo))
        assertEquals(now.plusSeconds(3600), TimestampPreset.PLUS_ONE_HOUR.date(now, tokyo))
        assertEquals(now.plusSeconds(10800), TimestampPreset.PLUS_THREE_HOURS.date(now, tokyo))
        assertEquals(1_796_731_200, TimestampPreset.TOMORROW_EVENING.date(now, tokyo).epochSecond) // 2026-12-08 21:00 JST
        assertEquals(listOf("今", "+1時間", "+3時間", "明日 21:00"), TimestampPreset.entries.map { it.label })
    }

    companion object {
        @JvmStatic
        fun formats(): List<Arguments> = listOf(
            Arguments.of(TimestampStyle.RELATIVE, "2時間後"),
            Arguments.of(TimestampStyle.SHORT_DATE_TIME, "2026年12月7日 21:00"),
            Arguments.of(TimestampStyle.LONG_DATE_TIME, "2026年12月7日月曜日 21:00"),
            Arguments.of(TimestampStyle.SHORT_DATE, "2026/12/07"),
            Arguments.of(TimestampStyle.LONG_DATE, "2026年12月7日"),
            Arguments.of(TimestampStyle.SHORT_TIME, "21:00"),
            Arguments.of(TimestampStyle.LONG_TIME, "21:00:00"),
        )
    }
}
