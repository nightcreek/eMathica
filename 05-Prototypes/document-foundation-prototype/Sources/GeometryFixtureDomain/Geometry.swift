/// A free point definition owned by Geometry.
public struct PointDefinition: Codable, Sendable, Equatable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// A circle definition whose reference identity is supplied by its consumer.
public struct CircleDefinition<Reference>: Codable, Sendable, Equatable
where Reference: Codable & Hashable & Sendable {
    public let center: Reference
    public let through: Reference

    public init(center: Reference, through: Reference) {
        self.center = center
        self.through = through
    }
}

/// Geometry remains independent of Document by parameterizing reference identity.
public enum GeometryDefinition<Reference>: Codable, Sendable, Equatable
where Reference: Codable & Hashable & Sendable {
    case point(PointDefinition)
    case circle(CircleDefinition<Reference>)
}

/// A Geometry-owned graph. References live in definitions, not in a Document-side mirror.
public struct GeometryGraph<Reference>: Codable, Sendable, Equatable
where Reference: Codable & Hashable & Sendable {
    public var definitions: [Reference: GeometryDefinition<Reference>]

    public init(definitions: [Reference: GeometryDefinition<Reference>] = [:]) {
        self.definitions = definitions
    }
}
