import CanvasCore
import Foundation
import MathSemantics
import NumericalComputation
import PlaneFeature
import Sampling
import Testing

private func parameterSymbol(_ name: String) throws -> Symbol {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: name)
    return try scope.symbol(for: declaration)
}

@Test func acceptedParametricSamplesReachCanvasAsOrderedSegments() throws {
    let t = try parameterSymbol("t")
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    let xRange = try CanvasRange(lowerBound: -1.2, upperBound: 1.2)
    let yRange = try CanvasRange(lowerBound: -1.2, upperBound: 1.2)
    let size = try CanvasSize(width: 600, height: 600)
    let canvasViewport = CanvasCartesianViewport(xRange: xRange, yRange: yRange, size: size)
    let samplingViewport = try SamplingViewport(
        xRange: SamplingDomain(lowerBound: xRange.lowerBound, upperBound: xRange.upperBound),
        yRange: SamplingDomain(lowerBound: yRange.lowerBound, upperBound: yRange.upperBound),
        pixelWidth: size.width,
        pixelHeight: size.height
    )
    var consumer = PlaneCurveSamplingConsumer(
        definition: .parametric(x: .cosine(.symbol(t)), y: .sine(.symbol(t))),
        independentVariable: t,
        domain: domain, domainCondition: nil,
        quality: .highQuality,
        budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 1_000, maximumEvaluations: 4_000, maximumSubdivisionDepth: 12),
        evaluator: try SamplingEvaluatorBasis(identity: UUID(), revision: 3, method: "test-binary64"),
        viewport: samplingViewport
    )
    let evaluator = RealScalarEvaluator()
    let capability = SamplingEvaluationCapability(revision: 3, method: "test-binary64") { expression, variable, value in
        switch evaluator.evaluate(expression, bindings: [variable: value]) {
        case .value(let result): .value(result)
        case .undefined(let reason): .undefined(String(describing: reason))
        case .unsupported(let reason): .unsupported(String(describing: reason))
        case .numericalFailure: .indeterminate("non-finite")
        case .budgetExceeded: .budgetExceeded
        }
    }

    let result = try consumer.sample(using: capability)
    #expect(try consumer.accept(result) == .accepted)
    let presentation = try PlaneCanvasPresentationProjection.makePresentation(from: result, viewport: canvasViewport)

    #expect(presentation.status == CanvasCurvePresentationStatus.current)
    #expect(presentation.segments.count == 1)
    #expect(presentation.segments[0].points.count > 17)
    #expect(presentation.segments[0].points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    #expect(presentation.segments[0].branchIdentity == nil)
    #expect(!presentation.coverage.isEmpty)
    #expect(presentation.qualityAssessments.first?.state == "meets")
    #expect(presentation.provenance.first?.basis.evaluatorRevision == 3)
    #expect(presentation.provenance.first?.connectionEvidence == SamplingConnectionEvidence.viewportPixelMidpointDeviationEstimate.rawValue)
    #expect(presentation.provenance.first?.maximumObservedMidpointDeviation != nil)
}

@Test func acceptedPolarSamplesRetainCartesianPointsAndPartialStatus() throws {
    let theta = try parameterSymbol("θ")
    let domain = try SamplingDomain(lowerBound: 0, upperBound: 2 * Double.pi)
    var consumer = PlaneCurveSamplingConsumer(
        definition: .polar(radius: .number(try ExactNumber(numerator: 1))),
        independentVariable: theta,
        domain: domain, domainCondition: nil,
        quality: .standard,
        budget: SamplingBudget(maximumInitialSamples: 13, maximumSubdivisions: 100, maximumEvaluations: 1_000, maximumSubdivisionDepth: 8),
        evaluator: try SamplingEvaluatorBasis(identity: UUID(), revision: 4, method: "unit-radius")
    )
    let result = try consumer.sample(using: SamplingEvaluationCapability(revision: 4, method: "unit-radius") { _, _, _ in .value(1) })
    #expect(try consumer.accept(result) == .accepted)

    let viewport = CanvasCartesianViewport(
        xRange: try CanvasRange(lowerBound: -1.2, upperBound: 1.2),
        yRange: try CanvasRange(lowerBound: -1.2, upperBound: 1.2),
        size: try CanvasSize(width: 300, height: 300)
    )
    let presentation = try PlaneCanvasPresentationProjection.makePresentation(from: result, viewport: viewport)

    #expect(presentation.status == CanvasCurvePresentationStatus.current)
    #expect(presentation.segments.count == 1)
    #expect(abs((presentation.segments[0].points.first?.x ?? 0) - 1) < 1e-12)
    #expect(abs(presentation.segments[0].points.first?.y ?? 1) < 1e-12)
}

@Test func viewportIsPartOfPlaneCurveFreshnessBasis() throws {
    let (activeScope, activeDeclaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try activeScope.symbol(for: activeDeclaration)
    let domain = try SamplingDomain(lowerBound: -2, upperBound: 2)
    let small = try SamplingViewport(xRange: domain, yRange: domain, pixelWidth: 200, pixelHeight: 200)
    let large = try SamplingViewport(xRange: domain, yRange: domain, pixelWidth: 800, pixelHeight: 800)
    var consumer = PlaneCurveSamplingConsumer(
        expression: .symbol(x), independentVariable: x, domain: domain, domainCondition: nil, quality: .standard,
        evaluator: try SamplingEvaluatorBasis(identity: UUID(), revision: 1, method: "identity"), viewport: small
    )
    let original = try consumer.sample(using: SamplingEvaluationCapability(revision: 1, method: "identity") { _, _, value in .value(value) })
    consumer.update(
        definition: .explicit(.symbol(x)), independentVariable: x, domain: domain, domainCondition: nil, quality: .standard,
        budget: SamplingBudget(), sourceRevision: .initial, evaluatorRevision: 1, viewport: large
    )

    #expect(try consumer.accept(original) == .stale)
}

@Test func acceptedPiecewiseRequestKeepsIndependentBranchesOnCanvas() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let branchID1 = CurveSamplingBranchID(rawValue: UUID())
    let branchID2 = CurveSamplingBranchID(rawValue: UUID())
    let sourceBasis = SamplingSourceBasis(sourceIdentity: UUID(), revision: 9)
    let domain1 = try SamplingDomain(lowerBound: -2, upperBound: -1)
    let domain2 = try SamplingDomain(lowerBound: 1, upperBound: 2)
    let budget = SamplingBudget(maximumInitialSamples: 13, maximumSubdivisions: 50, maximumEvaluations: 500, maximumSubdivisionDepth: 8)
    let evaluatorBasis = try SamplingEvaluatorBasis(identity: UUID(), revision: 2, method: "test-binary64")
    let request = try PiecewiseCurveSamplingContractRequest(
        sourceBasis: sourceBasis,
        branches: [
            .init(id: branchID1, definition: .explicit(.symbol(x)), independentVariable: x, domain: domain1, domainCondition: nil),
            .init(id: branchID2, definition: .explicit(.binary(.power, .symbol(x), .number(try ExactNumber(numerator: 2)))), independentVariable: x, domain: domain2, domainCondition: nil),
        ],
        quality: .standard, budget: budget, evaluator: evaluatorBasis,
        targets: [try CurveSamplingQualityTarget(metric: .worldDistance(frame: SamplingCoordinateFrameID(rawValue: sourceBasis.sourceIdentity)), maximumError: 0.12, minimumEvidenceStrength: .finiteDiagnostic)]
    )
    var consumer = PlanePiecewiseCurveSamplingConsumer(request: request)
    let evaluator = RealScalarEvaluator()
    let capability = SamplingEvaluationCapability(revision: 2, method: "test-binary64") { expression, variable, value in
        switch evaluator.evaluate(expression, bindings: [variable: value]) {
        case .value(let result): .value(result)
        case .undefined(let reason): .undefined(String(describing: reason))
        case .unsupported(let reason): .unsupported(String(describing: reason))
        case .numericalFailure: .indeterminate("non-finite")
        case .budgetExceeded: .budgetExceeded
        }
    }
    let result = try consumer.sample(using: capability)

    #expect(consumer.accept(result) == .accepted)
    let presentation = try PlaneCanvasPresentationProjection.makePresentation(
        from: consumer.acceptedResult!,
        viewport: CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: -2.5, upperBound: 2.5),
            yRange: try CanvasRange(lowerBound: -1.5, upperBound: 4.5),
            size: try CanvasSize(width: 400, height: 300)
        )
    )
    #expect(presentation.status == CanvasCurvePresentationStatus.current)
    #expect(presentation.segments.count == 2)
    #expect(Set(presentation.segments.compactMap(\.branchIdentity)) == Set([branchID1.rawValue, branchID2.rawValue]))
    #expect(Set(presentation.coverage.map(\.branchIdentity)) == Set([branchID1.rawValue, branchID2.rawValue]))
    #expect(!presentation.qualityAssessments.isEmpty)
    #expect(result.evaluationCount <= request.budget.maximumEvaluations)
}
