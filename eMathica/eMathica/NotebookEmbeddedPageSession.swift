import Notebook

/// One window's embedded module state. The file stores are shared, but the catalog and
/// module adapters are newly allocated for each owner and never exposed for mutation.
nonisolated struct NotebookEmbeddedPageSession: Sendable {
    private let pages: NotebookPageModuleSession
    private let audio: AudioNotebookModuleAdapter
    private let plane: PlaneNotebookModuleAdapter

    init(
        workspace: NotebookWorkspace,
        audioStore: AudioNotebookLibraryFileStore,
        planeStore: PlaneNotebookFunctionFileStore
    ) throws {
        let audio = try AudioNotebookModuleAdapter(resourceProvider: audioStore)
        let plane = try PlaneNotebookModuleAdapter(functionResourceStore: planeStore)
        let catalog = try NotebookModuleCatalog(adapters: [audio, plane])
        self.audio = audio
        self.plane = plane
        pages = try NotebookPageModuleSession(workspace: workspace, catalog: catalog) { instance in
            switch instance.moduleType {
            case PlaneNotebookModuleAdapter.moduleTypeID:
                return await planeStore.resolutionSet(for: instance)
            case AudioNotebookModuleAdapter.moduleTypeID:
                var resources: [NotebookResolvedResourceReference] = []
                for reference in instance.resources {
                    let resolution = await audioStore.resolution(for: reference)
                    resources.append(.init(reference: reference, resolution: resolution))
                }
                return NotebookModuleReferenceResolutionSet(resources: resources)
            default:
                // Providers not explicitly scoped for this owner are reported as unavailable.
                return NotebookModuleReferenceResolutionSet()
            }
        }
    }

    var activePageID: NotebookPageID? {
        get async { await pages.activePageID }
    }

    @discardableResult
    func activate(_ pageID: NotebookPageID) async throws -> NotebookPageModuleSession.Activation {
        try await pages.activate(pageID)
    }

    @discardableResult
    func deactivate() async throws -> NotebookModulePageReleaseReport? {
        try await pages.deactivate()
    }

    func loadedAudioLibrary(for instanceID: NotebookModuleInstanceID) async -> AudioNotebookLoadedLibrary? {
        await audio.loadedLibrary(for: instanceID)
    }

    func planeSamplingSessions(for instanceID: NotebookModuleInstanceID) async -> [PlaneNotebookEmbeddedSamplingSession]? {
        await plane.embeddedSamplingSessions(for: instanceID)
    }
}
