import Foundation
import MathSemantics
import PlaneFeature
@testable import Sampling
import Testing

@Test func samplesHighFrequencyCoordinatePairForMemoryProfile() throws {
    guard let mode = ProcessInfo.processInfo.environment["SAMPLING_CACHE_MEMORY_MODE"] else { return }
    #expect(mode == "baseline" || mode == "candidate")
    let repetitions = max(1, Int(ProcessInfo.processInfo.environment["SAMPLING_CACHE_MEMORY_REPETITIONS"] ?? "1000") ?? 1_000)
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let variable = Expr.symbol(t)
    func exact(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    let nestedTail = add(multiply(try exact(11), variable), .cosine(multiply(try exact(5), variable)))
    let phase = add(multiply(try exact(800), variable), multiply(try exact(7, 10), .sine(nestedTail)))
    let x = add(.cosine(multiply(try exact(4), variable)), multiply(try exact(3, 25), .cosine(phase)))
    let y = add(.sine(multiply(try exact(4), variable)), multiply(try exact(3, 25), .sine(phase)))
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 432),
        definition: .parametric(x: x, y: y),
        independentVariable: t,
        domain: domain,
        domainCondition: nil,
        quality: .highQuality,
        budget: SamplingBudget(maximumSubdivisions: 100_000, maximumEvaluations: 200_000, maximumSubdivisionDepth: 28)
    )
    let adapter = PlaneScalarSamplingAdapter(revision: 432)
    let reuse = mode == "candidate"
    let sampler = AdaptiveCurveSampler()
    var result: CurveSamplingResult?

    for _ in 0..<5 {
        result = try sampler.sample(
            request,
            using: adapter.capability,
            enableCoordinatePairDerivativeBoundReuseForBenchmark: reuse
        ).result
    }
    Thread.sleep(forTimeInterval: 4)
    let startedAt = ContinuousClock.now
    for _ in 0..<repetitions {
        result = try sampler.sample(
            request,
            using: adapter.capability,
            enableCoordinatePairDerivativeBoundReuseForBenchmark: reuse
        ).result
    }
    let elapsed = startedAt.duration(to: .now)
    guard let result else {
        Issue.record("memory-profile fixture produced no sampling result")
        return
    }
    let vertices = result.segments.reduce(0) { $0 + $1.samples.count }
    print("CACHE_MEMORY_PROFILE mode=\(mode) repetitions=\(repetitions) status=\(result.status) vertices=\(vertices) evaluations=\(result.evaluationCount) refinements=\(result.refinementCount) elapsed_seconds=\(Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18)")
    #expect(result.status == .completed)
    Thread.sleep(forTimeInterval: 4)
}
