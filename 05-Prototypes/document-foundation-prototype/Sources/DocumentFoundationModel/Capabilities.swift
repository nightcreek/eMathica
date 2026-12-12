import Foundation

public enum PartitionOperation: String, CaseIterable, Codable, Hashable, Sendable {
    case read
    case validate
    case enumerateEntities
    case edit
    case extractReferences
    case copyAndRewrite
    case encodeForSave
    case decodeForOpen
}

public struct PartitionCapabilityEntry: Codable, Sendable, Equatable {
    public let descriptor: PartitionDescriptor
    public let operations: Set<PartitionOperation>

    public init(descriptor: PartitionDescriptor, operations: Set<PartitionOperation>) {
        self.descriptor = descriptor
        self.operations = operations
    }
}

public struct PartitionCapabilityProfile: Codable, Sendable, Equatable {
    public let entries: [PartitionCapabilityEntry]

    public init(entries: [PartitionCapabilityEntry]) {
        self.entries = entries.sorted {
            $0.descriptor.identifier.rawValue < $1.descriptor.identifier.rawValue
        }
    }

    public func supports(_ operation: PartitionOperation, for identifier: PartitionID) -> Bool {
        entries.first { $0.descriptor.identifier == identifier }?.operations.contains(operation) == true
    }
}

/// Domain-owned behavior needed by Document and Persistence for one partition value.
public struct PartitionCapability<Value: DocumentPartitionValue>: Sendable {
    public typealias Validator = @Sendable (Value) throws -> Void
    public typealias EntityEnumerator = @Sendable (Value) -> Set<EntityID>
    public typealias ReferenceExtractor = @Sendable (Value) -> [EntityReferenceEdge]
    public typealias CopyRewriter = @Sendable (
        Value,
        Set<EntityID>,
        [EntityID: EntityID]
    ) throws -> Value
    public typealias Encoder = @Sendable (Value) throws -> Data
    public typealias Decoder = @Sendable (Data) throws -> Value

    public let key: PartitionKey<Value>
    public let allowsEditing: Bool
    public let validate: Validator?
    public let entityIDs: EntityEnumerator?
    public let extractReferences: ReferenceExtractor?
    public let copyAndRewrite: CopyRewriter?
    public let encode: Encoder?
    public let decode: Decoder?

    public init(
        key: PartitionKey<Value>,
        allowsEditing: Bool,
        validate: Validator? = nil,
        entityIDs: EntityEnumerator? = nil,
        extractReferences: ReferenceExtractor? = nil,
        copyAndRewrite: CopyRewriter? = nil,
        encode: Encoder? = nil,
        decode: Decoder? = nil
    ) {
        self.key = key
        self.allowsEditing = allowsEditing
        self.validate = validate
        self.entityIDs = entityIDs
        self.extractReferences = extractReferences
        self.copyAndRewrite = copyAndRewrite
        self.encode = encode
        self.decode = decode
    }

    public var operations: Set<PartitionOperation> {
        var result: Set<PartitionOperation> = [.read]
        if validate != nil { result.insert(.validate) }
        if entityIDs != nil { result.insert(.enumerateEntities) }
        if allowsEditing { result.insert(.edit) }
        if extractReferences != nil { result.insert(.extractReferences) }
        if copyAndRewrite != nil { result.insert(.copyAndRewrite) }
        if encode != nil { result.insert(.encodeForSave) }
        if decode != nil { result.insert(.decodeForOpen) }
        return result
    }
}

package struct AnyPartitionCapability: Sendable {
    package let descriptor: PartitionDescriptor
    package let operations: Set<PartitionOperation>
    private let validateValue: @Sendable (any DocumentPartitionValue) throws -> Void
    private let enumerateEntities: @Sendable (any DocumentPartitionValue) throws -> Set<EntityID>
    private let extractValueReferences: @Sendable (any DocumentPartitionValue) throws -> [EntityReferenceEdge]
    private let copyValue: @Sendable (
        any DocumentPartitionValue,
        Set<EntityID>,
        [EntityID: EntityID]
    ) throws -> any DocumentPartitionValue
    private let encodeValue: @Sendable (any DocumentPartitionValue) throws -> Data
    private let decodeValue: @Sendable (Data) throws -> any DocumentPartitionValue

    package init<Value>(_ capability: PartitionCapability<Value>) {
        descriptor = PartitionDescriptor(
            identifier: capability.key.identifier,
            typeIdentifier: capability.key.typeIdentifier,
            schemaVersion: capability.key.schemaVersion
        )
        operations = capability.operations
        validateValue = { erased in
            guard let value = erased as? Value else {
                throw DocumentFoundationError.runtimeTypeMismatch(capability.key.identifier)
            }
            guard let validate = capability.validate else {
                throw DocumentFoundationError.capabilityMissing(
                    identifier: capability.key.identifier,
                    operation: .enumerateEntities
                )
            }
            try validate(value)
        }
        enumerateEntities = { erased in
            guard let value = erased as? Value else {
                throw DocumentFoundationError.runtimeTypeMismatch(capability.key.identifier)
            }
            guard let entityIDs = capability.entityIDs else {
                throw DocumentFoundationError.capabilityMissing(
                    identifier: capability.key.identifier,
                    operation: .validate
                )
            }
            return entityIDs(value)
        }
        extractValueReferences = { erased in
            guard let value = erased as? Value else {
                throw DocumentFoundationError.runtimeTypeMismatch(capability.key.identifier)
            }
            guard let extract = capability.extractReferences else {
                throw DocumentFoundationError.capabilityMissing(
                    identifier: capability.key.identifier,
                    operation: .extractReferences
                )
            }
            return extract(value)
        }
        copyValue = { erased, selected, mapping in
            guard let value = erased as? Value else {
                throw DocumentFoundationError.runtimeTypeMismatch(capability.key.identifier)
            }
            guard let copy = capability.copyAndRewrite else {
                throw DocumentFoundationError.capabilityMissing(
                    identifier: capability.key.identifier,
                    operation: .copyAndRewrite
                )
            }
            return try copy(value, selected, mapping)
        }
        encodeValue = { erased in
            guard let value = erased as? Value else {
                throw DocumentFoundationError.runtimeTypeMismatch(capability.key.identifier)
            }
            guard let encode = capability.encode else {
                throw DocumentFoundationError.capabilityMissing(
                    identifier: capability.key.identifier,
                    operation: .encodeForSave
                )
            }
            return try encode(value)
        }
        decodeValue = { data in
            guard let decode = capability.decode else {
                throw DocumentFoundationError.capabilityMissing(
                    identifier: capability.key.identifier,
                    operation: .decodeForOpen
                )
            }
            return try decode(data)
        }
    }

    package func validate(_ value: any DocumentPartitionValue) throws { try validateValue(value) }
    package func entityIDs(_ value: any DocumentPartitionValue) throws -> Set<EntityID> {
        try enumerateEntities(value)
    }
    package func references(_ value: any DocumentPartitionValue) throws -> [EntityReferenceEdge] {
        try extractValueReferences(value)
    }
    package func copying(
        _ value: any DocumentPartitionValue,
        selected: Set<EntityID>,
        mapping: [EntityID: EntityID]
    ) throws -> any DocumentPartitionValue {
        try copyValue(value, selected, mapping)
    }
    package func encode(_ value: any DocumentPartitionValue) throws -> Data { try encodeValue(value) }
    package func decode(_ data: Data) throws -> any DocumentPartitionValue { try decodeValue(data) }
}

/// An explicitly constructed, document-scoped capability set. It is not a global registry.
public struct PartitionCapabilityCatalog: Sendable {
    package let capabilities: [PartitionID: AnyPartitionCapability]

    package init(erasedCapabilities: [AnyPartitionCapability]) throws {
        var index: [PartitionID: AnyPartitionCapability] = [:]
        for capability in erasedCapabilities {
            let identifier = capability.descriptor.identifier
            guard index[identifier] == nil else {
                throw DocumentFoundationError.duplicateCapability(identifier)
            }
            index[identifier] = capability
        }
        capabilities = index
    }

    public var profile: PartitionCapabilityProfile {
        PartitionCapabilityProfile(
            entries: capabilities.values.map {
                PartitionCapabilityEntry(descriptor: $0.descriptor, operations: $0.operations)
            }
        )
    }
}

public enum DocumentFoundationError: Error, Sendable, Equatable {
    case duplicatePartition(PartitionID)
    case duplicateCapability(PartitionID)
    case missingPartition(PartitionID)
    case partitionIsOpaque(PartitionID)
    case partitionTypeMismatch(identifier: PartitionID, expected: String, actual: String)
    case partitionSchemaMismatch(identifier: PartitionID, expected: UInt32, actual: UInt32)
    case runtimeTypeMismatch(PartitionID)
    case capabilityMissing(identifier: PartitionID, operation: PartitionOperation)
    case duplicateEntity(EntityID)
    case missingEntity(EntityID)
    case wrongDocument(expected: DocumentID, actual: DocumentID)
    case ownerMismatch(entity: EntityID, expected: PartitionID, actual: PartitionID)
    case definitionWithoutRecord(EntityID)
    case recordWithoutDefinition(EntityID)
    case invalidReferenceSource(EntityID)
    case generatedEntityCollision(EntityID)
    case copyMappingMismatch
    case staleRevision(expected: UInt64, actual: UInt64)
    case revisionExhausted
}
