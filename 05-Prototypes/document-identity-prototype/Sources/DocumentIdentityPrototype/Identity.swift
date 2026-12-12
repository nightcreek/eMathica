import Foundation

public struct DocumentID: Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(_ rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

public struct EntityID: Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(_ rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

/// A domain-neutral identity record. Domain payloads own the meaning of each reference.
public struct IdentityRecord: Codable, Sendable, Equatable {
    public let id: EntityID
    public let references: [EntityID]

    public init(id: EntityID, references: [EntityID] = []) {
        self.id = id
        self.references = references
    }
}

public struct IdentityArchive: Codable, Sendable, Equatable {
    public let formatVersion: UInt32
    public let documentID: DocumentID
    public let revision: UInt64
    public let records: [IdentityRecord]

    public init(
        formatVersion: UInt32,
        documentID: DocumentID,
        revision: UInt64,
        records: [IdentityRecord]
    ) {
        self.formatVersion = formatVersion
        self.documentID = documentID
        self.revision = revision
        self.records = records.sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
    }
}

public enum IdentityError: Error, Sendable, Equatable {
    case duplicateEntityID(EntityID)
    case missingSourceEntity(EntityID)
    case generatedIDCollision(EntityID)
    case wrongDocument(expected: DocumentID, actual: DocumentID)
    case staleRevision(expected: UInt64, actual: UInt64)
    case revisionExhausted
}

public struct IdentityCopy: Sendable, Equatable {
    public let snapshot: IdentitySnapshot
    public let mapping: [EntityID: EntityID]
}

/// Immutable identity index scoped by one document. References may remain unresolved.
public struct IdentitySnapshot: Sendable, Equatable {
    public let documentID: DocumentID
    public let revision: UInt64
    fileprivate let records: [EntityID: IdentityRecord]

    public init(documentID: DocumentID, revision: UInt64 = 0, records: [IdentityRecord]) throws {
        var index: [EntityID: IdentityRecord] = [:]
        for record in records {
            guard index[record.id] == nil else { throw IdentityError.duplicateEntityID(record.id) }
            index[record.id] = record
        }
        self.documentID = documentID
        self.revision = revision
        self.records = index
    }

    private init(documentID: DocumentID, revision: UInt64, records: [EntityID: IdentityRecord]) {
        self.documentID = documentID
        self.revision = revision
        self.records = records
    }

    public var entityIDs: Set<EntityID> { Set(records.keys) }

    public func record(for id: EntityID) -> IdentityRecord? { records[id] }

    public func unresolvedReferences(from id: EntityID) -> [EntityID] {
        guard let record = records[id] else { return [] }
        return record.references.filter { records[$0] == nil }
    }

    /// Copies selected records. Internal references are remapped; external and missing references stay explicit.
    public func copying(
        _ selected: Set<EntityID>,
        makeID: (EntityID) throws -> EntityID
    ) throws -> IdentityCopy {
        for id in selected where records[id] == nil {
            throw IdentityError.missingSourceEntity(id)
        }

        var mapping: [EntityID: EntityID] = [:]
        var generated = Set<EntityID>()
        for oldID in selected.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) {
            let newID = try makeID(oldID)
            guard !records.keys.contains(newID), generated.insert(newID).inserted else {
                throw IdentityError.generatedIDCollision(newID)
            }
            mapping[oldID] = newID
        }

        var updated = records
        for oldID in selected {
            guard let source = records[oldID], let newID = mapping[oldID] else { continue }
            let remapped = source.references.map { mapping[$0] ?? $0 }
            updated[newID] = IdentityRecord(id: newID, references: remapped)
        }
        return IdentityCopy(
            snapshot: IdentitySnapshot(documentID: documentID, revision: revision, records: updated),
            mapping: mapping
        )
    }

    public func replacing(_ record: IdentityRecord) -> IdentitySnapshot {
        var updated = records
        updated[record.id] = record
        return IdentitySnapshot(documentID: documentID, revision: revision, records: updated)
    }

    public func removing(_ id: EntityID) -> IdentitySnapshot {
        var updated = records
        updated.removeValue(forKey: id)
        return IdentitySnapshot(documentID: documentID, revision: revision, records: updated)
    }

    public func archive(formatVersion: UInt32) -> IdentityArchive {
        IdentityArchive(
            formatVersion: formatVersion,
            documentID: documentID,
            revision: revision,
            records: Array(records.values)
        )
    }

    public init(archive: IdentityArchive) throws {
        try self.init(documentID: archive.documentID, revision: archive.revision, records: archive.records)
    }

    fileprivate func advancingRevision(to revision: UInt64) -> IdentitySnapshot {
        IdentitySnapshot(documentID: documentID, revision: revision, records: records)
    }
}

/// Small immutable history probe: commits and undo both preserve the original IDs.
public struct IdentityHistory: Sendable, Equatable {
    public private(set) var current: IdentitySnapshot
    private var undoStack: [IdentitySnapshot] = []

    public init(current: IdentitySnapshot) { self.current = current }

    public mutating func commit(_ candidate: IdentitySnapshot, basedOn revision: UInt64) throws {
        guard candidate.documentID == current.documentID else {
            throw IdentityError.wrongDocument(expected: current.documentID, actual: candidate.documentID)
        }
        guard current.revision == revision, candidate.revision == revision else {
            throw IdentityError.staleRevision(expected: revision, actual: current.revision)
        }
        let (next, overflow) = revision.addingReportingOverflow(1)
        guard !overflow else { throw IdentityError.revisionExhausted }
        undoStack.append(current)
        current = candidate.advancingRevision(to: next)
    }

    @discardableResult
    public mutating func undo() throws -> IdentitySnapshot? {
        guard let previous = undoStack.popLast() else { return nil }
        let (next, overflow) = current.revision.addingReportingOverflow(1)
        guard !overflow else { throw IdentityError.revisionExhausted }
        current = previous.advancingRevision(to: next)
        return current
    }
}
