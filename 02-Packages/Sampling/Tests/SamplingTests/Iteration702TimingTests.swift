import Foundation
#if canImport(Darwin)
import Darwin
#endif
import MathSemantics
@testable import Sampling
import Testing

/// Sampler-only timing fixture shared with the Iteration 701 detached worktree.
/// The test logs raw per-call wall and process-CPU durations for independent runs.
@Test func measuresAffineSquareRootBoundaryCost() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let cusp = Expr.binary(.multiply,
        .number(try ExactNumber(numerator: 100)),
        .binary(.power,
            .binary(.subtract, variable, .number(try ExactNumber(numerator: 3, denominator: 8))),
            .number(try ExactNumber(numerator: 5, denominator: 3))))
    let squareRoot = Expr.unary(.squareRoot,
        .binary(.subtract, variable, .number(try ExactNumber(numerator: 1, denominator: 2))))
    let expression = Expr.binary(.add, cusp, squareRoot)
    let evidence = SamplingConditionEvidence.binary64PointObservation(
        method: "iteration-702-timing-domain-condition")
    let evaluator = SamplingEvaluationCapability(
        revision: 1,
        method: "iteration-702-timing-fixture",
        evaluate: { _, binding, parameter in
            guard binding == x else { return .unsupported("unexpected variable") }
            guard parameter >= 0.5 else { return .undefined("square-root radicand is negative") }
            return .value(100 * pow(parameter - 0.375, 5.0 / 3.0) + sqrt(parameter - 0.5))
        },
        evaluateCondition: { _, binding, parameter in
            guard binding == x else { return .unsupported("unexpected condition variable") }
            return parameter >= 0.375 ? .satisfied(evidence) : .rejected(evidence)
        })
    let qualities: [(String, SamplingQuality)] = [
        ("interactive", .interactivePreview),
        ("standard", .standard),
        ("high", .highQuality),
    ]

    for (qualityName, quality) in qualities {
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
            expression: expression,
            independentVariable: x,
            domain: try SamplingDomain(lowerBound: 0, upperBound: 1),
            domainCondition: .comparison(.greaterThanOrEqual, variable,
                .number(try ExactNumber(numerator: 3, denominator: 8))),
            quality: quality,
            budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 20_000,
                maximumEvaluations: 100_000, maximumSubdivisionDepth: 52))
        let sampler = AdaptiveCurveSampler()
        for _ in 0..<3 { _ = sampler.sample(request, using: evaluator) }

        var wallMilliseconds: [Double] = []
        var cpuMilliseconds: [Double] = []
        var finalResult: CurveSamplingResult?
        for _ in 0..<15 {
            let wallStart = ContinuousClock.now
            let cpuStart = clock()
            let result = sampler.sample(request, using: evaluator).result
            let cpuEnd = clock()
            let wallElapsed = wallStart.duration(to: .now).components
            wallMilliseconds.append(
                (Double(wallElapsed.seconds) + Double(wallElapsed.attoseconds) / 1e18) * 1_000)
            cpuMilliseconds.append(Double(cpuEnd - cpuStart) / Double(CLOCKS_PER_SEC) * 1_000)
            if let finalResult {
                #expect(result.status == finalResult.status)
                #expect(result.evaluationCount == finalResult.evaluationCount)
                #expect(result.refinementCount == finalResult.refinementCount)
                #expect(result.segments == finalResult.segments)
            } else {
                finalResult = result
            }
        }

        guard let result = finalResult else {
            Issue.record("timing fixture produced no samples")
            continue
        }
        let sortedWall = wallMilliseconds.sorted()
        let sortedCPU = cpuMilliseconds.sorted()
        let pointCount = result.segments.reduce(0) { $0 + $1.samples.count }
        print("ITERATION_702_TIMING quality=\(qualityName) version=\(result.provenance.algorithmVersion) status=\(result.status) evals=\(result.evaluationCount) refinements=\(result.refinementCount) points=\(pointCount) wall_p50_ms=\(sortedWall[7]) wall_p95_ms=\(sortedWall[14]) cpu_p50_ms=\(sortedCPU[7]) cpu_p95_ms=\(sortedCPU[14]) wall_raw_ms=\(wallMilliseconds) cpu_raw_ms=\(cpuMilliseconds)")
        if result.provenance.algorithmVersion >= 49 {
            #expect(result.status == .completed)
            #expect(result.evaluationCount < 1_000)
        } else {
            #expect(result.status == .budgetExceeded(.maximumSubdivisions))
            #expect(result.refinementCount == 20_000)
        }
    }
}
