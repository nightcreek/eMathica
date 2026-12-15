import DocumentModel
import DocumentRuntime
import Foundation
import Notebook
import Testing
@testable import eMathica

private final class NotebookODTTestBundleMarker: NSObject {}

struct NotebookODTFileImportTests {
    @Test func actualWriterODTFileImportsAndSavesNativeText() async throws {
        let fixture = try #require(Bundle(for: NotebookODTTestBundleMarker.self)
            .url(forResource: "OfficeWriterPlainFixture", withExtension: "odt"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("中文.ODT")
        try FileManager.default.copyItem(at: fixture, to: source)
        let raw = try Data(contentsOf: source)
        #expect(NotebookODTFileImport.accepts(source))
        #expect(!NotebookODTFileImport.accepts(folder.appendingPathComponent("同名.docx")))
        #expect(!NotebookODTFileImport.pickerTypes.isEmpty)
        let page = try NotebookPage(title: "Office")
        let archive = folder.appendingPathComponent("Notebook.emathica")
        let session = try await NotebookWorkspaceEditingSession.create(NotebookWorkspace(title: "Writer", pages: [page]), at: archive)
        let initial = await session.state()
        let transform = try NotebookCanvasTransform(x: 2, y: 2, width: 400, height: 210)
        let inserted = try await NotebookODTFileImport.insert(at: source, into: session, pageID: page.id,
            transform: transform, zIndex: 0, basedOn: initial.basis)
        let object = try #require(inserted.snapshot.content.page(id: page.id)?.canvas.objects.first)
        #expect(NotebookPreviewPlacement.text(in: object) == "Notebook正文甲 001\n \nNotebook正文乙")
        let amended = try NotebookPreviewPlacement.editingText([object.id: "已编辑 002"], on: page.id, in: inserted.snapshot.content)
        _ = try await session.commit(amended, basedOn: inserted.basis)
        #expect(try Data(contentsOf: source) == raw)
        try FileManager.default.moveItem(at: source, to: folder.appendingPathComponent("Moved.odt"))
        let cold = try await NotebookWorkspaceEditingSession.open(at: archive)
        let state = await cold.state()
        let reopened = try #require(state.snapshot.content.page(id: page.id)?.canvas.object(id: object.id))
        #expect(NotebookPreviewPlacement.text(in: reopened) == "已编辑 002")
    }

    @Test func explicitWhitespaceAroundNativeFormulaSurvivesColdReopen() async throws {
        let input = try #require(Bundle(for: NotebookODTTestBundleMarker.self)
            .url(forResource: "OfficeWriterWhitespaceFixture", withExtension: "odt"))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("Notebook.emathica")
        let page = try NotebookPage(title: "Writer")
        let session = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Writer", pages: [page]), at: target)
        let before = await session.state()
        let transform = try NotebookCanvasTransform(x: 2, y: 2, width: 400, height: 210)
        _ = try await NotebookODTFileImport.insert(at: input, into: session, pageID: page.id,
            transform: transform, zIndex: 0, basedOn: before.basis)
        let reopened = try await NotebookWorkspaceEditingSession.open(at: target)
        let restored = await reopened.state()
        let box = try #require(restored.snapshot.content.page(id: page.id)?.canvas.objects.first)
        #expect(NotebookPreviewPlacement.textSegment(0, in: box)?.hasSuffix("Before   ") == true)
        #expect(NotebookPreviewPlacement.textSegment(1, in: box) == "\tafter\nnext")
        guard case .text(let text) = box.content else { Issue.record("Expected editable text"); return }
        #expect(text.paragraphs.compactMap(\.formula).count == 1)
    }

    @Test func rejectsNonODTPackageTruncationAndOverBudget() throws {
        let fixture = try #require(Bundle(for: NotebookODTTestBundleMarker.self)
            .url(forResource: "OfficeWriterPlainFixture", withExtension: "odt"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let malformed = folder.appendingPathComponent("Invalid.odt")
        let raw = try Data(contentsOf: fixture)
        for bytes in [Data("%PDF-1.7".utf8), Data(raw.dropLast()), Data(raw.prefix(90))] {
            try bytes.write(to: malformed)
            #expect(throws: NotebookODTFileImport.Failure.invalidPackage) { try NotebookODTFileImport.readContent(at: malformed) }
        }
        let oversized = folder.appendingPathComponent("Oversized.odt")
        try Data(repeating: 0, count: NotebookODTFileImport.maximumArchiveBytes + 1).write(to: oversized)
        #expect(throws: NotebookODTFileImport.Failure.tooLarge) { try NotebookODTFileImport.readContent(at: oversized) }
    }
}
