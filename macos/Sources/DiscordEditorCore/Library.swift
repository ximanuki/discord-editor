import CryptoKit
import Foundation

/// A persisted draft or reusable template (shared schema with the Android app).
public struct LibraryEntry: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case draft
        case template
    }

    public var id: UUID
    public var kind: Kind
    public var title: String
    public var content: String
    public var tags: [String]
    public var pinned: Bool
    public var updatedAt: Date

    public init(id: UUID = UUID(), kind: Kind, title: String, content: String, tags: [String] = [], pinned: Bool = false, updatedAt: Date = Date()) {
        self.id = id
        self.kind = kind
        self.title = title
        self.content = content
        self.tags = tags
        self.pinned = pinned
        self.updatedAt = updatedAt
    }
}

/// The root of `library.json`.
public struct Library: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var items: [LibraryEntry]

    public init(schemaVersion: Int = Library.currentSchemaVersion, items: [LibraryEntry] = []) {
        self.schemaVersion = schemaVersion
        self.items = items
    }

    // MARK: Queries

    /// Items of one kind filtered by a case-insensitive query over title, content and tags.
    /// Pinned items first, then most recently updated.
    public func items(of kind: LibraryEntry.Kind, matching query: String = "") -> [LibraryEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items
            .filter { $0.kind == kind }
            .filter { item in
                guard !needle.isEmpty else { return true }
                return item.title.lowercased().contains(needle)
                    || item.content.lowercased().contains(needle)
                    || item.tags.contains { $0.lowercased().contains(needle) }
            }
            .sorted { lhs, rhs in
                if lhs.pinned != rhs.pinned { return lhs.pinned }
                if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
                return lhs.title < rhs.title
            }
    }

    public func item(id: UUID) -> LibraryEntry? { items.first { $0.id == id } }

    // MARK: Mutations

    @discardableResult
    public mutating func createDraft(title: String = "無題の下書き", content: String = "", now: Date = Date()) -> LibraryEntry {
        let item = LibraryEntry(kind: .draft, title: title, content: content, updatedAt: now)
        items.append(item)
        return item
    }

    @discardableResult
    public mutating func createTemplate(title: String = "新しい定型文", content: String = "", now: Date = Date()) -> LibraryEntry {
        let item = LibraryEntry(kind: .template, title: title, content: content, updatedAt: now)
        items.append(item)
        return item
    }

    /// Creates a new draft whose content is copied from the template.
    @discardableResult
    public mutating func createDraft(fromTemplate templateID: UUID, now: Date = Date()) -> LibraryEntry? {
        guard let template = item(id: templateID) else { return nil }
        let item = LibraryEntry(kind: .draft, title: template.title, content: template.content, tags: template.tags, updatedAt: now)
        items.append(item)
        return item
    }

    @discardableResult
    public mutating func duplicate(_ id: UUID, now: Date = Date()) -> LibraryEntry? {
        guard let source = item(id: id) else { return nil }
        let copy = LibraryEntry(kind: source.kind, title: source.title + " のコピー", content: source.content, tags: source.tags, pinned: false, updatedAt: now)
        items.append(copy)
        return copy
    }

    public mutating func rename(_ id: UUID, to title: String, now: Date = Date()) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = items.firstIndex(where: { $0.id == id }), items[index].title != trimmed else { return }
        items[index].title = trimmed
        items[index].updatedAt = now
    }

    public mutating func updateContent(_ id: UUID, content: String, now: Date = Date()) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].content != content else { return }
        items[index].content = content
        items[index].updatedAt = now
    }

    public mutating func togglePinned(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].pinned.toggle()
    }

    public mutating func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    // MARK: Seed

    /// Three natural Japanese starter templates.
    public static func starterTemplates(now: Date = Date()) -> [LibraryEntry] {
        let esc = "\u{1B}"
        let event = """
        # 📣 イベント告知：〇〇もくもく会
        **日時：** <t:1797076800:F>（<t:1797076800:R>）
        **場所：** #ボイスチャンネル-1
        参加表明はこのメッセージに ✅ でリアクションしてください！
        ```ansi
        \(esc)[1;33m持ち物\(esc)[0m  作業したいもの・飲み物
        \(esc)[1;32m参加費\(esc)[0m  無料
        ```
        当日のお楽しみ企画：||サプライズゲスト登場予定||
        -# 途中参加・途中退出も歓迎です。質問はスレッドでどうぞ。
        """
        let progress = """
        ## 🛠 進捗共有（12/7）
        - ログイン画面の不具合を修正（`auth/session.swift`）
        - 設定画面のデザインを更新
        - 次は **通知まわり** に着手します
        > 困っていること：テスト環境の `DATABASE_URL` が古いかもしれません
        -# 詳細は担当スレッドにまとめています
        """
        let spoiler = """
        ### 🎬 ネタバレ注意の感想メモ
        > 観た作品：〇〇〇（第3話まで）
        正直、||ラストで主人公が裏切る展開|| は予想外でした……！
        お気に入りのシーン：||屋上での会話||
        *未視聴の方はスポイラーを開かないでね*
        """
        return [
            LibraryEntry(kind: .template, title: "イベント告知テンプレート", content: event, tags: ["告知", "イベント"], pinned: true, updatedAt: now),
            LibraryEntry(kind: .template, title: "進捗・アップデート共有", content: progress, tags: ["進捗", "仕事"], updatedAt: now),
            LibraryEntry(kind: .template, title: "ネタバレ注意の感想メモ", content: spoiler, tags: ["感想", "ネタバレ"], updatedAt: now),
        ]
    }

    public static func seeded(now: Date = Date()) -> Library {
        Library(items: starterTemplates(now: now))
    }
}

public enum LibraryError: Error, Equatable {
    case unsupportedSchemaVersion(Int)
}

/// Reads and writes `library.json` atomically.
public struct LibraryStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// `~/Library/Application Support/DiscordEditor/library.json`
    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("DiscordEditor", isDirectory: true).appendingPathComponent("library.json")
    }

    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            let plain = ISO8601DateFormatter()
            if let date = plain.date(from: string) { return date }
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: string) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date: \(string)")
        }
        return decoder
    }

    public static func encode(_ library: Library) throws -> Data {
        try makeEncoder().encode(library)
    }

    public static func decode(_ data: Data) throws -> Library {
        var library = try makeDecoder().decode(Library.self, from: data)
        for index in library.items.indices {
            library.items[index].content = LineEndings.normalize(library.items[index].content)
        }
        guard library.schemaVersion <= Library.currentSchemaVersion else {
            throw LibraryError.unsupportedSchemaVersion(library.schemaVersion)
        }
        return library
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: fileURL.path) }

    /// Computes a deterministic SHA-256 hex digest of raw `library.json` bytes.
    public static func contentDigest(of data: Data) -> String {
        SHA256.hash(data: data).map { byte in
            let hex = String(byte, radix: 16)
            return hex.count == 1 ? "0" + hex : hex
        }.joined()
    }

    public func loadWithData() throws -> (library: Library, data: Data) {
        let data = try Data(contentsOf: fileURL)
        return (try Self.decode(data), data)
    }

    public func load() throws -> Library {
        try loadWithData().library
    }

    /// Loads the library and raw bytes, seeding the starter templates only when the file does not exist yet.
    public func loadOrSeedWithData(now: Date = Date()) throws -> (library: Library, data: Data) {
        if exists { return try loadWithData() }
        let library = Library.seeded(now: now)
        let data = try saveReturningData(library)
        return (library, data)
    }

    /// Loads the library, seeding the starter templates only when the file does not exist yet.
    public func loadOrSeed(now: Date = Date()) throws -> Library {
        try loadOrSeedWithData(now: now).library
    }

    public func saveEncodedData(_ data: Data) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    @discardableResult
    public func saveReturningData(_ library: Library) throws -> Data {
        let data = try Self.encode(library)
        try saveEncodedData(data)
        return data
    }

    public func save(_ library: Library) throws {
        _ = try saveReturningData(library)
    }
}
