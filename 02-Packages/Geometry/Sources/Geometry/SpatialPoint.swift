import MathSemantics

/// A caller-owned reference to a declared three-dimensional mathematical space.
/// A space is distinct from a view or camera and is never inferred from coordinates.
public struct SpatialSpaceReference<Key: Hashable & Codable & Sendable>: Hashable, Codable, Sendable {
    public let key: Key

    public init(_ key: Key) {
        self.key = key
    }
}

/// A typed identity reference to a three-dimensional point object.
public struct SpatialPointReference<Key: Hashable & Codable & Sendable>: Hashable, Codable, Sendable {
    public let key: Key

    public init(_ key: Key) {
        self.key = key
    }
}

/// The coordinate convention and unit interpretation of a spatial math space.
/// Coordinates are measured directly in `unitSymbol` on all three axes, at a
/// one-to-one scale; anisotropic frames and transforms are outside this slice.
public struct SpatialCoordinateFrame: Equatable, Codable, Sendable {
    public let handedness: Handedness
    public let unitSymbol: String

    public enum Handedness: String, Equatable, Codable, Sendable {
        case right
        case left
    }

    public init(handedness: Handedness = .right, unitSymbol: String) {
        self.handedness = handedness
        self.unitSymbol = unitSymbol
    }
}

/// A declared three-dimensional mathematical space with a stable caller-owned identity.
public struct SpatialSpace<Key: Hashable & Codable & Sendable>: Equatable, Sendable {
    public let id: Key
    public let label: String
    public let frame: SpatialCoordinateFrame

    public init(id: Key, label: String, frame: SpatialCoordinateFrame) {
        self.id = id
        self.label = label
        self.frame = frame
    }
}

/// Exact coordinates for a free point in an explicitly referenced spatial space.
/// The type is separate from `FreePointDefinition`; no z=0 embedding is implied.
public struct SpatialFreePointDefinition<Key: Hashable & Codable & Sendable>: Equatable, Sendable {
    public let space: SpatialSpaceReference<Key>
    public let x: ExactNumber
    public let y: ExactNumber
    public let z: ExactNumber

    public init(space: SpatialSpaceReference<Key>, x: ExactNumber, y: ExactNumber, z: ExactNumber) {
        self.space = space
        self.x = x
        self.y = y
        self.z = z
    }

    public func rewritingReferences(using mapping: [Key: Key]) -> Self {
        Self(space: SpatialSpaceReference(mapping[space.key] ?? space.key), x: x, y: y, z: z)
    }
}

/// A three-dimensional point object whose identity belongs to its host.
public struct GeometrySpatialPoint<Key: Hashable & Codable & Sendable>: Equatable, Sendable {
    public let id: Key
    public let label: String
    public let definition: SpatialFreePointDefinition<Key>

    public init(id: Key, label: String, definition: SpatialFreePointDefinition<Key>) {
        self.id = id
        self.label = label
        self.definition = definition
    }
}
