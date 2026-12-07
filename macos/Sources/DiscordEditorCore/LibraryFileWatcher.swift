import Darwin
import Foundation

/// Watches `library.json` for external creation, atomic replacement, in-place modification, and deletion.
///
/// Uses `DispatchSource.makeFileSystemObjectSource` on the parent directory (or the nearest existing
/// ancestor until the parent directory appears) so atomic temp-file + `rename` writes (such as
/// `Data.write(options: .atomic)` and `DiscordEditorMCP`) and initial file creation always fire.
/// Whenever `library.json` exists, a secondary file-level vnode source is also attached and re-attached
/// on inode changes so non-atomic in-place writes are observed as well.
public final class LibraryFileWatcher: @unchecked Sendable {
    public static let defaultDebounceInterval: TimeInterval = 0.2

    private static var watchEvents: DispatchSource.FileSystemEvent {
        [.write, .rename, .delete, .extend, .attrib, .link, .revoke]
    }

    private struct FileIdentity: Equatable {
        let device: dev_t
        let inode: ino_t
    }

    internal final class DescriptorStats: @unchecked Sendable {
        private let lock = NSLock()
        private var opened = 0
        private var closed = 0

        func recordOpen() {
            lock.lock()
            opened += 1
            lock.unlock()
        }

        func recordClose() {
            lock.lock()
            closed += 1
            lock.unlock()
        }

        var counts: (opened: Int, closed: Int) {
            lock.lock()
            defer { lock.unlock() }
            return (opened, closed)
        }
    }

    public let fileURL: URL
    public let parentDirectoryURL: URL
    public let debounceInterval: TimeInterval

    internal let descriptorStats = DescriptorStats()

    private let onChange: @Sendable () -> Void
    private let queue: DispatchQueue
    private let lock = NSLock()

    private var running = false
    private var generation: UInt64 = 0
    private var directorySource: (any DispatchSourceFileSystemObject)?
    private var watchedDirectoryURL: URL?
    private var fileSource: (any DispatchSourceFileSystemObject)?
    private var watchedFileIdentity: FileIdentity?
    private var pendingDebounce: DispatchWorkItem?

    public init(
        fileURL: URL,
        debounceInterval: TimeInterval = LibraryFileWatcher.defaultDebounceInterval,
        onChange: @escaping @Sendable () -> Void
    ) {
        let standardized = fileURL.standardizedFileURL
        self.fileURL = standardized
        self.parentDirectoryURL = standardized.deletingLastPathComponent()
        self.debounceInterval = max(0, debounceInterval)
        self.onChange = onChange
        self.queue = DispatchQueue(label: "local.discord-editor.library-watcher.\(UUID().uuidString)", qos: .utility)
    }

    deinit {
        stop()
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    /// Number of currently active DispatchSource file descriptors (0 when stopped).
    internal var activeSourceCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return (directorySource == nil ? 0 : 1) + (fileSource == nil ? 0 : 1)
    }

    /// Starts watching the parent directory (and target file when present). Idempotent.
    @discardableResult
    public func start() -> Bool {
        var displaced: [any DispatchSourceFileSystemObject] = []
        let started: Bool

        lock.lock()
        if running {
            started = true
        } else {
            running = true
            generation &+= 1
            let currentGeneration = generation
            displaced.append(contentsOf: refreshDirectorySourceLocked(forceReattach: true, generation: currentGeneration))
            if directorySource == nil {
                if let existingFile = fileSource {
                    displaced.append(existingFile)
                    fileSource = nil
                    watchedFileIdentity = nil
                }
                running = false
                started = false
            } else {
                displaced.append(contentsOf: refreshFileSourceLocked(forceReattach: true, generation: currentGeneration))
                started = true
            }
        }
        lock.unlock()

        for source in displaced { source.cancel() }
        return started
    }

    /// Stops watching, cancels any pending debounced callback, and closes watched file descriptors. Idempotent.
    public func stop() {
        let debounce: DispatchWorkItem?
        let dirSource: (any DispatchSourceFileSystemObject)?
        let targetFileSource: (any DispatchSourceFileSystemObject)?

        lock.lock()
        running = false
        generation &+= 1
        debounce = pendingDebounce
        pendingDebounce = nil
        dirSource = directorySource
        directorySource = nil
        watchedDirectoryURL = nil
        targetFileSource = fileSource
        fileSource = nil
        watchedFileIdentity = nil
        lock.unlock()

        debounce?.cancel()
        dirSource?.cancel()
        targetFileSource?.cancel()
    }

    // MARK: - Source lifecycle

    private func handleDirectoryEvent(flags: DispatchSource.FileSystemEvent, generation eventGeneration: UInt64) {
        var displaced: [any DispatchSourceFileSystemObject] = []

        lock.lock()
        guard running, generation == eventGeneration else {
            lock.unlock()
            return
        }
        let needsDirectoryReattach = watchedDirectoryURL != parentDirectoryURL
            || flags.contains(.delete)
            || flags.contains(.rename)
            || flags.contains(.revoke)
        if needsDirectoryReattach {
            displaced.append(contentsOf: refreshDirectorySourceLocked(forceReattach: flags.contains(.delete) || flags.contains(.rename) || flags.contains(.revoke), generation: eventGeneration))
        }
        displaced.append(contentsOf: refreshFileSourceLocked(forceReattach: false, generation: eventGeneration))
        scheduleDebouncedNotifyLocked(generation: eventGeneration)
        lock.unlock()

        for source in displaced { source.cancel() }
    }

    private func handleFileEvent(flags: DispatchSource.FileSystemEvent, generation eventGeneration: UInt64) {
        var displaced: [any DispatchSourceFileSystemObject] = []

        lock.lock()
        guard running, generation == eventGeneration else {
            lock.unlock()
            return
        }
        let inodeInvalidated = flags.contains(.delete) || flags.contains(.rename) || flags.contains(.revoke)
        if inodeInvalidated {
            displaced.append(contentsOf: refreshFileSourceLocked(forceReattach: true, generation: eventGeneration))
        }
        scheduleDebouncedNotifyLocked(generation: eventGeneration)
        lock.unlock()

        for source in displaced { source.cancel() }
    }

    private func refreshDirectorySourceLocked(forceReattach: Bool, generation currentGeneration: UInt64) -> [any DispatchSourceFileSystemObject] {
        var displaced: [any DispatchSourceFileSystemObject] = []

        if !forceReattach, directorySource != nil, watchedDirectoryURL == parentDirectoryURL {
            return displaced
        }

        if !forceReattach,
           directorySource != nil,
           let currentWatched = watchedDirectoryURL,
           let nearest = Self.nearestExistingDirectory(for: parentDirectoryURL),
           nearest == currentWatched {
            return displaced
        }

        var shouldForce = forceReattach
        var remainingAttempts = 16
        while remainingAttempts > 0 {
            remainingAttempts -= 1

            guard let opened = Self.openNearestDirectoryFD(startingAt: parentDirectoryURL) else {
                if let existing = directorySource {
                    displaced.append(existing)
                    directorySource = nil
                    watchedDirectoryURL = nil
                }
                return displaced
            }

            if !shouldForce, directorySource != nil, watchedDirectoryURL == opened.url {
                Darwin.close(opened.fd)
                return displaced
            }

            if let existing = directorySource {
                displaced.append(existing)
                directorySource = nil
                watchedDirectoryURL = nil
            }

            let fd = opened.fd
            let targetDir = opened.url
            let stats = descriptorStats
            stats.recordOpen()

            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: Self.watchEvents,
                queue: queue
            )
            source.setEventHandler { [weak self, weak source] in
                guard let self, let source else { return }
                self.handleDirectoryEvent(flags: source.data, generation: currentGeneration)
            }
            // Capture only the integer fd and stats so cancelHandler never retains `self` and always closes `fd`.
            source.setCancelHandler {
                Darwin.close(fd)
                stats.recordClose()
            }
            directorySource = source
            watchedDirectoryURL = targetDir
            source.resume()
            shouldForce = false

            // Re-check after resume: if nested child directories appeared while attaching an ancestor,
            // advance immediately so we never remain pinned to an intermediate ancestor.
            guard targetDir != parentDirectoryURL,
                  let deeper = Self.nearestExistingDirectory(for: parentDirectoryURL),
                  deeper.pathComponents.count > targetDir.pathComponents.count else {
                break
            }
        }
        return displaced
    }

    private func refreshFileSourceLocked(forceReattach: Bool, generation currentGeneration: UInt64) -> [any DispatchSourceFileSystemObject] {
        var displaced: [any DispatchSourceFileSystemObject] = []

        guard let currentIdentity = Self.fileIdentity(at: fileURL) else {
            if let existing = fileSource {
                displaced.append(existing)
                fileSource = nil
                watchedFileIdentity = nil
            }
            return displaced
        }

        if !forceReattach, fileSource != nil, watchedFileIdentity == currentIdentity {
            return displaced
        }

        if let existing = fileSource {
            displaced.append(existing)
            fileSource = nil
            watchedFileIdentity = nil
        }

        let fd = Darwin.open(fileURL.path, O_EVTONLY)
        guard fd >= 0 else { return displaced }
        let stats = descriptorStats
        stats.recordOpen()

        var fdStat = stat()
        let actualIdentity: FileIdentity
        if Darwin.fstat(fd, &fdStat) == 0 {
            actualIdentity = FileIdentity(device: fdStat.st_dev, inode: fdStat.st_ino)
        } else {
            actualIdentity = currentIdentity
        }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: Self.watchEvents,
            queue: queue
        )
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source else { return }
            self.handleFileEvent(flags: source.data, generation: currentGeneration)
        }
        source.setCancelHandler {
            Darwin.close(fd)
            stats.recordClose()
        }
        fileSource = source
        watchedFileIdentity = actualIdentity
        source.resume()
        return displaced
    }

    private func scheduleDebouncedNotifyLocked(generation currentGeneration: UInt64) {
        pendingDebounce?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            guard self.running, self.generation == currentGeneration else {
                self.lock.unlock()
                return
            }
            self.pendingDebounce = nil
            self.lock.unlock()
            self.onChange()
        }
        pendingDebounce = work
        queue.asyncAfter(deadline: .now() + debounceInterval, execute: work)
    }

    private static func fileIdentity(at url: URL) -> FileIdentity? {
        let resolvedPath = url.resolvingSymlinksInPath().path
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: resolvedPath),
              let device = attributes[.systemNumber] as? NSNumber,
              let inode = attributes[.systemFileNumber] as? NSNumber else {
            return nil
        }
        return FileIdentity(device: dev_t(device.int64Value), inode: ino_t(inode.uint64Value))
    }

    private static func openNearestDirectoryFD(startingAt directoryURL: URL) -> (url: URL, fd: Int32)? {
        var candidate = directoryURL.standardizedFileURL
        while true {
            let fd = Darwin.open(candidate.path, O_EVTONLY)
            if fd >= 0 {
                var fdStat = stat()
                if Darwin.fstat(fd, &fdStat) == 0, (fdStat.st_mode & S_IFMT) == S_IFDIR {
                    return (candidate, fd)
                }
                Darwin.close(fd)
            }
            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path { return nil }
            candidate = parent
        }
    }

    private static func nearestExistingDirectory(for directoryURL: URL) -> URL? {
        var candidate = directoryURL.standardizedFileURL
        let fileManager = FileManager.default
        while true {
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: candidate.path, isDirectory: &isDirectory), isDirectory.boolValue {
                return candidate
            }
            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path { return nil }
            candidate = parent
        }
    }
}
