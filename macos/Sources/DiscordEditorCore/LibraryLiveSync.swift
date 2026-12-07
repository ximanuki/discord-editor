import Foundation

/// Outcome of merging an externally reloaded `library.json` into the running editor's in-memory state.
public struct LibraryReloadOutcome: Equatable, Sendable {
    public let library: Library
    public let selectedItemID: UUID?
    public let activeContent: String
    public let activeContentChanged: Bool
    public let selectionChanged: Bool
    public let libraryChanged: Bool
    public let needsSaveToPersistLocalChanges: Bool

    public init(
        library: Library,
        selectedItemID: UUID?,
        activeContent: String,
        activeContentChanged: Bool,
        selectionChanged: Bool,
        libraryChanged: Bool,
        needsSaveToPersistLocalChanges: Bool = false
    ) {
        self.library = library
        self.selectedItemID = selectedItemID
        self.activeContent = activeContent
        self.activeContentChanged = activeContentChanged
        self.selectionChanged = selectionChanged
        self.libraryChanged = libraryChanged
        self.needsSaveToPersistLocalChanges = needsSaveToPersistLocalChanges
    }
}

/// Pure, deterministic merge logic between in-memory `Library` state and externally updated `library.json`.
public enum LibraryMerger {
    /// Merges `external` into `local` without wiping unsaved local edits or in-flight IME compositions.
    ///
    /// - When `isActiveItemDirty` is `false` and no other local item mutations are pending:
    ///   external additions, updates, and deletions are applied immediately. If `selectedItemID` still
    ///   exists, it stays selected (refreshing its content/title if changed externally); if deleted,
    ///   selection falls back cleanly to the first item of the same kind, then drafts, then templates, or `nil`.
    /// - When `isActiveItemDirty` is `true` (or pending local item mutations exist):
    ///   external additions, updates, and deletions for *other* items are merged in, while protected local
    ///   items (including the dirty active item's live `localActiveContent`) and pending local deletions
    ///   are preserved so the next save writes the complete merged library without data loss.
    public static func merge(
        local: Library,
        external: Library,
        selectedItemID: UUID?,
        localActiveContent: String,
        isActiveItemDirty: Bool,
        protectedItemIDs: Set<UUID> = [],
        locallyDeletedItemIDs: Set<UUID> = []
    ) -> LibraryReloadOutcome {
        var protected = protectedItemIDs
        if isActiveItemDirty, let selectedItemID {
            protected.insert(selectedItemID)
        }
        // A protected (locally created/edited) item takes precedence over any stale delete record.
        let deleted = locallyDeletedItemIDs.subtracting(protected)

        let mergedLibrary: Library
        if protected.isEmpty && deleted.isEmpty {
            mergedLibrary = external
        } else {
            var mergedItems: [LibraryEntry] = []
            mergedItems.reserveCapacity(external.items.count + protected.count)
            var includedProtected: Set<UUID> = []

            for externalItem in external.items {
                if deleted.contains(externalItem.id) { continue }
                if protected.contains(externalItem.id), var localItem = local.item(id: externalItem.id) {
                    if isActiveItemDirty && externalItem.id == selectedItemID {
                        localItem.content = localActiveContent
                    }
                    mergedItems.append(localItem)
                    includedProtected.insert(externalItem.id)
                } else {
                    mergedItems.append(externalItem)
                }
            }

            // Preserve locally created items (or a dirty active item that was deleted externally).
            for localItem in local.items where protected.contains(localItem.id) && !includedProtected.contains(localItem.id) {
                var preserved = localItem
                if isActiveItemDirty && preserved.id == selectedItemID {
                    preserved.content = localActiveContent
                }
                mergedItems.append(preserved)
            }

            mergedLibrary = Library(schemaVersion: external.schemaVersion, items: mergedItems)
        }

        let libraryChanged = mergedLibrary != local
        let needsSave = mergedLibrary != external

        if isActiveItemDirty {
            return LibraryReloadOutcome(
                library: mergedLibrary,
                selectedItemID: selectedItemID,
                activeContent: localActiveContent,
                activeContentChanged: false,
                selectionChanged: false,
                libraryChanged: libraryChanged,
                needsSaveToPersistLocalChanges: needsSave
            )
        }

        if let selectedItemID, let item = mergedLibrary.item(id: selectedItemID) {
            let contentChanged = item.content != localActiveContent
            return LibraryReloadOutcome(
                library: mergedLibrary,
                selectedItemID: selectedItemID,
                activeContent: item.content,
                activeContentChanged: contentChanged,
                selectionChanged: false,
                libraryChanged: libraryChanged,
                needsSaveToPersistLocalChanges: needsSave
            )
        }

        let previousKind = selectedItemID.flatMap { local.item(id: $0)?.kind } ?? .draft
        let fallback = mergedLibrary.items(of: previousKind).first
            ?? mergedLibrary.items(of: .draft).first
            ?? mergedLibrary.items(of: .template).first

        if let fallback {
            return LibraryReloadOutcome(
                library: mergedLibrary,
                selectedItemID: fallback.id,
                activeContent: fallback.content,
                activeContentChanged: fallback.content != localActiveContent || selectedItemID != fallback.id,
                selectionChanged: selectedItemID != fallback.id,
                libraryChanged: libraryChanged,
                needsSaveToPersistLocalChanges: needsSave
            )
        }

        return LibraryReloadOutcome(
            library: mergedLibrary,
            selectedItemID: nil,
            activeContent: "",
            activeContentChanged: !localActiveContent.isEmpty,
            selectionChanged: selectedItemID != nil,
            libraryChanged: libraryChanged,
            needsSaveToPersistLocalChanges: needsSave
        )
    }
}

/// Coordinates live watching, SHA-256 self-write echo suppression, safe dirty-edit merging,
/// corrupt-file tolerance, and demo-mode isolation for `library.json`.
@MainActor
public final class LibrarySyncSession {
    public struct EditorSnapshot: Equatable, Sendable {
        public var library: Library
        public var selectedItemID: UUID?
        public var activeContent: String
        public var isComposing: Bool

        public init(library: Library, selectedItemID: UUID?, activeContent: String, isComposing: Bool = false) {
            self.library = library
            self.selectedItemID = selectedItemID
            self.activeContent = activeContent
            self.isComposing = isComposing
        }
    }

    public enum ReloadResult: Equatable, Sendable {
        case ignoredDemoMode
        case ignoredMissingFile
        case ignoredSelfWriteOrUnchanged
        case ignoredCorruptFile(String)
        case applied(LibraryReloadOutcome)
    }

    public let store: LibraryStore?
    public let isDemo: Bool
    public let debounceInterval: TimeInterval

    public private(set) var lastKnownDiskDigest: String?
    public private(set) var lastSelfWrittenDigest: String?
    public private(set) var lastReloadError: String?
    public private(set) var reloadApplyCount: Int = 0
    public private(set) var suppressedEchoCount: Int = 0

    public private(set) var isActiveItemDirty: Bool = false
    public private(set) var protectedItemIDs: Set<UUID> = []
    public private(set) var locallyDeletedItemIDs: Set<UUID> = []

    private var watcher: LibraryFileWatcher?

    public var isWatching: Bool { watcher?.isRunning ?? false }
    public var hasPendingLocalChanges: Bool {
        isActiveItemDirty || !protectedItemIDs.isEmpty || !locallyDeletedItemIDs.isEmpty
    }

    public init(
        store: LibraryStore?,
        isDemo: Bool = false,
        initialDiskData: Data? = nil,
        debounceInterval: TimeInterval = LibraryFileWatcher.defaultDebounceInterval
    ) {
        self.isDemo = isDemo
        // Demo mode never attaches to a real LibraryStore or filesystem watcher.
        self.store = isDemo ? nil : store
        self.debounceInterval = debounceInterval
        if !isDemo, let initialDiskData {
            self.lastKnownDiskDigest = LibraryStore.contentDigest(of: initialDiskData)
        }
    }

    /// Starts watching `library.json`. Always returns `false` in demo mode.
    @discardableResult
    public func startWatching(onExternalChange: @escaping @MainActor () -> Void) -> Bool {
        guard !isDemo, let store else { return false }
        if let watcher, watcher.isRunning { return true }
        let newWatcher = LibraryFileWatcher(fileURL: store.fileURL, debounceInterval: debounceInterval) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isWatching else { return }
                onExternalChange()
            }
        }
        watcher = newWatcher
        let started = newWatcher.start()
        if !started { watcher = nil }
        return started
    }

    /// Stops watching and closes watched file descriptors.
    public func stopWatching() {
        watcher?.stop()
        watcher = nil
    }

    // MARK: - Dirty tracking

    public func markActiveItemDirty(_ id: UUID?) {
        isActiveItemDirty = true
        if let id {
            protectedItemIDs.insert(id)
            locallyDeletedItemIDs.remove(id)
        }
    }

    public func clearActiveItemDirtyFlag() {
        isActiveItemDirty = false
    }

    public func markItemModified(_ id: UUID) {
        protectedItemIDs.insert(id)
        locallyDeletedItemIDs.remove(id)
    }

    public func markItemDeleted(_ id: UUID) {
        locallyDeletedItemIDs.insert(id)
        protectedItemIDs.remove(id)
    }

    public func clearPendingLocalChanges() {
        isActiveItemDirty = false
        protectedItemIDs.removeAll()
        locallyDeletedItemIDs.removeAll()
    }

    // MARK: - Persistence & Reload

    /// Saves `library` atomically and records its SHA-256 digest so the ensuing watcher event is suppressed.
    ///
    /// Pass `keepActiveItemDirty` when the user is still composing with an IME so dirty protection
    /// for the active item is retained across the write.
    public func save(_ library: Library, keepActiveItemDirty activeID: UUID? = nil) throws {
        guard !isDemo, let store else { return }
        let data = try LibraryStore.encode(library)
        let digest = LibraryStore.contentDigest(of: data)
        let previousSelfDigest = lastSelfWrittenDigest
        let previousDiskDigest = lastKnownDiskDigest
        lastSelfWrittenDigest = digest
        lastKnownDiskDigest = digest
        do {
            try store.saveEncodedData(data)
            clearPendingLocalChanges()
            if let activeID {
                markActiveItemDirty(activeID)
            }
            lastReloadError = nil
        } catch {
            lastSelfWrittenDigest = previousSelfDigest
            lastKnownDiskDigest = previousDiskDigest
            throw error
        }
    }

    /// Inspects `library.json` on disk and returns a safe merge outcome if the file changed externally.
    /// Never throws, never mutates or overwrites `library.json`, and tolerates transient corrupt/partial JSON.
    public func reloadIfNeeded(current: EditorSnapshot) -> ReloadResult {
        guard !isDemo, let store else { return .ignoredDemoMode }

        let data: Data
        do {
            data = try Data(contentsOf: store.fileURL)
        } catch {
            if Self.isMissingFileError(error) {
                lastKnownDiskDigest = nil
                return .ignoredMissingFile
            }
            let message = error.localizedDescription
            lastReloadError = message
            return .ignoredCorruptFile(message)
        }

        let digest = LibraryStore.contentDigest(of: data)
        if digest == lastKnownDiskDigest {
            if digest == lastSelfWrittenDigest {
                suppressedEchoCount += 1
            }
            return .ignoredSelfWriteOrUnchanged
        }

        let external: Library
        do {
            external = try LibraryStore.decode(data)
        } catch {
            let message = String(describing: error)
            lastReloadError = message
            return .ignoredCorruptFile(message)
        }

        let effectiveActiveDirty = isActiveItemDirty || current.isComposing
        let outcome = LibraryMerger.merge(
            local: current.library,
            external: external,
            selectedItemID: current.selectedItemID,
            localActiveContent: current.activeContent,
            isActiveItemDirty: effectiveActiveDirty,
            protectedItemIDs: protectedItemIDs,
            locallyDeletedItemIDs: locallyDeletedItemIDs
        )
        // If active IME composition (or dirty state) preserved local edits that now diverge from disk,
        // keep the active item marked dirty/protected so confirmation or a later unrelated external write
        // never drops or overwrites the local content.
        if effectiveActiveDirty, outcome.needsSaveToPersistLocalChanges, let activeID = outcome.selectedItemID {
            markActiveItemDirty(activeID)
        }
        lastKnownDiskDigest = digest
        lastReloadError = nil
        reloadApplyCount += 1
        return .applied(outcome)
    }

    private static func isMissingFileError(_ error: any Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileReadNoSuchFileError {
            return true
        }
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(ENOENT) {
            return true
        }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isMissingFileError(underlying)
        }
        return false
    }
}
