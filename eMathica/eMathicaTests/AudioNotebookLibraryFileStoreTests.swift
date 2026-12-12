import AudioCreation
import AudioFeature
import AudioPlayback
import DocumentModel
import DocumentRuntime
import Foundation
import Notebook
import SwiftUI
import Testing
@testable import eMathica

struct AudioNotebookLibraryFileStoreTests {
    @MainActor @Test func environmentPublishesAppBackendCompositionToFeatureOwners() throws {
        let backend = try AudioNotebookBackendComposition(
            libraryRootURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        )
        var environment = EnvironmentValues()
        environment.audioNotebookBackend = .ready(backend)

        guard case .ready(let provided) = environment.audioNotebookBackend else {
            Issue.record("Expected the App backend composition in the environment.")
            return
        }
        #expect(provided.moduleCatalog.descriptor(for: AudioNotebookModuleAdapter.moduleTypeID) != nil)
        #expect(provided.audioPlaybackController.snapshot().status == .idle)
        let preview = provided.makePreviewPlaybackCoordinator(
            library: try AudioLibrarySnapshot(timbres: [], songs: []),
            renderService: AudioRenderService(cache: AudioRenderCache(
                capacity: try AudioRenderCacheCapacity(maximumEntryCount: 1, maximumCachedFrameCount: 8_000)
            ))
        )
        #expect(preview.playbackSnapshot() == provided.audioPlaybackController.snapshot())
    }

    @MainActor @Test func backendCompositionRegistersStoreBackedAudioModule() async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let backend = try AudioNotebookBackendComposition(libraryRootURL: root)
        let snapshot = try AudioLibrarySnapshot(timbres: [], songs: [])
        let resource = try await backend.libraryStore.create(snapshot)
        let instance = try backend.moduleCatalog.makeInstance(
            of: AudioNotebookModuleAdapter.moduleTypeID,
            configuration: backend.adapter.moduleConfiguration(for: resource)
        )

        #expect(backend.moduleCatalog.descriptor(for: AudioNotebookModuleAdapter.moduleTypeID) != nil)
        let result = await backend.moduleCatalog.load(instance, resolvedReferences: [], resolvedResources: [
            NotebookResolvedResourceReference(reference: resource, resolution: .resolved),
        ])
        #expect(result == .loaded)
        #expect(await backend.adapter.loadedLibrary(for: instance.id)?.snapshot == snapshot)
    }

    @MainActor @Test func backendCompositionIncludesAdditionalNotebookOwnedAdapters() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let supplemental = try SupplementalNotebookAdapter(typeID: "test.calculator")
        let backend = try AudioNotebookBackendComposition(
            libraryRootURL: root,
            additionalModuleAdapters: [supplemental]
        )

        #expect(backend.moduleCatalog.descriptor(for: AudioNotebookModuleAdapter.moduleTypeID) != nil)
        #expect(backend.moduleCatalog.descriptor(for: supplemental.descriptor.typeID) == supplemental.descriptor)
        let instance = try backend.moduleCatalog.makeInstance(
            of: supplemental.descriptor.typeID,
            configuration: .empty
        )
        #expect(instance.moduleType == supplemental.descriptor.typeID)
    }

    @MainActor @Test func backendCompositionRejectsDuplicateAudioAdapterType() throws {
        let duplicate = try SupplementalNotebookAdapter(typeID: AudioNotebookModuleAdapter.moduleTypeID.rawValue)
        #expect(throws: NotebookModuleCatalogError.duplicateModuleType(AudioNotebookModuleAdapter.moduleTypeID)) {
            try AudioNotebookBackendComposition(
                libraryRootURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                additionalModuleAdapters: [duplicate]
            )
        }
    }

    @MainActor @Test func createsPersistedAudioNotebookWorkspaceAndReturnsItsUpdateSession() async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let libraryRoot = root.appendingPathComponent("libraries", isDirectory: true)
        let workspaceURL = root.appendingPathComponent("notebook.json")
        let backend = try AudioNotebookBackendComposition(libraryRootURL: libraryRoot)
        let initialLibrary = try AudioLibrarySnapshot(timbres: [], songs: [])

        let session = try await backend.createAudioNotebookWorkspace(
            title: "New audio notebook",
            library: initialLibrary,
            workspaceURL: workspaceURL
        )
        let reloaded = try await backend.workspaceStore.load(at: workspaceURL)
        let instance = try #require(reloaded.content.moduleInstance(id: session.audioInstanceID))
        let resource = try #require(instance.resources.first)

        #expect(reloaded == session.snapshot)
        #expect(instance.moduleType == AudioNotebookModuleAdapter.moduleTypeID)
        #expect(session.moduleLoadResult == .loaded)
        #expect(try await Self.foundSnapshot(from: backend.libraryStore.loadAudioLibrary(for: resource)) == initialLibrary)
        #expect(await backend.adapter.loadedLibrary(for: session.audioInstanceID)?.snapshot == initialLibrary)

        let timbre = try AudioTimbre(
            name: "Sine",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        )
        let updated = try initialLibrary.addingTimbre(timbre)
        let committed = try await session.persistenceCoordinator.replaceAudioLibrary(
            with: updated,
            basedOn: session.snapshot.revision
        )
        #expect(try await backend.workspaceStore.load(at: workspaceURL) == committed)
        #expect(committed.revision.rawValue == session.snapshot.revision.rawValue + 1)
    }

    @MainActor @Test func failedWorkspaceCreationRemovesNewAudioLibrary() async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let libraryRoot = root.appendingPathComponent("libraries", isDirectory: true)
        let workspaceURL = root.appendingPathComponent("already-exists.json")
        let backend = try AudioNotebookBackendComposition(libraryRootURL: libraryRoot)
        let existing = NotebookWorkspaceSnapshot(
            documentID: DocumentID(),
            revision: .initial,
            content: try NotebookWorkspace(title: "Existing")
        )
        _ = try await backend.workspaceStore.save(existing, at: workspaceURL, condition: .createOnly)

        do {
            _ = try await backend.createAudioNotebookWorkspace(
                title: "Will fail",
                library: try AudioLibrarySnapshot(timbres: [], songs: []),
                workspaceURL: workspaceURL
            )
            Issue.record("Expected the existing workspace destination to reject creation.")
        } catch NotebookWorkspaceFileStoreError.destinationAlreadyExists {
            // The unreferenced Audio library created for this attempt must be cleaned up.
        }

        #expect(try FileManager.default.contentsOfDirectory(atPath: libraryRoot.path).isEmpty)
        #expect(try await backend.workspaceStore.load(at: workspaceURL) == existing)
    }

    @Test func publishesVersionedSnapshotsAndKeepsOldNotebookReferencesReadable() async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AudioNotebookLibraryFileStore(rootURL: root)
        let original = try AudioLibrarySnapshot(timbres: [], songs: [])

        let firstReference = try await store.create(original)
        let changed = try original.addingTimbre(
            AudioTimbre(name: "Sine", series: FourierSeries(dc: 0, harmonics: []))
        )
        let secondReference = try await store.publish(changed, updating: firstReference)

        #expect(firstReference.provider == "audio.library")
        #expect(firstReference.key == secondReference.key)
        #expect(firstReference.version != secondReference.version)
        #expect(try await Self.foundSnapshot(from: store.loadAudioLibrary(for: firstReference)) == original)
        #expect(try await Self.foundSnapshot(from: store.loadAudioLibrary(for: secondReference)) == changed)

        let staleReference = try NotebookResourceReference(
            provider: firstReference.provider,
            key: firstReference.key,
            version: UUID().uuidString
        )
        do {
            _ = try await store.publish(original, updating: staleReference)
            Issue.record("Expected publishing from an unknown base version to fail.")
        } catch AudioNotebookLibraryFileStoreError.resourceNotFound {
            // A resource can only be advanced from a version that was actually published.
        }
    }

    @Test func malformedAndDeletedReferencesResolveExplicitly() async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AudioNotebookLibraryFileStore(rootURL: root)
        let reference = try await store.create(AudioLibrarySnapshot(timbres: [], songs: []))

        let unsafe = try NotebookResourceReference(
            provider: "audio.library", key: "../outside", version: reference.version
        )
        #expect(await Self.isUnknown(store.loadAudioLibrary(for: unsafe)))

        try await store.deleteLibrary(referencedBy: reference)
        #expect(await Self.isMissing(store.loadAudioLibrary(for: reference)))
    }

    @Test func corruptVersionedArchiveReturnsDiagnosticWithoutFabricatingEmptyLibrary() async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AudioNotebookLibraryFileStore(rootURL: root)
        let reference = try await store.create(AudioLibrarySnapshot(timbres: [], songs: []))
        let archiveURL = root
            .appendingPathComponent(reference.key, isDirectory: true)
            .appendingPathComponent("\(reference.version!).json")
        try Data("not-json".utf8).write(to: archiveURL)

        guard case .failed(let diagnostic) = await store.loadAudioLibrary(for: reference) else {
            Issue.record("Expected the corrupt archive to return a diagnostic.")
            return
        }
        #expect(diagnostic.code == "audio_archive_unreadable")
    }

    @Test func notebookMediaStoreImportsResolvesAndRestoresStableResources() async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NotebookMediaFileStore(rootURL: root)
        let mediaProvider: any NotebookMediaResourceProvider = store
        #expect(mediaProvider.maximumResourceBytes == 512 * 1_024 * 1_024)
        let bytes = Data([0, 3, 17, 255])
        let asset = try await mediaProvider.create(data: bytes, kind: .image)

        #expect(asset.reference.provider == NotebookMediaFileStore.providerID)
        #expect(asset.reference.version != nil)
        #expect(await mediaProvider.resolve(asset.reference, kind: .image) == .found(asset))

        let payloadURL = root.appendingPathComponent("\(asset.reference.key)-\(asset.reference.version!).media")
        try FileManager.default.removeItem(at: payloadURL)
        guard case .missing(let missing) = await mediaProvider.resolve(asset.reference, kind: .image) else {
            Issue.record("Expected a lost media payload to resolve as missing.")
            return
        }
        #expect(missing == asset.reference)

        await #expect(throws: NotebookMediaFileStoreError.restorationContentMismatch) {
            try await mediaProvider.restore(data: Data([9]), kind: .image, for: asset.reference)
        }

        let restored = try await mediaProvider.restore(data: bytes, kind: .image, for: asset.reference)
        #expect(restored == asset)
        #expect(await mediaProvider.resolve(asset.reference, kind: .image) == .found(asset))
        await #expect(throws: NotebookMediaFileStoreError.resourceAlreadyExists) {
            try await mediaProvider.restore(data: bytes, kind: .image, for: asset.reference)
        }
    }

    @Test func notebookMediaStoreProtectsRetainedReferencesAndRejectsForeignKeys() async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NotebookMediaFileStore(rootURL: root)
        let asset = try await store.create(data: Data([1, 2]), kind: .pdf)

        let media = NotebookCanvasObject(
            transform: try NotebookCanvasTransform(x: 0, y: 0, width: 32, height: 24),
            content: .media(NotebookMediaResource(kind: .pdf, reference: asset.reference, access: .embedded,
                                                   metadata: try NotebookMediaMetadata(mediaType: "application/pdf")))
        )
        let page = try NotebookPage(title: "Retained media", canvas: NotebookCanvas(objects: [media]))
        let workspace = try NotebookWorkspace(title: "Retained media", pages: [page])
        var history = DocumentHistory(content: workspace)
        let removed = try workspace.removingPageAndContents(id: page.id).workspace
        _ = try history.commit(removed, basedOn: history.current.revision)
        let retainedReferences = Set(history.retainedContents.flatMap { $0.allResourceReferences })
        #expect(history.current.content.allResourceReferences.isEmpty)
        #expect(retainedReferences.contains(asset.reference))

        await #expect(throws: NotebookMediaFileStoreError.resourceStillReferenced) {
            try await store.remove(asset.reference, retainedReferences: retainedReferences)
        }
        let foreign = try NotebookResourceReference(provider: "other.provider", key: asset.reference.key,
                                                      version: asset.reference.version)
        guard case .unknown(let unknown) = await store.resolve(foreign, kind: .pdf) else {
            Issue.record("Expected a foreign provider reference to be unknown.")
            return
        }
        #expect(unknown == foreign)
        await #expect(throws: NotebookMediaFileStoreError.invalidReference) {
            try await store.remove(foreign, retainedReferences: [])
        }
        #expect(await store.resolve(asset.reference, kind: .pdf) == .found(asset))
        try await store.remove(asset.reference, retainedReferences: [])
        #expect(await store.resolve(asset.reference, kind: .pdf) == .missing(asset.reference))
    }

    private static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func foundSnapshot(
        from result: AudioNotebookLibraryResourceResult
    ) throws -> AudioLibrarySnapshot {
        guard case .found(let snapshot) = result else {
            throw TestFailure.unexpectedResult
        }
        return snapshot
    }

    private static func isUnknown(_ result: AudioNotebookLibraryResourceResult) -> Bool {
        if case .unknown = result { return true }
        return false
    }

    private static func isMissing(_ result: AudioNotebookLibraryResourceResult) -> Bool {
        if case .missing = result { return true }
        return false
    }

    private enum TestFailure: Error {
        case unexpectedResult
    }
}

private struct SupplementalNotebookAdapter: NotebookModuleAdapter {
    let descriptor: NotebookModuleDescriptor

    init(typeID: String) throws {
        let id = NotebookModuleTypeID(rawValue: typeID)
        descriptor = try NotebookModuleDescriptor(
            typeID: id,
            displayName: "Supplemental Test Calculator",
            currentVersion: "1",
            supportedModuleVersions: ["1"],
            currentConfigurationSchemaVersion: 1,
            supportedConfigurationSchemaVersions: [1],
            capabilities: [.create, .restore, .sharedReferenceCopy]
        )
    }

    func makeInstance(
        id: NotebookModuleInstanceID,
        configuration: NotebookModuleConfiguration,
        displayConfiguration: NotebookModuleConfiguration
    ) throws -> NotebookModuleInstance {
        try NotebookModuleInstance(
            id: id,
            moduleType: descriptor.typeID,
            moduleVersion: descriptor.currentVersion,
            configuration: configuration,
            displayConfiguration: displayConfiguration
        )
    }

    func validate(_ instance: NotebookModuleInstance) -> [NotebookModuleDiagnostic] { [] }

    func load(
        _ instance: NotebookModuleInstance,
        resolvedReferences: [NotebookResolvedObjectReference],
        resolvedResources: [NotebookResolvedResourceReference]
    ) async -> NotebookModuleLoadResult { .loaded }

    func release(instanceID: NotebookModuleInstanceID) async {}

    func observe(instanceID: NotebookModuleInstanceID) -> AsyncStream<NotebookModuleStateEvent> {
        AsyncStream { $0.finish() }
    }

    func prepareIndependentCopy(
        _ instance: NotebookModuleInstance,
        as newID: NotebookModuleInstanceID
    ) throws -> NotebookIndependentCopyCandidate {
        NotebookIndependentCopyCandidate(
            instance: try makeInstance(id: newID, configuration: instance.configuration,
                                       displayConfiguration: instance.displayConfiguration),
            objectReferenceMap: [:], resourceReferenceMap: [:]
        )
    }
}
