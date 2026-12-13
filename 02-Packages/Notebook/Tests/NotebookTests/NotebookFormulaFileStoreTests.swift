import DocumentModel
import DocumentRuntime
import Formula
import Foundation
import Notebook
import Testing

struct NotebookFormulaFileStoreTests {
    @Test func exactSaveHandlesRehydratedFormulaButRejectsSameRevisionChangedNotation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("note.json")
        let transform = try NotebookCanvasTransform(x: 15, y: 24, width: 160, height: 54)
        let sourceFormula = try Formula(content: [.symbol("x")])
        let source = NotebookCanvasObject(transform: transform, content: .formula(sourceFormula))
        let page = try NotebookPage(title: "Formula").insertingCanvasObject(source)
        let workspace = try NotebookWorkspace(title: "Initial", pages: [page])
        var history = DocumentHistory(content: workspace)
        let initial = history.current
        let store = NotebookWorkspaceFileStore()
        try await store.save(initial, at: url, condition: .createOnly)
        let cold = try await store.load(at: url)
        let coldObject = try #require(cold.content.page(id: page.id)?.canvas.object(id: source.id))
        guard case .formula(let coldFormula) = coldObject.content else { throw NotebookCanvasError.invalidFormulaContent }
        #expect(coldFormula.content == sourceFormula.content)
        #expect(coldFormula.basis != sourceFormula.basis)
        try await store.save(cold, at: url, condition: .replace(documentID: initial.documentID, expectedRevision: initial.revision))

        var external = DocumentHistory(restoring: initial)
        let foreignObject = try source.replacingFormula(Formula(content: [.symbol("z")]))
        let foreignWorkspace = try workspace.replacingPage(page.replacingCanvasObject(foreignObject))
        let foreign = NotebookWorkspaceSnapshot(documentID: initial.documentID, revision: initial.revision,
                                               content: foreignWorkspace)
        let unwanted = try external.commit(try foreignWorkspace.renaming(to: "Should not publish"), basedOn: initial.revision)
        await #expect(throws: NotebookWorkspaceFileStoreError.staleRevision) {
            try await store.save(unwanted, at: url, condition: .replaceExact(expectedSnapshot: foreign))
        }

        let copyPage = try page.copyingCanvasObject(id: source.id)
        let copy = try #require(copyPage.canvas.objects.last)
        guard case .formula(let copiedFormula) = copy.content else { throw NotebookCanvasError.invalidFormulaContent }
        #expect(copy.id != source.id)
        #expect(copiedFormula.basis != sourceFormula.basis)
        let copiedWorkspace = try workspace.replacingPage(copyPage)
        let next = try history.commit(copiedWorkspace, basedOn: initial.revision)
        try await store.save(next, at: url, condition: .replaceExact(expectedSnapshot: initial))

        let pos = try sourceFormula.position(at: FormulaAddress(location: .sequenceGap(1)))
        let sourceEdit = try sourceFormula.apply(.insert([.symbol("y")], at: pos))
        let changed = try copyPage.replacingCanvasFormula(objectID: source.id, expectedBasis: sourceFormula.basis, with: sourceEdit)
        let edited = try history.commit(copiedWorkspace.replacingPage(changed.page), basedOn: next.revision)
        try await store.save(edited, at: url, condition: .replaceExact(expectedSnapshot: next))
        let saved = try await store.load(at: url)
        let storedObjects = try #require(saved.content.page(id: page.id)).canvas.objects
        #expect(storedObjects.map(\.id) == [source.id, copy.id])
        guard case .formula(let a) = storedObjects[0].content,
              case .formula(let b) = storedObjects[1].content else { throw NotebookCanvasError.invalidFormulaContent }
        #expect(a.content == [.symbol("x"), .symbol("y")])
        #expect(b.content == [.symbol("x")])
    }
}
