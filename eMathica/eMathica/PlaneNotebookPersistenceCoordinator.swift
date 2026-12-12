import DocumentModel
import DocumentRuntime
import Foundation
import Notebook
import PlaneFeature

enum PlaneNotebookPersistenceCoordinatorError: Error, Equatable, Sendable {
    case persistentResourceStoreUnavailable
    case staleRevision
    case targetModuleMissing
    case targetIsNotPlane
    case functionReferenceMissing(EntityID)
    case rollbackFailed(publicationFailure: String, cleanupFailure: String)
}

nonisolated struct PlaneNotebookCommitResult: Sendable {
    let snapshot: NotebookWorkspaceSnapshot
    /// `nil` means the committed workspace no longer contains the coordinated Plane instance.
    let moduleLoadResult: NotebookModuleLoadResult?
}

/// Publishes a Plane definition version and its Notebook reference as one host revision.
/// The immutable resource is written first; the exact Notebook snapshot is the visibility point.
actor PlaneNotebookPersistenceCoordinator {
    private var history: DocumentHistory<NotebookWorkspace>
    private let moduleInstanceID: NotebookModuleInstanceID
    private let workspaceURL: URL
    private let workspaceStore: NotebookWorkspaceFileStore
    private let functionStore: PlaneNotebookFunctionFileStore
    private let moduleAdapter: PlaneNotebookModuleAdapter
    private let moduleCatalog: NotebookModuleCatalog
    private let dependencyEventHub: NotebookDependencyEventHub

    init(
        snapshot: NotebookWorkspaceSnapshot,
        moduleInstanceID: NotebookModuleInstanceID,
        workspaceURL: URL,
        workspaceStore: NotebookWorkspaceFileStore,
        functionStore: PlaneNotebookFunctionFileStore,
        moduleAdapter: PlaneNotebookModuleAdapter,
        moduleCatalog: NotebookModuleCatalog
    ) throws {
        guard moduleAdapter.supportsPersistentFunctionResources else {
            throw PlaneNotebookPersistenceCoordinatorError.persistentResourceStoreUnavailable
        }
        self.history = DocumentHistory(restoring: snapshot)
        self.moduleInstanceID = moduleInstanceID
        self.workspaceURL = workspaceURL
        self.workspaceStore = workspaceStore
        self.functionStore = functionStore
        self.moduleAdapter = moduleAdapter
        self.moduleCatalog = moduleCatalog
        self.dependencyEventHub = try NotebookDependencyEventHub(workspace: snapshot.content)
    }

    func currentSnapshot() -> NotebookWorkspaceSnapshot { history.current }
    func canUndo() -> Bool { history.canUndo }
    func canRedo() -> Bool { history.canRedo }

    func subscribeToDependencyChanges(
        for consumerInstanceID: NotebookModuleInstanceID
    ) async -> NotebookDependencySubscription {
        await dependencyEventHub.subscribe(to: consumerInstanceID)
    }

    func acknowledgeDependencyResync(for subscription: NotebookDependencySubscription) async {
        await dependencyEventHub.acknowledgeResync(for: subscription)
    }

    /// Creates a Plane module, function resource, and positioned canvas window in one committed
    /// Notebook revision. The host supplies the Document entity identity and page-space frame.
    @discardableResult
    func insertFunctionModule(
        _ input: PlaneFunctionDownstreamInput,
        entityID: EntityID,
        onPage pageID: NotebookPageID,
        viewport: PlaneNotebookViewportValue,
        windowTransform: NotebookCanvasTransform,
        at canvasIndex: Int? = nil,
        basedOn expectedRevision: DocumentRevision
    ) async throws -> PlaneNotebookCommitResult {
        let base = history.current
        guard base.revision == expectedRevision else {
            throw PlaneNotebookPersistenceCoordinatorError.staleRevision
        }
        guard base.content.moduleInstance(id: moduleInstanceID) == nil else {
            throw NotebookWorkspaceError.duplicateModuleIdentity(moduleInstanceID)
        }
        let resource = try await functionStore.create(
            documentID: base.documentID,
            entityID: entityID,
            input: input
        )
        do {
            let reference = try NotebookObjectReference(entityID: entityID, role: "function-definition")
            let baseInstance = try moduleAdapter.makeInstance(
                id: moduleInstanceID,
                configuration: moduleAdapter.moduleConfiguration(viewport: viewport),
                displayConfiguration: .empty
            )
            let withReference = try moduleAdapter.addingObjectReferences([reference], to: baseInstance)
            let instance = try moduleAdapter.addingFunctionResource(resource, to: withReference)
            let window = NotebookCanvasObject(
                transform: windowTransform,
                content: .embeddedCalculator(moduleInstanceID)
            )
            let candidateWorkspace = try base.content.addingEmbeddedCalculator(
                instance,
                object: window,
                to: pageID,
                at: canvasIndex
            )
            let candidate = try await commit(candidateWorkspace, basedOn: expectedRevision, replacing: base)
            await publishCommittedChanges(from: base, to: candidate, entityID: entityID)
            return PlaneNotebookCommitResult(
                snapshot: candidate,
                moduleLoadResult: await loadPlaneModule(from: candidate)
            )
        } catch {
            let publicationFailure = String(describing: error)
            do {
                try await functionStore.discardUnreferencedVersion(resource)
            } catch {
                throw PlaneNotebookPersistenceCoordinatorError.rollbackFailed(
                    publicationFailure: publicationFailure,
                    cleanupFailure: String(describing: error)
                )
            }
            throw error
        }
    }

    /// Creates or updates one referenced function. A failed exact-snapshot save discards the
    /// newly published version and leaves the coordinator history at its original revision.
    @discardableResult
    func replaceFunction(
        _ input: PlaneFunctionDownstreamInput,
        for entityID: EntityID,
        basedOn expectedRevision: DocumentRevision
    ) async throws -> PlaneNotebookCommitResult {
        let base = history.current
        guard base.revision == expectedRevision else {
            throw PlaneNotebookPersistenceCoordinatorError.staleRevision
        }
        guard let instance = base.content.moduleInstance(id: moduleInstanceID) else {
            throw PlaneNotebookPersistenceCoordinatorError.targetModuleMissing
        }
        guard instance.moduleType == PlaneNotebookModuleAdapter.moduleTypeID else {
            throw PlaneNotebookPersistenceCoordinatorError.targetIsNotPlane
        }
        guard instance.objectReferences.contains(where: {
            $0.entityID == entityID && $0.role == "function-definition"
        }) else {
            throw PlaneNotebookPersistenceCoordinatorError.functionReferenceMissing(entityID)
        }

        let priorResource = instance.resources.first {
            PlaneNotebookFunctionFileStore.matches($0, entityID: entityID)
        }
        let nextResource: NotebookResourceReference
        if let priorResource {
            nextResource = try await functionStore.publish(input, updating: priorResource)
        } else {
            nextResource = try await functionStore.create(
                documentID: base.documentID,
                entityID: entityID,
                input: input
            )
        }

        do {
            let replacement = try moduleAdapter.addingFunctionResource(nextResource, to: instance)
            let candidateWorkspace = try base.content.replacingModuleInstance(replacement)
            let candidate = try await commit(candidateWorkspace, basedOn: expectedRevision, replacing: base)
            await publishCommittedChanges(from: base, to: candidate, entityID: entityID)
            let loadResult = await loadPlaneModule(from: candidate)
            return PlaneNotebookCommitResult(snapshot: candidate, moduleLoadResult: loadResult)
        } catch {
            let publicationFailure = String(describing: error)
            do {
                try await functionStore.discardUnreferencedVersion(nextResource)
            } catch {
                throw PlaneNotebookPersistenceCoordinatorError.rollbackFailed(
                    publicationFailure: publicationFailure,
                    cleanupFailure: String(describing: error)
                )
            }
            throw error
        }
    }

    @discardableResult
    func undo() async throws -> PlaneNotebookCommitResult {
        try await restoreHistoryValue { staged, revision in try staged.undo(basedOn: revision) }
    }

    @discardableResult
    func redo() async throws -> PlaneNotebookCommitResult {
        try await restoreHistoryValue { staged, revision in try staged.redo(basedOn: revision) }
    }

    /// Reloads an externally committed snapshot and discards local undo/redo history.
    @discardableResult
    func reloadFromDisk() async throws -> PlaneNotebookCommitResult {
        let previous = history.current
        let reloaded = try await workspaceStore.load(at: workspaceURL)
        guard reloaded.documentID == previous.documentID else {
            throw NotebookWorkspaceFileStoreError.documentIdentityMismatch
        }
        guard reloaded.content.id == previous.content.id else {
            throw NotebookDependencyEventHubError.workspaceIdentityChanged
        }
        guard reloaded.content.moduleInstance(id: moduleInstanceID)?.moduleType == PlaneNotebookModuleAdapter.moduleTypeID else {
            throw PlaneNotebookPersistenceCoordinatorError.targetModuleMissing
        }
        history = DocumentHistory(restoring: reloaded)
        await publishCommittedChanges(from: previous, to: reloaded, entityID: nil)
        return PlaneNotebookCommitResult(snapshot: reloaded, moduleLoadResult: await loadPlaneModule(from: reloaded))
    }

    private func restoreHistoryValue(
        _ restore: (inout DocumentHistory<NotebookWorkspace>, DocumentRevision) throws -> NotebookWorkspaceSnapshot
    ) async throws -> PlaneNotebookCommitResult {
        let base = history.current
        var candidateHistory = history
        let candidate = try restore(&candidateHistory, base.revision)
        _ = try await workspaceStore.save(
            candidate,
            at: workspaceURL,
            condition: .replaceExact(expectedSnapshot: base)
        )
        history = candidateHistory
        await publishCommittedChanges(from: base, to: candidate, entityID: nil)
        return PlaneNotebookCommitResult(snapshot: candidate, moduleLoadResult: await loadPlaneModule(from: candidate))
    }

    private func commit(
        _ workspace: NotebookWorkspace,
        basedOn revision: DocumentRevision,
        replacing base: NotebookWorkspaceSnapshot
    ) async throws -> NotebookWorkspaceSnapshot {
        var candidateHistory = history
        let candidate = try candidateHistory.commit(workspace, basedOn: revision)
        _ = try await workspaceStore.save(
            candidate,
            at: workspaceURL,
            condition: .replaceExact(expectedSnapshot: base)
        )
        history = candidateHistory
        return candidate
    }

    private func loadPlaneModule(from snapshot: NotebookWorkspaceSnapshot) async -> NotebookModuleLoadResult? {
        guard let instance = snapshot.content.moduleInstance(id: moduleInstanceID) else { return nil }
        let resolution = await functionStore.resolutionSet(for: instance)
        return await moduleCatalog.load(
            instance,
            resolvedReferences: resolution.objects,
            resolvedResources: resolution.resources
        )
    }

    private func publishCommittedChanges(
        from previous: NotebookWorkspaceSnapshot,
        to next: NotebookWorkspaceSnapshot,
        entityID explicitEntityID: EntityID?
    ) async {
        do { try await dependencyEventHub.replaceWorkspace(next.content) }
        catch { return }
        let previousInstance = previous.content.moduleInstance(id: moduleInstanceID)
        let nextInstance = next.content.moduleInstance(id: moduleInstanceID)
        let changedEntityIDs: Set<EntityID>
        if let explicitEntityID {
            changedEntityIDs = [explicitEntityID]
        } else {
            let oldByEntity = Dictionary(uniqueKeysWithValues: (previousInstance?.objectReferences ?? []).map { ($0.entityID, $0) })
            let newByEntity = Dictionary(uniqueKeysWithValues: (nextInstance?.objectReferences ?? []).map { ($0.entityID, $0) })
            changedEntityIDs = Set(Set(oldByEntity.keys).union(newByEntity.keys).filter { entityID in
                let oldResource = previousInstance?.resources.first {
                    PlaneNotebookFunctionFileStore.matches($0, entityID: entityID)
                }
                let newResource = nextInstance?.resources.first {
                    PlaneNotebookFunctionFileStore.matches($0, entityID: entityID)
                }
                return oldResource != newResource
            })
        }
        for entityID in changedEntityIDs {
            let resource = nextInstance?.resources.first {
                PlaneNotebookFunctionFileStore.matches($0, entityID: entityID)
            }
            let revision = resource?.version ?? "unreferenced-\(next.revision.rawValue)"
            guard let change = try? NotebookDependencySourceChange(
                source: .documentObject(entityID),
                revision: revision
            ) else { continue }
            _ = try? await dependencyEventHub.publish(change)
        }
    }
}
