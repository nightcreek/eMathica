import Foundation
import MathSemantics
@testable import Sampling
import Testing

private final class FallbackFault: @unchecked Sendable {
    private let lock = NSLock()
    private var shouldFail = true

    func evaluate(_ value: Double) -> SamplingPointEvaluation {
        lock.lock()
        defer { lock.unlock() }
        if shouldFail {
            shouldFail = false
            return .budgetExceeded
        }
        return .value(sin(24 * value))
    }
}

private final class CancellationAfterFallbackStarts: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    let cancellation = SamplingCancellation()

    func evaluate(_ value: Double) -> SamplingPointEvaluation {
        lock.lock()
        calls += 1
        let current = calls
        lock.unlock()
        if current == 1 { return .budgetExceeded }
        if current == 2 { cancellation.cancel() }
        return .value(value)
    }

    var callCount: Int {
        lock.lock(); defer { lock.unlock() }; return calls
    }
}

@Test func scalarEngineUsesBoundedUniformFallbackAfterPrimaryBudgetFailure() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.sine(.binary(.multiply, .number(try ExactNumber(numerator: 24)), .symbol(x)))
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: expression,
        independentVariable: x,
        domain: try SamplingDomain(lowerBound: 0, upperBound: 1),
        domainCondition: nil,
        quality: .interactivePreview,
        budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 24,
                               maximumEvaluations: 200, maximumSubdivisionDepth: 8)
    )
    let fault = FallbackFault()
    let capability = SamplingEvaluationCapability(revision: 1, method: "one-shot-budget-fault") { _, _, value in
        fault.evaluate(value)
    }

    let result = SamplingEngine().sampleWithBoundedUniformFallback(request, using: capability)

    #expect(result.provenance.algorithmIdentifier == "adaptive-curve+bounded-uniform-fallback")
    #expect(result.basis.request == request)
    #expect(result.status == .budgetExceeded(.maximumEvaluations))
    #expect(!result.candidateSegments.isEmpty)
    #expect(result.segments.isEmpty)
    #expect(!result.recoverySegments.isEmpty)
    #expect(result.evaluationCount <= result.effectiveBudget.maximumEvaluations)
    #expect(result.refinementCount <= result.effectiveBudget.maximumSubdivisions)
    #expect(result.maximumObservedMidpointDeviation == nil)
}

@Test func preCancelledSamplingNeverStartsFallback() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.symbol(x)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: expression,
        independentVariable: x,
        domain: try SamplingDomain(lowerBound: 0, upperBound: 1),
        domainCondition: nil,
        quality: .interactivePreview
    )
    let capability = SamplingEvaluationCapability(revision: 1, method: "pre-cancelled") { _, _, value in
        .value(value)
    }
    let cancellation = SamplingCancellation()
    cancellation.cancel()

    let result = SamplingEngine().sampleWithBoundedUniformFallback(request, using: capability, cancellation: cancellation)

    #expect(result.status == .cancelled)
    #expect(result.provenance.algorithmIdentifier != "adaptive-curve+bounded-uniform-fallback")
}

@Test func cancellationDuringFallbackStopsImmediately() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: .symbol(x), independentVariable: x,
        domain: try SamplingDomain(lowerBound: 0, upperBound: 1), domainCondition: nil,
        quality: .interactivePreview,
        budget: SamplingBudget(maximumInitialSamples: 9, maximumSubdivisions: 50,
                               maximumEvaluations: 100, maximumSubdivisionDepth: 8)
    )
    let fault = CancellationAfterFallbackStarts()
    let capability = SamplingEvaluationCapability(revision: 1, method: "cancel-during-fallback") { _, _, value in
        fault.evaluate(value)
    }

    let result = SamplingEngine().sampleWithBoundedUniformFallback(request, using: capability, cancellation: fault.cancellation)

    #expect(result.status == .cancelled)
    #expect(result.provenance.algorithmIdentifier == "adaptive-curve+bounded-uniform-fallback")
    #expect(fault.callCount == 2)
    #expect(result.evaluationCount == 2)
}

@Test func legalEmptyDomainDoesNotTriggerFallback() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: .symbol(x),
        independentVariable: x,
        domain: try SamplingDomain(lowerBound: 0, upperBound: 1),
        domainCondition: .comparison(.greaterThan, .symbol(x), .number(try ExactNumber(numerator: 1))),
        quality: .interactivePreview
    )
    let evidence = SamplingConditionEvidence.binary64PointObservation(method: "empty-domain-fixture")
    let capability = SamplingEvaluationCapability(
        revision: 1, method: "empty-condition-domain",
        evaluate: { _, _, value in .value(value) },
        evaluateCondition: { _, _, _ in .rejected(evidence) }
    )

    let result = SamplingEngine().sampleWithBoundedUniformFallback(request, using: capability)

    #expect(result.segments.isEmpty)
    #expect(result.provenance.algorithmIdentifier == "adaptive-curve")
    #expect(result.status == .completed)
}

@Test func unsupportedEvaluatorFailureIsNotMaskedByFallback() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: .symbol(x), independentVariable: x,
        domain: try SamplingDomain(lowerBound: 0, upperBound: 1), domainCondition: nil,
        quality: .interactivePreview
    )
    for (method, evaluation, expected) in [
        ("unsupported", SamplingPointEvaluation.unsupported("missing evaluator"), CurveSamplingStatus.unsupported("missing evaluator")),
        ("failure", SamplingPointEvaluation.failure("evaluator crashed"), CurveSamplingStatus.evaluationFailure("evaluator crashed")),
    ] {
        let capability = SamplingEvaluationCapability(revision: 1, method: method) { _, _, _ in evaluation }
        let result = SamplingEngine().sampleWithBoundedUniformFallback(request, using: capability)
        #expect(result.status == expected)
        #expect(result.provenance.algorithmIdentifier == "adaptive-curve")
    }
}

@Test func fallbackLocalRefinementImprovesSteepRegionAcrossPasses() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    // Sharp Gaussian peak at x=0.5 that triggers fallback when primary budget is tiny.
    let offset = Expr.binary(.subtract, .symbol(x), .number(try ExactNumber(numerator: 1, denominator: 2)))
    let exponent = Expr.binary(.multiply, .number(try ExactNumber(numerator: -400)),
                               .binary(.power, offset, .number(try ExactNumber(numerator: 2))))
    let expression = Expr.exponential(exponent)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: expression,
        independentVariable: x,
        domain: try SamplingDomain(lowerBound: 0, upperBound: 1),
        domainCondition: nil,
        quality: .highQuality,
        budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 1,
                               maximumEvaluations: 20, maximumSubdivisionDepth: 1)
    )
    let capability = SamplingEvaluationCapability(revision: 1, method: "steep-gaussian-fallback") { _, _, value in
        let d = value - 0.5
        return .value(exp(-400 * d * d))
    }
    let result = SamplingEngine().sampleWithBoundedUniformFallback(request, using: capability)
    #expect(result.provenance.algorithmIdentifier == "adaptive-curve+bounded-uniform-fallback")
    #expect(!result.recoverySegments.isEmpty)
    #expect(result.evaluationCount <= result.effectiveBudget.maximumEvaluations)

    // Verify dense chord error across recoverySegments is well below tolerance on the peak.
    var maxError = 0.0
    for segment in result.recoverySegments {
        for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
            let midX = (left.x + right.x) * 0.5
            let chordY = (left.y + right.y) * 0.5
            let d = midX - 0.5
            maxError = max(maxError, abs(exp(-400 * d * d) - chordY))
        }
    }
    #expect(maxError <= SamplingQuality.highQuality.maximumMidpointDeviation)
}

@Test func steepPowerTwentyCoversBothVisibleBranchesOverAsymmetricDomain() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.binary(.power, .symbol(x), .number(try ExactNumber(numerator: 20)))
    let domain = try SamplingDomain(lowerBound: -7, upperBound: 6)
    let viewport = try SamplingViewport(
        xRange: domain,
        yRange: try SamplingDomain(lowerBound: -5, upperBound: 5),
        pixelWidth: 860,
        pixelHeight: 360
    )
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: expression,
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .interactivePreview,
        budget: SamplingBudget(maximumInitialSamples: 9, maximumSubdivisions: 512,
                               maximumEvaluations: 1_024, maximumSubdivisionDepth: 12),
        viewport: viewport
    )
    let capability = SamplingEvaluationCapability(revision: 1, method: "x-pow-20") { _, _, value in
        .value(pow(value, 20))
    }
    let result = SamplingEngine().sample(request, using: capability)
    let allSamples = result.segments.flatMap(\.samples)
    let hasNegativeVisibleBranch = allSamples.contains { $0.x <= -1.0 && $0.y >= 1.0 && $0.y <= 5.0 }
    let hasPositiveVisibleBranch = allSamples.contains { $0.x >= 1.0 && $0.y >= 1.0 && $0.y <= 5.0 }
    print("POWER_20 status=\(result.status) segments=\(result.segments.count) points=\(allSamples.count) minX=\(allSamples.map(\.x).min() ?? .nan) maxX=\(allSamples.map(\.x).max() ?? .nan) negBranch=\(hasNegativeVisibleBranch) posBranch=\(hasPositiveVisibleBranch)")
    #expect(hasNegativeVisibleBranch)
    #expect(hasPositiveVisibleBranch)
}
