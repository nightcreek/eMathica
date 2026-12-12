import Foundation
import Notebook

private nonisolated enum NotebookMediaLinkStoredSource: Codable, Sendable {
    case fileBookmark(Data)
    case webpage(String)
}

private nonisolated struct NotebookMediaLinkManifest: Codable, Sendable {
    let kind: NotebookMediaKind
    var source: NotebookMediaLinkStoredSource
}

/// App-owned opaque storage for linked files and webpages. Workspace archives receive only the
/// provider/key reference; temporary file URLs are exposed through explicit access leases.
actor NotebookMediaLinkFileStore: NotebookMediaLinkProvider {
    nonisolated static let providerID = "notebook.linked-media"

    private struct ActiveLease {
        let reference: NotebookResourceReference
        let url: URL
        let hasSecurityScope: Bool
    }

    private let rootURL: URL
    private let fileManager: FileManager
    private var activeLeases: [UUID: ActiveLease] = [:]

    init(rootURL: URL, fileManager: FileManager = .default) {
        self.rootURL = rootURL
        self.fileManager = fileManager
    }

    func createLink(for source: NotebookMediaLinkSource) async throws -> NotebookResourceReference {
        let reference = try NotebookResourceReference(
            provider: Self.providerID,
            key: UUID().uuidString.lowercased()
        )
        let storedSource: NotebookMediaLinkStoredSource
        switch source.kind {
        case .webpage:
            storedSource = .webpage(source.url.absoluteString)
        case .image, .pdf, .audio, .video:
            do {
                storedSource = .fileBookmark(try makeBookmarkForSelectedFile(source.url))
            } catch {
                throw NotebookMediaLinkProviderError.sourceUnavailable
            }
        }
        let manifest = NotebookMediaLinkManifest(kind: source.kind, source: storedSource)
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try JSONEncoder().encode(manifest).write(to: manifestURL(for: reference), options: .atomic)
        return reference
    }

    func acquire(
        _ reference: NotebookResourceReference,
        kind: NotebookMediaKind
    ) async -> NotebookMediaLinkAccessResolution {
        guard let key = validKey(for: reference) else { return .unknown(reference) }
        let url = manifestURL(forKey: key)
        guard fileManager.fileExists(atPath: url.path) else { return .missing(reference) }

        do {
            var manifest = try JSONDecoder().decode(
                NotebookMediaLinkManifest.self,
                from: Data(contentsOf: url)
            )
            guard manifest.kind == kind else { return .unknown(reference) }
            switch manifest.source {
            case .webpage(let absoluteString):
                guard let webpageURL = URL(string: absoluteString),
                      let scheme = webpageURL.scheme?.lowercased(),
                      scheme == "http" || scheme == "https",
                      webpageURL.host?.isEmpty == false else {
                    return .failed(reference, NotebookMediaResourceDiagnostic(
                        code: "notebook_media_link_invalid_webpage",
                        message: "The saved webpage reference is invalid."
                    ))
                }
                let lease = NotebookMediaAccessLease(reference: reference, kind: kind, url: webpageURL)
                activeLeases[lease.id] = ActiveLease(
                    reference: reference,
                    url: webpageURL,
                    hasSecurityScope: false
                )
                return .granted(lease)

            case .fileBookmark(let bookmarkData):
                var isStale = false
                let fileURL: URL
                do {
                    fileURL = try resolveBookmark(bookmarkData, stale: &isStale)
                } catch {
                    return .permissionRequired(reference)
                }
                guard fileURL.isFileURL else {
                    return .failed(reference, NotebookMediaResourceDiagnostic(
                        code: "notebook_media_link_invalid_file",
                        message: "The saved file reference did not resolve to a file."
                    ))
                }

                let hasSecurityScope = fileURL.startAccessingSecurityScopedResource()
                guard hasSecurityScope || fileManager.isReadableFile(atPath: fileURL.path) else {
                    return .permissionRequired(reference)
                }
                guard fileManager.fileExists(atPath: fileURL.path) else {
                    if hasSecurityScope { fileURL.stopAccessingSecurityScopedResource() }
                    return .missing(reference)
                }

                if isStale {
                    do {
                        manifest.source = .fileBookmark(try makeBookmark(for: fileURL))
                        try JSONEncoder().encode(manifest).write(to: url, options: .atomic)
                    } catch {
                        if hasSecurityScope { fileURL.stopAccessingSecurityScopedResource() }
                        return .failed(reference, NotebookMediaResourceDiagnostic(
                            code: "notebook_media_link_bookmark_refresh_failed",
                            message: "The file permission record could not be refreshed."
                        ))
                    }
                }

                let lease = NotebookMediaAccessLease(reference: reference, kind: kind, url: fileURL)
                activeLeases[lease.id] = ActiveLease(
                    reference: reference,
                    url: fileURL,
                    hasSecurityScope: hasSecurityScope
                )
                return .granted(lease)
            }
        } catch {
            return .failed(reference, NotebookMediaResourceDiagnostic(
                code: "notebook_media_link_unreadable",
                message: "The linked media permission record could not be read."
            ))
        }
    }

    /// Re-resolves and refreshes stale bookmarks. If the operating system requires a user selection,
    /// the host receives `.permissionRequired` and can ask for a new source before replacing the link.
    func renewAccess(
        for reference: NotebookResourceReference,
        kind: NotebookMediaKind
    ) async -> NotebookMediaLinkAccessResolution {
        await acquire(reference, kind: kind)
    }

    func release(_ lease: NotebookMediaAccessLease) async {
        guard let active = activeLeases[lease.id], active.reference == lease.reference else { return }
        activeLeases.removeValue(forKey: lease.id)
        if active.hasSecurityScope {
            active.url.stopAccessingSecurityScopedResource()
        }
    }

    func remove(
        _ reference: NotebookResourceReference,
        retainedReferences: Set<NotebookResourceReference>
    ) async throws {
        guard validKey(for: reference) != nil else { throw NotebookMediaLinkProviderError.invalidReference }
        guard !retainedReferences.contains(reference) else {
            throw NotebookMediaLinkProviderError.resourceStillReferenced
        }
        guard !activeLeases.values.contains(where: { $0.reference == reference }) else {
            throw NotebookMediaLinkProviderError.resourceInUse
        }
        let url = manifestURL(for: reference)
        guard fileManager.fileExists(atPath: url.path) else {
            throw NotebookMediaLinkProviderError.resourceNotFound
        }
        try fileManager.removeItem(at: url)
    }

    private func makeBookmark(for url: URL) throws -> Data {
        #if os(macOS)
        try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        #else
        try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        #endif
    }

    private func makeBookmarkForSelectedFile(_ url: URL) throws -> Data {
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let hasSecurityScope = url.startAccessingSecurityScopedResource()
        defer {
            if hasSecurityScope { url.stopAccessingSecurityScopedResource() }
        }
        guard hasSecurityScope || fileManager.isReadableFile(atPath: url.path),
              fileManager.fileExists(atPath: url.path) else {
            throw CocoaError(.fileReadNoPermission)
        }
        return try makeBookmark(for: url)
    }

    private func resolveBookmark(_ data: Data, stale: inout Bool) throws -> URL {
        #if os(macOS)
        try URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        )
        #else
        try URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        )
        #endif
    }

    private func manifestURL(for reference: NotebookResourceReference) -> URL {
        manifestURL(forKey: reference.key)
    }

    private func manifestURL(forKey key: String) -> URL {
        rootURL.appendingPathComponent("\(key).json")
    }

    private func validKey(for reference: NotebookResourceReference) -> String? {
        guard reference.provider == Self.providerID,
              reference.version == nil,
              let key = UUID(uuidString: reference.key),
              key.uuidString.lowercased() == reference.key else { return nil }
        return reference.key
    }
}
