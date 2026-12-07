import Foundation
import Testing
@testable import DiscordEditorCore

private func makeTempDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("DiscordEditorLiveSyncTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@MainActor
private func waitUntil(timeout: Duration = .seconds(3), _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(15))
    }
    return condition()
}

private func waitUntilNonIsolated(timeout: Duration = .seconds(3), _ condition: @Sendable () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(15))
    }
    return condition()
}

@MainActor
private final class LiveEditorHarness {
    let store: LibraryStore
    let session: LibrarySyncSession
    var library: Library
    var selectedID: UUID?
    var activeText: String
    var isComposing = false
    var watcherCallbacks = 0

    init(
        fileURL: URL,
        initialLibrary: Library = Library(),
        selectedID: UUID? = nil,
        activeText: String = "",
        initialDiskData: Data? = nil,
        isDemo: Bool = false,
        debounceInterval: TimeInterval = 0.08
    ) {
        self.store = LibraryStore(fileURL: fileURL)
        self.session = LibrarySyncSession(
            store: store,
            isDemo: isDemo,
            initialDiskData: initialDiskData,
            debounceInterval: debounceInterval
        )
        self.library = initialLibrary
        self.selectedID = selectedID
        self.activeText = activeText
    }

    @discardableResult
    func startWatching() -> Bool {
        session.startWatching { [weak self] in
            self?.handleWatchTick()
        }
    }

    func stopWatching() {
        session.stopWatching()
    }

    func handleWatchTick() {
        watcherCallbacks += 1
        let snapshot = LibrarySyncSession.EditorSnapshot(
            library: library,
            selectedItemID: selectedID,
            activeContent: activeText,
            isComposing: isComposing
        )
        if case .applied(let outcome) = session.reloadIfNeeded(current: snapshot) {
            library = outcome.library
            selectedID = outcome.selectedItemID
            if outcome.activeContentChanged || outcome.selectionChanged {
                activeText = outcome.activeContent
            }
        }
    }
}

@Suite("library.json live auto-reload & merge")
struct LibraryLiveSyncTests {
    let fixedDate = Date(timeIntervalSince1970: 1_796_644_800)

    @Test("External creation of library.json when initially absent triggers live reload")
    @MainActor
    func externalCreationWhenInitiallyAbsent() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let harness = LiveEditorHarness(fileURL: fileURL)
        #expect(!harness.store.exists)
        #expect(harness.startWatching())
        defer { harness.stopWatching() }

        var created = Library.seeded(now: fixedDate)
        let draft = created.createDraft(title: "外部作成の下書き", content: "**新規作成**", now: fixedDate)
        try harness.store.save(created)

        let reloaded = await waitUntil { harness.library.item(id: draft.id) != nil }
        #expect(reloaded)
        #expect(harness.selectedID == draft.id)
        #expect(harness.activeText == "**新規作成**")
        #expect(harness.library.items.count == 4)
        #expect(harness.session.reloadApplyCount == 1)
    }

    @Test("External creation across multiple nested absent ancestor directories advances watch and triggers live reload")
    @MainActor
    func externalCreationWhenParentDirectoryAbsent() async throws {
        let rootDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: rootDir) }

        let fileURL = rootDir
            .appendingPathComponent("level1", isDirectory: true)
            .appendingPathComponent("level2", isDirectory: true)
            .appendingPathComponent("DiscordEditor", isDirectory: true)
            .appendingPathComponent("library.json")
        let harness = LiveEditorHarness(fileURL: fileURL)
        #expect(harness.startWatching())
        defer { harness.stopWatching() }

        var created = Library.seeded(now: fixedDate)
        let draft = created.createDraft(title: "ディレクトリごと作成", content: "初回作成", now: fixedDate)
        try harness.store.save(created)

        let reloaded = await waitUntil { harness.library.item(id: draft.id) != nil }
        #expect(reloaded)
        #expect(harness.selectedID == draft.id)
        #expect(harness.activeText == "初回作成")

        // Confirm watch advanced to the actual parent directory (not pinned on rootDir/level1)
        // by verifying a subsequent atomic update inside the leaf directory also fires cleanly.
        var updated = created
        updated.updateContent(draft.id, content: "2回目の更新", now: fixedDate.addingTimeInterval(30))
        try harness.store.save(updated)
        let sawSecondUpdate = await waitUntil { harness.activeText == "2回目の更新" }
        #expect(sawSecondUpdate)
    }

    @Test("External atomic replacement adds a new draft and updates the active draft")
    @MainActor
    func externalAtomicReplacementAddsAndUpdates() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = LibraryStore(fileURL: fileURL)
        var initial = Library.seeded(now: fixedDate)
        let activeDraft = initial.createDraft(title: "元のタイトル", content: "元の本文", now: fixedDate)
        let initialData = try store.saveReturningData(initial)

        let harness = LiveEditorHarness(
            fileURL: fileURL,
            initialLibrary: initial,
            selectedID: activeDraft.id,
            activeText: activeDraft.content,
            initialDiskData: initialData
        )
        #expect(harness.startWatching())
        defer { harness.stopWatching() }

        // Atomic external replacement: update active draft AND add a brand-new draft.
        var external = initial
        external.rename(activeDraft.id, to: "外部で更新したタイトル", now: fixedDate.addingTimeInterval(30))
        external.updateContent(activeDraft.id, content: "外部で更新した本文", now: fixedDate.addingTimeInterval(30))
        let addedDraft = external.createDraft(title: "追加された下書き", content: "新しい内容", now: fixedDate.addingTimeInterval(60))
        try store.save(external)

        let updated = await waitUntil {
            harness.library.item(id: addedDraft.id) != nil
                && harness.library.item(id: activeDraft.id)?.title == "外部で更新したタイトル"
        }
        #expect(updated)
        #expect(harness.selectedID == activeDraft.id)
        #expect(harness.activeText == "外部で更新した本文")
        #expect(harness.library.item(id: addedDraft.id)?.content == "新しい内容")
    }

    @Test("External deletion of another item and of the currently selected item falls back cleanly")
    @MainActor
    func externalDeletionAndActiveFallback() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = LibraryStore(fileURL: fileURL)
        var initial = Library.seeded(now: fixedDate)
        let olderDraft = initial.createDraft(title: "残る下書き", content: "残る本文", now: fixedDate)
        let activeDraft = initial.createDraft(title: "選択中の下書き", content: "消される本文", now: fixedDate.addingTimeInterval(10))
        let otherDraft = initial.createDraft(title: "別の下書き", content: "別本文", now: fixedDate.addingTimeInterval(5))
        let initialData = try store.saveReturningData(initial)

        let harness = LiveEditorHarness(
            fileURL: fileURL,
            initialLibrary: initial,
            selectedID: activeDraft.id,
            activeText: activeDraft.content,
            initialDiskData: initialData
        )
        #expect(harness.startWatching())
        defer { harness.stopWatching() }

        // 1) Delete a non-selected draft: active selection remains unchanged.
        var step1 = initial
        step1.delete(otherDraft.id)
        try store.save(step1)

        let step1Done = await waitUntil { harness.library.item(id: otherDraft.id) == nil }
        #expect(step1Done)
        #expect(harness.selectedID == activeDraft.id)
        #expect(harness.activeText == "消される本文")

        // 2) Delete the currently selected draft: falls back cleanly to remaining draft.
        var step2 = step1
        step2.delete(activeDraft.id)
        try store.save(step2)

        let step2Done = await waitUntil { harness.selectedID == olderDraft.id }
        #expect(step2Done)
        #expect(harness.library.item(id: activeDraft.id) == nil)
        #expect(harness.activeText == "残る本文")

        // 3) Delete everything (empty library): falls back to nil selection cleanly without crashing.
        try store.save(Library(items: []))
        let step3Done = await waitUntil { harness.library.items.isEmpty }
        #expect(step3Done)
        #expect(harness.selectedID == nil)
        #expect(harness.activeText == "")
    }

    @Test("Self-write echo suppression prevents redundant reloads and loops")
    @MainActor
    func selfWriteEchoSuppression() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = LibraryStore(fileURL: fileURL)
        var initial = Library.seeded(now: fixedDate)
        let draft = initial.createDraft(title: "下書き", content: "v1", now: fixedDate)
        let initialData = try store.saveReturningData(initial)

        let harness = LiveEditorHarness(
            fileURL: fileURL,
            initialLibrary: initial,
            selectedID: draft.id,
            activeText: "v1",
            initialDiskData: initialData
        )
        #expect(harness.startWatching())
        defer { harness.stopWatching() }

        // Save via the session itself (simulating app autosave).
        harness.activeText = "v2 (アプリ側で編集)"
        harness.library.updateContent(draft.id, content: harness.activeText, now: fixedDate.addingTimeInterval(10))
        harness.session.markActiveItemDirty(draft.id)
        try harness.session.save(harness.library)

        // Wait for the watcher callback caused by our own write to arrive and be suppressed.
        let sawCallback = await waitUntil { harness.watcherCallbacks >= 1 }
        #expect(sawCallback)
        #expect(harness.session.reloadApplyCount == 0)
        #expect(harness.session.suppressedEchoCount >= 1)

        // Confirm no reload loop occurs over an extra quiet period.
        try? await Task.sleep(for: .milliseconds(250))
        #expect(harness.session.reloadApplyCount == 0)
    }

    @Test("Dirty local edit + external addition merges cleanly and subsequent save preserves both")
    @MainActor
    func dirtyLocalEditMergesWithExternalAddition() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = LibraryStore(fileURL: fileURL)
        var initial = Library.seeded(now: fixedDate)
        let activeDraft = initial.createDraft(title: "編集中の下書き", content: "初期テキスト", now: fixedDate)
        let initialData = try store.saveReturningData(initial)

        let harness = LiveEditorHarness(
            fileURL: fileURL,
            initialLibrary: initial,
            selectedID: activeDraft.id,
            activeText: "初期テキスト",
            initialDiskData: initialData
        )
        #expect(harness.startWatching())
        defer { harness.stopWatching() }

        // User starts typing locally (not saved to disk yet!).
        harness.activeText = "ユーザーが入力途中のローカル編集"
        harness.library.updateContent(activeDraft.id, content: harness.activeText, now: fixedDate.addingTimeInterval(20))
        harness.session.markActiveItemDirty(activeDraft.id)

        // Meanwhile, an external tool adds a new draft AND also modifies the active item on disk.
        var external = initial
        external.updateContent(activeDraft.id, content: "外部からの競合変更", now: fixedDate.addingTimeInterval(15))
        let externalDraft = external.createDraft(title: "MCP が追加した下書き", content: "外部追加の本文", now: fixedDate.addingTimeInterval(25))
        try store.save(external)

        let merged = await waitUntil { harness.library.item(id: externalDraft.id) != nil }
        #expect(merged)
        // Live local edit MUST be preserved and never wiped!
        #expect(harness.selectedID == activeDraft.id)
        #expect(harness.activeText == "ユーザーが入力途中のローカル編集")
        #expect(harness.library.item(id: activeDraft.id)?.content == "ユーザーが入力途中のローカル編集")
        #expect(harness.library.item(id: externalDraft.id)?.title == "MCP が追加した下書き")

        // Now the app's debounced save fires: disk must contain BOTH the local edit AND the external addition!
        try harness.session.save(harness.library)
        let persisted = try store.load()
        #expect(persisted.item(id: activeDraft.id)?.content == "ユーザーが入力途中のローカル編集")
        #expect(persisted.item(id: externalDraft.id)?.content == "外部追加の本文")
    }

    @Test("Active IME composition preserves live local text during external updates")
    func imeComposingPreservesLocalText() {
        var local = Library.seeded(now: fixedDate)
        let active = local.createDraft(title: "日本語入力", content: "にほんごへんかんちゅう", now: fixedDate)

        var external = local
        external.updateContent(active.id, content: "外部の本文", now: fixedDate.addingTimeInterval(10))
        let added = external.createDraft(title: "別の下書き", content: "外部追加", now: fixedDate.addingTimeInterval(10))

        let outcome = LibraryMerger.merge(
            local: local,
            external: external,
            selectedItemID: active.id,
            localActiveContent: "にほんごへんかんちゅう",
            isActiveItemDirty: true
        )
        #expect(outcome.selectedItemID == active.id)
        #expect(outcome.activeContent == "にほんごへんかんちゅう")
        #expect(!outcome.activeContentChanged)
        #expect(outcome.library.item(id: active.id)?.content == "にほんごへんかんちゅう")
        #expect(outcome.library.item(id: added.id)?.content == "外部追加")
    }

    @Test("Demo mode never starts a watcher and never reads or writes disk")
    @MainActor
    func demoModeIsolation() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = LibraryStore(fileURL: fileURL)

        let session = LibrarySyncSession(store: store, isDemo: true, initialDiskData: nil, debounceInterval: 0.05)
        #expect(session.store == nil)
        #expect(!session.startWatching { Issue.record("Demo watcher must never fire") })
        #expect(!session.isWatching)

        // Saving in demo mode is a guaranteed no-op.
        let demoLibrary = Library.seeded(now: fixedDate)
        try session.save(demoLibrary)
        #expect(!store.exists)

        // Even if a real file exists on disk, demo mode ignores it completely.
        try store.save(demoLibrary)
        let snapshot = LibrarySyncSession.EditorSnapshot(library: Library(), selectedItemID: nil, activeContent: "demo")
        #expect(session.reloadIfNeeded(current: snapshot) == .ignoredDemoMode)
        #expect(session.reloadApplyCount == 0)
    }

    @Test("Malformed / partial non-atomic JSON keeps in-memory state intact and recovers on next valid write")
    @MainActor
    func malformedPartialJSONToleranceAndRecovery() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = LibraryStore(fileURL: fileURL)
        var initial = Library.seeded(now: fixedDate)
        let draft = initial.createDraft(title: "安定データ", content: "正常な本文", now: fixedDate)
        let initialData = try store.saveReturningData(initial)

        let harness = LiveEditorHarness(
            fileURL: fileURL,
            initialLibrary: initial,
            selectedID: draft.id,
            activeText: draft.content,
            initialDiskData: initialData
        )
        #expect(harness.startWatching())
        defer { harness.stopWatching() }

        // 1) Non-atomic partial JSON write directly in place.
        let partialBytes = Data("{\"schemaVersion\": 1, \"items\": [{\"id\":".utf8)
        try partialBytes.write(to: fileURL)

        let sawCorrupt = await waitUntil { harness.session.lastReloadError != nil }
        #expect(sawCorrupt)
        #expect(harness.watcherCallbacks >= 1)
        // Current in-memory state is preserved AND library.json is not overwritten.
        #expect(harness.library == initial)
        #expect(harness.activeText == "正常な本文")
        #expect(try Data(contentsOf: fileURL) == partialBytes)

        // 2) Unsupported schemaVersion is also tolerated without overwriting.
        let futureBytes = Data(#"{"schemaVersion":2,"items":[]}"#.utf8)
        try futureBytes.write(to: fileURL, options: .atomic)
        let sawFuture = await waitUntil { harness.session.lastReloadError?.contains("unsupportedSchemaVersion") == true }
        #expect(sawFuture)
        #expect(harness.library == initial)
        #expect(try Data(contentsOf: fileURL) == futureBytes)

        // 3) Next valid write recovers cleanly and clears lastReloadError.
        var recovered = initial
        recovered.updateContent(draft.id, content: "復旧後の本文", now: fixedDate.addingTimeInterval(60))
        let newDraft = recovered.createDraft(title: "復旧後追加", content: "OK", now: fixedDate.addingTimeInterval(60))
        try LibraryStore.encode(recovered).write(to: fileURL) // non-atomic valid write also works!

        let didRecover = await waitUntil {
            harness.session.lastReloadError == nil
                && harness.activeText == "復旧後の本文"
                && harness.library.item(id: newDraft.id) != nil
        }
        #expect(didRecover)
        #expect(harness.selectedID == draft.id)
    }

    @Test("External revert back to a previously self-written digest is detected and reloaded")
    @MainActor
    func externalRevertToSelfWrittenDigestIsReloaded() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = LibraryStore(fileURL: fileURL)
        var initial = Library.seeded(now: fixedDate)
        let draft = initial.createDraft(title: "下書き", content: "v1", now: fixedDate)
        let initialData = try store.saveReturningData(initial)

        let harness = LiveEditorHarness(
            fileURL: fileURL,
            initialLibrary: initial,
            selectedID: draft.id,
            activeText: "v1",
            initialDiskData: initialData
        )
        #expect(harness.startWatching())
        defer { harness.stopWatching() }

        // 1) App saves v1b (records lastSelfWrittenDigest = D_v1b).
        var selfWrittenLib = initial
        selfWrittenLib.updateContent(draft.id, content: "v1b (self)", now: fixedDate.addingTimeInterval(10))
        harness.library = selfWrittenLib
        harness.activeText = "v1b (self)"
        harness.session.markActiveItemDirty(draft.id)
        try harness.session.save(selfWrittenLib)
        let selfBytes = try Data(contentsOf: fileURL)

        let sawEcho = await waitUntil { harness.session.suppressedEchoCount >= 1 }
        #expect(sawEcho)
        #expect(harness.session.reloadApplyCount == 0)

        // 2) External writer updates to v2 -> app reloads v2.
        var externalV2 = selfWrittenLib
        externalV2.updateContent(draft.id, content: "v2 (external)", now: fixedDate.addingTimeInterval(20))
        try store.save(externalV2)
        let sawV2 = await waitUntil { harness.activeText == "v2 (external)" }
        #expect(sawV2)

        // 3) External writer reverts disk back to the exact bytes of v1b (same digest as lastSelfWrittenDigest).
        try store.saveEncodedData(selfBytes)
        let sawRevert = await waitUntil { harness.activeText == "v1b (self)" }
        #expect(sawRevert)
        #expect(harness.session.reloadApplyCount == 2)
    }

    @Test("Deleting the active item never resurrects it on concurrent external write or pre-save reload")
    @MainActor
    func deletingActiveItemNeverResurrectsOnConcurrentWrite() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = LibraryStore(fileURL: fileURL)
        var initial = Library.seeded(now: fixedDate)
        let fallbackDraft = initial.createDraft(title: "残る下書き", content: "残る本文", now: fixedDate)
        let deletedDraft = initial.createDraft(title: "削除する下書き", content: "削除対象", now: fixedDate.addingTimeInterval(10))
        let initialData = try store.saveReturningData(initial)

        let harness = LiveEditorHarness(
            fileURL: fileURL,
            initialLibrary: initial,
            selectedID: deletedDraft.id,
            activeText: deletedDraft.content,
            initialDiskData: initialData
        )

        // User deletes the active draft locally (not yet saved to disk).
        harness.library.delete(deletedDraft.id)
        harness.session.markItemDeleted(deletedDraft.id)
        harness.selectedID = nil
        harness.session.clearActiveItemDirtyFlag()
        // Activate fallback draft (mirroring EditorDocumentStore.delete -> activate).
        harness.selectedID = fallbackDraft.id
        harness.activeText = fallbackDraft.content

        // Before the 300ms save runs, an external writer adds a new draft while disk still has deletedDraft.
        var external = initial
        let mcpDraft = external.createDraft(title: "MCP 追加ドラフト", content: "外部追加", now: fixedDate.addingTimeInterval(20))
        try store.save(external)

        // Pre-save reload merges external changes without resurrecting deletedDraft.
        let snapshot = LibrarySyncSession.EditorSnapshot(
            library: harness.library,
            selectedItemID: harness.selectedID,
            activeContent: harness.activeText
        )
        guard case .applied(let outcome) = harness.session.reloadIfNeeded(current: snapshot) else {
            Issue.record("Expected reload to apply external addition")
            return
        }
        #expect(outcome.library.item(id: deletedDraft.id) == nil)
        #expect(outcome.library.item(id: mcpDraft.id)?.content == "外部追加")
        #expect(outcome.selectedItemID == fallbackDraft.id)
        #expect(outcome.needsSaveToPersistLocalChanges)

        // Save merged library -> disk has fallbackDraft + mcpDraft, and deletedDraft is gone!
        harness.library = outcome.library
        try harness.session.save(harness.library)
        let persisted = try store.load()
        #expect(persisted.item(id: deletedDraft.id) == nil)
        #expect(persisted.item(id: fallbackDraft.id)?.content == "残る本文")
        #expect(persisted.item(id: mcpDraft.id)?.content == "外部追加")
    }

    @Test("External delete-all followed by lazy draft creation preserves typed text across concurrent external writes")
    @MainActor
    func lazyDraftCreationAfterExternalDeleteAll() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = LibraryStore(fileURL: fileURL)
        var initial = Library.seeded(now: fixedDate)
        let first = initial.createDraft(title: "消える下書き", content: "old", now: fixedDate)
        let initialData = try store.saveReturningData(initial)

        let harness = LiveEditorHarness(
            fileURL: fileURL,
            initialLibrary: initial,
            selectedID: first.id,
            activeText: first.content,
            initialDiskData: initialData
        )
        #expect(harness.startWatching())
        defer { harness.stopWatching() }

        // 1) External delete-all leaves library empty and selectedID == nil.
        try store.save(Library(items: []))
        let emptied = await waitUntil { harness.library.items.isEmpty && harness.selectedID == nil }
        #expect(emptied)
        #expect(harness.activeText == "")

        // 2) User types in the empty editor (lazily creating a draft & continuing IME input).
        let lazyDraft = harness.library.createDraft(content: "あ", now: fixedDate.addingTimeInterval(30))
        harness.selectedID = lazyDraft.id
        harness.activeText = "あ"
        harness.isComposing = true
        harness.session.markActiveItemDirty(lazyDraft.id)

        // Second keystroke before save.
        harness.activeText = "あい"
        harness.library.updateContent(lazyDraft.id, content: "あい", now: fixedDate.addingTimeInterval(31))
        harness.session.markActiveItemDirty(lazyDraft.id)

        // 3) Concurrent external write adds a draft while user is still typing in lazyDraft.
        var external = Library(items: [])
        let extDraft = external.createDraft(title: "外部追加", content: "MCP", now: fixedDate.addingTimeInterval(32))
        try store.save(external)

        let merged = await waitUntil { harness.library.item(id: extDraft.id) != nil }
        #expect(merged)
        #expect(harness.selectedID == lazyDraft.id)
        #expect(harness.activeText == "あい")
        #expect(harness.library.item(id: lazyDraft.id)?.content == "あい")

        // 4) Confirm IME and save -> both drafts persist cleanly.
        harness.isComposing = false
        try harness.session.save(harness.library)
        let persisted = try store.load()
        #expect(persisted.item(id: lazyDraft.id)?.content == "あい")
        #expect(persisted.item(id: extDraft.id)?.content == "MCP")
    }

    @Test("IME composition continuing past save survives external modify/delete of active item and persists after confirmation")
    @MainActor
    func imeComposingPastSaveSurvivesExternalModifyAndDelete() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = LibraryStore(fileURL: fileURL)
        var initial = Library.seeded(now: fixedDate)
        let activeDraft = initial.createDraft(title: "変換中の下書き", content: "にほんご", now: fixedDate)
        let initialData = try store.saveReturningData(initial)

        let harness = LiveEditorHarness(
            fileURL: fileURL,
            initialLibrary: initial,
            selectedID: activeDraft.id,
            activeText: "にほんご",
            initialDiskData: initialData
        )
        harness.isComposing = true

        // Simulate a save that cleared pending local changes while IME composition is still active.
        try harness.session.save(harness.library)
        #expect(!harness.session.hasPendingLocalChanges)

        // 1) External tool modifies activeDraft AND adds another draft while isComposing is still true.
        var externalModified = initial
        externalModified.updateContent(activeDraft.id, content: "外部の上書き", now: fixedDate.addingTimeInterval(15))
        let externalDraft1 = externalModified.createDraft(title: "外部追加1", content: "ext1", now: fixedDate.addingTimeInterval(15))
        try store.save(externalModified)

        let snap1 = LibrarySyncSession.EditorSnapshot(
            library: harness.library,
            selectedItemID: harness.selectedID,
            activeContent: harness.activeText,
            isComposing: true
        )
        guard case .applied(let outcome1) = harness.session.reloadIfNeeded(current: snap1) else {
            Issue.record("Expected reload during IME composition to apply merge")
            return
        }
        harness.library = outcome1.library
        #expect(outcome1.selectedItemID == activeDraft.id)
        #expect(outcome1.activeContent == "にほんご")
        #expect(!outcome1.activeContentChanged)
        #expect(outcome1.needsSaveToPersistLocalChanges)
        #expect(harness.library.item(id: activeDraft.id)?.content == "にほんご")
        #expect(harness.library.item(id: externalDraft1.id)?.content == "ext1")
        // Critical: active item MUST now be marked dirty/protected so divergence cannot be silently lost.
        #expect(harness.session.isActiveItemDirty)
        #expect(harness.session.hasPendingLocalChanges)

        // 2) User confirms unchanged hiragana (isComposing becomes false, text stays "にほんご").
        // Before save runs, another external write DELETES activeDraft and adds externalDraft2.
        harness.isComposing = false
        var externalDeleted = externalModified
        externalDeleted.delete(activeDraft.id)
        let externalDraft2 = externalDeleted.createDraft(title: "外部追加2", content: "ext2", now: fixedDate.addingTimeInterval(30))
        try store.save(externalDeleted)

        let snap2 = LibrarySyncSession.EditorSnapshot(
            library: harness.library,
            selectedItemID: harness.selectedID,
            activeContent: harness.activeText,
            isComposing: false
        )
        guard case .applied(let outcome2) = harness.session.reloadIfNeeded(current: snap2) else {
            Issue.record("Expected reload after IME confirmation to apply merge")
            return
        }
        harness.library = outcome2.library
        // Local confirmed text is STILL protected and NOT clobbered or deleted!
        #expect(outcome2.selectedItemID == activeDraft.id)
        #expect(harness.library.item(id: activeDraft.id)?.content == "にほんご")
        #expect(harness.library.item(id: externalDraft1.id)?.content == "ext1")
        #expect(harness.library.item(id: externalDraft2.id)?.content == "ext2")
        #expect(harness.session.hasPendingLocalChanges)

        // 3) Flush/save writes the confirmed draft alongside both external additions.
        try harness.session.save(harness.library)
        let persisted = try store.load()
        #expect(persisted.item(id: activeDraft.id)?.content == "にほんご")
        #expect(persisted.item(id: externalDraft1.id)?.content == "ext1")
        #expect(persisted.item(id: externalDraft2.id)?.content == "ext2")
    }

    @Test("Burst of rapid writes is coalesced by debounce")
    @MainActor
    func burstWritesAreDebounced() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = LibraryStore(fileURL: fileURL)
        var initial = Library.seeded(now: fixedDate)
        let draft = initial.createDraft(title: "連打テスト", content: "0", now: fixedDate)
        let initialData = try store.saveReturningData(initial)

        let harness = LiveEditorHarness(
            fileURL: fileURL,
            initialLibrary: initial,
            selectedID: draft.id,
            activeText: "0",
            initialDiskData: initialData,
            debounceInterval: 0.2
        )
        #expect(harness.startWatching())
        defer { harness.stopWatching() }

        for step in 1...6 {
            var next = initial
            next.updateContent(draft.id, content: "burst-\(step)", now: fixedDate.addingTimeInterval(Double(step)))
            try store.save(next)
            try? await Task.sleep(for: .milliseconds(5))
        }

        let settled = await waitUntil { harness.activeText == "burst-6" }
        #expect(settled)
        #expect(harness.session.reloadApplyCount <= 2)
        #expect(harness.session.reloadApplyCount < 6)
    }

    @Test("Watcher closes every opened file descriptor deterministically on stop and deinit")
    func zeroFileDescriptorLeaks() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = LibraryStore(fileURL: fileURL)
        try store.save(Library.seeded(now: fixedDate))

        // 1) Explicit start/stop cycles + atomic replacements.
        let watcher = LibraryFileWatcher(fileURL: fileURL, debounceInterval: 0.05) {}
        for index in 0..<5 {
            #expect(watcher.start())
            #expect(watcher.activeSourceCount == 2)
            var lib = Library.seeded(now: fixedDate)
            lib.createDraft(title: "burst-\(index)", content: "\(index)", now: fixedDate)
            try store.save(lib)
            watcher.stop()
            #expect(watcher.activeSourceCount == 0)
        }
        let stats1 = watcher.descriptorStats
        let allClosed1 = await waitUntilNonIsolated {
            let c = stats1.counts
            return c.opened > 0 && c.opened == c.closed
        }
        #expect(allClosed1)

        // 2) Implicit cleanup via deinit without calling stop().
        let stats2: LibraryFileWatcher.DescriptorStats
        do {
            let scopedWatcher = LibraryFileWatcher(fileURL: fileURL, debounceInterval: 0.05) {}
            #expect(scopedWatcher.start())
            #expect(scopedWatcher.activeSourceCount == 2)
            stats2 = scopedWatcher.descriptorStats
        }
        let allClosed2 = await waitUntilNonIsolated {
            let c = stats2.counts
            return c.opened == 2 && c.closed == 2
        }
        #expect(allClosed2)
    }
}
