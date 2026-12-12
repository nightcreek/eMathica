import Foundation

/// A domain-supplied codec keeps the document model independent of a storage format.
public struct PartitionCodec<Value: Sendable>: Sendable {
    private let encodeValue: @Sendable (Value) throws -> Data
    private let decodeValue: @Sendable (Data) throws -> Value

    /// Creates a codec for one domain value.
    public init(
        encode: @escaping @Sendable (Value) throws -> Data,
        decode: @escaping @Sendable (Data) throws -> Value
    ) {
        self.encodeValue = encode
        self.decodeValue = decode
    }

    fileprivate func encode(_ value: Value) throws -> Data { try encodeValue(value) }
    fileprivate func decode(_ data: Data) throws -> Value { try decodeValue(data) }
}

/// Identifies a domain-owned value schema stored in a document partition.
public struct PartitionKey<Value: Sendable>: Sendable {
    public let identifier: String
    public let typeIdentifier: String
    public let schemaVersion: UInt32
    fileprivate let codec: PartitionCodec<Value>

    /// Creates a stable key. Identifiers must be authored constants, not Swift reflection names.
    public init(
        identifier: String,
        typeIdentifier: String,
        schemaVersion: UInt32,
        codec: PartitionCodec<Value>
    ) {
        self.identifier = identifier
        self.typeIdentifier = typeIdentifier
        self.schemaVersion = schemaVersion
        self.codec = codec
    }
}

/// An encoded partition that can be preserved even when its domain codec is unavailable.
public struct OpaquePartition: Codable, Sendable, Equatable {
    public let identifier: String
    public let typeIdentifier: String
    public let schemaVersion: UInt32
    public let payload: Data

    public init(
        identifier: String,
        typeIdentifier: String,
        schemaVersion: UInt32,
        payload: Data
    ) {
        self.identifier = identifier
        self.typeIdentifier = typeIdentifier
        self.schemaVersion = schemaVersion
        self.payload = payload
    }
}

/// A transport envelope containing encoded domain partitions.
public struct PartitionArchive: Codable, Sendable, Equatable {
    public let formatVersion: UInt32
    public let partitions: [OpaquePartition]

    public init(formatVersion: UInt32, partitions: [OpaquePartition]) {
        self.formatVersion = formatVersion
        self.partitions = partitions.sorted { $0.identifier < $1.identifier }
    }
}

/// Failures reported by the typed partition boundary.
public enum PartitionError: Error, Sendable, Equatable {
    case duplicateIdentifier(String)
    case missingPartition(String)
    case typeMismatch(identifier: String, expected: String, actual: String)
    case schemaMismatch(identifier: String, expected: UInt32, actual: UInt32)
    case staleRevision(expected: UInt64, actual: UInt64)
    case revisionExhausted
}

/// An immutable view of the partition set at one committed revision.
public struct PartitionSnapshot: Sendable, Equatable {
    public let revision: UInt64
    private let partitions: [String: OpaquePartition]

    /// Creates an immutable snapshot from a persistence archive.
    public init(archive: PartitionArchive, revision: UInt64 = 0) throws {
        var values: [String: OpaquePartition] = [:]
        for partition in archive.partitions {
            guard values[partition.identifier] == nil else {
                throw PartitionError.duplicateIdentifier(partition.identifier)
            }
            values[partition.identifier] = partition
        }
        self.revision = revision
        self.partitions = values
    }

    private init(revision: UInt64, partitions: [String: OpaquePartition]) {
        self.revision = revision
        self.partitions = partitions
    }

    /// Decodes one value only when both its stable type identifier and schema version match.
    public func value<Value: Sendable>(for key: PartitionKey<Value>) throws -> Value {
        guard let partition = partitions[key.identifier] else {
            throw PartitionError.missingPartition(key.identifier)
        }
        guard partition.typeIdentifier == key.typeIdentifier else {
            throw PartitionError.typeMismatch(
                identifier: key.identifier,
                expected: key.typeIdentifier,
                actual: partition.typeIdentifier
            )
        }
        guard partition.schemaVersion == key.schemaVersion else {
            throw PartitionError.schemaMismatch(
                identifier: key.identifier,
                expected: key.schemaVersion,
                actual: partition.schemaVersion
            )
        }
        return try key.codec.decode(partition.payload)
    }

    /// Returns a new candidate snapshot with one typed value replaced.
    public func replacing<Value: Sendable>(
        _ value: Value,
        for key: PartitionKey<Value>
    ) throws -> PartitionSnapshot {
        let payload = try key.codec.encode(value)
        var updated = partitions
        updated[key.identifier] = OpaquePartition(
            identifier: key.identifier,
            typeIdentifier: key.typeIdentifier,
            schemaVersion: key.schemaVersion,
            payload: payload
        )
        return PartitionSnapshot(revision: revision, partitions: updated)
    }

    /// Returns an archive while preserving every known and unknown payload.
    public func archive(formatVersion: UInt32) -> PartitionArchive {
        PartitionArchive(formatVersion: formatVersion, partitions: Array(partitions.values))
    }

    /// Commits this candidate as a new immutable snapshot revision.
    fileprivate func committed(as revision: UInt64) -> PartitionSnapshot {
        PartitionSnapshot(revision: revision, partitions: partitions)
    }
}

/// Serializes commits for one document while allowing snapshots to be read as Sendable values.
public actor PartitionDocument {
    private var current: PartitionSnapshot

    public init(snapshot: PartitionSnapshot) {
        self.current = snapshot
    }

    /// Returns the current immutable snapshot.
    public func read() -> PartitionSnapshot {
        current
    }

    /// Atomically commits a candidate derived from the current revision.
    public func commit(_ candidate: PartitionSnapshot, basedOn revision: UInt64) throws -> PartitionSnapshot {
        guard revision == current.revision, candidate.revision == revision else {
            throw PartitionError.staleRevision(expected: revision, actual: current.revision)
        }
        let (nextRevision, overflow) = current.revision.addingReportingOverflow(1)
        guard !overflow else {
            throw PartitionError.revisionExhausted
        }
        let committed = candidate.committed(as: nextRevision)
        current = committed
        return committed
    }
}
