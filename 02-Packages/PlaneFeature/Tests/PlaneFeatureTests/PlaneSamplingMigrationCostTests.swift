import Foundation
import MathSemantics
import Sampling
import Testing

@Test func planeNativeContractPathPreservesLegacyGeometryAndReportsPairedCost() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let square = Expr.binary(.power, .symbol(x), .number(try ExactNumber(numerator: 2)))
    let domain = try SamplingDomain(lowerBound: -2, upperBound: 2)
    let source = SamplingSourceBasis(sourceIdentity: UUID(), revision: 1)
    let legacyRequest = try CurveSamplingRequest(sourceBasis: source, expression: square,
        independentVariable: x, domain: domain, domainCondition: nil, quality: .highQuality,
        budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 500,
                               maximumEvaluations: 2_000, maximumSubdivisionDepth: 12))
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 4, method: "migration-cost")
    let frame = SamplingCoordinateFrameID(rawValue: source.sourceIdentity)
    let target = try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame),
        maximumError: 0.025, minimumEvidenceStrength: .endToEndValidated)
    let contractRequest = try CurveSamplingContractRequest(sourceBasis: source,
        definition: .explicit(square), independentVariable: x, domain: domain,
        domainCondition: nil, quality: .highQuality, budget: legacyRequest.budget,
        evaluator: evaluator, targets: [target])
    let capability = SamplingEvaluationCapability(revision: evaluator.revision, method: evaluator.method) { _, _, value in
        .value(value * value)
    }
    let engine = SamplingEngine()
    for _ in 0..<5 {
        _ = engine.sample(legacyRequest, using: capability)
        _ = try engine.sample(contractRequest, using: capability)
    }

    var legacyTimes: [Double] = []
    var nativeTimes: [Double] = []
    var legacy: CurveSamplingResult?
    var native: CurveSamplingContractResult?
    func measureLegacy() {
        let start = ContinuousClock.now
        legacy = engine.sample(legacyRequest, using: capability)
        let elapsed = start.duration(to: .now)
        legacyTimes.append(Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1_000)
    }
    func measureNative() throws {
        let start = ContinuousClock.now
        native = try engine.sample(contractRequest, using: capability)
        let elapsed = start.duration(to: .now)
        nativeTimes.append(Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1_000)
    }
    for index in 0..<31 {
        if index.isMultiple(of: 2) {
            try measureNative()
            measureLegacy()
        } else {
            measureLegacy()
            try measureNative()
        }
    }
    let old = try #require(legacy)
    let new = try #require(native)
    #expect(new.mappingFidelity == .nativeProducer)
    #expect(new.status == .completed)
    #expect(new.evaluationCount == old.evaluationCount)
    #expect(new.refinementCount == old.refinementCount)
    #expect(new.segments.map(\.vertices) == old.segments.map { $0.samples.map {
        CurveSamplingContractVertex(x: $0.x, y: $0.y, parameter: $0.parameter)
    } })
    #expect(new.assessments.first?.state == .unknown)

    let oldSorted = legacyTimes.sorted()
    let newSorted = nativeTimes.sorted()
    print("PLANE_SAMPLING_MIGRATION_COST paired_runs=31 legacy_median_ms=\(oldSorted[15]) legacy_p95_ms=\(oldSorted[29]) contract_median_ms=\(newSorted[15]) contract_p95_ms=\(newSorted[29]) evals=\(new.evaluationCount) points=\(new.segments.reduce(0) { $0 + $1.vertices.count }) quality=\(new.assessments.first?.state ?? .unknown)")
}
