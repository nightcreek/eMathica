import Foundation
import MathSemantics
@testable import Sampling
import Testing

private final class LeafCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var total = 0
    func add() { lock.lock(); total += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return total }
}

private func leafFixture(_ evaluations: Int, condition: Condition? = nil) throws -> (CurveSamplingRequest, Symbol) {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let request = try CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: .symbol(x), independentVariable: x, domain: SamplingDomain(lowerBound: 0, upperBound: 1),
        domainCondition: condition, quality: .interactivePreview,
        budget: SamplingBudget(maximumInitialSamples: 33, maximumSubdivisions: 20,
                               maximumEvaluations: evaluations, maximumSubdivisionDepth: 8))
    return (request, x)
}

@Test func historicalSeedOnlyAndBudgetStoppedLeavesDoNotInferOtherEdges() throws {
    let (seedOnly, _) = try leafFixture(9)
    let counter = LeafCounter()
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "leaf-budget") { _, _, x in
        counter.add(); return .value(x)
    }
    let sampler = SamplingEngine(strategy: .historicalBounded)
    let seedResult = sampler.sample(seedOnly, using: evaluator)
    #expect(seedResult.status == .budgetExceeded(.maximumEvaluations))
    #expect(seedResult.evaluationCount == 9)
    #expect(seedResult.segments.isEmpty)
    let (oneLeaf, _) = try leafFixture(10)
    let partial = sampler.sample(oneLeaf, using: evaluator)
    #expect(partial.status == .budgetExceeded(.maximumEvaluations))
    #expect(partial.evaluationCount == 10)
    #expect(counter.value == 19)
    let leaf = try #require(partial.segments.first)
    #expect(partial.segments.count == 1)
    #expect(leaf.samples.map(\.parameter) == [0.0, 0.125])
    #expect(partial.refinementCount == 0)
    #expect(partial.recoverySegments.isEmpty)
}

@Test func historicalConditionLeavesRequireExistingWholeIntervalProof() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let zero = Expr.number(try ExactNumber(numerator: 0))
    let condition = Condition.comparison(.greaterThanOrEqual, .symbol(x), zero)
    let request = try CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: .symbol(x), independentVariable: x, domain: SamplingDomain(lowerBound: 0, upperBound: 1),
        domainCondition: condition, quality: .interactivePreview,
        budget: SamplingBudget(maximumInitialSamples: 33, maximumSubdivisions: 20, maximumEvaluations: 64, maximumSubdivisionDepth: 8))
    let counter = LeafCounter()
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "leaf-condition",
        evaluate: { _, _, t in counter.add(); return .value(t) },
        evaluateCondition: { _, _, _ in
            counter.add(); return .satisfied(.binary64PointObservation(method: "leaf-condition"))
        })
    let sampler = SamplingEngine(strategy: .historicalBounded)
    let result = sampler.sample(request, using: evaluator)
    #expect(!result.segments.isEmpty)
    #expect(result.segments.contains { $0.samples.first?.parameter == 0 })
    #expect(result.segments.allSatisfy { $0.samples.count >= 2 && $0.samples.allSatisfy { ($0.parameter ?? -1) >= 0 } })
    #expect(counter.value == result.evaluationCount)
    let unknown = try CurveSamplingRequest(sourceBasis: request.sourceBasis, expression: .symbol(x),
        independentVariable: x, domain: request.domain, domainCondition: .isDefined(.symbol(x)),
        quality: request.quality, budget: request.budget)
    let notProven = sampler.sample(unknown, using: evaluator)
    #expect(notProven.segments.isEmpty)
    #expect(notProven.status != .completed)
}

@Test func historicalCancellationAndProviderFailureClearPreviouslyAcceptedLeaves() throws {
    let (request, _) = try leafFixture(64)
    let cancellation = SamplingCancellation()
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "leaf-cancel") { _, _, t in
        if t == 0.1875 { cancellation.cancel() }
        return .value(t)
    }
    let sampler = SamplingEngine(strategy: .historicalBounded)
    let cancelled = sampler.sample(request, using: evaluator, cancellation: cancellation)
    #expect(cancelled.status == .cancelled)
    #expect(cancelled.segments.isEmpty)
    let failing = SamplingEvaluationCapability(revision: 1, method: "leaf-failure") { _, _, t in
        t == 0.1875 ? .unsupported("provider cannot evaluate") : .value(t)
    }
    let failed = sampler.sample(request, using: failing)
    #expect(failed.segments.isEmpty)
    #expect(failed.status != .completed)
    let globallyFailing = SamplingEvaluationCapability(revision: 1, method: "leaf-global-failure") { _, _, t in
        t == 0.1875 ? .failure("provider failure") : .value(t)
    }
    let failedGlobally = sampler.sample(request, using: globallyFailing)
    #expect(failedGlobally.segments.isEmpty)
    #expect(failedGlobally.status != .completed)
    #expect(SamplingEngine().strategy == .experimentalCurrentV2)
}

@Test func historicalUndefinedObservationCannotBeBridgedByAnotherLeaf() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let request = try CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: .symbol(x), independentVariable: x, domain: SamplingDomain(lowerBound: 0, upperBound: 1),
        domainCondition: nil, quality: .interactivePreview,
        budget: SamplingBudget(maximumInitialSamples: 33, maximumSubdivisions: 200, maximumEvaluations: 2048, maximumSubdivisionDepth: 8))
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "leaf-hole") { _, _, t in
        t == 0.125 ? .undefined("observed hole") : .value(t)
    }
    let result = SamplingEngine(strategy: .historicalBounded).sample(request, using: evaluator)
    #expect(!result.segments.isEmpty)
    for segment in result.segments {
        #expect(segment.samples.count >= 2)
        let a = try #require(segment.samples.first?.parameter)
        let b = try #require(segment.samples.last?.parameter)
        #expect(!(a <= 0.125 && b >= 0.125))
    }
}

@Test func historicalPiecewiseCancellationClearsPreviouslyCompletedBranchLeaves() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let branches = try [(0.0,1.0),(1.0,2.0)].map { lo, hi in
        PiecewiseCurveBranch(definition: .explicit(.symbol(x)), independentVariable: x,
            domain: try SamplingDomain(lowerBound: lo, upperBound: hi), domainCondition: nil)
    }
    let request = try PiecewiseCurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        branches: branches, quality: .interactivePreview,
        budget: SamplingBudget(maximumInitialSamples: 33, maximumSubdivisions: 20,
                               maximumEvaluations: 128, maximumSubdivisionDepth: 8))
    let cancellation = SamplingCancellation()
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "leaf-branch-cancel") { _, _, t in
        if t == 1.5 { cancellation.cancel() }; return .value(t)
    }
    let result = SamplingEngine(strategy: .historicalBounded).sample(request, using: evaluator, cancellation: cancellation)
    #expect(result.status == .cancelled)
    #expect(!result.branchResults.isEmpty)
    #expect(result.branchResults.allSatisfy { $0.segments.isEmpty })
}

@Test func historicalBudgetLeafContractRemainsLossyWithUnknownOpenSpans() throws {
    let (legacyRequest, _) = try leafFixture(10)
    let basis = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "leaf-contract")
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let target = try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame), maximumError: 0.5)
    let contract = try CurveSamplingContractRequest(request: legacyRequest, evaluator: basis, targets: [target])
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "leaf-contract") { _, _, t in .value(t) }
    let result = try SamplingEngine(strategy: .historicalBounded).sample(contract, using: evaluator)
    #expect(result.outcome == .budgetExceeded)
    #expect(!result.segments.isEmpty)
    #expect(result.mappingFidelity == .lossy)
    #expect(result.evidence.isEmpty)
    #expect(result.assessments.allSatisfy { $0.state == .unknown })
    let branch = try #require(result.coverage.branches.first)
    #expect(branch.dispositions.contains(.unknown(.legacyHasNoCoverageRecord)))
}

@Test func historicalCoalescingPreservesLiteralEdgeSequenceWithoutBridging() throws {
    func point(_ t: Double, y: Double = 0) -> CurveSample {
        CurveSample(x: 0, y: y, parameter: t)
    }
    let minusZero = point(1, y: -0.0), plusZero = point(1, y: 0.0)
    let leaves = [
        CurveSegment(samples: [point(0), point(0.5)]),
        CurveSegment(samples: [point(0.5), minusZero]),
        CurveSegment(samples: [plusZero, point(1.5)]),
        CurveSegment(samples: [point(2), point(3)])
    ]
    let runs = HistoricalCurveSafety.coalescedObservedLeaves(leaves)
    #expect(runs.map { $0.samples.count } == [3, 2, 2])
    func edges(_ runs: [CurveSegment]) -> [[UInt64]] {
        runs.flatMap { run in
            zip(run.samples, run.samples.dropFirst()).map { a, b in
                [a.parameter!.bitPattern, a.x.bitPattern, a.y.bitPattern,
                 b.parameter!.bitPattern, b.x.bitPattern, b.y.bitPattern]
            }
        }
    }
    #expect(edges(runs) == edges(leaves))
}

@Test func historicalLocalIndeterminacyRetainsBothKnownSidesWithoutBridging() throws {
    let (request, _) = try leafFixture(256)
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "leaf-indeterminate") { _, _, t in
        t == 0.125 ? .indeterminate("point-local uncertainty") : .value(t)
    }
    let result = SamplingEngine(strategy: .historicalBounded).sample(request, using: evaluator)
    #expect(result.status == .partial(.unresolvedPointEvaluation))
    #expect(result.diagnostics.contains { if case .pointEvaluationIndeterminate = $0.kind { true } else { false } })
    #expect(result.segments.count == 2)
    #expect(result.segments.contains { $0.samples.allSatisfy { ($0.parameter ?? 1) < 0.125 } })
    #expect(result.segments.contains { $0.samples.allSatisfy { ($0.parameter ?? 0) > 0.125 } })
}
