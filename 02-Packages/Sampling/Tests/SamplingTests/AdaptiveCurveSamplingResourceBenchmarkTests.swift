import Foundation
import Dispatch
#if canImport(Darwin)
import Darwin
#endif
import MathSemantics
@testable import Sampling
import Testing

#if canImport(Darwin)
private func resourceBenchmarkFootprintBytes() -> UInt64? {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let status = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    guard status == KERN_SUCCESS else { return nil }
    return UInt64(info.phys_footprint)
}

private func resourceBenchmarkProcessCPUSeconds() -> Double? {
    var usage = rusage()
    guard getrusage(RUSAGE_SELF, &usage) == 0 else { return nil }
    let user = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1_000_000
    let system = Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1_000_000
    return user + system
}

private func resourceBenchmarkCoversParameterDomain(
    _ segments: [CurveSegment],
    over domain: ClosedRange<Double>
) -> Bool {
    let spans = segments.flatMap { segment in
        zip(segment.samples, segment.samples.dropFirst()).compactMap { left, right -> ClosedRange<Double>? in
            guard let lower = left.parameter, let upper = right.parameter,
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

private final class ResourceBenchmarkFootprintPeak: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    private var maximum: UInt64

    init(initial: UInt64) { maximum = initial }

    func observe(_ value: UInt64) {
        lock.lock()
        maximum = max(maximum, value)
        lock.unlock()
    }

    func stop() {
        lock.lock()
        stopped = true
        lock.unlock()
    }

    var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    var maximumValue: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return maximum
    }
}

@Test func rationalCuspSamplingProcessCPUAndFootprintBenchmark() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let one = Expr.number(try ExactNumber(numerator: 1))
    let coefficient = Expr.number(try ExactNumber(numerator: 100_000_000))
    let cuspPhase = Expr.binary(.multiply,
        Expr.binary(.multiply, Expr.number(try ExactNumber(numerator: 4_608)), .pi), variable)
    let cusp = Expr.unary(.squareRoot, .binary(.add, one, .sine(cuspPhase)))
    let square = Expr.binary(.multiply, variable, variable)
    let rationalResidual = Expr.binary(.divide, square, .binary(.add, one, square))
    let residual = Expr.binary(.multiply, coefficient, rationalResidual)
    let expression = Expr.binary(.add, cusp, residual)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let viewport = try SamplingViewport(
        xRange: domain,
        yRange: try SamplingDomain(lowerBound: -2, upperBound: 2),
        pixelWidth: 800,
        pixelHeight: 32
    )
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(
            sourceIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000466")!,
            revision: 1
        ),
        expression: expression,
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .highQuality,
        budget: SamplingBudget(
            maximumInitialSamples: 17,
            maximumSubdivisions: 500_000,
            maximumEvaluations: 1_200_000,
            maximumSubdivisionDepth: 32
        ),
        viewport: viewport
    )
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "resource-benchmark-rational-cusp") {
        candidate, binding, parameter in
        guard candidate == expression, binding == x else {
            return .unsupported("unexpected resource-benchmark expression")
        }
        let square = parameter * parameter
        return .value(sqrt(max(0, 1 + sin(4_608 * .pi * parameter)))
            + 100_000_000 * square / (1 + square))
    }
    let sampler = AdaptiveCurveSampler()
    guard ProcessInfo.processInfo.environment["SAMPLING_RESOURCE_BENCHMARK"] == "1" else {
        let result = sampler.sample(request, using: evaluator).result
        #expect(result.status == .completed)
        #expect(result.evaluationCount == 110_594)
        return
    }
    guard let footprintBaseline = resourceBenchmarkFootprintBytes() else {
        Issue.record("could not read pre-sampling physical footprint")
        return
    }
    let footprintPeak = ResourceBenchmarkFootprintPeak(initial: footprintBaseline)
    let observerDone = DispatchSemaphore(value: 0)
    DispatchQueue(label: "Sampling resource benchmark footprint observer", qos: .userInitiated).async {
        while !footprintPeak.isStopped {
            if let footprint = resourceBenchmarkFootprintBytes() { footprintPeak.observe(footprint) }
            usleep(250)
        }
        observerDone.signal()
    }
    var footprintResult = sampler.sample(request, using: evaluator).result
    for _ in 1..<9 { footprintResult = sampler.sample(request, using: evaluator).result }
    footprintPeak.stop()
    observerDone.wait()
    let peakBytes = footprintPeak.maximumValue
    #expect(footprintResult.status == .completed)
    #expect(footprintResult.evaluationCount == 110_594)

    for _ in 0..<5 { _ = sampler.sample(request, using: evaluator) }
    guard let cpuStart = resourceBenchmarkProcessCPUSeconds() else {
        Issue.record("could not read process CPU time")
        return
    }
    let wallStart = ContinuousClock.now
    var cpuResult: CurveSamplingResult?
    for _ in 0..<31 { cpuResult = sampler.sample(request, using: evaluator).result }
    let wallElapsed = wallStart.duration(to: .now).components
    guard let cpuEnd = resourceBenchmarkProcessCPUSeconds(), let cpuResult else {
        Issue.record("could not read CPU time or obtain the sampler result")
        return
    }
    let cpuSeconds = cpuEnd - cpuStart
    let wallMilliseconds = (Double(wallElapsed.seconds)
        + Double(wallElapsed.attoseconds) / 1e18) * 1_000
    #expect(cpuResult.status == .completed)
    #expect(cpuResult.evaluationCount == 110_594)
    print("SAMPLING_RESOURCE family=rational-cusp N=110594 cpu_process_s=\(cpuSeconds) cpu_wall_batch_ms=\(wallMilliseconds) cpu_iterations=31 footprint_baseline_bytes=\(footprintBaseline) footprint_peak_bytes=\(peakBytes) footprint_delta_bytes=\(Int64(peakBytes) - Int64(footprintBaseline)) footprint_iterations=9 status=\(footprintResult.status)")
}

@Test func rationalCuspSamplingCPUScaleFrontier() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let one = Expr.number(try ExactNumber(numerator: 1))
    let coefficient = Expr.number(try ExactNumber(numerator: 100_000_000))
    let phase = Expr.binary(.multiply,
        Expr.binary(.multiply, Expr.number(try ExactNumber(numerator: 4_608)), .pi), variable)
    let cusp = Expr.unary(.squareRoot, .binary(.add, one, .sine(phase)))
    let square = Expr.binary(.multiply, variable, variable)
    let rational = Expr.binary(.divide, square, .binary(.add, one, square))
    let residual = Expr.binary(.multiply, coefficient, rational)
    let expression = Expr.binary(.add, cusp, residual)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "resource-scale-rational-cusp") {
        candidate, binding, parameter in
        guard candidate == expression, binding == x else {
            return .unsupported("unexpected resource-scale expression")
        }
        let square = parameter * parameter
        return .value(sqrt(max(0, 1 + sin(4_608 * .pi * parameter)))
            + 100_000_000 * square / (1 + square))
    }
    let sampler = AdaptiveCurveSampler()
    let scales: [(pixelHeight: Double, expectedEvaluations: Int)] = [
        (4, 34_577), (8, 55_300), (16, 82_950), (32, 110_594)
    ]
    let cuspRoots = try #require(AffineCuspRootIsolation.roots(
        of: cusp, variable: x, over: 0...1, maximumRoots: 3_000
    ))
    #expect(cuspRoots.count == 2_304)

    for (index, scale) in scales.enumerated() {
        let viewport = try SamplingViewport(
            xRange: domain,
            yRange: try SamplingDomain(lowerBound: -2, upperBound: 2),
            pixelWidth: 800,
            pixelHeight: scale.pixelHeight
        )
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(
                sourceIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000470")!,
                revision: UInt64(index + 1)
            ),
            expression: expression,
            independentVariable: x,
            domain: domain,
            domainCondition: nil,
            quality: .highQuality,
            budget: SamplingBudget(
                maximumInitialSamples: 17,
                maximumSubdivisions: 500_000,
                maximumEvaluations: 1_200_000,
                maximumSubdivisionDepth: 32
            ),
            viewport: viewport
        )
        let expected = scale.expectedEvaluations
        var result = sampler.sample(request, using: evaluator).result
        #expect(result.status == .completed)
        #expect(result.evaluationCount == expected)
        guard ProcessInfo.processInfo.environment["SAMPLING_RESOURCE_BENCHMARK"] == "1" else {
            continue
        }
        let validatedResult = result

        let pixelsPerWorld = scale.pixelHeight / 4
        let worldTolerance = request.quality.maximumPixelDeviation / pixelsPerWorld
        let qualityReference = try #require(AffineCuspRootIsolation.wholeDomainSmoothResidualCandidate(
            of: expression,
            variable: x,
            over: 0...1,
            rootEnclosures: cuspRoots,
            tolerance: worldTolerance,
            maximumPoints: 200_000
        ))
        #expect(qualityReference.interpolationBounds.maximumInterpolationBound <= worldTolerance)
        #expect(resourceBenchmarkCoversParameterDomain(result.segments, over: 0...1))
        var maximumChordBound = 0.0
        var maximumPixelScan = 0.0
        var boundedChordCount = 0
        var chordCount = 0
        for segment in result.segments {
            for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                chordCount += 1
                guard let leftX = left.parameter, let rightX = right.parameter,
                      let bound = qualityReference.interpolationBounds.interpolationBound(
                        over: leftX...rightX
                      ) else {
                    Issue.record("A sampled rational-cusp chord has no conditional error bound")
                    continue
                }
                boundedChordCount += 1
                maximumChordBound = max(maximumChordBound, bound)
                for step in 0...32 {
                    let fraction = Double(step) / 32
                    let parameter = leftX + (rightX - leftX) * fraction
                    let chord = left.y + (right.y - left.y) * fraction
                    let square = parameter * parameter
                    let exact = sqrt(max(0, 1 + sin(4_608 * .pi * parameter)))
                        + 100_000_000 * square / (1 + square)
                    maximumPixelScan = max(maximumPixelScan, abs(exact - chord) * pixelsPerWorld)
                }
            }
        }
        let maximumPixelBound = maximumChordBound * pixelsPerWorld
        #expect(boundedChordCount == chordCount)
        #expect(maximumPixelBound <= request.quality.maximumPixelDeviation)
        #expect(maximumPixelScan <= maximumPixelBound + 1e-6)
        print("SAMPLING_CPU_SCALE_QUALITY family=rational-cusp pixel_height=\(scale.pixelHeight) coverage=true bounded_chords=\(boundedChordCount)/\(chordCount) max_conditional_pixel_bound=\(maximumPixelBound) max_32step_pixel_scan=\(maximumPixelScan) target_px=\(request.quality.maximumPixelDeviation)")

        for _ in 0..<5 { _ = sampler.sample(request, using: evaluator) }

        let cpuStart = try #require(resourceBenchmarkProcessCPUSeconds())
        let wallStart = ContinuousClock.now
        var cpuEnd = cpuStart
        var wallMilliseconds = 0.0
        var callMilliseconds: [Double] = []
        for iteration in 0..<31 {
            let before = ContinuousClock.now
            result = sampler.sample(request, using: evaluator).result
            let elapsed = before.duration(to: .now).components
            let callMillisecondsValue = (Double(elapsed.seconds)
                + Double(elapsed.attoseconds) / 1e18) * 1_000
            wallMilliseconds += callMillisecondsValue
            callMilliseconds.append(callMillisecondsValue)
            if iteration == 30 { cpuEnd = try #require(resourceBenchmarkProcessCPUSeconds()) }
        }
        let batchWall = wallStart.duration(to: .now).components
        let batchWallMilliseconds = (Double(batchWall.seconds)
            + Double(batchWall.attoseconds) / 1e18) * 1_000
        let sortedCallMilliseconds = callMilliseconds.sorted()
        let callMedianMilliseconds = sortedCallMilliseconds[sortedCallMilliseconds.count / 2]
        let callP95Milliseconds = sortedCallMilliseconds[Int(ceil(0.95 * Double(sortedCallMilliseconds.count))) - 1]
        #expect(result.status == .completed)
        #expect(result.evaluationCount == expected)
        #expect(result.refinementCount == validatedResult.refinementCount)
        #expect(result.segments == validatedResult.segments)
        print("SAMPLING_CPU_SCALE family=rational-cusp pixel_height=\(scale.pixelHeight) N=\(expected) cpu_process_s=\(cpuEnd - cpuStart) wall_batch_ms=\(batchWallMilliseconds) sum_call_wall_ms=\(wallMilliseconds) call_median_ms=\(callMedianMilliseconds) call_p95_ms=\(callP95Milliseconds) call_raw_ms=\(callMilliseconds.map { String($0) }.joined(separator: ",")) iterations=31 status=\(result.status)")
    }
}

@Test func cubicCuspSamplingCPUScaleHoldout() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let square = Expr.binary(.multiply, variable, variable)
    let cubicResidual = Expr.binary(.multiply,
        Expr.number(try ExactNumber(numerator: 40_000_000)),
        .binary(.multiply, square, variable))
    let one = Expr.number(try ExactNumber(numerator: 1))
    let phase = Expr.binary(.multiply,
        Expr.binary(.multiply, Expr.number(try ExactNumber(numerator: 4_608)), .pi), variable)
    let cusp = Expr.unary(.squareRoot, .binary(.add, one, .sine(phase)))
    let expression = Expr.binary(.add, cusp, cubicResidual)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "resource-scale-cubic-cusp") {
        candidate, binding, parameter in
        guard candidate == expression, binding == x else {
            return .unsupported("unexpected cubic resource-scale expression")
        }
        return .value(sqrt(max(0, 1 + sin(4_608 * .pi * parameter)))
            + 40_000_000 * parameter * parameter * parameter)
    }
    let roots = try #require(AffineCuspRootIsolation.roots(
        of: cusp, variable: x, over: 0...1, maximumRoots: 3_000
    ))
    #expect(roots.count == 2_304)
    let sampler = AdaptiveCurveSampler()
    let scales: [(pixelHeight: Double, expectedEvaluations: Int)] = [
        (4, 23_056), (8, 27_652), (16, 41_490), (32, 55_298)
    ]

    for (index, scale) in scales.enumerated() {
        let viewport = try SamplingViewport(
            xRange: domain,
            yRange: try SamplingDomain(lowerBound: -2, upperBound: 2),
            pixelWidth: 800,
            pixelHeight: scale.pixelHeight
        )
        let yScale = (viewport.pixelHeight
            / (viewport.yRange.upperBound - viewport.yRange.lowerBound).nextDown).nextUp
        let worldTolerance = (SamplingQuality.highQuality.maximumPixelDeviation / yScale).nextDown
        let qualityReference = try #require(AffineCuspRootIsolation.wholeDomainSmoothResidualCandidate(
            of: expression,
            variable: x,
            over: 0...1,
            rootEnclosures: roots,
            tolerance: worldTolerance,
            maximumPoints: 200_000
        ))
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(
                sourceIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000471")!,
                revision: UInt64(index + 1)
            ),
            expression: expression,
            independentVariable: x,
            domain: domain,
            domainCondition: nil,
            quality: .highQuality,
            budget: SamplingBudget(
                maximumInitialSamples: 17,
                maximumSubdivisions: 500_000,
                maximumEvaluations: 1_200_000,
                maximumSubdivisionDepth: 32
            ),
            viewport: viewport
        )
        let expected = scale.expectedEvaluations
        var result = sampler.sample(request, using: evaluator).result
        #expect(result.status == .completed)
        #expect(result.evaluationCount == expected)
        let validatedResult = result
        guard ProcessInfo.processInfo.environment["SAMPLING_RESOURCE_BENCHMARK"] == "1" else {
            continue
        }

        let hasFullCoverage = resourceBenchmarkCoversParameterDomain(
            validatedResult.segments,
            over: 0...1
        )
        #expect(hasFullCoverage)
        let value: @Sendable (Double) -> Double = { parameter in
            sqrt(max(0, 1 + sin(4_608 * .pi * parameter)))
                + 40_000_000 * parameter * parameter * parameter
        }
        var maximumBound = 0.0
        var maximumScan = 0.0
        var boundedChordCount = 0
        var chordCount = 0
        for segment in validatedResult.segments {
            for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                chordCount += 1
                guard let leftX = left.parameter, let rightX = right.parameter,
                      let bound = qualityReference.interpolationBounds.interpolationBound(
                        over: leftX...rightX
                      ) else {
                    Issue.record("A sampled cubic-cusp chord has no conditional error bound")
                    continue
                }
                boundedChordCount += 1
                maximumBound = max(maximumBound, bound)
                for step in 0...32 {
                    let fraction = Double(step) / 32
                    let parameter = leftX + (rightX - leftX) * fraction
                    let chord = left.y + (right.y - left.y) * fraction
                    maximumScan = max(maximumScan, abs(value(parameter) - chord))
                }
            }
        }
        let maximumPixelBound = maximumBound * yScale
        let maximumPixelScan = maximumScan * yScale
        #expect(qualityReference.interpolationBounds.maximumInterpolationBound <= worldTolerance)
        #expect(boundedChordCount == chordCount)
        #expect(maximumPixelBound <= request.quality.maximumPixelDeviation)
        #expect(maximumPixelScan <= maximumPixelBound + 1e-6)
        print("SAMPLING_CPU_SCALE_QUALITY family=cubic-cusp pixel_height=\(scale.pixelHeight) coverage=\(hasFullCoverage) bounded_chords=\(boundedChordCount)/\(chordCount) max_conditional_pixel_bound=\(maximumPixelBound) max_32step_pixel_scan=\(maximumPixelScan) target_px=\(request.quality.maximumPixelDeviation)")

        for _ in 0..<5 { _ = sampler.sample(request, using: evaluator) }

        let cpuStart = try #require(resourceBenchmarkProcessCPUSeconds())
        let wallStart = ContinuousClock.now
        var cpuEnd = cpuStart
        var wallMilliseconds = 0.0
        var callMilliseconds: [Double] = []
        for iteration in 0..<31 {
            let before = ContinuousClock.now
            result = sampler.sample(request, using: evaluator).result
            let elapsed = before.duration(to: .now).components
            let callMillisecondsValue = (Double(elapsed.seconds)
                + Double(elapsed.attoseconds) / 1e18) * 1_000
            wallMilliseconds += callMillisecondsValue
            callMilliseconds.append(callMillisecondsValue)
            if iteration == 30 { cpuEnd = try #require(resourceBenchmarkProcessCPUSeconds()) }
        }
        let batchWall = wallStart.duration(to: .now).components
        let batchWallMilliseconds = (Double(batchWall.seconds)
            + Double(batchWall.attoseconds) / 1e18) * 1_000
        let sortedCallMilliseconds = callMilliseconds.sorted()
        let callMedianMilliseconds = sortedCallMilliseconds[sortedCallMilliseconds.count / 2]
        let callP95Milliseconds = sortedCallMilliseconds[Int(ceil(0.95 * Double(sortedCallMilliseconds.count))) - 1]
        #expect(result.status == .completed)
        #expect(result.evaluationCount == expected)
        #expect(result.refinementCount == validatedResult.refinementCount)
        #expect(result.segments == validatedResult.segments)
        print("SAMPLING_CPU_SCALE family=cubic-cusp pixel_height=\(scale.pixelHeight) N=\(expected) cpu_process_s=\(cpuEnd - cpuStart) wall_batch_ms=\(batchWallMilliseconds) sum_call_wall_ms=\(wallMilliseconds) call_median_ms=\(callMedianMilliseconds) call_p95_ms=\(callP95Milliseconds) call_raw_ms=\(callMilliseconds.map { String($0) }.joined(separator: ",")) iterations=31 status=\(result.status)")
    }
}

@Test func affineTrigCuspSamplingCPUScaleHoldout() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let one = Expr.number(try ExactNumber(numerator: 1))
    let phase = Expr.binary(.multiply,
        Expr.binary(.multiply, Expr.number(try ExactNumber(numerator: 4_608)), .pi), variable)
    let cusp = Expr.unary(.squareRoot, .binary(.add, one, .sine(phase)))
    let trigPhase = Expr.binary(.multiply,
        Expr.binary(.multiply, Expr.number(try ExactNumber(numerator: 20)), .pi), variable)
    let trigResidual = Expr.binary(.multiply,
        Expr.number(try ExactNumber(numerator: 100_000)), .sine(trigPhase))
    let expression = Expr.binary(.add, cusp, trigResidual)
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let evaluator = SamplingEvaluationCapability(revision: 1, method: "resource-scale-affine-trig-cusp") {
        candidate, binding, parameter in
        guard candidate == expression, binding == x else {
            return .unsupported("unexpected affine-trig resource-scale expression")
        }
        return .value(sqrt(max(0, 1 + sin(4_608 * .pi * parameter)))
            + 100_000 * sin(20 * .pi * parameter))
    }
    let roots = try #require(AffineCuspRootIsolation.roots(
        of: cusp, variable: x, over: 0...1, maximumRoots: 3_000
    ))
    #expect(roots.count == 2_304)
    let sampler = AdaptiveCurveSampler()
    let scales: [(pixelHeight: Double, expectedEvaluations: Int?)] = [
        (4, 23_058), (8, 41_489), (16, 62_224), (32, 82_946)
    ]

    for (index, scale) in scales.enumerated() {
        let viewport = try SamplingViewport(
            xRange: domain,
            yRange: try SamplingDomain(lowerBound: -2, upperBound: 2),
            pixelWidth: 800,
            pixelHeight: scale.pixelHeight
        )
        let yScale = (viewport.pixelHeight
            / (viewport.yRange.upperBound - viewport.yRange.lowerBound).nextDown).nextUp
        let worldTolerance = (SamplingQuality.highQuality.maximumPixelDeviation / yScale).nextDown
        let candidate = try #require(AffineCuspRootIsolation.wholeDomainSmoothResidualCandidate(
            of: expression,
            variable: x,
            over: 0...1,
            rootEnclosures: roots,
            tolerance: worldTolerance,
            maximumPoints: 500_000
        ))
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(
                sourceIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000472")!,
                revision: UInt64(index + 1)
            ),
            expression: expression,
            independentVariable: x,
            domain: domain,
            domainCondition: nil,
            quality: .highQuality,
            budget: SamplingBudget(
                maximumInitialSamples: 17,
                maximumSubdivisions: 500_000,
                maximumEvaluations: 1_200_000,
                maximumSubdivisionDepth: 32
            ),
            viewport: viewport
        )
        let value: @Sendable (Double) -> Double = { parameter in
            sqrt(max(0, 1 + sin(4_608 * .pi * parameter)))
                + 100_000 * sin(20 * .pi * parameter)
        }
        let validatedResult = sampler.sample(request, using: evaluator).result
        #expect(validatedResult.status == .completed)
        #expect(resourceBenchmarkCoversParameterDomain(validatedResult.segments, over: 0...1))
        let pointCount = validatedResult.segments.reduce(0) { $0 + $1.samples.count }
        #expect(validatedResult.evaluationCount == pointCount)
        #expect(scale.expectedEvaluations.map { pointCount == $0 } ?? true)

        var maximumBound = 0.0
        var maximumScan = 0.0
        for segment in validatedResult.segments {
            for (left, right) in zip(segment.samples, segment.samples.dropFirst()) {
                guard let bound = candidate.interpolationBounds.interpolationBound(over: left.x...right.x) else {
                    Issue.record("affine-trig cusp holdout produced an unbounded chord")
                    continue
                }
                maximumBound = max(maximumBound, bound)
                for step in 0...32 {
                    let fraction = Double(step) / 32
                    let parameter = left.x * (1 - fraction) + right.x * fraction
                    let chord = left.y * (1 - fraction) + right.y * fraction
                    maximumScan = max(maximumScan, abs(value(parameter) - chord))
                }
            }
        }
        #expect(candidate.interpolationBounds.maximumInterpolationBound <= worldTolerance)
        #expect(maximumBound <= worldTolerance)
        #expect(maximumScan <= maximumBound + 1e-7)

        guard ProcessInfo.processInfo.environment["SAMPLING_RESOURCE_BENCHMARK"] == "1" else {
            continue
        }
        for _ in 0..<5 { _ = sampler.sample(request, using: evaluator) }
        let cpuStart = try #require(resourceBenchmarkProcessCPUSeconds())
        let wallStart = ContinuousClock.now
        var cpuEnd = cpuStart
        var wallMilliseconds = 0.0
        for iteration in 0..<31 {
            let before = ContinuousClock.now
            let timedResult = sampler.sample(request, using: evaluator).result
            let elapsed = before.duration(to: .now).components
            wallMilliseconds += (Double(elapsed.seconds)
                + Double(elapsed.attoseconds) / 1e18) * 1_000
            #expect(timedResult == validatedResult)
            if iteration == 30 { cpuEnd = try #require(resourceBenchmarkProcessCPUSeconds()) }
        }
        let batchWall = wallStart.duration(to: .now).components
        let batchWallMilliseconds = (Double(batchWall.seconds)
            + Double(batchWall.attoseconds) / 1e18) * 1_000
        print("SAMPLING_CPU_SCALE family=affine-trig-cusp pixel_height=\(scale.pixelHeight) N=\(pointCount) cpu_process_s=\(cpuEnd - cpuStart) wall_batch_ms=\(batchWallMilliseconds) sum_call_wall_ms=\(wallMilliseconds) conditional_bound_pixel=\(maximumBound * yScale) scan_error_pixel=\(maximumScan * yScale) iterations=31 status=\(validatedResult.status)")
    }
}

@Test func cuspResidualSamplingFootprintScaleMatrix() throws {
    let rawFamily = ProcessInfo.processInfo.environment["SAMPLING_MEMORY_FAMILY"] ?? "rational"
    let family = rawFamily.lowercased()
    let rawHeight = ProcessInfo.processInfo.environment["SAMPLING_MEMORY_PIXEL_HEIGHT"] ?? "32"
    guard let pixelHeight = Double(rawHeight), pixelHeight > 0 else {
        Issue.record("SAMPLING_MEMORY_PIXEL_HEIGHT must be a positive number")
        return
    }

    let scaleFamilies: [String: [(height: Double, evaluations: Int)]] = [
        "rational": [(4, 34_577), (8, 55_300), (16, 82_950), (32, 110_594)],
        "cubic": [(4, 23_056), (8, 27_652), (16, 41_490), (32, 55_298)],
        "affine-trig": [(4, 23_058), (8, 41_489), (16, 62_224), (32, 82_946)]
    ]
    guard let scales = scaleFamilies[family],
          let expectedEvaluations = scales.first(where: { $0.height == pixelHeight })?.evaluations else {
        Issue.record("unsupported SAMPLING_MEMORY_FAMILY or pixel height")
        return
    }

    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let square = Expr.binary(.multiply, variable, variable)
    let one = Expr.number(try ExactNumber(numerator: 1))
    let cuspPhase = Expr.binary(.multiply,
        Expr.binary(.multiply, Expr.number(try ExactNumber(numerator: 4_608)), .pi), variable)
    let cusp = Expr.unary(.squareRoot, .binary(.add, one, .sine(cuspPhase)))
    let expression: Expr
    let method: String
    switch family {
    case "rational":
        let residualShape = Expr.binary(.divide, square, .binary(.add, one, square))
        let residual = Expr.binary(.multiply,
            Expr.number(try ExactNumber(numerator: 100_000_000)), residualShape)
        expression = .binary(.add, cusp, residual)
        method = "resource-footprint-rational-cusp"
    case "cubic":
        let cube = Expr.binary(.multiply, square, variable)
        let residual = Expr.binary(.multiply,
            Expr.number(try ExactNumber(numerator: 40_000_000)), cube)
        expression = .binary(.add, cusp, residual)
        method = "resource-footprint-cubic-cusp"
    default:
        let trigPhase = Expr.binary(.multiply,
            Expr.binary(.multiply, Expr.number(try ExactNumber(numerator: 20)), .pi), variable)
        let residual = Expr.binary(.multiply,
            Expr.number(try ExactNumber(numerator: 100_000)), .sine(trigPhase))
        expression = .binary(.add, cusp, residual)
        method = "resource-footprint-affine-trig-cusp"
    }
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let viewport = try SamplingViewport(
        xRange: domain,
        yRange: try SamplingDomain(lowerBound: -2, upperBound: 2),
        pixelWidth: 800,
        pixelHeight: pixelHeight
    )
    let heightRevision = UInt64((pixelHeight * 100).rounded())
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(
            sourceIdentity: UUID(uuidString: "00000000-0000-0000-0000-000000000473")!,
            revision: heightRevision
        ),
        expression: expression,
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .highQuality,
        budget: SamplingBudget(
            maximumInitialSamples: 17,
            maximumSubdivisions: 500_000,
            maximumEvaluations: 1_200_000,
            maximumSubdivisionDepth: 32
        ),
        viewport: viewport
    )
    let evaluator = SamplingEvaluationCapability(revision: 1, method: method) {
        candidate, binding, parameter in
        guard candidate == expression, binding == x else {
            return .unsupported("unexpected cusp footprint expression")
        }
        let parameterSquare = parameter * parameter
        let residualValue: Double
        switch family {
        case "rational":
            residualValue = 100_000_000 * parameterSquare / (1 + parameterSquare)
        case "cubic":
            residualValue = 40_000_000 * parameterSquare * parameter
        default:
            residualValue = 100_000 * sin(20 * .pi * parameter)
        }
        return .value(sqrt(max(0, 1 + sin(4_608 * .pi * parameter))) + residualValue)
    }
    let sampler = AdaptiveCurveSampler()
    guard ProcessInfo.processInfo.environment["SAMPLING_MEMORY_BENCHMARK"] == "1" else {
        let validationResult = sampler.sample(request, using: evaluator).result
        #expect(validationResult.status == .completed)
        #expect(validationResult.evaluationCount == expectedEvaluations)
        return
    }
    guard let footprintBaseline = resourceBenchmarkFootprintBytes() else {
        Issue.record("could not read pre-sampling physical footprint")
        return
    }

    let footprintPeak = ResourceBenchmarkFootprintPeak(initial: footprintBaseline)
    let observerDone = DispatchSemaphore(value: 0)
    DispatchQueue(label: "Sampling memory matrix footprint observer", qos: .userInitiated).async {
        while !footprintPeak.isStopped {
            if let footprint = resourceBenchmarkFootprintBytes() { footprintPeak.observe(footprint) }
            usleep(250)
        }
        observerDone.signal()
    }
    var measuredResult: CurveSamplingResult?
    for _ in 0..<9 {
        measuredResult = sampler.sample(request, using: evaluator).result
    }
    footprintPeak.stop()
    observerDone.wait()
    let peakBytes = footprintPeak.maximumValue
    let finalResult = try #require(measuredResult)
    #expect(finalResult.status == .completed)
    #expect(finalResult.evaluationCount == expectedEvaluations)
    print("SAMPLING_MEMORY family=\(family) pixel_height=\(pixelHeight) N=\(expectedEvaluations) baseline_bytes=\(footprintBaseline) peak_bytes=\(peakBytes) delta_bytes=\(Int64(peakBytes) - Int64(footprintBaseline)) iterations=9 status=\(finalResult.status)")
}
#endif
