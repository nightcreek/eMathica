import DocumentModel
import DocumentRuntime
import Foundation
import Formula
import Notebook

nonisolated enum NotebookWorkspaceEditingError: Error, Equatable, Sendable {
    case operationInProgress
    case workspaceIdentityMismatch
    case diskRevisionRegressed
    case emptyFormulaEdits
}

/// Read the edit basis and committed state together; neither comes from a transient UI draft.
nonisolated struct NotebookWorkspaceEditingState: Sendable {
    let snapshot: NotebookWorkspaceSnapshot
    let basis: DocumentCallbackBasis
    let canUndo: Bool
    let canRedo: Bool
}

/// Returned only after the containing Notebook snapshot is successfully published.
nonisolated struct NotebookFormulaInsertion: Sendable {
    let state: NotebookWorkspaceEditingState
    let objectID: UUID
}

nonisolated struct NotebookFormulaCommit: Sendable {
    let state: NotebookWorkspaceEditingState
    let edit: FormulaEditResult
}

/// Host entry point for ordinary Notebook value edits, independent of any calculator adapter.
/// Resources remain provider-owned. This session neither publishes nor deletes their bytes.
actor NotebookWorkspaceEditingSession {
    private let url: URL
    private let store: NotebookWorkspaceFileStore
    private var history: DocumentHistory<NotebookWorkspace>
    private var operationInProgress = false

    private init(snapshot: NotebookWorkspaceSnapshot, url: URL, store: NotebookWorkspaceFileStore) {
        self.url = url
        self.store = store
        self.history = DocumentHistory(restoring: snapshot)
    }

    nonisolated static func create(
        _ workspace: NotebookWorkspace, at url: URL, store: NotebookWorkspaceFileStore = .init()
    ) async throws -> NotebookWorkspaceEditingSession {
        try Task.checkCancellation()
        let snapshot = DocumentHistory(content: workspace).current
        let saved = try await store.save(snapshot, at: url, condition: .createOnly)
        return Self(snapshot: saved, url: url, store: store)
    }

    nonisolated static func open(
        at url: URL, store: NotebookWorkspaceFileStore = .init()
    ) async throws -> NotebookWorkspaceEditingSession {
        try Task.checkCancellation()
        let snapshot = try await store.load(at: url)
        return Self(snapshot: snapshot, url: url, store: store)
    }

    func state() -> NotebookWorkspaceEditingState {
        NotebookWorkspaceEditingState(
            snapshot: history.current, basis: history.callbackBasis,
            canUndo: history.canUndo, canRedo: history.canRedo
        )
    }

    @discardableResult
    func commit(
        _ candidate: NotebookWorkspace, basedOn basis: DocumentCallbackBasis
    ) async throws -> NotebookWorkspaceEditingState {
        try await publish(basedOn: basis) { staged in
            guard candidate.id == staged.current.content.id else {
                throw NotebookWorkspaceEditingError.workspaceIdentityMismatch
            }
            return try staged.commit(candidate, basedOn: basis.revision)
        }
    }

    /// A dedicated history transaction changes the editing flag, not the text or placement.
    func setTextEditingLocked(_ locked: Bool, objectID: UUID, on pageID: NotebookPageID,
                              basedOn basis: DocumentCallbackBasis) async throws -> NotebookWorkspaceEditingState {
        try await publish(basedOn: basis) { staged in
            let workspace = staged.current.content
            guard let page = workspace.page(id: pageID) else { throw NotebookWorkspaceError.pageNotFound(pageID) }
            guard let object = page.canvas.object(id: objectID) else { throw NotebookCanvasError.objectNotFound(objectID) }
            let updated = try page.replacingCanvasObject(object.settingTextEditingLocked(locked))
            return try staged.commit(workspace.replacingPage(updated), basedOn: basis.revision)
        }
    }

    /// Inserts an independent snapshot of the authored notation. A caller can supply a
    /// freshly written Formula or a calculator's existing Formula; neither stays linked.
    func insertFormulaBlock(
        _ source: Formula, on pageID: NotebookPageID, transform: NotebookCanvasTransform,
        zIndex: Int = 0, basedOn basis: DocumentCallbackBasis
    ) async throws -> NotebookFormulaInsertion {
        let objectID = UUID()
        let saved = try await publish(basedOn: basis) { staged in
            let workspace = staged.current.content
            guard let page = workspace.page(id: pageID) else {
                throw NotebookWorkspaceError.pageNotFound(pageID)
            }
            let independent = try Formula(content: source.content)
            let object = NotebookCanvasObject(id: objectID, transform: transform,
                                              zIndex: zIndex, content: .formula(independent))
            let candidate = try workspace.replacingPage(page.insertingCanvasObject(object))
            return try staged.commit(candidate, basedOn: basis.revision)
        }
        return NotebookFormulaInsertion(state: saved, objectID: objectID)
    }

    /// Validates both the live document revision and the Formula edit's source basis.
    /// Only a published result may be used to update the caller's caret or undo controls.
    func commitFormulaEdit(
        _ edit: FormulaEditResult, objectID: UUID, on pageID: NotebookPageID,
        basedOn basis: DocumentCallbackBasis
    ) async throws -> NotebookFormulaCommit {
        try await commitFormulaEdits([edit], objectID: objectID, on: pageID, basedOn: basis)
    }

    /// Saves consecutive edits from one Formula draft as one Notebook revision. Every edit
    /// must start at the preceding edit's target. The receipt contains only the final edit's
    /// caret and mapping, not a mapping composed across the batch.
    func commitFormulaEdits(
        _ edits: [FormulaEditResult], objectID: UUID, on pageID: NotebookPageID,
        basedOn basis: DocumentCallbackBasis
    ) async throws -> NotebookFormulaCommit {
        guard let last = edits.last else { throw NotebookWorkspaceEditingError.emptyFormulaEdits }
        let saved = try await publish(basedOn: basis) { staged in
            let workspace = staged.current.content
            guard var page = workspace.page(id: pageID) else {
                throw NotebookWorkspaceError.pageNotFound(pageID)
            }
            for edit in edits {
                try Task.checkCancellation()
                page = try page.replacingCanvasFormula(
                    objectID: objectID, expectedBasis: edit.mapping.sourceBasis, with: edit
                ).page
            }
            return try staged.commit(workspace.replacingPage(page), basedOn: basis.revision)
        }
        return NotebookFormulaCommit(state: saved, edit: last)
    }

    /// Snapshots a Formula as a new paragraph in the indicated text object.
    /// The insertion index is a paragraph boundary from the supplied document basis.
    func insertTextFormula(
        _ source: Formula, objectID: UUID, at paragraphIndex: Int, on pageID: NotebookPageID,
        basedOn basis: DocumentCallbackBasis
    ) async throws -> NotebookWorkspaceEditingState {
        try await publish(basedOn: basis) { staged in
            let workspace = staged.current.content
            guard let page = workspace.page(id: pageID) else {
                throw NotebookWorkspaceError.pageNotFound(pageID)
            }
            guard let object = page.canvas.object(id: objectID) else {
                throw NotebookCanvasError.objectNotFound(objectID)
            }
            guard case .text(let text) = object.content else { throw NotebookCanvasError.invalidTextContent }
            let independent = try Formula(content: source.content)
            let updated = try text.insertingParagraph(.init(formula: independent), at: paragraphIndex)
            let candidate = try workspace.replacingPage(page.replacingCanvasObject(object.replacingText(updated)))
            return try staged.commit(candidate, basedOn: basis.revision)
        }
    }

    /// Removes just the targeted Formula paragraph, leaving even an empty text object in place.
    func removeTextFormula(
        objectID: UUID, paragraphIndex: Int, expectedFormulaBasis: FormulaBasis, on pageID: NotebookPageID,
        basedOn basis: DocumentCallbackBasis
    ) async throws -> NotebookWorkspaceEditingState {
        try await publish(basedOn: basis) { staged in
            let workspace = staged.current.content
            guard let page = workspace.page(id: pageID) else {
                throw NotebookWorkspaceError.pageNotFound(pageID)
            }
            guard let object = page.canvas.object(id: objectID) else {
                throw NotebookCanvasError.objectNotFound(objectID)
            }
            guard case .text(let text) = object.content else { throw NotebookCanvasError.invalidTextContent }
            guard text.paragraphs.indices.contains(paragraphIndex) else {
                throw NotebookCanvasError.textIndexOutOfBounds
            }
            guard let formula = text.paragraphs[paragraphIndex].formula else {
                throw NotebookCanvasError.invalidFormulaContent
            }
            guard formula.basis == expectedFormulaBasis else { throw NotebookCanvasError.staleFormulaBasis }
            let updated = try text.removingParagraph(at: paragraphIndex)
            let candidate = try workspace.replacingPage(page.replacingCanvasObject(object.replacingText(updated)))
            return try staged.commit(candidate, basedOn: basis.revision)
        }
    }

    /// Publishes edits to one Formula paragraph in an ordinary text object as one revision.
    /// Text, other formulas and object placement remain untouched. No partial batch is saved.
    func commitTextFormulaEdits(
        _ edits: [FormulaEditResult], objectID: UUID, paragraphIndex: Int, on pageID: NotebookPageID,
        basedOn basis: DocumentCallbackBasis
    ) async throws -> NotebookFormulaCommit {
        guard let last = edits.last else { throw NotebookWorkspaceEditingError.emptyFormulaEdits }
        let saved = try await publish(basedOn: basis) { staged in
            let workspace = staged.current.content
            guard var page = workspace.page(id: pageID) else {
                throw NotebookWorkspaceError.pageNotFound(pageID)
            }
            for edit in edits {
                try Task.checkCancellation()
                page = try page.replacingCanvasTextFormula(
                    objectID: objectID, paragraphIndex: paragraphIndex,
                    expectedBasis: edit.mapping.sourceBasis, with: edit
                ).page
            }
            return try staged.commit(workspace.replacingPage(page), basedOn: basis.revision)
        }
        return NotebookFormulaCommit(state: saved, edit: last)
    }

    @discardableResult
    func undo(basedOn basis: DocumentCallbackBasis) async throws -> NotebookWorkspaceEditingState {
        try await publish(basedOn: basis) { staged in
            try staged.undo(basedOn: basis.revision)
        }
    }

    @discardableResult
    func redo(basedOn basis: DocumentCallbackBasis) async throws -> NotebookWorkspaceEditingState {
        try await publish(basedOn: basis) { staged in
            try staged.redo(basedOn: basis.revision)
        }
    }

    /// Reconcile an external writer explicitly. A changed snapshot invalidates old callbacks
    /// and undo/redo; an unchanged read preserves the live history.
    @discardableResult
    func reloadFromDisk(
        basedOn basis: DocumentCallbackBasis
    ) async throws -> NotebookWorkspaceEditingState {
        try begin(basedOn: basis)
        defer { operationInProgress = false }
        let current = history.current
        let disk = try await store.load(at: url)
        guard disk.documentID == current.documentID else {
            throw NotebookWorkspaceFileStoreError.documentIdentityMismatch
        }
        guard disk.content.id == current.content.id else {
            throw NotebookWorkspaceEditingError.workspaceIdentityMismatch
        }
        guard disk.revision >= current.revision else {
            throw NotebookWorkspaceEditingError.diskRevisionRegressed
        }
        if try !NotebookWorkspaceArchive.hasSamePersistedSnapshot(disk, current) {
            history = DocumentHistory(restoring: disk)
        }
        return state()
    }

    private func begin(basedOn basis: DocumentCallbackBasis) throws {
        try Task.checkCancellation()
        guard !operationInProgress else { throw NotebookWorkspaceEditingError.operationInProgress }
        try history.validateCallback(basis)
        operationInProgress = true
    }

    private func publish(
        basedOn basis: DocumentCallbackBasis,
        applying: (inout DocumentHistory<NotebookWorkspace>) throws -> NotebookWorkspaceSnapshot
    ) async throws -> NotebookWorkspaceEditingState {
        try begin(basedOn: basis)
        defer { operationInProgress = false }
        let previous = history.current
        var staged = history
        let next = try applying(&staged)
        // Stage against a value copy. File publication wins before the live state advances.
        // Never throw due to cancellation *after* a successful write.
        try Task.checkCancellation()
        if next == previous {
            let disk = try await store.load(at: url)
            guard disk.documentID == previous.documentID else {
                throw NotebookWorkspaceFileStoreError.documentIdentityMismatch
            }
            guard try NotebookWorkspaceArchive.hasSamePersistedSnapshot(disk, previous) else {
                throw NotebookWorkspaceFileStoreError.staleRevision
            }
        } else {
            _ = try await store.save(next, at: url, condition: .replaceExact(expectedSnapshot: previous))
            history = staged
        }
        return state()
    }
}
