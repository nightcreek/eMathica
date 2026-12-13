import DocumentModel
import Foundation
import Darwin
import NotebookFileCoordination

public enum NotebookWorkspaceFileSaveCondition: Sendable {
    case createOnly
    case replace(documentID: DocumentID, expectedRevision: DocumentRevision)
    case replaceExact(expectedSnapshot: NotebookWorkspaceSnapshot)
}

public enum NotebookWorkspaceFileStoreError: Error, Equatable, Sendable {
    case destinationAlreadyExists
    case sourceNotFound
    case staleDocument
    case documentIdentityMismatch
    case staleRevision
    case coordinationFailed(code: Int32)
}

/// Host-directed local file adapter for workspace snapshots. The host chooses URLs and security scope.
/// Atomic Data replacement provides visibility atomicity; this adapter does not claim fsync durability.
public actor NotebookWorkspaceFileStore {
    public init() {}

    public func load(at url: URL) throws -> NotebookWorkspaceSnapshot {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw NotebookWorkspaceFileStoreError.sourceNotFound
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        if let size = attributes[.size] as? NSNumber,
           size.uint64Value > UInt64(NotebookWorkspaceArchive.maximumArchiveBytes) {
            throw NotebookWorkspaceArchiveError.resourceLimitExceeded
        }
        let bytes = try Data(contentsOf: url)
        return try NotebookWorkspaceArchive.decodeSnapshot(bytes)
    }

    @discardableResult
    public func save(
        _ snapshot: NotebookWorkspaceSnapshot,
        at url: URL,
        condition: NotebookWorkspaceFileSaveCondition
    ) throws -> NotebookWorkspaceSnapshot {
        let bytes = try NotebookWorkspaceArchive.encode(snapshot)
        try withExclusiveCoordination(for: url) {
        switch condition {
        case .createOnly:
            guard !FileManager.default.fileExists(atPath: url.path) else {
                throw NotebookWorkspaceFileStoreError.destinationAlreadyExists
            }
            try publishCreateOnly(bytes, at: url)
        case .replace(let documentID, let expectedRevision):
            let current = try load(at: url)
            guard current.documentID == documentID,
                  snapshot.documentID == documentID else {
                throw NotebookWorkspaceFileStoreError.documentIdentityMismatch
            }
            guard current.revision == expectedRevision else {
                throw NotebookWorkspaceFileStoreError.staleRevision
            }
            guard snapshot.revision >= expectedRevision else {
                throw NotebookWorkspaceFileStoreError.staleRevision
            }
            if snapshot.revision == expectedRevision {
                guard try NotebookWorkspaceArchive.hasSamePersistedSnapshot(current, snapshot) else {
                    throw NotebookWorkspaceFileStoreError.staleRevision
                }
            }
            try bytes.write(to: url, options: .atomic)
        case .replaceExact(let expectedSnapshot):
            let current = try load(at: url)
            guard current.documentID == expectedSnapshot.documentID,
                  snapshot.documentID == expectedSnapshot.documentID else {
                throw NotebookWorkspaceFileStoreError.documentIdentityMismatch
            }
            guard snapshot.revision > expectedSnapshot.revision,
                  try NotebookWorkspaceArchive.hasSamePersistedSnapshot(current, expectedSnapshot) else {
                throw NotebookWorkspaceFileStoreError.staleRevision
            }
            try bytes.write(to: url, options: .atomic)
        }
        }
        return snapshot
    }

    /// Publishes a sibling temporary file by moving it into place. Foundation's move operation
    /// rejects an existing destination, closing the check-then-write overwrite window for create-only
    /// saves. The temporary and destination paths share a directory to keep publication on one volume.
    private func publishCreateOnly(_ bytes: Data, at destinationURL: URL) throws {
        let temporaryURL = destinationURL
            .deletingLastPathComponent()
            .appendingPathComponent(".\(destinationURL.lastPathComponent).\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temporaryURL) }

        try bytes.write(to: temporaryURL, options: .atomic)
        do {
            try FileManager.default.moveItem(at: temporaryURL, to: destinationURL)
        } catch {
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                throw NotebookWorkspaceFileStoreError.destinationAlreadyExists
            }
            throw error
        }
    }

    @discardableResult
    public func delete(
        at url: URL,
        expectingDocumentID documentID: DocumentID,
        expectedRevision: DocumentRevision
    ) throws -> NotebookWorkspaceSnapshot {
        try withExclusiveCoordination(for: url) {
            let current = try load(at: url)
            guard current.documentID == documentID else {
                throw NotebookWorkspaceFileStoreError.documentIdentityMismatch
            }
            guard current.revision == expectedRevision else {
                throw NotebookWorkspaceFileStoreError.staleRevision
            }
            try FileManager.default.removeItem(at: url)
            return current
        }
    }

    /// Copies the complete workspace value to a new Notebook and Document identity.
    @discardableResult
    public func copy(from sourceURL: URL, to destinationURL: URL) throws -> NotebookWorkspaceSnapshot {
        guard !FileManager.default.fileExists(atPath: destinationURL.path) else {
            throw NotebookWorkspaceFileStoreError.destinationAlreadyExists
        }
        let source = try load(at: sourceURL)
        let copy = try source.content.copying()
        let snapshot = DocumentSnapshot(
            documentID: DocumentID(), revision: .initial, content: copy
        )
        return try save(snapshot, at: destinationURL, condition: .createOnly)
    }

    /// Serializes check-and-replace operations across independent store instances and processes
    /// that address the same local file. The persistent hidden sidecar keeps a stable lock inode
    /// while the workspace itself is atomically replaced.
    private func withExclusiveCoordination<T>(for url: URL, _ operation: () throws -> T) throws -> T {
        let directory = url.deletingLastPathComponent().resolvingSymlinksInPath()
        let target = directory.appendingPathComponent(url.lastPathComponent).standardizedFileURL
        let lockURL = directory.appendingPathComponent(".\(target.lastPathComponent).notebook-lock")
        let descriptor = Darwin.open(lockURL.path, O_CREAT | O_RDWR | O_NOFOLLOW, mode_t(S_IRUSR | S_IWUSR))
        guard descriptor >= 0 else {
            throw NotebookWorkspaceFileStoreError.coordinationFailed(code: errno)
        }
        defer { _ = Darwin.close(descriptor) }

        let lockError = notebook_flock_lock(descriptor)
        guard lockError == 0 else {
            throw NotebookWorkspaceFileStoreError.coordinationFailed(code: lockError)
        }
        defer { _ = notebook_flock_unlock(descriptor) }
        return try operation()
    }
}
