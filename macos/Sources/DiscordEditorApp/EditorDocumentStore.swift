import AppKit
import DiscordEditorCore
import Observation
import SwiftUI

/// Which editing surface a command / popover belongs to.
enum EditorSurface: Hashable, Sendable {
    case main
    case quick
}

enum SidebarTab: String, CaseIterable, Identifiable {
    case drafts
    case templates

    var id: String { rawValue }
    var label: String { self == .drafts ? "下書き" : "定型文" }
    var kind: LibraryEntry.Kind { self == .drafts ? .draft : .template }
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

/// The text view side of an editing surface, registered with the store so commands can be applied with undo support.
@MainActor
protocol EditorHandle: AnyObject {
    var isComposing: Bool { get }
    var currentText: String { get }
    var currentSelection: EditorSelection { get }
    func apply(_ edit: TextEdit, actionName: String)
    func focus()
    func discardComposition()
}

@MainActor
private final class WeakEditor {
    weak var value: (any EditorHandle)?
    init(_ value: any EditorHandle) { self.value = value }
}

private final class NotificationToken: @unchecked Sendable {
    private let token: any NSObjectProtocol
    init(_ token: any NSObjectProtocol) { self.token = token }
    deinit { NotificationCenter.default.removeObserver(token) }
}

/// Single source of truth shared by the main window and the Quick-Compose panel.
@MainActor
@Observable
final class EditorDocumentStore {
    // Document
    var text: String = ""
    var selection: EditorSelection = .caret(0)
    var library: Library
    var activeItemID: UUID?

    // UI state
    var sidebarTab: SidebarTab = .drafts
    var searchQuery = ""
    var previewTheme: PreviewTheme = .dark { didSet { defaults?.set(previewTheme.rawValue, forKey: "previewTheme") } }
    var limit: MessageLimit = .standard { didSet { defaults?.set(limit.rawValue, forKey: "messageLimit") } }
    var sidebarVisible = true
    var showCheatsheet = false
    var showANSIPalette = false
    var showLinkPopover = false
    var showSettings = false
    var showTimestampPicker = false
    var timestampDate = Date()
    var timestampStyle: TimestampStyle = .relative
    var activeSurface: EditorSurface = .main
    var toast: ToastMessage?
    var revealedSpoilers: Set<Int> = []
    var renamingItemID: UUID?
    var renameText = ""
    /// Item awaiting delete confirmation; drives the custom confirmation sheet.
    var pendingDeleteItem: LibraryEntry?

    // Popover drafts
    var ansiDraft = ANSIStyle(foreground: .red, bold: true)
    var linkLabel = ""
    var linkURL = ""
    var linkPrefilledFromClipboard = false
    var linkIsEditingExisting = false

    // Preview profile (name / avatar shown in the Discord preview header)
    /// Raw text-field value, clamped to 32 characters; the preview shows `previewDisplayName`.
    var previewAuthorName: String = PreviewProfile.defaultName {
        didSet {
            let clamped = PreviewProfile.clampedInput(previewAuthorName)
            // Assigning inside didSet does not re-trigger the observer.
            if clamped != previewAuthorName { previewAuthorName = clamped }
            defaults?.set(previewAuthorName, forKey: PreviewProfile.DefaultsKey.name)
        }
    }
    var previewAvatarPreset: AvatarPreset = .default {
        didSet { defaults?.set(previewAvatarPreset.rawValue, forKey: PreviewProfile.DefaultsKey.preset) }
    }
    var previewAvatarImage: NSImage?
    /// Bumped whenever the avatar changes so the AppKit preview redraws.
    var previewAvatarRevision = 0

    var previewDisplayName: String { PreviewProfile.normalizedName(previewAuthorName) }
    var previewProfileIsDefault: Bool {
        previewAvatarImage == nil && PreviewProfile(name: previewAuthorName, preset: previewAvatarPreset).isDefault
    }

    var hotkeyEnabled: Bool {
        didSet {
            defaults?.set(hotkeyEnabled, forKey: "globalHotkeyEnabled")
            onHotkeyPreferenceChanged?(hotkeyEnabled)
        }
    }

    let isDemo: Bool
    let now: @MainActor () -> Date

    @ObservationIgnored var onHotkeyPreferenceChanged: ((Bool) -> Void)?
    @ObservationIgnored var openMainWindow: (() -> Void)?
    @ObservationIgnored var openQuickPanel: (() -> Void)?
    @ObservationIgnored private let libraryStore: LibraryStore?
    @ObservationIgnored private let syncSession: LibrarySyncSession
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let avatarStorage: PreviewAvatarStorage
    @ObservationIgnored private var editors: [EditorSurface: WeakEditor] = [:]
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var didBecomeActiveObserver: NotificationToken?
    @ObservationIgnored var lastSaveError: String?
    @ObservationIgnored var lastReloadError: String? { syncSession.lastReloadError }

    // MARK: Init

    /// Persistent store backed by `library.json`.
    init(libraryStore: LibraryStore, defaults: UserDefaults = .standard,
         avatarStorage: PreviewAvatarStorage = PreviewAvatarStorage(directory: PreviewAvatarStorage.defaultDirectory())) {
        self.libraryStore = libraryStore
        self.defaults = defaults
        self.avatarStorage = avatarStorage
        self.isDemo = false
        self.now = { Date() }
        self.hotkeyEnabled = defaults.object(forKey: "globalHotkeyEnabled") as? Bool ?? true
        if let raw = defaults.string(forKey: "previewTheme"), let theme = PreviewTheme(rawValue: raw) { previewTheme = theme }
        if let limit = MessageLimit(rawValue: defaults.integer(forKey: "messageLimit")) { self.limit = limit }
        let profile = PreviewProfile.load(name: defaults.string(forKey: PreviewProfile.DefaultsKey.name),
                                          preset: defaults.string(forKey: PreviewProfile.DefaultsKey.preset))
        previewAuthorName = profile.name
        previewAvatarPreset = profile.preset
        previewAvatarImage = avatarStorage.load()

        var loaded: Library
        var initialDiskData: Data?
        do {
            let result = try libraryStore.loadOrSeedWithData()
            loaded = result.library
            initialDiskData = result.data
        } catch {
            // Keep the unreadable file for the user and continue with a fresh seeded library.
            let backup = libraryStore.fileURL.deletingPathExtension()
                .appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: libraryStore.fileURL, to: backup)
            loaded = Library.seeded()
            initialDiskData = try? libraryStore.saveReturningData(loaded)
        }
        self.syncSession = LibrarySyncSession(store: libraryStore, isDemo: false, initialDiskData: initialDiskData)
        library = loaded
        if let draft = loaded.items(of: .draft).first {
            activate(draft)
        } else {
            let draft = library.createDraft(title: "はじめての下書き")
            syncSession.markItemModified(draft.id)
            activate(draft)
            scheduleSave()
        }
        startWatchingLibrary()
    }

    /// In-memory demo store: never reads or writes the user's `library.json`.
    init(demo: Void) {
        self.libraryStore = nil
        self.syncSession = LibrarySyncSession(store: nil, isDemo: true)
        self.defaults = nil
        self.avatarStorage = PreviewAvatarStorage(directory: nil)
        self.isDemo = true
        self.now = { DemoContent.now }
        self.hotkeyEnabled = true
        let now = DemoContent.now
        var library = Library.seeded(now: now)
        library.createDraft(title: "雑談チャンネル用メモ", content: "今日のおすすめ：**新作パン** 🍞\n-# 駅前のお店です", now: now.addingTimeInterval(-3600 * 5))
        library.createDraft(title: "リリースノート v1.2", content: "## v1.2 の変更点\n- 検索を高速化\n- `⌘K` でリンク挿入", now: now.addingTimeInterval(-86400))
        let demo = library.createDraft(title: DemoContent.title, content: DemoContent.text, now: now)
        library.togglePinned(demo.id)
        self.library = library
        activate(demo)
        selection = DemoContent.selection
    }

    // MARK: Derived state

    var formattingState: FormattingState { FormattingEngine.state(for: text, selection: selection) }
    var characterCount: CharacterCount { CharacterCounter.evaluate(text, limit: limit) }
    var activeItem: LibraryEntry? { activeItemID.flatMap { library.item(id: $0) } }
    var visibleItems: [LibraryEntry] { library.items(of: sidebarTab.kind, matching: searchQuery) }
    var blocks: [BlockNode] { MarkdownParser.parse(text) }
    var hasSelection: Bool { !selection.isEmpty }

    // MARK: Editors

    func register(_ editor: any EditorHandle, for surface: EditorSurface) {
        editors[surface] = WeakEditor(editor)
    }

    func editor(for surface: EditorSurface) -> (any EditorHandle)? { editors[surface]?.value }

    var activeEditor: (any EditorHandle)? { editor(for: activeSurface) }

    var isComposing: Bool { activeEditor?.isComposing ?? false }
    private var isAnyEditorComposing: Bool { editors.values.contains { $0.value?.isComposing == true } }

    func editorDidChangeText(_ newText: String, selection newSelection: EditorSelection, surface: EditorSurface) {
        activeSurface = surface
        // Another surface changed the document: drop compositions elsewhere so they cannot overwrite it.
        for (other, box) in editors where other != surface { box.value?.discardComposition() }
        guard newText != text else {
            selection = newSelection
            // Confirming Japanese IME composition with unchanged text still clears marked text;
            // flush any deferred dirty changes once composition ends.
            if !isAnyEditorComposing, syncSession.hasPendingLocalChanges {
                scheduleSave()
            }
            return
        }
        text = newText
        selection = newSelection
        revealedSpoilers = []
        if let id = activeItemID {
            library.updateContent(id, content: newText, now: now())
            syncSession.markActiveItemDirty(id)
        } else if !newText.isEmpty {
            let draft = library.createDraft(content: newText, now: now())
            activeItemID = draft.id
            sidebarTab = .drafts
            syncSession.markActiveItemDirty(draft.id)
        }
        scheduleSave()
    }

    func editorDidChangeSelection(_ newSelection: EditorSelection, surface: EditorSurface) {
        activeSurface = surface
        if selection != newSelection { selection = newSelection }
        if !isAnyEditorComposing, syncSession.hasPendingLocalChanges, saveTask == nil {
            scheduleSave()
        }
    }

    // MARK: Commands

    func perform(_ command: FormattingCommand, actionName: String = "書式") {
        let editor = activeEditor
        if editor?.isComposing == true { return }
        let currentText = editor?.currentText ?? text
        let currentSelection = editor?.currentSelection ?? selection
        let edit = FormattingEngine.apply(command, to: currentText, selection: currentSelection)
        if let editor {
            editor.apply(edit, actionName: actionName)
        } else {
            editorDidChangeText(edit.text, selection: edit.selection, surface: activeSurface)
        }
    }

    func copyToClipboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        let count = CharacterCounter.count(text)
        showToast("コピーしました · \(count.formatted()) 文字")
    }

    func showToast(_ message: String) {
        toast = ToastMessage(text: message)
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1800))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.toast = nil }
        }
    }

    func toggleSidebar() { withAnimation(.easeInOut(duration: 0.18)) { sidebarVisible.toggle() } }
    func toggleCheatsheet() { withAnimation(.easeOut(duration: 0.15)) { showCheatsheet.toggle() } }

    func openANSIPalette() {
        if let style = formattingState.ansiStyle, !style.isPlain { ansiDraft = style }
        showLinkPopover = false
        showTimestampPicker = false
        showANSIPalette = true
    }

    func applyANSI() {
        showANSIPalette = false
        perform(.ansi(ansiDraft), actionName: "ANSI カラー")
        activeEditor?.focus()
    }

    func resetANSI() {
        showANSIPalette = false
        perform(.ansiReset, actionName: "ANSI リセット")
        activeEditor?.focus()
    }

    /// Prepares the link popover: existing link under the caret, else selection label + clipboard URL.
    func openLinkPopover() {
        let currentText = activeEditor?.currentText ?? text
        let currentSelection = activeEditor?.currentSelection ?? selection
        linkPrefilledFromClipboard = false
        if let existing = LinkFormatter.link(in: currentText, selection: currentSelection) {
            linkLabel = existing.label
            linkURL = existing.url
            linkIsEditingExisting = true
        } else {
            let ns = currentText as NSString
            linkLabel = ns.substring(with: currentSelection.clamped(toLength: ns.length).nsRange)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            linkIsEditingExisting = false
            if let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
               LinkFormatter.isWebURL(clip) {
                linkURL = clip
                linkPrefilledFromClipboard = true
            } else {
                linkURL = "https://"
            }
        }
        showANSIPalette = false
        showTimestampPicker = false
        showLinkPopover = true
    }

    func applyLink() {
        guard LinkFormatter.isWebURL(linkURL) else { return }
        showLinkPopover = false
        let label = linkLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        perform(.link(url: linkURL, label: label.isEmpty ? nil : label), actionName: "リンク")
        activeEditor?.focus()
    }

    func removeLink() {
        showLinkPopover = false
        perform(.unlink, actionName: "リンク解除")
        activeEditor?.focus()
    }

    func openTimestampPicker() {
        let current = activeEditor?.currentText ?? text
        let sel = activeEditor?.currentSelection ?? selection
        // Editing an existing tag pre-fills its date & style.
        if let range = TimestampTag.enclosingTag(in: current, selection: sel),
           case .timestamp(let unix, let style)? = MarkdownParser.parseInline((current as NSString).substring(with: range)).first {
            timestampDate = Date(timeIntervalSince1970: TimeInterval(unix))
            timestampStyle = style
        } else {
            timestampDate = now()
        }
        showLinkPopover = false
        showANSIPalette = false
        showTimestampPicker = true
    }

    func insertTimestamp() {
        showTimestampPicker = false
        perform(.timestamp(unix: Int64(timestampDate.timeIntervalSince1970.rounded(.down)), style: timestampStyle), actionName: "日時スタンプ")
        activeEditor?.focus()
    }

    func toggleSpoiler(_ id: Int) {
        if revealedSpoilers.contains(id) { revealedSpoilers.remove(id) } else { revealedSpoilers.insert(id) }
    }

    // MARK: Preview profile

    /// Opens the settings popover (from the preview avatar / name).
    func openProfileSettings() {
        showLinkPopover = false
        showANSIPalette = false
        showTimestampPicker = false
        showSettings = true
    }

    /// Shows an open panel for images and applies the chosen one.
    func choosePreviewAvatar() {
        let panel = NSOpenPanel()
        panel.title = "プレビューのアイコン画像を選択"
        panel.prompt = "選択"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setPreviewAvatar(from: url)
    }

    /// Normalises and stores an image file; unreadable files leave the current avatar untouched.
    @discardableResult
    func setPreviewAvatar(from url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            showToast("画像を読み込めませんでした")
            return false
        }
        return setPreviewAvatar(data: data)
    }

    @discardableResult
    func setPreviewAvatar(data: Data) -> Bool {
        guard let png = PreviewAvatarStorage.normalizedPNG(from: data), let image = NSImage(data: png) else {
            showToast("画像を読み込めませんでした")
            return false
        }
        do {
            try avatarStorage.save(png)
            defaults?.set(true, forKey: PreviewProfile.DefaultsKey.hasImage)
        } catch {
            showToast("画像を保存できませんでした")
        }
        previewAvatarImage = image
        previewAvatarRevision += 1
        return true
    }

    func clearPreviewAvatar() {
        avatarStorage.remove()
        defaults?.set(false, forKey: PreviewProfile.DefaultsKey.hasImage)
        previewAvatarImage = nil
        previewAvatarRevision += 1
    }

    func resetPreviewProfile() {
        clearPreviewAvatar()
        previewAuthorName = PreviewProfile.defaultName
        previewAvatarPreset = .default
    }

    // MARK: Library

    func activate(_ item: LibraryEntry) {
        // Never let an in-flight IME composition from the previous document commit into the next one.
        for editor in editors.values.compactMap(\.value) { editor.discardComposition() }
        flushPendingContent()
        syncSession.clearActiveItemDirtyFlag()
        activeItemID = item.id
        text = item.content
        selection = .caret((item.content as NSString).length)
        revealedSpoilers = []
        sidebarTab = item.kind == .draft ? .drafts : .templates
    }

    func open(_ id: UUID) {
        guard id != activeItemID, let item = library.item(id: id) else { return }
        activate(item)
    }

    func createNewItem() {
        let item: LibraryEntry
        if sidebarTab == .templates {
            item = library.createTemplate(now: now())
        } else {
            item = library.createDraft(now: now())
        }
        syncSession.markItemModified(item.id)
        searchQuery = ""
        activate(item)
        scheduleSave()
        activeEditor?.focus()
    }

    func createDraft(fromTemplate id: UUID) {
        guard let draft = library.createDraft(fromTemplate: id, now: now()) else { return }
        syncSession.markItemModified(draft.id)
        searchQuery = ""
        activate(draft)
        scheduleSave()
        showToast("定型文から下書きを作成しました")
    }

    func duplicate(_ id: UUID) {
        guard let copy = library.duplicate(id, now: now()) else { return }
        syncSession.markItemModified(copy.id)
        activate(copy)
        scheduleSave()
    }

    func beginRename(_ id: UUID) {
        renameText = library.item(id: id)?.title ?? ""
        renamingItemID = id
    }

    func commitRename() {
        if let id = renamingItemID {
            let previousTitle = library.item(id: id)?.title
            library.rename(id, to: renameText, now: now())
            if library.item(id: id)?.title != previousTitle {
                syncSession.markItemModified(id)
                scheduleSave()
            }
        }
        renamingItemID = nil
    }

    func togglePinned(_ id: UUID) {
        guard library.item(id: id) != nil else { return }
        library.togglePinned(id)
        syncSession.markItemModified(id)
        scheduleSave()
    }

    func requestDelete(_ id: UUID) {
        pendingDeleteItem = library.item(id: id)
    }

    func confirmDelete() {
        guard let item = pendingDeleteItem else { return }
        pendingDeleteItem = nil
        delete(item.id)
    }

    func cancelDelete() {
        pendingDeleteItem = nil
    }

    func delete(_ id: UUID) {
        let kind = library.item(id: id)?.kind
        library.delete(id)
        syncSession.markItemDeleted(id)
        if id == activeItemID {
            activeItemID = nil
            syncSession.clearActiveItemDirtyFlag()
            if let next = library.items(of: kind ?? .draft).first ?? library.items(of: .draft).first {
                activate(next)
            } else {
                let draft = library.createDraft(now: now())
                syncSession.markItemModified(draft.id)
                activate(draft)
            }
        }
        scheduleSave()
    }

    // MARK: Live Reload

    func startWatchingLibrary() {
        guard !isDemo else { return }
        syncSession.startWatching { [weak self] in
            self?.reloadFromDiskIfNeeded()
        }
        if didBecomeActiveObserver == nil {
            let observer = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    _ = self?.reloadFromDiskIfNeeded()
                }
            }
            didBecomeActiveObserver = NotificationToken(observer)
        }
    }

    func stopWatchingLibrary() {
        syncSession.stopWatching()
        didBecomeActiveObserver = nil
    }

    @discardableResult
    func reloadFromDiskIfNeeded(scheduleSaveIfDiverged: Bool = true) -> Bool {
        guard !isDemo else { return false }
        let previousActiveKind = activeItem?.kind
        let snapshot = LibrarySyncSession.EditorSnapshot(
            library: library,
            selectedItemID: activeItemID,
            activeContent: text,
            isComposing: isAnyEditorComposing
        )
        guard case .applied(let outcome) = syncSession.reloadIfNeeded(current: snapshot) else {
            return false
        }
        applyExternalReload(outcome, previousActiveKind: previousActiveKind, scheduleSaveIfDiverged: scheduleSaveIfDiverged)
        return true
    }

    private func applyExternalReload(_ outcome: LibraryReloadOutcome, previousActiveKind: LibraryEntry.Kind?, scheduleSaveIfDiverged: Bool) {
        if outcome.libraryChanged {
            library = outcome.library
        }
        if outcome.selectionChanged {
            for editor in editors.values.compactMap(\.value) { editor.discardComposition() }
            activeItemID = outcome.selectedItemID
            text = outcome.activeContent
            selection = .caret((outcome.activeContent as NSString).length)
            revealedSpoilers = []
            if let nextID = outcome.selectedItemID, let nextItem = outcome.library.item(id: nextID) {
                sidebarTab = nextItem.kind == .draft ? .drafts : .templates
            }
        } else {
            if outcome.activeContentChanged {
                text = outcome.activeContent
                selection = selection.clamped(toLength: (outcome.activeContent as NSString).length)
                revealedSpoilers = []
            }
            if let activeID = outcome.selectedItemID,
               let newKind = outcome.library.item(id: activeID)?.kind,
               let previousActiveKind,
               newKind != previousActiveKind {
                sidebarTab = newKind == .draft ? .drafts : .templates
            }
        }
        if let pending = pendingDeleteItem {
            pendingDeleteItem = outcome.library.item(id: pending.id)
        }
        if let renamingID = renamingItemID, outcome.library.item(id: renamingID) == nil {
            renamingItemID = nil
        }
        if scheduleSaveIfDiverged, outcome.needsSaveToPersistLocalChanges, !isAnyEditorComposing {
            scheduleSave()
        }
    }

    // MARK: Persistence

    private func flushPendingContent() {
        if let id = activeItemID, let item = library.item(id: id), item.content != text {
            library.updateContent(id, content: text, now: now())
            syncSession.markItemModified(id)
        }
    }

    func scheduleSave() {
        guard !isDemo, libraryStore != nil else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.saveNow(isFlush: false)
        }
    }

    /// Writes immediately (app termination / window close) only when there are pending local changes.
    func flushSave() {
        let hadScheduledSave = (saveTask != nil)
        saveTask?.cancel()
        saveTask = nil
        flushPendingContent()
        guard hadScheduledSave || syncSession.hasPendingLocalChanges else { return }
        saveNow(isFlush: true)
    }

    private func saveNow(isFlush: Bool) {
        guard !isDemo, libraryStore != nil else { return }
        saveTask = nil
        // Defer background autosave while IME is actively composing so dirty protection is never cleared mid-conversion.
        if !isFlush, isAnyEditorComposing {
            if let id = activeItemID {
                syncSession.markActiveItemDirty(id)
            }
            return
        }
        // Merge any external additions/updates written faster than the watcher debounce before saving.
        _ = reloadFromDiskIfNeeded(scheduleSaveIfDiverged: false)
        do {
            try syncSession.save(library, keepActiveItemDirty: isAnyEditorComposing ? activeItemID : nil)
            lastSaveError = nil
        } catch {
            lastSaveError = error.localizedDescription
        }
    }
}
