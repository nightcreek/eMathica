import Foundation
import CryptoKit
import Notebook

typealias NotebookMediaStoredAsset = NotebookMediaAsset
typealias NotebookMediaResolution = NotebookMediaResourceResolution
typealias NotebookMediaFileStoreError = NotebookMediaResourceError

private nonisolated struct NotebookMediaManifest: Codable, Sendable {
    let kind: NotebookMediaKind
    let byteCount: Int
    let sha256: String
}

/// App-owned immutable storage for bytes embedded in Notebook canvas media objects.
/// References contain only provider/key/version identifiers; paths never enter Notebook archives.
actor NotebookMediaFileStore: NotebookMediaResourceProvider {
    nonisolated static let providerID = "notebook.media"
    nonisolated static let maximumResourceBytes = 512 * 1_024 * 1_024

    public nonisolated var maximumResourceBytes: Int { Self.maximumResourceBytes }

    private let rootURL: URL
    private let fileManager: FileManager

    init(rootURL: URL, fileManager: FileManager = .default) {
        self.rootURL = rootURL
        self.fileManager = fileManager
    }

    /// Imports immutable media bytes and returns the stable reference to place in a canvas object.
    public func create(data: Data, kind: NotebookMediaKind) async throws -> NotebookMediaStoredAsset {
        guard data.count <= Self.maximumResourceBytes else { throw NotebookMediaFileStoreError.resourceTooLarge }
        let key = UUID()
        let version = UUID()
        let reference = try Self.reference(key: key, version: version)
        let destination = fileURL(key: key, version: version)
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
        try encodeManifest(for: data, kind: kind).write(to: manifestURL(key: key, version: version), options: .atomic)
        return NotebookMediaStoredAsset(reference: reference, kind: kind, data: data)
    }

    /// Resolves an exact embedded version. Missing/corrupt data is explicit and never replaced with empty bytes.
    public func resolve(_ reference: NotebookResourceReference, kind: NotebookMediaKind) async -> NotebookMediaResolution {
        guard let ids = Self.identities(from: reference) else { return .unknown(reference) }
        let url = fileURL(key: ids.key, version: ids.version)
        guard fileManager.fileExists(atPath: url.path) else { return .missing(reference) }
        do {
            let attributes = try fileManager.attributesOfItem(atPath: url.path)
            if let size = attributes[.size] as? NSNumber,
               size.uint64Value > UInt64(Self.maximumResourceBytes) {
                return .failed(reference, NotebookMediaResourceDiagnostic(code: "notebook_media_too_large", message: "Notebook media resource exceeds the 512 MiB limit."))
            }
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            let manifestData = try Data(contentsOf: manifestURL(key: ids.key, version: ids.version))
            let manifest = try JSONDecoder().decode(NotebookMediaManifest.self, from: manifestData)
            guard manifest.kind == kind, manifest.byteCount == data.count,
                  manifest.sha256 == Self.digest(data) else {
                return .failed(reference, NotebookMediaResourceDiagnostic(code: "notebook_media_integrity_failure", message: "Notebook media bytes do not match their stored manifest."))
            }
            return .found(NotebookMediaStoredAsset(reference: reference, kind: kind, data: data))
        } catch {
            return .failed(reference, NotebookMediaResourceDiagnostic(code: "notebook_media_unreadable", message: "Notebook media resource could not be read."))
        }
    }

    /// Restores bytes for a missing reference while preserving its identity and version.
    public func restore(data: Data, kind: NotebookMediaKind, for reference: NotebookResourceReference) async throws -> NotebookMediaStoredAsset {
        guard data.count <= Self.maximumResourceBytes else { throw NotebookMediaFileStoreError.resourceTooLarge }
        guard let ids = Self.identities(from: reference) else { throw NotebookMediaFileStoreError.invalidReference }
        let destination = fileURL(key: ids.key, version: ids.version)
        guard !fileManager.fileExists(atPath: destination.path) else { throw NotebookMediaFileStoreError.resourceAlreadyExists }
        let manifest: NotebookMediaManifest
        do {
            let manifestData = try Data(contentsOf: manifestURL(key: ids.key, version: ids.version))
            manifest = try JSONDecoder().decode(NotebookMediaManifest.self, from: manifestData)
        } catch { throw NotebookMediaFileStoreError.resourceNotFound }
        guard manifest.kind == kind, manifest.byteCount == data.count,
              manifest.sha256 == Self.digest(data) else { throw NotebookMediaFileStoreError.restorationContentMismatch }
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
        return NotebookMediaStoredAsset(reference: reference, kind: kind, data: data)
    }

    /// Removes one exact version only when the caller supplies the complete retained-reference set
    /// across all durable workspaces, history snapshots, and other owners in the storage domain.
    public func remove(_ reference: NotebookResourceReference, retainedReferences: Set<NotebookResourceReference>) async throws {
        guard let ids = Self.identities(from: reference) else { throw NotebookMediaFileStoreError.invalidReference }
        guard !retainedReferences.contains(reference) else { throw NotebookMediaFileStoreError.resourceStillReferenced }
        let url = fileURL(key: ids.key, version: ids.version)
        guard fileManager.fileExists(atPath: url.path) else { throw NotebookMediaFileStoreError.resourceNotFound }
        try fileManager.removeItem(at: url)
        try? fileManager.removeItem(at: manifestURL(key: ids.key, version: ids.version))
    }

    private func fileURL(key: UUID, version: UUID) -> URL {
        rootURL.appendingPathComponent("\(key.uuidString.lowercased())-\(version.uuidString.lowercased()).media")
    }

    private func manifestURL(key: UUID, version: UUID) -> URL {
        rootURL.appendingPathComponent("\(key.uuidString.lowercased())-\(version.uuidString.lowercased()).json")
    }

    private func encodeManifest(for data: Data, kind: NotebookMediaKind) throws -> Data {
        try JSONEncoder().encode(NotebookMediaManifest(kind: kind, byteCount: data.count, sha256: Self.digest(data)))
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func reference(key: UUID, version: UUID) throws -> NotebookResourceReference {
        try NotebookResourceReference(provider: providerID, key: key.uuidString.lowercased(), version: version.uuidString.lowercased())
    }

    private static func identities(from reference: NotebookResourceReference) -> (key: UUID, version: UUID)? {
        guard reference.provider == providerID,
              let key = UUID(uuidString: reference.key),
              let versionText = reference.version,
              let version = UUID(uuidString: versionText),
              key.uuidString.lowercased() == reference.key.lowercased(),
              version.uuidString.lowercased() == versionText.lowercased() else { return nil }
        return (key, version)
    }
}
