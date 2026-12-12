public struct DocumentID: RawRepresentable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue }
}

public struct EntityID: RawRepresentable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue }
}

public struct PartitionID: RawRepresentable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue }
}

/// A runtime address prevents a local entity identity from being resolved in the wrong document.
public struct EntityAddress: Hashable, Codable, Sendable {
    public let documentID: DocumentID
    public let entityID: EntityID

    public init(documentID: DocumentID, entityID: EntityID) {
        self.documentID = documentID
        self.entityID = entityID
    }
}

/// Locates the domain partition that owns an entity definition without introducing a central type enum.
public struct EntityRecord: Hashable, Codable, Sendable {
    public let id: EntityID
    public let ownerPartitionID: PartitionID

    public init(id: EntityID, ownerPartitionID: PartitionID) {
        self.id = id
        self.ownerPartitionID = ownerPartitionID
    }
}

/// A reference edge derived from a domain definition.
public struct EntityReferenceEdge: Hashable, Sendable {
    public let source: EntityID
    public let target: EntityID
    public let role: String

    public init(source: EntityID, target: EntityID, role: String) {
        self.source = source
        self.target = target
        self.role = role
    }
}
