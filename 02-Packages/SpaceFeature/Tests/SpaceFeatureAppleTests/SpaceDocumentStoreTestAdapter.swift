import DocumentModel
import Persistence
import PersistenceFileSystem
import SpaceFeatureApple
import Foundation

private final class TestDocumentLease: SpaceDocumentAccessLease, Sendable {}

@MainActor
extension SpaceSpatialPointStore {
    func save(to url: URL) async throws {
        let destination = SpaceDocumentDestination(url: url,
            identity: DurableFilePublisher.destinationIdentity(for: url), lease: TestDocumentLease())
        let request = try makeSaveRequest(to: destination)
        let publication = try await Task.detached {
            let receipt = try DurableFilePublisher().publish(request.metadata, archiveSnapshot: request.snapshot,
                expecting: request.expectedStoredSnapshot, to: url)
            return SpaceDocumentPublication(destination: destination, receipt: receipt)
        }.value
        try acknowledgeSave(request, publication: publication)
    }
    func open(from url: URL) async throws {
        let archive = try await Task.detached { try DurableFilePublisher().reopen(url) }.value
        let snapshot = DocumentSnapshot(documentID: archive.documentID, revision: archive.revision,
            content: archive.content.map { DocumentPartitionPayload(identifier: $0.identifier,
                contentType: $0.contentType, version: $0.version, bytes: $0.bytes) })
        let destination = SpaceDocumentDestination(url: url,
            identity: DurableFilePublisher.destinationIdentity(for: url), lease: TestDocumentLease())
        try installOpenedDocument(SpaceOpenedDocument(snapshot: snapshot, destination: destination))
    }
}
