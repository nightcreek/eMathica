import Foundation
import AudioCreation
import AudioFeature
import DocumentModel
import AudioPlayback
import Notebook

struct AudioNotebookWorkspaceSession: Sendable {
    let snapshot: NotebookWorkspaceSnapshot
    let audioInstanceID: NotebookModuleInstanceID
    let moduleLoadResult: NotebookModuleLoadResult
    let persistenceCoordinator: AudioNotebookPersistenceCoordinator
}

enum AudioNotebookBackendCompositionError: Error, Equatable, Sendable {
    case creationRollbackFailed(publicationFailure: String, cleanupFailure: String)
}

/// Backend-only host composition for Plane and Audio modules embedded in Notebook.
/// The caller supplies the storage root and owns this value for the intended App session lifetime.
@MainActor
struct AudioNotebookBackendComposition: Sendable {
    let libraryStore: AudioNotebookLibraryFileStore
    let mediaStore: NotebookMediaFileStore
    let mediaLinkStore: NotebookMediaLinkFileStore
    let planeFunctionStore: PlaneNotebookFunctionFileStore
    let adapter: AudioNotebookModuleAdapter
    let planeAdapter: PlaneNotebookModuleAdapter
    let moduleCatalog: NotebookModuleCatalog
    let workspaceStore: NotebookWorkspaceFileStore
    /// One App-scoped transport owner shared by feature coordinators that need device playback.
    let audioPlaybackController: AudioPlaybackController

    init(
        libraryRootURL: URL,
        planeFunctionResolver: PlaneNotebookFunctionResolver? = nil,
        additionalModuleAdapters: [any NotebookModuleAdapter] = []
    ) throws {
        let store = AudioNotebookLibraryFileStore(rootURL: libraryRootURL)
        let mediaStore = NotebookMediaFileStore(rootURL: libraryRootURL.appendingPathComponent("notebook-media", isDirectory: true))
        let mediaLinkStore = NotebookMediaLinkFileStore(rootURL: libraryRootURL.appendingPathComponent("notebook-linked-media", isDirectory: true))
        let planeFunctionStore = PlaneNotebookFunctionFileStore(rootURL: libraryRootURL.appendingPathComponent("plane-functions", isDirectory: true))
        let adapter = try AudioNotebookModuleAdapter(resourceProvider: store)
        let planeAdapter: PlaneNotebookModuleAdapter
        if let planeFunctionResolver {
            planeAdapter = try PlaneNotebookModuleAdapter(resolveFunction: planeFunctionResolver)
        } else {
            planeAdapter = try PlaneNotebookModuleAdapter(functionResourceStore: planeFunctionStore)
        }
        let workspaceStore = NotebookWorkspaceFileStore()
        self.libraryStore = store
        self.mediaStore = mediaStore
        self.mediaLinkStore = mediaLinkStore
        self.planeFunctionStore = planeFunctionStore
        self.adapter = adapter
        self.planeAdapter = planeAdapter
        self.moduleCatalog = try NotebookModuleCatalog(adapters: [adapter, planeAdapter] + additionalModuleAdapters)
        self.workspaceStore = workspaceStore
        self.audioPlaybackController = AudioPlaybackController()
    }

    /// Ordinary Notebook authoring uses the same workspace store as the embedded adapters.
    func createNotebookEditingSession(
        _ workspace: NotebookWorkspace, at url: URL
    ) async throws -> NotebookWorkspaceEditingSession {
        try await NotebookWorkspaceEditingSession.create(workspace, at: url, store: workspaceStore)
    }

    func openNotebookEditingSession(at url: URL) async throws -> NotebookWorkspaceEditingSession {
        try await NotebookWorkspaceEditingSession.open(at: url, store: workspaceStore)
    }

    /// Embedded windows restore persisted versions with their own adapters. This
    /// does not reuse the standalone catalog, injected resolvers or playback transport.
    func makeEmbeddedPageSession(for snapshot: NotebookWorkspaceSnapshot) throws -> NotebookEmbeddedPageSession {
        try NotebookEmbeddedPageSession(
            workspace: snapshot.content, audioStore: libraryStore, planeStore: planeFunctionStore
        )
    }

    func makeEmbeddedRevisionSession(for snapshot: NotebookWorkspaceSnapshot) throws -> NotebookEmbeddedRevisionSession {
        try NotebookEmbeddedRevisionSession(snapshot: snapshot, audioStore: libraryStore, planeStore: planeFunctionStore)
    }

    /// Resolves saved Plane object IDs and exact versioned definition resources for a module restore.
    func loadPlaneModule(_ instance: NotebookModuleInstance) async -> NotebookModuleLoadResult {
        let resolution = await planeFunctionStore.resolutionSet(for: instance)
        return await moduleCatalog.load(
            instance,
            resolvedReferences: resolution.objects,
            resolvedResources: resolution.resources
        )
    }

    func makePersistenceCoordinator(
        snapshot: NotebookWorkspaceSnapshot,
        audioInstanceID: NotebookModuleInstanceID,
        workspaceURL: URL
    ) throws -> AudioNotebookPersistenceCoordinator {
        try AudioNotebookPersistenceCoordinator(
            snapshot: snapshot,
            moduleInstanceID: audioInstanceID,
            workspaceURL: workspaceURL,
            workspaceStore: workspaceStore,
            libraryStore: libraryStore,
            moduleAdapter: adapter
        )
    }

    func makePlanePersistenceCoordinator(
        snapshot: NotebookWorkspaceSnapshot,
        planeInstanceID: NotebookModuleInstanceID,
        workspaceURL: URL
    ) throws -> PlaneNotebookPersistenceCoordinator {
        try PlaneNotebookPersistenceCoordinator(
            snapshot: snapshot,
            moduleInstanceID: planeInstanceID,
            workspaceURL: workspaceURL,
            workspaceStore: workspaceStore,
            functionStore: planeFunctionStore,
            moduleAdapter: planeAdapter,
            moduleCatalog: moduleCatalog
        )
    }

    /// Creates an Audio library and its first persisted Notebook workspace as one host operation.
    /// If workspace creation fails, the newly-created unreferenced Audio library is removed.
    func createAudioNotebookWorkspace(
        title: String,
        pageTitle: String = "Audio",
        library: AudioLibrarySnapshot,
        workspaceURL: URL
    ) async throws -> AudioNotebookWorkspaceSession {
        let resource = try await libraryStore.create(library)
        do {
            let audioInstanceID = NotebookModuleInstanceID()
            let instance = try adapter.makeInstance(
                id: audioInstanceID,
                configuration: adapter.moduleConfiguration(for: resource),
                displayConfiguration: .empty
            )
            let page = try NotebookPage(title: pageTitle, moduleInstanceIDs: [audioInstanceID])
            let workspace = try NotebookWorkspace(
                title: title,
                pages: [page],
                moduleInstances: [instance]
            )
            let snapshot = NotebookWorkspaceSnapshot(
                documentID: DocumentID(),
                revision: .initial,
                content: workspace
            )
            let coordinator = try AudioNotebookPersistenceCoordinator(
                snapshot: snapshot,
                moduleInstanceID: audioInstanceID,
                workspaceURL: workspaceURL,
                workspaceStore: workspaceStore,
                libraryStore: libraryStore,
                moduleAdapter: adapter
            )
            _ = try await workspaceStore.save(snapshot, at: workspaceURL, condition: .createOnly)
            let moduleLoadResult = await moduleCatalog.load(
                instance,
                resolvedReferences: [],
                resolvedResources: [
                    NotebookResolvedResourceReference(reference: resource, resolution: .resolved),
                ]
            )
            return AudioNotebookWorkspaceSession(
                snapshot: snapshot,
                audioInstanceID: audioInstanceID,
                moduleLoadResult: moduleLoadResult,
                persistenceCoordinator: coordinator
            )
        } catch {
            let publicationFailure = String(describing: error)
            do {
                try await libraryStore.deleteLibrary(referencedBy: resource)
            } catch {
                throw AudioNotebookBackendCompositionError.creationRollbackFailed(
                    publicationFailure: publicationFailure,
                    cleanupFailure: String(describing: error)
                )
            }
            throw error
        }
    }

    /// Creates an Audio preview authoring owner wired to the App-wide playback transport.
    /// All preview mutations still need to pass through the returned coordinator for revocation ordering.
    func makePreviewPlaybackCoordinator(
        library: AudioLibrarySnapshot,
        renderService: AudioRenderService
    ) -> AudioPreviewPlaybackCoordinator {
        AudioPreviewPlaybackCoordinator(
            library: library,
            renderService: renderService,
            playbackController: audioPlaybackController
        )
    }
}
