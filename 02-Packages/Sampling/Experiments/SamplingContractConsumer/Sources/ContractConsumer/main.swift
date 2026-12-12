import Foundation
import MathSemantics
import Sampling

let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
let parameter = try scope.symbol(for: declaration)
let sourceBasis = SamplingSourceBasis(sourceIdentity: UUID(), revision: 1)
let domain = try SamplingDomain(lowerBound: -1, upperBound: 1)
let definition = CurveSamplingDefinition.explicit(.symbol(parameter))
let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "consumer")
let frame = SamplingCoordinateFrameID(rawValue: UUID())
let target = try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame), maximumError: 0.01)
let contract = try CurveSamplingContractRequest(
    sourceBasis: sourceBasis, definition: definition, independentVariable: parameter,
    domain: domain, domainCondition: nil, quality: .standard, evaluator: evaluator, targets: [target]
)
let capability = SamplingEvaluationCapability(revision: 1, method: "consumer") { _, _, value in
    .value(value)
}
let engine = SamplingEngine()
let native = try engine.sample(contract, using: capability)
precondition(native.mappingFidelity == .nativeProducer && !native.segments.isEmpty)

let branch = PiecewiseCurveBranch(
    definition: .explicit(.symbol(parameter)), independentVariable: parameter,
    domain: domain, domainCondition: nil
)
let branchID = CurveSamplingBranchID(rawValue: UUID())
let piecewiseContract = try PiecewiseCurveSamplingContractRequest(
    sourceBasis: sourceBasis,
    branches: [.init(id: branchID, definition: branch.definition, independentVariable: parameter,
                     domain: domain, domainCondition: nil)],
    quality: .standard, evaluator: evaluator, targets: [target]
)
let nativePiecewise = try engine.sample(piecewiseContract, using: capability)
precondition(nativePiecewise.mappingFidelity == .nativeProducer && nativePiecewise.branchResults.first?.id == branchID)

let partition = try CurveParameterPartition(cuts: [-1, 1])
let coverageBranch = try CurveCoverageLedger.Branch(
    id: CurveSamplingBranchID(rawValue: UUID()), partition: partition,
    dispositions: [.covered(evidence: []), .unknown(.legacyHasNoCoverageRecord), .covered(evidence: [])]
)
let ledger = try CurveCoverageLedger(branches: [coverageBranch])
let assessment = CurveSamplingQualityEvaluator.assess(target: target, evidence: [], coverage: ledger)
precondition(contract.targets.count == 1 && assessment.state == .unknown)
