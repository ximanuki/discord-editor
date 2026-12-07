import DiscordEditorCore
@testable import DiscordEditorMCPLib
import Foundation
import Testing

@MainActor
private func waitUntil(timeout: Duration = .seconds(3), _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(15))
    }
    return condition()
}

@MainActor
private final class MCPInteropHarness {
    let store: LibraryStore
    let session: LibrarySyncSession
    var library = Library()
    var selectedID: UUID?
    var activeText = ""

    init(fileURL: URL) {
        self.store = LibraryStore(fileURL: fileURL)
        self.session = LibrarySyncSession(store: store, isDemo: false, initialDiskData: nil, debounceInterval: 0.08)
    }

    @discardableResult
    func startWatching() -> Bool {
        session.startWatching { [weak self] in
            guard let self else { return }
            let snapshot = LibrarySyncSession.EditorSnapshot(
                library: self.library,
                selectedItemID: self.selectedID,
                activeContent: self.activeText
            )
            if case .applied(let outcome) = self.session.reloadIfNeeded(current: snapshot) {
                self.library = outcome.library
                self.selectedID = outcome.selectedItemID
                if outcome.activeContentChanged || outcome.selectionChanged {
                    self.activeText = outcome.activeContent
                }
            }
        }
    }

    func stopWatching() {
        session.stopWatching()
    }
}

@Suite("MCP library live auto-reload interop")
struct MCPLiveReloadInteropTests {
    @Test("Real DiscordEditorMCPLib library_save and library_delete drive live auto-reload and safe dirty merge")
    @MainActor
    func mcpSaveUpdateDirtyMergeAndDeleteInterop() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiscordEditorMCPLiveReload-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let server = makeServer(libraryURL: fileURL)
        let harness = MCPInteropHarness(fileURL: fileURL)
        #expect(harness.startWatching())
        defer { harness.stopWatching() }

        // 1) MCP library_save creates library.json from scratch (with starter templates + new draft).
        let created = server.callTool("library_save", [
            "title": "MCP からの告知案",
            "content": "# イベント告知\n**集合**: 21:00",
            "tags": ["告知"],
        ])
        #expect(!created.isError, "\(created.text)")
        let firstIDString = try #require(created.payload["entry"]?["id"]?.stringValue)
        let firstID = try #require(UUID(uuidString: firstIDString))

        let sawCreate = await waitUntil { harness.library.item(id: firstID) != nil }
        #expect(sawCreate)
        #expect(harness.selectedID == firstID)
        #expect(harness.activeText == "# イベント告知\n**集合**: 21:00")
        #expect(harness.library.items.count == 4)

        // 2) Clean editor: MCP library_save updates the selected draft's title & content.
        let updated = server.callTool("library_save", [
            "id": .string(firstIDString),
            "title": "MCP で改題した告知",
            "content": "# 改訂版\n**集合**: 21:30",
        ])
        #expect(!updated.isError, "\(updated.text)")

        let sawUpdate = await waitUntil {
            harness.library.item(id: firstID)?.title == "MCP で改題した告知"
                && harness.activeText == "# 改訂版\n**集合**: 21:30"
        }
        #expect(sawUpdate)
        #expect(harness.selectedID == firstID)

        // 3) User has an unsaved local edit while MCP adds a second draft.
        harness.activeText = "# 改訂版\n**集合**: 21:30\n（ローカル編集中）"
        harness.library.updateContent(firstID, content: harness.activeText, now: fixedNow.addingTimeInterval(30))
        harness.session.markActiveItemDirty(firstID)

        let secondCreated = server.callTool("library_save", [
            "title": "MCP 追加ドラフト 2",
            "content": "並行して追加された下書き",
        ])
        #expect(!secondCreated.isError, "\(secondCreated.text)")
        let secondIDString = try #require(secondCreated.payload["entry"]?["id"]?.stringValue)
        let secondID = try #require(UUID(uuidString: secondIDString))

        let sawMerged = await waitUntil { harness.library.item(id: secondID) != nil }
        #expect(sawMerged)
        // Local edit is untouched AND MCP's second draft is merged in memory.
        #expect(harness.activeText == "# 改訂版\n**集合**: 21:30\n（ローカル編集中）")
        #expect(harness.library.item(id: firstID)?.content == harness.activeText)
        #expect(harness.library.item(id: secondID)?.title == "MCP 追加ドラフト 2")

        // App saves the merged library -> MCP library_list must see BOTH drafts intact!
        try harness.session.save(harness.library)
        let listed = server.callTool("library_list", ["kind": "draft"])
        #expect(!listed.isError)
        #expect(listed.payload["count"] == 2)
        let disk = try harness.store.load()
        #expect(disk.item(id: firstID)?.content == "# 改訂版\n**集合**: 21:30\n（ローカル編集中）")
        #expect(disk.item(id: secondID)?.content == "並行して追加された下書き")

        // 4) Clean editor: MCP library_delete removes the currently selected draft -> clean fallback to second draft.
        let deleted = server.callTool("library_delete", ["id": .string(firstIDString)])
        #expect(!deleted.isError, "\(deleted.text)")

        let sawDelete = await waitUntil {
            harness.library.item(id: firstID) == nil && harness.selectedID == secondID
        }
        #expect(sawDelete)
        #expect(harness.activeText == "並行して追加された下書き")
    }
}
