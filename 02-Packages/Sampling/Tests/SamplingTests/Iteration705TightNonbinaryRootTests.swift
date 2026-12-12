import Foundation
import MathSemantics
@testable import Sampling
import Testing

@Test func nonbinaryAffineSquareRootBoundaryUsesAdjacentDoublesForSelectedRationals() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let fixtures: [(Int64, Int64, Double)] = [
        (3, 10, 0.3),
        (1, 3, 0.3333333333333333),
        (2, 3, 0.6666666666666666),
        (7, 20, 0.35),
    ]

    for (numerator, denominator, lowerRoundedRoot) in fixtures {
        let root = Expr.number(try ExactNumber(numerator: numerator, denominator: denominator))
        for positiveSlope in [true, false] {
            let radicand = positiveSlope
                ? Expr.binary(.subtract, variable, root)
                : Expr.binary(.subtract, root, variable)
            let expression = Expr.unary(.squareRoot, radicand)
            let firstDefined = lowerRoundedRoot.nextUp
            let evaluator = SamplingEvaluationCapability(
                revision: 1,
                method: "iteration-705-tight-nonbinary-root",
                evaluate: { _, binding, parameter in
                    guard binding == x else { return .unsupported("unexpected variable") }
                    if positiveSlope {
                        guard parameter >= firstDefined else {
                            return .undefined("parameter is below the exact rational root")
                        }
                        return .value(sqrt(max(0, parameter - lowerRoundedRoot)))
                    }
                    guard parameter <= lowerRoundedRoot else {
                        return .undefined("parameter is above the exact rational root")
                    }
                    return .value(sqrt(max(0, lowerRoundedRoot - parameter)))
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
            let recorder = AdaptiveCurveSamplingWorkRecorder()
            let result = AdaptiveCurveSampler().sample(
                request,
                using: evaluator,
                workRecorder: recorder
            ).result
            let samples = result.segments.flatMap(\.samples)
            let first = samples.map(\.x).min()
            let last = samples.map(\.x).max()
            var maximumDenseChordError = 0.0
            for segment in result.segments {
                for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                    for probe in 1..<128 {
                        let ratio = Double(probe) / 128
                        let parameter = left.x + (right.x - left.x) * ratio
                        let truth = positiveSlope
                            ? sqrt(max(0, parameter - lowerRoundedRoot))
                            : sqrt(max(0, lowerRoundedRoot - parameter))
                        let chord = left.y + (right.y - left.y) * ratio
                        maximumDenseChordError = max(maximumDenseChordError, abs(truth - chord))
                    }
                }
            }
            let falseBridge = result.segments.contains { segment in
                zip(segment.samples, segment.samples.dropFirst()).contains { left, right in
                    positiveSlope
                        ? left.x <= lowerRoundedRoot && right.x >= firstDefined
                        : left.x <= lowerRoundedRoot && right.x > lowerRoundedRoot
                }
            }
            print("ITERATION_705_TIGHT_ROOT ratio=\(numerator)/\(denominator) positive_slope=\(positiveSlope) version=\(result.provenance.algorithmVersion) status=\(result.status) evals=\(result.evaluationCount) refinements=\(result.refinementCount) points=\(samples.count) first=\(String(describing: first)) last=\(String(describing: last)) resolution=\(recorder.floatingPointResolutionIntervals) dense_chord_error=\(maximumDenseChordError) observed_midpoint=\(result.maximumObservedMidpointDeviation ?? .infinity) false_bridge=\(falseBridge)")
            #expect(!samples.isEmpty)
            #expect(positiveSlope ? first == firstDefined : last == lowerRoundedRoot)
            #expect(positiveSlope ? last == 1 : first == 0)
            #expect(samples.allSatisfy { $0.y.isFinite })
            #expect(maximumDenseChordError <= SamplingQuality.highQuality.maximumMidpointDeviation)
            #expect(!falseBridge)
            #expect(result.status == .partial(.floatingPointResolution))
            #expect(recorder.floatingPointResolutionIntervals.count == 1)
            #expect(recorder.floatingPointResolutionIntervals.first?.lowerBound == lowerRoundedRoot)
            #expect(recorder.floatingPointResolutionIntervals.first?.upperBound == firstDefined)
        }
    }
}
