import Foundation

/// Immutable bytes resolved for one exact Notebook media resource version.
public struct NotebookMediaAsset: Hashable, Sendable {
    public let reference: NotebookResourceReference
    public let kind: NotebookMediaKind
    public let data: Data

    public init(reference: NotebookResourceReference, kind: NotebookMediaKind, data: Data) {
        self.reference = reference
        self.kind = kind
        self.data = data
    }
}

public struct NotebookMediaResourceDiagnostic: Hashable, Codable, Sendable {
    public let code: String
    public let message: String

    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }
}

public enum NotebookMediaResourceResolution: Hashable, Sendable {
    case found(NotebookMediaAsset)
    case missing(NotebookResourceReference)
    case unknown(NotebookResourceReference)
    case failed(NotebookResourceReference, NotebookMediaResourceDiagnostic)
}

public enum NotebookMediaResourceError: Error, Equatable, Sendable {
    case invalidReference
    case resourceAlreadyExists
    case resourceNotFound
    case resourceStillReferenced
    case restorationContentMismatch
    case resourceTooLarge
}

/// Host-provided async capability for importing, resolving, restoring and removing embedded media.
/// Implementations own storage location and durability; Notebook archives store only the stable reference.
public protocol NotebookMediaResourceProvider: Sendable {
    var maximumResourceBytes: Int { get }

    func create(data: Data, kind: NotebookMediaKind) async throws -> NotebookMediaAsset
    func resolve(_ reference: NotebookResourceReference, kind: NotebookMediaKind) async -> NotebookMediaResourceResolution
    func restore(data: Data, kind: NotebookMediaKind, for reference: NotebookResourceReference) async throws -> NotebookMediaAsset
    func remove(_ reference: NotebookResourceReference, retainedReferences: Set<NotebookResourceReference>) async throws
}
