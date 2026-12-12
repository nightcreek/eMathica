import Foundation
import MathSemantics

/// Stable identity supplied by the source owner; Sampling never decides whether it is current.
public struct SourceBasis: Hashable, Sendable {
    public let id: UUID
    public let revision: UInt64
    /// Creates a source identity and revision pair.
    public init(id: UUID, revision: UInt64) { self.id = id; self.revision = revision }
}

/// A finite, nonempty interval in a curve's parameter space.
public struct ParameterInterval: Hashable, Sendable {
    public let lowerBound: Double
    public let upperBound: Double
    /// Creates an interval, rejecting non-finite, reversed, or overflowing spans.
    public init(_ lowerBound: Double, _ upperBound: Double) throws {
        guard lowerBound.isFinite, upperBound.isFinite, lowerBound < upperBound,
              (upperBound - lowerBound).isFinite else { throw ContractError.invalidDomain }
        self.lowerBound = lowerBound
        self.upperBound = upperBound
    }
}

/// A rectangular parameter region for the restricted surface API proposal.
public struct ParameterRectangle: Hashable, Sendable {
    public let u: ParameterInterval
    public let v: ParameterInterval
    /// Creates a product of the `u` and `v` intervals.
    public init(u: ParameterInterval, v: ParameterInterval) { self.u = u; self.v = v }
}

/// Supported mathematical forms for one parameterized planar curve.
public enum CurveDefinition: Hashable, Sendable {
    case explicit(y: Expr)
    case parametric(x: Expr, y: Expr)
    case polar(radius: Expr)
}

/// Stable identity of a coordinate frame used to measure geometric error.
public struct CoordinateFrameID: Hashable, Sendable {
    public let rawValue: UUID
    /// Creates a frame identity.
    public init(rawValue: UUID) { self.rawValue = rawValue }
}

/// A named curve metric and its positive target tolerance.
public struct CurveQualityGoal: Hashable, Sendable {
    /// A deviation metric together with the immutable frame or view that defines it.
    public enum Metric: Hashable, Sendable {
        case worldDistance(frame: CoordinateFrameID)
        case screenPixels(viewRevision: UInt64)
    }
    public let metric: Metric
    public let maximumError: Double
    /// Creates a goal in the frame or view snapshot carried by its metric.
    public init(metric: Metric, maximumError: Double) throws {
        guard maximumError.isFinite, maximumError > 0 else { throw ContractError.invalidGoal }
        self.metric = metric; self.maximumError = maximumError
    }
}

/// Independent position and optional normal goals for a parameterized surface.
public struct SurfaceQualityGoals: Hashable, Sendable {
    public let maximumPositionError: Double
    public let coordinateFrame: CoordinateFrameID
    public let maximumNormalAngleRadians: Double?
    /// Creates finite positive tolerances; the normal tolerance, when present, is at most π.
    public init(maximumPositionError: Double, coordinateFrame: CoordinateFrameID,
                maximumNormalAngleRadians: Double? = nil) throws {
        guard maximumPositionError.isFinite, maximumPositionError > 0,
              maximumNormalAngleRadians.map({ $0.isFinite && $0 > 0 && $0 <= .pi }) ?? true else {
            throw ContractError.invalidGoal
        }
        self.maximumPositionError = maximumPositionError; self.coordinateFrame = coordinateFrame
        self.maximumNormalAngleRadians = maximumNormalAngleRadians
    }
}

/// Sampler-owned work ceilings. Memory and wall-time limits are intentionally absent until enforceable.
public struct SamplingLimits: Hashable, Sendable {
    public let maximumEvaluations: Int
    public let maximumRefinements: Int
    public let maximumDepth: Int
    public let maximumOutputElements: Int
    /// Creates positive evaluation/output limits and nonnegative refinement/depth limits.
    public init(maximumEvaluations: Int, maximumRefinements: Int, maximumDepth: Int, maximumOutputElements: Int) throws {
        guard maximumEvaluations > 0, maximumRefinements >= 0, maximumDepth >= 0,
              maximumOutputElements > 0 else { throw ContractError.invalidLimits }
        self.maximumEvaluations = maximumEvaluations
        self.maximumRefinements = maximumRefinements
        self.maximumDepth = maximumDepth
        self.maximumOutputElements = maximumOutputElements
    }
}

/// A typed one-dimensional sampling task with explicit source, domain, goals and limits.
public struct CurveRequest: Hashable, Sendable {
    public let source: SourceBasis
    public let definition: CurveDefinition
    public let parameter: Symbol
    public let domain: ParameterInterval
    public let condition: Condition?
    public let goals: [CurveQualityGoal]
    public let limits: SamplingLimits
    /// Creates a request and rejects empty or duplicate metric goals.
    public init(source: SourceBasis, definition: CurveDefinition, parameter: Symbol,
                domain: ParameterInterval, condition: Condition?, goals: [CurveQualityGoal],
                limits: SamplingLimits) throws {
        guard !goals.isEmpty, Set(goals.map(\.metric)).count == goals.count else { throw ContractError.invalidGoal }
        self.source = source; self.definition = definition; self.parameter = parameter
        self.domain = domain; self.condition = condition; self.goals = goals; self.limits = limits
    }
}

/// One independent branch of a piecewise curve request.
public struct CurveBranchRequest: Hashable, Sendable {
    public let definition: CurveDefinition
    public let parameter: Symbol
    public let domain: ParameterInterval
    public let condition: Condition?
    /// Creates a branch without asserting connectivity with neighboring branches.
    public init(definition: CurveDefinition, parameter: Symbol, domain: ParameterInterval, condition: Condition?) {
        self.definition = definition; self.parameter = parameter; self.domain = domain; self.condition = condition
    }
}

/// Branches share one work limit but never gain implicit connectivity across branch boundaries.
public struct PiecewiseCurveRequest: Hashable, Sendable {
    public let source: SourceBasis
    public let branches: [CurveBranchRequest]
    public let goals: [CurveQualityGoal]
    public let limits: SamplingLimits
    /// Creates a nonempty piecewise request with one aggregate work limit.
    public init(source: SourceBasis, branches: [CurveBranchRequest], goals: [CurveQualityGoal], limits: SamplingLimits) throws {
        guard !branches.isEmpty, !goals.isEmpty,
              Set(goals.map(\.metric)).count == goals.count else { throw ContractError.invalidGoal }
        self.source = source; self.branches = branches; self.goals = goals; self.limits = limits
    }
}

/// A typed two-parameter surface task, limited here to a rectangular domain.
public struct SurfaceRequest: Hashable, Sendable {
    public let source: SourceBasis
    public let x: Expr
    public let y: Expr
    public let z: Expr
    public let u: Symbol
    public let v: Symbol
    public let domain: ParameterRectangle
    public let goals: SurfaceQualityGoals
    public let limits: SamplingLimits
    /// Creates a parameterized surface request without erasing its two parameter symbols.
    public init(source: SourceBasis, x: Expr, y: Expr, z: Expr, u: Symbol, v: Symbol,
                domain: ParameterRectangle, goals: SurfaceQualityGoals, limits: SamplingLimits) {
        self.source = source; self.x = x; self.y = y; self.z = z; self.u = u; self.v = v
        self.domain = domain; self.goals = goals; self.limits = limits
    }
}

/// Distinguishes an observation from conditional and end-to-end evidence.
public enum EvidenceStrength: Hashable, Sendable { case finiteDiagnostic, conditionalBound, endToEndValidated, unavailable }
/// Reason a requested parameter region is not represented by emitted geometry.
public enum CoverageReason: Hashable, Sendable { case unsupported, noSourceCoverageRecord, conditionUnknown, singularity, depthLimit, floatingPointResolution, budget, cancelled }
/// Domain disposition, independent of the execution outcome.
public enum RegionDisposition: Hashable, Sendable {
    case covered(evidenceIndices: [Int])
    case excluded(evidenceIndices: [Int])
    case knownUndefined(evidenceIndices: [Int])
    case unknown(CoverageReason)
    case unexecuted(CoverageReason)
}
/// Termination state of the sampling work queue.
public enum ExecutionOutcome: Hashable, Sendable { case completed, budgetLimited, cancelled, unsupported, failed }
/// Three-valued result of checking one named quality goal.
public enum GoalAssessment: Hashable, Sendable { case meets, doesNotMeet, unknown }
/// Identities needed to trace the producer and implementation of a result.
public struct SamplingProvenance: Hashable, Sendable {
    public let source: SourceBasis
    public let evaluatorIdentity: UUID
    public let evaluatorRevision: UInt64
    public let strategyIdentity: String
    public let strategyRevision: UInt64
    /// Creates provenance for one source, evaluator revision and internal strategy version.
    public init(source: SourceBasis, evaluatorIdentity: UUID, evaluatorRevision: UInt64,
                strategyIdentity: String, strategyRevision: UInt64) {
        self.source = source; self.evaluatorIdentity = evaluatorIdentity; self.evaluatorRevision = evaluatorRevision
        self.strategyIdentity = strategyIdentity; self.strategyRevision = strategyRevision
    }
}
/// Evidence tied to one result region and one named metric.
public struct ScopedEvidence: Hashable, Sendable {
    public let regionIndex: Int
    public let strength: EvidenceStrength
    public let metric: EvidenceMetric
    public let upperBound: Double?
    public let assumptions: [String]
    /// Creates a scoped evidence record; this data shape does not authenticate its assumptions.
    public init(regionIndex: Int, strength: EvidenceStrength, metric: EvidenceMetric, upperBound: Double?, assumptions: [String]) {
        self.regionIndex = regionIndex; self.strength = strength; self.metric = metric
        self.upperBound = upperBound; self.assumptions = assumptions
    }
}

/// Metric category for evidence in this prototype; coordinate context stays in the evidence owner.
public enum EvidenceMetric: Hashable, Sendable { case curveWorldDistance, curveScreenPixels, surfacePosition, normalAngleRadians }

/// A curve sample retaining its original parameter value.
public struct CurveVertex: Hashable, Sendable {
    public let parameter: Double; public let x: Double; public let y: Double
    /// Creates one parameter-to-coordinate correspondence.
    public init(parameter: Double, x: Double, y: Double) { self.parameter = parameter; self.x = x; self.y = y }
}
/// A connected range in the curve vertex buffer, using inclusive indices.
public struct CurveSpan: Hashable, Sendable {
    public let start: Int
    public let end: Int
    /// Creates a span range; a production result must validate indices and ordering.
    public init(start: Int, end: Int) { self.start = start; self.end = end }
}
/// Immutable curve candidate with explicit disconnections, coverage and goal assessments.
public struct CurveResult: Sendable {
    public let vertices: [CurveVertex]
    public let spans: [CurveSpan]
    public let coverage: [RegionDisposition]
    public let outcome: ExecutionOutcome
    public let assessments: [CurveQualityGoal.Metric: GoalAssessment]
    public let provenance: SamplingProvenance
    public let evidence: [ScopedEvidence]
    /// Creates a candidate result; semantic consistency checks remain a producer responsibility.
    public init(vertices: [CurveVertex], spans: [CurveSpan], coverage: [RegionDisposition], outcome: ExecutionOutcome,
                assessments: [CurveQualityGoal.Metric: GoalAssessment], provenance: SamplingProvenance,
                evidence: [ScopedEvidence]) {
        self.vertices = vertices; self.spans = spans; self.coverage = coverage; self.outcome = outcome
        self.assessments = assessments; self.provenance = provenance; self.evidence = evidence
    }
}

/// A surface sample retaining its two-dimensional parameter correspondence.
public struct SurfaceVertex: Hashable, Sendable {
    public let u: Double; public let v: Double
    public let x: Double; public let y: Double; public let z: Double
    /// Creates one parameter-to-position correspondence.
    public init(u: Double, v: Double, x: Double, y: Double, z: Double) {
        self.u = u; self.v = v; self.x = x; self.y = y; self.z = z
    }
}
/// An indexed triangle in the result's vertex buffer.
public struct SurfaceTriangle: Hashable, Sendable {
    public let a: Int; public let b: Int; public let c: Int
    /// Creates a triangle; a production result validates index ranges and degeneracy policy.
    public init(a: Int, b: Int, c: Int) { self.a = a; self.b = b; self.c = c }
}
/// Supported parameter-space shape for one coverage cell.
public enum SurfaceRegionShape: Hashable, Sendable { case rectangle, triangle }
/// A parameter cell shape and its independent coverage disposition.
public struct SurfaceRegion: Hashable, Sendable {
    public let shape: SurfaceRegionShape
    public let disposition: RegionDisposition
    /// Creates a region ledger entry.
    public init(shape: SurfaceRegionShape, disposition: RegionDisposition) {
        self.shape = shape; self.disposition = disposition
    }
}
/// Immutable triangulated surface candidate and its parameter-domain coverage ledger.
public struct SurfaceMesh: Sendable {
    public let vertices: [SurfaceVertex]
    public let triangles: [SurfaceTriangle]
    public let parameterRegions: [SurfaceRegion]
    public let outcome: ExecutionOutcome
    public let positionAssessment: GoalAssessment
    public let normalAssessment: GoalAssessment?
    public let provenance: SamplingProvenance
    public let evidence: [ScopedEvidence]
    /// Creates a candidate; this prototype does not prove global embedding or self-intersection freedom.
    public init(vertices: [SurfaceVertex], triangles: [SurfaceTriangle], parameterRegions: [SurfaceRegion],
                outcome: ExecutionOutcome, positionAssessment: GoalAssessment, normalAssessment: GoalAssessment?,
                provenance: SamplingProvenance, evidence: [ScopedEvidence]) {
        self.vertices = vertices; self.triangles = triangles; self.parameterRegions = parameterRegions
        self.outcome = outcome; self.positionAssessment = positionAssessment
        self.normalAssessment = normalAssessment; self.provenance = provenance; self.evidence = evidence
    }
}

/// Construction failures represented by this isolated API-shape prototype.
public enum ContractError: Error, Equatable { case invalidDomain, invalidGoal, invalidLimits }
