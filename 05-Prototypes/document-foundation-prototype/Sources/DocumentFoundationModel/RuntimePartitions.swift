import Foundation

/// Marker for immutable values admitted to the candidate B runtime store.
///
/// Conformance records an architectural promise. Swift `Sendable` alone does not prove deep
/// immutability for arbitrary reference-backed values, so production admission still needs review.
public protocol DocumentPartitionValue: Sendable {}

public struct PartitionKey<Value: DocumentPartitionValue>: Sendable {
    public let identifier: PartitionID
    public let typeIdentifier: String
    public let schemaVersion: UInt32

    public init(identifier: PartitionID, typeIdentifier: String, schemaVersion: UInt32) {
        self.identifier = identifier
        self.typeIdentifier = typeIdentifier
        self.schemaVersion = schemaVersion
    }
}

public struct PartitionDescriptor: Hashable, Codable, Sendable {
    public let identifier: PartitionID
    public let typeIdentifier: String
    public let schemaVersion: UInt32

    public init(identifier: PartitionID, typeIdentifier: String, schemaVersion: UInt32) {
        self.identifier = identifier
        self.typeIdentifier = typeIdentifier
        self.schemaVersion = schemaVersion
    }
}

/// Encoded content retained when its domain capability is unavailable or incompatible.
public struct OpaquePartition: Codable, Sendable, Equatable {
    public let descriptor: PartitionDescriptor
    public let payload: Data

    public init(descriptor: PartitionDescriptor, payload: Data) {
        self.descriptor = descriptor
        self.payload = payload
    }
}

public struct PartitionArchive: Codable, Sendable, Equatable {
    public let formatVersion: UInt32
    public let partitions: [OpaquePartition]

    public init(formatVersion: UInt32, partitions: [OpaquePartition]) {
        self.formatVersion = formatVersion
        self.partitions = partitions.sorted {
            $0.descriptor.identifier.rawValue < $1.descriptor.identifier.rawValue
        }
    }
}

package struct StoredPartition: Sendable {
    package let descriptor: PartitionDescriptor
    package let value: any DocumentPartitionValue
}

package enum RuntimePartition: Sendable {
    case known(StoredPartition)
    case opaque(OpaquePartition)

    package var descriptor: PartitionDescriptor {
        switch self {
        case .known(let stored): stored.descriptor
        case .opaque(let opaque): opaque.descriptor
        }
    }
}

/// An immutable partition set. Known values remain decoded for the life of the snapshot.
public struct RuntimePartitionSet: Sendable {
    package let storage: [PartitionID: RuntimePartition]

    public init(opaquePartitions: [OpaquePartition] = []) throws {
        var storage: [PartitionID: RuntimePartition] = [:]
        for partition in opaquePartitions {
            let identifier = partition.descriptor.identifier
            guard storage[identifier] == nil else {
                throw DocumentFoundationError.duplicatePartition(identifier)
            }
            storage[identifier] = .opaque(partition)
        }
        self.storage = storage
    }

    package init(storage: [PartitionID: RuntimePartition]) {
        self.storage = storage
    }

    public var partitionIDs: Set<PartitionID> { Set(storage.keys) }

    public func descriptor(for identifier: PartitionID) -> PartitionDescriptor? {
        storage[identifier]?.descriptor
    }

    public func isOpaque(_ identifier: PartitionID) -> Bool {
        guard let partition = storage[identifier] else { return false }
        if case .opaque = partition { return true }
        return false
    }

    public func value<Value: DocumentPartitionValue>(for key: PartitionKey<Value>) throws -> Value {
        guard let partition = storage[key.identifier] else {
            throw DocumentFoundationError.missingPartition(key.identifier)
        }
        let expected = PartitionDescriptor(
            identifier: key.identifier,
            typeIdentifier: key.typeIdentifier,
            schemaVersion: key.schemaVersion
        )
        guard partition.descriptor.typeIdentifier == expected.typeIdentifier else {
            throw DocumentFoundationError.partitionTypeMismatch(
                identifier: key.identifier,
                expected: expected.typeIdentifier,
                actual: partition.descriptor.typeIdentifier
            )
        }
        guard partition.descriptor.schemaVersion == expected.schemaVersion else {
            throw DocumentFoundationError.partitionSchemaMismatch(
                identifier: key.identifier,
                expected: expected.schemaVersion,
                actual: partition.descriptor.schemaVersion
            )
        }
        guard case .known(let stored) = partition else {
            throw DocumentFoundationError.partitionIsOpaque(key.identifier)
        }
        guard let typed = stored.value as? Value else {
            throw DocumentFoundationError.runtimeTypeMismatch(key.identifier)
        }
        return typed
    }

    package func replacing<Value: DocumentPartitionValue>(
        _ value: Value,
        for key: PartitionKey<Value>
    ) -> RuntimePartitionSet {
        var updated = storage
        updated[key.identifier] = .known(
            StoredPartition(
                descriptor: PartitionDescriptor(
                    identifier: key.identifier,
                    typeIdentifier: key.typeIdentifier,
                    schemaVersion: key.schemaVersion
                ),
                value: value
            )
        )
        return RuntimePartitionSet(storage: updated)
    }

    package func replacingErased(
        _ value: any DocumentPartitionValue,
        descriptor: PartitionDescriptor
    ) -> RuntimePartitionSet {
        var updated = storage
        updated[descriptor.identifier] = .known(
            StoredPartition(descriptor: descriptor, value: value)
        )
        return RuntimePartitionSet(storage: updated)
    }
}
