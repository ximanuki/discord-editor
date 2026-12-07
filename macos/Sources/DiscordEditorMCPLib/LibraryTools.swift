import DiscordEditorCore
import Foundation

/// library_list / library_save / library_delete over `LibraryStore` (the same `library.json`, schemaVersion 1,
/// that the macOS app reads and writes, and that Android's `LibraryCodec` decodes).
///
/// Safety rules:
/// - `library_list` never writes, even when the file does not exist.
/// - A file that is not valid JSON, does not match the schema, or has a newer `schemaVersion` is never
///   overwritten, moved or "repaired": every tool stops with `isError: true`.
/// - Writes go through `LibraryStore.save` (temporary file + atomic rename).
extension DiscordEditorTools {
    private var store: LibraryStore { LibraryStore(fileURL: context.libraryURL) }

    /// Loads the library. `nil` means the file does not exist yet. Any other problem is a tool failure.
    func loadLibrary() throws -> Library? {
        let store = self.store
        guard store.exists else { return nil }
        let path = store.fileURL.path
        let data: Data
        do {
            data = try Data(contentsOf: store.fileURL)
        } catch {
            throw MCPToolFailure("library.json を読めません（\(path)）: \(error.localizedDescription)。ファイルは変更していません。 / Cannot read library.json; the file was not modified.")
        }
        // Check the version first so a newer schema is reported as such, not as a decoding error.
        if let root = try? JSONValue.parse(data), let version = root["schemaVersion"]?.int64Value, version > Int64(Library.currentSchemaVersion) {
            throw MCPToolFailure("library.json の schemaVersion \(version) はこのサーバー（対応: \(Library.currentSchemaVersion)）では扱えません。新しい版のアプリで作られた可能性があります。ファイルは変更していません。 / Unsupported schemaVersion \(version); the file was not modified.")
        }
        do {
            return try LibraryStore.decode(data)
        } catch LibraryError.unsupportedSchemaVersion(let version) {
            throw MCPToolFailure("library.json の schemaVersion \(version) には対応していません。ファイルは変更していません。 / Unsupported schemaVersion \(version); the file was not modified.")
        } catch {
            throw MCPToolFailure("library.json が壊れているか形式が違うため読み込めません（\(path)）。ファイルは変更していません（上書き・退避なし）。バックアップから戻すか、内容を直してください。 / library.json is corrupted or not in schemaVersion 1 format; the file was not modified. Detail: \(Self.describe(error))")
        }
    }

    /// A one-line reason for a decoding failure (no Foundation dump).
    static func describe(_ error: any Error) -> String {
        switch error {
        case DecodingError.dataCorrupted(let context):
            let underlying = (context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
            return underlying ?? context.debugDescription
        case DecodingError.keyNotFound(let key, let context):
            return "missing key '\(key.stringValue)' at \(path(context.codingPath))"
        case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context):
            return "\(context.debugDescription) at \(path(context.codingPath))"
        default:
            return String(describing: error)
        }
    }

    private static func path(_ codingPath: [any CodingKey]) -> String {
        codingPath.isEmpty ? "root" : codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
    }

    private func save(_ library: Library) throws {
        do {
            try store.save(library)
        } catch {
            throw MCPToolFailure("library.json を保存できません（\(store.fileURL.path)）: \(error.localizedDescription) / Cannot save library.json.")
        }
    }

    static func entryJSON(_ entry: LibraryEntry) -> JSONValue {
        [
            "id": .string(entry.id.uuidString),
            "kind": .string(entry.kind.rawValue),
            "title": .string(entry.title),
            "content": .string(entry.content),
            "tags": .array(entry.tags.map(JSONValue.string)),
            "pinned": .bool(entry.pinned),
            "updatedAt": .string(ISO8601DateFormatter().string(from: entry.updatedAt)),
            "characterCount": JSONValue(CharacterCounter.count(entry.content)),
        ]
    }

    // MARK: library_list

    func libraryList(_ raw: JSONValue?) throws -> JSONValue {
        let args = try ToolArguments(raw, allowed: ["kind", "query", "includeTemplatesIfNew"])
        let kind = try args.choice("kind", ["all": nil as LibraryEntry.Kind?, "draft": .draft, "template": .template]) ?? nil
        let query = try args.string("query") ?? ""
        let includeTemplates = try args.bool("includeTemplatesIfNew") ?? false

        let loaded = try loadLibrary()
        let exists = loaded != nil
        let library: Library
        let note: String
        if let loaded {
            library = loaded
            note = "all は下書き → 定型文の順。各グループ内はピン留め → 更新日時の新しい順です。"
        } else if includeTemplates {
            library = Library.seeded(now: context.now())
            note = "library.json はまだありません。アプリ初回起動時に作られる定型文 3 件を表示していますが、保存はしていません（id は仮）。library_save を呼ぶと定型文入りで作成されます。"
        } else {
            library = Library()
            note = "library.json はまだありません（ファイルは作成していません）。"
        }
        let kinds: [LibraryEntry.Kind] = kind.map { [$0] } ?? [.draft, .template]
        let items = kinds.flatMap { library.items(of: $0, matching: query) }
        return [
            "schemaVersion": JSONValue(library.schemaVersion),
            "libraryPath": .string(context.libraryURL.path),
            "exists": .bool(exists),
            "persisted": .bool(exists),
            "count": JSONValue(items.count),
            "totalItems": JSONValue(library.items.count),
            "items": .array(items.map(Self.entryJSON)),
            "note": .string(note),
        ]
    }

    // MARK: library_save

    func librarySave(_ raw: JSONValue?) throws -> JSONValue {
        let args = try ToolArguments(raw, allowed: ["id", "kind", "fromTemplateId", "title", "content", "tags", "pinned"])
        let id = try args.uuid("id")
        let templateID = try args.uuid("fromTemplateId")
        let kind = try args.choice("kind", ["draft": LibraryEntry.Kind.draft, "template": .template])
        let title = try args.string("title")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let content = try args.string("content").map(LineEndings.normalize)
        let tags = try args.stringArray("tags")?.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let pinned = try args.bool("pinned")
        if id != nil, templateID != nil { throw MCPInvalidParams("give either 'id' (update) or 'fromTemplateId' (new draft), not both") }
        if templateID != nil, kind == .template { throw MCPInvalidParams("'fromTemplateId' always creates a draft; omit kind or use \"draft\"") }

        let existing = try loadLibrary()
        let fileExisted = existing != nil
        // A missing file starts from the same starter templates the app seeds on first launch,
        // so saving from MCP first never takes the templates away from the app.
        var library = existing ?? Library.seeded(now: context.now())
        let now = context.now()
        let action: String
        var entry: LibraryEntry

        if let id {
            guard let index = library.items.firstIndex(where: { $0.id == id }) else {
                throw MCPToolFailure("id \(id.uuidString) のエントリーがありません。何も保存していません。 / No entry with that id; nothing was written.")
            }
            entry = library.items[index]
            var updated = entry
            if let title, !title.isEmpty { updated.title = title }
            if let content { updated.content = content }
            if let tags { updated.tags = tags }
            if let pinned { updated.pinned = pinned }
            if let kind { updated.kind = kind }
            if updated == entry {
                return [
                    "action": "unchanged",
                    "changed": false,
                    "schemaVersion": JSONValue(library.schemaVersion),
                    "libraryPath": .string(context.libraryURL.path),
                    "entry": Self.entryJSON(entry),
                    "totalItems": JSONValue(library.items.count),
                ]
            }
            updated.updatedAt = now
            library.items[index] = updated
            entry = updated
            action = "updated"
        } else if let templateID {
            guard let template = library.item(id: templateID), template.kind == .template else {
                throw MCPToolFailure("定型文 id \(templateID.uuidString) がありません（下書きの id は指定できません）。何も保存していません。 / No template with that id; nothing was written.")
            }
            guard var created = library.createDraft(fromTemplate: template.id, now: now) else {
                throw MCPToolFailure("定型文から下書きを作れませんでした。 / Could not create a draft from the template.")
            }
            let index = library.items.count - 1
            if let title, !title.isEmpty { created.title = title }
            if let content { created.content = content }
            if let tags { created.tags = tags }
            if let pinned { created.pinned = pinned }
            library.items[index] = created
            entry = created
            action = "createdFromTemplate"
        } else {
            let resolvedKind = kind ?? .draft
            var created = resolvedKind == .draft
                ? library.createDraft(content: content ?? "", now: now)
                : library.createTemplate(content: content ?? "", now: now)
            let index = library.items.count - 1
            if let title, !title.isEmpty { created.title = title }
            if let tags { created.tags = tags }
            if let pinned { created.pinned = pinned }
            library.items[index] = created
            entry = created
            action = "created"
        }

        try save(library)
        return [
            "action": .string(action),
            "changed": true,
            "createdLibraryFile": .bool(!fileExisted),
            "schemaVersion": JSONValue(library.schemaVersion),
            "libraryPath": .string(context.libraryURL.path),
            "entry": Self.entryJSON(entry),
            "totalItems": JSONValue(library.items.count),
        ]
    }

    // MARK: library_delete

    func libraryDelete(_ raw: JSONValue?) throws -> JSONValue {
        let args = try ToolArguments(raw, allowed: ["id"])
        guard let id = try args.uuid("id") else { throw MCPInvalidParams("missing required argument 'id' (UUID string)") }
        guard var library = try loadLibrary() else {
            throw MCPToolFailure("library.json がまだないため削除できるエントリーはありません。ファイルは作成していません。 / library.json does not exist; nothing was written.")
        }
        guard let entry = library.item(id: id) else {
            throw MCPToolFailure("id \(id.uuidString) のエントリーがありません。何も削除していません。 / No entry with that id; nothing was written.")
        }
        library.delete(id)
        try save(library)
        return [
            "deleted": Self.entryJSON(entry),
            "schemaVersion": JSONValue(library.schemaVersion),
            "libraryPath": .string(context.libraryURL.path),
            "totalItems": JSONValue(library.items.count),
        ]
    }
}
