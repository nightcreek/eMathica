import Foundation
import Darwin
import MathSemantics
import PlaneFeature
import Sampling

func number(_ numerator: Int64, _ denominator: Int64 = 1) throws -> Expr {
    .number(try ExactNumber(numerator: numerator, denominator: denominator))
}

func add(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.add, lhs, rhs) }
func multiply(_ lhs: Expr, _ rhs: Expr) -> Expr { .binary(.multiply, lhs, rhs) }
func power(_ lhs: Expr, _ exponent: Int64) throws -> Expr {
    .binary(.power, lhs, try number(exponent))
}

let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
let parameter = try scope.symbol(for: declaration)
let variable = Expr.symbol(parameter)
let inner = add(
    multiply(try number(37), try power(variable, 3)),
    multiply(try number(7, 10), .sine(multiply(try number(17), variable)))
)
let phase = add(
    multiply(try number(57), variable),
    multiply(try number(6), .sine(add(
        multiply(try number(13), try power(variable, 2)),
        multiply(try number(2), .cosine(inner))
    )))
)
let expression = Expr.cosine(phase)
let qualityName = ProcessInfo.processInfo.environment["PLANE_ALLOCATION_QUALITY"] ?? "high"
let quality: SamplingQuality
switch qualityName {
case "interactive": quality = .interactivePreview
case "standard": quality = .standard
case "high": quality = .highQuality
default: fatalError("unknown PLANE_ALLOCATION_QUALITY: \(qualityName)")
}
let expectedPoints = Int(ProcessInfo.processInfo.environment["PLANE_ALLOCATION_EXPECTED_POINTS"] ?? "1775")!
let expectedEvaluations = Int(ProcessInfo.processInfo.environment["PLANE_ALLOCATION_EXPECTED_EVALUATIONS"] ?? "1775")!
let expectedRefinements = Int(ProcessInfo.processInfo.environment["PLANE_ALLOCATION_EXPECTED_REFINEMENTS"] ?? "1758")!
let request = try CurveSamplingRequest(
    sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
    expression: expression,
    independentVariable: parameter,
    domain: SamplingDomain(lowerBound: 0, upperBound: 1),
    domainCondition: nil,
    quality: quality,
    budget: SamplingBudget(maximumSubdivisions: 20_000, maximumEvaluations: 40_000, maximumSubdivisionDepth: 24)
)
let engine = SamplingEngine()
let adapter = PlaneScalarSamplingAdapter(revision: 404)

func defaultZoneStatistics() -> malloc_statistics_t {
    var statistics = malloc_statistics_t()
    malloc_zone_statistics(malloc_default_zone(), &statistics)
    return statistics
}

for _ in 0..<3 {
    _ = engine.sample(request, using: adapter.capability)
}

let repetitions = max(1, Int(ProcessInfo.processInfo.environment["PLANE_ALLOCATION_REPETITIONS"] ?? "1") ?? 1)
let startDelayMilliseconds = max(0, Int(ProcessInfo.processInfo.environment["PLANE_ALLOCATION_START_DELAY_MS"] ?? "0") ?? 0)
let measureAllocations = ProcessInfo.processInfo.environment["PLANE_ALLOCATION_MEASURE_ALLOCATIONS"] != "0"
let silent = ProcessInfo.processInfo.environment["PLANE_ALLOCATION_SILENT"] == "1"
if startDelayMilliseconds > 0 {
    Thread.sleep(forTimeInterval: Double(startDelayMilliseconds) / 1_000)
}
var totalElapsedMilliseconds = 0.0
for repetition in 1...repetitions {
    let allocationBefore = measureAllocations ? defaultZoneStatistics() : nil
    let start = ProcessInfo.processInfo.systemUptime
    let result = engine.sample(request, using: adapter.capability)
    let elapsedMilliseconds = (ProcessInfo.processInfo.systemUptime - start) * 1_000
    totalElapsedMilliseconds += elapsedMilliseconds
    let allocationAfter = measureAllocations ? defaultZoneStatistics() : nil
    let points = result.segments.reduce(0) { $0 + $1.samples.count }
    if let allocationBefore, let allocationAfter, !silent {
        let liveBytesDelta = Int64(allocationAfter.size_in_use) - Int64(allocationBefore.size_in_use)
        let allocatedBytesDelta = Int64(allocationAfter.size_allocated) - Int64(allocationBefore.size_allocated)
        let liveBlocksDelta = Int64(allocationAfter.blocks_in_use) - Int64(allocationBefore.blocks_in_use)
        print("PLANE_ALLOCATION_PROBE quality=\(qualityName) repetition=\(repetition) status=\(result.status) points=\(points) evaluations=\(result.evaluationCount) refinements=\(result.refinementCount) elapsed_ms=\(elapsedMilliseconds) default_zone_live_bytes_delta=\(liveBytesDelta) default_zone_allocated_bytes_delta=\(allocatedBytesDelta) default_zone_live_blocks_delta=\(liveBlocksDelta)")
    } else if !silent {
        print("PLANE_ALLOCATION_PROBE quality=\(qualityName) repetition=\(repetition) status=\(result.status) points=\(points) evaluations=\(result.evaluationCount) refinements=\(result.refinementCount) elapsed_ms=\(elapsedMilliseconds)")
    }
    guard result.status == .completed,
          points == expectedPoints,
          result.evaluationCount == expectedEvaluations,
          result.refinementCount == expectedRefinements else {
        fatalError("probe output differs from Iteration 712 fixture")
    }
}
if silent {
    print("PLANE_ALLOCATION_PROFILE_PROBE quality=\(qualityName) repetitions=\(repetitions) total_sample_ms=\(totalElapsedMilliseconds) expected_points=\(expectedPoints) status=completed")
}
