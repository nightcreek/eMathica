import Foundation
import MathSemantics
@testable import Sampling
import Testing

private final class HistoricalCallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

@Test func historicalStrategyKeepsOldProducerAndRequestBudget() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.binary(.multiply, .symbol(x), .symbol(x))
    let budget = SamplingBudget(maximumInitialSamples: 33, maximumSubdivisions: 12,
        maximumEvaluations: 40, maximumSubdivisionDepth: 5)
    let request = try CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: expression, independentVariable: x, domain: SamplingDomain(lowerBound: -1, upperBound: 1),
        domainCondition: nil, quality: .interactivePreview, budget: budget)
    let calls = HistoricalCallCounter()
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "historical-test") { _, _, value in
        calls.increment(); return .value(value * value)
    }
    let raw = HistoricalAdaptiveCurveSampler().sample(request, using: evaluator)
    let rawCalls = calls.value
    let result = SamplingEngine(strategy: .historicalBounded).sample(request, using: evaluator)
    #expect(result.provenance.algorithmIdentifier == "adaptive-curve-historical-3797e27d")
    #expect(result.evaluationCount == raw.evaluationCount)
    #expect(calls.value - rawCalls == result.evaluationCount)
    #expect(result.evaluationCount <= budget.maximumEvaluations)
    #expect(result.refinementCount <= budget.maximumSubdivisions)
    #expect(result.effectiveBudget == budget)
    #expect(result.recoverySegments.isEmpty)
    // Coalescing changes the grouping, not the observed edges or their order.
    func edgeBits(_ segments: [CurveSegment]) -> [[UInt64]] {
        segments.flatMap { segment in
            zip(segment.samples, segment.samples.dropFirst()).map { a, b in
                [a.parameter!.bitPattern, a.x.bitPattern, a.y.bitPattern,
                 b.parameter!.bitPattern, b.x.bitPattern, b.y.bitPattern]
            }
        }
    }
    #expect(edgeBits(result.segments) == edgeBits(raw.segments))
}

@Test func historicalContractReportsUnknownOpenSpansAndNoNativeCertificate() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let evaluator = SamplingEvaluationCapability(revision: 7, method: "line-test") { _, _, t in .value(t) }
    let basis = try SamplingEvaluatorBasis(identity: UUID(), revision: 7, method: "line-test")
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let target = try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame), maximumError: 0.5)
    let rawRequest = try CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: .symbol(x), independentVariable: x, domain: SamplingDomain(lowerBound: -1, upperBound: 1),
        domainCondition: nil, quality: .standard)
    let request = try CurveSamplingContractRequest(request: rawRequest, evaluator: basis, targets: [target])
    let result = try SamplingEngine(strategy: .historicalBounded).sample(request, using: evaluator)
    #expect(result.mappingFidelity == .lossy)
    #expect(result.evidence.isEmpty)
    #expect(result.assessments.allSatisfy { $0.state == .unknown })
    let branch = try #require(result.coverage.branches.first)
    #expect(branch.dispositions.contains(.unknown(.legacyHasNoCoverageRecord)))
}

@Test func historicalGuardDoesNotConnectAcrossKnownPoleAndCancellationClearsGeometry() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.binary(.divide, .number(try ExactNumber(numerator: 1)), .symbol(x))
    let request = try CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: expression, independentVariable: x, domain: SamplingDomain(lowerBound: -1, upperBound: 1),
        domainCondition: nil, quality: .standard)
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "reciprocal-test") { _, _, t in
        t == 0 ? .undefined("pole") : .value(1 / t)
    }
    let result = SamplingEngine(strategy: .historicalBounded).sample(request, using: evaluator)
    for segment in result.segments {
        for (a,b) in zip(segment.samples, segment.samples.dropFirst()) {
            let left = try #require(a.parameter); let right = try #require(b.parameter)
            #expect(!(left <= 0 && right >= 0))
        }
    }
    let cancellation = SamplingCancellation(); cancellation.cancel()
    let cancelled = SamplingEngine(strategy: .historicalBounded).sample(request, using: evaluator, cancellation: cancellation)
    #expect(cancelled.status == .cancelled)
    #expect(cancelled.segments.isEmpty)
}

@Test func frozenNarrowPeakAndCoordinateModesUseHistoricalBoundedCallbacks() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let displacement = Expr.binary(.subtract, .symbol(x), .number(try ExactNumber(numerator: 371, denominator: 1000)))
    let peak = Expr.binary(.add, .exponential(.binary(.multiply,
        .number(try ExactNumber(numerator: -1000)), .binary(.power, displacement, .number(try ExactNumber(numerator: 2))))),
        .sine(.symbol(x)))
    let budget = SamplingBudget(maximumInitialSamples: 33, maximumSubdivisions: 1000,
        maximumEvaluations: 2048, maximumSubdivisionDepth: 18)
    let viewport = try SamplingViewport(xRange: SamplingDomain(lowerBound: -3, upperBound: 3),
        yRange: SamplingDomain(lowerBound: -3, upperBound: 3), pixelWidth: 960, pixelHeight: 640)
    let request = try CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: peak, independentVariable: x, domain: SamplingDomain(lowerBound: 0, upperBound: 1),
        domainCondition: nil, quality: .standard, budget: budget, viewport: viewport)
    let counter = HistoricalCallCounter()
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "frozen-peak") { expression, _, t in
        counter.increment()
        guard expression == peak else { return .unsupported("unexpected expression") }
        return .value(exp(-1000 * (t - 0.371) * (t - 0.371)) + sin(t))
    }
    let result = SamplingEngine(strategy: .historicalBounded).sample(request, using: evaluator)
    #expect(result.status == .completed)
    #expect(!result.segments.isEmpty)
    #expect(counter.value == result.evaluationCount)
    #expect(result.evaluationCount <= 2048 && result.refinementCount <= 1000)

    let coordinateEvaluator = SamplingEvaluationCapability(revision: 1, method: "coordinate-test") { _, _, t in .value(t) }
    for definition in [CurveSamplingDefinition.parametric(x: .symbol(x), y: .symbol(x)), .polar(radius: .symbol(x))] {
        let coordinateRequest = try CurveSamplingRequest(sourceBasis: request.sourceBasis, definition: definition,
            independentVariable: x, domain: request.domain, domainCondition: nil,
            quality: .standard, budget: budget, viewport: viewport)
        let candidate = SamplingEngine(strategy: .historicalBounded).sample(coordinateRequest, using: coordinateEvaluator)
        #expect(candidate.provenance.algorithmIdentifier == "adaptive-curve-historical-3797e27d")
        #expect(candidate.evaluationCount <= budget.maximumEvaluations)
        #expect(candidate.refinementCount <= budget.maximumSubdivisions)
    }
}

@Test func historicalPiecewiseNeverOversubscribesDeduplicatedInitialBudget() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let branch = PiecewiseCurveBranch(definition: .parametric(x: .symbol(x), y: .symbol(x)),
        independentVariable: x, domain: try SamplingDomain(lowerBound: 0, upperBound: 1), domainCondition: nil)
    let request = try PiecewiseCurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        branches: [branch, branch], quality: .standard,
        budget: SamplingBudget(maximumInitialSamples: 33, maximumSubdivisions: 10, maximumEvaluations: 26, maximumSubdivisionDepth: 5))
    let calls = HistoricalCallCounter()
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "duplicate-coordinate") { _, _, t in
        calls.increment(); return .value(t)
    }
    let result = SamplingEngine(strategy: .historicalBounded).sample(request, using: evaluator)
    #expect(result.evaluationCount <= request.budget.maximumEvaluations)
    #expect(result.refinementCount <= request.budget.maximumSubdivisions)
    #expect(calls.value == result.evaluationCount)
    #expect(result.status == .completed)
    #expect(result.evaluationCount == 25)
    #expect(result.branchResults.count == 2)
    #expect(result.branchResults.first?.segments == result.branchResults.last?.segments)
    #expect(result.branchResults.first?.evaluationCount == 25)
    #expect(result.branchResults.last?.evaluationCount == 0)
}

@Test func historicalChargesConditionsAndFailsClosedForUnprovenConditionSpans() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let condition = Condition.comparison(.greaterThanOrEqual, .symbol(x), .number(try ExactNumber(numerator: 0)))
    let budget = SamplingBudget(maximumInitialSamples: 33, maximumSubdivisions: 8,
        maximumEvaluations: 32, maximumSubdivisionDepth: 5)
    let request = try CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: .symbol(x), independentVariable: x, domain: SamplingDomain(lowerBound: -1, upperBound: 1),
        domainCondition: condition, quality: .interactivePreview, budget: budget)
    let calls = HistoricalCallCounter()
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "condition-count",
        evaluate: { _, _, t in calls.increment(); return .value(t) },
        evaluateCondition: { _, _, t in
            calls.increment()
            let evidence = SamplingConditionEvidence.binary64PointObservation(method: "condition-count")
            return t >= 0 ? .satisfied(evidence) : .rejected(evidence)
        })
    let result = SamplingEngine(strategy: .historicalBounded).sampleWithBoundedUniformFallback(request, using: evaluator)
    #expect(calls.value == result.evaluationCount)
    #expect(result.evaluationCount <= budget.maximumEvaluations)
    #expect(result.refinementCount <= budget.maximumSubdivisions)
    for segment in result.segments {
        #expect(segment.samples.allSatisfy { ($0.parameter ?? -.infinity) >= 0 })
    }
    #expect(result.recoverySegments.isEmpty)
    #expect(result.status != .completed)
}

@Test func historicalParametricCertificateBoundsRealChordsWithoutNewEvaluations() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let x = Expr.cosine(.symbol(t)); let y = Expr.sine(.symbol(t))
    let raw = try CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        definition: .parametric(x: x, y: y), independentVariable: t,
        domain: SamplingDomain(lowerBound: 0, upperBound: 2 * .pi), domainCondition: nil, quality: .highQuality)
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let target = try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame), maximumError: 0.04,
        minimumEvidenceStrength: .conditionalMathematicalBound)
    let basis = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "historical-cert-circle")
    let request = try CurveSamplingContractRequest(request: raw, evaluator: basis, targets: [target])
    let counter = HistoricalCallCounter()
    let evaluator = SamplingEvaluationCapability(revision: 1, method: basis.method) { expression, _, p in
        counter.increment()
        return expression == x ? .value(cos(p)) : expression == y ? .value(sin(p)) : .unsupported("unexpected expression")
    }
    let engine = SamplingEngine(strategy: .historicalBounded)
    let before = engine.sample(raw, using: evaluator)
    let result = try engine.sample(request, using: evaluator)
    #expect(result.evaluationCount == before.evaluationCount)
    #expect(counter.value == 2 * before.evaluationCount)
    #expect(result.assessments.first?.state == .meets)
    #expect(result.evidence.count == (before.segments.first?.samples.count ?? 0) - 1)
    #expect(result.evidence.allSatisfy { $0.strength == .conditionalMathematicalBound })
    let strict = try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame), maximumError: 0.04)
    #expect(CurveSamplingQualityEvaluator.assess(target: strict, evidence: result.evidence,
                                                  coverage: result.coverage).state == .unknown)
    #expect(result.provenance.algorithmIdentifier == "adaptive-curve-historical-3797e27d")
}

@Test func historicalParametricCertificateCannotPassAnAliasedSine() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let x = Expr.symbol(t)
    let angle = Expr.binary(.multiply, .binary(.multiply, .number(try ExactNumber(numerator: 128)), .pi), x)
    let y = Expr.sine(angle)
    let raw = try CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        definition: .parametric(x: x, y: y), independentVariable: t,
        domain: SamplingDomain(lowerBound: 0, upperBound: 1), domainCondition: nil, quality: .interactivePreview)
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let target = try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame), maximumError: 0.05,
        minimumEvidenceStrength: .conditionalMathematicalBound)
    let basis = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "historical-cert-alias")
    let request = try CurveSamplingContractRequest(request: raw, evaluator: basis, targets: [target])
    let evaluator = SamplingEvaluationCapability(revision: 1, method: basis.method) { expression, _, p in
        expression == x ? .value(p) : expression == y ? .value(sin(128 * .pi * p)) : .unsupported("unexpected expression")
    }
    let result = try SamplingEngine(strategy: .historicalBounded).sample(request, using: evaluator)
    #expect(result.status == .completed)
    #expect(!result.segments.isEmpty)
    #expect(result.assessments.first?.state != .meets)
}

@Test func historicalSelectionPreservesExistingMixedImplicitPiecewiseExecution() throws {
    let (scopeX, xDecl) = try SymbolScope().addingDeclaration(named: "x")
    let (scope, yDecl) = try scopeX.addingDeclaration(named: "y")
    let x = try scope.symbol(for: xDecl); let y = try scope.symbol(for: yDecl)
    let domain = try SamplingDomain(lowerBound: -1, upperBound: 1)
    let basis = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "mixed-preserve")
    let contract = try PiecewiseCurveSamplingContractRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        branches: [
            .init(id: CurveSamplingBranchID(rawValue: UUID()), definition: .explicit(.symbol(x)),
                  independentVariable: x, domain: domain, domainCondition: nil),
            .init(id: CurveSamplingBranchID(rawValue: UUID()), definition: .implicit(.symbol(y), secondaryVariable: y),
                  independentVariable: x, domain: domain, domainCondition: nil)
        ], quality: .interactivePreview, evaluator: basis,
        targets: [try CurveSamplingQualityTarget(metric: .worldDistance(frame: SamplingCoordinateFrameID(rawValue: UUID())),
                                                 maximumError: 0.1)])
    let evaluator = SamplingEvaluationCapability(revision: 1, method: basis.method,
        evaluate: { _, _, p in .value(p) }, evaluate2D: { _, _, _, _, v in .value(v) })
    let historical = SamplingEngine(strategy: .historicalBounded)
    let current = SamplingEngine(strategy: .experimentalCurrentV2)
    #expect(historical.sample(contract.executionRequest, using: evaluator)
        == current.sample(contract.executionRequest, using: evaluator))
    let a = try historical.sample(contract, using: evaluator)
    let b = try current.sample(contract, using: evaluator)
    #expect(a.outcome == b.outcome)
    #expect(a.branchResults == b.branchResults)
    func normalizingCoverage(_ coverage: CurveCoverageLedger) throws -> [CurveCoverageLedger.Branch] {
        try coverage.branches.map { branch in
            let dispositions = branch.dispositions.map { disposition -> CurveCoverageDisposition in
                switch disposition {
                case .covered: .covered(evidence: [])
                case .excluded: .excluded(evidence: [])
                case .knownUndefined: .knownUndefined(evidence: [])
                default: disposition
                }
            }
            return try CurveCoverageLedger.Branch(id: branch.id, partition: branch.partition, dispositions: dispositions)
        }
    }
    let normalizedA = try normalizingCoverage(a.coverage)
    let normalizedB = try normalizingCoverage(b.coverage)
    #expect(normalizedA == normalizedB)
    #expect(a.evaluationCount == b.evaluationCount)
}
