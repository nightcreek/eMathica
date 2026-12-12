import Foundation
import MathSemantics

/// Stable identity of the evaluator configuration supplied by its owner. It does not
/// authenticate the closure or prove that it evaluates the request's expressions.
public struct SamplingEvaluatorBasis: Hashable, Sendable {
    public let identity: UUID
    public let revision: UInt64
    public let method: String

    public init(identity: UUID, revision: UInt64, method: String) throws {
        guard !method.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CurveSamplingContractError.invalidEvaluatorBasis
        }
        self.identity = identity
        self.revision = revision
        self.method = method
    }
}

public struct SamplingCoordinateFrameID: Hashable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID) { self.rawValue = rawValue }
}

public struct SamplingViewSnapshotID: Hashable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID) { self.rawValue = rawValue }
}

/// Quality is tied to the coordinate frame or immutable view snapshot that defines its metric.
public struct CurveSamplingQualityTarget: Hashable, Sendable {
    public enum Metric: Hashable, Sendable {
        case worldDistance(frame: SamplingCoordinateFrameID)
        case screenPixels(view: SamplingViewSnapshotID)
    }

    public let id: UUID
    public let metric: Metric
    public let maximumError: Double
    /// Minimum claim strength this consumer accepts. The default demands full end-to-end validation.
    public let minimumEvidenceStrength: CurveEvidenceStrength

    public init(id: UUID = UUID(), metric: Metric, maximumError: Double,
                minimumEvidenceStrength: CurveEvidenceStrength = .endToEndValidated) throws {
        guard maximumError.isFinite, maximumError > 0 else {
            throw CurveSamplingContractError.invalidTarget
        }
        self.id = id
        self.metric = metric
        self.maximumError = maximumError
        self.minimumEvidenceStrength = minimumEvidenceStrength
    }
}

/// Immutable public task description for one curve, with evaluator and quality bases.
public struct CurveSamplingContractRequest: Hashable, Sendable {
    public let sourceBasis: SamplingSourceBasis
    public let definition: CurveSamplingDefinition
    public let independentVariable: Symbol
    public let domain: SamplingDomain
    public let domainCondition: Condition?
    public let quality: SamplingQuality
    public let budget: SamplingBudget
    public let viewport: SamplingViewport?
    public let evaluator: SamplingEvaluatorBasis
    public let targets: [CurveSamplingQualityTarget]
    public let viewSnapshot: SamplingViewSnapshotID?
    public var expression: Expr { definition.primaryExpression }
    let executionRequest: CurveSamplingRequest

    public init(
        sourceBasis: SamplingSourceBasis,
        definition: CurveSamplingDefinition,
        independentVariable: Symbol,
        domain: SamplingDomain,
        domainCondition: Condition?,
        quality: SamplingQuality,
        budget: SamplingBudget = SamplingBudget(),
        viewport: SamplingViewport? = nil,
        evaluator: SamplingEvaluatorBasis,
        targets: [CurveSamplingQualityTarget],
        viewSnapshot: SamplingViewSnapshotID? = nil
    ) throws {
        let executionRequest: CurveSamplingRequest
        do {
            executionRequest = try CurveSamplingRequest(
                sourceBasis: sourceBasis, definition: definition,
                independentVariable: independentVariable, domain: domain,
                domainCondition: domainCondition, quality: quality,
                budget: budget, viewport: viewport
            )
        } catch {
            throw CurveSamplingContractError.invalidBudget
        }
        guard !targets.isEmpty,
              Set(targets.map(\.id)).count == targets.count,
              Set(targets.map(\.metric)).count == targets.count,
              targets.allSatisfy({ target in
                  if case .screenPixels(let view) = target.metric {
                      viewport != nil && view == viewSnapshot
                  } else { true }
              }) else {
            throw CurveSamplingContractError.invalidTargets
        }
        self.sourceBasis = sourceBasis
        self.definition = definition
        self.independentVariable = independentVariable
        self.domain = domain
        self.domainCondition = domainCondition
        self.quality = quality
        self.budget = budget
        self.viewport = viewport
        self.evaluator = evaluator
        self.targets = targets
        self.viewSnapshot = viewSnapshot
        self.executionRequest = executionRequest
    }

    /// Package-internal bridge retained for differential tests; product consumers use native fields.
    init(request: CurveSamplingRequest, evaluator: SamplingEvaluatorBasis,
         targets: [CurveSamplingQualityTarget], viewSnapshot: SamplingViewSnapshotID? = nil) throws {
        try self.init(sourceBasis: request.sourceBasis, definition: request.definition,
            independentVariable: request.independentVariable, domain: request.domain,
            domainCondition: request.domainCondition, quality: request.quality, budget: request.budget,
            viewport: request.viewport, evaluator: evaluator, targets: targets, viewSnapshot: viewSnapshot)
    }
}

/// A branch identity belongs to the caller's piecewise source and is never inferred from geometry.
public struct CurveSamplingBranchID: Hashable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID) { self.rawValue = rawValue }
}

public struct PiecewiseCurveSamplingContractRequest: Hashable, Sendable {
    public struct Branch: Hashable, Sendable {
        public let id: CurveSamplingBranchID
        public let definition: CurveSamplingDefinition
        public let independentVariable: Symbol
        public let domain: SamplingDomain
        public let domainCondition: Condition?

        public init(
            id: CurveSamplingBranchID,
            definition: CurveSamplingDefinition,
            independentVariable: Symbol,
            domain: SamplingDomain,
            domainCondition: Condition?
        ) {
            self.id = id
            self.definition = definition
            self.independentVariable = independentVariable
            self.domain = domain
            self.domainCondition = domainCondition
        }

        init(id: CurveSamplingBranchID, request: PiecewiseCurveBranch) {
            self.init(id: id, definition: request.definition, independentVariable: request.independentVariable,
                domain: request.domain, domainCondition: request.domainCondition)
        }

        var executionBranch: PiecewiseCurveBranch {
            PiecewiseCurveBranch(definition: definition, independentVariable: independentVariable,
                                 domain: domain, domainCondition: domainCondition)
        }
    }

    public let sourceBasis: SamplingSourceBasis
    public let quality: SamplingQuality
    public let budget: SamplingBudget
    public let viewport: SamplingViewport?
    public let evaluator: SamplingEvaluatorBasis
    public let branches: [Branch]
    public let targets: [CurveSamplingQualityTarget]
    public let viewSnapshot: SamplingViewSnapshotID?
    let executionRequest: PiecewiseCurveSamplingRequest

    public init(
        sourceBasis: SamplingSourceBasis,
        branches: [Branch],
        quality: SamplingQuality,
        budget: SamplingBudget = SamplingBudget(),
        viewport: SamplingViewport? = nil,
        evaluator: SamplingEvaluatorBasis,
        targets: [CurveSamplingQualityTarget],
        viewSnapshot: SamplingViewSnapshotID? = nil
    ) throws {
        let executionRequest = try PiecewiseCurveSamplingRequest(
            sourceBasis: sourceBasis, branches: branches.map(\.executionBranch),
            quality: quality, budget: budget, viewport: viewport
        )
        guard Set(branches.map(\.id)).count == branches.count,
              !targets.isEmpty, Set(targets.map(\.id)).count == targets.count,
              Set(targets.map(\.metric)).count == targets.count,
              targets.allSatisfy({ target in
                  if case .screenPixels(let view) = target.metric {
                      viewport != nil && view == viewSnapshot
                  } else { true }
              }) else {
            throw CurveSamplingContractError.invalidPiecewiseIdentity
        }
        self.sourceBasis = sourceBasis
        self.quality = quality
        self.budget = budget
        self.viewport = viewport
        self.evaluator = evaluator
        self.branches = branches
        self.targets = targets
        self.viewSnapshot = viewSnapshot
        self.executionRequest = executionRequest
    }

    /// Package-internal bridge retained for differential tests; product consumers use native branches.
    init(request: PiecewiseCurveSamplingRequest, evaluator: SamplingEvaluatorBasis,
         branches: [Branch], targets: [CurveSamplingQualityTarget], viewSnapshot: SamplingViewSnapshotID? = nil) throws {
        guard branches.count == request.branches.count else { throw CurveSamplingContractError.invalidPiecewiseIdentity }
        try self.init(sourceBasis: request.sourceBasis, branches: branches, quality: request.quality,
            budget: request.budget, viewport: request.viewport, evaluator: evaluator,
            targets: targets, viewSnapshot: viewSnapshot)
    }

    /// Package-internal bridge retained for differential tests; product consumers use native branches.
    init(request: PiecewiseCurveSamplingRequest, evaluator: SamplingEvaluatorBasis,
         targets: [CurveSamplingQualityTarget], viewSnapshot: SamplingViewSnapshotID? = nil) throws {
        let branches = request.branches.map { branch in
            Branch(id: CurveSamplingBranchID(rawValue: UUID()), definition: branch.definition,
                independentVariable: branch.independentVariable, domain: branch.domain,
                domainCondition: branch.domainCondition)
        }
        try self.init(sourceBasis: request.sourceBasis, branches: branches, quality: request.quality,
            budget: request.budget, viewport: request.viewport, evaluator: evaluator,
            targets: targets, viewSnapshot: viewSnapshot)
    }
}

public enum CurveSamplingContractError: Error, Equatable, Sendable {
    case invalidEvaluatorBasis
    case invalidTarget
    case invalidTargets
    case invalidPiecewiseIdentity
    case invalidPartition
    case invalidCoverageCount
    case invalidEvidence
    case invalidBudget
}

/// A partition consists of singleton cut points and the open intervals between them.
/// For n cuts it has 2n-1 atoms, in point/open-span alternating order.
public struct CurveParameterPartition: Equatable, Sendable {
    public enum Atom: Equatable, Sendable {
        case point(Double)
        case openSpan(Double, Double)
    }

    public let cuts: [Double]
    public var atomCount: Int { cuts.count * 2 - 1 }

    public init(cuts: [Double]) throws {
        guard cuts.count >= 2,
              cuts.allSatisfy(\.isFinite),
              zip(cuts, cuts.dropFirst()).allSatisfy({ $0 < $1 && ($1 - $0).isFinite }),
              cuts.count <= Int.max / 2 else {
            throw CurveSamplingContractError.invalidPartition
        }
        self.cuts = cuts
    }

    public func atom(at index: Int) throws -> Atom {
        guard (0..<atomCount).contains(index) else { throw CurveSamplingContractError.invalidPartition }
        if index.isMultiple(of: 2) { return .point(cuts[index / 2]) }
        return .openSpan(cuts[index / 2], cuts[index / 2 + 1])
    }
}

public enum CurveCoverageReason: Hashable, Sendable {
    case legacyHasNoCoverageRecord
    case invalidOrMissingParameter
    case conditionUnknown
    case singularity
    case indeterminatePointEvaluation
    case depthLimit
    case floatingPointResolution
    case budget
    case cancelled
    case unsupported
}

public enum CurveCoverageDisposition: Hashable, Sendable {
    case covered(evidence: [UUID])
    case excluded(evidence: [UUID])
    case knownUndefined(evidence: [UUID])
    case unknown(CurveCoverageReason)
    case unexecuted(CurveCoverageReason)
}

/// A branch-scoped coverage ledger. It records geometry/domain disposition, not a quality verdict.
public struct CurveCoverageLedger: Equatable, Sendable {
    public struct Branch: Equatable, Sendable {
        public let id: CurveSamplingBranchID
        public let partition: CurveParameterPartition
        public let dispositions: [CurveCoverageDisposition]

        public init(id: CurveSamplingBranchID, partition: CurveParameterPartition,
                    dispositions: [CurveCoverageDisposition]) throws {
            guard dispositions.count == partition.atomCount else {
                throw CurveSamplingContractError.invalidCoverageCount
            }
            self.id = id
            self.partition = partition
            self.dispositions = dispositions
        }
    }

    public let branches: [Branch]

    public init(branches: [Branch]) throws {
        try self.init(branches: branches, evidence: [])
    }

    public init(branches: [Branch], evidence: [CurveSamplingEvidence]) throws {
        guard Set(branches.map(\.id)).count == branches.count else {
            throw CurveSamplingContractError.invalidPiecewiseIdentity
        }
        let evidenceByID = Dictionary(grouping: evidence, by: \.id)
        guard evidenceByID.values.allSatisfy({ $0.count == 1 }) else {
            throw CurveSamplingContractError.invalidEvidence
        }
        for branch in branches {
            for (atomIndex, disposition) in branch.dispositions.enumerated() {
                let references: [UUID]
                switch disposition {
                case .covered(let ids), .excluded(let ids), .knownUndefined(let ids): references = ids
                case .unknown, .unexecuted: references = []
                }
                guard references.allSatisfy({ id in
                    guard let item = evidenceByID[id]?.first else { return false }
                    return item.branch == branch.id && item.atomIndex == atomIndex
                }) else { throw CurveSamplingContractError.invalidEvidence }
            }
        }
        self.branches = branches
    }
}

public enum CurveEvidenceStrength: UInt8, Hashable, Sendable {
    case finiteDiagnostic
    case conditionalMathematicalBound
    case endToEndValidated
}

public enum CurveEvidenceMetric: Hashable, Sendable {
    case worldDistance(frame: SamplingCoordinateFrameID)
    case screenPixels(view: SamplingViewSnapshotID)
}

/// Public construction intentionally supports observations only. Conditional and end-to-end
/// evidence require an in-package reviewed producer and are unavailable in this first slice.
public struct CurveSamplingEvidence: Hashable, Sendable {
    public let id: UUID
    public let branch: CurveSamplingBranchID?
    public let atomIndex: Int?
    public let metric: CurveEvidenceMetric
    public let strength: CurveEvidenceStrength
    public let observedValue: Double
    public let provider: SamplingEvaluatorBasis
    public let assumptions: [String]
    public let method: String

    public init(id: UUID = UUID(), branch: CurveSamplingBranchID? = nil, atomIndex: Int? = nil,
                metric: CurveEvidenceMetric, observedValue: Double, provider: SamplingEvaluatorBasis,
                assumptions: [String] = []) throws {
        try self.init(id: id, branch: branch, atomIndex: atomIndex, metric: metric,
                      strength: .finiteDiagnostic, observedValue: observedValue, provider: provider,
                      method: "finite numerical observation", assumptions: assumptions)
    }

    init(id: UUID = UUID(), branch: CurveSamplingBranchID? = nil, atomIndex: Int? = nil,
         metric: CurveEvidenceMetric, strength: CurveEvidenceStrength, observedValue: Double,
         provider: SamplingEvaluatorBasis, method: String, assumptions: [String]) throws {
        guard observedValue.isFinite, observedValue >= 0, atomIndex.map({ $0 >= 0 }) ?? true,
              !method.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              assumptions.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw CurveSamplingContractError.invalidEvidence
        }
        self.id = id
        self.branch = branch
        self.atomIndex = atomIndex
        self.metric = metric
        self.strength = strength
        self.observedValue = observedValue
        self.provider = provider
        self.assumptions = assumptions
        self.method = method
    }
}

public enum CurveQualityAssessmentState: UInt8, Hashable, Sendable {
    case meets
    case doesNotMeet
    case unknown
}

public enum CurveQualityAssessmentReason: Hashable, Sendable {
    case noAcceptedBound
    case observationAboveTarget
    case missingCoverage
    case targetNotProduced
}

public struct CurveQualityAssessment: Equatable, Sendable {
    public let targetID: UUID
    public let state: CurveQualityAssessmentState
    public let reasons: Set<CurveQualityAssessmentReason>
}

/// Assessment stays conservative: finite diagnostics can expose an observed over-target value,
/// while only span-bound evidence at the consumer's accepted strength can establish `meets`.
public enum CurveSamplingQualityEvaluator {
    public static func assess(target: CurveSamplingQualityTarget,
                              evidence: [CurveSamplingEvidence],
                              coverage: CurveCoverageLedger? = nil) -> CurveQualityAssessment {
        let matching = evidence.filter { evidence in
            switch (target.metric, evidence.metric) {
            case (.worldDistance(let lhs), .worldDistance(let rhs)): lhs == rhs
            case (.screenPixels(let lhs), .screenPixels(let rhs)): lhs == rhs
            default: false
            }
        }
        var reasons: Set<CurveQualityAssessmentReason> = []
        if matching.isEmpty { reasons.insert(.targetNotProduced) }
        if matching.contains(where: { $0.strength == .finiteDiagnostic && $0.observedValue > target.maximumError }) {
            reasons.insert(.observationAboveTarget)
        }
        if coverage == nil || coverage?.branches.isEmpty == true || coverage?.branches.contains(where: { branch in
            branch.dispositions.contains { disposition in
                if case .covered = disposition { false } else { true }
            }
        }) == true {
            reasons.insert(.missingCoverage)
        }
        let coverageIsComplete = coverage.map { ledger in
            !ledger.branches.isEmpty && ledger.branches.allSatisfy { branch in
                branch.dispositions.allSatisfy { disposition in
                    if case .covered = disposition { true } else { false }
                }
            }
        } ?? false
        let requiredAtomKeys = Set((coverage?.branches ?? []).flatMap { branch in
            branch.dispositions.indices.filter { !$0.isMultiple(of: 2) }
                .map { "\(branch.id.rawValue.uuidString):\($0)" }
        })
        let acceptedBoundKeys = Set(matching.compactMap { item -> String? in
            guard item.strength != .finiteDiagnostic,
                  item.strength.rawValue >= target.minimumEvidenceStrength.rawValue,
                  item.observedValue <= target.maximumError,
                  let atomIndex = item.atomIndex, let branch = item.branch else { return nil }
            return "\(branch.rawValue.uuidString):\(atomIndex)"
        })
        let conflictingBoundKeys = Set(matching.compactMap { item -> String? in
            guard item.strength != .finiteDiagnostic,
                  item.strength.rawValue >= target.minimumEvidenceStrength.rawValue,
                  item.observedValue > target.maximumError,
                  let atomIndex = item.atomIndex, let branch = item.branch else { return nil }
            return "\(branch.rawValue.uuidString):\(atomIndex)"
        })
        let hasAllBounds = !requiredAtomKeys.isEmpty
            && requiredAtomKeys.isSubset(of: acceptedBoundKeys)
            && requiredAtomKeys.isDisjoint(with: conflictingBoundKeys)
        if !matching.contains(where: { $0.strength.rawValue >= target.minimumEvidenceStrength.rawValue }) || !hasAllBounds {
            reasons.insert(.noAcceptedBound)
        }
        if !coverageIsComplete { reasons.insert(.missingCoverage) }
        if reasons.contains(.observationAboveTarget) {
            return CurveQualityAssessment(targetID: target.id, state: .doesNotMeet, reasons: reasons)
        }
        if coverageIsComplete && hasAllBounds {
            return CurveQualityAssessment(targetID: target.id, state: .meets, reasons: [])
        }
        return CurveQualityAssessment(targetID: target.id, state: .unknown, reasons: reasons)
    }
}

public enum CurveSamplingExecutionOutcome: Equatable, Sendable {
    case completed
    case partial
    case budgetExceeded
    case cancelled
    case unsupported
    case failed
}

public enum CurveResultMappingFidelity: UInt8, Equatable, Sendable { case lossy, nativeProducer }

public struct CurveSamplingContractVertex: Hashable, Sendable {
    public let x: Double
    public let y: Double
    public let parameter: Double?

    public init(x: Double, y: Double, parameter: Double?) {
        self.x = x
        self.y = y
        self.parameter = parameter
    }
}

public struct CurveSamplingContractSegment: Hashable, Sendable {
    public let vertices: [CurveSamplingContractVertex]
    public var samples: [CurveSamplingContractVertex] { vertices }

    public init(vertices: [CurveSamplingContractVertex]) {
        self.vertices = vertices
    }
}

public struct CurveSamplingContractDiagnostic: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case undefined(String)
        case pointEvaluationIndeterminate(String)
        case unsupported(String)
        case evaluationFailure(String)
        case conditionNotSatisfied
        case conditionUndefined(String)
        case conditionUnknown(String)
        case nonFiniteValue
        case connectionOmittedAtMaximumDepth
    }

    public let parameter: Double?
    public let kind: Kind

    public init(parameter: Double?, kind: Kind) {
        self.parameter = parameter
        self.kind = kind
    }
}

public struct CurveSamplingContractProvenance: Hashable, Sendable {
    public let algorithmIdentifier: String
    public let algorithmVersion: UInt
    public let evaluator: SamplingEvaluatorBasis
    public let quality: SamplingQuality
    public let connectionMethod: String
    public var evaluatorMethod: String { evaluator.method }
    public var connectionEvidence: String { connectionMethod }

    public init(algorithmIdentifier: String, algorithmVersion: UInt,
                evaluator: SamplingEvaluatorBasis, quality: SamplingQuality,
                connectionMethod: String) {
        self.algorithmIdentifier = algorithmIdentifier
        self.algorithmVersion = algorithmVersion
        self.evaluator = evaluator
        self.quality = quality
        self.connectionMethod = connectionMethod
    }
}

public enum CurveSamplingContractExecutionStatus: Equatable, Sendable {
    case completed
    case partial(String)
    case budgetExceeded(String)
    case cancelled
    case unsupported(String)
    case evaluationFailure(String)
}

public struct CurveSamplingContractBasis: Hashable, Sendable {
    public let request: CurveSamplingContractRequest
    public let evaluator: SamplingEvaluatorBasis
    public init(request: CurveSamplingContractRequest) { self.request = request; self.evaluator = request.evaluator }
}

/// Contract-native execution and geometry projection. Plane consumes this value and does not
/// need to unwrap or reinterpret the internal compatibility result.
public struct CurveSamplingContractResult: Equatable, Sendable {
    public let contractRequest: CurveSamplingContractRequest
    public var basis: CurveSamplingContractBasis { CurveSamplingContractBasis(request: contractRequest) }
    public let status: CurveSamplingContractExecutionStatus
    public let segments: [CurveSamplingContractSegment]
    public let recoverySegments: [CurveSamplingContractSegment]
    public var candidateSegments: [CurveSamplingContractSegment] { segments + recoverySegments }
    public let diagnostics: [CurveSamplingContractDiagnostic]
    public let evaluationCount: Int
    public let refinementCount: Int
    public let maximumObservedMidpointDeviation: Double?
    public let provenance: CurveSamplingContractProvenance
    public let coverage: CurveCoverageLedger
    public let evidence: [CurveSamplingEvidence]
    public let assessments: [CurveQualityAssessment]
    public let outcome: CurveSamplingExecutionOutcome
    public let mappingFidelity: CurveResultMappingFidelity
    init(contractRequest: CurveSamplingContractRequest, legacyResult: CurveSamplingResult,
         coverage: CurveCoverageLedger, evidence: [CurveSamplingEvidence],
         assessments: [CurveQualityAssessment], outcome: CurveSamplingExecutionOutcome,
         mappingFidelity: CurveResultMappingFidelity) {
        self.contractRequest = contractRequest
        self.status = Self.status(from: legacyResult.status)
        self.segments = legacyResult.segments.map { segment in
            CurveSamplingContractSegment(vertices: segment.samples.map {
                CurveSamplingContractVertex(x: $0.x, y: $0.y, parameter: $0.parameter)
            })
        }
        self.recoverySegments = legacyResult.recoverySegments.map { segment in
            CurveSamplingContractSegment(vertices: segment.samples.map {
                CurveSamplingContractVertex(x: $0.x, y: $0.y, parameter: $0.parameter)
            })
        }
        self.diagnostics = legacyResult.diagnostics.map(Self.diagnostic(from:))
        self.evaluationCount = legacyResult.evaluationCount
        self.refinementCount = legacyResult.refinementCount
        self.maximumObservedMidpointDeviation = legacyResult.maximumObservedMidpointDeviation
        self.provenance = CurveSamplingContractProvenance(
            algorithmIdentifier: legacyResult.provenance.algorithmIdentifier,
            algorithmVersion: legacyResult.provenance.algorithmVersion,
            evaluator: contractRequest.evaluator,
            quality: legacyResult.provenance.quality,
            connectionMethod: legacyResult.provenance.connectionEvidence.rawValue
        )
        self.coverage = coverage
        self.evidence = evidence
        self.assessments = assessments
        self.outcome = outcome
        self.mappingFidelity = mappingFidelity
    }

    static func status(from status: CurveSamplingStatus) -> CurveSamplingContractExecutionStatus {
        switch status {
        case .completed: .completed
        case .partial(let reason): .partial(String(describing: reason))
        case .budgetExceeded(let reason): .budgetExceeded(String(describing: reason))
        case .cancelled: .cancelled
        case .unsupported(let reason): .unsupported(reason)
        case .evaluationFailure(let reason): .evaluationFailure(reason)
        }
    }

    static func diagnostic(from diagnostic: SamplingDiagnostic) -> CurveSamplingContractDiagnostic {
        let kind: CurveSamplingContractDiagnostic.Kind
        switch diagnostic.kind {
        case .undefined(let value): kind = .undefined(value)
        case .pointEvaluationIndeterminate(let value): kind = .pointEvaluationIndeterminate(value)
        case .unsupported(let value): kind = .unsupported(value)
        case .evaluationFailure(let value): kind = .evaluationFailure(value)
        case .conditionNotSatisfied: kind = .conditionNotSatisfied
        case .conditionUndefined(let value): kind = .conditionUndefined(value)
        case .conditionUnknown(let value): kind = .conditionUnknown(value)
        case .nonFiniteValue: kind = .nonFiniteValue
        case .connectionOmittedAtMaximumDepth: kind = .connectionOmittedAtMaximumDepth
        }
        return CurveSamplingContractDiagnostic(parameter: diagnostic.parameterValue, kind: kind)
    }
}

/// Contract-layer limits and cooperative cancellation signal. The legacy synchronous engine
/// remains the only executor; cancellation is observed at its existing checkpoints.
public struct CurveSamplingExecutionControl: Sendable {
    public let budget: CurveSamplingBudgetSemantics
    public let cancellation: SamplingCancellation

    public init(budget: SamplingBudget, cancellation: SamplingCancellation = SamplingCancellation()) throws {
        self.budget = try CurveSamplingBudgetSemantics(from: budget)
        self.cancellation = cancellation
    }
}

public enum CurveSamplingLegacyAdapter {
    /// The legacy schema contains evaluator revision and method, but no stable evaluator UUID.
    /// This check can reject changed revision/method metadata; it cannot authenticate the closure
    /// or prove that the caller-supplied evaluator identity matches the one used to sample.
    public static func map(_ result: CurveSamplingResult,
                           for contractRequest: CurveSamplingContractRequest) throws -> CurveSamplingContractResult {
        guard result.basis.request == contractRequest.executionRequest,
              result.basis.evaluatorRevision == contractRequest.evaluator.revision,
              result.provenance.evaluatorMethod == contractRequest.evaluator.method else {
            throw CurveSamplingContractError.invalidEvaluatorBasis
        }
        let branchID = CurveSamplingBranchID(rawValue: contractRequest.sourceBasis.sourceIdentity)
        let (ledger, evidence) = try mapCoverage(result, branchID: branchID)
        let assessments = contractRequest.targets.map {
            CurveSamplingQualityEvaluator.assess(target: $0, evidence: evidence, coverage: ledger)
        }
        return CurveSamplingContractResult(contractRequest: contractRequest, legacyResult: result,
            coverage: ledger, evidence: evidence, assessments: assessments,
            outcome: mapOutcome(result.status), mappingFidelity: .lossy)
    }

    public static func map(_ result: PiecewiseCurveSamplingResult,
                           for contractRequest: PiecewiseCurveSamplingContractRequest) throws -> PiecewiseCurveSamplingContractResult {
        guard result.basis.request == contractRequest.executionRequest,
              result.basis.evaluatorRevision == contractRequest.evaluator.revision,
              result.branchResults.count <= contractRequest.branches.count,
              result.branchResults.allSatisfy({ $0.provenance.evaluatorMethod == contractRequest.evaluator.method }) else {
            throw CurveSamplingContractError.invalidEvaluatorBasis
        }
        var coverageBranches: [CurveCoverageLedger.Branch] = []
        var evidence: [CurveSamplingEvidence] = []
        for index in contractRequest.branches.indices {
            let branchRequest = contractRequest.branches[index]
            guard index < result.branchResults.count else {
                let domain = branchRequest.domain
                let partition = try CurveParameterPartition(cuts: [domain.lowerBound, domain.upperBound])
                let reason: CurveCoverageReason
                switch result.status {
                case .budgetExceeded: reason = .budget
                case .cancelled: reason = .cancelled
                case .partial(.maximumSubdivisionDepth): reason = .depthLimit
                case .partial(.floatingPointResolution): reason = .floatingPointResolution
                case .partial(.unresolvedCondition): reason = .conditionUnknown
                case .partial(.unresolvedPointEvaluation): reason = .indeterminatePointEvaluation
                default: reason = .unsupported
                }
                coverageBranches.append(try CurveCoverageLedger.Branch(id: branchRequest.id,
                    partition: partition,
                    dispositions: Array(repeating: .unexecuted(reason), count: partition.atomCount)))
                continue
            }
            let branchResult = result.branchResults[index]
            guard branchResult.basis.evaluatorRevision == contractRequest.evaluator.revision,
                  branchResult.basis.request.sourceBasis == contractRequest.sourceBasis,
                  branchResult.basis.request.definition == branchRequest.definition,
                  branchResult.basis.request.independentVariable == branchRequest.independentVariable,
                  branchResult.basis.request.domain == branchRequest.domain,
                  branchResult.basis.request.domainCondition == branchRequest.domainCondition,
                  branchResult.basis.request.quality == contractRequest.quality,
                  branchResult.basis.request.viewport == contractRequest.viewport else {
                throw CurveSamplingContractError.invalidPiecewiseIdentity
            }
            let (branchLedger, branchEvidence) = try mapCoverage(branchResult, branchID: branchRequest.id)
            coverageBranches += branchLedger.branches
            evidence += branchEvidence
        }
        let ledger = try CurveCoverageLedger(branches: coverageBranches)
        let assessments = contractRequest.targets.map {
            CurveSamplingQualityEvaluator.assess(target: $0, evidence: evidence, coverage: ledger)
        }
        let branchResults = contractRequest.branches.enumerated().map { index, branch in
            PiecewiseCurveSamplingContractBranchResult(
                id: branch.id, result: result.branchResults.indices.contains(index) ? result.branchResults[index] : nil,
                evaluator: contractRequest.evaluator
            )
        }
        return PiecewiseCurveSamplingContractResult(contractRequest: contractRequest, legacyResult: result,
            branchResults: branchResults, coverage: ledger, evidence: evidence, assessments: assessments,
            outcome: mapOutcome(result.status), mappingFidelity: .lossy)
    }

    private static func mapCoverage(_ result: CurveSamplingResult,
                                    branchID: CurveSamplingBranchID) throws -> (CurveCoverageLedger, [CurveSamplingEvidence]) {
        let domain = result.basis.request.domain
        var cuts = [domain.lowerBound, domain.upperBound]
        cuts += result.segments.flatMap(\.samples).compactMap(\.parameter).filter { $0.isFinite && $0 > domain.lowerBound && $0 < domain.upperBound }
        cuts += result.diagnostics.compactMap(\.parameterValue).filter { $0.isFinite && $0 > domain.lowerBound && $0 < domain.upperBound }
        let partition = try CurveParameterPartition(cuts: Array(Set(cuts)).sorted())
        var dispositions = Array(repeating: CurveCoverageDisposition.unknown(.legacyHasNoCoverageRecord), count: partition.atomCount)
        // Only observed point samples are known covered. Open spans are deliberately left unknown.
        for (index, cut) in partition.cuts.enumerated() {
            let hasPoint = result.segments.contains { segment in
                segment.samples.contains { sample in
                    sample.parameter == cut && sample.x.isFinite && sample.y.isFinite
                        && cut >= domain.lowerBound && cut <= domain.upperBound
                }
            }
            if hasPoint { dispositions[index * 2] = .covered(evidence: []) }
        }
        let branch = try CurveCoverageLedger.Branch(id: branchID, partition: partition, dispositions: dispositions)
        return (try CurveCoverageLedger(branches: [branch]), [])
    }

    static func mapOutcome(_ status: CurveSamplingStatus) -> CurveSamplingExecutionOutcome {
        let outcome: CurveSamplingExecutionOutcome
        switch status {
        case .completed: outcome = .completed
        case .partial: outcome = .partial
        case .budgetExceeded: outcome = .budgetExceeded
        case .cancelled: outcome = .cancelled
        case .unsupported: outcome = .unsupported
        case .evaluationFailure: outcome = .failed
        }
        return outcome
    }
}

/// Converts only decision records emitted by the adaptive producer. Missing records stay
/// unknown/unexecuted; this adapter never reconstructs interval facts from output vertices.
enum CurveSamplingNativeProducerAdapter {
    private static func cutIndex(_ value: Double, in cuts: [Double]) -> Int? {
        var lower = 0
        var upper = cuts.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if cuts[middle] < value { lower = middle + 1 } else { upper = middle }
        }
        return lower < cuts.count && cuts[lower] == value ? lower : nil
    }

    static func map(
        _ result: CurveSamplingResult,
        request: CurveSamplingContractRequest,
        branchID: CurveSamplingBranchID
    ) throws -> (CurveCoverageLedger, [CurveSamplingEvidence]) {
        let mapped = try mapTrace(result.nativeProducerTrace, domain: request.domain,
                                  viewport: request.viewport, branchID: branchID,
                                  evaluator: request.evaluator, targets: request.targets, resultStatus: result.status)
        return (try CurveCoverageLedger(branches: [mapped.branch], evidence: mapped.evidence), mapped.evidence)
    }

    static func map(
        _ result: PiecewiseCurveSamplingResult,
        request: PiecewiseCurveSamplingContractRequest
    ) throws -> (CurveCoverageLedger, [CurveSamplingEvidence]) {
        var branches: [CurveCoverageLedger.Branch] = []
        var evidence: [CurveSamplingEvidence] = []
        let nativeResults = Dictionary(uniqueKeysWithValues:
            (result.nativeProducerBranchResults ?? []).map { ($0.branchID, $0.result) })
        for index in request.branches.indices {
            let contractBranch = request.branches[index]
            guard let legacyBranch = nativeResults[contractBranch.id] ?? nil else {
                let domain = contractBranch.domain
                let partition = try CurveParameterPartition(cuts: [domain.lowerBound, domain.upperBound])
                let reason = stopReason(result.status)
                branches.append(try CurveCoverageLedger.Branch(
                    id: contractBranch.id, partition: partition,
                    dispositions: Array(repeating: .unexecuted(reason), count: partition.atomCount)
                ))
                continue
            }
            let mapped = try mapTrace(legacyBranch.nativeProducerTrace,
                                      domain: contractBranch.domain,
                                      viewport: request.viewport,
                                      branchID: contractBranch.id, evaluator: request.evaluator,
                                      targets: request.targets, resultStatus: legacyBranch.status)
            branches.append(mapped.branch)
            evidence += mapped.evidence
        }
        return (try CurveCoverageLedger(branches: branches, evidence: evidence), evidence)
    }

    private static func mapTrace(
        _ trace: CurveSamplingProducerTrace?, domain: SamplingDomain, viewport: SamplingViewport?,
        branchID: CurveSamplingBranchID, evaluator: SamplingEvaluatorBasis,
        targets: [CurveSamplingQualityTarget], resultStatus: CurveSamplingStatus
    ) throws -> (branch: CurveCoverageLedger.Branch, evidence: [CurveSamplingEvidence]) {
        let trace = trace.flatMap { $0.branchID == branchID ? $0 : nil }
        var cuts = [domain.lowerBound, domain.upperBound]
        cuts += trace?.points.keys.filter { $0 > domain.lowerBound && $0 < domain.upperBound } ?? []
        cuts += trace?.breakParameters.filter { $0 > domain.lowerBound && $0 < domain.upperBound } ?? []
        for span in trace?.spans ?? [] {
            if span.lower > domain.lowerBound && span.lower < domain.upperBound { cuts.append(span.lower) }
            if span.upper > domain.lowerBound && span.upper < domain.upperBound { cuts.append(span.upper) }
        }
        for span in trace?.pendingSpans ?? [] {
            if span.lowerBound > domain.lowerBound && span.lowerBound < domain.upperBound { cuts.append(span.lowerBound) }
            if span.upperBound > domain.lowerBound && span.upperBound < domain.upperBound { cuts.append(span.upperBound) }
        }
        let partition = try CurveParameterPartition(cuts: Array(Set(cuts)).sorted())
        var dispositions = Array(repeating: CurveCoverageDisposition.unknown(.invalidOrMissingParameter),
                                 count: partition.atomCount)
        var evidence: [CurveSamplingEvidence] = []
        let boundAssumptions = [
            "The supplied evaluator returns values for the request expression.",
            "The recognized in-package interval or analytic bound applies on this parameter span.",
            "This is conditional real-function evidence; the Binary64 evaluator path is not end-to-end certified."
        ]
        let observationAssumptions = [
            "Finite midpoint observation from the supplied evaluator; not an interval error bound."
        ]
        let events = trace?.spans ?? []
        // The partition already contains every span endpoint. Index each producer
        // event once instead of rescanning the full trace for every open atom.
        // Overlapping producer events are retained as an explicit conflict and
        // fail closed to unknown below.
        var eventForOpenAtom = Array<Int?>(repeating: nil, count: partition.atomCount)
        var conflictingOpenAtoms = Array(repeating: false, count: partition.atomCount)
        for (eventIndex, event) in events.enumerated() {
            guard let lowerCut = cutIndex(event.lower, in: partition.cuts),
                  let upperCut = cutIndex(event.upper, in: partition.cuts), lowerCut < upperCut else { continue }
            var openAtom = lowerCut * 2 + 1
            let lastOpenAtom = upperCut * 2 - 1
            while openAtom <= lastOpenAtom {
                if eventForOpenAtom[openAtom] != nil {
                    conflictingOpenAtoms[openAtom] = true
                } else {
                    eventForOpenAtom[openAtom] = eventIndex
                }
                openAtom += 2
            }
        }
        var pendingOpenAtoms = Array(repeating: false, count: partition.atomCount)
        for span in trace?.pendingSpans ?? [] {
            guard let lowerCut = cutIndex(span.lowerBound, in: partition.cuts),
                  let upperCut = cutIndex(span.upperBound, in: partition.cuts), lowerCut < upperCut else { continue }
            var openAtom = lowerCut * 2 + 1
            let lastOpenAtom = upperCut * 2 - 1
            while openAtom <= lastOpenAtom {
                pendingOpenAtoms[openAtom] = true
                openAtom += 2
            }
        }
        for atomIndex in 0..<partition.atomCount {
            switch try partition.atom(at: atomIndex) {
            case .point(let parameter):
                switch trace?.points[parameter] {
                case .value where trace?.emittedPointParameters.contains(parameter) == true:
                    dispositions[atomIndex] = .covered(evidence: [])
                case .value:
                    dispositions[atomIndex] = .unknown(.invalidOrMissingParameter)
                case .excluded: dispositions[atomIndex] = .excluded(evidence: [])
                case .undefined: dispositions[atomIndex] = .knownUndefined(evidence: [])
                case .unexecuted: dispositions[atomIndex] = .unexecuted(stopReasonForMissingTrace(trace, status: resultStatus))
                case .unknown, .none:
                    dispositions[atomIndex] = resultStatus == .cancelled
                        ? .unexecuted(.cancelled)
                        : .unknown(trace == nil ? .unsupported : .conditionUnknown)
                }
            case .openSpan(_, let upper):
                if conflictingOpenAtoms[atomIndex] {
                    dispositions[atomIndex] = .unknown(.invalidOrMissingParameter)
                    continue
                }
                guard let eventIndex = eventForOpenAtom[atomIndex] else {
                    if pendingOpenAtoms[atomIndex] {
                        dispositions[atomIndex] = .unexecuted(stopReasonForMissingTrace(trace, status: resultStatus))
                    } else if resultStatus == .cancelled {
                        dispositions[atomIndex] = .unexecuted(.cancelled)
                    } else {
                        dispositions[atomIndex] = .unknown(trace == nil ? .unsupported : .invalidOrMissingParameter)
                    }
                    continue
                }
                let event = events[eventIndex]
                // Segment assembly starts a new run at the break parameter, so the
                // incoming open span is disconnected while the outgoing span may remain valid.
                if trace?.breakParameters.contains(upper) == true {
                    dispositions[atomIndex] = .unknown(.singularity)
                    continue
                }
                switch event.disposition {
                case .excluded: dispositions[atomIndex] = .excluded(evidence: [])
                case .knownUndefined: dispositions[atomIndex] = .knownUndefined(evidence: [])
                case .covered(let bound, let observed):
                    var references: [UUID] = []
                    for target in targets {
                        let metric: CurveEvidenceMetric
                        switch target.metric {
                        case .worldDistance(let frame): metric = .worldDistance(frame: frame)
                        case .screenPixels(let view): metric = .screenPixels(view: view)
                        }
                        let targetMetricMatchesProducer = viewport == nil
                            ? { if case .worldDistance = target.metric { true } else { false } }()
                            : { if case .screenPixels = target.metric { true } else { false } }()
                        guard targetMetricMatchesProducer else { continue }
                        if let bound {
                            let item = try CurveSamplingEvidence(
                                branch: branchID, atomIndex: atomIndex, metric: metric,
                                strength: .conditionalMathematicalBound, observedValue: bound,
                                provider: evaluator,
                                method: "adaptive-curve local chord interpolation bound",
                                assumptions: boundAssumptions
                            )
                            references.append(item.id)
                            evidence.append(item)
                        }
                        if let observed {
                            let item = try CurveSamplingEvidence(
                                branch: branchID, atomIndex: atomIndex, metric: metric,
                                observedValue: observed, provider: evaluator,
                                assumptions: observationAssumptions
                            )
                            references.append(item.id)
                            evidence.append(item)
                        }
                    }
                    dispositions[atomIndex] = .covered(evidence: references)
                }
            }
        }
        return (try CurveCoverageLedger.Branch(id: branchID, partition: partition,
                                               dispositions: dispositions), evidence)
    }

    private static func stopReason(_ status: CurveSamplingStatus) -> CurveCoverageReason {
        switch status {
        case .budgetExceeded: .budget
        case .cancelled: .cancelled
        case .partial(.maximumSubdivisionDepth): .depthLimit
        case .partial(.floatingPointResolution): .floatingPointResolution
        case .partial(.unresolvedCondition): .conditionUnknown
        case .partial(.unresolvedPointEvaluation): .indeterminatePointEvaluation
        case .unsupported: .unsupported
        case .partial: .singularity
        case .completed, .evaluationFailure: .invalidOrMissingParameter
        }
    }

    private static func stopReasonForMissingTrace(_ trace: CurveSamplingProducerTrace?, status: CurveSamplingStatus) -> CurveCoverageReason {
        trace == nil ? .unsupported : stopReason(status)
    }
}

public struct PiecewiseCurveSamplingContractBranchResult: Equatable, Sendable {
    public let id: CurveSamplingBranchID
    public let status: CurveSamplingContractExecutionStatus
    public let segments: [CurveSamplingContractSegment]
    public let recoverySegments: [CurveSamplingContractSegment]
    public var candidateSegments: [CurveSamplingContractSegment] { segments + recoverySegments }
    public let diagnostics: [CurveSamplingContractDiagnostic]
    public let evaluationCount: Int
    public let refinementCount: Int
    public let maximumObservedMidpointDeviation: Double?
    public let provenance: CurveSamplingContractProvenance?

    init(id: CurveSamplingBranchID, result: CurveSamplingResult?, evaluator: SamplingEvaluatorBasis) {
        self.id = id
        guard let result else {
            self.status = .unsupported("branch was not scheduled")
            self.segments = []
            self.recoverySegments = []
            self.diagnostics = []
            self.evaluationCount = 0
            self.refinementCount = 0
            self.maximumObservedMidpointDeviation = nil
            self.provenance = nil
            return
        }
        self.status = CurveSamplingContractResult.status(from: result.status)
        self.segments = result.segments.map { segment in
            CurveSamplingContractSegment(vertices: segment.samples.map {
                CurveSamplingContractVertex(x: $0.x, y: $0.y, parameter: $0.parameter)
            })
        }
        self.recoverySegments = result.recoverySegments.map { segment in
            CurveSamplingContractSegment(vertices: segment.samples.map {
                CurveSamplingContractVertex(x: $0.x, y: $0.y, parameter: $0.parameter)
            })
        }
        self.diagnostics = result.diagnostics.map(CurveSamplingContractResult.diagnostic(from:))
        self.evaluationCount = result.evaluationCount
        self.refinementCount = result.refinementCount
        self.maximumObservedMidpointDeviation = result.maximumObservedMidpointDeviation
        self.provenance = CurveSamplingContractProvenance(
            algorithmIdentifier: result.provenance.algorithmIdentifier,
            algorithmVersion: result.provenance.algorithmVersion,
            evaluator: evaluator,
            quality: result.provenance.quality,
            connectionMethod: result.provenance.connectionEvidence.rawValue
        )
    }
}

public struct PiecewiseCurveSamplingContractBasis: Hashable, Sendable {
    public let request: PiecewiseCurveSamplingContractRequest
    public let evaluator: SamplingEvaluatorBasis
    public init(request: PiecewiseCurveSamplingContractRequest) { self.request = request; self.evaluator = request.evaluator }
}

public struct PiecewiseCurveSamplingContractResult: Equatable, Sendable {
    public let contractRequest: PiecewiseCurveSamplingContractRequest
    public var basis: PiecewiseCurveSamplingContractBasis { PiecewiseCurveSamplingContractBasis(request: contractRequest) }
    public let status: CurveSamplingContractExecutionStatus
    public let branchResults: [PiecewiseCurveSamplingContractBranchResult]
    public var segments: [CurveSamplingContractSegment] { branchResults.flatMap(\.segments) }
    public var diagnostics: [CurveSamplingContractDiagnostic] { branchResults.flatMap(\.diagnostics) }
    public let evaluationCount: Int
    public let refinementCount: Int
    public let coverage: CurveCoverageLedger
    public let evidence: [CurveSamplingEvidence]
    public let assessments: [CurveQualityAssessment]
    public let outcome: CurveSamplingExecutionOutcome
    public let mappingFidelity: CurveResultMappingFidelity
    init(contractRequest: PiecewiseCurveSamplingContractRequest,
         legacyResult: PiecewiseCurveSamplingResult,
         branchResults: [PiecewiseCurveSamplingContractBranchResult],
         coverage: CurveCoverageLedger, evidence: [CurveSamplingEvidence],
         assessments: [CurveQualityAssessment], outcome: CurveSamplingExecutionOutcome,
         mappingFidelity: CurveResultMappingFidelity) {
        self.contractRequest = contractRequest
        self.status = CurveSamplingContractResult.status(from: legacyResult.status)
        self.branchResults = branchResults
        self.evaluationCount = legacyResult.evaluationCount
        self.refinementCount = legacyResult.refinementCount
        self.coverage = coverage
        self.evidence = evidence
        self.assessments = assessments
        self.outcome = outcome
        self.mappingFidelity = mappingFidelity
    }
}

/// Snapshot of existing strict sampler limits. Memory and wall time are not enforceable here.
public struct CurveSamplingBudgetSemantics: Hashable, Sendable {
    public let evaluatorCalls: Int
    public let refinementUnits: Int
    public let maximumDepth: Int
    public let outputElements: Int?

    public init(from budget: SamplingBudget) throws {
        guard budget.maximumEvaluations >= 0,
              budget.maximumSubdivisions >= 0,
              budget.maximumSubdivisionDepth >= 0,
              budget.maximumInitialSamples >= 0 else {
            throw CurveSamplingContractError.invalidBudget
        }
        evaluatorCalls = budget.maximumEvaluations
        refinementUnits = budget.maximumSubdivisions
        maximumDepth = budget.maximumSubdivisionDepth
        outputElements = nil
    }
}
