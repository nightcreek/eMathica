import Foundation

/// A source supplied temporarily by a host after a user or platform service selects a file or webpage.
/// The URL is input to the provider only; Notebook archives should store the returned opaque reference.
public struct NotebookMediaLinkSource: Sendable {
    public let kind: NotebookMediaKind
    public let url: URL

    public init(kind: NotebookMediaKind, url: URL) throws {
        switch kind {
        case .webpage:
            guard let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http",
                  url.host?.isEmpty == false else {
                throw NotebookMediaLinkProviderError.invalidSource
            }
        case .image, .pdf, .audio, .video:
            guard url.isFileURL else { throw NotebookMediaLinkProviderError.invalidSource }
        }
        self.kind = kind
        self.url = url
    }
}

/// A temporary host grant. Its URL may contain a local path and must never be encoded into a Notebook archive.
/// The host must release it through its provider when presentation or processing finishes.
public struct NotebookMediaAccessLease: Hashable, Sendable {
    public let id: UUID
    public let reference: NotebookResourceReference
    public let kind: NotebookMediaKind
    public let url: URL

    public init(
        id: UUID = UUID(),
        reference: NotebookResourceReference,
        kind: NotebookMediaKind,
        url: URL
    ) {
        self.id = id
        self.reference = reference
        self.kind = kind
        self.url = url
    }
}

public enum NotebookMediaLinkAccessResolution: Hashable, Sendable {
    case granted(NotebookMediaAccessLease)
    case permissionRequired(NotebookResourceReference)
    case missing(NotebookResourceReference)
    case unknown(NotebookResourceReference)
    case failed(NotebookResourceReference, NotebookMediaResourceDiagnostic)
}

public enum NotebookMediaLinkProviderError: Error, Equatable, Sendable {
    case invalidReference
    case invalidSource
    case resourceNotFound
    case resourceStillReferenced
    case resourceInUse
    case unsupportedKind(NotebookMediaKind)
    case sourceUnavailable
}

/// Host-owned linked-file and webpage access. Implementations persist opaque bookmark/URL keys,
/// reacquire platform permissions when needed, and return only temporary access leases.
public protocol NotebookMediaLinkProvider: Sendable {
    func createLink(for source: NotebookMediaLinkSource) async throws -> NotebookResourceReference
    func acquire(_ reference: NotebookResourceReference, kind: NotebookMediaKind) async -> NotebookMediaLinkAccessResolution
    func renewAccess(for reference: NotebookResourceReference, kind: NotebookMediaKind) async -> NotebookMediaLinkAccessResolution
    func release(_ lease: NotebookMediaAccessLease) async
    func remove(_ reference: NotebookResourceReference, retainedReferences: Set<NotebookResourceReference>) async throws
}
