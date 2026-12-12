import Foundation
import DocumentModel
import MathSemantics
import NumericalComputation
import Sampling

/// Adapts Plane's bounded evaluator while keeping a stable identity for this evaluator instance.
public struct PlaneScalarSamplingAdapter: Sendable {
    public let evaluatorRevision: UInt64
    public let evaluatorIdentity: UUID
    private let evaluator: RealScalarEvaluator
    private let constantBindings: [Symbol: Double]

    public init(
        evaluator: RealScalarEvaluator = RealScalarEvaluator(),
        revision: UInt64,
        identity: UUID = UUID(),
        constantBindings: [Symbol: Double] = [:]
    ) {
        self.evaluator = evaluator
        evaluatorRevision = revision
        evaluatorIdentity = identity
        self.constantBindings = constantBindings
    }

    public var contractBasis: SamplingEvaluatorBasis {
        try! SamplingEvaluatorBasis(identity: evaluatorIdentity, revision: evaluatorRevision, method: "bounded-binary64-real")
    }

    public var capability: SamplingEvaluationCapability {
        let evaluator = self.evaluator
        let constants = self.constantBindings
        let compiledCache = PlaneCompiledScalarCache(budget: evaluator.budget)
        let conditionEvaluator = RealConditionEvaluator(scalarEvaluator: evaluator)
        @Sendable func mapFallback(_ result: RealScalarEvaluation) -> SamplingPointEvaluation {
            switch result {
            case .value(let value): .value(value)
            case .undefined(let reason): .undefined(String(describing: reason))
            case .numericalFailure: .indeterminate("non-finite or unrepresentable real result")
            case .unsupported(let reason): .unsupported(String(describing: reason))
            case .budgetExceeded: .budgetExceeded
            }
        }
        return SamplingEvaluationCapability(revision: evaluatorRevision, method: "bounded-binary64-real",
            evaluate: { expression, variable, value in
                if let program = compiledCache.program(for: expression, first: variable, constants: constants) {
                    return program.evaluate(first: value)
                }
                var bindings = constants
                bindings[variable] = value
                return mapFallback(evaluator.evaluate(expression, bindings: bindings))
            },
            evaluateBatch: { expression, variable, values in
                if let program = compiledCache.program(for: expression, first: variable, constants: constants) {
                    return values.map { program.evaluate(first: $0) }
                }
                return values.map { value in
                    var bindings = constants
                    bindings[variable] = value
                    return mapFallback(evaluator.evaluate(expression, bindings: bindings))
                }
            },
            evaluateCondition: { condition, variable, value in
                let evidence = SamplingConditionEvidence.binary64PointObservation(method: "bounded-binary64-real-condition")
                var bindings = constants
                bindings[variable] = value
                return switch conditionEvaluator.evaluate(condition, bindings: bindings) {
                case .observed(true): .satisfied(evidence)
                case .observed(false): .rejected(evidence)
                case .undefined(let reason): .undefined(String(describing: reason))
                case .unsupported(let reason): .unsupported(String(describing: reason))
                case .numericalFailure: .failure("condition evaluation produced a non-finite or unrepresentable value")
                case .budgetExceeded: .budgetExceeded
                }
            },
            evaluate2D: { expression, firstVar, firstVal, secondVar, secondVal in
                if let program = compiledCache.program(for: expression, first: firstVar, second: secondVar, constants: constants) {
                    return program.evaluate(first: firstVal, second: secondVal)
                }
                var bindings = constants
                bindings[firstVar] = firstVal
                bindings[secondVar] = secondVal
                return mapFallback(evaluator.evaluate(expression, bindings: bindings))
            })
    }
}

/// Plane retains request freshness and result acceptance; Sampling supplies native candidate evidence.
public struct PlaneCurveSamplingConsumer: Sendable {
    public private(set) var definition: CurveSamplingDefinition
    public private(set) var independentVariable: Symbol
    public private(set) var domain: SamplingDomain
    public private(set) var domainCondition: Condition?
    public private(set) var quality: SamplingQuality
    public private(set) var budget: SamplingBudget
    public private(set) var sourceBasis: SamplingSourceBasis
    public private(set) var evaluator: SamplingEvaluatorBasis
    public private(set) var viewport: SamplingViewport?
    public private(set) var viewSnapshot: SamplingViewSnapshotID?
    private var targetIdentity: UUID
    public private(set) var acceptedResult: CurveSamplingContractResult?

    public var expression: Expr { definition.primaryExpression }

    public init(expression: Expr, independentVariable: Symbol, domain: SamplingDomain, domainCondition: Condition?,
                quality: SamplingQuality, budget: SamplingBudget = SamplingBudget(), sourceIdentity: UUID = UUID(),
                sourceRevision: DocumentRevision = .initial, evaluator: SamplingEvaluatorBasis,
                viewport: SamplingViewport? = nil) {
        self.init(definition: .explicit(expression), independentVariable: independentVariable, domain: domain,
                  domainCondition: domainCondition, quality: quality, budget: budget, sourceIdentity: sourceIdentity,
                  sourceRevision: sourceRevision, evaluator: evaluator, viewport: viewport)
    }

    public init(definition: CurveSamplingDefinition, independentVariable: Symbol, domain: SamplingDomain,
                domainCondition: Condition?, quality: SamplingQuality, budget: SamplingBudget = SamplingBudget(),
                sourceIdentity: UUID = UUID(), sourceRevision: DocumentRevision = .initial,
                evaluator: SamplingEvaluatorBasis, viewport: SamplingViewport? = nil) {
        self.definition = definition
        self.independentVariable = independentVariable
        self.domain = domain
        self.domainCondition = domainCondition
        self.quality = quality
        self.budget = budget
        self.sourceBasis = SamplingSourceBasis(sourceIdentity: sourceIdentity, revision: sourceRevision.rawValue)
        self.evaluator = evaluator
        self.viewport = viewport
        self.viewSnapshot = viewport == nil ? nil : SamplingViewSnapshotID(rawValue: UUID())
        self.targetIdentity = UUID()
        self.acceptedResult = nil
    }

    public init(expression: Expr, independentVariable: Symbol, domain: SamplingDomain, domainCondition: Condition?,
                quality: SamplingQuality, budget: SamplingBudget = SamplingBudget(), sourceIdentity: UUID = UUID(),
                sourceRevision: DocumentRevision = .initial, evaluatorRevision: UInt64, viewport: SamplingViewport? = nil) {
        self.init(definition: .explicit(expression), independentVariable: independentVariable, domain: domain,
            domainCondition: domainCondition, quality: quality, budget: budget, sourceIdentity: sourceIdentity,
            sourceRevision: sourceRevision,
            evaluator: try! SamplingEvaluatorBasis(identity: sourceIdentity, revision: evaluatorRevision, method: "bounded-binary64-real"),
            viewport: viewport)
    }

    public init(definition: CurveSamplingDefinition, independentVariable: Symbol, domain: SamplingDomain,
                domainCondition: Condition?, quality: SamplingQuality, budget: SamplingBudget = SamplingBudget(),
                sourceIdentity: UUID = UUID(), sourceRevision: DocumentRevision = .initial,
                evaluatorRevision: UInt64, viewport: SamplingViewport? = nil) {
        self.init(definition: definition, independentVariable: independentVariable, domain: domain,
            domainCondition: domainCondition, quality: quality, budget: budget, sourceIdentity: sourceIdentity,
            sourceRevision: sourceRevision,
            evaluator: try! SamplingEvaluatorBasis(identity: sourceIdentity, revision: evaluatorRevision, method: "bounded-binary64-real"),
            viewport: viewport)
    }

    public func request() throws -> CurveSamplingContractRequest {
        let target: CurveSamplingQualityTarget
        if let viewSnapshot {
            target = try CurveSamplingQualityTarget(id: targetIdentity, metric: .screenPixels(view: viewSnapshot), maximumError: quality.maximumPixelDeviation,
                                                   minimumEvidenceStrength: .finiteDiagnostic)
        } else {
            target = try CurveSamplingQualityTarget(id: targetIdentity, metric: .worldDistance(frame: SamplingCoordinateFrameID(rawValue: sourceBasis.sourceIdentity)),
                                                   maximumError: quality.maximumMidpointDeviation,
                                                   minimumEvidenceStrength: .finiteDiagnostic)
        }
        return try CurveSamplingContractRequest(sourceBasis: sourceBasis, definition: definition,
            independentVariable: independentVariable, domain: domain, domainCondition: domainCondition,
            quality: quality, budget: budget, viewport: viewport, evaluator: evaluator, targets: [target], viewSnapshot: viewSnapshot)
    }

    public func sample(using capability: SamplingEvaluationCapability,
                       cancellation: SamplingCancellation = SamplingCancellation(),
                       strategy: CurveSamplingStrategy = .historicalBounded) throws -> CurveSamplingContractResult {
        try SamplingEngine(strategy: strategy).sample(request(), using: capability, cancellation: cancellation)
    }

    @discardableResult
    public mutating func accept(_ result: CurveSamplingContractResult) throws -> PlaneSamplingAcceptance {
        guard result.contractRequest == (try request()) else { return .stale }
        acceptedResult = result
        return .accepted
    }

    public mutating func update(expression: Expr, independentVariable: Symbol, domain: SamplingDomain,
                                domainCondition: Condition?, quality: SamplingQuality, budget: SamplingBudget,
                                sourceRevision: DocumentRevision, evaluatorRevision: UInt64, sourceIdentity: UUID? = nil) {
        update(definition: .explicit(expression), independentVariable: independentVariable, domain: domain,
            domainCondition: domainCondition, quality: quality, budget: budget, sourceRevision: sourceRevision,
            evaluator: try! SamplingEvaluatorBasis(identity: evaluator.identity, revision: evaluatorRevision, method: evaluator.method),
            viewport: viewport, sourceIdentity: sourceIdentity)
    }

    public mutating func update(definition: CurveSamplingDefinition, independentVariable: Symbol, domain: SamplingDomain,
                                domainCondition: Condition?, quality: SamplingQuality, budget: SamplingBudget,
                                sourceRevision: DocumentRevision, evaluatorRevision: UInt64, viewport: SamplingViewport?,
                                sourceIdentity: UUID? = nil) {
        update(definition: definition, independentVariable: independentVariable, domain: domain,
            domainCondition: domainCondition, quality: quality, budget: budget, sourceRevision: sourceRevision,
            evaluator: try! SamplingEvaluatorBasis(identity: evaluator.identity, revision: evaluatorRevision, method: evaluator.method),
            viewport: viewport, sourceIdentity: sourceIdentity)
    }

    public mutating func update(definition: CurveSamplingDefinition, independentVariable: Symbol, domain: SamplingDomain,
                                domainCondition: Condition?, quality: SamplingQuality, budget: SamplingBudget,
                                sourceRevision: DocumentRevision, evaluator: SamplingEvaluatorBasis,
                                viewport: SamplingViewport?, sourceIdentity: UUID? = nil) {
        self.definition = definition
        self.independentVariable = independentVariable
        self.domain = domain
        self.domainCondition = domainCondition
        self.quality = quality
        self.budget = budget
        self.viewport = viewport
        self.viewSnapshot = viewport == nil ? nil : SamplingViewSnapshotID(rawValue: UUID())
        self.targetIdentity = UUID()
        self.sourceBasis = SamplingSourceBasis(sourceIdentity: sourceIdentity ?? sourceBasis.sourceIdentity, revision: sourceRevision.rawValue)
        self.evaluator = evaluator
        self.acceptedResult = nil
    }
}

public enum PlaneSamplingAcceptance: Equatable, Sendable { case accepted, stale }
