import DocumentModel
import Foundation

public enum NotebookModuleCapability: String, CaseIterable, Codable, Hashable, Sendable {
    case create
    case restore
    case sharedReferenceCopy
    case independentCopy
    case dependencies
    case stateEvents
    case onDemandRelease
}

public struct NotebookModuleDescriptor: Hashable, Codable, Sendable {
    public let typeID: NotebookModuleTypeID
    public let displayName: String
    public let currentVersion: String
    public let supportedModuleVersions: Set<String>
    public let currentConfigurationSchemaVersion: Int
    public let supportedConfigurationSchemaVersions: Set<Int>
    public let capabilities: Set<NotebookModuleCapability>

    public init(
        typeID: NotebookModuleTypeID,
        displayName: String,
        currentVersion: String,
        supportedModuleVersions: Set<String>,
        currentConfigurationSchemaVersion: Int,
        supportedConfigurationSchemaVersions: Set<Int>,
        capabilities: Set<NotebookModuleCapability>
    ) throws {
        guard !typeID.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !currentVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              supportedModuleVersions.contains(currentVersion),
              currentConfigurationSchemaVersion > 0,
              supportedConfigurationSchemaVersions.contains(currentConfigurationSchemaVersion) else {
            throw NotebookModuleCatalogError.invalidDescriptor(typeID)
        }
        self.typeID = typeID
        self.displayName = displayName
        self.currentVersion = currentVersion
        self.supportedModuleVersions = supportedModuleVersions
        self.currentConfigurationSchemaVersion = currentConfigurationSchemaVersion
        self.supportedConfigurationSchemaVersions = supportedConfigurationSchemaVersions
        self.capabilities = capabilities
    }
}

public struct NotebookModuleDiagnostic: Hashable, Codable, Sendable {
    public let code: String
    public let message: String

    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }
}

public enum NotebookObjectResolution: Hashable, Sendable {
    case resolved(actualRole: String)
    case missing
    case roleMismatch(actualRole: String)
    case unknown
}

public struct NotebookResolvedObjectReference: Hashable, Sendable {
    public let reference: NotebookObjectReference
    public let resolution: NotebookObjectResolution

    public init(reference: NotebookObjectReference, resolution: NotebookObjectResolution) {
        self.reference = reference
        self.resolution = resolution
    }
}

public enum NotebookResourceResolution: Hashable, Sendable {
    case resolved
    case missing
    case unknown
}

public struct NotebookResolvedResourceReference: Hashable, Sendable {
    public let reference: NotebookResourceReference
    public let resolution: NotebookResourceResolution

    public init(reference: NotebookResourceReference, resolution: NotebookResourceResolution) {
        self.reference = reference
        self.resolution = resolution
    }
}

/// Complete host resolution results for restoring one saved module instance.
/// The catalog verifies that these results exactly cover the instance's saved references.
public struct NotebookModuleReferenceResolutionSet: Sendable {
    public let objects: [NotebookResolvedObjectReference]
    public let resources: [NotebookResolvedResourceReference]

    public init(
        objects: [NotebookResolvedObjectReference] = [],
        resources: [NotebookResolvedResourceReference] = []
    ) {
        self.objects = objects
        self.resources = resources
    }
}

public typealias NotebookModuleReferenceResolver = @Sendable (
    NotebookModuleInstance
) async -> NotebookModuleReferenceResolutionSet

public struct NotebookModulePageLoadOutcome: Hashable, Sendable {
    public let instanceID: NotebookModuleInstanceID
    public let result: NotebookModuleLoadResult

    public init(instanceID: NotebookModuleInstanceID, result: NotebookModuleLoadResult) {
        self.instanceID = instanceID
        self.result = result
    }
}

/// One ordered load result for each module instance placed on a page.
public struct NotebookModulePageLoadReport: Hashable, Sendable {
    public let pageID: NotebookPageID
    public let outcomes: [NotebookModulePageLoadOutcome]

    public init(pageID: NotebookPageID, outcomes: [NotebookModulePageLoadOutcome]) {
        self.pageID = pageID
        self.outcomes = outcomes
    }
}

public enum NotebookModuleReleaseDisposition: Hashable, Sendable {
    case delegated
    case ignored(NotebookModuleReleaseIgnoredReason)
}

public enum NotebookModuleReleaseIgnoredReason: Hashable, Sendable {
    case providerNotRegistered
    case capabilityNotSupported
}

public struct NotebookModulePageReleaseOutcome: Hashable, Sendable {
    public let instanceID: NotebookModuleInstanceID
    public let disposition: NotebookModuleReleaseDisposition

    public init(instanceID: NotebookModuleInstanceID, disposition: NotebookModuleReleaseDisposition) {
        self.instanceID = instanceID
        self.disposition = disposition
    }
}

/// Ordered outcomes for the instances requested for release. A whole-page release includes
/// every instance. A delegated call does not prove an external resource was physically freed.
public struct NotebookModulePageReleaseReport: Hashable, Sendable {
    public let pageID: NotebookPageID
    public let outcomes: [NotebookModulePageReleaseOutcome]

    public init(
        pageID: NotebookPageID,
        outcomes: [NotebookModulePageReleaseOutcome]
    ) {
        self.pageID = pageID
        self.outcomes = outcomes
    }
}

public enum NotebookModulePageTransitionRetention: String, Hashable, Codable, Sendable {
    case keepPreviousLoaded
    case releasePreviousAfterLoadAttempt
}

/// Selects whether a cancelled transition still owns any destination sessions it opened.
public enum NotebookModulePageCancellationPolicy: Hashable, Sendable {
    /// Keep the earlier successful loads. This is the default for a potentially warm target.
    case keepTargetSessions
    /// Only for an initially unloaded target page with exclusive ownership for this attempt.
    /// Release only instances that reported success before cancellation.
    case releaseLoadedTargetIfCancelled
}

public struct NotebookModulePageTransitionReport: Hashable, Sendable {
    public let targetPageLoad: NotebookModulePageLoadReport
    public let previousPageRelease: NotebookModulePageReleaseReport?
    /// Only present for requested rollback on a cancelled transition to a distinct page.
    public let cancelledTargetCleanup: NotebookModulePageReleaseReport?

    public init(
        targetPageLoad: NotebookModulePageLoadReport,
        previousPageRelease: NotebookModulePageReleaseReport?,
        cancelledTargetCleanup: NotebookModulePageReleaseReport? = nil
    ) {
        self.targetPageLoad = targetPageLoad
        self.previousPageRelease = previousPageRelease
        self.cancelledTargetCleanup = cancelledTargetCleanup
    }
}

public enum NotebookModuleUnavailableReason: Hashable, Sendable {
    case providerNotRegistered
    case providerDisabled
    case unsupportedModuleVersion(String)
    case unsupportedConfigurationVersion(Int)
    case capabilityNotSupported(NotebookModuleCapability)
    case requiredObjectMissing(EntityID)
    case requiredObjectRoleMismatch(EntityID, actualRole: String)
    case requiredObjectResolutionUnknown(EntityID)
    case requiredObjectValueUnavailable(EntityID)
    case resolutionSetMismatch
    case requiredResourceMissing(NotebookResourceReference)
    case requiredResourceResolutionUnknown(NotebookResourceReference)
    case resourceResolutionSetMismatch
}

public enum NotebookModuleLoadResult: Hashable, Sendable {
    case loaded
    case cancelled
    case unavailable(NotebookModuleUnavailableReason)
    case failed([NotebookModuleDiagnostic])
}

public enum NotebookModuleRuntimeState: Hashable, Sendable {
    case loading
    case loaded
    case cancelled
    case unavailable(NotebookModuleUnavailableReason)
    case failed([NotebookModuleDiagnostic])
    case released
}

public struct NotebookModuleStateEvent: Hashable, Sendable {
    public let instanceID: NotebookModuleInstanceID
    public let state: NotebookModuleRuntimeState

    public init(instanceID: NotebookModuleInstanceID, state: NotebookModuleRuntimeState) {
        self.instanceID = instanceID
        self.state = state
    }
}

public struct NotebookIndependentCopyCandidate: Hashable, Sendable {
    public let instance: NotebookModuleInstance
    public let objectReferenceMap: [EntityID: EntityID]
    public let resourceReferenceMap: [NotebookResourceReference: NotebookResourceReference]

    public init(
        instance: NotebookModuleInstance,
        objectReferenceMap: [EntityID: EntityID],
        resourceReferenceMap: [NotebookResourceReference: NotebookResourceReference]
    ) {
        self.instance = instance
        self.objectReferenceMap = objectReferenceMap
        self.resourceReferenceMap = resourceReferenceMap
    }
}

/// A module-owned adapter. Notebook stores only descriptors/configuration/references; the adapter
/// performs module-specific validation and load/release work through public contracts. Loading is
/// cooperatively cancellable: implementations should check `Task.isCancelled` or
/// `Task.checkCancellation()` during long operations and avoid publishing partially loaded state.
public protocol NotebookModuleAdapter: Sendable {
    var descriptor: NotebookModuleDescriptor { get }
    func makeInstance(
        id: NotebookModuleInstanceID,
        configuration: NotebookModuleConfiguration,
        displayConfiguration: NotebookModuleConfiguration
    ) throws -> NotebookModuleInstance
    func validate(_ instance: NotebookModuleInstance) -> [NotebookModuleDiagnostic]
    func load(
        _ instance: NotebookModuleInstance,
        resolvedReferences: [NotebookResolvedObjectReference],
        resolvedResources: [NotebookResolvedResourceReference]
    ) async -> NotebookModuleLoadResult
    func release(instanceID: NotebookModuleInstanceID) async
    func observe(instanceID: NotebookModuleInstanceID) -> AsyncStream<NotebookModuleStateEvent>
    func prepareIndependentCopy(
        _ instance: NotebookModuleInstance,
        as newID: NotebookModuleInstanceID
    ) throws -> NotebookIndependentCopyCandidate
}

public enum NotebookModuleCatalogError: Error, Equatable, Sendable {
    case invalidDescriptor(NotebookModuleTypeID)
    case duplicateModuleType(NotebookModuleTypeID)
    case moduleTypeMismatch(expected: NotebookModuleTypeID, actual: NotebookModuleTypeID)
    case independentCopyUnsupported(NotebookModuleTypeID)
    case sharedReferenceCopyUnsupported(NotebookModuleTypeID)
    case dependencyCapabilityNotSupported(NotebookModuleTypeID)
    case invalidIndependentCopy
    case invalidSharedReferenceCopy
    case creationCapabilityNotSupported(NotebookModuleTypeID)
    case invalidCreatedInstance(NotebookModuleTypeID)
}

/// A fixed, operation-local module catalog. It is supplied by the host; there is no global registry.
public struct NotebookModuleCatalog: Sendable {
    private let adapters: [NotebookModuleTypeID: any NotebookModuleAdapter]

    public init(adapters: [any NotebookModuleAdapter]) throws {
        var byType: [NotebookModuleTypeID: any NotebookModuleAdapter] = [:]
        for adapter in adapters {
            let id = adapter.descriptor.typeID
            guard byType[id] == nil else { throw NotebookModuleCatalogError.duplicateModuleType(id) }
            byType[id] = adapter
        }
        self.adapters = byType
    }

    public var descriptors: [NotebookModuleDescriptor] {
        adapters.values.map(\.descriptor).sorted { $0.typeID.rawValue < $1.typeID.rawValue }
    }

    public func descriptor(for typeID: NotebookModuleTypeID) -> NotebookModuleDescriptor? {
        adapters[typeID]?.descriptor
    }

    public func modules(supporting capability: NotebookModuleCapability) -> [NotebookModuleDescriptor] {
        descriptors.filter { $0.capabilities.contains(capability) }
    }

    /// Checks that the registered module owning a dependency's consumer advertises dependency support.
    /// This is a preflight for host-authored graph edits; it does not mutate or publish the workspace.
    public func validateDependencyConsumer(
        of dependency: NotebookDataDependency,
        in workspace: NotebookWorkspace
    ) throws {
        try workspace.validating()
        guard let consumer = workspace.moduleInstance(id: dependency.consumerInstanceID) else {
            throw NotebookWorkspaceError.moduleNotFound(dependency.consumerInstanceID)
        }
        guard let adapter = adapters[consumer.moduleType] else {
            throw NotebookModuleLoadError.unavailable(.providerNotRegistered)
        }
        guard adapter.descriptor.capabilities.contains(.dependencies) else {
            throw NotebookModuleCatalogError.dependencyCapabilityNotSupported(consumer.moduleType)
        }
    }

    public func makeInstance(
        of typeID: NotebookModuleTypeID,
        id: NotebookModuleInstanceID = NotebookModuleInstanceID(),
        configuration: NotebookModuleConfiguration = .empty,
        displayConfiguration: NotebookModuleConfiguration = .empty
    ) throws -> NotebookModuleInstance {
        guard let adapter = adapters[typeID] else {
            throw NotebookModuleLoadError.unavailable(.providerNotRegistered)
        }
        let descriptor = adapter.descriptor
        guard descriptor.capabilities.contains(.create) else {
            throw NotebookModuleCatalogError.creationCapabilityNotSupported(typeID)
        }
        guard descriptor.supportedConfigurationSchemaVersions.contains(configuration.schemaVersion) else {
            throw NotebookModuleLoadError.unavailable(.unsupportedConfigurationVersion(configuration.schemaVersion))
        }
        guard descriptor.supportedConfigurationSchemaVersions.contains(displayConfiguration.schemaVersion) else {
            throw NotebookModuleLoadError.unavailable(.unsupportedConfigurationVersion(displayConfiguration.schemaVersion))
        }
        let instance = try adapter.makeInstance(
            id: id, configuration: configuration, displayConfiguration: displayConfiguration
        )
        guard instance.id == id, instance.moduleType == typeID,
              descriptor.supportedModuleVersions.contains(instance.moduleVersion),
              descriptor.supportedConfigurationSchemaVersions.contains(instance.configuration.schemaVersion),
              descriptor.supportedConfigurationSchemaVersions.contains(instance.displayConfiguration.schemaVersion) else {
            throw NotebookModuleCatalogError.invalidCreatedInstance(typeID)
        }
        return instance
    }

    public func validate(_ instance: NotebookModuleInstance) throws -> [NotebookModuleDiagnostic] {
        guard let adapter = adapters[instance.moduleType] else {
            return [NotebookModuleDiagnostic(
                code: "provider_not_registered",
                message: instance.moduleType.rawValue
            )]
        }
        guard adapter.descriptor.typeID == instance.moduleType else {
            throw NotebookModuleCatalogError.moduleTypeMismatch(
                expected: instance.moduleType, actual: adapter.descriptor.typeID
            )
        }
        guard adapter.descriptor.supportedModuleVersions.contains(instance.moduleVersion) else {
            return [NotebookModuleDiagnostic(code: "unsupported_module_version", message: instance.moduleVersion)]
        }
        guard adapter.descriptor.supportedConfigurationSchemaVersions.contains(instance.configuration.schemaVersion) else {
            return [NotebookModuleDiagnostic(
                code: "unsupported_configuration_version", message: String(instance.configuration.schemaVersion)
            )]
        }
        guard adapter.descriptor.supportedConfigurationSchemaVersions.contains(instance.displayConfiguration.schemaVersion) else {
            return [NotebookModuleDiagnostic(
                code: "unsupported_display_configuration_version",
                message: String(instance.displayConfiguration.schemaVersion)
            )]
        }
        return adapter.validate(instance)
    }

    public func load(
        _ instance: NotebookModuleInstance,
        resolvedReferences: [NotebookResolvedObjectReference],
        resolvedResources: [NotebookResolvedResourceReference] = []
    ) async -> NotebookModuleLoadResult {
        guard !Task.isCancelled else { return .cancelled }
        guard let adapter = adapters[instance.moduleType] else { return .unavailable(.providerNotRegistered) }
        guard adapter.descriptor.supportedModuleVersions.contains(instance.moduleVersion) else {
            return .unavailable(.unsupportedModuleVersion(instance.moduleVersion))
        }
        guard adapter.descriptor.capabilities.contains(.restore) else {
            return .unavailable(.capabilityNotSupported(.restore))
        }
        guard adapter.descriptor.supportedConfigurationSchemaVersions.contains(instance.configuration.schemaVersion) else {
            return .unavailable(.unsupportedConfigurationVersion(instance.configuration.schemaVersion))
        }
        guard adapter.descriptor.supportedConfigurationSchemaVersions.contains(instance.displayConfiguration.schemaVersion) else {
            return .unavailable(.unsupportedConfigurationVersion(instance.displayConfiguration.schemaVersion))
        }
        let suppliedReferences = Set(resolvedReferences.map(\.reference))
        guard suppliedReferences == Set(instance.objectReferences),
              suppliedReferences.count == resolvedReferences.count else {
            return .unavailable(.resolutionSetMismatch)
        }
        for resolved in resolvedReferences {
            guard instance.objectReferences.contains(resolved.reference) else { continue }
            switch resolved.resolution {
            case .resolved(let role) where role == resolved.reference.role:
                continue
            case .resolved(let role), .roleMismatch(let role):
                return .unavailable(.requiredObjectRoleMismatch(resolved.reference.entityID, actualRole: role))
            case .missing:
                return .unavailable(.requiredObjectMissing(resolved.reference.entityID))
            case .unknown:
                return .unavailable(.requiredObjectResolutionUnknown(resolved.reference.entityID))
            }
        }
        let suppliedResources = Set(resolvedResources.map(\.reference))
        guard suppliedResources == Set(instance.resources),
              suppliedResources.count == resolvedResources.count else {
            return .unavailable(.resourceResolutionSetMismatch)
        }
        for resolved in resolvedResources {
            switch resolved.resolution {
            case .resolved:
                continue
            case .missing:
                return .unavailable(.requiredResourceMissing(resolved.reference))
            case .unknown:
                return .unavailable(.requiredResourceResolutionUnknown(resolved.reference))
            }
        }
        let diagnostics = adapter.validate(instance)
        guard diagnostics.isEmpty else { return .failed(diagnostics) }
        let result = await adapter.load(
            instance,
            resolvedReferences: resolvedReferences,
            resolvedResources: resolvedResources
        )
        guard Task.isCancelled else { return result }
        if adapter.descriptor.capabilities.contains(.onDemandRelease) {
            // Cleanup is a separate operation; an adapter may itself honor task cancellation.
            let cleanup = Task { await adapter.release(instanceID: instance.id) }
            await cleanup.value
        }
        return .cancelled
    }

    /// Restores every module instance on a page in its saved page order. Resolution stays with the
    /// host; failures are reported per instance so one unavailable module does not hide results
    /// for the remaining page contents. A cancelled caller receives `.cancelled` for unfinished
    /// entries, while already-returned outcomes remain available in the report.
    public func loadModules(
        onPage pageID: NotebookPageID,
        in workspace: NotebookWorkspace,
        resolving resolver: NotebookModuleReferenceResolver
    ) async throws -> NotebookModulePageLoadReport {
        let instances = try moduleInstances(onPage: pageID, in: workspace)
        var outcomes: [NotebookModulePageLoadOutcome] = []
        outcomes.reserveCapacity(instances.count)

        for instance in instances {
            guard !Task.isCancelled else {
                outcomes.append(NotebookModulePageLoadOutcome(instanceID: instance.id, result: .cancelled))
                continue
            }
            let resolution = await resolver(instance)
            let result = await load(
                instance,
                resolvedReferences: resolution.objects,
                resolvedResources: resolution.resources
            )
            outcomes.append(NotebookModulePageLoadOutcome(instanceID: instance.id, result: result))
        }
        return NotebookModulePageLoadReport(pageID: pageID, outcomes: outcomes)
    }

    /// Requests on-demand release for each module placed on a page, in page order. Adapters that
    /// do not advertise `.onDemandRelease` are reported as ignored. Hosts choose when this operation
    /// runs during page switching; the catalog does not impose an eviction policy.
    public func releaseModules(
        onPage pageID: NotebookPageID,
        in workspace: NotebookWorkspace
    ) async throws -> NotebookModulePageReleaseReport {
        let instances = try moduleInstances(onPage: pageID, in: workspace)
        return await releaseModuleInstances(instances, onPage: pageID)
    }

    private func releaseModuleInstances(
        _ instances: [NotebookModuleInstance], onPage pageID: NotebookPageID
    ) async -> NotebookModulePageReleaseReport {
        var outcomes: [NotebookModulePageReleaseOutcome] = []
        outcomes.reserveCapacity(instances.count)

        for instance in instances {
            guard let adapter = adapters[instance.moduleType] else {
                outcomes.append(NotebookModulePageReleaseOutcome(
                    instanceID: instance.id,
                    disposition: .ignored(.providerNotRegistered)
                ))
                continue
            }
            guard adapter.descriptor.capabilities.contains(.onDemandRelease) else {
                outcomes.append(NotebookModulePageReleaseOutcome(
                    instanceID: instance.id,
                    disposition: .ignored(.capabilityNotSupported)
                ))
                continue
            }
            await adapter.release(instanceID: instance.id)
            outcomes.append(NotebookModulePageReleaseOutcome(instanceID: instance.id, disposition: .delegated))
        }
        return NotebookModulePageReleaseReport(pageID: pageID, outcomes: outcomes)
    }

    /// Loads the destination page in saved order, then applies the caller's explicit retention
    /// policy to a distinct previous page. Cancellation at any point in destination restoration
    /// preserves the previous page's loaded sessions. Non-cancellation failures remain in the
    /// target load report; `.releasePreviousAfterLoadAttempt` still releases the previous page
    /// after those outcomes are reported. An exclusive, cold destination may opt in to
    /// rolling back successful target loads; same-page refreshes never roll back that page.
    public func transitionPage(
        from previousPageID: NotebookPageID?,
        to targetPageID: NotebookPageID,
        in workspace: NotebookWorkspace,
        retention: NotebookModulePageTransitionRetention,
        targetCancellation: NotebookModulePageCancellationPolicy = .keepTargetSessions,
        resolving resolver: NotebookModuleReferenceResolver
    ) async throws -> NotebookModulePageTransitionReport {
        try workspace.validating()
        guard workspace.page(id: targetPageID) != nil else {
            throw NotebookWorkspaceError.pageNotFound(targetPageID)
        }
        if let previousPageID, previousPageID != targetPageID,
           workspace.page(id: previousPageID) == nil {
            throw NotebookWorkspaceError.pageNotFound(previousPageID)
        }

        let targetLoad = try await loadModules(
            onPage: targetPageID,
            in: workspace,
            resolving: resolver
        )
        let restorationWasCancelled = Task.isCancelled || targetLoad.outcomes.contains {
            $0.result == .cancelled
        }
        if restorationWasCancelled {
            var rollback: NotebookModulePageReleaseReport?
            if targetCancellation == .releaseLoadedTargetIfCancelled, previousPageID != targetPageID {
                let loaded = Set(targetLoad.outcomes.lazy.filter { $0.result == .loaded }.map(\.instanceID))
                let instances = try moduleInstances(onPage: targetPageID, in: workspace)
                    .filter { loaded.contains($0.id) }
                // Finish releasing successful loads even when the caller's task is cancelled.
                // Catalog.load already handles the adapter that finished late and returned cancelled.
                let cleanup = Task { await releaseModuleInstances(instances, onPage: targetPageID) }
                rollback = await cleanup.value
            }
            return NotebookModulePageTransitionReport(
                targetPageLoad: targetLoad, previousPageRelease: nil, cancelledTargetCleanup: rollback
            )
        }
        guard retention == .releasePreviousAfterLoadAttempt,
              let previousPageID,
              previousPageID != targetPageID else {
            return NotebookModulePageTransitionReport(
                targetPageLoad: targetLoad,
                previousPageRelease: nil
            )
        }

        let previousRelease = try await releaseModules(onPage: previousPageID, in: workspace)
        return NotebookModulePageTransitionReport(
            targetPageLoad: targetLoad,
            previousPageRelease: previousRelease
        )
    }

    private func moduleInstances(
        onPage pageID: NotebookPageID,
        in workspace: NotebookWorkspace
    ) throws -> [NotebookModuleInstance] {
        try workspace.validating()
        guard let page = workspace.page(id: pageID) else {
            throw NotebookWorkspaceError.pageNotFound(pageID)
        }
        return try page.moduleInstanceIDs.map { instanceID in
            guard let instance = workspace.moduleInstance(id: instanceID) else {
                throw NotebookWorkspaceError.moduleNotFound(instanceID)
            }
            return instance
        }
    }

    public func release(instanceID: NotebookModuleInstanceID, moduleType: NotebookModuleTypeID) async {
        guard let adapter = adapters[moduleType], adapter.descriptor.capabilities.contains(.onDemandRelease) else { return }
        await adapter.release(instanceID: instanceID)
    }

    public func observe(
        instanceID: NotebookModuleInstanceID,
        moduleType: NotebookModuleTypeID
    ) -> AsyncStream<NotebookModuleStateEvent> {
        guard let adapter = adapters[moduleType] else {
            let (stream, continuation) = AsyncStream.makeStream(of: NotebookModuleStateEvent.self)
            continuation.yield(NotebookModuleStateEvent(
                instanceID: instanceID, state: .unavailable(.providerNotRegistered)
            ))
            continuation.finish()
            return stream
        }
        guard adapter.descriptor.capabilities.contains(.stateEvents) else {
            let (stream, continuation) = AsyncStream.makeStream(of: NotebookModuleStateEvent.self)
            continuation.yield(NotebookModuleStateEvent(
                instanceID: instanceID, state: .unavailable(.capabilityNotSupported(.stateEvents))
            ))
            continuation.finish()
            return stream
        }
        return adapter.observe(instanceID: instanceID)
    }

    public func prepareIndependentCopy(
        of instance: NotebookModuleInstance,
        as newID: NotebookModuleInstanceID
    ) throws -> NotebookIndependentCopyCandidate {
        guard let adapter = adapters[instance.moduleType],
              adapter.descriptor.capabilities.contains(.independentCopy) else {
            throw NotebookModuleCatalogError.independentCopyUnsupported(instance.moduleType)
        }
        guard newID != instance.id else {
            throw NotebookModuleCatalogError.invalidIndependentCopy
        }
        let candidate = try adapter.prepareIndependentCopy(instance, as: newID)
        guard candidate.instance.id == newID,
              candidate.instance.moduleType == instance.moduleType,
              adapter.descriptor.supportedModuleVersions.contains(candidate.instance.moduleVersion),
              adapter.descriptor.supportedConfigurationSchemaVersions.contains(candidate.instance.configuration.schemaVersion),
              adapter.descriptor.supportedConfigurationSchemaVersions.contains(candidate.instance.displayConfiguration.schemaVersion),
              Set(candidate.objectReferenceMap.keys) == Set(instance.objectReferences.map(\.entityID)),
              Set(candidate.resourceReferenceMap.keys) == Set(instance.resources),
              Set(candidate.objectReferenceMap.values).count == candidate.objectReferenceMap.count,
              Set(candidate.resourceReferenceMap.values).count == candidate.resourceReferenceMap.count,
              Set(candidate.objectReferenceMap.values).isDisjoint(with: Set(instance.objectReferences.map(\.entityID))),
              Set(candidate.resourceReferenceMap.values).isDisjoint(with: Set(instance.resources)) else {
            throw NotebookModuleCatalogError.invalidIndependentCopy
        }
        let expectedReferences = try instance.objectReferences.map { reference in
            guard let mappedID = candidate.objectReferenceMap[reference.entityID] else {
                throw NotebookModuleCatalogError.invalidIndependentCopy
            }
            return try NotebookObjectReference(
                entityID: mappedID, role: reference.role
            )
        }
        let expectedResources = try instance.resources.map { reference in
            guard let mapped = candidate.resourceReferenceMap[reference] else {
                throw NotebookModuleCatalogError.invalidIndependentCopy
            }
            return mapped
        }
        guard Set(candidate.instance.objectReferences) == Set(expectedReferences),
              Set(candidate.instance.resources) == Set(expectedResources) else {
            throw NotebookModuleCatalogError.invalidIndependentCopy
        }
        guard adapter.validate(candidate.instance).isEmpty else {
            throw NotebookModuleCatalogError.invalidIndependentCopy
        }
        return candidate
    }

    /// Creates a new module-instance identity while retaining the source object's and resources' identities.
    /// This value-only copy is available only when the owning adapter advertises the capability.
    public func prepareSharedReferenceCopy(
        of instance: NotebookModuleInstance,
        as newID: NotebookModuleInstanceID = NotebookModuleInstanceID()
    ) throws -> NotebookModuleInstance {
        guard let adapter = adapters[instance.moduleType],
              adapter.descriptor.capabilities.contains(.sharedReferenceCopy) else {
            throw NotebookModuleCatalogError.sharedReferenceCopyUnsupported(instance.moduleType)
        }
        let descriptor = adapter.descriptor
        guard newID != instance.id else {
            throw NotebookModuleCatalogError.invalidSharedReferenceCopy
        }
        guard descriptor.supportedModuleVersions.contains(instance.moduleVersion),
              descriptor.supportedConfigurationSchemaVersions.contains(instance.configuration.schemaVersion),
              descriptor.supportedConfigurationSchemaVersions.contains(instance.displayConfiguration.schemaVersion),
              adapter.validate(instance).isEmpty else {
            throw NotebookModuleCatalogError.invalidSharedReferenceCopy
        }
        return try NotebookModuleInstance(
            id: newID,
            moduleType: instance.moduleType,
            moduleVersion: instance.moduleVersion,
            configuration: instance.configuration,
            displayConfiguration: instance.displayConfiguration,
            objectReferences: instance.objectReferences,
            resources: instance.resources,
            layout: instance.layout
        )
    }
}

public enum NotebookModuleLoadError: Error, Equatable, Sendable {
    case unavailable(NotebookModuleUnavailableReason)
}
