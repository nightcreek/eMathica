import CanvasCore
import DocumentModel
import Foundation
import Notebook
import PlaneFeature
import Sampling

nonisolated struct PlaneNotebookViewportValue: Hashable, Codable, Sendable {
    let xLower: Double
    let xUpper: Double
    let yLower: Double
    let yUpper: Double

    init(xLower: Double = -10, xUpper: Double = 10, yLower: Double = -10, yUpper: Double = 10) throws {
        _ = try CanvasRange(lowerBound: xLower, upperBound: xUpper)
        _ = try CanvasRange(lowerBound: yLower, upperBound: yUpper)
        self.xLower = xLower; self.xUpper = xUpper; self.yLower = yLower; self.yUpper = yUpper
    }

    init(configuration: PlaneViewportConfiguration) throws {
        try self.init(xLower: configuration.viewport.xRange.lowerBound,
                      xUpper: configuration.viewport.xRange.upperBound,
                      yLower: configuration.viewport.yRange.lowerBound,
                      yUpper: configuration.viewport.yRange.upperBound)
    }

    func makeConfiguration(size: CanvasSize, identity: PlaneViewIdentity = PlaneViewIdentity()) throws -> PlaneViewportConfiguration {
        PlaneViewportConfiguration(viewIdentity: identity, revision: 0, viewport: CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: xLower, upperBound: xUpper),
            yRange: try CanvasRange(lowerBound: yLower, upperBound: yUpper),
            size: size
        ))
    }

    private enum CodingKeys: String, CodingKey { case xLower, xUpper, yLower, yUpper }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(xLower: values.decode(Double.self, forKey: .xLower),
                          xUpper: values.decode(Double.self, forKey: .xUpper),
                          yLower: values.decode(Double.self, forKey: .yLower),
                          yUpper: values.decode(Double.self, forKey: .yUpper))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .xLower, in: values,
                debugDescription: "Plane Notebook viewport ranges must be finite and nonempty.")
        }
    }
}

enum PlaneNotebookModuleAdapterError: Error, Equatable, Sendable {
    case invalidConfiguration
    case independentCopyUnsupported
}

nonisolated struct PlaneNotebookResolvedFunction: Sendable {
    let entityID: EntityID
    let input: PlaneFunctionDownstreamInput
}

typealias PlaneNotebookFunctionResolver = @Sendable (EntityID) async -> PlaneNotebookResolvedFunction?

/// Loaded Plane value connected to PlaneFeature's current live sampling coordinator.
/// The host supplies sampling policy and the evaluator capability for the current session.
nonisolated struct PlaneNotebookEmbeddedSamplingSession: Sendable {
    let entityID: EntityID
    let input: PlaneFunctionDownstreamInput
    private let lease: PlaneNotebookSamplingLease

    init(entityID: EntityID, input: PlaneFunctionDownstreamInput) {
        self.entityID = entityID
        self.input = input
        self.lease = PlaneNotebookSamplingLease(input: input)
    }

    func start(
        domain: SamplingDomain,
        quality: SamplingQuality,
        budget: SamplingBudget = SamplingBudget(),
        using capability: SamplingEvaluationCapability,
        samplingViewport: SamplingViewport? = nil
    ) async throws -> PlaneFunctionSamplingTicket {
        try await lease.start(
            domain: domain, quality: quality, budget: budget,
            using: capability, samplingViewport: samplingViewport
        )
    }

    func waitUntilSettled(for ticket: PlaneFunctionSamplingTicket) async -> PlaneFunctionSamplingState {
        await lease.waitUntilSettled(for: ticket)
    }

    func state() async -> PlaneFunctionSamplingState { await lease.state() }

    func stop() async {
        await lease.stop()
    }
}

enum PlaneNotebookEmbeddedSamplingSessionError: Error, Equatable, Sendable {
    case released
}

private actor PlaneNotebookSamplingLease {
    private let input: PlaneFunctionDownstreamInput
    private let coordinator = PlaneLiveFunctionSamplingCoordinator()
    private var isActive = true

    init(input: PlaneFunctionDownstreamInput) { self.input = input }

    func start(
        domain: SamplingDomain,
        quality: SamplingQuality,
        budget: SamplingBudget,
        using capability: SamplingEvaluationCapability,
        samplingViewport: SamplingViewport?
    ) async throws -> PlaneFunctionSamplingTicket {
        guard isActive else { throw PlaneNotebookEmbeddedSamplingSessionError.released }
        return try await coordinator.acceptDefinition(
            input,
            basis: FunctionDefinitionBasis(identity: input.functionIdentity, revision: input.sourceRevision),
            domain: domain,
            quality: quality,
            budget: budget,
            using: capability,
            samplingViewport: samplingViewport
        )
    }

    func waitUntilSettled(for ticket: PlaneFunctionSamplingTicket) async -> PlaneFunctionSamplingState {
        await coordinator.waitUntilSettled(for: ticket)
    }

    func state() async -> PlaneFunctionSamplingState { await coordinator.state }

    func stop() async {
        guard isActive else { return }
        isActive = false
        let basis = FunctionDefinitionBasis(identity: input.functionIdentity, revision: input.sourceRevision)
        try? await coordinator.removeFunction(basedOn: basis)
    }
}

/// App host adapter for Plane's persisted viewport and Document-owned function references.
/// A host resolver supplies Plane's typed downstream input; Notebook never persists or copies it.
struct PlaneNotebookModuleAdapter: NotebookModuleAdapter {
    static let moduleTypeID = NotebookModuleTypeID(rawValue: "plane.plot")
    static let moduleVersion = "1"
    static let configurationSchemaVersion = 1
    let descriptor: NotebookModuleDescriptor
    private let sessions: PlaneNotebookModuleSessions
    private let resolveFunction: PlaneNotebookFunctionResolver?
    private let functionResourceStore: PlaneNotebookFunctionFileStore?
    var supportsPersistentFunctionResources: Bool { functionResourceStore != nil }

    init(
        sessions: PlaneNotebookModuleSessions = PlaneNotebookModuleSessions(),
        resolveFunction: PlaneNotebookFunctionResolver? = nil,
        functionResourceStore: PlaneNotebookFunctionFileStore? = nil
    ) throws {
        self.sessions = sessions
        self.resolveFunction = resolveFunction
        self.functionResourceStore = functionResourceStore
        self.descriptor = try NotebookModuleDescriptor(
            typeID: Self.moduleTypeID,
            displayName: "Plane",
            currentVersion: Self.moduleVersion,
            supportedModuleVersions: [Self.moduleVersion],
            currentConfigurationSchemaVersion: Self.configurationSchemaVersion,
            supportedConfigurationSchemaVersions: [Self.configurationSchemaVersion],
            capabilities: [.create, .restore, .sharedReferenceCopy, .stateEvents, .onDemandRelease]
        )
    }

    func moduleConfiguration(viewport: PlaneNotebookViewportValue) throws -> NotebookModuleConfiguration {
        try NotebookModuleConfiguration(schemaVersion: Self.configurationSchemaVersion,
                                        jsonPayload: JSONEncoder().encode(viewport))
    }

    func makeInstance(
        id: NotebookModuleInstanceID,
        configuration: NotebookModuleConfiguration,
        displayConfiguration: NotebookModuleConfiguration
    ) throws -> NotebookModuleInstance {
        guard displayConfiguration.schemaVersion == Self.configurationSchemaVersion else {
            throw PlaneNotebookModuleAdapterError.invalidConfiguration
        }
        _ = try Self.decodeViewport(configuration)
        return try NotebookModuleInstance(id: id, moduleType: Self.moduleTypeID,
            moduleVersion: Self.moduleVersion, configuration: configuration,
            displayConfiguration: displayConfiguration)
    }

    func addingObjectReferences(_ references: [NotebookObjectReference], to instance: NotebookModuleInstance) throws -> NotebookModuleInstance {
        guard instance.moduleType == Self.moduleTypeID else { throw PlaneNotebookModuleAdapterError.invalidConfiguration }
        return try NotebookModuleInstance(id: instance.id, moduleType: instance.moduleType,
            moduleVersion: instance.moduleVersion, configuration: instance.configuration,
            displayConfiguration: instance.displayConfiguration, objectReferences: references,
            resources: instance.resources, layout: instance.layout)
    }

    func addingFunctionResource(_ resource: NotebookResourceReference, to instance: NotebookModuleInstance) throws -> NotebookModuleInstance {
        guard instance.moduleType == Self.moduleTypeID,
              functionResourceStore != nil,
              resource.provider == PlaneNotebookFunctionFileStore.providerID,
              let entityID = instance.objectReferences.first(where: {
                  PlaneNotebookFunctionFileStore.matches(resource, entityID: $0.entityID)
              })?.entityID else {
            throw PlaneNotebookModuleAdapterError.invalidConfiguration
        }
        var resources = instance.resources
        if let index = resources.firstIndex(where: { PlaneNotebookFunctionFileStore.matches($0, entityID: entityID) }) {
            resources[index] = resource
        } else {
            resources.append(resource)
        }
        return try NotebookModuleInstance(id: instance.id, moduleType: instance.moduleType,
            moduleVersion: instance.moduleVersion, configuration: instance.configuration,
            displayConfiguration: instance.displayConfiguration, objectReferences: instance.objectReferences,
            resources: resources, layout: instance.layout)
    }

    func validate(_ instance: NotebookModuleInstance) -> [NotebookModuleDiagnostic] {
        guard instance.moduleType == Self.moduleTypeID,
              instance.moduleVersion == Self.moduleVersion,
              instance.configuration.schemaVersion == Self.configurationSchemaVersion,
              instance.displayConfiguration.schemaVersion == Self.configurationSchemaVersion,
              validFunctionResources(instance),
              (try? Self.decodeViewport(instance.configuration)) != nil else {
            return [NotebookModuleDiagnostic(code: "invalid_plane_notebook_instance",
                message: "Plane requires a supported viewport configuration and resources matching its function references.")]
        }
        return []
    }

    private func validFunctionResources(_ instance: NotebookModuleInstance) -> Bool {
        guard functionResourceStore != nil else { return instance.resources.isEmpty }
        guard instance.resources.count == instance.objectReferences.count,
              instance.resources.allSatisfy({ $0.provider == PlaneNotebookFunctionFileStore.providerID }),
              Set(instance.resources.map(\.key)).count == instance.resources.count else { return false }
        return instance.objectReferences.allSatisfy { reference in
            reference.role == "function-definition"
                && instance.resources.filter { PlaneNotebookFunctionFileStore.matches($0, entityID: reference.entityID) }.count == 1
        }
    }

    func load(
        _ instance: NotebookModuleInstance,
        resolvedReferences: [NotebookResolvedObjectReference],
        resolvedResources: [NotebookResolvedResourceReference]
    ) async -> NotebookModuleLoadResult {
        guard !Task.isCancelled else { return .cancelled }
        let token = await sessions.beginLoad(for: instance.id)
        guard !Task.isCancelled else {
            return await terminalResult(.cancelled, state: .cancelled, instanceID: instance.id, token: token)
        }
        let diagnostics = validate(instance)
        guard diagnostics.isEmpty else {
            return await terminalResult(.failed(diagnostics), state: .failed(diagnostics),
                                        instanceID: instance.id, token: token)
        }
        guard resolvedResources.count == instance.resources.count,
              zip(resolvedResources, instance.resources).allSatisfy({ $0.reference == $1 }),
              resolvedReferences.count == instance.objectReferences.count,
              zip(resolvedReferences, instance.objectReferences).allSatisfy({ $0.reference == $1 }) else {
            let reason = NotebookModuleUnavailableReason.resolutionSetMismatch
            return await terminalResult(.unavailable(reason), state: .unavailable(reason),
                                        instanceID: instance.id, token: token)
        }
        var functionValues: [(EntityID, PlaneFunctionDownstreamInput)] = []
        for result in resolvedReferences {
            switch result.resolution {
            case .resolved(let actualRole):
                guard actualRole == result.reference.role else {
                    let diagnostics = [NotebookModuleDiagnostic(code: "plane_reference_role_mismatch",
                        message: "A referenced Plane object resolved with a different role.")]
                    return await terminalResult(.failed(diagnostics), state: .failed(diagnostics),
                                                instanceID: instance.id, token: token)
                }
                guard result.reference.role == "function-definition" else {
                    let reason = NotebookModuleUnavailableReason.requiredObjectValueUnavailable(result.reference.entityID)
                    return await terminalResult(.unavailable(reason), state: .unavailable(reason),
                                                instanceID: instance.id, token: token)
                }
                let resolved: PlaneNotebookResolvedFunction?
                if let functionResourceStore {
                    guard let resource = instance.resources.first(where: {
                        PlaneNotebookFunctionFileStore.matches($0, entityID: result.reference.entityID)
                    }) else {
                        let reason = NotebookModuleUnavailableReason.requiredObjectValueUnavailable(result.reference.entityID)
                        return await terminalResult(.unavailable(reason), state: .unavailable(reason),
                                                    instanceID: instance.id, token: token)
                    }
                    switch await functionResourceStore.resolve(resource, for: result.reference.entityID) {
                    case .found(let function): resolved = function
                    case .missing:
                        let reason = NotebookModuleUnavailableReason.requiredResourceMissing(resource)
                        return await terminalResult(.unavailable(reason), state: .unavailable(reason),
                                                    instanceID: instance.id, token: token)
                    case .unknown:
                        let reason = NotebookModuleUnavailableReason.requiredResourceResolutionUnknown(resource)
                        return await terminalResult(.unavailable(reason), state: .unavailable(reason),
                                                    instanceID: instance.id, token: token)
                    case .failed(let diagnostic):
                        let diagnostics = [diagnostic]
                        return await terminalResult(.failed(diagnostics), state: .failed(diagnostics),
                                                    instanceID: instance.id, token: token)
                    }
                } else {
                    resolved = await resolveFunction?(result.reference.entityID)
                }
                guard !Task.isCancelled else {
                    return await terminalResult(.cancelled, state: .cancelled,
                                                instanceID: instance.id, token: token)
                }
                guard let resolved else {
                    let reason = NotebookModuleUnavailableReason.requiredObjectValueUnavailable(result.reference.entityID)
                    return await terminalResult(.unavailable(reason), state: .unavailable(reason),
                                                instanceID: instance.id, token: token)
                }
                guard resolved.entityID == result.reference.entityID else {
                    let diagnostics = [NotebookModuleDiagnostic(code: "plane_function_identity_mismatch",
                        message: "The resolved Plane function value does not match its Document entity identity.")]
                    return await terminalResult(.failed(diagnostics), state: .failed(diagnostics),
                                                instanceID: instance.id, token: token)
                }
                functionValues.append((result.reference.entityID, resolved.input))
            case .missing:
                let reason = NotebookModuleUnavailableReason.requiredObjectMissing(result.reference.entityID)
                return await terminalResult(.unavailable(reason), state: .unavailable(reason),
                                            instanceID: instance.id, token: token)
            case .roleMismatch(let actualRole):
                let reason = NotebookModuleUnavailableReason.requiredObjectRoleMismatch(
                    result.reference.entityID, actualRole: actualRole)
                return await terminalResult(.unavailable(reason), state: .unavailable(reason),
                                            instanceID: instance.id, token: token)
            case .unknown:
                let reason = NotebookModuleUnavailableReason.requiredObjectResolutionUnknown(result.reference.entityID)
                return await terminalResult(.unavailable(reason), state: .unavailable(reason),
                                            instanceID: instance.id, token: token)
            }
        }
        guard !Task.isCancelled else {
            return await terminalResult(.cancelled, state: .cancelled,
                                        instanceID: instance.id, token: token)
        }
        return await sessions.install(functionValues, for: instance.id, token: token) ? .loaded : .cancelled
    }

    func release(instanceID: NotebookModuleInstanceID) async {
        await sessions.release(instanceID: instanceID)
    }

    nonisolated func observe(instanceID: NotebookModuleInstanceID) -> AsyncStream<NotebookModuleStateEvent> {
        sessions.observe(instanceID: instanceID)
    }

    func loadedFunctionInputs(for instanceID: NotebookModuleInstanceID) async -> [PlaneFunctionDownstreamInput]? {
        await sessions.loadedFunctionInputs(for: instanceID)
    }

    func embeddedSamplingSessions(for instanceID: NotebookModuleInstanceID) async -> [PlaneNotebookEmbeddedSamplingSession]? {
        await sessions.embeddedSamplingSessions(for: instanceID)
    }

    func prepareIndependentCopy(_ instance: NotebookModuleInstance, as newID: NotebookModuleInstanceID) throws -> NotebookIndependentCopyCandidate {
        throw PlaneNotebookModuleAdapterError.independentCopyUnsupported
    }

    func viewportConfiguration(for instance: NotebookModuleInstance, size: CanvasSize) throws -> PlaneViewportConfiguration {
        guard validate(instance).isEmpty else { throw PlaneNotebookModuleAdapterError.invalidConfiguration }
        return try Self.decodeViewport(instance.configuration).makeConfiguration(size: size)
    }

    func replacingViewport(_ viewport: PlaneViewportConfiguration, in instance: NotebookModuleInstance) throws -> NotebookModuleInstance {
        let configuration = try moduleConfiguration(viewport: PlaneNotebookViewportValue(configuration: viewport))
        return try NotebookModuleInstance(id: instance.id, moduleType: instance.moduleType,
            moduleVersion: instance.moduleVersion, configuration: configuration,
            displayConfiguration: instance.displayConfiguration, objectReferences: instance.objectReferences,
            resources: instance.resources, layout: instance.layout)
    }

    private static func decodeViewport(_ configuration: NotebookModuleConfiguration) throws -> PlaneNotebookViewportValue {
        guard configuration.schemaVersion == configurationSchemaVersion else {
            throw PlaneNotebookModuleAdapterError.invalidConfiguration
        }
        do { return try JSONDecoder().decode(PlaneNotebookViewportValue.self, from: configuration.jsonPayload) }
        catch { throw PlaneNotebookModuleAdapterError.invalidConfiguration }
    }

    private func terminalResult(
        _ result: NotebookModuleLoadResult,
        state: NotebookModuleRuntimeState,
        instanceID: NotebookModuleInstanceID,
        token: UUID
    ) async -> NotebookModuleLoadResult {
        await sessions.finishLoad(for: instanceID, token: token, state: state) ? result : .cancelled
    }
}

actor PlaneNotebookModuleSessions {
    private var activeLoadTokens: [NotebookModuleInstanceID: UUID] = [:]
    private var states: [NotebookModuleInstanceID: NotebookModuleRuntimeState] = [:]
    private var samplingSessions: [NotebookModuleInstanceID: [PlaneNotebookEmbeddedSamplingSession]] = [:]
    private var subscribers: [NotebookModuleInstanceID: [UUID: AsyncStream<NotebookModuleStateEvent>.Continuation]] = [:]

    nonisolated func observe(instanceID: NotebookModuleInstanceID) -> AsyncStream<NotebookModuleStateEvent> {
        let subscriptionID = UUID()
        let sessions = self
        return AsyncStream(bufferingPolicy: .bufferingNewest(8)) { continuation in
            let registration = Task { await sessions.addSubscriber(continuation, id: subscriptionID, instanceID: instanceID) }
            continuation.onTermination = { _ in
                registration.cancel()
                Task { await sessions.removeSubscriber(subscriptionID, instanceID: instanceID) }
            }
        }
    }

    func beginLoad(for instanceID: NotebookModuleInstanceID) async -> UUID {
        let token = UUID()
        activeLoadTokens[instanceID] = token
        let previousSessions = samplingSessions.removeValue(forKey: instanceID) ?? []
        setState(.loading, for: instanceID)
        for session in previousSessions { await session.stop() }
        return token
    }

    private func setState(_ state: NotebookModuleRuntimeState, for instanceID: NotebookModuleInstanceID) {
        states[instanceID] = state
        let event = NotebookModuleStateEvent(instanceID: instanceID, state: state)
        for continuation in subscribers[instanceID]?.values ?? [:].values { continuation.yield(event) }
    }

    func finishLoad(
        for instanceID: NotebookModuleInstanceID,
        token: UUID,
        state: NotebookModuleRuntimeState
    ) -> Bool {
        guard activeLoadTokens[instanceID] == token else { return false }
        activeLoadTokens.removeValue(forKey: instanceID)
        states[instanceID] = state
        let event = NotebookModuleStateEvent(instanceID: instanceID, state: state)
        for continuation in subscribers[instanceID]?.values ?? [:].values { continuation.yield(event) }
        return true
    }

    func install(
        _ values: [(EntityID, PlaneFunctionDownstreamInput)],
        for instanceID: NotebookModuleInstanceID,
        token: UUID
    ) -> Bool {
        guard activeLoadTokens[instanceID] == token else { return false }
        activeLoadTokens.removeValue(forKey: instanceID)
        samplingSessions[instanceID] = values.map { entityID, input in
            PlaneNotebookEmbeddedSamplingSession(entityID: entityID, input: input)
        }
        states[instanceID] = .loaded
        let event = NotebookModuleStateEvent(instanceID: instanceID, state: .loaded)
        for continuation in subscribers[instanceID]?.values ?? [:].values { continuation.yield(event) }
        return true
    }

    func loadedFunctionInputs(for instanceID: NotebookModuleInstanceID) -> [PlaneFunctionDownstreamInput]? {
        samplingSessions[instanceID]?.map(\.input)
    }

    func embeddedSamplingSessions(for instanceID: NotebookModuleInstanceID) -> [PlaneNotebookEmbeddedSamplingSession]? {
        samplingSessions[instanceID]
    }

    private func addSubscriber(_ continuation: AsyncStream<NotebookModuleStateEvent>.Continuation,
                               id: UUID, instanceID: NotebookModuleInstanceID) {
        subscribers[instanceID, default: [:]][id] = continuation
        if let state = states[instanceID] { continuation.yield(NotebookModuleStateEvent(instanceID: instanceID, state: state)) }
    }

    private func removeSubscriber(_ id: UUID, instanceID: NotebookModuleInstanceID) {
        subscribers[instanceID]?.removeValue(forKey: id)
        if subscribers[instanceID]?.isEmpty == true { subscribers.removeValue(forKey: instanceID) }
    }

    func release(instanceID: NotebookModuleInstanceID) async {
        activeLoadTokens.removeValue(forKey: instanceID)
        let previousSessions = samplingSessions.removeValue(forKey: instanceID) ?? []
        let state = NotebookModuleRuntimeState.released
        states[instanceID] = state
        let event = NotebookModuleStateEvent(instanceID: instanceID, state: state)
        for continuation in subscribers[instanceID]?.values ?? [:].values { continuation.yield(event) }
        for session in previousSessions { await session.stop() }
    }
}
