import Foundation
import MathSemantics
@testable import Sampling
import Testing
#if canImport(Darwin)
import Darwin
#endif

@Test func measuresAffineSquareRootCoefficientFrontierWithExactChordBounds() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let roots: [(Int64, Int64)] = [(3, 10), (1, 3), (7, 20)]
    let coefficients: [(Int64, Int64, String)] = [
        (1, 4, "1/4"),
        (1, 1, "1"),
        (4, 1, "4"),
        (16, 1, "16"),
    ]
    let screenScales: [Double] = [16, 64, 256]
    let fixedScale: UInt64 = 1 << 30

    for (rootNumerator, rootDenominator) in roots {
        let root = Expr.number(try ExactNumber(numerator: rootNumerator, denominator: rootDenominator))
        for (coefficientNumerator, coefficientDenominator, coefficientName) in coefficients {
            let coefficient = Expr.number(try ExactNumber(
                numerator: coefficientNumerator,
                denominator: coefficientDenominator))
            for positiveSlope in [true, false] {
                let signedDifference = positiveSlope
                    ? Expr.binary(.subtract, variable, root)
                    : Expr.binary(.subtract, root, variable)
                let expression = Expr.unary(
                    .squareRoot,
                    Expr.binary(.multiply, coefficient, signedDifference))
                let evaluator = SamplingEvaluationCapability(
                    revision: 1,
                    method: "iteration-708-rational-affine-square-root-frontier",
                    evaluate: { _, binding, parameter in
                        guard binding == x else { return .unsupported("unexpected variable") }
                        guard let value = try? iteration707Radicand(
                            parameter: parameter,
                            rootNumerator: rootNumerator,
                            rootDenominator: rootDenominator,
                            positiveSlope: positiveSlope,
                            coefficientNumerator: coefficientNumerator,
                            coefficientDenominator: coefficientDenominator
                        ) else { return .undefined("outside exact rational domain") }
                        return .value(sqrt(Double(value.numerator) / Double(value.denominator)))
                    })
                let sampler = AdaptiveCurveSampler()
                let maximumExactHeight = sqrt(
                    Double(coefficientNumerator) / Double(coefficientDenominator)
                        * (positiveSlope ? 1 - Double(rootNumerator) / Double(rootDenominator)
                                         : Double(rootNumerator) / Double(rootDenominator)))
                let yRangeHeight = maximumExactHeight < 1 ? 1.0 : (maximumExactHeight < 2 ? 2.0 : 4.0)

                for screenScale in screenScales {
                    let request = try CurveSamplingRequest(
                        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
                        expression: expression,
                        independentVariable: x,
                        domain: try SamplingDomain(lowerBound: 0, upperBound: 1),
                        domainCondition: nil,
                        quality: .highQuality,
                        budget: SamplingBudget(maximumInitialSamples: 33, maximumSubdivisions: 20_000,
                            maximumEvaluations: 100_000, maximumSubdivisionDepth: 52),
                        viewport: try SamplingViewport(
                            xRange: SamplingDomain(lowerBound: 0, upperBound: 1),
                            yRange: SamplingDomain(lowerBound: 0, upperBound: yRangeHeight),
                            pixelWidth: screenScale,
                            pixelHeight: screenScale * yRangeHeight))
                    for _ in 0..<3 { _ = sampler.sample(request, using: evaluator) }
                    var wallMilliseconds: [Double] = []
                    var cpuMilliseconds: [Double] = []
                    var stableResult: CurveSamplingResult?
                    for _ in 0..<31 {
                        let wallStart = ContinuousClock.now
                        let cpuStart = clock()
                        let result = sampler.sample(request, using: evaluator).result
                        let cpuEnd = clock()
                        let elapsed = wallStart.duration(to: .now).components
                        wallMilliseconds.append((Double(elapsed.seconds)
                            + Double(elapsed.attoseconds) / 1e18) * 1_000)
                        cpuMilliseconds.append(Double(cpuEnd - cpuStart) / Double(CLOCKS_PER_SEC) * 1_000)
                        if let stableResult {
                            #expect(result.status == stableResult.status)
                            #expect(result.evaluationCount == stableResult.evaluationCount)
                            #expect(result.refinementCount == stableResult.refinementCount)
                            #expect(result.segments == stableResult.segments)
                        } else {
                            stableResult = result
                        }
                    }
                    guard let result = stableResult else {
                        Issue.record("coefficient frontier produced no sampling result")
                        continue
                    }
                    #expect(result.status == .partial(.floatingPointResolution))

                    var certifiedChords = 0
                    var maximumCertifiedPixelError = 0.0
                    for segment in result.segments {
                        for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                            let leftRadicand = try iteration707Radicand(
                                parameter: left.x,
                                rootNumerator: rootNumerator,
                                rootDenominator: rootDenominator,
                                positiveSlope: positiveSlope,
                                coefficientNumerator: coefficientNumerator,
                                coefficientDenominator: coefficientDenominator)
                            let rightRadicand = try iteration707Radicand(
                                parameter: right.x,
                                rootNumerator: rootNumerator,
                                rootDenominator: rootDenominator,
                                positiveSlope: positiveSlope,
                                coefficientNumerator: coefficientNumerator,
                                coefficientDenominator: coefficientDenominator)
                            let leftBounds = try iteration707SquareRootBounds(leftRadicand)
                            let rightBounds = try iteration707SquareRootBounds(rightRadicand)

                            #expect(left.y >= Double(leftBounds.lower) / Double(fixedScale))
                            #expect(left.y <= Double(leftBounds.upper) / Double(fixedScale))
                            #expect(right.y >= Double(rightBounds.lower) / Double(fixedScale))
                            #expect(right.y <= Double(rightBounds.upper) / Double(fixedScale))

                            let lowerY = min(leftBounds.lower, rightBounds.lower)
                            let upperY = max(leftBounds.upper, rightBounds.upper)
                            let delta = upperY - lowerY
                            let deltaSquared = delta * delta
                            let fourSum = 4 * (lowerY + upperY)
                            let numerator = deltaSquared + fourSum
                            let denominator = Iteration707WideUnsigned.product(
                                4 * fixedScale, lowerY + upperY)
                            let scaledNumerator = Iteration707WideUnsigned.product(
                                numerator, UInt64(5 * screenScale))
                            #expect(scaledNumerator <= denominator)

                            let diagnosticBound = Double(numerator)
                                / (4 * Double(fixedScale) * Double(lowerY + upperY))
                            maximumCertifiedPixelError = max(
                                maximumCertifiedPixelError, diagnosticBound * screenScale)
                            certifiedChords += 1
                        }
                    }
                    #expect(certifiedChords > 0)

                    let samples = result.segments.flatMap(\.samples)
                    let boundaryParameter: Double
                    if positiveSlope, let first = samples.first {
                        boundaryParameter = first.x
                    } else if !positiveSlope, let last = samples.last {
                        boundaryParameter = last.x
                    } else {
                        Issue.record("expected a nonempty defined-side segment")
                        continue
                    }
                    let exactBoundaryGap = try iteration707Radicand(
                        parameter: boundaryParameter,
                        rootNumerator: rootNumerator,
                        rootDenominator: rootDenominator,
                        positiveSlope: positiveSlope)
                    #expect(exactBoundaryGap.numerator > 0)
                    let sortedWall = wallMilliseconds.sorted()
                    let sortedCPU = cpuMilliseconds.sorted()
                    print("ITERATION_708_FRONTIER root=\(rootNumerator)/\(rootDenominator) coefficient=\(coefficientName) slope=\(positiveSlope ? "positive" : "negative") pixel_scale=\(screenScale) epsilon_world=\(0.2 / screenScale) status=\(result.status) evals=\(result.evaluationCount) refinements=\(result.refinementCount) vertices=\(result.segments.reduce(0) { $0 + $1.samples.count }) chords=\(certifiedChords) certified_max_pixel_diagnostic=\(maximumCertifiedPixelError) root_gap=\(exactBoundaryGap.numerator)/\(exactBoundaryGap.denominator) p50_ms=\(sortedWall[15]) p95_ms=\(sortedWall[30]) cpu_p50_ms=\(sortedCPU[15]) cpu_p95_ms=\(sortedCPU[30]) wall_raw_ms=\(wallMilliseconds) cpu_raw_ms=\(cpuMilliseconds)")
                }
            }
        }
    }
}
