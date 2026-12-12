import Foundation

/// The stable Sampling entry point for bounded explicit, parametric, polar, and piecewise curves.
///
/// The engine returns immutable candidates. Consumers retain responsibility for freshness and
/// acceptance. Its connection evidence describes finite numerical observations, not a proof of
/// continuity or topology.
public struct SamplingEngine: Sendable {
    private let implementation = AdaptiveCurveSampler()

    public init() {}

    /// Samples one immutable curve request with the supplied evaluation and cancellation controls.
    public func sample(
        _ request: CurveSamplingRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation = SamplingCancellation()
    ) -> CurveSamplingResult {
        sampleWithFallback(request, using: capability, cancellation: cancellation, producerBranchID: nil)
    }

    /// Samples a scalar request with bounded budget recovery and uniform fallback.
    ///
    /// Kept as a descriptive alias for callers that want to make recovery policy explicit.
    public func sampleWithBoundedUniformFallback(
        _ request: CurveSamplingRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation = SamplingCancellation()
    ) -> CurveSamplingResult {
        sampleWithFallback(request, using: capability, cancellation: cancellation, producerBranchID: nil)
    }

    private func sampleWithFallback(
        _ request: CurveSamplingRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation,
        producerBranchID: CurveSamplingBranchID?
    ) -> CurveSamplingResult {
        if case .implicit = request.definition {
            return ImplicitCurveSampler.sample(request, using: capability, cancellation: cancellation)
        }
        let initial = implementation.sample(request, using: capability, cancellation: cancellation,
                                            producerBranchID: producerBranchID)
        guard !cancellation.isCancelled, request.budget.maximumSubdivisions > 0,
              isRecoverableBudgetStop(initial.result.status) else {
            return initial.result
        }

        var latest = initial
        let bestGeometry = initial
        // Retry in bounded geometric steps. Work is resumed from the producer continuation,
        // so each step adds budget without discarding already evaluated intervals.
        for factor in [2, 4, 8, 16] {
            guard let continuation = latest.continuation,
                  let expandedRequest = expandedRequest(request, factor: factor) else { break }
            latest = implementation.sample(expandedRequest, using: capability,
                cancellation: cancellation, continuation: continuation,
                producerBranchID: producerBranchID)
            if cancellation.isCancelled || !isRecoverableBudgetStop(latest.result.status) {
                return rebase(latest.result, to: request)
            }
            // Until the adaptive producer completes, keep its first partial geometry as the
            // primary result. A larger continuation can expose unresolved high-error cells;
            // those are handled by the separate recoverySegments candidate channel below.
        }

        guard !cancellation.isCancelled,
              let exhaustedLimit = fallbackLimit(for: latest.result.status),
              let adaptiveRequest = expandedRequest(request, factor: 16),
              let maximumBudget = fallbackBudget(for: request, adaptiveBudget: adaptiveRequest.budget) else {
            return rebase(latest.result, to: request)
        }
        let remainingEvaluations = max(0, maximumBudget.maximumEvaluations - latest.result.evaluationCount)
        if let fallback = BoundedUniformCurveFallback.sample(
            request,
            using: capability,
            cancellation: cancellation,
            exhaustedLimit: exhaustedLimit,
            maximumEvaluations: remainingEvaluations,
            existingEvaluations: latest.result.evaluationCount,
            existingRefinements: latest.result.refinementCount,
            diagnostics: latest.result.diagnostics,
            nativeProducerTrace: bestGeometry.result.nativeProducerTrace,
            effectiveBudget: maximumBudget,
            existingSegments: bestGeometry.result.segments
        ) {
            return fallback
        }
        return rebase(latest.result, to: request, segments: bestGeometry.result.segments)
    }

    private func isRecoverableBudgetStop(_ status: CurveSamplingStatus) -> Bool {
        switch status {
        case .budgetExceeded, .partial(.maximumSubdivisionDepth): return true
        default: return false
        }
    }

    private func fallbackLimit(for status: CurveSamplingStatus) -> SamplingBudgetLimit? {
        switch status {
        case .budgetExceeded(let limit): return limit
        case .partial(.maximumSubdivisionDepth): return .maximumSubdivisions
        default: return nil
        }
    }

    private func expandedRequest(_ request: CurveSamplingRequest, factor: Int) -> CurveSamplingRequest? {
        func scaled(_ value: Int, by factor: Int, cap: Int) -> Int {
            let (product, overflow) = value.multipliedReportingOverflow(by: factor)
            return min(cap, max(value, overflow ? cap : product))
        }
        let budget = request.budget
        let expandedBudget = SamplingBudget(
            maximumInitialSamples: budget.maximumInitialSamples,
            maximumSubdivisions: scaled(budget.maximumSubdivisions, by: factor, cap: 32_768),
            maximumEvaluations: scaled(budget.maximumEvaluations, by: factor, cap: 32_768),
            maximumSubdivisionDepth: min(28, max(budget.maximumSubdivisionDepth,
                budget.maximumSubdivisionDepth + factor))
        )
        return try? CurveSamplingRequest(
            sourceBasis: request.sourceBasis,
            definition: request.definition,
            independentVariable: request.independentVariable,
            domain: request.domain,
            domainCondition: request.domainCondition,
            quality: request.quality,
            budget: expandedBudget,
            viewport: request.viewport
        )
    }

    private func fallbackBudget(
        for request: CurveSamplingRequest,
        adaptiveBudget: SamplingBudget
    ) -> SamplingBudget? {
        let (scaledReserve, reserveOverflow) = request.budget.maximumEvaluations.multipliedReportingOverflow(by: 8)
        let extraReserve = max(8_192, reserveOverflow ? 65_536 : scaledReserve)
        let (sum, overflow) = adaptiveBudget.maximumEvaluations.addingReportingOverflow(extraReserve)
        let evaluationLimit = min(65_536, max(adaptiveBudget.maximumEvaluations, overflow ? 65_536 : sum))
        return SamplingBudget(
            maximumInitialSamples: adaptiveBudget.maximumInitialSamples,
            maximumSubdivisions: adaptiveBudget.maximumSubdivisions,
            maximumEvaluations: evaluationLimit,
            maximumSubdivisionDepth: adaptiveBudget.maximumSubdivisionDepth
        )
    }

    /// Samples every piecewise branch under the request's aggregate budget.
    public func sample(
        _ request: PiecewiseCurveSamplingRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation = SamplingCancellation()
    ) -> PiecewiseCurveSamplingResult {
        implementation.sample(request, using: capability, cancellation: cancellation)
    }

    /// Runs the same adaptive producer as the legacy entry point and includes its native
    /// interval/point decision trace in the contract result.
    public func sample(
        _ request: CurveSamplingContractRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation = SamplingCancellation()
    ) throws -> CurveSamplingContractResult {
        guard request.evaluator.revision == capability.revision,
              request.evaluator.method == capability.method else {
            throw CurveSamplingContractError.invalidEvaluatorBasis
        }
        let branchID = CurveSamplingBranchID(rawValue: request.sourceBasis.sourceIdentity)
        let produced = sampleWithFallback(request.executionRequest, using: capability,
            cancellation: cancellation, producerBranchID: branchID)
        return try contractResult(produced, request: request, branchID: branchID)
    }

    /// Descriptive contract adapter alias for bounded budget recovery and fallback.
    public func sampleWithBoundedUniformFallback(
        _ request: CurveSamplingContractRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation = SamplingCancellation()
    ) throws -> CurveSamplingContractResult {
        guard request.evaluator.revision == capability.revision,
              request.evaluator.method == capability.method else {
            throw CurveSamplingContractError.invalidEvaluatorBasis
        }
        let branchID = CurveSamplingBranchID(rawValue: request.sourceBasis.sourceIdentity)
        let produced = sampleWithFallback(
            request.executionRequest, using: capability, cancellation: cancellation,
            producerBranchID: branchID
        )
        return try contractResult(produced, request: request, branchID: branchID)
    }

    private func contractResult(
        _ produced: CurveSamplingResult,
        request: CurveSamplingContractRequest,
        branchID: CurveSamplingBranchID
    ) throws -> CurveSamplingContractResult {
        let (coverage, evidence) = try CurveSamplingNativeProducerAdapter.map(
            produced, request: request, branchID: branchID
        )
        let assessments = request.targets.map {
            CurveSamplingQualityEvaluator.assess(target: $0, evidence: evidence, coverage: coverage)
        }
        return CurveSamplingContractResult(
            contractRequest: request, legacyResult: produced, coverage: coverage,
            evidence: evidence, assessments: assessments,
            outcome: CurveSamplingLegacyAdapter.mapOutcome(produced.status),
            mappingFidelity: .nativeProducer
        )
    }

    /// Executes each piecewise branch through the existing aggregate scheduler while preserving
    /// caller branch IDs in the producer trace, including duplicate branches that share work.
    public func sample(
        _ request: PiecewiseCurveSamplingContractRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation = SamplingCancellation()
    ) throws -> PiecewiseCurveSamplingContractResult {
        guard request.evaluator.revision == capability.revision,
              request.evaluator.method == capability.method else {
            throw CurveSamplingContractError.invalidEvaluatorBasis
        }
        let produced = implementation.sample(
            request.executionRequest, using: capability, cancellation: cancellation,
            producerBranchIDs: request.branches.map(\.id)
        )
        let (coverage, evidence) = try CurveSamplingNativeProducerAdapter.map(produced, request: request)
        let assessments = request.targets.map {
            CurveSamplingQualityEvaluator.assess(target: $0, evidence: evidence, coverage: coverage)
        }
        let nativeResults = Dictionary(uniqueKeysWithValues:
            (produced.nativeProducerBranchResults ?? []).map { ($0.branchID, $0.result) })
        let branchResults = request.branches.map { branch in
            PiecewiseCurveSamplingContractBranchResult(
                id: branch.id, result: nativeResults[branch.id] ?? nil,
                evaluator: request.evaluator
            )
        }
        return PiecewiseCurveSamplingContractResult(
            contractRequest: request, legacyResult: produced, branchResults: branchResults,
            coverage: coverage,
            evidence: evidence, assessments: assessments,
            outcome: CurveSamplingLegacyAdapter.mapOutcome(produced.status),
            mappingFidelity: .nativeProducer
        )
    }

    private func rebase(
        _ result: CurveSamplingResult,
        to request: CurveSamplingRequest,
        segments: [CurveSegment]? = nil
    ) -> CurveSamplingResult {
        let provenance = SamplingProvenance(
            algorithmIdentifier: result.provenance.algorithmIdentifier,
            algorithmVersion: result.provenance.algorithmVersion &+ 1,
            evaluatorRevision: result.provenance.evaluatorRevision,
            evaluatorMethod: result.provenance.evaluatorMethod,
            quality: result.provenance.quality,
            connectionEvidence: result.provenance.connectionEvidence,
            conditionEvidence: result.provenance.conditionEvidence
        )
        return CurveSamplingResult(
            basis: request.basis(evaluatorRevision: result.basis.evaluatorRevision),
            status: result.status,
            segments: segments ?? result.segments,
            recoverySegments: result.recoverySegments,
            diagnostics: result.diagnostics,
            evaluationCount: result.evaluationCount,
            refinementCount: result.refinementCount,
            maximumObservedMidpointDeviation: result.maximumObservedMidpointDeviation,
            provenance: provenance,
            nativeProducerTrace: result.nativeProducerTrace,
            effectiveBudget: result.effectiveBudget
        )
    }
}
