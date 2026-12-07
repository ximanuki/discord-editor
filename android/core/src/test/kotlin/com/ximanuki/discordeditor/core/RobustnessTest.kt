package com.ximanuki.discordeditor.core

import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertDoesNotThrow
import org.junit.jupiter.api.assertThrows
import org.junit.jupiter.api.io.TempDir
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource
import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Regression tests for the blind-audit findings D1 (extreme timestamps), D3 (save race) and N2/N3. */
class RobustnessTest {
    private val tokyo = ZoneId.of("Asia/Tokyo")
    private val now = Instant.ofEpochSecond(1_796_644_800)

    @ParameterizedTest
    @ValueSource(strings = ["<t:9999999999999999:R>", "<t:99999999999999999:F>", "<t:-9999999999999999:R>", "<t:99999999999999999999999:R>"])
    fun `extreme timestamps stay plain text and never throw`(tag: String) {
        val inlines = assertDoesNotThrow { MarkdownParser.parseInline(tag) }
        assertEquals(listOf<InlineNode>(InlineNode.Text(tag)), inlines)
        assertDoesNotThrow { MarkdownParser.parse("開始: $tag") }
        assertNull(TimestampTag.enclosingTimestamp(tag, EditorSelection.caret(3)))
    }

    @Test
    fun `timestamps at the Discord boundary still parse`() {
        val max = TimestampTag.MAX_ABS_SECONDS
        assertEquals(listOf<InlineNode>(InlineNode.Timestamp(max, TimestampStyle.RELATIVE)), MarkdownParser.parseInline("<t:$max:R>"))
        assertEquals(listOf<InlineNode>(InlineNode.Timestamp(-max, TimestampStyle.LONG_DATE)), MarkdownParser.parseInline("<t:-$max:D>"))
        assertEquals("<t:${max + 1}:R>", MarkdownParser.parseInline("<t:${max + 1}:R>").single().plainText)
    }

    @ParameterizedTest
    @ValueSource(longs = [Long.MAX_VALUE, Long.MIN_VALUE, 9_999_999_999_999_999L, -9_999_999_999_999_999L, 8_640_000_000_000L, -8_640_000_000_000L])
    fun `formatter and tooltip never throw`(unix: Long) {
        for (style in TimestampStyle.entries) {
            val text = assertDoesNotThrow { DiscordTimestampFormatter.format(unix, style, now, tokyo) }
            assertTrue(text.isNotEmpty())
            if (unix !in TimestampTag.SAFE_RANGE) assertEquals(TimestampTag.make(unix, style), text)
        }
        assertDoesNotThrow { DiscordTimestampFormatter.tooltip(unix, tokyo) }
    }

    @Test
    fun `tag ranges only accept ASCII digits`() {
        assertEquals(emptyList(), TimestampTag.ranges("<t:１２３:R>"))
        assertEquals(emptyList(), TimestampTag.ranges("<t:١٢٣:R>"))
        assertEquals(listOf(Range16(0, 9)), TimestampTag.ranges("<t:123:R>"))
    }

    @Test
    fun `newer schema is rejected before items are decoded`() {
        val e = assertThrows<LibraryException.UnsupportedSchemaVersion> {
            LibraryCodec.decode("""{"schemaVersion": 2, "items": [{"shape": "from the future"}]}""")
        }
        assertEquals(2, e.version)
        assertThrows<LibraryException.UnsupportedSchemaVersion> { LibraryCodec.decode("""{"schemaVersion": 3}""") }
    }

    @Test
    fun `integer-valued schemaVersion numbers are accepted like Swift Int`() {
        assertEquals(1, LibraryCodec.decode("""{"schemaVersion": 1.0, "items": []}""").schemaVersion)
        assertEquals(1, LibraryCodec.decode("""{"schemaVersion": 1e0, "items": []}""").schemaVersion)
        assertIs<LibraryException.Malformed>(assertThrows<LibraryException> { LibraryCodec.decode("""{"schemaVersion": 1.5, "items": []}""") })
    }

    @Test
    fun `concurrent saves never collide on a shared temp file`(@TempDir dir: File) {
        val store = LibraryStore(File(dir, "library.json"))
        val pool = Executors.newFixedThreadPool(8)
        val errors = java.util.concurrent.ConcurrentLinkedQueue<Throwable>()
        repeat(200) { n ->
            pool.execute {
                runCatching { store.save(Library.seeded(now).createDraft("下書き $n", "本文 $n", now).library) }.onFailure { errors += it }
            }
        }
        pool.shutdown()
        assertTrue(pool.awaitTermination(60, TimeUnit.SECONDS))
        assertTrue(errors.isEmpty(), "save failures: $errors")
        assertEquals(4, store.load().items.size)
        assertEquals(listOf("library.json"), dir.list()!!.sorted(), "no temp files are left behind")
    }

    @Test
    fun `quarantine moves an unreadable file aside`(@TempDir dir: File) {
        val file = File(dir, "library.json").apply { writeText("{not json") }
        val store = LibraryStore(file)
        assertThrows<LibraryException.Malformed> { store.load() }
        val moved = store.quarantine(Instant.ofEpochMilli(1234))!!
        assertEquals("library.json.corrupt-1234", moved.name)
        assertEquals("{not json", moved.readText())
        assertTrue(!file.exists())
    }

    @Test
    fun `deeply nested JSON is rejected as malformed instead of overflowing the stack`() {
        val hostile = "{\"schemaVersion\": 1, \"items\": " + "[".repeat(200_000) + "]".repeat(200_000) + "}"
        val e = assertThrows<LibraryException.Malformed> { LibraryCodec.decode(hostile) }
        assertTrue(e.message!!.contains("nesting deeper than ${LibraryCodec.MAX_JSON_DEPTH}"))
        // Depth exactly at the limit is still accepted by the reader (then rejected only for its shape).
        val atLimit = "{\"schemaVersion\": 1, \"items\": [], \"x\": " + "[".repeat(LibraryCodec.MAX_JSON_DEPTH - 1) + "]".repeat(LibraryCodec.MAX_JSON_DEPTH - 1) + "}"
        assertEquals(0, LibraryCodec.decode(atLimit).items.size)
    }
}
