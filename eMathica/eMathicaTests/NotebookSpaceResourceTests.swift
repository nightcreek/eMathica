import DocumentModel
import DocumentRuntime
import Foundation
import Notebook
import SpaceFeatureApple
import Testing
@testable import eMathica

@MainActor
struct NotebookSpaceResourceTests {
    @Test func notebookReopensExactVersionsAndUndoRestoresOlderResource() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Notes.emathica")
        let resources = NotebookSpaceResourceStore(root: folder.appendingPathComponent("Space"))
        let page = try NotebookPage(title: "Test")
        let first = try NotebookModuleInstance(moduleType: NotebookSpaceResourceStore.moduleType, moduleVersion: "1")
        let second = try NotebookModuleInstance(moduleType: NotebookSpaceResourceStore.moduleType, moduleVersion: "1")
        let workspace = try NotebookWorkspace(title: "Two calculators", pages: [page])
            .addingModuleInstance(first, to: page.id).addingModuleInstance(second, to: page.id)
        let editor = try await NotebookWorkspaceEditingSession.create(workspace, at: url)
        let original = await editor.state()
        let a = try SpaceWorkspaceSession().captureEmbeddedSnapshot()
        let b = try SpaceWorkspaceSession().captureEmbeddedSnapshot()
        let aSaved = try await editor.saveSpaceResource(a, moduleID: first.id, using: resources, basedOn: original.basis)
        let bSaved = try await editor.saveSpaceResource(b, moduleID: second.id, using: resources, basedOn: aSaved.basis)
        let untouched = try await NotebookSpaceEditingDraft.open(moduleID: first.id, state: original, using: resources)
        let noSave = try await untouched.save(to: editor, using: resources)
        #expect(noSave == nil)
        let draft = try await NotebookSpaceEditingDraft.open(moduleID: first.id, state: bSaved, using: resources)
        #expect(try draft.session.captureEmbeddedSnapshot().document == a.document)
        draft.session.mode = .implicitSurface
        let updated = try draft.session.captureEmbeddedSnapshot()
        let result = try await draft.save(to: editor, using: resources)
        let next = try #require(result)
        let unchanged = try await editor.saveSpaceResource(updated, moduleID: first.id, using: resources, basedOn: next.basis)
        #expect(unchanged.basis == next.basis)

        let coldEditor = try await NotebookWorkspaceEditingSession.open(at: url)
        let cold = await coldEditor.state()
        let firstModule = try #require(cold.snapshot.content.moduleInstance(id: first.id))
        let secondModule = try #require(cold.snapshot.content.moduleInstance(id: second.id))
        let aReference = try #require(try NotebookSpaceResourceStore.reference(in: firstModule))
        let bReference = try #require(try NotebookSpaceResourceStore.reference(in: secondModule))
        #expect(aReference != bReference)
        let aRead = try await resources.load(aReference)
        let bRead = try await resources.load(bReference)
        #expect(aRead.document == a.document && aRead.mode == .implicitSurface)
        #expect(bRead.document == b.document && bRead.mode == b.mode)
        let reopenedDraft = try await NotebookSpaceEditingDraft.open(moduleID: first.id, state: cold, using: resources)
        #expect(reopenedDraft.session.mode == .implicitSurface)

        let undone = try await editor.undo(basedOn: next.basis)
        let priorModule = try #require(undone.snapshot.content.moduleInstance(id: first.id))
        let priorReference = try #require(try NotebookSpaceResourceStore.reference(in: priorModule))
        #expect(priorReference != aReference)
        #expect(try await resources.load(priorReference).mode == a.mode)

        // A different session advances the file while the original editor holds the old basis.
        let external = try await NotebookWorkspaceEditingSession.open(at: url)
        let basis = await external.state()
        let externalCommit = try await external.commit(basis.snapshot.content.addingPage(NotebookPage(title: "External")),
            basedOn: basis.basis)
        let staleDraft = try await NotebookSpaceEditingDraft.open(moduleID: first.id, state: undone, using: resources)
        staleDraft.session.mode = .implicitSurface
        await #expect(throws: NotebookWorkspaceFileStoreError.staleRevision) {
            _ = try await staleDraft.save(to: editor, using: resources)
        }
        #expect(staleDraft.session.mode == .implicitSurface)
        let filenames = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("Space").path)
        #expect(filenames.count == 3) // Two initial resources and one updated version; no failed candidate.
        #expect(try await NotebookWorkspaceFileStore().load(at: url) == externalCommit.snapshot)
    }
}
