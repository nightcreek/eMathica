import Foundation
import DocumentModel
import FunctionDefinitions
import MathSemantics
import Sampling

/// One latest-wins sampling generation for an accepted Plane function definition.
public struct PlaneFunctionSamplingTicket: Hashable, Sendable {
    public let generationIdentity: UUID
    public let functionDefinitionBasis: FunctionDefinitionBasis
    public let request: CurveSamplingContractRequest
    public let expectedBasis: CurveSamplingContractBasis
    /// View requirement associated with this Plane request; it is separate from the mathematical sampling basis.
    public let viewConfigurationBasis: ViewConfigurationBasis?

    fileprivate init(
        generationIdentity: UUID,
        functionDefinitionBasis: FunctionDefinitionBasis,
        request: CurveSamplingContractRequest,
        evaluatorRevision: UInt64,
        viewConfigurationBasis: ViewConfigurationBasis?
    ) {
        self.generationIdentity = generationIdentity
        self.functionDefinitionBasis = functionDefinitionBasis
        self.request = request
        expectedBasis = CurveSamplingContractBasis(request: request)
        self.viewConfigurationBasis = viewConfigurationBasis
    }
}

/// A previously accepted result and the definition revision it actually represents.
public struct PlaneAcceptedFunctionCurve: Equatable, Sendable {
    public let functionDefinitionBasis: FunctionDefinitionBasis
    public let ticket: PlaneFunctionSamplingTicket
    public let result: CurveSamplingContractResult

    public init(
        functionDefinitionBasis: FunctionDefinitionBasis,
        ticket: PlaneFunctionSamplingTicket,
        result: CurveSamplingContractResult
    ) {
        self.functionDefinitionBasis = functionDefinitionBasis
        self.ticket = ticket
        self.result = result
    }
}

/// Plane-visible state distinguishes a current result from an older presentation fallback.
public enum PlaneFunctionSamplingState: Equatable, Sendable {
    case noDefinition
    case samplingCurrentDefinition(
        ticket: PlaneFunctionSamplingTicket,
        presentationFallback: PlaneAcceptedFunctionCurve?
    )
    case acceptedCurrentResult(ticket: PlaneFunctionSamplingTicket, result: CurveSamplingContractResult)
    case acceptedCurrentPartialResult(ticket: PlaneFunctionSamplingTicket, result: CurveSamplingContractResult)
    case currentDefinitionSamplingFailure(
        functionDefinitionBasis: FunctionDefinitionBasis,
        ticket: PlaneFunctionSamplingTicket?,
        status: CurveSamplingContractExecutionStatus,
        result: CurveSamplingContractResult?,
        presentationFallback: PlaneAcceptedFunctionCurve?
    )
}

public enum PlaneFunctionSamplingAcceptance: Equatable, Sendable {
    case accepted
    case staleBasis
    case superseded
    case noCurrentDefinition
}

public enum PlaneFunctionSamplingError: Error, Equatable, Sendable {
    case mismatchedFunctionIdentity
    case mismatchedDefinitionRevision
    case staleDefinitionBasis
    case staleViewConfigurationBasis
    case resolutionDoesNotMatchHost
    case contract(CurveSamplingContractError)
    case noCurrentDefinition
}

/// Narrow PlaneFeature composition point from a completed Formula host transaction to D06.
/// Formula/FormulaUI do not depend on Sampling; unsuccessful or incomplete resolutions return
/// without changing the sampling generation.
public enum PlaneFunctionSamplingIntegration {
    /// Schedules only a newly accepted definition. The caller invokes this after the host has
    /// installed its Formula edit and refreshed layout, so authoring never waits for sampling.
    @discardableResult
    public static func submitAcceptedDefinition(
        _ resolution: PlaneFunctionProposalResolution,
        from host: PlaneFunctionDefinitionHost,
        domain: SamplingDomain,
        quality: SamplingQuality,
        budget: SamplingBudget = SamplingBudget(),
        samplingViewport: SamplingViewport? = nil,
        using capability: SamplingEvaluationCapability,
        to coordinator: PlaneLiveFunctionSamplingCoordinator
    ) async throws -> PlaneFunctionSamplingTicket? {
        guard case .definitionAccepted(_, let basis, _, _, _) = resolution else { return nil }
        guard host.functionDefinitionBasis == basis,
              let input = host.downstreamInput,
              input.functionIdentity == basis.identity,
              input.sourceRevision == basis.revision else {
            throw PlaneFunctionSamplingError.resolutionDoesNotMatchHost
        }
        return try await coordinator.acceptDefinition(
            input,
            basis: basis,
            domain: domain,
            quality: quality,
            budget: budget,
            using: capability,
            samplingViewport: samplingViewport
        )
    }

    /// Clears sampling authority only after the host has explicitly removed that same function.
    public static func removeDeletedFunction(
        basedOn basis: FunctionDefinitionBasis,
        from host: PlaneFunctionDefinitionHost,
        coordinator: PlaneLiveFunctionSamplingCoordinator
    ) async throws {
        guard host.functionDefinitionBasis == nil,
              host.candidateStatus == .functionDeleted else {
            throw PlaneFunctionSamplingError.resolutionDoesNotMatchHost
        }
        try await coordinator.removeFunction(basedOn: basis)
    }
}

/// Bounds concurrent background curve-sampling jobs across multi-curve workspaces so
/// zooming or resizing dozens of functions does not oversubscribe CPU cores.
private actor PlaneSamplingConcurrencyGate {
    static let shared = PlaneSamplingConcurrencyGate(maxConcurrent: 3)

    private let maxConcurrent: Int
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(maxConcurrent: Int) {
        self.maxConcurrent = max(1, maxConcurrent)
    }

    func acquire() async {
        if active < maxConcurrent {
            active += 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if let next = waiters.first {
            waiters.removeFirst()
            next.resume()
        } else {
            active = max(0, active - 1)
        }
    }
}

/// Plane-owned composition of accepted FunctionDefinitions with the existing D06 request/sampler.
///
/// Scheduling launches sampling on a detached task. FormulaUI and Formula interpretation remain
/// synchronous and independent; only an accepted FunctionDefinition, or a changed sampling policy,
/// creates a new generation.
public actor PlaneLiveFunctionSamplingCoordinator {
    private struct ActiveWork {
        let ticket: PlaneFunctionSamplingTicket
        var consumer: PlaneCurveSamplingConsumer
        let cancellation: SamplingCancellation
        let task: Task<(result: CurveSamplingContractResult, updatedCache: PlanePanWindowCache?), Never>
    }

    private let samplingEvaluatorIdentity = UUID()
    private let strategy: CurveSamplingStrategy
    private var currentFunction: PlaneFunctionDownstreamInput?
    private var currentDefinitionBasis: FunctionDefinitionBasis?
    private var currentDomain: SamplingDomain?
    private var currentQuality: SamplingQuality?
    private var currentBudget: SamplingBudget?
    private var currentSamplingViewport: SamplingViewport?
    private var currentCapability: SamplingEvaluationCapability?
    private var currentViewConfigurationBasis: ViewConfigurationBasis?
    private var activeWork: ActiveWork?
    private var currentTicket: PlaneFunctionSamplingTicket?
    private var lastAcceptedCurve: PlaneAcceptedFunctionCurve?
    private var panWindowCache: PlanePanWindowCache?

    public private(set) var state: PlaneFunctionSamplingState = .noDefinition
    public private(set) var supersededCompletionCount = 0

    public init(strategy: CurveSamplingStrategy = .historicalBounded) {
        self.strategy = strategy
    }

    /// Accepts a new committed definition and immediately starts its preview sampling generation.
    @discardableResult
    public func acceptDefinition(
        _ input: PlaneFunctionDownstreamInput,
        basis: FunctionDefinitionBasis,
        domain: SamplingDomain,
        quality: SamplingQuality,
        budget: SamplingBudget = SamplingBudget(),
        using capability: SamplingEvaluationCapability,
        viewConfigurationBasis: ViewConfigurationBasis? = nil,
        samplingViewport: SamplingViewport? = nil
    ) throws -> PlaneFunctionSamplingTicket {
        guard input.functionIdentity == basis.identity else {
            throw PlaneFunctionSamplingError.mismatchedFunctionIdentity
        }
        guard input.sourceRevision == basis.revision else {
            throw PlaneFunctionSamplingError.mismatchedDefinitionRevision
        }
        if let currentDefinitionBasis,
           currentDefinitionBasis.identity == basis.identity,
           basis.revision < currentDefinitionBasis.revision {
            throw PlaneFunctionSamplingError.staleDefinitionBasis
        }
        if currentDefinitionBasis == basis,
           let currentFunction,
           (currentFunction.definition != input.definition
            || currentFunction.parameter != input.parameter
            || currentFunction.domainCondition != input.domainCondition) {
            throw PlaneFunctionSamplingError.staleDefinitionBasis
        }

        try validateViewBasis(viewConfigurationBasis)
        currentFunction = input
        currentDefinitionBasis = basis
        currentDomain = domain
        currentQuality = quality
        currentBudget = budget
        currentSamplingViewport = samplingViewport
        currentCapability = capability
        if let viewConfigurationBasis { currentViewConfigurationBasis = viewConfigurationBasis }
        return try startLatestGeneration()
    }

    /// Reissues a request for the current accepted definition after domain, quality, budget,
    /// or evaluator capability changes. FunctionDefinition revision stays unchanged.
    @discardableResult
    public func updateSamplingPolicy(
        domain: SamplingDomain,
        quality: SamplingQuality,
        budget: SamplingBudget,
        using capability: SamplingEvaluationCapability,
        viewConfigurationBasis: ViewConfigurationBasis? = nil,
        samplingViewport: SamplingViewport? = nil
    ) throws -> PlaneFunctionSamplingTicket {
        guard currentFunction != nil, currentDefinitionBasis != nil else {
            throw PlaneFunctionSamplingError.noCurrentDefinition
        }
        try validateViewBasis(viewConfigurationBasis)
        currentDomain = domain
        currentQuality = quality
        currentBudget = budget
        currentSamplingViewport = samplingViewport
        currentCapability = capability
        if let viewConfigurationBasis { currentViewConfigurationBasis = viewConfigurationBasis }
        return try startLatestGeneration()
    }

    /// Removes graph authority and invalidates every outstanding result from that definition.
    public func removeFunction(basedOn basis: FunctionDefinitionBasis) throws {
        guard currentDefinitionBasis == basis else {
            throw PlaneFunctionSamplingError.staleDefinitionBasis
        }
        supersedeActiveWork()
        currentFunction = nil
        currentDefinitionBasis = nil
        currentDomain = nil
        currentQuality = nil
        currentBudget = nil
        currentSamplingViewport = nil
        currentCapability = nil
        currentViewConfigurationBasis = nil
        currentTicket = nil
        lastAcceptedCurve = nil
        panWindowCache = nil
        state = .noDefinition
    }

    /// Waits for the matching generation to settle; superseded tickets return the latest state.
    /// This is a host/test observation API and is not required on the authoring path.
    public func waitUntilSettled(for ticket: PlaneFunctionSamplingTicket) async -> PlaneFunctionSamplingState {
        guard currentTicket == ticket, let activeWork, activeWork.ticket == ticket else { return state }
        let output = await activeWork.task.value
        _ = accept(output.result, updatedCache: output.updatedCache, for: ticket)
        return state
    }

    /// Cooperatively stops the currently owned producer before the Plane host releases resources.
    public func cancelActiveSampling() async {
        guard let work = activeWork else { return }
        work.cancellation.cancel()
        work.task.cancel()
        _ = await work.task.value
        guard activeWork?.ticket == work.ticket else { return }
        activeWork = nil
        if currentTicket == work.ticket {
            state = .currentDefinitionSamplingFailure(
                functionDefinitionBasis: work.ticket.functionDefinitionBasis,
                ticket: work.ticket,
                status: .cancelled,
                result: nil,
                presentationFallback: lastAcceptedCurve
            )
        }
    }

    /// Applies the same full-basis gate used by the asynchronous worker to an arriving result.
    @discardableResult
    public func accept(
        _ result: CurveSamplingContractResult,
        for ticket: PlaneFunctionSamplingTicket
    ) -> PlaneFunctionSamplingAcceptance {
        accept(result, updatedCache: nil, for: ticket)
    }

    @discardableResult
    private func accept(
        _ result: CurveSamplingContractResult,
        updatedCache: PlanePanWindowCache?,
        for ticket: PlaneFunctionSamplingTicket
    ) -> PlaneFunctionSamplingAcceptance {
        guard currentDefinitionBasis != nil else { return .noCurrentDefinition }
        guard currentTicket == ticket else { return .superseded }
        guard result.basis == ticket.expectedBasis else { return .staleBasis }
        guard var work = activeWork, work.ticket == ticket else {
            // The worker may already have installed the exact same immutable result.
            if case .acceptedCurrentResult(_, let accepted) = state, accepted == result { return .accepted }
            if case .acceptedCurrentPartialResult(_, let accepted) = state, accepted == result { return .accepted }
            return .superseded
        }
        guard case .accepted = try? work.consumer.accept(result) else { return .staleBasis }

        activeWork = nil
        switch result.status {
        case .completed:
            lastAcceptedCurve = PlaneAcceptedFunctionCurve(
                functionDefinitionBasis: ticket.functionDefinitionBasis,
                ticket: ticket,
                result: result
            )
            panWindowCache = updatedCache ?? PlanePanWindowCache(from: result)
            state = .acceptedCurrentResult(ticket: ticket, result: result)
        case .partial:
            lastAcceptedCurve = PlaneAcceptedFunctionCurve(
                functionDefinitionBasis: ticket.functionDefinitionBasis,
                ticket: ticket,
                result: result
            )
            state = .acceptedCurrentPartialResult(ticket: ticket, result: result)
        case .budgetExceeded where !result.candidateSegments.isEmpty:
            lastAcceptedCurve = PlaneAcceptedFunctionCurve(
                functionDefinitionBasis: ticket.functionDefinitionBasis,
                ticket: ticket,
                result: result
            )
            state = .acceptedCurrentPartialResult(ticket: ticket, result: result)
        case .budgetExceeded, .cancelled, .unsupported, .evaluationFailure:
            state = .currentDefinitionSamplingFailure(
                functionDefinitionBasis: ticket.functionDefinitionBasis,
                ticket: ticket,
                status: result.status,
                result: result,
                presentationFallback: lastAcceptedCurve
            )
        }
        return .accepted
    }

    private func startLatestGeneration() throws -> PlaneFunctionSamplingTicket {
        guard let input = currentFunction,
              let definitionBasis = currentDefinitionBasis,
              let domain = currentDomain,
              let quality = currentQuality,
              let budget = currentBudget,
              let capability = currentCapability else {
            throw PlaneFunctionSamplingError.noCurrentDefinition
        }

        let consumer = PlaneCurveSamplingConsumer(
            definition: input.definition,
            independentVariable: input.parameter,
            domain: domain,
            domainCondition: samplingDomainCondition(for: input),
            quality: quality,
            budget: budget,
            sourceIdentity: input.functionIdentity.rawValue,
            sourceRevision: input.sourceRevision,
            evaluator: (try! SamplingEvaluatorBasis(identity: samplingEvaluatorIdentity, revision: capability.revision, method: capability.method)),
            viewport: currentSamplingViewport
        )
        let request: CurveSamplingContractRequest
        do {
            request = try consumer.request()
        } catch {
            let fallback = lastAcceptedCurve
            supersedeActiveWork()
            currentTicket = nil
            let contractError = error as? CurveSamplingContractError ?? .invalidTargets
            state = .currentDefinitionSamplingFailure(
                functionDefinitionBasis: definitionBasis,
                ticket: nil,
                status: contractError == .invalidBudget ? .budgetExceeded("invalidBudget") : .unsupported(String(describing: contractError)),
                result: nil,
                presentationFallback: fallback
            )
            throw PlaneFunctionSamplingError.contract(contractError)
        }
        let fallback = lastAcceptedCurve
        supersedeActiveWork()
        let ticket = PlaneFunctionSamplingTicket(
            generationIdentity: UUID(),
            functionDefinitionBasis: definitionBasis,
            request: request,
            evaluatorRevision: capability.revision,
            viewConfigurationBasis: currentViewConfigurationBasis
        )
        let cancellation = SamplingCancellation()
        let sampler = SamplingEngine(strategy: strategy)
        // The incremental cache does not include strategy identity. Historical
        // non-implicit requests resample from scratch to avoid mixing producers.
        let useIncremental: Bool
        if case .implicit = request.definition { useIncremental = true }
        else { useIncremental = strategy == .experimentalCurrentV2 }
        let sameEvaluator = fallback?.ticket.request.evaluator == request.evaluator
        let activeCache = (sameEvaluator && fallback?.functionDefinitionBasis == definitionBasis) ? panWindowCache : nil
        let previousResult = (sameEvaluator && fallback?.functionDefinitionBasis == definitionBasis) ? fallback?.result : nil
        let task = Task.detached(priority: .userInitiated) { () -> (result: CurveSamplingContractResult, updatedCache: PlanePanWindowCache?) in
            await PlaneSamplingConcurrencyGate.shared.acquire()
            defer { Task { await PlaneSamplingConcurrencyGate.shared.release() } }
            if useIncremental, let activeCache,
               let incremental = PlaneCurveIncrementalSampler.tryPanIncremental(
                cache: activeCache,
                targetRequest: request,
                using: capability,
                cancellation: cancellation
               ) {
                return (incremental.result, incremental.updatedCache)
            }
            if useIncremental, let activeCache,
               let zoomIncremental = PlaneCurveIncrementalSampler.tryZoomIncremental(
                cache: activeCache,
                targetRequest: request,
                using: capability,
                cancellation: cancellation
               ) {
                return (zoomIncremental.result, zoomIncremental.updatedCache)
            }
            if useIncremental, let previousResult,
               let cache = PlanePanWindowCache(from: previousResult),
               let incremental = PlaneCurveIncrementalSampler.tryPanIncremental(
                cache: cache,
                targetRequest: request,
                using: capability,
                cancellation: cancellation
               ) {
                return (incremental.result, incremental.updatedCache)
            }
            let result = try! sampler.sample(request, using: capability, cancellation: cancellation)
            return (result, PlanePanWindowCache(from: result))
        }
        activeWork = ActiveWork(ticket: ticket, consumer: consumer, cancellation: cancellation, task: task)
        currentTicket = ticket
        state = .samplingCurrentDefinition(ticket: ticket, presentationFallback: fallback)
        Task.detached { [weak self] in
            let output = await task.value
            await self?.finish(output.result, updatedCache: output.updatedCache, for: ticket)
        }
        return ticket
    }

    /// Under Plane's real-valued function convention, `x^x` is graphed on its
    /// continuous real domain `x > 0`. Keeping this domain explicit lets Sampling
    /// distinguish excluded inputs from unresolved evaluator semantics at `0^0`.
    private func samplingDomainCondition(for input: PlaneFunctionDownstreamInput) -> Condition? {
        guard case .explicit(let expression) = input.definition,
              case .binary(.power, .symbol(let base), .symbol(let exponent)) = expression,
              base == input.parameter,
              exponent == input.parameter else { return input.domainCondition }
        let zero = Expr.number(try! ExactNumber(numerator: 0))
        let positiveBase = Condition.comparison(.greaterThan, .symbol(input.parameter), zero)
        if let existing = input.domainCondition { return .allOf([existing, positiveBase]) }
        return positiveBase
    }

    private func finish(
        _ result: CurveSamplingContractResult,
        updatedCache: PlanePanWindowCache?,
        for ticket: PlaneFunctionSamplingTicket
    ) {
        let acceptance = accept(result, updatedCache: updatedCache, for: ticket)
        if acceptance == .superseded || acceptance == .noCurrentDefinition {
            supersededCompletionCount += 1
        }
    }

    private func supersedeActiveWork() {
        guard let work = activeWork else { return }
        work.cancellation.cancel()
        work.task.cancel()
        activeWork = nil
    }

    private func validateViewBasis(_ proposed: ViewConfigurationBasis?) throws {
        guard let proposed, let current = currentViewConfigurationBasis,
              proposed.viewIdentity == current.viewIdentity,
              proposed.revision < current.revision else { return }
        throw PlaneFunctionSamplingError.staleViewConfigurationBasis
    }

    private static func failureStatus(for error: CurveSamplingContractError) -> CurveSamplingContractExecutionStatus {
        .unsupported(String(describing: error))
    }
}
