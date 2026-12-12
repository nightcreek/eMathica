import Foundation
import MathSemantics
@testable import Sampling
import Testing

struct Iteration707WideUnsigned: Comparable {
    let high: UInt64
    let low: UInt64

    static func product(_ lhs: UInt64, _ rhs: UInt64) -> Self {
        let value = lhs.multipliedFullWidth(by: rhs)
        return Self(high: value.high, low: value.low)
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.high == rhs.high ? lhs.low < rhs.low : lhs.high < rhs.high
    }
}

func iteration707ExactBinary64(_ value: Double) throws -> ExactNumber {
    guard value.isFinite, value >= 0, value <= 1 else { throw ExactNumberError.outOfFixture }
    if value == 0 { return try ExactNumber(numerator: 0) }
    let bits = value.bitPattern
    let exponentBits = Int((bits >> 52) & 0x7ff)
    guard exponentBits != 0 else { throw ExactNumberError.outOfFixture }
    let significand = Int64((bits & ((1 << 52) - 1)) | (1 << 52))
    let exponent = exponentBits - 1023
    let shift = 52 - exponent
    guard (0...62).contains(shift) else { throw ExactNumberError.outOfFixture }
    return try ExactNumber(numerator: significand, denominator: Int64(1) << shift)
}

enum ExactNumberError: Error {
    case outOfFixture
    case overflow
}

func iteration707Radicand(
    parameter: Double,
    rootNumerator: Int64,
    rootDenominator: Int64,
    positiveSlope: Bool,
    coefficientNumerator: Int64 = 1,
    coefficientDenominator: Int64 = 1
) throws -> ExactNumber {
    guard coefficientNumerator > 0, coefficientDenominator > 0 else {
        throw ExactNumberError.outOfFixture
    }
    let x = try iteration707ExactBinary64(parameter)
    let (xScaled, xOverflow) = x.numerator.multipliedReportingOverflow(by: rootDenominator)
    let (rootScaled, rootOverflow) = rootNumerator.multipliedReportingOverflow(by: x.denominator)
    let (denominator, denominatorOverflow) = x.denominator.multipliedReportingOverflow(by: rootDenominator)
    guard !xOverflow, !rootOverflow, !denominatorOverflow else { throw ExactNumberError.overflow }
    let difference = positiveSlope
        ? xScaled.subtractingReportingOverflow(rootScaled)
        : rootScaled.subtractingReportingOverflow(xScaled)
    guard !difference.overflow, difference.partialValue >= 0 else { throw ExactNumberError.outOfFixture }
    let (scaledNumerator, coefficientNumeratorOverflow) = difference.partialValue
        .multipliedReportingOverflow(by: coefficientNumerator)
    let (scaledDenominator, coefficientDenominatorOverflow) = denominator
        .multipliedReportingOverflow(by: coefficientDenominator)
    guard !coefficientNumeratorOverflow, !coefficientDenominatorOverflow else {
        throw ExactNumberError.overflow
    }
    return try ExactNumber(numerator: scaledNumerator, denominator: scaledDenominator)
}

/// Returns integer q bounds such that q/2^30 <= sqrt(n/d) <= qUpper/2^30.
/// Every square comparison uses the full 128-bit product, without floating-point arithmetic.
func iteration707SquareRootBounds(_ value: ExactNumber) throws -> (lower: UInt64, upper: UInt64) {
    guard value.numerator >= 0, value.denominator > 0,
          Iteration707WideUnsigned.product(UInt64(value.numerator), 1)
            < Iteration707WideUnsigned.product(UInt64(value.denominator), 16) else {
        throw ExactNumberError.outOfFixture
    }
    let numerator = UInt64(value.numerator)
    let denominator = UInt64(value.denominator)
    let scale: UInt64 = 1 << 30
    let scaleSquared = scale * scale
    let target = Iteration707WideUnsigned.product(numerator, scaleSquared)

    var low: UInt64 = 0
    // The experiment roots lie strictly inside (0,1), and coefficients are at
    // most 16, so every radicand is strictly less than 16 and sqrt(z) < 4.
    var high = 4 * scale - 1
    while low < high {
        let middle = low + (high - low + 1) / 2
        let square = middle * middle
        if Iteration707WideUnsigned.product(square, denominator) <= target {
            low = middle
        } else {
            high = middle - 1
        }
    }

    let exactSquare = Iteration707WideUnsigned.product(low * low, denominator) == target
    return (low, exactSquare ? low : low + 1)
}

@Test func certifiesIteration706SquareRootOutputChordsWithRationalEnclosures() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let roots: [(Int64, Int64)] = [(3, 10), (1, 3), (7, 20)]
    let scales: [Double] = [4, 16, 64, 256]
    let fixedScale: UInt64 = 1 << 30

    for (rootNumerator, rootDenominator) in roots {
        let root = Expr.number(try ExactNumber(numerator: rootNumerator, denominator: rootDenominator))
        for positiveSlope in [true, false] {
            let radicand = positiveSlope
                ? Expr.binary(.subtract, variable, root)
                : Expr.binary(.subtract, root, variable)
            let expression = Expr.unary(.squareRoot, radicand)
            let evaluator = SamplingEvaluationCapability(
                revision: 1,
                method: "iteration-707-exact-rational-square-root-certificate",
                evaluate: { _, binding, parameter in
                    guard binding == x else { return .unsupported("unexpected variable") }
                    guard let value = try? iteration707Radicand(
                        parameter: parameter,
                        rootNumerator: rootNumerator,
                        rootDenominator: rootDenominator,
                        positiveSlope: positiveSlope
                    ) else { return .undefined("outside exact rational domain") }
                    return .value(sqrt(Double(value.numerator) / Double(value.denominator)))
                })
            let sampler = AdaptiveCurveSampler()

            for yScale in scales {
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
                        pixelHeight: yScale))
                let result = sampler.sample(request, using: evaluator).result
                #expect(result.status == .partial(.floatingPointResolution))

                var certifiedChords = 0
                for segment in result.segments {
                    for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                        let leftRadicand = try iteration707Radicand(
                            parameter: left.x,
                            rootNumerator: rootNumerator,
                            rootDenominator: rootDenominator,
                            positiveSlope: positiveSlope)
                        let rightRadicand = try iteration707Radicand(
                            parameter: right.x,
                            rootNumerator: rootNumerator,
                            rootDenominator: rootDenominator,
                            positiveSlope: positiveSlope)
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
                        let denominator = 4 * fixedScale * (lowerY + upperY)
                        let scaledNumerator = Iteration707WideUnsigned.product(
                            numerator, UInt64(5 * yScale))
                        let exactDenominator = Iteration707WideUnsigned(high: 0, low: denominator)
                        #expect(scaledNumerator <= exactDenominator)
                        certifiedChords += 1
                    }
                }
                #expect(certifiedChords > 0)

                let samples = result.segments.flatMap(\.samples)
                let rootGap: ExactNumber
                if positiveSlope, let first = samples.first {
                    rootGap = try iteration707Radicand(
                        parameter: first.x,
                        rootNumerator: rootNumerator,
                        rootDenominator: rootDenominator,
                        positiveSlope: true)
                } else if !positiveSlope, let last = samples.last {
                    rootGap = try iteration707Radicand(
                        parameter: last.x,
                        rootNumerator: rootNumerator,
                        rootDenominator: rootDenominator,
                        positiveSlope: false)
                } else {
                    Issue.record("expected a nonempty defined-side segment")
                    continue
                }
                #expect(rootGap.numerator > 0)
                print("ITERATION_707_CERTIFICATE root=\(rootNumerator)/\(rootDenominator) slope=\(positiveSlope ? "positive" : "negative") y_scale=\(yScale) certified_chords=\(certifiedChords) unresolved_root_gap_rad=\(rootGap.numerator)/\(rootGap.denominator)")
            }
        }
    }
}
