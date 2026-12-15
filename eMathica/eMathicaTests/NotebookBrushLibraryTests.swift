import Foundation
import Notebook
import Testing
@testable import eMathica

struct NotebookBrushLibraryTests {
    @Test func keepsMultipleReusablePresetsAndDoesNotDuplicateSameTip() async throws {
        let root = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = NotebookBrushLibrary(root: root)
        #expect(try await first.list().isEmpty)
        let a = try await first.add(name: "点", style: style(32))
        let b = try await first.add(name: "实心", style: style(255))
        #expect(a.entry.id != b.entry.id)
        let reopened = NotebookBrushLibrary(root: root)
        let found = try await reopened.list()
        #expect(found == [b.entry, a.entry])
        let same = try await reopened.add(name: "同一笔尖", style: style(32))
        #expect(same.entry.id == a.entry.id)
        #expect(same.entries == found)
    }

    @Test func refusesDamagedLibraryWithoutOverwritingIt() async throws {
        let root = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("presets.json")
        let broken = Data("not a library".utf8)
        try broken.write(to: url)
        let store = NotebookBrushLibrary(root: root)
        await #expect(throws: NotebookBrushLibrary.Failure.invalidLibrary) {
            try await store.add(name: "保留旧文件", style: style(99))
        }
        await #expect(throws: NotebookBrushLibrary.Failure.invalidLibrary) {
            try await store.remove(id: UUID())
        }
        #expect(try Data(contentsOf: url) == broken)
    }

    @Test func removingOnePresetFreesCapacityAndPersistsAfterReopen() async throws {
        let root = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = NotebookBrushLibrary(root: root)
        for alpha in 1...16 { _ = try await library.add(name: "笔尖", style: style(UInt8(alpha))) }
        let original = try await library.list()
        await #expect(throws: NotebookBrushLibrary.Failure.full) {
            try await library.add(name: "尚未导入", style: style(64))
        }
        let removed = try #require(original.first)
        let remaining = try await library.remove(id: removed.id)
        #expect(remaining == Array(original.dropFirst()))
        #expect(try await library.remove(id: removed.id) == remaining)
        let reopened = NotebookBrushLibrary(root: root)
        #expect(try await reopened.list() == remaining)
        let replacement = try await reopened.add(name: "新笔尖", style: style(64))
        #expect(replacement.entries.count == 16)
        #expect(!replacement.entries.contains(removed))
    }

    private func temporaryLibrary() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    private func style(_ opacity: UInt8) throws -> NotebookCanvasStrokeStyle {
        try .init(color: NotebookCanvasColor(red: 0.2, green: 0.4, blue: 0.8), width: 4,
                  tip: NotebookBrushTip(width: 1, height: 1, spacingPercent: 50, alpha: Data([opacity])))
    }
}
