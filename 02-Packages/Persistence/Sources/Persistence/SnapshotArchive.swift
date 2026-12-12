import DocumentModel
import Foundation

/// DRAFT: a domain payload at the archive boundary, not a decoded runtime value.
/// Unknown payloads can be retained exactly without granting edit/reference/resource capabilities.
public struct PartitionPayload: Equatable, Sendable {
    public let identifier: String
    public let contentType: String
    public let version: UInt32
    public let bytes: [UInt8]

    public init(identifier: String, contentType: String, version: UInt32, bytes: [UInt8]) {
        self.identifier = identifier
        self.contentType = contentType
        self.version = version
        self.bytes = bytes
    }
}

/// A sink for bounded chunks emitted by a streamed archive partition source.
public struct PartitionPayloadChunkSink: Sendable {
    private let writeChunk: @Sendable (Data) throws -> Void

    public init(writeChunk: @escaping @Sendable (Data) throws -> Void) {
        self.writeChunk = writeChunk
    }

    public func write(_ chunk: Data) throws {
        try writeChunk(chunk)
    }
}

/// A known-length partition whose bytes are produced incrementally while an archive is written.
/// The producer must emit exactly `byteCount` bytes and use chunks no larger than 64 KiB.
public struct StreamedPartitionPayload: Sendable {
    public let identifier: String
    public let contentType: String
    public let version: UInt32
    public let byteCount: UInt64
    private let produce: @Sendable (PartitionPayloadChunkSink) throws -> Void

    public init(
        identifier: String,
        contentType: String,
        version: UInt32,
        byteCount: UInt64,
        produce: @escaping @Sendable (PartitionPayloadChunkSink) throws -> Void
    ) {
        self.identifier = identifier
        self.contentType = contentType
        self.version = version
        self.byteCount = byteCount
        self.produce = produce
    }

    public func writePayload(to sink: PartitionPayloadChunkSink) throws {
        try produce(sink)
    }
}

/// DRAFT: a fixed, typed codec supplied by the integration owner. No global catalog is used.
public struct PersistenceCodec<Value: Sendable>: Sendable {
    public let identifier: String
    public let contentType: String
    public let version: UInt32
    private let encodeValue: @Sendable (Value) throws -> [UInt8]
    private let decodeValue: @Sendable ([UInt8]) throws -> Value

    public init(
        identifier: String, contentType: String, version: UInt32,
        encode: @escaping @Sendable (Value) throws -> [UInt8],
        decode: @escaping @Sendable ([UInt8]) throws -> Value
    ) {
        self.identifier = identifier
        self.contentType = contentType
        self.version = version
        encodeValue = encode
        decodeValue = decode
    }

    public func encode(_ value: Value) throws -> PartitionPayload {
        PartitionPayload(identifier: identifier, contentType: contentType, version: version, bytes: try encodeValue(value))
    }

    public func decode(_ payload: PartitionPayload) throws -> Value {
        guard payload.identifier == identifier, payload.contentType == contentType,
              payload.version == version else { throw SnapshotArchiveError.codecMismatch(payload.identifier) }
        return try decodeValue(payload.bytes)
    }
}

public enum SnapshotArchiveError: Error, Equatable, Sendable {
    case malformedArchive
    case unsupportedEnvelopeVersion(UInt32)
    case duplicatePartition(String)
    case codecMismatch(String)
    case resourceLimitExceeded
}

/// DRAFT: bounded low-level archive codec. This is an experimental envelope, not the
/// final .emathica schema, a committed-capture capability, or a durable publication receipt.
/// The host must supply a committed snapshot; this layer cannot prove that provenance.
public enum SnapshotArchive {
    public static func encode(_ snapshot: DocumentSnapshot<[DocumentPartitionPayload]>) throws -> [UInt8] {
        try encode(DocumentSnapshot(documentID: snapshot.documentID, revision: snapshot.revision,
            content: snapshot.content.map { PartitionPayload(identifier: $0.identifier, contentType: $0.contentType,
                version: $0.version, bytes: $0.bytes) }))
    }

    public static func decodeTransfer(_ bytes: [UInt8]) throws -> DocumentSnapshot<[DocumentPartitionPayload]> {
        let snapshot = try decode(bytes)
        return DocumentSnapshot(documentID: snapshot.documentID, revision: snapshot.revision,
            content: snapshot.content.map { DocumentPartitionPayload(identifier: $0.identifier, contentType: $0.contentType,
                version: $0.version, bytes: $0.bytes) })
    }

    private static let magic: [UInt8] = [0x45, 0x4d, 0x44, 0x33]
    private static let envelopeVersion: UInt32 = 0
    public static let maximumArchiveBytes = 64 * 1024 * 1024
    public static let maximumPayloadBytes = 32 * 1024 * 1024
    public static let maximumPartitions = 1_024
    private static let maximumIdentifierBytes = 512

    public static func encode(_ snapshot: DocumentSnapshot<[PartitionPayload]>) throws -> [UInt8] {
        try validate(snapshot.content)
        let identity = Array(snapshot.documentID.rawValue.uuidString.utf8)
        var required = magic.count + 4 + 4 + identity.count + 8 + 4
        for payload in snapshot.content {
            let addition = 4 + payload.identifier.utf8.count + 4 + payload.contentType.utf8.count + 4 + 8 + payload.bytes.count
            guard addition <= maximumArchiveBytes - required else { throw SnapshotArchiveError.resourceLimitExceeded }
            required += addition
        }
        var result = magic
        result.reserveCapacity(required)
        append(UInt64(envelopeVersion), width: 4, to: &result)
        appendString(snapshot.documentID.rawValue.uuidString, to: &result)
        append(snapshot.revision.rawValue, width: 8, to: &result)
        append(UInt64(snapshot.content.count), width: 4, to: &result)
        for payload in snapshot.content {
            appendString(payload.identifier, to: &result)
            appendString(payload.contentType, to: &result)
            append(UInt64(payload.version), width: 4, to: &result)
            append(UInt64(payload.bytes.count), width: 8, to: &result)
            result.append(contentsOf: payload.bytes)
        }
        return result
    }

    public static func decode(_ bytes: [UInt8]) throws -> DocumentSnapshot<[PartitionPayload]> {
        guard bytes.count <= maximumArchiveBytes else { throw SnapshotArchiveError.resourceLimitExceeded }
        var reader = Reader(bytes: bytes)
        guard try reader.take(4) == magic else { throw SnapshotArchiveError.malformedArchive }
        let version = UInt32(try reader.integer(width: 4))
        guard version == envelopeVersion else { throw SnapshotArchiveError.unsupportedEnvelopeVersion(version) }
        let identity = try reader.string(maximum: maximumIdentifierBytes)
        guard let uuid = UUID(uuidString: identity) else { throw SnapshotArchiveError.malformedArchive }
        let revision = DocumentRevision(rawValue: try reader.integer(width: 8))
        let count = try reader.integer(width: 4)
        guard count <= maximumPartitions else { throw SnapshotArchiveError.resourceLimitExceeded }
        var payloads: [PartitionPayload] = []
        payloads.reserveCapacity(Int(count))
        for _ in 0..<count {
            let identifier = try reader.string(maximum: maximumIdentifierBytes)
            let type = try reader.string(maximum: maximumIdentifierBytes)
            let version = UInt32(try reader.integer(width: 4))
            let size = try reader.integer(width: 8)
            guard size <= maximumPayloadBytes else { throw SnapshotArchiveError.resourceLimitExceeded }
            payloads.append(PartitionPayload(identifier: identifier, contentType: type, version: version, bytes: try reader.take(Int(size))))
        }
        guard reader.offset == bytes.count else { throw SnapshotArchiveError.malformedArchive }
        try validate(payloads)
        return DocumentSnapshot(documentID: DocumentID(rawValue: uuid), revision: revision, content: payloads)
    }

    private static func validate(_ payloads: [PartitionPayload]) throws {
        guard payloads.count <= maximumPartitions else { throw SnapshotArchiveError.resourceLimitExceeded }
        var seen = Set<String>()
        for payload in payloads {
            guard !payload.identifier.isEmpty, !payload.contentType.isEmpty else { throw SnapshotArchiveError.malformedArchive }
            guard payload.identifier.utf8.count <= maximumIdentifierBytes,
                  payload.contentType.utf8.count <= maximumIdentifierBytes,
                  payload.bytes.count <= maximumPayloadBytes else { throw SnapshotArchiveError.resourceLimitExceeded }
            guard seen.insert(payload.identifier).inserted else { throw SnapshotArchiveError.duplicatePartition(payload.identifier) }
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

    private struct Reader {
        let bytes: [UInt8]
        var offset = 0

        mutating func take(_ count: Int) throws -> [UInt8] {
            guard count >= 0, count <= bytes.count - offset else { throw SnapshotArchiveError.malformedArchive }
            defer { offset += count }
            return Array(bytes[offset..<(offset + count)])
        }

        mutating func integer(width: Int) throws -> UInt64 {
            let value = try take(width)
            return value.enumerated().reduce(0) { $0 | (UInt64($1.element) << ($1.offset * 8)) }
        }

        mutating func string(maximum: Int) throws -> String {
            let count = try integer(width: 4)
            guard count <= maximum else { throw SnapshotArchiveError.resourceLimitExceeded }
            guard let value = String(bytes: try take(Int(count)), encoding: .utf8) else { throw SnapshotArchiveError.malformedArchive }
            return value
        }
    }
}
