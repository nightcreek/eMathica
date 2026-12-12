import DocumentModel
import DocumentRuntime
import Foundation

/// Retaining this value keeps the App activated security scope alive. Dropping it releases that scope.
public protocol SpaceDocumentAccessLease: AnyObject, Sendable {}

public struct SpaceDocumentDestination: Sendable {
    public let url: URL
    public let identity: SaveDestinationIdentity
    public let lease: any SpaceDocumentAccessLease

    public init(url: URL, identity: SaveDestinationIdentity, lease: any SpaceDocumentAccessLease) {
        self.url = url
        self.identity = identity
        self.lease = lease
    }
}

public struct SpaceOpenedDocument: Sendable {
    public let snapshot: DocumentSnapshot<[DocumentPartitionPayload]>
    public let destination: SpaceDocumentDestination

    public init(snapshot: DocumentSnapshot<[DocumentPartitionPayload]>, destination: SpaceDocumentDestination) {
        self.snapshot = snapshot
        self.destination = destination
    }
}

public struct SpaceDocumentSaveRequest: Sendable {
    public let metadata: DocumentSaveCaptureMetadata
    public let snapshot: DocumentSnapshot<[DocumentPartitionPayload]>
    public let expectedStoredSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>?
    let capture: DocumentSaveCapture<SpaceDocumentContent>

    init(metadata: DocumentSaveCaptureMetadata,
                     snapshot: DocumentSnapshot<[DocumentPartitionPayload]>,
                     expectedStoredSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>?,
                     capture: DocumentSaveCapture<SpaceDocumentContent>) {
        self.metadata = metadata
        self.snapshot = snapshot
        self.expectedStoredSnapshot = expectedStoredSnapshot
        self.capture = capture
    }
}

public struct SpaceDocumentPublication: Sendable {
    public let destination: SpaceDocumentDestination
    public let receipt: DocumentSavePublicationReceipt

    public init(destination: SpaceDocumentDestination, receipt: DocumentSavePublicationReceipt) {
        self.destination = destination
        self.receipt = receipt
    }
}

public enum SpaceDocumentHostError: Error, Equatable {
    case publicationDestinationMismatch
}

@MainActor
public protocol SpaceDocumentHost: AnyObject {
    func chooseDocumentToOpen() async throws -> SpaceOpenedDocument?
    func chooseDestinationForSave(current: SpaceDocumentDestination?) async throws -> SpaceDocumentDestination?
    func publish(_ request: SpaceDocumentSaveRequest, to destination: SpaceDocumentDestination) async throws -> SpaceDocumentPublication
}
