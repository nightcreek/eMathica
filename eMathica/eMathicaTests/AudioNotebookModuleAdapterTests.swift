import AudioCreation
import Foundation
import Notebook
import Testing
@testable import eMathica

struct AudioNotebookModuleAdapterTests {
    @Test func catalogCreatesLoadsAndReleasesHostBackedAudioLibrary() async throws {
        let resource = try Self.resource()
        let library = try AudioLibrarySnapshot(timbres: [], songs: [])
        let provider = ImmediateAudioNotebookResourceProvider(result: .found(library))
        let adapter = try AudioNotebookModuleAdapter(resourceProvider: provider)
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let configuration = try adapter.moduleConfiguration(for: resource)
        let instance = try catalog.makeInstance(
            of: AudioNotebookModuleAdapter.moduleTypeID,
            configuration: configuration
        )

        #expect(instance.objectReferences.isEmpty)
        #expect(instance.resources == [resource])
        #expect(adapter.descriptor.capabilities == [
            .create, .restore, .sharedReferenceCopy, .stateEvents, .onDemandRelease,
        ])

        let result = await catalog.load(
            instance,
            resolvedReferences: [],
            resolvedResources: [NotebookResolvedResourceReference(reference: resource, resolution: .resolved)]
        )

        #expect(result == .loaded)
        #expect(await adapter.loadedLibrary(for: instance.id) == AudioNotebookLoadedLibrary(
            resource: resource,
            snapshot: library
        ))

        await catalog.release(instanceID: instance.id, moduleType: AudioNotebookModuleAdapter.moduleTypeID)
        #expect(await adapter.loadedLibrary(for: instance.id) == nil)
    }

    @Test func providerMissingAndUnknownOutcomesStayUnavailable() async throws {
        let resource = try Self.resource()
        let adapter = try AudioNotebookModuleAdapter(
            resourceProvider: ImmediateAudioNotebookResourceProvider(result: .missing)
        )
        let instance = try adapter.makeInstance(
            id: NotebookModuleInstanceID(),
            configuration: adapter.moduleConfiguration(for: resource),
            displayConfiguration: .empty
        )
        let missingEvents = adapter.observe(instanceID: instance.id)
        var missingIterator = missingEvents.makeAsyncIterator()

        let missing = await adapter.load(instance, resolvedReferences: [], resolvedResources: [
            NotebookResolvedResourceReference(reference: resource, resolution: .resolved),
        ])
        #expect(missing == .unavailable(.requiredResourceMissing(resource)))
        var missingEvent = await missingIterator.next()
        if missingEvent?.state == .loading {
            missingEvent = await missingIterator.next()
        }
        #expect(missingEvent?.state == .unavailable(.requiredResourceMissing(resource)))

        let unknownAdapter = try AudioNotebookModuleAdapter(
            resourceProvider: ImmediateAudioNotebookResourceProvider(result: .unknown)
        )
        let unknownInstance = try unknownAdapter.makeInstance(
            id: NotebookModuleInstanceID(),
            configuration: unknownAdapter.moduleConfiguration(for: resource),
            displayConfiguration: .empty
        )
        let unknownEvents = unknownAdapter.observe(instanceID: unknownInstance.id)
        var unknownIterator = unknownEvents.makeAsyncIterator()
        let unknown = await unknownAdapter.load(unknownInstance, resolvedReferences: [], resolvedResources: [
            NotebookResolvedResourceReference(reference: resource, resolution: .resolved),
        ])
        #expect(unknown == .unavailable(.requiredResourceResolutionUnknown(resource)))
        var unknownEvent = await unknownIterator.next()
        if unknownEvent?.state == .loading {
            unknownEvent = await unknownIterator.next()
        }
        #expect(unknownEvent?.state == .unavailable(.requiredResourceResolutionUnknown(resource)))
    }

    @Test func adapterPublishesLoadingLoadedAndReleasedEventsInOrder() async throws {
        let resource = try Self.resource()
        let library = try AudioLibrarySnapshot(timbres: [], songs: [])
        let provider = GatedAudioNotebookResourceProvider()
        let adapter = try AudioNotebookModuleAdapter(resourceProvider: provider)
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let instance = try catalog.makeInstance(
            of: AudioNotebookModuleAdapter.moduleTypeID,
            configuration: adapter.moduleConfiguration(for: resource)
        )
        let eventStream = adapter.observe(instanceID: instance.id)
        var events = eventStream.makeAsyncIterator()
        let loadTask = Task {
            await catalog.load(
                instance,
                resolvedReferences: [],
                resolvedResources: [
                    NotebookResolvedResourceReference(reference: resource, resolution: .resolved),
                ]
            )
        }

        let loading = await events.next()
        #expect(loading == NotebookModuleStateEvent(instanceID: instance.id, state: .loading))
        var requests = await provider.loadRequests().makeAsyncIterator()
        #expect(await requests.next() == resource)
        await provider.complete(with: .found(library))
        #expect(await loadTask.value == .loaded)
        let loaded = await events.next()
        #expect(loaded == NotebookModuleStateEvent(instanceID: instance.id, state: .loaded))

        await catalog.release(instanceID: instance.id, moduleType: AudioNotebookModuleAdapter.moduleTypeID)
        let released = await events.next()
        #expect(released == NotebookModuleStateEvent(instanceID: instance.id, state: .released))
    }

    @Test func resourceResolutionAndProviderFailuresAreNotReplacedByEmptyLibraries() async throws {
        let resource = try Self.resource()
        let diagnostic = NotebookModuleDiagnostic(code: "resource_read_failed", message: "Audio resource read failed.")
        let adapter = try AudioNotebookModuleAdapter(
            resourceProvider: ImmediateAudioNotebookResourceProvider(result: .failed(diagnostic))
        )
        let instance = try adapter.makeInstance(
            id: NotebookModuleInstanceID(),
            configuration: adapter.moduleConfiguration(for: resource),
            displayConfiguration: .empty
        )

        let unresolved = await adapter.load(instance, resolvedReferences: [], resolvedResources: [
            NotebookResolvedResourceReference(reference: resource, resolution: .unknown),
        ])
        #expect(unresolved == .unavailable(.requiredResourceResolutionUnknown(resource)))

        let failed = await adapter.load(instance, resolvedReferences: [], resolvedResources: [
            NotebookResolvedResourceReference(reference: resource, resolution: .resolved),
        ])
        #expect(failed == .failed([diagnostic]))
        #expect(await adapter.loadedLibrary(for: instance.id) == nil)
    }

    @Test func configurationMustMatchOneAudioOwnedResource() async throws {
        let resource = try Self.resource()
        let adapter = try AudioNotebookModuleAdapter(
            resourceProvider: ImmediateAudioNotebookResourceProvider(
                result: .found(try AudioLibrarySnapshot(timbres: [], songs: []))
            )
        )
        let malformed = try NotebookModuleConfiguration(schemaVersion: 1, jsonPayload: Data("{}".utf8))

        #expect(throws: AudioNotebookModuleAdapterError.invalidConfiguration) {
            try adapter.makeInstance(
                id: NotebookModuleInstanceID(),
                configuration: malformed,
                displayConfiguration: .empty
            )
        }

        let valid = try adapter.makeInstance(
            id: NotebookModuleInstanceID(),
            configuration: adapter.moduleConfiguration(for: resource),
            displayConfiguration: .empty
        )
        let mismatched = try NotebookModuleInstance(
            id: valid.id,
            moduleType: valid.moduleType,
            moduleVersion: valid.moduleVersion,
            configuration: valid.configuration,
            displayConfiguration: valid.displayConfiguration,
            resources: [try Self.resource(key: "another-library")]
        )
        #expect(adapter.validate(mismatched).map(\.code) == ["invalid_audio_notebook_instance"])
    }

    @Test func sharedReferenceCopyKeepsAudioLibraryResourceAndGetsFreshInstanceIdentity() async throws {
        let resource = try Self.resource()
        let adapter = try AudioNotebookModuleAdapter(
            resourceProvider: ImmediateAudioNotebookResourceProvider(
                result: .found(try AudioLibrarySnapshot(timbres: [], songs: []))
            )
        )
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let original = try catalog.makeInstance(
            of: AudioNotebookModuleAdapter.moduleTypeID,
            configuration: adapter.moduleConfiguration(for: resource)
        )

        let copy = try catalog.prepareSharedReferenceCopy(of: original)
        #expect(copy.id != original.id)
        #expect(copy.resources == original.resources)
        #expect(copy.configuration == original.configuration)
    }

    @Test func cancelledLateProviderResultDoesNotInstallLibrarySession() async throws {
        let resource = try Self.resource()
        let library = try AudioLibrarySnapshot(timbres: [], songs: [])
        let provider = GatedAudioNotebookResourceProvider()
        let adapter = try AudioNotebookModuleAdapter(resourceProvider: provider)
        let catalog = try NotebookModuleCatalog(adapters: [adapter])
        let instance = try catalog.makeInstance(
            of: AudioNotebookModuleAdapter.moduleTypeID,
            configuration: adapter.moduleConfiguration(for: resource)
        )

        let task = Task {
            await catalog.load(
                instance,
                resolvedReferences: [],
                resolvedResources: [NotebookResolvedResourceReference(reference: resource, resolution: .resolved)]
            )
        }
        var requests = await provider.loadRequests().makeAsyncIterator()
        #expect(await requests.next() == resource)
        task.cancel()
        await provider.complete(with: .found(library))

        #expect(await task.value == .cancelled)
        #expect(await adapter.loadedLibrary(for: instance.id) == nil)
    }

    private static func resource(key: String = "library-1") throws -> NotebookResourceReference {
        try NotebookResourceReference(provider: "audio.library", key: key, version: "revision-1")
    }
}

private struct ImmediateAudioNotebookResourceProvider: AudioNotebookLibraryResourceProvider {
    let result: AudioNotebookLibraryResourceResult

    func loadAudioLibrary(
        for resource: NotebookResourceReference
    ) async -> AudioNotebookLibraryResourceResult {
        result
    }
}

private actor GatedAudioNotebookResourceProvider: AudioNotebookLibraryResourceProvider {
    private let requestStream: AsyncStream<NotebookResourceReference>
    private let requestContinuation: AsyncStream<NotebookResourceReference>.Continuation
    private var pendingResult: CheckedContinuation<AudioNotebookLibraryResourceResult, Never>?

    init() {
        (requestStream, requestContinuation) = AsyncStream.makeStream(
            of: NotebookResourceReference.self,
            bufferingPolicy: .bufferingNewest(1)
        )
    }

    func loadRequests() -> AsyncStream<NotebookResourceReference> { requestStream }

    func loadAudioLibrary(
        for resource: NotebookResourceReference
    ) async -> AudioNotebookLibraryResourceResult {
        requestContinuation.yield(resource)
        return await withCheckedContinuation { pendingResult = $0 }
    }

    func complete(with result: AudioNotebookLibraryResourceResult) {
        pendingResult?.resume(returning: result)
        pendingResult = nil
    }
}
