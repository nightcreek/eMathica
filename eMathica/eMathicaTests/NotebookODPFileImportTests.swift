import DocumentModel
import Foundation
import Notebook
import Testing
@testable import eMathica

private final class OfficeODPFixtureMarker: NSObject {}

struct NotebookODPFileImportTests {
    @Test func realSlidesUndoTogetherAndReopenAfterNativeTextEdit() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("幻灯片.ODP")
        try FileManager.default.copyItem(at: fixture("OfficeSlidesFixture"), to: source)
        let bytes = try Data(contentsOf: source)
        #expect(NotebookODPFileImport.accepts(source))
        #expect(!NotebookODPFileImport.accepts(root.appendingPathComponent("幻灯片.pptx")))
        #expect(!NotebookODPFileImport.pickerTypes.isEmpty)
        let original = try NotebookPage(title: "原笔记")
        let target = root.appendingPathComponent("Slides.emathica")
        let session = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Slides", pages: [original]), at: target)
        let before = await session.state()
        let receipt = try await NotebookODPFileImport.insert(at: source, into: session, basedOn: before.basis)
        let pages = receipt.state.snapshot.content.pages
        #expect(receipt.state.snapshot.revision.rawValue == before.snapshot.revision.rawValue + 1)
        #expect(pages.map(\.title) == ["原笔记", "page1", "page2"])
        #expect(pages.first == original)
        #expect(receipt.firstPageID == pages.dropFirst().first?.id)
        #expect(try Data(contentsOf: source) == bytes)
        try FileManager.default.moveItem(at: source, to: root.appendingPathComponent("Moved.odp"))
        let undone = try await session.undo(basedOn: receipt.state.basis)
        #expect(undone.snapshot.content == before.snapshot.content)
        let restored = try await session.redo(basedOn: undone.basis)
        #expect(restored.snapshot.content == receipt.state.snapshot.content)

        let second = try #require(restored.snapshot.content.pages.last)
        let textObject = try #require(second.canvas.objects.first)
        #expect(!textObject.isTextEditingLocked)
        let editedText = try textObject.replacingText(.init(paragraphs: [.init(runs: [.init(text: "修改 001")])]))
        let amendedPage = try second.replacingCanvasObject(editedText)
        let edited = try await session.commit(restored.snapshot.content.replacingPage(amendedPage), basedOn: restored.basis)
        let reopened = try await NotebookWorkspaceEditingSession.open(at: target)
        let cold = await reopened.state()
        #expect(cold.snapshot.content == edited.snapshot.content)
        let coldSlide = try #require(cold.snapshot.content.page(id: second.id))
        let rectangle = try #require(coldSlide.canvas.objects.last)
        guard case .shape(let shape) = rectangle.content else { Issue.record("Expected editable rectangle"); return }
        #expect(shape.kind == .rectangle)
        #expect(abs(rectangle.transform.x - 216) < 0.01)
        #expect(abs(rectangle.transform.y - 288) < 0.01)
    }

    @Test func unsupportedSecondSlideAndWrongPackageTypeLeaveNotebookIntact() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let wrongType = root.appendingPathComponent("Writer.odp")
        let odt = try #require(Bundle(for: OfficeODPFixtureMarker.self)
            .url(forResource: "OfficeWriterPlainFixture", withExtension: "odt"))
        try FileManager.default.copyItem(at: odt, to: wrongType)
        let session = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Original", pages: [NotebookPage(title: "Untouched")]),
            at: root.appendingPathComponent("Slides.emathica"))
        let before = await session.state()
        let unsupported = try fixture("OfficeSlidesUnsupportedFixture")
        await #expect(throws: NotebookODPFileImport.Failure.unsupportedSlides) {
            try await NotebookODPFileImport.insert(at: unsupported, into: session, basedOn: before.basis)
        }
        await #expect(throws: NotebookODPFileImport.Failure.invalidPackage) {
            try await NotebookODPFileImport.insert(at: wrongType, into: session, basedOn: before.basis)
        }
        let current = await session.state()
        #expect(current.snapshot.content == before.snapshot.content)
        #expect(current.basis == before.basis)
    }

    private func fixture(_ name: String) throws -> URL {
        try #require(Bundle(for: OfficeODPFixtureMarker.self).url(forResource: name, withExtension: "odp"))
    }
}
