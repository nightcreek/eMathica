import AudioCreation
import Foundation
import Notebook

enum AudioNotebookLibraryResourceResult: Sendable {
    case found(AudioLibrarySnapshot)
    case missing
    case unknown
    case failed(NotebookModuleDiagnostic)
}

/// Host-owned persistence/resolution port. The adapter passes the complete Notebook resource key
/// unchanged and never interprets it as a path or file URL.
nonisolated protocol AudioNotebookLibraryResourceProvider: Sendable {
    func loadAudioLibrary(for resource: NotebookResourceReference) async -> AudioNotebookLibraryResourceResult
}

struct AudioNotebookLoadedLibrary: Hashable, Sendable {
    let resource: NotebookResourceReference
    let snapshot: AudioLibrarySnapshot
}

struct AudioNotebookLibraryContentEvent: Hashable, Sendable {
    let instanceID: NotebookModuleInstanceID
    let resource: NotebookResourceReference
}

enum AudioNotebookModuleAdapterError: Error, Equatable, Sendable {
    case invalidConfiguration
    case independentCopyUnsupported
}

/// Host integration for embedding an Audio library resource in a Notebook workspace.
/// Persistence remains with the injected host provider; this adapter only retains a loaded value
/// for the lifetime of the module instance.
struct AudioNotebookModuleAdapter: NotebookModuleAdapter {
    static let moduleTypeID = NotebookModuleTypeID(rawValue: "audio.library")
    static let moduleVersion = "1"
    static let configurationSchemaVersion = 1
    private static let resourceProviderID = "audio.library"

    let descriptor: NotebookModuleDescriptor

    private let resourceProvider: any AudioNotebookLibraryResourceProvider
    private let sessions: AudioNotebookModuleSessions

    init(
        resourceProvider: any AudioNotebookLibraryResourceProvider,
        sessions: AudioNotebookModuleSessions = AudioNotebookModuleSessions()
    ) throws {
        self.resourceProvider = resourceProvider
        self.sessions = sessions
        self.descriptor = try NotebookModuleDescriptor(
            typeID: Self.moduleTypeID,
            displayName: "Audio Library",
            currentVersion: Self.moduleVersion,
            supportedModuleVersions: [Self.moduleVersion],
            currentConfigurationSchemaVersion: Self.configurationSchemaVersion,
            supportedConfigurationSchemaVersions: [Self.configurationSchemaVersion],
            capabilities: [.create, .restore, .sharedReferenceCopy, .stateEvents, .onDemandRelease]
        )
    }

    /// Creates module configuration for a resource allocated by the host's Audio library store.
    /// Resource allocation and durable publication are deliberately outside this adapter.
    func moduleConfiguration(
        for resource: NotebookResourceReference
    ) throws -> NotebookModuleConfiguration {
        guard resource.provider == Self.resourceProviderID else {
            throw AudioNotebookModuleAdapterError.invalidConfiguration
        }
        let payload = try JSONEncoder().encode(InstanceConfiguration(libraryResource: resource))
        return try NotebookModuleConfiguration(
            schemaVersion: Self.configurationSchemaVersion,
            jsonPayload: payload
        )
    }

    func makeInstance(
        id: NotebookModuleInstanceID,
        configuration: NotebookModuleConfiguration,
        displayConfiguration: NotebookModuleConfiguration
    ) throws -> NotebookModuleInstance {
        let decoded = try Self.decodeConfiguration(configuration)
        guard displayConfiguration.schemaVersion == Self.configurationSchemaVersion else {
            throw AudioNotebookModuleAdapterError.invalidConfiguration
        }
        return try NotebookModuleInstance(
            id: id,
            moduleType: Self.moduleTypeID,
            moduleVersion: Self.moduleVersion,
            configuration: configuration,
            displayConfiguration: displayConfiguration,
            resources: [decoded.libraryResource]
        )
    }

    func validate(_ instance: NotebookModuleInstance) -> [NotebookModuleDiagnostic] {
        guard instance.moduleType == Self.moduleTypeID,
              instance.moduleVersion == Self.moduleVersion,
              instance.configuration.schemaVersion == Self.configurationSchemaVersion,
              instance.displayConfiguration.schemaVersion == Self.configurationSchemaVersion,
              instance.objectReferences.isEmpty,
              let configuration = try? Self.decodeConfiguration(instance.configuration),
              instance.resources == [configuration.libraryResource] else {
            return [NotebookModuleDiagnostic(
                code: "invalid_audio_notebook_instance",
                message: "The Audio module requires one matching library resource and no Document object references."
            )]
        }
        return []
    }

    func load(
        _ instance: NotebookModuleInstance,
        resolvedReferences: [NotebookResolvedObjectReference],
        resolvedResources: [NotebookResolvedResourceReference]
    ) async -> NotebookModuleLoadResult {
        guard !Task.isCancelled else {
            await sessions.setState(.cancelled, for: instance.id)
            return .cancelled
        }
        let diagnostics = validate(instance)
        guard diagnostics.isEmpty else {
            await sessions.setState(.failed(diagnostics), for: instance.id)
            return .failed(diagnostics)
        }
        guard let configuration = try? Self.decodeConfiguration(instance.configuration) else {
            let diagnostics = [NotebookModuleDiagnostic(
                code: "invalid_audio_notebook_instance",
                message: "The Audio module configuration could not be decoded."
            )]
            await sessions.setState(.failed(diagnostics), for: instance.id)
            return .failed(diagnostics)
        }

        let resource = configuration.libraryResource
        let token = await sessions.beginLoad(for: instance.id)

        guard resolvedReferences.isEmpty else {
            let isCurrent = await sessions.finishLoad(
                for: instance.id,
                token: token,
                state: .unavailable(.resolutionSetMismatch)
            )
            return isCurrent ? .unavailable(.resolutionSetMismatch) : .cancelled
        }
        guard resolvedResources.count == 1, resolvedResources[0].reference == resource else {
            let isCurrent = await sessions.finishLoad(
                for: instance.id,
                token: token,
                state: .unavailable(.resourceResolutionSetMismatch)
            )
            return isCurrent ? .unavailable(.resourceResolutionSetMismatch) : .cancelled
        }
        switch resolvedResources[0].resolution {
        case .missing:
            let reason = NotebookModuleUnavailableReason.requiredResourceMissing(resource)
            let isCurrent = await sessions.finishLoad(for: instance.id, token: token, state: .unavailable(reason))
            return isCurrent ? .unavailable(reason) : .cancelled
        case .unknown:
            let reason = NotebookModuleUnavailableReason.requiredResourceResolutionUnknown(resource)
            let isCurrent = await sessions.finishLoad(for: instance.id, token: token, state: .unavailable(reason))
            return isCurrent ? .unavailable(reason) : .cancelled
        case .resolved:
            break
        }

        let result = await resourceProvider.loadAudioLibrary(for: resource)
        guard !Task.isCancelled else {
            _ = await sessions.finishLoad(for: instance.id, token: token, state: .cancelled)
            return .cancelled
        }

        switch result {
        case .found(let snapshot):
            let installed = await sessions.install(
                snapshot,
                for: instance.id,
                resource: resource,
                token: token
            )
            return installed ? .loaded : .cancelled
        case .missing:
            let reason = NotebookModuleUnavailableReason.requiredResourceMissing(resource)
            let isCurrent = await sessions.finishLoad(for: instance.id, token: token, state: .unavailable(reason))
            return isCurrent ? .unavailable(reason) : .cancelled
        case .unknown:
            let reason = NotebookModuleUnavailableReason.requiredResourceResolutionUnknown(resource)
            let isCurrent = await sessions.finishLoad(for: instance.id, token: token, state: .unavailable(reason))
            return isCurrent ? .unavailable(reason) : .cancelled
        case .failed(let diagnostic):
            let diagnostics = [diagnostic]
            let isCurrent = await sessions.finishLoad(for: instance.id, token: token, state: .failed(diagnostics))
            return isCurrent ? .failed(diagnostics) : .cancelled
        }
    }

    func release(instanceID: NotebookModuleInstanceID) async {
        await sessions.release(instanceID: instanceID)
    }

    nonisolated func observe(instanceID: NotebookModuleInstanceID) -> AsyncStream<NotebookModuleStateEvent> {
        sessions.observe(instanceID: instanceID)
    }

    func prepareIndependentCopy(
        _ instance: NotebookModuleInstance,
        as newID: NotebookModuleInstanceID
    ) throws -> NotebookIndependentCopyCandidate {
        throw AudioNotebookModuleAdapterError.independentCopyUnsupported
    }

    func loadedLibrary(for instanceID: NotebookModuleInstanceID) async -> AudioNotebookLoadedLibrary? {
        await sessions.loadedLibrary(for: instanceID)
    }

    nonisolated func observeLibraryContent(
        instanceID: NotebookModuleInstanceID
    ) -> AsyncStream<AudioNotebookLibraryContentEvent> {
        sessions.observeLibraryContent(instanceID: instanceID)
    }

    /// Advances an already-loaded module session only when it still names the exact resource
    /// replaced by the committed workspace publication. A concurrent reload/newer resource wins.
    func publishCommittedLibrary(
        _ snapshot: AudioLibrarySnapshot,
        instanceID: NotebookModuleInstanceID,
        replacing expectedResource: NotebookResourceReference,
        with resource: NotebookResourceReference
    ) async -> Bool {
        await sessions.publishCommittedLibrary(
            snapshot,
            instanceID: instanceID,
            replacing: expectedResource,
            with: resource
        )
    }

    func invalidateLoadedLibrary(
        instanceID: NotebookModuleInstanceID,
        expectedResource: NotebookResourceReference,
        reason: NotebookModuleUnavailableReason
    ) async {
        _ = await sessions.invalidateLoadedLibrary(
            instanceID: instanceID,
            expectedResource: expectedResource,
            state: .unavailable(reason)
        )
    }

    func invalidateLoadedLibrary(
        instanceID: NotebookModuleInstanceID,
        expectedResource: NotebookResourceReference,
        diagnostics: [NotebookModuleDiagnostic]
    ) async {
        _ = await sessions.invalidateLoadedLibrary(
            instanceID: instanceID,
            expectedResource: expectedResource,
            state: .failed(diagnostics)
        )
    }

    private static func decodeConfiguration(
        _ configuration: NotebookModuleConfiguration
    ) throws -> InstanceConfiguration {
        guard configuration.schemaVersion == configurationSchemaVersion,
              let decoded = try? JSONDecoder().decode(InstanceConfiguration.self, from: configuration.jsonPayload),
              decoded.libraryResource.provider == resourceProviderID else {
            throw AudioNotebookModuleAdapterError.invalidConfiguration
        }
        return decoded
    }

    private struct InstanceConfiguration: Codable, Hashable, Sendable {
        let libraryResource: NotebookResourceReference
    }
}

actor AudioNotebookModuleSessions {
    private struct Load: Sendable {
        let resource: NotebookResourceReference
        let snapshot: AudioLibrarySnapshot
    }

    private var activeLoadTokens: [NotebookModuleInstanceID: UUID] = [:]
    private var loadedLibraries: [NotebookModuleInstanceID: Load] = [:]
    private var runtimeStates: [NotebookModuleInstanceID: NotebookModuleRuntimeState] = [:]
    private var subscribers: [
        NotebookModuleInstanceID: [UUID: AsyncStream<NotebookModuleStateEvent>.Continuation]
    ] = [:]
    private var contentSubscribers: [
        NotebookModuleInstanceID: [UUID: AsyncStream<AudioNotebookLibraryContentEvent>.Continuation]
    ] = [:]

    nonisolated func observe(instanceID: NotebookModuleInstanceID) -> AsyncStream<NotebookModuleStateEvent> {
        let subscriptionID = UUID()
        let sessions = self
        return AsyncStream(bufferingPolicy: .bufferingNewest(8)) { continuation in
            let registration = Task {
                await sessions.addSubscriber(
                    continuation,
                    subscriptionID: subscriptionID,
                    instanceID: instanceID
                )
            }
            continuation.onTermination = { _ in
                registration.cancel()
                Task {
                    await sessions.removeSubscriber(subscriptionID, for: instanceID)
                }
            }
        }
    }

    nonisolated func observeLibraryContent(
        instanceID: NotebookModuleInstanceID
    ) -> AsyncStream<AudioNotebookLibraryContentEvent> {
        let subscriptionID = UUID()
        let sessions = self
        return AsyncStream(bufferingPolicy: .bufferingNewest(8)) { continuation in
            let registration = Task {
                await sessions.addContentSubscriber(
                    continuation,
                    subscriptionID: subscriptionID,
                    instanceID: instanceID
                )
            }
            continuation.onTermination = { _ in
                registration.cancel()
                Task { await sessions.removeContentSubscriber(subscriptionID, for: instanceID) }
            }
        }
    }

    func beginLoad(for instanceID: NotebookModuleInstanceID) -> UUID {
        let token = UUID()
        activeLoadTokens[instanceID] = token
        loadedLibraries.removeValue(forKey: instanceID)
        setState(.loading, for: instanceID)
        return token
    }

    func install(
        _ snapshot: AudioLibrarySnapshot,
        for instanceID: NotebookModuleInstanceID,
        resource: NotebookResourceReference,
        token: UUID
    ) -> Bool {
        guard activeLoadTokens[instanceID] == token else { return false }
        activeLoadTokens.removeValue(forKey: instanceID)
        loadedLibraries[instanceID] = Load(resource: resource, snapshot: snapshot)
        setState(.loaded, for: instanceID)
        return true
    }

    func finishLoad(
        for instanceID: NotebookModuleInstanceID,
        token: UUID,
        state: NotebookModuleRuntimeState
    ) -> Bool {
        guard activeLoadTokens[instanceID] == token else { return false }
        activeLoadTokens.removeValue(forKey: instanceID)
        setState(state, for: instanceID)
        return true
    }

    func loadedLibrary(for instanceID: NotebookModuleInstanceID) -> AudioNotebookLoadedLibrary? {
        guard let load = loadedLibraries[instanceID] else { return nil }
        return AudioNotebookLoadedLibrary(resource: load.resource, snapshot: load.snapshot)
    }

    func publishCommittedLibrary(
        _ snapshot: AudioLibrarySnapshot,
        instanceID: NotebookModuleInstanceID,
        replacing expectedResource: NotebookResourceReference,
        with resource: NotebookResourceReference
    ) -> Bool {
        guard let current = loadedLibraries[instanceID], current.resource == expectedResource else {
            return false
        }
        loadedLibraries[instanceID] = Load(resource: resource, snapshot: snapshot)
        let event = AudioNotebookLibraryContentEvent(instanceID: instanceID, resource: resource)
        for continuation in contentSubscribers[instanceID]?.values ?? [:].values {
            continuation.yield(event)
        }
        return true
    }

    func invalidateLoadedLibrary(
        instanceID: NotebookModuleInstanceID,
        expectedResource: NotebookResourceReference,
        state: NotebookModuleRuntimeState
    ) -> Bool {
        guard loadedLibraries[instanceID]?.resource == expectedResource else { return false }
        loadedLibraries.removeValue(forKey: instanceID)
        setState(state, for: instanceID)
        return true
    }

    func release(instanceID: NotebookModuleInstanceID) {
        activeLoadTokens.removeValue(forKey: instanceID)
        loadedLibraries.removeValue(forKey: instanceID)
        setState(.released, for: instanceID)
    }

    func setState(_ state: NotebookModuleRuntimeState, for instanceID: NotebookModuleInstanceID) {
        runtimeStates[instanceID] = state
        let event = NotebookModuleStateEvent(instanceID: instanceID, state: state)
        if let instanceSubscribers = subscribers[instanceID] {
            for continuation in instanceSubscribers.values {
                continuation.yield(event)
            }
        }
    }

    private func addSubscriber(
        _ continuation: AsyncStream<NotebookModuleStateEvent>.Continuation,
        subscriptionID: UUID,
        instanceID: NotebookModuleInstanceID
    ) {
        subscribers[instanceID, default: [:]][subscriptionID] = continuation
        if let state = runtimeStates[instanceID] {
            continuation.yield(NotebookModuleStateEvent(instanceID: instanceID, state: state))
        }
    }

    private func addContentSubscriber(
        _ continuation: AsyncStream<AudioNotebookLibraryContentEvent>.Continuation,
        subscriptionID: UUID,
        instanceID: NotebookModuleInstanceID
    ) {
        contentSubscribers[instanceID, default: [:]][subscriptionID] = continuation
        if let load = loadedLibraries[instanceID] {
            continuation.yield(AudioNotebookLibraryContentEvent(instanceID: instanceID, resource: load.resource))
        }
    }

    private func removeSubscriber(
        _ subscriptionID: UUID,
        for instanceID: NotebookModuleInstanceID
    ) {
        subscribers[instanceID]?.removeValue(forKey: subscriptionID)
        if subscribers[instanceID]?.isEmpty == true {
            subscribers.removeValue(forKey: instanceID)
        }
    }

    private func removeContentSubscriber(
        _ subscriptionID: UUID,
        for instanceID: NotebookModuleInstanceID
    ) {
        contentSubscribers[instanceID]?.removeValue(forKey: subscriptionID)
        if contentSubscribers[instanceID]?.isEmpty == true {
            contentSubscribers.removeValue(forKey: instanceID)
        }
    }
}
