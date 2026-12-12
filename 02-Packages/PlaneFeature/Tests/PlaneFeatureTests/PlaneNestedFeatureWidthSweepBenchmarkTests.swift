#if SAMPLING_RESEARCH_BENCHMARKS
import Foundation
import MathSemantics
import NumericalComputation
import PlaneFeature
@testable import Sampling
import Testing

private func planeFeatureWidthSweepNumber(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
    .number(try ExactNumber(numerator: numerator, denominator: denominator))
}

private func planeFeatureWidthSweepDuration(_ duration: Duration) -> Double {
    let components = duration.components
    return Double(components.seconds) + Double(components.attoseconds) / 1e18
}

@Test func benchmarksOffGridNestedFeatureWidthSweep() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let xv = Expr.symbol(x)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        try planeFeatureWidthSweepNumber(value, denominator)
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func subtract(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.subtract, lhs, rhs) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func divide(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.divide, lhs, rhs) }
    func power(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.power, lhs, rhs) }

    let center = try n(638_217, 1_000_000)
    let phaseInner = add(
        multiply(try n(29), power(xv, try n(2))),
        multiply(try n(3, 2), .sine(multiply(try n(143), power(xv, try n(3)))))
    )
    let phase = add(multiply(try n(97), xv), multiply(try n(4), .cosine(phaseInner)))
    let widths: [(String, Int64, Int64)] = [
        ("2e-3", 2, 1_000),
        ("5e-4", 1, 2_000),
        ("1e-4", 1, 10_000),
        ("2e-5", 2, 100_000),
        ("1e-6", 1, 1_000_000),
        ("1e-8", 1, 100_000_000),
        ("1e-10", 1, 10_000_000_000),
        ("1e-12", 1, 1_000_000_000_000),
        ("1e-14", 1, 100_000_000_000_000),
        ("1e-15", 1, 1_000_000_000_000_000),
        ("1e-16", 1, 10_000_000_000_000_000),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 734)
    let capability = adapter.capability
    let engine = SamplingEngine()
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let quality = SamplingQuality.highQuality

    for (label, numerator, denominator) in widths {
        let width = try n(numerator, denominator)
        let offset = divide(subtract(xv, center), width)
        let expression = divide(.sine(phase), add(try n(1), power(offset, try n(2))))
        let consumer = PlaneCurveSamplingConsumer(
            expression: expression,
            independentVariable: x,
            domain: domain,
            domainCondition: nil,
            quality: quality,
            budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 20_000,
                maximumEvaluations: 25_000, maximumSubdivisionDepth: 48),
            evaluatorRevision: adapter.evaluatorRevision)
        let request = try consumer.request()
        let reference: (Double) -> Double = { value in
            let nested = 97 * value + 4 * Foundation.cos(
                29 * value * value + 1.5 * Foundation.sin(143 * value * value * value))
            let normalized = (value - 0.638217) / (Double(numerator) / Double(denominator))
            return Foundation.sin(nested) / (1 + normalized * normalized)
        }

        let repetitions = ["1e-12", "1e-14", "1e-15", "1e-16"].contains(label) ? 3 : 9
        let baseline = try engine.sample(request, using: capability)
        for _ in 0..<(repetitions >= 9 ? 3 : 1) {
            #expect(try engine.sample(request, using: capability) == baseline)
        }
        var times: [Double] = []
        for _ in 0..<repetitions {
            let start = ContinuousClock.now
            #expect(try engine.sample(request, using: capability) == baseline)
            times.append(planeFeatureWidthSweepDuration(start.duration(to: .now)) * 1_000)
        }

        let points = baseline.segments.reduce(0) { $0 + $1.samples.count }
        let coveredLength = baseline.segments.reduce(0.0) { partial, segment in
            guard let first = segment.samples.first, let last = segment.samples.last else { return partial }
            return partial + max(0, last.x - first.x)
        }
        var maximumBound = 0.0
        var boundsAvailable = true
        var scanError = 0.0
        var centralFeatureSamples = 0
        let centerValue = 0.638217
        let halfWidth = Double(numerator) / Double(denominator)
        for segment in baseline.segments {
            centralFeatureSamples += segment.samples.filter {
                abs($0.x - centerValue) <= 2 * halfWidth
            }.count
            for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                guard let secondDerivative = IntervalSecondDerivativeBound.maximumMagnitude(
                    of: expression, variable: x, over: left.x...right.x
                ) else {
                    boundsAvailable = false
                    continue
                }
                let h = (right.x - left.x).nextUp
                let bound = (((secondDerivative * h).nextUp * h).nextUp / 8).nextUp
                maximumBound = max(maximumBound, bound)
                for step in 1..<32 {
                    let fraction = Double(step) / 32
                    let parameter = left.x + (right.x - left.x) * fraction
                    let chord = left.y * (1 - fraction) + right.y * fraction
                    scanError = max(scanError, abs(reference(parameter) - chord))
                }
            }
        }
        let sorted = times.sorted()
        let status = String(describing: baseline.status)
        let centerCovered = baseline.segments.contains { segment in
            guard let first = segment.samples.first, let last = segment.samples.last else { return false }
            return first.x <= centerValue && centerValue <= last.x
        }
        let nearestCenterSampleDistance = baseline.segments
            .flatMap(\.samples)
            .map { abs($0.x - centerValue) }
            .min() ?? .infinity
        if status == "completed" {
            #expect(abs(coveredLength - 1) <= 1e-12)
            #expect(centerCovered)
            #expect(boundsAvailable)
            #expect(maximumBound <= quality.maximumMidpointDeviation)
        }
        if label == "1e-15" || label == "1e-16" {
            #expect(status.contains("partial"))
            #expect(status.contains("maximumSubdivisionDepth"))
        }
        if label == "1e-16" {
            #expect(centerCovered == false)
            #expect(baseline.segments.count >= 2)
        }
        #expect(baseline.evaluationCount <= 25_000)
        let median = sorted[sorted.count / 2]
        print("PLANE_FEATURE_WIDTH_SWEEP width=\(label) status=\(status) covered_length_fraction=\(coveredLength) segment_count=\(baseline.segments.count) center_inside_emitted_span=\(centerCovered) nearest_sample_distance=\(nearestCenterSampleDistance) evaluations=\(baseline.evaluationCount) refinements=\(baseline.refinementCount) points=\(points) central_feature_samples=\(centralFeatureSamples) conditional_bound_covered=\(boundsAvailable ? maximumBound : .infinity) scan_error_covered=\(scanError) p50_ms=\(median) max_of_\(repetitions)_ms=\(sorted[sorted.count - 1])")
    }
}

@Test func benchmarksOffGridFeatureSubdivisionDepthBoundary() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let xv = Expr.symbol(x)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        try planeFeatureWidthSweepNumber(value, denominator)
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func subtract(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.subtract, lhs, rhs) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func divide(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.divide, lhs, rhs) }
    func power(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.power, lhs, rhs) }

    let center = try n(638_217, 1_000_000)
    let phaseInner = add(
        multiply(try n(29), power(xv, try n(2))),
        multiply(try n(3, 2), .sine(multiply(try n(143), power(xv, try n(3)))))
    )
    let phase = add(multiply(try n(97), xv), multiply(try n(4), .cosine(phaseInner)))
    let adapter = PlaneScalarSamplingAdapter(revision: 735)
    let capability = adapter.capability
    let engine = SamplingEngine()
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    for (label, widthNumerator, widthDenominator) in [("1e-15", Int64(1), Int64(1_000_000_000_000_000)),
                                                        ("1e-16", Int64(1), Int64(10_000_000_000_000_000))] {
        let width = try n(widthNumerator, widthDenominator)
        let offset = divide(subtract(xv, center), width)
        let expression = divide(.sine(phase), add(try n(1), power(offset, try n(2))))
        for depth in [48, 50, 52, 54, 56, 60] {
            let consumer = PlaneCurveSamplingConsumer(
                expression: expression,
                independentVariable: x,
                domain: domain,
                domainCondition: nil,
                quality: .highQuality,
                budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 20_000,
                    maximumEvaluations: 25_000, maximumSubdivisionDepth: depth),
                evaluatorRevision: adapter.evaluatorRevision)
            let result = try engine.sample(try consumer.request(), using: capability)
            let coverage = result.segments.reduce(0.0) { sum, segment in
                guard let first = segment.samples.first, let last = segment.samples.last else { return sum }
                return sum + max(0, last.x - first.x)
            }
            let centerCovered = result.segments.contains { segment in
                guard let first = segment.samples.first, let last = segment.samples.last else { return false }
                return first.x <= 0.638217 && 0.638217 <= last.x
            }
            var bound = 0.0
            var hasBounds = true
            for segment in result.segments {
                for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                    guard let second = IntervalSecondDerivativeBound.maximumMagnitude(
                        of: expression, variable: x, over: left.x...right.x
                    ) else {
                        hasBounds = false
                        continue
                    }
                    let h = (right.x - left.x).nextUp
                    bound = max(bound, (((second * h).nextUp * h).nextUp / 8).nextUp)
                }
            }
            if result.status == .completed {
                #expect(abs(coverage - 1) <= 1e-12)
                #expect(centerCovered)
                #expect(hasBounds)
                #expect(bound <= SamplingQuality.highQuality.maximumMidpointDeviation)
            }
            if label == "1e-15" && depth == 48 {
                #expect(String(describing: result.status).contains("maximumSubdivisionDepth"))
            }
            if label == "1e-15" && depth >= 50 {
                #expect(result.status == .completed)
            }
            if label == "1e-16" && depth >= 50 {
                #expect(String(describing: result.status).contains("floatingPointResolution"))
                #expect(centerCovered == false)
            }
            #expect(result.evaluationCount <= 25_000)
            print("PLANE_FEATURE_DEPTH_BOUNDARY width=\(label) depth=\(depth) status=\(result.status) coverage_fraction=\(coverage) segment_count=\(result.segments.count) center_inside_emitted_span=\(centerCovered) evaluations=\(result.evaluationCount) refinements=\(result.refinementCount) points=\(result.segments.reduce(0) { $0 + $1.samples.count }) conditional_bound_covered=\(hasBounds ? bound : .infinity)")
        }
    }
}

@Test func benchmarksNestedFeatureCenterAlignmentAtULPScales() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let xv = Expr.symbol(x)
    func n(_ value: Int64, _ denominator: Int64 = 1) throws -> Expr {
        try planeFeatureWidthSweepNumber(value, denominator)
    }
    func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
    func subtract(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.subtract, lhs, rhs) }
    func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
    func divide(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.divide, lhs, rhs) }
    func power(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.power, lhs, rhs) }

    let phaseInner = add(
        multiply(try n(29), power(xv, try n(2))),
        multiply(try n(3, 2), .sine(multiply(try n(143), power(xv, try n(3)))))
    )
    let phase = add(multiply(try n(97), xv), multiply(try n(4), .cosine(phaseInner)))
    let centers: [(String, Int64, Int64)] = [
        ("initial-grid-aligned-5/8", 5, 8),
        ("one-ulp-from-5/8", 5_629_499_534_213_121, 9_007_199_254_740_992),
        ("off-grid-638217/1e6", 638_217, 1_000_000),
    ]
    let widths: [(String, Int64)] = [
        ("1e-14", 100_000_000_000_000),
        ("1e-15", 1_000_000_000_000_000),
        ("1e-16", 10_000_000_000_000_000),
    ]
    let adapter = PlaneScalarSamplingAdapter(revision: 735)
    let capability = adapter.capability
    let engine = SamplingEngine()
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)

    for (centerLabel, centerNumerator, centerDenominator) in centers {
        let center = try n(centerNumerator, centerDenominator)
        let centerValue = Double(centerNumerator) / Double(centerDenominator)
        for (widthLabel, widthDenominator) in widths {
            let width = try n(1, widthDenominator)
            let offset = divide(subtract(xv, center), width)
            let expression = divide(.sine(phase), add(try n(1), power(offset, try n(2))))
            let consumer = PlaneCurveSamplingConsumer(
                expression: expression,
                independentVariable: x,
                domain: domain,
                domainCondition: nil,
                quality: .highQuality,
                budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 20_000,
                    maximumEvaluations: 25_000, maximumSubdivisionDepth: 60),
                evaluatorRevision: adapter.evaluatorRevision)
            let request = try consumer.request()
            let result = try engine.sample(request, using: capability)
            for _ in 0..<3 {
                #expect(try engine.sample(request, using: capability) == result)
            }
            var times: [Double] = []
            for _ in 0..<9 {
                let start = ContinuousClock.now
                #expect(try engine.sample(request, using: capability) == result)
                times.append(planeFeatureWidthSweepDuration(start.duration(to: .now)) * 1_000)
            }
            let coverage = result.segments.reduce(0.0) { sum, segment in
                guard let first = segment.samples.first, let last = segment.samples.last else { return sum }
                return sum + max(0, last.x - first.x)
            }
            let centerInsideSpan = result.segments.contains { segment in
                guard let first = segment.samples.first, let last = segment.samples.last else { return false }
                return first.x <= centerValue && centerValue <= last.x
            }
            let centerSampled = result.segments.contains { segment in
                segment.samples.contains { $0.x == centerValue }
            }
            var maximumBound = 0.0
            var boundsAvailable = true
            for segment in result.segments {
                for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                    guard let second = IntervalSecondDerivativeBound.maximumMagnitude(
                        of: expression, variable: x, over: left.x...right.x
                    ) else {
                        boundsAvailable = false
                        continue
                    }
                    let h = (right.x - left.x).nextUp
                    maximumBound = max(maximumBound, (((second * h).nextUp * h).nextUp / 8).nextUp)
                }
            }
            if result.status == .completed {
                #expect(abs(coverage - 1) <= 1e-12)
                #expect(boundsAvailable)
                #expect(maximumBound <= SamplingQuality.highQuality.maximumMidpointDeviation)
            }
            if widthLabel == "1e-15" {
                #expect(result.status == .completed)
            }
            if widthLabel == "1e-16" {
                #expect(String(describing: result.status).contains("floatingPointResolution"))
                #expect(centerInsideSpan == false)
                #expect(centerSampled == false)
                #expect(result.segments.count >= 2)
            }
            #expect(result.evaluationCount <= 25_000)
            let sortedTimes = times.sorted()
            print("PLANE_FEATURE_ALIGNMENT center=\(centerLabel) width=\(widthLabel) ulps=\((1 / Double(widthDenominator)) / centerValue.ulp) status=\(result.status) coverage_fraction=\(coverage) segment_count=\(result.segments.count) center_inside_emitted_span=\(centerInsideSpan) center_sampled=\(centerSampled) evaluations=\(result.evaluationCount) refinements=\(result.refinementCount) points=\(result.segments.reduce(0) { $0 + $1.samples.count }) conditional_bound_covered=\(boundsAvailable ? maximumBound : .infinity) p50_ms=\(sortedTimes[4]) max_call_ms=\(sortedTimes[8])")
        }
    }
}

#endif
