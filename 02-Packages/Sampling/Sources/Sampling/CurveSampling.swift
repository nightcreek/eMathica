import Foundation
import MathSemantics

/// A finite closed interval used as the requested independent-variable domain.
public struct SamplingDomain: Hashable, Sendable {
    public let lowerBound: Double
    public let upperBound: Double

    public init(lowerBound: Double, upperBound: Double) throws {
        guard lowerBound.isFinite, upperBound.isFinite, lowerBound < upperBound,
              (upperBound - lowerBound).isFinite else {
            throw SamplingRequestError.invalidDomain
        }
        self.lowerBound = lowerBound
        self.upperBound = upperBound
    }
}

/// A view-dependent error coordinate system. It contains no Canvas or platform UI types.
public struct SamplingViewport: Hashable, Sendable {
    public let xRange: SamplingDomain
    public let yRange: SamplingDomain
    public let pixelWidth: Double
    public let pixelHeight: Double

    public init(xRange: SamplingDomain, yRange: SamplingDomain, pixelWidth: Double, pixelHeight: Double) throws {
        guard pixelWidth.isFinite, pixelHeight.isFinite, pixelWidth > 0, pixelHeight > 0 else {
            throw SamplingRequestError.invalidViewport
        }
        self.xRange = xRange
        self.yRange = yRange
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }

    func chordDeviation(from left: CurveSample, through probe: CurveSample, to right: CurveSample, fraction: Double) -> Double? {
        let xSpan = xRange.upperBound - xRange.lowerBound
        let ySpan = yRange.upperBound - yRange.lowerBound
        let leftPoint = (
            x: (left.x - xRange.lowerBound) / xSpan * pixelWidth,
            y: (yRange.upperBound - left.y) / ySpan * pixelHeight
        )
        let probePoint = (
            x: (probe.x - xRange.lowerBound) / xSpan * pixelWidth,
            y: (yRange.upperBound - probe.y) / ySpan * pixelHeight
        )
        let rightPoint = (
            x: (right.x - xRange.lowerBound) / xSpan * pixelWidth,
            y: (yRange.upperBound - right.y) / ySpan * pixelHeight
        )
        let dx = probePoint.x - (leftPoint.x * (1 - fraction) + rightPoint.x * fraction)
        let dy = probePoint.y - (leftPoint.y * (1 - fraction) + rightPoint.y * fraction)
        let deviation = hypot(dx, dy)
        return deviation.isFinite ? deviation : nil
    }
}

/// The typed curve parameterization sampled by the numerical algorithm.
public enum CurveSamplingDefinition: Hashable, Sendable {
    case explicit(Expr)
    case parametric(x: Expr, y: Expr)
    /// The parameter is the polar angle in radians; coordinates are derived as `(r cos θ, r sin θ)`.
    case polar(radius: Expr)
    /// An implicit curve `F(x, y) = 0` where `independentVariable` is `x` and `secondaryVariable` is `y`.
    case implicit(Expr, secondaryVariable: Symbol)

    public var expressions: [Expr] {
        switch self {
        case .explicit(let expression): [expression]
        case .parametric(let x, let y): [x, y]
        case .polar(let radius): [radius]
        case .implicit(let expression, _): [expression]
        }
    }

    /// Number of distinct scalar expressions evaluated per parameter by the sampler.
    /// Identical parametric coordinates share one evaluation at each sampled parameter.
    var uniqueExpressionCount: Int {
        switch self {
        case .explicit, .polar, .implicit: 1
        case .parametric(let x, let y): x == y ? 1 : 2
        }
    }

    public var primaryExpression: Expr { expressions[0] }
}

/// Opaque caller-owned identity and revision for the Formula/Plane source of one request.
public struct SamplingSourceBasis: Hashable, Sendable {
    public let sourceIdentity: UUID
    public let revision: UInt64

    public init(sourceIdentity: UUID, revision: UInt64) {
        self.sourceIdentity = sourceIdentity
        self.revision = revision
    }
}

/// A consumer-selected approximation target for an explicit real curve.
public enum SamplingQuality: String, Hashable, Sendable {
    case interactivePreview
    case standard
    case highQuality

    var initialSampleCount: Int {
        switch self {
        case .interactivePreview: 9
        case .standard: 13
        case .highQuality: 17
        }
    }

    public var maximumMidpointDeviation: Double {
        switch self {
        case .interactivePreview: 0.45
        case .standard: 0.12
        case .highQuality: 0.025
        }
    }

    public var maximumPixelDeviation: Double {
        switch self {
        case .interactivePreview: 1.5
        case .standard: 0.6
        case .highQuality: 0.2
        }
    }
}

/// Resource limits for initial coverage, adaptive work, and evaluator calls.
public struct SamplingBudget: Hashable, Sendable {
    public let maximumInitialSamples: Int
    public let maximumSubdivisions: Int
    public let maximumEvaluations: Int
    public let maximumSubdivisionDepth: Int

    public init(
        maximumInitialSamples: Int = 33,
        maximumSubdivisions: Int = 2_000,
        maximumEvaluations: Int = 4_096,
        maximumSubdivisionDepth: Int = 12
    ) {
        self.maximumInitialSamples = maximumInitialSamples
        self.maximumSubdivisions = maximumSubdivisions
        self.maximumEvaluations = maximumEvaluations
        self.maximumSubdivisionDepth = maximumSubdivisionDepth
    }
}

/// A fixed, single-variable expression sampling task.
public struct CurveSamplingRequest: Hashable, Sendable {
    public let sourceBasis: SamplingSourceBasis
    public let definition: CurveSamplingDefinition
    public let independentVariable: Symbol
    public let domain: SamplingDomain
    /// Function input-domain restriction. This is part of the immutable request basis.
    public let domainCondition: Condition?
    public let quality: SamplingQuality
    public let budget: SamplingBudget
    public let viewport: SamplingViewport?

    /// Compatibility accessor for the first expression in the sampling definition.
    public var expression: Expr { definition.primaryExpression }

    public init(
        sourceBasis: SamplingSourceBasis,
        expression: Expr,
        independentVariable: Symbol,
        domain: SamplingDomain,
        domainCondition: Condition?,
        quality: SamplingQuality,
        budget: SamplingBudget = SamplingBudget(),
        viewport: SamplingViewport? = nil
    ) throws {
        try self.init(
            sourceBasis: sourceBasis,
            definition: .explicit(expression),
            independentVariable: independentVariable,
            domain: domain,
            domainCondition: domainCondition,
            quality: quality,
            budget: budget,
            viewport: viewport
        )
    }

    public init(
        sourceBasis: SamplingSourceBasis,
        definition: CurveSamplingDefinition,
        independentVariable: Symbol,
        domain: SamplingDomain,
        domainCondition: Condition?,
        quality: SamplingQuality,
        budget: SamplingBudget = SamplingBudget(),
        viewport: SamplingViewport? = nil
    ) throws {
        let (evaluationsPerPoint, countOverflow) = definition.uniqueExpressionCount.addingReportingOverflow(domainCondition == nil ? 0 : 1)
        let (initialEvaluations, overflow) = quality.initialSampleCount.multipliedReportingOverflow(by: evaluationsPerPoint)
        guard !overflow,
              !countOverflow,
              quality.initialSampleCount <= budget.maximumInitialSamples,
              initialEvaluations <= budget.maximumEvaluations,
              budget.maximumSubdivisions >= 0,
              budget.maximumSubdivisionDepth >= 0,
              budget.maximumEvaluations >= 0,
              budget.maximumInitialSamples >= 0 else {
            throw SamplingRequestError.initialCoverageExceedsBudget
        }
        self.sourceBasis = sourceBasis
        self.definition = definition
        self.independentVariable = independentVariable
        self.domain = domain
        self.domainCondition = domainCondition
        self.quality = quality
        self.budget = budget
        self.viewport = viewport
    }

    /// Binds this task to its evaluator configuration for stale-result checks.
    public func basis(evaluatorRevision: UInt64) -> CurveSamplingBasis {
        CurveSamplingBasis(request: self, evaluatorRevision: evaluatorRevision)
    }
}

/// One independently defined branch of a piecewise curve, sampled only on its own closed domain.
public struct PiecewiseCurveBranch: Hashable, Sendable {
    public let definition: CurveSamplingDefinition
    public let independentVariable: Symbol
    public let domain: SamplingDomain
    public let domainCondition: Condition?

    public init(
        definition: CurveSamplingDefinition,
        independentVariable: Symbol,
        domain: SamplingDomain,
        domainCondition: Condition?
    ) {
        self.definition = definition
        self.independentVariable = independentVariable
        self.domain = domain
        self.domainCondition = domainCondition
    }
}

/// A finite piecewise curve. Branches are never joined by the sampling engine.
public struct PiecewiseCurveSamplingRequest: Hashable, Sendable {
    public let sourceBasis: SamplingSourceBasis
    public let branches: [PiecewiseCurveBranch]
    public let quality: SamplingQuality
    public let budget: SamplingBudget
    public let viewport: SamplingViewport?

    public init(
        sourceBasis: SamplingSourceBasis,
        branches: [PiecewiseCurveBranch],
        quality: SamplingQuality,
        budget: SamplingBudget = SamplingBudget(),
        viewport: SamplingViewport? = nil
    ) throws {
        guard !branches.isEmpty else { throw SamplingRequestError.emptyPiecewiseCurve }
        guard branches.allSatisfy({ $0.definition.expressions.count > 0 }) else {
            throw SamplingRequestError.emptyPiecewiseCurve
        }
        // Exact duplicate branches share one sampling session, so request
        // construction reserves initial work per unique semantic task.
        let initialEvaluations = Set(branches).reduce(into: 0) { total, branch in
            let (evaluationsPerPoint, countOverflow) = branch.definition.uniqueExpressionCount.addingReportingOverflow(branch.domainCondition == nil ? 0 : 1)
            let (branchCost, overflow) = quality.initialSampleCount.multipliedReportingOverflow(by: evaluationsPerPoint)
            let (next, additionOverflow) = total.addingReportingOverflow(branchCost)
            if countOverflow || overflow || additionOverflow { total = Int.max } else { total = next }
        }
        guard quality.initialSampleCount <= budget.maximumInitialSamples,
              initialEvaluations <= budget.maximumEvaluations,
              budget.maximumSubdivisions >= 0,
              budget.maximumEvaluations >= 0,
              budget.maximumSubdivisionDepth >= 0 else {
            throw SamplingRequestError.initialCoverageExceedsBudget
        }
        self.sourceBasis = sourceBasis
        self.branches = branches
        self.quality = quality
        self.budget = budget
        self.viewport = viewport
    }

    public func basis(evaluatorRevision: UInt64) -> PiecewiseCurveSamplingBasis {
        PiecewiseCurveSamplingBasis(request: self, evaluatorRevision: evaluatorRevision)
    }
}

public struct PiecewiseCurveSamplingBasis: Hashable, Sendable {
    public let request: PiecewiseCurveSamplingRequest
    public let evaluatorRevision: UInt64

    public init(request: PiecewiseCurveSamplingRequest, evaluatorRevision: UInt64) {
        self.request = request
        self.evaluatorRevision = evaluatorRevision
    }
}

public struct PiecewiseCurveSamplingResult: Equatable, Sendable {
    public let basis: PiecewiseCurveSamplingBasis
    public let status: CurveSamplingStatus
    public let branchResults: [CurveSamplingResult]
    public let diagnostics: [SamplingDiagnostic]
    public let evaluationCount: Int
    public let refinementCount: Int
    let nativeProducerBranchResults: [CurveSamplingProducerBranchResult]?

    public var segments: [CurveSegment] { branchResults.flatMap(\.segments) }

    public init(
        basis: PiecewiseCurveSamplingBasis,
        status: CurveSamplingStatus,
        branchResults: [CurveSamplingResult],
        diagnostics: [SamplingDiagnostic],
        evaluationCount: Int,
        refinementCount: Int
    ) {
        self.basis = basis
        self.status = status
        self.branchResults = branchResults
        self.diagnostics = diagnostics
        self.evaluationCount = evaluationCount
        self.refinementCount = refinementCount
        self.nativeProducerBranchResults = nil
    }

    init(
        basis: PiecewiseCurveSamplingBasis,
        status: CurveSamplingStatus,
        branchResults: [CurveSamplingResult],
        diagnostics: [SamplingDiagnostic],
        evaluationCount: Int,
        refinementCount: Int,
        nativeProducerBranchResults: [CurveSamplingProducerBranchResult]?
    ) {
        self.basis = basis
        self.status = status
        self.branchResults = branchResults
        self.diagnostics = diagnostics
        self.evaluationCount = evaluationCount
        self.refinementCount = refinementCount
        self.nativeProducerBranchResults = nativeProducerBranchResults
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.basis == rhs.basis
            && lhs.status == rhs.status
            && lhs.branchResults == rhs.branchResults
            && lhs.diagnostics == rhs.diagnostics
            && lhs.evaluationCount == rhs.evaluationCount
            && lhs.refinementCount == rhs.refinementCount
    }
}

struct CurveSamplingProducerBranchResult: Equatable, Sendable {
    let branchID: CurveSamplingBranchID
    let result: CurveSamplingResult?
}

/// The complete immutable identity of one sampling attempt.
public struct CurveSamplingBasis: Hashable, Sendable {
    public let request: CurveSamplingRequest
    public let evaluatorRevision: UInt64

    public init(request: CurveSamplingRequest, evaluatorRevision: UInt64) {
        self.request = request
        self.evaluatorRevision = evaluatorRevision
    }
}

/// A scalar value provider response consumed by the sampling algorithm.
public enum SamplingPointEvaluation: Equatable, Sendable {
    case value(Double)
    case undefined(String)
    /// The provider could not determine a reliable value at this point, while the request remains usable elsewhere.
    case indeterminate(String)
    case unsupported(String)
    case failure(String)
    case budgetExceeded
}

/// Evidence attached to a pointwise decision about a function-domain condition.
/// A binary64 observation is not a proof over an interval or over the whole function domain.
public enum SamplingConditionEvidence: Hashable, Sendable {
    case binary64PointObservation(method: String)
}

/// A condition decision produced by an explicitly supplied computation capability.
public enum SamplingConditionEvaluation: Equatable, Sendable {
    case satisfied(SamplingConditionEvidence)
    case rejected(SamplingConditionEvidence)
    case undefined(String)
    case unknown(String)
    case unsupported(String)
    case failure(String)
    case budgetExceeded
}

/// A fixed evaluation capability supplied by a composition layer.
public struct SamplingEvaluationCapability: Sendable {
    public let revision: UInt64
    public let method: String
    private let evaluatePoint: @Sendable (Expr, Symbol, Double) -> SamplingPointEvaluation
    private let evaluatePointBatch: (@Sendable (Expr, Symbol, [Double]) -> [SamplingPointEvaluation])?
    private let evaluateDomainCondition: (@Sendable (Condition, Symbol, Double) -> SamplingConditionEvaluation)?
    private let evaluateTwoVariables: (@Sendable (Expr, Symbol, Double, Symbol, Double) -> SamplingPointEvaluation)?

    public init(
        revision: UInt64,
        method: String,
        evaluate: @escaping @Sendable (Expr, Symbol, Double) -> SamplingPointEvaluation,
        evaluateBatch: (@Sendable (Expr, Symbol, [Double]) -> [SamplingPointEvaluation])? = nil,
        evaluateCondition: (@Sendable (Condition, Symbol, Double) -> SamplingConditionEvaluation)? = nil,
        evaluate2D: (@Sendable (Expr, Symbol, Double, Symbol, Double) -> SamplingPointEvaluation)? = nil
    ) {
        self.revision = revision
        self.method = method
        evaluatePoint = evaluate
        evaluatePointBatch = evaluateBatch
        evaluateDomainCondition = evaluateCondition
        evaluateTwoVariables = evaluate2D
    }

    public func evaluate(_ expression: Expr, binding: Symbol, value: Double) -> SamplingPointEvaluation {
        evaluatePoint(expression, binding, value)
    }

    public func evaluateBatch(_ expression: Expr, binding: Symbol, values: [Double]) -> [SamplingPointEvaluation] {
        if let evaluatePointBatch {
            return evaluatePointBatch(expression, binding, values)
        }
        return values.map { evaluatePoint(expression, binding, $0) }
    }

    /// Evaluates a two-variable expression `F(x, y)` at `(firstValue, secondValue)`, or fails closed when absent.
    public func evaluate(
        _ expression: Expr,
        firstBinding: Symbol,
        firstValue: Double,
        secondBinding: Symbol,
        secondValue: Double
    ) -> SamplingPointEvaluation {
        guard let evaluateTwoVariables else {
            return .unsupported("2D evaluation capability was not supplied")
        }
        return evaluateTwoVariables(expression, firstBinding, firstValue, secondBinding, secondValue)
    }

    /// Evaluates a function-domain condition at one parameter value, or fails closed when absent.
    public func evaluate(_ condition: Condition, binding: Symbol, value: Double) -> SamplingConditionEvaluation {
        guard let evaluateDomainCondition else { return .unsupported("condition evaluation capability was not supplied") }
        return evaluateDomainCondition(condition, binding, value)
    }
}

/// A cancellation signal that can be shared with a synchronous sampling task.
public final class SamplingCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

/// A finite mathematical sample in the request's independent/dependent coordinates.
public struct CurveSample: Hashable, Sendable {
    public let x: Double
    public let y: Double
    /// The independent parameter that produced this point; nil for externally constructed points.
    public let parameter: Double?

    public init(x: Double, y: Double, parameter: Double? = nil) {
        self.x = x
        self.y = y
        self.parameter = parameter
    }
}

/// A connected run of observed finite samples. Connectivity is empirical, not a proof of continuity.
public struct CurveSegment: Hashable, Sendable {
    public let samples: [CurveSample]

    public init(samples: [CurveSample]) {
        self.samples = samples
    }
}

/// A bounded reason that the requested quality/coverage was not completed.
public enum SamplingPartialReason: Equatable, Sendable {
    case maximumSubdivisionDepth
    case floatingPointResolution
    case unresolvedCondition
    case unresolvedPointEvaluation
}

/// The resource limit that terminated sampling.
public enum SamplingBudgetLimit: Equatable, Sendable {
    case maximumEvaluations
    case maximumSubdivisions
}

/// Execution outcome for a curve sampling request.
public enum CurveSamplingStatus: Equatable, Sendable {
    /// The configured estimator and work queue finished. This is not a global error certificate
    /// unless the result's mathematical evidence provides a valid bound for every covered interval.
    case completed
    case partial(SamplingPartialReason)
    case budgetExceeded(SamplingBudgetLimit)
    case cancelled
    case unsupported(String)
    case evaluationFailure(String)
}

/// A diagnostic tied to the sampled parameter value when one exists.
public struct SamplingDiagnostic: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case undefined(String)
        case unsupported(String)
        case pointEvaluationIndeterminate(String)
        case evaluationFailure(String)
        case conditionNotSatisfied
        case conditionUndefined(String)
        case conditionUnknown(String)
        case nonFiniteValue
        case connectionOmittedAtMaximumDepth
    }

    /// The independent value (`x`, `t`, or an angle) where the diagnostic was observed.
    public let parameterValue: Double?
    public let kind: Kind

    public init(parameterValue: Double?, kind: Kind) {
        self.parameterValue = parameterValue
        self.kind = kind
    }
}

/// Machine-readable evidence describing the approximation strategy used for a candidate.
public enum SamplingConnectionEvidence: String, Equatable, Sendable {
    case parameterMidpointDeviationEstimate
    case viewportPixelMidpointDeviationEstimate
}

/// Provenance for the algorithm and quality estimate used to form a result.
public struct SamplingProvenance: Equatable, Sendable {
    public let algorithmIdentifier: String
    public let algorithmVersion: UInt
    public let evaluatorRevision: UInt64
    public let evaluatorMethod: String
    public let quality: SamplingQuality
    public let connectionEvidence: SamplingConnectionEvidence
    public let conditionEvidence: [SamplingConditionEvidence]

    public init(
        algorithmIdentifier: String,
        algorithmVersion: UInt,
        evaluatorRevision: UInt64,
        evaluatorMethod: String,
        quality: SamplingQuality,
        connectionEvidence: SamplingConnectionEvidence,
        conditionEvidence: [SamplingConditionEvidence]
    ) {
        self.algorithmIdentifier = algorithmIdentifier
        self.algorithmVersion = algorithmVersion
        self.evaluatorRevision = evaluatorRevision
        self.evaluatorMethod = evaluatorMethod
        self.quality = quality
        self.connectionEvidence = connectionEvidence
        self.conditionEvidence = conditionEvidence
    }
}

/// Immutable output of one explicit curve sampling attempt.
public struct CurveSamplingResult: Equatable, Sendable {
    public let basis: CurveSamplingBasis
    public let status: CurveSamplingStatus
    public let segments: [CurveSegment]
    /// Candidate-only geometry produced by a bounded recovery sampler. These segments do not
    /// inherit the adaptive producer's midpoint observations or quality evidence.
    public let recoverySegments: [CurveSegment]
    /// All geometry available to a renderer that elects to display budget-recovery candidates.
    public var candidateSegments: [CurveSegment] { segments + recoverySegments }
    public let diagnostics: [SamplingDiagnostic]
    public let evaluationCount: Int
    public let refinementCount: Int
    /// The bounded ceiling actually available to the producer. This may exceed the request's
    /// nominal budget when Sampling performs automatic recovery after a budget stop.
    public let effectiveBudget: SamplingBudget
    /// Largest deviation observed at the finite set of interval midpoints tested by this attempt.
    /// This is an estimator observation, not a supremum error bound or a target-quality verdict;
    /// it does not encode which parts of the requested domain were covered.
    public let maximumObservedMidpointDeviation: Double?
    public let provenance: SamplingProvenance
    // Captured only by the contract Producer entry point. Kept internal so the
    // legacy public result shape and ownership remain unchanged.
    let nativeProducerTrace: CurveSamplingProducerTrace?

    public init(
        basis: CurveSamplingBasis,
        status: CurveSamplingStatus,
        segments: [CurveSegment],
        recoverySegments: [CurveSegment] = [],
        diagnostics: [SamplingDiagnostic],
        evaluationCount: Int,
        refinementCount: Int,
        maximumObservedMidpointDeviation: Double?,
        provenance: SamplingProvenance,
        effectiveBudget: SamplingBudget? = nil
    ) {
        self.basis = basis
        self.status = status
        self.segments = segments
        self.recoverySegments = recoverySegments
        self.diagnostics = diagnostics
        self.evaluationCount = evaluationCount
        self.refinementCount = refinementCount
        self.effectiveBudget = effectiveBudget ?? basis.request.budget
        self.maximumObservedMidpointDeviation = maximumObservedMidpointDeviation
        self.provenance = provenance
        self.nativeProducerTrace = nil
    }

    init(
        basis: CurveSamplingBasis,
        status: CurveSamplingStatus,
        segments: [CurveSegment],
        recoverySegments: [CurveSegment] = [],
        diagnostics: [SamplingDiagnostic],
        evaluationCount: Int,
        refinementCount: Int,
        maximumObservedMidpointDeviation: Double?,
        provenance: SamplingProvenance,
        nativeProducerTrace: CurveSamplingProducerTrace?,
        effectiveBudget: SamplingBudget? = nil
    ) {
        self.basis = basis
        self.status = status
        self.segments = segments
        self.recoverySegments = recoverySegments
        self.diagnostics = diagnostics
        self.evaluationCount = evaluationCount
        self.refinementCount = refinementCount
        self.effectiveBudget = effectiveBudget ?? basis.request.budget
        self.maximumObservedMidpointDeviation = maximumObservedMidpointDeviation
        self.provenance = provenance
        self.nativeProducerTrace = nativeProducerTrace
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.basis == rhs.basis
            && lhs.status == rhs.status
            && lhs.segments == rhs.segments
            && lhs.recoverySegments == rhs.recoverySegments
            && lhs.diagnostics == rhs.diagnostics
            && lhs.evaluationCount == rhs.evaluationCount
            && lhs.refinementCount == rhs.refinementCount
            && lhs.effectiveBudget == rhs.effectiveBudget
            && lhs.maximumObservedMidpointDeviation == rhs.maximumObservedMidpointDeviation
            && lhs.provenance == rhs.provenance
    }
}

/// Construction errors for a malformed finite-domain sampling request.
public enum SamplingRequestError: Error, Equatable, Sendable {
    case invalidDomain
    case invalidViewport
    case emptyPiecewiseCurve
    case initialCoverageExceedsBudget
}
