import Foundation
import MathSemantics
import Sampling
import SamplingContractPrototype
import SpaceSurfacePrototype
import Testing

@Test func curveAndSurfacePartitionsOwnBoundariesAndZeroMeasureStrataExactlyOnce() throws {
    let curve = try CurvePartition(parameterCuts: [-1, 0, 1])
    #expect(curve.atomCount == 5)
    let curveMeasures = try (0..<curve.atomCount).map { try curve.measure(of: $0) }
    #expect(curveMeasures.filter { $0 == 0 }.count == 3)
    #expect(curveMeasures.reduce(0, +) == 2)

    let surface = try SurfacePartition(uCuts: [-1, 0, 1], vCuts: [-2, 2])
    #expect(surface.atomCount == 15)
    let zeroMeasure = try (0..<surface.atomCount).filter { try surface.measure(of: $0) == 0 }
    #expect(zeroMeasure.count == 13)
    let surfaceMeasures = try (0..<surface.atomCount).map { try surface.measure(of: $0) }
    #expect(surfaceMeasures.reduce(0, +) == 8)
    let uniqueUIndices = try Set((0..<surface.atomCount).map { try surface.indices(for: $0).u })
    #expect(uniqueUIndices.count == surface.u.atomCount)
}

@Test func surfaceCellComplexSplitsHangingQuadtreeEdgesIntoUniqueStrata() throws {
    func square(_ x0: Int64, _ y0: Int64, _ x1: Int64, _ y1: Int64) -> SurfaceComplexFaceInput {
        SurfaceComplexFaceInput(vertices: [SurfaceGridPoint(x: x0, y: y0),
            SurfaceGridPoint(x: x1, y: y0), SurfaceGridPoint(x: x1, y: y1),
            SurfaceGridPoint(x: x0, y: y1)], state: .covered, errorBound: 0)
    }
    let complex = try SurfaceCellComplex(faceInputs: [
        square(0, 0, 2, 2), square(0, 2, 2, 4),
        square(2, 0, 4, 1), square(2, 1, 4, 2),
        square(2, 2, 4, 3), square(2, 3, 4, 4),
    ], gridScale: 4, domainWidth: 4, domainHeight: 4)
    #expect(complex.validation.faceCount == 6)
    #expect(complex.validation.eulerCharacteristic == 1)
    #expect(complex.validation.boundaryConnected)
    #expect(complex.validation.doubledArea == 32)
    #expect(complex.validation.pairwiseCrossingCheckPerformed)
    #expect(try (0..<complex.atomCount).map { try complex.measure(of: $0) }.reduce(0, +) == 16)
    let hangingPoint = try #require(complex.vertices.firstIndex(of: SurfaceGridPoint(x: 2, y: 1)))
    let splitBoundarySegments = complex.edges.filter { edge in
        let a = complex.vertices[edge.endpoints.0], b = complex.vertices[edge.endpoints.1]
        return (a == SurfaceGridPoint(x: 2, y: 0) && b == SurfaceGridPoint(x: 2, y: 1))
            || (a == SurfaceGridPoint(x: 2, y: 1) && b == SurfaceGridPoint(x: 2, y: 2))
    }
    #expect(splitBoundarySegments.count == 2)
    #expect(splitBoundarySegments.allSatisfy { $0.incidentFaces.count == 2 && $0.orientationSum == 0 })
    #expect(complex.vertexAtomRange.contains(complex.faces.count + complex.edges.count + hangingPoint))

    var ledger = try SurfaceComplexCoverageLedger(complex: complex)
    for atom in 0..<complex.atomCount { try ledger.assign(atom, state: .covered) }
    #expect(ledger.summary.geometryComplete)
    #expect(ledger.summary.coveredMeasure == 16)
    #expect(ledger.summary.zeroMeasureAtomCount == complex.edges.count + complex.vertices.count)

    let duplicateFace = square(0, 0, 4, 4)
    #expect(throws: SurfaceComplexBuildError.invalidEdgeIncidence) {
        try SurfaceCellComplex(faceInputs: [duplicateFace, duplicateFace], gridScale: 4)
    }
}

@Test func adaptiveQuadtreeAdapterPreservesRectangularLeavesAndNVBAdapterPreservesTriangles() throws {
    let domain = SpaceSurfacePrototype.Rectangle2D(u: -1...1, v: -1...1)
    let surface = SpaceSurfacePrototype.SurfaceDefinition(name: "flat-partition-fixture", domain: domain,
        evaluate: { u, v in SpaceSurfacePrototype.Vector3(u, v, 0) },
        hessianOperatorNormUpperBound: { cell in cell.u.lowerBound < 0 ? 8 : 0 })
    let depth = 4
    let quadtreeResult = SpaceSurfacePrototype.AdaptiveQuadtreeSampler.sample(surface,
        request: SpaceSurfacePrototype.AdaptiveQuadtreeRequest(positionTolerance: 0.05,
            maximumDepth: depth, maximumLeaves: 4_000))
    let quadtree = try ExistingResultAdapter.mapSpaceQuadtree(quadtreeResult,
        domain: domain, maximumDepth: depth)
    #expect(quadtree.outcome == .completed)
    #expect(quadtree.losslessForCoverage)
    #expect(quadtree.ledger.complex.faces.count == quadtreeResult.cells.count)
    #expect(quadtree.ledger.summary.ledgerComplete)
    #expect(quadtree.ledger.summary.coveredMeasure > 0)
    #expect(quadtree.ledger.complex.validation.boundaryConnected)

    let nvbSurface = SpaceSurfacePrototype.SurfaceDefinition(name: "flat-nvb-fixture", domain: domain,
        evaluate: { u, v in SpaceSurfacePrototype.Vector3(u, v, 0) },
        hessianOperatorNormUpperBound: { _ in 0 })
    let nvbResult = SpaceSurfacePrototype.NVBAdaptiveSampler.sample(nvbSurface,
        request: SpaceSurfacePrototype.NVBRequest(positionTolerance: 0.25,
            maximumDepth: depth, maximumTriangles: 512))
    let nvb = try ExistingResultAdapter.mapSpaceNVBComplex(nvbResult,
        domain: domain, maximumDepth: depth)
    #expect(nvb.outcome == .completed)
    #expect(nvb.losslessForCoverage)
    #expect(nvb.ledger.complex.faces.count == nvbResult.cells.count)
    #expect(nvb.ledger.complex.faces.allSatisfy { $0.vertices.count == 3 })
    #expect(nvb.ledger.summary.ledgerComplete)
    #expect(nvb.ledger.summary.geometryComplete)
}

@Test func surfaceComplexCostScalesAcrossRectangularAndTriangularPartitions() throws {
    let clock = ContinuousClock()
    for n in [8, 16, 32] {
        for triangular in [false, true] {
            var faces: [SurfaceComplexFaceInput] = []
            faces.reserveCapacity(n * n * (triangular ? 2 : 1))
            for y in 0..<n {
                for x in 0..<n {
                    let p00 = SurfaceGridPoint(x: Int64(x), y: Int64(y))
                    let p10 = SurfaceGridPoint(x: Int64(x + 1), y: Int64(y))
                    let p11 = SurfaceGridPoint(x: Int64(x + 1), y: Int64(y + 1))
                    let p01 = SurfaceGridPoint(x: Int64(x), y: Int64(y + 1))
                    if triangular {
                        faces.append(SurfaceComplexFaceInput(vertices: [p00, p10, p11], state: .covered))
                        faces.append(SurfaceComplexFaceInput(vertices: [p00, p11, p01], state: .covered))
                    } else {
                        faces.append(SurfaceComplexFaceInput(vertices: [p00, p10, p11, p01], state: .covered))
                    }
                }
            }
            var builds: [Double] = [], summaries: [Double] = [], assessments: [Double] = []
            var atomCount = 0
            var referenceChecked = false
            for _ in 0..<7 {
                let start = clock.now
                let complex = try SurfaceCellComplex(faceInputs: faces, gridScale: Int64(n))
                atomCount = complex.atomCount
                if triangular && n == 32 && !referenceChecked {
                    #expect(complex.validation.parameterDomainCoverageCertified)
                    #expect(!complex.validation.pairwiseCrossingCheckPerformed)
                    #expect(!independentReferenceFindsCrossing(complex))
                    referenceChecked = true
                }
                let built = clock.now
                var ledger = try SurfaceComplexCoverageLedger(complex: complex)
                for atom in 0..<complex.atomCount { try ledger.assign(atom, state: .covered) }
                let summary = ledger.summary
                let summarized = clock.now
                let assessment = ContractAssessment.assess(ledger, coverage: .requireGeometryEverywhere)
                let assessed = clock.now
                #expect(summary.ledgerComplete)
                #expect(summary.geometryComplete)
                #expect(assessment.status == .meets)
                builds.append(milliseconds(start.duration(to: built)))
                summaries.append(milliseconds(built.duration(to: summarized)))
                assessments.append(milliseconds(summarized.duration(to: assessed)))
            }
            print("SURFACE_COMPLEX_COST shape=\(triangular ? "triangles" : "quads") grid=\(n) faces=\(faces.count) atoms=\(atomCount) build_median_ms=\(percentile(builds, 0.5)) build_p95_ms=\(percentile(builds, 0.95)) summary_median_ms=\(percentile(summaries, 0.5)) assessment_median_ms=\(percentile(assessments, 0.5))")
        }
    }
}

@Test func coverageLedgerRejectsDuplicateAtomsAndAccountsForUnknownAndUnexecutedSeparately() throws {
    let partition = try CurvePartition(parameterCuts: [0, 0.5, 1])
    var ledger = try CurveCoverageLedger(partition: partition)
    try ledger.assign(0, state: .covered)
    try ledger.assign(1, state: .covered)
    try ledger.assign(2, state: .unknown(.floatingPointResolution))
    try ledger.assign(3, state: .covered)
    try ledger.assign(4, state: .unexecuted(.cancellation))
    #expect(throws: ContractError.duplicateAssignment(0)) { try ledger.assign(0, state: .covered) }
    #expect(ledger.summary.assignedCount == 5)
    #expect(ledger.summary.coveredCount == 3)
    #expect(ledger.summary.unknownCount == 1)
    #expect(ledger.summary.unexecutedCount == 1)
    #expect(ledger.summary.coveredMeasure == 1)
    #expect(ledger.summary.ledgerComplete)
    #expect(!ledger.summary.domainAccounted)
    #expect(!ledger.summary.geometryComplete)
}

@Test func exclusionNeedsScopedClassificationAndOpenRegionsNeedMoreThanFiniteProbes() throws {
    let partition = try CurvePartition(parameterCuts: [0, 1])
    var ledger = try CurveCoverageLedger(partition: partition)
    try ledger.assign(0, state: .excluded, evidence: [EvidenceRecord(atom: 0,
        metric: .domainClassification, level: .finiteDiagnostic, value: .predicate(false),
        providerID: 1, methodID: 1)])
    #expect(throws: ContractError.missingClassificationEvidence(1)) {
        try ledger.assign(1, state: .excluded, evidence: [EvidenceRecord(atom: 1,
            metric: .domainClassification, level: .finiteDiagnostic, value: .predicate(false),
            providerID: 1, methodID: 1)])
    }
    try ledger.assign(1, state: .excluded, evidence: [EvidenceRecord(atom: 1,
        metric: .domainClassification, level: .conditionalMathematicalBound, value: .predicate(false),
            providerID: 2, methodID: 2, assumptionSetID: 2,
            derivation: .domainPredicate(classifierID: 1))])
    try ledger.assign(2, state: .excluded, evidence: [EvidenceRecord(atom: 2,
        metric: .domainClassification, level: .finiteDiagnostic, value: .predicate(false),
        providerID: 1, methodID: 1)])
    let strict = ContractAssessment.assess(ledger,
        coverage: .accountAll(acceptExcluded: [.conditionalMathematicalBound], acceptUndefined: []),
        verification: EvidenceVerificationContext(authorizedProviders: [
            EvidenceProviderMethod(providerID: 2, revision: 0, methodID: 2),
        ]))
    #expect(strict.status == .unknown)
    #expect(strict.reasons.contains(.unverifiedExcludedAtom(0)))
    let acceptsObservedPoint = ContractAssessment.assess(ledger,
        coverage: .accountAll(acceptExcluded: [.finiteDiagnostic, .conditionalMathematicalBound], acceptUndefined: []),
        verification: EvidenceVerificationContext(authorizedProviders: [
            EvidenceProviderMethod(providerID: 1, revision: 0, methodID: 1),
            EvidenceProviderMethod(providerID: 2, revision: 0, methodID: 2),
        ], verifiedAssumptionSetIDs: [2]))
    #expect(acceptsObservedPoint.status == .meets)
}

@Test func qualityRequiresScopedSufficientEvidenceAndNeverPromotesObservation() throws {
    let partition = try CurvePartition(parameterCuts: [0, 1])
    var ledger = try CurveCoverageLedger(partition: partition)
    for atom in 0..<partition.atomCount {
        let measure = try partition.measure(of: atom)
        let evidence = measure == 0 ? [] : [try EvidenceRecord(atom: atom, metric: .worldPosition,
            level: .finiteDiagnostic, value: .observation(0), providerID: 8, methodID: 1)]
        try ledger.assign(atom, state: .covered, evidence: evidence)
    }
    let goal = try MetricGoal(metric: .worldPosition, maximum: 0.1, acceptedEvidence: [.finiteDiagnostic])
    let reviewContext = EvidenceVerificationContext(authorizedProviders: [
        EvidenceProviderMethod(providerID: 8, revision: 0, methodID: 1),
        EvidenceProviderMethod(providerID: 8, revision: 0, methodID: 2),
    ])
    let result = ContractAssessment.assess(ledger, coverage: .requireGeometryEverywhere,
        metrics: [goal], verification: reviewContext)
    #expect(result.status == .unknown)
    #expect(result.reasons.contains(.unacceptableEvidence(1, .worldPosition, .finiteDiagnostic)))

    let passEvidence = try EvidenceRecord(atom: nil, metric: .connectivity, level: .finiteDiagnostic,
        value: .predicate(true), providerID: 8, methodID: 2)
    var localPreviewLedger = try CurveCoverageLedger(partition: partition)
    for atom in 0..<partition.atomCount {
        try localPreviewLedger.assign(atom, state: .covered)
    }
    try localPreviewLedger.addDomainEvidence(passEvidence)
    let preview = PredicateGoal(metric: .connectivity, acceptedEvidence: [.finiteDiagnostic])
    let conservativeConsumer = PredicateGoal(metric: .connectivity, acceptedEvidence: [.endToEndValidated])
    #expect(ContractAssessment.assess(localPreviewLedger, coverage: .requireGeometryEverywhere,
        predicates: [preview], verification: reviewContext).status == .meets)
    #expect(ContractAssessment.assess(localPreviewLedger, coverage: .requireGeometryEverywhere,
        predicates: [conservativeConsumer], verification: reviewContext).status == .unknown)
}

@Test func numericUpperBoundAboveTargetIsUnknownButAcceptedLowerBoundRefutesIt() throws {
    let partition = try CurvePartition(parameterCuts: [0, 1])
    var ledger = try CurveCoverageLedger(partition: partition)
    for atom in 0..<partition.atomCount { try ledger.assign(atom, state: .covered) }
    try ledger.addEvidence(EvidenceRecord(atom: 1, metric: .worldPosition,
        level: .conditionalMathematicalBound, value: .upperBound(0.2),
        providerID: 9, methodID: 1, assumptionSetID: 1,
        derivation: .curveLinearInterpolation(secondDerivativeBound: 1.5, parameterSpan: 1)))
    let strictGoal = try MetricGoal(metric: .worldPosition, maximum: 0.1,
        acceptedEvidence: [.conditionalMathematicalBound])
    let review = EvidenceVerificationContext(authorizedProviders: [
        EvidenceProviderMethod(providerID: 9, revision: 0, methodID: 1),
        EvidenceProviderMethod(providerID: 9, revision: 0, methodID: 3),
    ], verifiedAssumptionSetIDs: [1, 7])
    let assumptionsUnreviewed = ContractAssessment.assess(ledger, coverage: .requireGeometryEverywhere,
        metrics: [strictGoal], verification: EvidenceVerificationContext(authorizedProviders: review.authorizedProviders))
    #expect(assumptionsUnreviewed.status == .unknown)
    #expect(assumptionsUnreviewed.reasons.contains(.unverifiedEvidence(1, .worldPosition, .assumptionsNotVerified(1))))
    #expect(ContractAssessment.assess(ledger, coverage: .requireGeometryEverywhere,
        metrics: [strictGoal], verification: review).status == .unknown)
    try ledger.addEvidence(EvidenceRecord(atom: 1, metric: .worldPosition,
        level: .conditionalMathematicalBound, value: .lowerBound(0.2),
        providerID: 9, methodID: 3, assumptionSetID: 7,
        derivation: .exactAnalyticValue(0.2)))
    #expect(ContractAssessment.assess(ledger, coverage: .requireGeometryEverywhere,
        metrics: [strictGoal], verification: review).status == .doesNotMeet)

    var conflicting = try CurveCoverageLedger(partition: partition)
    for atom in 0..<partition.atomCount { try conflicting.assign(atom, state: .covered) }
    try conflicting.addEvidence(EvidenceRecord(atom: 1, metric: .worldPosition,
        level: .conditionalMathematicalBound, value: .upperBound(0.15),
        providerID: 9, methodID: 1, assumptionSetID: 1,
        derivation: .curveLinearInterpolation(secondDerivativeBound: 1.12, parameterSpan: 1)))
    try conflicting.addEvidence(EvidenceRecord(atom: 1, metric: .worldPosition,
        level: .conditionalMathematicalBound, value: .lowerBound(0.2),
        providerID: 9, methodID: 3, assumptionSetID: 7,
        derivation: .exactAnalyticValue(0.2)))
    let conflict = ContractAssessment.assess(conflicting, coverage: .requireGeometryEverywhere,
        metrics: [strictGoal], verification: review)
    #expect(conflict.status == .unknown)
    #expect(conflict.reasons.contains(.evidenceConflict(1, .worldPosition)))

    var reverseOrder = try CurveCoverageLedger(partition: partition)
    for atom in 0..<partition.atomCount {
        try reverseOrder.assign(atom, state: .covered)
    }
    try reverseOrder.addEvidence(EvidenceRecord(atom: 1, metric: .worldPosition,
        level: .conditionalMathematicalBound, value: .lowerBound(0.2),
        providerID: 9, methodID: 3, assumptionSetID: 7,
        derivation: .exactAnalyticValue(0.2)))
    try reverseOrder.addEvidence(EvidenceRecord(atom: 1, metric: .worldPosition,
        level: .conditionalMathematicalBound, value: .upperBound(0.21),
        providerID: 9, methodID: 1, assumptionSetID: 1,
        derivation: .curveLinearInterpolation(secondDerivativeBound: 1.6, parameterSpan: 1)))
    #expect(ContractAssessment.assess(reverseOrder, coverage: .requireGeometryEverywhere,
        metrics: [strictGoal], verification: review).status == .doesNotMeet)
}

@Test func budgetModesDistinguishHardReservationCooperativeOvershootAndUnmeasuredResources() throws {
    var budget = try ResourceBudgetLedger(rules: [
        BudgetRule(dimension: .evaluatorCalls, maximum: 2, enforcement: .strictReservation),
        BudgetRule(dimension: .wallNanoseconds, maximum: 10, enforcement: .cooperativeCheckpoint),
        BudgetRule(dimension: .memoryBytes, maximum: nil, enforcement: .unmeasurable),
        BudgetRule(dimension: .depth, maximum: 3, enforcement: .strictReservation),
        BudgetRule(dimension: .refinementUnits, maximum: 4, enforcement: .strictReservation),
        BudgetRule(dimension: .outputElements, maximum: 8, enforcement: .strictReservation),
    ])
    let strictReservation = budget.reserve(.evaluatorCalls, amount: 2)
    let strictOverLimit = budget.reserve(.evaluatorCalls)
    #expect(strictReservation)
    #expect(!strictOverLimit)
    #expect(budget.used(.evaluatorCalls) == 2)
    let cooperativeFirst = budget.reserve(.wallNanoseconds, amount: 8)
    let cooperativeOvershoot = budget.reserve(.wallNanoseconds, amount: 5)
    #expect(cooperativeFirst)
    #expect(cooperativeOvershoot)
    #expect(budget.exceeded(.wallNanoseconds))
    let afterCheckpoint = budget.reserve(.wallNanoseconds)
    let unmeasuredMemory = budget.reserve(.memoryBytes, amount: 4_096)
    #expect(!afterCheckpoint)
    #expect(unmeasuredMemory)
    #expect(budget.used(.memoryBytes) == 0)
    budget.observe(.memoryBytes, amount: 4_096)
    #expect(budget.used(.memoryBytes) == 0)
    #expect(!budget.exceeded(.memoryBytes))
    let depthAtLimit = budget.observeDepth(3)
    let depthPastLimit = budget.observeDepth(4)
    #expect(depthAtLimit)
    #expect(!depthPastLimit)
    #expect(budget.used(.depth) == 3)
    let refinementAtLimit = budget.reserve(.refinementUnits, amount: 4)
    let refinementPastLimit = budget.reserve(.refinementUnits)
    let outputAtLimit = budget.reserve(.outputElements, amount: 8)
    let outputPastLimit = budget.reserve(.outputElements)
    #expect(refinementAtLimit)
    #expect(!refinementPastLimit)
    #expect(outputAtLimit)
    #expect(!outputPastLimit)
}

private func foldedSurface() -> SpaceSurfacePrototype.SurfaceDefinition {
    let domain = SpaceSurfacePrototype.Rectangle2D(u: -1...1, v: -1...1)
    return SpaceSurfacePrototype.SurfaceDefinition(name: "folded", domain: domain,
        evaluate: { u, v in SpaceSurfacePrototype.Vector3(u * u, v, 0) },
        hessianOperatorNormUpperBound: { _ in 2 })
}

private func makePlaneResult(undefinedAtHalf: Bool = false) throws -> CurveSamplingResult {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let request = try CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: Expr.symbol(x), independentVariable: x,
        domain: SamplingDomain(lowerBound: 0, upperBound: 1), domainCondition: nil,
        quality: .standard)
    let evaluator = SamplingEvaluationCapability(revision: 7, method: "contract-fixture",
        evaluate: { _, binding, parameter in
            guard binding == x else { return .unsupported("unexpected symbol") }
            if undefinedAtHalf && parameter == 0.5 { return .undefined("fixture hole") }
            return .value(parameter)
        })
    return SamplingEngine().sample(request, using: evaluator)
}

@Test func actualPlaneCompletedResultKeepsGlobalObservationUnscopedAndQualityUnknown() throws {
    let result = try makePlaneResult()
    #expect(result.status == .completed)
    let mapped = try ExistingResultAdapter.mapPlane(result)
    #expect(mapped.outcome == .completed)
    #expect(mapped.aggregateMidpointDiagnostic != nil)
    let metadata = try #require(mapped.aggregateMidpointDiagnostic.flatMap(EvidenceCatalog.resolve))
    #expect(metadata.method.contains("Finite midpoint"))
    #expect(metadata.assumptions[0].contains("No theorem assumptions"))
    #expect(!mapped.losslessForCoverage)
    #expect(mapped.ledger.summary.geometryComplete)
    let goal = try MetricGoal(metric: .worldPosition, maximum: 0.1,
        acceptedEvidence: [.finiteDiagnostic])
    let assessment = ContractAssessment.assess(mapped.ledger,
        coverage: .requireGeometryEverywhere, metrics: [goal])
    #expect(assessment.status == .unknown)
}

@Test func actualPlaneUndefinedPointCreatesAZeroMeasureFactButAdjacentIntervalsStayUnknown() throws {
    let result = try makePlaneResult(undefinedAtHalf: true)
    let mapped = try ExistingResultAdapter.mapPlane(result)
    #expect(mapped.ledger.summary.undefinedCount == 1)
    #expect(mapped.ledger.summary.unknownCount > 0)
    #expect(!mapped.ledger.summary.geometryComplete)
    #expect(mapped.outcome == .partial)
    let assessment = ContractAssessment.assess(mapped.ledger,
        coverage: .accountAll(acceptExcluded: [.conditionalMathematicalBound, .endToEndValidated],
            acceptUndefined: [.finiteDiagnostic, .conditionalMathematicalBound, .endToEndValidated]))
    #expect(assessment.status == .unknown)
}

@Test func adjacentBinary64DomainCannotBecomeCoveredFromPartialExecutionStatus() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let lower = 1.0
    let upper = lower.nextUp
    let request = try CurveSamplingRequest(sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        expression: Expr.symbol(x), independentVariable: x,
        domain: SamplingDomain(lowerBound: lower, upperBound: upper), domainCondition: nil,
        quality: .standard)
    let provenance = SamplingProvenance(algorithmIdentifier: "synthetic-partial", algorithmVersion: 1,
        evaluatorRevision: 1, evaluatorMethod: "none", quality: .standard,
        connectionEvidence: .parameterMidpointDeviationEstimate, conditionEvidence: [])
    let result = CurveSamplingResult(basis: request.basis(evaluatorRevision: 1),
        status: .partial(.floatingPointResolution), segments: [], diagnostics: [], evaluationCount: 0,
        refinementCount: 0, maximumObservedMidpointDeviation: nil, provenance: provenance)
    let mapped = try ExistingResultAdapter.mapPlane(result)
    #expect(mapped.outcome == .partial)
    #expect(mapped.ledger.summary.unknownCount == mapped.ledger.summary.atomCount)
    #expect(!mapped.ledger.summary.geometryComplete)
    #expect(ContractAssessment.assess(mapped.ledger,
        coverage: .requireGeometryEverywhere).status == .unknown)
}

@Test func actualSpaceGridMapsConditionalPositionLocalMeshAndUnknownGlobalEmbeddingSeparately() throws {
    let surface = foldedSurface()
    let n = 4
    let result = SpaceSurfacePrototype.SurfaceGridSampler.sample(surface,
        request: SpaceSurfacePrototype.Request(subdivisionsPerAxis: n))
    let mapped = try ExistingResultAdapter.mapSpaceGrid(result, domain: surface.domain,
        subdivisionsU: n, subdivisionsV: n)
    #expect(mapped.outcome == .completed)
    #expect(mapped.fidelity == .rectangularCells)
    #expect(mapped.ledger.summary.ledgerComplete)
    #expect(mapped.ledger.summary.geometryComplete)
    #expect(mapped.ledger.summary.coveredCount == mapped.ledger.summary.atomCount)
    #expect(result.meshValidation.isLocallyConsistent)

    let positions = result.vertices.map(\.position)
    let parameters = result.vertices.map { ($0.parameter.u, $0.parameter.v) }
    let hasFoldOverlap = positions.indices.contains { i in
        positions.indices.contains { j in
            i < j && positions[i] == positions[j] && parameters[i].0 != parameters[j].0
        }
    }
    #expect(hasFoldOverlap)

    let positionGoal = try MetricGoal(metric: .spacePosition, maximum: 0.2,
        acceptedEvidence: [.conditionalMathematicalBound])
    let normalGoal = try MetricGoal(metric: .normalRadians, maximum: 0.1,
        acceptedEvidence: [.conditionalMathematicalBound])
    let quality = ContractAssessment.assess(mapped.ledger, coverage: .requireGeometryEverywhere,
        metrics: [positionGoal, normalGoal], predicates: [
            PredicateGoal(metric: .localMeshValidity, acceptedEvidence: [.finiteDiagnostic]),
            PredicateGoal(metric: .globalEmbeddingValidity, acceptedEvidence: [.endToEndValidated]),
        ])
    #expect(quality.status == .unknown)
    #expect(quality.reasons.contains(.missingMetricEvidence(0, .normalRadians)))
    #expect(quality.reasons.contains(.missingMetricEvidence(-1, .globalEmbeddingValidity)))

    let localOnly = ContractAssessment.assess(mapped.ledger, coverage: .requireGeometryEverywhere,
        metrics: [positionGoal], predicates: [
            PredicateGoal(metric: .localMeshValidity, acceptedEvidence: [.finiteDiagnostic]),
        ])
    #expect(localOnly.status == .unknown)
    #expect(localOnly.reasons.contains(.unverifiedEvidence(0, .spacePosition, .providerNotAuthorized)))
}

@Test func positionAndNormalTargetsCanPassIndependentlyWhenTheirOwnBoundsExist() throws {
    let domain = Rectangle2D(u: -1...1, v: -1...1)
    let plane = SurfaceDefinition(name: "flat-normal-fixture", domain: domain,
        evaluate: { u, v in Vector3(u, v, 0) },
        hessianOperatorNormUpperBound: { _ in 0 })
    let n = 2
    let sampled = SurfaceGridSampler.sample(plane, request: SpaceSurfacePrototype.Request(subdivisionsPerAxis: n))
    let mapped = try ExistingResultAdapter.mapSpaceGrid(sampled, domain: domain,
        subdivisionsU: n, subdivisionsV: n)
    var ledger = mapped.ledger
    let normalBound = try #require(NormalAngleBound.graphAngle(at: (0, 0), (1, 0), (1, 1),
        hessianNormUpperBound: 0))
    #expect(normalBound == 0)
    let normalProvenance = try #require(EvidenceCatalog.resolve(EvidenceRecord(atom: 0,
        metric: .normalRadians, level: .conditionalMathematicalBound, value: .upperBound(normalBound),
        providerID: 4, providerRevision: 1, methodID: 1, assumptionSetID: 4,
        derivation: .affineGraphNormal(hessianNormBound: 0, parameterDiameter: 1))))
    #expect(normalProvenance.assumptions.contains { $0.contains("not certified end to end") })
    for atom in 0..<mapped.ledger.summary.atomCount {
        try ledger.addEvidence(EvidenceRecord(atom: atom, metric: .normalRadians,
            level: .conditionalMathematicalBound, value: .upperBound(normalBound),
            providerID: 4, providerRevision: 1, methodID: 1, assumptionSetID: 4,
            derivation: .affineGraphNormal(hessianNormBound: 0, parameterDiameter: 1)))
        try ledger.addEvidence(EvidenceRecord(atom: atom, metric: .spacePosition,
            level: .conditionalMathematicalBound, value: .upperBound(0),
            providerID: 4, providerRevision: 1, methodID: 2, assumptionSetID: 4,
            derivation: .triangleAffineInterpolation(hessianNormBound: 0, parameterDiameter: 1)))
    }
    let position = try MetricGoal(metric: .spacePosition, maximum: 0,
        acceptedEvidence: [.conditionalMathematicalBound])
    let normal = try MetricGoal(metric: .normalRadians, maximum: 0.01,
        acceptedEvidence: [.conditionalMathematicalBound])
    let assessment = ContractAssessment.assess(ledger,
        coverage: .requireGeometryEverywhere, metrics: [position, normal],
        verification: EvidenceVerificationContext(authorizedProviders: [
            EvidenceProviderMethod(providerID: 4, revision: 1, methodID: 1),
            EvidenceProviderMethod(providerID: 4, revision: 1, methodID: 2),
        ], verifiedAssumptionSetIDs: [4]))
    #expect(assessment.status == .meets)
}

@Test func actualSpaceCancellationAndBudgetLeaveUnexecutedAtomsUnknownToQuality() throws {
    let surface = foldedSurface()
    let token = SpaceSurfacePrototype.SamplingCancellationToken()
    token.cancel()
    let cancelled = SpaceSurfacePrototype.SurfaceGridSampler.sample(surface,
        request: SpaceSurfacePrototype.Request(subdivisionsPerAxis: 4, cancellationToken: token))
    let cancelledMapping = try ExistingResultAdapter.mapSpaceGrid(cancelled, domain: surface.domain,
        subdivisionsU: 4, subdivisionsV: 4)
    #expect(cancelledMapping.outcome == .cancelled)
    #expect(cancelledMapping.ledger.summary.unexecutedCount > 0)
    #expect(ContractAssessment.assess(cancelledMapping.ledger,
        coverage: .requireGeometryEverywhere).status == .unknown)

    let budgeted = SpaceSurfacePrototype.SurfaceGridSampler.sample(surface,
        request: SpaceSurfacePrototype.Request(subdivisionsPerAxis: 4, maximumEvaluations: 5))
    let budgetMapping = try ExistingResultAdapter.mapSpaceGrid(budgeted, domain: surface.domain,
        subdivisionsU: 4, subdivisionsV: 4, budgetDimension: .evaluatorCalls)
    #expect(budgetMapping.outcome == .budgetExceeded(.evaluatorCalls))
    #expect(budgetMapping.ledger.summary.unexecutedCount > 0)
    #expect(budgetMapping.ledger.summary.ledgerComplete)
    #expect(!budgetMapping.ledger.summary.domainAccounted)
    let unclassifiedLimit = try ExistingResultAdapter.mapSpaceGrid(budgeted, domain: surface.domain,
        subdivisionsU: 4, subdivisionsV: 4)
    #expect(unclassifiedLimit.outcome == .budgetExceededUnknownDimension)
}

@Test func triangularSpaceResultIsNotLaunderedIntoRectangularCoverage() throws {
    let surface = foldedSurface()
    let result = SpaceSurfacePrototype.NVBAdaptiveSampler.sample(surface,
        request: SpaceSurfacePrototype.NVBRequest(positionTolerance: 0.25, maximumDepth: 4))
    let mapped = try ExistingResultAdapter.mapSpaceTrianglesAsUnsupported(result, domain: surface.domain,
        uCuts: [-1, 0, 1], vCuts: [-1, 0, 1])
    #expect(mapped.fidelity == .triangularCellsUnsupported)
    #expect(mapped.ledger.summary.unknownCount == mapped.ledger.summary.atomCount)
    #expect(ContractAssessment.assess(mapped.ledger, coverage: .requireGeometryEverywhere).status == .unknown)
}

@Test func evidenceTrustRequiresAuthorizedMethodAndNeverInfersEndToEndCertification() throws {
    let conditional = try EvidenceRecord(atom: 0, metric: .worldPosition,
        level: .conditionalMathematicalBound, value: .upperBound(0.126),
        providerID: 9, providerRevision: 0, methodID: 1, assumptionSetID: 1,
        derivation: .curveLinearInterpolation(secondDerivativeBound: 1, parameterSpan: 1))
    // Catalog metadata documents the record but does not authorize its provider.
    #expect(EvidenceCatalog.resolve(conditional) != nil)
    #expect(EvidenceVerifier.verify(conditional, using: .denyAll) == .rejected(.providerNotAuthorized))

    let authorized = EvidenceVerificationContext(authorizedProviders: [
        EvidenceProviderMethod(providerID: 9, revision: 0, methodID: 1),
    ])
    guard case .admitted(.conditionalMathematicalBound, let assumption, _) = EvidenceVerifier.verify(conditional, using: authorized) else {
        Issue.record("A numerically consistent conditional bound from an authorized method should be admitted conditionally")
        return
    }
    #expect(assumption == EvidenceAssumptionReview(setID: 1, state: .unverified))

    let forgedEndToEnd = try EvidenceRecord(atom: 0, metric: .worldPosition,
        level: .endToEndValidated, value: .upperBound(0),
        providerID: 9, providerRevision: 0, methodID: 1, assumptionSetID: 1,
        derivation: .curveLinearInterpolation(secondDerivativeBound: 0, parameterSpan: 1))
    #expect(EvidenceVerifier.verify(forgedEndToEnd, using: authorized)
        == .rejected(.endToEndCertificateUnavailable))

    let verifiedPremises = EvidenceVerificationContext(authorizedProviders: authorized.authorizedProviders,
        verifiedAssumptionSetIDs: [1])
    guard case .admitted(_, let reviewedPremise, _) = EvidenceVerifier.verify(conditional, using: verifiedPremises) else {
        Issue.record("Authorized conditional evidence should remain admissible after its assumptions are reviewed")
        return
    }
    #expect(reviewedPremise == EvidenceAssumptionReview(setID: 1, state: .verified))
}

@Test func quadraticGraphEvidenceIndependentlyChecksExactHessianAndFailsClosed() throws {
    var scope = SymbolScope()
    let (withU, uDeclaration) = try scope.addingDeclaration(named: "u")
    scope = withU
    let (withV, vDeclaration) = try scope.addingDeclaration(named: "v")
    scope = withV
    let (withW, wDeclaration) = try scope.addingDeclaration(named: "w")
    scope = withW
    let u = try scope.symbol(for: uDeclaration)
    let v = try scope.symbol(for: vDeclaration)
    let w = try scope.symbol(for: wDeclaration)
    let two = Expr.number(try ExactNumber(numerator: 2))
    let half = Expr.number(try ExactNumber(numerator: 1, denominator: 2))
    let uSquared = Expr.binary(.power, .symbol(u), two)
    let vSquared = Expr.binary(.power, .symbol(v), two)
    let add: (Expr, Expr) -> Expr = { lhs, rhs in Expr.binary(.add, lhs, rhs) }
    let graph = add(uSquared, vSquared)
    let witness = EvidenceDerivation.triangleQuadraticHeightGraphInterpolation(
        expression: graph, variableU: u, variableV: v, parameterDiameter: 1)
    let trustedMethod = EvidenceVerificationContext(authorizedProviders: [
        EvidenceProviderMethod(providerID: 10, revision: 1, methodID: 1),
    ])
    let record = try EvidenceRecord(atom: 0, metric: .spacePosition,
        level: .conditionalMathematicalBound, value: .upperBound(0.48),
        providerID: 10, providerRevision: 1, methodID: 1, assumptionSetID: 8,
        derivation: witness)
    guard case .admitted(.conditionalMathematicalBound, let premise, .quadraticHessianDerivedFromExactExpression) =
        EvidenceVerifier.verify(record, using: trustedMethod) else {
        Issue.record("The verifier should derive the constant quadratic Hessian independently")
        return
    }
    #expect(premise == EvidenceAssumptionReview(setID: 8, state: .unverified))

    let mixed = Expr.binary(.multiply, .symbol(u), .symbol(v))
    let mixedRecord = try EvidenceRecord(atom: 0, metric: .spacePosition,
        level: .conditionalMathematicalBound, value: .upperBound(0.24),
        providerID: 10, providerRevision: 1, methodID: 1, assumptionSetID: 8,
        derivation: .triangleQuadraticHeightGraphInterpolation(expression: mixed,
            variableU: u, variableV: v, parameterDiameter: 1))
    guard case .admitted(_, _, .quadraticHessianDerivedFromExactExpression) =
        EvidenceVerifier.verify(mixedRecord, using: trustedMethod) else {
        Issue.record("A mixed quadratic term should include both off-diagonal Hessian entries")
        return
    }

    let affine = add(.symbol(u), .symbol(v))
    let affineRecord = try EvidenceRecord(atom: 0, metric: .spacePosition,
        level: .conditionalMathematicalBound, value: .upperBound(0),
        providerID: 10, providerRevision: 1, methodID: 1, assumptionSetID: 8,
        derivation: .triangleQuadraticHeightGraphInterpolation(expression: affine,
            variableU: u, variableV: v, parameterDiameter: 1))
    guard case .admitted(_, _, .quadraticHessianDerivedFromExactExpression) =
        EvidenceVerifier.verify(affineRecord, using: trustedMethod) else {
        Issue.record("Affine graphs should derive an exact zero interpolation bound")
        return
    }

    let underclaim = try EvidenceRecord(atom: 0, metric: .spacePosition,
        level: .conditionalMathematicalBound, value: .upperBound(0.47),
        providerID: 10, providerRevision: 1, methodID: 1, assumptionSetID: 8,
        derivation: witness)
    guard case .rejected(.claimedBoundTooSmall(let required)) = EvidenceVerifier.verify(underclaim, using: trustedMethod) else {
        Issue.record("A bound below the independently derived quadratic interpolation error must be rejected")
        return
    }
    #expect(required > 0.47)

    let rationalQuadratic = Expr.binary(.multiply, half, uSquared)
    let rationalWitness = EvidenceDerivation.triangleQuadraticHeightGraphInterpolation(
        expression: rationalQuadratic, variableU: u, variableV: v, parameterDiameter: 1)
    let rationalBound = try EvidenceRecord(atom: 0, metric: .spacePosition,
        level: .conditionalMathematicalBound, value: .upperBound(0.167),
        providerID: 10, providerRevision: 1, methodID: 1, assumptionSetID: 8,
        derivation: rationalWitness)
    guard case .admitted(_, _, .quadraticHessianDerivedFromExactExpression) =
        EvidenceVerifier.verify(rationalBound, using: trustedMethod) else {
        Issue.record("Exact rational polynomial coefficients should be accepted within the supported range")
        return
    }

    let unsupported = EvidenceDerivation.triangleQuadraticHeightGraphInterpolation(
        expression: .sine(.symbol(u)), variableU: u, variableV: v, parameterDiameter: 1)
    let unsupportedRecord = try EvidenceRecord(atom: 0, metric: .spacePosition,
        level: .conditionalMathematicalBound, value: .upperBound(1),
        providerID: 10, providerRevision: 1, methodID: 1, assumptionSetID: 8,
        derivation: unsupported)
    #expect(EvidenceVerifier.verify(unsupportedRecord, using: trustedMethod) == .rejected(.invalidDerivationInputs))

    let foreign = EvidenceDerivation.triangleQuadraticHeightGraphInterpolation(
        expression: Expr.binary(.power, .symbol(w), two), variableU: u, variableV: v, parameterDiameter: 1)
    let foreignRecord = try EvidenceRecord(atom: 0, metric: .spacePosition,
        level: .conditionalMathematicalBound, value: .upperBound(0.4),
        providerID: 10, providerRevision: 1, methodID: 1, assumptionSetID: 8,
        derivation: foreign)
    #expect(EvidenceVerifier.verify(foreignRecord, using: trustedMethod) == .rejected(.invalidDerivationInputs))

    let sameCoordinate = EvidenceDerivation.triangleQuadraticHeightGraphInterpolation(
        expression: uSquared, variableU: u, variableV: u, parameterDiameter: 1)
    let sameCoordinateRecord = try EvidenceRecord(atom: 0, metric: .spacePosition,
        level: .conditionalMathematicalBound, value: .upperBound(0.4),
        providerID: 10, providerRevision: 1, methodID: 1, assumptionSetID: 8,
        derivation: sameCoordinate)
    #expect(EvidenceVerifier.verify(sameCoordinateRecord, using: trustedMethod) == .rejected(.invalidDerivationInputs))
}

@Test func acceptedPredicateConflictIsUnknownIndependentOfEvidenceOrder() throws {
    let partition = try CurvePartition(parameterCuts: [0, 1])
    let yes = try EvidenceRecord(atom: nil, metric: .connectivity, level: .finiteDiagnostic,
        value: .predicate(true), providerID: 8, methodID: 1)
    let no = try EvidenceRecord(atom: nil, metric: .connectivity, level: .finiteDiagnostic,
        value: .predicate(false), providerID: 8, methodID: 1)
    let verification = EvidenceVerificationContext(authorizedProviders: [
        EvidenceProviderMethod(providerID: 8, revision: 0, methodID: 1),
    ])
    func result(_ records: [EvidenceRecord]) throws -> QualityAssessment {
        var ledger = try CurveCoverageLedger(partition: partition)
        for atom in 0..<partition.atomCount { try ledger.assign(atom, state: .covered) }
        for record in records { try ledger.addDomainEvidence(record) }
        return ContractAssessment.assess(ledger, coverage: .requireGeometryEverywhere,
            predicates: [PredicateGoal(metric: .connectivity, acceptedEvidence: [.finiteDiagnostic])],
            verification: verification)
    }
    let forward = try result([yes, no]), reverse = try result([no, yes])
    #expect(forward.status == .unknown)
    #expect(forward == reverse)
    #expect(forward.reasons.contains(.evidenceConflict(nil, .connectivity)))
}

@Test func largeSurfaceLedgerReportsConstructionAndValidationCost() throws {
    let intervals = 127
    let cuts = (0...intervals).map { Double($0) / Double(intervals) }
    let partition = try SurfacePartition(uCuts: cuts, vCuts: cuts)
    let positionGoal = try MetricGoal(metric: .spacePosition, maximum: 0.05,
        acceptedEvidence: [.conditionalMathematicalBound])
    let normalGoal = try MetricGoal(metric: .normalRadians, maximum: 0.2,
        acceptedEvidence: [.conditionalMathematicalBound])
    let clock = ContinuousClock()
    var buildTimes: [Double] = []
    var summaryTimes: [Double] = []
    var assessmentTimes: [Double] = []
    var lastMemory: LedgerMemoryEstimate?
    var lastSummary: CoverageSummary?
    for _ in 0..<21 {
        let start = clock.now
        var ledger = try SurfaceCoverageLedger(partition: partition)
        for atom in 0..<partition.atomCount {
            let position = try EvidenceRecord(atom: atom, metric: .spacePosition,
                level: .conditionalMathematicalBound, value: .upperBound(0.04),
                providerID: 2, providerRevision: 1, methodID: 1, assumptionSetID: 1,
                derivation: .triangleAffineInterpolation(hessianNormBound: 0, parameterDiameter: 1))
            let normal = try EvidenceRecord(atom: atom, metric: .normalRadians,
                level: .conditionalMathematicalBound, value: .upperBound(0),
                providerID: 4, providerRevision: 1, methodID: 1, assumptionSetID: 3,
                derivation: .affineGraphNormal(hessianNormBound: 0, parameterDiameter: 1))
            try ledger.assign(atom, state: .covered, evidence: [position, normal])
        }
        let built = clock.now
        let summary = ledger.summary
        let summarized = clock.now
        let assessment = ContractAssessment.assess(ledger, coverage: .requireGeometryEverywhere,
            metrics: [positionGoal, normalGoal], verification: EvidenceVerificationContext(
                authorizedProviders: [EvidenceProviderMethod(providerID: 2, revision: 1, methodID: 1),
                    EvidenceProviderMethod(providerID: 4, revision: 1, methodID: 1)],
                verifiedAssumptionSetIDs: [1, 3]))
        let assessed = clock.now
        buildTimes.append(milliseconds(start.duration(to: built)))
        summaryTimes.append(milliseconds(built.duration(to: summarized)))
        assessmentTimes.append(milliseconds(summarized.duration(to: assessed)))
        lastMemory = ledger.memoryEstimate
        lastSummary = summary
        #expect(summary.ledgerComplete)
        #expect(assessment.status == .meets)
        #expect(assessment.reasons.isEmpty)
    }
    let summary = try #require(lastSummary)
    let memory = try #require(lastMemory)
    let resultFields = ["atoms=\(partition.atomCount)",
        "build_median_ms=\(percentile(buildTimes, 0.5))", "build_p95_ms=\(percentile(buildTimes, 0.95))",
        "summary_median_ms=\(percentile(summaryTimes, 0.5))", "summary_p95_ms=\(percentile(summaryTimes, 0.95))",
        "assessment_median_ms=\(percentile(assessmentTimes, 0.5))", "assessment_p95_ms=\(percentile(assessmentTimes, 0.95))",
        "state_buffer_bytes=\(memory.stateBufferBytes)", "evidence_buffer_bytes=\(memory.evidenceBufferBytes)",
        "axis_buffer_bytes=\(memory.axisBufferBytes)", "container_bytes=\(memory.containerValueBytes)",
        "structural_bytes=\(memory.accountedStructuralBytes)",
        "accounted=\(summary.assignedCount)", "ledger_complete=\(summary.ledgerComplete)"]
    print("CONTRACT_LEDGER_COST " + resultFields.joined(separator: " "))
    #expect(summary.atomCount == 65_025)
    #expect(abs(summary.coveredMeasure - 1) < 1e-12)
}

private func milliseconds(_ duration: Duration) -> Double {
    let components = duration.components
    return Double(components.seconds) * 1_000 + Double(components.attoseconds) / 1e15
}

private func percentile(_ values: [Double], _ probability: Double) -> Double {
    let sorted = values.sorted()
    let index = min(sorted.count - 1, Int((Double(sorted.count - 1) * probability).rounded(.up)))
    return sorted[index]
}

/// Deliberately simple O(E²) test oracle. It is independent of the production validator's
/// edge builder and only used on the 32×32 fixture to check the no-crossing consequence.
private func independentReferenceFindsCrossing(_ complex: SurfaceCellComplex) -> Bool {
    func orientation(_ a: SurfaceGridPoint, _ b: SurfaceGridPoint, _ c: SurfaceGridPoint) -> Int64 {
        (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
    }
    func liesOn(_ p: SurfaceGridPoint, _ a: SurfaceGridPoint, _ b: SurfaceGridPoint) -> Bool {
        min(a.x, b.x) <= p.x && p.x <= max(a.x, b.x)
            && min(a.y, b.y) <= p.y && p.y <= max(a.y, b.y)
    }
    for i in complex.edges.indices {
        let first = complex.edges[i]
        let a = complex.vertices[first.endpoints.0], b = complex.vertices[first.endpoints.1]
        for j in complex.edges.index(after: i)..<complex.edges.endIndex {
            let second = complex.edges[j]
            let c = complex.vertices[second.endpoints.0], d = complex.vertices[second.endpoints.1]
            guard max(min(a.x, b.x), min(c.x, d.x)) <= min(max(a.x, b.x), max(c.x, d.x)),
                  max(min(a.y, b.y), min(c.y, d.y)) <= min(max(a.y, b.y), max(c.y, d.y)) else { continue }
            let o1 = orientation(a, b, c), o2 = orientation(a, b, d)
            let o3 = orientation(c, d, a), o4 = orientation(c, d, b)
            if ((o1 < 0 && o2 > 0) || (o1 > 0 && o2 < 0)),
               ((o3 < 0 && o4 > 0) || (o3 > 0 && o4 < 0)) { return true }
            let shared = Set([first.endpoints.0, first.endpoints.1])
                .intersection([second.endpoints.0, second.endpoints.1])
            for (pointID, point) in [(first.endpoints.0, a), (first.endpoints.1, b)]
                where !shared.contains(pointID) && orientation(c, d, point) == 0 && liesOn(point, c, d) {
                _ = point
                return true
            }
            for (pointID, point) in [(second.endpoints.0, c), (second.endpoints.1, d)]
                where !shared.contains(pointID) && orientation(a, b, point) == 0 && liesOn(point, a, b) {
                _ = point
                return true
            }
        }
    }
    return false
}
