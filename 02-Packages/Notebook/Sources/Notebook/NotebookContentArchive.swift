import DocumentModel
import Foundation

public enum NotebookContentArchiveError: Error, Equatable, Sendable {
    case resourceLimitExceeded
    case unsupportedVersion(Int)
    case malformedArchive
}

/// Bounded versioned codec for a committed formula-block content snapshot.
/// URL selection, file publication, and durable save acknowledgement remain host responsibilities.
public enum NotebookContentArchive {
    public static let currentVersion = 1
    public static let maximumArchiveBytes = 64 * 1024 * 1024

    private struct Envelope: Codable {
        let version: Int
        let documentID: UUID
        let revision: UInt64
        let content: NotebookContent
    }

    public static func encode(_ snapshot: NotebookSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(Envelope(
            version: currentVersion,
            documentID: snapshot.documentID.rawValue,
            revision: snapshot.revision.rawValue,
            content: snapshot.content
        ))
        guard data.count <= maximumArchiveBytes else {
            throw NotebookContentArchiveError.resourceLimitExceeded
        }
        return data
    }

    public static func decodeSnapshot(_ data: Data) throws -> NotebookSnapshot {
        guard data.count <= maximumArchiveBytes else {
            throw NotebookContentArchiveError.resourceLimitExceeded
        }
        let envelope: Envelope
        do {
            envelope = try JSONDecoder().decode(Envelope.self, from: data)
        } catch {
            throw NotebookContentArchiveError.malformedArchive
        }
        guard envelope.version == currentVersion else {
            throw NotebookContentArchiveError.unsupportedVersion(envelope.version)
        }
        return NotebookSnapshot(
            documentID: DocumentID(rawValue: envelope.documentID),
            revision: DocumentRevision(rawValue: envelope.revision),
            content: envelope.content
        )
    }
}
