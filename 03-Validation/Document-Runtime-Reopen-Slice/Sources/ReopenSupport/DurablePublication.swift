import DocumentModel
@_spi(SavePublicationAdapter) import DocumentRuntime
import Foundation
import Persistence

#if canImport(Darwin) || os(Linux)
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public enum PublicationCheckpoint: String, CaseIterable, Sendable {
    case beforeArchiveEncode
    case afterArchiveEncode
    case afterTempCreate
    case duringTempWrite
    case afterTempWriteBeforeFlush
    case afterFlushBeforeReplace
    case beforeAtomicReplace
    case afterAtomicReplace
    case afterDirectorySyncBeforeReceipt
}

public enum DurablePublicationFailureStage: String, Equatable, Sendable {
    case archiveEncode
    case tempCreate
    case write
    case flush
    case atomicReplace
    case directorySync
    case receipt
    case receiptMismatch
    case reopenDecode
    case supersededCapture
    case destinationMismatch
}

public enum DurablePublicationError: Error, Equatable, Sendable {
    case failed(stage: DurablePublicationFailureStage, systemCode: Int32?)
    /// The destination may already contain the new complete archive; the receipt was not confirmed.
    case publicationUnknown(stage: DurablePublicationFailureStage, systemCode: Int32?)
}

public struct DurablePublicationResult: Equatable, Sendable {
    public let receipt: DocumentSavePublicationReceipt
    public let archiveByteCount: Int
    public let archiveChecksum: UInt64
    public let wasDuplicateRevision: Bool
    public let timing: DurablePublicationTiming
}

public struct DurablePublicationTiming: Equatable, Sendable {
    public let archiveEncodeNanoseconds: UInt64
    public let tempWriteNanoseconds: UInt64
    public let flushNanoseconds: UInt64
    public let replaceNanoseconds: UInt64
    public let directorySyncNanoseconds: UInt64
    public let totalNanoseconds: UInt64
}

/// Validation adapter for same-directory temporary write, file sync, atomic rename,
/// containing-directory sync, then receipt creation. macOS additionally requests F_FULLFSYNC.
/// This is not the production file format API.
public final class DurableFilePublisher: @unchecked Sendable {
    public typealias FaultHook = @Sendable (PublicationCheckpoint) throws -> Void

    private static let publicationLock = NSLock()
    private let staleTemporaryAge: TimeInterval

    public init(staleTemporaryAge: TimeInterval = 24 * 60 * 60) {
        self.staleTemporaryAge = staleTemporaryAge
    }

    public func publish(
        _ capture: DocumentSaveCapture<[PartitionPayload]>,
        to destinationURL: URL,
        fault: FaultHook? = nil
    ) throws -> DurablePublicationResult {
        try publish(capture, archiveSnapshot: capture.snapshot, to: destinationURL, fault: fault)
    }

    /// Validation adapter overload for typed Document runtime content. The host supplies the
    /// encoded archive boundary value and it must match the captured document/revision exactly.
    public func publish<Content: Sendable>(
        _ capture: DocumentSaveCapture<Content>,
        archiveSnapshot: DocumentSnapshot<[PartitionPayload]>,
        to destinationURL: URL,
        fault: FaultHook? = nil
    ) throws -> DurablePublicationResult {
        let totalStart = DispatchTime.now().uptimeNanoseconds
        guard archiveSnapshot.documentID == capture.snapshot.documentID,
              archiveSnapshot.revision == capture.snapshot.revision else {
            throw DurablePublicationError.failed(stage: .receiptMismatch, systemCode: nil)
        }
        guard destinationURL.isFileURL else {
            throw DurablePublicationError.failed(stage: .destinationMismatch, systemCode: nil)
        }
        let normalizedURL = Self.normalizedDestinationURL(destinationURL)
        let destination = SaveDestinationIdentity(token: normalizedURL.path)
        guard destination == capture.destination else {
            throw DurablePublicationError.failed(stage: .destinationMismatch, systemCode: nil)
        }
        let directoryURL = normalizedURL.deletingLastPathComponent()
        let basename = normalizedURL.lastPathComponent

        // Process-local publication is serialized. Revision fencing prevents a late older
        // capture from replacing a newer destination. Cross-process writers remain unsupported.
        Self.publicationLock.lock()
        defer { Self.publicationLock.unlock() }

        cleanupStaleTemporaries(in: directoryURL, basename: basename)

        do { try fault?(.beforeArchiveEncode) }
        catch { throw failure(.archiveEncode, nil) }
        let archive: [UInt8]
        let encodeStart = DispatchTime.now().uptimeNanoseconds
        do { archive = try SnapshotArchive.encode(archiveSnapshot) }
        catch { throw failure(.archiveEncode, nil) }
        let encodeNanoseconds = DispatchTime.now().uptimeNanoseconds - encodeStart
        guard archive.count <= SnapshotArchive.maximumArchiveBytes else {
            throw failure(.archiveEncode, nil)
        }
        do { try fault?(.afterArchiveEncode) }
        catch { throw failure(.archiveEncode, nil) }

        var duplicateRevision = false
        if FileManager.default.fileExists(atPath: normalizedURL.path) {
            do {
                let currentBytes = try Data(contentsOf: normalizedURL, options: [.mappedIfSafe])
                let currentArchive = try SnapshotArchive.decode(Array(currentBytes))
                guard currentArchive.documentID == capture.snapshot.documentID else {
                    throw DurablePublicationError.failed(stage: .destinationMismatch, systemCode: nil)
                }
                guard currentArchive.revision <= capture.snapshot.revision else {
                    throw DurablePublicationError.failed(stage: .supersededCapture, systemCode: nil)
                }
                duplicateRevision = currentArchive.revision == capture.snapshot.revision
            } catch let error as DurablePublicationError { throw error }
            catch { throw failure(.reopenDecode, nil) }
        }

        let tempURL = directoryURL.appendingPathComponent(".\(basename).tmp.\(UUID().uuidString)")
        let tempFD = tempURL.path.withCString { platformOpen($0, O_CREAT | O_EXCL | O_WRONLY, mode_t(S_IRUSR | S_IWUSR)) }
        guard tempFD >= 0 else { throw failure(.tempCreate, errno) }
        var renamed = false
        defer {
            _ = platformClose(tempFD)
            if !renamed { _ = tempURL.path.withCString { platformUnlink($0) } }
        }
        do { try fault?(.afterTempCreate) }
        catch { throw failure(.tempCreate, nil) }

        let bytes = archive
        let split = bytes.count > 1 ? bytes.count / 2 : bytes.count
        let writeStart = DispatchTime.now().uptimeNanoseconds
        do {
            try writeAll(Array(bytes[..<split]), to: tempFD)
            try fault?(.duringTempWrite)
            try writeAll(Array(bytes[split...]), to: tempFD)
        } catch let error as POSIXWriteError {
            throw failure(.write, error.code)
        } catch {
            throw failure(.write, nil)
        }
        let writeNanoseconds = DispatchTime.now().uptimeNanoseconds - writeStart
        do { try fault?(.afterTempWriteBeforeFlush) }
        catch { throw failure(.flush, nil) }

        let flushStart = DispatchTime.now().uptimeNanoseconds
        guard platformFsync(tempFD) == 0 else { throw failure(.flush, errno) }
#if canImport(Darwin)
        guard Darwin.fcntl(tempFD, F_FULLFSYNC) == 0 else { throw failure(.flush, errno) }
#endif
        let flushNanoseconds = DispatchTime.now().uptimeNanoseconds - flushStart
        do { try fault?(.afterFlushBeforeReplace) }
        catch { throw failure(.flush, nil) }
        do { try fault?(.beforeAtomicReplace) }
        catch { throw failure(.atomicReplace, nil) }

        let replaceStart = DispatchTime.now().uptimeNanoseconds
        let replaceResult = tempURL.path.withCString { source in
            normalizedURL.path.withCString { target in platformRename(source, target) }
        }
        guard replaceResult == 0 else { throw failure(.atomicReplace, errno) }
        let replaceNanoseconds = DispatchTime.now().uptimeNanoseconds - replaceStart
        renamed = true
        do { try fault?(.afterAtomicReplace) }
        catch { throw DurablePublicationError.publicationUnknown(stage: .directorySync, systemCode: nil) }

        let directoryFD = directoryURL.path.withCString { platformOpen($0, O_RDONLY, 0) }
        guard directoryFD >= 0 else {
            throw DurablePublicationError.publicationUnknown(stage: .directorySync, systemCode: errno)
        }
        defer { _ = platformClose(directoryFD) }
        let directorySyncStart = DispatchTime.now().uptimeNanoseconds
        guard platformFsync(directoryFD) == 0 else {
            throw DurablePublicationError.publicationUnknown(stage: .directorySync, systemCode: errno)
        }
        let directorySyncNanoseconds = DispatchTime.now().uptimeNanoseconds - directorySyncStart
        do { try fault?(.afterDirectorySyncBeforeReceipt) }
        catch { throw DurablePublicationError.publicationUnknown(stage: .receipt, systemCode: nil) }

        let receipt = DocumentSavePublicationReceipt(
            destination: destination,
            documentID: capture.snapshot.documentID,
            revision: capture.snapshot.revision,
            operationID: capture.operationID,
            status: .published(.fileAndDirectorySynced)
        )
        return DurablePublicationResult(
            receipt: receipt,
            archiveByteCount: archive.count,
            archiveChecksum: Self.checksum(archive),
            wasDuplicateRevision: duplicateRevision,
            timing: DurablePublicationTiming(
                archiveEncodeNanoseconds: encodeNanoseconds,
                tempWriteNanoseconds: writeNanoseconds,
                flushNanoseconds: flushNanoseconds,
                replaceNanoseconds: replaceNanoseconds,
                directorySyncNanoseconds: directorySyncNanoseconds,
                totalNanoseconds: DispatchTime.now().uptimeNanoseconds - totalStart
            )
        )
    }

    public func acknowledge<Content: Equatable & Sendable>(
        _ capture: DocumentSaveCapture<Content>,
        result: DurablePublicationResult,
        in history: inout DocumentHistory<Content>
    ) throws -> SaveAcknowledgement {
        do { return try history.acknowledgeSave(capture, receipt: result.receipt) }
        catch { throw DurablePublicationError.failed(stage: .receiptMismatch, systemCode: nil) }
    }

    public func reopen(_ url: URL) throws -> DocumentSnapshot<[PartitionPayload]> {
        do {
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            guard data.count <= SnapshotArchive.maximumArchiveBytes else { throw SnapshotArchiveError.resourceLimitExceeded }
            return try SnapshotArchive.decode(Array(data))
        } catch {
            throw DurablePublicationError.failed(stage: .reopenDecode, systemCode: nil)
        }
    }

    private func cleanupStaleTemporaries(in directory: URL, basename: String) {
        let prefix = ".\(basename).tmp."
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return }
        let cutoff = Date().addingTimeInterval(-staleTemporaryAge)
        for entry in entries where entry.lastPathComponent.hasPrefix(prefix) {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: entry.path),
                  let modified = attributes[.modificationDate] as? Date,
                  modified < cutoff else { continue }
            _ = entry.path.withCString { platformUnlink($0) }
        }
    }

    private func writeAll(_ bytes: [UInt8], to fd: Int32) throws {
        var offset = 0
        while offset < bytes.count {
            let written = bytes.withUnsafeBytes { rawBuffer in
                platformWrite(fd, rawBuffer.baseAddress!.advanced(by: offset), bytes.count - offset)
            }
            if written < 0 {
                if errno == EINTR { continue }
                throw POSIXWriteError(code: errno)
            }
            guard written > 0 else { throw POSIXWriteError(code: EIO) }
            offset += written
        }
    }

    private func failure(_ stage: DurablePublicationFailureStage, _ code: Int32?) -> DurablePublicationError {
        .failed(stage: stage, systemCode: code)
    }

    public static func destinationIdentity(for url: URL) -> SaveDestinationIdentity {
        SaveDestinationIdentity(token: normalizedDestinationURL(url).path)
    }

    private static func normalizedDestinationURL(_ url: URL) -> URL {
        let standardized = url.standardizedFileURL
        if FileManager.default.fileExists(atPath: standardized.path) {
            return standardized.resolvingSymlinksInPath()
        }
        let resolvedParent = standardized.deletingLastPathComponent().resolvingSymlinksInPath()
        return resolvedParent.appendingPathComponent(standardized.lastPathComponent)
    }

    public static func checksum(_ bytes: [UInt8]) -> UInt64 {
        bytes.reduce(UInt64(0xcbf29ce484222325)) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
    }
}

private struct POSIXWriteError: Error {
    let code: Int32
}
private func platformOpen(_ path: UnsafePointer<CChar>, _ flags: Int32, _ mode: mode_t) -> Int32 {
#if canImport(Darwin)
    Darwin.open(path, flags, mode)
#else
    Glibc.open(path, flags, mode)
#endif
}
private func platformWrite(_ fd: Int32, _ bytes: UnsafeRawPointer, _ count: Int) -> Int {
#if canImport(Darwin)
    Darwin.write(fd, bytes, count)
#else
    Glibc.write(fd, bytes, count)
#endif
}
private func platformFsync(_ fd: Int32) -> Int32 {
#if canImport(Darwin)
    Darwin.fsync(fd)
#else
    Glibc.fsync(fd)
#endif
}
private func platformClose(_ fd: Int32) -> Int32 {
#if canImport(Darwin)
    Darwin.close(fd)
#else
    Glibc.close(fd)
#endif
}
private func platformUnlink(_ path: UnsafePointer<CChar>) -> Int32 {
#if canImport(Darwin)
    Darwin.unlink(path)
#else
    Glibc.unlink(path)
#endif
}
private func platformRename(_ source: UnsafePointer<CChar>, _ target: UnsafePointer<CChar>) -> Int32 {
#if canImport(Darwin)
    Darwin.rename(source, target)
#else
    Glibc.rename(source, target)
#endif
}
#else
public enum DurablePublicationUnavailable: Error {
    case platformAdapterUnavailable
}
#endif
