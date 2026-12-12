/// Geometry accepts caller-owned stable keys and does not import Document identity types.
public struct PointReference<Key: Hashable & Codable & Sendable>: Hashable, Codable, Sendable {
    public let key: Key
    public init(_ key: Key) { self.key = key }
}

public struct CircleDefinition<Key: Hashable & Codable & Sendable>: Hashable, Codable, Sendable {
    public let center: PointReference<Key>
    public let through: PointReference<Key>

    public init(center: PointReference<Key>, through: PointReference<Key>) {
        self.center = center
        self.through = through
    }
}
