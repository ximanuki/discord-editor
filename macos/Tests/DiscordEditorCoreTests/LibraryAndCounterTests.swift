import Foundation
import Testing
@testable import DiscordEditorCore

@Suite("library.json store")
struct LibraryStoreTests {
    func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("DiscordEditorTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("library.json")
    }

    let fixedDate = Date(timeIntervalSince1970: 1_796_644_800)

    @Test("Encode → decode round-trip preserves every field")
    func roundTrip() throws {
        let library = Library(items: [
            LibraryEntry(id: UUID(), kind: .draft, title: "下書き", content: "**太字**\n\u{1B}[31m赤\u{1B}[0m", tags: ["a", "b"], pinned: true, updatedAt: fixedDate),
            LibraryEntry(id: UUID(), kind: .template, title: "定型文", content: "||x||", tags: [], pinned: false, updatedAt: fixedDate.addingTimeInterval(60)),
        ])
        let data = try LibraryStore.encode(library)
        let decoded = try LibraryStore.decode(data)
        #expect(decoded == library)
    }

    @Test("JSON uses the shared cross-platform schema")
    func schemaShape() throws {
        let item = LibraryEntry(id: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!, kind: .template, title: "t", content: "c", updatedAt: fixedDate)
        let json = String(decoding: try LibraryStore.encode(Library(items: [item])), as: UTF8.self)
        #expect(json.contains("\"schemaVersion\" : 1"))
        #expect(json.contains("\"kind\" : \"template\""))
        #expect(json.contains("\"id\" : \"11111111-2222-3333-4444-555555555555\""))
        #expect(json.contains("\"updatedAt\" : \"2026-12-07T12:00:00Z\""))
        for key in ["title", "content", "tags", "pinned", "items"] { #expect(json.contains("\"\(key)\"")) }
    }

    @Test("Decodes ISO8601 dates with fractional seconds (Android interop)")
    func fractionalDates() throws {
        let json = #"{"schemaVersion":1,"items":[{"id":"11111111-2222-3333-4444-555555555555","kind":"draft","title":"t","content":"c","tags":[],"pinned":false,"updatedAt":"2026-12-07T12:00:00.250Z"}]}"#
        let library = try LibraryStore.decode(Data(json.utf8))
        #expect(library.items.first?.updatedAt.timeIntervalSince1970 == 1_796_644_800.25)
    }

    @Test("Rejects a newer schema version")
    func rejectsNewerSchema() {
        let json = #"{"schemaVersion":2,"items":[]}"#
        #expect(throws: LibraryError.unsupportedSchemaVersion(2)) { try LibraryStore.decode(Data(json.utf8)) }
    }

    @Test("Seeds three Japanese starter templates only when the file is missing")
    func seeding() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = LibraryStore(fileURL: url)
        #expect(!store.exists)
        let seeded = try store.loadOrSeed(now: fixedDate)
        #expect(store.exists)
        #expect(seeded.schemaVersion == 1)
        #expect(seeded.items.map(\.title) == ["イベント告知テンプレート", "進捗・アップデート共有", "ネタバレ注意の感想メモ"])
        #expect(seeded.items.allSatisfy { $0.kind == .template })

        // Existing file (even empty) must not be re-seeded.
        try store.save(Library(items: []))
        #expect(try store.loadOrSeed(now: fixedDate).items.isEmpty)
    }

    @Test("Save → load round-trip on disk")
    func diskRoundTrip() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = LibraryStore(fileURL: url)
        var library = Library.seeded(now: fixedDate)
        library.createDraft(title: "メモ", content: "本文", now: fixedDate)
        try store.save(library)
        #expect(try store.load() == library)
    }

    @Test("Starter templates use the promised Discord features")
    func starterContent() {
        let templates = Library.starterTemplates(now: fixedDate)
        let event = templates[0].content
        #expect(event.hasPrefix("# ") && event.contains("**") && event.contains("||") && event.contains("-# ") && event.contains("```ansi"))
        let progress = templates[1].content
        #expect(progress.hasPrefix("## ") && progress.contains("\n- ") && progress.contains("`") && progress.contains("-# "))
        let spoiler = templates[2].content
        #expect(spoiler.contains("||") && spoiler.contains("\n> "))
    }

    @Test("Library operations: draft from template, duplicate, rename, pin, delete, search")
    func operations() throws {
        var library = Library.seeded(now: fixedDate)
        let template = try #require(library.items(of: .template).first { $0.title == "進捗・アップデート共有" })
        let createdDraft = library.createDraft(fromTemplate: template.id, now: fixedDate.addingTimeInterval(10))
        let draft = try #require(createdDraft)
        #expect(draft.kind == .draft && draft.content == template.content)
        let createdCopy = library.duplicate(draft.id, now: fixedDate.addingTimeInterval(20))
        let copy = try #require(createdCopy)
        #expect(copy.title == "進捗・アップデート共有 のコピー")
        library.rename(copy.id, to: "  新しい名前  ", now: fixedDate.addingTimeInterval(30))
        #expect(library.item(id: copy.id)?.title == "新しい名前")
        library.rename(copy.id, to: "   ")
        #expect(library.item(id: copy.id)?.title == "新しい名前")
        #expect(library.items(of: .draft).first?.id == copy.id) // most recent first
        library.togglePinned(draft.id)
        #expect(library.items(of: .draft).first?.id == draft.id) // pinned first
        #expect(library.items(of: .template, matching: "ネタバレ").count == 1)
        #expect(library.items(of: .template, matching: "仕事").count == 1) // tag search
        library.updateContent(draft.id, content: "changed", now: fixedDate.addingTimeInterval(40))
        #expect(library.item(id: draft.id)?.content == "changed")
        library.delete(copy.id)
        #expect(library.item(id: copy.id) == nil)
        #expect(library.items(of: .draft).count == 1)
    }
}

@Suite("Character counter")
struct CharacterCounterTests {
    @Test("Standard limit is 2,000 and Nitro is 4,000")
    func limits() {
        #expect(MessageLimit.standard.value == 2000)
        #expect(MessageLimit.nitro.value == 4000)
    }

    @Test("Status thresholds", arguments: [
        (1800, MessageLimit.standard, CharacterLimitStatus.normal),
        (1801, .standard, .warning),
        (2000, .standard, .warning),
        (2001, .standard, .over),
        (2001, .nitro, .normal),
        (3601, .nitro, .warning),
        (4000, .nitro, .warning),
        (4001, .nitro, .over),
    ])
    func thresholds(count: Int, limit: MessageLimit, expected: CharacterLimitStatus) {
        let result = CharacterCounter.evaluate(String(repeating: "a", count: count), limit: limit)
        #expect(result.count == count)
        #expect(result.status == expected)
        #expect(result.isWithinLimit == (count <= limit.value))
    }

    @Test("Counts Unicode scalars including Japanese, emoji and raw markers")
    func counting() {
        #expect(CharacterCounter.count("こんにちは") == 5)
        #expect(CharacterCounter.count("👍") == 1)
        #expect(CharacterCounter.count("**太字**") == 6)
        #expect(CharacterCounter.count("\u{1B}[31m") == 5)
        #expect(CharacterCounter.count("") == 0)
    }

    @Test("Display formatting and remaining")
    func display() {
        let result = CharacterCounter.evaluate(String(repeating: "x", count: 1234), limit: .standard)
        #expect(result.display == "1,234 / 2,000")
        #expect(result.remaining == 766)
    }
}
