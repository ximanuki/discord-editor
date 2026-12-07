import DiscordEditorCore
@testable import DiscordEditorMCPLib
import Foundation
import Testing

@Suite("library tools")
struct LibraryToolTests {
    @Test func listNeverCreatesTheFile() {
        let url = temporaryLibraryURL()
        let server = makeServer(libraryURL: url)
        let empty = server.callTool("library_list", [:])
        #expect(!empty.isError)
        #expect(empty.payload["exists"] == false)
        #expect(empty.payload["count"] == 0)
        let starters = server.callTool("library_list", ["includeTemplatesIfNew": true, "kind": "template"])
        #expect(starters.payload["count"] == 3)
        #expect(starters.payload["persisted"] == false)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func saveListUpdateDeleteRoundTrip() throws {
        let url = temporaryLibraryURL()
        let server = makeServer(libraryURL: url)
        let saved = server.callTool("library_save", ["title": "告知の下書き", "content": "# 告知\r\n本文", "tags": ["告知", " "], "pinned": true])
        #expect(!saved.isError, "\(saved.text)")
        #expect(saved.payload["action"] == "created")
        #expect(saved.payload["createdLibraryFile"] == true)
        #expect(saved.payload["entry"]?["content"] == "# 告知\n本文")
        #expect(saved.payload["entry"]?["tags"] == ["告知"])
        // The app's three starter templates are kept when MCP creates the file first.
        #expect(saved.payload["totalItems"] == 4)
        let id = try #require(saved.payload["entry"]?["id"]?.stringValue)

        // The file is plain LibraryStore output that the app (and Android LibraryCodec) can read.
        let library = try LibraryStore(fileURL: url).load()
        #expect(library.schemaVersion == 1)
        #expect(library.item(id: UUID(uuidString: id)!)?.title == "告知の下書き")
        let raw = try String(contentsOf: url, encoding: .utf8)
        #expect(raw.contains("\"schemaVersion\" : 1"))
        #expect(raw.contains("\"updatedAt\" : \"2026-12-07T12:00:00Z\""))

        let listed = server.callTool("library_list", ["kind": "draft", "query": "告知"])
        #expect(listed.payload["count"] == 1)
        #expect(listed.payload["items"]?.arrayValue?.first?["id"] == .string(id))

        let renamed = server.callTool("library_save", ["id": .string(id), "title": "  新しい題  "])
        #expect(renamed.payload["action"] == "updated")
        #expect(renamed.payload["entry"]?["title"] == "新しい題")
        #expect(renamed.payload["entry"]?["content"] == "# 告知\n本文")
        let unchanged = server.callTool("library_save", ["id": .string(id), "title": "新しい題"])
        #expect(unchanged.payload["action"] == "unchanged")

        let deleted = server.callTool("library_delete", ["id": .string(id)])
        #expect(!deleted.isError)
        #expect(deleted.payload["totalItems"] == 3)
        #expect(server.callTool("library_delete", ["id": .string(id)]).isError)
    }

    @Test func draftFromTemplate() throws {
        let url = temporaryLibraryURL()
        let seeded = Library.seeded(now: fixedNow)
        try LibraryStore(fileURL: url).save(seeded)
        let template = try #require(seeded.items.first)
        let server = makeServer(libraryURL: url)
        let result = server.callTool("library_save", ["fromTemplateId": .string(template.id.uuidString)])
        #expect(result.payload["action"] == "createdFromTemplate")
        #expect(result.payload["entry"]?["kind"] == "draft")
        #expect(result.payload["entry"]?["content"] == .string(template.content))
        // A draft id is not a template.
        let draftID = try #require(result.payload["entry"]?["id"]?.stringValue)
        #expect(server.callTool("library_save", ["fromTemplateId": .string(draftID)]).isError)
        #expect(server.callTool("library_save", ["fromTemplateId": .string(template.id.uuidString), "kind": "template"]).response["error"]?["code"] == .int(-32602))
    }

    @Test func corruptedFileIsNeverOverwritten() throws {
        let url = temporaryLibraryURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let corrupted = Data("{\"schemaVersion\": 1, \"items\": [ broken".utf8)
        try corrupted.write(to: url)
        let server = makeServer(libraryURL: url)
        for (tool, args): (String, JSONValue) in [
            ("library_list", [:]),
            ("library_save", ["title": "x"]),
            ("library_delete", ["id": .string(UUID().uuidString)]),
        ] {
            let result = server.callTool(tool, args)
            #expect(result.isError, "\(tool)")
            #expect(result.text.contains("変更していません"), "\(tool): \(result.text)")
        }
        #expect(try Data(contentsOf: url) == corrupted)
        let siblings = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        #expect(siblings == ["library.json"])
    }

    @Test func newerSchemaVersionIsRefusedUntouched() throws {
        let url = temporaryLibraryURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let future = Data(#"{"schemaVersion": 2, "entries": {}}"#.utf8)
        try future.write(to: url)
        let server = makeServer(libraryURL: url)
        let list = server.callTool("library_list", [:])
        #expect(list.isError)
        #expect(list.text.contains("schemaVersion 2"))
        #expect(server.callTool("library_save", ["title": "x"]).isError)
        #expect(try Data(contentsOf: url) == future)
    }

    @Test func deleteOnMissingFileWritesNothing() {
        let url = temporaryLibraryURL()
        let result = makeServer(libraryURL: url).callTool("library_delete", ["id": .string(UUID().uuidString)])
        #expect(result.isError)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func savesTemplatesAndListsAllKinds() {
        let url = temporaryLibraryURL()
        let server = makeServer(libraryURL: url)
        let template = server.callTool("library_save", ["kind": "template", "title": "定型", "content": "**定型文**"])
        #expect(template.payload["entry"]?["kind"] == "template")
        let all = server.callTool("library_list", ["kind": "all"])
        #expect(all.payload["count"] == 4)
        #expect(all.payload["exists"] == true)
    }
}
