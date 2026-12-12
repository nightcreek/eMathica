import Foundation
import DocumentModel
import MathSemantics
import NumericalComputation
import PlaneFeature
import Sampling
import Testing

@Test func scalarAdapterMapsUnrepresentableFiniteResultToPointwiseIndeterminate() throws {
    let adapter = PlaneScalarSamplingAdapter(revision: 1)
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.exponential(.number(try ExactNumber(numerator: 1_000)))
    let result = adapter.capability.evaluate(expression, binding: x, value: 0)
    #expect(result == .indeterminate("non-finite or unrepresentable real result"))
}

@Test func planeAcceptsOnlySamplingResultsForCurrentExpressionAndRevision() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let xSquared = Expr.binary(.power, .symbol(x), .number(try ExactNumber(numerator: 2)))
    let xSquaredPlusOne = Expr.binary(.add, xSquared, .number(try ExactNumber(numerator: 1)))
    let domain = try SamplingDomain(lowerBound: -5, upperBound: 5)
    let adapter = PlaneScalarSamplingAdapter(revision: 4)
    var plane = PlaneCurveSamplingConsumer(
        expression: xSquared,
        independentVariable: x,
        domain: domain, domainCondition: nil,
        quality: .interactivePreview,
        sourceRevision: .initial,
        evaluatorRevision: adapter.evaluatorRevision
    )

    let oldRequest = try plane.request()
    let oldResult = try plane.sample(using: adapter.capability)
    #expect(oldResult.status == .completed)
    #expect(try plane.accept(oldResult) == .accepted)
    #expect(plane.acceptedResult == oldResult)
    #expect(oldRequest.expression == xSquared)

    plane.update(
        expression: xSquaredPlusOne,
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .interactivePreview,
        budget: SamplingBudget(),
        sourceRevision: DocumentRevision(rawValue: 1),
        evaluatorRevision: adapter.evaluatorRevision
    )
    #expect(plane.acceptedResult == nil)
    #expect(try plane.accept(oldResult) == .stale)

    let newResult = try plane.sample(using: adapter.capability)
    #expect(newResult.basis.request.expression == xSquaredPlusOne)
    #expect(newResult.basis.request.sourceBasis.revision == 1)
    #expect(try plane.accept(newResult) == .accepted)
    #expect(plane.acceptedResult == newResult)
    #expect(newResult.segments.flatMap(\.samples).contains { abs($0.x) < 1e-12 && abs($0.y - 1) < 1e-12 })
    #expect(newResult.segments.flatMap(\.samples).allSatisfy { abs($0.y - ($0.x * $0.x + 1)) < 1e-12 })
}

@Test func evaluatorRevisionIsPartOfPlaneAcceptanceBasis() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.symbol(x)
    let domain = try SamplingDomain(lowerBound: -1, upperBound: 1)
    var plane = PlaneCurveSamplingConsumer(
        expression: expression,
        independentVariable: x,
        domain: domain, domainCondition: nil,
        quality: .standard,
        evaluatorRevision: 1
    )
    let result = try plane.sample(using: PlaneScalarSamplingAdapter(revision: 1).capability)
    plane.update(
        expression: expression,
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .standard,
        budget: SamplingBudget(),
        sourceRevision: .initial,
        evaluatorRevision: 2
    )

    #expect(try plane.accept(result) == .stale)
}

@Test func replacingPlaneObjectIdentityRejectsOldCurveResult() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let sourceA = UUID()
    let sourceB = UUID()
    let domain = try SamplingDomain(lowerBound: -1, upperBound: 1)
    let expression = Expr.symbol(x)
    var plane = PlaneCurveSamplingConsumer(
        expression: expression,
        independentVariable: x,
        domain: domain, domainCondition: nil,
        quality: .standard,
        sourceIdentity: sourceA,
        evaluatorRevision: 1
    )
    let oldResult = try plane.sample(using: PlaneScalarSamplingAdapter(revision: 1).capability)
    plane.update(
        expression: expression,
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .standard,
        budget: SamplingBudget(),
        sourceRevision: .initial,
        evaluatorRevision: 1,
        sourceIdentity: sourceB
    )

    #expect(plane.sourceBasis.sourceIdentity == sourceB)
    #expect(try plane.accept(oldResult) == .stale)
}

@Test func changingFunctionDomainConditionInvalidatesAcceptedSamplingResult() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let domain = try SamplingDomain(lowerBound: -1, upperBound: 1)
    let adapter = PlaneScalarSamplingAdapter(revision: 1)
    var plane = PlaneCurveSamplingConsumer(
        expression: .symbol(x),
        independentVariable: x,
        domain: domain,
        domainCondition: nil,
        quality: .interactivePreview,
        evaluatorRevision: adapter.evaluatorRevision
    )
    let oldResult = try plane.sample(using: adapter.capability)
    #expect(try plane.accept(oldResult) == .accepted)

    plane.update(
        expression: .symbol(x),
        independentVariable: x,
        domain: domain,
        domainCondition: .comparison(.greaterThanOrEqual, .symbol(x), .number(try ExactNumber(numerator: 0))),
        quality: .interactivePreview,
        budget: SamplingBudget(),
        sourceRevision: DocumentRevision(rawValue: 1),
        evaluatorRevision: adapter.evaluatorRevision
    )

    #expect(plane.acceptedResult == nil)
    #expect(try plane.accept(oldResult) == .stale)
    #expect(try plane.request().domainCondition != nil)
}

private struct PlaneMemoKey: Hashable {
    let expression: Expr
    let variable: Symbol
    let parameterBits: UInt64
}

private final class PlaneMemoCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0
    func increment() { lock.lock(); storage += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return storage }
}

private final class PlanePointMemo: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [PlaneMemoKey: SamplingPointEvaluation] = [:]

    func value(for key: PlaneMemoKey, compute: () -> SamplingPointEvaluation) -> SamplingPointEvaluation {
        lock.lock()
        defer { lock.unlock() }
        if let cached = storage[key] { return cached }
        let result = compute()
        storage[key] = result
        return result
    }
}

@Test func measuresRequestLocalMemoAgainstPlaneRealScalarEvaluator() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let xv = Expr.symbol(x)
    var expression = Expr.sine(.binary(.multiply, .number(try ExactNumber(numerator: 80)), xv))
    let zero = Expr.number(try ExactNumber(numerator: 0))
    for _ in 0..<32 {
        expression = .binary(.add, expression,
            .sine(.binary(.multiply, zero, xv)))
    }
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 1)
    let sourceIdentity = UUID(uuidString: "00000000-0000-0000-0000-000000001978")!
    let evaluatorBasis = try SamplingEvaluatorBasis(identity: UUID(), revision: 7, method: "bounded-binary64-real")
    let request = try PiecewiseCurveSamplingContractRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: sourceIdentity, revision: 1),
        branches: (0..<3).map { index in
            .init(id: CurveSamplingBranchID(rawValue: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index + 1))!),
                  definition: .explicit(expression), independentVariable: x, domain: domain, domainCondition: nil)
        },
        quality: .highQuality,
        budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 1_000,
            maximumEvaluations: 300, maximumSubdivisionDepth: 20),
        evaluator: evaluatorBasis,
        targets: [try CurveSamplingQualityTarget(
            metric: .worldDistance(frame: SamplingCoordinateFrameID(rawValue: sourceIdentity)),
            maximumError: 0.12, minimumEvidenceStrength: .finiteDiagnostic
        )]
    )
    let base = PlaneScalarSamplingAdapter(revision: 7).capability
    let engine = SamplingEngine()
    func run(useMemo: Bool) throws -> (PiecewiseCurveSamplingContractResult, Int, Double) {
        let counter = PlaneMemoCounter()
        let memo = useMemo ? PlanePointMemo() : nil
        let capability = SamplingEvaluationCapability(
            revision: base.revision,
            method: base.method,
            evaluate: { candidate, binding, parameter in
                let compute = {
                    counter.increment()
                    return base.evaluate(candidate, binding: binding, value: parameter)
                }
                guard let memo else { return compute() }
                return memo.value(for: PlaneMemoKey(expression: candidate, variable: binding,
                    parameterBits: parameter.bitPattern), compute: compute)
            }
        )
        let start = ContinuousClock.now
        let result = try engine.sample(request, using: capability)
        let elapsed = start.duration(to: .now).components
        return (result, counter.value,
            (Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18) * 1_000)
    }

    for _ in 0..<3 {
        _ = try run(useMemo: false)
        _ = try run(useMemo: true)
    }
    var baselineCalls = 0
    var memoCalls = 0
    var baselineTimes: [Double] = []
    var memoTimes: [Double] = []
    var baselineResult: PiecewiseCurveSamplingContractResult?
    for iteration in 0..<31 {
        let baseline = try run(useMemo: false)
        let memoized = try run(useMemo: true)
        baselineResult = baseline.0
        baselineCalls += baseline.1
        memoCalls += memoized.1
        baselineTimes.append(baseline.2)
        memoTimes.append(memoized.2)
        #expect(baseline.0.status == memoized.0.status)
        #expect(baseline.0.evaluationCount == memoized.0.evaluationCount)
        #expect(baseline.0.refinementCount == memoized.0.refinementCount)
        #expect(baseline.0.branchResults.map(\.id) == memoized.0.branchResults.map(\.id))
        #expect(baseline.0.branchResults.map(\.status) == memoized.0.branchResults.map(\.status))
        #expect(baseline.0.branchResults.map(\.segments) == memoized.0.branchResults.map(\.segments))
        if iteration == 0 {
            #expect(baseline.0.evaluationCount <= request.budget.maximumEvaluations)
            for sample in baseline.0.branchResults.flatMap(\.segments).flatMap(\.vertices) {
                #expect(abs(sample.y - sin(80 * sample.x)) < 1e-12)
            }
        }
    }
    let baselineSorted = baselineTimes.sorted()
    let memoSorted = memoTimes.sorted()
    let branchResults = baselineResult?.branchResults ?? []
    let perBranchCoverage: [Double] = branchResults.map { branch in
        var coveredSpan = 0.0
        for segment in branch.segments {
            for (left, right) in zip(segment.vertices, segment.vertices.dropFirst()) {
                let leftParameter = left.parameter ?? left.x
                let rightParameter = right.parameter ?? right.x
                coveredSpan += max(0, rightParameter - leftParameter)
            }
        }
        return min(1, coveredSpan / (domain.upperBound - domain.lowerBound))
    }
    let branchScanErrors: [Double] = branchResults.map { branch in
        var maximumError = 0.0
        for segment in branch.segments {
            for (left, right) in zip(segment.vertices, segment.vertices.dropFirst()) {
                let t0 = left.parameter ?? left.x
                let t1 = right.parameter ?? right.x
                for step in 0...64 {
                    let fraction = Double(step) / 64
                    let parameter = t0 + (t1 - t0) * fraction
                    let chord = left.y * (1 - fraction) + right.y * fraction
                    maximumError = max(maximumError, abs(sin(80 * parameter) - chord))
                }
            }
        }
        return maximumError
    }
    let branchStatuses: [String] = branchResults.map { String(describing: $0.status) }
    print("PLANE_REAL_EVALUATOR_MEMO underlying_callbacks_per_run=\(Double(baselineCalls) / 31)->\(Double(memoCalls) / 31) reported_evaluations=\(baselineResult?.evaluationCount ?? -1) refinements=\(baselineResult?.refinementCount ?? -1) branch_statuses=\(branchStatuses) parameter_coverage=\(perBranchCoverage) diagnostic_scan_E=\(branchScanErrors) baseline_median_ms=\(baselineSorted[15]) baseline_p95_ms=\(baselineSorted[29]) memo_median_ms=\(memoSorted[15]) memo_p95_ms=\(memoSorted[29])")
    print("PLANE_REAL_EVALUATOR_MEMO_RAW baseline_ms=\(baselineTimes.map { String($0) }.joined(separator: ",")) memo_ms=\(memoTimes.map { String($0) }.joined(separator: ","))")
    #expect(baselineResult != nil)
    #expect(baselineCalls == memoCalls)
    #expect(baselineCalls == 31 * (baselineResult?.evaluationCount ?? 0))
}

@Test func panIncrementalSamplerStitchesContinuousEdgeStripAndClipsOldWindow() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.sine(.binary(.multiply, .number(try ExactNumber(numerator: 8)), .symbol(x)))
    let sourceID = UUID()
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "incremental-sine")
    let capability = SamplingEvaluationCapability(revision: 1, method: "incremental-sine") { _, _, value in
        .value(sin(8 * value))
    }

    let initialDomain = try SamplingDomain(lowerBound: -4, upperBound: 4)
    let initialViewport = try SamplingViewport(
        xRange: initialDomain, yRange: try SamplingDomain(lowerBound: -2, upperBound: 2),
        pixelWidth: 800, pixelHeight: 400
    )
    let initialRequest = try PlaneCurveSamplingConsumer(
        definition: .explicit(expression), independentVariable: x, domain: initialDomain,
        domainCondition: nil, quality: .standard, sourceIdentity: sourceID, sourceRevision: .initial,
        evaluator: evaluator, viewport: initialViewport
    ).request()
    let initialResult = try SamplingEngine().sample(initialRequest, using: capability)
    #expect(initialResult.status == .completed)

    let pannedDomain = try SamplingDomain(lowerBound: -3, upperBound: 5)
    let pannedViewport = try SamplingViewport(
        xRange: pannedDomain, yRange: try SamplingDomain(lowerBound: -2, upperBound: 2),
        pixelWidth: 800, pixelHeight: 400
    )
    let pannedRequest = try PlaneCurveSamplingConsumer(
        definition: .explicit(expression), independentVariable: x, domain: pannedDomain,
        domainCondition: nil, quality: .standard, sourceIdentity: sourceID, sourceRevision: .initial,
        evaluator: evaluator, viewport: pannedViewport
    ).request()

    let incremental = try #require(PlaneCurveIncrementalSampler.tryPanIncremental(
        previous: initialResult, targetRequest: pannedRequest,
        using: capability, cancellation: SamplingCancellation()
    ))
    #expect(incremental.status == .completed)
    #expect(incremental.segments.count == 1)
    let vertices = incremental.segments[0].vertices
    #expect(vertices.first?.x ?? .infinity <= -3.0)
    #expect(vertices.last?.x ?? -.infinity >= 5.0)
    // Only the [4, 5] strip was sampled, far fewer evaluations than the full [-3, 5] domain.
    #expect(incremental.evaluationCount < initialResult.evaluationCount)
}

@Test func panIncrementalSamplerKeepsDiscontinuitySeparatedAtSeam() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.binary(.divide, .number(try ExactNumber(numerator: 1)), .symbol(x))
    let sourceID = UUID()
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "incremental-inv")
    let capability = SamplingEvaluationCapability(revision: 1, method: "incremental-inv") { _, _, value in
        value == 0 ? .undefined("division by zero") : .value(1 / value)
    }

    let initialDomain = try SamplingDomain(lowerBound: -2, upperBound: 0)
    let initialViewport = try SamplingViewport(
        xRange: initialDomain, yRange: try SamplingDomain(lowerBound: -5, upperBound: 5),
        pixelWidth: 400, pixelHeight: 400
    )
    let initialRequest = try PlaneCurveSamplingConsumer(
        definition: .explicit(expression), independentVariable: x, domain: initialDomain,
        domainCondition: nil, quality: .interactivePreview, sourceIdentity: sourceID, sourceRevision: .initial,
        evaluator: evaluator, viewport: initialViewport
    ).request()
    let initialResult = try SamplingEngine().sample(initialRequest, using: capability)

    let pannedDomain = try SamplingDomain(lowerBound: -1, upperBound: 1)
    let pannedViewport = try SamplingViewport(
        xRange: pannedDomain, yRange: try SamplingDomain(lowerBound: -5, upperBound: 5),
        pixelWidth: 400, pixelHeight: 400
    )
    let pannedRequest = try PlaneCurveSamplingConsumer(
        definition: .explicit(expression), independentVariable: x, domain: pannedDomain,
        domainCondition: nil, quality: .interactivePreview, sourceIdentity: sourceID, sourceRevision: .initial,
        evaluator: evaluator, viewport: pannedViewport
    ).request()

    if let incremental = PlaneCurveIncrementalSampler.tryPanIncremental(
        previous: initialResult, targetRequest: pannedRequest,
        using: capability, cancellation: SamplingCancellation()
    ) {
        // Must never bridge across x = 0 seam.
        #expect(incremental.segments.count >= 2)
    }
}

@Test func panIncrementalSamplerDeclinesZoomChanges() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.binary(.power, .symbol(x), .number(try ExactNumber(numerator: 2)))
    let sourceID = UUID()
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "incremental-zoom")
    let capability = SamplingEvaluationCapability(revision: 1, method: "incremental-zoom") { _, _, value in
        .value(value * value)
    }

    let initialDomain = try SamplingDomain(lowerBound: -4, upperBound: 4)
    let initialViewport = try SamplingViewport(
        xRange: initialDomain, yRange: try SamplingDomain(lowerBound: -2, upperBound: 2),
        pixelWidth: 800, pixelHeight: 400
    )
    let initialRequest = try PlaneCurveSamplingConsumer(
        definition: .explicit(expression), independentVariable: x, domain: initialDomain,
        domainCondition: nil, quality: .standard, sourceIdentity: sourceID, sourceRevision: .initial,
        evaluator: evaluator, viewport: initialViewport
    ).request()
    let initialResult = try SamplingEngine().sample(initialRequest, using: capability)

    let zoomedDomain = try SamplingDomain(lowerBound: -2, upperBound: 2)
    let zoomedViewport = try SamplingViewport(
        xRange: zoomedDomain, yRange: try SamplingDomain(lowerBound: -1, upperBound: 1),
        pixelWidth: 800, pixelHeight: 400
    )
    let zoomedRequest = try PlaneCurveSamplingConsumer(
        definition: .explicit(expression), independentVariable: x, domain: zoomedDomain,
        domainCondition: nil, quality: .standard, sourceIdentity: sourceID, sourceRevision: .initial,
        evaluator: evaluator, viewport: zoomedViewport
    ).request()

    #expect(PlaneCurveIncrementalSampler.tryPanIncremental(
        previous: initialResult, targetRequest: zoomedRequest,
        using: capability, cancellation: SamplingCancellation()
    ) == nil)
}

@Test func panWindowCacheRetainsThreeScreensAndUsesZeroEvaluationsOnReturn() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.sine(.symbol(x))
    let sourceID = UUID()
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "pan-window-cache")
    let capability = SamplingEvaluationCapability(revision: 1, method: "pan-window-cache") { _, _, value in
        .value(sin(value))
    }

    func request(for range: ClosedRange<Double>) throws -> CurveSamplingContractRequest {
        let domain = try SamplingDomain(lowerBound: range.lowerBound, upperBound: range.upperBound)
        let viewport = try SamplingViewport(
            xRange: domain, yRange: try SamplingDomain(lowerBound: -2, upperBound: 2),
            pixelWidth: 800, pixelHeight: 400
        )
        return try PlaneCurveSamplingConsumer(
            definition: .explicit(expression), independentVariable: x, domain: domain,
            domainCondition: nil, quality: .standard, sourceIdentity: sourceID, sourceRevision: .initial,
            evaluator: evaluator, viewport: viewport
        ).request()
    }

    // Screen width = 4: initial [-2, 2]
    let r0 = try SamplingEngine().sample(request(for: -2...2), using: capability)
    let cache0 = try #require(PlanePanWindowCache(from: r0))
    #expect(cache0.cachedDomain == (-2)...2)

    // Pan right to [2 - 1, 6 - 1] = [1, 5]; cache grows to [-2, 5] (7 <= 3*4 = 12)
    let step1 = try #require(PlaneCurveIncrementalSampler.tryPanIncremental(
        cache: cache0, targetRequest: try request(for: 1...5),
        using: capability, cancellation: SamplingCancellation()
    ))
    #expect(step1.updatedCache.cachedDomain == (-2)...5)
    #expect(step1.result.evaluationCount > 0)

    // Pan back left to [-1, 3], completely inside [-2, 5] -> 0 new evaluations!
    let stepBack = try #require(PlaneCurveIncrementalSampler.tryPanIncremental(
        cache: step1.updatedCache, targetRequest: try request(for: (-1)...3),
        using: capability, cancellation: SamplingCancellation()
    ))
    #expect(stepBack.result.evaluationCount == 0)
    #expect(stepBack.result.segments.count == 1)

    // Pan far right to [18, 22] via [4, 8] -> [7, 11] -> [10, 14] -> [13, 17] -> [16, 20]:
    // sliding window evicts far-left beyond 3 screens (width 12).
    var rollingCache = step1.updatedCache
    for start in stride(from: 4.0, through: 16.0, by: 3.0) {
        let next = try #require(PlaneCurveIncrementalSampler.tryPanIncremental(
            cache: rollingCache, targetRequest: try request(for: start...(start + 4)),
            using: capability, cancellation: SamplingCancellation()
        ))
        rollingCache = next.updatedCache
        let width = rollingCache.cachedDomain.upperBound - rollingCache.cachedDomain.lowerBound
        #expect(width <= 12.0 + 1e-9)
    }
    #expect(rollingCache.cachedDomain.lowerBound >= 12.0 - 1e-9)
}

@Test func compiledScalarEvaluatorMatchesRealScalarEvaluatorAcrossEdgeCases() throws {
    let (scope, decX) = try SymbolScope().addingDeclaration(named: "x")
    let (scope2, decY) = try scope.addingDeclaration(named: "y")
    let x = try scope2.symbol(for: decX)
    let y = try scope2.symbol(for: decY)
    let real = RealScalarEvaluator()
    let adapter = PlaneScalarSamplingAdapter(revision: 1)
    let cap = adapter.capability

    let expressions: [Expr] = [
        .binary(.divide, .number(try ExactNumber(numerator: 1)), .symbol(x)),
        .unary(.squareRoot, .symbol(x)),
        .naturalLogarithm(.symbol(x)),
        .tangent(.symbol(x)),
        .binary(.power, .symbol(x), .number(try ExactNumber(numerator: 1, denominator: 3))),
        .binary(.power, .symbol(x), .number(try ExactNumber(numerator: 1, denominator: 2))),
        .binary(.add, .sine(.binary(.multiply, .number(try ExactNumber(numerator: 4)), .symbol(x))),
                .exponential(.unary(.negate, .binary(.power, .symbol(x), .number(try ExactNumber(numerator: 2))))))
    ]
    let testValues = [-2.0, -1.0, 0.0, 0.5, 1.0, .pi / 2, 2.0]
    for expr in expressions {
        let batch = cap.evaluateBatch(expr, binding: x, values: testValues)
        #expect(batch.count == testValues.count)
        for (idx, v) in testValues.enumerated() {
            let compiled = cap.evaluate(expr, binding: x, value: v)
            #expect(compiled == batch[idx])
            switch (compiled, real.evaluate(expr, bindings: [x: v])) {
            case (.value(let a), .value(let b)):
                #expect(a == b)
            case (.undefined, .undefined):
                break
            case (.indeterminate, .numericalFailure):
                break
            case (.unsupported, .unsupported):
                break
            default:
                Issue.record("Mismatch for \(expr) at x=\(v)")
            }
        }
    }

    let expr2D = Expr.binary(.subtract,
                             .binary(.add, .binary(.power, .symbol(x), .number(try ExactNumber(numerator: 2))),
                                     .binary(.power, .symbol(y), .number(try ExactNumber(numerator: 2)))),
                             .number(try ExactNumber(numerator: 1)))
    #expect(cap.evaluate(expr2D, firstBinding: x, firstValue: 0.6, secondBinding: y, secondValue: 0.8) == .value(0.0))
}

@Test func zoomIncrementalSamplerReusesCachedPointEvaluations() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.sine(.binary(.multiply, .number(try ExactNumber(numerator: 6)), .symbol(x)))
    let sourceID = UUID()
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "zoom-memo")
    final class Counter: @unchecked Sendable {
        var calls = 0
    }
    let counter = Counter()
    let capability = SamplingEvaluationCapability(revision: 1, method: "zoom-memo") { _, _, value in
        counter.calls += 1
        return .value(sin(6 * value))
    }

    let initialDomain = try SamplingDomain(lowerBound: -4, upperBound: 4)
    let initialViewport = try SamplingViewport(
        xRange: initialDomain, yRange: try SamplingDomain(lowerBound: -2, upperBound: 2),
        pixelWidth: 800, pixelHeight: 400
    )
    let initialRequest = try PlaneCurveSamplingConsumer(
        definition: .explicit(expression), independentVariable: x, domain: initialDomain,
        domainCondition: nil, quality: .standard, sourceIdentity: sourceID, sourceRevision: .initial,
        evaluator: evaluator, viewport: initialViewport
    ).request()
    let initialResult = try SamplingEngine().sample(initialRequest, using: capability)
    let cache = try #require(PlanePanWindowCache(from: initialResult))

    let zoomDomain = try SamplingDomain(lowerBound: -2, upperBound: 2)
    let zoomViewport = try SamplingViewport(
        xRange: zoomDomain, yRange: try SamplingDomain(lowerBound: -1, upperBound: 1),
        pixelWidth: 800, pixelHeight: 400
    )
    let zoomRequest = try PlaneCurveSamplingConsumer(
        definition: .explicit(expression), independentVariable: x, domain: zoomDomain,
        domainCondition: nil, quality: .standard, sourceIdentity: sourceID, sourceRevision: .initial,
        evaluator: evaluator, viewport: zoomViewport
    ).request()

    counter.calls = 0
    let zoomIncremental = try #require(PlaneCurveIncrementalSampler.tryZoomIncremental(
        cache: cache, targetRequest: zoomRequest,
        using: capability, cancellation: SamplingCancellation()
    ))
    let incrementalCalls = counter.calls

    counter.calls = 0
    let coldResult = try SamplingEngine().sample(zoomRequest, using: capability)
    let coldCalls = counter.calls

    #expect(zoomIncremental.result.status == .completed)
    #expect(zoomIncremental.result.segments == coldResult.segments)
    #expect(incrementalCalls < coldCalls)
}

@Test func implicitZoomIncrementalRefinesCachedSegmentsAlongNormal() throws {
    let (scope0, xDecl) = try SymbolScope().addingDeclaration(named: "x")
    let (scope, yDecl) = try scope0.addingDeclaration(named: "y")
    let x = try scope.symbol(for: xDecl)
    let y = try scope.symbol(for: yDecl)
    let two = Expr.number(try ExactNumber(numerator: 2))
    let one = Expr.number(try ExactNumber(numerator: 1))
    let circleExpr = Expr.binary(
        .subtract,
        .binary(.add, .binary(.power, .symbol(x), two), .binary(.power, .symbol(y), two)),
        one
    )

    final class Counter: @unchecked Sendable { var calls = 0 }
    let counter = Counter()
    let capability = SamplingEvaluationCapability(
        revision: 1,
        method: "test-implicit-zoom",
        evaluate: { _, _, _ in .unsupported("1D not used") },
        evaluate2D: { _, _, xv, _, yv in
            counter.calls += 1
            return .value(xv * xv + yv * yv - 1.0)
        }
    )
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "test-implicit-zoom")
    let sourceID = UUID()

    let wideDomain = try SamplingDomain(lowerBound: -4, upperBound: 4)
    let wideViewport = try SamplingViewport(xRange: wideDomain, yRange: wideDomain, pixelWidth: 800, pixelHeight: 800)
    let wideRequest = try PlaneCurveSamplingConsumer(
        definition: .implicit(circleExpr, secondaryVariable: y),
        independentVariable: x, domain: wideDomain,
        domainCondition: nil, quality: .standard, sourceIdentity: sourceID, sourceRevision: .initial,
        evaluator: evaluator, viewport: wideViewport
    ).request()
    let wideResult = try SamplingEngine().sample(wideRequest, using: capability)
    let cache = try #require(PlanePanWindowCache(from: wideResult))

    let zoomDomain = try SamplingDomain(lowerBound: -1.5, upperBound: 1.5)
    let zoomViewport = try SamplingViewport(xRange: zoomDomain, yRange: zoomDomain, pixelWidth: 800, pixelHeight: 800)
    let zoomRequest = try PlaneCurveSamplingConsumer(
        definition: .implicit(circleExpr, secondaryVariable: y),
        independentVariable: x, domain: zoomDomain,
        domainCondition: nil, quality: .standard, sourceIdentity: sourceID, sourceRevision: .initial,
        evaluator: evaluator, viewport: zoomViewport
    ).request()

    counter.calls = 0
    let zoomIncremental = try #require(PlaneCurveIncrementalSampler.tryZoomIncremental(
        cache: cache, targetRequest: zoomRequest,
        using: capability, cancellation: SamplingCancellation()
    ))
    let incrementalCalls = counter.calls

    counter.calls = 0
    let coldResult = try SamplingEngine().sample(zoomRequest, using: capability)
    let coldCalls = counter.calls

    #expect(zoomIncremental.result.status == .completed)
    #expect(!zoomIncremental.result.segments.isEmpty)
    #expect(incrementalCalls < coldCalls)
}
