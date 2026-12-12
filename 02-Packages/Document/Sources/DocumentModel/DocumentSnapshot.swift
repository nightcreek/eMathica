import Foundation

/// In-memory identity for one Document instance. Persistence identity is not defined by this slice.
public struct DocumentID: Hashable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

/// Monotonic revision for one live Document history instance.
public struct DocumentRevision: RawRepresentable, Hashable, Comparable, Sendable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static let initial = DocumentRevision(rawValue: 0)

    public static func < (lhs: DocumentRevision, rhs: DocumentRevision) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Immutable content captured from one Document revision.
public struct DocumentSnapshot<Content: Sendable>: Sendable {
    public let documentID: DocumentID
    public let revision: DocumentRevision
    public let content: Content

    public init(documentID: DocumentID, revision: DocumentRevision, content: Content) {
        self.documentID = documentID
        self.revision = revision
        self.content = content
    }
}

extension DocumentSnapshot: Equatable where Content: Equatable {}
