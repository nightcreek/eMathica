import Foundation
import DocumentModel

public typealias NotebookWorkspaceSnapshot = DocumentSnapshot<NotebookWorkspace>

public enum NotebookWorkspaceArchiveError: Error, Equatable, Sendable {
    case resourceLimitExceeded
    case unsupportedVersion(Int)
    case malformedArchive
}

/// Versioned value codec. It does not select a file destination or publish a Document save.
public enum NotebookWorkspaceArchive {
    /// Version 2 adds page-owned canvas content. Version 1 remains readable for migration.
    public static let currentVersion = 2
    private static let firstCompatibleVersion = 1
    public static let maximumArchiveBytes = 64 * 1024 * 1024

    private struct Envelope: Codable {
        let version: Int
        let workspace: NotebookWorkspace
    }

    private struct SnapshotEnvelope: Codable {
        let version: Int
        let documentID: UUID
        let revision: UInt64
        let workspace: NotebookWorkspace
    }

    public static func encode(_ workspace: NotebookWorkspace) throws -> Data {
        try workspace.validating()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(Envelope(version: currentVersion, workspace: workspace))
        guard data.count <= maximumArchiveBytes else { throw NotebookWorkspaceArchiveError.resourceLimitExceeded }
        return data
    }

    public static func decode(_ data: Data) throws -> NotebookWorkspace {
        guard data.count <= maximumArchiveBytes else { throw NotebookWorkspaceArchiveError.resourceLimitExceeded }
        let envelope: Envelope
        do {
            envelope = try JSONDecoder().decode(Envelope.self, from: data)
        } catch {
            throw NotebookWorkspaceArchiveError.malformedArchive
        }
        guard (firstCompatibleVersion...currentVersion).contains(envelope.version) else {
            throw NotebookWorkspaceArchiveError.unsupportedVersion(envelope.version)
        }
        do {
            try envelope.workspace.validating()
            return envelope.workspace
        } catch {
            throw NotebookWorkspaceArchiveError.malformedArchive
        }
    }

    /// Encodes a committed Document snapshot, retaining its in-memory document identity and revision.
    /// This remains a value archive; the host owns destination I/O and durable-save acknowledgement.
    public static func encode(_ snapshot: NotebookWorkspaceSnapshot) throws -> Data {
        try snapshot.content.validating()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(SnapshotEnvelope(
            version: currentVersion,
            documentID: snapshot.documentID.rawValue,
            revision: snapshot.revision.rawValue,
            workspace: snapshot.content
        ))
        guard data.count <= maximumArchiveBytes else { throw NotebookWorkspaceArchiveError.resourceLimitExceeded }
        return data
    }

    /// Compares persisted values, not runtime edit identities. In particular, opening a file
    /// gives every Formula a fresh basis while retaining exactly the same authored notation.
    /// Also compares the document ID, revision and all other fields in the snapshot envelope.
    public static func hasSamePersistedSnapshot(
        _ lhs: NotebookWorkspaceSnapshot, _ rhs: NotebookWorkspaceSnapshot
    ) throws -> Bool {
        guard lhs.documentID == rhs.documentID, lhs.revision == rhs.revision else { return false }
        if lhs == rhs { return true }
        return try encode(lhs) == encode(rhs)
    }

    public static func decodeSnapshot(_ data: Data) throws -> NotebookWorkspaceSnapshot {
        guard data.count <= maximumArchiveBytes else { throw NotebookWorkspaceArchiveError.resourceLimitExceeded }
        let envelope: SnapshotEnvelope
        do {
            envelope = try JSONDecoder().decode(SnapshotEnvelope.self, from: data)
        } catch {
            throw NotebookWorkspaceArchiveError.malformedArchive
        }
        guard (firstCompatibleVersion...currentVersion).contains(envelope.version) else {
            throw NotebookWorkspaceArchiveError.unsupportedVersion(envelope.version)
        }
        do {
            try envelope.workspace.validating()
            return DocumentSnapshot(
                documentID: DocumentID(rawValue: envelope.documentID),
                revision: DocumentRevision(rawValue: envelope.revision),
                content: envelope.workspace
            )
        } catch {
            throw NotebookWorkspaceArchiveError.malformedArchive
        }
    }
}
