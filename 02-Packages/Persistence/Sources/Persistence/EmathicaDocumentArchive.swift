import DocumentModel
import Foundation

/// Versioned native `.emathica` document envelope. Domain codecs remain injected by the host.
public enum EmathicaDocumentArchive {
    public static let fileExtension = "emathica"
    public static let formatIdentifier = "org.emathica.document"
    public static let currentVersion: UInt32 = 2
    public static let legacyVersion: UInt32 = 1
    /// Limits retained only for reading and writing legacy v1 archives.
    public static let maximumArchiveBytes = 64 * 1024 * 1024
    public static let maximumPayloadBytes = 32 * 1024 * 1024
    public static let maximumPartitions = 1_024
    private static let magic = Array("EMATHICA".utf8)
    private static let maximumStringBytes = 512
    private static let streamChunkBytes = 64 * 1024

    /// Encodes a legacy v1 archive in memory. Use `write(_:to:)` for automatic v1/v2 file output.
    public static func encode(_ snapshot: DocumentSnapshot<[PartitionPayload]>) throws -> Data {
        try validateMetadata(snapshot.content)
        guard fitsV1(snapshot.content) else { throw EmathicaDocumentArchiveError.resourceLimitExceeded }
        return encodeV1(snapshot)
    }

    /// Writes a small snapshot as v1, or a snapshot that exceeds v1 limits as a streamed v2 archive.
    /// This method writes to the supplied URL; callers needing atomic publication must use a temporary
    /// sibling and publish it only after this method returns successfully.
    public static func write(_ snapshot: DocumentSnapshot<[PartitionPayload]>, to url: URL) throws {
        try validateMetadata(snapshot.content)
        if fitsV1(snapshot.content) {
            try encodeV1(snapshot).write(to: url)
        } else {
            try writeV2(snapshot, to: url)
        }
    }

    /// Writes partitions produced in bounded chunks. Existing in-memory payload APIs remain unchanged.
    public static func write(_ snapshot: DocumentSnapshot<[StreamedPartitionPayload]>, to url: URL) throws {
        try validateStreamedMetadata(snapshot.content)
        try writeStreamed(snapshot, to: url, version: fitsV1(snapshot.content) ? legacyVersion : currentVersion)
    }

    /// Streamed file decoder. v1 retains its historical size limits; v2 has no product-level byte cap.
    public static func decode(from url: URL) throws -> DocumentSnapshot<[PartitionPayload]> {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let fileSize = attributes[.size] as? NSNumber else {
            throw EmathicaDocumentArchiveError.malformedArchive
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var reader = FileArchiveReader(handle: handle, length: fileSize.uint64Value)
        return try decode(from: &reader)
    }

    /// Decodes all nonselected partitions and delivers one selected payload in bounded chunks.
    /// CRC validation completes before this method returns; callers must not publish streamed state earlier.
    public static func decodeStreaming(
        from url: URL,
        streamingPartitionIdentifier: String,
        onPartitionChunk: (EmathicaDocumentArchiveMetadata.Partition, Data) throws -> Void
    ) throws -> StreamedArchiveDocumentSnapshot {
        try decodeStreaming(
            from: url,
            streamingPartitionIdentifiers: [streamingPartitionIdentifier],
            onPartitionChunk: onPartitionChunk
        )
    }

    /// Decodes every selected partition in bounded chunks while retaining all other partitions.
    /// No streamed candidate is valid for installation until this method returns successfully.
    public static func decodeStreaming(
        from url: URL,
        streamingPartitionIdentifiers: Set<String>,
        onPartitionChunk: (EmathicaDocumentArchiveMetadata.Partition, Data) throws -> Void
    ) throws -> StreamedArchiveDocumentSnapshot {
        guard !streamingPartitionIdentifiers.isEmpty else {
            throw EmathicaDocumentArchiveError.emptyStreamingSelection
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let fileSize = attributes[.size] as? NSNumber else {
            throw EmathicaDocumentArchiveError.malformedArchive
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var reader = FileArchiveReader(handle: handle, length: fileSize.uint64Value)
        guard try reader.take(magic.count) == magic else { throw EmathicaDocumentArchiveError.malformedArchive }
        let archiveVersion = UInt32(try reader.integer(width: 4))
        guard archiveVersion == legacyVersion || archiveVersion == currentVersion else {
            throw EmathicaDocumentArchiveError.unsupportedVersion(archiveVersion)
        }
        guard archiveVersion != legacyVersion || reader.length <= maximumArchiveBytes else {
            throw EmathicaDocumentArchiveError.resourceLimitExceeded
        }
        guard let uuid = UUID(uuidString: try reader.string(maximum: 64)) else {
            throw EmathicaDocumentArchiveError.malformedArchive
        }
        let revision = DocumentRevision(rawValue: try reader.integer(width: 8))
        let partitionCount = try reader.integer(width: 4)
        guard partitionCount <= maximumPartitions else { throw EmathicaDocumentArchiveError.resourceLimitExceeded }
        var seenIdentifiers = Set<String>()
        var partitions: [PartitionPayload] = []
        partitions.reserveCapacity(Int(partitionCount))
        var streamedPartitions: [EmathicaDocumentArchiveMetadata.Partition] = []
        streamedPartitions.reserveCapacity(streamingPartitionIdentifiers.count)
        for _ in 0 ..< partitionCount {
            let identifier = try reader.string(maximum: maximumStringBytes)
            let contentType = try reader.string(maximum: maximumStringBytes)
            let payloadVersion = UInt32(try reader.integer(width: 4))
            let size = try reader.integer(width: 8)
            guard !identifier.isEmpty, !contentType.isEmpty else {
                throw EmathicaDocumentArchiveError.malformedArchive
            }
            guard seenIdentifiers.insert(identifier).inserted else {
                throw EmathicaDocumentArchiveError.duplicatePartition(identifier)
            }
            guard size <= UInt64(Int.max),
                  archiveVersion != legacyVersion || size <= UInt64(maximumPayloadBytes) else {
                throw EmathicaDocumentArchiveError.resourceLimitExceeded
            }
            let isStreamed = streamingPartitionIdentifiers.contains(identifier)
            let descriptor = EmathicaDocumentArchiveMetadata.Partition(
                identifier: identifier, contentType: contentType, version: payloadVersion, payloadBytes: size
            )
            if isStreamed {
                streamedPartitions.append(descriptor)
            }
            var remaining = size
            var crc = CRC32.initialValue
            var payload: [UInt8] = []
            if !isStreamed { payload.reserveCapacity(Int(size)) }
            while remaining > 0 {
                let count = Int(min(remaining, UInt64(streamChunkBytes)))
                let chunk = try reader.takeData(count)
                if archiveVersion == currentVersion { crc = CRC32.update(crc, with: Array(chunk)) }
                if isStreamed {
                    try onPartitionChunk(descriptor, chunk)
                } else {
                    payload.append(contentsOf: chunk)
                }
                remaining -= UInt64(count)
            }
            if archiveVersion == currentVersion {
                let expectedCRC = UInt32(try reader.integer(width: 4))
                guard CRC32.finalize(crc) == expectedCRC else {
                    throw EmathicaDocumentArchiveError.checksumMismatch(identifier)
                }
            }
            if !isStreamed {
                partitions.append(PartitionPayload(
                    identifier: identifier, contentType: contentType, version: payloadVersion, bytes: payload
                ))
            }
        }
        guard reader.offset == reader.length else { throw EmathicaDocumentArchiveError.malformedArchive }
        try validateMetadata(partitions)
        return StreamedArchiveDocumentSnapshot(
            documentID: DocumentID(rawValue: uuid), revision: revision,
            partitions: partitions, streamedPartitions: streamedPartitions
        )
    }


    /// Reads archive identity and validates its complete framing/checksums without retaining payloads.
    public static func inspect(from url: URL) throws -> EmathicaDocumentArchiveMetadata {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let fileSize = attributes[.size] as? NSNumber else {
            throw EmathicaDocumentArchiveError.malformedArchive
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var reader = FileArchiveReader(handle: handle, length: fileSize.uint64Value)
        guard try reader.take(magic.count) == magic else { throw EmathicaDocumentArchiveError.malformedArchive }
        let version = UInt32(try reader.integer(width: 4))
        guard version == legacyVersion || version == currentVersion else {
            throw EmathicaDocumentArchiveError.unsupportedVersion(version)
        }
        guard version != legacyVersion || reader.length <= maximumArchiveBytes else {
            throw EmathicaDocumentArchiveError.resourceLimitExceeded
        }
        guard let uuid = UUID(uuidString: try reader.string(maximum: 64)) else {
            throw EmathicaDocumentArchiveError.malformedArchive
        }
        let revision = DocumentRevision(rawValue: try reader.integer(width: 8))
        let count = try reader.integer(width: 4)
        guard count <= maximumPartitions else { throw EmathicaDocumentArchiveError.resourceLimitExceeded }
        var partitions: [EmathicaDocumentArchiveMetadata.Partition] = []
        partitions.reserveCapacity(Int(count))
        var identifiers = Set<String>()
        for _ in 0..<count {
            let identifier = try reader.string(maximum: maximumStringBytes)
            let contentType = try reader.string(maximum: maximumStringBytes)
            let payloadVersion = UInt32(try reader.integer(width: 4))
            let size = try reader.integer(width: 8)
            guard !identifier.isEmpty, !contentType.isEmpty else { throw EmathicaDocumentArchiveError.malformedArchive }
            guard identifiers.insert(identifier).inserted else {
                throw EmathicaDocumentArchiveError.duplicatePartition(identifier)
            }
            let payloadLimit = version == legacyVersion ? UInt64(maximumPayloadBytes) : UInt64.max
            guard size <= payloadLimit else { throw EmathicaDocumentArchiveError.resourceLimitExceeded }
            var remaining = size
            var crc = CRC32.initialValue
            while remaining > 0 {
                let chunk = try reader.take(Int(min(remaining, UInt64(streamChunkBytes))))
                if version == currentVersion { crc = CRC32.update(crc, with: chunk) }
                remaining -= UInt64(chunk.count)
            }
            if version == currentVersion {
                let expectedCRC = UInt32(try reader.integer(width: 4))
                guard CRC32.finalize(crc) == expectedCRC else {
                    throw EmathicaDocumentArchiveError.checksumMismatch(identifier)
                }
            }
            partitions.append(.init(identifier: identifier, contentType: contentType, version: payloadVersion, payloadBytes: size))
        }
        guard reader.offset == reader.length else { throw EmathicaDocumentArchiveError.malformedArchive }
        return EmathicaDocumentArchiveMetadata(version: version, documentID: DocumentID(rawValue: uuid), revision: revision, partitions: partitions)
    }

    /// In-memory decoder for callers that already own the complete archive bytes.
    public static func decode(_ data: Data) throws -> DocumentSnapshot<[PartitionPayload]> {
        var reader = DataArchiveReader(data: data)
        return try decode(from: &reader)
    }

    private static func decode<R: ArchiveByteReader>(from reader: inout R) throws -> DocumentSnapshot<[PartitionPayload]> {
        guard try reader.take(magic.count) == magic else { throw EmathicaDocumentArchiveError.malformedArchive }
        let version = UInt32(try reader.integer(width: 4))
        switch version {
        case legacyVersion:
            guard reader.length <= maximumArchiveBytes else { throw EmathicaDocumentArchiveError.resourceLimitExceeded }
            return try decodeV1(from: &reader)
        case currentVersion:
            return try decodeV2(from: &reader)
        default:
            throw EmathicaDocumentArchiveError.unsupportedVersion(version)
        }
    }

    private static func decodeV1<R: ArchiveByteReader>(from reader: inout R) throws -> DocumentSnapshot<[PartitionPayload]> {
        guard let documentUUID = UUID(uuidString: try reader.string(maximum: 64)) else {
            throw EmathicaDocumentArchiveError.malformedArchive
        }
        let revision = DocumentRevision(rawValue: try reader.integer(width: 8))
        let partitionCount = try reader.integer(width: 4)
        guard partitionCount <= maximumPartitions else { throw EmathicaDocumentArchiveError.resourceLimitExceeded }
        var partitions: [PartitionPayload] = []
        partitions.reserveCapacity(Int(partitionCount))
        for _ in 0..<partitionCount {
            let identifier = try reader.string(maximum: maximumStringBytes)
            let contentType = try reader.string(maximum: maximumStringBytes)
            let payloadVersion = UInt32(try reader.integer(width: 4))
            let size = try reader.integer(width: 8)
            guard size <= maximumPayloadBytes, size <= UInt64(Int.max) else {
                throw EmathicaDocumentArchiveError.resourceLimitExceeded
            }
            partitions.append(PartitionPayload(
                identifier: identifier,
                contentType: contentType,
                version: payloadVersion,
                bytes: try reader.take(Int(size))
            ))
        }
        guard reader.offset == reader.length else { throw EmathicaDocumentArchiveError.malformedArchive }
        try validateMetadata(partitions)
        return DocumentSnapshot(documentID: DocumentID(rawValue: documentUUID), revision: revision, content: partitions)
    }

    private static func decodeV2<R: ArchiveByteReader>(from reader: inout R) throws -> DocumentSnapshot<[PartitionPayload]> {
        guard let documentUUID = UUID(uuidString: try reader.string(maximum: 64)) else {
            throw EmathicaDocumentArchiveError.malformedArchive
        }
        let revision = DocumentRevision(rawValue: try reader.integer(width: 8))
        let partitionCount = try reader.integer(width: 4)
        guard partitionCount <= maximumPartitions else { throw EmathicaDocumentArchiveError.resourceLimitExceeded }
        var partitions: [PartitionPayload] = []
        partitions.reserveCapacity(Int(partitionCount))
        for _ in 0..<partitionCount {
            let identifier = try reader.string(maximum: maximumStringBytes)
            let contentType = try reader.string(maximum: maximumStringBytes)
            let payloadVersion = UInt32(try reader.integer(width: 4))
            let size = try reader.integer(width: 8)
            guard size <= UInt64(Int.max) else { throw EmathicaDocumentArchiveError.resourceLimitExceeded }
            var payload: [UInt8] = []
            payload.reserveCapacity(min(Int(size), streamChunkBytes))
            var crc = CRC32.initialValue
            var remaining = size
            while remaining > 0 {
                let count = Int(min(remaining, UInt64(streamChunkBytes)))
                let chunk = try reader.take(count)
                crc = CRC32.update(crc, with: chunk)
                payload.append(contentsOf: chunk)
                remaining -= UInt64(count)
            }
            let expectedCRC = UInt32(try reader.integer(width: 4))
            guard CRC32.finalize(crc) == expectedCRC else {
                throw EmathicaDocumentArchiveError.checksumMismatch(identifier)
            }
            partitions.append(PartitionPayload(
                identifier: identifier,
                contentType: contentType,
                version: payloadVersion,
                bytes: payload
            ))
        }
        guard reader.offset == reader.length else { throw EmathicaDocumentArchiveError.malformedArchive }
        try validateMetadata(partitions)
        return DocumentSnapshot(documentID: DocumentID(rawValue: documentUUID), revision: revision, content: partitions)
    }

    static func writeV2(_ snapshot: DocumentSnapshot<[PartitionPayload]>, to url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw EmathicaDocumentArchiveError.cannotCreateFile
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.write(contentsOf: Data(magic))
        try handle.write(contentsOf: encodedInteger(UInt64(currentVersion), width: 4))
        try writeString(snapshot.documentID.rawValue.uuidString, to: handle)
        try handle.write(contentsOf: encodedInteger(snapshot.revision.rawValue, width: 8))
        try handle.write(contentsOf: encodedInteger(UInt64(snapshot.content.count), width: 4))
        for payload in snapshot.content {
            try writeString(payload.identifier, to: handle)
            try writeString(payload.contentType, to: handle)
            try handle.write(contentsOf: encodedInteger(UInt64(payload.version), width: 4))
            try handle.write(contentsOf: encodedInteger(UInt64(payload.bytes.count), width: 8))
            var crc = CRC32.initialValue
            var lowerBound = 0
            while lowerBound < payload.bytes.count {
                let upperBound = min(lowerBound + streamChunkBytes, payload.bytes.count)
                let chunk = Array(payload.bytes[lowerBound..<upperBound])
                crc = CRC32.update(crc, with: chunk)
                try handle.write(contentsOf: Data(chunk))
                lowerBound = upperBound
            }
            try handle.write(contentsOf: encodedInteger(UInt64(CRC32.finalize(crc)), width: 4))
        }
    }

    private static func writeStreamed(
        _ snapshot: DocumentSnapshot<[StreamedPartitionPayload]>, to url: URL, version: UInt32
    ) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw EmathicaDocumentArchiveError.cannotCreateFile
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.write(contentsOf: Data(magic))
        try handle.write(contentsOf: encodedInteger(UInt64(version), width: 4))
        try writeString(snapshot.documentID.rawValue.uuidString, to: handle)
        try handle.write(contentsOf: encodedInteger(snapshot.revision.rawValue, width: 8))
        try handle.write(contentsOf: encodedInteger(UInt64(snapshot.content.count), width: 4))
        for payload in snapshot.content {
            try writeString(payload.identifier, to: handle)
            try writeString(payload.contentType, to: handle)
            try handle.write(contentsOf: encodedInteger(UInt64(payload.version), width: 4))
            try handle.write(contentsOf: encodedInteger(payload.byteCount, width: 8))
            let state = StreamedPayloadWriteState(
                handle: handle, expectedByteCount: payload.byteCount, checksummed: version == currentVersion
            )
            try payload.writePayload(to: PartitionPayloadChunkSink { chunk in try state.write(chunk) })
            let checksum = try state.finish()
            if version == currentVersion {
                try handle.write(contentsOf: encodedInteger(UInt64(checksum), width: 4))
            }
        }
    }

    private static func encodeV1(_ snapshot: DocumentSnapshot<[PartitionPayload]>) -> Data {
        var bytes = magic
        append(UInt64(legacyVersion), width: 4, to: &bytes)
        appendString(snapshot.documentID.rawValue.uuidString, to: &bytes)
        append(snapshot.revision.rawValue, width: 8, to: &bytes)
        append(UInt64(snapshot.content.count), width: 4, to: &bytes)
        for payload in snapshot.content {
            appendString(payload.identifier, to: &bytes)
            appendString(payload.contentType, to: &bytes)
            append(UInt64(payload.version), width: 4, to: &bytes)
            append(UInt64(payload.bytes.count), width: 8, to: &bytes)
            bytes.append(contentsOf: payload.bytes)
        }
        return Data(bytes)
    }

    private static func fitsV1(_ partitions: [PartitionPayload]) -> Bool {
        guard partitions.count <= maximumPartitions else { return false }
        var required = magic.count + 4 + 4 + 36 + 8 + 4
        for payload in partitions {
            guard payload.bytes.count <= maximumPayloadBytes else { return false }
            let addition = 4 + payload.identifier.utf8.count + 4 + payload.contentType.utf8.count + 4 + 8 + payload.bytes.count
            guard addition <= maximumArchiveBytes - required else { return false }
            required += addition
        }
        return required <= maximumArchiveBytes
    }

    private static func fitsV1(_ partitions: [StreamedPartitionPayload]) -> Bool {
        guard partitions.count <= maximumPartitions else { return false }
        var required = magic.count + 4 + 4 + 36 + 8 + 4
        for payload in partitions {
            guard payload.byteCount <= UInt64(maximumPayloadBytes), payload.byteCount <= UInt64(Int.max) else { return false }
            let fixed = 4 + payload.identifier.utf8.count + 4 + payload.contentType.utf8.count + 4 + 8
            guard required <= maximumArchiveBytes, fixed <= maximumArchiveBytes - required else { return false }
            guard payload.byteCount <= UInt64(maximumArchiveBytes - required - fixed) else { return false }
            required += fixed + Int(payload.byteCount)
        }
        return required <= maximumArchiveBytes
    }

    private static func validateStreamedMetadata(_ partitions: [StreamedPartitionPayload]) throws {
        guard partitions.count <= maximumPartitions else { throw EmathicaDocumentArchiveError.resourceLimitExceeded }
        var identifiers = Set<String>()
        for partition in partitions {
            guard !partition.identifier.isEmpty, !partition.contentType.isEmpty else {
                throw EmathicaDocumentArchiveError.malformedArchive
            }
            guard partition.identifier.utf8.count <= maximumStringBytes,
                  partition.contentType.utf8.count <= maximumStringBytes else {
                throw EmathicaDocumentArchiveError.resourceLimitExceeded
            }
            guard identifiers.insert(partition.identifier).inserted else {
                throw EmathicaDocumentArchiveError.duplicatePartition(partition.identifier)
            }
        }
    }

    private static func validateMetadata(_ partitions: [PartitionPayload]) throws {
        guard partitions.count <= maximumPartitions else { throw EmathicaDocumentArchiveError.resourceLimitExceeded }
        var identifiers = Set<String>()
        for partition in partitions {
            guard !partition.identifier.isEmpty, !partition.contentType.isEmpty else {
                throw EmathicaDocumentArchiveError.malformedArchive
            }
            guard partition.identifier.utf8.count <= maximumStringBytes,
                  partition.contentType.utf8.count <= maximumStringBytes else {
                throw EmathicaDocumentArchiveError.resourceLimitExceeded
            }
            guard identifiers.insert(partition.identifier).inserted else {
                throw EmathicaDocumentArchiveError.duplicatePartition(partition.identifier)
            }
        }
    }

    private static func writeString(_ value: String, to handle: FileHandle) throws {
        let encoded = Array(value.utf8)
        try handle.write(contentsOf: encodedInteger(UInt64(encoded.count), width: 4))
        try handle.write(contentsOf: Data(encoded))
    }

    private static func encodedInteger(_ value: UInt64, width: Int) -> Data {
        var bytes: [UInt8] = []
        append(value, width: width, to: &bytes)
        return Data(bytes)
    }

    private final class StreamedPayloadWriteState: @unchecked Sendable {
        private let lock = NSLock()
        private let handle: FileHandle
        private let expectedByteCount: UInt64
        private let checksummed: Bool
        private var writtenByteCount: UInt64 = 0
        private var crc = CRC32.initialValue

        init(handle: FileHandle, expectedByteCount: UInt64, checksummed: Bool) {
            self.handle = handle
            self.expectedByteCount = expectedByteCount
            self.checksummed = checksummed
        }

        func write(_ chunk: Data) throws {
            lock.lock()
            defer { lock.unlock() }
            guard !chunk.isEmpty, chunk.count <= streamChunkBytes else {
                throw EmathicaDocumentArchiveError.invalidStreamedPayloadChunk
            }
            let (nextCount, overflow) = writtenByteCount.addingReportingOverflow(UInt64(chunk.count))
            guard !overflow, nextCount <= expectedByteCount else {
                throw EmathicaDocumentArchiveError.streamedPayloadLengthMismatch
            }
            try handle.write(contentsOf: chunk)
            writtenByteCount = nextCount
            if checksummed { crc = CRC32.update(crc, with: Array(chunk)) }
        }

        func finish() throws -> UInt32 {
            lock.lock()
            defer { lock.unlock() }
            guard writtenByteCount == expectedByteCount else {
                throw EmathicaDocumentArchiveError.streamedPayloadLengthMismatch
            }
            return checksummed ? CRC32.finalize(crc) : 0
        }
    }

    private static func append(_ value: UInt64, width: Int, to bytes: inout [UInt8]) {
        for index in 0..<width { bytes.append(UInt8(truncatingIfNeeded: value >> (index * 8))) }
    }

    private static func appendString(_ value: String, to bytes: inout [UInt8]) {
        let encoded = Array(value.utf8)
        append(UInt64(encoded.count), width: 4, to: &bytes)
        bytes.append(contentsOf: encoded)
    }

    private protocol ArchiveByteReader {
        var offset: UInt64 { get }
        var length: UInt64 { get }
        mutating func take(_ count: Int) throws -> [UInt8]

        mutating func integer(width: Int) throws -> UInt64
        mutating func string(maximum: Int) throws -> String
    }

    private struct DataArchiveReader: ArchiveByteReader {
        let data: Data
        var offset: UInt64 = 0
        var length: UInt64 { UInt64(data.count) }

        mutating func take(_ count: Int) throws -> [UInt8] {
            guard count >= 0, UInt64(count) <= length - offset else { throw EmathicaDocumentArchiveError.malformedArchive }
            let start = Int(offset)
            let end = start + count
            offset += UInt64(count)
            return Array(data[start..<end])
        }

        mutating func integer(width: Int) throws -> UInt64 {
            try take(width).enumerated().reduce(0) { $0 | (UInt64($1.element) << ($1.offset * 8)) }
        }

        mutating func string(maximum: Int) throws -> String {
            let count = try integer(width: 4)
            guard count <= UInt64(maximum) else { throw EmathicaDocumentArchiveError.resourceLimitExceeded }
            guard let value = String(bytes: try take(Int(count)), encoding: .utf8) else {
                throw EmathicaDocumentArchiveError.malformedArchive
            }
            return value
        }
    }

    private struct FileArchiveReader: ArchiveByteReader {
        let handle: FileHandle
        let length: UInt64
        var offset: UInt64 = 0

        mutating func take(_ count: Int) throws -> [UInt8] {
            Array(try takeData(count))
        }

        mutating func takeData(_ count: Int) throws -> Data {
            guard count >= 0, UInt64(count) <= length - offset else { throw EmathicaDocumentArchiveError.malformedArchive }
            var result = Data()
            result.reserveCapacity(min(count, streamChunkBytes))
            var remaining = count
            while remaining > 0 {
                let requested = min(remaining, streamChunkBytes)
                guard let chunk = try handle.read(upToCount: requested), !chunk.isEmpty else {
                    throw EmathicaDocumentArchiveError.malformedArchive
                }
                result.append(contentsOf: chunk)
                remaining -= chunk.count
                offset += UInt64(chunk.count)
            }
            return result
        }

        mutating func integer(width: Int) throws -> UInt64 {
            try take(width).enumerated().reduce(0) { $0 | (UInt64($1.element) << ($1.offset * 8)) }
        }

        mutating func string(maximum: Int) throws -> String {
            let count = try integer(width: 4)
            guard count <= UInt64(maximum) else { throw EmathicaDocumentArchiveError.resourceLimitExceeded }
            guard let value = String(bytes: try take(Int(count)), encoding: .utf8) else {
                throw EmathicaDocumentArchiveError.malformedArchive
            }
            return value
        }
    }

    private enum CRC32 {
        static let initialValue = UInt32.max
        private static let table: [UInt32] = (0..<256).map { value in
            var entry = UInt32(value)
            for _ in 0..<8 { entry = entry & 1 == 1 ? (entry >> 1) ^ 0xEDB88320 : entry >> 1 }
            return entry
        }

        static func update(_ crc: UInt32, with bytes: [UInt8]) -> UInt32 {
            bytes.reduce(crc) { value, byte in
                table[Int((value ^ UInt32(byte)) & 0xFF)] ^ (value >> 8)
            }
        }

        static func finalize(_ crc: UInt32) -> UInt32 { crc ^ UInt32.max }
    }
}

public struct EmathicaDocumentArchiveMetadata: Equatable, Sendable {
    public struct Partition: Equatable, Sendable {
        public let identifier: String
        public let contentType: String
        public let version: UInt32
        public let payloadBytes: UInt64

        fileprivate init(identifier: String, contentType: String, version: UInt32, payloadBytes: UInt64) {
            self.identifier = identifier
            self.contentType = contentType
            self.version = version
            self.payloadBytes = payloadBytes
        }
    }

    public let version: UInt32
    public let documentID: DocumentID
    public let revision: DocumentRevision
    public let partitions: [Partition]
}

public struct StreamedArchiveDocumentSnapshot: Sendable {
    public let documentID: DocumentID
    public let revision: DocumentRevision
    /// All retained partitions except `streamedPartitions`.
    public let partitions: [PartitionPayload]
    public let streamedPartitions: [EmathicaDocumentArchiveMetadata.Partition]
    /// Compatibility accessor for callers that select one streamed partition.
    public var streamedPartition: EmathicaDocumentArchiveMetadata.Partition? {
        streamedPartitions.count == 1 ? streamedPartitions[0] : nil
    }

    fileprivate init(
        documentID: DocumentID, revision: DocumentRevision,
        partitions: [PartitionPayload], streamedPartitions: [EmathicaDocumentArchiveMetadata.Partition]
    ) {
        self.documentID = documentID
        self.revision = revision
        self.partitions = partitions
        self.streamedPartitions = streamedPartitions
    }
}

public enum EmathicaDocumentArchiveError: Error, Equatable, Sendable {
    case malformedArchive
    case unsupportedVersion(UInt32)
    case duplicatePartition(String)
    case resourceLimitExceeded
    case checksumMismatch(String)
    case emptyStreamingSelection
    case cannotCreateFile
    case invalidStreamedPayloadChunk
    case streamedPayloadLengthMismatch
}
