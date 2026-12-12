import Foundation
import MathSemantics
@testable import Sampling
import Testing

@Test func curveContractPartitionAlternatesPointAndOpenSpanAtoms() throws {
    let partition = try CurveParameterPartition(cuts: [-1, 0, 2])
    #expect(partition.atomCount == 5)
    #expect(try partition.atom(at: 0) == .point(-1))
    #expect(try partition.atom(at: 1) == .openSpan(-1, 0))
    #expect(try partition.atom(at: 2) == .point(0))
    #expect(try partition.atom(at: 3) == .openSpan(0, 2))
    #expect(try partition.atom(at: 4) == .point(2))
}

@Test func curveContractRejectsInvalidPartitionAndMisalignedCoverage() throws {
    #expect(throws: CurveSamplingContractError.self) {
        try CurveParameterPartition(cuts: [0, 0])
    }
    let partition = try CurveParameterPartition(cuts: [0, 1])
    #expect(throws: CurveSamplingContractError.self) {
        try CurveCoverageLedger.Branch(id: CurveSamplingBranchID(rawValue: UUID()),
            partition: partition, dispositions: [.covered(evidence: [])])
    }
}

@Test func diagnosticsCannotCertifyTargetAsMet() throws {
    let provider = try SamplingEvaluatorBasis(identity: UUID(), revision: 3, method: "test")
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let target = try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame), maximumError: 0.1)
    let evidence = try CurveSamplingEvidence(metric: .worldDistance(frame: frame),
        observedValue: 0.01, provider: provider)
    let assessment = CurveSamplingQualityEvaluator.assess(target: target, evidence: [evidence])
    #expect(assessment.state == .unknown)
    #expect(assessment.reasons.contains(.noAcceptedBound))
}

@Test func finiteDiagnosticsNeverBecomeBoundsWhenTargetThresholdIsLowered() throws {
    let branchID = CurveSamplingBranchID(rawValue: UUID())
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "diagnostic-only")
    let target = try CurveSamplingQualityTarget(
        metric: .worldDistance(frame: frame), maximumError: 0.1,
        minimumEvidenceStrength: .finiteDiagnostic
    )
    let diagnostic = try CurveSamplingEvidence(
        branch: branchID, atomIndex: 1, metric: .worldDistance(frame: frame),
        observedValue: 0.01, provider: evaluator
    )
    let partition = try CurveParameterPartition(cuts: [0, 1])
    let branch = try CurveCoverageLedger.Branch(
        id: branchID, partition: partition,
        dispositions: [.covered(evidence: []), .covered(evidence: [diagnostic.id]), .covered(evidence: [])]
    )
    let ledger = try CurveCoverageLedger(branches: [branch], evidence: [diagnostic])
    let assessment = CurveSamplingQualityEvaluator.assess(target: target, evidence: [diagnostic], coverage: ledger)
    #expect(assessment.state == .unknown)
    #expect(assessment.reasons.contains(.noAcceptedBound))
}

@Test func targetRejectsNonfiniteAndNonpositiveTolerance() throws {
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    #expect(throws: CurveSamplingContractError.self) {
        try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame), maximumError: .infinity)
    }
    #expect(throws: CurveSamplingContractError.self) {
        try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame), maximumError: 0)
    }
}

@Test func ledgerEvidenceReferencesMustMatchBranchAndAtom() throws {
    let branchID = CurveSamplingBranchID(rawValue: UUID())
    let partition = try CurveParameterPartition(cuts: [0, 1])
    let provider = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "ledger-test")
    let record = try CurveSamplingEvidence(branch: branchID, atomIndex: 0,
        metric: .worldDistance(frame: SamplingCoordinateFrameID(rawValue: UUID())),
        observedValue: 0.02, provider: provider)
    let branch = try CurveCoverageLedger.Branch(id: branchID, partition: partition,
        dispositions: [.covered(evidence: [record.id]), .unknown(.legacyHasNoCoverageRecord), .covered(evidence: [])])
    _ = try CurveCoverageLedger(branches: [branch], evidence: [record])
    #expect(throws: CurveSamplingContractError.self) { try CurveCoverageLedger(branches: [branch]) }
}

@Test func contractRequiresAViewSnapshotForPixelGoals() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let viewport = try SamplingViewport(xRange: SamplingDomain(lowerBound: -1, upperBound: 1),
        yRange: SamplingDomain(lowerBound: -1, upperBound: 1), pixelWidth: 400, pixelHeight: 400)
    let request = try CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: .symbol(x), independentVariable: x, domain: try SamplingDomain(lowerBound: -1, upperBound: 1),
        domainCondition: nil, quality: .standard, viewport: viewport)
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "view-test")
    let snapshot = SamplingViewSnapshotID(rawValue: UUID())
    let target = try CurveSamplingQualityTarget(metric: .screenPixels(view: snapshot), maximumError: 0.5)
    #expect(throws: CurveSamplingContractError.self) {
        try CurveSamplingContractRequest(request: request, evaluator: evaluator, targets: [target])
    }
    _ = try CurveSamplingContractRequest(request: request, evaluator: evaluator, targets: [target], viewSnapshot: snapshot)
}

@Test func executionControlSharesTheExistingCooperativeCancellationToken() throws {
    let cancellation = SamplingCancellation()
    let control = try CurveSamplingExecutionControl(budget: SamplingBudget(), cancellation: cancellation)
    #expect(!control.cancellation.isCancelled)
    cancellation.cancel()
    #expect(control.cancellation.isCancelled)
    #expect(control.budget.outputElements == nil)
}

@Test func legacyCompletionDoesNotBecomeIntervalCoverageOrQualityProof() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: .symbol(x), independentVariable: x,
        domain: try SamplingDomain(lowerBound: -1, upperBound: 1), domainCondition: nil,
        quality: .interactivePreview)
    let evaluator = SamplingEvaluationCapability(revision: 7, method: "contract-test") { _, _, value in
        .value(value)
    }
    let result = SamplingEngine().sample(request, using: evaluator)
    let evaluatorBasis = try SamplingEvaluatorBasis(identity: UUID(), revision: 7, method: "contract-test")
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let target = try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame), maximumError: 1)
    let contract = try CurveSamplingContractRequest(request: request, evaluator: evaluatorBasis, targets: [target])
    let mapped = try CurveSamplingLegacyAdapter.map(result, for: contract)
    #expect(mapped.outcome == .completed)
    #expect(mapped.mappingFidelity == .lossy)
    #expect(mapped.coverage.branches[0].dispositions.contains { if case .unknown(.legacyHasNoCoverageRecord) = $0 { true } else { false } })
    #expect(mapped.assessments[0].state == .unknown)

    let staleEvaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 7, method: "different-method")
    let staleContract = try CurveSamplingContractRequest(request: request, evaluator: staleEvaluator, targets: [target])
    #expect(throws: CurveSamplingContractError.self) {
        try CurveSamplingLegacyAdapter.map(result, for: staleContract)
    }

    let nonfinitePointResult = CurveSamplingResult(basis: result.basis, status: result.status,
        segments: [CurveSegment(samples: [CurveSample(x: .nan, y: 0, parameter: 0)])], diagnostics: [],
        evaluationCount: result.evaluationCount, refinementCount: result.refinementCount,
        maximumObservedMidpointDeviation: result.maximumObservedMidpointDeviation, provenance: result.provenance)
    let nonfiniteMap = try CurveSamplingLegacyAdapter.map(nonfinitePointResult, for: contract)
    #expect(nonfiniteMap.coverage.branches[0].dispositions[2] == .unknown(.legacyHasNoCoverageRecord))
}

@Test func piecewiseContractKeepsBranchCoverageIdentitiesSeparate() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let branches = [
        PiecewiseCurveBranch(definition: .explicit(.symbol(t)), independentVariable: t,
            domain: try SamplingDomain(lowerBound: -1, upperBound: 0), domainCondition: nil),
        PiecewiseCurveBranch(definition: .explicit(.symbol(t)), independentVariable: t,
            domain: try SamplingDomain(lowerBound: 0, upperBound: 1), domainCondition: nil),
    ]
    let request = try PiecewiseCurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 2),
        branches: branches, quality: .interactivePreview)
    let evaluator = SamplingEvaluationCapability(revision: 2, method: "piecewise-contract-test") { _, _, value in
        .value(value)
    }
    let result = SamplingEngine().sample(request, using: evaluator)
    let evaluatorBasis = try SamplingEvaluatorBasis(identity: UUID(), revision: 2, method: "piecewise-contract-test")
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let target = try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame), maximumError: 1)
    let ids = [CurveSamplingBranchID(rawValue: UUID()), CurveSamplingBranchID(rawValue: UUID())]
    let contractBranches = zip(ids, branches).map { PiecewiseCurveSamplingContractRequest.Branch(id: $0.0, request: $0.1) }
    let contract = try PiecewiseCurveSamplingContractRequest(request: request, evaluator: evaluatorBasis,
        branches: contractBranches, targets: [target])
    let mapped = try CurveSamplingLegacyAdapter.map(result, for: contract)
    #expect(mapped.coverage.branches.map(\.id) == ids)
    #expect(mapped.coverage.branches.count == 2)

    let stopped = PiecewiseCurveSamplingResult(basis: request.basis(evaluatorRevision: 2),
        status: .budgetExceeded(.maximumEvaluations), branchResults: [], diagnostics: [],
        evaluationCount: 0, refinementCount: 0)
    let stoppedContractResult = try CurveSamplingLegacyAdapter.map(stopped, for: contract)
    #expect(stoppedContractResult.coverage.branches.allSatisfy { branch in
        branch.dispositions.allSatisfy { $0 == .unexecuted(.budget) }
    })
}

@Test func nativeCurveProducerRecordsDecisionSpansWithoutChangingLegacyGeometry() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 5),
        expression: .symbol(x), independentVariable: x,
        domain: try SamplingDomain(lowerBound: -1, upperBound: 1), domainCondition: nil,
        quality: .interactivePreview
    )
    let capability = SamplingEvaluationCapability(revision: 8, method: "native-contract-test") { _, _, value in
        .value(value)
    }
    let engine = SamplingEngine()
    let legacy = engine.sample(request, using: capability)
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 8, method: capability.method)
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let target = try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame), maximumError: 0.1)
    let contractRequest = try CurveSamplingContractRequest(request: request, evaluator: evaluator, targets: [target])
    let native = try engine.sample(contractRequest, using: capability)

    #expect(native.mappingFidelity == .nativeProducer)
    #expect(native.status == CurveSamplingContractResult.status(from: legacy.status))
    #expect(native.segments == legacy.segments.map { segment in
        CurveSamplingContractSegment(vertices: segment.samples.map {
            CurveSamplingContractVertex(x: $0.x, y: $0.y, parameter: $0.parameter)
        })
    })
    #expect(native.evaluationCount == legacy.evaluationCount)
    #expect(native.refinementCount == legacy.refinementCount)
    #expect(native.coverage.branches[0].id == CurveSamplingBranchID(rawValue: request.sourceBasis.sourceIdentity))
    #expect(native.coverage.branches[0].dispositions.contains { if case .covered = $0 { true } else { false } })
    #expect(native.coverage.branches[0].dispositions.allSatisfy { if case .unknown(.legacyHasNoCoverageRecord) = $0 { false } else { true } })
    #expect(native.assessments[0].state == .unknown)
}

@Test func nativePiecewiseProducerRetainsDuplicateBranchIdentityAndSharedWork() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let branch = PiecewiseCurveBranch(definition: .explicit(.symbol(t)), independentVariable: t,
        domain: try SamplingDomain(lowerBound: -1, upperBound: 1), domainCondition: nil)
    let branches = [branch, branch]
    let request = try PiecewiseCurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 2),
        branches: branches, quality: .interactivePreview
    )
    let capability = SamplingEvaluationCapability(revision: 2, method: "native-piecewise-test") { _, _, value in
        .value(value)
    }
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 2, method: capability.method)
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let target = try CurveSamplingQualityTarget(metric: .worldDistance(frame: frame), maximumError: 0.1)
    let ids = [CurveSamplingBranchID(rawValue: UUID()), CurveSamplingBranchID(rawValue: UUID())]
    let contract = try PiecewiseCurveSamplingContractRequest(
        request: request, evaluator: evaluator,
        branches: zip(ids, branches).map { .init(id: $0.0, request: $0.1) }, targets: [target]
    )
    let legacy = SamplingEngine().sample(request, using: capability)
    let native = try SamplingEngine().sample(contract, using: capability)
    #expect(native.mappingFidelity == .nativeProducer)
    #expect(native.status == CurveSamplingContractResult.status(from: legacy.status))
    #expect(native.coverage.branches.map(\.id) == ids)
    #expect(native.branchResults.count == 2)
    #expect(native.branchResults[0].evaluationCount > 0)
    #expect(native.branchResults[1].evaluationCount == 0)
    #expect(native.coverage.branches.allSatisfy { branch in
        branch.dispositions.contains { if case .covered = $0 { true } else { false } }
    })
}

@Test func nativeProducerCoversParametricAndPolarCurveEntrypoints() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "t")
    let t = try scope.symbol(for: declaration)
    let definitions: [CurveSamplingDefinition] = [
        .parametric(x: .symbol(t), y: .symbol(t)),
        .polar(radius: .symbol(t)),
    ]
    let engine = SamplingEngine()
    let capability = SamplingEvaluationCapability(revision: 2, method: "non-explicit-native") { _, _, value in
        .value(value)
    }
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 2, method: capability.method)
    for definition in definitions {
        let request = try CurveSamplingRequest(
            sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
            definition: definition, independentVariable: t,
            domain: try SamplingDomain(lowerBound: -0.5, upperBound: 0.5), domainCondition: nil,
            quality: .interactivePreview
        )
        let target = try CurveSamplingQualityTarget(
            metric: .worldDistance(frame: SamplingCoordinateFrameID(rawValue: UUID())), maximumError: 0.1
        )
        let contract = try CurveSamplingContractRequest(request: request, evaluator: evaluator, targets: [target])
        let legacy = engine.sample(request, using: capability)
        let native = try engine.sample(contract, using: capability)
        #expect(native.segments == legacy.segments.map { segment in
            CurveSamplingContractSegment(vertices: segment.samples.map {
                CurveSamplingContractVertex(x: $0.x, y: $0.y, parameter: $0.parameter)
            })
        })
        #expect(native.mappingFidelity == .nativeProducer)
        #expect(native.coverage.branches[0].dispositions.contains { if case .covered = $0 { true } else { false } })
        #expect(native.coverage.branches[0].dispositions.allSatisfy {
            if case .unknown(.legacyHasNoCoverageRecord) = $0 { false } else { true }
        })
    }
}

@Test func conflictingConditionalEvidenceDoesNotDependOnInputOrder() throws {
    let branchID = CurveSamplingBranchID(rawValue: UUID())
    let partition = try CurveParameterPartition(cuts: [0, 1])
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "conflict-test")
    let low = try CurveSamplingEvidence(
        branch: branchID, atomIndex: 1, metric: .worldDistance(frame: frame),
        strength: .conditionalMathematicalBound, observedValue: 0.02, provider: evaluator,
        method: "bound-a", assumptions: ["test assumption"]
    )
    let high = try CurveSamplingEvidence(
        branch: branchID, atomIndex: 1, metric: .worldDistance(frame: frame),
        strength: .conditionalMathematicalBound, observedValue: 0.2, provider: evaluator,
        method: "bound-b", assumptions: ["test assumption"]
    )
    let branch = try CurveCoverageLedger.Branch(
        id: branchID, partition: partition,
        dispositions: [.covered(evidence: []), .covered(evidence: [low.id, high.id]), .covered(evidence: [])]
    )
    let ledger = try CurveCoverageLedger(branches: [branch], evidence: [low, high])
    let target = try CurveSamplingQualityTarget(
        metric: .worldDistance(frame: frame), maximumError: 0.1,
        minimumEvidenceStrength: .conditionalMathematicalBound
    )
    let forward = CurveSamplingQualityEvaluator.assess(target: target, evidence: [low, high], coverage: ledger)
    let reversed = CurveSamplingQualityEvaluator.assess(target: target, evidence: [high, low], coverage: ledger)
    #expect(forward == reversed)
    #expect(forward.state == .unknown)
}

@Test func overlappingProducerSpanEventsFailClosedAsUnknown() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: .symbol(x), independentVariable: x,
        domain: try SamplingDomain(lowerBound: -1, upperBound: 1), domainCondition: nil,
        quality: .standard
    )
    let capability = SamplingEvaluationCapability(revision: 1, method: "span-conflict") { _, _, value in
        .value(value)
    }
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: capability.method)
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let target = try CurveSamplingQualityTarget(
        metric: .worldDistance(frame: frame), maximumError: 0.1,
        minimumEvidenceStrength: .conditionalMathematicalBound
    )
    let contract = try CurveSamplingContractRequest(request: request, evaluator: evaluator, targets: [target])
    let branchID = CurveSamplingBranchID(rawValue: request.sourceBasis.sourceIdentity)
    let native = AdaptiveCurveSampler().sample(request, using: capability, producerBranchID: branchID).result
    var trace = try #require(native.nativeProducerTrace)
    let original = try #require(trace.spans.first)
    trace.spans.append(CurveProducerOpenSpan(
        lower: original.lower, upper: original.upper,
        disposition: .knownUndefined
    ))
    let conflicted = CurveSamplingResult(
        basis: native.basis, status: native.status, segments: native.segments,
        diagnostics: native.diagnostics, evaluationCount: native.evaluationCount,
        refinementCount: native.refinementCount,
        maximumObservedMidpointDeviation: native.maximumObservedMidpointDeviation,
        provenance: native.provenance, nativeProducerTrace: trace
    )
    let mapped = try CurveSamplingNativeProducerAdapter.map(conflicted, request: contract, branchID: branchID)
    #expect(mapped.0.branches[0].dispositions.contains { if case .unknown(.invalidOrMissingParameter) = $0 { true } else { false } })
}

@Test func nativeProducerEmitsConditionalSpanBoundsAndHonorsConsumerThreshold() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let expression = Expr.binary(.power, .symbol(x), .number(try ExactNumber(numerator: 2)))
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 3),
        expression: expression, independentVariable: x,
        domain: try SamplingDomain(lowerBound: -1, upperBound: 1), domainCondition: nil,
        quality: .standard
    )
    let capability = SamplingEvaluationCapability(revision: 4, method: "conditional-bound-test") { _, _, value in
        .value(value * value)
    }
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 4, method: capability.method)
    let frame = SamplingCoordinateFrameID(rawValue: UUID())
    let target = try CurveSamplingQualityTarget(
        metric: .worldDistance(frame: frame), maximumError: 0.2,
        minimumEvidenceStrength: .conditionalMathematicalBound
    )
    let contract = try CurveSamplingContractRequest(request: request, evaluator: evaluator, targets: [target])
    let result = try SamplingEngine().sample(contract, using: capability)
    let bounds = result.evidence.filter { $0.strength == .conditionalMathematicalBound }
    #expect(!bounds.isEmpty)
    #expect(bounds.allSatisfy { $0.assumptions.contains(where: { $0.contains("evaluator") }) })
    #expect(result.assessments[0].state == .meets)

    let strictTarget = try CurveSamplingQualityTarget(
        metric: .worldDistance(frame: frame), maximumError: 0.2,
        minimumEvidenceStrength: .endToEndValidated
    )
    let strictContract = try CurveSamplingContractRequest(request: request, evaluator: evaluator, targets: [strictTarget])
    let strictResult = try SamplingEngine().sample(strictContract, using: capability)
    #expect(strictResult.assessments[0].state == .unknown)
}

@Test func nativeProducerMarksPreCancelledDomainUnexecuted() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: .symbol(x), independentVariable: x,
        domain: try SamplingDomain(lowerBound: 0, upperBound: 1), domainCondition: nil,
        quality: .interactivePreview
    )
    let capability = SamplingEvaluationCapability(revision: 1, method: "cancel-test") { _, _, value in .value(value) }
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: capability.method)
    let target = try CurveSamplingQualityTarget(
        metric: .worldDistance(frame: SamplingCoordinateFrameID(rawValue: UUID())), maximumError: 0.1
    )
    let contract = try CurveSamplingContractRequest(request: request, evaluator: evaluator, targets: [target])
    let cancellation = SamplingCancellation()
    cancellation.cancel()
    let result = try SamplingEngine().sample(contract, using: capability, cancellation: cancellation)
    #expect(result.outcome == .cancelled)
    #expect(result.coverage.branches[0].dispositions.allSatisfy { $0 == .unexecuted(.cancelled) })
}

@Test func nativeProducerDoesNotRelabelPixelEvidenceAsWorldDistance() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let viewport = try SamplingViewport(
        xRange: SamplingDomain(lowerBound: -1, upperBound: 1),
        yRange: SamplingDomain(lowerBound: -1, upperBound: 1), pixelWidth: 400, pixelHeight: 400
    )
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: .symbol(x), independentVariable: x,
        domain: SamplingDomain(lowerBound: -1, upperBound: 1), domainCondition: nil,
        quality: .standard, viewport: viewport
    )
    let capability = SamplingEvaluationCapability(revision: 1, method: "metric-isolation") { _, _, value in
        .value(value * value)
    }
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: capability.method)
    let worldTarget = try CurveSamplingQualityTarget(
        metric: .worldDistance(frame: SamplingCoordinateFrameID(rawValue: UUID())), maximumError: 0.1,
        minimumEvidenceStrength: .conditionalMathematicalBound
    )
    let contract = try CurveSamplingContractRequest(request: request, evaluator: evaluator, targets: [worldTarget])
    let result = try SamplingEngine().sample(contract, using: capability)
    #expect(result.evidence.isEmpty)
    #expect(result.assessments[0].state == .unknown)
}

@Test func nativeProducerRecordsSyntacticallyProvenConditionExclusionAsOpenSpan() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let variable = Expr.symbol(x)
    let zero = Expr.number(try ExactNumber(numerator: 0))
    let condition = Condition.comparison(.greaterThanOrEqual, variable, zero)
    let request = try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: variable, independentVariable: x,
        domain: try SamplingDomain(lowerBound: -1, upperBound: 1), domainCondition: condition,
        quality: .interactivePreview
    )
    let conditionEvidence = SamplingConditionEvidence.binary64PointObservation(method: "test")
    let capability = SamplingEvaluationCapability(
        revision: 1, method: "condition-native-test",
        evaluate: { _, _, value in .value(value) },
        evaluateCondition: { _, _, value in
            value >= 0 ? .satisfied(conditionEvidence) : .rejected(conditionEvidence)
        }
    )
    let evaluator = try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: capability.method)
    let target = try CurveSamplingQualityTarget(
        metric: .worldDistance(frame: SamplingCoordinateFrameID(rawValue: UUID())), maximumError: 0.1
    )
    let contract = try CurveSamplingContractRequest(request: request, evaluator: evaluator, targets: [target])
    let result = try SamplingEngine().sample(contract, using: capability)
    let branch = result.coverage.branches[0]
    let excludedOpenSpanExists = branch.dispositions.enumerated().contains { index, disposition in
        guard !index.isMultiple(of: 2) else { return false }
        if case .excluded = disposition { return true }
        return false
    }
    #expect(excludedOpenSpanExists)
}
