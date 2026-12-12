import Foundation
import DocumentModel
import CanvasCore
import Formula
import FormulaUI
import FunctionDefinitions
import MathSemantics
import NumericalComputation
import PlaneFeature
import Sampling
import Testing

@Suite("FunctionDefinition to live Plane sampling first slice")
struct PlaneLiveFunctionSamplingTests {
    private let domain = try! SamplingDomain(lowerBound: -5, upperBound: 5)
    private let preview = SamplingQuality.interactivePreview
    private let budget = SamplingBudget(maximumInitialSamples: 9, maximumSubdivisions: 128, maximumEvaluations: 512, maximumSubdivisionDepth: 8)
    private let metrics = FixedLayoutMetrics()
    private let layoutRequest = LayoutRequest(availableWidth: 480)
    private var canvasViewport: CanvasCartesianViewport {
        CanvasCartesianViewport(
            xRange: try! CanvasRange(lowerBound: -5, upperBound: 5),
            yRange: try! CanvasRange(lowerBound: -25, upperBound: 25),
            size: try! CanvasSize(width: 800, height: 600)
        )
    }

    @Test func acceptedXSquaredDefinitionProducesOneCurrentPlaneSegment() async throws {
        let (host, _) = try makeHost("x2")
        let input = try #require(host.downstreamInput)
        let basis = try #require(host.functionDefinitionBasis)
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let capability = evaluator(revision: 4)

        let ticket = try await coordinator.acceptDefinition(
            input,
            basis: basis,
            domain: domain,
            quality: preview,
            budget: budget,
            using: capability
        )
        #expect(ticket.request.expression == input.output)
        #expect(ticket.request.independentVariable == input.parameter)
        #expect(ticket.request.sourceBasis.sourceIdentity == input.functionIdentity.rawValue)
        #expect(ticket.request.sourceBasis.revision == basis.revision.rawValue)
        #expect(ticket.functionDefinitionBasis == basis)

        let state = await coordinator.waitUntilSettled(for: ticket)
        guard case .acceptedCurrentResult(let acceptedTicket, let result) = state else {
            Issue.record("x² should complete as the current Plane curve")
            return
        }
        #expect(acceptedTicket.functionDefinitionBasis == basis)
        #expect(result.segments.count == 1)
        #expect(result.basis == ticket.expectedBasis)
        #expect(result.segments[0].vertices.first?.x == -5)
        #expect(result.segments[0].vertices.last?.x == 5)
        #expect(result.segments[0].vertices.allSatisfy { abs($0.y - $0.x * $0.x) < 1e-10 })
        let presentation = try PlaneCanvasPresentationProjection.makePresentation(from: state, viewport: canvasViewport)
        let projected = try CanvasCurveProjector.project(presentation)
        #expect(projected.paths.count == 1)
        #expect(projected.sourceBasis?.requestIdentity == ticket.generationIdentity)
        let projectedPointCount: Int = switch projected.paths[0] {
        case .empty: 0
        case .isolatedPoint: 1
        case .polyline(let points): points.count
        }
        var projectionTimings: [Double] = []
        for _ in 0..<5 {
            let start = ProcessInfo.processInfo.systemUptime
            _ = try CanvasCurveProjector.project(presentation)
            projectionTimings.append((ProcessInfo.processInfo.systemUptime - start) * 1_000)
        }
        let projectionMedianMilliseconds = projectionTimings.sorted()[projectionTimings.count / 2]
        print("CANVAS_PROJECTION fixture=x2 points=\(projectedPointCount) segments=\(projected.paths.count) median_ms_5=\(projectionMedianMilliseconds)")
    }

    @Test func pointwiseNumericalUncertaintyPreservesSeparatedDefinedBranches() async throws {
        let (host, _) = try makeHost("x")
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let pointwiseUncertainty = SamplingEvaluationCapability(
            revision: 1,
            method: "test-pointwise-numerical-uncertainty",
            evaluate: { (expression, variable, parameter) -> SamplingPointEvaluation in
                guard expression == .symbol(variable) else { return .unsupported("unexpected test expression") }
                if abs(parameter) < 0.1 { return .indeterminate("local numerical uncertainty") }
                return .value(parameter)
        })
        let ticket = try await coordinator.acceptDefinition(
            try #require(host.downstreamInput),
            basis: try #require(host.functionDefinitionBasis),
            domain: try SamplingDomain(lowerBound: -2, upperBound: 2),
            quality: preview,
            budget: SamplingBudget(maximumInitialSamples: 9, maximumSubdivisions: 128,
                maximumEvaluations: 1_024, maximumSubdivisionDepth: 10),
            using: pointwiseUncertainty
        )
        let state = await coordinator.waitUntilSettled(for: ticket)
        guard case .acceptedCurrentPartialResult(let acceptedTicket, let result) = state else {
            Issue.record("Point-local numerical uncertainty should preserve a partial Plane curve")
            return
        }
        #expect(acceptedTicket == ticket)
        #expect(result.segments.count >= 2)
        #expect(result.diagnostics.contains { if case .pointEvaluationIndeterminate = $0.kind { true } else { false } })
        let projected = try PlaneCanvasPresentationProjection.makePresentation(from: state, viewport: canvasViewport)
        #expect(projected.segments.count >= 2)
        #expect(projected.diagnostics.contains { $0.code == "pointEvaluationIndeterminate" })
    }

    @Test func coordinatorCarriesNativeCoverageAndAssessmentInAcceptedGeneration() async throws {
        let (host, _) = try makeHost("x2")
        let input = try #require(host.downstreamInput)
        let basis = try #require(host.functionDefinitionBasis)
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let ticket = try await coordinator.acceptDefinition(
            input,
            basis: basis,
            domain: domain,
            quality: preview,
            budget: budget,
            using: evaluator(revision: 4)
        )

        let state = await coordinator.waitUntilSettled(for: ticket)
        guard case .acceptedCurrentResult(let acceptedTicket, let result) = state else {
            Issue.record("Observed sampling should be accepted by the current Plane generation")
            return
        }
        #expect(acceptedTicket == ticket)
        #expect(!result.coverage.branches.isEmpty)
        #expect(!result.coverage.branches[0].dispositions.isEmpty)
        #expect(!result.assessments.isEmpty)
        #expect(result.contractRequest == ticket.request)
    }

    @Test func highPowerAndSelfPowerProduceCurrentPlaneCurvesWithPointDiagnostics() async throws {
        let domain = try SamplingDomain(lowerBound: -3.58, upperBound: 3.58)
        let viewport = try SamplingViewport(
            xRange: domain,
            yRange: SamplingDomain(lowerBound: -2, upperBound: 2),
            pixelWidth: 860,
            pixelHeight: 480
        )
        let productionBudget = SamplingBudget(
            maximumInitialSamples: 9,
            maximumSubdivisions: 512,
            maximumEvaluations: 1_024,
            maximumSubdivisionDepth: 12
        )
        for fixture in ["x20", "xx"] {
            let (host, _) = try makeHost(fixture)
            let input = try #require(host.downstreamInput)
            let basis = try #require(host.functionDefinitionBasis)
            let coordinator = PlaneLiveFunctionSamplingCoordinator()
            let ticket = try await coordinator.acceptDefinition(
                input,
                basis: basis,
                domain: domain,
                quality: preview,
                budget: productionBudget,
                using: evaluator(revision: 1),
                samplingViewport: viewport
            )
            let state = await coordinator.waitUntilSettled(for: ticket)
            switch state {
            case .acceptedCurrentResult(let acceptedTicket, let result):
                #expect(fixture == "x20")
                #expect(acceptedTicket == ticket)
                #expect(result.status == .completed)
                #expect(result.segments.flatMap(\.vertices).count > 20)
            case .acceptedCurrentPartialResult(let acceptedTicket, let result):
                #expect(acceptedTicket == ticket)
                #expect(!result.segments.isEmpty)
                if fixture == "xx" {
                    #expect(result.segments.flatMap(\.vertices).contains { $0.x > 0 })
                    #expect(result.segments.flatMap(\.vertices).allSatisfy { $0.x > 0 })
                    #expect(result.diagnostics.contains { $0.parameter == 0 })
                }
            case .currentDefinitionSamplingFailure, .noDefinition, .samplingCurrentDefinition:
                Issue.record("\(fixture) should retain its finite current curve samples")
            }

            let presentation = try PlaneCanvasPresentationProjection.makePresentation(from: state, viewport: canvasViewport)
            #expect(!presentation.segments.isEmpty)
            #expect(presentation.sourceBasis?.requestIdentity == ticket.generationIdentity)
            let projected = try CanvasCurveProjector.project(presentation)
            #expect(!projected.paths.isEmpty)
            #expect(projected.sourceBasis?.requestIdentity == ticket.generationIdentity)
        }
    }

    @Test func highPowerAndSelfPowerPartialOrCompletePolylinesMeetFixedViewportPixelErrorBound() async throws {
        let fixtures: [(name: String, xLower: Double, xUpper: Double, yLower: Double, yUpper: Double, exactValue: (Double) -> Double)] = [
            ("x20", -1, 1, 0, 1, { pow($0, 20) }),
            ("xx", 0.05, 2, 0.6, 4, { pow($0, $0) })
        ]
        for fixture in fixtures {
            let domain = try SamplingDomain(lowerBound: fixture.xLower, upperBound: fixture.xUpper)
            let yRange = try SamplingDomain(lowerBound: fixture.yLower, upperBound: fixture.yUpper)
            let viewport = try SamplingViewport(
                xRange: domain,
                yRange: yRange,
                pixelWidth: 860,
                pixelHeight: 480
            )
            let (host, _) = try makeHost(fixture.name)
            let coordinator = PlaneLiveFunctionSamplingCoordinator()
            let ticket = try await coordinator.acceptDefinition(
                try #require(host.downstreamInput),
                basis: try #require(host.functionDefinitionBasis),
                domain: domain,
                quality: preview,
                budget: SamplingBudget(
                    maximumInitialSamples: 9,
                    maximumSubdivisions: 512,
                    maximumEvaluations: 1_024,
                    maximumSubdivisionDepth: 12
                ),
                using: evaluator(revision: 1),
                samplingViewport: viewport
            )
            let state = await coordinator.waitUntilSettled(for: ticket)
            let result: CurveSamplingContractResult
            switch state {
            case .acceptedCurrentResult(_, let acceptedResult), .acceptedCurrentPartialResult(_, let acceptedResult):
                result = acceptedResult
            default:
                Issue.record("\(fixture.name) should produce current geometry for the fixed pixel-error viewport")
                continue
            }

            var maximumPixelError = 0.0
            for segment in result.segments {
                let samples = segment.vertices.sorted { $0.x < $1.x }
                guard samples.count > 1 else { continue }
                for index in 0..<(samples.count - 1) {
                    let left = samples[index]
                    let right = samples[index + 1]
                    for probe in 1..<32 {
                        let fraction = Double(probe) / 32
                        let x = left.x + (right.x - left.x) * fraction
                        let polylineY = left.y + (right.y - left.y) * fraction
                        let exactY = fixture.exactValue(x)
                        maximumPixelError = max(
                            maximumPixelError,
                            abs(exactY - polylineY)
                                * viewport.pixelHeight / (yRange.upperBound - yRange.lowerBound)
                        )
                    }
                }
            }

            print("PLANE_CURVE_PIXEL_ERROR fixture=\(fixture.name) viewport=860x480 max_vertical_error_px=\(maximumPixelError) samples=\(result.segments.flatMap(\.vertices).count)")
            #expect(maximumPixelError <= 1.5)
        }
    }

    @Test func zeroAdaptiveBudgetDoesNotInventUniformPreviewGeometry() async throws {
        let (host, _) = try makeHost("x20")
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let limitedBudget = SamplingBudget(
            maximumInitialSamples: 9,
            maximumSubdivisions: 0,
            maximumEvaluations: 100,
            maximumSubdivisionDepth: 10
        )
        let ticket = try await coordinator.acceptDefinition(
            try #require(host.downstreamInput),
            basis: try #require(host.functionDefinitionBasis),
            domain: try SamplingDomain(lowerBound: -3.58, upperBound: 3.58),
            quality: preview,
            budget: limitedBudget,
            using: evaluator(revision: 1),
            samplingViewport: try SamplingViewport(
                xRange: SamplingDomain(lowerBound: -3.58, upperBound: 3.58),
                yRange: SamplingDomain(lowerBound: -2, upperBound: 2),
                pixelWidth: 860,
                pixelHeight: 480
            )
        )
        let state = await coordinator.waitUntilSettled(for: ticket)
        guard case .currentDefinitionSamplingFailure(_, let failedTicket, let status, let result, nil) = state else {
            Issue.record("Sampling must not promote unqualified uniform samples when the refinement budget is zero")
            return
        }
        #expect(failedTicket == ticket)
        #expect(status == .budgetExceeded("maximumSubdivisions"))
        #expect(result?.segments.isEmpty == true)
        let presentation = try PlaneCanvasPresentationProjection.makePresentation(from: state, viewport: canvasViewport)
        #expect(presentation.segments.isEmpty)
        if case .failureWithoutFallback(_, .budgetExceeded("maximumSubdivisions")) = presentation.status {} else {
            Issue.record("Canvas should preserve the budget failure without inventing a partial graph")
        }
    }

    @Test func stagedFormulaEditInstallsLayoutBeforeFunctionDefinitionAcceptance() throws {
        var (host, x) = try makeHost("x2")
        let oldDefinition = try #require(host.acceptedFunctionDefinition)
        let oldBasis = try #require(host.functionDefinitionBasis)
        let graphRevision = host.graphDefinitionRevision
        let plusProposal = try proposal(from: host.handle(.explicitVirtualKey(.insertOperation("+"))))

        guard case .applied(let formula, _, let layout) = host.applyEditingProposal(plusProposal) else {
            Issue.record("The Formula proposal should install an edit snapshot and layout first")
            return
        }
        #expect(host.currentEditingFormula == formula)
        #expect(host.currentLayoutPlan?.formulaBasis == formula.basis)
        #expect(host.acceptedFunctionDefinition == oldDefinition)
        #expect(host.functionDefinitionBasis == oldBasis)
        #expect(host.graphDefinitionRevision == graphRevision)
        #expect(host.candidateStatus == .pendingSemanticAcceptance)
        assertUpdatedLayout(layout, for: formula)

        let numberInput = try host.handle(.typedGrapheme("1"))
        if case .preview = numberInput {} else { Issue.record("The digit remains FormulaUI input preview until its commit boundary") }
        let commit = try proposal(from: host.handle(.boundary(.explicitCommit)))
        guard case .applied(let completedFormula, _, let completedLayout) = host.applyEditingProposal(commit) else {
            Issue.record("The committed number edit should install its Formula layout before semantics")
            return
        }
        #expect(host.graphDefinitionRevision == graphRevision)
        #expect(host.acceptedFunctionDefinition == oldDefinition)
        assertUpdatedLayout(completedLayout, for: completedFormula)

        guard case .definitionAccepted(let definition, let nextBasis, _, _, _) = host.resolveCurrentEditingFormula() else {
            Issue.record("The completed x² + 1 Formula should then accept as a new definition")
            return
        }
        #expect(definition.output == .binary(.add, oldDefinition.output, .number(try ExactNumber(decimalLexeme: "1"))))
        #expect(nextBasis.revision > oldBasis.revision)
        #expect(definition.parameters.first?.symbol == x)
    }

    @Test func incompleteFormulaKeepsDefinitionAndDoesNotIssueSamplingGeneration() async throws {
        var (host, x) = try makeHost("incomplete")
        let initialDefinition = try #require(host.acceptedFunctionDefinition)
        let originalDefinitionBasis = try #require(host.functionDefinitionBasis)
        let originalFormulaBasis = try #require(host.acceptedSource?.acceptanceBasis.formulaBasis)
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let capability = delayedEvaluator(revision: 1, delay: 0.01)
        let initialTicket = try await coordinator.acceptDefinition(
            try #require(host.downstreamInput), basis: originalDefinitionBasis,
            domain: domain, quality: preview, budget: budget, using: capability
        )
        let acceptedState = await coordinator.waitUntilSettled(for: initialTicket)
        guard case .acceptedCurrentResult = acceptedState else {
            Issue.record("Initial function should be accepted before editing")
            return
        }

        let slash = try proposal(from: host.handle(.explicitVirtualKey(.insertOperation("/"))))
        let resolution = host.resolve(slash)
        guard case .editingFormulaRetained(let status, let retained, let retainedBasis, _, _, let layout) = resolution else {
            Issue.record("Trailing slash should remain an incomplete Formula candidate")
            return
        }
        #expect(status.isIncomplete)
        #expect(retained == initialDefinition)
        #expect(retainedBasis == originalDefinitionBasis)
        assertUpdatedLayout(layout, for: host.currentEditingFormula)
        #expect(host.currentEditingFormula.basis != originalFormulaBasis)
        #expect(host.functionDefinitionBasis == originalDefinitionBasis)
        #expect(host.downstreamInput?.output == .binary(.power, .symbol(x), .number(try ExactNumber(decimalLexeme: "2"))))
        #expect(host.downstreamInput?.parameter == x)

        let unscheduled = try await PlaneFunctionSamplingIntegration.submitAcceptedDefinition(
            resolution, from: host, domain: domain, quality: preview, budget: budget,
            using: capability, to: coordinator
        )
        #expect(unscheduled == nil)

        let afterEdit = await coordinator.state
        #expect(afterEdit == acceptedState)
        let canvas = try PlaneCanvasPresentationProjection.makePresentation(from: afterEdit, viewport: canvasViewport)
        #expect(canvas.status == .current)
        #expect(canvas.sourceBasis?.sourceRevision == originalDefinitionBasis.revision.rawValue)
    }

    @Test func completingFractionSupersedesOldResultAndAcceptsNewBasis() async throws {
        var (host, x) = try makeHost("complete")
        let initialBasis = try #require(host.functionDefinitionBasis)
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let capability = delayedEvaluator(revision: 1, delay: 0.01)
        let oldTicket = try await coordinator.acceptDefinition(
            try #require(host.downstreamInput), basis: initialBasis,
            domain: domain, quality: preview, budget: budget, using: capability
        )
        _ = await coordinator.waitUntilSettled(for: oldTicket)

        let slash = try proposal(from: host.handle(.explicitVirtualKey(.insertOperation("/"))))
        _ = host.resolve(slash)
        _ = try host.handle(.typedGrapheme("2"))
        let completion = try proposal(from: host.handle(.boundary(.explicitCommit)))
        let completionResolution = host.resolve(completion)
        guard case .definitionAccepted(let definition, let newBasis, _, _, let layout) = completionResolution else {
            Issue.record("Completed x²/2 should be accepted")
            return
        }
        assertUpdatedLayout(layout, for: host.currentEditingFormula)
        #expect(newBasis.revision > initialBasis.revision)
        #expect(definition.output == .binary(
            .divide,
            .binary(.power, .symbol(x), .number(try ExactNumber(decimalLexeme: "2"))),
            .number(try ExactNumber(decimalLexeme: "2"))
        ))

        let newTicket = try #require(try await PlaneFunctionSamplingIntegration.submitAcceptedDefinition(
            completionResolution, from: host, domain: domain, quality: preview,
            budget: budget, using: capability, to: coordinator
        ))
        #expect(newTicket.generationIdentity != oldTicket.generationIdentity)
        #expect(newTicket.request.sourceBasis.revision == newBasis.revision.rawValue)
        guard case .samplingCurrentDefinition(let active, let fallback) = await coordinator.state else {
            Issue.record("New definition should be sampling with its generation marked current")
            return
        }
        #expect(active == newTicket)
        #expect(fallback?.functionDefinitionBasis == initialBasis)
        let fallbackPresentation = try PlaneCanvasPresentationProjection.makePresentation(
            from: await coordinator.state,
            viewport: canvasViewport
        )
        guard case .samplingWithFallback(let target, let fallbackBasis) = fallbackPresentation.status else {
            Issue.record("A resampling presentation must identify the older curve as fallback")
            return
        }
        #expect(target.sourceRevision == newBasis.revision.rawValue)
        #expect(fallbackBasis.sourceRevision == initialBasis.revision.rawValue)
        #expect(fallbackPresentation.sourceBasis == fallbackBasis)
        let oldResult = try SamplingEngine().sample(oldTicket.request, using: capability)
        #expect(await coordinator.accept(oldResult, for: oldTicket) == .superseded)

        let newState = await coordinator.waitUntilSettled(for: newTicket)
        guard case .acceptedCurrentResult(let acceptedTicket, let result) = newState else {
            Issue.record("New x²/2 result should become current")
            return
        }
        #expect(acceptedTicket.functionDefinitionBasis == newBasis)
        #expect(result.segments.count == 1)
        #expect(result.segments[0].vertices.allSatisfy { abs($0.y - $0.x * $0.x / 2) < 1e-10 })
        let currentPresentation = try PlaneCanvasPresentationProjection.makePresentation(from: newState, viewport: canvasViewport)
        #expect(currentPresentation.status == .current)
        #expect(currentPresentation.sourceBasis?.sourceRevision == newBasis.revision.rawValue)
    }

    @Test func rapidUpdatesAndPolicyChangesRejectEveryOldBasis() async throws {
        let (host, _) = try makeHost("x")
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let capability = delayedEvaluator(revision: 7, delay: 0.01)
        var hostValue = host
        let rapidStart = Date()
        let basis1 = try #require(hostValue.functionDefinitionBasis)
        let ticket1 = try await coordinator.acceptDefinition(
            try #require(hostValue.downstreamInput), basis: basis1,
            domain: domain, quality: preview, budget: budget, using: capability
        )

        let xSquared = try wrapWithSuperscriptPower(hostValue)
        hostValue = xSquared.host
        let ticket2 = try await coordinator.acceptDefinition(
            try #require(hostValue.downstreamInput), basis: xSquared.basis,
            domain: domain, quality: preview, budget: budget, using: capability
        )
        let plusOne = try appendOperationAndNumber(hostValue, operation: "+", number: "1")
        hostValue = plusOne.host
        let ticket3 = try await coordinator.acceptDefinition(
            try #require(hostValue.downstreamInput), basis: plusOne.basis,
            domain: domain, quality: preview, budget: budget, using: capability
        )
        let plusTwo = try replaceLastNumber(hostValue, to: "2")
        hostValue = plusTwo.host
        let ticket4 = try await coordinator.acceptDefinition(
            try #require(hostValue.downstreamInput), basis: plusTwo.basis,
            domain: domain, quality: preview, budget: budget, using: capability
        )
        #expect(ticket1.functionDefinitionBasis.revision < ticket2.functionDefinitionBasis.revision)
        #expect(ticket2.functionDefinitionBasis.revision < ticket3.functionDefinitionBasis.revision)
        #expect(ticket3.functionDefinitionBasis.revision < ticket4.functionDefinitionBasis.revision)

        let highTicket = try await coordinator.updateSamplingPolicy(
            domain: try SamplingDomain(lowerBound: -10, upperBound: 10),
            quality: .highQuality,
            budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 256, maximumEvaluations: 1024, maximumSubdivisionDepth: 8),
            using: delayedEvaluator(revision: 8, delay: 0.01)
        )
        let rapidScheduleMilliseconds = Date().timeIntervalSince(rapidStart) * 1_000
        #expect(highTicket.functionDefinitionBasis == ticket4.functionDefinitionBasis)
        #expect(highTicket.request.sourceBasis == ticket4.request.sourceBasis)
        #expect(highTicket.request.domain != ticket4.request.domain)
        #expect(highTicket.request.quality == .highQuality)
        #expect(highTicket.expectedBasis.evaluator.revision == 8)

        guard case .samplingCurrentDefinition(let active, _) = await coordinator.state else {
            Issue.record("Policy change should resample the same definition")
            return
        }
        #expect(active == highTicket)
        let late1 = try SamplingEngine().sample(ticket1.request, using: capability)
        let late2 = try SamplingEngine().sample(ticket2.request, using: capability)
        let late3 = try SamplingEngine().sample(ticket3.request, using: capability)
        let lateCurrent = try SamplingEngine().sample(ticket4.request, using: capability)
        #expect(await coordinator.accept(late1, for: ticket1) == .superseded)
        #expect(await coordinator.accept(late2, for: ticket2) == .superseded)
        #expect(await coordinator.accept(late3, for: ticket3) == .superseded)
        #expect(await coordinator.accept(lateCurrent, for: ticket4) == .superseded)
        let latestState = await coordinator.waitUntilSettled(for: highTicket)
        guard case .acceptedCurrentResult(let finalTicket, let finalResult) = latestState else {
            Issue.record("The latest accepted definition should own the final curve")
            return
        }
        #expect(finalTicket.functionDefinitionBasis == ticket4.functionDefinitionBasis)
        #expect(finalResult.segments[0].vertices.allSatisfy { abs($0.y - ($0.x * $0.x + 2)) < 1e-10 })
        let finalPresentation = try PlaneCanvasPresentationProjection.makePresentation(from: latestState, viewport: canvasViewport)
        #expect(finalPresentation.status == .current)
        #expect(finalPresentation.sourceBasis?.requestIdentity == highTicket.generationIdentity)
        #expect(finalPresentation.sourceBasis?.sourceRevision == ticket4.functionDefinitionBasis.revision.rawValue)
        let supersededCount = await coordinator.supersededCompletionCount
        #expect(supersededCount > 0)
        print("LOCAL_CHARACTERIZATION rapid_schedule_supersede_ms=\(String(format: "%.3f", rapidScheduleMilliseconds)) superseded_completions=\(supersededCount)")
    }

    @Test func reciprocalKeepsObservedUndefinedPointAsTwoSegments() async throws {
        let (host, _) = try makeHost("reciprocal")
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let ticket = try await coordinator.acceptDefinition(
            try #require(host.downstreamInput), basis: try #require(host.functionDefinitionBasis),
            domain: try SamplingDomain(lowerBound: -1, upperBound: 1),
            quality: .highQuality,
            budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 2_048, maximumEvaluations: 8_192, maximumSubdivisionDepth: 8),
            using: evaluator(revision: 2)
        )
        let state = await coordinator.waitUntilSettled(for: ticket)
        guard case .acceptedCurrentPartialResult(_, let result) = state else {
            Issue.record("1/x should retain the two observed branches with partial provenance")
            return
        }
        #expect(result.status == .partial("maximumSubdivisionDepth"))
        #expect(result.segments.count == 2)
        #expect(result.diagnostics.contains { $0.parameter == 0 })
        #expect(result.segments[0].vertices.last?.x ?? .infinity < 0)
        #expect(result.segments[1].vertices.first?.x ?? -.infinity > 0)
        let presentation = try PlaneCanvasPresentationProjection.makePresentation(from: state, viewport: canvasViewport)
        #expect(presentation.segments.count == 2)
        if case .currentPartial = presentation.status {} else { Issue.record("Observed undefined input must retain partial presentation status") }
        #expect(presentation.diagnostics.contains { $0.parameter == 0 && $0.basis == presentation.sourceBasis })
        let projected = try CanvasCurveProjector.project(presentation)
        #expect(projected.paths.count == 2)
        let pointCount = result.segments.reduce(0) { $0 + $1.vertices.count }
        var timings: [Double] = []
        for _ in 0..<5 {
            let start = ProcessInfo.processInfo.systemUptime
            _ = try CanvasCurveProjector.project(presentation)
            timings.append((ProcessInfo.processInfo.systemUptime - start) * 1_000)
        }
        let medianMilliseconds = timings.sorted()[timings.count / 2]
        print("CANVAS_PROJECTION fixture=1/x points=\(pointCount) segments=\(projected.paths.count) partial=true median_ms_5=\(medianMilliseconds)")
    }

    @Test func invalidSamplingBudgetIsVisibleAndKeepsOldCurveOnlyAsFallback() async throws {
        let (host, _) = try makeHost("x2")
        let basis = try #require(host.functionDefinitionBasis)
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let capability = evaluator(revision: 1)
        let acceptedTicket = try await coordinator.acceptDefinition(
            try #require(host.downstreamInput), basis: basis, domain: domain,
            quality: preview, budget: budget, using: capability
        )
        _ = await coordinator.waitUntilSettled(for: acceptedTicket)

        let tooSmall = SamplingBudget(maximumInitialSamples: 9, maximumSubdivisions: 0, maximumEvaluations: 9, maximumSubdivisionDepth: 0)
        do {
            _ = try await coordinator.updateSamplingPolicy(
                domain: domain, quality: .highQuality, budget: tooSmall, using: evaluator(revision: 2)
            )
            Issue.record("High-quality initial coverage must be rejected by the smaller budget")
        } catch PlaneFunctionSamplingError.contract(.invalidBudget) {
            // The policy is rejected without fabricating a result for its new basis.
        }
        guard case .currentDefinitionSamplingFailure(let failedBasis, _, .budgetExceeded("invalidBudget"), _, let fallback) = await coordinator.state else {
            Issue.record("The request failure should be visible while retaining the old presentation fallback")
            return
        }
        #expect(failedBasis == basis)
        #expect(fallback?.functionDefinitionBasis == basis)
        let failurePresentation = try PlaneCanvasPresentationProjection.makePresentation(
            from: await coordinator.state,
            viewport: canvasViewport
        )
        if case .failureWithFallback(_, .budgetExceeded, let fallbackBasis) = failurePresentation.status {
            #expect(failurePresentation.sourceBasis == fallbackBasis)
        } else {
            Issue.record("A failed current request with an older result must retain explicit fallback status")
        }
        let late = try SamplingEngine().sample(acceptedTicket.request, using: capability)
        #expect(await coordinator.accept(late, for: acceptedTicket) == .superseded)
    }

    @Test func canvasDistinguishesSamplingAndFailureWithoutFallback() async throws {
        let (host, _) = try makeHost("x2")
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let basis = try #require(host.functionDefinitionBasis)
        _ = try await coordinator.acceptDefinition(
            try #require(host.downstreamInput), basis: basis, domain: domain,
            quality: preview, budget: budget, using: delayedEvaluator(revision: 1, delay: 0.1)
        )
        let sampling = try PlaneCanvasPresentationProjection.makePresentation(
            from: await coordinator.state,
            viewport: canvasViewport
        )
        if case .samplingWithoutFallback(let target) = sampling.status {
            #expect(target.sourceRevision == basis.revision.rawValue)
            #expect(sampling.segments.isEmpty)
        } else {
            Issue.record("First sampling must be distinct from a missing graph")
        }

        let tooSmall = SamplingBudget(maximumInitialSamples: 1, maximumSubdivisions: 0, maximumEvaluations: 1, maximumSubdivisionDepth: 0)
        do {
            _ = try await coordinator.updateSamplingPolicy(
                domain: domain, quality: .highQuality, budget: tooSmall, using: evaluator(revision: 2)
            )
            Issue.record("Invalid request should fail before producing geometry")
        } catch PlaneFunctionSamplingError.contract(.invalidBudget) {
            // Expected: Plane exposes failure without manufacturing a curve.
        }
        let failed = try PlaneCanvasPresentationProjection.makePresentation(
            from: await coordinator.state,
            viewport: canvasViewport
        )
        if case .failureWithoutFallback(let target, .budgetExceeded) = failed.status {
            #expect(target.sourceRevision == basis.revision.rawValue)
            #expect(target.requestIdentity == nil)
        } else {
            Issue.record("A failed request with no old curve must remain distinct from noGraph")
        }
        #expect(failed.segments.isEmpty)
    }

    @Test func canvasFailureRetainsTargetDiagnosticsAlongsideFallbackProvenance() async throws {
        let (host, _) = try makeHost("x2")
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let functionBasis = try #require(host.functionDefinitionBasis)
        let acceptedTicket = try await coordinator.acceptDefinition(
            try #require(host.downstreamInput), basis: functionBasis, domain: domain,
            quality: preview, budget: budget, using: evaluator(revision: 1)
        )
        _ = await coordinator.waitUntilSettled(for: acceptedTicket)
        let failedTicket = try await coordinator.updateSamplingPolicy(
            domain: domain, quality: preview, budget: budget,
            using: SamplingEvaluationCapability(revision: 2, method: "failing-provider") { _, _, _ in
                .failure("provider unavailable")
            }
        )
        let failedState = await coordinator.waitUntilSettled(for: failedTicket)
        guard case .currentDefinitionSamplingFailure(_, let ticket, .evaluationFailure, let failureResult, let fallback) = failedState else {
            Issue.record("An evaluator failure should remain a distinct Plane failure with its result metadata")
            return
        }
        #expect(ticket == failedTicket)
        #expect(failureResult?.diagnostics.isEmpty == false)
        #expect(fallback?.ticket == acceptedTicket)

        let presentation = try PlaneCanvasPresentationProjection.makePresentation(from: failedState, viewport: canvasViewport)
        guard case .failureWithFallback(let target, .evaluationFailure, let fallbackBasis) = presentation.status else {
            Issue.record("Canvas should receive failure status and the older displayed curve basis separately")
            return
        }
        #expect(target.requestIdentity == failedTicket.generationIdentity)
        #expect(fallbackBasis.requestIdentity == acceptedTicket.generationIdentity)
        #expect(presentation.sourceBasis == fallbackBasis)
        #expect(presentation.diagnostics.contains { $0.basis == target && $0.code == "evaluationFailure" })
        #expect(presentation.provenance.contains { $0.role == .displayedGeometry && $0.basis == fallbackBasis })
        #expect(presentation.provenance.contains { $0.role == .currentAttempt && $0.basis == target })
    }

    @Test func policyResamplingKeepsOldBasisOnlyAsFallbackAndLatestStateWins() async throws {
        let (host, _) = try makeHost("x2")
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let functionBasis = try #require(host.functionDefinitionBasis)
        let initialTicket = try await coordinator.acceptDefinition(
            try #require(host.downstreamInput), basis: functionBasis, domain: domain,
            quality: preview, budget: budget, using: evaluator(revision: 1)
        )
        _ = await coordinator.waitUntilSettled(for: initialTicket)
        let changedTicket = try await coordinator.updateSamplingPolicy(
            domain: try SamplingDomain(lowerBound: -10, upperBound: 10),
            quality: .highQuality,
            budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 256, maximumEvaluations: 1_024, maximumSubdivisionDepth: 8),
            using: delayedEvaluator(revision: 2, delay: 0.005)
        )
        let resamplingState = await coordinator.state
        let resampling = try PlaneCanvasPresentationProjection.makePresentation(from: resamplingState, viewport: canvasViewport)
        guard case .samplingWithFallback(let target, let fallback) = resampling.status else {
            Issue.record("Domain/quality/evaluator change should expose the older curve as fallback")
            return
        }
        #expect(target.sourceRevision == functionBasis.revision.rawValue)
        #expect(target.requestIdentity == changedTicket.generationIdentity)
        #expect(target.samplingDomain?.upperBound == 10)
        #expect(target.quality == SamplingQuality.highQuality.rawValue)
        #expect(target.evaluatorRevision == 2)
        #expect(fallback.requestIdentity == initialTicket.generationIdentity)
        #expect(resampling.sourceBasis == fallback)

        _ = await coordinator.waitUntilSettled(for: changedTicket)
        let latest = try PlaneCanvasPresentationProjection.makePresentation(from: await coordinator.state, viewport: canvasViewport)
        #expect(latest.status == .current)
        #expect(latest.sourceBasis?.requestIdentity == changedTicket.generationIdentity)
    }

    @Test func deleteRemovesGraphAuthorityAndRejectsLateResult() async throws {
        var (host, _) = try makeHost("delete-live")
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let basis = try #require(host.functionDefinitionBasis)
        let ticket = try await coordinator.acceptDefinition(
            try #require(host.downstreamInput), basis: basis, domain: domain,
            quality: preview, budget: budget, using: evaluator(revision: 1)
        )
        _ = try host.deleteFunction(basedOn: basis)
        try await PlaneFunctionSamplingIntegration.removeDeletedFunction(basedOn: basis, from: host, coordinator: coordinator)
        #expect(await coordinator.state == .noDefinition)
        let noGraph = try PlaneCanvasPresentationProjection.makePresentation(from: await coordinator.state, viewport: canvasViewport)
        #expect(noGraph.status == .noGraph)
        #expect(noGraph.segments.isEmpty)
        let late = try SamplingEngine().sample(ticket.request, using: evaluator(revision: 1))
        #expect(await coordinator.accept(late, for: ticket) == .noCurrentDefinition)
        #expect(host.acceptedFunctionDefinition == nil)
        #expect(host.downstreamInput == nil)
    }

    @Test func unresolvedCandidateKeepsPlaneCurveAndDoesNotCreateGeneration() async throws {
        var (host, _) = try makeHost("x2")
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let capability = evaluator(revision: 1)
        let basis = try #require(host.functionDefinitionBasis)
        let ticket = try await coordinator.acceptDefinition(
            try #require(host.downstreamInput), basis: basis,
            domain: domain, quality: preview, budget: budget, using: capability
        )
        let originalState = await coordinator.waitUntilSettled(for: ticket)

        let formula = host.currentEditingFormula
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        _ = try host.handle(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))
        _ = try host.handle(.typedGrapheme("z"))
        let unresolved = try proposal(from: host.handle(.boundary(.explicitCommit)))
        let resolution = host.resolve(unresolved)
        guard case .editingFormulaRetained(.unresolved(_), let retained, let retainedBasis, _, _, _) = resolution else {
            Issue.record("Unresolved symbol should remain editable without replacing the definition")
            return
        }
        #expect(retainedBasis == basis)
        #expect(retained?.output == host.acceptedFunctionDefinition?.output)
        #expect(try await PlaneFunctionSamplingIntegration.submitAcceptedDefinition(
            resolution, from: host, domain: domain, quality: preview, budget: budget,
            using: capability, to: coordinator
        ) == nil)
        #expect(await coordinator.state == originalState)
    }

    @Test func formulaLayoutIsAvailableWhileSamplingRunsOffAuthoringActor() async throws {
        var (host, _) = try makeHost("layout-active")
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let capability = SamplingEvaluationCapability(revision: 1, method: "delayed-test-evaluator") { expression, variable, value in
            Thread.sleep(forTimeInterval: 0.002)
            return evaluatorValue(expression, variable: variable, at: value)
        }
        let basis = try #require(host.functionDefinitionBasis)
        let ticket = try await coordinator.acceptDefinition(
            try #require(host.downstreamInput), basis: basis,
            domain: domain, quality: .highQuality,
            budget: SamplingBudget(maximumInitialSamples: 17, maximumSubdivisions: 256, maximumEvaluations: 1024, maximumSubdivisionDepth: 8),
            using: capability
        )

        let slash = try proposal(from: host.handle(.explicitVirtualKey(.insertOperation("/"))))
        guard case .editingFormulaRetained(let status, _, let retainedBasis, _, _, let layout) = host.resolve(slash) else {
            Issue.record("Formula edit should resolve while the sampling task is active")
            return
        }
        #expect(status.isIncomplete)
        #expect(retainedBasis == basis)
        assertUpdatedLayout(layout, for: host.currentEditingFormula)
        if case .samplingCurrentDefinition(let active, _) = await coordinator.state {
            #expect(active == ticket)
        } else {
            Issue.record("Incomplete Formula edit must not supersede the sampling generation")
        }
        _ = await coordinator.waitUntilSettled(for: ticket)
    }

    @Test func reportsSchedulingAndPreviewSamplingCharacterization() async throws {
        let (host, _) = try makeHost("characterization")
        let coordinator = PlaneLiveFunctionSamplingCoordinator()
        let capability = evaluator(revision: 1)
        let input = try #require(host.downstreamInput)
        let basis = try #require(host.functionDefinitionBasis)

        let scheduleStart = Date()
        let ticket = try await coordinator.acceptDefinition(
            input, basis: basis, domain: domain, quality: preview, budget: budget, using: capability
        )
        let requestCreationMilliseconds = Date().timeIntervalSince(scheduleStart) * 1_000
        let samplingStart = Date()
        let result = try SamplingEngine().sample(ticket.request, using: capability)
        let previewSamplingMilliseconds = Date().timeIntervalSince(samplingStart) * 1_000
        #expect(result.basis == ticket.expectedBasis)
        print("LOCAL_CHARACTERIZATION request_creation_ms=\(String(format: "%.3f", requestCreationMilliseconds)) x2_preview_ms=\(String(format: "%.3f", previewSamplingMilliseconds)) evaluations=\(result.evaluationCount) points=\(result.segments.reduce(0) { $0 + $1.vertices.count }) refinements=\(result.refinementCount)")
        _ = await coordinator.waitUntilSettled(for: ticket)
    }

    private func makeHost(_ fixture: String) throws -> (PlaneFunctionDefinitionHost, Symbol) {
        let (scope, x) = try scopeWithX()
        let formula: Formula
        switch fixture {
        case "x", "rapid":
            formula = try Formula(content: [.symbol("x")])
        case "x2", "incomplete", "complete", "layout-active", "characterization", "delete-live":
            formula = try Formula(content: [.superscript(base: [.symbol("x")], script: [.number("2")])])
        case "x20":
            formula = try Formula(content: [.superscript(base: [.symbol("x")], script: [.number("20")])])
        case "xx":
            formula = try Formula(content: [.superscript(base: [.symbol("x")], script: [.symbol("x")])])
        case "reciprocal":
            formula = try Formula(content: [.fraction(numerator: [.number("1")], denominator: [.symbol("x")])])
        default:
            throw LiveSamplingTestError.unknownFixture
        }
        let host = try PlaneFunctionDefinitionHost(
            projection: formula,
            scope: scope,
            parameter: x,
            domainCondition: nil,
            functionIdentity: FunctionDefinitionIdentity(rawValue: UUID()),
            sessionIdentity: AuthoringSessionIdentity(rawValue: "live-\(fixture)"),
            objectIdentity: AuthoringObjectIdentity(rawValue: "live-\(fixture)"),
            metrics: metrics,
            layoutRequest: layoutRequest
        )
        return (host, x)
    }

    private func scopeWithX() throws -> (SymbolScope, Symbol) {
        let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
        return (scope, try scope.symbol(for: declaration))
    }

    private func evaluator(revision: UInt64) -> SamplingEvaluationCapability {
        let scalarEvaluator = RealScalarEvaluator()
        let conditionEvaluator = RealConditionEvaluator(scalarEvaluator: scalarEvaluator)
        return SamplingEvaluationCapability(revision: revision, method: "test-bounded-real",
            evaluate: { expression, variable, value in
                switch scalarEvaluator.evaluate(expression, bindings: [variable: value]) {
                case .value(let result): .value(result)
                case .undefined(let reason): .undefined(String(describing: reason))
                case .unsupported(let reason): .unsupported(String(describing: reason))
                case .numericalFailure: .indeterminate("numerical failure")
                case .budgetExceeded: .budgetExceeded
                }
            },
            evaluateCondition: { (condition, variable, value) -> SamplingConditionEvaluation in
                let evidence = SamplingConditionEvidence.binary64PointObservation(method: "test-bounded-real-condition")
                switch conditionEvaluator.evaluate(condition, bindings: [variable: value]) {
                case .observed(true): return SamplingConditionEvaluation.satisfied(evidence)
                case .observed(false): return SamplingConditionEvaluation.rejected(evidence)
                case .undefined(let reason): return SamplingConditionEvaluation.undefined(String(describing: reason))
                case .unsupported(let reason): return SamplingConditionEvaluation.unsupported(String(describing: reason))
                case .numericalFailure: return SamplingConditionEvaluation.failure("condition numerical failure")
                case .budgetExceeded: return SamplingConditionEvaluation.budgetExceeded
                }
            })
    }

    private func delayedEvaluator(revision: UInt64, delay: TimeInterval) -> SamplingEvaluationCapability {
        SamplingEvaluationCapability(revision: revision, method: "delayed-test-evaluator") { expression, variable, value in
            Thread.sleep(forTimeInterval: delay)
            return evaluatorValue(expression, variable: variable, at: value)
        }
    }

    private func evaluatorValue(_ expression: Expr, variable: Symbol, at value: Double) -> SamplingPointEvaluation {
        let scalarEvaluator = RealScalarEvaluator()
        switch scalarEvaluator.evaluate(expression, bindings: [variable: value]) {
        case .value(let result): return SamplingPointEvaluation.value(result)
        case .undefined(let reason): return SamplingPointEvaluation.undefined(String(describing: reason))
        case .unsupported(let reason): return SamplingPointEvaluation.unsupported(String(describing: reason))
        case .numericalFailure: return SamplingPointEvaluation.indeterminate("numerical failure")
        case .budgetExceeded: return SamplingPointEvaluation.budgetExceeded
        }
    }

    private func proposal(from result: FormulaAuthoringEventResult) throws -> FormulaAuthoringProposal {
        guard case .proposal(let proposal, _) = result else { throw LiveSamplingTestError.expectedProposal }
        return proposal
    }

    private func appendOperationAndNumber(_ original: PlaneFunctionDefinitionHost, operation: String, number: String) throws -> (host: PlaneFunctionDefinitionHost, basis: FunctionDefinitionBasis) {
        var host = original
        let op = try proposal(from: host.handle(.explicitVirtualKey(.insertOperation(operation))))
        guard case .editingFormulaRetained = host.resolve(op) else { throw LiveSamplingTestError.definitionNotAccepted }
        _ = try host.handle(.typedGrapheme(Character(number)))
        let complete = try proposal(from: host.handle(.boundary(.explicitCommit)))
        guard case .definitionAccepted(_, let basis, _, _, _) = host.resolve(complete) else { throw LiveSamplingTestError.definitionNotAccepted }
        return (host, basis)
    }

    private func wrapWithSuperscriptPower(_ original: PlaneFunctionDefinitionHost) throws -> (host: PlaneFunctionDefinitionHost, basis: FunctionDefinitionBasis) {
        var host = original
        let formula = host.currentEditingFormula
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        _ = try host.handle(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))
        let template = try proposal(from: host.handle(.explicitVirtualKey(.superscriptTemplate)))
        guard case .editingFormulaRetained(.incomplete(_), _, _, _, _, _) = host.resolve(template) else {
            throw LiveSamplingTestError.definitionNotAccepted
        }
        _ = try host.handle(.typedGrapheme("2"))
        let completed = try proposal(from: host.handle(.boundary(.explicitCommit)))
        guard case .definitionAccepted(_, let basis, _, _, _) = host.resolve(completed) else {
            throw LiveSamplingTestError.definitionNotAccepted
        }
        _ = try host.handle(.moveHorizontal(.right))
        return (host, basis)
    }

    private func replaceLastNumber(_ original: PlaneFunctionDefinitionHost, to new: String) throws -> (host: PlaneFunctionDefinitionHost, basis: FunctionDefinitionBasis) {
        var host = original
        // Select the final number via the canonical sequence positions and replace it through FormulaUI.
        let formula = host.currentEditingFormula
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count - 1)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        _ = try host.handle(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))
        _ = try host.handle(.typedGrapheme(Character(new)))
        let key = try proposal(from: host.handle(.boundary(.explicitCommit)))
        guard case .definitionAccepted(_, let basis, _, _, _) = host.resolve(key) else { throw LiveSamplingTestError.definitionNotAccepted }
        return (host, basis)
    }

    private func assertUpdatedLayout(_ result: PlaneFunctionLayoutRefresh, for formula: Formula) {
        guard case .updated(let plan) = result else { Issue.record("Formula layout should be available during sampling"); return }
        #expect(plan.formulaBasis == formula.basis)
    }

}

private enum LiveSamplingTestError: Error {
    case unknownFixture
    case expectedProposal
    case definitionNotAccepted
}

private extension PlaneFunctionCandidateStatus {
    var isIncomplete: Bool { if case .incomplete = self { return true }; return false }
}

