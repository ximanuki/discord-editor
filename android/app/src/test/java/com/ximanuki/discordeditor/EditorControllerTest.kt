package com.ximanuki.discordeditor

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import com.ximanuki.discordeditor.core.EditorSelection
import com.ximanuki.discordeditor.core.FormattingCommand
import com.ximanuki.discordeditor.core.InlineStyle
import com.ximanuki.discordeditor.core.Library
import com.ximanuki.discordeditor.core.LibraryCodec
import com.ximanuki.discordeditor.core.LibraryEntry
import com.ximanuki.discordeditor.core.LinePrefix
import com.ximanuki.discordeditor.core.TimestampStyle
import com.ximanuki.discordeditor.ui.EditorSyntaxTransformation
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.time.Instant
import java.time.ZoneId

class EditorControllerTest {
    private val now = Instant.parse("2026-12-07T12:03:00Z")
    private val tokyo = ZoneId.of("Asia/Tokyo")

    private fun fresh(): Pair<EditorController, LibraryRepository.InMemory> {
        val repo = LibraryRepository.InMemory(Library.seeded(now))
        return EditorController(repo, clock = { now }, zone = tokyo).apply { onEditorFocused() } to repo
    }

    private fun EditorController.type(text: String, start: Int = text.length, end: Int = start) =
        onValueChange(TextFieldValue(text, TextRange(start, end)))

    @Test fun startsWithANewDraftWhenLibraryHasOnlyTemplates() {
        val (c, _) = fresh()
        assertEquals(1, c.count(LibraryEntry.Kind.DRAFT))
        assertEquals("", c.value.text)
        assertEquals("無題の下書き", c.title)
    }

    @Test fun typingPersistsIntoTheActiveEntry() {
        val (c, _) = fresh()
        c.type("こんにちは")
        assertEquals("こんにちは", c.activeEntry!!.content)
    }

    @Test fun pastedCrlfIsNormalisedAndCaretMapped() {
        val (c, _) = fresh()
        c.type("a\r\nb c")
        assertEquals("a\nb\nc", c.value.text)
        assertEquals(TextRange(5), c.value.selection)
    }

    @Test fun boldTogglesOnAndOffThroughTheController() {
        val (c, _) = fresh()
        c.type("日本語", 0, 3)
        c.toggle(InlineStyle.BOLD)
        assertEquals("**日本語**", c.value.text)
        assertTrue(InlineStyle.BOLD in c.formattingState.inline)
        c.toggle(InlineStyle.BOLD)
        assertEquals("日本語", c.value.text)
    }

    @Test fun headingPrefixToggle() {
        val (c, _) = fresh()
        c.type("見出し", 1)
        c.toggle(LinePrefix.HEADING1)
        assertEquals("# 見出し", c.value.text)
    }

    @Test fun selectedCountUsesCodePoints() {
        val (c, _) = fresh()
        c.type("😀あ", 0, 3)
        assertEquals(2, c.selectedCount)
    }

    @Test fun ansiApplyWrapsInAnsiBlockAndClosesSheet() {
        val (c, _) = fresh()
        c.type("参加枠", 0, 3)
        c.openAnsiSheet()
        c.applyAnsi()
        assertNull(c.sheet)
        assertTrue(c.value.text.startsWith("```ansi\n"))
        assertTrue(c.value.text.contains("\u001B[1;35m参加枠\u001B[0m"))
    }

    @Test fun timestampSheetRoundsUpToFiveMinutesAndInserts() {
        val (c, _) = fresh()
        c.openTimestampSheet()
        assertEquals(SheetKind.TIMESTAMP, c.sheet)
        assertEquals(Instant.parse("2026-12-07T12:05:00Z"), c.timestampPicker.instant)
        c.timestampPicker = c.timestampPicker.copy(style = TimestampStyle.LONG_DATE_TIME)
        c.insertTimestamp()
        assertEquals("<t:${c.timestampPicker.unix}:F>", c.value.text)
    }

    @Test fun timestampSheetReopensOnExistingTag() {
        val (c, _) = fresh()
        c.type("<t:1797076800:d>", 5)
        c.openTimestampSheet()
        assertEquals(1_797_076_800L, c.timestampPicker.unix)
        assertEquals(TimestampStyle.SHORT_DATE, c.timestampPicker.style)
    }

    @Test fun linkDialogPrefillsFromSelectionAndClipboard() {
        val (c, _) = fresh()
        c.type("告知ページ", 0, 5)
        c.openLinkDialog("https://example.com/x")
        val d = c.dialog as PendingDialog.Link
        assertEquals("告知ページ", d.label)
        assertEquals("https://example.com/x", d.url)
        c.commitLink(d.label, d.url)
        assertEquals("[告知ページ](https://example.com/x)", c.value.text)
        c.openLinkDialog(null)
        assertTrue((c.dialog as PendingDialog.Link).editing)
    }

    @Test fun nonUrlClipboardIsIgnored() {
        val (c, _) = fresh()
        c.openLinkDialog("ただの文字")
        assertEquals("", (c.dialog as PendingDialog.Link).url)
    }

    @Test fun templateCreatesDraftAndDeleteFallsBack() {
        val (c, _) = fresh()
        val template = c.library.items(LibraryEntry.Kind.TEMPLATE).first()
        c.createFromTemplate(template.id)
        assertEquals(template.content, c.value.text)
        assertEquals(2, c.count(LibraryEntry.Kind.DRAFT))
        val created = c.activeId!!
        c.delete(created)
        assertNotEquals(created, c.activeId)
        assertEquals(1, c.count(LibraryEntry.Kind.DRAFT))
    }

    @Test fun pinRenameDuplicateAndSearch() {
        val (c, _) = fresh()
        val id = c.activeId!!
        c.rename(id, "週報")
        c.togglePinned(id)
        c.duplicate(id)
        assertEquals(2, c.count(LibraryEntry.Kind.DRAFT))
        assertTrue(c.library.item(id)!!.pinned)
        c.libraryQuery = "週報"
        assertTrue(c.visibleEntries().all { "週報" in it.title })
        c.libraryQuery = "存在しない語"
        assertTrue(c.visibleEntries().isEmpty())
    }

    @Test fun exportImportRoundTripMergesById() {
        val (a, _) = fresh()
        a.type("Mac から来た本文")
        val json = a.exportJson()
        val (b, _) = fresh()
        val incoming = b.importJson(json)
        assertEquals(LibraryCodec.decode(json).items.size, incoming)
        assertTrue(b.library.items.any { it.content == "Mac から来た本文" })
    }

    @Test fun saveWritesThroughRepository() {
        val (c, repo) = fresh()
        c.type("保存")
        c.save()
        assertTrue(repo.load().items.any { it.content == "保存" })
    }

    @Test fun demoIsInMemoryAndPrepared() {
        val c = EditorController.demo()
        assertTrue(c.isDemo)
        assertEquals("週末オフ会のお知らせ", c.title)
        assertFalse(c.selection.isEmpty)
        assertEquals(3, c.count(LibraryEntry.Kind.DRAFT))
        assertTrue(c.formattingState.inline.contains(InlineStyle.SPOILER))
    }

    @Test fun shortcutsMatchMacBindings() {
        assertEquals(ShortcutAction.Format(FormattingCommand.Inline(InlineStyle.BOLD)), Shortcuts.resolve(Key.B, true, false))
        assertEquals(ShortcutAction.Format(FormattingCommand.Inline(InlineStyle.SPOILER)), Shortcuts.resolve(Key.S, true, true))
        assertEquals(ShortcutAction.Format(FormattingCommand.CodeBlock), Shortcuts.resolve(Key.C, true, false, alt = true))
        assertEquals(ShortcutAction.OpenAnsi, Shortcuts.resolve(Key.A, true, true))
        assertEquals(ShortcutAction.OpenTimestamp, Shortcuts.resolve(Key.T, true, true))
        assertEquals(ShortcutAction.OpenLink, Shortcuts.resolve(Key.K, true, false))
        assertNull(Shortcuts.resolve(Key.B, false, false))
    }

    @Test fun escBadgeOffsetMappingIsConsistent() {
        val source = "a\u001B[31mb\u001B[0m"
        val t = EditorSyntaxTransformation().filter(AnnotatedString(source))
        assertEquals(source.replace("\u001B", "ESC"), t.text.text)
        for (i in 0..source.length) {
            val shown = t.offsetMapping.originalToTransformed(i)
            assertEquals(i, t.offsetMapping.transformedToOriginal(shown))
        }
        // Positions inside a badge snap back to the ESC itself.
        assertEquals(1, t.offsetMapping.transformedToOriginal(2))
        assertEquals(1, t.offsetMapping.transformedToOriginal(3))
    }

    @Test fun selectionRoundTripsThroughSetSelection() {
        val (c, _) = fresh()
        c.type("abcdef")
        c.setSelection(EditorSelection.between(1, 4))
        assertEquals(TextRange(1, 4), c.value.selection)
    }

    // MARK: blind-audit regressions

    @get:org.junit.Rule
    val temp = org.junit.rules.TemporaryFolder()

    @Test fun malformedLibraryIsQuarantinedAndAppBootsFresh() {
        val file = temp.newFile("library.json").apply { writeText("{\"schemaVersion\": 1, \"items\": [") }
        val repo = LibraryRepository.File(com.ximanuki.discordeditor.core.LibraryStore(file), clock = { now })
        val c = EditorController(repo, clock = { now }, zone = tokyo)
        assertTrue(c.persistenceEnabled)
        assertTrue(c.message!!.contains("library.json.corrupt-"))
        val moved = temp.root.listFiles()!!.single { it.name.startsWith("library.json.corrupt-") }
        assertEquals("{\"schemaVersion\": 1, \"items\": [", moved.readText())
        assertEquals(3, c.count(LibraryEntry.Kind.TEMPLATE))
        c.onEditorFocused(); c.type("復旧後の下書き"); c.save()
        assertTrue(LibraryCodec.decode(file.readText()).items.any { it.content == "復旧後の下書き" })
    }

    @Test fun newerSchemaBootsReadOnlyAndNeverOverwritesTheFile() {
        val original = "{\"schemaVersion\": 2, \"items\": [{\"future\": true}]}"
        val file = temp.newFile("library.json").apply { writeText(original) }
        val repo = LibraryRepository.File(com.ximanuki.discordeditor.core.LibraryStore(file), clock = { now })
        val c = EditorController(repo, clock = { now }, zone = tokyo)
        assertFalse(c.persistenceEnabled)
        assertTrue(c.message!!.contains("読み取り専用"))
        c.onEditorFocused(); c.type("書いても保存されない"); c.save()
        repo.save(c.library)
        assertEquals(original, file.readText())
        assertEquals(listOf("library.json"), temp.root.list()!!.toList())
    }

    @Test fun staleCompositionAfterDocumentSwitchIsDropped() {
        val (c, _) = fresh()
        c.type("一つ目")
        val first = c.activeId!!
        c.newDraft("二つ目の本文", "二つ目")
        val generation = c.documentGeneration
        // The IME commits the old composing text into the new document before the editor is refocused.
        c.onValueChange(TextFieldValue("二つ目の本文かな", TextRange(8), composition = TextRange(6, 8)))
        c.onValueChange(TextFieldValue("二つ目の本文かな", TextRange(8)))
        assertEquals("二つ目の本文", c.value.text)
        assertEquals("一つ目", c.library.item(first)!!.content)
        assertTrue(generation > 0)
        c.onEditorFocused()
        c.type("二つ目の本文です")
        assertEquals("二つ目の本文です", c.activeEntry!!.content)
    }

    @Test fun extremeTimestampTagDoesNotReachThePicker() {
        val (c, _) = fresh()
        c.type("<t:99999999999999999:F>", 5)
        c.openTimestampSheet()
        assertEquals(Instant.parse("2026-12-07T12:05:00Z"), c.timestampPicker.instant)
    }

    @Test fun ansiPreviewUsesTheSelection() {
        val (c, _) = fresh()
        assertEquals(EditorController.ANSI_SAMPLE, c.ansiSampleText)
        c.type("景品は当日までヒミツです", 3, 10)
        assertEquals("当日までヒミツ", c.ansiSampleText)
        assertEquals("当日までヒミツ", EditorController.demo().ansiSampleText)
    }

    @Test fun literalEscapeWordIsNotBadged() {
        val source = "ESCAPE \u001B[31mx"
        val t = EditorSyntaxTransformation().filter(AnnotatedString(source))
        val badgeStyles = t.text.spanStyles.filter { it.item.background == EditorSyntaxTransformation.ESC_BACKGROUND }
        assertEquals(1, badgeStyles.size)
        assertEquals(7, badgeStyles.single().start)
        assertEquals(7 + "ESC[31m".length, badgeStyles.single().end)
    }

    @Test fun ansiSampleNeverSplitsEmoji() {
        val (c, _) = fresh()
        val text = "あ".repeat(26) + "👨‍👩‍👧😀🎮"
        c.type(text, 0, text.length)
        val sample = c.ansiSampleText
        assertEquals("あ".repeat(26) + "👨‍👩‍👧…", sample)
        assertFalse(com.ximanuki.discordeditor.core.Graphemes.hasLoneSurrogate(sample))
    }

    @Test fun failedQuarantineBootsReadOnlyWithoutOverwriting() {
        val dir = temp.newFolder("locked")
        val file = File(dir, "library.json").apply { writeText("{broken") }
        val store = object : com.ximanuki.discordeditor.core.LibraryStore(file) {
            override fun quarantine(now: Instant): File? = null
        }
        val repo = LibraryRepository.File(store, clock = { now })
        val c = EditorController(repo, clock = { now }, zone = tokyo)
        assertFalse(c.persistenceEnabled)
        assertTrue(c.message!!.contains("読み取り専用"))
        c.onEditorFocused(); c.type("保存されない"); c.save()
        assertEquals("{broken", file.readText())
    }

    @Test fun editorTintsOnlyRenderableTimestamps() {
        val tint = androidx.compose.ui.graphics.Color(0xFF5FB3F9)
        val ok = EditorSyntaxTransformation().filter(AnnotatedString("<t:1797076800:R>")).text.spanStyles
        val huge = EditorSyntaxTransformation().filter(AnnotatedString("<t:99999999999999999:R>")).text.spanStyles
        assertTrue(ok.any { it.item.color == tint })
        assertTrue(huge.none { it.item.color == tint })
    }

    private fun markerRanges(source: String): List<IntRange> =
        EditorSyntaxTransformation().filter(AnnotatedString(source)).text.spanStyles
            .filter { it.item.color == Color(0xFF6D6F78) }
            .map { it.start until it.end }
            .sortedBy { it.first }

    @Test fun editorDimsJapaneseItalicMarkersButNotIntrawordAsterisks() {
        assertEquals(listOf(0 until 1, 5 until 6), markerRanges("*ゆるっと*"))
        assertEquals(emptyList<IntRange>(), markerRanges("日本語*テスト"))
        assertEquals(emptyList<IntRange>(), markerRanges("foo*bar"))
        assertEquals(listOf(0 until 2, 6 until 8), markerRanges("**太字です**"))
    }

    @Test fun editorLinkTailStopsAtFullWidthSpace() {
        val good = "[資料](https://a.dev)"
        val source = "$good\u3000[次](https://b.dev\u3000x)"
        assertEquals(listOf(good.indexOf("](") until good.length), markerRanges(source))
    }

    @Test fun editorTintsAnsiAndUnicodeFences() {
        val source = "```ansi\nplain\n```\n```日本語\n```"
        val prefix = Color(0xFF8C95F7)
        val fences = EditorSyntaxTransformation().filter(AnnotatedString(source)).text.spanStyles
            .filter { it.item.color == prefix && it.item.fontWeight == FontWeight.SemiBold }
            .map { source.substring(it.start, it.end) }
        assertEquals(listOf("```ansi", "```", "```日本語", "```"), fences)
    }
}
