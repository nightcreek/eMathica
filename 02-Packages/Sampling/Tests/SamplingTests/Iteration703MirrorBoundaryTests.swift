import Foundation
import MathSemantics
@testable import Sampling
import Testing

@Test func affineSquareRootMirrorBoundaryCompletesDefinedLeftSide() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let exactRoot = Expr.number(try ExactNumber(numerator: 1, denominator: 2))
    let radicand = Expr.binary(.subtract, exactRoot, variable)
    let expression = Expr.unary(.squareRoot, radicand)
    let evidence = SamplingConditionEvidence.binary64PointObservation(
        method: "iteration-703-mirror-domain-condition")
    let evaluator = SamplingEvaluationCapability(
        revision: 1,
        method: "iteration-703-mirror-sqrt",
        evaluate: { _, binding, parameter in
            guard binding == x else { return .unsupported("unexpected variable") }
            guard parameter <= 0.5 else { return .undefined("square-root radicand is negative") }
            return .value(sqrt(0.5 - parameter))
        },
        evaluateCondition: { _, binding, parameter in
            guard binding == x else { return .unsupported("unexpected condition variable") }
            return parameter <= 0.625 ? .satisfied(evidence) : .rejected(evidence)
        })
    let condition = Condition.comparison(.lessThanOrEqual, variable,
        .number(try ExactNumber(numerator: 5, denominator: 8)))
    let budget = SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 20_000,
        maximumEvaluations: 100_000, maximumSubdivisionDepth: 52)

    for (name, quality) in [
        ("interactive", SamplingQuality.interactivePreview),
        ("standard", .standard),
        ("high", .highQuality),
    ] {
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
            expression: expression,
            independentVariable: x,
            domain: try SamplingDomain(lowerBound: 0, upperBound: 1),
            domainCondition: condition,
            quality: quality,
            budget: budget)
        let result = AdaptiveCurveSampler().sample(request, using: evaluator).result
        let samples = result.segments.flatMap(\.samples)
        var maximumConditionalChordBound = 0.0
        var maximumDenseChordDiagnostic = 0.0
        for segment in result.segments {
            for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                let width = (right.x - left.x).nextUp
                let bound: Double
                if right.x == 0.5 {
                    bound = ((sqrt(width).nextUp / 4).nextUp)
                } else {
                    let distance = (0.5 - right.x).nextDown
                    let distancePower = pow(distance, 1.5).nextDown
                    let denominator = (4 * distancePower).nextDown
                    let curvature = (1 / denominator).nextUp
                    bound = (((curvature * width).nextUp * width).nextUp / 8).nextUp
                }
                maximumConditionalChordBound = max(maximumConditionalChordBound, bound)
                for probe in 1..<128 {
                    let ratio = Double(probe) / 128
                    let parameter = left.x + width * ratio
                    let truth = sqrt(0.5 - parameter)
                    let chord = left.y + (right.y - left.y) * ratio
                    maximumDenseChordDiagnostic = max(maximumDenseChordDiagnostic, abs(truth - chord))
                }
            }
        }
        let coversDefinedSide = result.segments.count == 1
            && samples.first?.x == 0 && samples.last?.x == 0.5
            && zip(samples, samples.dropFirst()).allSatisfy { $1.x > $0.x }
        let hasExactRootSample = samples.contains { $0.x == 0.5 }
        let falseBridge = result.segments.contains { segment in
            zip(segment.samples, segment.samples.dropFirst()).contains { $0.x <= 0.5 && $1.x > 0.5 }
        }
        print("ITERATION_703_MIRROR quality=\(name) status=\(result.status) evals=\(result.evaluationCount) refinements=\(result.refinementCount) points=\(samples.count) coverage=\(coversDefinedSide) exact_root_sample=\(hasExactRootSample) false_bridge=\(falseBridge) bound=\(maximumConditionalChordBound) scan=\(maximumDenseChordDiagnostic) target=\(quality.maximumMidpointDeviation)")
        #expect(result.provenance.algorithmVersion == 53)
        #expect(result.status == .completed)
        #expect(coversDefinedSide)
        #expect(hasExactRootSample)
        #expect(samples.allSatisfy { $0.x <= 0.5 && $0.y.isFinite })
        #expect(!falseBridge)
        #expect(maximumConditionalChordBound <= quality.maximumMidpointDeviation)
        #expect(maximumDenseChordDiagnostic <= maximumConditionalChordBound)
        #expect(result.evaluationCount <= budget.maximumEvaluations)
        #expect(result.refinementCount <= budget.maximumSubdivisions)
    }
}
