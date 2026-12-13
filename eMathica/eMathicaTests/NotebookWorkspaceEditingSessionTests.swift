import DocumentModel
import DocumentRuntime
import Foundation
import Notebook
import Testing
@testable import eMathica

struct NotebookWorkspaceEditingSessionTests {
    @Test func commitsPageAndCanvasUndoRedoAndReopensLatestRevision() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let initial = await fixture.session.state()
        let page = try #require(initial.snapshot.content.pages.first)
        let item = try NotebookCanvasObject(
            transform: try NotebookCanvasTransform(x: 10, y: 20, width: 240, height: 48),
            content: .text(NotebookTextContent(paragraphs: [
                NotebookTextParagraph(runs: [NotebookTextRun(text: "Keep the author text")])
            ]))
        )
        let editedPage = try page.insertingCanvasObject(item)
        let secondPage = try NotebookPage(title: "Page two")
        let candidate = try initial.snapshot.content.replacingPage(editedPage).addingPage(secondPage)
        let edited = try await fixture.session.commit(candidate, basedOn: initial.basis)
        #expect(edited.snapshot.revision.rawValue == 1)
        #expect(edited.canUndo && !edited.canRedo)
        #expect(try await fixture.store.load(at: fixture.url) == edited.snapshot)
        let unchanged = try await fixture.session.commit(candidate, basedOn: edited.basis)
        #expect(unchanged.basis == edited.basis)
        let sameReload = try await fixture.session.reloadFromDisk(basedOn: edited.basis)
        #expect(sameReload.basis == edited.basis && sameReload.canUndo)
        let undone = try await fixture.session.undo(basedOn: edited.basis)
        #expect(undone.snapshot.content == initial.snapshot.content)
        #expect(undone.snapshot.revision.rawValue == 2 && undone.canRedo)
        #expect(try await fixture.store.load(at: fixture.url) == undone.snapshot)
        let redone = try await fixture.session.redo(basedOn: undone.basis)
        #expect(redone.snapshot.revision.rawValue == 3)
        let reopened = try await NotebookWorkspaceEditingSession.open(at: fixture.url)
        let reopenedState = await reopened.state()
        #expect(reopenedState.snapshot == redone.snapshot)
        #expect(!reopenedState.canUndo && !reopenedState.canRedo)
        #expect(reopenedState.snapshot.content.page(id: page.id)?.canvas.objects.first?.id == item.id)
        #expect(reopenedState.snapshot.content.pages.map(\.id) == [page.id, secondPage.id])
        #expect(reopenedState.basis != redone.basis)
    }

    @Test func sameRevisionDiskChangeRejectsAnEditAndEvenANoopUntilExplicitReload() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let initial = await fixture.session.state()
        let external = NotebookWorkspaceSnapshot(
            documentID: initial.snapshot.documentID, revision: initial.snapshot.revision,
            content: try initial.snapshot.content.renaming(to: "External title")
        )
        // Fixture only: model a tool rewriting the bytes without observing the store.
        try NotebookWorkspaceArchive.encode(external).write(to: fixture.url, options: .atomic)
        for candidate in [initial.snapshot.content, try initial.snapshot.content.renaming(to: "Stale title")] {
            await #expect(throws: NotebookWorkspaceFileStoreError.staleRevision) {
                try await fixture.session.commit(candidate, basedOn: initial.basis)
            }
        }
        #expect(await fixture.session.state().basis == initial.basis)
        #expect(!(await fixture.session.state().canUndo))
        #expect(try await fixture.store.load(at: fixture.url) == external)

        let refreshed = try await fixture.session.reloadFromDisk(basedOn: initial.basis)
        #expect(refreshed.snapshot == external)
        await #expect(throws: DocumentHistoryError.staleRuntimeInstance) {
            try await fixture.session.commit(initial.snapshot.content, basedOn: initial.basis)
        }
        let next = try await fixture.session.commit(
            try refreshed.snapshot.content.renaming(to: "New title"), basedOn: refreshed.basis
        )
        #expect(next.snapshot.revision.rawValue == 1)
    }

    @Test func twoSessionsDoNotOverwriteEachOtherAndRejectBackwardReload() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let peer = try await NotebookWorkspaceEditingSession.open(at: fixture.url)
        let left = await fixture.session.state()
        let right = await peer.state()
        let winner = try await fixture.session.commit(
            try left.snapshot.content.renaming(to: "Winner"), basedOn: left.basis
        )
        await #expect(throws: NotebookWorkspaceFileStoreError.staleRevision) {
            try await peer.commit(try right.snapshot.content.renaming(to: "Late writer"), basedOn: right.basis)
        }
        #expect(await peer.state().snapshot == right.snapshot)
        #expect(try await fixture.store.load(at: fixture.url) == winner.snapshot)
        try NotebookWorkspaceArchive.encode(left.snapshot).write(to: fixture.url, options: .atomic)
        await #expect(throws: NotebookWorkspaceEditingError.diskRevisionRegressed) {
            try await fixture.session.reloadFromDisk(basedOn: winner.basis)
        }
        #expect(await fixture.session.state().snapshot == winner.snapshot)
    }

    @Test func overlappingEditsFromOneBasisPublishOnlyOneRevision() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let initial = await fixture.session.state()
        let left = try initial.snapshot.content.renaming(to: "Left")
        let right = try initial.snapshot.content.renaming(to: "Right")
        async let first = Self.tryConcurrentEdit(left, basis: initial.basis, session: fixture.session)
        async let second = Self.tryConcurrentEdit(right, basis: initial.basis, session: fixture.session)
        let completed = try await [first, second].filter { $0 }
        #expect(completed.count == 1)
        let current = await fixture.session.state()
        #expect(current.snapshot.revision.rawValue == 1)
        #expect(current.snapshot.content == left || current.snapshot.content == right)
        #expect(try await fixture.store.load(at: fixture.url) == current.snapshot)
        let undone = try await fixture.session.undo(basedOn: current.basis)
        #expect(undone.snapshot.content == initial.snapshot.content)
        #expect(!undone.canUndo)
    }

    private nonisolated static func tryConcurrentEdit(
        _ workspace: NotebookWorkspace, basis: DocumentCallbackBasis, session: NotebookWorkspaceEditingSession
    ) async throws -> Bool {
        do {
            _ = try await session.commit(workspace, basedOn: basis)
            return true
        } catch NotebookWorkspaceEditingError.operationInProgress {
            return false
        } catch DocumentHistoryError.staleRevision {
            return false
        }
    }

    @Test func rejectsWrongWorkspaceAndCreateCollisionWithoutChangingSnapshot() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let initial = await fixture.session.state()
        let other = try NotebookWorkspace(title: "Other")
        await #expect(throws: NotebookWorkspaceEditingError.workspaceIdentityMismatch) {
            try await fixture.session.commit(other, basedOn: initial.basis)
        }
        await #expect(throws: NotebookWorkspaceFileStoreError.destinationAlreadyExists) {
            try await NotebookWorkspaceEditingSession.create(other, at: fixture.url)
        }
        #expect(try await fixture.store.load(at: fixture.url) == initial.snapshot)
        #expect(await fixture.session.state().basis == initial.basis)
    }

    private static func fixture() async throws -> (
        folder: URL, url: URL, session: NotebookWorkspaceEditingSession, store: NotebookWorkspaceFileStore
    ) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Notebook.emathica")
        let store = NotebookWorkspaceFileStore()
        do {
            let workspace = try NotebookWorkspace(title: "Notebook", pages: [NotebookPage(title: "Page one")])
            return (folder, url, try await NotebookWorkspaceEditingSession.create(workspace, at: url, store: store), store)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
}
