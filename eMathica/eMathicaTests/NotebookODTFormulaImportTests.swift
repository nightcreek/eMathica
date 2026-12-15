import DocumentModel
import DocumentRuntime
import Formula
import Foundation
import Notebook
import Testing
@testable import eMathica

private final class WriterMathFixtureBundleMarker: NSObject {}

struct NotebookODTFormulaImportTests {
    private func fixture() throws -> URL {
        try #require(Bundle(for: WriterMathFixtureBundleMarker.self)
            .url(forResource: "OfficeWriterMathFixture", withExtension: "odt"))
    }

    @Test func actualWriterArchivePreservesTextAndNativeFractionInOrder() throws {
        let source = try fixture()
        let expected = try Formula(presentationMathML: """
        <math xmlns="http://www.w3.org/1998/Math/MathML"><mfrac><mi>x</mi><mn>2</mn></mfrac></math>
        """)
        let paragraphs = try NotebookODTFileImport.readWriterSegments(at: source)
        #expect(paragraphs.count == 4)
        #expect(paragraphs.first == [.text("Notebook正文甲 001")])
        let mixed = try #require(paragraphs.last)
        #expect(mixed.count == 3)
        guard mixed.count == 3, case .formula(let notation) = mixed[1] else {
            Issue.record("Expected a native fraction between two text runs")
            return
        }
        #expect(mixed[0] == .text("Before "))
        #expect(mixed[2] == .text(" after"))
        #expect(notation.content == expected.content)
        // A consumer explicitly requesting the plain projection must not drop the formula.
        let xml = try NotebookODTFileImport.readContent(at: source)
        #expect(throws: NotebookODFTextImport.Failure.unsupportedStructure) {
            try NotebookODFTextImport.parse(xml)
        }
    }

    @Test func importedMixedODTTextAndFormulaStayInPlaceAfterEditsAndColdReopen() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("With math.odt")
        try FileManager.default.copyItem(at: fixture(), to: source)
        let originalBytes = try Data(contentsOf: source)
        let archive = folder.appendingPathComponent("Notebook.emathica")
        let page = try NotebookPage(title: "Writer")
        let frame = try NotebookCanvasTransform(x: 24, y: 24, width: 430, height: 220)
        let editor = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Writer", pages: [page]), at: archive)
        let initial = await editor.state()
        let imported = try await NotebookODTFileImport.insert(at: source, into: editor, pageID: page.id,
            transform: frame, zIndex: 0, basedOn: initial.basis)
        let pageAfterImport = try #require(imported.snapshot.content.page(id: page.id))
        let object = try #require(pageAfterImport.canvas.objects.first)
        #expect(pageAfterImport.canvas.objects.count == 1)
        #expect(NotebookPreviewPlacement.textSegment(0, in: object) == "Notebook正文甲 001\n \nNotebook正文乙\nBefore ")
        #expect(NotebookPreviewPlacement.textSegment(1, in: object) == " after")
        let undone = try await editor.undo(basedOn: imported.basis)
        #expect(undone.snapshot.content.page(id: page.id)?.canvas.objects.isEmpty == true)
        let redone = try await editor.redo(basedOn: undone.basis)
        let textEdited = try NotebookPreviewPlacement.editingTextSegments(
            [object.id: [1: "公式之后，已编辑"]], on: page.id, in: redone.snapshot.content)
        let textSaved = try await editor.commit(textEdited, basedOn: redone.basis)
        let editedObject = try #require(textSaved.snapshot.content.page(id: page.id)?.canvas.object(id: object.id))
        guard case .text(let body) = editedObject.content else { Issue.record("Expected text"); return }
        let formulaRow = try #require(body.paragraphs.firstIndex { $0.formula != nil })
        let formula = try #require(body.paragraphs[formulaRow].formula)
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        let edit = try formula.apply(.insert([.typedOperation(.add), .number("1")], at: end))
        _ = try await editor.commitTextFormulaEdits([edit], objectID: object.id, paragraphIndex: formulaRow,
            on: page.id, basedOn: textSaved.basis)
        #expect(try Data(contentsOf: source) == originalBytes)
        try FileManager.default.moveItem(at: source, to: folder.appendingPathComponent("Moved.odt"))
        let reopened = try await NotebookWorkspaceEditingSession.open(at: archive)
        let state = await reopened.state()
        let restored = try #require(state.snapshot.content.page(id: page.id)?.canvas.object(id: object.id))
        #expect(NotebookPreviewPlacement.textSegment(0, in: restored)?.hasSuffix("Before ") == true)
        #expect(NotebookPreviewPlacement.textSegment(1, in: restored) == "公式之后，已编辑")
        guard case .text(let final) = restored.content else { Issue.record("Expected reopened native text"); return }
        #expect(final.paragraphs[formulaRow].formula?.content == edit.formula.content)
        #expect(restored.transform == frame && !restored.isTextEditingLocked)
    }

    @Test func formulaProjectionRejectsNonlocalOrNonMathObjectReferences() throws {
        let content = try NotebookODTFileImport.readContent(at: fixture())
        let original = try #require(String(data: content, encoding: .utf8))
        for replacement in ["https://example.invalid/Object 1", "../Object 1", "./Object 1/settings.xml", "./Object%201"] {
            let xml = original.replacingOccurrences(of: "href=\"./Object 1\"", with: "href=\"\(replacement)\"")
            #expect(xml != original)
            #expect(throws: NotebookODFTextImport.Failure.unsupportedStructure) {
                try NotebookODFTextImport.parseSegments(Data(xml.utf8), allowsFormulas: true)
            }
        }
    }
}
