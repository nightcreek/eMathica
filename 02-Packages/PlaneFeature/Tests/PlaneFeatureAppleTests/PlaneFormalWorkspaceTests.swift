@testable import PlaneFeatureApple
import CanvasCore
import DocumentModel
import Formula
import FormulaUI
import Foundation
import Geometry
import GeometryPersistence
import MathKeyboard
import MathSemantics
import PlaneFeature
import Testing

@MainActor
struct PlaneFormalWorkspaceTests {
    @Test func objectPreviewAllocatesHeightForTallFormulasAtItsNormalScale() {
        let scale = PlaneObjectFormulaSizing.scale
        let short = PlaneObjectFormulaSizing.inkSize(for: LayoutSize(width: 30, height: 20))
        let tall = PlaneObjectFormulaSizing.inkSize(for: LayoutSize(width: 300, height: 92))
        #expect(scale * 19 >= 15)
        #expect(short.height == 28)
        #expect(tall.height >= 92 * scale + 4)
        #expect(tall.width >= 300 * scale + 2)
    }

    @Test func samplingInspectionWireContractBoundsEvidenceAndRejectsStaleFindings() async throws {
        let workspace = try PlaneWorkspaceModel()
        try await until { !workspace.layers.isEmpty }

        let snapshot = await workspace.inspectSelectedSampling(maximumEvents: 32)
        let request = try PlaneSamplingInspectionWireRequest(snapshot: snapshot, maximumObservations: 2)
        #expect(request.schemaVersion == PlaneSamplingInspectionWireRequest.currentSchemaVersion)
        #expect(request.observations.count <= 2)
        #expect(request.omittedObservationCount >= 0)
        #expect(request.functionIdentity == workspace.selectedPlot.host.functionDefinitionBasis?.identity.rawValue)

        let encoded = try JSONEncoder().encode(request)
        let decoded = try JSONDecoder().decode(PlaneSamplingInspectionWireRequest.self, from: encoded)
        #expect(decoded == request)

        let response = PlaneSamplingInspectionWireResponse(
            generationIdentity: request.generationIdentity,
            findings: [
                .init(label: "sample issue", parameter: 0.25),
                .init(label: "uncertain interval", lower: 0.5, upper: 0.75),
            ]
        )
        let markerSet = try response.markerSet(matching: request, snapshot: snapshot)
        #expect(markerSet.samplingGenerationIdentity == request.generationIdentity)
        #expect(markerSet.markers.count == 2)
        #expect(workspace.acceptSamplingInspectionMarkers(markerSet))

        let staleResponse = PlaneSamplingInspectionWireResponse(
            generationIdentity: UUID(),
            findings: []
        )
        do {
            _ = try staleResponse.markerSet(matching: request, snapshot: snapshot)
            Issue.record("A response from a different sampling generation must be rejected")
        } catch let error as PlaneSamplingInspectionWireContractError {
            #expect(error == .responseDoesNotMatchSnapshot)
        }

        let invalidFindingResponse = PlaneSamplingInspectionWireResponse(
            generationIdentity: request.generationIdentity,
            findings: [.init(label: " ", parameter: 0)]
        )
        do {
            _ = try invalidFindingResponse.markerSet(matching: request, snapshot: snapshot)
            Issue.record("An empty remote finding label must be rejected")
        } catch let error as PlaneSamplingInspectionWireContractError {
            #expect(error == .invalidFinding)
        }

        let outOfDomainResponse = PlaneSamplingInspectionWireResponse(
            generationIdentity: request.generationIdentity,
            findings: [.init(label: "outside", parameter: request.parameterUpperBound + 1)]
        )
        do {
            _ = try outOfDomainResponse.markerSet(matching: request, snapshot: snapshot)
            Issue.record("A remote point outside the sampled domain must be rejected")
        } catch let error as PlaneSamplingInspectionWireContractError {
            #expect(error == .invalidFinding)
        }

        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func draftKeepsOriginalNotationAndRevisionUntilOneCommit() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        let basis = try #require(plot.host.functionDefinitionBasis)
        let notation = try #require(plot.committedNotation(for: .explicitFunction))
        try await until { !workspace.layers.isEmpty }

        workspace.select(plot.workspaceObjectID)
        plot.replaceWithX()
        try await until { plot.workspaceDraftCurve != nil }
        #expect(plot.host.functionDefinitionBasis == basis)
        #expect(plot.committedNotation(for: .explicitFunction) == notation)
        let layers = workspace.layers
        #expect(layers.count == 2)
        #expect(layers.first?.opacity == 0.36)
        #expect(layers.last?.opacity == 1)
        #expect(layers.first?.color == layers.last?.color)
        #expect(layers.first?.curve.sourceBasis?.sourceIdentity == basis.identity.rawValue)
        #expect(layers.last?.curve.sourceBasis?.sourceIdentity != basis.identity.rawValue)

        plot.receiveKeyboardIntent(.insertOperator(.add))
        plot.receiveKeyboardIntent(.insertNumber("2"))
        plot.receiveKeyboardIntent(.undo)
        #expect(plot.host.currentEditingFormula.content == [.symbol("x"), .typedOperation(.add)])
        #expect(plot.host.functionDefinitionBasis == basis)
        plot.receiveKeyboardIntent(.redo)
        try await until { plot.workspaceDraftCurve != nil }
        #expect(plot.commitWorkspaceDraft())
        let committed = try #require(plot.host.functionDefinitionBasis)
        #expect(committed.identity == basis.identity)
        #expect(committed.revision.rawValue == basis.revision.rawValue + 1)
        #expect(!plot.isEditingWorkspaceFormula)
        #expect(plot.workspaceDraftCurve == nil)
        #expect(plot.committedNotation(for: .explicitFunction)?.content == [.symbol("x"), .typedOperation(.add), .number("2")])
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func archiveCapturesCommittedFormulaWithoutCommittingActiveDraft() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        let committed = try #require(plot.committedNotation(for: .explicitFunction))
        try await until { !workspace.layers.isEmpty }

        workspace.select(plot.workspaceObjectID)
        plot.replaceWithX()
        #expect(plot.isEditingWorkspaceFormula)

        let archive = try workspace.makeArchive()

        #expect(archive.curves.count == 1)
        #expect(archive.curves[0].formulas[PlaneCurveAuthoringComponent.explicitFunction.rawValue] == committed)
        #expect(plot.isEditingWorkspaceFormula)
        #expect(plot.committedNotation(for: .explicitFunction) == committed)
        #expect(plot.host.currentEditingFormula != committed)

        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func notebookFormulaCopyDoesNotReadOrCommitDraft() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        #expect(try workspace.copySelectedCommittedFormula() == nil)
        plot.beginWorkspaceDraft()
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        plot.receiveKeyboardIntent(.insertComparison(.lessThan))
        plot.receiveKeyboardIntent(.insertNumber("1"))
        try #require(plot.commitWorkspaceDraft())
        let original = try #require(plot.committedNotation(for: .explicitFunction))

        plot.beginWorkspaceDraft()
        plot.receiveKeyboardIntent(.deleteBackward)
        plot.receiveKeyboardIntent(.insertNumber("2"))
        let currentDraft = plot.host.currentEditingFormula
        let copiedBeforeCommit = try workspace.copySelectedCommittedFormula()
        let beforeCommit = try #require(copiedBeforeCommit)
        #expect(beforeCommit.content == original.content)
        #expect(beforeCommit.basis != original.basis)
        #expect(plot.isEditingWorkspaceFormula)
        #expect(plot.host.currentEditingFormula == currentDraft)
        #expect(currentDraft.content != beforeCommit.content)

        try #require(plot.commitWorkspaceDraft())
        let copiedAfterCommit = try workspace.copySelectedCommittedFormula()
        let afterCommit = try #require(copiedAfterCommit)
        #expect(afterCommit.content == currentDraft.content)
        #expect(beforeCommit.content == original.content)

        workspace.add(.parametric)
        #expect(try workspace.copySelectedCommittedFormula() == nil)
        workspace.add(.polar)
        #expect(try workspace.copySelectedCommittedFormula() == nil)
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func fileReplacementRequiresFormulaDraftToBeResolved() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        let initialID = workspace.selectedID

        #expect(workspace.canReplaceWorkspaceFromFile())
        workspace.select(plot.workspaceObjectID)
        plot.replaceWithX()

        #expect(!workspace.canReplaceWorkspaceFromFile())
        #expect(workspace.notice == "请先确认或取消当前公式，再打开或恢复作品")
        do {
            try await workspace.restoreArchive(workspace.makeArchive())
            Issue.record("Replacing the workspace must not silently discard an active formula draft.")
        } catch let error as PlaneWorkspaceArchiveError {
            #expect(error == .activeFormulaDraft)
        }
        #expect(workspace.selectedID == initialID)
        #expect(plot.isEditingWorkspaceFormula)
        #expect(plot.host.currentEditingFormula.content == [.symbol("x")])

        plot.cancelWorkspaceDraft()
        #expect(workspace.canReplaceWorkspaceFromFile())
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func departureConfirmationWaitsForPreviewThenCommitsDraft() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        try await until { !workspace.layers.isEmpty }
        workspace.select(plot.workspaceObjectID)
        plot.replaceWithX()

        var didRequestDeparture = false
        let outcome = workspace.requestCommitSelectedFormulaDraftForDeparture {
            didRequestDeparture = true
        }

        switch outcome {
        case .committed:
            #expect(didRequestDeparture)
        case .waitingForPreview:
            try await until { didRequestDeparture }
        case .notReady:
            Issue.record("A valid formula draft should be queued for commit while its preview is running.")
        }
        #expect(!plot.isEditingWorkspaceFormula)
        #expect(plot.committedNotation(for: .explicitFunction)?.content == [.symbol("x")])
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func departureConfirmationKeepsUncommittableDraftInPlane() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        try await until { !workspace.layers.isEmpty }
        workspace.select(plot.workspaceObjectID)
        plot.replaceWithX()
        plot.receiveKeyboardIntent(.deleteBackward)

        let outcome = workspace.requestCommitSelectedFormulaDraftForDeparture {}

        #expect(outcome == .notReady)
        #expect(plot.isEditingWorkspaceFormula)
        #expect(workspace.notice == "当前公式草稿尚不能确认；请修正公式或选择丢弃草稿")
        workspace.discardSelectedFormulaDraftForDeparture()
        #expect(!plot.isEditingWorkspaceFormula)
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func discardingDraftForDepartureKeepsCommittedNotation() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        let committed = try #require(plot.committedNotation(for: .explicitFunction))
        try await until { !workspace.layers.isEmpty }
        workspace.select(plot.workspaceObjectID)
        plot.replaceWithX()

        workspace.discardSelectedFormulaDraftForDeparture()

        #expect(!plot.isEditingWorkspaceFormula)
        #expect(plot.committedNotation(for: .explicitFunction) == committed)
        #expect(workspace.notice == nil)
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func invalidArchiveDoesNotReplaceCurrentWorkspace() async throws {
        let workspace = try PlaneWorkspaceModel()
        let originalPlot = workspace.selectedPlot
        let originalID = workspace.selectedID
        var invalidArchive = try workspace.makeArchive()
        invalidArchive.version += 1

        do {
            try await workspace.restoreArchive(invalidArchive)
            Issue.record("An unsupported archive version must be rejected.")
        } catch let error as PlaneWorkspaceArchiveError {
            #expect(error == .invalidArchive)
        }

        #expect(workspace.selectedID == originalID)
        #expect(workspace.selectedPlot === originalPlot)
        #expect(workspace.rows.count == 1)
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func invalidCurveRecordDoesNotReplaceCurrentWorkspace() async throws {
        let workspace = try PlaneWorkspaceModel()
        let originalPlot = workspace.selectedPlot
        let originalID = workspace.selectedID
        var invalidArchive = try workspace.makeArchive()
        invalidArchive.curves[0].mode = "unsupported-mode"

        do {
            try await workspace.restoreArchive(invalidArchive)
            Issue.record("An unsupported curve mode must be rejected.")
        } catch let error as PlaneWorkspaceArchiveError {
            #expect(error == .invalidArchive)
        }

        #expect(workspace.selectedID == originalID)
        #expect(workspace.selectedPlot === originalPlot)
        #expect(workspace.rows.count == 1)
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func archiveMissingRequiredFormulaDoesNotUseDefaultFormula() async throws {
        let workspace = try PlaneWorkspaceModel()
        let originalPlot = workspace.selectedPlot
        let originalID = workspace.selectedID
        var incompleteArchive = try workspace.makeArchive()
        incompleteArchive.curves[0].formulas.removeValue(
            forKey: PlaneCurveAuthoringComponent.explicitFunction.rawValue
        )

        do {
            try await workspace.restoreArchive(incompleteArchive)
            Issue.record("An archive missing its required formula must be rejected instead of defaulting to x².")
        } catch let error as PlaneWorkspaceArchiveError {
            #expect(error == .missingFormula)
        }

        #expect(workspace.selectedID == originalID)
        #expect(workspace.selectedPlot === originalPlot)
        #expect(workspace.selectedPlot.committedNotation(for: .explicitFunction) != nil)
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func archivePartialParameterRangeDoesNotReplaceCurrentWorkspace() async throws {
        let workspace = try PlaneWorkspaceModel()
        workspace.add(.parametric)
        let originalPlot = workspace.selectedPlot
        let originalID = workspace.selectedID
        originalPlot.cancelWorkspaceDraft()

        var incompleteArchive = try workspace.makeArchive()
        let index = try #require(incompleteArchive.curves.firstIndex { $0.id == originalID })
        #expect(incompleteArchive.curves[index].parameterLower != nil)
        #expect(incompleteArchive.curves[index].parameterUpper != nil)
        incompleteArchive.curves[index].parameterUpper = nil

        do {
            try await workspace.restoreArchive(incompleteArchive)
            Issue.record("A parameter interval with only one bound must be rejected.")
        } catch let error as PlaneWorkspaceArchiveError {
            #expect(error == .invalidArchive)
        }

        #expect(workspace.selectedID == originalID)
        #expect(workspace.selectedPlot === originalPlot)
        #expect(workspace.selectedPlot.curveAuthoringMode == .parametric)
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func archiveRoundTripRestoresCommittedWorkspace() async throws {
        let source = try PlaneWorkspaceModel()
        source.add(.parametric)
        let sourceID = source.selectedID
        let sourcePlot = source.selectedPlot
        let sourceX = try #require(sourcePlot.committedNotation(for: .parametricX))
        let sourceY = try #require(sourcePlot.committedNotation(for: .parametricY))
        let sourceViewport = source.selectedPlot.viewConfiguration.viewport
        try await until { !source.layers.isEmpty }
        let archive = try source.makeArchive()
        let data = try JSONEncoder().encode(archive)
        let decoded = try JSONDecoder().decode(PlaneWorkspaceArchive.self, from: data)

        let destination = try PlaneWorkspaceModel()
        try await destination.restoreArchive(decoded)

        #expect(destination.selectedID == sourceID)
        #expect(destination.rows.count == 2)
        #expect(destination.selectedPlot.curveAuthoringMode == .parametric)
        let restoredX = try #require(destination.selectedPlot.committedNotation(for: .parametricX))
        let restoredY = try #require(destination.selectedPlot.committedNotation(for: .parametricY))
        #expect(restoredX.content == sourceX.content)
        #expect(restoredY.content == sourceY.content)
        #expect(restoredX.basis != sourceX.basis)
        #expect(restoredY.basis != sourceY.basis)
        #expect(destination.selectedPlot.viewConfiguration.viewport.xRange == sourceViewport.xRange)
        #expect(destination.selectedPlot.viewConfiguration.viewport.yRange == sourceViewport.yRange)

        await source.cancelSamplingForHostDeparture()
        await destination.cancelSamplingForHostDeparture()
    }

    @Test func archiveRoundTripPreservesGeometryAndOlderArchiveOpensEmptyGeometry() async throws {
        let workspace = try PlaneWorkspaceModel()
        var geometrySession = try PlaneGeometryWorkspaceView.makeEmptySession()
        let originalViews = geometrySession.current.content.views
        let a = EntityID()
        let b = EntityID()
        let c = EntityID()
        func updated(_ old: PlaneGeometryCanvasViewRequest) -> PlaneGeometryCanvasViewRequest {
            PlaneGeometryCanvasViewRequest(
                viewConfigurationBasis: CanvasViewConfigurationBasis(
                    viewIdentity: old.viewConfigurationBasis.viewIdentity,
                    revision: old.viewConfigurationBasis.revision + 1
                ),
                viewport: old.viewport,
                pointDisplayInstances: [a: UUID(), b: UUID()],
                circleDisplayInstances: [c: UUID()]
            )
        }
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: a,
            throughPointID: b,
            circleID: c,
            center: ApproximateFreePointDefinition(
                x: try ApproximatePlanarCoordinate(
                    representative: 0, uncertainty: .absoluteBound(0.01), source: .numericEditor
                ),
                y: try ApproximatePlanarCoordinate(representative: 0, source: .numericEditor)
            ),
            through: ApproximateFreePointDefinition(
                x: try ApproximatePlanarCoordinate(
                    representative: 3, uncertainty: .absoluteBound(0.1), source: .numericEditor
                ),
                y: try ApproximatePlanarCoordinate(
                    representative: 4, uncertainty: .absoluteBound(0.2), source: .numericEditor
                )
            )
        )
        _ = try geometrySession.createCenterThroughCircle(
            request,
            firstView: updated(originalViews[0]),
            secondView: updated(originalViews[1]),
            basedOn: geometrySession.current.revision
        )

        let archive = try workspace.makeArchive(geometrySession: geometrySession)
        let decoded = try JSONDecoder().decode(
            PlaneWorkspaceArchive.self,
            from: JSONEncoder().encode(archive)
        )
        #expect(decoded.geometryPartitions?.map(\.identifier) == [
            GeometryPartitionCodec.identifier,
            PlaneGeometryDocumentArchiveCodec.viewsPartitionIdentifier,
            GeometryArchiveAdmission.manifestIdentifier,
        ])
        let restored = try decoded.makeGeometrySession()
        #expect(restored.current.content.geometry.points.count == 2)
        #expect(restored.current.content.geometry.circles.count == 1)
        #expect(restored.current.content.views.count == 2)
        let restoredCenter = try #require(restored.current.content.geometry.points.first { $0.id == a })
        let restoredThrough = try #require(restored.current.content.geometry.points.first { $0.id == b })
        guard case .approximate(let centerDefinition) = restoredCenter.definition,
              case .approximate(let throughDefinition) = restoredThrough.definition else {
            Issue.record("Product archive must restore approximate coordinate definitions.")
            return
        }
        #expect(centerDefinition.x.representative == 0)
        #expect(centerDefinition.y.representative == 0)
        #expect(throughDefinition.x.representative == 3)
        #expect(throughDefinition.y.representative == 4)
        #expect(centerDefinition.x.uncertainty == .absoluteBound(0.01))
        #expect(centerDefinition.y.uncertainty == .unknown)
        #expect(throughDefinition.x.uncertainty == .absoluteBound(0.1))
        #expect(throughDefinition.y.uncertainty == .absoluteBound(0.2))
        let restoredCircle = try #require(restored.current.content.geometry.circles.first { $0.id == c })
        #expect(restoredCircle.definition.center.key == a)
        #expect(restoredCircle.definition.through.key == b)
        #expect(!restored.canUndo)

        let legacyArchive = try workspace.makeArchive()
        var legacyObject = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(legacyArchive)) as? [String: Any]
        )
        legacyObject.removeValue(forKey: "geometryDocumentID")
        legacyObject.removeValue(forKey: "geometryRevision")
        legacyObject.removeValue(forKey: "geometryPartitions")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        let legacyDecoded = try JSONDecoder().decode(PlaneWorkspaceArchive.self, from: legacyData)
        let legacyGeometry = try legacyDecoded.makeGeometrySession()
        #expect(legacyGeometry.current.content.geometry.points.isEmpty)
        #expect(legacyGeometry.current.content.geometry.circles.isEmpty)

        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func highPowerKeypadDraftPreviewsAndCommitsInWorkspace() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        try await until { !workspace.layers.isEmpty }
        workspace.resize(to: try CanvasSize(width: 1920, height: 1440))
        workspace.select(plot.workspaceObjectID)
        let initialRevision = try #require(plot.host.functionDefinitionBasis?.revision.rawValue)

        plot.replaceWithX()
        plot.receiveKeyboardIntent(.insertSuperscript)
        plot.receiveKeyboardIntent(.insertNumber("2"))
        plot.receiveKeyboardIntent(.insertNumber("0"))

        try await until {
            plot.authoringStatus == "Preview ready"
                || plot.authoringStatus == "Preview could not be plotted"
                || plot.authoringStatus == "Formula cannot be plotted"
        }
        #expect(plot.host.currentEditingFormula.content == [
            .superscript(base: [.symbol("x")], script: [.number("20")])
        ])
        guard plot.workspaceDraftCurve != nil else {
            Issue.record("Workspace preview failed: status=\(plot.authoringStatus), candidate=\(plot.host.candidateStatus)")
            await workspace.cancelSamplingForHostDeparture()
            return
        }
        #expect(plot.commitWorkspaceDraft())
        try await until { !plot.isEditingWorkspaceFormula && plot.host.functionDefinitionBasis?.revision.rawValue == initialRevision + 1 }
        #expect(plot.committedNotation(for: .explicitFunction)?.content == [
            .superscript(base: [.symbol("x")], script: [.number("20")])
        ])
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func powerTwentyFivePreviewsInWorkspace() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        workspace.resize(to: try CanvasSize(width: 1200, height: 800))
        workspace.select(plot.workspaceObjectID)
        plot.replaceWithX()
        plot.receiveKeyboardIntent(.insertSuperscript)
        plot.receiveKeyboardIntent(.insertNumber("2"))
        plot.receiveKeyboardIntent(.insertNumber("5"))
        try await until {
            plot.authoringStatus == "Preview ready"
                || plot.authoringStatus == "Preview could not be plotted"
                || plot.authoringStatus == "Formula cannot be plotted"
        }
        #expect(plot.authoringStatus == "Preview ready")
        #expect(plot.workspaceDraftCurve != nil)
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func implicitCubicEquationPreviewsInWorkspace() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        workspace.resize(to: try CanvasSize(width: 1200, height: 800))
        workspace.select(plot.workspaceObjectID)

        // Step 1: Enter and commit x^2 + y^2 = 1
        plot.replaceWithX()
        plot.receiveKeyboardIntent(.insertSuperscript)
        plot.receiveKeyboardIntent(.insertNumber("2"))
        plot.receiveKeyboardIntent(.navigate(.right))
        plot.receiveKeyboardIntent(.insertOperator(.add))
        plot.receiveKeyboardIntent(.insertSymbol("y"))
        plot.receiveKeyboardIntent(.insertSuperscript)
        plot.receiveKeyboardIntent(.insertNumber("2"))
        plot.receiveKeyboardIntent(.navigate(.right))
        plot.receiveKeyboardIntent(.insertComparison(.equal))
        plot.receiveKeyboardIntent(.insertNumber("1"))
        try await until { plot.workspaceDraftCurve != nil }
        #expect(plot.commitWorkspaceDraft())
        try await until { !plot.isEditingWorkspaceFormula && !plot.frame.curve.paths.isEmpty }
        let circleRevision = plot.host.functionDefinitionBasis?.revision.rawValue

        // Step 2: Edit to x^2 + x * y^2 = 1 and commit
        plot.beginWorkspaceDraft()
        plot.replaceWithX()
        plot.receiveKeyboardIntent(.insertSuperscript)
        plot.receiveKeyboardIntent(.insertNumber("2"))
        plot.receiveKeyboardIntent(.navigate(.right))
        plot.receiveKeyboardIntent(.insertOperator(.add))
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        plot.receiveKeyboardIntent(.insertOperator(.multiply))
        plot.receiveKeyboardIntent(.insertSymbol("y"))
        plot.receiveKeyboardIntent(.insertSuperscript)
        plot.receiveKeyboardIntent(.insertNumber("2"))
        plot.receiveKeyboardIntent(.navigate(.right))
        plot.receiveKeyboardIntent(.insertComparison(.equal))
        plot.receiveKeyboardIntent(.insertNumber("1"))
        try await until {
            plot.authoringStatus == "Preview ready"
                || plot.authoringStatus == "Preview could not be plotted"
                || plot.authoringStatus == "Formula cannot be plotted"
        }
        #expect(plot.authoringStatus == "Preview ready")
        #expect(plot.workspaceDraftCurve != nil)
        let committed = plot.commitWorkspaceDraft()
        #expect(committed)
        try await until {
            !plot.isEditingWorkspaceFormula
                && plot.graphStatus != "sampling"
                && plot.graphStatus != "samplingWithFallback"
        }
        let cubicRevision = plot.host.functionDefinitionBasis?.revision.rawValue
        let maxAbsX = plot.frame.curve.paths.flatMap { path -> [Double] in
            switch path {
            case .empty: []
            case .isolatedPoint(let p): [abs(p.x)]
            case .polyline(let pts): pts.map { abs($0.x) }
            }
        }.max() ?? 0
        #expect(cubicRevision != circleRevision)
        #expect(maxAbsX > 2.0)
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func rationalImplicitEquationDebugInWorkspace() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        workspace.resize(to: try CanvasSize(width: 1200, height: 800))
        workspace.select(plot.workspaceObjectID)
        // Enter x * y^2 = 1 / (x + y)
        plot.replaceWithX()
        plot.receiveKeyboardIntent(.insertOperator(.multiply))
        plot.receiveKeyboardIntent(.insertSymbol("y"))
        plot.receiveKeyboardIntent(.insertSuperscript)
        plot.receiveKeyboardIntent(.insertNumber("2"))
        plot.receiveKeyboardIntent(.navigate(.right))
        plot.receiveKeyboardIntent(.insertComparison(.equal))
        plot.receiveKeyboardIntent(.insertFraction)
        plot.receiveKeyboardIntent(.insertNumber("1"))
        plot.receiveKeyboardIntent(.navigate(.down))
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        plot.receiveKeyboardIntent(.insertOperator(.add))
        plot.receiveKeyboardIntent(.insertSymbol("y"))
        try await until { plot.workspaceDraftCurve != nil || plot.authoringStatus == "Preview could not be plotted" }
        #expect(plot.commitWorkspaceDraft())
        try await until {
            !plot.isEditingWorkspaceFormula
                && plot.graphStatus != "sampling"
                && plot.graphStatus != "samplingWithFallback"
                && plot.graphStatus != "samplingWithoutFallback"
        }
        let totalPoints = plot.frame.curve.paths.reduce(into: 0) { sum, p in
            if case .polyline(let pts) = p { sum += pts.count }
        }
        print("RATIONAL_IMPLICIT_DEBUG status=\(plot.graphStatus) paths=\(plot.frame.curve.paths.count) totalPoints=\(totalPoints)")
        #expect(totalPoints > 100)

        // Zoom far out ([-1000, 1000] scale), wait for settle, then zoom back in and verify resampling runs.
        let zoomOutTicket = plot.activeSamplingTicket
        plot.zoomViewport(by: 0.01, aroundScreenPoint: CanvasPoint(x: 600, y: 400))
        try await until {
            plot.activeSamplingTicket != zoomOutTicket
                && plot.graphStatus != "sampling"
                && plot.graphStatus != "samplingWithFallback"
                && plot.graphStatus != "samplingWithoutFallback"
        }
        let zoomedOutTicket = plot.activeSamplingTicket
        plot.zoomViewport(by: 100.0, aroundScreenPoint: CanvasPoint(x: 600, y: 400))
        try await until {
            plot.activeSamplingTicket != zoomedOutTicket
                && plot.graphStatus != "sampling"
                && plot.graphStatus != "samplingWithFallback"
                && plot.graphStatus != "samplingWithoutFallback"
        }
        let zoomedInPoints = plot.frame.curve.paths.reduce(into: 0) { sum, p in
            if case .polyline(let pts) = p { sum += pts.count }
        }
        #expect(zoomedInPoints > 100)
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func selfPowerDraftPreviewsFiniteDomainAndCommitsInWorkspace() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        try await until { !workspace.layers.isEmpty }
        workspace.resize(to: try CanvasSize(width: 1920, height: 1440))
        workspace.select(plot.workspaceObjectID)
        let initialRevision = try #require(plot.host.functionDefinitionBasis?.revision.rawValue)

        plot.replaceWithX()
        plot.receiveKeyboardIntent(.insertSuperscript)
        plot.receiveKeyboardIntent(.insertSymbol("x"))

        try await until {
            plot.authoringStatus == "Preview ready"
                || plot.authoringStatus == "Preview could not be plotted"
                || plot.authoringStatus == "Formula cannot be plotted"
        }
        #expect(plot.host.currentEditingFormula.content == [
            .superscript(base: [.symbol("x")], script: [.symbol("x")])
        ])
        guard let preview = plot.workspaceDraftCurve else {
            Issue.record("x^x should retain its finite-domain workspace preview: status=\(plot.authoringStatus), candidate=\(plot.host.candidateStatus)")
            await workspace.cancelSamplingForHostDeparture()
            return
        }
        let projectedPointCount = preview.paths.reduce(into: 0) { count, path in
            switch path {
            case .empty: break
            case .isolatedPoint: count += 1
            case .polyline(let points): count += points.count
            }
        }
        #expect(projectedPointCount > 0)
        #expect(plot.commitWorkspaceDraft())
        try await until { !plot.isEditingWorkspaceFormula && plot.host.functionDefinitionBasis?.revision.rawValue == initialRevision + 1 }
        #expect(plot.committedNotation(for: .explicitFunction)?.content == [
            .superscript(base: [.symbol("x")], script: [.symbol("x")])
        ])
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func invalidDraftPreventsSwitchAndCancellationCannotPublishLatePreview() async throws {
        let workspace = try PlaneWorkspaceModel()
        let original = workspace.selectedPlot
        let basis = try #require(original.host.functionDefinitionBasis)
        let notation = original.committedNotation(for: .explicitFunction)
        workspace.selectMode(.polar)
        let polar = workspace.selectedPlot
        polar.cancelWorkspaceDraft()
        workspace.select(original.workspaceObjectID)
        original.replaceWithX()
        original.replaceWithEmptyFraction()
        workspace.select(polar.workspaceObjectID)
        #expect(workspace.selectedID == original.workspaceObjectID)
        #expect(original.isEditingWorkspaceFormula)
        #expect(original.workspaceDraftCurve == nil)
        #expect(original.host.functionDefinitionBasis == basis)

        original.replaceWithX()
        original.cancelWorkspaceDraft()
        workspace.select(polar.workspaceObjectID)
        #expect(workspace.selectedID == polar.workspaceObjectID)
        await workspace.cancelSamplingForHostDeparture()
        #expect(original.host.functionDefinitionBasis == basis)
        #expect(original.host.currentEditingFormula == notation)
        #expect(original.workspaceDraftCurve == nil)
    }

    @Test func switchingQueuesOneCommitAndVisibilityUsesTheSameCurveIdentity() async throws {
        let workspace = try PlaneWorkspaceModel()
        let explicit = workspace.selectedPlot
        workspace.selectMode(.parametric)
        let parameter = workspace.selectedPlot
        parameter.cancelWorkspaceDraft()
        let original = try #require(explicit.host.functionDefinitionBasis)
        workspace.select(explicit.workspaceObjectID)
        explicit.replaceWithX()
        workspace.select(parameter.workspaceObjectID)
        try await until { workspace.selectedID == parameter.workspaceObjectID }
        #expect(explicit.host.functionDefinitionBasis?.revision.rawValue == original.revision.rawValue + 1)
        #expect(parameter.curveAuthoringMode == .parametric)
        #expect(parameter.workspaceComponents == [.parametricX, .parametricY])
        workspace.resize(to: try CanvasSize(width: 1200, height: 720))
        let viewport = parameter.viewConfiguration.viewport
        #expect(explicit.viewConfiguration == parameter.viewConfiguration)
        let xUnits = (viewport.xRange.upperBound - viewport.xRange.lowerBound) / viewport.size.width
        let yUnits = (viewport.yRange.upperBound - viewport.yRange.lowerBound) / viewport.size.height
        #expect(abs(xUnits - yUnits) < 1e-12)
        parameter.updateParameterRangeDraft(upper: "π")
        parameter.applyParameterRange()
        try await until {
            parameter.activeSamplingTicket?.request.domain.upperBound == .pi
                && workspace.layers.contains { $0.id == parameter.workspaceObjectID }
        }
        workspace.toggleVisibility(parameter.workspaceObjectID)
        #expect(!workspace.layers.contains { $0.id == parameter.workspaceObjectID })
        workspace.toggleVisibility(parameter.workspaceObjectID)
        #expect(workspace.layers.contains {
            $0.id == parameter.workspaceObjectID && $0.curve.sourceBasis?.sourceIdentity == parameter.workspaceObjectID
        })
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func samplingInspectionMarkersAreRejectedAfterViewportChange() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        try await until { !workspace.layers.isEmpty }
        let ticket = try #require(plot.activeSamplingTicket)
        let viewBasis = try #require(ticket.viewConfigurationBasis)
        let markerSet = PlaneSamplingInspectionMarkerSet(
            functionDefinitionBasis: ticket.functionDefinitionBasis,
            samplingGenerationIdentity: ticket.generationIdentity,
            viewConfigurationBasis: viewBasis,
            markers: [PlaneSamplingInspectionMarker(label: "test issue", location: .point(parameter: 0))]
        )

        #expect(workspace.acceptSamplingInspectionMarkers(markerSet))
        #expect(workspace.currentSamplingInspectionMarkerSet == markerSet)

        workspace.resize(to: try CanvasSize(width: 1_920, height: 1_440))
        #expect(!workspace.acceptSamplingInspectionMarkers(markerSet))
        #expect(workspace.currentSamplingInspectionMarkerSet == nil)

        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func samplingInspectionMarkersAreRejectedAfterCurveSelectionChanges() async throws {
        let workspace = try PlaneWorkspaceModel()
        let originalID = workspace.selectedID
        try await until { !workspace.layers.isEmpty }
        let ticket = try #require(workspace.selectedPlot.activeSamplingTicket)
        let viewBasis = try #require(ticket.viewConfigurationBasis)
        let markerSet = PlaneSamplingInspectionMarkerSet(
            functionDefinitionBasis: ticket.functionDefinitionBasis,
            samplingGenerationIdentity: ticket.generationIdentity,
            viewConfigurationBasis: viewBasis,
            markers: [PlaneSamplingInspectionMarker(label: "test issue", location: .point(parameter: 0))]
        )

        #expect(workspace.acceptSamplingInspectionMarkers(markerSet))
        workspace.selectMode(.parametric)
        try await until { workspace.selectedID != originalID }

        #expect(!workspace.acceptSamplingInspectionMarkers(markerSet))
        #expect(workspace.currentSamplingInspectionMarkerSet == nil)

        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func sliderDrivesDynamicFunctionSamplingAndArchiveRoundTrip() async throws {
        let workspace = try PlaneWorkspaceModel()
        let sliderID = try #require(workspace.addSlider(name: "a", value: 1.0, lowerBound: -5.0, upperBound: 5.0))
        #expect(workspace.sliders.count == 1)
        #expect(workspace.sliders[0].name == "a")

        let plot = workspace.selectedPlot
        workspace.select(plot.workspaceObjectID)
        plot.replaceWithX()
        plot.receiveKeyboardIntent(.insertOperator(.multiply))
        plot.receiveKeyboardIntent(.insertSymbol("a"))
        try await until { plot.workspaceDraftCurve != nil }
        #expect(plot.commitWorkspaceDraft())

        try await until {
            if case .acceptedCurrentResult = workspace.selectedPlot.samplingState { return true }
            return false
        }
        guard case .acceptedCurrentResult(_, let firstResult) = workspace.selectedPlot.samplingState else {
            Issue.record("Expected acceptedCurrentResult for a*x with a=1")
            return
        }
        let firstMaxY = firstResult.candidateSegments
            .flatMap(\.samples)
            .map(\.y)
            .max() ?? 0

        workspace.setSliderValue(3.0, for: sliderID)
        try await until {
            if case .acceptedCurrentResult(_, let updated) = workspace.selectedPlot.samplingState {
                let updatedMaxY = updated.candidateSegments.flatMap(\.samples).map(\.y).max() ?? 0
                return updatedMaxY > firstMaxY * 2.0
            }
            return false
        }

        let archive = try workspace.makeArchive()
        #expect(archive.sliders?.count == 1)
        #expect(archive.sliders?.first?.name == "a")
        #expect(archive.sliders?.first?.value == 3.0)

        let restored = try PlaneWorkspaceModel()
        try await restored.restoreArchive(archive)
        #expect(restored.sliders.count == 1)
        #expect(restored.sliders.first?.name == "a")
        #expect(restored.sliders.first?.value == 3.0)

        await workspace.cancelSamplingForHostDeparture()
        await restored.cancelSamplingForHostDeparture()
    }

    @Test func sliderPlaybackUpdatesCurveFramesInRealTime() async throws {
        let workspace = try PlaneWorkspaceModel()
        let sliderID = try #require(workspace.addSlider(name: "a", value: -1.36, lowerBound: -10.0, upperBound: 10.0))

        let plot = workspace.selectedPlot
        workspace.select(plot.workspaceObjectID)
        plot.replaceWithX()
        plot.receiveKeyboardIntent(.insertOperator(.multiply))
        plot.receiveKeyboardIntent(.insertSymbol("a"))
        try await until { plot.workspaceDraftCurve != nil }
        #expect(plot.commitWorkspaceDraft())

        try await until {
            switch plot.samplingState {
            case .acceptedCurrentResult, .acceptedCurrentPartialResult: true
            default: false
            }
        }
        let initialFrameID = plot.frame.identity

        workspace.toggleSliderPlayback(sliderID)
        try await Task.sleep(for: .milliseconds(350))
        let midFrameID = plot.frame.identity
        let midValue = workspace.sliders.first?.value ?? 0
        workspace.toggleSliderPlayback(sliderID)

        #expect(midValue != -1.36)
        #expect(midFrameID != initialFrameID)

        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func sliderPlaybackWithRationalSingularityUpdatesInRealTime() async throws {
        let workspace = try PlaneWorkspaceModel()
        let sliderID = try #require(workspace.addSlider(name: "a", value: -1.36, lowerBound: -10.0, upperBound: 10.0))
        let plot = workspace.selectedPlot
        workspace.select(plot.workspaceObjectID)
        plot.beginWorkspaceDraft()
        plot.receiveKeyboardIntent(.insertSymbol("a"))
        plot.receiveKeyboardIntent(.insertSuperscript)
        plot.receiveKeyboardIntent(.insertNumber("2"))
        plot.receiveKeyboardIntent(.navigate(.right))
        plot.receiveKeyboardIntent(.insertOperator(.add))
        plot.receiveKeyboardIntent(.insertSymbol("a"))
        plot.receiveKeyboardIntent(.insertOperator(.divide))
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        try await Task.sleep(for: .milliseconds(200))
        print("RATIONAL_SLIDER_DEBUG status=\(plot.authoringStatus) draft=\(plot.workspaceDraftCurve != nil) content=\(plot.host.currentEditingFormula.content)")
        try await until { plot.workspaceDraftCurve != nil }
        #expect(plot.commitWorkspaceDraft())
        try await until {
            switch plot.samplingState {
            case .acceptedCurrentResult, .acceptedCurrentPartialResult: true
            default: false
            }
        }

        var distinctFrameIDs = Set<PlanePlotFrameIdentity>([plot.frame.identity])
        workspace.toggleSliderPlayback(sliderID)
        for _ in 0..<25 {
            try await Task.sleep(for: .milliseconds(30))
            distinctFrameIDs.insert(plot.frame.identity)
        }
        workspace.toggleSliderPlayback(sliderID)
        print("SLIDER_PLAYBACK_RATIONAL distinctFrames=\(distinctFrameIDs.count) value=\(workspace.sliders.first?.value ?? 0)")
        #expect(distinctFrameIDs.count >= 4)

        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func addingSliderWhileEditingFormulaStillCommitsOnEnter() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        workspace.select(plot.workspaceObjectID)
        plot.beginWorkspaceDraft()
        _ = workspace.addSlider(name: "a", value: 2.0, lowerBound: -10.0, upperBound: 10.0)
        plot.receiveKeyboardIntent(.insertSymbol("a"))
        plot.receiveKeyboardIntent(.insertOperator(.multiply))
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        try await until { plot.workspaceDraftCurve != nil }
        #expect(plot.commitWorkspaceDraft(queueIfSampling: true))
        #expect(!plot.isEditingWorkspaceFormula)
        #expect(plot.host.functionDefinitionBasis != nil)
        await workspace.cancelSamplingForHostDeparture()
    }

    private func until(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(condition())
    }
}
