#if SAMPLING_RESEARCH_BENCHMARKS
import Foundation
import Darwin
import MathSemantics
import NumericalComputation
import PlaneFeature
@testable import Sampling
import Testing

private final class SamplingProbeDuration: @unchecked Sendable {
    private let lock = NSLock()
    private var accumulatedWall = 0.0
    private var accumulatedCPU = 0.0

    func add(wall: Double, cpu: Double) {
        lock.lock()
        accumulatedWall += wall
        accumulatedCPU += cpu
        lock.unlock()
    }

    var totals: (wall: Double, cpu: Double) {
        lock.lock()
        defer { lock.unlock() }
        return (accumulatedWall, accumulatedCPU)
    }
}

@inline(never) private func samplingProbeNoOpEvaluator() {}

@Test func printsD06ReleaseBenchmarkRowsAcrossQualityLevels() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let one = Expr.number(try ExactNumber(numerator: 1))
    let two = Expr.number(try ExactNumber(numerator: 2))
    let fixtures: [(String, Expr, SamplingDomain)] = [
        ("x^2", .binary(.power, .symbol(x), two), try SamplingDomain(lowerBound: -5, upperBound: 5)),
        ("sin(x)", .sine(.symbol(x)), try SamplingDomain(lowerBound: -5, upperBound: 5)),
        ("1/x", .binary(.divide, one, .symbol(x)), try SamplingDomain(lowerBound: -1, upperBound: 1)),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 11)
    let engine = SamplingEngine()

    for (name, expression, domain) in fixtures {
        for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
            var consumerDurations: [Double] = []
            var samplerDurations: [Double] = []
            var finalResult: CurveSamplingResult?
            for _ in 0..<10 {
                let consumer = PlaneCurveSamplingConsumer(
                    expression: expression,
                    independentVariable: x,
                    domain: domain, domainCondition: nil,
                    quality: quality,
                    evaluatorRevision: adapter.evaluatorRevision
                )
                _ = try consumer.sample(using: adapter.capability)
            }
            for _ in 0..<101 {
                let request = try PlaneCurveSamplingConsumer(
                    expression: expression,
                    independentVariable: x,
                    domain: domain, domainCondition: nil,
                    quality: quality,
                    evaluatorRevision: adapter.evaluatorRevision
                ).request()
                let start = ContinuousClock.now
                _ = try engine.sample(request, using: adapter.capability)
                samplerDurations.append(seconds(start.duration(to: .now)))
            }
            for _ in 0..<101 {
                let consumer = PlaneCurveSamplingConsumer(
                    expression: expression,
                    independentVariable: x,
                    domain: domain, domainCondition: nil,
                    quality: quality,
                    evaluatorRevision: adapter.evaluatorRevision
                )
                let start = ContinuousClock.now
                let result = try consumer.sample(using: adapter.capability)
                let elapsed = start.duration(to: .now)
                consumerDurations.append(seconds(elapsed))
                finalResult = result
            }
            guard let result = finalResult else { Issue.record("Benchmark produced no result"); continue }
            let sorted = consumerDurations.sorted()
            let sortedSampler = samplerDurations.sorted()
            let medianSeconds = sorted[sorted.count / 2]
            let p95Seconds = sorted[Int(ceil(0.95 * Double(sorted.count))) - 1]
            let samplerMedianSeconds = sortedSampler[sortedSampler.count / 2]
            let samplerP95Seconds = sortedSampler[Int(ceil(0.95 * Double(sortedSampler.count))) - 1]
            let pointCount = result.segments.reduce(0) { $0 + $1.samples.count }
            let exactError = maximumChordError(result.segments, function: name, yScale: 1)
            let errorBound = maximumInterpolationBound(result.segments, function: name, yScale: 1)
            print("D06_BENCH fixture=\(name) quality=\(quality.rawValue) consumer_median_ms=\(medianSeconds * 1_000) consumer_p95_ms=\(p95Seconds * 1_000) sampler_median_ms=\(samplerMedianSeconds * 1_000) sampler_p95_ms=\(samplerP95Seconds * 1_000) samples=101 evals=\(result.evaluationCount) points=\(pointCount) refinements=\(result.refinementCount) max_world_error=\(exactError) second_derivative_bound=\(errorBound) segments=\(result.segments.count) status=\(result.status)")
            #expect(exactError <= errorBound + 1e-10)
            print("D06_RAW stage=consumer fixture=\(name) quality=\(quality.rawValue) sample_ms=\(consumerDurations.map { String($0 * 1_000) }.joined(separator: ","))")
            print("D06_RAW stage=sampler fixture=\(name) quality=\(quality.rawValue) sample_ms=\(samplerDurations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(result.basis.request.quality == quality)
            #expect(result.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
            switch name {
            case "x^2":
                #expect(result.segments.flatMap(\.samples).allSatisfy { abs($0.y - $0.x * $0.x) < 1e-10 })
            case "sin(x)":
                #expect(result.segments.flatMap(\.samples).allSatisfy { abs($0.y - Foundation.sin($0.x)) < 1e-10 })
            case "1/x":
                #expect(result.segments.count == 2)
                #expect(result.segments[0].samples.allSatisfy { $0.x < 0 })
                #expect(result.segments[1].samples.allSatisfy { $0.x > 0 })
                #expect(result.status != .completed)
            default:
                Issue.record("Unknown D06 benchmark fixture")
            }
        }
    }
}

@Test func printsAnalyticExpLogCuspBenchmarkRowsAcrossQualityLevels() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    // These are sampler-level analytic fixtures: exp/log/abs are not currently Expr cases.
    let placeholder = Expr.symbol(x)
    let fixtures: [(String, SamplingDomain)] = [
        ("exp(x)", try SamplingDomain(lowerBound: -2, upperBound: 2)),
        ("log(x)", try SamplingDomain(lowerBound: 0.25, upperBound: 4)),
        ("abs(x)", try SamplingDomain(lowerBound: -1.3, upperBound: 2.7)),
    ]
    let engine = SamplingEngine()
    for (name, domain) in fixtures {
        let capability = SamplingEvaluationCapability(revision: 1, method: "analytic-\(name)") { _, _, value in
            switch name {
            case "exp(x)": return .value(Foundation.exp(value))
            case "log(x)": return value > 0 ? .value(Foundation.log(value)) : .undefined("log domain")
            case "abs(x)": return .value(abs(value))
            default: return .unsupported("unknown fixture")
            }
        }
        for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
            let consumer = PlaneCurveSamplingConsumer(expression: placeholder, independentVariable: x,
                domain: domain, domainCondition: nil, quality: quality, evaluatorRevision: capability.revision)
            let request = try consumer.request()
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("analytic fixture produced no result"); continue }
            let sorted = durations.sorted()
            let error = maximumChordError(sampled.segments, function: name, yScale: 1)
            let bound = maximumInterpolationBound(sampled.segments, function: name, yScale: 1)
            print("ANALYTIC_BENCH fixture=\(name) quality=\(quality.rawValue) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(sampled.segments.reduce(0) { $0 + $1.samples.count }) exact_error=\(error) curvature_bound=\(bound) status=\(sampled.status)")
            print("ANALYTIC_RAW fixture=\(name) quality=\(quality.rawValue) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(error <= bound + 1e-9)
            #expect(sampled.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
        }
    }
}

@Test func printsNestedFunctionAccuracyAndTimingAcrossQualityLevels() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    // Sampler-level analytic fixtures: the current Expr/evaluator contract does not
    // represent arbitrary exp/log/sqrt compositions, so keep the expression as a
    // placeholder and measure the injected mathematical capability explicitly.
    let placeholder = Expr.symbol(x)
    let fixtures: [(String, SamplingDomain)] = [
        ("softplus=log(1+exp(x))", try SamplingDomain(lowerBound: -4, upperBound: 4)),
        ("double-exp=exp(exp(x))", try SamplingDomain(lowerBound: -1, upperBound: 0.5)),
        ("sqrt1px2=sqrt(1+x^2)", try SamplingDomain(lowerBound: -4, upperBound: 4)),
    ]
    let engine = SamplingEngine()
    for (name, domain) in fixtures {
        let capability = SamplingEvaluationCapability(revision: 1, method: "nested-analytic-\(name)") { _, _, value in
            switch name {
            case "softplus=log(1+exp(x))": return .value(log1p(exp(value)))
            case "double-exp=exp(exp(x))": return .value(exp(exp(value)))
            case "sqrt1px2=sqrt(1+x^2)": return .value(sqrt(1 + value * value))
            default: return .unsupported("unknown nested fixture")
            }
        }
        for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
            let request = try PlaneCurveSamplingConsumer(expression: placeholder, independentVariable: x,
                domain: domain, domainCondition: nil, quality: quality,
                evaluatorRevision: capability.revision).request()
            for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("nested fixture produced no result: \(name)"); continue }
            let sorted = durations.sorted()
            let error = maximumNestedFunctionChordError(sampled.segments, function: name)
            let bound = maximumNestedFunctionInterpolationBound(sampled.segments, function: name)
            let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
            let coverage = parameterCoverage(sampled.segments, domain: domain)
            print("NESTED_BENCH fixture=\(name) quality=\(quality.rawValue) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) exact_polyline_error=\(error) second_derivative_bound=\(bound) coverage=\(coverage) status=\(sampled.status)")
            print("NESTED_RAW fixture=\(name) quality=\(quality.rawValue) stage=sampler sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(error.isFinite)
            #expect(bound.isFinite)
            #expect(error <= bound + 1e-9)
            #expect(coverage >= 0.999)
            #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
            #expect(sampled.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
        }
    }
}

@Test func printsAdversarialNestedFunctionAccuracyAndTiming() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let placeholder = Expr.symbol(x)
    // These are opaque-provider stress probes: the request carries a placeholder
    // identity Expr while the injected capability returns the named function.
    // They test the limits of point-only estimators, not a faithful Expr evaluator.
    let fixtures: [(String, SamplingDomain)] = [
        ("sin(exp(2x))", try SamplingDomain(lowerBound: -1, upperBound: 1)),
        ("exp(sin(12x))", try SamplingDomain(lowerBound: -2, upperBound: 2)),
        ("softplus(18sin(2x))", try SamplingDomain(lowerBound: -2, upperBound: 2)),
        ("sqrt(abs(x-0.123))", try SamplingDomain(lowerBound: -1, upperBound: 1)),
        ("narrow-gaussian(mu=0.173,sigma=0.003)", try SamplingDomain(lowerBound: 0, upperBound: 1)),
    ]
    let value: @Sendable (String, Double) -> Double = { name, x in
        switch name {
        case "sin(exp(2x))": return sin(exp(2 * x))
        case "exp(sin(12x))": return exp(sin(12 * x))
        case "softplus(18sin(2x))": return log1p(exp(18 * sin(2 * x)))
        case "sqrt(abs(x-0.123))": return sqrt(abs(x - 0.123))
        case "narrow-gaussian(mu=0.173,sigma=0.003)": return exp(-pow((x - 0.173) / 0.003, 2))
        default: preconditionFailure("unknown adversarial fixture")
        }
    }
    let engine = SamplingEngine()
    for (name, domain) in fixtures {
        let capability = SamplingEvaluationCapability(revision: 1, method: "adversarial-nested-\(name)") { _, _, parameter in
            .value(value(name, parameter))
        }
        for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
            let request = try PlaneCurveSamplingConsumer(expression: placeholder, independentVariable: x,
                domain: domain, domainCondition: nil, quality: quality,
                evaluatorRevision: capability.revision).request()
            for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
            var durations: [Double] = []
            var sampled: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                sampled = try engine.sample(request, using: capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let result = sampled else { Issue.record("adversarial nested fixture produced no result: \(name)"); continue }
            let sorted = durations.sorted()
            let points = result.segments.reduce(0) { $0 + $1.samples.count }
            let coverage = parameterCoverage(result.segments, domain: domain)
            let error = denseCoveredPolylineResidual(result.segments, domain: domain) { value(name, $0) }
            print("NESTED_ADVERSARIAL fixture=\(name) quality=\(quality.rawValue) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(result.evaluationCount) points=\(points) refinements=\(result.refinementCount) covered_domain_error=\(error) coverage=\(coverage) status=\(result.status)")
            print("NESTED_ADVERSARIAL_RAW fixture=\(name) quality=\(quality.rawValue) stage=sampler sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(error.isFinite)
            #expect(coverage >= 0.999)
            #expect(result.evaluationCount <= request.budget.maximumEvaluations)
            #expect(result.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
        }
    }
}

@Test func printsFaithfulRemovableSingularityAliasRegression() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let pole = Expr.number(try ExactNumber(numerator: 173, denominator: 1_000))
    let shifted = Expr.binary(.subtract, variable, pole)
    let expression = Expr.binary(.divide, shifted, shifted)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 95)
    let capability = adapter.capability
    guard case .undefined = capability.evaluate(expression, binding: x, value: 0.173) else {
        Issue.record("the faithful Plane evaluator should report the removable singularity as undefined")
        return
    }
    let request = try PlaneCurveSamplingConsumer(
        expression: expression,
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .highQuality,
        evaluatorRevision: capability.revision
    ).request()
    let engine = SamplingEngine()
    for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
    var durations: [Double] = []
    var result: CurveSamplingResult?
    for _ in 0..<101 {
        let start = ContinuousClock.now
        result = try engine.sample(request, using: capability)
        durations.append(seconds(start.duration(to: .now)))
    }
    guard let sampled = result else { Issue.record("removable singularity sample missing"); return }
    let sorted = durations.sorted()
    let coverage = parameterCoverage(sampled.segments, domain: domain)
    let crossesHole = sampled.segments.contains { segment in
        guard let first = segment.samples.first?.parameter,
              let last = segment.samples.last?.parameter else { return false }
        return first < 0.173 && last > 0.173
    }
    let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
    print("FAITHFUL_REMOVABLE_SINGULARITY median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) segments=\(sampled.segments.count) coverage=\(coverage) status=\(sampled.status) crosses_undefined_parameter=\(crossesHole)")
    print("FAITHFUL_REMOVABLE_SINGULARITY_RAW sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
    #expect(sampled.status != .completed)
    #expect(!crossesHole)
    #expect(sampled.segments.count == 2)
    #expect(coverage < 1)
}

@Test func affineNegativePowerPoleCannotBeConnectedAcross() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let pole = Expr.number(try ExactNumber(numerator: 173, denominator: 1_000))
    let shifted = Expr.binary(.subtract, variable, pole)
    let expression = Expr.binary(.power, shifted, .number(try ExactNumber(numerator: -1)))
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 96)
    let capability = adapter.capability
    guard case .failure = capability.evaluate(expression, binding: x, value: 0.173) else {
        Issue.record("the faithful Plane evaluator should fail numerically at a negative-power pole")
        return
    }
    let request = try PlaneCurveSamplingConsumer(
        expression: expression,
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .highQuality,
        evaluatorRevision: capability.revision
    ).request()
    let sampled = SamplingEngine().sample(request, using: capability)
    let crossesPole = sampled.segments.contains { segment in
        guard let first = segment.samples.first?.parameter,
              let last = segment.samples.last?.parameter else { return false }
        return first < 0.173 && last > 0.173
    }
    #expect(sampled.status != .completed)
    #expect(!crossesPole)
    #expect(sampled.segments.count == 2)
    #expect(parameterCoverage(sampled.segments, domain: domain) < 1)
}

@Test func affinePoleBreakSurvivesSubdivisionEvaluationBudgetExhaustion() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let pole = Expr.number(try ExactNumber(numerator: 173, denominator: 1_000))
    let shifted = Expr.binary(.subtract, variable, pole)
    let expression = Expr.binary(.divide, shifted, shifted)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 97)
    let capability = adapter.capability
    let request = try PlaneCurveSamplingConsumer(
        expression: expression,
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .highQuality,
        budget: SamplingBudget(
            maximumInitialSamples: 17,
            maximumSubdivisions: 100,
            maximumEvaluations: 17,
            maximumSubdivisionDepth: 12
        ),
        evaluatorRevision: capability.revision
    ).request()
    let sampled = SamplingEngine().sample(request, using: capability)
    let crossesHole = sampled.segments.contains { segment in
        guard let first = segment.samples.first?.parameter,
              let last = segment.samples.last?.parameter else { return false }
        return first < 0.173 && last > 0.173
    }
    #expect(sampled.status == .budgetExceeded(.maximumEvaluations))
    #expect(!crossesHole)
    #expect(sampled.segments.count == 2)
}

@Test func printsSemanticallyValidAdversarialExpressionBenchmarks() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func number(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    let xExpr = Expr.symbol(x)
    let xPlusPoint01 = Expr.binary(.add, xExpr, try number(1, 100))
    let inversePhase = Expr.binary(.divide, try number(1), xPlusPoint01)
    let nestedOscillation = Expr.sine(inversePhase)
    let centered = Expr.binary(.subtract, xExpr, try number(173, 1_000))
    let normalized = Expr.binary(.divide, centered, try number(1, 1_000))
    let squared = Expr.binary(.power, normalized, try number(2))
    let narrowPeak = Expr.binary(.divide, try number(1), Expr.binary(.add, try number(1), squared))
    let xPlusPoint02 = Expr.binary(.add, xExpr, try number(2, 100))
    let inversePhase02 = Expr.binary(.divide, try number(1), xPlusPoint02)
    let xPlusPoint15 = Expr.binary(.add, xExpr, try number(15, 100))
    let inversePhase15 = Expr.binary(.divide, try number(1), xPlusPoint15)
    let innerWave = Expr.sine(inversePhase15)
    let nestedPhase = Expr.binary(.add, inversePhase02, Expr.binary(.multiply, try number(3), innerWave))
    let nestedOscillationWithWarp = Expr.sine(nestedPhase)
    let modulation = Expr.cosine(Expr.binary(.multiply, try number(24), xExpr))
    let narrowModulatedPeak = Expr.binary(.divide,
        Expr.binary(.add, try number(1), Expr.binary(.multiply, try number(1, 2), modulation)),
        Expr.binary(.add, try number(1), squared))
    let fixtures: [(String, Expr, SamplingDomain, @Sendable (Double) -> Double)] = [
        ("sin(1/(x+0.01))", nestedOscillation, try SamplingDomain(lowerBound: 0, upperBound: 1), { sin(1 / ($0 + 0.01)) }),
        ("1/(1+((x-0.173)/0.001)^2)", narrowPeak, try SamplingDomain(lowerBound: 0, upperBound: 1), { 1 / (1 + pow(($0 - 0.173) / 0.001, 2)) }),
        ("sin(1/(x+0.02)+3sin(1/(x+0.15)))", nestedOscillationWithWarp, try SamplingDomain(lowerBound: 0, upperBound: 1), { sin(1 / ($0 + 0.02) + 3 * sin(1 / ($0 + 0.15))) }),
        ("(1+0.5cos(24x))/(1+((x-0.173)/0.001)^2)", narrowModulatedPeak, try SamplingDomain(lowerBound: 0, upperBound: 1), { (1 + 0.5 * cos(24 * $0)) / (1 + pow(($0 - 0.173) / 0.001, 2)) }),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 77)
    let capability = adapter.capability
    let engine = SamplingEngine()
    for (name, expression, domain, reference) in fixtures {
        for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
            let request = try PlaneCurveSamplingConsumer(expression: expression, independentVariable: x,
                domain: domain, domainCondition: nil, quality: quality,
                evaluatorRevision: capability.revision).request()
            for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
            var durations: [Double] = []
            var sampled: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                sampled = try engine.sample(request, using: capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let result = sampled else { Issue.record("semantic fixture produced no result: \(name)"); continue }
            let sorted = durations.sorted()
            let points = result.segments.reduce(0) { $0 + $1.samples.count }
            let coverage = parameterCoverage(result.segments, domain: domain)
            let error = denseCoveredPolylineResidual(result.segments, domain: domain, function: reference)
            print("NESTED_EXPR_BENCH fixture=\(name) quality=\(quality.rawValue) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(result.evaluationCount) points=\(points) refinements=\(result.refinementCount) covered_domain_error=\(error) coverage=\(coverage) status=\(result.status)")
            print("NESTED_EXPR_RAW fixture=\(name) quality=\(quality.rawValue) stage=sampler sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(error.isFinite)
            #expect(coverage >= 0.999)
            let tolerance: Double = switch quality {
            case .interactivePreview: 0.45
            case .standard: 0.12
            case .highQuality: 0.025
            }
            #expect(error <= tolerance + 1e-6)
            #expect(result.evaluationCount <= request.budget.maximumEvaluations)
            #expect(result.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
        }
    }
}

@Test func printsDeepNestedTrigonometricExpressionBenchmarks() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ a: Expr, _ b: Expr) -> Expr { .binary(.add, a, b) }
    func mul(_ a: Expr, _ b: Expr) -> Expr { .binary(.multiply, a, b) }
    func div(_ a: Expr, _ b: Expr) -> Expr { .binary(.divide, a, b) }
    let xExpr = Expr.symbol(x)
    let xPlus03 = add(xExpr, try n(3, 100))
    let xPlus12 = add(xExpr, try n(12, 100))
    let xPlus28 = add(xExpr, try n(28, 100))
    let phaseA = div(try n(1), xPlus03)
    let phaseB = div(try n(1), xPlus12)
    let phaseC = div(try n(1), xPlus28)
    let nestedPhase = add(phaseA, mul(try n(2), Expr.cosine(add(phaseB, Expr.sine(phaseC)))))
    let nested = Expr.sine(nestedPhase)
    let carrier = Expr.sine(mul(try n(18), xExpr))
    let nestedCarrier = Expr.cosine(mul(try n(7), Expr.sine(add(mul(try n(3), xExpr), carrier))))
    let square: Expr = .binary(.power, .binary(.subtract, xExpr, try n(41, 100)), try n(2))
    let narrowEnvelope = div(try n(1), add(try n(1), mul(try n(400), square)))
    let modulated = mul(narrowEnvelope, add(try n(1), mul(try n(1, 2), nestedCarrier)))
    let piX = mul(.pi, xExpr)
    let aliasedNestedPhase = add(
        mul(try n(1024), piX),
        mul(try n(1, 4), Expr.sine(mul(try n(64), piX)))
    )
    let aliasedNested = Expr.sine(aliasedNestedPhase)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let fixtures: [(String, Expr, @Sendable (Double) -> Double)] = [
        ("sin(1/(x+.03)+2cos(1/(x+.12)+sin(1/(x+.28))))", nested,
         { sin(1 / ($0 + 0.03) + 2 * cos(1 / ($0 + 0.12) + sin(1 / ($0 + 0.28)))) }),
        ("cos(7sin(3x+sin(18x)))", nestedCarrier,
         { cos(7 * sin(3 * $0 + sin(18 * $0))) }),
        ("narrow_rational*(1+.5*cos(7sin(3x+sin(18x))))", modulated,
         { 1 / (1 + 400 * pow($0 - 0.41, 2)) * (1 + 0.5 * cos(7 * sin(3 * $0 + sin(18 * $0)))) }),
        ("sin(1024pi*x+.25sin(64pi*x))", aliasedNested,
         { sin(1024 * .pi * $0 + 0.25 * sin(64 * .pi * $0)) }),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 93)
    let engine = SamplingEngine()
    for (name, expression, reference) in fixtures {
        for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
            let request = try PlaneCurveSamplingConsumer(expression: expression, independentVariable: x,
                domain: domain, domainCondition: nil, quality: quality,
                evaluatorRevision: adapter.evaluatorRevision).request()
            for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: adapter.capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("deep nested sample missing: \(name)"); continue }
            let sorted = durations.sorted()
            let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
            let coverage = parameterCoverage(sampled.segments, domain: domain)
            let errorReport = denseEmpiricalPolylineErrorReport(sampled.segments, domain: domain, function: reference)
            let error = errorReport.coveredDomainMaximum
            print("DEEP_NESTED_EXPR fixture=\(name) quality=\(quality.rawValue) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) covered_domain_error=\(error) full_domain_error=\(errorReport.fullDomainMaximum) uncovered_reference_samples=\(errorReport.uncoveredReferenceSamples) coverage=\(coverage) status=\(sampled.status)")
            print("DEEP_NESTED_RAW fixture=\(name) quality=\(quality.rawValue) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(coverage >= 0 && coverage <= 1)
            if coversSampleDomain(sampled.segments, domain: domain) {
                #expect(errorReport.fullDomainMaximum.isFinite)
            } else {
                #expect(errorReport.fullDomainMaximum == .infinity)
                #expect(sampled.status != .completed)
            }
            #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
            #expect(sampled.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
            if name == "sin(1024pi*x+.25sin(64pi*x))" {
                if sampled.status == .completed {
                    #expect(coverage == 1)
                    #expect(error <= quality.maximumMidpointDeviation)
                } else {
                    #expect(coverage < 1 || error <= quality.maximumMidpointDeviation)
                }
                if coverage > 0 {
                    #expect(error < 1.0)
                } else {
                    #expect(errorReport.fullDomainMaximum == .infinity)
                }
            } else if name == "narrow-gaussian(mu=0.173,sigma=0.003)" {
                // A finite point-only transcript cannot rule out a hidden narrow
                // feature from this intentionally opaque, mismatched capability.
                #expect(sampled.status == .completed)
                #expect(error > 0.9)
                #expect(sampled.provenance.connectionEvidence == .parameterMidpointDeviationEstimate)
            } else {
                #expect(sampled.status == .completed)
            }
        }
    }
}

@Test func printsNestedHighFrequencyCurvatureBudgetFrontier() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let xv = Expr.symbol(x)
    let fastAngle = Expr.binary(.multiply,
        Expr.binary(.multiply, .number(try ExactNumber(numerator: 1024)), .pi), xv)
    let slowAngle = Expr.binary(.multiply,
        Expr.binary(.multiply, .number(try ExactNumber(numerator: 64)), .pi), xv)
    let phase = Expr.binary(.add, fastAngle, Expr.binary(.multiply,
        .number(try ExactNumber(numerator: 1, denominator: 4)), Expr.sine(slowAngle)))
    let expression = Expr.sine(phase)
    let reference: @Sendable (Double) -> Double = { value in
        sin(1024 * .pi * value + 0.25 * sin(64 * .pi * value))
    }
    let adapter = PlaneScalarSamplingAdapter(revision: 121)
    let engine = SamplingEngine()
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)

    for subdivisionCap in [500, 1_000, 2_000, 3_000, 4_000, 6_000, 8_000, 10_000, 12_000, 16_000] {
        let request = try PlaneCurveSamplingConsumer(
            expression: expression,
            independentVariable: x,
            domain: domain,
            domainCondition: nil,
            quality: .highQuality,
            budget: SamplingBudget(
                maximumInitialSamples: 17,
                maximumSubdivisions: subdivisionCap,
                maximumEvaluations: 25_000,
                maximumSubdivisionDepth: 20
            ),
            evaluatorRevision: adapter.evaluatorRevision
        ).request()
        for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
        var durations: [Double] = []
        var result: CurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: adapter.capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else {
            Issue.record("nested high-frequency budget-frontier sample missing at cap \(subdivisionCap)")
            continue
        }
        let sorted = durations.sorted()
        let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
        let error = denseEmpiricalPolylineErrorReport(sampled.segments, domain: domain, function: reference)
        let coverage = parameterCoverage(sampled.segments, domain: domain)
        print("NESTED_HIGH_FREQUENCY_FRONTIER cap=\(subdivisionCap) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) covered_E=\(error.coveredDomainMaximum) full_E=\(error.fullDomainMaximum) uncovered=\(error.uncoveredReferenceSamples) coverage=\(coverage) status=\(sampled.status)")
        print("NESTED_HIGH_FREQUENCY_RAW cap=\(subdivisionCap) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(sampled.refinementCount <= subdivisionCap)
        #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
        #expect(coverage >= 0 && coverage <= 1)
        if coversSampleDomain(sampled.segments, domain: domain) {
            #expect(error.fullDomainMaximum.isFinite)
        } else {
            #expect(error.fullDomainMaximum == .infinity)
            #expect(sampled.status != .completed)
        }
    }
}

@Test func printsAdditionalNestedCompositionStressBenchmarks() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ a: Expr, _ b: Expr) -> Expr { .binary(.add, a, b) }
    func mul(_ a: Expr, _ b: Expr) -> Expr { .binary(.multiply, a, b) }
    func div(_ a: Expr, _ b: Expr) -> Expr { .binary(.divide, a, b) }
    func exprPower(_ a: Expr, _ exponent: Int64) throws -> Expr {
        .binary(.power, a, try n(exponent))
    }
    let xv = Expr.symbol(x)
    let x2 = try exprPower(xv, 2)
    let x3 = try exprPower(xv, 3)
    let firstNested = Expr.sine(mul(
        try n(5), Expr.sine(add(mul(try n(3), x2), Expr.cosine(mul(try n(11), xv))))
    ))
    let secondPhase = add(mul(try n(2), xv), Expr.sine(mul(try n(17), x3)))
    let secondNested = Expr.cosine(mul(try n(4), Expr.sine(secondPhase)))
    let thirdPhase = add(
        div(try n(1), add(xv, try n(4, 100))),
        Expr.sine(mul(try n(9), xv))
    )
    let thirdNested = Expr.sine(mul(try n(2), Expr.cosine(thirdPhase)))
    let fixtures: [(String, Expr, @Sendable (Double) -> Double, SamplingDomain)] = [
        ("sin(5sin(3x²+cos(11x)))", firstNested,
         { sin(5 * sin(3 * $0 * $0 + cos(11 * $0))) },
         try SamplingDomain(lowerBound: -1.5, upperBound: 1.5)),
        ("cos(4sin(2x+sin(17x³)))", secondNested,
         { cos(4 * sin(2 * $0 + sin(17 * Foundation.pow($0, 3)))) },
         try SamplingDomain(lowerBound: -1, upperBound: 1)),
        ("sin(2cos(1/(x+.04)+sin(9x)))", thirdNested,
         { sin(2 * cos(1 / ($0 + 0.04) + sin(9 * $0))) },
         try SamplingDomain(lowerBound: 0, upperBound: 1)),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 111)
    let engine = SamplingEngine()
    for (name, expression, reference, domain) in fixtures {
        for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
            let request = try PlaneCurveSamplingConsumer(expression: expression, independentVariable: x,
                domain: domain, domainCondition: nil, quality: quality,
                evaluatorRevision: adapter.evaluatorRevision).request()
            for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: adapter.capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("nested stress sample missing: \(name)"); continue }
            let sorted = durations.sorted()
            let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
            let error = denseCoveredPolylineResidual(sampled.segments, domain: domain, function: reference)
            let coverage = parameterCoverage(sampled.segments, domain: domain)
            print("NESTED_STRESS fixture=\(name) quality=\(quality.rawValue) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) covered_domain_error=\(error) coverage=\(coverage) status=\(sampled.status)")
            print("NESTED_STRESS_RAW fixture=\(name) quality=\(quality.rawValue) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(error.isFinite)
            #expect(coverage >= 0.99)
            #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
            #expect(sampled.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
        }
    }
}

@Test func printsHarderNestedCompositionStressBenchmarks() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ a: Expr, _ b: Expr) -> Expr { .binary(.add, a, b) }
    func sub(_ a: Expr, _ b: Expr) -> Expr { .binary(.subtract, a, b) }
    func mul(_ a: Expr, _ b: Expr) -> Expr { .binary(.multiply, a, b) }
    func div(_ a: Expr, _ b: Expr) -> Expr { .binary(.divide, a, b) }
    func pow(_ a: Expr, _ exponent: Int64) throws -> Expr {
        .binary(.power, a, try n(exponent))
    }
    let xv = Expr.symbol(x)
    let x2 = try pow(xv, 2)
    let x3 = try pow(xv, 3)

    let deepPhase = add(
        mul(try n(6), Expr.sine(add(mul(try n(7), x2), Expr.cosine(mul(try n(23), xv))))),
        mul(try n(1, 2), Expr.sine(mul(try n(31), x3)))
    )
    let deepOscillation = Expr.cosine(mul(try n(3), Expr.sine(deepPhase)))

    let nearPolePhase = add(
        div(try n(1), add(xv, try n(1, 1000))),
        mul(try n(1, 4), Expr.sine(div(try n(1), add(xv, try n(1, 25)))))
    )
    let nestedNearPole = Expr.sine(nearPolePhase)

    let offset = sub(xv, try n(173, 1000))
    let narrowEnvelope = div(try n(1), add(try n(1), mul(try n(250_000), try pow(offset, 4))))
    let nestedCarrier = Expr.cosine(mul(try n(5), Expr.sine(add(
        mul(try n(4), xv), Expr.sine(mul(try n(29), x2))
    ))))
    let narrowModulated = mul(narrowEnvelope, add(try n(1), mul(try n(1, 2), nestedCarrier)))

    let fixtures: [(String, Expr, @Sendable (Double) -> Double)] = [
        ("cos(3sin(6sin(7x²+cos(23x))+.5sin(31x³)))", deepOscillation,
         { value in Foundation.cos(3 * Foundation.sin(6 * Foundation.sin(7 * value * value + Foundation.cos(23 * value)) + 0.5 * Foundation.sin(31 * value * value * value))) }),
        ("sin(1/(x+.001)+.25sin(1/(x+.04)))", nestedNearPole,
         { value in Foundation.sin(1 / (value + 0.001) + 0.25 * Foundation.sin(1 / (value + 0.04))) }),
        ("(1/(1+250000(x-.173)^4))*(1+.5cos(5sin(4x+sin(29x²))))", narrowModulated,
         { value in
             let delta = value - 0.173
             let envelope = 1 / (1 + 250_000 * Foundation.pow(delta, 4))
             let carrier = Foundation.cos(5 * Foundation.sin(4 * value + Foundation.sin(29 * value * value)))
             return envelope * (1 + 0.5 * carrier)
         }),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 112)
    let engine = SamplingEngine()
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    for (name, expression, reference) in fixtures {
        for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
            let request = try PlaneCurveSamplingConsumer(expression: expression, independentVariable: x,
                domain: domain, domainCondition: nil, quality: quality,
                evaluatorRevision: adapter.evaluatorRevision).request()
            for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: adapter.capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("hard nested stress sample missing: \(name)"); continue }
            let sorted = durations.sorted()
            let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
            let errorReport = denseEmpiricalPolylineErrorReport(sampled.segments, domain: domain, function: reference)
            let error = errorReport.coveredDomainMaximum
            let coverage = parameterCoverage(sampled.segments, domain: domain)
            print("HARD_NESTED_STRESS fixture=\(name) quality=\(quality.rawValue) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) covered_domain_error=\(error) full_domain_error=\(errorReport.fullDomainMaximum) uncovered_reference_samples=\(errorReport.uncoveredReferenceSamples) coverage=\(coverage) status=\(sampled.status)")
            print("HARD_NESTED_STRESS_RAW fixture=\(name) quality=\(quality.rawValue) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(error.isFinite)
            #expect(coverage >= 0.99)
            #expect(errorReport.uncoveredReferenceSamples == 0 || errorReport.fullDomainMaximum == .infinity)
            #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
            #expect(sampled.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
        }
    }
}

@Test func printsAdditionalNestedDifficultyAccuracyTimingBenchmarks() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ a: Expr, _ b: Expr) -> Expr { .binary(.add, a, b) }
    func sub(_ a: Expr, _ b: Expr) -> Expr { .binary(.subtract, a, b) }
    func mul(_ a: Expr, _ b: Expr) -> Expr { .binary(.multiply, a, b) }
    func div(_ a: Expr, _ b: Expr) -> Expr { .binary(.divide, a, b) }
    func pow(_ a: Expr, _ exponent: Int64) throws -> Expr { .binary(.power, a, try n(exponent)) }
    func sqrtExpr(_ value: Expr) -> Expr { .unary(.squareRoot, value) }

    let xv = Expr.symbol(x)
    let pi = Expr.pi
    let highFrequencyPhase = add(
        mul(try n(9), Expr.sine(add(mul(try n(5), xv), Expr.cosine(mul(try n(17), try pow(xv, 2)))))),
        mul(try n(1, 3), Expr.sine(mul(try n(37), try pow(xv, 3))))
    )
    let cuspWave = sqrtExpr(add(try n(1), Expr.sine(mul(mul(try n(32), pi), xv))))
    let nearPolePhase = add(
        div(try n(1), add(xv, try n(1, 100))),
        Expr.sine(div(try n(2), add(xv, try n(1, 10))))
    )
    let nearPoleWave = Expr.cosine(nearPolePhase)
    let peakOffset = sub(xv, try n(371, 1_000))
    let narrowEnvelope = div(try n(1), add(try n(1), mul(try n(1_000_000), try pow(peakOffset, 2))))
    let nestedCarrier = Expr.cosine(mul(try n(4), Expr.sine(add(
        mul(try n(8), xv), Expr.cosine(mul(try n(19), try pow(xv, 2)))
    ))))
    let narrowModulated = mul(narrowEnvelope, add(try n(1), nestedCarrier))

    let fixtures: [(String, Expr, @Sendable (Double) -> Double)] = [
        ("9sin(5x+cos(17x²))+(1/3)sin(37x³)", highFrequencyPhase,
         { value in 9 * sin(5 * value + cos(17 * value * value)) + (1.0 / 3.0) * sin(37 * value * value * value) }),
        ("sqrt(1+sin(32πx))", cuspWave,
         { value in sqrt(1 + sin(32 * Double.pi * value)) }),
        ("cos(1/(x+.01)+sin(2/(x+.1)))", nearPoleWave,
         { value in cos(1 / (value + 0.01) + sin(2 / (value + 0.1))) }),
        ("(1/(1+1e6(x-.371)²))*(1+cos(4sin(8x+cos(19x²))))", narrowModulated,
         { value in
             let delta = value - 0.371
             return (1 / (1 + 1_000_000 * delta * delta)) * (1 + cos(4 * sin(8 * value + cos(19 * value * value))))
         }),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 118)
    let engine = SamplingEngine()
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)

    for (name, expression, reference) in fixtures {
        for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
            let request = try PlaneCurveSamplingConsumer(
                expression: expression,
                independentVariable: x,
                domain: domain,
                domainCondition: nil,
                quality: quality,
                evaluatorRevision: adapter.evaluatorRevision
            ).request()
            for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: adapter.capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("additional nested sample missing: \(name)"); continue }
            let sorted = durations.sorted()
            let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
            let error = denseEmpiricalPolylineErrorReport(sampled.segments, domain: domain, function: reference)
            let coverage = parameterCoverage(sampled.segments, domain: domain)
            print("ADDITIONAL_NESTED fixture=\(name) quality=\(quality.rawValue) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) covered_error=\(error.coveredDomainMaximum) full_domain_error=\(error.fullDomainMaximum) uncovered_reference_samples=\(error.uncoveredReferenceSamples) coverage=\(coverage) status=\(sampled.status)")
            print("ADDITIONAL_NESTED_RAW fixture=\(name) quality=\(quality.rawValue) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
            #expect(sampled.refinementCount <= request.budget.maximumSubdivisions)
            #expect(coverage >= 0 && coverage <= 1)
            #expect(error.coveredDomainMaximum.isFinite || error.coveredDomainMaximum == .infinity)
            #expect(error.uncoveredReferenceSamples == 0 || error.fullDomainMaximum == .infinity)
            #expect(sampled.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
            let tolerance: Double = switch quality {
            case .interactivePreview: 0.45
            case .standard: 0.12
            case .highQuality: 0.025
            }
            if name.hasPrefix("sin(384πx") {
                if quality == .highQuality {
                    #expect(error.coveredDomainMaximum > tolerance)
                    #expect(sampled.status == .budgetExceeded(.maximumSubdivisions))
                } else {
                    #expect(error.fullDomainMaximum <= tolerance)
                    #expect(sampled.status == .completed)
                }
            } else if name.hasPrefix("sin(1/(x+.0002)") {
                #expect(error.uncoveredReferenceSamples > 0)
                #expect(error.fullDomainMaximum == .infinity)
                #expect(sampled.status == .partial(.maximumSubdivisionDepth))
            } else {
                #expect(error.uncoveredReferenceSamples == 0)
                #expect(error.fullDomainMaximum <= tolerance)
                #expect(sampled.status == .completed)
            }
        }
    }
}

@Test func printsComplexNestedCompositionAccuracyTimingBenchmarks() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ a: Expr, _ b: Expr) -> Expr { .binary(.add, a, b) }
    func sub(_ a: Expr, _ b: Expr) -> Expr { .binary(.subtract, a, b) }
    func mul(_ a: Expr, _ b: Expr) -> Expr { .binary(.multiply, a, b) }
    func div(_ a: Expr, _ b: Expr) -> Expr { .binary(.divide, a, b) }
    func pow(_ a: Expr, _ exponent: Int64) throws -> Expr { .binary(.power, a, try n(exponent)) }

    let xv = Expr.symbol(x)
    let pi = Expr.pi
    let nestedPhase = add(
        mul(mul(try n(48), pi), xv),
        mul(try n(6), Expr.sine(add(mul(try n(5), xv), Expr.cosine(mul(try n(17), try pow(xv, 2))))))
    )
    let modulatedCusp = Expr.unary(.squareRoot, add(try n(1), Expr.sine(nestedPhase)))

    let nearPoleInner = add(div(try n(1), add(xv, try n(3, 1_000))),
        div(try n(1), add(try n(20), mul(try n(16), Expr.cosine(mul(mul(try n(9), pi), xv))))))
    let nestedNearPole = Expr.sine(add(nearPoleInner,
        Expr.cosine(div(try n(2), add(xv, try n(1, 50))))))

    let peakDelta = sub(xv, try n(503, 1_000))
    let narrowEnvelope = div(try n(1), add(try n(1), mul(try n(100_000_000), try pow(peakDelta, 4))))
    let nestedCarrier = Expr.cosine(mul(try n(8), Expr.sine(add(
        mul(try n(14), xv), Expr.cosine(mul(try n(37), try pow(xv, 2)))
    ))))
    let narrowNestedPeak = mul(narrowEnvelope, add(try n(1), nestedCarrier))

    let fixtures: [(String, Expr, @Sendable (Double) -> Double)] = [
        ("sqrt(1+sin(48πx+6sin(5x+cos(17x²))))", modulatedCusp, { value in
            sqrt(1 + sin(48 * Double.pi * value + 6 * sin(5 * value + cos(17 * value * value))))
        }),
        ("sin(1/(x+.003)+1/(20+16cos(9πx))+cos(2/(x+.02)))", nestedNearPole, { value in
            sin(1 / (value + 0.003) + 1 / (20 + 16 * cos(9 * Double.pi * value)) + cos(2 / (value + 0.02)))
        }),
        ("(1/(1+1e8(x-.503)^4))*(1+cos(8sin(14x+cos(37x²))))", narrowNestedPeak, { value in
            let delta = value - 0.503
            let deltaSquared = delta * delta
            let envelopeDenominator = 1 + 100_000_000 * deltaSquared * deltaSquared
            let phase = 14 * value + cos(37 * value * value)
            let carrier = 1 + cos(8 * sin(phase))
            return carrier / envelopeDenominator
        }),
    ]

    let adapter = PlaneScalarSamplingAdapter(revision: 120)
    let engine = SamplingEngine()
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    for (name, expression, reference) in fixtures {
        for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
            let request = try PlaneCurveSamplingConsumer(
                expression: expression,
                independentVariable: x,
                domain: domain,
                domainCondition: nil,
                quality: quality,
                evaluatorRevision: adapter.evaluatorRevision
            ).request()
            for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: adapter.capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("complex nested sample missing: \(name)"); continue }
            let sorted = durations.sorted()
            let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
            let error = denseEmpiricalPolylineErrorReport(sampled.segments, domain: domain, function: reference)
            let coverage = parameterCoverage(sampled.segments, domain: domain)
            let endpointValueMismatch = sampled.segments.flatMap(\.samples).map { abs($0.y - reference($0.x)) }.max() ?? 0
            print("COMPLEX_NESTED fixture=\(name) quality=\(quality.rawValue) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) endpoint_value_mismatch=\(endpointValueMismatch) covered_error=\(error.coveredDomainMaximum) full_domain_error=\(error.fullDomainMaximum) uncovered_reference_samples=\(error.uncoveredReferenceSamples) coverage=\(coverage) status=\(sampled.status)")
            print("COMPLEX_NESTED_RAW fixture=\(name) quality=\(quality.rawValue) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
            #expect(sampled.refinementCount <= request.budget.maximumSubdivisions)
            #expect(coverage >= 0 && coverage <= 1)
            #expect(error.uncoveredReferenceSamples == 0 || error.fullDomainMaximum == .infinity)
            #expect(sampled.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
        }
    }
}

@Test func printsPhaseRootAlignedNestedCuspMeshCandidate() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ a: Expr, _ b: Expr) -> Expr { .binary(.add, a, b) }
    func mul(_ a: Expr, _ b: Expr) -> Expr { .binary(.multiply, a, b) }
    func pow(_ a: Expr, _ exponent: Int64) throws -> Expr { .binary(.power, a, try n(exponent)) }
    let xv = Expr.symbol(x)
    let phaseVariants: [(Int64, Int64, Int64, Int64, Expr, Double, String)] = [
        (48, 6, 5, 17, try n(0), 0, "base"),
        (48, 6, 5, 17, try n(1, 13), 1.0 / 13.0, "phase-shift-1-13"),
        (24, 3, 4, 11, try n(0), 0, "nested-phase-holdout")
    ]
    for (linearScale, outerAmplitude, innerLinear, cosineScale, phaseOffsetExpression, phaseOffsetValue, fixtureName) in phaseVariants {
        let phaseExpression = add(
            add(
                mul(mul(try n(linearScale), Expr.pi), xv),
                mul(
                    try n(outerAmplitude),
                    Expr.sine(add(
                        mul(try n(innerLinear), xv),
                        Expr.cosine(mul(try n(cosineScale), try pow(xv, 2)))
                    ))
                )
            ),
            phaseOffsetExpression
        )
        let expression = Expr.unary(.squareRoot, add(try n(1), Expr.sine(phaseExpression)))
        func phase(_ value: Double) -> Double {
            Double(linearScale) * Double.pi * value
                + Double(outerAmplitude) * sin(Double(innerLinear) * value + cos(Double(cosineScale) * value * value))
                + phaseOffsetValue
        }
        func reference(_ value: Double) -> Double { sqrt(1 + sin(phase(value))) }
        let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
        let adapter = PlaneScalarSamplingAdapter(revision: 122)
        let engine = SamplingEngine()

        let rootTwoLower = sqrt(2).nextDown
        func buildMesh(tolerance: Double) -> (
            segment: CurveSegment, phaseEnclosureEvaluations: Int, cuspCount: Int,
            maximumRootRadius: Double, conditionalChordBound: Double
        )? {
            // Derive the global phase bounds from the typed Expr. These are
            // included in both candidate time and interval-work accounting.
            guard let phaseSlopeRange = IntervalSecondDerivativeBound.firstDerivativeRange(
                of: phaseExpression,
                variable: x,
                over: domain.lowerBound...domain.upperBound
            ), let phaseCurvatureUpper = IntervalSecondDerivativeBound.maximumMagnitude(
                of: phaseExpression,
                variable: x,
                over: domain.lowerBound...domain.upperBound
            ) else { return nil }
            let phaseSlopeUpper = max(abs(phaseSlopeRange.lowerBound), abs(phaseSlopeRange.upperBound)).nextUp
            let qDerivativeUpper = (phaseSlopeUpper / rootTwoLower).nextUp
            let qSecondDerivativeUpper = (
                (phaseCurvatureUpper / rootTwoLower).nextUp
                + ((phaseSlopeUpper * phaseSlopeUpper).nextUp / (2 * rootTwoLower)).nextUp
            ).nextUp
            var phaseEnclosureEvaluations = 2
            // Spend only a small part of the total error budget on root-location
            // uncertainty. The remaining budget controls smooth-cell interpolation.
            let rootErrorBudget = (tolerance * 0.08).nextDown
            let maximumRootIntervalWidth = (rootErrorBudget / qDerivativeUpper).nextDown
            let interpolationBudget = (tolerance - rootErrorBudget).nextDown
            let maximumStep = sqrt(8 * interpolationBudget / qSecondDerivativeUpper).nextDown
            guard let wholePhaseRange = IntervalSecondDerivativeBound.definedValueRange(
                of: phaseExpression,
                variable: x,
                over: domain.lowerBound...domain.upperBound
            ) else { return nil }
            phaseEnclosureEvaluations += 1
            let phasePeriod = 2 * Double.pi
            let firstIndex = Int(floor(wholePhaseRange.lowerBound / phasePeriod)) - 2
            let lastIndex = Int(ceil(wholePhaseRange.upperBound / phasePeriod)) + 2
            var rootIntervals: [(phaseIndex: Int, lower: Double, upper: Double)] = []
            var pending = [(lower: domain.lowerBound, upper: domain.upperBound)]
            while let interval = pending.popLast() {
                guard phaseEnclosureEvaluations < 50_000 else { return nil }
                phaseEnclosureEvaluations += 1
                guard let phaseRange = IntervalSecondDerivativeBound.valueRange(
                    of: phaseExpression,
                    variable: x,
                    over: interval.lower...interval.upper
                ) else { return nil }
                let possibleTargets = (firstIndex...lastIndex).compactMap { phaseIndex -> (Int, ClosedRange<Double>)? in
                    let target = -Double.pi / 2 + phasePeriod * Double(phaseIndex)
                    let targetRadius = (4 * max(abs(target).ulp, Double.pi.ulp)).nextUp
                    let targetRange = (target - targetRadius).nextDown...(target + targetRadius).nextUp
                    guard phaseRange.lowerBound <= targetRange.upperBound,
                          targetRange.lowerBound <= phaseRange.upperBound else { return nil }
                    return (phaseIndex, targetRange)
                }
                guard !possibleTargets.isEmpty else { continue }
                let midpoint = interval.lower + (interval.upper - interval.lower) / 2
                guard let midpointDerivativeRange = IntervalSecondDerivativeBound.firstDerivativeRange(
                    of: phaseExpression,
                    variable: x,
                    over: midpoint...midpoint
                ) else { return nil }
                phaseEnclosureEvaluations += 1
                let halfWidth = ((interval.upper - interval.lower) / 2).nextUp
                let slopeVariation = (phaseCurvatureUpper * halfWidth).nextUp
                let slopeLower = (midpointDerivativeRange.lowerBound - slopeVariation).nextDown
                let slopeUpper = (midpointDerivativeRange.upperBound + slopeVariation).nextUp
                let isIncreasing = slopeLower > 0
                let isDecreasing = slopeUpper < 0
                if isIncreasing || isDecreasing {
                    guard let leftRange = IntervalSecondDerivativeBound.valueRange(
                        of: phaseExpression, variable: x, over: interval.lower...interval.lower
                    ), let rightRange = IntervalSecondDerivativeBound.valueRange(
                        of: phaseExpression, variable: x, over: interval.upper...interval.upper
                    ) else { return nil }
                    phaseEnclosureEvaluations += 2
                    var hasUnresolvedCrossing = false
                    for (phaseIndex, targetRange) in possibleTargets {
                        let hasCertifiedCrossing = isIncreasing
                            ? leftRange.upperBound < targetRange.lowerBound && rightRange.lowerBound > targetRange.upperBound
                            : leftRange.lowerBound > targetRange.upperBound && rightRange.upperBound < targetRange.lowerBound
                        if !hasCertifiedCrossing {
                            let crossingIsExcluded = isIncreasing
                                ? leftRange.lowerBound > targetRange.upperBound || rightRange.upperBound < targetRange.lowerBound
                                : leftRange.upperBound < targetRange.lowerBound || rightRange.lowerBound > targetRange.upperBound
                            if !crossingIsExcluded { hasUnresolvedCrossing = true }
                            continue
                        }
                        var lower = interval.lower
                        var upper = interval.upper
                        for _ in 0..<64 {
                            if upper - lower <= maximumRootIntervalWidth { break }
                            let rootMidpoint = lower + (upper - lower) / 2
                            if rootMidpoint == lower || rootMidpoint == upper { break }
                            guard let rootRange = IntervalSecondDerivativeBound.valueRange(
                                of: phaseExpression, variable: x, over: rootMidpoint...rootMidpoint
                            ) else { return nil }
                            phaseEnclosureEvaluations += 1
                            if isIncreasing {
                                if rootRange.upperBound < targetRange.lowerBound { lower = rootMidpoint }
                                else if rootRange.lowerBound > targetRange.upperBound { upper = rootMidpoint }
                                else {
                                    let minimumSlope = slopeLower
                                    let residualRadius = max(
                                        abs(rootRange.lowerBound - targetRange.upperBound),
                                        abs(rootRange.upperBound - targetRange.lowerBound)
                                    )
                                    let certifiedRadius = (residualRadius / minimumSlope).nextUp
                                    lower = max(lower, (rootMidpoint - certifiedRadius).nextDown)
                                    upper = min(upper, (rootMidpoint + certifiedRadius).nextUp)
                                    break
                                }
                            } else {
                                if rootRange.lowerBound > targetRange.upperBound { lower = rootMidpoint }
                                else if rootRange.upperBound < targetRange.lowerBound { upper = rootMidpoint }
                                else {
                                    let minimumSlope = -slopeUpper
                                    let residualRadius = max(
                                        abs(rootRange.lowerBound - targetRange.upperBound),
                                        abs(rootRange.upperBound - targetRange.lowerBound)
                                    )
                                    let certifiedRadius = (residualRadius / minimumSlope).nextUp
                                    lower = max(lower, (rootMidpoint - certifiedRadius).nextDown)
                                    upper = min(upper, (rootMidpoint + certifiedRadius).nextUp)
                                    break
                                }
                            }
                        }
                        rootIntervals.append((phaseIndex, lower, upper))
                    }
                    if !hasUnresolvedCrossing { continue }
                }
                if interval.upper - interval.lower <= maximumRootIntervalWidth {
                    // A range overlap in a tiny cell does not prove a root
                    // exists. Only certified monotone endpoint crossings above
                    // may contribute a cusp enclosure.
                    return nil
                }
                guard midpoint > interval.lower, midpoint < interval.upper else { return nil }
                pending.append((midpoint, interval.upper))
                pending.append((interval.lower, midpoint))
            }
            rootIntervals.sort {
                $0.phaseIndex == $1.phaseIndex ? $0.lower < $1.lower : $0.phaseIndex < $1.phaseIndex
            }
            var mergedRootIntervals: [(phaseIndex: Int, lower: Double, upper: Double)] = []
            for interval in rootIntervals {
                if let last = mergedRootIntervals.last,
                   last.phaseIndex == interval.phaseIndex,
                   interval.lower <= last.upper + maximumRootIntervalWidth {
                    mergedRootIntervals[mergedRootIntervals.count - 1].upper = max(last.upper, interval.upper)
                } else {
                    mergedRootIntervals.append(interval)
                }
            }
            let uniqueRoots = mergedRootIntervals.map { interval in
                let derivativeRange = IntervalSecondDerivativeBound.firstDerivativeRange(
                    of: phaseExpression,
                    variable: x,
                    over: interval.lower...interval.upper
                )
                phaseEnclosureEvaluations += 1
                let localPhaseSlopeUpper = derivativeRange.map {
                    max(abs($0.lowerBound), abs($0.upperBound)).nextUp
                } ?? phaseSlopeUpper
                return (
                    parameter: interval.lower + (interval.upper - interval.lower) / 2,
                    radius: (interval.upper - interval.lower) / 2,
                    localQDerivativeUpper: (localPhaseSlopeUpper / rootTwoLower).nextUp
                )
            }.sorted { $0.parameter < $1.parameter }
            let maximumRootRadius = uniqueRoots.map(\.radius).max() ?? 0
            var anchors = [domain.lowerBound] + uniqueRoots.map(\.parameter) + [domain.upperBound]
            anchors.sort()
            var parameters = [domain.lowerBound]
            for (left, right) in zip(anchors, anchors.dropFirst()) {
                let count = max(1, Int(ceil((right - left) / maximumStep)))
                for index in 1...count {
                    parameters.append(left + (right - left) * Double(index) / Double(count))
                }
            }
            var samples: [CurveSample] = []
            samples.reserveCapacity(parameters.count)
            for parameter in parameters {
                guard case .value(let y) = adapter.capability.evaluate(
                    expression, binding: x, value: parameter
                ) else { return nil }
                samples.append(CurveSample(x: parameter, y: y, parameter: parameter))
            }
            let maximumWidth = zip(parameters, parameters.dropFirst()).map { $1 - $0 }.max() ?? 0
            let interpolationTerm = (qSecondDerivativeUpper * maximumWidth * maximumWidth / 8).nextUp
            let rootLocationTerm = uniqueRoots.map {
                (2 * $0.localQDerivativeUpper * $0.radius).nextUp
            }.max() ?? 0
            return (
                CurveSegment(samples: samples),
                phaseEnclosureEvaluations,
                uniqueRoots.count,
                maximumRootRadius,
                (interpolationTerm + rootLocationTerm).nextUp
            )
        }

        func durationSeconds(_ duration: Duration) -> Double {
            let components = duration.components
            return Double(components.seconds) + Double(components.attoseconds) / 1_000_000_000_000_000_000
        }

        for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
            let request = try PlaneCurveSamplingConsumer(
                expression: expression,
                independentVariable: x,
                domain: domain,
                domainCondition: nil,
                quality: quality,
                evaluatorRevision: adapter.evaluatorRevision
            ).request()
            for _ in 0..<5 { _ = try engine.sample(request, using: adapter.capability) }
            for _ in 0..<5 { _ = buildMesh(tolerance: request.quality.maximumMidpointDeviation) }
            var baselineTimes: [Double] = []
            var candidateTimes: [Double] = []
            var baseline: CurveSamplingResult?
            var candidate: (segment: CurveSegment, phaseEnclosureEvaluations: Int, cuspCount: Int,
                maximumRootRadius: Double, conditionalChordBound: Double)?
            for index in 0..<31 {
                if index.isMultiple(of: 2) {
                    let start = ContinuousClock.now
                    baseline = try engine.sample(request, using: adapter.capability)
                    baselineTimes.append(durationSeconds(start.duration(to: .now)))
                    let candidateStart = ContinuousClock.now
                    candidate = buildMesh(tolerance: request.quality.maximumMidpointDeviation)
                    candidateTimes.append(durationSeconds(candidateStart.duration(to: .now)))
                } else {
                    let candidateStart = ContinuousClock.now
                    candidate = buildMesh(tolerance: request.quality.maximumMidpointDeviation)
                    candidateTimes.append(durationSeconds(candidateStart.duration(to: .now)))
                    let start = ContinuousClock.now
                    baseline = try engine.sample(request, using: adapter.capability)
                    baselineTimes.append(durationSeconds(start.duration(to: .now)))
                }
            }
            guard let baseline, let candidate else {
                Issue.record("phase-root candidate or adaptive baseline missing")
                continue
            }
            let baselineError = denseEmpiricalPolylineErrorReport(baseline.segments, domain: domain, function: reference)
            let candidateError = denseEmpiricalPolylineErrorReport([candidate.segment], domain: domain, function: reference)
            let baselinePoints = baseline.segments.reduce(0) { $0 + $1.samples.count }
            let candidatePoints = candidate.segment.samples.count
            let baselineMedian = baselineTimes.sorted()[15]
            let baselineP95 = baselineTimes.sorted()[29]
            let candidateMedian = candidateTimes.sorted()[15]
            let candidateP95 = candidateTimes.sorted()[29]
            print("PHASE_ROOT_CUSP fixture=\(fixtureName) quality=\(quality.rawValue) baseline_median_ms=\(baselineMedian * 1_000) baseline_p95_ms=\(baselineP95 * 1_000) baseline_evals=\(baseline.evaluationCount) baseline_points=\(baselinePoints) baseline_E=\(baselineError.fullDomainMaximum) baseline_status=\(baseline.status) candidate_median_ms=\(candidateMedian * 1_000) candidate_p95_ms=\(candidateP95 * 1_000) candidate_phase_interval_evals=\(candidate.phaseEnclosureEvaluations) candidate_function_evals=\(candidatePoints) candidate_points=\(candidatePoints) cusp_roots=\(candidate.cuspCount) max_root_radius=\(candidate.maximumRootRadius) conditional_chord_bound=\(candidate.conditionalChordBound) candidate_E=\(candidateError.fullDomainMaximum) candidate_coverage=\(parameterCoverage([candidate.segment], domain: domain))")
            print("PHASE_ROOT_CUSP_RAW fixture=\(fixtureName) quality=\(quality.rawValue) baseline_ms=\(baselineTimes.map { String($0 * 1_000) }.joined(separator: ",")) candidate_ms=\(candidateTimes.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(candidate.cuspCount > 0)
            #expect(candidate.conditionalChordBound <= request.quality.maximumMidpointDeviation + 1e-10)
            #expect(candidateError.uncoveredReferenceSamples == 0)
            #expect(candidateError.fullDomainMaximum <= request.quality.maximumMidpointDeviation + 1e-6)
        }
    }
}

@Test func printsFurtherNestedCompositionStressBenchmarks() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ a: Expr, _ b: Expr) -> Expr { .binary(.add, a, b) }
    func sub(_ a: Expr, _ b: Expr) -> Expr { .binary(.subtract, a, b) }
    func mul(_ a: Expr, _ b: Expr) -> Expr { .binary(.multiply, a, b) }
    func div(_ a: Expr, _ b: Expr) -> Expr { .binary(.divide, a, b) }
    func pow(_ a: Expr, _ exponent: Int64) throws -> Expr { .binary(.power, a, try n(exponent)) }

    let xv = Expr.symbol(x)
    let pi = Expr.pi
    let innerCarrier = add(
        mul(mul(try n(48), pi), xv),
        mul(try n(1, 5), Expr.sine(mul(mul(try n(8), pi), xv)))
    )
    let nestedChirp = Expr.sine(add(
        mul(mul(try n(384), pi), xv),
        mul(try n(7, 10), Expr.sine(innerCarrier))
    ))

    let innerReciprocal = add(
        div(try n(1), add(xv, try n(3, 200))),
        Expr.sine(div(try n(1), add(xv, try n(2, 25))))
    )
    let nestedReciprocal = Expr.sine(add(
        div(try n(1), add(xv, try n(1, 5_000))),
        mul(try n(1, 2), Expr.cosine(innerReciprocal))
    ))

    let peakOffset = sub(xv, try n(123_456, 1_000_000))
    let narrowEnvelope = div(try n(1), add(
        try n(1), mul(try n(10_000_000_000), try pow(peakOffset, 4))
    ))
    let narrowCarrier = Expr.cosine(mul(try n(7), Expr.sine(add(
        mul(try n(12), xv), Expr.cosine(mul(try n(27), try pow(xv, 2)))
    ))))
    let narrowNestedPeak = mul(narrowEnvelope, add(try n(1), narrowCarrier))

    let fixtures: [(String, Expr, @Sendable (Double) -> Double)] = [
        ("sin(384πx+.7sin(48πx+.2sin(8πx)))", nestedChirp,
         { value in Foundation.sin(384 * Double.pi * value + 0.7 * Foundation.sin(48 * Double.pi * value + 0.2 * Foundation.sin(8 * Double.pi * value))) }),
        ("sin(1/(x+.0002)+.5cos(1/(x+.015)+sin(1/(x+.08))))", nestedReciprocal,
         { value in Foundation.sin(1 / (value + 0.0002) + 0.5 * Foundation.cos(1 / (value + 0.015) + Foundation.sin(1 / (value + 0.08)))) }),
        ("(1/(1+1e10(x-.123456)^4))*(1+cos(7sin(12x+cos(27x²))))", narrowNestedPeak,
         { value in
             let delta = value - 0.123456
             let envelope = 1 / (1 + 10_000_000_000 * Foundation.pow(delta, 4))
             let carrier = Foundation.cos(7 * Foundation.sin(12 * value + Foundation.cos(27 * value * value)))
             return envelope * (1 + carrier)
         }),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 121)
    let engine = SamplingEngine()
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)

    for (name, expression, reference) in fixtures {
        for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
            let request = try PlaneCurveSamplingConsumer(
                expression: expression,
                independentVariable: x,
                domain: domain,
                domainCondition: nil,
                quality: quality,
                evaluatorRevision: adapter.evaluatorRevision
            ).request()
            for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: adapter.capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("further nested sample missing: \(name)"); continue }
            let sorted = durations.sorted()
            let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
            let error = denseEmpiricalPolylineErrorReport(sampled.segments, domain: domain, function: reference)
            let coverage = parameterCoverage(sampled.segments, domain: domain)
            print("FURTHER_NESTED fixture=\(name) quality=\(quality.rawValue) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) covered_error=\(error.coveredDomainMaximum) full_domain_error=\(error.fullDomainMaximum) uncovered_reference_samples=\(error.uncoveredReferenceSamples) coverage=\(coverage) status=\(sampled.status)")
            print("FURTHER_NESTED_RAW fixture=\(name) quality=\(quality.rawValue) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
            #expect(sampled.refinementCount <= request.budget.maximumSubdivisions)
            #expect(coverage >= 0 && coverage <= 1)
            #expect(error.coveredDomainMaximum.isFinite || error.coveredDomainMaximum == .infinity)
            #expect(error.uncoveredReferenceSamples == 0 || error.fullDomainMaximum == .infinity)
            #expect(sampled.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
        }
    }
    // Hold the high-quality tolerance and initial mesh fixed while varying only
    // the work ceiling. This exposes fixture-local E(N)/T(N) stair steps.
    for (name, expression, reference) in fixtures {
        for subdivisionCap in [64, 128, 256, 512, 1_024, 2_048, 4_096, 8_192, 12_288] {
            let budget = SamplingBudget(
                maximumInitialSamples: 33,
                maximumSubdivisions: subdivisionCap,
                maximumEvaluations: max(4_096, subdivisionCap * 2 + 64),
                maximumSubdivisionDepth: 12
            )
            let request = try PlaneCurveSamplingConsumer(
                expression: expression,
                independentVariable: x,
                domain: domain,
                domainCondition: nil,
                quality: .highQuality,
                budget: budget,
                evaluatorRevision: adapter.evaluatorRevision
            ).request()
            for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: adapter.capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("nested budget frontier sample missing: \(name), cap \(subdivisionCap)"); continue }
            let sorted = durations.sorted()
            let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
            let error = denseEmpiricalPolylineErrorReport(sampled.segments, domain: domain, function: reference)
            let coverage = parameterCoverage(sampled.segments, domain: domain)
            print("FURTHER_FRONTIER fixture=\(name) cap=\(subdivisionCap) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) covered_error=\(error.coveredDomainMaximum) full_domain_error=\(error.fullDomainMaximum) uncovered=\(error.uncoveredReferenceSamples) coverage=\(coverage) status=\(sampled.status)")
            print("FURTHER_FRONTIER_RAW fixture=\(name) cap=\(subdivisionCap) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(sampled.evaluationCount <= budget.maximumEvaluations)
            #expect(sampled.refinementCount <= budget.maximumSubdivisions)
            #expect(error.uncoveredReferenceSamples == 0 || error.fullDomainMaximum == .infinity)
            if name.hasPrefix("sin(384πx"), subdivisionCap >= 4_096 {
                #expect(sampled.status == .completed)
                #expect(error.fullDomainMaximum <= 0.025)
            } else if name.hasPrefix("sin(1/(x+.0002)"), subdivisionCap >= 1_024 {
                #expect(sampled.status == .partial(.maximumSubdivisionDepth))
                #expect(error.fullDomainMaximum == .infinity)
            } else if name.hasPrefix("(1/(1+1e10" ) {
                #expect(sampled.status == .completed)
                #expect(error.uncoveredReferenceSamples == 0)
                #expect(error.fullDomainMaximum <= 0.025)
            }
        }
    }
}

@Test func printsMonotoneNestedChirpEqualPhaseMeshCandidate() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ a: Expr, _ b: Expr) -> Expr { .binary(.add, a, b) }
    func mul(_ a: Expr, _ b: Expr) -> Expr { .binary(.multiply, a, b) }

    let xv = Expr.symbol(x)
    let innerPhase = add(
        mul(mul(try n(48), .pi), xv),
        mul(try n(1, 5), Expr.sine(mul(mul(try n(8), .pi), xv)))
    )
    let phaseExpression = add(
        mul(mul(try n(384), .pi), xv),
        mul(try n(7, 10), Expr.sine(innerPhase))
    )
    let expression = Expr.sine(phaseExpression)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 124)
    let engine = SamplingEngine()
    let reference: @Sendable (Double) -> Double = { value in
        Foundation.sin(384 * Double.pi * value + 0.7 * Foundation.sin(
            48 * Double.pi * value + 0.2 * Foundation.sin(8 * Double.pi * value)
        ))
    }

    func phase(_ value: Double) -> Double {
        384 * Double.pi * value + 0.7 * Foundation.sin(
            48 * Double.pi * value + 0.2 * Foundation.sin(8 * Double.pi * value)
        )
    }
    func phaseDerivative(_ value: Double) -> Double {
        let inner = 48 * Double.pi * value + 0.2 * Foundation.sin(8 * Double.pi * value)
        let innerDerivative = 48 * Double.pi + 1.6 * Double.pi * Foundation.cos(8 * Double.pi * value)
        return 384 * Double.pi + 0.7 * Foundation.cos(inner) * innerDerivative
    }
    let phaseDerivativeLowerBound = (
        (384 * Double.pi.nextDown).nextDown
            - (0.7.nextUp * (49.6.nextUp * Double.pi.nextUp).nextUp).nextUp
    ).nextDown
    #expect(phaseDerivativeLowerBound > 0)
    func buildEqualPhaseMesh(intervalCount: Int) -> (CurveSegment, Int, Int, Int, Double, Double, Bool) {
        let phaseStart = phase(domain.lowerBound)
        let phaseEnd = phase(domain.upperBound)
        let phaseStep = (phaseEnd - phaseStart) / Double(intervalCount)
        var phaseEvaluations = 2
        var derivativeEvaluations = 0
        var maximumRootResidual = 0.0
        var parameters = [domain.lowerBound]
        parameters.reserveCapacity(intervalCount + 1)
        var previousParameter = domain.lowerBound
        var previousTarget = phaseStart

        for index in 1..<intervalCount {
            let target = phaseStart + Double(index) * phaseStep
            var lower = previousParameter
            var upper = domain.upperBound
            derivativeEvaluations += 1
            let slope = phaseDerivative(previousParameter)
            var parameter = min(upper, max(lower, previousParameter + (target - previousTarget) / slope))
            for _ in 0..<12 {
                let residual = phase(parameter) - target
                phaseEvaluations += 1
                if abs(residual) <= 2e-12 { break }
                if residual < 0 { lower = parameter } else { upper = parameter }
                derivativeEvaluations += 1
                let newton = parameter - residual / phaseDerivative(parameter)
                parameter = newton.isFinite && newton > lower && newton < upper
                    ? newton
                    : lower + (upper - lower) / 2
            }
            var finalResidual = abs(phase(parameter) - target)
            phaseEvaluations += 1
            if finalResidual > 2e-12 {
                for _ in 0..<48 {
                    let midpoint = lower + (upper - lower) / 2
                    guard midpoint > lower, midpoint < upper else { break }
                    parameter = midpoint
                    let residual = phase(parameter) - target
                    phaseEvaluations += 1
                    finalResidual = abs(residual)
                    if residual < 0 { lower = parameter } else { upper = parameter }
                    if finalResidual <= 2e-12 { break }
                }
                finalResidual = abs(phase(parameter) - target)
                phaseEvaluations += 1
            }
            maximumRootResidual = max(maximumRootResidual, finalResidual)
            parameters.append(parameter)
            previousParameter = parameter
            previousTarget = target
        }
        parameters.append(domain.upperBound)

        let samples = parameters.compactMap { parameter -> CurveSample? in
            guard case .value(let y) = adapter.capability.evaluate(
                expression, binding: x, value: parameter
            ) else { return nil }
            return CurveSample(x: parameter, y: y, parameter: parameter)
        }
        let segment = CurveSegment(samples: samples)
        let monotone = zip(parameters, parameters.dropFirst()).allSatisfy { pair in pair.0 < pair.1 }

        // For q(x)=48πx+.2sin(8πx), |q'|<=49.6π and |q''|<=12.8π².
        // Thus g=384πx+.7sin(q) obeys |g''|<=.7((49.6π)²+12.8π²).
        // Compare sin(g) with sin of the linear phase interpolant, then use
        // sine's 1-Lipschitz property and the C² interpolation bound on g.
        let piUpper = Double.pi.nextUp
        let innerSlopeUpper = (49.6.nextUp * piUpper).nextUp
        let innerCurvatureUpper = ((12.8.nextUp * piUpper).nextUp * piUpper).nextUp
        let slopeSquaredUpper = (innerSlopeUpper * innerSlopeUpper).nextUp
        let phaseCurvatureShapeUpper = (slopeSquaredUpper + innerCurvatureUpper).nextUp
        let phaseCurvatureUpper = (0.7.nextUp * phaseCurvatureShapeUpper).nextUp
        var maximumConditionalBound = 0.0
        for (left, right) in zip(parameters, parameters.dropFirst()) {
            guard let leftPhaseRange = IntervalSecondDerivativeBound.definedValueRange(
                of: phaseExpression, variable: x, over: left...left
            ), let rightPhaseRange = IntervalSecondDerivativeBound.definedValueRange(
                of: phaseExpression, variable: x, over: right...right
            ) else {
                maximumConditionalBound = .infinity
                break
            }
            let width = (right - left).nextUp
            let curvatureTimesWidth = (phaseCurvatureUpper * width).nextUp
            let curvatureTimesWidthSquared = (curvatureTimesWidth * width).nextUp
            let phaseLinearizationBound = (curvatureTimesWidthSquared / 8).nextUp
            // Enclose the actual endpoint phases directly. This avoids treating
            // Newton's rounded residual as an outward error enclosure.
            let phaseSpanUpper = (rightPhaseRange.upperBound - leftPhaseRange.lowerBound).nextUp
            let phaseSquaredUpper = (phaseSpanUpper * phaseSpanUpper).nextUp
            let sineChordBound = (phaseSquaredUpper / 8).nextUp
            maximumConditionalBound = max(maximumConditionalBound, (phaseLinearizationBound + sineChordBound).nextUp)
        }
        return (segment, samples.count, phaseEvaluations, derivativeEvaluations,
                maximumRootResidual, maximumConditionalBound, monotone)
    }

    let baselineRequest = try PlaneCurveSamplingConsumer(
        expression: expression,
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .highQuality,
        budget: SamplingBudget(
            maximumInitialSamples: 33,
            maximumSubdivisions: 4_096,
            maximumEvaluations: 8_256,
            maximumSubdivisionDepth: 16
        ),
        evaluatorRevision: adapter.evaluatorRevision
    ).request()
    for _ in 0..<10 { _ = try engine.sample(baselineRequest, using: adapter.capability) }
    var baselineDurations: [Double] = []
    var baseline: CurveSamplingResult?
    for _ in 0..<101 {
        let start = ContinuousClock.now
        baseline = try engine.sample(baselineRequest, using: adapter.capability)
        baselineDurations.append(seconds(start.duration(to: .now)))
    }
    guard let baseline else { Issue.record("nested chirp baseline missing"); return }
    let baselineSorted = baselineDurations.sorted()
    let baselineError = denseEmpiricalPolylineErrorReport(
        baseline.segments, domain: domain, function: reference
    )
    print("NESTED_CHIRP_PHASE_BASELINE median_ms=\(baselineSorted[50] * 1_000) p95_ms=\(baselineSorted[95] * 1_000) evals=\(baseline.evaluationCount) points=\(baseline.segments.reduce(0) { $0 + $1.samples.count }) dense_E=\(baselineError.fullDomainMaximum) coverage=\(parameterCoverage(baseline.segments, domain: domain)) status=\(baseline.status)")
    print("NESTED_CHIRP_PHASE_BASELINE_RAW sample_ms=\(baselineDurations.map { String($0 * 1_000) }.joined(separator: ","))")
    #expect(baseline.status == .completed)
    #expect(baselineError.uncoveredReferenceSamples == 0)
    #expect(baselineError.fullDomainMaximum <= 0.025)

    for intervalCount in [2_600, 2_750, 2_900, 3_200] {
        for _ in 0..<10 { _ = buildEqualPhaseMesh(intervalCount: intervalCount) }
        var durations: [Double] = []
        var final: (CurveSegment, Int, Int, Int, Double, Double, Bool)?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            final = buildEqualPhaseMesh(intervalCount: intervalCount)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let (segment, functionEvaluations, phaseEvaluations, derivativeEvaluations,
                  maximumRootResidual, bound, monotone) = final else {
            Issue.record("nested chirp phase candidate missing at N=\(intervalCount)")
            continue
        }
        let sorted = durations.sorted()
        let errors = denseEmpiricalPolylineErrorReport([segment], domain: domain, function: reference)
        print("NESTED_CHIRP_PHASE_CANDIDATE intervals=\(intervalCount) points=\(segment.samples.count) function_evals=\(functionEvaluations) phase_evals=\(phaseEvaluations) derivative_evals=\(derivativeEvaluations) root_residual=\(maximumRootResidual) conditional_bound=\(bound) dense_E=\(errors.fullDomainMaximum) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) monotone=\(monotone)")
        print("NESTED_CHIRP_PHASE_RAW intervals=\(intervalCount) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(monotone)
        #expect(segment.samples.count == intervalCount + 1)
        #expect(parameterCoverage([segment], domain: domain) == 1)
        #expect(errors.uncoveredReferenceSamples == 0)
        #expect(errors.fullDomainMaximum.isFinite)
        #expect(functionEvaluations == segment.samples.count)
        #expect(phaseEvaluations > 0 && derivativeEvaluations > 0)
        #expect(maximumRootResidual <= 1e-10)
        #expect(bound.isFinite)
        if intervalCount == 2_600 {
            #expect(bound > 0.025)
        } else {
            #expect(bound <= 0.025)
            #expect(errors.fullDomainMaximum <= 0.025)
        }
    }
    let shiftedExpression = Expr.sine(.binary(
        .add, phaseExpression, .number(try ExactNumber(numerator: 1, denominator: 7))
    ))
    let shiftedAdapter = PlaneScalarSamplingAdapter(revision: 125)
    let shiftedReference: @Sendable (Double) -> Double = { value in
        Foundation.sin(384 * Double.pi * value + 0.7 * Foundation.sin(
            48 * Double.pi * value + 0.2 * Foundation.sin(8 * Double.pi * value)
        ) + 1.0 / 7.0)
    }
    let holdoutMesh = buildEqualPhaseMesh(intervalCount: 2_750)
    let shiftedSamples = holdoutMesh.0.samples.compactMap { sample -> CurveSample? in
        guard let parameter = sample.parameter,
              case .value(let y) = shiftedAdapter.capability.evaluate(
                  shiftedExpression, binding: x, value: parameter
              ) else { return nil }
        return CurveSample(x: parameter, y: y, parameter: parameter)
    }
    let shiftedError = denseEmpiricalPolylineErrorReport(
        [CurveSegment(samples: shiftedSamples)], domain: domain, function: shiftedReference
    )
    print("NESTED_CHIRP_PHASE_HOLDOUT outer_offset=1/7 points=\(shiftedSamples.count) dense_E=\(shiftedError.fullDomainMaximum) conditional_bound=\(holdoutMesh.5) coverage=\(parameterCoverage([CurveSegment(samples: shiftedSamples)], domain: domain))")
    #expect(shiftedSamples.count == 2_751)
    #expect(shiftedError.uncoveredReferenceSamples == 0)
    #expect(shiftedError.fullDomainMaximum <= holdoutMesh.5)
    #expect(shiftedError.fullDomainMaximum <= 0.025)
}

@Test func printsNestedCompositionAccuracyAndLatencyMatrix() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ a: Expr, _ b: Expr) -> Expr { .binary(.add, a, b) }
    func sub(_ a: Expr, _ b: Expr) -> Expr { .binary(.subtract, a, b) }
    func mul(_ a: Expr, _ b: Expr) -> Expr { .binary(.multiply, a, b) }
    func div(_ a: Expr, _ b: Expr) -> Expr { .binary(.divide, a, b) }
    func pow(_ a: Expr, _ b: Int64) throws -> Expr { .binary(.power, a, try n(b)) }
    let xv = Expr.symbol(x)
    let pi = Expr.pi
    let fixtures: [(String, Expr, SamplingDomain, @Sendable (Double) -> Double)] = [
        (
            "nested-phase-modulation",
            Expr.sine(add(
                mul(mul(try n(40), pi), xv),
                mul(try n(3), Expr.sine(add(
                    mul(mul(try n(12), pi), xv),
                    mul(try n(1, 5), Expr.sine(mul(mul(try n(32), pi), xv)))
                )))
            )),
            try SamplingDomain(lowerBound: 0, upperBound: 1),
            { value in Foundation.sin(40 * .pi * value + 3 * Foundation.sin(12 * .pi * value + 0.2 * Foundation.sin(32 * .pi * value))) }
        ),
        (
            "nested-rational-chirp",
            Expr.sine(div(
                try n(1),
                add(try pow(xv, 2), try n(1, 1_000))
            )),
            try SamplingDomain(lowerBound: -1, upperBound: 1),
            { value in Foundation.sin(1 / (value * value + 0.001)) }
        ),
        (
            "nested-root-rational-spike",
            div(
                Expr.cosine(mul(mul(try n(24), pi), Expr.unary(.squareRoot, add(try pow(xv, 2), try n(1, 10_000))))),
                add(try n(1), mul(try n(80), try pow(xv, 2)))
            ),
            try SamplingDomain(lowerBound: -1, upperBound: 1),
            { value in Foundation.cos(24 * .pi * Foundation.sqrt(value * value + 0.0001)) / (1 + 80 * value * value) }
        ),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 131)
    let engine = SamplingEngine()

    for (name, expression, domain, reference) in fixtures {
        let request = try PlaneCurveSamplingConsumer(
            expression: expression,
            independentVariable: x,
            domain: domain,
            domainCondition: nil,
            quality: .highQuality,
            budget: SamplingBudget(
                maximumInitialSamples: 33,
                maximumSubdivisions: 8_192,
                maximumEvaluations: 16_416,
                maximumSubdivisionDepth: 18
            ),
            evaluatorRevision: adapter.evaluatorRevision
        ).request()
        for _ in 0..<5 { _ = try engine.sample(request, using: adapter.capability) }
        var durations: [Double] = []
        var result: CurveSamplingResult?
        for _ in 0..<31 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: adapter.capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let result else { Issue.record("nested composition result missing: \(name)"); continue }
        let sorted = durations.sorted()
        let p95Index = Int((Double(sorted.count) * 0.95).rounded(.up)) - 1
        let points = result.segments.reduce(0) { $0 + $1.samples.count }
        let error = denseEmpiricalPolylineErrorReport(result.segments, domain: domain, function: reference)
        var conditionalChordBound = 0.0
        var boundedChordCount = 0
        var chordCount = 0
        for segment in result.segments {
            for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                chordCount += 1
                guard let leftParameter = left.parameter,
                      let rightParameter = right.parameter,
                      let secondDerivativeBound = IntervalSecondDerivativeBound.maximumMagnitude(
                          of: expression, variable: x, over: leftParameter...rightParameter
                      ) else { continue }
                let width = (rightParameter - leftParameter).nextUp
                let bound = (secondDerivativeBound * (width * width).nextUp / 8).nextUp
                conditionalChordBound = max(conditionalChordBound, bound)
                boundedChordCount += 1
            }
        }
        print("NESTED_COMPOSITION name=\(name) median_ms=\(sorted[sorted.count / 2] * 1_000) p95_ms=\(sorted[p95Index] * 1_000) evaluations=\(result.evaluationCount) points=\(points) refinements=\(result.refinementCount) segments=\(result.segments.count) dense_E=\(error.fullDomainMaximum) conditional_chord_bound=\(conditionalChordBound) bounded_chords=\(boundedChordCount)/\(chordCount) uncovered=\(error.uncoveredReferenceSamples) status=\(result.status)")
        print("NESTED_COMPOSITION_RAW name=\(name) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(result.evaluationCount <= request.budget.maximumEvaluations)
        #expect(result.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
        #expect(error.uncoveredReferenceSamples == 0)
        #expect(error.fullDomainMaximum.isFinite)
        #expect(result.status == .completed || result.status == .partial(.maximumSubdivisionDepth))
        #expect(chordCount > 0)
        #expect(boundedChordCount == chordCount)
        if case .completed = result.status, boundedChordCount == chordCount {
            #expect(conditionalChordBound <= request.quality.maximumMidpointDeviation + 1e-12)
        }
    }
}

@Test func printsNearPoleDepthBudgetFrontier() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ a: Expr, _ b: Expr) -> Expr { .binary(.add, a, b) }
    func mul(_ a: Expr, _ b: Expr) -> Expr { .binary(.multiply, a, b) }
    func div(_ a: Expr, _ b: Expr) -> Expr { .binary(.divide, a, b) }
    let xv = Expr.symbol(x)
    let phase = add(
        div(try n(1), add(xv, try n(1, 1_000))),
        mul(try n(1, 4), Expr.sine(div(try n(1), add(xv, try n(1, 25)))))
    )
    let expression = Expr.sine(phase)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 113)
    let engine = SamplingEngine()
    let sourceBasis = SamplingSourceBasis(
        sourceIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000062")!,
        revision: 1
    )
    let reference: @Sendable (Double) -> Double = { value in
        sin(1 / (value + 0.001) + 0.25 * sin(1 / (value + 0.04)))
    }

    let configurations: [(quality: SamplingQuality, depth: Int, subdivisions: Int, evaluations: Int)] = [
        (.interactivePreview, 12, 2_000, 4_096),
        (.interactivePreview, 20, 3_000, 8_192),
        (.standard, 12, 2_000, 4_096),
        (.standard, 20, 3_000, 8_192),
        (.highQuality, 12, 2_000, 4_096),
        (.highQuality, 16, 2_000, 8_192),
        (.highQuality, 20, 1_000, 8_192),
        (.highQuality, 20, 1_500, 8_192),
        (.highQuality, 20, 2_000, 8_192),
        (.highQuality, 20, 2_500, 8_192),
        (.highQuality, 20, 3_000, 8_192),
        (.highQuality, 20, 4_000, 8_192),
        (.highQuality, 24, 2_000, 8_192),
    ]
    for configuration in configurations {
        let (quality, depth, subdivisionLimit, evaluationLimit) = configuration
        let budget = SamplingBudget(
            maximumInitialSamples: 33,
            maximumSubdivisions: subdivisionLimit,
            maximumEvaluations: evaluationLimit,
            maximumSubdivisionDepth: depth
        )
        let request = try CurveSamplingRequest(
            sourceBasis: sourceBasis,
            expression: expression,
            independentVariable: x,
            domain: domain,
            domainCondition: nil,
            quality: quality,
            budget: budget
        )
        for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
        var durations: [Double] = []
        var result: CurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: adapter.capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("near-pole depth result missing at depth \(depth)"); continue }
        let sorted = durations.sorted()
        let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
        let coverage = parameterCoverage(sampled.segments, domain: domain)
        let error = denseEmpiricalPolylineErrorReport(sampled.segments, domain: domain, function: reference)
        print("NEAR_POLE_DEPTH quality=\(quality.rawValue) depth=\(depth) subdivision_cap=\(subdivisionLimit) evaluation_cap=\(evaluationLimit) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) covered_error=\(error.coveredDomainMaximum) full_domain_error=\(error.fullDomainMaximum) uncovered_reference_samples=\(error.uncoveredReferenceSamples) coverage=\(coverage) status=\(sampled.status)")
        print("NEAR_POLE_DEPTH_RAW quality=\(quality.rawValue) depth=\(depth) subdivision_cap=\(subdivisionLimit) evaluation_cap=\(evaluationLimit) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(sampled.evaluationCount <= budget.maximumEvaluations)
        #expect(sampled.refinementCount <= budget.maximumSubdivisions)
        #expect(error.coveredDomainMaximum <= quality.maximumMidpointDeviation + 1e-3)
        #expect(error.uncoveredReferenceSamples == 0 || error.fullDomainMaximum == .infinity)
        if sampled.status == .completed {
            #expect(error.uncoveredReferenceSamples == 0)
            #expect(abs(coverage - 1) <= 1e-12)
            #expect(error.fullDomainMaximum <= quality.maximumMidpointDeviation + 1e-3)
        }
        if quality == .highQuality, subdivisionLimit <= 2_000 {
            // Low-error-first scheduling should preserve the already-bounded
            // regions when this nested oscillatory request cannot finish globally.
            #expect(sampled.status != .completed)
            #expect(coverage >= 0.99)
            #expect(error.fullDomainMaximum == .infinity)
        }
        #expect(sampled.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
    }
}

@Test func printsDeeperNestedReciprocalDepthSweep() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ a: Expr, _ b: Expr) -> Expr { .binary(.add, a, b) }
    func mul(_ a: Expr, _ b: Expr) -> Expr { .binary(.multiply, a, b) }
    func div(_ a: Expr, _ b: Expr) -> Expr { .binary(.divide, a, b) }
    let xv = Expr.symbol(x)
    let inner = add(
        div(try n(1), add(xv, try n(3, 200))),
        Expr.sine(div(try n(1), add(xv, try n(2, 25))))
    )
    let expression = Expr.sine(add(
        div(try n(1), add(xv, try n(1, 5_000))),
        mul(try n(1, 2), Expr.cosine(inner))
    ))
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 122)
    let engine = SamplingEngine()
    let reference: @Sendable (Double) -> Double = { value in
        Foundation.sin(1 / (value + 0.0002) + 0.5 * Foundation.cos(
            1 / (value + 0.015) + Foundation.sin(1 / (value + 0.08))
        ))
    }
    let depths = [12, 14, 16, 18, 20, 22, 24, 26]
    for depth in depths {
        let budget = SamplingBudget(
            maximumInitialSamples: 33,
            maximumSubdivisions: 12_288,
            maximumEvaluations: 24_640,
            maximumSubdivisionDepth: depth
        )
        let request = try PlaneCurveSamplingConsumer(
            expression: expression,
            independentVariable: x,
            domain: domain,
            domainCondition: nil,
            quality: .highQuality,
            budget: budget,
            evaluatorRevision: adapter.evaluatorRevision
        ).request()
        for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
        var durations: [Double] = []
        var result: CurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: adapter.capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("deeper reciprocal sample missing at depth \(depth)"); continue }
        let sorted = durations.sorted()
        let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
        let error = denseEmpiricalPolylineErrorReport(sampled.segments, domain: domain, function: reference)
        let coverage = parameterCoverage(sampled.segments, domain: domain)
        print("DEEPER_RECIPROCAL depth=\(depth) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) covered_error=\(error.coveredDomainMaximum) full_error=\(error.fullDomainMaximum) uncovered=\(error.uncoveredReferenceSamples) coverage=\(coverage) status=\(sampled.status)")
        print("DEEPER_RECIPROCAL_RAW depth=\(depth) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(sampled.evaluationCount <= budget.maximumEvaluations)
        #expect(sampled.refinementCount <= budget.maximumSubdivisions)
        #expect(error.uncoveredReferenceSamples == 0 || error.fullDomainMaximum == .infinity)
    }
}

@Test func printsEqualPhaseMeshCandidateForNestedReciprocalWave() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ a: Expr, _ b: Expr) -> Expr { .binary(.add, a, b) }
    func mul(_ a: Expr, _ b: Expr) -> Expr { .binary(.multiply, a, b) }
    func div(_ a: Expr, _ b: Expr) -> Expr { .binary(.divide, a, b) }
    let xv = Expr.symbol(x)
    let innerPhase = add(
        div(try n(1), add(xv, try n(3, 200))),
        Expr.sine(div(try n(1), add(xv, try n(2, 25))))
    )
    let outerPhase = add(
        div(try n(1), add(xv, try n(1, 5_000))),
        mul(try n(1, 2), Expr.cosine(innerPhase))
    )
    let expression = Expr.sine(outerPhase)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 123)
    let engine = SamplingEngine()
    let reference: @Sendable (Double) -> Double = { value in
        Foundation.sin(1 / (value + 0.0002) + 0.5 * Foundation.cos(
            1 / (value + 0.015) + Foundation.sin(1 / (value + 0.08))
        ))
    }
    func phase(_ value: Double) -> Double {
        1 / (value + 0.0002) + 0.5 * Foundation.cos(
            1 / (value + 0.015) + Foundation.sin(1 / (value + 0.08))
        )
    }
    var phaseDerivativeEvaluations = 0
    func phaseDerivative(_ value: Double) -> Double {
        phaseDerivativeEvaluations += 1
        let q = 1 / (value + 0.015) + Foundation.sin(1 / (value + 0.08))
        let qPrime = -1 / Foundation.pow(value + 0.015, 2)
            - Foundation.cos(1 / (value + 0.08)) / Foundation.pow(value + 0.08, 2)
        return -1 / Foundation.pow(value + 0.0002, 2) - 0.5 * Foundation.sin(q) * qPrime
    }
    var phaseEvaluations = 0
    func invertPhase(_ target: Double, previousParameter: Double, previousTarget: Double) -> Double {
        var lower = previousParameter
        var upper = domain.upperBound
        let previousSlope = phaseDerivative(previousParameter)
        let prediction = previousParameter + (target - previousTarget) / previousSlope
        var value = min(upper, max(lower, prediction))
        for _ in 0..<18 {
            let residual = phase(value) - target
            phaseEvaluations += 1
            if abs(residual) <= 2e-12 { return value }
            if residual > 0 { lower = value } else { upper = value }
            let newton = value - residual / phaseDerivative(value)
            value = newton.isFinite && newton > lower && newton < upper
                ? newton
                : lower + (upper - lower) / 2
        }
        return lower + (upper - lower) / 2
    }
    func equalPhaseMesh(intervalCount: Int) -> CurveSegment? {
        let phaseStart = phase(domain.lowerBound)
        let phaseEnd = phase(domain.upperBound)
        phaseEvaluations += 2
        var parameters = [domain.lowerBound]
        var previousParameter = domain.lowerBound
        var previousTarget = phaseStart
        if intervalCount > 1 {
            for index in 1..<intervalCount {
                let fraction = Double(index) / Double(intervalCount)
                let target = phaseStart + (phaseEnd - phaseStart) * fraction
                let parameter = invertPhase(
                    target,
                    previousParameter: previousParameter,
                    previousTarget: previousTarget
                )
                parameters.append(parameter)
                previousParameter = parameter
                previousTarget = target
            }
        }
        parameters.append(domain.upperBound)
        var samples: [CurveSample] = []
        samples.reserveCapacity(parameters.count)
        for parameter in parameters {
            guard case .value(let y) = adapter.capability.evaluate(
                expression, binding: x, value: parameter
            ) else { return nil }
            samples.append(CurveSample(x: parameter, y: y, parameter: parameter))
        }
        return CurveSegment(samples: samples)
    }
    func durationSeconds(_ duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) + Double(components.attoseconds) / 1_000_000_000_000_000_000
    }

    let baselineRequest = try PlaneCurveSamplingConsumer(
        expression: expression,
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .highQuality,
        budget: SamplingBudget(
            maximumInitialSamples: 33,
            maximumSubdivisions: 12_288,
            maximumEvaluations: 24_640,
            maximumSubdivisionDepth: 22
        ),
        evaluatorRevision: adapter.evaluatorRevision
    ).request()
    for _ in 0..<5 { _ = try engine.sample(baselineRequest, using: adapter.capability) }
    var baselineTimes: [Double] = []
    var baseline: CurveSamplingResult?
    for _ in 0..<31 {
        let start = ContinuousClock.now
        baseline = try engine.sample(baselineRequest, using: adapter.capability)
        baselineTimes.append(durationSeconds(start.duration(to: .now)))
    }
    guard let baseline else { Issue.record("equal-phase comparison baseline missing"); return }
    let baselineSorted = baselineTimes.sorted()
    let baselineError = denseEmpiricalPolylineErrorReport(baseline.segments, domain: domain, function: reference)
    let baselinePoints = baseline.segments.reduce(0) { $0 + $1.samples.count }
    print("EQUAL_PHASE_BASELINE evals=\(baseline.evaluationCount) points=\(baselinePoints) refinements=\(baseline.refinementCount) covered_error=\(baselineError.coveredDomainMaximum) full_error=\(baselineError.fullDomainMaximum) uncovered=\(baselineError.uncoveredReferenceSamples) median_ms=\(baselineSorted[15] * 1_000) p95_ms=\(baselineSorted[29] * 1_000) status=\(baseline.status)")
    print("EQUAL_PHASE_BASELINE_RAW sample_ms=\(baselineTimes.map { String($0 * 1_000) }.joined(separator: ","))")

    for intervalCount in [11_900, 15_000, 18_000, 20_000] {
        for _ in 0..<5 { _ = equalPhaseMesh(intervalCount: intervalCount) }
        phaseEvaluations = 0
        phaseDerivativeEvaluations = 0
        var durations: [Double] = []
        var candidate: CurveSegment?
        for _ in 0..<31 {
            let start = ContinuousClock.now
            candidate = equalPhaseMesh(intervalCount: intervalCount)
            durations.append(durationSeconds(start.duration(to: .now)))
        }
        guard let candidate else { Issue.record("equal-phase candidate missing at N=\(intervalCount)"); continue }
        let sorted = durations.sorted()
        let error = denseEmpiricalPolylineErrorReport([candidate], domain: domain, function: reference)
        let phaseCallsPerRun = phaseEvaluations / 31
        let derivativeCallsPerRun = phaseDerivativeEvaluations / 31
        var maximumChordBound = 0.0
        var missingChordBound = false
        var maximumPhaseDecompositionBound = 0.0
        var maximumPhaseInterpolationTerm = 0.0
        var maximumPhaseRangeTerm = 0.0
        var missingPhaseBound = false
        let boundStart = ContinuousClock.now
        for pair in zip(candidate.samples, candidate.samples.dropFirst()) {
            guard let curvature = IntervalSecondDerivativeBound.maximumMagnitude(
                of: expression, variable: x, over: pair.0.x...pair.1.x
            ) else {
                missingChordBound = true
                continue
            }
            let width = (pair.1.x - pair.0.x).nextUp
            let squaredWidth = (width * width).nextUp
            let chordBound = (curvature * squaredWidth / 8).nextUp
            maximumChordBound = max(maximumChordBound, chordBound)

            guard let phaseCurvature = IntervalSecondDerivativeBound.maximumMagnitude(
                of: outerPhase, variable: x, over: pair.0.x...pair.1.x
            ), let leftPhaseRange = IntervalSecondDerivativeBound.valueRange(
                of: outerPhase, variable: x, over: pair.0.x...pair.0.x
            ), let rightPhaseRange = IntervalSecondDerivativeBound.valueRange(
                of: outerPhase, variable: x, over: pair.1.x...pair.1.x
            ) else {
                missingPhaseBound = true
                continue
            }
            // The phase is monotone decreasing on [0, 1]: the dominant derivative
            // magnitude is 1/(x+.0002)^2; the nested perturbation derivative is
            // bounded by half the sum of smaller reciprocal-square terms.
            let phaseRangeWidth = (leftPhaseRange.upperBound - rightPhaseRange.lowerBound).nextUp
            let phaseInterpolationError = (phaseCurvature * squaredWidth / 8).nextUp
            let phaseArcChordError = ((phaseRangeWidth * phaseRangeWidth).nextUp / 8).nextUp
            let phaseBound = (phaseInterpolationError + phaseArcChordError).nextUp
            maximumPhaseInterpolationTerm = max(maximumPhaseInterpolationTerm, phaseInterpolationError)
            maximumPhaseRangeTerm = max(maximumPhaseRangeTerm, phaseArcChordError)
            maximumPhaseDecompositionBound = max(maximumPhaseDecompositionBound, phaseBound)
        }
        let boundSeconds = durationSeconds(boundStart.duration(to: .now))
        print("EQUAL_PHASE_CANDIDATE intervals=\(intervalCount) points=\(candidate.samples.count) scalar_evals=\(candidate.samples.count) phase_inverse_evals=\(phaseCallsPerRun) phase_derivative_evals=\(derivativeCallsPerRun) dense_E=\(error.fullDomainMaximum) max_f_Mh2_over_8=\(maximumChordBound) max_sin_phase_decomposition_bound=\(maximumPhaseDecompositionBound) phase_interpolation_term=\(maximumPhaseInterpolationTerm) phase_range_term=\(maximumPhaseRangeTerm) missing_bounds=\(missingChordBound || missingPhaseBound) bound_pass_ms=\(boundSeconds * 1_000) uncovered=\(error.uncoveredReferenceSamples) median_ms=\(sorted[15] * 1_000) p95_ms=\(sorted[29] * 1_000) coverage=1.0")
        print("EQUAL_PHASE_CANDIDATE_RAW intervals=\(intervalCount) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(candidate.samples.count == intervalCount + 1)
        #expect(error.uncoveredReferenceSamples == 0)
        #expect(error.fullDomainMaximum.isFinite)
    }
}

@Test func printsNestedReciprocalPhaseMeshCandidate() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ a: Expr, _ b: Expr) -> Expr { .binary(.add, a, b) }
    func div(_ a: Expr, _ b: Expr) -> Expr { .binary(.divide, a, b) }
    func mul(_ a: Expr, _ b: Expr) -> Expr { .binary(.multiply, a, b) }
    let xv = Expr.symbol(x)
    let dominantReciprocal = div(try n(1), add(xv, try n(1, 1_000)))
    let perturbation = mul(try n(1, 4), Expr.sine(div(try n(1), add(xv, try n(1, 25)))))
    let phase = add(dominantReciprocal, perturbation)
    let expression = Expr.sine(phase)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 114)
    let capability = adapter.capability
    let engine = SamplingEngine()
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(
            sourceIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000063")!, revision: 1
        ),
        expression: expression,
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .highQuality,
        budget: SamplingBudget(
            maximumInitialSamples: 33,
            maximumSubdivisions: 3_000,
            maximumEvaluations: 4_096,
            maximumSubdivisionDepth: 20
        )
    )
    let reference: @Sendable (Double) -> Double = { value in
        Foundation.sin(1 / (value + 0.001) + 0.25 * Foundation.sin(1 / (value + 0.04)))
    }
    func scalar(_ formula: Expr, _ parameter: Double) -> Double {
        switch capability.evaluate(formula, binding: x, value: parameter) {
        case .value(let value): return value
        case .undefined, .unsupported, .failure, .budgetExceeded:
            Issue.record("phase-mesh candidate evaluation failed at \(parameter)")
            return .nan
        }
    }
    func phaseMesh(intervalCount: Int, fixedPointCorrections: Int) -> (CurveSegment, Int, Int) {
        let phaseStart = scalar(phase, domain.lowerBound)
        let phaseEnd = scalar(phase, domain.upperBound)
        let phaseStep = (phaseEnd - phaseStart) / Double(intervalCount)
        var samples: [CurveSample] = []
        var phaseCorrectionEvaluations = 2
        for index in 0...intervalCount {
            let parameter: Double
            if index == 0 {
                parameter = domain.lowerBound
            } else if index == intervalCount {
                parameter = domain.upperBound
            } else {
                let targetPhase = phaseStart + Double(index) * phaseStep
                // Invert the dominant reciprocal once, then apply the bounded nested
                // phase as fixed-point corrections: x = 1/(phase - q(x)) - 0.001.
                var estimate = 1 / targetPhase - 0.001
                for _ in 0..<fixedPointCorrections {
                    let correction = scalar(perturbation, estimate)
                    phaseCorrectionEvaluations += 1
                    estimate = 1 / (targetPhase - correction) - 0.001
                }
                parameter = estimate
            }
            let y = scalar(expression, parameter)
            samples.append(CurveSample(x: parameter, y: y, parameter: parameter))
        }
        return (CurveSegment(samples: samples), phaseCorrectionEvaluations, samples.count)
    }

    for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
    var samplerDurations: [Double] = []
    var baseline: CurveSamplingResult?
    for _ in 0..<101 {
        let start = ContinuousClock.now
        baseline = try engine.sample(request, using: capability)
        samplerDurations.append(seconds(start.duration(to: .now)))
    }
    guard let baseline else { Issue.record("near-pole phase baseline missing"); return }
    let baselineSorted = samplerDurations.sorted()
    let baselineError = denseEmpiricalPolylineErrorReport(
        baseline.segments, domain: domain, function: reference
    )
    print("PHASE_MESH_BASELINE median_ms=\(baselineSorted[50] * 1_000) p95_ms=\(baselineSorted[95] * 1_000) evals=\(baseline.evaluationCount) points=\(baseline.segments.reduce(0) { $0 + $1.samples.count }) dense_error=\(baselineError.coveredDomainMaximum) full_domain_error=\(baselineError.fullDomainMaximum) coverage=\(parameterCoverage(baseline.segments, domain: domain)) status=\(baseline.status)")
    print("PHASE_MESH_BASELINE_RAW sample_ms=\(samplerDurations.map { String($0 * 1_000) }.joined(separator: ","))")

    for (name, intervalCount, corrections) in [
        ("phase-2700-one-correction", 2_700, 1),
        ("phase-2600-two-corrections", 2_600, 2),
        ("phase-3900-one-correction", 3_900, 1),
    ] {
        for _ in 0..<10 { _ = phaseMesh(intervalCount: intervalCount, fixedPointCorrections: corrections) }
        var durations: [Double] = []
        var final: (CurveSegment, Int, Int)?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            final = phaseMesh(intervalCount: intervalCount, fixedPointCorrections: corrections)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let (segment, auxiliaryEvaluations, functionEvaluations) = final else {
            Issue.record("phase-mesh candidate missing: \(name)")
            continue
        }
        let sorted = durations.sorted()
        let error = denseEmpiricalPolylineErrorReport([segment], domain: domain, function: reference)
        let coverage = parameterCoverage([segment], domain: domain)
        let monotone = zip(segment.samples, segment.samples.dropFirst()).allSatisfy { pair in
            pair.0.x < pair.1.x
        }
        print("PHASE_MESH_CANDIDATE profile=\(name) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) function_evals=\(functionEvaluations) auxiliary_phase_evals=\(auxiliaryEvaluations) total_scalar_evals=\(functionEvaluations + auxiliaryEvaluations) points=\(segment.samples.count) dense_error=\(error.coveredDomainMaximum) full_domain_error=\(error.fullDomainMaximum) coverage=\(coverage) monotone=\(monotone) status=empirical-phase-mesh")
        print("PHASE_MESH_CANDIDATE_RAW profile=\(name) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(segment.samples.count == intervalCount + 1)
        #expect(monotone)
        #expect(coverage == 1)
        #expect(error.coveredDomainMaximum.isFinite)
        #expect(error.uncoveredReferenceSamples == 0)
        #expect(functionEvaluations + auxiliaryEvaluations <= request.budget.maximumEvaluations * 2)
    }
}

/// Dense diagnostic oracle for adversarial compositions. This is empirical, not
/// a certified supremum bound; it is deliberately independent of the sampler's probes.
private func denseCoveredPolylineResidual(_ segments: [CurveSegment], domain: SamplingDomain,
                                         function: (Double) -> Double) -> Double {
    denseEmpiricalPolylineErrorReport(segments, domain: domain, function: function).coveredDomainMaximum
}

// Domain coverage is a union of emitted edges along the selected coordinate,
// not a scan result or
// a rounded sum of segment lengths. Any representable positive gap counts.
private func coversSampleDomain(
    _ segments: [CurveSegment], domain: SamplingDomain,
    coordinate: (CurveSample) -> Double? = { $0.x }
) -> Bool {
    let spans = segments.flatMap { segment in
        zip(segment.samples, segment.samples.dropFirst()).compactMap { left, right -> ClosedRange<Double>? in
            guard let lower = coordinate(left), let upper = coordinate(right),
                  lower.isFinite, upper.isFinite, lower < upper else { return nil }
            return lower...upper
        }
    }.sorted { $0.lowerBound < $1.lowerBound }
    var frontier = domain.lowerBound
    for span in spans {
        if span.upperBound < frontier { continue }
        if span.lowerBound > frontier { return false }
        frontier = max(frontier, span.upperBound)
        if frontier >= domain.upperBound { return true }
    }
    return false
}

private func denseEmpiricalPolylineErrorReport(
    _ segments: [CurveSegment], domain: SamplingDomain, function: (Double) -> Double
) -> (coveredDomainMaximum: Double, fullDomainMaximum: Double, uncoveredReferenceSamples: Int) {
    guard !segments.isEmpty else {
        return (coveredDomainMaximum: .infinity, fullDomainMaximum: .infinity, uncoveredReferenceSamples: 131_073)
    }
    let sampleCount = 131_073
    var maximum = 0.0
    var uncoveredReferenceSamples = 0
    var segmentIndex = 0
    for index in 0..<sampleCount {
        let x = domain.lowerBound + (domain.upperBound - domain.lowerBound) * Double(index) / Double(sampleCount - 1)
        while segmentIndex < segments.count - 1,
              segments[segmentIndex].samples.last.map({ $0.x < x }) ?? true { segmentIndex += 1 }
        let samples = segments[segmentIndex].samples
        guard samples.count >= 2, x >= samples[0].x, x <= samples[samples.count - 1].x else {
            uncoveredReferenceSamples += 1
            continue
        }
        var lo = 0
        var hi = samples.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if samples[mid].x <= x { lo = mid } else { hi = mid }
        }
        let a = samples[lo]
        let b = samples[hi]
        let t = (x - a.x) / (b.x - a.x)
        maximum = max(maximum, abs(function(x) - (a.y + t * (b.y - a.y))))
    }
    return (
        coveredDomainMaximum: maximum,
        fullDomainMaximum: uncoveredReferenceSamples == 0 && coversSampleDomain(segments, domain: domain) ? maximum : .infinity,
        uncoveredReferenceSamples: uncoveredReferenceSamples
    )
}

private func denseEmpiricalParametricPolylineError(
    _ segments: [CurveSegment], domain: SamplingDomain, function: (Double) -> (Double, Double)
) -> Double {
    guard coversSampleDomain(segments, domain: domain, coordinate: { $0.parameter }) else { return .infinity }
    let sampleCount = 131_073
    var maximum = 0.0
    var segmentIndex = 0
    for index in 0..<sampleCount {
        let parameter = domain.lowerBound + (domain.upperBound - domain.lowerBound)
            * Double(index) / Double(sampleCount - 1)
        while segmentIndex < segments.count - 1,
              segments[segmentIndex].samples.last?.parameter.map({ $0 < parameter }) ?? true {
            segmentIndex += 1
        }
        let samples = segments[segmentIndex].samples
        guard samples.count >= 2,
              let firstParameter = samples.first?.parameter,
              let lastParameter = samples.last?.parameter,
              parameter >= firstParameter, parameter <= lastParameter else { return .infinity }
        var low = 0
        var high = samples.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if (samples[middle].parameter ?? .infinity) <= parameter { low = middle } else { high = middle }
        }
        guard let leftParameter = samples[low].parameter,
              let rightParameter = samples[high].parameter else { return .infinity }
        let fraction = (parameter - leftParameter) / (rightParameter - leftParameter)
        let chordX = samples[low].x * (1 - fraction) + samples[high].x * fraction
        let chordY = samples[low].y * (1 - fraction) + samples[high].y * fraction
        let (x, y) = function(parameter)
        maximum = max(maximum, hypot(x - chordX, y - chordY))
    }
    return maximum
}

private func denseEmpiricalParametricPixelError(
    _ segments: [CurveSegment],
    viewport: SamplingViewport,
    function: (Double) -> (Double, Double),
    subdivisionsPerChord: Int = 257
) -> Double {
    guard subdivisionsPerChord >= 2 else { return .infinity }
    var maximum = 0.0
    var chordCount = 0
    for segment in segments {
        guard segment.samples.count >= 2 else { return .infinity }
        for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
            guard let leftParameter = left.parameter,
                  let rightParameter = right.parameter,
                  leftParameter.isFinite, rightParameter.isFinite,
                  leftParameter < rightParameter else { return .infinity }
            for index in 0...subdivisionsPerChord {
                let fraction = Double(index) / Double(subdivisionsPerChord)
                let parameter = leftParameter * (1 - fraction) + rightParameter * fraction
                let (x, y) = function(parameter)
                let probe = CurveSample(x: x, y: y, parameter: parameter)
                guard let deviation = viewport.chordDeviation(
                    from: left, through: probe, to: right, fraction: fraction
                ), deviation.isFinite else { return .infinity }
                maximum = max(maximum, deviation)
            }
            chordCount += 1
        }
    }
    return chordCount > 0 ? maximum : .infinity
}

private func conditionalParametricPixelChordBound(
    _ segments: [CurveSegment],
    xExpression: Expr,
    yExpression: Expr,
    variable: Symbol,
    viewport: SamplingViewport
) -> (maximum: Double, chordCount: Int)? {
    let xRange = (viewport.xRange.upperBound - viewport.xRange.lowerBound).nextDown
    let yRange = (viewport.yRange.upperBound - viewport.yRange.lowerBound).nextDown
    guard xRange.isFinite, xRange > 0, yRange.isFinite, yRange > 0 else { return nil }
    let xScale = (viewport.pixelWidth / xRange).nextUp
    let yScale = (viewport.pixelHeight / yRange).nextUp
    guard xScale.isFinite, xScale > 0, yScale.isFinite, yScale > 0 else { return nil }
    var maximum = 0.0
    var chordCount = 0
    for segment in segments {
        guard segment.samples.count >= 2 else { return nil }
        for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
            guard let a = left.parameter, let b = right.parameter,
                  a.isFinite, b.isFinite, a < b,
                  let mx = IntervalSecondDerivativeBound.maximumMagnitude(
                    of: xExpression, variable: variable, over: a...b
                  ),
                  let my = IntervalSecondDerivativeBound.maximumMagnitude(
                    of: yExpression, variable: variable, over: a...b
                  ), mx.isFinite, my.isFinite else { return nil }
            let width = (b - a).nextUp
            let widthSquared = (width * width).nextUp
            let xError = (((mx * widthSquared).nextUp / 8).nextUp * xScale).nextUp
            let yError = (((my * widthSquared).nextUp / 8).nextUp * yScale).nextUp
            let bound = sqrt(((xError * xError).nextUp + (yError * yError).nextUp).nextUp).nextUp
            guard bound.isFinite else { return nil }
            maximum = max(maximum, bound)
            chordCount += 1
        }
    }
    guard chordCount > 0 else { return nil }
    return (maximum, chordCount)
}

private func conditionalParametricPolylineChordBound(
    _ segments: [CurveSegment],
    xExpression: Expr,
    yExpression: Expr,
    variable: Symbol
) -> (maximum: Double, chordCount: Int)? {
    var maximum = 0.0
    var chordCount = 0
    for segment in segments {
        guard segment.samples.count >= 2 else { return nil }
        for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
            guard let a = left.parameter, let b = right.parameter,
                  a.isFinite, b.isFinite, a < b,
                  let mx = IntervalSecondDerivativeBound.maximumMagnitude(
                    of: xExpression, variable: variable, over: a...b
                  ),
                  let my = IntervalSecondDerivativeBound.maximumMagnitude(
                    of: yExpression, variable: variable, over: a...b
                  ), mx.isFinite, my.isFinite else { return nil }
            let h = (b - a).nextUp
            let mxSquared = (mx * mx).nextUp
            let mySquared = (my * my).nextUp
            let squaredMagnitude = (mxSquared + mySquared).nextUp
            let vectorMagnitude = sqrt(squaredMagnitude).nextUp
            let hSquared = (h * h).nextUp
            let numerator = (vectorMagnitude * hSquared).nextUp
            let bound = (numerator / 8).nextUp
            guard bound.isFinite else { return nil }
            maximum = max(maximum, bound)
            chordCount += 1
        }
    }
    guard chordCount > 0 else { return nil }
    return (maximum, chordCount)
}

@Test func printsAsymmetricBudgetStarvationBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.symbol(x) // sampler-level evaluator fixture, as in the exp/log/cusp scan
    let capability = SamplingEvaluationCapability(revision: 1, method: "analytic-exp8-budget-fixture") { _, _, value in
        .value(Foundation.exp(8 * value))
    }
    let engine = SamplingEngine()
    var previousError = Double.infinity
    for evaluationBudget in [49, 65, 81, 97, 128, 136, 137, 144, 192, 256, 384, 512, 640, 672, 674, 675, 676, 700, 768, 1024] {
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000021")!, revision: 1),
            expression: expression,
            independentVariable: x,
            domain: try SamplingDomain(lowerBound: 0, upperBound: 1),
            domainCondition: nil,
            quality: .highQuality,
            budget: SamplingBudget(maximumSubdivisions: 2_000, maximumEvaluations: evaluationBudget, maximumSubdivisionDepth: 12)
        )
        for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
        var durations: [Double] = []
        var result: CurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("budget fixture produced no result"); continue }
        let sorted = durations.sorted()
        let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
        let error = maximumChordError(sampled.segments, function: "exp8(x)", yScale: 1)
        let coveredParameterLength = sampled.segments.reduce(0.0) { total, segment in
            guard let first = segment.samples.first?.parameter,
                  let last = segment.samples.last?.parameter else { return total }
            return total + max(0, last - first)
        }
        let domainCoverage = coveredParameterLength / (request.domain.upperBound - request.domain.lowerBound)
        print("ASYMM_BENCH budget=\(evaluationBudget) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) max_error=\(error) parameter_coverage=\(domainCoverage) status=\(sampled.status)")
        print("ASYMM_RAW budget=\(evaluationBudget) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
        #expect(domainCoverage > 0.9)
        #expect(error <= previousError + 1e-10)
        previousError = error
    }
}

@Test func printsOppositeCurvatureBudgetMatrix() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let placeholder = Expr.symbol(x)
    let fixtures: [(String, SamplingDomain)] = [
        ("log(x)", try SamplingDomain(lowerBound: 0.001, upperBound: 1)),
        ("x^4", try SamplingDomain(lowerBound: 0, upperBound: 4)),
    ]
    let engine = SamplingEngine()
    for (name, domain) in fixtures {
        let capability = SamplingEvaluationCapability(revision: 1, method: "analytic-\(name)-budget-fixture") { _, _, value in
            switch name {
            case "log(x)": return value > 0 ? .value(Foundation.log(value)) : .undefined("log domain")
            case "x^4": return .value(value * value * value * value)
            default: return .unsupported("unknown fixture")
            }
        }
        for budget in [49, 65, 97, 128, 192, 256, 384, 512] {
            let request = try CurveSamplingRequest(
                sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000022")!, revision: 1),
                expression: placeholder,
                independentVariable: x,
                domain: domain,
                domainCondition: nil,
                quality: .highQuality,
                budget: SamplingBudget(maximumSubdivisions: 2_000, maximumEvaluations: budget, maximumSubdivisionDepth: 12)
            )
            for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("opposite-curvature fixture produced no result"); continue }
            let sorted = durations.sorted()
            let error = maximumChordError(sampled.segments, function: name, yScale: 1)
            let bound = maximumInterpolationBound(sampled.segments, function: name, yScale: 1)
            let coveredParameterLength = sampled.segments.reduce(0.0) { total, segment in
                guard let first = segment.samples.first?.parameter,
                      let last = segment.samples.last?.parameter else { return total }
                return total + max(0, last - first)
            }
            let domainCoverage = coveredParameterLength / (domain.upperBound - domain.lowerBound)
            print("CURVATURE_BUDGET fixture=\(name) budget=\(budget) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(sampled.segments.reduce(0) { $0 + $1.samples.count }) refinements=\(sampled.refinementCount) exact_error=\(error) curvature_bound=\(bound) parameter_coverage=\(domainCoverage) status=\(sampled.status)")
            print("CURVATURE_RAW fixture=\(name) budget=\(budget) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(sampled.evaluationCount <= budget)
            #expect(error <= bound + 1e-9)
            #expect(domainCoverage > 0.9)
        }
    }
}

@Test func printsGridAlignedHighFrequencyAliasBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let sixteen = Expr.number(try ExactNumber(numerator: 16))
    let expression = Expr.sine(.binary(.multiply, sixteen, .symbol(x)))
    let domain = try SamplingDomain(lowerBound: -.pi, upperBound: .pi)
    let capability = SamplingEvaluationCapability(
        revision: 14,
        method: "analytic-sine16-benchmark",
        evaluate: { _, _, value in .value(sin(16 * value)) }
    )
    func makeConsumer() -> PlaneCurveSamplingConsumer {
        PlaneCurveSamplingConsumer(
            expression: expression,
            independentVariable: x,
            domain: domain,
            domainCondition: nil,
            quality: .interactivePreview,
            evaluatorRevision: capability.revision
        )
    }
    let engine = SamplingEngine()
    for _ in 0..<10 { _ = try makeConsumer().sample(using: capability) }
    var samplerDurations: [Double] = []
    var consumerDurations: [Double] = []
    var finalResult: CurveSamplingResult?
    for _ in 0..<101 {
        let request = try makeConsumer().request()
        let start = ContinuousClock.now
        _ = try engine.sample(request, using: capability)
        samplerDurations.append(seconds(start.duration(to: .now)))
    }
    for _ in 0..<101 {
        let start = ContinuousClock.now
        finalResult = try makeConsumer().sample(using: capability)
        consumerDurations.append(seconds(start.duration(to: .now)))
    }
    guard let result = finalResult else { Issue.record("alias benchmark produced no result"); return }
    let samples = result.segments.flatMap(\.samples)
    let sortedSampler = samplerDurations.sorted()
    let sortedConsumer = consumerDurations.sorted()
    let amplitude = samples.map { abs($0.y) }.max() ?? 0
    let exactError = maximumSineFrequencyChordError(result.segments, frequency: 16)
    print("ALIAS_BENCH sampler_median_ms=\(sortedSampler[50] * 1_000) sampler_p95_ms=\(sortedSampler[95] * 1_000) consumer_median_ms=\(sortedConsumer[50] * 1_000) consumer_p95_ms=\(sortedConsumer[95] * 1_000) evals=\(result.evaluationCount) points=\(samples.count) sampled_amplitude=\(amplitude) exact_polyline_error=\(exactError) status=\(result.status)")
    print("ALIAS_RAW stage=sampler sample_ms=\(samplerDurations.map { String($0 * 1_000) }.joined(separator: ","))")
    print("ALIAS_RAW stage=consumer sample_ms=\(consumerDurations.map { String($0 * 1_000) }.joined(separator: ","))")
    #expect(result.status == .completed)
}

@Test func printsSineFrequencyQualityErrorScan() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let domain = try SamplingDomain(lowerBound: -.pi, upperBound: .pi)
    let frequencies: [Double] = [1, 2, 4, 8, 16, 32]
    let qualities: [SamplingQuality] = [.interactivePreview, .standard, .highQuality]
    let engine = SamplingEngine()
    for frequency in frequencies {
        let coefficient = Expr.number(try ExactNumber(numerator: Int64(frequency)))
        let expression = Expr.sine(.binary(.multiply, coefficient, .symbol(x)))
        let capability = SamplingEvaluationCapability(revision: 16, method: "analytic-sine-frequency-scan") { _, _, value in
            .value(sin(frequency * value))
        }
        for quality in qualities {
            let request = try PlaneCurveSamplingConsumer(
                expression: expression,
                independentVariable: x,
                domain: domain,
                domainCondition: nil,
                quality: quality,
                evaluatorRevision: capability.revision
            ).request()
            for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("sine scan sample missing at frequency \(frequency)"); continue }
            let sorted = durations.sorted()
            let pointCount = sampled.segments.reduce(0) { $0 + $1.samples.count }
            let exactError = maximumSineFrequencyChordError(sampled.segments, frequency: frequency)
            let coverage = parameterCoverage(sampled.segments, domain: domain)
            let tolerance: Double = switch quality {
            case .interactivePreview: 0.45
            case .standard: 0.12
            case .highQuality: 0.025
            }
            let normalizedError = exactError / tolerance
            let variant = "sine-frequency-\(Int(frequency))-\(quality.rawValue)"
            print("SINE_SCAN variant=\(variant) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(pointCount) exact_error=\(exactError) tolerance=\(tolerance) normalized_error=\(normalizedError) coverage=\(coverage) status=\(sampled.status)")
            print("SINE_SCAN_RAW variant=\(variant) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
            #expect(sampled.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
            #expect(pointCount > 0)
            #expect(normalizedError.isFinite)
            #expect(normalizedError <= 1 + 1e-10)
            #expect(coverage >= 0.999)
        }
    }
}

@Test func printsExtremeSineFrequencyCompletionIntegrityBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let domain = try SamplingDomain(lowerBound: -.pi, upperBound: .pi)
    let engine = SamplingEngine()
    let tolerance = 0.025
    for frequency: Int64 in [64, 128, 256] {
        let coefficient = Expr.number(try ExactNumber(numerator: frequency))
        let expression = Expr.sine(.binary(.multiply, coefficient, .symbol(x)))
        let capability = SamplingEvaluationCapability(revision: 17, method: "extreme-frequency-sine") { _, _, value in
            .value(sin(Double(frequency) * value))
        }
        let request = try PlaneCurveSamplingConsumer(
            expression: expression,
            independentVariable: x,
            domain: domain,
            domainCondition: nil,
            quality: .highQuality,
            evaluatorRevision: capability.revision
        ).request()
        for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
        var durations: [Double] = []
        var result: CurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("extreme sine result missing: k=\(frequency)"); continue }
        let sorted = durations.sorted()
        let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
        let exactError = maximumSineFrequencyChordError(sampled.segments, frequency: Double(frequency))
        let coverage = parameterCoverage(sampled.segments, domain: domain)
        let hasFullCoverage = coversSampleDomain(sampled.segments, domain: domain)
        let fullDomainExactError = hasFullCoverage ? exactError : .infinity
        print("EXTREME_SINE frequency=\(frequency) quality=highQuality median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) covered_exact_error=\(exactError) full_domain_exact_error=\(fullDomainExactError) tolerance=\(tolerance) coverage=\(coverage) status=\(sampled.status)")
        print("EXTREME_SINE_RAW frequency=\(frequency) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
        #expect(coverage >= 0 && coverage <= 1)
        if case .completed = sampled.status {
            #expect(hasFullCoverage)
            #expect(fullDomainExactError <= tolerance + 1e-10)
        } else {
            #expect(sampled.status == .budgetExceeded(.maximumEvaluations)
                || sampled.status == .budgetExceeded(.maximumSubdivisions)
                || sampled.status == .partial(.maximumSubdivisionDepth))
            if !hasFullCoverage { #expect(fullDomainExactError == .infinity) }
        }
    }
}

@Test func printsFibonacciWitnessAliasingWithSmallDriftBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let cyclesPerSeedInterval: Int64 = 144
    let seedIntervals: Int64 = 16
    let cycles = cyclesPerSeedInterval * seedIntervals
    let angularFrequency = 2 * Double.pi * Double(cycles)
    let highFrequencySine = Expr.sine(.binary(
        .multiply,
        .binary(.multiply, .number(try ExactNumber(numerator: 2 * cycles)), .pi),
        .symbol(x)
    ))
    let cuspWave = Expr.unary(.squareRoot, .binary(.add, .number(try ExactNumber(numerator: 1)), highFrequencySine))
    let smallDrift: Expr = .binary(.add, .number(try ExactNumber(numerator: 1)),
        .binary(.multiply, .number(try ExactNumber(numerator: 1, denominator: 100)), .symbol(x)))
    let expression: Expr = .binary(.multiply, cuspWave, smallDrift)
    let capability = SamplingEvaluationCapability(revision: 74, method: "fibonacci-witness-alias-drift") { _, _, value in
        .value(sqrt(1 + sin(angularFrequency * value)) * (1 + 0.01 * value))
    }
    let request = try PlaneCurveSamplingConsumer(
        expression: expression,
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .highQuality,
        evaluatorRevision: capability.revision
    ).request()
    let engine = SamplingEngine()
    for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
    var durations: [Double] = []
    var result: CurveSamplingResult?
    for _ in 0..<101 {
        let start = ContinuousClock.now
        result = try engine.sample(request, using: capability)
        durations.append(seconds(start.duration(to: .now)))
    }
    guard let sampled = result else { Issue.record("Fibonacci alias sample missing"); return }
    let sorted = durations.sorted()
    let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
    let error = denseEmpiricalPolylineErrorReport(sampled.segments, domain: domain) { value in
        sqrt(1 + sin(angularFrequency * value)) * (1 + 0.01 * value)
    }
    let coverage = parameterCoverage(sampled.segments, domain: domain)
    print("FIBONACCI_ALIAS_DRIFT cycles=\(cycles) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) covered_error=\(error.coveredDomainMaximum) full_domain_error=\(error.fullDomainMaximum) uncovered=\(error.uncoveredReferenceSamples) tolerance=0.025 coverage=\(coverage) status=\(sampled.status)")
    print("FIBONACCI_ALIAS_DRIFT_RAW sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
    #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
    #expect(coverage >= 0 && coverage <= 1)
    if coversSampleDomain(sampled.segments, domain: domain) {
        #expect(error.fullDomainMaximum.isFinite)
    } else {
        #expect(error.fullDomainMaximum == .infinity)
        #expect(sampled.status != .completed)
    }
    if case .completed = sampled.status {
        #expect(error.fullDomainMaximum <= 0.025 + 1e-10)
    }
}

@Test func printsPhaseShiftAndViewportTrigSchedulerHoldout() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func number(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    let domain = try SamplingDomain(lowerBound: -.pi, upperBound: .pi)
    let yRange = try SamplingDomain(lowerBound: -1, upperBound: 1)
    let phases: [(String, Int64, Int64, Double)] = [
        ("zero", 0, 1, 0),
        ("one-seventh", 1, 7, 1.0 / 7.0),
        ("one-third", 1, 3, 1.0 / 3.0),
    ]
    let cases: [(String, SamplingViewport?, Double)] = [
        ("world", nil, 0.025),
        ("viewport-12px", try SamplingViewport(xRange: domain, yRange: yRange, pixelWidth: 800, pixelHeight: 12), 0.2),
        ("viewport-32px", try SamplingViewport(xRange: domain, yRange: yRange, pixelWidth: 800, pixelHeight: 32), 0.2),
    ]
    let engine = SamplingEngine()
    for (phaseName, numerator, denominator, phase) in phases {
        let phaseExpr = try number(numerator, denominator)
        let angle = Expr.binary(.add,
            .binary(.multiply, try number(64), .symbol(x)),
            phaseExpr)
        let expression = Expr.sine(angle)
        let capability = SamplingEvaluationCapability(revision: 18, method: "phase-shifted-sine-holdout") { _, _, value in
            .value(sin(64 * value + phase))
        }
        for (metricName, viewport, tolerance) in cases {
            let request = try PlaneCurveSamplingConsumer(
                expression: expression,
                independentVariable: x,
                domain: domain,
                domainCondition: nil,
                quality: .highQuality,
                evaluatorRevision: capability.revision,
                viewport: viewport
            ).request()
            for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("phase holdout missing: \(phaseName)/\(metricName)"); continue }
            let sorted = durations.sorted()
            let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
            let coverage = parameterCoverage(sampled.segments, domain: domain)
            let worldError = maximumSinePhaseChordError(sampled.segments, frequency: 64, phase: phase)
            let metricScale = viewport.map { $0.pixelHeight / ($0.yRange.upperBound - $0.yRange.lowerBound) } ?? 1
            let metricError = worldError * metricScale
            print("SINE_PHASE_HOLDOUT phase=\(phaseName) metric=\(metricName) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) world_exact_error=\(worldError) metric_exact_error=\(metricError) tolerance=\(tolerance) coverage=\(coverage) status=\(sampled.status)")
            print("SINE_PHASE_HOLDOUT_RAW phase=\(phaseName) metric=\(metricName) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
            #expect(coverage >= 0.999)
            #expect(metricError.isFinite)
            if case .completed = sampled.status {
                #expect(metricError <= tolerance + 1e-9)
            } else {
                #expect(sampled.status == .budgetExceeded(.maximumEvaluations)
                    || sampled.status == .budgetExceeded(.maximumSubdivisions)
                    || sampled.status == .partial(.maximumSubdivisionDepth))
            }
        }
    }
}

@Test func printsReleaseViewportMatrixForShiftedReciprocal() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let reciprocal = Expr.binary(.divide, .number(try ExactNumber(numerator: 1)), .symbol(x))
    let adapter = PlaneScalarSamplingAdapter(revision: 12)
    let engine = SamplingEngine()
    let domains: [(String, SamplingDomain)] = [
        ("wide-shifted-pole", try SamplingDomain(lowerBound: -1.1, upperBound: 0.9)),
        ("close-shifted-pole", try SamplingDomain(lowerBound: -0.37, upperBound: 0.63)),
    ]
    let viewports: [(String, Double, Double)] = [
        ("compact", 320, 240),
        ("standard", 800, 600),
        ("large-retina", 1440, 900),
    ]

    for (domainName, domain) in domains {
        for (viewportName, width, height) in viewports {
            let viewport = try SamplingViewport(
                xRange: domain,
                yRange: SamplingDomain(lowerBound: -50, upperBound: 50),
                pixelWidth: width,
                pixelHeight: height
            )
            for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
                func makeConsumer() -> PlaneCurveSamplingConsumer {
                    PlaneCurveSamplingConsumer(
                        expression: reciprocal,
                        independentVariable: x,
                        domain: domain, domainCondition: nil,
                        quality: quality,
                        evaluatorRevision: adapter.evaluatorRevision,
                        viewport: viewport
                    )
                }
                _ = try makeConsumer().sample(using: adapter.capability)
                var consumerDurations: [Double] = []
                var samplerDurations: [Double] = []
                var result: CurveSamplingResult?
                for _ in 0..<10 { _ = try makeConsumer().sample(using: adapter.capability) }
                for _ in 0..<101 {
                    let request = try makeConsumer().request()
                    let start = ContinuousClock.now
                    _ = try engine.sample(request, using: adapter.capability)
                    samplerDurations.append(seconds(start.duration(to: .now)))
                }
                for _ in 0..<101 {
                    let start = ContinuousClock.now
                    result = try makeConsumer().sample(using: adapter.capability)
                    consumerDurations.append(seconds(start.duration(to: .now)))
                }
                guard let result else { Issue.record("viewport matrix produced no result"); continue }

                let sortedDurations = consumerDurations.sorted()
                let sortedSamplerDurations = samplerDurations.sorted()
                let medianMilliseconds = sortedDurations[sortedDurations.count / 2] * 1_000
                let p95Milliseconds = sortedDurations[Int(ceil(0.95 * Double(sortedDurations.count))) - 1] * 1_000
                let samplerMedianMilliseconds = sortedSamplerDurations[sortedSamplerDurations.count / 2] * 1_000
                let samplerP95Milliseconds = sortedSamplerDurations[Int(ceil(0.95 * Double(sortedSamplerDurations.count))) - 1] * 1_000
                let crossesPole = result.segments.contains { segment in
                    segment.samples.contains { $0.x < 0 } && segment.samples.contains { $0.x > 0 }
                }
                let points = result.segments.reduce(0) { $0 + $1.samples.count }
                let pixelYScale = height / 100
                let maxPixelError = maximumChordError(result.segments, function: "1/x", yScale: pixelYScale)
                let pixelErrorBound = maximumInterpolationBound(result.segments, function: "1/x", yScale: pixelYScale)
                print("RECIPROCAL_VIEWPORT domain=\(domainName) viewport=\(viewportName) quality=\(quality.rawValue) consumer_median_ms=\(medianMilliseconds) consumer_p95_ms=\(p95Milliseconds) sampler_median_ms=\(samplerMedianMilliseconds) sampler_p95_ms=\(samplerP95Milliseconds) samples=101 evals=\(result.evaluationCount) points=\(points) refinements=\(result.refinementCount) max_vertical_pixel_error=\(maxPixelError) second_derivative_bound=\(pixelErrorBound) segments=\(result.segments.count) crosses_pole=\(crossesPole) status=\(result.status)")
                #expect(maxPixelError <= pixelErrorBound + 1e-10)
                print("RECIPROCAL_RAW stage=consumer domain=\(domainName) viewport=\(viewportName) quality=\(quality.rawValue) sample_ms=\(consumerDurations.map { String($0 * 1_000) }.joined(separator: ","))")
                print("RECIPROCAL_RAW stage=sampler domain=\(domainName) viewport=\(viewportName) quality=\(quality.rawValue) sample_ms=\(samplerDurations.map { String($0 * 1_000) }.joined(separator: ","))")

                #expect(crossesPole == false)
                #expect(result.segments.allSatisfy { $0.samples.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
                #expect(result.evaluationCount <= result.basis.request.budget.maximumEvaluations)
                switch result.status {
                case .partial(.maximumSubdivisionDepth):
                    #expect(result.diagnostics.contains { $0.kind == .connectionOmittedAtMaximumDepth })
                case .budgetExceeded(.maximumSubdivisions):
                    #expect(!crossesPole)
                default:
                    Issue.record("shifted reciprocal must remain incomplete at its singularity")
                }
            }
        }
    }
}

@Test func printsDuplicateParametricExpressionBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let coordinate = Expr.symbol(t)
    let definition = CurveSamplingDefinition.parametric(x: coordinate, y: coordinate)
    let domain = try SamplingDomain(lowerBound: -5, upperBound: 5)
    let adapter = PlaneScalarSamplingAdapter(revision: 13)
    let engine = SamplingEngine()

    for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
        func makeConsumer() -> PlaneCurveSamplingConsumer {
            PlaneCurveSamplingConsumer(
                definition: definition,
                independentVariable: t,
                domain: domain,
                domainCondition: nil,
                quality: quality,
                evaluatorRevision: adapter.evaluatorRevision
            )
        }
        for _ in 0..<10 { _ = try makeConsumer().sample(using: adapter.capability) }
        var samplerDurations: [Double] = []
        var consumerDurations: [Double] = []
        var result: CurveSamplingResult?
        for _ in 0..<101 {
            let request = try makeConsumer().request()
            let start = ContinuousClock.now
            _ = try engine.sample(request, using: adapter.capability)
            samplerDurations.append(seconds(start.duration(to: .now)))
        }
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try makeConsumer().sample(using: adapter.capability)
            consumerDurations.append(seconds(start.duration(to: .now)))
        }
        guard let result else { Issue.record("parametric benchmark produced no result"); continue }
        let sortedSampler = samplerDurations.sorted()
        let sortedConsumer = consumerDurations.sorted()
        let points = result.segments.flatMap(\.samples)
        #expect(result.status == .completed)
        #expect(points.allSatisfy { abs($0.x - $0.y) < 1e-12 })
        print("PARAMETRIC_DUPLICATE quality=\(quality.rawValue) sampler_median_ms=\(sortedSampler[50] * 1_000) sampler_p95_ms=\(sortedSampler[95] * 1_000) consumer_median_ms=\(sortedConsumer[50] * 1_000) consumer_p95_ms=\(sortedConsumer[95] * 1_000) evals=\(result.evaluationCount) points=\(points.count) segments=\(result.segments.count) status=\(result.status)")
        print("PARAMETRIC_DUPLICATE_RAW stage=sampler quality=\(quality.rawValue) sample_ms=\(samplerDurations.map { String($0 * 1_000) }.joined(separator: ","))")
        print("PARAMETRIC_DUPLICATE_RAW stage=consumer quality=\(quality.rawValue) sample_ms=\(consumerDurations.map { String($0 * 1_000) }.joined(separator: ","))")
    }
}

@Test func printsExactCircleBenchmarksForParametricAndPolarForms() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    let four = Expr.number(try ExactNumber(numerator: 4))
    let angle = Expr.binary(.multiply, four, .symbol(t))
    let definitions: [(String, CurveSamplingDefinition, Double)] = [
        ("parametric-circle-r4", .parametric(x: .cosine(angle), y: .sine(angle)), 4),
        ("polar-unit-circle", .polar(radius: .number(try ExactNumber(numerator: 1))), 1),
    ]
    let engine = SamplingEngine()
    let capability = SamplingEvaluationCapability(revision: 31, method: "analytic-circle") { expression, variable, value in
        switch expression {
        case .cosine(let argument):
            if case .binary(.multiply, .number(let coefficient), .symbol(let symbol)) = argument, symbol == variable {
                let factor = Double(coefficient.numerator) / Double(coefficient.denominator)
                return .value(cos(factor * value))
            }
            return .unsupported("unexpected cosine expression")
        case .sine(let argument):
            if case .binary(.multiply, .number(let coefficient), .symbol(let symbol)) = argument, symbol == variable {
                let factor = Double(coefficient.numerator) / Double(coefficient.denominator)
                return .value(sin(factor * value))
            }
            return .unsupported("unexpected sine expression")
        case .number(let number):
            return .value(Double(number.numerator) / Double(number.denominator))
        default: return .unsupported("unexpected circle expression")
        }
    }

    let qualities: [(SamplingQuality, Double)] = [
        (.interactivePreview, 0.45), (.standard, 0.12), (.highQuality, 0.025),
    ]
    for (name, definition, angularFrequency) in definitions {
      for (quality, tolerance) in qualities {
        func makeConsumer() -> PlaneCurveSamplingConsumer {
            PlaneCurveSamplingConsumer(definition: definition, independentVariable: t, domain: domain,
                domainCondition: nil, quality: quality, evaluatorRevision: capability.revision)
        }
        for _ in 0..<10 { _ = try makeConsumer().sample(using: capability) }
        var sampler: [Double] = []
        var consumerTimes: [Double] = []
        var result: CurveSamplingResult?
        for _ in 0..<101 {
            let request = try makeConsumer().request()
            let start = ContinuousClock.now
            _ = try engine.sample(request, using: capability)
            sampler.append(seconds(start.duration(to: .now)))
        }
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try makeConsumer().sample(using: capability)
            consumerTimes.append(seconds(start.duration(to: .now)))
        }
        guard let result else { Issue.record("circle benchmark produced no result"); continue }
        let samples = result.segments.flatMap(\.samples)
        let exactError = result.segments.flatMap { segment in
            zip(segment.samples, segment.samples.dropFirst()).map { left, right in
                guard let leftParameter = left.parameter, let rightParameter = right.parameter else { return Double.infinity }
                let delta = abs(rightParameter - leftParameter) * angularFrequency
                return delta <= .pi ? 1 - cos(delta / 2) : Double.infinity
            }
        }.max() ?? 0
        let sortedSampler = sampler.sorted()
        let sortedConsumer = consumerTimes.sorted()
        print("CIRCLE_BENCH fixture=\(name) quality=\(quality.rawValue) sampler_median_ms=\(sortedSampler[50] * 1_000) sampler_p95_ms=\(sortedSampler[95] * 1_000) consumer_median_ms=\(sortedConsumer[50] * 1_000) consumer_p95_ms=\(sortedConsumer[95] * 1_000) evals=\(result.evaluationCount) points=\(samples.count) exact_sagitta_error=\(exactError) segments=\(result.segments.count) status=\(result.status)")
        print("CIRCLE_RAW fixture=\(name) quality=\(quality.rawValue) stage=sampler sample_ms=\(sampler.map { String($0 * 1_000) }.joined(separator: ","))")
        print("CIRCLE_RAW fixture=\(name) quality=\(quality.rawValue) stage=consumer sample_ms=\(consumerTimes.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(result.status == .completed)
        #expect(result.segments.count == 1)
        #expect(exactError.isFinite)
        #expect(exactError <= tolerance + 1e-10)
      }
    }
}

@Test func printsViewportCircleErrorAndScaleBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    let four = Expr.number(try ExactNumber(numerator: 4))
    let angle = Expr.binary(.multiply, four, .symbol(t))
    let definitions: [(String, CurveSamplingDefinition, Double)] = [
        ("parametric-circle-r4", .parametric(x: .cosine(angle), y: .sine(angle)), 4),
        ("polar-unit-circle", .polar(radius: .number(try ExactNumber(numerator: 1))), 1),
    ]
    let capability = SamplingEvaluationCapability(revision: 32, method: "analytic-circle-viewport") { expression, variable, value in
        switch expression {
        case .cosine(let argument):
            if case .binary(.multiply, .number(let coefficient), .symbol(let symbol)) = argument, symbol == variable {
                return .value(cos(Double(coefficient.numerator) / Double(coefficient.denominator) * value))
            }
            return .unsupported("unexpected cosine expression")
        case .sine(let argument):
            if case .binary(.multiply, .number(let coefficient), .symbol(let symbol)) = argument, symbol == variable {
                return .value(sin(Double(coefficient.numerator) / Double(coefficient.denominator) * value))
            }
            return .unsupported("unexpected sine expression")
        case .number(let number):
            return .value(Double(number.numerator) / Double(number.denominator))
        default: return .unsupported("unexpected circle expression")
        }
    }
    let qualities: [(SamplingQuality, Double)] = [
        (.interactivePreview, 1.5), (.standard, 0.6), (.highQuality, 0.2),
    ]
    let viewports: [(String, Double)] = [("compact-300", 300), ("large-1200", 1_200)]
    let engine = SamplingEngine()

    for (name, definition, angularFrequency) in definitions {
        for (viewportName, pixelWidth) in viewports {
            let axisRange = try SamplingDomain(lowerBound: -1.2, upperBound: 1.2)
            let viewport = try SamplingViewport(xRange: axisRange, yRange: axisRange,
                pixelWidth: pixelWidth, pixelHeight: pixelWidth)
            let pixelScale = pixelWidth / 2.4
            for (quality, tolerance) in qualities {
                func makeConsumer() -> PlaneCurveSamplingConsumer {
                    PlaneCurveSamplingConsumer(definition: definition, independentVariable: t,
                        domain: domain, domainCondition: nil, quality: quality,
                        evaluatorRevision: capability.revision, viewport: viewport)
                }
                for _ in 0..<10 { _ = try makeConsumer().sample(using: capability) }
                var sampler: [Double] = []
                var consumerTimes: [Double] = []
                var result: CurveSamplingResult?
                for _ in 0..<101 {
                    let request = try makeConsumer().request()
                    let start = ContinuousClock.now
                    _ = try engine.sample(request, using: capability)
                    sampler.append(seconds(start.duration(to: .now)))
                }
                for _ in 0..<101 {
                    let start = ContinuousClock.now
                    result = try makeConsumer().sample(using: capability)
                    consumerTimes.append(seconds(start.duration(to: .now)))
                }
                guard let result else { Issue.record("viewport circle benchmark produced no result"); continue }
                let exactPixelError = result.segments.flatMap { segment in
                    zip(segment.samples, segment.samples.dropFirst()).map { left, right in
                        guard let leftParameter = left.parameter, let rightParameter = right.parameter else { return Double.infinity }
                        let delta = abs(rightParameter - leftParameter) * angularFrequency
                        return delta <= .pi ? pixelScale * (1 - cos(delta / 2)) : Double.infinity
                    }
                }.max() ?? 0
                let points = result.segments.reduce(0) { $0 + $1.samples.count }
                let pixelRadius = pixelScale
                let theoreticalUniformCount = 1 + Int(ceil((2 * Double.pi * angularFrequency) /
                    (2 * acos(1 - tolerance / pixelRadius))))
                let sortedSampler = sampler.sorted()
                let sortedConsumer = consumerTimes.sorted()
                print("CIRCLE_SCREEN_BENCH fixture=\(name) viewport=\(viewportName) quality=\(quality.rawValue) sampler_median_ms=\(sortedSampler[50] * 1_000) sampler_p95_ms=\(sortedSampler[95] * 1_000) consumer_median_ms=\(sortedConsumer[50] * 1_000) consumer_p95_ms=\(sortedConsumer[95] * 1_000) evals=\(result.evaluationCount) points=\(points) exact_pixel_error=\(exactPixelError) uniform_N_sufficient=\(theoreticalUniformCount) status=\(result.status)")
                print("CIRCLE_SCREEN_RAW fixture=\(name) viewport=\(viewportName) quality=\(quality.rawValue) stage=sampler sample_ms=\(sampler.map { String($0 * 1_000) }.joined(separator: ","))")
                print("CIRCLE_SCREEN_RAW fixture=\(name) viewport=\(viewportName) quality=\(quality.rawValue) stage=consumer sample_ms=\(consumerTimes.map { String($0 * 1_000) }.joined(separator: ","))")
                #expect(result.status == .completed)
                #expect(result.segments.count == 1)
                #expect(exactPixelError.isFinite)
                #expect(exactPixelError <= tolerance + 1e-8)
            }
        }
    }
}

@Test func piecewiseBranchesStayDisconnectedBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let one = Expr.number(try ExactNumber(numerator: 1))
    let branches = [
        PiecewiseCurveBranch(definition: .explicit(.symbol(x)), independentVariable: x,
            domain: try SamplingDomain(lowerBound: -3, upperBound: -2), domainCondition: nil),
        PiecewiseCurveBranch(definition: .explicit(.binary(.add, .symbol(x), one)), independentVariable: x,
            domain: try SamplingDomain(lowerBound: 2, upperBound: 3), domainCondition: nil),
    ]
    let request = try PiecewiseCurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        branches: branches, quality: .standard)
    let engine = SamplingEngine()
    let capability = SamplingEvaluationCapability(revision: 1, method: "piecewise-affine") { expression, variable, value in
        if expression == .symbol(variable) { return .value(value) }
        if case .binary(.add, .symbol(let symbol), .number(let number)) = expression, symbol == variable {
            return .value(value + Double(number.numerator) / Double(number.denominator))
        }
        return .unsupported("unexpected branch expression")
    }
    for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
    var durations: [Double] = []
    var result: PiecewiseCurveSamplingResult?
    for _ in 0..<101 {
        let start = ContinuousClock.now
        result = try engine.sample(request, using: capability)
        durations.append(seconds(start.duration(to: .now)))
    }
    guard let result else { Issue.record("piecewise benchmark produced no result"); return }
    let sorted = durations.sorted()
    let points = result.segments.reduce(0) { $0 + $1.samples.count }
    print("PIECEWISE_BENCH sampler_median_ms=\(sorted[50] * 1_000) sampler_p95_ms=\(sorted[95] * 1_000) evals=\(result.evaluationCount) points=\(points) segments=\(result.segments.count) status=\(result.status)")
    print("PIECEWISE_RAW stage=sampler sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
    #expect(result.status == .completed)
    #expect(result.segments.count == 2)
    #expect(result.segments[0].samples.allSatisfy { $0.x < 0 })
    #expect(result.segments[1].samples.allSatisfy { $0.x > 0 })
}

@Test func printsPiecewiseUnequalComplexityBudgetBenchmark() throws {
    let (scope0, xDeclaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope0.symbol(for: xDeclaration)
    let (scope1, yDeclaration) = try scope0.addingDeclaration(named: "y")
    let y = try scope1.symbol(for: yDeclaration)
    let (scope2, zDeclaration) = try scope1.addingDeclaration(named: "z")
    let z = try scope2.symbol(for: zDeclaration)
    let four = Expr.number(try ExactNumber(numerator: 4))
    let quartic = Expr.binary(.power, .symbol(x), four)
    let branches = [
        PiecewiseCurveBranch(definition: .explicit(quartic), independentVariable: x,
            domain: try SamplingDomain(lowerBound: 0, upperBound: 4), domainCondition: nil),
        PiecewiseCurveBranch(definition: .explicit(.symbol(y)), independentVariable: y,
            domain: try SamplingDomain(lowerBound: 0, upperBound: 1), domainCondition: nil),
        PiecewiseCurveBranch(definition: .explicit(.symbol(z)), independentVariable: z,
            domain: try SamplingDomain(lowerBound: 2, upperBound: 3), domainCondition: nil),
    ]
    let maximumEvaluations = 480
    let request = try PiecewiseCurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000031")!, revision: 1),
        branches: branches,
        quality: .highQuality,
        budget: SamplingBudget(maximumSubdivisions: 2_000, maximumEvaluations: maximumEvaluations, maximumSubdivisionDepth: 12)
    )
    let capability = SamplingEvaluationCapability(revision: 1, method: "piecewise-unequal-complexity-analytic") { _, binding, value in
        binding == x ? .value(pow(value, 4)) : .value(value)
    }
    let engine = SamplingEngine()
    for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
    var durations: [Double] = []
    var result: PiecewiseCurveSamplingResult?
    for _ in 0..<101 {
        let start = ContinuousClock.now
        result = try engine.sample(request, using: capability)
        durations.append(seconds(start.duration(to: .now)))
    }
    guard let sampled = result else { Issue.record("unequal-complexity piecewise sample produced no result"); return }
    let sorted = durations.sorted()
    let branchEvaluations = sampled.branchResults.map(\.evaluationCount)
    let branchStatuses = sampled.branchResults.map { String(describing: $0.status) }
    let branchRefinements = sampled.branchResults.map(\.refinementCount)
    let totalPoints = sampled.segments.reduce(0) { $0 + $1.samples.count }
    let complexError = sampled.branchResults.first.map { maximumChordError($0.segments, function: "x^4", yScale: 1) } ?? .infinity
    let complexCoverage = sampled.branchResults.first.map { parameterCoverage($0.segments, domain: branches[0].domain) } ?? 0
    let unused = maximumEvaluations - sampled.evaluationCount
    print("PIECEWISE_UNEQUAL median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) calls=\(sampled.evaluationCount) unused_budget=\(unused) points=\(totalPoints) branch_calls=\(branchEvaluations) branch_refinements=\(branchRefinements) branch_status=\(branchStatuses) complex_error=\(complexError) complex_coverage=\(complexCoverage) segments=\(sampled.segments.count) status=\(sampled.status)")
    print("PIECEWISE_UNEQUAL_RAW sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
    let transferableQuarticBudget = maximumEvaluations - branchEvaluations[1] - branchEvaluations[2]
    let quarticOnlyRequest = try PiecewiseCurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000032")!, revision: 1),
        branches: [branches[0]],
        quality: .highQuality,
        budget: SamplingBudget(maximumSubdivisions: 2_000, maximumEvaluations: transferableQuarticBudget, maximumSubdivisionDepth: 12)
    )
    var quarticOnlyDurations: [Double] = []
    var quarticOnlyResult: PiecewiseCurveSamplingResult?
    for _ in 0..<101 {
        let start = ContinuousClock.now
        quarticOnlyResult = try engine.sample(quarticOnlyRequest, using: capability)
        quarticOnlyDurations.append(seconds(start.duration(to: .now)))
    }
    guard let quarticOnly = quarticOnlyResult else { Issue.record("quartic allocation bound produced no result"); return }
    let quarticOnlySorted = quarticOnlyDurations.sorted()
    let allocatedError = quarticOnly.branchResults.first.map { maximumChordError($0.segments, function: "x^4", yScale: 1) } ?? .infinity
    print("PIECEWISE_UNEQUAL_ALLOC_BOUND budget=\(transferableQuarticBudget) median_ms=\(quarticOnlySorted[50] * 1_000) p95_ms=\(quarticOnlySorted[95] * 1_000) calls=\(quarticOnly.evaluationCount) points=\(quarticOnly.segments.reduce(0) { $0 + $1.samples.count }) complex_error=\(allocatedError) status=\(quarticOnly.status)")
    print("PIECEWISE_UNEQUAL_ALLOC_BOUND_RAW sample_ms=\(quarticOnlyDurations.map { String($0 * 1_000) }.joined(separator: ","))")
    #expect(sampled.evaluationCount <= maximumEvaluations)
    #expect(sampled.branchResults.count == 3)
    #expect(sampled.segments.count >= 3)
    #expect(sampled.branchResults[1].segments.count == 1)
    #expect(sampled.branchResults[2].segments.count == 1)
    #expect(branchEvaluations[0] < 171)
    #expect(branchEvaluations[1...].elementsEqual([18, 18]))
    #expect(branchStatuses.allSatisfy { $0.contains("completed") })
    #expect(unused == maximumEvaluations - sampled.evaluationCount)
    #expect(complexCoverage == 1)
    #expect(complexError <= 0.025)
    #expect(sampled.status == .completed)
    #expect(quarticOnly.status == .completed)
    #expect(allocatedError <= 0.025)
    #expect(abs(complexError - allocatedError) < 1e-12)
    #expect(quarticOnly.evaluationCount <= transferableQuarticBudget)
    #expect(quarticOnly.evaluationCount < 171)
    #expect(sampled.segments.map(\.samples).allSatisfy { !$0.isEmpty })
}

@Test func printsPiecewiseNonlinearBranchOrderBenchmark() throws {
    let (scope0, xDeclaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope0.symbol(for: xDeclaration)
    let (scope1, yDeclaration) = try scope0.addingDeclaration(named: "y")
    let y = try scope1.symbol(for: yDeclaration)
    let (scope2, zDeclaration) = try scope1.addingDeclaration(named: "z")
    let z = try scope2.symbol(for: zDeclaration)
    let two = Expr.number(try ExactNumber(numerator: 2))
    let four = Expr.number(try ExactNumber(numerator: 4))
    let quartic = PiecewiseCurveBranch(definition: .explicit(.binary(.power, .symbol(x), four)), independentVariable: x,
        domain: try SamplingDomain(lowerBound: 0, upperBound: 4), domainCondition: nil)
    let quadratic = PiecewiseCurveBranch(definition: .explicit(.binary(.power, .symbol(y), two)), independentVariable: y,
        domain: try SamplingDomain(lowerBound: 0, upperBound: 4), domainCondition: nil)
    let identity = PiecewiseCurveBranch(definition: .explicit(.symbol(z)), independentVariable: z,
        domain: try SamplingDomain(lowerBound: 0, upperBound: 1), domainCondition: nil)
    let scenarios: [(String, [PiecewiseCurveBranch], [String])] = [
        ("quartic-quadratic-affine", [quartic, quadratic, identity], ["x^4", "x^2", "affine"]),
        ("quadratic-quartic-affine", [quadratic, quartic, identity], ["x^2", "x^4", "affine"]),
        ("affine-quartic-quadratic", [identity, quartic, quadratic], ["affine", "x^4", "x^2"]),
    ]
    let engine = SamplingEngine()
    var referenceOutcomes: [String: (calls: Int, status: String, error: Double, coverage: Double)]?
    let capability = SamplingEvaluationCapability(revision: 1, method: "piecewise-nonlinear-order-analytic") { _, binding, value in
        if binding == x { return .value(pow(value, 4)) }
        if binding == y { return .value(value * value) }
        return .value(value)
    }
    for (index, (name, branches, functions)) in scenarios.enumerated() {
        let request = try PiecewiseCurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", 40 + index))!, revision: 1),
            branches: branches,
            quality: .highQuality,
            budget: SamplingBudget(maximumSubdivisions: 3_000, maximumEvaluations: 260, maximumSubdivisionDepth: 12)
        )
        for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
        var durations: [Double] = []
        var result: PiecewiseCurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("nonlinear-order sample missing: \(name)"); continue }
        let sorted = durations.sorted()
        let errors = zip(functions, sampled.branchResults).map { function, branch in
            function == "affine" ? 0 : maximumChordError(branch.segments, function: function, yScale: 1)
        }
        let coverage = zip(branches, sampled.branchResults).map { parameterCoverage($1.segments, domain: $0.domain) }
        let calls = sampled.branchResults.map(\.evaluationCount)
        let outcomes: [String: (calls: Int, status: String, error: Double, coverage: Double)] = Dictionary(uniqueKeysWithValues: zip(functions.indices, functions).map { index, function in
            (function, (calls[index], String(describing: sampled.branchResults[index].status), errors[index], coverage[index]))
        })
        print("PIECEWISE_ORDER name=\(name) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) calls=\(sampled.evaluationCount) branch_calls=\(calls) errors=\(errors) coverage=\(coverage) status=\(sampled.status)")
        print("PIECEWISE_ORDER_RAW name=\(name) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(sampled.branchResults.count == branches.count)
        #expect(sampled.evaluationCount <= 260)
        #expect(sampled.status == .completed)
        #expect(coverage.allSatisfy { $0 == 1 })
        #expect(zip(functions, errors).allSatisfy { pair in pair.0 == "affine" || pair.1 <= 0.025 })
        if let referenceOutcomes {
            for function in functions {
                guard let reference = referenceOutcomes[function], let current = outcomes[function] else {
                    Issue.record("missing branch outcome for \(function)")
                    continue
                }
                #expect(current.calls == reference.calls)
                #expect(current.status == reference.status)
                #expect(abs(current.error - reference.error) < 1e-10)
                #expect(abs(current.coverage - reference.coverage) < 1e-10)
            }
        } else {
            referenceOutcomes = outcomes
        }
        #expect(sampled.segments.count >= branches.count)
        #expect(sampled.branchResults.allSatisfy { !$0.segments.isEmpty })
        #expect(sampled.segments.map(\.samples).allSatisfy { !$0.isEmpty })
    }
}

@Test func printsConditionedNestedExpressionBranchOrderBenchmark() throws {
    let (scope0, aDeclaration) = try SymbolScope().addingDeclaration(named: "a")
    let a = try scope0.symbol(for: aDeclaration)
    let (scope1, bDeclaration) = try scope0.addingDeclaration(named: "b")
    let b = try scope1.symbol(for: bDeclaration)
    let (scope2, cDeclaration) = try scope1.addingDeclaration(named: "c")
    let c = try scope2.symbol(for: cDeclaration)
    func number(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func power(_ base: Expr, _ exponent: Int64) throws -> Expr { .binary(.power, base, try number(exponent)) }
    func divide(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.divide, lhs, rhs) }
    let aExpr = Expr.sine(multiply(try number(10), Expr.sine(multiply(try number(8), .symbol(a)))))
    let bExpr = Expr.sine(divide(try number(1), add(.symbol(b), try number(5, 100))))
    let cExpr = Expr.sine(try power(.symbol(c), 3))
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let branches = [
        PiecewiseCurveBranch(definition: .explicit(aExpr), independentVariable: a, domain: domain,
            domainCondition: .comparison(.greaterThanOrEqual, .symbol(a), try number(-1, 10))),
        PiecewiseCurveBranch(definition: .explicit(bExpr), independentVariable: b, domain: domain,
            domainCondition: .comparison(.greaterThanOrEqual, .symbol(b), try number(-1, 10))),
        PiecewiseCurveBranch(definition: .explicit(cExpr), independentVariable: c, domain: domain,
            domainCondition: .comparison(.greaterThanOrEqual, .symbol(c), try number(-1, 10))),
    ]
    let fixtures: [(String, (Double) -> Double)] = [
        ("nested-wave", { sin(10 * sin(8 * $0)) }),
        ("nested-reciprocal-wave", { sin(1 / ($0 + 0.05)) }),
        ("nested-cubic-wave", { sin(pow($0, 3)) }),
    ]
    let orders: [(String, [Int])] = [
        ("wave-reciprocal-cubic", [0, 1, 2]),
        ("cubic-reciprocal-wave", [2, 1, 0]),
        ("reciprocal-wave-cubic", [1, 0, 2]),
        ("cubic-wave-reciprocal", [2, 0, 1]),
        ("wave-cubic-reciprocal", [0, 2, 1]),
        ("reciprocal-cubic-wave", [1, 2, 0]),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 91)
    let capability = adapter.capability
    let engine = SamplingEngine()
    var referenceOutcomes: [String: (calls: Int, status: String, coverage: Double, error: Double, points: Int)]?
    for (orderName, order) in orders {
        let request = try PiecewiseCurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
            branches: order.map { branches[$0] }, quality: .highQuality,
            budget: SamplingBudget(maximumSubdivisions: 3_000, maximumEvaluations: 210, maximumSubdivisionDepth: 12)
        )
        for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
        var durations: [Double] = []
        var result: PiecewiseCurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("nested branch-order sample missing: \(orderName)"); continue }
        let sorted = durations.sorted()
        let outcomes = zip(order, sampled.branchResults).map { index, branch in
            (name: fixtures[index].0, calls: branch.evaluationCount, status: String(describing: branch.status),
             budget: branch.basis.request.budget.maximumEvaluations,
             coverage: parameterCoverage(branch.segments, domain: domain),
             error: denseCoveredPolylineResidual(branch.segments, domain: domain, function: fixtures[index].1),
             points: branch.segments.reduce(0) { $0 + $1.samples.count })
        }
        print("CONDITIONED_NESTED_BRANCH_ORDER order=\(orderName) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) calls=\(sampled.evaluationCount) branch_budgets=\(sampled.branchResults.map { $0.basis.request.budget.maximumEvaluations }) branches=\(outcomes) aggregate_status=\(sampled.status)")
        print("CONDITIONED_NESTED_BRANCH_ORDER_RAW order=\(orderName) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(sampled.evaluationCount == 210)
        #expect(sampled.branchResults.count == 3)
        #expect(outcomes.allSatisfy { $0.coverage >= 0.99 })
        let mapped = Dictionary(uniqueKeysWithValues: outcomes.map {
            ($0.name, (calls: $0.calls, status: $0.status, coverage: $0.coverage, error: $0.error, points: $0.points))
        })
        if let referenceOutcomes {
            for (name, current) in mapped {
                guard let reference = referenceOutcomes[name] else { Issue.record("missing branch result for \(name)"); continue }
                #expect(current.calls == reference.calls)
                #expect(current.status == reference.status)
                #expect(current.coverage == reference.coverage)
                #expect(abs(current.error - reference.error) < 1e-12)
                #expect(current.points == reference.points)
            }
        } else {
            referenceOutcomes = mapped
        }
    }
}

@Test func printsNestedSingleBranchBudgetFrontiers() throws {
    let (scope0, aDeclaration) = try SymbolScope().addingDeclaration(named: "a")
    let a = try scope0.symbol(for: aDeclaration)
    let (scope1, bDeclaration) = try scope0.addingDeclaration(named: "b")
    let b = try scope1.symbol(for: bDeclaration)
    let (scope2, cDeclaration) = try scope1.addingDeclaration(named: "c")
    let c = try scope2.symbol(for: cDeclaration)
    func number(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    let lowerThreshold = try number(-1, 10)
    let alwaysActive: (Symbol) -> Condition = { .comparison(.greaterThanOrEqual, .symbol($0), lowerThreshold) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func divide(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.divide, lhs, rhs) }
    func power(_ base: Expr, _ exponent: Int64) throws -> Expr { .binary(.power, base, try number(exponent)) }
    let wave = Expr.sine(multiply(try number(10), Expr.sine(multiply(try number(8), .symbol(a)))))
    let reciprocal = Expr.sine(divide(try number(1), add(.symbol(b), try number(5, 100))))
    let cubic = Expr.sine(try power(.symbol(c), 3))
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let fixtures: [(String, Symbol, Expr, Condition, (Double) -> Double)] = [
        ("nested-wave", a, wave, alwaysActive(a), { sin(10 * sin(8 * $0)) }),
        ("nested-reciprocal-wave", b, reciprocal, alwaysActive(b), { sin(1 / ($0 + 0.05)) }),
        ("nested-cubic-wave", c, cubic, alwaysActive(c), { sin(pow($0, 3)) }),
    ]
    let caps = [34, 50, 66, 70, 82, 88, 98, 130, 194, 258, 386]
    let engine = SamplingEngine()
    let capability = SamplingEvaluationCapability(
        revision: 91,
        method: "nested-branch-frontier",
        evaluate: { _, binding, value in
            if binding == a { return .value(sin(10 * sin(8 * value))) }
            if binding == b { return .value(sin(1 / (value + 0.05))) }
            return .value(sin(pow(value, 3)))
        },
        evaluateCondition: { _, _, _ in .satisfied(.binary64PointObservation(method: "nested-branch-frontier")) }
    )
    for (name, variable, expression, condition, oracle) in fixtures {
        for cap in caps {
            let request = try CurveSamplingRequest(
                sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(cap)),
                definition: .explicit(expression), independentVariable: variable, domain: domain,
                domainCondition: condition, quality: .highQuality,
                budget: SamplingBudget(maximumSubdivisions: 3_000, maximumEvaluations: cap, maximumSubdivisionDepth: 12)
            )
            for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("nested frontier sample missing: \(name) cap=\(cap)"); continue }
            let sorted = durations.sorted()
            let coverage = parameterCoverage(sampled.segments, domain: domain)
            let error = denseCoveredPolylineResidual(sampled.segments, domain: domain, function: oracle)
            print("NESTED_SINGLE_FRONTIER fixture=\(name) cap=\(cap) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) calls=\(sampled.evaluationCount) points=\(sampled.segments.reduce(0) { $0 + $1.samples.count }) refinements=\(sampled.refinementCount) error=\(error) coverage=\(coverage) status=\(sampled.status)")
            print("NESTED_SINGLE_FRONTIER_RAW fixture=\(name) cap=\(cap) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(sampled.evaluationCount <= cap)
            #expect(coverage >= 0 && coverage <= 1)
            #expect(error.isFinite || error == .infinity)
        }
    }
}

@Test func printsNestedJointBudgetAllocationFrontier() throws {
    let (scope0, aDeclaration) = try SymbolScope().addingDeclaration(named: "a")
    let a = try scope0.symbol(for: aDeclaration)
    let (scope1, bDeclaration) = try scope0.addingDeclaration(named: "b")
    let b = try scope1.symbol(for: bDeclaration)
    let (scope2, cDeclaration) = try scope1.addingDeclaration(named: "c")
    let c = try scope2.symbol(for: cDeclaration)
    func number(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func divide(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.divide, lhs, rhs) }
    func power(_ base: Expr, _ exponent: Int64) throws -> Expr { .binary(.power, base, try number(exponent)) }
    let threshold = try number(-1, 10)
    func condition(_ variable: Symbol) -> Condition { .comparison(.greaterThanOrEqual, .symbol(variable), threshold) }
    let wave = Expr.sine(multiply(try number(10), Expr.sine(multiply(try number(8), .symbol(a)))))
    let reciprocal = Expr.sine(divide(try number(1), add(.symbol(b), try number(5, 100))))
    let cubic = Expr.sine(try power(.symbol(c), 3))
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let caps = Array(stride(from: 34, through: 142, by: 4)) + [88, 194]
    let capability = SamplingEvaluationCapability(
        revision: 92,
        method: "nested-joint-budget-frontier",
        evaluate: { _, binding, value in
            if binding == a { return .value(sin(10 * sin(8 * value))) }
            if binding == b { return .value(sin(1 / (value + 0.05))) }
            return .value(sin(pow(value, 3)))
        },
        evaluateCondition: { _, _, _ in .satisfied(.binary64PointObservation(method: "nested-joint-budget-frontier")) }
    )
    let engine = SamplingEngine()
    var frontier: [String: [Int: (calls: Int, error: Double, status: String)]] = [:]
    for (name, variable, expression, oracle) in [
        ("wave", a, wave, { (x: Double) in sin(10 * sin(8 * x)) }),
        ("reciprocal", b, reciprocal, { (x: Double) in sin(1 / (x + 0.05)) }),
    ] {
        for cap in caps {
            let request = try CurveSamplingRequest(
                sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(cap)),
                definition: .explicit(expression), independentVariable: variable, domain: domain,
                domainCondition: condition(variable), quality: .highQuality,
                budget: SamplingBudget(maximumSubdivisions: 3_000, maximumEvaluations: cap, maximumSubdivisionDepth: 12)
            )
            for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("joint frontier sample missing: \(name) cap=\(cap)"); continue }
            let sorted = durations.sorted()
            let error = denseCoveredPolylineResidual(sampled.segments, domain: domain, function: oracle)
            let coverage = parameterCoverage(sampled.segments, domain: domain)
            print("NESTED_JOINT_FRONTIER branch=\(name) cap=\(cap) calls=\(sampled.evaluationCount) points=\(sampled.segments.reduce(0) { $0 + $1.samples.count }) estimated_deviation=\(sampled.maximumObservedMidpointDeviation ?? .infinity) error=\(error) coverage=\(coverage) status=\(sampled.status) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000)")
            print("NESTED_JOINT_FRONTIER_RAW branch=\(name) cap=\(cap) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(sampled.evaluationCount <= cap)
            #expect(abs(coverage - 1) < 1e-12)
            #expect(error.isFinite)
            frontier[name, default: [:]][cap] = (sampled.evaluationCount, error, String(describing: sampled.status))
        }
    }
    let cubicRequest = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 34),
        definition: .explicit(cubic), independentVariable: c, domain: domain,
        domainCondition: condition(c), quality: .highQuality,
        budget: SamplingBudget(maximumSubdivisions: 3_000, maximumEvaluations: 34, maximumSubdivisionDepth: 12)
    )
    let cubicResult = try engine.sample(cubicRequest, using: capability)
    let cubicError = denseCoveredPolylineResidual(cubicResult.segments, domain: domain, function: { sin(pow($0, 3)) })
    let cubicCalls = cubicResult.evaluationCount
    var bestMaximum: (error: Double, sumError: Double, waveCap: Int, reciprocalCap: Int, calls: Int)?
    var bestSum: (error: Double, waveCap: Int, reciprocalCap: Int, calls: Int)?
    for waveCap in caps {
        for reciprocalCap in caps where waveCap + reciprocalCap + 34 <= 210 {
            guard let wavePoint = frontier["wave"]?[waveCap],
                  let reciprocalPoint = frontier["reciprocal"]?[reciprocalCap] else { continue }
            let calls = wavePoint.calls + reciprocalPoint.calls + cubicCalls
            guard calls <= 210 else { continue }
            let maximumError = max(max(wavePoint.error, reciprocalPoint.error), cubicError)
            let sumError = wavePoint.error + reciprocalPoint.error + cubicError
            if bestMaximum == nil
                || maximumError < bestMaximum!.error
                || (maximumError == bestMaximum!.error && sumError < bestMaximum!.sumError)
                || (maximumError == bestMaximum!.error && sumError == bestMaximum!.sumError && calls > bestMaximum!.calls) {
                bestMaximum = (maximumError, sumError, waveCap, reciprocalCap, calls)
            }
            if bestSum == nil || sumError < bestSum!.error {
                bestSum = (sumError, waveCap, reciprocalCap, calls)
            }
        }
    }
    guard let bestMaximum, let bestSum,
          let currentWave = frontier["wave"]?[88],
          let currentReciprocal = frontier["reciprocal"]?[88] else {
        Issue.record("joint budget frontier did not include an allocation")
        return
    }
    let currentMaximum = max(max(currentWave.error, currentReciprocal.error), cubicError)
    let currentSum = currentWave.error + currentReciprocal.error + cubicError
    print("NESTED_JOINT_ALLOCATION current_caps=88/88/34 calls=\(currentWave.calls + currentReciprocal.calls + cubicCalls) max_error=\(currentMaximum) sum_error=\(currentSum)")
    print("NESTED_JOINT_ALLOCATION best_max caps=\(bestMaximum.waveCap)/\(bestMaximum.reciprocalCap)/34 calls=\(bestMaximum.calls) max_error=\(bestMaximum.error) sum_error=\(bestMaximum.sumError)")
    print("NESTED_JOINT_ALLOCATION best_sum caps=\(bestSum.waveCap)/\(bestSum.reciprocalCap)/34 calls=\(bestSum.calls) sum_error=\(bestSum.error)")

    func requests(_ caps: [Int]) throws -> [CurveSamplingRequest] {
        try [
            CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(caps[0])),
                definition: .explicit(wave), independentVariable: a, domain: domain, domainCondition: condition(a),
                quality: .highQuality, budget: SamplingBudget(maximumSubdivisions: 3_000, maximumEvaluations: caps[0], maximumSubdivisionDepth: 12)),
            CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(caps[1])),
                definition: .explicit(reciprocal), independentVariable: b, domain: domain, domainCondition: condition(b),
                quality: .highQuality, budget: SamplingBudget(maximumSubdivisions: 3_000, maximumEvaluations: caps[1], maximumSubdivisionDepth: 12)),
            CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(caps[2])),
                definition: .explicit(cubic), independentVariable: c, domain: domain, domainCondition: condition(c),
                quality: .highQuality, budget: SamplingBudget(maximumSubdivisions: 3_000, maximumEvaluations: caps[2], maximumSubdivisionDepth: 12)),
        ]
    }
    for (variant, caps) in [("current", [88, 88, 34]), ("frontier-optimal", [106, 70, 34])] {
        let branchRequests = try requests(caps)
        func run() -> [CurveSamplingResult] { branchRequests.map { try engine.sample($0, using: capability) } }
        for _ in 0..<10 { _ = run() }
        var durations: [Double] = []
        var result: [CurveSamplingResult] = []
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = run()
            durations.append(seconds(start.duration(to: .now)))
        }
        let sorted = durations.sorted()
        let calls = result.reduce(0) { $0 + $1.evaluationCount }
        let errors = [
            denseCoveredPolylineResidual(result[0].segments, domain: domain, function: { sin(10 * sin(8 * $0)) }),
            denseCoveredPolylineResidual(result[1].segments, domain: domain, function: { sin(1 / ($0 + 0.05)) }),
            denseCoveredPolylineResidual(result[2].segments, domain: domain, function: { sin(pow($0, 3)) }),
        ]
        print("NESTED_JOINT_RUN variant=\(variant) caps=\(caps) calls=\(calls) errors=\(errors) coverage=\(result.map { parameterCoverage($0.segments, domain: domain) }) status=\(result.map { String(describing: $0.status) }) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000)")
        print("NESTED_JOINT_RUN_RAW variant=\(variant) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(calls == 210)
        #expect(result.allSatisfy { $0.segments.count == 1 })
    }
}

@Test func printsUnrankedWrappedConditionPiecewiseOrderBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func number(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func divide(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.divide, lhs, rhs) }
    let variable = Expr.symbol(x)
    let zero = try number(0)
    // This is true on [0,1], but outward dependency around x+0 straddles zero,
    // so the interval condition proof intentionally leaves its work rank unknown.
    let wrappedTrueCondition = Condition.comparison(.greaterThanOrEqual, add(variable, zero), zero)
    let nestedWave = Expr.sine(multiply(try number(10), Expr.sine(multiply(try number(8), variable))))
    let reciprocalWave = Expr.sine(divide(try number(1), add(variable, try number(1, 20))))
    let cubicWave = Expr.sine(.binary(.power, variable, try number(3)))
    let fixtures: [(String, Expr, (Double) -> Double)] = [
        ("nested-wave", nestedWave, { sin(10 * sin(8 * $0)) }),
        ("reciprocal-wave", reciprocalWave, { sin(1 / ($0 + 0.05)) }),
        ("cubic-wave", cubicWave, { sin(pow($0, 3)) }),
    ]
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let permutations: [(String, [Int])] = [
        ("wave-reciprocal-cubic", [0, 1, 2]),
        ("cubic-reciprocal-wave", [2, 1, 0]),
        ("reciprocal-wave-cubic", [1, 0, 2]),
        ("cubic-wave-reciprocal", [2, 0, 1]),
        ("wave-cubic-reciprocal", [0, 2, 1]),
        ("reciprocal-cubic-wave", [1, 2, 0]),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 101)
    let engine = SamplingEngine()
    var referenceOutcomes: [String: (calls: Int, error: Double, coverage: Double, status: String)]?
    for (name, order) in permutations {
        let request = try PiecewiseCurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
            branches: order.map { index in
                PiecewiseCurveBranch(definition: .explicit(fixtures[index].1), independentVariable: x,
                    domain: domain, domainCondition: wrappedTrueCondition)
            },
            quality: .highQuality,
            budget: SamplingBudget(maximumSubdivisions: 3_000, maximumEvaluations: 210,
                maximumSubdivisionDepth: 12)
        )
        for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
        var durations: [Double] = []
        var result: PiecewiseCurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: adapter.capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("unranked wrapped-condition sample missing: \(name)"); continue }
        let sorted = durations.sorted()
        let outcomes = zip(order, sampled.branchResults).map { index, branch in
            (name: fixtures[index].0, calls: branch.evaluationCount,
             error: denseCoveredPolylineResidual(branch.segments, domain: domain, function: fixtures[index].2),
             coverage: parameterCoverage(branch.segments, domain: domain),
             status: String(describing: branch.status))
        }
        let unused = 210 - sampled.evaluationCount
        print("UNRANKED_WRAPPED_PIECEWISE order=\(name) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) calls=\(sampled.evaluationCount) unused=\(unused) branches=\(outcomes) status=\(sampled.status)")
        print("UNRANKED_WRAPPED_PIECEWISE_RAW order=\(name) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        let mapped = Dictionary(uniqueKeysWithValues: outcomes.map {
            ($0.name, (calls: $0.calls, error: $0.error, coverage: $0.coverage, status: $0.status))
        })
        if let referenceOutcomes {
            for (branch, current) in mapped {
                guard let reference = referenceOutcomes[branch] else { Issue.record("missing outcome for \(branch)"); continue }
                #expect(current.calls == reference.calls)
                #expect(current.error == reference.error)
                #expect(current.coverage == reference.coverage)
                #expect(current.status == reference.status)
            }
        } else {
            referenceOutcomes = mapped
        }
        #expect(sampled.branchResults.count == 3)
        #expect(sampled.evaluationCount == 210)
        #expect(unused == 0)
        #expect(outcomes.allSatisfy { $0.coverage >= 0.99 && $0.error.isFinite })
    }
}

@Test func printsAffineConditionedNestedBranchOrderBenchmark() throws {
    let (scope0, aDeclaration) = try SymbolScope().addingDeclaration(named: "a")
    let a = try scope0.symbol(for: aDeclaration)
    let (scope1, bDeclaration) = try scope0.addingDeclaration(named: "b")
    let b = try scope1.symbol(for: bDeclaration)
    let (scope2, cDeclaration) = try scope1.addingDeclaration(named: "c")
    let c = try scope2.symbol(for: cDeclaration)
    func number(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func divide(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.divide, lhs, rhs) }
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    func condition(_ variable: Symbol) throws -> Condition {
        .comparison(.greaterThanOrEqual, add(.symbol(variable), try number(0)), try number(-1, 10))
    }
    let branches = [
        PiecewiseCurveBranch(definition: .explicit(.sine(multiply(try number(10), .sine(multiply(try number(8), .symbol(a)))))),
            independentVariable: a, domain: domain, domainCondition: try condition(a)),
        PiecewiseCurveBranch(definition: .explicit(.sine(divide(try number(1), add(.symbol(b), try number(5, 100))))),
            independentVariable: b, domain: domain, domainCondition: try condition(b)),
        PiecewiseCurveBranch(definition: .explicit(.sine(.binary(.power, .symbol(c), try number(3)))),
            independentVariable: c, domain: domain, domainCondition: try condition(c)),
    ]
    let fixtures: [(String, (Double) -> Double)] = [
        ("nested-wave", { sin(10 * sin(8 * $0)) }),
        ("nested-reciprocal-wave", { sin(1 / ($0 + 0.05)) }),
        ("nested-cubic-wave", { sin(pow($0, 3)) }),
    ]
    let orders: [(String, [Int])] = [
        ("wave-reciprocal-cubic", [0, 1, 2]),
        ("cubic-reciprocal-wave", [2, 1, 0]),
        ("reciprocal-wave-cubic", [1, 0, 2]),
        ("cubic-wave-reciprocal", [2, 0, 1]),
        ("wave-cubic-reciprocal", [0, 2, 1]),
        ("reciprocal-cubic-wave", [1, 2, 0]),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 94)
    let engine = SamplingEngine()
    var referenceOutcomes: [String: (calls: Int, status: String, error: Double, coverage: Double)]?
    for (orderName, order) in orders {
        let request = try PiecewiseCurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
            branches: try order.map { index in
                let original = branches[index]
                return PiecewiseCurveBranch(
                    definition: original.definition,
                    independentVariable: original.independentVariable,
                    domain: original.domain,
                    domainCondition: try condition(original.independentVariable)
                )
            },
            quality: .highQuality,
            budget: SamplingBudget(maximumSubdivisions: 3_000, maximumEvaluations: 210, maximumSubdivisionDepth: 12)
        )
        for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
        var durations: [Double] = []
        var result: PiecewiseCurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: adapter.capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("affine-conditioned branch sample missing: \(orderName)"); continue }
        let sorted = durations.sorted()
        let outcomes = zip(order, sampled.branchResults).map { index, branch in
            (name: fixtures[index].0, calls: branch.evaluationCount, status: String(describing: branch.status),
             error: denseCoveredPolylineResidual(branch.segments, domain: domain, function: fixtures[index].1),
             coverage: parameterCoverage(branch.segments, domain: domain))
        }
        print("AFFINE_CONDITIONED_NESTED_BRANCH_ORDER order=\(orderName) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) calls=\(sampled.evaluationCount) branch_calls=\(outcomes.map { $0.calls }) branches=\(outcomes) status=\(sampled.status)")
        print("AFFINE_CONDITIONED_NESTED_BRANCH_ORDER_RAW order=\(orderName) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(sampled.evaluationCount == 210)
        #expect(sampled.branchResults.count == 3)
        #expect(outcomes.allSatisfy { $0.coverage >= 0 && $0.coverage <= 1 && $0.error.isFinite })
        let mapped = Dictionary(uniqueKeysWithValues: outcomes.map {
            ($0.name, (calls: $0.calls, status: $0.status, error: $0.error, coverage: $0.coverage))
        })
        if let referenceOutcomes {
            for (name, current) in mapped {
                guard let reference = referenceOutcomes[name] else { Issue.record("missing affine-conditioned result for \(name)"); continue }
                #expect(current.calls == reference.calls)
                #expect(current.status == reference.status)
                #expect(abs(current.error - reference.error) < 1e-12)
                #expect(current.coverage == reference.coverage)
            }
        } else {
            referenceOutcomes = mapped
        }
    }
}

@Test func printsConditionedNestedBranchBudgetFrontiers() throws {
    let (scope0, aDeclaration) = try SymbolScope().addingDeclaration(named: "a")
    let a = try scope0.symbol(for: aDeclaration)
    let (scope1, bDeclaration) = try scope0.addingDeclaration(named: "b")
    let b = try scope1.symbol(for: bDeclaration)
    let (scope2, cDeclaration) = try scope1.addingDeclaration(named: "c")
    let c = try scope2.symbol(for: cDeclaration)
    let (scope3, dDeclaration) = try scope2.addingDeclaration(named: "d")
    let d = try scope3.symbol(for: dDeclaration)
    let (scope4, eDeclaration) = try scope3.addingDeclaration(named: "e")
    let e = try scope4.symbol(for: eDeclaration)
    let (scope5, fDeclaration) = try scope4.addingDeclaration(named: "f")
    let f = try scope5.symbol(for: fDeclaration)
    let (scope6, gDeclaration) = try scope5.addingDeclaration(named: "g")
    let g = try scope6.symbol(for: gDeclaration)
    func number(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let condition: (Symbol) throws -> Condition = { variable in
        .comparison(.greaterThanOrEqual, .symbol(variable), try number(0))
    }
    let fixtures: [(String, Symbol, Expr, (Double) -> Double)] = [
        ("nested-wave", a,
         .sine(.binary(.multiply, try number(10), .sine(.binary(.multiply, try number(8), .symbol(a))))),
         { sin(10 * sin(8 * $0)) }),
        ("nested-reciprocal-wave", b,
         .sine(.binary(.divide, try number(1), .binary(.add, .symbol(b), try number(5, 100)))),
         { sin(1 / ($0 + 0.05)) }),
        ("nested-cubic-wave", c,
         .sine(.binary(.power, .symbol(c), try number(3))),
         { sin(pow($0, 3)) }),
        ("three-level-modulated-wave", d,
         .cosine(.binary(.multiply, try number(12),
             .sine(.binary(.multiply, try number(7),
                 .sine(.binary(.multiply, try number(5), .symbol(d))))))),
         { cos(12 * sin(7 * sin(5 * $0))) }),
        ("nested-rational-wave", e,
         .sine(.binary(.divide, try number(1),
             .binary(.add, try number(8, 100),
                 .binary(.multiply,
                     .sine(.binary(.multiply, try number(6), .symbol(e))),
                     .sine(.binary(.multiply, try number(6), .symbol(e))))))),
         { sin(1 / (0.08 + pow(sin(6 * $0), 2))) }),
        ("nested-sqrt-modulated-wave", f,
         .sine(.unary(.squareRoot, .binary(.add, try number(1),
             .sine(.binary(.multiply, try number(9), .symbol(f)))))),
         { sin(sqrt(1 + sin(9 * $0))) }),
        ("nested-phase-rational-wave", g,
         .sine(.binary(.divide, try number(1), .binary(.add, try number(1, 10),
             .binary(.multiply,
                 .sine(.sine(.binary(.multiply, try number(11), .symbol(g)))),
                 .sine(.sine(.binary(.multiply, try number(11), .symbol(g)))))))),
         { sin(1 / (0.1 + pow(sin(sin(11 * $0)), 2))) }),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 92)
    let engine = SamplingEngine()
    for (name, variable, expression, reference) in fixtures {
        let branchCondition = try condition(variable)
        for budget in [40, 50, 60, 70, 80, 100, 120, 150, 200, 300, 500, 800, 1_200, 2_000, 4_000, 8_000] {
            let request = try CurveSamplingRequest(
                sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(budget)),
                definition: .explicit(expression),
                independentVariable: variable,
                domain: domain,
                domainCondition: branchCondition,
                quality: .highQuality,
                budget: SamplingBudget(maximumSubdivisions: 2_000, maximumEvaluations: budget, maximumSubdivisionDepth: 12)
            )
            for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
            var durations: [Double] = []
            var result: CurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: adapter.capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("branch frontier produced no result: \(name)/\(budget)"); continue }
            let sorted = durations.sorted()
            let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
            let error = denseCoveredPolylineResidual(sampled.segments, domain: domain, function: reference)
            let coverage = parameterCoverage(sampled.segments, domain: domain)
            print("NESTED_BRANCH_FRONTIER branch=\(name) budget=\(budget) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) covered_domain_error=\(error) parameter_span_coverage=\(coverage) status=\(sampled.status)")
            print("NESTED_BRANCH_FRONTIER_RAW branch=\(name) budget=\(budget) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(sampled.evaluationCount <= budget)
            #expect(error.isFinite)
            #expect(coverage >= 0 && coverage <= 1)
        }
    }
}

@Test func comparesNestedCurveWithAndWithoutProvenTrueCondition() throws {
    let (scope0, dDeclaration) = try SymbolScope().addingDeclaration(named: "d")
    let d = try scope0.symbol(for: dDeclaration)
    let (scope1, eDeclaration) = try scope0.addingDeclaration(named: "e")
    let e = try scope1.symbol(for: eDeclaration)
    func number(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: value, denominator: denominator))
    }
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let fixtures: [(String, Symbol, Expr, (Double) -> Double)] = [
        ("three-level-modulated-wave", d,
         .cosine(.binary(.multiply, try number(12),
             .sine(.binary(.multiply, try number(7),
                 .sine(.binary(.multiply, try number(5), .symbol(d))))))),
         { cos(12 * sin(7 * sin(5 * $0))) }),
        ("nested-rational-wave", e,
         .sine(.binary(.divide, try number(1),
             .binary(.add, try number(8, 100),
                 .binary(.multiply,
                     .sine(.binary(.multiply, try number(6), .symbol(e))),
                     .sine(.binary(.multiply, try number(6), .symbol(e))))))),
         { sin(1 / (0.08 + pow(sin(6 * $0), 2))) }),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 93)
    let engine = SamplingEngine()
    for (fixtureIndex, fixture) in fixtures.enumerated() {
        let condition = Condition.comparison(.greaterThanOrEqual, .symbol(fixture.1), try number(0))
        for (budgetIndex, budget) in [1_000, 2_000, 4_000, 8_000, 16_000, 20_000].enumerated() {
            for conditionCase in [false, true] {
                let request = try CurveSamplingRequest(
                    sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(fixtureIndex * 8 + budgetIndex * 2 + (conditionCase ? 1 : 0))),
                    definition: .explicit(fixture.2),
                    independentVariable: fixture.1,
                    domain: domain,
                    domainCondition: conditionCase ? condition : nil,
                    quality: .highQuality,
                    budget: SamplingBudget(maximumSubdivisions: 25_000, maximumEvaluations: budget, maximumSubdivisionDepth: 16)
                )
                for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
                var durations: [Double] = []
                var result: CurveSamplingResult?
                for _ in 0..<101 {
                    let start = ContinuousClock.now
                    result = try engine.sample(request, using: adapter.capability)
                    durations.append(seconds(start.duration(to: .now)))
                }
                guard let sampled = result else { Issue.record("condition comparison produced no result: \(fixture.0)"); continue }
                let sorted = durations.sorted()
                let error = denseCoveredPolylineResidual(sampled.segments, domain: domain, function: fixture.3)
                let coverage = parameterCoverage(sampled.segments, domain: domain)
                let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
                print("PROVEN_TRUE_CONDITION_COMPARISON fixture=\(fixture.0) has_condition=\(conditionCase) budget=\(budget) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) covered_domain_error=\(error) parameter_span_coverage=\(coverage) status=\(sampled.status)")
                print("PROVEN_TRUE_CONDITION_COMPARISON_RAW fixture=\(fixture.0) has_condition=\(conditionCase) budget=\(budget) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
                #expect(sampled.evaluationCount <= budget)
                #expect(error.isFinite)
                #expect(coverage >= 0 && coverage <= 1)
                if budget >= 2_000 {
                    #expect(error <= 0.025)
                    #expect(coverage >= 0.99)
                }
                if fixture.0 == "nested-rational-wave" && budget >= 20_000 {
                    #expect(sampled.status == .completed)
                }
            }
        }
    }
}

@Test func printsTrivialLinearImageBenchmark() throws {
    let (scope, xDeclaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: xDeclaration)
    let (parametricScope, tDeclaration) = try scope.addingDeclaration(named: "t")
    let t = try parametricScope.symbol(for: tDeclaration)
    let fixtures: [(String, CurveSamplingDefinition, Symbol)] = [
        ("explicit-identity", .explicit(.symbol(x)), x),
        ("parametric-diagonal", .parametric(x: .symbol(t), y: .symbol(t)), t),
    ]
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let engine = SamplingEngine()
    for (name, definition, variable) in fixtures {
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
            definition: definition,
            independentVariable: variable,
            domain: domain,
            domainCondition: nil,
            quality: .highQuality,
            budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 2_000,
                maximumEvaluations: 4_096, maximumSubdivisionDepth: 12)
        )
        let capability = SamplingEvaluationCapability(revision: 1, method: "identity-benchmark") { _, _, value in
            .value(value)
        }
        for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
        var durations: [Double] = []
        var result: CurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("linear image benchmark returned no result"); continue }
        let sorted = durations.sorted()
        let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
        let observedDeviation = sampled.maximumObservedMidpointDeviation ?? .infinity
        print("LINEAR_IMAGE_BENCH fixture=\(name) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) observed_midpoint_deviation=\(observedDeviation) status=\(sampled.status)")
        print("LINEAR_IMAGE_RAW fixture=\(name) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(sampled.status == .completed)
        #expect(sampled.evaluationCount == 18)
        #expect(sampled.refinementCount == 0)
        #expect(observedDeviation < 1e-12)
        #expect(points == 17)
        #expect(sampled.segments.count == 1)
        #expect(sampled.segments[0].samples.first?.parameter == domain.lowerBound)
        #expect(sampled.segments[0].samples.last?.parameter == domain.upperBound)
        #expect(sampled.segments[0].samples.allSatisfy { abs($0.x - $0.y) < 1e-12 })
    }
}

private func parameterCoverage(_ segments: [CurveSegment], domain: SamplingDomain) -> Double {
    let spans = segments.compactMap { segment -> ClosedRange<Double>? in
        guard let first = segment.samples.first?.parameter,
              let last = segment.samples.last?.parameter else { return nil }
        let lower = max(domain.lowerBound, min(first, last))
        let upper = min(domain.upperBound, max(first, last))
        return lower < upper ? lower...upper : nil
    }.sorted { $0.lowerBound < $1.lowerBound }
    guard let first = spans.first else { return 0 }
    var covered = 0.0
    var lower = first.lowerBound
    var upper = first.upperBound
    for span in spans.dropFirst() {
        if span.lowerBound <= upper {
            upper = max(upper, span.upperBound)
        } else {
            covered += upper - lower
            lower = span.lowerBound
            upper = span.upperBound
        }
    }
    covered += upper - lower
    return min(1, covered / (domain.upperBound - domain.lowerBound))
}

@Test func parameterCoverageMergesOverlapsAndIgnoresOutOfDomainSpans() throws {
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 10)
    func segment(_ lower: Double, _ upper: Double) -> CurveSegment {
        CurveSegment(samples: [
            CurveSample(x: lower, y: 0, parameter: lower),
            CurveSample(x: upper, y: 0, parameter: upper),
        ])
    }
    #expect(parameterCoverage([segment(0, 6), segment(4, 8), segment(8, 12)], domain: domain) == 1)
    #expect(parameterCoverage([segment(-5, 4), segment(6, 15)], domain: domain) == 0.8)
    #expect(parameterCoverage([], domain: domain) == 0)
}

@Test func densePolylineErrorDoesNotCertifyOmittedDomainAsAccurate() throws {
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    func segment(_ lower: Double, _ upper: Double) -> CurveSegment {
        CurveSegment(samples: [
            CurveSample(x: lower, y: 0, parameter: lower),
            CurveSample(x: upper, y: 0, parameter: upper),
        ])
    }
    let report = denseEmpiricalPolylineErrorReport(
        [segment(0, 0.4), segment(0.6, 1)], domain: domain, function: { _ in 0 }
    )

    #expect(report.coveredDomainMaximum == 0)
    #expect(report.uncoveredReferenceSamples > 0)
    #expect(report.fullDomainMaximum == .infinity)
}

@Test func printsExactHighFrequencySineBudgetFrontier() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let domain = try SamplingDomain(lowerBound: -.pi, upperBound: .pi)
    let frequency = 256.0
    let expression = Expr.sine(.binary(
        .multiply,
        .number(try ExactNumber(numerator: 256)),
        .symbol(x)
    ))
    let capability = SamplingEvaluationCapability(revision: 19, method: "exact-high-frequency-budget-frontier") {
        _, _, parameter in .value(sin(frequency * parameter))
    }
    let engine = SamplingEngine()
    let tolerance = 0.025

    for evaluationBudget in [128, 256, 512, 1_024, 1_536, 2_018] {
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
            expression: expression,
            independentVariable: x,
            domain: domain,
            domainCondition: nil,
            quality: .highQuality,
            budget: SamplingBudget(
                maximumSubdivisions: 2_000,
                maximumEvaluations: evaluationBudget,
                maximumSubdivisionDepth: 12
            )
        )
        for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
        var durations: [Double] = []
        var result: CurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("sine budget frontier returned no result"); continue }
        let sorted = durations.sorted()
        let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
        let coveredExactError = maximumSineFrequencyChordError(sampled.segments, frequency: frequency)
        let coverage = parameterCoverage(sampled.segments, domain: domain)
        let fullDomainExactError = coversSampleDomain(sampled.segments, domain: domain) ? coveredExactError : .infinity
        print("SINE_BUDGET_FRONTIER budget=\(evaluationBudget) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) points=\(points) refinements=\(sampled.refinementCount) covered_exact_error=\(coveredExactError) full_domain_exact_error=\(fullDomainExactError) tolerance=\(tolerance) coverage=\(coverage) status=\(sampled.status)")
        print("SINE_BUDGET_FRONTIER_RAW budget=\(evaluationBudget) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(sampled.evaluationCount <= evaluationBudget)
        #expect(coverage >= 0 && coverage <= 1)
        if coversSampleDomain(sampled.segments, domain: domain) {
            #expect(fullDomainExactError.isFinite)
        } else {
            #expect(fullDomainExactError == .infinity)
            #expect(sampled.status != .completed)
        }
    }
}

@Test func printsAffineSinePhaseCompletionIntegrityMatrix() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let domain = try SamplingDomain(lowerBound: -1, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 113)
    let engine = SamplingEngine()
    let phases: [(String, Int64, Int64)] = [("zero", 0, 1), ("seventh", 1, 7), ("third", 1, 3)]
    for frequency: Int64 in [16, 64, 256] {
        for (phaseName, numerator, denominator) in phases {
            let phase = Expr.number(try ExactNumber(numerator: numerator, denominator: denominator))
            let angle = Expr.binary(.add,
                .binary(.multiply, .number(try ExactNumber(numerator: frequency)), variable), phase)
            let expression = Expr.sine(angle)
            let phaseValue = Double(numerator) / Double(denominator)
            for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
                let request = try PlaneCurveSamplingConsumer(expression: expression, independentVariable: x,
                    domain: domain, domainCondition: nil, quality: quality,
                    evaluatorRevision: adapter.evaluatorRevision).request()
                for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
                var durations: [Double] = []
                var result: CurveSamplingResult?
                for _ in 0..<101 {
                    let start = ContinuousClock.now
                    result = try engine.sample(request, using: adapter.capability)
                    durations.append(seconds(start.duration(to: .now)))
                }
                guard let sampled = result else {
                    Issue.record("phase integrity result missing: k=\(frequency), phase=\(phaseName)")
                    continue
                }
                let sorted = durations.sorted()
                let exactError = maximumSinePhaseChordError(
                    sampled.segments, frequency: Double(frequency), phase: phaseValue
                )
                let tolerance: Double = switch quality {
                case .interactivePreview: 0.45
                case .standard: 0.12
                case .highQuality: 0.025
                }
                let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
                let coverage = parameterCoverage(sampled.segments, domain: domain)
                let hasFullCoverage = coversSampleDomain(sampled.segments, domain: domain)
                let fullDomainExactError = hasFullCoverage ? exactError : .infinity
                print("PHASE_INTEGRITY k=\(frequency) phase=\(phaseName) quality=\(quality.rawValue) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evaluations=\(sampled.evaluationCount) points=\(points) covered_exact_error=\(exactError) full_domain_exact_error=\(fullDomainExactError) tolerance=\(tolerance) coverage=\(coverage) status=\(sampled.status)")
                print("PHASE_INTEGRITY_RAW k=\(frequency) phase=\(phaseName) quality=\(quality.rawValue) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
                #expect(coverage >= 0 && coverage <= 1)
                #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
                if case .completed = sampled.status {
                    #expect(hasFullCoverage)
                    #expect(fullDomainExactError <= tolerance + 1e-10)
                } else {
                    #expect(sampled.status == .budgetExceeded(.maximumSubdivisions))
                    if !hasFullCoverage { #expect(fullDomainExactError == .infinity) }
                }
            }
        }
    }
}

@Test func printsConditionExcludedPoleBranchOrderBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    func mul(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func sub(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.subtract, lhs, rhs) }
    func div(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.divide, lhs, rhs) }
    let xv = Expr.symbol(x)
    let nested = Expr.sine(mul(try n(10), Expr.sine(mul(try n(8), xv))))
    let excludedPole = Expr.sine(div(try n(1), sub(xv, try n(1, 10))))
    let cubic = Expr.sine(.binary(.power, xv, try n(3)))
    let fixtures: [(String, Expr, (Double) -> Double)] = [
        ("nested", nested, { sin(10 * sin(8 * $0)) }),
        ("excluded-pole", excludedPole, { sin(1 / ($0 - 0.1)) }),
        ("cubic", cubic, { sin(pow($0, 3)) }),
    ]
    let condition = Condition.comparison(.greaterThanOrEqual, xv, try n(1, 5))
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let activeDomain = try SamplingDomain(lowerBound: 0.2, upperBound: 1)
    let permutations: [(String, [Int])] = [
        ("nested-pole-cubic", [0, 1, 2]),
        ("cubic-pole-nested", [2, 1, 0]),
        ("pole-nested-cubic", [1, 0, 2]),
        ("cubic-nested-pole", [2, 0, 1]),
        ("nested-cubic-pole", [0, 2, 1]),
        ("pole-cubic-nested", [1, 2, 0]),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 114)
    let engine = SamplingEngine()
    var referenceOutcomes: [String: (calls: Int, error: Double, coverage: Double, status: String)]?
    var referenceAggregateStatus: CurveSamplingStatus?
    for (orderName, order) in permutations {
        let request = try PiecewiseCurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
            branches: order.map { index in
                PiecewiseCurveBranch(definition: .explicit(fixtures[index].1), independentVariable: x,
                    domain: domain, domainCondition: condition)
            },
            quality: .highQuality,
            budget: SamplingBudget(maximumSubdivisions: 1_200, maximumEvaluations: 510,
                maximumSubdivisionDepth: 12)
        )
        for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
        var durations: [Double] = []
        var result: PiecewiseCurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: adapter.capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("condition-excluded-pole result missing"); continue }
        let sorted = durations.sorted()
        let rows = zip(order, sampled.branchResults).map { index, branch in
            (name: fixtures[index].0, calls: branch.evaluationCount,
             error: denseCoveredPolylineResidual(branch.segments, domain: activeDomain, function: fixtures[index].2),
             coverage: parameterCoverage(branch.segments, domain: activeDomain),
             status: String(describing: branch.status))
        }
        print("CONDITION_POLE_ORDER order=\(orderName) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) calls=\(sampled.evaluationCount) unused=\(510 - sampled.evaluationCount) branches=\(rows) status=\(sampled.status)")
        print("CONDITION_POLE_ORDER_RAW order=\(orderName) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        let mapped = Dictionary(uniqueKeysWithValues: rows.map {
            ($0.name, (calls: $0.calls, error: $0.error, coverage: $0.coverage, status: $0.status))
        })
        if let referenceOutcomes, let referenceAggregateStatus {
            for (branch, current) in mapped {
                guard let reference = referenceOutcomes[branch] else {
                    Issue.record("missing condition-pole branch outcome: \(branch)")
                    continue
                }
                #expect(current.calls == reference.calls)
                #expect(current.error == reference.error)
                #expect(current.coverage == reference.coverage)
                #expect(current.status == reference.status)
            }
            #expect(sampled.status == referenceAggregateStatus)
        } else {
            referenceOutcomes = mapped
            referenceAggregateStatus = sampled.status
        }
        #expect(sampled.branchResults.count == 3)
        #expect(sampled.evaluationCount <= 510)
        #expect(rows.allSatisfy { $0.coverage >= 0 && $0.coverage <= 1 && $0.error.isFinite })
    }
}

@Test func conditionIncludingAffinePoleCannotReconnectAcrossIt() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    let variable = Expr.symbol(x)
    let shifted = Expr.binary(.subtract, variable, try n(1, 10))
    let expression = Expr.sine(.binary(.divide, try n(1), shifted))
    let condition = Condition.comparison(.greaterThanOrEqual, variable, try n(1, 20))
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 115)
    let request = try PlaneCurveSamplingConsumer(expression: expression, independentVariable: x,
        domain: domain, domainCondition: condition, quality: .highQuality,
        budget: SamplingBudget(maximumSubdivisions: 2_000, maximumEvaluations: 5_000,
            maximumSubdivisionDepth: 12), evaluatorRevision: adapter.evaluatorRevision).request()
    let sampled = SamplingEngine().sample(request, using: adapter.capability)
    let crossesPole = sampled.segments.contains { segment in
        guard let first = segment.samples.first?.parameter,
              let last = segment.samples.last?.parameter else { return false }
        return first < 0.1 && last > 0.1
    }
    print("CONDITION_INCLUDED_POLE evals=\(sampled.evaluationCount) refinements=\(sampled.refinementCount) segments=\(sampled.segments.count) coverage=\(parameterCoverage(sampled.segments, domain: domain)) status=\(sampled.status) crosses_pole=\(crossesPole)")
    #expect(!crossesPole)
    #expect(sampled.segments.count >= 2)
    #expect(sampled.status == .partial(.maximumSubdivisionDepth)
        || sampled.status == .budgetExceeded(.maximumEvaluations)
        || sampled.status == .budgetExceeded(.maximumSubdivisions))
}

@Test func conditionedAffinePoleBreakSurvivesInitialOnlyBudget() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    let variable = Expr.symbol(x)
    let expression = Expr.sine(.binary(.divide, try n(1), .binary(.subtract, variable, try n(1, 10))))
    let condition = Condition.comparison(.greaterThanOrEqual, variable, try n(1, 20))
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 116)
    let request = try PlaneCurveSamplingConsumer(expression: expression, independentVariable: x,
        domain: domain, domainCondition: condition, quality: .highQuality,
        budget: SamplingBudget(maximumSubdivisions: 0, maximumEvaluations: 34,
            maximumSubdivisionDepth: 12), evaluatorRevision: adapter.evaluatorRevision).request()
    let sampled = SamplingEngine().sample(request, using: adapter.capability)
    let crossesPole = sampled.segments.contains { segment in
        guard let first = segment.samples.first?.parameter,
              let last = segment.samples.last?.parameter else { return false }
        return first < 0.1 && last > 0.1
    }
    let coverage = parameterCoverage(sampled.segments, domain: domain)
    print("CONDITIONED_POLE_INITIAL_ONLY evals=\(sampled.evaluationCount) segments=\(sampled.segments.count) coverage=\(coverage) crosses_pole=\(crossesPole) status=\(sampled.status)")
    #expect(!crossesPole)
    #expect(coverage < 1)
    #expect(sampled.status == .budgetExceeded(.maximumEvaluations)
        || sampled.status == .budgetExceeded(.maximumSubdivisions))
}

@Test func printsEqualCostInvalidBoundPermutationSensitivityBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func sub(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.subtract, lhs, rhs) }
    func div(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.divide, lhs, rhs) }
    func mul(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    let variable = Expr.symbol(x)
    // This quadratic is strictly positive on [0,1], but natural interval
    // evaluation of x²−x+1 encloses zero because it loses x-dependency.
    let denominator = add(sub(mul(variable, variable), variable), try n(1))
    let frequencyFixtures: [(String, Int64)] = [("frequency-1", 1), ("frequency-4", 4), ("frequency-16", 16)]
    let fixtures = try frequencyFixtures.map { name, frequency in
        let phase = div(mul(try n(frequency), variable), denominator)
        let expression = Expr.sine(phase)
        return (name, expression, { (value: Double) in
            Foundation.sin(Double(frequency) * value / (Foundation.pow(value - 0.5, 2) + 0.75))
        })
    }
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let permutations: [(String, [Int])] = [
        ("a-b-c", [0, 1, 2]), ("c-b-a", [2, 1, 0]), ("b-a-c", [1, 0, 2]),
        ("c-a-b", [2, 0, 1]), ("a-c-b", [0, 2, 1]), ("b-c-a", [1, 2, 0]),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 117)
    let engine = SamplingEngine()
    var referenceOutcomes: [String: (calls: Int, error: Double, coverage: Double, status: String)]?
    for (orderName, order) in permutations {
        let request = try PiecewiseCurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
            branches: order.map { index in
                PiecewiseCurveBranch(definition: .explicit(fixtures[index].1), independentVariable: x,
                    domain: domain, domainCondition: nil)
            },
            quality: .highQuality,
            budget: SamplingBudget(maximumSubdivisions: 1_200, maximumEvaluations: 130,
                maximumSubdivisionDepth: 12)
        )
        for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
        var durations: [Double] = []
        var result: PiecewiseCurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: adapter.capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("equal-cost invalid-bound sample missing: \(orderName)"); continue }
        let sorted = durations.sorted()
        let outcomes = zip(order, sampled.branchResults).map { index, branch in
            (name: fixtures[index].0, calls: branch.evaluationCount,
             error: denseCoveredPolylineResidual(branch.segments, domain: domain, function: fixtures[index].2),
             coverage: parameterCoverage(branch.segments, domain: domain), status: String(describing: branch.status))
        }
        print("EQUAL_COST_INVALID_BOUND_ORDER order=\(orderName) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) calls=\(sampled.evaluationCount) unused=\(130 - sampled.evaluationCount) branches=\(outcomes) status=\(sampled.status)")
        print("EQUAL_COST_INVALID_BOUND_ORDER_RAW order=\(orderName) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        let mapped = Dictionary(uniqueKeysWithValues: outcomes.map {
            ($0.name, (calls: $0.calls, error: $0.error, coverage: $0.coverage, status: $0.status))
        })
        if let referenceOutcomes {
            for (branch, current) in mapped {
                guard let reference = referenceOutcomes[branch] else {
                    Issue.record("missing equal-cost pole branch: \(branch)")
                    continue
                }
                #expect(current.calls == reference.calls)
                #expect(current.error == reference.error)
                #expect(current.coverage == reference.coverage)
                #expect(current.status == reference.status)
            }
        } else {
            referenceOutcomes = mapped
        }
        #expect(sampled.evaluationCount <= 130)
        #expect(outcomes.allSatisfy { $0.error.isFinite && $0.coverage >= 0 && $0.coverage <= 1 })
    }
}

@Test func printsEqualCostDifferentConditionPermutationBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    let variable = Expr.symbol(x)
    let denominator = Expr.binary(.add,
        Expr.binary(.subtract, Expr.binary(.power, variable, try n(2)), variable), try n(1))
    let expression = Expr.sine(Expr.binary(.divide, Expr.binary(.multiply, try n(256), variable), denominator))
    let squaredPlusOne = Expr.binary(.add, Expr.binary(.power, variable, try n(2)), try n(1))
    // Both conditions are nonlinear in x, so the affine threshold estimator
    // leaves their branch costs tied; interval values can still prove one true
    // and the other false over the whole domain.
    let alwaysTrue = Condition.comparison(.lessThanOrEqual, squaredPlusOne, try n(3))
    let alwaysFalse = Condition.comparison(.greaterThan, squaredPlusOne, try n(3))
    let fixtures: [(String, Condition, Bool)] = [("true", alwaysTrue, true), ("false", alwaysFalse, false)]
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let permutations: [(String, [Int])] = [("true-false", [0, 1]), ("false-true", [1, 0])]
    let evaluationBudgets = [300, 450, 600, 900, 1_200, 1_800, 2_400, 3_600]
    let adapter = PlaneScalarSamplingAdapter(revision: 118)
    let engine = SamplingEngine()
    for (budgetIndex, evaluationBudget) in evaluationBudgets.enumerated() {
        var referenceOutcome: (calls: Int, points: Int, error: Double, coverage: Double, status: String)?
        for (orderIndex, permutation) in permutations.enumerated() {
            let (orderName, order) = permutation
            let request = try PiecewiseCurveSamplingRequest(
                sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(budgetIndex * 2 + orderIndex)),
                branches: order.map { index in
                    PiecewiseCurveBranch(definition: .explicit(expression), independentVariable: x,
                        domain: domain, domainCondition: fixtures[index].1)
                },
                quality: .highQuality,
                budget: SamplingBudget(maximumSubdivisions: 1_200, maximumEvaluations: evaluationBudget,
                    maximumSubdivisionDepth: 12)
            )
            for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
            var durations: [Double] = []
            var result: PiecewiseCurveSamplingResult?
            for _ in 0..<101 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: adapter.capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let sampled = result else { Issue.record("condition-order sample missing: \(orderName)"); continue }
            guard let activeIndex = order.first(where: { fixtures[$0].2 }) else {
                Issue.record("true condition branch missing")
                continue
            }
            let activeBranch = sampled.branchResults[order.firstIndex(of: activeIndex)!]
            let error = denseCoveredPolylineResidual(activeBranch.segments, domain: domain) {
                Foundation.sin(256 * $0 / (Foundation.pow($0, 2) - $0 + 1))
            }
            let points = activeBranch.segments.reduce(0) { $0 + $1.samples.count }
            let coverage = parameterCoverage(activeBranch.segments, domain: domain)
            let outcome = (calls: activeBranch.evaluationCount, points: points, error: error,
                coverage: coverage, status: String(describing: activeBranch.status))
            let sorted = durations.sorted()
            print("EQUAL_COST_CONDITION_ORDER budget=\(evaluationBudget) order=\(orderName) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) calls=\(sampled.evaluationCount) unused=\(evaluationBudget - sampled.evaluationCount) active_branch=\(outcome) branch_calls=\(sampled.branchResults.map(\.evaluationCount)) branch_points=\(sampled.branchResults.map { $0.segments.reduce(0) { $0 + $1.samples.count } }) status=\(sampled.status)")
            print("EQUAL_COST_CONDITION_ORDER_RAW budget=\(evaluationBudget) order=\(orderName) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            if let referenceOutcome {
                #expect(outcome.calls == referenceOutcome.calls)
                #expect(outcome.points == referenceOutcome.points)
                #expect(outcome.error == referenceOutcome.error)
                #expect(outcome.coverage == referenceOutcome.coverage)
                #expect(outcome.status == referenceOutcome.status)
            } else {
                referenceOutcome = outcome
            }
            #expect(sampled.evaluationCount <= evaluationBudget)
            #expect(coverage == 1)
            #expect(error.isFinite)
            if evaluationBudget >= 1_800 {
                #expect(error <= 0.025)
                #expect(outcome.status == "completed")
            } else {
                #expect(error > 0.025)
                #expect(outcome.status.contains("budgetExceeded"))
            }
        }
    }
}

@Test func printsInactiveParametricAndPolarConditionPriorityBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func n(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    let variable = Expr.symbol(x)
    let denominator = Expr.binary(.add,
        Expr.binary(.subtract, Expr.binary(.power, variable, try n(2)), variable), try n(1))
    let expression = Expr.sine(Expr.binary(.divide, Expr.binary(.multiply, try n(256), variable), denominator))
    let squaredPlusOne = Expr.binary(.add, Expr.binary(.power, variable, try n(2)), try n(1))
    let alwaysTrue = Condition.comparison(.lessThanOrEqual, squaredPlusOne, try n(3))
    let alwaysFalse = Condition.comparison(.greaterThan, squaredPlusOne, try n(3))
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let fixtures: [(String, CurveSamplingDefinition, Condition, Bool)] = [
        ("active-explicit", .explicit(expression), alwaysTrue, true),
        ("inactive-parametric", .parametric(x: variable, y: expression), alwaysFalse, false),
        ("inactive-polar", .polar(radius: expression), alwaysFalse, false),
    ]
    let permutations: [(String, [Int])] = [
        ("explicit-parametric-polar", [0, 1, 2]), ("explicit-polar-parametric", [0, 2, 1]),
        ("parametric-explicit-polar", [1, 0, 2]), ("parametric-polar-explicit", [1, 2, 0]),
        ("polar-explicit-parametric", [2, 0, 1]), ("polar-parametric-explicit", [2, 1, 0]),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 119)
    let engine = SamplingEngine()
    var referenceOutcome: (calls: Int, points: Int, error: Double, coverage: Double, status: String)?
    for (orderIndex, permutation) in permutations.enumerated() {
        let (orderName, order) = permutation
        let request = try PiecewiseCurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(orderIndex)),
            branches: order.map { index in
                PiecewiseCurveBranch(definition: fixtures[index].1, independentVariable: x,
                    domain: domain, domainCondition: fixtures[index].2)
            },
            quality: .highQuality,
            budget: SamplingBudget(maximumSubdivisions: 1_200, maximumEvaluations: 1_800,
                maximumSubdivisionDepth: 12)
        )
        for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
        var durations: [Double] = []
        var result: PiecewiseCurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: adapter.capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("mixed-definition condition-order sample missing: \(orderName)"); continue }
        guard let activeOriginalIndex = order.firstIndex(of: 0) else {
            Issue.record("active explicit branch missing")
            continue
        }
        let activeBranch = sampled.branchResults[activeOriginalIndex]
        let error = denseCoveredPolylineResidual(activeBranch.segments, domain: domain) {
            Foundation.sin(256 * $0 / (Foundation.pow($0, 2) - $0 + 1))
        }
        let points = activeBranch.segments.reduce(0) { $0 + $1.samples.count }
        let coverage = parameterCoverage(activeBranch.segments, domain: domain)
        let outcome = (calls: activeBranch.evaluationCount, points: points, error: error,
            coverage: coverage, status: String(describing: activeBranch.status))
        let sorted = durations.sorted()
        let branchCalls = sampled.branchResults.map(\.evaluationCount)
        let branchPoints = sampled.branchResults.map { $0.segments.reduce(0) { $0 + $1.samples.count } }
        print("INACTIVE_MIXED_CURVE_ORDER order=\(orderName) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) total_calls=\(sampled.evaluationCount) unused=\(1_800 - sampled.evaluationCount) active=\(outcome) branch_calls=\(branchCalls) branch_points=\(branchPoints) status=\(sampled.status)")
        print("INACTIVE_MIXED_CURVE_RAW order=\(orderName) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        if let referenceOutcome {
            #expect(outcome.calls == referenceOutcome.calls)
            #expect(outcome.points == referenceOutcome.points)
            #expect(outcome.error == referenceOutcome.error)
            #expect(outcome.coverage == referenceOutcome.coverage)
            #expect(outcome.status == referenceOutcome.status)
        } else {
            referenceOutcome = outcome
        }
        #expect(sampled.evaluationCount <= 1_800)
        #expect(coverage == 1)
        #expect(error <= 0.025)
        #expect(outcome.status == "completed")
    }
}

@Test func printsHighFrequencyParametricCircleAliasFrontier() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    let frequencies: [Int64] = [16, 32, 64, 128]
    let engine = SamplingEngine()
    let capability = SamplingEvaluationCapability(revision: 1, method: "high-frequency-parametric-circle") {
        expression, variable, parameter in
        let argument: Expr
        let isCosine: Bool
        switch expression {
        case .cosine(let value): argument = value; isCosine = true
        case .sine(let value): argument = value; isCosine = false
        default: return .unsupported("expected sine or cosine")
        }
        guard case .binary(.multiply, .number(let coefficient), .symbol(let symbol)) = argument,
              symbol == variable else { return .unsupported("unexpected angle expression") }
        let frequency = Double(coefficient.numerator) / Double(coefficient.denominator)
        return .value(isCosine ? cos(frequency * parameter) : sin(frequency * parameter))
    }

    for frequency in frequencies {
        let angle = Expr.binary(.multiply, .number(try ExactNumber(numerator: frequency)), .symbol(t))
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(frequency)),
            definition: .parametric(x: .cosine(angle), y: .sine(angle)),
            independentVariable: t,
            domain: domain,
            domainCondition: nil,
            quality: .highQuality,
            budget: SamplingBudget(maximumSubdivisions: 10_000, maximumEvaluations: 20_000, maximumSubdivisionDepth: 20)
        )
        for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
        var durations: [Double] = []
        var sampled: CurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            sampled = try engine.sample(request, using: capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let result = sampled else { Issue.record("parametric alias sample missing at frequency \(frequency)"); continue }
        let error = denseEmpiricalParametricPolylineError(result.segments, domain: domain) {
            (cos(Double(frequency) * $0), sin(Double(frequency) * $0))
        }
        let coverage = parameterCoverage(result.segments, domain: domain)
        let sorted = durations.sorted()
        print("PARAMETRIC_ALIAS frequency=\(frequency) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(result.evaluationCount) points=\(result.segments.reduce(0) { $0 + $1.samples.count }) subdivisions=\(result.refinementCount) empirical_error=\(error) parameter_coverage=\(coverage) status=\(result.status)")
        print("PARAMETRIC_ALIAS_RAW frequency=\(frequency) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(result.evaluationCount <= request.budget.maximumEvaluations)
        #expect(coverage >= 0 && coverage <= 1)
        #expect(error.isFinite)
        #expect(result.status == .completed)
        #expect(error <= 0.025)
    }
}

@Test func printsFourLayerExplicitNestedToleranceHoldout() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let xv = Expr.symbol(x)
    func number(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func power(_ lhs: Expr, _ exponent: Int64) throws -> Expr {
        .binary(.power, lhs, try number(exponent))
    }
    let inner = add(multiply(try number(37), try power(xv, 3)),
        multiply(try number(7, 10), .sine(multiply(try number(17), xv))))
    let phase = add(multiply(try number(57), xv), multiply(try number(6), .sine(add(
        multiply(try number(13), try power(xv, 2)), multiply(try number(2), .cosine(inner))
    ))))
    let expression = Expr.cosine(phase)
    let reference: (Double) -> Double = { value in
        cos(57 * value + 6 * sin(13 * value * value
            + 2 * cos(37 * value * value * value + 0.7 * sin(17 * value))))
    }
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 403)
    let engine = SamplingEngine()
    let qualityTolerance: [(SamplingQuality, Double)] = [
        (.interactivePreview, 0.45), (.standard, 0.12), (.highQuality, 0.025),
    ]

    for (index, (quality, tolerance)) in qualityTolerance.enumerated() {
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(index + 1)),
            definition: .explicit(expression),
            independentVariable: x,
            domain: domain,
            domainCondition: nil,
            quality: quality,
            budget: SamplingBudget(maximumSubdivisions: 20_000, maximumEvaluations: 25_000,
                                   maximumSubdivisionDepth: 24)
        )
        for _ in 0..<5 { _ = try engine.sample(request, using: adapter.capability) }
        var durations: [Double] = []
        var result: CurveSamplingResult?
        for _ in 0..<31 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: adapter.capability)
            durations.append(seconds(start.duration(to: .now)) * 1_000)
        }
        guard let sampled = result else { Issue.record("four-layer holdout returned no result"); continue }
        let scan = denseEmpiricalPolylineErrorReport(sampled.segments, domain: domain, function: reference)
        let bound = conditionalParametricPolylineChordBound(
            sampled.segments, xExpression: xv, yExpression: expression, variable: x
        )
        for _ in 0..<3 {
            _ = conditionalParametricPolylineChordBound(
                sampled.segments, xExpression: xv, yExpression: expression, variable: x
            )
        }
        var boundDurations: [Double] = []
        for _ in 0..<21 {
            let start = ContinuousClock.now
            _ = conditionalParametricPolylineChordBound(
                sampled.segments, xExpression: xv, yExpression: expression, variable: x
            )
            boundDurations.append(seconds(start.duration(to: .now)) * 1_000)
        }
        let sorted = durations.sorted()
        let sortedBounds = boundDurations.sorted()
        let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
        let samplerMedian = sorted[sorted.count / 2]
        let samplerP95 = sorted[Int(ceil(0.95 * Double(sorted.count))) - 1]
        let boundMedian = sortedBounds[sortedBounds.count / 2]
        let boundP95 = sortedBounds[Int(ceil(0.95 * Double(sortedBounds.count))) - 1]
        let coverage = parameterCoverage(sampled.segments, domain: domain)
        print("FOUR_LAYER_PLANE_AST_HOLDOUT epsilon=\(tolerance) status=\(sampled.status) N=\(points) evaluations=\(sampled.evaluationCount) refinements=\(sampled.refinementCount) coverage=\(coverage) scan_E=\(scan.fullDomainMaximum) conditional_bound=\(bound?.maximum as Any) sampler_median_ms=\(samplerMedian) sampler_p95_ms=\(samplerP95) bound_median_ms=\(boundMedian) bound_p95_ms=\(boundP95)")
        let samplerRaw = durations.map { String($0) }.reduce("") { partial, value in
            partial + (partial.isEmpty ? "" : ",") + value
        }
        let boundRaw = boundDurations.map { String($0) }.reduce("") { partial, value in
            partial + (partial.isEmpty ? "" : ",") + value
        }
        print("FOUR_LAYER_PLANE_AST_HOLDOUT_RAW epsilon=\(tolerance) sampler_ms=\(samplerRaw) bound_ms=\(boundRaw)")
        #expect(sampled.status == .completed)
        #expect(coverage == 1)
        #expect(scan.fullDomainMaximum.isFinite)
        #expect(scan.fullDomainMaximum <= tolerance)
        #expect(bound != nil)
        if let bound {
            #expect(bound.maximum <= tolerance)
            #expect(scan.fullDomainMaximum <= bound.maximum + 1e-9)
        }
    }
}

@Test func printsNestedExpressionScalarEvaluatorWorkBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let variable = Expr.symbol(t)
    func number(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func power(_ lhs: Expr, _ exponent: Int64) throws -> Expr {
        .binary(.power, lhs, try number(exponent))
    }

    let angle4 = multiply(try number(4), variable)
    let angle5 = multiply(try number(5), variable)
    let nestedPhase = add(multiply(try number(28), variable), multiply(try number(7, 10), .sine(
        add(multiply(try number(11), variable), .cosine(angle5))
    )))
    let modulation = multiply(try number(3, 25), .cosine(nestedPhase))
    let parametricX = add(.cosine(angle4), modulation)
    let parametricY = add(.sine(angle4), multiply(try number(3, 25), .sine(nestedPhase)))
    let polarPhase = add(multiply(try number(23), variable), multiply(try number(1, 2), .sine(
        add(multiply(try number(8), variable), .cosine(multiply(try number(3), variable)))
    )))
    let polarRadius = add(try number(1), multiply(try number(11, 50), .cosine(polarPhase)))

    let inner = add(multiply(try number(37), try power(variable, 3)),
        multiply(try number(7, 10), .sine(multiply(try number(17), variable))))
    let phase = add(multiply(try number(57), variable), multiply(try number(6), .sine(add(
        multiply(try number(13), try power(variable, 2)),
        multiply(try number(2), .cosine(inner))
    ))))
    let fourLayer = Expr.cosine(phase)
    let fixtures: [(String, [Expr])] = [
        ("nested-parametric-two-coordinates", [parametricX, parametricY]),
        ("nested-polar-one-radius", [polarRadius]),
        ("four-layer-explicit-one-coordinate", [fourLayer]),
    ]
    let evaluator = RealScalarEvaluator()
    let evaluationsPerFixture = 4_096

    for (name, expressions) in fixtures {
        var checksum = 0.0
        func evaluateBatch() {
            for index in 0..<evaluationsPerFixture {
                let value = Double(index) / Double(evaluationsPerFixture - 1)
                for expression in expressions {
                    switch evaluator.evaluate(expression, bindings: [t: value]) {
                    case .value(let result): checksum += result
                    case .undefined, .unsupported, .numericalFailure, .budgetExceeded:
                        Issue.record("scalar evaluator benchmark returned a non-value for \(name)")
                    }
                }
            }
        }
        for _ in 0..<3 { evaluateBatch() }
        var durations: [Double] = []
        for _ in 0..<21 {
            let start = ContinuousClock.now
            evaluateBatch()
            durations.append(seconds(start.duration(to: .now)) * 1_000)
        }
        let sorted = durations.sorted()
        let median = sorted[sorted.count / 2]
        let p95 = sorted[Int(ceil(0.95 * Double(sorted.count))) - 1]
        let scalarEvaluations = evaluationsPerFixture * expressions.count
        print("NESTED_SCALAR_EVALUATOR_WORK fixture=\(name) scalar_evaluations=\(scalarEvaluations) parameters=\(evaluationsPerFixture) median_batch_ms=\(median) p95_batch_ms=\(p95) median_ns_per_scalar_evaluation=\(median * 1_000_000 / Double(scalarEvaluations)) checksum=\(checksum)")
        print("NESTED_SCALAR_EVALUATOR_WORK_RAW fixture=\(name) batch_ms=\(durations)")
        #expect(checksum.isFinite)
        #expect(median > 0)
        #expect(p95 >= median)
    }
}

@Test func printsNestedIntervalBoundAnalysisWorkBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let variable = Expr.symbol(t)
    func number(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func power(_ lhs: Expr, _ exponent: Int64) throws -> Expr {
        .binary(.power, lhs, try number(exponent))
    }
    let angle4 = multiply(try number(4), variable)
    let angle5 = multiply(try number(5), variable)
    let nestedPhase = add(multiply(try number(28), variable), multiply(try number(7, 10), .sine(
        add(multiply(try number(11), variable), .cosine(angle5))
    )))
    let modulation = multiply(try number(3, 25), .cosine(nestedPhase))
    let parametricX = add(.cosine(angle4), modulation)
    let parametricY = add(.sine(angle4), multiply(try number(3, 25), .sine(nestedPhase)))
    let polarPhase = add(multiply(try number(23), variable), multiply(try number(1, 2), .sine(
        add(multiply(try number(8), variable), .cosine(multiply(try number(3), variable)))
    )))
    let polarRadius = add(try number(1), multiply(try number(11, 50), .cosine(polarPhase)))
    let polarX = multiply(polarRadius, .cosine(variable))
    let polarY = multiply(polarRadius, .sine(variable))

    let inner = add(multiply(try number(37), try power(variable, 3)),
        multiply(try number(7, 10), .sine(multiply(try number(17), variable))))
    let phase = add(multiply(try number(57), variable), multiply(try number(6), .sine(add(
        multiply(try number(13), try power(variable, 2)), multiply(try number(2), .cosine(inner))
    ))))
    let fourLayer = Expr.cosine(phase)
    let productPhase = add(multiply(try number(8), variable), multiply(try number(2, 5), .sine(add(
        multiply(try number(23), try power(variable, 2)), .cosine(multiply(try number(17), variable))
    ))))
    let envelopePhase = add(multiply(try number(9), try power(variable, 2)), multiply(try number(5), variable))
    let nestedProduct = multiply(.sine(productPhase), .cosine(envelopePhase))
    let holdoutParameterSquared = try power(variable, 2)
    let holdoutParametricX = add(try power(variable, 3), multiply(try number(3, 20), .sine(multiply(try number(9), variable))))
    let holdoutParametricY = add(
        .binary(.divide, holdoutParameterSquared, add(try number(1), holdoutParameterSquared)),
        multiply(try number(1, 10), .cosine(multiply(try number(13), variable)))
    )
    let holdoutPolarPhase = add(multiply(try number(6), variable), multiply(try number(2), holdoutParameterSquared))
    let holdoutPolarRadius = add(
        add(try number(1), multiply(try number(1, 8), holdoutParameterSquared)),
        add(
            .binary(.divide, try number(1, 10), add(try number(1), holdoutParameterSquared)),
            multiply(try number(3, 20), .sine(holdoutPolarPhase))
        )
    )
    let holdoutPolarX = multiply(holdoutPolarRadius, .cosine(variable))
    let holdoutPolarY = multiply(holdoutPolarRadius, .sine(variable))
    let mixedExplicitNestedPhase = add(
        multiply(try number(7), variable),
        multiply(try number(1, 5), .cosine(add(
            multiply(try number(13), try power(variable, 2)),
            multiply(try number(2), .sine(multiply(try number(3), variable)))
        )))
    )
    let mixedExplicitRational: Expr = .binary(
        .divide,
        try number(1),
        add(try number(1), multiply(try number(4), try power(variable, 2)))
    )
    let mixedExplicit = add(
        mixedExplicitRational,
        multiply(try number(3, 10), .sine(mixedExplicitNestedPhase))
    )
    let parametricNestedPhaseX = add(
        multiply(try number(2), variable),
        multiply(try number(1, 5), .cosine(multiply(try number(5), try power(variable, 2))))
    )
    let parametricNestedPhaseY = add(
        multiply(try number(4), variable),
        multiply(try number(1, 5), .sine(multiply(try number(6), try power(variable, 2))))
    )
    let independentParametricX = add(
        .cosine(multiply(try number(3), variable)),
        multiply(try number(3, 25), .sine(parametricNestedPhaseX))
    )
    let independentParametricY = add(
        .sine(multiply(try number(3), variable)),
        multiply(try number(3, 25), .cosine(parametricNestedPhaseY))
    )
    let independentPolarPhase = add(
        multiply(try number(9), variable),
        multiply(try number(3, 10), .sine(add(
            multiply(try number(4), variable),
            .cosine(multiply(try number(2), variable))
        )))
    )
    let independentPolarRadius = add(
        add(try number(1), multiply(try number(3, 25), .cosine(independentPolarPhase))),
        .binary(.divide, try number(1, 10), add(try number(1), try power(variable, 2)))
    )
    let independentPolarX = multiply(independentPolarRadius, .cosine(variable))
    let independentPolarY = multiply(independentPolarRadius, .sine(variable))
    let domain2D = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    let domain1D = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let fixtures: [(String, CurveSamplingDefinition, Expr, Expr, SamplingDomain)] = [
        ("nested-parametric", .parametric(x: parametricX, y: parametricY), parametricX, parametricY, domain2D),
        ("nested-polar", .polar(radius: polarRadius), polarX, polarY, domain2D),
        ("holdout-polynomial-rational-parametric", .parametric(x: holdoutParametricX, y: holdoutParametricY), holdoutParametricX, holdoutParametricY, domain1D),
        ("holdout-polynomial-rational-polar", .polar(radius: holdoutPolarRadius), holdoutPolarX, holdoutPolarY, domain1D),
        ("nested-explicit-product", .explicit(nestedProduct), variable, nestedProduct, domain1D),
        ("holdout-explicit-rational-nested-trig", .explicit(mixedExplicit), variable, mixedExplicit, domain1D),
        ("holdout-parametric-nested-trig", .parametric(x: independentParametricX, y: independentParametricY), independentParametricX, independentParametricY, domain2D),
        ("holdout-polar-rational-nested-trig", .polar(radius: independentPolarRadius), independentPolarX, independentPolarY, domain2D),
        ("four-layer-explicit", .explicit(fourLayer), variable, fourLayer, domain1D),
    ]
    let qualityTolerance: [(SamplingQuality, Double)] = [
        (.interactivePreview, 0.45), (.standard, 0.12), (.highQuality, 0.025),
    ]
    let fixtureFilter = ProcessInfo.processInfo.environment["PLANE_WORK_BENCH_FIXTURE"]
    let rawToleranceFilter = ProcessInfo.processInfo.environment["PLANE_WORK_BENCH_TOLERANCE"]
    let toleranceFilter = rawToleranceFilter.flatMap(Double.init)
    let selectedFixtures = fixtures.enumerated().filter { fixtureFilter == nil || $0.element.0 == fixtureFilter }
    #expect(fixtureFilter == nil || fixtures.contains { $0.0 == fixtureFilter })
    #expect(rawToleranceFilter == nil || toleranceFilter?.isFinite == true)
    #expect(toleranceFilter == nil || qualityTolerance.contains { $0.1 == toleranceFilter })
    let adapter = PlaneScalarSamplingAdapter(revision: 404)
    let engine = SamplingEngine()

    for (fixtureIndex, fixture) in selectedFixtures {
        let (name, definition, xExpression, yExpression, domain) = fixture
        for (qualityIndex, (quality, tolerance)) in qualityTolerance.enumerated()
            where toleranceFilter == nil || tolerance == toleranceFilter {
            let request = try CurveSamplingRequest(
                sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(fixtureIndex * 10 + qualityIndex + 1)),
                definition: definition,
                independentVariable: t,
                domain: domain,
                domainCondition: nil,
                quality: quality,
                budget: SamplingBudget(maximumSubdivisions: 20_000, maximumEvaluations: 40_000, maximumSubdivisionDepth: 24)
            )
            for _ in 0..<5 { _ = try engine.sample(request, using: adapter.capability) }
            var samplerDurations: [Double] = []
            var samplerThreadCPUDurations: [Double] = []
            var sampled: CurveSamplingResult?
            for _ in 0..<31 {
                let cpuStart = currentThreadCPUSeconds()
                let start = ContinuousClock.now
                sampled = try engine.sample(request, using: adapter.capability)
                samplerDurations.append(seconds(start.duration(to: .now)) * 1_000)
                samplerThreadCPUDurations.append((currentThreadCPUSeconds() - cpuStart) * 1_000)
            }
            guard let result = sampled else { Issue.record("interval analysis fixture produced no result: \(name)"); continue }
            var instrumentedDurations: [Double] = []
            var instrumentedRecorders: [AdaptiveCurveSamplingWorkRecorder] = []
            for _ in 0..<5 {
                let recorder = AdaptiveCurveSamplingWorkRecorder()
                let instrumentedResult = AdaptiveCurveSampler().sample(
                    request,
                    using: adapter.capability,
                    workRecorder: recorder
                ).result
                #expect(instrumentedResult == result)
            }
            for _ in 0..<31 {
                let recorder = AdaptiveCurveSamplingWorkRecorder()
                let start = ContinuousClock.now
                let instrumentedResult = AdaptiveCurveSampler().sample(
                    request,
                    using: adapter.capability,
                    workRecorder: recorder
                ).result
                instrumentedDurations.append(seconds(start.duration(to: .now)) * 1_000)
                instrumentedRecorders.append(recorder)
                #expect(instrumentedResult == result)
            }
            guard let workRecorder = instrumentedRecorders.last else {
                Issue.record("instrumented interval analysis fixture produced no result: \(name)")
                continue
            }
            func instrumentedMedian(_ field: (AdaptiveCurveSamplingWorkRecorder) -> Double) -> Double {
                let sorted = instrumentedRecorders.map { field($0) * 1_000 }.sorted()
                return sorted[sorted.count / 2]
            }
            let sortedInstrumentedDurations = instrumentedDurations.sorted()
            let instrumentedMedianMS = sortedInstrumentedDurations[sortedInstrumentedDurations.count / 2]
            let instrumentedP95MS = sortedInstrumentedDurations[Int(ceil(0.95 * Double(sortedInstrumentedDurations.count))) - 1]
            let scalarEvaluatorMedianMS = instrumentedMedian { $0.scalarEvaluatorSeconds }
            let conditionEvaluatorMedianMS = instrumentedMedian { $0.conditionEvaluatorSeconds }
            let intervalJetMedianMS = instrumentedMedian { $0.intervalSecondDerivativeSeconds }
            let curvatureBoundsMedianMS = instrumentedMedian { $0.curvatureErrorBoundSeconds }
            let cuspRootPlanningMedianMS = instrumentedMedian { $0.affineCuspRootPlanningSeconds }
            if name == "nested-explicit-product" {
                func timedSample(disablingReuse: Bool) -> (CurveSamplingResult, Double) {
                    let start = ContinuousClock.now
                    let sampled = AdaptiveCurveSampler().sample(
                        request,
                        using: adapter.capability,
                        disableExplicitParentBoundReuseForBenchmark: disablingReuse
                    ).result
                    return (sampled, seconds(start.duration(to: .now)) * 1_000)
                }
                for _ in 0..<5 {
                    _ = timedSample(disablingReuse: false)
                    _ = timedSample(disablingReuse: true)
                }
                var reuseDurations: [Double] = []
                var recomputeDurations: [Double] = []
                var reuseResult = result
                var recomputeResult = result
                for index in 0..<31 {
                    let firstDisablesReuse = index.isMultiple(of: 2)
                    let first = timedSample(disablingReuse: firstDisablesReuse)
                    let second = timedSample(disablingReuse: !firstDisablesReuse)
                    if firstDisablesReuse {
                        recomputeResult = first.0
                        recomputeDurations.append(first.1)
                        reuseResult = second.0
                        reuseDurations.append(second.1)
                    } else {
                        reuseResult = first.0
                        reuseDurations.append(first.1)
                        recomputeResult = second.0
                        recomputeDurations.append(second.1)
                    }
                }
                let reuseBound = conditionalParametricPolylineChordBound(
                    reuseResult.segments, xExpression: xExpression, yExpression: yExpression, variable: t
                )?.maximum
                let recomputeBound = conditionalParametricPolylineChordBound(
                    recomputeResult.segments, xExpression: xExpression, yExpression: yExpression, variable: t
                )?.maximum
                #expect(reuseResult == recomputeResult)
                let reuseScan = denseEmpiricalParametricPolylineError(reuseResult.segments, domain: domain) { parameter in
                    let phase = 8 * parameter + 0.4 * sin(23 * parameter * parameter + cos(17 * parameter))
                    return (parameter, sin(phase) * cos(9 * parameter * parameter + 5 * parameter))
                }
                let recomputeScan = denseEmpiricalParametricPolylineError(recomputeResult.segments, domain: domain) { parameter in
                    let phase = 8 * parameter + 0.4 * sin(23 * parameter * parameter + cos(17 * parameter))
                    return (parameter, sin(phase) * cos(9 * parameter * parameter + 5 * parameter))
                }
                #expect(reuseResult.status == .completed)
                #expect(recomputeResult.status == .completed)
                #expect(parameterCoverage(reuseResult.segments, domain: domain) == 1)
                #expect(parameterCoverage(recomputeResult.segments, domain: domain) == 1)
                #expect(reuseBound != nil && reuseBound! <= tolerance)
                #expect(recomputeBound != nil && recomputeBound! <= tolerance)
                #expect(reuseScan <= tolerance)
                #expect(recomputeScan <= tolerance)
                let reuseMedian = reuseDurations.sorted()[reuseDurations.count / 2]
                let recomputeMedian = recomputeDurations.sorted()[recomputeDurations.count / 2]
                let reuseP95 = reuseDurations.sorted()[Int(ceil(0.95 * Double(reuseDurations.count))) - 1]
                let recomputeP95 = recomputeDurations.sorted()[Int(ceil(0.95 * Double(recomputeDurations.count))) - 1]
                print("EXPLICIT_PARENT_BOUND_REUSE epsilon=\(tolerance) reuse_N=\(reuseResult.segments.reduce(0) { $0 + $1.samples.count }) recompute_N=\(recomputeResult.segments.reduce(0) { $0 + $1.samples.count }) reuse_median_ms=\(reuseMedian) reuse_p95_ms=\(reuseP95) recompute_median_ms=\(recomputeMedian) recompute_p95_ms=\(recomputeP95) reuse_scan_E=\(reuseScan) recompute_scan_E=\(recomputeScan) reuse_conditional_bound=\(reuseBound as Any) recompute_conditional_bound=\(recomputeBound as Any)")
                print("EXPLICIT_PARENT_BOUND_REUSE_RAW epsilon=\(tolerance) reuse_ms=\(reuseDurations) recompute_ms=\(recomputeDurations)")
            }
            let chords: [(Double, Double)] = result.segments.flatMap { segment in
                zip(segment.samples, segment.samples.dropFirst()).compactMap { left, right in
                    guard let leftParameter = left.parameter, let rightParameter = right.parameter else { return nil }
                    return (leftParameter, rightParameter)
                }
            }
            func analyzeAllChordBounds() -> (Double, Int) {
                var checksum = 0.0
                var calls = 0
                for (left, right) in chords {
                    guard let xBound = IntervalSecondDerivativeBound.maximumMagnitude(
                        of: xExpression, variable: t, over: left...right
                    ), let yBound = IntervalSecondDerivativeBound.maximumMagnitude(
                        of: yExpression, variable: t, over: left...right
                    ) else { return (.infinity, calls + 1) }
                    checksum += xBound + yBound
                    calls += 2
                }
                return (checksum, calls)
            }
            var expected = analyzeAllChordBounds()
            for _ in 0..<3 { expected = analyzeAllChordBounds() }
            var boundDurations: [Double] = []
            var checksum = 0.0
            for _ in 0..<21 {
                let start = ContinuousClock.now
                let measured = analyzeAllChordBounds()
                boundDurations.append(seconds(start.duration(to: .now)) * 1_000)
                checksum += measured.0
            }
            let sortedSampler = samplerDurations.sorted()
            let sortedSamplerThreadCPU = samplerThreadCPUDurations.sorted()
            let sortedBounds = boundDurations.sorted()
            let samplerMedian = sortedSampler[sortedSampler.count / 2]
            let samplerP95 = sortedSampler[Int(ceil(0.95 * Double(sortedSampler.count))) - 1]
            let samplerThreadCPUMedian = sortedSamplerThreadCPU[sortedSamplerThreadCPU.count / 2]
            let samplerThreadCPUP95 = sortedSamplerThreadCPU[Int(ceil(0.95 * Double(sortedSamplerThreadCPU.count))) - 1]
            let boundMedian = sortedBounds[sortedBounds.count / 2]
            let boundP95 = sortedBounds[Int(ceil(0.95 * Double(sortedBounds.count))) - 1]
            let points = result.segments.reduce(0) { $0 + $1.samples.count }
            let referencePoint: (Double) -> (Double, Double) = { parameter in
                    switch name {
                    case "nested-parametric":
                        let phase = 28 * parameter + 0.7 * sin(11 * parameter + cos(5 * parameter))
                        return (cos(4 * parameter) + 0.12 * cos(phase), sin(4 * parameter) + 0.12 * sin(phase))
                    case "nested-polar":
                        let radius = 1 + 0.22 * cos(23 * parameter + 0.5 * sin(8 * parameter + cos(3 * parameter)))
                        return (radius * cos(parameter), radius * sin(parameter))
                    case "holdout-polynomial-rational-parametric":
                        return (
                            parameter * parameter * parameter + 0.15 * sin(9 * parameter),
                            parameter * parameter / (1 + parameter * parameter) + 0.1 * cos(13 * parameter)
                        )
                    case "holdout-polynomial-rational-polar":
                        let squared = parameter * parameter
                        let radius = 1 + squared / 8 + 0.1 / (1 + squared) + 0.15 * sin(6 * parameter + 2 * squared)
                        return (radius * cos(parameter), radius * sin(parameter))
                    case "nested-explicit-product":
                        let phase = 8 * parameter + 0.4 * sin(23 * parameter * parameter + cos(17 * parameter))
                        let envelope = 9 * parameter * parameter + 5 * parameter
                        return (parameter, sin(phase) * cos(envelope))
                    case "holdout-explicit-rational-nested-trig":
                        let phase = 7 * parameter + 0.2 * cos(13 * parameter * parameter + 2 * sin(3 * parameter))
                        return (parameter, 1 / (1 + 4 * parameter * parameter) + 0.3 * sin(phase))
                    case "holdout-parametric-nested-trig":
                        let phaseX = 2 * parameter + 0.2 * cos(5 * parameter * parameter)
                        let phaseY = 4 * parameter + 0.2 * sin(6 * parameter * parameter)
                        return (cos(3 * parameter) + 0.12 * sin(phaseX),
                                sin(3 * parameter) + 0.12 * cos(phaseY))
                    case "holdout-polar-rational-nested-trig":
                        let phase = 9 * parameter + 0.3 * sin(4 * parameter + cos(2 * parameter))
                        let radius = 1 + 0.12 * cos(phase) + 0.1 / (1 + parameter * parameter)
                        return (radius * cos(parameter), radius * sin(parameter))
                    default:
                        return (parameter, cos(57 * parameter + 6 * sin(13 * parameter * parameter
                            + 2 * cos(37 * parameter * parameter * parameter + 0.7 * sin(17 * parameter)))))
                    }
                }
            let scanError = denseEmpiricalParametricPolylineError(
                result.segments, domain: domain, function: referencePoint
            )
            let conditionalBound = conditionalParametricPolylineChordBound(
                result.segments, xExpression: xExpression, yExpression: yExpression, variable: t
            )
            if name == "nested-parametric" || name == "nested-polar"
                || name == "holdout-polynomial-rational-parametric"
                || name == "holdout-polynomial-rational-polar" {
                func timedCandidate(reusingParentDerivativeBound: Bool) -> (CurveSamplingResult, Double) {
                    let start = ContinuousClock.now
                    let sampled = AdaptiveCurveSampler().sample(
                        request,
                        using: adapter.capability,
                        enableCoordinatePairDerivativeBoundReuseForBenchmark: reusingParentDerivativeBound
                    ).result
                    return (sampled, seconds(start.duration(to: .now)) * 1_000)
                }
                for _ in 0..<5 {
                    _ = timedCandidate(reusingParentDerivativeBound: false)
                    _ = timedCandidate(reusingParentDerivativeBound: true)
                }
                var baselineTimes: [Double] = []
                var candidateTimes: [Double] = []
                var candidateResult = result
                for index in 0..<31 {
                    let candidateFirst = index.isMultiple(of: 2)
                    let first = timedCandidate(reusingParentDerivativeBound: candidateFirst)
                    let second = timedCandidate(reusingParentDerivativeBound: !candidateFirst)
                    if candidateFirst {
                        candidateResult = first.0
                        candidateTimes.append(first.1)
                        baselineTimes.append(second.1)
                    } else {
                        baselineTimes.append(first.1)
                        candidateResult = second.0
                        candidateTimes.append(second.1)
                    }
                }
                let baselineRecorder = AdaptiveCurveSamplingWorkRecorder()
                let baselineRecorded = AdaptiveCurveSampler().sample(
                    request, using: adapter.capability, workRecorder: baselineRecorder
                ).result
                let candidateRecorder = AdaptiveCurveSamplingWorkRecorder()
                let recordedCandidate = AdaptiveCurveSampler().sample(
                    request,
                    using: adapter.capability,
                    workRecorder: candidateRecorder,
                    enableCoordinatePairDerivativeBoundReuseForBenchmark: true
                ).result
                let baselineSorted = baselineTimes.sorted()
                let candidateSorted = candidateTimes.sorted()
                let baselineMedian = baselineSorted[baselineSorted.count / 2]
                let candidateMedian = candidateSorted[candidateSorted.count / 2]
                let candidateError = denseEmpiricalParametricPolylineError(
                    candidateResult.segments, domain: domain, function: referencePoint
                )
                let candidateBound = conditionalParametricPolylineChordBound(
                    candidateResult.segments, xExpression: xExpression, yExpression: yExpression, variable: t
                )
                print("COORDINATE_PAIR_DERIVATIVE_REUSE fixture=\(name) epsilon=\(tolerance) baseline_median_ms=\(baselineMedian) candidate_median_ms=\(candidateMedian) speedup=\(baselineMedian / candidateMedian) baseline_Jet_calls=\(baselineRecorder.intervalSecondDerivativeCalls) candidate_Jet_calls=\(candidateRecorder.intervalSecondDerivativeCalls) candidate_cache_reuses=\(candidateRecorder.intervalSecondDerivativeCacheReuses) baseline_N=\(baselineRecorded.segments.reduce(0) { $0 + $1.samples.count }) candidate_N=\(recordedCandidate.segments.reduce(0) { $0 + $1.samples.count }) candidate_evals=\(recordedCandidate.evaluationCount) candidate_refinements=\(recordedCandidate.refinementCount) candidate_scan_E=\(candidateError) candidate_bound=\(candidateBound?.maximum as Any) candidate_status=\(candidateResult.status)")
                print("COORDINATE_PAIR_DERIVATIVE_REUSE_RAW fixture=\(name) epsilon=\(tolerance) baseline_ms=\(baselineTimes) candidate_ms=\(candidateTimes)")
                if name == "nested-parametric" || name == "nested-polar" {
                    #expect(candidateRecorder.intervalSecondDerivativeCacheReuses > 0)
                }
                #expect(candidateRecorder.intervalSecondDerivativeCalls <= baselineRecorder.intervalSecondDerivativeCalls)
                #expect(baselineRecorded == result)
                #expect(recordedCandidate == baselineRecorded)
                #expect(recordedCandidate == candidateResult)
                #expect(candidateResult.status == .completed)
                #expect(parameterCoverage(candidateResult.segments, domain: domain) == 1)
                #expect(candidateError <= tolerance)
                #expect(candidateBound != nil)
                if let candidateBound { #expect(candidateBound.maximum <= tolerance) }
                if tolerance == 0.025 && (name == "nested-parametric" || name == "nested-polar") {
                    let xRange = try SamplingDomain(lowerBound: -1.5, upperBound: 1.5)
                    let yRange = try SamplingDomain(lowerBound: -1.5, upperBound: 1.5)
                    let viewportCases: [(String, SamplingViewport)] = [
                        ("landscape", try SamplingViewport(xRange: xRange, yRange: yRange, pixelWidth: 800, pixelHeight: 600)),
                        ("portrait", try SamplingViewport(xRange: xRange, yRange: yRange, pixelWidth: 400, pixelHeight: 1_000)),
                    ]
                    for (viewportName, viewport) in viewportCases {
                        let viewportRequest = try CurveSamplingRequest(
                            sourceBasis: SamplingSourceBasis(
                                sourceIdentity: UUID(),
                                revision: UInt64(10_000 + fixtureIndex * 10 + qualityIndex)
                            ),
                            definition: definition,
                            independentVariable: t,
                            domain: domain,
                            domainCondition: nil,
                            quality: quality,
                            budget: request.budget,
                            viewport: viewport
                        )
                        func timedViewportCandidate(reusingParentDerivativeBound: Bool) -> (CurveSamplingResult, Double) {
                            let start = ContinuousClock.now
                            let sampled = AdaptiveCurveSampler().sample(
                                viewportRequest,
                                using: adapter.capability,
                                enableCoordinatePairDerivativeBoundReuseForBenchmark: reusingParentDerivativeBound
                            ).result
                            return (sampled, seconds(start.duration(to: .now)) * 1_000)
                        }
                        for _ in 0..<5 {
                            _ = timedViewportCandidate(reusingParentDerivativeBound: false)
                            _ = timedViewportCandidate(reusingParentDerivativeBound: true)
                        }
                        var viewportBaselineTimes: [Double] = []
                        var viewportCandidateTimes: [Double] = []
                        var viewportCandidateResult: CurveSamplingResult?
                        for pairIndex in 0..<31 {
                            let candidateFirst = pairIndex.isMultiple(of: 2)
                            let first = timedViewportCandidate(reusingParentDerivativeBound: candidateFirst)
                            let second = timedViewportCandidate(reusingParentDerivativeBound: !candidateFirst)
                            if candidateFirst {
                                viewportCandidateResult = first.0
                                viewportCandidateTimes.append(first.1)
                                viewportBaselineTimes.append(second.1)
                            } else {
                                viewportBaselineTimes.append(first.1)
                                viewportCandidateResult = second.0
                                viewportCandidateTimes.append(second.1)
                            }
                        }
                        let viewportBaselineRecorder = AdaptiveCurveSamplingWorkRecorder()
                        let viewportBaseline = AdaptiveCurveSampler().sample(
                            viewportRequest,
                            using: adapter.capability,
                            workRecorder: viewportBaselineRecorder
                        ).result
                        let viewportCandidateRecorder = AdaptiveCurveSamplingWorkRecorder()
                        let viewportRecordedCandidate = AdaptiveCurveSampler().sample(
                            viewportRequest,
                            using: adapter.capability,
                            workRecorder: viewportCandidateRecorder,
                            enableCoordinatePairDerivativeBoundReuseForBenchmark: true
                        ).result
                        guard let viewportCandidateResult else {
                            Issue.record("viewport candidate produced no timing result")
                            continue
                        }
                        let pixelError = denseEmpiricalParametricPixelError(
                            viewportCandidateResult.segments,
                            viewport: viewport,
                            function: referencePoint
                        )
                        let pixelBound = conditionalParametricPixelChordBound(
                            viewportCandidateResult.segments,
                            xExpression: xExpression,
                            yExpression: yExpression,
                            variable: t,
                            viewport: viewport
                        )
                        print("COORDINATE_PAIR_VIEWPORT_REUSE fixture=\(name) viewport=\(viewportName) baseline_median_ms=\(viewportBaselineTimes.sorted()[15]) candidate_median_ms=\(viewportCandidateTimes.sorted()[15]) baseline_Jet_calls=\(viewportBaselineRecorder.intervalSecondDerivativeCalls) candidate_Jet_calls=\(viewportCandidateRecorder.intervalSecondDerivativeCalls) cache_reuses=\(viewportCandidateRecorder.intervalSecondDerivativeCacheReuses) baseline_N=\(viewportBaseline.segments.reduce(0) { $0 + $1.samples.count }) candidate_N=\(viewportRecordedCandidate.segments.reduce(0) { $0 + $1.samples.count }) scan_pixel_E=\(pixelError) conditional_pixel_bound=\(pixelBound?.maximum as Any) status=\(viewportCandidateResult.status)")
                        print("COORDINATE_PAIR_VIEWPORT_REUSE_RAW fixture=\(name) viewport=\(viewportName) baseline_ms=\(viewportBaselineTimes) candidate_ms=\(viewportCandidateTimes)")
                        #expect(viewportCandidateRecorder.intervalSecondDerivativeCacheReuses > 0)
                        #expect(viewportCandidateRecorder.intervalSecondDerivativeCalls < viewportBaselineRecorder.intervalSecondDerivativeCalls)
                        #expect(viewportRecordedCandidate == viewportBaseline)
                        #expect(viewportRecordedCandidate == viewportCandidateResult)
                        #expect(viewportCandidateResult.status == .completed)
                        #expect(parameterCoverage(viewportCandidateResult.segments, domain: domain) == 1)
                        #expect(pixelError <= quality.maximumPixelDeviation)
                        #expect(pixelBound != nil)
                        if let pixelBound { #expect(pixelBound.maximum <= quality.maximumPixelDeviation) }
                    }
                }
            }
            print("NESTED_INTERVAL_BOUND_WORK fixture=\(name) epsilon=\(tolerance) status=\(result.status) N=\(points) evals=\(result.evaluationCount) refinements=\(result.refinementCount) chords=\(chords.count) direct_bound_calls=\(expected.1) internal_curvature_requests=\(workRecorder.curvatureBoundRequests) internal_interval_jet_calls=\(workRecorder.intervalSecondDerivativeCalls) parent_bound_candidates=\(workRecorder.parentBoundInheritanceCandidates) parent_bound_reuses=\(workRecorder.parentBoundReuses) parent_bound_recomputations=\(workRecorder.parentBoundRecomputations) parent_bound_fallback_uses=\(workRecorder.parentBoundFallbackUses) scalar_evaluator_calls=\(workRecorder.scalarEvaluatorCalls) condition_evaluator_calls=\(workRecorder.conditionEvaluatorCalls) scalar_evaluator_median_ms=\(scalarEvaluatorMedianMS) condition_evaluator_median_ms=\(conditionEvaluatorMedianMS) interval_jet_median_ms=\(intervalJetMedianMS) curvature_bounds_inclusive_median_ms=\(curvatureBoundsMedianMS) affine_cusp_root_planning_median_ms=\(cuspRootPlanningMedianMS) sampler_median_ms=\(samplerMedian) sampler_p95_ms=\(samplerP95) sampler_thread_cpu_median_ms=\(samplerThreadCPUMedian) sampler_thread_cpu_p95_ms=\(samplerThreadCPUP95) instrumented_sampler_median_ms=\(instrumentedMedianMS) instrumented_sampler_p95_ms=\(instrumentedP95MS) instrumentation_overhead_ratio=\(instrumentedMedianMS / samplerMedian) direct_bound_pass_median_ms=\(boundMedian) direct_bound_pass_p95_ms=\(boundP95) bound_calls_per_chord=2 bound_time_over_sampler=\(boundMedian / samplerMedian) scan_E=\(scanError) conditional_bound=\(conditionalBound?.maximum as Any) checksum=\(checksum)")
            print("NESTED_INTERVAL_BOUND_WORK_RAW fixture=\(name) sampler_ms=\(samplerDurations) sampler_thread_cpu_ms=\(samplerThreadCPUDurations) instrumented_sampler_ms=\(instrumentedDurations) bound_ms=\(boundDurations)")
            var processUsage = rusage()
            let peakRSS = getrusage(RUSAGE_SELF, &processUsage) == 0 ? processUsage.ru_maxrss : -1
            print("NESTED_INTERVAL_BOUND_PROCESS_RSS fixture=\(name) epsilon=\(tolerance) peak_rss_bytes=\(peakRSS) scope=single-filtered-test-process")
            #expect(result.status == .completed)
            #expect(parameterCoverage(result.segments, domain: domain) == 1)
            #expect(expected.1 == chords.count * 2)
            #expect(checksum.isFinite)
            #expect(scanError <= tolerance)
            #expect(conditionalBound != nil)
            if let conditionalBound { #expect(conditionalBound.maximum <= tolerance) }
        }
    }
}

@Test func printsNestedScalarProfilerTimerReconciliationProbe() throws {
    let environment = ProcessInfo.processInfo.environment
    let mode = environment["PLANE_PROFILE_MODE"] ?? "none"
    let repetitions = max(1, Int(environment["PLANE_PROFILE_REPETITIONS"] ?? "1") ?? 1)
    let startDelayMilliseconds = max(0, Int(environment["PLANE_PROFILE_START_DELAY_MS"] ?? "0") ?? 0)
    guard mode == "none" || mode == "work-recorder" else {
        fatalError("unsupported PLANE_PROFILE_MODE: \(mode)")
    }

    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let parameter = try scope.symbol(for: declaration)
    let variable = Expr.symbol(parameter)
    func rational(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func power(_ lhs: Expr, _ exponent: Int64) throws -> Expr {
        .binary(.power, lhs, try rational(exponent))
    }
    let inner = add(
        multiply(try rational(37), try power(variable, 3)),
        multiply(try rational(7, 10), .sine(multiply(try rational(17), variable)))
    )
    let phase = add(
        multiply(try rational(57), variable),
        multiply(try rational(6), .sine(add(
            multiply(try rational(13), try power(variable, 2)),
            multiply(try rational(2), .cosine(inner))
        )))
    )
    let expression = Expr.cosine(phase)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: expression,
        independentVariable: parameter,
        domain: SamplingDomain(lowerBound: 0, upperBound: 1),
        domainCondition: nil,
        quality: .highQuality,
        budget: SamplingBudget(maximumSubdivisions: 20_000, maximumEvaluations: 40_000, maximumSubdivisionDepth: 24)
    )
    let adapter = PlaneScalarSamplingAdapter(revision: 404)
    let engine = SamplingEngine()
    let baseCapability = adapter.capability
    let clock = ContinuousClock()
    let independentlyTimedEvaluator = SamplingProbeDuration()
    let capability = SamplingEvaluationCapability(
        revision: baseCapability.revision,
        method: baseCapability.method,
        evaluate: { expression, binding, value in
            let start = clock.now
            let cpuStart = currentThreadCPUSeconds()
            let result = baseCapability.evaluate(expression, binding: binding, value: value)
            let elapsed = start.duration(to: clock.now).components
            let cpuElapsed = currentThreadCPUSeconds() - cpuStart
            independentlyTimedEvaluator.add(
                wall: Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18,
                cpu: cpuElapsed
            )
            return result
        },
        evaluateCondition: { condition, binding, value in
            baseCapability.evaluate(condition, binding: binding, value: value)
        }
    )
    for _ in 0..<3 { _ = try engine.sample(request, using: capability) }
    if startDelayMilliseconds > 0 {
        Thread.sleep(forTimeInterval: Double(startDelayMilliseconds) / 1_000)
    }

    var totalSamplerSeconds = 0.0
    var totalSamplerCPUSeconds = 0.0
    var totalScalarEvaluatorSeconds = 0.0
    var finalResult: CurveSamplingResult?
    for _ in 0..<repetitions {
        let startedAt = ProcessInfo.processInfo.systemUptime
        let cpuStartedAt = currentThreadCPUSeconds()
        let result: CurveSamplingResult
        if mode == "work-recorder" {
            let recorder = AdaptiveCurveSamplingWorkRecorder()
            result = AdaptiveCurveSampler().sample(
                request,
                using: capability,
                workRecorder: recorder
            ).result
            totalScalarEvaluatorSeconds += recorder.scalarEvaluatorSeconds
        } else {
            result = try engine.sample(request, using: capability)
        }
        totalSamplerSeconds += ProcessInfo.processInfo.systemUptime - startedAt
        totalSamplerCPUSeconds += currentThreadCPUSeconds() - cpuStartedAt
        guard result.status == .completed,
              result.evaluationCount == 1_775,
              result.refinementCount == 1_758 else {
            fatalError("profiler reconciliation output signature changed")
        }
        finalResult = result
    }

    guard let finalResult else { fatalError("profiler reconciliation produced no result") }
    let pointCount = finalResult.segments.reduce(0) { $0 + $1.samples.count }
    guard pointCount == 1_775 else { fatalError("profiler reconciliation point count changed") }
    let evaluatorTotals = independentlyTimedEvaluator.totals
    print("PLANE_PROFILE_RECONCILIATION mode=\(mode) repetitions=\(repetitions) points=\(pointCount) evaluations=\(finalResult.evaluationCount) refinements=\(finalResult.refinementCount) total_sampler_wall_ms=\(totalSamplerSeconds * 1_000) total_sampler_cpu_ms=\(totalSamplerCPUSeconds * 1_000) total_recorded_scalar_wall_ms=\(totalScalarEvaluatorSeconds * 1_000) independent_evaluator_wall_ms=\(evaluatorTotals.wall * 1_000) independent_evaluator_cpu_ms=\(evaluatorTotals.cpu * 1_000)")
}

@Test func printsNestedProfilerClockInstrumentationCostProbe() {
    let repetitions = max(1, Int(ProcessInfo.processInfo.environment["PLANE_PROFILE_REPETITIONS"] ?? "100") ?? 100)
    let loops = repetitions * 1_775
    let clock = ContinuousClock()
    let accumulated = SamplingProbeDuration()
    let totalWallStart = clock.now
    let totalCPUStart = currentThreadCPUSeconds()
    for _ in 0..<loops {
        let wallStart = clock.now
        let cpuStart = currentThreadCPUSeconds()
        let wallElapsed = wallStart.duration(to: clock.now).components
        let cpuElapsed = currentThreadCPUSeconds() - cpuStart
        accumulated.add(
            wall: Double(wallElapsed.seconds) + Double(wallElapsed.attoseconds) / 1e18,
            cpu: cpuElapsed
        )
    }
    let totalWall = totalWallStart.duration(to: clock.now).components
    let totalCPU = currentThreadCPUSeconds() - totalCPUStart
    let measured = accumulated.totals
    print("PLANE_PROFILE_CLOCK_CALIBRATION loops=\(loops) measured_callback_wall_ms=\(measured.wall * 1_000) measured_callback_cpu_ms=\(measured.cpu * 1_000) whole_loop_wall_ms=\((Double(totalWall.seconds) + Double(totalWall.attoseconds) / 1e18) * 1_000) whole_loop_cpu_ms=\(totalCPU * 1_000)")
    #expect(loops == repetitions * 1_775)
}

@Test func printsSystemUptimeEvaluatorTimerCalibrationProbe() {
    let repetitions = max(1, Int(ProcessInfo.processInfo.environment["PLANE_PROFILE_REPETITIONS"] ?? "100") ?? 100)
    let loops = repetitions * 1_775
    var recordedElapsed = 0.0
    let outerWallStart = ProcessInfo.processInfo.systemUptime
    let outerCPUStart = currentThreadCPUSeconds()
    for _ in 0..<loops {
        let startedAt = ProcessInfo.processInfo.systemUptime
        samplingProbeNoOpEvaluator()
        recordedElapsed += ProcessInfo.processInfo.systemUptime - startedAt
    }
    let totalWall = ProcessInfo.processInfo.systemUptime - outerWallStart
    let totalCPU = currentThreadCPUSeconds() - outerCPUStart
    print("PLANE_PROFILE_SYSTEM_UPTIME_CALIBRATION loops=\(loops) recorded_elapsed_ms=\(recordedElapsed * 1_000) per_callback_us=\(recordedElapsed * 1_000_000 / Double(loops)) whole_loop_wall_ms=\(totalWall * 1_000) whole_loop_cpu_ms=\(totalCPU * 1_000)")
    #expect(loops == repetitions * 1_775)
}

@Test func printsNestedParametricAndPolarHoldoutFrontier() throws {
    let (scope0, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope0.symbol(for: declaration)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    func number(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    let angle4 = multiply(try number(4), .symbol(t))
    let angle5 = multiply(try number(5), .symbol(t))
    let nestedPhase = add(multiply(try number(28), .symbol(t)),
        multiply(try number(7, 10), .sine(add(multiply(try number(11), .symbol(t)), .cosine(angle5)))))
    let modulation = multiply(try number(3, 25), .cosine(nestedPhase))
    let parametricX = add(.cosine(angle4), modulation)
    let parametricY = add(.sine(angle4), multiply(try number(3, 25), .sine(nestedPhase)))
    let parametric: CurveSamplingDefinition = .parametric(x: parametricX, y: parametricY)
    let polarPhase = add(multiply(try number(23), .symbol(t)),
        multiply(try number(1, 2), .sine(add(multiply(try number(8), .symbol(t)), .cosine(multiply(try number(3), .symbol(t)))))))
    let polarRadius = add(try number(1), multiply(try number(11, 50), .cosine(polarPhase)))
    let polar: CurveSamplingDefinition = .polar(radius: polarRadius)
    let polarX = multiply(polarRadius, .cosine(.symbol(t)))
    let polarY = multiply(polarRadius, .sine(.symbol(t)))
    let fixtures: [(String, CurveSamplingDefinition, Expr, Expr, (Double) -> (Double, Double))] = [
        ("nested-parametric-modulated-loop", parametric, parametricX, parametricY, { value in
            let phase = 28 * value + 0.7 * sin(11 * value + cos(5 * value))
            return (cos(4 * value) + 0.12 * cos(phase), sin(4 * value) + 0.12 * sin(phase))
        }),
        ("nested-polar-modulated-radius", polar, polarX, polarY, { value in
            let radius = 1 + 0.22 * cos(23 * value + 0.5 * sin(8 * value + cos(3 * value)))
            return (radius * cos(value), radius * sin(value))
        }),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 381)
    let engine = SamplingEngine()
    let qualityTolerance: [(SamplingQuality, Double)] = [
        (.interactivePreview, 0.45), (.standard, 0.12), (.highQuality, 0.025),
    ]

    for (name, definition, xExpression, yExpression, function) in fixtures {
        for (quality, tolerance) in qualityTolerance {
            let request = try CurveSamplingRequest(
                sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(qualityTolerance.firstIndex { $0.0 == quality }! + 1)),
                definition: definition,
                independentVariable: t,
                domain: domain,
                domainCondition: nil,
                quality: quality,
                budget: SamplingBudget(maximumSubdivisions: 20_000, maximumEvaluations: 40_000, maximumSubdivisionDepth: 24)
            )
            for _ in 0..<5 { _ = try engine.sample(request, using: adapter.capability) }
            var durations: [Double] = []
            var sampled: CurveSamplingResult?
            for _ in 0..<31 {
                let start = ContinuousClock.now
                sampled = try engine.sample(request, using: adapter.capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let result = sampled else { Issue.record("nested holdout produced no result: \(name), \(quality)"); continue }
            let error = denseEmpiricalParametricPolylineError(result.segments, domain: domain, function: function)
            let conditionalBound = conditionalParametricPolylineChordBound(
                result.segments, xExpression: xExpression, yExpression: yExpression, variable: t
            )
            var boundAnalysisChecksum = 0.0
            for _ in 0..<3 {
                boundAnalysisChecksum += conditionalParametricPolylineChordBound(
                    result.segments, xExpression: xExpression, yExpression: yExpression, variable: t
                )?.maximum ?? .infinity
            }
            var boundDurations: [Double] = []
            for _ in 0..<21 {
                let start = ContinuousClock.now
                let repeatedBound = conditionalParametricPolylineChordBound(
                    result.segments, xExpression: xExpression, yExpression: yExpression, variable: t
                )
                boundDurations.append(seconds(start.duration(to: .now)))
                boundAnalysisChecksum += repeatedBound?.maximum ?? .infinity
            }
            let coverage = parameterCoverage(result.segments, domain: domain)
            let pointCount = result.segments.reduce(0) { $0 + $1.samples.count }
            let sorted = durations.sorted()
            let median = sorted[sorted.count / 2]
            let p95 = sorted[Int(ceil(0.95 * Double(sorted.count))) - 1]
            let sortedBoundDurations = boundDurations.sorted()
            let boundMedian = sortedBoundDurations[sortedBoundDurations.count / 2]
            let boundP95 = sortedBoundDurations[Int(ceil(0.95 * Double(sortedBoundDurations.count))) - 1]
            print("NESTED_CURVE_HOLDOUT fixture=\(name) quality=\(quality.rawValue) median_ms=\(median * 1_000) p95_ms=\(p95 * 1_000) bound_analysis_median_ms=\(boundMedian * 1_000) bound_analysis_p95_ms=\(boundP95 * 1_000) bound_analysis_checksums=\(boundAnalysisChecksum) interval_coordinate_analyses=\((conditionalBound?.chordCount ?? 0) * 2) evals=\(result.evaluationCount) points=\(pointCount) refinements=\(result.refinementCount) empirical_error=\(error) conditional_chord_bound=\(conditionalBound?.maximum as Any) conditional_chords=\(conditionalBound?.chordCount as Any) bound_meets_target=\(conditionalBound.map { $0.maximum <= tolerance } as Any) parameter_coverage=\(coverage) segments=\(result.segments.count) status=\(result.status)")
            print("NESTED_CURVE_HOLDOUT_RAW fixture=\(name) quality=\(quality.rawValue) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(result.evaluationCount <= request.budget.maximumEvaluations)
            #expect(coverage == 1)
            #expect(error.isFinite)
            #expect(error <= tolerance)
            #expect(conditionalBound != nil)
            if let conditionalBound {
                #expect(error <= conditionalBound.maximum + 1e-9)
            }
            #expect(result.status == .completed)
        }
    }
}

@Test func intervalChordBoundsFailClosedAtSingularAndPartiallyDefinedIntervals() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let one = Expr.number(try ExactNumber(numerator: 1))
    let reciprocal = Expr.binary(.divide, one, .symbol(t))
    let squareRoot = Expr.unary(.squareRoot, .symbol(t))

    #expect(IntervalSecondDerivativeBound.maximumMagnitude(of: reciprocal, variable: t, over: -1...1) == nil)
    #expect(IntervalSecondDerivativeBound.maximumMagnitude(of: squareRoot, variable: t, over: -1...1) == nil)

    let reciprocalInterior = IntervalSecondDerivativeBound.maximumMagnitude(
        of: reciprocal, variable: t, over: 0.5...1
    )
    let squareRootInterior = IntervalSecondDerivativeBound.maximumMagnitude(
        of: squareRoot, variable: t, over: 0.25...1
    )
    #expect(reciprocalInterior != nil)
    #expect(squareRootInterior != nil)
    if let reciprocalInterior { #expect(reciprocalInterior >= 16) }
    if let squareRootInterior { #expect(squareRootInterior >= 2) }
}

@Test func validatesNestedParametricAndPolarConditionalChordBoundsOnPhaseHoldout() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    func number(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    let shiftedInnerPhase = add(multiply(try number(7), .symbol(t)), try number(13, 100))
    let parametricPhase = add(multiply(try number(31), .symbol(t)),
        multiply(try number(61, 100), .sine(add(multiply(try number(9), .symbol(t)), .cosine(shiftedInnerPhase)))))
    let parametricX = add(.cosine(multiply(try number(3), .symbol(t))),
        multiply(try number(9, 100), .cosine(parametricPhase)))
    let parametricY = add(.sine(multiply(try number(3), .symbol(t))),
        multiply(try number(9, 100), .sine(parametricPhase)))
    let shiftedPolarPhase = add(multiply(try number(4), .symbol(t)), try number(1, 5))
    let polarPhase = add(multiply(try number(19), .symbol(t)),
        multiply(try number(43, 100), .sine(add(multiply(try number(7), .symbol(t)), .cosine(shiftedPolarPhase)))))
    let polarRadius = add(try number(1), multiply(try number(9, 50), .cosine(polarPhase)))
    let fixtures: [(String, CurveSamplingDefinition, Expr, Expr, (Double) -> (Double, Double))] = [
        ("phase-shifted-parametric", .parametric(x: parametricX, y: parametricY), parametricX, parametricY, { value in
            let phase = 31 * value + 0.61 * sin(9 * value + cos(7 * value + 0.13))
            return (cos(3 * value) + 0.09 * cos(phase), sin(3 * value) + 0.09 * sin(phase))
        }),
        ("phase-shifted-polar", .polar(radius: polarRadius),
         multiply(polarRadius, .cosine(.symbol(t))), multiply(polarRadius, .sine(.symbol(t))), { value in
            let radius = 1 + 0.18 * cos(19 * value + 0.43 * sin(7 * value + cos(4 * value + 0.2)))
            return (radius * cos(value), radius * sin(value))
        }),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 385)
    let engine = SamplingEngine()
    for (index, fixture) in fixtures.enumerated() {
        let (name, definition, xExpression, yExpression, reference) = fixture
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(index + 1)),
            definition: definition,
            independentVariable: t,
            domain: domain,
            domainCondition: nil,
            quality: .highQuality,
            budget: SamplingBudget(maximumSubdivisions: 20_000, maximumEvaluations: 40_000, maximumSubdivisionDepth: 24)
        )
        let result = try engine.sample(request, using: adapter.capability)
        let scanError = denseEmpiricalParametricPolylineError(result.segments, domain: domain, function: reference)
        let bound = conditionalParametricPolylineChordBound(
            result.segments, xExpression: xExpression, yExpression: yExpression, variable: t
        )
        var boundAnalysisChecksum = 0.0
        for _ in 0..<3 {
            boundAnalysisChecksum += conditionalParametricPolylineChordBound(
                result.segments, xExpression: xExpression, yExpression: yExpression, variable: t
            )?.maximum ?? .infinity
        }
        var boundDurations: [Double] = []
        for _ in 0..<21 {
            let start = ContinuousClock.now
            let repeatedBound = conditionalParametricPolylineChordBound(
                result.segments, xExpression: xExpression, yExpression: yExpression, variable: t
            )
            boundDurations.append(seconds(start.duration(to: .now)))
            boundAnalysisChecksum += repeatedBound?.maximum ?? .infinity
        }
        let sortedBoundDurations = boundDurations.sorted()
        let boundMedian = sortedBoundDurations[sortedBoundDurations.count / 2]
        let boundP95 = sortedBoundDurations[Int(ceil(0.95 * Double(sortedBoundDurations.count))) - 1]
        let coverage = parameterCoverage(result.segments, domain: domain)
        print("NESTED_CURVE_PHASE_HOLDOUT fixture=\(name) evals=\(result.evaluationCount) points=\(result.segments.reduce(0) { $0 + $1.samples.count }) scan_error=\(scanError) conditional_bound=\(bound?.maximum as Any) conditional_chords=\(bound?.chordCount as Any) interval_coordinate_analyses=\((bound?.chordCount ?? 0) * 2) bound_analysis_median_ms=\(boundMedian * 1_000) bound_analysis_p95_ms=\(boundP95 * 1_000) bound_analysis_checksums=\(boundAnalysisChecksum) bound_meets_target=\(bound.map { $0.maximum <= 0.025 } as Any) coverage=\(coverage) status=\(result.status)")
        #expect(result.status == .completed)
        #expect(coverage == 1)
        #expect(bound != nil)
        if let bound {
            #expect(scanError <= bound.maximum + 1e-9)
        }
    }
}

@Test func nestedParametricAndPolarBoundsHoldWithIndependentClosedFormEvaluator() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    func number(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    let shiftedInner = add(multiply(try number(7), .symbol(t)), try number(13, 100))
    let parametricPhase = add(multiply(try number(31), .symbol(t)),
        multiply(try number(61, 100), .sine(add(multiply(try number(9), .symbol(t)), .cosine(shiftedInner)))))
    let parametricX = add(.cosine(multiply(try number(3), .symbol(t))),
        multiply(try number(9, 100), .cosine(parametricPhase)))
    let parametricY = add(.sine(multiply(try number(3), .symbol(t))),
        multiply(try number(9, 100), .sine(parametricPhase)))
    let polarShift = add(multiply(try number(4), .symbol(t)), try number(1, 5))
    let polarPhase = add(multiply(try number(19), .symbol(t)),
        multiply(try number(43, 100), .sine(add(multiply(try number(7), .symbol(t)), .cosine(polarShift)))))
    let polarRadius = add(try number(1), multiply(try number(9, 50), .cosine(polarPhase)))
    let polarX = multiply(polarRadius, .cosine(.symbol(t)))
    let polarY = multiply(polarRadius, .sine(.symbol(t)))

    let fixtures: [(String, CurveSamplingDefinition, Expr, Expr,
                    @Sendable (Expr, Double) -> Double?,
                    @Sendable (Double) -> (Double, Double))] = [
        ("independent-phase-parametric", .parametric(x: parametricX, y: parametricY), parametricX, parametricY,
         { expression, value in
            let phase = 31 * value + (61.0 / 100.0) * sin(9 * value + cos(7 * value + 13.0 / 100.0))
            if expression == parametricX { return cos(3 * value) + (9.0 / 100.0) * cos(phase) }
            if expression == parametricY { return sin(3 * value) + (9.0 / 100.0) * sin(phase) }
            return nil
         },
         { value in
            let phase = 31 * value + (61.0 / 100.0) * sin(9 * value + cos(7 * value + 13.0 / 100.0))
            return (cos(3 * value) + (9.0 / 100.0) * cos(phase),
                    sin(3 * value) + (9.0 / 100.0) * sin(phase))
         }),
        ("independent-phase-polar", .polar(radius: polarRadius), polarX, polarY,
         { expression, value in
            guard expression == polarRadius else { return nil }
            let phase = 19 * value + (43.0 / 100.0) * sin(7 * value + cos(4 * value + 1.0 / 5.0))
            return 1 + (9.0 / 50.0) * cos(phase)
         },
         { value in
            let phase = 19 * value + (43.0 / 100.0) * sin(7 * value + cos(4 * value + 1.0 / 5.0))
            let radius = 1 + (9.0 / 50.0) * cos(phase)
            return (radius * cos(value), radius * sin(value))
         }),
    ]

    let production = PlaneScalarSamplingAdapter(revision: 390).capability
    let engine = SamplingEngine()
    for (index, fixture) in fixtures.enumerated() {
        let (name, definition, xExpression, yExpression, independentEvaluate, reference) = fixture
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(index + 1)),
            definition: definition,
            independentVariable: t,
            domain: domain,
            domainCondition: nil,
            quality: .highQuality,
            budget: SamplingBudget(maximumSubdivisions: 20_000, maximumEvaluations: 40_000,
                                   maximumSubdivisionDepth: 24)
        )
        let analytical = SamplingEvaluationCapability(revision: UInt64(index + 100),
            method: "independent-closed-form-holdout") { expression, variable, value in
                guard variable == t else { return .unsupported("unexpected binding") }
                if let evaluated = independentEvaluate(expression, value) { return .value(evaluated) }
                return .unsupported("expression is outside the analytic holdout")
            }
        let productionResult = try engine.sample(request, using: production)
        let independentResult = try engine.sample(request, using: analytical)
        let productionCoverage = parameterCoverage(productionResult.segments, domain: domain)
        let independentCoverage = parameterCoverage(independentResult.segments, domain: domain)
        let productionSamples = productionResult.segments.flatMap(\.samples)
        let independentSamples = independentResult.segments.flatMap(\.samples)
        let coordinateDifference: Double
        if productionSamples.count == independentSamples.count {
            coordinateDifference = zip(productionSamples, independentSamples).map { lhs, rhs in
                max(abs(lhs.x - rhs.x), abs(lhs.y - rhs.y))
            }.max() ?? 0
        } else {
            coordinateDifference = .infinity
        }
        let bound = conditionalParametricPolylineChordBound(
            independentResult.segments, xExpression: xExpression, yExpression: yExpression, variable: t
        )
        let independentError = denseEmpiricalParametricPolylineError(
            independentResult.segments, domain: domain, function: reference
        )
        print("INDEPENDENT_EVALUATOR_CURVE fixture=\(name) prod_status=\(productionResult.status) analytic_status=\(independentResult.status) prod_evals=\(productionResult.evaluationCount) analytic_evals=\(independentResult.evaluationCount) prod_samples=\(productionSamples.count) analytic_samples=\(independentSamples.count) max_coordinate_delta=\(coordinateDifference) prod_coverage=\(productionCoverage) analytic_coverage=\(independentCoverage) independent_scan_error=\(independentError) expression_conditional_bound=\(bound?.maximum as Any) bound_chords=\(bound?.chordCount as Any)")

        #expect(productionResult.status == .completed)
        #expect(independentResult.status == .completed)
        #expect(productionCoverage == 1)
        #expect(independentCoverage == 1)
        #expect(productionSamples.count == independentSamples.count)
        #expect(coordinateDifference <= 1e-12)
        #expect(bound != nil)
        if let bound { #expect(independentError <= bound.maximum + 1e-9) }
    }
}

@Test func printsMixedNestedPiecewiseCurveHoldoutFrontier() throws {
    let (scope0, xDeclaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope0.symbol(for: xDeclaration)
    let (scope1, tDeclaration) = try scope0.addingDeclaration(named: "t")
    let t = try scope1.symbol(for: tDeclaration)
    let (scope2, thetaDeclaration) = try scope1.addingDeclaration(named: "theta")
    let theta = try scope2.symbol(for: thetaDeclaration)
    func number(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }

    let explicitDomain = try SamplingDomain(lowerBound: -1, upperBound: 1)
    let angularDomain = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    let explicitPhase = multiply(try number(12), .sine(multiply(try number(7), .sine(multiply(try number(5), .symbol(x))))))
    let explicitExpression = Expr.cosine(explicitPhase)

    let parametricCarrier = multiply(try number(4), .symbol(t))
    let parametricNestedPhase = add(multiply(try number(28), .symbol(t)),
        multiply(try number(7, 10), .sine(add(multiply(try number(11), .symbol(t)), .cosine(multiply(try number(5), .symbol(t)))))))
    let parametricDefinition: CurveSamplingDefinition = .parametric(
        x: add(.cosine(parametricCarrier), multiply(try number(3, 25), .cosine(parametricNestedPhase))),
        y: add(.sine(parametricCarrier), multiply(try number(3, 25), .sine(parametricNestedPhase)))
    )

    let polarPhase = add(multiply(try number(23), .symbol(theta)),
        multiply(try number(1, 2), .sine(add(multiply(try number(8), .symbol(theta)), .cosine(multiply(try number(3), .symbol(theta)))))))
    let polarDefinition: CurveSamplingDefinition = .polar(radius:
        add(try number(1), multiply(try number(11, 50), .cosine(polarPhase)))
    )

    let branches = [
        PiecewiseCurveBranch(definition: .explicit(explicitExpression), independentVariable: x,
            domain: explicitDomain, domainCondition: nil),
        PiecewiseCurveBranch(definition: parametricDefinition, independentVariable: t,
            domain: angularDomain, domainCondition: nil),
        PiecewiseCurveBranch(definition: polarDefinition, independentVariable: theta,
            domain: angularDomain, domainCondition: nil),
    ]
    let references: [(Double) -> (Double, Double)] = [
        { value in (value, cos(12 * sin(7 * sin(5 * value)))) },
        { value in
            let phase = 28 * value + 0.7 * sin(11 * value + cos(5 * value))
            return (cos(4 * value) + 0.12 * cos(phase), sin(4 * value) + 0.12 * sin(phase))
        },
        { value in
            let radius = 1 + 0.22 * cos(23 * value + 0.5 * sin(8 * value + cos(3 * value)))
            return (radius * cos(value), radius * sin(value))
        },
    ]
    let domains = [explicitDomain, angularDomain, angularDomain]
    let adapter = PlaneScalarSamplingAdapter(revision: 382)
    let engine = SamplingEngine()
    let qualityTolerance: [(SamplingQuality, Double)] = [
        (.interactivePreview, 0.45), (.standard, 0.12), (.highQuality, 0.025),
    ]

    for (qualityIndex, (quality, tolerance)) in qualityTolerance.enumerated() {
        let request = try PiecewiseCurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(qualityIndex + 1)),
            branches: branches,
            quality: quality,
            budget: SamplingBudget(maximumInitialSamples: 64, maximumSubdivisions: 30_000,
                maximumEvaluations: 60_000, maximumSubdivisionDepth: 24)
        )
        for _ in 0..<5 { _ = try engine.sample(request, using: adapter.capability) }
        var durations: [Double] = []
        var sampled: PiecewiseCurveSamplingResult?
        for _ in 0..<21 {
            let start = ContinuousClock.now
            sampled = try engine.sample(request, using: adapter.capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let result = sampled else { Issue.record("mixed nested piecewise sample missing at \(quality)"); continue }
        let branchErrors = result.branchResults.enumerated().map { index, branch -> Double in
            if index == 0 {
                return denseCoveredPolylineResidual(branch.segments, domain: domains[index]) {
                    cos(12 * sin(7 * sin(5 * $0)))
                }
            }
            return denseEmpiricalParametricPolylineError(branch.segments, domain: domains[index], function: references[index])
        }
        let branchCoverage = result.branchResults.enumerated().map { index, branch in
            parameterCoverage(branch.segments, domain: domains[index])
        }
        let branchPoints = result.branchResults.map { $0.segments.reduce(0) { $0 + $1.samples.count } }
        let branchEvaluations = result.branchResults.map(\.evaluationCount)
        let branchStatuses = result.branchResults.map { String(describing: $0.status) }
        let totalPoints = branchPoints.reduce(0, +)
        let sorted = durations.sorted()
        let median = sorted[sorted.count / 2]
        let p95 = sorted[Int(ceil(0.95 * Double(sorted.count))) - 1]
        print("MIXED_NESTED_PIECEWISE quality=\(quality.rawValue) median_ms=\(median * 1_000) p95_ms=\(p95 * 1_000) evals=\(result.evaluationCount) points=\(totalPoints) branch_points=\(branchPoints) branch_evals=\(branchEvaluations) branch_errors=\(branchErrors) branch_coverage=\(branchCoverage) branch_status=\(branchStatuses) segments=\(result.segments.count) status=\(result.status)")
        print("MIXED_NESTED_PIECEWISE_RAW quality=\(quality.rawValue) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(result.branchResults.count == branches.count)
        #expect(result.evaluationCount <= request.budget.maximumEvaluations)
        #expect(branchCoverage.allSatisfy { $0 == 1 })
        #expect(branchErrors.allSatisfy { $0.isFinite && $0 <= tolerance })
        #expect(branchStatuses.allSatisfy { $0.contains("completed") })
        #expect(result.status == .completed)
        #expect(result.segments.count >= branches.count)
        #expect(result.branchResults.allSatisfy { !$0.segments.isEmpty })
        #expect(result.branchResults.allSatisfy { $0.segments.allSatisfy { $0.samples.count >= 2 } })
    }
}

@Test func printsMixedNestedPiecewiseBudgetPermutationMatrix() throws {
    let (scope0, xDeclaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope0.symbol(for: xDeclaration)
    let (scope1, tDeclaration) = try scope0.addingDeclaration(named: "t")
    let t = try scope1.symbol(for: tDeclaration)
    let (scope2, thetaDeclaration) = try scope1.addingDeclaration(named: "theta")
    let theta = try scope2.symbol(for: thetaDeclaration)
    func number(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    let explicitDomain = try SamplingDomain(lowerBound: -1, upperBound: 1)
    let angularDomain = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    let explicitExpression = Expr.cosine(multiply(try number(12),
        .sine(multiply(try number(7), .sine(multiply(try number(5), .symbol(x)))))))
    let parametricCarrier = multiply(try number(4), .symbol(t))
    let parametricPhase = add(multiply(try number(28), .symbol(t)),
        multiply(try number(7, 10), .sine(add(multiply(try number(11), .symbol(t)), .cosine(multiply(try number(5), .symbol(t)))))))
    let parametricDefinition: CurveSamplingDefinition = .parametric(
        x: add(.cosine(parametricCarrier), multiply(try number(3, 25), .cosine(parametricPhase))),
        y: add(.sine(parametricCarrier), multiply(try number(3, 25), .sine(parametricPhase)))
    )
    let polarPhase = add(multiply(try number(23), .symbol(theta)),
        multiply(try number(1, 2), .sine(add(multiply(try number(8), .symbol(theta)), .cosine(multiply(try number(3), .symbol(theta)))))))
    let polarDefinition: CurveSamplingDefinition = .polar(radius:
        add(try number(1), multiply(try number(11, 50), .cosine(polarPhase)))
    )
    let branches = [
        PiecewiseCurveBranch(definition: .explicit(explicitExpression), independentVariable: x,
            domain: explicitDomain, domainCondition: nil),
        PiecewiseCurveBranch(definition: parametricDefinition, independentVariable: t,
            domain: angularDomain, domainCondition: nil),
        PiecewiseCurveBranch(definition: polarDefinition, independentVariable: theta,
            domain: angularDomain, domainCondition: nil),
    ]
    let domains = [explicitDomain, angularDomain, angularDomain]
    let references: [(Double) -> (Double, Double)] = [
        { value in (value, cos(12 * sin(7 * sin(5 * value)))) },
        { value in
            let phase = 28 * value + 0.7 * sin(11 * value + cos(5 * value))
            return (cos(4 * value) + 0.12 * cos(phase), sin(4 * value) + 0.12 * sin(phase))
        },
        { value in
            let radius = 1 + 0.22 * cos(23 * value + 0.5 * sin(8 * value + cos(3 * value)))
            return (radius * cos(value), radius * sin(value))
        },
    ]
    let permutations: [(String, [Int])] = [
        ("explicit-parametric-polar", [0, 1, 2]),
        ("parametric-polar-explicit", [1, 2, 0]),
        ("polar-explicit-parametric", [2, 0, 1]),
        ("polar-parametric-explicit", [2, 1, 0]),
        ("parametric-explicit-polar", [1, 0, 2]),
        ("explicit-polar-parametric", [0, 2, 1]),
    ]
    let evaluationCaps = [120, 240, 480, 960, 3_000]
    let adapter = PlaneScalarSamplingAdapter(revision: 383)
    let engine = SamplingEngine()
    var referenceByBudget: [Int: String] = [:]

    for cap in evaluationCaps {
        for (permutationIndex, (permutationName, order)) in permutations.enumerated() {
            let orderedBranches = order.map { branches[$0] }
            let request = try PiecewiseCurveSamplingRequest(
                sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(cap + permutationIndex)),
                branches: orderedBranches,
                quality: .highQuality,
                budget: SamplingBudget(maximumInitialSamples: 64, maximumSubdivisions: 30_000,
                    maximumEvaluations: cap, maximumSubdivisionDepth: 24)
            )
            for _ in 0..<3 { _ = try engine.sample(request, using: adapter.capability) }
            var durations: [Double] = []
            var sampled: PiecewiseCurveSamplingResult?
            for _ in 0..<11 {
                let start = ContinuousClock.now
                sampled = try engine.sample(request, using: adapter.capability)
                durations.append(seconds(start.duration(to: .now)))
            }
            guard let result = sampled else { Issue.record("mixed piecewise budget result missing: cap=\(cap), order=\(permutationName)"); continue }
            let outcomesByFixture: [(Int, String, Double, Double, Int)] = zip(order, result.branchResults).map { fixtureIndex, branch in
                let coverage = parameterCoverage(branch.segments, domain: domains[fixtureIndex])
                let error: Double
                if fixtureIndex == 0 {
                    error = denseCoveredPolylineResidual(branch.segments, domain: domains[fixtureIndex]) {
                        cos(12 * sin(7 * sin(5 * $0)))
                    }
                } else {
                    error = denseEmpiricalParametricPolylineError(branch.segments,
                        domain: domains[fixtureIndex], function: references[fixtureIndex])
                }
                return (branch.evaluationCount, String(describing: branch.status), coverage, error,
                    branch.segments.reduce(0) { $0 + $1.samples.count })
            }
            let canonicalOutcomes = zip(order, outcomesByFixture).sorted { $0.0 < $1.0 }
                .map { "\($0.0):\($0.1.0),\($0.1.1),\($0.1.2),\($0.1.3),\($0.1.4)" }.joined(separator: ";")
            let totalPoints = outcomesByFixture.reduce(0) { $0 + $1.4 }
            let sortedDurations = durations.sorted()
            let median = sortedDurations[sortedDurations.count / 2]
            let p95 = sortedDurations[Int(ceil(0.95 * Double(sortedDurations.count))) - 1]
            print("MIXED_PIECEWISE_BUDGET cap=\(cap) order=\(permutationName) median_ms=\(median * 1_000) p95_ms=\(p95 * 1_000) total_evals=\(result.evaluationCount) points=\(totalPoints) per_branch=\(outcomesByFixture) status=\(result.status)")
            print("MIXED_PIECEWISE_BUDGET_RAW cap=\(cap) order=\(permutationName) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            if let reference = referenceByBudget[cap] {
                if canonicalOutcomes != reference {
                    print("MIXED_PIECEWISE_ORDER_VARIATION cap=\(cap) order=\(permutationName) canonical_outcomes=\(canonicalOutcomes)")
                }
                #expect(canonicalOutcomes == reference)
            } else {
                referenceByBudget[cap] = canonicalOutcomes
            }
            #expect(result.branchResults.count == branches.count)
            #expect(result.evaluationCount <= cap)
            #expect(outcomesByFixture.allSatisfy { $0.2 >= 0 && $0.2 <= 1 })
            #expect(outcomesByFixture.allSatisfy { $0.3.isFinite || $0.3 == .infinity })
            #expect(outcomesByFixture.allSatisfy { $0.4 >= 0 })
        }
    }
}

@Test func printsHighFrequencyPolarRoseAliasFrontier() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    let adapter = PlaneScalarSamplingAdapter(revision: 1)
    let engine = SamplingEngine()
    for frequency: Int64 in [8, 16, 32, 64] {
        let angle = Expr.binary(.multiply, .number(try ExactNumber(numerator: frequency)), .symbol(t))
        let radius = Expr.cosine(angle)
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(frequency)),
            definition: .polar(radius: radius),
            independentVariable: t,
            domain: domain,
            domainCondition: nil,
            quality: .highQuality,
            budget: SamplingBudget(maximumSubdivisions: 10_000, maximumEvaluations: 20_000, maximumSubdivisionDepth: 20)
        )
        for _ in 0..<10 { _ = try engine.sample(request, using: adapter.capability) }
        var durations: [Double] = []
        var sampled: CurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            sampled = try engine.sample(request, using: adapter.capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let result = sampled else { Issue.record("polar alias sample missing at frequency \(frequency)"); continue }
        let error = denseEmpiricalParametricPolylineError(result.segments, domain: domain) {
            let radius = cos(Double(frequency) * $0)
            return (radius * cos($0), radius * sin($0))
        }
        let coverage = parameterCoverage(result.segments, domain: domain)
        let sorted = durations.sorted()
        print("POLAR_ALIAS frequency=\(frequency) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(result.evaluationCount) points=\(result.segments.reduce(0) { $0 + $1.samples.count }) subdivisions=\(result.refinementCount) empirical_error=\(error) parameter_coverage=\(coverage) status=\(result.status)")
        print("POLAR_ALIAS_RAW frequency=\(frequency) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(result.evaluationCount <= request.budget.maximumEvaluations)
        #expect(coverage >= 0 && coverage <= 1)
        #expect(error.isFinite)
        #expect(result.status == .completed)
        #expect(error <= 0.025)
    }
}

@Test func measuresParametricCircleToleranceFrontierAgainstExactSagitta() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    let engine = SamplingEngine()
    let frequencies: [Int64] = [16, 64, 128]
    let qualities: [SamplingQuality] = [.interactivePreview, .standard, .highQuality]
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "exact-circle-sagitta-frontier") {
        expression, variable, parameter in
        let argument: Expr
        let cosine: Bool
        switch expression {
        case .cosine(let value): argument = value; cosine = true
        case .sine(let value): argument = value; cosine = false
        default: return .unsupported("expected sine or cosine")
        }
        guard case .binary(.multiply, .number(let coefficient), .symbol(let symbol)) = argument,
              symbol == variable else { return .unsupported("unexpected circle expression") }
        let frequency = Double(coefficient.numerator) / Double(coefficient.denominator)
        return .value(cosine ? cos(frequency * parameter) : sin(frequency * parameter))
    }

    for frequency in frequencies {
        let angle = Expr.binary(.multiply, .number(try ExactNumber(numerator: frequency)), .symbol(t))
        for quality in qualities {
            let tolerance = quality.maximumMidpointDeviation
            let minimumUniformPointCount = 1 + Int(ceil(
                Double.pi * Double(frequency) / acos(1 - tolerance)
            ))
            let request = try CurveSamplingRequest(
                sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: UInt64(frequency)),
                definition: .parametric(x: .cosine(angle), y: .sine(angle)),
                independentVariable: t,
                domain: domain,
                domainCondition: nil,
                quality: quality,
                budget: SamplingBudget(maximumInitialSamples: quality.initialSampleCount,
                    maximumSubdivisions: 10_000, maximumEvaluations: 20_000, maximumSubdivisionDepth: 20)
            )
            for _ in 0..<3 { _ = try engine.sample(request, using: evaluator) }
            var durations = [Double]()
            var result = try engine.sample(request, using: evaluator)
            for _ in 0..<31 {
                let start = ContinuousClock.now
                result = try engine.sample(request, using: evaluator)
                durations.append(seconds(start.duration(to: .now)))
            }

            let points = result.segments.flatMap(\.samples)
            let coverage = parameterCoverage(result.segments, domain: domain)
            var exactSagitta = 0.0
            for segment in result.segments {
                for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                    guard let a = left.parameter, let b = right.parameter else {
                        Issue.record("parametric sample is missing its parameter")
                        continue
                    }
                    let angularSpan = Double(frequency) * (b - a)
                    exactSagitta = max(exactSagitta, 1 - cos(angularSpan / 2))
                }
            }
            let sorted = durations.sorted()
            print("CIRCLE_TOLERANCE frequency=\(frequency) quality=\(quality.rawValue) epsilon=\(tolerance) minimum_uniform_points=\(minimumUniformPointCount) output_points=\(points.count) evals=\(result.evaluationCount) exact_sagitta=\(exactSagitta) coverage=\(coverage) median_ms=\(sorted[15] * 1_000) p95_ms=\(sorted[29] * 1_000) status=\(result.status)")
            print("CIRCLE_TOLERANCE_RAW frequency=\(frequency) quality=\(quality.rawValue) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
            #expect(result.status == .completed)
            #expect(coverage == 1)
            #expect(coversSampleDomain(result.segments, domain: domain, coordinate: { $0.parameter }))
            #expect(result.evaluationCount <= request.budget.maximumEvaluations)
            #expect(points.count >= minimumUniformPointCount)
            #expect(exactSagitta <= tolerance)
            #expect(result.evaluationCount == 2 * points.count)
        }
    }
}

@Test func printsFaithfulNarrowRationalFeatureCoverageAndError() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    func number(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
        .number(try ExactNumber(numerator: numerator, denominator: denominator))
    }
    let offset = Expr.binary(.subtract, .symbol(x), try number(173, 1_000))
    let square = Expr.binary(.power, offset, try number(2))
    let scaledSquare = Expr.binary(.multiply, try number(1_000_000), square)
    let expression = Expr.binary(.divide, try number(1), Expr.binary(.add, try number(1), scaledSquare))
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let capability = PlaneScalarSamplingAdapter(revision: 94).capability
    let engine = SamplingEngine()
    let reference: (Double) -> Double = { value in
        1 / (1 + 1_000_000 * (value - 0.173) * (value - 0.173))
    }
    for quality in [SamplingQuality.interactivePreview, .standard, .highQuality] {
        let request = try PlaneCurveSamplingConsumer(expression: expression, independentVariable: x,
            domain: domain, domainCondition: nil, quality: quality,
            evaluatorRevision: capability.revision).request()
        for _ in 0..<10 { _ = try engine.sample(request, using: capability) }
        var durations: [Double] = []
        var result: CurveSamplingResult?
        for _ in 0..<101 {
            let start = ContinuousClock.now
            result = try engine.sample(request, using: capability)
            durations.append(seconds(start.duration(to: .now)))
        }
        guard let sampled = result else { Issue.record("narrow rational feature produced no result"); continue }
        let sorted = durations.sorted()
        let error = denseCoveredPolylineResidual(sampled.segments, domain: domain, function: reference)
        let coverage = parameterCoverage(sampled.segments, domain: domain)
        let points = sampled.segments.reduce(0) { $0 + $1.samples.count }
        print("FAITHFUL_NARROW_RATIONAL quality=\(quality.rawValue) median_ms=\(sorted[50] * 1_000) p95_ms=\(sorted[95] * 1_000) evals=\(sampled.evaluationCount) refinements=\(sampled.refinementCount) points=\(points) covered_domain_error=\(error) parameter_span_coverage=\(coverage) status=\(sampled.status)")
        print("FAITHFUL_NARROW_RATIONAL_RAW quality=\(quality.rawValue) sample_ms=\(durations.map { String($0 * 1_000) }.joined(separator: ","))")
        #expect(coverage == 1)
        #expect(sampled.status == .completed)
        #expect(sampled.evaluationCount <= request.budget.maximumEvaluations)
        #expect(error.isFinite)
        if case .completed = sampled.status {
            let tolerance: Double = switch quality {
            case .interactivePreview: 0.45
            case .standard: 0.12
            case .highQuality: 0.025
            }
            #expect(error <= tolerance + 1e-6)
        }
    }
}

private func seconds(_ duration: Duration) -> Double {
    let components = duration.components
    return Double(components.seconds) + Double(components.attoseconds) / 1_000_000_000_000_000_000
}

private func currentThreadCPUSeconds() -> Double {
    var value = timespec()
    precondition(clock_gettime(CLOCK_THREAD_CPUTIME_ID, &value) == 0)
    return Double(value.tv_sec) + Double(value.tv_nsec) / 1_000_000_000
}

private func maximumChordError(_ segments: [CurveSegment], function: String, yScale: Double) -> Double {
    segments.flatMap(\.samples).isEmpty ? 0 : segments.map { maximumChordError($0.samples, function: function, yScale: yScale) }.max() ?? 0
}

/// Computes the exact extrema of f(x) minus each emitted chord for the analytic fixtures.
/// This checks the represented polyline, not unsampled topology or behavior across gaps.
private func maximumChordError(_ samples: [CurveSample], function: String, yScale: Double) -> Double {
    guard samples.count > 1 else { return 0 }
    var maximum = 0.0
    for (left, right) in zip(samples, samples.dropFirst()) {
        let slope = (right.y - left.y) / (right.x - left.x)
        var candidates = [left.x, right.x]
        switch function {
        case "x^2": candidates.append(slope / 2)
        case "x^4" where slope >= 0: candidates.append(pow(slope / 4, 1 / 3))
        case "exp8(x)" where slope > 0: candidates.append(log(slope / 8) / 8)
        case "exp(x)" where slope > 0: candidates.append(log(slope))
        case "log(x)" where slope > 0: candidates.append(1 / slope)
        case "abs(x)": if left.x <= 0 && right.x >= 0 { candidates.append(0) }
        case "sin(x)":
            guard slope >= -1, slope <= 1 else { continue }
            let angle = acos(slope)
            let firstTurn = Int(floor((left.x - 2 * .pi) / (2 * .pi)))
            let lastTurn = Int(ceil((right.x + 2 * .pi) / (2 * .pi)))
            for turn in firstTurn...lastTurn {
                let offset = Double(turn) * 2 * .pi
                candidates.append(angle + offset)
                candidates.append(-angle + offset)
            }
        case "1/x":
            if slope < 0 {
                let root = 1 / sqrt(-slope)
                candidates.append(root)
                candidates.append(-root)
            }
        default: continue
        }
        for x in candidates where x >= left.x && x <= right.x {
            guard x != 0 || function != "1/x" else { continue }
            let exact: Double
            switch function {
            case "x^2": exact = x * x
            case "x^4": exact = pow(x, 4)
            case "exp8(x)": exact = exp(8 * x)
            case "exp(x)": exact = exp(x)
            case "log(x)": exact = log(x)
            case "abs(x)": exact = abs(x)
            case "sin(x)": exact = sin(x)
            case "1/x": exact = 1 / x
            default: continue
            }
            let chord = left.y + slope * (x - left.x)
            maximum = max(maximum, abs(exact - chord) * yScale)
        }
    }
    return maximum
}

/// Applies the classical linear interpolation bound separately on every emitted interval.
/// It is valid only where the named analytic fixture is C² and the interval excludes its pole.
private func maximumInterpolationBound(_ segments: [CurveSegment], function: String, yScale: Double) -> Double {
    segments.flatMap(\.samples).isEmpty ? 0 : segments.map { maximumInterpolationBound($0.samples, function: function, yScale: yScale) }.max() ?? 0
}

private func maximumInterpolationBound(_ samples: [CurveSample], function: String, yScale: Double) -> Double {
    var maximum = 0.0
    for (left, right) in zip(samples, samples.dropFirst()) {
        let width = right.x - left.x
        let secondDerivativeBound: Double
        switch function {
        case "x^2": secondDerivativeBound = 2
        case "x^4": secondDerivativeBound = 12 * pow(max(abs(left.x), abs(right.x)), 2)
        case "exp8(x)": secondDerivativeBound = 64 * exp(8 * right.x)
        case "exp(x)": secondDerivativeBound = exp(right.x)
        case "log(x)": secondDerivativeBound = 1 / pow(left.x, 2)
        case "abs(x)": secondDerivativeBound = left.x <= 0 && right.x >= 0 ? .infinity : 0
        case "sin(x)":
            let firstMaximum = Int(ceil((left.x - .pi / 2) / .pi))
            let lastMaximum = Int(floor((right.x - .pi / 2) / .pi))
            let hasInteriorExtremum = firstMaximum <= lastMaximum
            secondDerivativeBound = hasInteriorExtremum ? 1 : max(abs(sin(left.x)), abs(sin(right.x)))
        case "1/x":
            let nearestPoleDistance = min(abs(left.x), abs(right.x))
            guard nearestPoleDistance > 0 else { return .infinity }
            secondDerivativeBound = 2 / pow(nearestPoleDistance, 3)
        default: return .infinity
        }
        maximum = max(maximum, yScale * secondDerivativeBound * width * width / 8)
    }
    return maximum
}

/// Finds exact extrema of each chord residual for the nested analytic fixtures.
/// For double-exp, f' is monotone and its root is isolated by bisection.
private func maximumNestedFunctionChordError(_ segments: [CurveSegment], function: String) -> Double {
    segments.map { samples in
        guard samples.samples.count > 1 else { return 0 }
        var maximum = 0.0
        for (left, right) in zip(samples.samples, samples.samples.dropFirst()) {
            let slope = (right.y - left.y) / (right.x - left.x)
            var candidates = [left.x, right.x]
            switch function {
            case "softplus=log(1+exp(x))" where slope > 0 && slope < 1:
                candidates.append(log(slope / (1 - slope)))
            case "double-exp=exp(exp(x))" where slope > 0:
                let derivative: (Double) -> Double = { exp($0 + exp($0)) }
                if derivative(left.x) <= slope && slope <= derivative(right.x) {
                    var low = left.x
                    var high = right.x
                    for _ in 0..<80 {
                        let middle = (low + high) / 2
                        if derivative(middle) < slope { low = middle } else { high = middle }
                    }
                    candidates.append((low + high) / 2)
                }
            case "sqrt1px2=sqrt(1+x^2)" where abs(slope) < 1:
                candidates.append(slope / sqrt(1 - slope * slope))
            default: break
            }
            for value in candidates where value >= left.x && value <= right.x {
                let exact: Double
                switch function {
                case "softplus=log(1+exp(x))": exact = log1p(exp(value))
                case "double-exp=exp(exp(x))": exact = exp(exp(value))
                case "sqrt1px2=sqrt(1+x^2)": exact = sqrt(1 + value * value)
                default: continue
                }
                let chord = left.y + slope * (value - left.x)
                maximum = max(maximum, abs(exact - chord))
            }
        }
        return maximum
    }.max() ?? 0
}

/// Applies E <= M h^2 / 8 on each smooth interval using an analytic bound for |f''|.
private func maximumNestedFunctionInterpolationBound(_ segments: [CurveSegment], function: String) -> Double {
    segments.map { samples in
        var maximum = 0.0
        for (left, right) in zip(samples.samples, samples.samples.dropFirst()) {
            let width = right.x - left.x
            let secondDerivativeBound: Double
            switch function {
            case "softplus=log(1+exp(x))":
                let nearestToZero = left.x <= 0 && right.x >= 0 ? 0 : (abs(left.x) < abs(right.x) ? left.x : right.x)
                let logistic = 1 / (1 + exp(-nearestToZero))
                secondDerivativeBound = logistic * (1 - logistic)
            case "double-exp=exp(exp(x))":
                secondDerivativeBound = exp(right.x + exp(right.x)) * (1 + exp(right.x))
            case "sqrt1px2=sqrt(1+x^2)":
                let nearestToZero = left.x <= 0 && right.x >= 0 ? 0 : (abs(left.x) < abs(right.x) ? left.x : right.x)
                secondDerivativeBound = 1 / pow(1 + nearestToZero * nearestToZero, 1.5)
            default: return .infinity
            }
            maximum = max(maximum, secondDerivativeBound * width * width / 8)
        }
        return maximum
    }.max() ?? 0
}

private func maximumSineFrequencyChordError(_ segments: [CurveSegment], frequency: Double) -> Double {
    maximumSinePhaseChordError(segments, frequency: frequency, phase: 0)
}

private func maximumSinePhaseChordError(_ segments: [CurveSegment], frequency: Double, phase: Double) -> Double {
    var maximum = 0.0
    for segment in segments {
        for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
            let slope = (right.y - left.y) / (right.x - left.x)
            let ratio = slope / frequency
            guard ratio >= -1, ratio <= 1 else { continue }
            let angle = acos(ratio)
            var candidates = [left.x, right.x]
            for derivativePhase in [angle, -angle] {
                let firstTurn = Int(ceil((frequency * left.x + phase - derivativePhase) / (2 * .pi)))
                let lastTurn = Int(floor((frequency * right.x + phase - derivativePhase) / (2 * .pi)))
                if firstTurn <= lastTurn {
                    for turn in firstTurn...lastTurn {
                        candidates.append((derivativePhase + 2 * .pi * Double(turn) - phase) / frequency)
                    }
                }
            }
            for x in candidates where x >= left.x && x <= right.x {
                let exact = sin(frequency * x + phase)
                let chord = left.y + slope * (x - left.x)
                maximum = max(maximum, abs(exact - chord))
            }
        }
    }
    return maximum
}

@Test func densePolylineErrorRejectsGapBetweenEveryReferenceProbe() throws {
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    func segment(_ lower: Double, _ upper: Double) -> CurveSegment {
        CurveSegment(samples: [CurveSample(x: lower, y: 0, parameter: lower),
                               CurveSample(x: upper, y: 0, parameter: upper)])
    }
    // Both endpoints are between adjacent scan positions. The scan misses
    // this gap completely, even though its positive width is representable.
    let lower = 0.500001
    let upper = lower.nextUp
    let segments = [segment(0, lower), segment(upper, 1)]
    let report = denseEmpiricalPolylineErrorReport(segments, domain: domain, function: { _ in 0 })
    #expect(report.uncoveredReferenceSamples == 0)
    #expect(report.coveredDomainMaximum == 0)
    #expect(report.fullDomainMaximum == .infinity)
    #expect(!coversSampleDomain(segments, domain: domain))
    #expect(coversSampleDomain([segment(0.5, 1), segment(0, 0.6)], domain: domain))
    #expect(!coversSampleDomain([segment(0, 0.4), segment(0, 0.4), segment(0.6, 1)], domain: domain))
}

@Test func parametricErrorRejectsUnobservedParameterGapDespiteCoincidentGeometry() throws {
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    func segment(_ a: Double, _ b: Double) -> CurveSegment {
        CurveSegment(samples: [CurveSample(x: 0, y: 0, parameter: a),
                               CurveSample(x: 0, y: 0, parameter: b)])
    }
    let lower = 0.500001
    let gap = [segment(0, lower), segment(lower.nextUp, 1)]
    #expect(denseEmpiricalParametricPolylineError(gap, domain: domain, function: { _ in (0, 0) }) == .infinity)
    #expect(denseEmpiricalParametricPolylineError([segment(0, 1)], domain: domain, function: { _ in (0, 0) }) == 0)
    let missingParameter = CurveSegment(samples: [CurveSample(x: 0, y: 0), CurveSample(x: 0, y: 0)])
    #expect(denseEmpiricalParametricPolylineError([missingParameter], domain: domain, function: { _ in (0, 0) }) == .infinity)
}

@Test func printsNestedPhaseParametricCurveErrorTimeFrontier() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    func number(_ value: Int) throws -> Expr {
        .number(try ExactNumber(numerator: Int64(value)))
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func power(_ base: Expr, _ exponent: Int) throws -> Expr {
        .binary(.power, base, try number(exponent))
    }

    let tExpr = Expr.symbol(t)
    let inner = Expr.sine(multiply(try number(23), tExpr))
    let nestedPhase = add(
        multiply(try number(17), tExpr),
        Expr.sine(add(
            multiply(try number(11), try power(tExpr, 2)),
            multiply(try number(3), Expr.cosine(inner))
        ))
    )
    let phase = add(multiply(try number(30), tExpr), multiply(try number(2), Expr.sine(nestedPhase)))
    let definition = CurveSamplingDefinition.parametric(x: Expr.cosine(phase), y: Expr.sine(phase))
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 281)
    let engine = SamplingEngine()
    func reference(_ value: Double) -> (Double, Double) {
        let nested = 17 * value + sin(11 * value * value + 3 * cos(sin(23 * value)))
        let angle = 30 * value + 2 * sin(nested)
        return (cos(angle), sin(angle))
    }

    for (quality, tolerance) in [
        (SamplingQuality.interactivePreview, 0.45),
        (.standard, 0.12),
        (.highQuality, 0.025),
    ] {
        func makeRequest() throws -> CurveSamplingRequest {
            try PlaneCurveSamplingConsumer(
                definition: definition, independentVariable: t, domain: domain,
                domainCondition: nil, quality: quality,
                evaluatorRevision: adapter.evaluatorRevision
            ).request()
        }
        for _ in 0..<3 { _ = try engine.sample(try makeRequest(), using: adapter.capability) }
        var durations: [Double] = []
        var result: CurveSamplingResult?
        for _ in 0..<31 {
            let request = try makeRequest()
            let start = ContinuousClock.now
            result = try engine.sample(request, using: adapter.capability)
            durations.append(seconds(start.duration(to: .now)) * 1_000)
        }
        guard let result else { Issue.record("nested parametric benchmark produced no result"); continue }
        let sorted = durations.sorted()
        let parameterOrderedSegments = result.segments.map { segment in
            CurveSegment(samples: segment.samples.sorted {
                ($0.parameter ?? .infinity) < ($1.parameter ?? .infinity)
            })
        }
        let scanError = denseEmpiricalParametricPolylineError(
            parameterOrderedSegments, domain: domain, function: reference
        )
        let points = result.segments.reduce(0) { $0 + $1.samples.count }
        let coverage = parameterCoverage(result.segments, domain: domain)
        let referenceResidual = result.segments.flatMap(\.samples).compactMap { sample -> Double? in
            guard let parameter = sample.parameter else { return nil }
            let (x, y) = reference(parameter)
            return hypot(sample.x - x, sample.y - y)
        }.max() ?? .infinity
        var conditionalBoundCount = 0
        var maximumConditionalBound = 0.0
        for segment in result.segments {
            for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                guard let a = left.parameter, let b = right.parameter, b > a,
                      let xSecond = IntervalSecondDerivativeBound.maximumMagnitude(
                        of: Expr.cosine(phase), variable: t, over: a...b
                      ), let ySecond = IntervalSecondDerivativeBound.maximumMagnitude(
                        of: Expr.sine(phase), variable: t, over: a...b
                      ) else { continue }
                let width = (b - a).nextUp
                let widthSquared = (width * width).nextUp
                let acceleration = hypot(xSecond, ySecond).nextUp
                let bound = (acceleration * widthSquared / 8).nextUp
                guard bound.isFinite else { continue }
                conditionalBoundCount += 1
                maximumConditionalBound = max(maximumConditionalBound, bound)
            }
        }
        print("NESTED_PARAMETRIC quality=\(quality.rawValue) tolerance=\(tolerance) median_ms=\(sorted[15]) p95_ms=\(sorted[29]) evaluations=\(result.evaluationCount) points=\(points) refinements=\(result.refinementCount) segments=\(result.segments.count) scan_chord_error=\(scanError) sample_reference_residual=\(referenceResidual) parameter_coverage=\(coverage) max_midpoint_deviation=\(result.maximumObservedMidpointDeviation ?? .infinity) conditional_bound_edges=\(conditionalBoundCount) maximum_conditional_bound=\(maximumConditionalBound) quality_gate=\(scanError <= tolerance) status=\(result.status)")
        print("NESTED_PARAMETRIC_RAW quality=\(quality.rawValue) sample_ms=\(durations.map { String($0) }.joined(separator: ","))")
        #expect(coverage >= 1 - 1e-12)
        #expect(scanError.isFinite)
        #expect(scanError <= tolerance + 1e-8)
        #expect(conditionalBoundCount == points - result.segments.count)
        #expect(maximumConditionalBound <= tolerance + 1e-8)
    }
}

#endif
