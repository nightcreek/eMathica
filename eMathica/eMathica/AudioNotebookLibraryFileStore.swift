import AudioCreation
import Foundation
import Notebook

enum AudioNotebookLibraryFileStoreError: Error, Equatable, Sendable {
    case invalidResourceReference
    case resourceAlreadyExists
    case resourceNotFound
    case archiveTooLarge
}

/// App-owned immutable, versioned storage for Notebook-referenced Audio libraries.
/// The App chooses the root URL and owns its access scope. Each published version receives a new
/// directory entry, so a Notebook reference continues to identify the exact snapshot it captured.
actor AudioNotebookLibraryFileStore: AudioNotebookLibraryResourceProvider {
    static let providerID = "audio.library"
    static let maximumArchiveBytes = 64 * 1_024 * 1_024

    private let rootURL: URL
    private let fileManager: FileManager

    init(rootURL: URL, fileManager: FileManager = .default) {
        self.rootURL = rootURL
        self.fileManager = fileManager
    }

    /// Publishes a new library identity and its first immutable snapshot version.
    func create(_ snapshot: AudioLibrarySnapshot) throws -> NotebookResourceReference {
        let libraryID = UUID()
        return try publish(snapshot, libraryID: libraryID, requiringExistingLibrary: false)
    }

    /// Publishes a new immutable version without changing any older resource reference.
    func publish(
        _ snapshot: AudioLibrarySnapshot,
        updating resource: NotebookResourceReference
    ) throws -> NotebookResourceReference {
        let libraryID = try Self.libraryID(from: resource)
        guard let baseVersionID = Self.versionID(from: resource),
              fileManager.fileExists(atPath: versionURL(libraryID: libraryID, versionID: baseVersionID).path) else {
            throw AudioNotebookLibraryFileStoreError.resourceNotFound
        }
        return try publish(snapshot, libraryID: libraryID, requiringExistingLibrary: true)
    }

    /// Version identity/existence only. The adapter still reads and validates the exact
    /// archive, so probing the reference does not decode an Audio library twice.
    func resolution(for resource: NotebookResourceReference) -> NotebookResourceResolution {
        guard let libraryID = try? Self.libraryID(from: resource),
              let versionID = Self.versionID(from: resource) else { return .unknown }
        return fileManager.fileExists(atPath: versionURL(libraryID: libraryID, versionID: versionID).path)
            ? .resolved : .missing
    }

    func loadAudioLibrary(
        for resource: NotebookResourceReference
    ) async -> AudioNotebookLibraryResourceResult {
        guard !Task.isCancelled else {
            return .failed(Self.diagnostic("audio_load_cancelled", "Audio library loading was cancelled."))
        }
        guard let libraryID = try? Self.libraryID(from: resource),
              let versionID = Self.versionID(from: resource) else {
            return .unknown
        }

        let archiveURL = versionURL(libraryID: libraryID, versionID: versionID)
        guard fileManager.fileExists(atPath: archiveURL.path) else { return .missing }
        do {
            let attributes = try fileManager.attributesOfItem(atPath: archiveURL.path)
            if let size = attributes[.size] as? NSNumber,
               size.uint64Value > UInt64(Self.maximumArchiveBytes) {
                return .failed(Self.diagnostic("audio_archive_too_large", "Audio library archive exceeds the 64 MiB limit."))
            }
            let data = try Data(contentsOf: archiveURL, options: [.mappedIfSafe])
            guard !Task.isCancelled else {
                return .failed(Self.diagnostic("audio_load_cancelled", "Audio library loading was cancelled."))
            }
            return .found(try AudioLibrarySnapshot.decode(data))
        } catch {
            return .failed(Self.diagnostic("audio_archive_unreadable", "Audio library archive could not be decoded."))
        }
    }

    /// Removes every version for a library identity. Existing Notebook references then resolve as missing.
    func deleteLibrary(referencedBy resource: NotebookResourceReference) throws {
        let libraryID = try Self.libraryID(from: resource)
        let url = libraryURL(for: libraryID)
        guard fileManager.fileExists(atPath: url.path) else {
            throw AudioNotebookLibraryFileStoreError.resourceNotFound
        }
        try fileManager.removeItem(at: url)
    }

    /// Removes one unpublished version during a failed host transaction. Callers must only use this
    /// for a reference that has never been committed into any durable Notebook snapshot.
    func discardUnreferencedVersion(_ resource: NotebookResourceReference) throws {
        let libraryID = try Self.libraryID(from: resource)
        guard let versionID = Self.versionID(from: resource) else {
            throw AudioNotebookLibraryFileStoreError.invalidResourceReference
        }
        let url = versionURL(libraryID: libraryID, versionID: versionID)
        guard fileManager.fileExists(atPath: url.path) else {
            throw AudioNotebookLibraryFileStoreError.resourceNotFound
        }
        try fileManager.removeItem(at: url)
    }

    private func publish(
        _ snapshot: AudioLibrarySnapshot,
        libraryID: UUID,
        requiringExistingLibrary: Bool
    ) throws -> NotebookResourceReference {
        let data = try snapshot.encodedData()
        guard data.count <= Self.maximumArchiveBytes else {
            throw AudioNotebookLibraryFileStoreError.archiveTooLarge
        }

        let libraryURL = libraryURL(for: libraryID)
        if requiringExistingLibrary {
            guard fileManager.fileExists(atPath: libraryURL.path) else {
                throw AudioNotebookLibraryFileStoreError.resourceNotFound
            }
        } else {
            try fileManager.createDirectory(at: libraryURL, withIntermediateDirectories: true)
        }

        let versionID = UUID()
        let destinationURL = versionURL(libraryID: libraryID, versionID: versionID)
        let temporaryURL = libraryURL.appendingPathComponent(".\(versionID.uuidString).tmp")
        defer { try? fileManager.removeItem(at: temporaryURL) }
        try data.write(to: temporaryURL, options: .atomic)
        do {
            try fileManager.moveItem(at: temporaryURL, to: destinationURL)
        } catch {
            if !requiringExistingLibrary {
                try? fileManager.removeItem(at: libraryURL)
            }
            throw error
        }

        return try NotebookResourceReference(
            provider: Self.providerID,
            key: libraryID.uuidString.lowercased(),
            version: versionID.uuidString.lowercased()
        )
    }

    private func libraryURL(for id: UUID) -> URL {
        rootURL.appendingPathComponent(id.uuidString.lowercased(), isDirectory: true)
    }

    private func versionURL(libraryID: UUID, versionID: UUID) -> URL {
        libraryURL(for: libraryID).appendingPathComponent("\(versionID.uuidString.lowercased()).json")
    }

    private static func libraryID(from resource: NotebookResourceReference) throws -> UUID {
        guard resource.provider == providerID,
              let id = UUID(uuidString: resource.key),
              id.uuidString.lowercased() == resource.key.lowercased() else {
            throw AudioNotebookLibraryFileStoreError.invalidResourceReference
        }
        return id
    }

    private static func versionID(from resource: NotebookResourceReference) -> UUID? {
        guard let version = resource.version,
              let id = UUID(uuidString: version),
              id.uuidString.lowercased() == version.lowercased() else {
            return nil
        }
        return id
    }

    private static func diagnostic(_ code: String, _ message: String) -> NotebookModuleDiagnostic {
        NotebookModuleDiagnostic(code: code, message: message)
    }
}
