import Foundation
#if canImport(Darwin)
import Darwin
#endif
import MathSemantics
@testable import Sampling
import Testing

private func iter695BenchmarkRSSBytes() -> UInt64? {
#if canImport(Darwin)
    var usage = rusage()
    guard getrusage(RUSAGE_SELF, &usage) == 0, usage.ru_maxrss >= 0 else { return nil }
    return UInt64(usage.ru_maxrss)
#else
    return nil
#endif
}

@Test func affineFiveThirdsCostProfile() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let rootNumber = try ExactNumber(numerator: 3, denominator: 8)
    let root = 3.0 / 8.0
    let rootExpr = Expr.number(rootNumber)
    let affineBase = Expr.binary(.subtract, variable, rootExpr)
    let exponent = Expr.number(try ExactNumber(numerator: 5, denominator: 3))
    let expression = Expr.binary(.multiply,
        .number(try ExactNumber(numerator: 100)),
        .binary(.power, affineBase, exponent))
    let condition = Condition.comparison(.greaterThanOrEqual, variable, rootExpr)
    let evidence = SamplingConditionEvidence.binary64PointObservation(
        method: "iteration-695-matched-cost-profile")
    let evaluator = SamplingEvaluationCapability(
        revision: 1,
        method: "iteration-695-matched-cost-profile",
        evaluate: { _, binding, parameter in
            guard binding == x else { return .unsupported("unexpected benchmark symbol") }
            let base = parameter - root
            guard base >= 0 else { return .undefined("outside defined side") }
            return .value(100 * pow(base, 5.0 / 3.0))
        },
        evaluateCondition: { _, binding, parameter in
            guard binding == x else { return .unsupported("unexpected benchmark condition") }
            return parameter >= root ? .satisfied(evidence) : .rejected(evidence)
        })
    let budget = SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 20_000,
        maximumEvaluations: 100_000, maximumSubdivisionDepth: 52)
    let repetitions = max(5, Int(ProcessInfo.processInfo.environment["SAMPLING_BENCH_REPETITIONS"] ?? "9") ?? 9)

    for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
            expression: expression,
            independentVariable: x,
            domain: try SamplingDomain(lowerBound: 0, upperBound: 1),
            domainCondition: condition,
            quality: quality,
            budget: budget)
        func sample() -> CurveSamplingResult {
            AdaptiveCurveSampler().sample(request, using: evaluator).result
        }
        for _ in 0..<2 { _ = sample() }
        var times: [Double] = []
        var reference: CurveSamplingResult?
        for _ in 0..<repetitions {
            let start = DispatchTime.now().uptimeNanoseconds
            let result = sample()
            times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
            if reference == nil { reference = result }
        }
        let sorted = times.sorted()
        let median = sorted[sorted.count / 2]
        let p95 = sorted[min(sorted.count - 1, Int(ceil(Double(sorted.count) * 0.95)) - 1)]
        let result = reference!
        let vertices = result.segments.reduce(0) { $0 + $1.samples.count }
        let raw = times.map { String($0) }.joined(separator: ";")
        print("ITER695_COST,\(quality.rawValue),\(String(describing: result.status)),\(result.evaluationCount),\(result.refinementCount),\(vertices),\(median),\(p95),\(iter695BenchmarkRSSBytes() ?? 0),\(raw)")
    }
}

@Test func affineFiveThirdsNestedResidualCostProfile() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let rootNumber = try ExactNumber(numerator: 3, denominator: 8)
    let root = 3.0 / 8.0
    let rootExpr = Expr.number(rootNumber)
    let displacement = Expr.binary(.subtract, variable, rootExpr)
    let cusp = Expr.binary(.multiply, .number(try ExactNumber(numerator: 100)),
        .binary(.power, displacement, .number(try ExactNumber(numerator: 5, denominator: 3))))
    let phase = Expr.binary(.add,
        .binary(.multiply, .number(try ExactNumber(numerator: 3)),
                .sine(.binary(.multiply, .number(try ExactNumber(numerator: 12)), variable))),
        .cosine(.binary(.multiply, .number(try ExactNumber(numerator: 7)), variable)))
    let residualOne = Expr.binary(.multiply, .number(try ExactNumber(numerator: 1, denominator: 50)),
                                  .sine(phase))
    let residualTwo = Expr.binary(.multiply, .number(try ExactNumber(numerator: 1, denominator: 200)),
                                  .cosine(.binary(.multiply, .number(try ExactNumber(numerator: 19)), variable)))
    let expression = Expr.binary(.add, residualTwo, .binary(.add, residualOne, cusp))
    let condition = Condition.comparison(.greaterThanOrEqual, variable, rootExpr)
    let evidence = SamplingConditionEvidence.binary64PointObservation(
        method: "iteration-697-nested-residual-cost-profile")
    let evaluator = SamplingEvaluationCapability(
        revision: 1,
        method: "iteration-697-nested-residual-cost-profile",
        evaluate: { _, binding, parameter in
            guard binding == x else { return .unsupported("unexpected nested-residual symbol") }
            let base = parameter - root
            guard base >= 0 else { return .undefined("outside the real 5/3 domain") }
            return .value(100 * pow(base, 5.0 / 3.0)
                + 0.02 * sin(3 * sin(12 * parameter) + cos(7 * parameter))
                + 0.005 * cos(19 * parameter))
        },
        evaluateCondition: { _, binding, parameter in
            guard binding == x else { return .unsupported("unexpected nested-residual condition") }
            return parameter >= root ? .satisfied(evidence) : .rejected(evidence)
        })
    let budget = SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 20_000,
        maximumEvaluations: 100_000, maximumSubdivisionDepth: 52)
    let repetitions = max(5, Int(ProcessInfo.processInfo.environment["SAMPLING_BENCH_REPETITIONS"] ?? "31") ?? 31)

    for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
            expression: expression,
            independentVariable: x,
            domain: try SamplingDomain(lowerBound: 0, upperBound: 1),
            domainCondition: condition,
            quality: quality,
            budget: budget)
        func sample() -> CurveSamplingResult {
            AdaptiveCurveSampler().sample(request, using: evaluator).result
        }
        for _ in 0..<2 { _ = sample() }
        var times: [Double] = []
        var reference: CurveSamplingResult?
        for _ in 0..<repetitions {
            let start = DispatchTime.now().uptimeNanoseconds
            let result = sample()
            times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
            if reference == nil { reference = result }
        }
        let sorted = times.sorted()
        let median = sorted[sorted.count / 2]
        let p95 = sorted[min(sorted.count - 1, Int(ceil(Double(sorted.count) * 0.95)) - 1)]
        let result = reference!
        let vertices = result.segments.reduce(0) { $0 + $1.samples.count }
        let raw = times.map { String($0) }.joined(separator: ";")
        print("ITER697_COST,\(quality.rawValue),\(String(describing: result.status)),\(result.evaluationCount),\(result.refinementCount),\(vertices),\(median),\(p95),\(iter695BenchmarkRSSBytes() ?? 0),\(raw)")
    }
}

@Test func smoothNestedAdditionControlCostProfile() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let phase = Expr.binary(.add,
        .binary(.multiply, .number(try ExactNumber(numerator: 3)),
                .sine(.binary(.multiply, .number(try ExactNumber(numerator: 12)), variable))),
        .cosine(.binary(.multiply, .number(try ExactNumber(numerator: 7)), variable)))
    let nestedSine = Expr.sine(phase)
    let highFrequencyCosine = Expr.binary(.multiply, .number(try ExactNumber(numerator: 1, denominator: 200)),
                                          .cosine(.binary(.multiply, .number(try ExactNumber(numerator: 19)), variable)))
    let expression = Expr.binary(.add, nestedSine, highFrequencyCosine)
    let evaluator = SamplingEvaluationCapability(
        revision: 1,
        method: "iteration-698-smooth-nested-addition-control",
        evaluate: { _, binding, parameter in
            guard binding == x else { return .unsupported("unexpected smooth-control symbol") }
            return .value(sin(3 * sin(12 * parameter) + cos(7 * parameter))
                + 0.005 * cos(19 * parameter))
        })
    let budget = SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 20_000,
        maximumEvaluations: 100_000, maximumSubdivisionDepth: 52)
    let repetitions = max(5, Int(ProcessInfo.processInfo.environment["SAMPLING_BENCH_REPETITIONS"] ?? "31") ?? 31)

    for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
            expression: expression,
            independentVariable: x,
            domain: try SamplingDomain(lowerBound: 0, upperBound: 1),
            domainCondition: nil,
            quality: quality,
            budget: budget)
        func sample() -> CurveSamplingResult {
            AdaptiveCurveSampler().sample(request, using: evaluator).result
        }
        for _ in 0..<2 { _ = sample() }
        var times: [Double] = []
        var reference: CurveSamplingResult?
        for _ in 0..<repetitions {
            let start = DispatchTime.now().uptimeNanoseconds
            let result = sample()
            times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
            if reference == nil { reference = result }
        }
        let result = reference!
        var fingerprint: UInt64 = 14_695_981_039_346_656_037
        var maximumDenseChordError = 0.0
        for segment in result.segments {
            for sample in segment.samples {
                fingerprint = (fingerprint ^ sample.x.bitPattern) &* 1_099_511_628_211
                fingerprint = (fingerprint ^ sample.y.bitPattern) &* 1_099_511_628_211
            }
            for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                for probe in 1..<128 {
                    let ratio = Double(probe) / 128
                    let parameter = left.x + (right.x - left.x) * ratio
                    let truth = sin(3 * sin(12 * parameter) + cos(7 * parameter))
                        + 0.005 * cos(19 * parameter)
                    let chord = left.y + (right.y - left.y) * ratio
                    maximumDenseChordError = max(maximumDenseChordError, abs(truth - chord))
                }
            }
        }
        let sorted = times.sorted()
        let median = sorted[sorted.count / 2]
        let p95 = sorted[min(sorted.count - 1, Int(ceil(Double(sorted.count) * 0.95)) - 1)]
        let vertices = result.segments.reduce(0) { $0 + $1.samples.count }
        let raw = times.map { String($0) }.joined(separator: ";")
        #expect(result.status == .completed)
        #expect(maximumDenseChordError <= quality.maximumMidpointDeviation)
        print("ITER698_COST,\(quality.rawValue),\(String(describing: result.status)),\(result.evaluationCount),\(result.refinementCount),\(vertices),\(fingerprint),\(maximumDenseChordError),\(median),\(p95),\(iter695BenchmarkRSSBytes() ?? 0),\(raw)")
    }
}
