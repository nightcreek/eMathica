import DocumentModel
import DocumentRuntime
import Foundation
import Notebook
import Persistence
import SpaceFeatureApple

nonisolated enum NotebookSpaceResourceError: Error, Equatable, Sendable {
    case wrongModule
    case invalidReference
    case invalidArchive
    case staleBasis
    case cleanupFailed(publication: String, cleanup: String)
}

/// Immutable resources: Notebook knows the opaque reference, Space owns its archive.
actor NotebookSpaceResourceStore {
    static let providerID = "space.embedded-workspace"
    static let moduleType = NotebookModuleTypeID(rawValue: "preview.workspace.space")
    private static let maximumBytes = SnapshotArchive.maximumArchiveBytes + 257
    private let root: URL

    init(root: URL) { self.root = root }

    func publish(_ value: SpaceEmbeddedWorkspaceSnapshot) throws -> NotebookResourceReference {
        let mode = Array(value.mode.rawValue.utf8)
        guard let length = UInt8(exactly: mode.count), length > 0 else {
            throw NotebookSpaceResourceError.invalidArchive
        }
        var bytes = Data([1, length])
        bytes.append(contentsOf: mode)
        bytes.append(contentsOf: try SnapshotArchive.encode(value.document))
        let reference = try NotebookResourceReference(provider: Self.providerID, key: UUID().uuidString, version: "1")
        let destination = try file(for: reference)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let temporary = root.appendingPathComponent(".\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try bytes.write(to: temporary, options: .withoutOverwriting)
        try FileManager.default.moveItem(at: temporary, to: destination)
        return reference
    }

    func load(_ reference: NotebookResourceReference) throws -> SpaceEmbeddedWorkspaceSnapshot {
        let url = try file(for: reference)
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else {
            throw NotebookSpaceResourceError.invalidArchive
        }
        let stream = try FileHandle(forReadingFrom: url)
        defer { try? stream.close() }
        let bytes = try stream.read(upToCount: Self.maximumBytes + 1) ?? Data()
        guard bytes.count >= 3, bytes.count <= Self.maximumBytes, bytes[0] == 1 else {
            throw NotebookSpaceResourceError.invalidArchive
        }
        let end = 2 + Int(bytes[1])
        guard end < bytes.count, let name = String(data: bytes[2..<end], encoding: .utf8),
              let mode = SpaceWorkspaceMode(rawValue: name) else {
            throw NotebookSpaceResourceError.invalidArchive
        }
        return .init(document: try SnapshotArchive.decodeTransfer(Array(bytes.dropFirst(end))), mode: mode)
    }

    func discardUnreferenced(_ reference: NotebookResourceReference) throws {
        try FileManager.default.removeItem(at: file(for: reference))
    }

    private func file(for reference: NotebookResourceReference) throws -> URL {
        guard reference.provider == Self.providerID, reference.version == "1",
              let key = UUID(uuidString: reference.key), key.uuidString == reference.key else {
            throw NotebookSpaceResourceError.invalidReference
        }
        return root.appendingPathComponent(key.uuidString).appendingPathExtension("space-snapshot")
    }

    nonisolated static func reference(in instance: NotebookModuleInstance) throws -> NotebookResourceReference? {
        guard instance.moduleType == moduleType else { throw NotebookSpaceResourceError.wrongModule }
        let matching = instance.resources.filter { $0.provider == providerID }
        guard matching.count <= 1 else { throw NotebookSpaceResourceError.invalidReference }
        return matching.first
    }
}

extension NotebookWorkspaceEditingSession {
    /// Publishes as one Notebook revision. Older versions stay available for undo and copied blocks.
    func saveSpaceResource(
        _ value: SpaceEmbeddedWorkspaceSnapshot, moduleID: NotebookModuleInstanceID,
        using resources: NotebookSpaceResourceStore, basedOn basis: DocumentCallbackBasis
    ) async throws -> NotebookWorkspaceEditingState {
        let initial = state()
        guard initial.basis == basis else { throw NotebookSpaceResourceError.staleBasis }
        guard let instance = initial.snapshot.content.moduleInstance(id: moduleID) else {
            throw NotebookSpaceResourceError.wrongModule
        }
        let old = try NotebookSpaceResourceStore.reference(in: instance)
        if let old {
            let current = try await resources.load(old)
            if current.mode == value.mode, current.document == value.document {
                return try await commit(initial.snapshot.content, basedOn: basis)
            }
        }
        let version = try await resources.publish(value)
        do {
            let replacement = try NotebookModuleInstance(id: instance.id, moduleType: instance.moduleType,
                moduleVersion: instance.moduleVersion, configuration: instance.configuration,
                displayConfiguration: instance.displayConfiguration, objectReferences: instance.objectReferences,
                resources: instance.resources.filter { $0.provider != NotebookSpaceResourceStore.providerID } + [version],
                layout: instance.layout)
            let candidate = try initial.snapshot.content.replacingModuleInstance(replacement)
            return try await commit(candidate, basedOn: basis)
        } catch {
            do {
                try await resources.discardUnreferenced(version)
            } catch let cleanup {
                throw NotebookSpaceResourceError.cleanupFailed(publication: String(describing: error),
                    cleanup: String(describing: cleanup))
            }
            throw error
        }
    }
}

/// One open canvas editor on a pinned Notebook basis. Reopen resolves the current revision.
@MainActor
final class NotebookSpaceEditingDraft {
    let session: SpaceWorkspaceSession
    private let baseline: SpaceEmbeddedWorkspaceSnapshot
    private let moduleID: NotebookModuleInstanceID
    private let basis: DocumentCallbackBasis

    private init(session: SpaceWorkspaceSession, moduleID: NotebookModuleInstanceID,
                 basis: DocumentCallbackBasis) throws {
        self.session = session
        self.moduleID = moduleID
        self.basis = basis
        self.baseline = try session.captureEmbeddedSnapshot()
    }

    static func open(moduleID: NotebookModuleInstanceID, state: NotebookWorkspaceEditingState,
                     using resources: NotebookSpaceResourceStore) async throws -> NotebookSpaceEditingDraft {
        guard let instance = state.snapshot.content.moduleInstance(id: moduleID) else {
            throw NotebookSpaceResourceError.wrongModule
        }
        let session: SpaceWorkspaceSession
        if let reference = try NotebookSpaceResourceStore.reference(in: instance) {
            session = try SpaceWorkspaceSession(embeddedSnapshot: await resources.load(reference))
        } else {
            session = SpaceWorkspaceSession()
        }
        return try .init(session: session, moduleID: moduleID, basis: state.basis)
    }

    func save(to editor: NotebookWorkspaceEditingSession, using resources: NotebookSpaceResourceStore)
        async throws -> NotebookWorkspaceEditingState? {
        let value = try session.captureEmbeddedSnapshot()
        guard value.mode != baseline.mode || value.document != baseline.document else { return nil }
        return try await editor.saveSpaceResource(value, moduleID: moduleID, using: resources, basedOn: basis)
    }
}
