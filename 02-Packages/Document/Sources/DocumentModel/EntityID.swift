import Foundation

/// Stable local object identity supplied by the owning Document.
/// Its meaning is scoped by the containing document and is not a runtime object address.
public struct EntityID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}
