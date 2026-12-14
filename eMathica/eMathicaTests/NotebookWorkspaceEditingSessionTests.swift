import DocumentModel
import DocumentRuntime
import Foundation
import Formula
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

    @Test func formulaNoopAndReloadRetainLiveBasisAndUndoHistory() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let start = await fixture.session.state()
        let page = try #require(start.snapshot.content.pages.first)
        let formula = try Formula(content: [.symbol("x")])
        let rect = try NotebookCanvasTransform(x: 12, y: 22, width: 160, height: 54)
        let object = NotebookCanvasObject(transform: rect, content: .formula(formula))
        let inserted = try start.snapshot.content.replacingPage(page.insertingCanvasObject(object))
        let saved = try await fixture.session.commit(inserted, basedOn: start.basis)
        let noop = try await fixture.session.commit(inserted, basedOn: saved.basis)
        #expect(noop.basis == saved.basis)
        let sameReload = try await fixture.session.reloadFromDisk(basedOn: noop.basis)
        #expect(sameReload.basis == saved.basis)
        #expect(sameReload.canUndo)
        let live = try #require(sameReload.snapshot.content.page(id: page.id)?.canvas.object(id: object.id))
        guard case .formula(let liveFormula) = live.content else { throw NotebookCanvasError.invalidFormulaContent }
        #expect(liveFormula.basis == formula.basis)

        let undo = try await fixture.session.undo(basedOn: sameReload.basis)
        #expect(undo.snapshot.content.page(id: page.id)?.canvas.objects.isEmpty == true)
        let redo = try await fixture.session.redo(basedOn: undo.basis)
        let coldSession = try await NotebookWorkspaceEditingSession.open(at: fixture.url)
        let cold = await coldSession.state()
        let restored = try #require(cold.snapshot.content.page(id: page.id)?.canvas.object(id: object.id))
        guard case .formula(let restoredFormula) = restored.content else { throw NotebookCanvasError.invalidFormulaContent }
        #expect(restoredFormula.content == formula.content)
        #expect(restoredFormula.basis != formula.basis)
        #expect(cold.snapshot.revision == redo.snapshot.revision)
        let coldPage = try #require(cold.snapshot.content.page(id: page.id))
        let at = try restoredFormula.position(at: FormulaAddress(location: .sequenceGap(1)))
        let edit = try restoredFormula.apply(.insert([.symbol("y")], at: at))
        let update = try coldPage.replacingCanvasFormula(objectID: object.id, expectedBasis: restoredFormula.basis, with: edit)
        let edited = try await coldSession.commit(cold.snapshot.content.replacingPage(update.page), basedOn: cold.basis)
        let disk = try await fixture.store.load(at: fixture.url)
        let sameVersion = try NotebookWorkspaceArchive.hasSamePersistedSnapshot(edited.snapshot, disk)
        #expect(sameVersion)
        let stored = try #require(disk.content.page(id: page.id)?.canvas.object(id: object.id))
        guard case .formula(let storedFormula) = stored.content else { throw NotebookCanvasError.invalidFormulaContent }
        #expect(storedFormula.content == [.symbol("x"), .symbol("y")])
    }

    @Test func snapshotInsertionAndFormulaEditPublishIndependentStructuredNotation() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let initial = await fixture.session.state()
        let page = try #require(initial.snapshot.content.pages.first)
        let symbol = FormulaNode.symbol("x")
        let source = try Formula(content: [.fraction(numerator: [symbol], denominator: [.symbol("a")])])
        let rect = try NotebookCanvasTransform(x: 16, y: 32, width: 180, height: 60, rotationRadians: 0.2)
        let insertion = try await fixture.session.insertFormulaBlock(
            source, on: page.id, transform: rect, zIndex: 7, basedOn: initial.basis
        )
        let copiedObject = try #require(insertion.state.snapshot.content.page(id: page.id)?.canvas.object(id: insertion.objectID))
        guard case .formula(let copied) = copiedObject.content else { throw NotebookCanvasError.invalidFormulaContent }
        #expect(copied.content == source.content)
        #expect(copied.basis != source.basis)
        #expect(insertion.state.snapshot.revision.rawValue == 1)
        let sourceCaret = try source.position(at: FormulaAddress(location: .sequenceGap(1)))
        let wrongEditor = try source.apply(.insert([.symbol("z")], at: sourceCaret))
        await #expect(throws: NotebookCanvasError.staleFormulaBasis) {
            try await fixture.session.commitFormulaEdit(
                wrongEditor, objectID: insertion.objectID, on: page.id, basedOn: insertion.state.basis
            )
        }
        #expect(await fixture.session.state().basis == insertion.state.basis)

        let localCaret = try copied.position(at: FormulaAddress(location: .sequenceGap(1)))
        let local = try copied.apply(.insert([.symbol("y")], at: localCaret))
        let committed = try await fixture.session.commitFormulaEdit(
            local, objectID: insertion.objectID, on: page.id, basedOn: insertion.state.basis
        )
        #expect(committed.edit.caret == local.caret)
        #expect(committed.edit.mapping.targetBasis == local.formula.basis)
        #expect(committed.state.snapshot.revision.rawValue == 2)
        let changed = try #require(committed.state.snapshot.content.page(id: page.id)?.canvas.object(id: insertion.objectID))
        #expect(changed.transform == rect)
        #expect(changed.zIndex == 7)
        let reopened = try await NotebookWorkspaceEditingSession.open(at: fixture.url)
        let cold = await reopened.state()
        let diskObject = try #require(cold.snapshot.content.page(id: page.id)?.canvas.object(id: insertion.objectID))
        guard case .formula(let disk) = diskObject.content else { throw NotebookCanvasError.invalidFormulaContent }
        #expect(disk.content == source.content + [.symbol("y")])
        #expect(source.content.count == 1)
        let undone = try await fixture.session.undo(basedOn: committed.state.basis)
        let prior = try #require(undone.snapshot.content.page(id: page.id)?.canvas.object(id: insertion.objectID))
        #expect(prior == copiedObject)
    }

    @Test func consecutiveFormulaDraftEditsPublishOnceAndUndoTogether() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let initial = await fixture.session.state()
        let page = try #require(initial.snapshot.content.pages.first)
        let source = try Formula(content: [.symbol("x")])
        let position = try NotebookCanvasTransform(x: 12, y: 34, width: 120, height: 54)
        let insertion = try await fixture.session.insertFormulaBlock(
            source, on: page.id, transform: position, basedOn: initial.basis
        )
        let object = try #require(insertion.state.snapshot.content.page(id: page.id)?.canvas.object(id: insertion.objectID))
        guard case .formula(let original) = object.content else { throw NotebookCanvasError.invalidFormulaContent }
        let gap = try original.position(at: FormulaAddress(location: .sequenceGap(1)))
        let first = try original.apply(.insert([.symbol("+")], at: gap))
        let second = try first.formula.apply(.insert([.symbol("y")], at: first.caret))
        let unrelated = try original.apply(.insert([.symbol("z")], at: gap))

        await #expect(throws: NotebookWorkspaceEditingError.emptyFormulaEdits) {
            try await fixture.session.commitFormulaEdits([], objectID: object.id, on: page.id, basedOn: insertion.state.basis)
        }
        await #expect(throws: NotebookCanvasError.staleFormulaBasis) {
            try await fixture.session.commitFormulaEdits(
                [first, unrelated], objectID: object.id, on: page.id, basedOn: insertion.state.basis
            )
        }
        #expect(await fixture.session.state().basis == insertion.state.basis)
        let afterFailure = try await fixture.store.load(at: fixture.url)
        #expect(try NotebookWorkspaceArchive.hasSamePersistedSnapshot(afterFailure, insertion.state.snapshot))

        let saved = try await fixture.session.commitFormulaEdits(
            [first, second], objectID: object.id, on: page.id, basedOn: insertion.state.basis
        )
        #expect(saved.state.snapshot.revision.rawValue == insertion.state.snapshot.revision.rawValue + 1)
        #expect(saved.edit.caret == second.caret)
        #expect(saved.edit.mapping.sourceBasis == first.formula.basis)
        let reloaded = try await fixture.store.load(at: fixture.url)
        let diskObject = try #require(reloaded.content.page(id: page.id)?.canvas.object(id: object.id))
        guard case .formula(let diskFormula) = diskObject.content else { throw NotebookCanvasError.invalidFormulaContent }
        #expect(diskFormula.content == [.symbol("x"), .symbol("+"), .symbol("y")])
        #expect(diskObject.transform == position)

        let undone = try await fixture.session.undo(basedOn: saved.state.basis)
        #expect(undone.snapshot.content.page(id: page.id)?.canvas.object(id: object.id) == object)
        let redone = try await fixture.session.redo(basedOn: undone.basis)
        #expect(redone.snapshot.content == saved.state.snapshot.content)
    }

    @Test func formulaCommandsWithStaleDocumentOrMissingPageDoNotPublish() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let start = await fixture.session.state()
        let page = try #require(start.snapshot.content.pages.first)
        let missing = NotebookPageID()
        let formula = try Formula(content: [.symbol("x")])
        let transform = try NotebookCanvasTransform(x: 12, y: 12, width: 160, height: 64)
        await #expect(throws: NotebookWorkspaceError.pageNotFound(missing)) {
            try await fixture.session.insertFormulaBlock(formula, on: missing, transform: transform, basedOn: start.basis)
        }
        #expect(await fixture.session.state().basis == start.basis)
        let insertion = try await fixture.session.insertFormulaBlock(
            formula, on: page.id, transform: transform, basedOn: start.basis
        )
        let object = try #require(insertion.state.snapshot.content.page(id: page.id)?.canvas.object(id: insertion.objectID))
        guard case .formula(let inserted) = object.content else { throw NotebookCanvasError.invalidFormulaContent }
        let position = try inserted.position(at: FormulaAddress(location: .sequenceGap(1)))
        let edit = try inserted.apply(.insert([.symbol("z")], at: position))
        await #expect(throws: DocumentHistoryError.staleRevision(expected: .initial, actual: insertion.state.snapshot.revision)) {
            try await fixture.session.commitFormulaEdit(edit, objectID: object.id, on: page.id, basedOn: start.basis)
        }
        let disk = try await fixture.store.load(at: fixture.url)
        let untouched = try NotebookWorkspaceArchive.hasSamePersistedSnapshot(insertion.state.snapshot, disk)
        #expect(untouched)
        #expect(await fixture.session.state().basis == insertion.state.basis)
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

    @Test func tsvImportsLiteralCellsAndEditedTableReopensWithoutSource() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let source = fixture.folder.appendingPathComponent("实验.TSV")
        let bytes = Data("\u{FEFF}编号\t内容\t标记\r\n001\t\"逗号,制表\t换行\r\n下一行\"\t=1+2\r\n002\t\t\r\n".utf8)
        try bytes.write(to: source)

        #expect(NotebookTableFileImport.accepts(source))
        let table = try NotebookTableFileImport.read(at: source)
        #expect(table.sourceName == "实验.TSV")
        #expect(table.rows.map { $0.map(\.text) } == [
            ["编号","内容","标记"], ["001","逗号,制表\t换行\r\n下一行","=1+2"], ["002","",""],
        ])
        #expect(table.rows.flatMap { $0 }.allSatisfy { $0.formula == nil })

        let initial = await fixture.session.state()
        let page = try #require(initial.snapshot.content.pages.first)
        let object = NotebookCanvasObject(
            transform: try NotebookCanvasTransform(x: 10, y: 20, width: 440, height: 220), content: .table(table)
        )
        let inserted = try await fixture.session.commit(
            initial.snapshot.content.replacingPage(page.insertingCanvasObject(object)), basedOn: initial.basis
        )
        let currentPage = try #require(inserted.snapshot.content.page(id: page.id))
        let editedTable = try table.replacingCell(atRow: 1, column: 0, with: .init(text: "0001"))
        let edited = try await fixture.session.commit(
            inserted.snapshot.content.replacingPage(currentPage.replacingCanvasTable(objectID: object.id, with: editedTable)),
            basedOn: inserted.basis
        )
        let undone = try await fixture.session.undo(basedOn: edited.basis)
        #expect(undone.snapshot.content == inserted.snapshot.content)
        let redone = try await fixture.session.redo(basedOn: undone.basis)
        #expect(try Data(contentsOf: source) == bytes)
        try FileManager.default.moveItem(at: source, to: fixture.folder.appendingPathComponent("moved.tsv"))
        let reopened = try await NotebookWorkspaceEditingSession.open(at: fixture.url)
        let cold = await reopened.state()
        #expect(cold.snapshot == redone.snapshot)
        let restored = try #require(cold.snapshot.content.page(id: page.id)?.canvas.object(id: object.id))
        #expect(restored.content == .table(editedTable))
    }

    @Test func tsvAndCsvUseExplicitExtensionsAndRejectInvalidOrOversizedTables() async throws {
        let fixture = try await Self.fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let csv = fixture.folder.appendingPathComponent("original.CSV")
        try Data("id,note\r\n001,\"a,b\"".utf8).write(to: csv)
        #expect(try NotebookTableFileImport.read(at: csv).rows[1].map(\.text) == ["001","a,b"])
        let tsv = fixture.folder.appendingPathComponent("rows.tsv")
        try Data("id\tnote\r\n001,word".utf8).write(to: tsv)
        #expect(throws: NotebookTableFileImport.ImportError.self) { try NotebookTableFileImport.read(at: tsv) }
        try Data(repeating: 9, count: NotebookTableFileImport.maximumBytes + 1).write(to: tsv)
        #expect(throws: NotebookTableFileImport.ImportError.self) { try NotebookTableFileImport.read(at: tsv) }
        #expect(!NotebookTableFileImport.accepts(fixture.folder.appendingPathComponent("rows.txt")))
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

struct NotebookMixedFormulaHostTests {
    @Test func insertsIndependentFormulaBetweenParagraphsAndRejectsStalePosition() async throws {
        let (folder, url, page, box) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let editor = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Notes", pages: [page]), at: url
        )
        let before = await editor.state()
        let original = try text(in: before, page: page.id, box: box.id)
        let source = try #require(original[3].formula)
        await #expect(throws: NotebookCanvasError.textIndexOutOfBounds) {
            try await editor.insertTextFormula(source, objectID: box.id, at: 5, on: page.id, basedOn: before.basis)
        }
        #expect(await editor.state().basis == before.basis)
        let saved = try await editor.insertTextFormula(source, objectID: box.id, at: 1,
                                                       on: page.id, basedOn: before.basis)
        #expect(saved.snapshot.revision.rawValue == before.snapshot.revision.rawValue + 1)
        let after = try text(in: saved, page: page.id, box: box.id)
        #expect(after.count == original.count + 1)
        #expect(after[1].formula?.content == source.content)
        #expect(after[1].formula?.basis != source.basis)
        #expect([after[0]] + Array(after.dropFirst(2)) == original)
        await #expect(throws: DocumentHistoryError.staleRevision(
            expected: before.snapshot.revision, actual: saved.snapshot.revision
        )) {
            try await editor.insertTextFormula(source, objectID: box.id, at: 1, on: page.id, basedOn: before.basis)
        }
        let reopened = try await NotebookWorkspaceEditingSession.open(at: url)
        let persisted = try await text(in: reopened.state(), page: page.id, box: box.id)
        #expect(persisted.map { $0.formula?.content } == after.map { $0.formula?.content })
        #expect(persisted.map(\.runs) == after.map(\.runs))
        #expect(saved.snapshot.content.page(id: page.id)?.canvas.object(id: box.id)?.transform == box.transform)
        let undo = try await editor.undo(basedOn: saved.basis)
        #expect(undo.snapshot.content == before.snapshot.content)
    }

    @Test func removesOnlyNamedFormulaAndPreservesTextAndOtherFormulaOnDisk() async throws {
        let (folder, url, page, box) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let editor = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Notes", pages: [page]), at: url
        )
        let before = await editor.state()
        let original = try text(in: before, page: page.id, box: box.id)
        let target = try #require(original[1].formula)
        await #expect(throws: NotebookCanvasError.invalidFormulaContent) {
            try await editor.removeTextFormula(objectID: box.id, paragraphIndex: 0,
                expectedFormulaBasis: target.basis, on: page.id, basedOn: before.basis)
        }
        await #expect(throws: NotebookCanvasError.staleFormulaBasis) {
            try await editor.removeTextFormula(objectID: box.id, paragraphIndex: 3,
                expectedFormulaBasis: target.basis, on: page.id, basedOn: before.basis)
        }
        #expect(await editor.state().basis == before.basis)
        #expect(!(await editor.state().canUndo))
        let removed = try await editor.removeTextFormula(objectID: box.id, paragraphIndex: 1,
            expectedFormulaBasis: target.basis, on: page.id, basedOn: before.basis)
        #expect(removed.snapshot.revision.rawValue == before.snapshot.revision.rawValue + 1)
        let reopened = try await NotebookWorkspaceEditingSession.open(at: url)
        let remaining = try await text(in: reopened.state(), page: page.id, box: box.id)
        let expected = [original[0], original[2], original[3]]
        #expect(remaining.map(\.runs) == expected.map(\.runs))
        #expect(remaining.map { $0.formula?.content } == expected.map { $0.formula?.content })
        #expect(removed.snapshot.content.page(id: page.id)?.canvas.object(id: box.id)?.transform == box.transform)
        let undone = try await editor.undo(basedOn: removed.basis)
        #expect(undone.snapshot.content == before.snapshot.content)
    }

    @Test func persistsEditsAsOneRevisionAndUndoesOnlyThatFormula() async throws {
        let (folder, url, page, box) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let editor = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Notes", pages: [page]), at: url
        )
        let initial = await editor.state()
        let paragraphs = try text(in: initial, page: page.id, box: box.id)
        let original = try #require(paragraphs[1].formula)
        let first = try insert("u", into: original)
        let second = try insert("v", into: first.formula)
        let result = try await editor.commitTextFormulaEdits([first, second], objectID: box.id,
            paragraphIndex: 1, on: page.id, basedOn: initial.basis)
        #expect(result.state.snapshot.revision.rawValue == initial.snapshot.revision.rawValue + 1)
        #expect(result.edit.caret == second.caret)
        let reopened = try await NotebookWorkspaceEditingSession.open(at: url)
        let persisted = try await text(in: reopened.state(), page: page.id, box: box.id)
        #expect(persisted[1].formula?.content == second.formula.content)
        #expect(persisted[3].formula?.content == paragraphs[3].formula?.content)
        #expect(persisted.map(\.runs) == paragraphs.map(\.runs))
        #expect((await reopened.state()).snapshot.content.page(id: page.id)?.canvas.object(id: box.id)?.transform == box.transform)
        let undone = try await editor.undo(basedOn: result.state.basis)
        #expect(undone.snapshot.content == initial.snapshot.content)
        #expect(undone.canRedo && !undone.canUndo)
        let redone = try await editor.redo(basedOn: undone.basis)
        #expect(redone.snapshot.content == result.state.snapshot.content)
    }

    @Test func rejectsBrokenChainAndStaleWriterWithoutPartialPublication() async throws {
        let (folder, url, page, box) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let editor = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "Notes", pages: [page]), at: url
        )
        let peer = try await NotebookWorkspaceEditingSession.open(at: url)
        let initial = await editor.state(), peerInitial = await peer.state()
        let paragraphs = try text(in: initial, page: page.id, box: box.id)
        let original = try #require(paragraphs[1].formula)
        let first = try insert("u", into: original)
        let broken = try insert("v", into: original)
        await #expect(throws: NotebookCanvasError.staleFormulaBasis) {
            try await editor.commitTextFormulaEdits([first, broken], objectID: box.id,
                paragraphIndex: 1, on: page.id, basedOn: initial.basis)
        }
        #expect(await editor.state().basis == initial.basis)
        #expect(!(await editor.state().canUndo))
        let store = NotebookWorkspaceFileStore()
        let unchanged = try await store.load(at: url)
        #expect(try NotebookWorkspaceArchive.hasSamePersistedSnapshot(unchanged, initial.snapshot))

        let peerParagraphs = try text(in: peerInitial, page: page.id, box: box.id)
        let peerFormula = try #require(peerParagraphs[1].formula)
        let peerEdit = try insert("w", into: peerFormula)
        let winner = try await peer.commitTextFormulaEdits([peerEdit], objectID: box.id,
            paragraphIndex: 1, on: page.id, basedOn: peerInitial.basis)
        await #expect(throws: NotebookWorkspaceFileStoreError.staleRevision) {
            try await editor.commitTextFormulaEdits([first], objectID: box.id, paragraphIndex: 1,
                on: page.id, basedOn: initial.basis)
        }
        #expect(await editor.state().basis == initial.basis)
        let stillWinner = try await store.load(at: url)
        #expect(try NotebookWorkspaceArchive.hasSamePersistedSnapshot(stillWinner, winner.state.snapshot))
    }

    private func fixture() throws -> (URL, URL, NotebookPage, NotebookCanvasObject) {
        let format = try NotebookCanvasTransform(x: 4, y: 5, width: 200, height: 170)
        let source = try Formula(content: [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])])
        let other = try Formula(content: [.symbol("b")])
        let box = NotebookCanvasObject(transform: format, content: .text(.init(paragraphs: [
            .init(runs: [.init(text: "Before")]), .init(formula: source),
            .init(runs: [.init(text: "Between")]), .init(formula: other)
        ])))
        let page = try NotebookPage(title: "Page").insertingCanvasObject(box)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return (folder, folder.appendingPathComponent("Notebook.emathica"), page, box)
    }

    private func text(in state: NotebookWorkspaceEditingState, page: NotebookPageID,
                      box: UUID) throws -> [NotebookTextParagraph] {
        guard case .text(let content)? = state.snapshot.content.page(id: page)?.canvas.object(id: box)?.content else {
            throw NotebookCanvasError.invalidTextContent
        }
        return content.paragraphs
    }

    private func insert(_ symbol: String, into formula: Formula) throws -> FormulaEditResult {
        let position = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        return try formula.apply(.insert([.symbol(symbol)], at: position))
    }
}
