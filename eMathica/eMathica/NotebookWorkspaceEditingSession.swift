import DocumentModel
import DocumentRuntime
import Foundation
import Notebook

nonisolated enum NotebookWorkspaceEditingError: Error, Equatable, Sendable {
    case operationInProgress
    case workspaceIdentityMismatch
    case diskRevisionRegressed
}

/// Read the edit basis and committed state together; neither comes from a transient UI draft.
nonisolated struct NotebookWorkspaceEditingState: Sendable {
    let snapshot: NotebookWorkspaceSnapshot
    let basis: DocumentCallbackBasis
    let canUndo: Bool
    let canRedo: Bool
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
        if disk != current { history = DocumentHistory(restoring: disk) }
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
            guard disk == previous else { throw NotebookWorkspaceFileStoreError.staleRevision }
        } else {
            _ = try await store.save(next, at: url, condition: .replaceExact(expectedSnapshot: previous))
            history = staged
        }
        return state()
    }
}
