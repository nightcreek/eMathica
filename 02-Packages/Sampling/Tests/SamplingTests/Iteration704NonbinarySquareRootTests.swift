import Foundation
import MathSemantics
@testable import Sampling
import Testing

@Test func affineSquareRootNonbinaryRootPreservesDefinedSideWithoutClaimingFullCoverage() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let threeTenths = Expr.number(try ExactNumber(numerator: 3, denominator: 10))
    let expression = Expr.unary(.squareRoot, .binary(.subtract, variable, threeTenths))
    let firstRepresentablePointAboveThreeTenths = 0.3.nextUp
    let evaluator = SamplingEvaluationCapability(
        revision: 1,
        method: "iteration-704-nonbinary-sqrt",
        evaluate: { _, binding, parameter in
            guard binding == x else { return .unsupported("unexpected variable") }
            guard parameter >= firstRepresentablePointAboveThreeTenths else {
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
        budget: SamplingBudget(
            maximumInitialSamples: 17,
            maximumSubdivisions: 20_000,
            maximumEvaluations: 100_000,
            maximumSubdivisionDepth: 52))

    let result = AdaptiveCurveSampler().sample(request, using: evaluator).result
    let samples = result.segments.flatMap(\.samples)
    let firstDefined = samples.map(\.x).min()
    let lastDefined = samples.map(\.x).max()
    let falseBridge = result.segments.contains { segment in
        zip(segment.samples, segment.samples.dropFirst()).contains {
            $0.x < firstRepresentablePointAboveThreeTenths && $1.x > firstRepresentablePointAboveThreeTenths
        }
    }
    print("ITERATION_704_NONBINARY version=\(result.provenance.algorithmVersion) status=\(result.status) evals=\(result.evaluationCount) refinements=\(result.refinementCount) points=\(samples.count) segments=\(result.segments.count) first=\(String(describing: firstDefined)) last=\(String(describing: lastDefined)) false_bridge=\(falseBridge)")
    #expect(!samples.isEmpty)
    #expect(firstDefined.map { $0 >= firstRepresentablePointAboveThreeTenths } == true)
    #expect(lastDefined == 1)
    #expect(!falseBridge)
    #expect(result.status == .partial(.floatingPointResolution))
}

@Test func reflectedAffineSquareRootNonbinaryRootPreservesDefinedLeftSide() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let threeTenths = Expr.number(try ExactNumber(numerator: 3, denominator: 10))
    let expression = Expr.unary(.squareRoot, .binary(.subtract, threeTenths, variable))
    let evaluator = SamplingEvaluationCapability(
        revision: 1,
        method: "iteration-704-reflected-nonbinary-sqrt",
        evaluate: { _, binding, parameter in
            guard binding == x else { return .unsupported("unexpected variable") }
            guard parameter <= 0.3 else {
                return .undefined("parameter lies above exact rational root")
            }
            return .value(sqrt(max(0, 0.3 - parameter)))
        })
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: expression,
        independentVariable: x,
        domain: try SamplingDomain(lowerBound: 0, upperBound: 1),
        domainCondition: nil,
        quality: .highQuality,
        budget: SamplingBudget(
            maximumInitialSamples: 17,
            maximumSubdivisions: 20_000,
            maximumEvaluations: 100_000,
            maximumSubdivisionDepth: 52))

    let result = AdaptiveCurveSampler().sample(request, using: evaluator).result
    let samples = result.segments.flatMap(\.samples)
    let firstDefined = samples.map(\.x).min()
    let lastDefined = samples.map(\.x).max()
    let falseBridge = result.segments.contains { segment in
        zip(segment.samples, segment.samples.dropFirst()).contains {
            $0.x < 0.3 && $1.x > 0.3
        }
    }
    print("ITERATION_704_REFLECTED_NONBINARY version=\(result.provenance.algorithmVersion) status=\(result.status) evals=\(result.evaluationCount) refinements=\(result.refinementCount) points=\(samples.count) segments=\(result.segments.count) first=\(String(describing: firstDefined)) last=\(String(describing: lastDefined)) false_bridge=\(falseBridge)")
    #expect(!samples.isEmpty)
    #expect(firstDefined == 0)
    #expect(lastDefined.map { $0 <= 0.3 } == true)
    #expect(!falseBridge)
    #expect(result.status == .partial(.floatingPointResolution))
}
