import Foundation
#if canImport(Darwin)
import Darwin
#endif
import MathSemantics
@testable import Sampling
import Testing

@Test func measuresNonbinaryAffineSquareRootBoundaryCost() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let expression = Expr.unary(.squareRoot, .binary(.subtract, variable,
        .number(try ExactNumber(numerator: 3, denominator: 10))))
    let firstRepresentablePointAboveRoot = 0.3.nextUp
    let evaluator = SamplingEvaluationCapability(
        revision: 1,
        method: "iteration-704-nonbinary-sqrt-timing",
        evaluate: { _, binding, parameter in
            guard binding == x else { return .unsupported("unexpected variable") }
            guard parameter >= firstRepresentablePointAboveRoot else {
                return .undefined("parameter lies below exact rational root")
            }
            return .value(sqrt(parameter - 0.3))
        })
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: expression,
        independentVariable: x,
        domain: try SamplingDomain(lowerBound: 0, upperBound: 1),
        domainCondition: nil,
        quality: .highQuality,
        budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 20_000,
            maximumEvaluations: 100_000, maximumSubdivisionDepth: 52))
    let sampler = AdaptiveCurveSampler()
    for _ in 0..<3 { _ = sampler.sample(request, using: evaluator) }

    var wallMilliseconds: [Double] = []
    var cpuMilliseconds: [Double] = []
    var finalResult: CurveSamplingResult?
    for _ in 0..<31 {
        let wallStart = ContinuousClock.now
        let cpuStart = clock()
        let result = sampler.sample(request, using: evaluator).result
        let cpuEnd = clock()
        let elapsed = wallStart.duration(to: .now).components
        wallMilliseconds.append((Double(elapsed.seconds)
            + Double(elapsed.attoseconds) / 1e18) * 1_000)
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
        Issue.record("timing fixture produced no result")
        return
    }
    let sortedWall = wallMilliseconds.sorted()
    let sortedCPU = cpuMilliseconds.sorted()
    let pointCount = result.segments.reduce(0) { $0 + $1.samples.count }
    print("ITERATION_704_TIMING version=\(result.provenance.algorithmVersion) status=\(result.status) evals=\(result.evaluationCount) refinements=\(result.refinementCount) points=\(pointCount) segments=\(result.segments.count) wall_p50_ms=\(sortedWall[15]) wall_p95_ms=\(sortedWall[30]) cpu_p50_ms=\(sortedCPU[15]) cpu_p95_ms=\(sortedCPU[30]) wall_raw_ms=\(wallMilliseconds) cpu_raw_ms=\(cpuMilliseconds)")
}
