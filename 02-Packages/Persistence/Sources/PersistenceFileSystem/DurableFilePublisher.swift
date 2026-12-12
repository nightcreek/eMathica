import DocumentModel
@_spi(SavePublicationAdapter) import DocumentRuntime
import Foundation
import Persistence

#if canImport(Darwin)
import Darwin

/// macOS single-file publisher for committed Document captures.
/// The archive envelope remains experimental; this adapter does not define the .emathica schema.
/// `expecting` is the exact archive snapshot last read or published for this destination.
public struct DurableFilePublisher: Sendable {
    private static let lock = NSLock()

    public init() {}

    public func publish<Content: Sendable>(
        _ capture: DocumentSaveCapture<Content>,
        archiveSnapshot: DocumentSnapshot<[PartitionPayload]>,
        expecting expectedStoredSnapshot: DocumentSnapshot<[PartitionPayload]>?,
        to url: URL
    ) throws -> DocumentSavePublicationReceipt {
        guard url.isFileURL, capture.snapshot.documentID == archiveSnapshot.documentID,
              capture.snapshot.revision == archiveSnapshot.revision else {
            throw DurableFilePublisherError.captureMismatch
        }
        let destination = Self.normalized(url)
        guard capture.destination == SaveDestinationIdentity(token: destination.path) else {
            throw DurableFilePublisherError.destinationMismatch
        }
        return try coordinateAndPublish(capture.publicationMetadata, archiveSnapshot: archiveSnapshot,
                                        expecting: expectedStoredSnapshot, to: destination)
    }

    public func publish(
        _ capture: DocumentSaveCaptureMetadata,
        archiveSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>,
        expecting expectedStoredSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>?,
        to url: URL
    ) throws -> DocumentSavePublicationReceipt {
        guard url.isFileURL, capture.documentID == archiveSnapshot.documentID,
              capture.revision == archiveSnapshot.revision else {
            throw DurableFilePublisherError.captureMismatch
        }
        let destination = Self.normalized(url)
        guard capture.destination == SaveDestinationIdentity(token: destination.path) else {
            throw DurableFilePublisherError.destinationMismatch
        }

        let persistenceSnapshot = Self.archiveSnapshot(archiveSnapshot)
        let persistenceExpected = expectedStoredSnapshot.map(Self.archiveSnapshot)

        return try coordinateAndPublish(capture, archiveSnapshot: persistenceSnapshot,
                                        expecting: persistenceExpected, to: destination)
    }

    private func coordinateAndPublish(
        _ capture: DocumentSaveCaptureMetadata,
        archiveSnapshot: DocumentSnapshot<[PartitionPayload]>,
        expecting expectedStoredSnapshot: DocumentSnapshot<[PartitionPayload]>?,
        to destination: URL
    ) throws -> DocumentSavePublicationReceipt {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var publication: Result<DocumentSavePublicationReceipt, Error>?
        coordinator.coordinate(writingItemAt: destination, options: .forReplacing, error: &coordinationError) { coordinatedURL in
            publication = Result {
                try Self.publishCoordinated(
                    capture,
                    archiveSnapshot: archiveSnapshot,
                    expecting: expectedStoredSnapshot,
                    to: coordinatedURL
                )
            }
        }
        if let publication { return try publication.get() }
        if let coordinationError { throw coordinationError }
        throw DurableFilePublisherError.coordinationFailed
    }

    private static func publishCoordinated(
        _ capture: DocumentSaveCaptureMetadata,
        archiveSnapshot: DocumentSnapshot<[PartitionPayload]>,
        expecting expectedStoredSnapshot: DocumentSnapshot<[PartitionPayload]>?,
        to coordinatedURL: URL
    ) throws -> DocumentSavePublicationReceipt {
        let normalizedDestination = normalized(coordinatedURL)
        Self.lock.lock()
        defer { Self.lock.unlock() }

        try requireUnambiguousDestination(normalizedDestination)

        let archive = try SnapshotArchive.encode(archiveSnapshot)
        if FileManager.default.fileExists(atPath: normalizedDestination.path) {
            let existing = try Self.readArchive(at: normalizedDestination)
            guard existing.documentID == capture.documentID else {
                throw DurableFilePublisherError.destinationContainsAnotherDocument
            }
            guard existing.revision <= capture.revision else {
                throw DurableFilePublisherError.staleCapture
            }
            guard existing == expectedStoredSnapshot else {
                throw DurableFilePublisherError.conflict
            }
        } else if expectedStoredSnapshot != nil {
            throw DurableFilePublisherError.conflict
        }

        let directory = normalizedDestination.deletingLastPathComponent()
        let temporary = directory.appendingPathComponent(".\(normalizedDestination.lastPathComponent).tmp.\(UUID().uuidString)")
        let descriptor = temporary.path.withCString {
            Darwin.open($0, O_CREAT | O_EXCL | O_WRONLY, mode_t(S_IRUSR | S_IWUSR))
        }
        guard descriptor >= 0 else { throw DurableFilePublisherError.system(errno) }
        var replaced = false
        defer {
            _ = Darwin.close(descriptor)
            if !replaced { _ = temporary.path.withCString { Darwin.unlink($0) } }
        }

        do {
            try Self.writeAll(archive, to: descriptor)
        } catch let error as DurableFilePublisherError {
            throw error
        } catch {
            throw DurableFilePublisherError.writeFailed
        }
        guard Darwin.fsync(descriptor) == 0,
              Darwin.fcntl(descriptor, F_FULLFSYNC) == 0 else {
            throw DurableFilePublisherError.system(errno)
        }
        let renameResult = temporary.path.withCString { source in
            normalizedDestination.path.withCString { target in Darwin.rename(source, target) }
        }
        guard renameResult == 0 else { throw DurableFilePublisherError.system(errno) }
        replaced = true

        let directoryDescriptor = directory.path.withCString { Darwin.open($0, O_RDONLY) }
        guard directoryDescriptor >= 0 else { throw DurableFilePublisherError.publicationUnknown(errno) }
        defer { _ = Darwin.close(directoryDescriptor) }
        guard Darwin.fsync(directoryDescriptor) == 0 else {
            throw DurableFilePublisherError.publicationUnknown(errno)
        }

        return DocumentSavePublicationReceipt(
            destination: capture.destination,
            documentID: capture.documentID,
            revision: capture.revision,
            operationID: capture.operationID,
            status: .published(.fileAndDirectorySynced)
        )
    }

    private static func archiveSnapshot(_ snapshot: DocumentSnapshot<[DocumentPartitionPayload]>)
        -> DocumentSnapshot<[PartitionPayload]> {
        DocumentSnapshot(documentID: snapshot.documentID, revision: snapshot.revision,
                         content: snapshot.content.map { PartitionPayload(identifier: $0.identifier,
                             contentType: $0.contentType, version: $0.version, bytes: $0.bytes) })
    }

    public func reopen(_ url: URL) throws -> DocumentSnapshot<[PartitionPayload]> {
        guard url.isFileURL else { throw DurableFilePublisherError.destinationMismatch }
        let source = Self.normalized(url)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var result: Result<DocumentSnapshot<[PartitionPayload]>, Error>?
        coordinator.coordinate(readingItemAt: source, options: .withoutChanges, error: &coordinationError) { coordinatedURL in
            result = Result { try Self.readArchive(at: coordinatedURL) }
        }
        if let result { return try result.get() }
        if let coordinationError { throw coordinationError }
        throw DurableFilePublisherError.coordinationFailed
    }

    public static func destinationIdentity(for url: URL) -> SaveDestinationIdentity {
        SaveDestinationIdentity(token: normalized(url).path)
    }

    private static func normalized(_ url: URL) -> URL {
        let standardized = url.standardizedFileURL
        if FileManager.default.fileExists(atPath: standardized.path) {
            return standardized.resolvingSymlinksInPath()
        }
        return standardized.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(standardized.lastPathComponent)
    }

    private static func readArchive(at url: URL) throws -> DocumentSnapshot<[PartitionPayload]> {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard data.count <= SnapshotArchive.maximumArchiveBytes else {
            throw DurableFilePublisherError.archiveTooLarge
        }
        return try SnapshotArchive.decode(Array(data))
    }

    private static func requireUnambiguousDestination(_ url: URL) throws {
        var information = stat()
        let result = url.path.withCString { stat($0, &information) }
        if result == 0 {
            guard information.st_nlink <= 1 else {
                throw DurableFilePublisherError.targetIdentityUnknown
            }
        } else if errno != ENOENT {
            throw DurableFilePublisherError.targetIdentityUnknown
        }
    }

    private static func writeAll(_ bytes: [UInt8], to descriptor: Int32) throws {
        var offset = 0
        while offset < bytes.count {
            let written = bytes.withUnsafeBytes { raw in
                Darwin.write(descriptor, raw.baseAddress!.advanced(by: offset), bytes.count - offset)
            }
            if written < 0, errno == EINTR { continue }
            guard written > 0 else { throw DurableFilePublisherError.system(errno == 0 ? EIO : errno) }
            offset += written
        }
    }
}

public enum DurableFilePublisherError: Error, Equatable, Sendable, LocalizedError {
    case captureMismatch
    case destinationMismatch
    case destinationContainsAnotherDocument
    case staleCapture
    case conflict
    case targetIdentityUnknown
    case coordinationFailed
    case archiveTooLarge
    case writeFailed
    case system(Int32)
    case publicationUnknown(Int32)
    case unavailablePlatform
}
#else
public struct DurableFilePublisher: Sendable {
    public init() {}

    public func publish<Content: Sendable>(
        _ capture: DocumentSaveCapture<Content>,
        archiveSnapshot: DocumentSnapshot<[PartitionPayload]>,
        expecting expectedStoredSnapshot: DocumentSnapshot<[PartitionPayload]>?,
        to url: URL
    ) throws -> DocumentSavePublicationReceipt {
        throw DurableFilePublisherError.unavailablePlatform
    }

    public func publish(
        _ capture: DocumentSaveCaptureMetadata,
        archiveSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>,
        expecting expectedStoredSnapshot: DocumentSnapshot<[DocumentPartitionPayload]>?,
        to url: URL
    ) throws -> DocumentSavePublicationReceipt {
        throw DurableFilePublisherError.unavailablePlatform
    }

    public func reopen(_ url: URL) throws -> DocumentSnapshot<[PartitionPayload]> {
        throw DurableFilePublisherError.unavailablePlatform
    }

    public static func destinationIdentity(for url: URL) -> SaveDestinationIdentity {
        SaveDestinationIdentity(token: url.standardizedFileURL.path)
    }
}

public enum DurableFilePublisherError: Error, Equatable, Sendable, LocalizedError {
    case captureMismatch
    case destinationMismatch
    case destinationContainsAnotherDocument
    case staleCapture
    case conflict
    case coordinationFailed
    case archiveTooLarge
    case writeFailed
    case system(Int32)
    case publicationUnknown(Int32)
    case unavailablePlatform
}
#endif

public extension DurableFilePublisherError {
    var errorDescription: String? {
        switch self {
        case .conflict:
            "The document changed on disk after it was opened. Your current edits were not saved; use Save As to preserve them."
        case .targetIdentityUnknown:
            "The destination's file identity cannot be verified, for example because it has multiple hard links. Save As to a regular file path."
        default:
            nil
        }
    }
}
