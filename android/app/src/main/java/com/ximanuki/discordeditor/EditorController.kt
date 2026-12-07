package com.ximanuki.discordeditor

import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import com.ximanuki.discordeditor.core.AnsiBackground
import com.ximanuki.discordeditor.core.AnsiForeground
import com.ximanuki.discordeditor.core.AnsiStyle
import com.ximanuki.discordeditor.core.CharacterCounter
import com.ximanuki.discordeditor.core.DemoContent
import com.ximanuki.discordeditor.core.EditorSelection
import com.ximanuki.discordeditor.core.FormattingCommand
import com.ximanuki.discordeditor.core.FormattingEngine
import com.ximanuki.discordeditor.core.Graphemes
import com.ximanuki.discordeditor.core.InlineStyle
import com.ximanuki.discordeditor.core.Library
import com.ximanuki.discordeditor.core.LibraryCodec
import com.ximanuki.discordeditor.core.LibraryEntry
import com.ximanuki.discordeditor.core.LibraryException
import com.ximanuki.discordeditor.core.LibraryStore
import com.ximanuki.discordeditor.core.LineEndings
import com.ximanuki.discordeditor.core.LinePrefix
import com.ximanuki.discordeditor.core.LinkFormatter
import com.ximanuki.discordeditor.core.MessageLimit
import com.ximanuki.discordeditor.core.AvatarPreset
import com.ximanuki.discordeditor.core.PreviewProfile
import com.ximanuki.discordeditor.core.TimestampStyle
import com.ximanuki.discordeditor.core.TimestampTag
import java.io.IOException
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.UUID

enum class EditorMode(val label: String) { SPLIT("分割"), INPUT("入力"), PREVIEW("プレビュー") }

enum class PreviewTheme(val label: String) { DARK("Dark"), LIGHT("Light") }

enum class LibraryTab(val label: String, val kind: LibraryEntry.Kind) {
    DRAFTS("下書き", LibraryEntry.Kind.DRAFT),
    TEMPLATES("定型文", LibraryEntry.Kind.TEMPLATE),
}

enum class SheetKind { ANSI, TIMESTAMP, PROFILE }

/** Where `library.json` lives. Demo mode uses [InMemory] so the user's storage is never touched. */
interface LibraryRepository {
    fun load(): Library
    fun save(library: Library)

    /** False when the file on disk must not be overwritten (e.g. written by a newer app version). */
    val persistenceEnabled: Boolean get() = true

    /** One-off message to show after [load] recovered from a problem. */
    val notice: String? get() = null

    class File(private val store: LibraryStore, private val clock: () -> Instant = { Instant.now() }) : LibraryRepository {
        override var persistenceEnabled: Boolean = true
            private set
        override var notice: String? = null
            private set

        override fun load(): Library = try {
            store.loadOrSeed(clock())
        } catch (e: LibraryException.UnsupportedSchemaVersion) {
            // Never overwrite a newer file: keep working in memory only.
            persistenceEnabled = false
            notice = "library.json が新しい形式（v${e.version}）のため読み取り専用で起動しました。変更は保存されません"
            Library.seeded(clock())
        } catch (e: IOException) {
            // Malformed JSON or unreadable file: move it aside and start fresh.
            val moved = store.quarantine(clock())
            val fresh = Library.seeded(clock())
            if (moved != null) {
                runCatching { store.save(fresh) }
                notice = "library.json を読めなかったため ${moved.name} に退避し、新しく作り直しました"
            } else {
                // Could not back the file up: never overwrite it, work read-only instead.
                persistenceEnabled = false
                notice = "library.json を読めず退避もできなかったため、読み取り専用で起動しました。変更は保存されません"
            }
            fresh
        }

        override fun save(library: Library) {
            if (persistenceEnabled) store.save(library)
        }
    }

    class InMemory(private var library: Library) : LibraryRepository {
        override fun load(): Library = library
        override fun save(library: Library) { this.library = library }
    }
}

/** Palette choices kept across openings of the ANSI sheet. */
data class AnsiPaletteState(
    val foreground: AnsiForeground? = AnsiForeground.PINK,
    val background: AnsiBackground? = null,
    val bold: Boolean = true,
    val underline: Boolean = false,
) {
    val style: AnsiStyle get() = AnsiStyle(foreground, background, bold, underline)
}

data class TimestampPickerState(val instant: Instant, val style: TimestampStyle = TimestampStyle.RELATIVE) {
    val unix: Long get() = instant.epochSecond
    val tag: String get() = TimestampTag.make(unix, style)
}

/** Draft rename / delete confirmations shown as dialogs. */
sealed interface PendingDialog {
    data class Rename(val id: UUID, val current: String) : PendingDialog
    data class Delete(val id: UUID, val title: String) : PendingDialog
    data class Link(val label: String, val url: String, val editing: Boolean) : PendingDialog
}

/**
 * Single source of truth for the editor screen. Plain Compose state (no Android framework types),
 * so screenshot tests and unit tests can drive it directly.
 */
class EditorController(
    val session: LibrarySession,
    val clock: () -> Instant = { Instant.now() },
    val zone: ZoneId = ZoneId.systemDefault(),
    val isDemo: Boolean = false,
    restoreActiveId: UUID? = null,
    /** Preview name / avatar storage; the default (and every demo) keeps it in memory only. */
    val profileStore: PreviewProfileStore = PreviewProfileStore.InMemory(),
) {
    constructor(
        repository: LibraryRepository,
        clock: () -> Instant = { Instant.now() },
        zone: ZoneId = ZoneId.systemDefault(),
        isDemo: Boolean = false,
        profileStore: PreviewProfileStore = PreviewProfileStore.InMemory(),
    ) : this(LibrarySession(repository), clock, zone, isDemo, null, profileStore)

    /** The process-wide library (shared with every other controller on the same [session]). */
    var library: Library
        get() = session.library
        private set(value) = session.replace(value)
    var activeId by mutableStateOf<UUID?>(null)
        private set
    var value by mutableStateOf(TextFieldValue(""))
        private set
    /** Called whenever the state worth restoring (document, mode, preview theme) changes; set by the ViewModel. */
    var uiStateListener: (() -> Unit)? = null

    private var modeState by mutableStateOf(EditorMode.SPLIT)
    var mode: EditorMode
        get() = modeState
        set(value) { modeState = value; uiStateListener?.invoke() }

    private var themeState by mutableStateOf(PreviewTheme.DARK)
    var previewTheme: PreviewTheme
        get() = themeState
        set(value) { themeState = value; uiStateListener?.invoke() }
    var limit by mutableStateOf(MessageLimit.STANDARD)
    var sheet by mutableStateOf<SheetKind?>(null)
    var dialog by mutableStateOf<PendingDialog?>(null)
    var libraryTab by mutableStateOf(LibraryTab.DRAFTS)
    var libraryQuery by mutableStateOf("")
    var ansiPalette by mutableStateOf(AnsiPaletteState())
    var timestampPicker by mutableStateOf(TimestampPickerState(clock()))
    var drawerOpen by mutableStateOf(false)

    // MARK: Preview profile state

    private val initialProfile = runCatching { profileStore.loadProfile() }.getOrDefault(PreviewProfile.DEFAULT)
    private var profileNameState by mutableStateOf(initialProfile.name)
    private var avatarPresetState by mutableStateOf(initialProfile.preset)

    /** Raw name-field value (clamped to 32 characters); the preview shows [previewDisplayName]. */
    var profileName: String
        get() = profileNameState
        set(value) {
            profileNameState = PreviewProfile.clampedInput(value)
            persistProfile()
        }

    var avatarPreset: AvatarPreset
        get() = avatarPresetState
        set(value) {
            avatarPresetState = value
            persistProfile()
        }

    /** The custom avatar (normalised 256×256), or null to draw the preset colour. */
    var avatarImage by mutableStateOf<ImageBitmap?>(
        runCatching { AvatarImages.decodePng(profileStore.loadAvatar())?.asImageBitmap() }.getOrNull(),
    )
        private set

    val previewDisplayName: String get() = PreviewProfile.normalizedName(profileNameState)
    val profileIsDefault: Boolean get() = avatarImage == null && PreviewProfile(profileNameState, avatarPresetState).isDefault

    /** One-shot user feedback ("コピーしました · N 文字"). */
    var message by mutableStateOf<String?>(null)

    val selection: EditorSelection
        get() = EditorSelection.between(value.selection.start, value.selection.end).clamped(value.text.length)

    val formattingState by derivedStateOf { FormattingEngine.state(value.text, selection) }
    val characterCount by derivedStateOf { CharacterCounter.evaluate(value.text, limit) }
    val activeEntry: LibraryEntry? get() = activeId?.let { library.item(it) }
    val title: String get() = activeEntry?.title ?: "無題の下書き"

    /** Number of selected Unicode code points (what Discord counts), 0 for a caret. */
    val selectedCount: Int
        get() {
            val sel = selection
            return if (sel.isEmpty) 0 else CharacterCounter.count(value.text.substring(sel.location, sel.end))
        }

    /** Disk writes are allowed (not demo, not read-only because of a newer schema). */
    val persistenceEnabled: Boolean get() = !isDemo && session.persistenceEnabled

    /**
     * Set right after the document changes. Until the editor is focused again, IME composing updates are stale
     * commits from the previous document and are dropped instead of being written into the new one.
     */
    private var awaitingFreshInput = false

    /** Increments on every document switch; the UI keys the text field on it so the IME session restarts. */
    var documentGeneration by mutableStateOf(0)
        private set

    init {
        message = session.consumeNotice()
        val restored = restoreActiveId?.let { library.item(it) }?.takeIf { it.kind == LibraryEntry.Kind.DRAFT }
        val firstDraft = restored ?: library.items(LibraryEntry.Kind.DRAFT).firstOrNull()
        if (firstDraft != null) open(firstDraft.id) else newDraft()
    }

    // MARK: Editing

    fun onValueChange(newValue: TextFieldValue) {
        if (awaitingFreshInput) {
            if (newValue.composition != null || newValue.text != value.text) return
            awaitingFreshInput = false
        }
        // Normalise pasted CRLF / U+2028 at the input boundary, mapping the caret through the change.
        val normalized = if (LineEndings.needsNormalization(newValue.text)) {
            val edit = LineEndings.normalize(newValue.text, EditorSelection.between(newValue.selection.start, newValue.selection.end))
            TextFieldValue(edit.text, TextRange(edit.selection.location, edit.selection.end))
        } else newValue
        val textChanged = normalized.text != value.text
        value = normalized
        if (textChanged) persistContent()
    }

    /** The editor gained focus: input from now on belongs to the current document. */
    fun onEditorFocused() {
        awaitingFreshInput = false
    }

    private fun switchDocument(id: UUID, content: String) {
        activeId = id
        value = TextFieldValue(content, TextRange(content.length))
        awaitingFreshInput = true
        documentGeneration++
        uiStateListener?.invoke()
    }

    /** Text the ANSI sheet previews: the first line of the selection, or a neutral sample. */
    val ansiSampleText: String
        get() {
            val sel = selection
            val selected = if (sel.isEmpty) "" else value.text.substring(sel.location, sel.end)
            val line = selected.lineSequence().map { it.trim() }.firstOrNull { it.isNotEmpty() } ?: return ANSI_SAMPLE
            // Truncate by grapheme cluster so emoji / surrogate pairs and ZWJ sequences are never split.
            val clusters = Graphemes.clusters(line)
            return if (clusters.size > 28) clusters.take(27).joinToString("") + "…" else line
        }

    fun setSelection(selection: EditorSelection) {
        value = value.copy(selection = TextRange(selection.location, selection.end))
    }

    fun apply(command: FormattingCommand) {
        val edit = FormattingEngine.apply(command, value.text, selection)
        value = TextFieldValue(edit.text, TextRange(edit.selection.location, edit.selection.end))
        persistContent()
    }

    fun toggle(style: InlineStyle) = apply(FormattingCommand.Inline(style))
    fun toggle(prefix: LinePrefix) = apply(FormattingCommand.Line(prefix))

    private fun persistContent() {
        val id = activeId ?: return
        library = library.updateContent(id, value.text, now())
    }

    // MARK: Sheets & dialogs

    fun openAnsiSheet() { sheet = SheetKind.ANSI }

    fun openProfileSheet() { sheet = SheetKind.PROFILE }

    private fun persistProfile() {
        runCatching { profileStore.saveProfile(PreviewProfile(profileNameState, avatarPresetState)) }
    }

    /**
     * Normalises [imageBytes] and stores the result as the avatar (blocking; call on IO).
     * Returns the decoded image to hand to [showAvatar], or null for a broken / unreadable image.
     */
    fun prepareAvatar(imageBytes: ByteArray): ImageBitmap? = storeNormalizedAvatar(AvatarImages.normalize(imageBytes))

    /** Saves an already normalised PNG (blocking; call on IO). Null or undecodable input stores nothing. */
    fun storeNormalizedAvatar(png: ByteArray?): ImageBitmap? {
        val bitmap = AvatarImages.decodePng(png) ?: return null
        runCatching { profileStore.saveAvatar(png!!) }.onFailure { return null }
        return bitmap.asImageBitmap()
    }

    /** Main-thread result of an avatar pick: shows it, or reports a broken image and keeps the old avatar. */
    fun showAvatar(image: ImageBitmap?) {
        if (image == null) {
            message = "画像を読み込めませんでした"
        } else {
            avatarImage = image
        }
    }

    fun clearAvatar() {
        runCatching { profileStore.clearAvatar() }
        avatarImage = null
    }

    fun resetProfile() {
        clearAvatar()
        profileName = PreviewProfile.DEFAULT_NAME
        avatarPreset = AvatarPreset.DEFAULT
    }

    fun applyAnsi() {
        apply(FormattingCommand.Ansi(ansiPalette.style))
        sheet = null
    }

    fun openTimestampSheet() {
        val existing = TimestampTag.enclosingTimestamp(value.text, selection)?.takeIf { it.unix in TimestampTag.SAFE_RANGE }
        timestampPicker = if (existing != null) {
            TimestampPickerState(Instant.ofEpochSecond(existing.unix), existing.style)
        } else {
            // Round "now" up to the next 5 minutes: friendlier default for event announcements.
            val now = clock().truncatedTo(ChronoUnit.MINUTES)
            val minute = now.atZone(zone).minute
            TimestampPickerState(now.plus(((5 - minute % 5) % 5).toLong(), ChronoUnit.MINUTES), timestampPicker.style)
        }
        sheet = SheetKind.TIMESTAMP
    }

    fun insertTimestamp() {
        apply(FormattingCommand.Timestamp(timestampPicker.unix, timestampPicker.style))
        sheet = null
    }

    fun openLinkDialog(clipboardText: String?) {
        val existing = formattingState.link
        dialog = if (existing != null) {
            PendingDialog.Link(existing.label, existing.url, editing = true)
        } else {
            val sel = selection
            val label = if (sel.isEmpty) "" else value.text.substring(sel.location, sel.end).trim()
            val url = clipboardText?.trim()?.takeIf { LinkFormatter.isWebUrl(it) } ?: ""
            PendingDialog.Link(label, url, editing = false)
        }
    }

    fun commitLink(label: String, url: String) {
        if (LinkFormatter.isWebUrl(url)) apply(FormattingCommand.Link(url.trim(), label.ifBlank { null }))
        dialog = null
    }

    fun unlink() {
        apply(FormattingCommand.Unlink)
        dialog = null
    }

    // MARK: Library

    fun open(id: UUID) {
        val entry = library.item(id) ?: return
        if (entry.kind == LibraryEntry.Kind.TEMPLATE) {
            createFromTemplate(id)
            return
        }
        switchDocument(id, entry.content)
    }

    fun newDraft(content: String = "", title: String = "無題の下書き") {
        val mutation = library.createDraft(title, LineEndings.normalize(content), now())
        library = mutation.library
        mutation.entry?.let { open(it.id) }
        libraryTab = LibraryTab.DRAFTS
    }

    fun newTemplate() {
        val mutation = library.createTemplate(content = value.text, now = now())
        library = mutation.library
        libraryTab = LibraryTab.TEMPLATES
    }

    fun createFromTemplate(templateId: UUID) {
        val mutation = library.createDraftFromTemplate(templateId, now())
        library = mutation.library
        mutation.entry?.let { entry -> switchDocument(entry.id, entry.content) }
        libraryTab = LibraryTab.DRAFTS
        message = "定型文から下書きを作成しました"
    }

    fun duplicate(id: UUID) {
        library = library.duplicate(id, now()).library
    }

    fun togglePinned(id: UUID) {
        library = library.togglePinned(id)
    }

    fun rename(id: UUID, title: String) {
        library = library.rename(id, title, now())
        dialog = null
    }

    fun delete(id: UUID) {
        library = library.delete(id)
        dialog = null
        if (id == activeId) {
            val next = library.items(LibraryEntry.Kind.DRAFT).firstOrNull()
            if (next != null) open(next.id) else newDraft()
        }
    }

    fun visibleEntries(): List<LibraryEntry> = library.items(libraryTab.kind, libraryQuery)

    fun count(kind: LibraryEntry.Kind): Int = library.items.count { it.kind == kind }

    /** `library.json` for Storage Access Framework export. */
    fun exportJson(): String = LibraryCodec.encode(library)

    /** Merges a `library.json` (e.g. exported from the Mac app). Returns the number of incoming entries. */
    fun importJson(json: String): Int {
        val imported = LibraryCodec.decode(json)
        library = library.merged(imported)
        activeId?.let { id -> library.item(id)?.let { if (it.content != value.text) open(id) } }
        return imported.items.size
    }

    /** Synchronous save of the shared library; the Activity calls [LibrarySession.save] on Dispatchers.IO. */
    fun save() {
        if (persistenceEnabled) session.save()
    }

    private fun now(): Instant = clock().truncatedTo(ChronoUnit.SECONDS)

    companion object {
        const val ANSI_SAMPLE = "サンプル Sample 123"

        /** Rich Japanese showcase used by `--demo` launches and the screenshot tests (never written to disk). */
        fun demo(zone: ZoneId = ZoneId.of("Asia/Tokyo")): EditorController {
            val now = DemoContent.now
            var library = Library.seeded(now.minus(3, ChronoUnit.DAYS))
            library = library.createDraft(
                "雑談チャンネルのルール案",
                "## 📌 雑談チャンネルのルール\n- 宣伝は **#宣伝** へ\n- ネタバレは ||スポイラー|| で囲む\n-# 困ったらモデレーターへ",
                now.minus(26, ChronoUnit.HOURS),
            ).library
            library = library.createDraft(
                "週報 12/7",
                "## 🛠 今週の進捗\n- ログイン不具合を修正\n- 次は `通知まわり`",
                now.minus(3, ChronoUnit.HOURS),
            ).library
            val demoDraft = library.createDraft(DemoContent.TITLE, DemoContent.text, now.minus(4, ChronoUnit.MINUTES))
            library = demoDraft.library.togglePinned(demoDraft.entry!!.id)
            val draftId = demoDraft.entry!!.id
            library = library.copy(
                items = library.items.map { if (it.id == draftId) it.copy(tags = listOf("告知", "イベント")) else it },
            )
            val controller = EditorController(LibraryRepository.InMemory(library), clock = { now }, zone = zone, isDemo = true)
            controller.open(draftId)
            controller.setSelection(DemoContent.selection)
            controller.timestampPicker = TimestampPickerState(Instant.ofEpochSecond(DemoContent.EVENT_UNIX), TimestampStyle.RELATIVE)
            return controller
        }
    }
}
