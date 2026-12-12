import Foundation
#if canImport(Darwin)
import Darwin
#endif
import MathSemantics
@testable import Sampling
import Testing

private enum Iteration706OracleError: Error {
    case valueOutsideBoundedRationalFixture
}

private func iteration706ExactBinary64Rational(_ value: Double) throws -> ExactNumber {
    guard value.isFinite, value >= 0, value <= 1 else {
        throw Iteration706OracleError.valueOutsideBoundedRationalFixture
    }
    if value == 0 { return try ExactNumber(numerator: 0) }
    let bits = value.bitPattern
    let exponentBits = Int((bits >> 52) & 0x7ff)
    guard exponentBits != 0 else {
        throw Iteration706OracleError.valueOutsideBoundedRationalFixture
    }
    let significand = Int64((bits & ((1 << 52) - 1)) | (1 << 52))
    let unbiasedExponent = exponentBits - 1023
    let denominatorShift = 52 - unbiasedExponent
    guard (0...62).contains(denominatorShift) else {
        throw Iteration706OracleError.valueOutsideBoundedRationalFixture
    }
    return try ExactNumber(numerator: significand, denominator: Int64(1) << denominatorShift)
}

private func iteration706ExactAffineRadicand(
    at parameter: Double,
    rootNumerator: Int64,
    rootDenominator: Int64,
    positiveSlope: Bool
) throws -> ExactNumber? {
    let exactParameter = try iteration706ExactBinary64Rational(parameter)
    let (scaledParameter, parameterOverflow) = exactParameter.numerator
        .multipliedReportingOverflow(by: rootDenominator)
    let (scaledRoot, rootOverflow) = rootNumerator
        .multipliedReportingOverflow(by: exactParameter.denominator)
    let (denominator, denominatorOverflow) = exactParameter.denominator
        .multipliedReportingOverflow(by: rootDenominator)
    guard !parameterOverflow, !rootOverflow, !denominatorOverflow else {
        throw Iteration706OracleError.valueOutsideBoundedRationalFixture
    }
    let signedNumerator = positiveSlope
        ? scaledParameter.subtractingReportingOverflow(scaledRoot)
        : scaledRoot.subtractingReportingOverflow(scaledParameter)
    guard !signedNumerator.overflow else {
        throw Iteration706OracleError.valueOutsideBoundedRationalFixture
    }
    guard signedNumerator.partialValue >= 0 else { return nil }
    return try ExactNumber(numerator: signedNumerator.partialValue, denominator: denominator)
}

@Test func measuresNonbinaryAffineSquareRootToleranceFrontier() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let fixtures: [(Int64, Int64, Double)] = [
        (3, 10, 0.3),
        (1, 3, 0.3333333333333333),
        (7, 20, 0.35),
    ]
    let viewportScales: [(String, Double)] = [
        ("4x", 4),
        ("16x", 16),
        ("64x", 64),
        ("256x", 256),
    ]

    for (numerator, denominator, roundedRoot) in fixtures {
        let root = Expr.number(try ExactNumber(numerator: numerator, denominator: denominator))
        for positiveSlope in [true, false] {
            let radicand = positiveSlope
                ? Expr.binary(.subtract, variable, root)
                : Expr.binary(.subtract, root, variable)
            let expression = Expr.unary(.squareRoot, radicand)
            let evaluator = SamplingEvaluationCapability(
                revision: 1,
                method: "iteration-706-square-root-tolerance-frontier",
                evaluate: { _, binding, parameter in
                    guard binding == x else { return .unsupported("unexpected variable") }
                    guard let exactRadicand = try? iteration706ExactAffineRadicand(
                        at: parameter,
                        rootNumerator: numerator,
                        rootDenominator: denominator,
                        positiveSlope: positiveSlope
                    ) else { return .undefined("parameter is outside exact rational square-root domain") }
                    return .value(sqrt(Double(exactRadicand.numerator) / Double(exactRadicand.denominator)))
                })
            let sampler = AdaptiveCurveSampler()

            for (scaleName, yScale) in viewportScales {
                let tolerance = 0.2 / yScale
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
                        yRange: SamplingDomain(lowerBound: 0, upperBound: 1),
                        pixelWidth: 1,
                        pixelHeight: yScale
                    ))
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
                    Issue.record("tolerance frontier produced no result")
                    continue
                }
                let samples = result.segments.flatMap(\.samples)
                let chords = result.segments.flatMap { segment in
                    zip(segment.samples, segment.samples.dropFirst()).map { left, right -> Double in
                        let low = min(left.y, right.y)
                        let high = max(left.y, right.y)
                        let denominator = 4 * (low + high)
                        guard denominator > 0 else { return 0 }
                        return (high - low) * (high - low) / denominator
                    }
                }
                let maximumChordError = chords.max() ?? .infinity
                let expectedEligibleLength = positiveSlope ? 1 - roundedRoot : roundedRoot
                let sampledSpan: Double
                if let first = samples.first?.x, let last = samples.last?.x {
                    sampledSpan = last - first
                } else {
                    sampledSpan = 0
                }
                let eligibleCoverage = sampledSpan / expectedEligibleLength
                let sortedWall = wallMilliseconds.sorted()
                let sortedCPU = cpuMilliseconds.sorted()
                let vertexCount = result.segments.reduce(0) { $0 + $1.samples.count }
                let orientation = positiveSlope ? "positive" : "negative"
                print("ITERATION_706_FRONTIER root=\(numerator)/\(denominator) slope=\(orientation) scale=\(scaleName) epsilon_world=\(tolerance) target_pixel=0.2 status=\(result.status) evals=\(result.evaluationCount) refinements=\(result.refinementCount) vertices=\(vertexCount) chords=\(chords.count) E_chord_max=\(maximumChordError) max_error_pixel=\(maximumChordError * yScale) eligible_coverage=\(eligibleCoverage) p50_ms=\(sortedWall[15]) p95_ms=\(sortedWall[30]) cpu_p50_ms=\(sortedCPU[15]) cpu_p95_ms=\(sortedCPU[30]) wall_raw_ms=\(wallMilliseconds) cpu_raw_ms=\(cpuMilliseconds)")
                #expect(!samples.isEmpty)
                #expect(result.status == .partial(.floatingPointResolution))
                #expect(maximumChordError.isFinite)
                #expect(maximumChordError * yScale <= 0.2)
                #expect(eligibleCoverage > 0.999999)
            }
        }
    }
}
