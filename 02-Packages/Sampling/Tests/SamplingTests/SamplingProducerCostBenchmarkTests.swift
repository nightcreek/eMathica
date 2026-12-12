import Foundation
import MathSemantics
@testable import Sampling
import Testing

@Test func samplingProducerCostComparison() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.binary(.power, .symbol(x), .number(try ExactNumber(numerator: 2)))
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 9),
        expression: expression, independentVariable: x,
        domain: try SamplingDomain(lowerBound: -2, upperBound: 2), domainCondition: nil,
        quality: .highQuality
    )
    let capability = SamplingEvaluationCapability(revision: 11, method: "producer-cost-benchmark") { _, _, value in
        .value(value * value)
    }
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 11, method: capability.method)
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let target = try CurveSamplingQualityTarget(
        metric: .worldDistance(frame: frame), maximumError: 0.03,
        minimumEvidenceStrength: .conditionalMathematicalBound
    )
    let contractRequest = try CurveSamplingContractRequest(
        request: request, evaluator: evaluator, targets: [target]
    )
    let engine = SamplingEngine()

    for _ in 0..<5 {
        _ = engine.sample(request, using: capability)
        _ = try engine.sample(contractRequest, using: capability)
    }

    var legacyMilliseconds: [Double] = []
    var tracedSamplingMilliseconds: [Double] = []
    var ledgerAssemblyMilliseconds: [Double] = []
    var fullContractMilliseconds: [Double] = []
    var assessmentMilliseconds: [Double] = []
    var lastLegacy: CurveSamplingResult?
    var lastTraced: CurveSamplingResult?
    var lastCoverage: CurveCoverageLedger?
    var lastEvidence: [CurveSamplingEvidence] = []
    var lastProducer: CurveSamplingContractResult?
    let branchID = CurveSamplingBranchID(rawValue: request.sourceBasis.sourceIdentity)
    let sampler = AdaptiveCurveSampler()
    for index in 0..<41 {
        func timedLegacy() -> CurveSamplingResult {
            let start = ProcessInfo.processInfo.systemUptime
            let result = engine.sample(request, using: capability)
            legacyMilliseconds.append((ProcessInfo.processInfo.systemUptime - start) * 1_000)
            return result
        }
        func timedTracedSampling() -> CurveSamplingResult {
            let start = ProcessInfo.processInfo.systemUptime
            let result = sampler.sample(request, using: capability, producerBranchID: branchID).result
            tracedSamplingMilliseconds.append((ProcessInfo.processInfo.systemUptime - start) * 1_000)
            return result
        }
        func timedAssembly(_ result: CurveSamplingResult) throws -> (CurveCoverageLedger, [CurveSamplingEvidence]) {
            let start = ProcessInfo.processInfo.systemUptime
            let mapped = try CurveSamplingNativeProducerAdapter.map(result, request: contractRequest, branchID: branchID)
            ledgerAssemblyMilliseconds.append((ProcessInfo.processInfo.systemUptime - start) * 1_000)
            return mapped
        }
        func timedAssessment(_ coverage: CurveCoverageLedger, _ evidence: [CurveSamplingEvidence]) {
            let start = ProcessInfo.processInfo.systemUptime
            _ = CurveSamplingQualityEvaluator.assess(target: target, evidence: evidence, coverage: coverage)
            assessmentMilliseconds.append((ProcessInfo.processInfo.systemUptime - start) * 1_000)
        }
        func timedContract() throws -> CurveSamplingContractResult {
            let start = ProcessInfo.processInfo.systemUptime
            let result = try engine.sample(contractRequest, using: capability)
            fullContractMilliseconds.append((ProcessInfo.processInfo.systemUptime - start) * 1_000)
            return result
        }
        if index.isMultiple(of: 2) {
            lastLegacy = timedLegacy()
            lastTraced = timedTracedSampling()
        } else {
            lastTraced = timedTracedSampling()
            lastLegacy = timedLegacy()
        }
        let mapped = try timedAssembly(try #require(lastTraced))
        lastCoverage = mapped.0
        lastEvidence = mapped.1
        timedAssessment(mapped.0, mapped.1)
        lastProducer = try timedContract()
    }

    let legacy = try #require(lastLegacy)
    let traced = try #require(lastTraced)
    let producer = try #require(lastProducer)
    #expect(producer.segments == legacy.segments.map { segment in
        CurveSamplingContractSegment(vertices: segment.samples.map {
            CurveSamplingContractVertex(x: $0.x, y: $0.y, parameter: $0.parameter)
        })
    })
    #expect(traced == legacy)
    let rawCoverage = try #require(lastCoverage)
    #expect(producer.coverage.branches[0].partition.cuts == rawCoverage.branches[0].partition.cuts)
    #expect(producer.evidence.count == lastEvidence.count)
    #expect(producer.outcome == .completed)
    #expect(producer.coverage.branches.count == 1)
    #expect(producer.evidence.contains { $0.strength == .conditionalMathematicalBound })

    func percentile(_ values: [Double], _ fraction: Double) -> Double {
        let sorted = values.sorted()
        return sorted[Int((Double(sorted.count - 1) * fraction).rounded(.down))]
    }
    let coverage = rawCoverage
    let atomCount = coverage.branches[0].partition.atomCount
    let sampleCount = legacy.segments.reduce(0) { $0 + $1.samples.count }
    // Shallow value storage only. Array/string/allocator metadata and peak RSS are not included.
    let shallowRecordBytes = atomCount * MemoryLayout<CurveCoverageDisposition>.stride
        + producer.evidence.count * MemoryLayout<CurveSamplingEvidence>.stride
    print("SAMPLING_PRODUCER_COST,fixture=x^2,iterations=41,legacy_p50_ms=\(percentile(legacyMilliseconds, 0.5)),legacy_p95_ms=\(percentile(legacyMilliseconds, 0.95)),traced_sampling_p50_ms=\(percentile(tracedSamplingMilliseconds, 0.5)),traced_sampling_p95_ms=\(percentile(tracedSamplingMilliseconds, 0.95)),ledger_assembly_p50_ms=\(percentile(ledgerAssemblyMilliseconds, 0.5)),ledger_assembly_p95_ms=\(percentile(ledgerAssemblyMilliseconds, 0.95)),assessment_p50_ms=\(percentile(assessmentMilliseconds, 0.5)),assessment_p95_ms=\(percentile(assessmentMilliseconds, 0.95)),full_contract_p50_ms=\(percentile(fullContractMilliseconds, 0.5)),full_contract_p95_ms=\(percentile(fullContractMilliseconds, 0.95)),evaluations=\(legacy.evaluationCount),refinements=\(legacy.refinementCount),samples=\(sampleCount),segments=\(legacy.segments.count),coverage_atoms=\(atomCount),evidence_records=\(producer.evidence.count),shallow_record_bytes=\(shallowRecordBytes),peak_rss=unmeasured")
    print("SAMPLING_PRODUCER_COST_RAW,legacy_ms=\(legacyMilliseconds.map { String($0) }.joined(separator: ",")),traced_sampling_ms=\(tracedSamplingMilliseconds.map { String($0) }.joined(separator: ",")),ledger_assembly_ms=\(ledgerAssemblyMilliseconds.map { String($0) }.joined(separator: ",")),assessment_ms=\(assessmentMilliseconds.map { String($0) }.joined(separator: ",")),full_contract_ms=\(fullContractMilliseconds.map { String($0) }.joined(separator: ","))")
}
