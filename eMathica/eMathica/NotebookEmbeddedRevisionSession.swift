import DocumentModel
import Notebook

/// A single window's runtime projection of committed Notebook snapshots. Never writes the document.
actor NotebookEmbeddedRevisionSession {
    enum RefreshError: Error, Equatable, Sendable {
        case operationInProgress
        case differentWorkspace
        case olderRevision
        case conflictingRevision
    }

    enum Refresh: Sendable {
        case unchanged
        case adopted(load: NotebookModulePageLoadReport?, released: NotebookModulePageReleaseReport?)
    }

    struct State: Equatable, Sendable {
        let revision: DocumentRevision
        let activePageID: NotebookPageID?
    }

    private let audioStore: AudioNotebookLibraryFileStore
    private let planeStore: PlaneNotebookFunctionFileStore
    private var snapshot: NotebookWorkspaceSnapshot
    private var owner: NotebookEmbeddedPageSession
    private var pageID: NotebookPageID?
    private var operationInProgress = false

    init(
        snapshot: NotebookWorkspaceSnapshot,
        audioStore: AudioNotebookLibraryFileStore,
        planeStore: PlaneNotebookFunctionFileStore
    ) throws {
        self.snapshot = snapshot
        self.audioStore = audioStore
        self.planeStore = planeStore
        owner = try NotebookEmbeddedPageSession(
            workspace: snapshot.content, audioStore: audioStore, planeStore: planeStore
        )
    }

    var state: State { .init(revision: snapshot.revision, activePageID: pageID) }

    @discardableResult
    func activate(_ page: NotebookPageID) async throws -> NotebookPageModuleSession.Activation {
        try begin()
        defer { operationInProgress = false }
        let activation = try await owner.activate(page)
        if case .activated = activation { pageID = page }
        return activation
    }

    @discardableResult
    func deactivate() async throws -> NotebookModulePageReleaseReport? {
        try begin()
        defer { operationInProgress = false }
        pageID = nil
        return try await owner.deactivate()
    }

    /// Prepares the replacement before publishing it. Deleting the active page leaves this
    /// window inactive, rather than silently choosing a different page for the caller.
    @discardableResult
    func refresh(to committed: NotebookWorkspaceSnapshot) async throws -> Refresh {
        try begin()
        defer { operationInProgress = false }
        guard committed.documentID == snapshot.documentID,
              committed.content.id == snapshot.content.id else { throw RefreshError.differentWorkspace }
        guard committed.revision >= snapshot.revision else { throw RefreshError.olderRevision }
        if committed.revision == snapshot.revision {
            // Formula runtime edit identities are recreated by archive decoding.
            guard try NotebookWorkspaceArchive.hasSamePersistedSnapshot(committed, snapshot) else {
                throw RefreshError.conflictingRevision
            }
            return .unchanged
        }

        let replacement = try NotebookEmbeddedPageSession(
            workspace: committed.content, audioStore: audioStore, planeStore: planeStore
        )
        let retained = pageID.flatMap { committed.content.page(id: $0)?.id }
        let load: NotebookModulePageLoadReport?
        if let retained {
            switch try await replacement.activate(retained) {
            case .activated(let report, _): load = report
            case .cancelled: throw CancellationError()
            case .unchanged: preconditionFailure("A newly allocated owner has no active page.")
            }
        } else {
            load = nil
        }
        if Task.isCancelled {
            _ = try await release(replacement)
            throw CancellationError()
        }

        let previous = owner
        owner = replacement
        snapshot = committed
        pageID = retained
        return .adopted(load: load, released: try await release(previous))
    }

    /// Holds the window's operation gate during lookup so it cannot return an old owner's
    /// handles after a concurrent mutation publishes a new revision.
    func planeSamplingSessions(for instanceID: NotebookModuleInstanceID) async throws -> [PlaneNotebookEmbeddedSamplingSession]? {
        try begin()
        defer { operationInProgress = false }
        return await owner.planeSamplingSessions(for: instanceID)
    }

    func loadedAudioLibrary(for instanceID: NotebookModuleInstanceID) async throws -> AudioNotebookLoadedLibrary? {
        try begin()
        defer { operationInProgress = false }
        return await owner.loadedAudioLibrary(for: instanceID)
    }

    private func begin() throws {
        guard !operationInProgress else { throw RefreshError.operationInProgress }
        try Task.checkCancellation()
        operationInProgress = true
    }

    private func release(_ session: NotebookEmbeddedPageSession) async throws -> NotebookModulePageReleaseReport? {
        let cleanup = Task { try await session.deactivate() }
        return try await cleanup.value
    }
}
