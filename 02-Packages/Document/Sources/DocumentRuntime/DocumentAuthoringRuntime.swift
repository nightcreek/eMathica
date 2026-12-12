import DocumentModel
import Foundation

public struct DocumentEditSession: Hashable, Sendable {
    public let id: UUID
    public let base: DocumentCallbackBasis

    fileprivate init(id: UUID, base: DocumentCallbackBasis) {
        self.id = id
        self.base = base
    }
}

/// Identity of one candidate after its caller-supplied validation has completed and it is published.
public struct DocumentAcceptedCandidateBasis: Hashable, Sendable {
    public let sessionID: UUID
    public let candidateID: UUID
    public let source: DocumentCallbackBasis

    fileprivate init(sessionID: UUID, candidateID: UUID, source: DocumentCallbackBasis) {
        self.sessionID = sessionID
        self.candidateID = candidateID
        self.source = source
    }
}

public enum DocumentPreviewPublication: Equatable, Sendable {
    case accepted(DocumentAcceptedCandidateBasis)
    case unchanged(DocumentAcceptedCandidateBasis)
    case superseded
    case cancelled
}

public enum DocumentAuthoringRuntimeError: Error, Equatable, Sendable {
    case authorSessionAlreadyActive
    case noActiveAuthorSession
    case authorSessionMismatch
    case previewValidationPending
    case noAcceptedCandidate
    case previewCaptureRevoked
    case documentClosed
}

/// Fixed value data from an accepted author candidate plus a temporary, separately revocable permit.
/// This is intentionally distinct from `DocumentSnapshot` save inputs: it cannot be passed to save APIs.
public struct DocumentPreviewCapture<Content: Sendable>: Sendable {
    public let documentID: DocumentID
    public let baseRevision: DocumentRevision
    public let content: Content
    public let sessionID: UUID
    public let candidateBasis: DocumentAcceptedCandidateBasis
    fileprivate let permitID: UUID

    fileprivate init(
        documentID: DocumentID,
        baseRevision: DocumentRevision,
        content: Content,
        sessionID: UUID,
        candidateBasis: DocumentAcceptedCandidateBasis,
        permitID: UUID
    ) {
        self.documentID = documentID
        self.baseRevision = baseRevision
        self.content = content
        self.sessionID = sessionID
        self.candidateBasis = candidateBasis
        self.permitID = permitID
    }
}

/// Actor-owned first authoring slice: one serialized history, one author session, validated candidates,
/// and revocable captures. Domain/resource closure rules remain the caller's responsibility.
public actor DocumentAuthoringRuntime<Content: Equatable & Sendable> {
    public typealias CandidateValidator = @Sendable (
        DocumentSnapshot<Content>,
        Content
    ) async throws -> Void

    private struct AcceptedCandidate: Sendable {
        let basis: DocumentAcceptedCandidateBasis
        let content: Content
        let permitID: UUID
    }

    private struct SessionState: Sendable {
        let handle: DocumentEditSession
        var latestRequestID: UUID?
        var accepted: AcceptedCandidate?
    }

    private var history: DocumentHistory<Content>
    private var activeSession: SessionState?
    private var isClosed = false

    public init(history: DocumentHistory<Content>) {
        self.history = history
    }

    public init(content: Content, documentID: DocumentID = DocumentID()) {
        history = DocumentHistory(content: content, documentID: documentID)
    }

    public func currentSnapshot() throws -> DocumentSnapshot<Content> {
        try ensureOpen()
        return history.current
    }

    public func callbackBasis() throws -> DocumentCallbackBasis {
        try ensureOpen()
        return history.callbackBasis
    }

    /// Captures committed content even while a preview session is active.
    public func captureCommittedForSave(
        to destination: SaveDestinationIdentity
    ) throws -> DocumentSaveCapture<Content> {
        try ensureOpen()
        return history.captureCommittedForSave(to: destination)
    }

    /// Forwards a publication receipt to committed history; preview values are never save inputs.
    @discardableResult
    public func acknowledgeSave(
        _ capture: DocumentSaveCapture<Content>,
        receipt: DocumentSavePublicationReceipt
    ) throws -> SaveAcknowledgement {
        try ensureOpen()
        return try history.acknowledgeSave(capture, receipt: receipt)
    }

    public func hasUnsavedChanges(for destination: SaveDestinationIdentity) throws -> Bool {
        try ensureOpen()
        return history.hasUnsavedChanges(for: destination)
    }

    public func beginEdit() throws -> DocumentEditSession {
        try ensureOpen()
        guard activeSession == nil else {
            throw DocumentAuthoringRuntimeError.authorSessionAlreadyActive
        }
        let session = DocumentEditSession(id: UUID(), base: history.callbackBasis)
        activeSession = SessionState(handle: session, latestRequestID: nil, accepted: nil)
        return session
    }

    /// Validates an immutable complete candidate outside the actor's serialized publication step.
    /// While validation is suspended, a later preview may publish; an older completion then returns
    /// `.superseded` and cannot replace that newer accepted candidate.
    public func preview(
        _ candidate: Content,
        session: DocumentEditSession,
        validate: @escaping CandidateValidator
    ) async throws -> DocumentPreviewPublication {
        try ensureOpen()
        guard var state = activeSession else {
            throw DocumentAuthoringRuntimeError.noActiveAuthorSession
        }
        try requireSession(session, matches: state)
        try history.validateCallback(session.base)

        let validationID = UUID()
        state.latestRequestID = validationID
        activeSession = state
        let baseSnapshot = history.current

        do {
            try await validate(baseSnapshot, candidate)
        } catch {
            guard var current = activeSession,
                  current.handle.id == session.id,
                  current.latestRequestID == validationID else {
                return .superseded
            }
            current.latestRequestID = nil
            activeSession = current
            if Task.isCancelled { return .cancelled }
            throw error
        }

        guard var current = activeSession,
              current.handle.id == session.id,
              current.latestRequestID == validationID else {
            return .superseded
        }
        if Task.isCancelled {
            current.latestRequestID = nil
            activeSession = current
            return .cancelled
        }
        try history.validateCallback(session.base)

        if let accepted = current.accepted, accepted.content == candidate {
            current.latestRequestID = nil
            activeSession = current
            return .unchanged(accepted.basis)
        }

        let basis = DocumentAcceptedCandidateBasis(
            sessionID: session.id,
            candidateID: UUID(),
            source: session.base
        )
        current.accepted = AcceptedCandidate(basis: basis, content: candidate, permitID: UUID())
        current.latestRequestID = nil
        activeSession = current
        return .accepted(basis)
    }

    public func capturePreview(
        session: DocumentEditSession,
        candidate: DocumentAcceptedCandidateBasis
    ) throws -> DocumentPreviewCapture<Content> {
        try ensureOpen()
        guard let state = activeSession else {
            throw DocumentAuthoringRuntimeError.noActiveAuthorSession
        }
        try requireSession(session, matches: state)
        try history.validateCallback(session.base)
        guard let accepted = state.accepted,
              accepted.basis == candidate,
              candidate.sessionID == session.id else {
            throw DocumentAuthoringRuntimeError.noAcceptedCandidate
        }
        return DocumentPreviewCapture(
            documentID: history.current.documentID,
            baseRevision: session.base.revision,
            content: accepted.content,
            sessionID: session.id,
            candidateBasis: accepted.basis,
            permitID: accepted.permitID
        )
    }

    /// Rechecks revocable eligibility immediately before a consumer begins using captured data.
    public func validatePreviewCapture(_ capture: DocumentPreviewCapture<Content>) throws {
        guard !isClosed else {
            throw DocumentAuthoringRuntimeError.previewCaptureRevoked
        }
        guard let state = activeSession,
              state.handle.id == capture.sessionID,
              let accepted = state.accepted,
              accepted.basis == capture.candidateBasis,
              accepted.permitID == capture.permitID else {
            throw DocumentAuthoringRuntimeError.previewCaptureRevoked
        }
        try history.validateCallback(capture.candidateBasis.source)
    }

    @discardableResult
    public func commit(
        session: DocumentEditSession,
        candidate: DocumentAcceptedCandidateBasis
    ) throws -> DocumentSnapshot<Content> {
        try ensureOpen()
        guard let state = activeSession else {
            throw DocumentAuthoringRuntimeError.noActiveAuthorSession
        }
        try requireSession(session, matches: state)
        guard state.latestRequestID == nil else {
            throw DocumentAuthoringRuntimeError.previewValidationPending
        }
        try history.validateCallback(session.base)
        guard let accepted = state.accepted, accepted.basis == candidate else {
            throw DocumentAuthoringRuntimeError.noAcceptedCandidate
        }
        let committed = try history.commit(accepted.content, basedOn: session.base.revision)
        activeSession = nil
        return committed
    }

    @discardableResult
    public func cancel(session: DocumentEditSession) throws -> DocumentSnapshot<Content> {
        try ensureOpen()
        guard let state = activeSession else {
            throw DocumentAuthoringRuntimeError.noActiveAuthorSession
        }
        try requireSession(session, matches: state)
        activeSession = nil
        return history.current
    }

    public func undo() throws -> DocumentSnapshot<Content> {
        try ensureHistoryActionAllowed()
        return try history.undo(basedOn: history.current.revision)
    }

    public func redo() throws -> DocumentSnapshot<Content> {
        try ensureHistoryActionAllowed()
        return try history.redo(basedOn: history.current.revision)
    }

    /// Closing revokes every preview capture. Fixed value data already returned remains readable.
    public func close() {
        activeSession = nil
        isClosed = true
    }

    private func ensureOpen() throws {
        guard !isClosed else { throw DocumentAuthoringRuntimeError.documentClosed }
    }

    private func ensureHistoryActionAllowed() throws {
        try ensureOpen()
        guard activeSession == nil else {
            throw DocumentAuthoringRuntimeError.authorSessionAlreadyActive
        }
    }

    private func requireSession(_ session: DocumentEditSession, matches state: SessionState) throws {
        guard session == state.handle else {
            throw DocumentAuthoringRuntimeError.authorSessionMismatch
        }
    }
}
