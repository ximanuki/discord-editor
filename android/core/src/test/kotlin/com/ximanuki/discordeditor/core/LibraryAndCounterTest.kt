package com.ximanuki.discordeditor.core

import org.junit.jupiter.api.Nested
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import org.junit.jupiter.api.io.TempDir
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource
import java.io.File
import java.time.Instant
import java.util.UUID
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class LibraryAndCounterTest {
    private val fixedDate: Instant = Instant.ofEpochSecond(1_796_644_800)

    private fun macFixture(): String =
        requireNotNull(javaClass.getResource("/mac-library-v1.json")) { "fixture missing" }.readText(Charsets.UTF_8)

    @Nested
    inner class Codec {
        @Test
        fun `encode decode round-trip preserves every field`() {
            val library = Library(
                items = listOf(
                    LibraryEntry(UUID.randomUUID(), LibraryEntry.Kind.DRAFT, "下書き", "**太字**\n\u001B[31m赤\u001B[0m", listOf("a", "b"), true, fixedDate),
                    LibraryEntry(UUID.randomUUID(), LibraryEntry.Kind.TEMPLATE, "定型文", "||x||", emptyList(), false, fixedDate.plusSeconds(60)),
                    LibraryEntry(UUID.randomUUID(), LibraryEntry.Kind.DRAFT, "ミリ秒", "\"quote\" \\ / \t", listOf("🎮"), false, fixedDate.plusMillis(250)),
                ),
            )
            assertEquals(library, LibraryCodec.decode(LibraryCodec.encode(library)))
        }

        @Test
        fun `JSON uses the shared cross-platform schema`() {
            val item = LibraryEntry(UUID.fromString("11111111-2222-3333-4444-555555555555"), LibraryEntry.Kind.TEMPLATE, "t", "c", updatedAt = fixedDate)
            val json = LibraryCodec.encode(Library(items = listOf(item)))
            assertTrue(json.contains("\"schemaVersion\" : 1"))
            assertTrue(json.contains("\"kind\" : \"template\""))
            assertTrue(json.contains("\"id\" : \"11111111-2222-3333-4444-555555555555\""))
            assertTrue(json.contains("\"updatedAt\" : \"2026-12-07T12:00:00Z\""))
            assertTrue(json.contains("\"tags\" : [\n\n      ]"), json)
            for (key in listOf("title", "content", "tags", "pinned", "items")) assertTrue(json.contains("\"$key\""))
        }

        @Test
        fun `decodes the library json written by the macOS Swift app`() {
            val library = LibraryCodec.decode(macFixture())
            assertEquals(1, library.schemaVersion)
            assertEquals(
                listOf("イベント告知テンプレート", "進捗・アップデート共有", "ネタバレ注意の感想メモ", "週末オフ会のお知らせ"),
                library.items.map { it.title },
            )
            assertEquals(UUID.fromString("0F8E1A2B-3C4D-4E5F-8A9B-0C1D2E3F4A5B"), library.items[0].id)
            assertEquals(fixedDate, library.items[0].updatedAt)
            assertEquals(fixedDate.plusSeconds(90), library.items[3].updatedAt)
            assertEquals(LibraryEntry.Kind.DRAFT, library.items[3].kind)
            assertTrue(library.items[3].content.contains("\u001B[31m赤\u001B[0m"))
            assertTrue(library.items[3].content.contains("\"quote\" \\ back https://example.com/a/b"))
            assertEquals(Library.starterTemplates(fixedDate).map { it.content }, library.items.take(3).map { it.content })
        }

        @Test
        fun `re-encoding the macOS file is byte-for-byte identical`() {
            val fixture = macFixture()
            assertEquals(fixture, LibraryCodec.encode(LibraryCodec.decode(fixture)))
        }

        @Test
        fun `decodes the library json written by the DiscordEditorMCP server`() {
            // Produced by `python3 macos/scripts/mcp-e2e.py --save-library …` against the real MCP binary
            // (library_save on a missing file seeds the starter templates, then adds the draft).
            val fixture = javaClass.classLoader.getResource("mcp-library-v1.json")!!.readText()
            val library = LibraryCodec.decode(fixture)
            assertEquals(1, library.schemaVersion)
            assertEquals(4, library.items.size)
            assertEquals(Library.starterTemplates(fixedDate).map { it.content }, library.items.take(3).map { it.content })
            val draft = library.items.last()
            assertEquals(LibraryEntry.Kind.DRAFT, draft.kind)
            assertEquals("Android 互換チェック用", draft.title)
            assertEquals(listOf("互換"), draft.tags)
            assertTrue(draft.pinned)
            assertEquals("||ネタバレ|| と \u001B[31m赤\u001B[0m", draft.content)
            assertEquals(fixture, LibraryCodec.encode(library))
        }

        @Test
        fun `Android-built library encodes exactly like macOS Library_swift`() {
            val ids = listOf("0F8E1A2B-3C4D-4E5F-8A9B-0C1D2E3F4A5B", "1A2B3C4D-5E6F-4A7B-8C9D-0E1F2A3B4C5D", "2B3C4D5E-6F7A-4B8C-9D0E-1F2A3B4C5D6E")
            val templates = Library.starterTemplates(fixedDate).mapIndexed { i, e -> e.copy(id = UUID.fromString(ids[i])) }
            val draft = LibraryEntry(
                UUID.fromString("3C4D5E6F-7A8B-4C9D-8E0F-2A3B4C5D6E7F"), LibraryEntry.Kind.DRAFT, "週末オフ会のお知らせ",
                "# 🎮 告知\n**太字** と ||ネタバレ|| と \u001B[31m赤\u001B[0m / \"quote\" \\ back https://example.com/a/b",
                listOf("告知"), true, fixedDate.plusSeconds(90),
            )
            val encoded = LibraryCodec.encode(Library(items = templates + draft))
            assertEquals(macFixture(), encoded)
            // Leave a copy for the optional Swift-side decode check (see mac-library-v1.generator.swift.txt).
            System.getProperty("interop.dir")?.let { dir -> File(dir).apply { mkdirs() }.resolve("android-library.json").writeText(encoded) }
        }

        @Test
        fun `decodes ISO8601 dates with fractional seconds and offsets`() {
            fun json(date: String) = """{"schemaVersion":1,"items":[{"id":"11111111-2222-3333-4444-555555555555","kind":"draft","title":"t","content":"c","tags":[],"pinned":false,"updatedAt":"$date"}]}"""
            assertEquals(Instant.ofEpochMilli(1_796_644_800_250), LibraryCodec.decode(json("2026-12-07T12:00:00.250Z")).items[0].updatedAt)
            assertEquals(fixedDate, LibraryCodec.decode(json("2026-12-07T12:00:00Z")).items[0].updatedAt)
            assertEquals(fixedDate, LibraryCodec.decode(json("2026-12-07T21:00:00+09:00")).items[0].updatedAt)
            assertEquals(fixedDate, LibraryCodec.decode(json("2026-12-07T21:00:00.000+0900")).items[0].updatedAt)
            assertThrows<LibraryException.Malformed> { LibraryCodec.decode(json("2026-12-07 12:00")) }
            assertEquals("2026-12-07T12:00:00.250Z", LibraryCodec.formatDate(Instant.ofEpochMilli(1_796_644_800_250)))
        }

        @Test
        fun `lowercase UUIDs from other writers are accepted and re-emitted uppercase`() {
            val json = """{"schemaVersion":1,"items":[{"id":"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee","kind":"template","title":"t","content":"c","tags":["x"],"pinned":true,"updatedAt":"2026-12-07T12:00:00Z","futureField":{"a":[1,2]}}]}"""
            val library = LibraryCodec.decode(json)
            assertTrue(LibraryCodec.encode(library).contains("AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"))
        }

        @Test
        fun `rejects a newer schema version`() {
            val error = assertThrows<LibraryException.UnsupportedSchemaVersion> { LibraryCodec.decode("""{"schemaVersion":2,"items":[]}""") }
            assertEquals(2, error.version)
        }

        @Test
        fun `rejects malformed documents`() {
            assertThrows<LibraryException.Malformed> { LibraryCodec.decode("""{"items":[]}""") }
            assertThrows<LibraryException.Malformed> { LibraryCodec.decode("""{"schemaVersion":1,"items":[{"id":"x"}]}""") }
            assertThrows<LibraryException.Malformed> { LibraryCodec.decode("not json") }
        }
    }

    @Nested
    inner class Store {
        @Test
        fun `seeds three Japanese starter templates only when the file is missing`(@TempDir dir: File) {
            val store = LibraryStore(dir.resolve("DiscordEditor/library.json"))
            assertFalse(store.exists)
            val seeded = store.loadOrSeed(fixedDate)
            assertTrue(store.exists)
            assertEquals(1, seeded.schemaVersion)
            assertEquals(listOf("イベント告知テンプレート", "進捗・アップデート共有", "ネタバレ注意の感想メモ"), seeded.items.map { it.title })
            assertTrue(seeded.items.all { it.kind == LibraryEntry.Kind.TEMPLATE })
            // An existing file (even empty) must not be re-seeded.
            store.save(Library(items = emptyList()))
            assertTrue(store.loadOrSeed(fixedDate).items.isEmpty())
        }

        @Test
        fun `save load round-trip on disk`(@TempDir dir: File) {
            val store = LibraryStore(dir.resolve("library.json"))
            val library = Library.seeded(fixedDate).createDraft("メモ", "本文", fixedDate).library
            store.save(library)
            assertEquals(library, store.load())
            assertFalse(dir.resolve(".library.json.tmp").exists())
        }

        @Test
        fun `starter templates use the promised Discord features`() {
            val templates = Library.starterTemplates(fixedDate)
            val event = templates[0].content
            assertTrue(event.startsWith("# ") && event.contains("**") && event.contains("||") && event.contains("-# ") && event.contains("```ansi"))
            val progress = templates[1].content
            assertTrue(progress.startsWith("## ") && progress.contains("\n- ") && progress.contains("`") && progress.contains("-# "))
            val spoiler = templates[2].content
            assertTrue(spoiler.contains("||") && spoiler.contains("\n> "))
            assertTrue(templates[0].pinned)
        }

        @Test
        fun `library operations draft from template duplicate rename pin delete search`() {
            var library = Library.seeded(fixedDate)
            val template = assertNotNull(library.items(LibraryEntry.Kind.TEMPLATE).firstOrNull { it.title == "進捗・アップデート共有" })
            val created = library.createDraftFromTemplate(template.id, fixedDate.plusSeconds(10))
            library = created.library
            val draft = assertNotNull(created.entry)
            assertTrue(draft.kind == LibraryEntry.Kind.DRAFT && draft.content == template.content)
            val duplicated = library.duplicate(draft.id, fixedDate.plusSeconds(20))
            library = duplicated.library
            val copy = assertNotNull(duplicated.entry)
            assertEquals("進捗・アップデート共有 のコピー", copy.title)
            library = library.rename(copy.id, "  新しい名前  ", fixedDate.plusSeconds(30))
            assertEquals("新しい名前", library.item(copy.id)?.title)
            library = library.rename(copy.id, "   ")
            assertEquals("新しい名前", library.item(copy.id)?.title)
            assertEquals(copy.id, library.items(LibraryEntry.Kind.DRAFT).first().id) // most recent first
            library = library.togglePinned(draft.id)
            assertEquals(draft.id, library.items(LibraryEntry.Kind.DRAFT).first().id) // pinned first
            assertEquals(1, library.items(LibraryEntry.Kind.TEMPLATE, "ネタバレ").size)
            assertEquals(1, library.items(LibraryEntry.Kind.TEMPLATE, "仕事").size) // tag search
            library = library.updateContent(draft.id, "changed", fixedDate.plusSeconds(40))
            assertEquals("changed", library.item(draft.id)?.content)
            library = library.delete(copy.id)
            assertNull(library.item(copy.id))
            assertEquals(1, library.items(LibraryEntry.Kind.DRAFT).size)
            assertNull(library.createDraftFromTemplate(UUID.randomUUID()).entry)
        }

        @Test
        fun `importing a macOS export merges by id keeping the newest version`() {
            val mac = LibraryCodec.decode(macFixture())
            val local = Library.seeded(fixedDate).createDraft("端末の下書き", "x", fixedDate).library
            val merged = local.merged(mac)
            // 3 local seeds (random ids) + 1 local draft + 4 Mac items
            assertEquals(8, merged.items.size)
            val renamed = mac.rename(mac.items[3].id, "改題", fixedDate.plusSeconds(500))
            val remerged = merged.merged(renamed)
            assertEquals(8, remerged.items.size)
            assertEquals("改題", remerged.item(mac.items[3].id)?.title)
            assertEquals("改題", remerged.merged(mac).item(mac.items[3].id)?.title) // older copy does not win
        }
    }

    @Nested
    inner class Counter {
        @Test
        fun `standard limit is 2000 and nitro is 4000`() {
            assertEquals(2000, MessageLimit.STANDARD.value)
            assertEquals(4000, MessageLimit.NITRO.value)
            assertEquals(listOf("2,000", "4,000"), MessageLimit.entries.map { it.shortLabel })
        }

        @ParameterizedTest(name = "{0} / {1} -> {2}")
        @CsvSource(
            "1800, STANDARD, NORMAL",
            "1801, STANDARD, WARNING",
            "2000, STANDARD, WARNING",
            "2001, STANDARD, OVER",
            "2001, NITRO, NORMAL",
            "3601, NITRO, WARNING",
            "4000, NITRO, WARNING",
            "4001, NITRO, OVER",
        )
        fun `status thresholds`(count: Int, limit: MessageLimit, expected: CharacterLimitStatus) {
            val result = CharacterCounter.evaluate("a".repeat(count), limit)
            assertEquals(count, result.count)
            assertEquals(expected, result.status)
            assertEquals(count <= limit.value, result.isWithinLimit)
        }

        @Test
        fun `counts Unicode scalars including Japanese emoji and raw markers`() {
            assertEquals(5, CharacterCounter.count("こんにちは"))
            assertEquals(1, CharacterCounter.count("👍"))
            assertEquals(6, CharacterCounter.count("**太字**"))
            assertEquals(5, CharacterCounter.count("\u001B[31m"))
            assertEquals(0, CharacterCounter.count(""))
            assertEquals(5, CharacterCounter.count("👨‍👩‍👧")) // 3 people + 2 ZWJ
        }

        @Test
        fun `display formatting and remaining`() {
            val result = CharacterCounter.evaluate("x".repeat(1234), MessageLimit.STANDARD)
            assertEquals("1,234 / 2,000", result.display)
            assertEquals(766, result.remaining)
            assertEquals("4,500 / 4,000", CharacterCounter.evaluate("x".repeat(4500), MessageLimit.NITRO).display)
        }
    }
}
