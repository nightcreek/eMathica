import Sampling

/// Plane-owned freshness and acceptance boundary for native PiecewiseCurve candidates.
public struct PlanePiecewiseCurveSamplingConsumer: Sendable {
    public private(set) var request: PiecewiseCurveSamplingContractRequest
    public private(set) var acceptedResult: PiecewiseCurveSamplingContractResult?

    public init(request: PiecewiseCurveSamplingContractRequest) {
        self.request = request
        self.acceptedResult = nil
    }

    public func sample(using capability: SamplingEvaluationCapability,
                       cancellation: SamplingCancellation = SamplingCancellation(),
                       strategy: CurveSamplingStrategy = .historicalBounded) throws -> PiecewiseCurveSamplingContractResult {
        try SamplingEngine(strategy: strategy).sample(request, using: capability, cancellation: cancellation)
    }

    @discardableResult
    public mutating func accept(_ result: PiecewiseCurveSamplingContractResult) -> PlaneSamplingAcceptance {
        guard result.contractRequest == request else { return .stale }
        acceptedResult = result
        return .accepted
    }

    public mutating func update(request: PiecewiseCurveSamplingContractRequest) {
        self.request = request
        acceptedResult = nil
    }
}
