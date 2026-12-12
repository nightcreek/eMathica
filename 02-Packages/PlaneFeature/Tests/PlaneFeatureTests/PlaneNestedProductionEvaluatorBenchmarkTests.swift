#if SAMPLING_RESEARCH_BENCHMARKS
import Darwin
import Foundation
import MathSemantics
import NumericalComputation
import PlaneFeature
@testable import Sampling
import Testing

private struct PlaneNestedBenchmarkFixture {
    let name: String
    let expression: Expr
    let reference: (Double) -> Double
}

private func planeNestedBenchmarkExact(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
    .number(try ExactNumber(numerator: numerator, denominator: denominator))
}

private func planeNestedBenchmarkDuration(_ duration: Duration) -> Double {
    let components = duration.components
    return Double(components.seconds) + Double(components.attoseconds) / 1e18
}

private func planeNestedBenchmarkCPUSeconds() -> Double {
    var value = timespec()
    precondition(clock_gettime(CLOCK_THREAD_CPUTIME_ID, &value) == 0)
    return Double(value.tv_sec) + Double(value.tv_nsec) / 1e9
}

@Test func benchmarksDifficultNestedCurvesThroughProductionPlaneEvaluator() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let xv = Expr.symbol(x)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        try planeNestedBenchmarkExact(value, denominator)
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func subtract(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.subtract, lhs, rhs) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func divide(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.divide, lhs, rhs) }
    func power(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.power, lhs, rhs) }

    let x2 = power(xv, try n(2))
    let x3 = power(xv, try n(3))

    let fourLayerInner = add(multiply(try n(37), x3), multiply(try n(7, 10), .sine(multiply(try n(17), xv))))
    let fourLayerMiddle = add(multiply(try n(13), x2), multiply(try n(2), .cosine(fourLayerInner)))
    let fourLayerPhase = add(multiply(try n(57), xv), multiply(try n(6), .sine(fourLayerMiddle)))
    let fourLayer = Expr.cosine(fourLayerPhase)

    let carrierCenter = try n(613_173, 1_000_000)
    let carrierWidth = try n(3, 1_000_000_000)
    let carrierOffset = divide(subtract(xv, carrierCenter), carrierWidth)
    let carrierPhase = add(multiply(try n(55), xv), multiply(try n(4), .cosine(
        add(multiply(try n(33), x2), multiply(try n(2), .sine(multiply(try n(91), x3)))))))
    let localizedCarrier = divide(.sine(carrierPhase), add(try n(1), power(carrierOffset, try n(2))))

    let firstProductPhase = add(multiply(try n(13), xv), .cosine(multiply(try n(41), x2)))
    let secondProductPhase = add(multiply(try n(170), xv), .sine(multiply(try n(9), xv)))
    let multiscaleProduct = multiply(.sine(firstProductPhase), .cosine(secondProductPhase))

    // A narrow smooth rational envelope around an off-grid center, carrying a
    // deeper, higher-frequency phase than the existing multiscale product.
    let narrowCenter = try n(417_381, 1_000_000)
    let narrowWidth = try n(1, 2_000)
    let narrowOffset = divide(subtract(xv, narrowCenter), narrowWidth)
    let narrowPhaseInner = add(
        multiply(try n(37), x2),
        multiply(try n(2), .sine(multiply(try n(131), x3)))
    )
    let narrowPhase = add(multiply(try n(83), xv), multiply(try n(5), .cosine(narrowPhaseInner)))
    let narrowNestedEnvelope = divide(
        .cosine(narrowPhase), add(try n(1), power(narrowOffset, try n(2)))
    )

    let holdoutCenter = try n(638_217, 1_000_000)
    let holdoutWidth = try n(3, 10_000)
    let holdoutOffset = divide(subtract(xv, holdoutCenter), holdoutWidth)
    let holdoutPhaseInner = add(
        multiply(try n(29), x2),
        multiply(try n(3, 2), .sine(multiply(try n(143), x3)))
    )
    let holdoutPhase = add(multiply(try n(97), xv), multiply(try n(4), .cosine(holdoutPhaseInner)))
    let narrowerNestedEnvelope = divide(
        .sine(holdoutPhase), add(try n(1), power(holdoutOffset, try n(2)))
    )

    let thirdHoldoutCenter = try n(731_419, 1_000_000)
    let thirdHoldoutWidth = try n(2, 10_000)
    let thirdHoldoutOffset = divide(subtract(xv, thirdHoldoutCenter), thirdHoldoutWidth)
    let thirdHoldoutInner = add(
        multiply(try n(31), x2),
        multiply(try n(2), .cosine(multiply(try n(211), x3)))
    )
    let thirdHoldoutPhase = add(multiply(try n(149), xv), multiply(try n(3), .sine(thirdHoldoutInner)))
    let thirdNarrowNestedEnvelope = divide(
        .cosine(thirdHoldoutPhase), add(try n(1), power(thirdHoldoutOffset, try n(2)))
    )

    let fixtures = [
        PlaneNestedBenchmarkFixture(
            name: "four-layer-phase",
            expression: fourLayer,
            reference: { value in
                Foundation.cos(57 * value + 6 * Foundation.sin(
                    13 * value * value + 2 * Foundation.cos(
                        37 * value * value * value + 0.7 * Foundation.sin(17 * value))))
            }),
        PlaneNestedBenchmarkFixture(
            name: "narrow-rational-carrier-3e-9",
            expression: localizedCarrier,
            reference: { value in
                let phase = 55 * value + 4 * Foundation.cos(
                    33 * value * value + 2 * Foundation.sin(91 * value * value * value))
                let normalized = (value - 0.613173) / 3e-9
                return Foundation.sin(phase) / (1 + normalized * normalized)
            }),
        PlaneNestedBenchmarkFixture(
            name: "nested-multiscale-product",
            expression: multiscaleProduct,
            reference: { value in
                Foundation.sin(13 * value + Foundation.cos(41 * value * value))
                    * Foundation.cos(170 * value + Foundation.sin(9 * value))
            }),
        PlaneNestedBenchmarkFixture(
            name: "off-grid-narrow-nested-carrier-width-5e-4",
            expression: narrowNestedEnvelope,
            reference: { value in
                let phase = 83 * value + 5 * Foundation.cos(
                    37 * value * value + 2 * Foundation.sin(131 * value * value * value))
                let normalized = (value - 0.417381) / 0.0005
                return Foundation.cos(phase) / (1 + normalized * normalized)
            }),
        PlaneNestedBenchmarkFixture(
            name: "holdout-off-grid-narrow-nested-carrier-width-3e-4",
            expression: narrowerNestedEnvelope,
            reference: { value in
                let phase = 97 * value + 4 * Foundation.cos(
                    29 * value * value + 1.5 * Foundation.sin(143 * value * value * value))
                let normalized = (value - 0.638217) / 0.0003
                return Foundation.sin(phase) / (1 + normalized * normalized)
            }),
        PlaneNestedBenchmarkFixture(
            name: "holdout-2-off-grid-narrow-nested-carrier-width-2e-4",
            expression: thirdNarrowNestedEnvelope,
            reference: { value in
                let phase = 149 * value + 3 * Foundation.sin(
                    31 * value * value + 2 * Foundation.cos(211 * value * value * value))
                let normalized = (value - 0.731419) / 0.0002
                return Foundation.cos(phase) / (1 + normalized * normalized)
            }),
    ]

    let adapter = PlaneScalarSamplingAdapter(revision: 708)
    let capability = adapter.capability
    let engine = SamplingEngine()
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let qualities: [(String, SamplingQuality)] = [
        ("interactive", .interactivePreview),
        ("standard", .standard),
        ("high", .highQuality),
    ]

    for fixture in fixtures {
        for (qualityName, quality) in qualities {
            let consumer = PlaneCurveSamplingConsumer(
                expression: fixture.expression,
                independentVariable: x,
                domain: domain,
                domainCondition: nil,
                quality: quality,
                budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 20_000,
                    maximumEvaluations: 25_000, maximumSubdivisionDepth: 48),
                evaluatorRevision: adapter.evaluatorRevision)
            let request = try consumer.request()
            let baseline = try engine.sample(request, using: capability)
            #expect(baseline.status == .completed)
            #expect(baseline.segments.count == 1)
            #expect(baseline.segments[0].samples.first?.x == 0)
            #expect(baseline.segments[0].samples.last?.x == 1)

            var maximumConditionalBound = 0.0
            var maximumLocalScanError = 0.0
            for segment in baseline.segments {
                for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                    guard let secondDerivativeBound = IntervalSecondDerivativeBound.maximumMagnitude(
                        of: fixture.expression, variable: x, over: left.x...right.x
                    ) else {
                        maximumConditionalBound = .infinity
                        continue
                    }
                    let width = (right.x - left.x).nextUp
                    let chordBound = (((secondDerivativeBound * width).nextUp * width).nextUp / 8).nextUp
                    maximumConditionalBound = max(maximumConditionalBound, chordBound)

                    for step in 1..<32 {
                        let fraction = Double(step) / 32
                        let parameter = left.x + (right.x - left.x) * fraction
                        let interpolated = left.y * (1 - fraction) + right.y * fraction
                        maximumLocalScanError = max(maximumLocalScanError,
                            abs(fixture.reference(parameter) - interpolated))
                    }
                }
            }
            #expect(maximumConditionalBound.isFinite)
            #expect(maximumConditionalBound <= quality.maximumMidpointDeviation)
            #expect(maximumLocalScanError <= maximumConditionalBound + 1e-10)

            for _ in 0..<3 {
                #expect(try engine.sample(request, using: capability) == baseline)
                #expect(try consumer.sample(using: capability) == baseline)
            }

            var samplerWall: [Double] = []
            var samplerCPU: [Double] = []
            var consumerWall: [Double] = []
            var consumerCPU: [Double] = []
            for repetition in 0..<31 {
                func recordSampler() throws {
                    let wallStart = ContinuousClock.now
                    let cpuStart = planeNestedBenchmarkCPUSeconds()
                    let result = try engine.sample(request, using: capability)
                    let cpuElapsed = planeNestedBenchmarkCPUSeconds() - cpuStart
                    let wallElapsed = planeNestedBenchmarkDuration(wallStart.duration(to: .now))
                    #expect(result == baseline)
                    samplerWall.append(wallElapsed * 1_000)
                    samplerCPU.append(cpuElapsed * 1_000)
                }
                func recordConsumer() throws {
                    let wallStart = ContinuousClock.now
                    let cpuStart = planeNestedBenchmarkCPUSeconds()
                    let result = try consumer.sample(using: capability)
                    let cpuElapsed = planeNestedBenchmarkCPUSeconds() - cpuStart
                    let wallElapsed = planeNestedBenchmarkDuration(wallStart.duration(to: .now))
                    #expect(result == baseline)
                    consumerWall.append(wallElapsed * 1_000)
                    consumerCPU.append(cpuElapsed * 1_000)
                }
                if repetition.isMultiple(of: 2) {
                    try recordSampler()
                    try recordConsumer()
                } else {
                    try recordConsumer()
                    try recordSampler()
                }
            }
            let sw = samplerWall.sorted(), sc = samplerCPU.sorted()
            let cw = consumerWall.sorted(), cc = consumerCPU.sorted()
            let pointCount = baseline.segments.reduce(0) { $0 + $1.samples.count }
            print("PLANE_NESTED_REAL_EVALUATOR fixture=\(fixture.name) quality=\(qualityName) status=\(baseline.status) evaluations=\(baseline.evaluationCount) refinements=\(baseline.refinementCount) points=\(pointCount) max_conditional_bound=\(maximumConditionalBound) local_scan_error=\(maximumLocalScanError) sampler_wall_p50_p95_ms=\(sw[15])/\(sw[30]) sampler_cpu_p50_p95_ms=\(sc[15])/\(sc[30]) consumer_wall_p50_p95_ms=\(cw[15])/\(cw[30]) consumer_cpu_p50_p95_ms=\(cc[15])/\(cc[30])")
            print("PLANE_NESTED_REAL_EVALUATOR_RAW fixture=\(fixture.name) quality=\(qualityName) sampler_wall_ms=\(samplerWall) consumer_wall_ms=\(consumerWall)")
        }
    }
}

#endif
