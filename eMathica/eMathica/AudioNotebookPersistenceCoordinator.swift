import AudioCreation
import DocumentRuntime
import DocumentModel
import Foundation
import Notebook

enum AudioNotebookPersistenceCoordinatorError: Error, Equatable, Sendable {
    case staleRevision
    case targetModuleMissing
    case targetIsNotAudioLibrary
    case sourceLibraryUnavailable(String)
    case rollbackFailed(publicationFailure: String, cleanupFailure: String)
}

nonisolated struct AudioNotebookIndependentCopyResult: Sendable {
    let snapshot: NotebookWorkspaceSnapshot
    let moduleInstanceID: NotebookModuleInstanceID
    let resource: NotebookResourceReference
}

/// Serializes one host-side Audio-library edit with its containing Notebook snapshot.
/// The Audio value is published first as an immutable version; the Notebook snapshot is the commit
/// point because it is the durable reference that makes the new Audio version reachable.
actor AudioNotebookPersistenceCoordinator {
    private var history: DocumentHistory<NotebookWorkspace>
    private let moduleInstanceID: NotebookModuleInstanceID
    private let workspaceURL: URL
    private let workspaceStore: NotebookWorkspaceFileStore
    private let libraryStore: AudioNotebookLibraryFileStore
    private let moduleAdapter: AudioNotebookModuleAdapter
    private let dependencyEventHub: NotebookDependencyEventHub

    init(
        snapshot: NotebookWorkspaceSnapshot,
        moduleInstanceID: NotebookModuleInstanceID,
        workspaceURL: URL,
        workspaceStore: NotebookWorkspaceFileStore,
        libraryStore: AudioNotebookLibraryFileStore,
        moduleAdapter: AudioNotebookModuleAdapter
    ) throws {
        self.history = DocumentHistory(restoring: snapshot)
        self.moduleInstanceID = moduleInstanceID
        self.workspaceURL = workspaceURL
        self.workspaceStore = workspaceStore
        self.libraryStore = libraryStore
        self.moduleAdapter = moduleAdapter
        self.dependencyEventHub = try NotebookDependencyEventHub(workspace: snapshot.content)
    }

    /// Subscribe a consumer to dependency changes for this persisted Notebook session.
    func subscribeToDependencyChanges(
        for consumerInstanceID: NotebookModuleInstanceID
    ) async -> NotebookDependencySubscription {
        await dependencyEventHub.subscribe(to: consumerInstanceID)
    }

    func acknowledgeDependencyResync(
        for subscription: NotebookDependencySubscription
    ) async {
        await dependencyEventHub.acknowledgeResync(for: subscription)
    }

    func currentSnapshot() -> NotebookWorkspaceSnapshot {
        history.current
    }

    /// Reconciles this in-memory session with the authoritative workspace file after an external edit.
    /// Reload discards the local undo/redo stack because that history was based on an older snapshot.
    @discardableResult
    func reloadFromDisk() async throws -> NotebookWorkspaceSnapshot {
        let previous = history.current
        let reloaded = try await workspaceStore.load(at: workspaceURL)
        guard reloaded.documentID == previous.documentID else {
            throw NotebookWorkspaceFileStoreError.documentIdentityMismatch
        }
        guard reloaded.content.id == previous.content.id else {
            throw NotebookDependencyEventHubError.workspaceIdentityChanged
        }
        guard let instance = reloaded.content.moduleInstance(id: moduleInstanceID) else {
            throw AudioNotebookPersistenceCoordinatorError.targetModuleMissing
        }
        guard instance.moduleType == AudioNotebookModuleAdapter.moduleTypeID,
              instance.resources.count == 1,
              instance.resources[0].provider == AudioNotebookLibraryFileStore.providerID else {
            throw AudioNotebookPersistenceCoordinatorError.targetIsNotAudioLibrary
        }

        history = DocumentHistory(restoring: reloaded)
        await synchronizeLoadedAudioModule(from: previous, to: reloaded)
        await publishCommittedChanges(from: previous, to: reloaded)
        return reloaded
    }

    func canUndo() -> Bool { history.canUndo }

    func canRedo() -> Bool { history.canRedo }

    @discardableResult
    func undo() async throws -> NotebookWorkspaceSnapshot {
        try await restoreHistoryValue { staged, revision in
            try staged.undo(basedOn: revision)
        }
    }

    @discardableResult
    func redo() async throws -> NotebookWorkspaceSnapshot {
        try await restoreHistoryValue { staged, revision in
            try staged.redo(basedOn: revision)
        }
    }

    /// Publishes a new immutable Audio resource version and atomically advances the Notebook file
    /// to a revision referencing it. A stale revision is rejected before allocating the new version.
    /// If Notebook publication fails, the never-referenced Audio version is discarded.
    @discardableResult
    func replaceAudioLibrary(
        with audioLibrary: AudioLibrarySnapshot,
        basedOn expectedRevision: DocumentRevision
    ) async throws -> NotebookWorkspaceSnapshot {
        let base = history.current
        guard base.revision == expectedRevision else {
            throw AudioNotebookPersistenceCoordinatorError.staleRevision
        }
        guard let currentInstance = base.content.moduleInstance(id: moduleInstanceID) else {
            throw AudioNotebookPersistenceCoordinatorError.targetModuleMissing
        }
        guard currentInstance.moduleType == AudioNotebookModuleAdapter.moduleTypeID,
              currentInstance.resources.count == 1,
              currentInstance.resources[0].provider == AudioNotebookModuleAdapter.moduleTypeID.rawValue else {
            throw AudioNotebookPersistenceCoordinatorError.targetIsNotAudioLibrary
        }

        let baseResource = currentInstance.resources[0]
        let nextResource = try await libraryStore.publish(audioLibrary, updating: baseResource)
        do {
            let configuration = try moduleAdapter.moduleConfiguration(for: nextResource)
            let replacement = try NotebookModuleInstance(
                id: currentInstance.id,
                moduleType: currentInstance.moduleType,
                moduleVersion: currentInstance.moduleVersion,
                configuration: configuration,
                displayConfiguration: currentInstance.displayConfiguration,
                objectReferences: currentInstance.objectReferences,
                resources: [nextResource],
                layout: currentInstance.layout
            )
            let candidateWorkspace = try base.content.replacingModuleInstance(replacement)
            var candidateHistory = history
            let candidate = try candidateHistory.commit(
                candidateWorkspace,
                basedOn: expectedRevision
            )
            _ = try await workspaceStore.save(
                candidate,
                at: workspaceURL,
                condition: .replaceExact(expectedSnapshot: base)
            )
            // Publish the in-memory commit before any awaited notification can reenter this actor.
            history = candidateHistory
            _ = await moduleAdapter.publishCommittedLibrary(
                audioLibrary,
                instanceID: moduleInstanceID,
                replacing: baseResource,
                with: nextResource
            )
            await publishCommittedChanges(from: base, to: candidate)
            return candidate
        } catch {
            let publicationFailure = String(describing: error)
            do {
                try await libraryStore.discardUnreferencedVersion(nextResource)
            } catch {
                throw AudioNotebookPersistenceCoordinatorError.rollbackFailed(
                    publicationFailure: publicationFailure,
                    cleanupFailure: String(describing: error)
                )
            }
            throw error
        }
    }

    /// Creates an independent Audio module on a Notebook page. Both the module and its Audio
    /// resource receive new identities; the Notebook snapshot is the visibility point.
    func copyAudioLibraryIndependently(
        to pageID: NotebookPageID,
        at index: Int? = nil,
        as newInstanceID: NotebookModuleInstanceID = NotebookModuleInstanceID(),
        basedOn expectedRevision: DocumentRevision
    ) async throws -> AudioNotebookIndependentCopyResult {
        let base = history.current
        guard base.revision == expectedRevision else {
            throw AudioNotebookPersistenceCoordinatorError.staleRevision
        }
        guard let source = base.content.moduleInstance(id: moduleInstanceID) else {
            throw AudioNotebookPersistenceCoordinatorError.targetModuleMissing
        }
        guard source.moduleType == AudioNotebookModuleAdapter.moduleTypeID,
              source.resources.count == 1,
              source.resources[0].provider == AudioNotebookLibraryFileStore.providerID else {
            throw AudioNotebookPersistenceCoordinatorError.targetIsNotAudioLibrary
        }

        let sourceResource = source.resources[0]
        let sourceLibrary: AudioLibrarySnapshot
        switch await libraryStore.loadAudioLibrary(for: sourceResource) {
        case .found(let snapshot): sourceLibrary = snapshot
        case .missing: throw AudioNotebookPersistenceCoordinatorError.sourceLibraryUnavailable("missing")
        case .unknown: throw AudioNotebookPersistenceCoordinatorError.sourceLibraryUnavailable("unknown")
        case .failed(let diagnostic):
            throw AudioNotebookPersistenceCoordinatorError.sourceLibraryUnavailable(diagnostic.message)
        }

        let independentLibrary = try sourceLibrary.independentCopy()
        let resource = try await libraryStore.create(independentLibrary)
        do {
            let configuration = try moduleAdapter.moduleConfiguration(for: resource)
            let instance = try NotebookModuleInstance(
                id: newInstanceID,
                moduleType: source.moduleType,
                moduleVersion: source.moduleVersion,
                configuration: configuration,
                displayConfiguration: source.displayConfiguration,
                resources: [resource],
                layout: source.layout
            )
            guard moduleAdapter.validate(instance).isEmpty else {
                throw AudioNotebookModuleAdapterError.invalidConfiguration
            }
            let candidateWorkspace = try base.content.addingModuleInstance(instance, to: pageID, at: index)
            var candidateHistory = history
            let candidate = try candidateHistory.commit(candidateWorkspace, basedOn: expectedRevision)
            _ = try await workspaceStore.save(
                candidate,
                at: workspaceURL,
                condition: .replaceExact(expectedSnapshot: base)
            )
            history = candidateHistory
            await publishCommittedChanges(from: base, to: candidate)
            return AudioNotebookIndependentCopyResult(
                snapshot: candidate,
                moduleInstanceID: newInstanceID,
                resource: resource
            )
        } catch {
            let publicationFailure = String(describing: error)
            do {
                try await libraryStore.deleteLibrary(referencedBy: resource)
            } catch {
                throw AudioNotebookPersistenceCoordinatorError.rollbackFailed(
                    publicationFailure: publicationFailure,
                    cleanupFailure: String(describing: error)
                )
            }
            throw error
        }
    }

    private func restoreHistoryValue(
        _ restore: (inout DocumentHistory<NotebookWorkspace>, DocumentRevision) throws -> NotebookWorkspaceSnapshot
    ) async throws -> NotebookWorkspaceSnapshot {
        let base = history.current
        var candidateHistory = history
        let candidate = try restore(&candidateHistory, base.revision)
        _ = try await workspaceStore.save(
            candidate,
            at: workspaceURL,
            condition: .replaceExact(expectedSnapshot: base)
        )
        // Event consumers that reenter after a notification must observe the committed history value.
        history = candidateHistory
        await synchronizeLoadedAudioModule(from: base, to: candidate)
        await publishCommittedChanges(from: base, to: candidate)
        return candidate
    }

    private func publishCommittedChanges(
        from previous: NotebookWorkspaceSnapshot,
        to next: NotebookWorkspaceSnapshot
    ) async {
        do {
            try await dependencyEventHub.replaceWorkspace(next.content)
        } catch {
            // The persisted snapshot remains authoritative; the session can be rebuilt from it.
            return
        }

        guard let oldInstance = previous.content.moduleInstance(id: moduleInstanceID),
              let newInstance = next.content.moduleInstance(id: moduleInstanceID),
              let oldResource = oldInstance.resources.first,
              let newResource = newInstance.resources.first,
              oldResource != newResource,
              oldResource.provider == AudioNotebookLibraryFileStore.providerID,
              newResource.provider == AudioNotebookLibraryFileStore.providerID,
              let revision = newResource.version else { return }

        guard let change = try? NotebookDependencySourceChange(
            source: .resource(provider: newResource.provider, key: newResource.key),
            revision: revision
        ) else { return }
        _ = try? await dependencyEventHub.publish(change)
    }

    private func synchronizeLoadedAudioModule(
        from previous: NotebookWorkspaceSnapshot,
        to next: NotebookWorkspaceSnapshot
    ) async {
        guard let previousInstance = previous.content.moduleInstance(id: moduleInstanceID),
              let nextInstance = next.content.moduleInstance(id: moduleInstanceID),
              let previousResource = previousInstance.resources.first,
              let nextResource = nextInstance.resources.first,
              previousResource != nextResource else { return }

        switch await libraryStore.loadAudioLibrary(for: nextResource) {
        case .found(let snapshot):
            _ = await moduleAdapter.publishCommittedLibrary(
                snapshot,
                instanceID: moduleInstanceID,
                replacing: previousResource,
                with: nextResource
            )
        case .missing:
            await moduleAdapter.invalidateLoadedLibrary(
                instanceID: moduleInstanceID,
                expectedResource: previousResource,
                reason: .requiredResourceMissing(nextResource)
            )
        case .unknown:
            await moduleAdapter.invalidateLoadedLibrary(
                instanceID: moduleInstanceID,
                expectedResource: previousResource,
                reason: .requiredResourceResolutionUnknown(nextResource)
            )
        case .failed(let diagnostic):
            await moduleAdapter.invalidateLoadedLibrary(
                instanceID: moduleInstanceID,
                expectedResource: previousResource,
                diagnostics: [diagnostic]
            )
        }
    }
}
