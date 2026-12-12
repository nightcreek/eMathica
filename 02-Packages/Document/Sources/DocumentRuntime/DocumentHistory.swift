import Foundation
import DocumentModel

public enum DocumentHistoryError: Error, Equatable, Sendable {
    case staleRevision(expected: DocumentRevision, actual: DocumentRevision)
    case staleRuntimeInstance
    case noUndo
    case noRedo
    case revisionExhausted
    case saveCaptureFromDifferentRuntime
    case saveReceiptMismatch
    case saveNotDurable
    case supersededSaveReceipt
}

/// Opaque identity for a normalized save destination supplied by its storage adapter.
public struct SaveDestinationIdentity: Hashable, Sendable {
    public let token: String

    public init(token: String) {
        self.token = token
    }
}

public enum SaveDurability: Equatable, Sendable {
    case atomicVisibilityOnly
    case fileAndDirectorySynced
}

public enum SavePublicationStage: String, Equatable, Sendable {
    case archiveEncode
    case tempCreate
    case write
    case flush
    case atomicReplace
    case directorySync
    case receipt
}

public enum SavePublicationStatus: Equatable, Sendable {
    case published(SaveDurability)
    case failed(SavePublicationStage)
    case unknown(SavePublicationStage)
}

/// A non-persisted, runtime-qualified capture of committed content for one destination.
public struct DocumentSaveCapture<Content: Sendable>: Sendable {
    public let snapshot: DocumentSnapshot<Content>
    public let destination: SaveDestinationIdentity
    public let operationID: UUID
    fileprivate let runtimeInstanceID: DocumentRuntimeInstanceID

    /// A non-forgeable, content-free projection for a publication host.
    public var publicationMetadata: DocumentSaveCaptureMetadata {
        DocumentSaveCaptureMetadata(destination: destination, documentID: snapshot.documentID,
                                    revision: snapshot.revision, operationID: operationID)
    }

    fileprivate init(
        snapshot: DocumentSnapshot<Content>,
        destination: SaveDestinationIdentity,
        operationID: UUID,
        runtimeInstanceID: DocumentRuntimeInstanceID
    ) {
        self.snapshot = snapshot
        self.destination = destination
        self.operationID = operationID
        self.runtimeInstanceID = runtimeInstanceID
    }
}

public struct DocumentSaveCaptureMetadata: Equatable, Sendable {
    public let destination: SaveDestinationIdentity
    public let documentID: DocumentID
    public let revision: DocumentRevision
    public let operationID: UUID

    fileprivate init(destination: SaveDestinationIdentity, documentID: DocumentID,
                     revision: DocumentRevision, operationID: UUID) {
        self.destination = destination
        self.documentID = documentID
        self.revision = revision
        self.operationID = operationID
    }
}

/// Adapter result. Only `.published(.fileAndDirectorySynced)` qualifies for save acknowledgement.
public struct DocumentSavePublicationReceipt: Equatable, Sendable {
    public let destination: SaveDestinationIdentity
    public let documentID: DocumentID
    public let revision: DocumentRevision
    public let operationID: UUID
    public let status: SavePublicationStatus

    @_spi(SavePublicationAdapter) public init(
        destination: SaveDestinationIdentity,
        documentID: DocumentID,
        revision: DocumentRevision,
        operationID: UUID,
        status: SavePublicationStatus
    ) {
        self.destination = destination
        self.documentID = documentID
        self.revision = revision
        self.operationID = operationID
        self.status = status
    }
}

public struct SaveAcknowledgement: Equatable, Sendable {
    public let destination: SaveDestinationIdentity
    public let savedRevision: DocumentRevision
    public let currentRevision: DocumentRevision
    public let currentRevisionIsSaved: Bool
}

/// Opaque identity for one live DocumentRuntime installation. It is never persisted.
public struct DocumentRuntimeInstanceID: Hashable, Sendable {
    private let rawValue: UUID

    fileprivate init() {
        rawValue = UUID()
    }
}

/// Basis captured by an asynchronous callback that may later return to a live Document.
public struct DocumentCallbackBasis: Hashable, Sendable {
    public let runtimeInstanceID: DocumentRuntimeInstanceID
    public let documentID: DocumentID
    public let revision: DocumentRevision

    fileprivate init(
        runtimeInstanceID: DocumentRuntimeInstanceID,
        documentID: DocumentID,
        revision: DocumentRevision
    ) {
        self.runtimeInstanceID = runtimeInstanceID
        self.documentID = documentID
        self.revision = revision
    }
}

/// Minimal committed-value history. It owns snapshots, not domain-specific edit rules.
public struct DocumentHistory<Content: Equatable & Sendable>: Sendable {
    public private(set) var current: DocumentSnapshot<Content>
    /// Changes when a new live runtime is installed, including restoration of the same saved ID/revision.
    public let runtimeInstanceID: DocumentRuntimeInstanceID
    public var callbackBasis: DocumentCallbackBasis {
        DocumentCallbackBasis(
            runtimeInstanceID: runtimeInstanceID,
            documentID: current.documentID,
            revision: current.revision
        )
    }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    /// Every content value currently retained by this live history, including current,
    /// undo, and redo branches. Hosts can use this when deciding whether referenced assets
    /// remain reachable through an in-memory history session.
    public var retainedContents: [Content] { undoStack + [current.content] + redoStack }

    private var undoStack: [Content] = []
    private var redoStack: [Content] = []
    private var savedRevisions: [SaveDestinationIdentity: DocumentRevision] = [:]

    public init(content: Content, documentID: DocumentID = DocumentID()) {
        runtimeInstanceID = DocumentRuntimeInstanceID()
        current = DocumentSnapshot(
            documentID: documentID,
            revision: .initial,
            content: content
        )
    }

    /// Starts a new live history from an explicitly restored snapshot.
    /// The saved ID/revision are retained, while undo/redo and all prior runtime state are absent.
    /// DRAFT: validation of decoded domain content belongs to the restore integration owner.
    public init(restoring snapshot: DocumentSnapshot<Content>) {
        runtimeInstanceID = DocumentRuntimeInstanceID()
        current = snapshot
    }

    /// Rejects a callback unless both its live installation and captured revision are current.
    public func validateCallback(_ basis: DocumentCallbackBasis) throws {
        guard basis.runtimeInstanceID == runtimeInstanceID else {
            throw DocumentHistoryError.staleRuntimeInstance
        }
        guard basis.documentID == current.documentID else {
            throw DocumentHistoryError.staleRuntimeInstance
        }
        try validate(basis.revision)
    }

    /// Commits one complete candidate against the exact captured revision.
    /// Equal content is a no-op and does not create history or advance the revision.
    @discardableResult
    public mutating func commit(
        _ candidate: Content,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<Content> {
        try validate(expectedRevision)
        guard candidate != current.content else { return current }
        let revision = try nextRevision()
        undoStack.append(current.content)
        redoStack.removeAll(keepingCapacity: true)
        current = DocumentSnapshot(
            documentID: current.documentID,
            revision: revision,
            content: candidate
        )
        return current
    }

    /// Restores the prior committed author value and advances the live revision.
    @discardableResult
    public mutating func undo(
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<Content> {
        try validate(expectedRevision)
        guard let previous = undoStack.last else { throw DocumentHistoryError.noUndo }
        let revision = try nextRevision()
        undoStack.removeLast()
        redoStack.append(current.content)
        current = DocumentSnapshot(
            documentID: current.documentID,
            revision: revision,
            content: previous
        )
        return current
    }

    /// Reapplies the next committed author value and advances the live revision.
    @discardableResult
    public mutating func redo(
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<Content> {
        try validate(expectedRevision)
        guard let next = redoStack.last else { throw DocumentHistoryError.noRedo }
        let revision = try nextRevision()
        redoStack.removeLast()
        undoStack.append(current.content)
        current = DocumentSnapshot(
            documentID: current.documentID,
            revision: revision,
            content: next
        )
        return current
    }

    /// Captures exactly the current committed snapshot for an adapter-normalized destination.
    /// The capture is runtime-local and must not be persisted.
    public func captureCommittedForSave(
        to destination: SaveDestinationIdentity
    ) -> DocumentSaveCapture<Content> {
        DocumentSaveCapture(
            snapshot: current,
            destination: destination,
            operationID: UUID(),
            runtimeInstanceID: runtimeInstanceID
        )
    }

    /// Records a save only when a matching adapter receipt confirms durable publication.
    /// A delayed older receipt cannot move a destination's saved revision backward.
    @discardableResult
    public mutating func acknowledgeSave(
        _ capture: DocumentSaveCapture<Content>,
        receipt: DocumentSavePublicationReceipt
    ) throws -> SaveAcknowledgement {
        guard capture.runtimeInstanceID == runtimeInstanceID,
              capture.snapshot.documentID == current.documentID else {
            throw DocumentHistoryError.saveCaptureFromDifferentRuntime
        }
        guard receipt.destination == capture.destination,
              receipt.documentID == capture.snapshot.documentID,
              receipt.revision == capture.snapshot.revision,
              receipt.operationID == capture.operationID else {
            throw DocumentHistoryError.saveReceiptMismatch
        }
        guard receipt.status == .published(.fileAndDirectorySynced) else {
            throw DocumentHistoryError.saveNotDurable
        }
        if let saved = savedRevisions[capture.destination], saved > capture.snapshot.revision {
            throw DocumentHistoryError.supersededSaveReceipt
        }
        savedRevisions[capture.destination] = capture.snapshot.revision
        return SaveAcknowledgement(
            destination: capture.destination,
            savedRevision: capture.snapshot.revision,
            currentRevision: current.revision,
            currentRevisionIsSaved: current.revision == capture.snapshot.revision
        )
    }

    public func savedRevision(for destination: SaveDestinationIdentity) -> DocumentRevision? {
        savedRevisions[destination]
    }

    public func hasUnsavedChanges(for destination: SaveDestinationIdentity) -> Bool {
        savedRevisions[destination] != current.revision
    }

    /// Records the current committed revision as the baseline after an archive has been
    /// successfully read, decoded, and admitted from this destination. This records source
    /// provenance; it does not claim that this process published or synchronized the file.
    public mutating func recordRestoredSnapshot(from destination: SaveDestinationIdentity) {
        savedRevisions[destination] = current.revision
    }

    private func validate(_ expectedRevision: DocumentRevision) throws {
        guard expectedRevision == current.revision else {
            throw DocumentHistoryError.staleRevision(
                expected: expectedRevision,
                actual: current.revision
            )
        }
    }

    private func nextRevision() throws -> DocumentRevision {
        let (rawValue, overflow) = current.revision.rawValue.addingReportingOverflow(1)
        guard !overflow else { throw DocumentHistoryError.revisionExhausted }
        return DocumentRevision(rawValue: rawValue)
    }
}
