import Foundation

public struct DocumentArchive: Codable, Sendable, Equatable {
    public let formatVersion: UInt32
    public let documentID: DocumentID
    public let revision: UInt64
    public let records: [EntityRecord]
    public let partitions: PartitionArchive

    public init(
        formatVersion: UInt32,
        documentID: DocumentID,
        revision: UInt64,
        records: [EntityRecord],
        partitions: PartitionArchive
    ) {
        self.formatVersion = formatVersion
        self.documentID = documentID
        self.revision = revision
        self.records = records.sorted { $0.id.rawValue < $1.id.rawValue }
        self.partitions = partitions
    }
}

/// An immutable, self-consistent read view at one committed revision.
public struct DocumentSnapshot: Sendable {
    public let documentID: DocumentID
    public let revision: UInt64
    public let partitions: RuntimePartitionSet
    package let recordIndex: [EntityID: EntityRecord]

    public init(
        documentID: DocumentID,
        revision: UInt64 = 0,
        records: [EntityRecord],
        partitions: RuntimePartitionSet
    ) throws {
        var index: [EntityID: EntityRecord] = [:]
        for record in records {
            guard index[record.id] == nil else {
                throw DocumentFoundationError.duplicateEntity(record.id)
            }
            index[record.id] = record
        }
        self.documentID = documentID
        self.revision = revision
        self.partitions = partitions
        recordIndex = index
    }

    package init(
        documentID: DocumentID,
        revision: UInt64,
        recordIndex: [EntityID: EntityRecord],
        partitions: RuntimePartitionSet
    ) {
        self.documentID = documentID
        self.revision = revision
        self.recordIndex = recordIndex
        self.partitions = partitions
    }

    public var records: [EntityRecord] {
        recordIndex.values.sorted { $0.id.rawValue < $1.id.rawValue }
    }

    public func record(for id: EntityID) -> EntityRecord? { recordIndex[id] }

    public func address(of id: EntityID) throws -> EntityAddress {
        guard recordIndex[id] != nil else { throw DocumentFoundationError.missingEntity(id) }
        return EntityAddress(documentID: documentID, entityID: id)
    }

    public func resolve(_ address: EntityAddress) throws -> EntityRecord {
        guard address.documentID == documentID else {
            throw DocumentFoundationError.wrongDocument(
                expected: documentID,
                actual: address.documentID
            )
        }
        guard let record = recordIndex[address.entityID] else {
            throw DocumentFoundationError.missingEntity(address.entityID)
        }
        return record
    }

    public func referenceEdges(using catalog: PartitionCapabilityCatalog) throws -> [EntityReferenceEdge] {
        try catalog.references(in: self)
    }

    public func unresolvedReferences(
        using catalog: PartitionCapabilityCatalog
    ) throws -> [EntityReferenceEdge] {
        try referenceEdges(using: catalog).filter { recordIndex[$0.target] == nil }
    }

    public func archive(
        formatVersion: UInt32,
        partitionFormatVersion: UInt32,
        using catalog: PartitionCapabilityCatalog
    ) throws -> DocumentArchive {
        DocumentArchive(
            formatVersion: formatVersion,
            documentID: documentID,
            revision: revision,
            records: records,
            partitions: try catalog.archive(
                partitions,
                formatVersion: partitionFormatVersion
            )
        )
    }

    public static func reopen(
        _ archive: DocumentArchive,
        using catalog: PartitionCapabilityCatalog
    ) throws -> DocumentSnapshot {
        let partitions = try catalog.reopen(archive.partitions)
        let snapshot = try DocumentSnapshot(
            documentID: archive.documentID,
            revision: archive.revision,
            records: archive.records,
            partitions: partitions
        )
        try catalog.validate(snapshot)
        return snapshot
    }
}

/// Mutable state exists only while one synchronous candidate transaction is being prepared.
public struct DocumentEdit: Sendable {
    package var recordIndex: [EntityID: EntityRecord]
    package var partitions: RuntimePartitionSet

    package init(snapshot: DocumentSnapshot) {
        recordIndex = snapshot.recordIndex
        partitions = snapshot.partitions
    }

    public mutating func replace<Value: DocumentPartitionValue>(
        _ value: Value,
        using capability: PartitionCapability<Value>
    ) throws {
        guard capability.allowsEditing else {
            throw DocumentFoundationError.capabilityMissing(
                identifier: capability.key.identifier,
                operation: .edit
            )
        }
        guard capability.encode != nil else {
            throw DocumentFoundationError.capabilityMissing(
                identifier: capability.key.identifier,
                operation: .encodeForSave
            )
        }
        partitions = partitions.replacing(value, for: capability.key)
    }

    public mutating func add(_ record: EntityRecord) throws {
        guard recordIndex[record.id] == nil else {
            throw DocumentFoundationError.duplicateEntity(record.id)
        }
        recordIndex[record.id] = record
    }

    public mutating func removeRecord(for id: EntityID) {
        recordIndex.removeValue(forKey: id)
    }

    public mutating func copyEntities(
        _ selected: Set<EntityID>,
        mapping: [EntityID: EntityID],
        using catalog: PartitionCapabilityCatalog
    ) throws {
        try catalog.copyEntities(selected, mapping: mapping, edit: &self)
    }
}

/// Serializes document writes. The edit closure contains no suspension point, so validation and
/// publication occur as one actor-isolated action.
public actor DocumentStore {
    private var current: DocumentSnapshot
    private let catalog: PartitionCapabilityCatalog

    public init(snapshot: DocumentSnapshot, catalog: PartitionCapabilityCatalog) throws {
        try catalog.validate(snapshot)
        current = snapshot
        self.catalog = catalog
    }

    public func read() -> DocumentSnapshot { current }

    @discardableResult
    public func commit(
        basedOn revision: UInt64,
        _ update: @Sendable (inout DocumentEdit) throws -> Void
    ) throws -> DocumentSnapshot {
        guard current.revision == revision else {
            throw DocumentFoundationError.staleRevision(
                expected: revision,
                actual: current.revision
            )
        }

        var edit = DocumentEdit(snapshot: current)
        try update(&edit)
        let candidate = DocumentSnapshot(
            documentID: current.documentID,
            revision: current.revision,
            recordIndex: edit.recordIndex,
            partitions: edit.partitions
        )
        try catalog.validate(candidate)

        let (nextRevision, overflow) = current.revision.addingReportingOverflow(1)
        guard overflow == false else { throw DocumentFoundationError.revisionExhausted }
        let committed = DocumentSnapshot(
            documentID: candidate.documentID,
            revision: nextRevision,
            recordIndex: candidate.recordIndex,
            partitions: candidate.partitions
        )
        current = committed
        return committed
    }
}

extension PartitionCapabilityCatalog {
    package func capability(for identifier: PartitionID) throws -> AnyPartitionCapability {
        guard let capability = capabilities[identifier] else {
            throw DocumentFoundationError.capabilityMissing(
                identifier: identifier,
                operation: .read
            )
        }
        return capability
    }

    package func validate(_ snapshot: DocumentSnapshot) throws {
        for record in snapshot.recordIndex.values {
            guard snapshot.partitions.storage[record.ownerPartitionID] != nil else {
                throw DocumentFoundationError.missingPartition(record.ownerPartitionID)
            }
        }
        for (identifier, partition) in snapshot.partitions.storage {
            guard case .known(let stored) = partition else { continue }
            let capability = try capability(for: identifier)
            guard capability.descriptor.typeIdentifier == stored.descriptor.typeIdentifier else {
                throw DocumentFoundationError.partitionTypeMismatch(
                    identifier: identifier,
                    expected: capability.descriptor.typeIdentifier,
                    actual: stored.descriptor.typeIdentifier
                )
            }
            guard capability.descriptor.schemaVersion == stored.descriptor.schemaVersion else {
                throw DocumentFoundationError.partitionSchemaMismatch(
                    identifier: identifier,
                    expected: capability.descriptor.schemaVersion,
                    actual: stored.descriptor.schemaVersion
                )
            }
            try capability.validate(stored.value)
            let ownedIDs = try capability.entityIDs(stored.value)
            for entityID in ownedIDs {
                guard let record = snapshot.recordIndex[entityID] else {
                    throw DocumentFoundationError.definitionWithoutRecord(entityID)
                }
                guard record.ownerPartitionID == identifier else {
                    throw DocumentFoundationError.ownerMismatch(
                        entity: entityID,
                        expected: identifier,
                        actual: record.ownerPartitionID
                    )
                }
            }
            for record in snapshot.recordIndex.values where record.ownerPartitionID == identifier {
                guard ownedIDs.contains(record.id) else {
                    throw DocumentFoundationError.recordWithoutDefinition(record.id)
                }
            }
            for edge in try capability.references(stored.value) where ownedIDs.contains(edge.source) == false {
                throw DocumentFoundationError.invalidReferenceSource(edge.source)
            }
        }
    }

    package func references(in snapshot: DocumentSnapshot) throws -> [EntityReferenceEdge] {
        var result: [EntityReferenceEdge] = []
        for (identifier, partition) in snapshot.partitions.storage {
            guard case .known(let stored) = partition else { continue }
            let capability = try capability(for: identifier)
            result.append(contentsOf: try capability.references(stored.value))
        }
        return result.sorted {
            ($0.source.rawValue, $0.role, $0.target.rawValue)
                < ($1.source.rawValue, $1.role, $1.target.rawValue)
        }
    }

    package func archive(
        _ partitions: RuntimePartitionSet,
        formatVersion: UInt32
    ) throws -> PartitionArchive {
        var encoded: [OpaquePartition] = []
        for (identifier, partition) in partitions.storage {
            switch partition {
            case .opaque(let opaque):
                encoded.append(opaque)
            case .known(let stored):
                let capability = try capability(for: identifier)
                let payload = try capability.encode(stored.value)
                encoded.append(OpaquePartition(descriptor: stored.descriptor, payload: payload))
            }
        }
        return PartitionArchive(formatVersion: formatVersion, partitions: encoded)
    }

    package func reopen(_ archive: PartitionArchive) throws -> RuntimePartitionSet {
        var storage: [PartitionID: RuntimePartition] = [:]
        for opaque in archive.partitions {
            let identifier = opaque.descriptor.identifier
            guard storage[identifier] == nil else {
                throw DocumentFoundationError.duplicatePartition(identifier)
            }
            guard let capability = capabilities[identifier],
                  capability.descriptor.typeIdentifier == opaque.descriptor.typeIdentifier,
                  capability.descriptor.schemaVersion == opaque.descriptor.schemaVersion,
                  capability.operations.contains(.decodeForOpen)
            else {
                storage[identifier] = .opaque(opaque)
                continue
            }
            let value = try capability.decode(opaque.payload)
            storage[identifier] = .known(
                StoredPartition(descriptor: opaque.descriptor, value: value)
            )
        }
        return RuntimePartitionSet(storage: storage)
    }

    package func copyEntities(
        _ selected: Set<EntityID>,
        mapping: [EntityID: EntityID],
        edit: inout DocumentEdit
    ) throws {
        for source in selected where edit.recordIndex[source] == nil {
            throw DocumentFoundationError.missingEntity(source)
        }
        guard Set(mapping.keys) == selected else {
            throw DocumentFoundationError.copyMappingMismatch
        }
        var generated = Set<EntityID>()
        for target in mapping.values {
            guard edit.recordIndex[target] == nil, generated.insert(target).inserted else {
                throw DocumentFoundationError.generatedEntityCollision(target)
            }
        }

        var byPartition: [PartitionID: Set<EntityID>] = [:]
        for source in selected {
            guard let owner = edit.recordIndex[source]?.ownerPartitionID else {
                throw DocumentFoundationError.missingEntity(source)
            }
            byPartition[owner, default: []].insert(source)
        }
        for (identifier, partitionSelection) in byPartition {
            guard let runtimePartition = edit.partitions.storage[identifier],
                  case .known(let stored) = runtimePartition
            else {
                throw DocumentFoundationError.partitionIsOpaque(identifier)
            }
            let capability = try capability(for: identifier)
            let copied = try capability.copying(
                stored.value,
                selected: partitionSelection,
                mapping: mapping
            )
            edit.partitions = edit.partitions.replacingErased(
                copied,
                descriptor: stored.descriptor
            )
        }

        for source in selected {
            guard let sourceRecord = edit.recordIndex[source], let target = mapping[source] else {
                continue
            }
            edit.recordIndex[target] = EntityRecord(
                id: target,
                ownerPartitionID: sourceRecord.ownerPartitionID
            )
        }
    }
}
