@testable import PlaneFeatureApple
import AppKit
import PlaneFeature
import CanvasCore
import Formula
import FormulaUI
import Foundation
import MathKeyboard
import MathSemantics
import Testing

@MainActor
private final class PlaneHostActivityRecorder {
    var values: [PlaneHostResourceActivity] = []
}

@Suite("Product plot frame freshness")
struct PlanePlotFrameFreshnessTests {
    @MainActor
    @Test func typedNumberRunUpdatesAuthoringStatusWithoutChangingFormula() throws {
        let model = try PlaneRealtimePlotModel()
        let originalFormula = model.host.currentEditingFormula

        model.send(.typedGrapheme("1"))

        #expect(model.authoringStatus == "Typing: 1")
        #expect(model.host.activeTypedRunText == "1")
        #expect(model.host.currentEditingFormula == originalFormula)
    }

    @MainActor
    @Test func virtualKeypadDigitsCommitImmediatelyOntoFormula() throws {
        let model = try PlaneRealtimePlotModel(workspaceID: UUID(), resourceActivityObserver: nil)
        model.beginWorkspaceDraft()

        model.receiveKeyboardIntent(.insertNumber("2"))
        #expect(model.host.activeTypedRunText == nil)
        #expect(model.host.currentEditingFormula.content == [.number("2")])

        model.receiveKeyboardIntent(.insertNumber("5"))
        #expect(model.host.activeTypedRunText == nil)
        #expect(model.host.currentEditingFormula.content == [.number("25")])
    }

    @MainActor
    @Test func workspaceFormulaPhysicalDigitsCommitWhenNextLetterArrives() throws {
        let model = try PlaneRealtimePlotModel(workspaceID: UUID(), resourceActivityObserver: nil)
        model.beginWorkspaceDraft()
        let digitEvent = try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: false,
            keyCode: 22
        ))
        let letterEvent = try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: "x",
            charactersIgnoringModifiers: "x",
            isARepeat: false,
            keyCode: 7
        ))

        #expect(model.handleWorkspaceFormulaKey(digitEvent))
        #expect(!model.host.hasActiveTypedRun)
        #expect(model.host.currentEditingFormula.content == [.number("6")])
        #expect(model.handleWorkspaceFormulaKey(letterEvent))
        #expect(model.host.currentEditingFormula.content.suffix(2) == [.number("6"), .symbol("x")])
    }

    @MainActor
    @Test func externalKeyboardAndNumpadKeysMapConsistentlyToFormulaStructures() throws {
        let model = try PlaneRealtimePlotModel(workspaceID: UUID(), resourceActivityObserver: nil)
        model.beginWorkspaceDraft()

        func press(_ chars: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: 0,
                context: nil,
                characters: chars,
                charactersIgnoringModifiers: chars,
                isARepeat: false,
                keyCode: keyCode
            ))
        }

        // Numpad "2", ".", "5" should commit immediately into one number node without waiting for Enter.
        #expect(model.handleWorkspaceFormulaKey(try press("", keyCode: 84)))
        #expect(model.handleWorkspaceFormulaKey(try press("", keyCode: 65)))
        #expect(model.handleWorkspaceFormulaKey(try press("", keyCode: 87)))
        #expect(model.host.currentEditingFormula.content == [.number("2.5")])

        // Numpad "+", letter "x", "=" should wrap "2.5 + x" into lhs and move caret to rhs.
        #expect(model.handleWorkspaceFormulaKey(try press("", keyCode: 69)))
        #expect(model.handleWorkspaceFormulaKey(try press("x", keyCode: 7)))
        #expect(model.handleWorkspaceFormulaKey(try press("=", keyCode: 24)))
        #expect(model.host.currentEditingFormula.content == [
            .condition(.comparison(.equal, lhs: [.number("2.5"), .typedOperation(.add), .symbol("x")], rhs: [])),
        ])
        if case .caret(let caret) = model.host.selection {
            #expect(caret.address.path == [.item(0), .conditionRight])
        } else {
            Issue.record("Expected caret to move into conditionRight after '='")
        }
    }

    @MainActor
    @Test func parameterRangeMathInputUpdatesDomainAndPreservesTicketOnError() async throws {
        let model = try PlaneRealtimePlotModel()
        let initialTicket = model.activeSamplingTicket
        model.selectCurveAuthoringMode(.parametric)
        #expect(model.parameterRangeUpperText == "2π")

        model.updateParameterRangeDraft(lower: "0", upper: "π/2")
        model.applyParameterRange()
        let rangedTicket = try await waitForNewTicket(model, after: initialTicket?.generationIdentity) { ticket in
            ticket.request.domain.lowerBound == 0 && abs(ticket.request.domain.upperBound - Double.pi / 2) < 1e-12
        }
        #expect(model.parameterRangeLowerText == "0")
        #expect(model.parameterRangeUpperText == "π/2")
        #expect(model.parameterRangeError == nil)

        model.updateParameterRangeDraft(lower: "π", upper: "0")
        model.applyParameterRange()
        #expect(model.authoringStatus == "Enter finite bounds with lower < upper")
        #expect(model.parameterRangeError == "Enter finite bounds with lower < upper")
        #expect(model.activeSamplingTicket == rangedTicket)
    }

    @MainActor
    @Test func parametricComponentSwitchPreservesRangeDraftAndError() async throws {
        let model = try PlaneRealtimePlotModel()
        await waitForCurrent(model)
        model.selectCurveAuthoringMode(.parametric)
        _ = try await waitForNewTicket(model, after: nil) { ticket in
            if case .parametric = ticket.request.definition { return true }
            return false
        }
        await waitForCurrent(model)

        model.updateParameterRangeDraft(lower: "0", upper: "π/2")
        model.selectCurveAuthoringComponent(.parametricY)
        #expect(model.parameterRangeLowerText == "0")
        #expect(model.parameterRangeUpperText == "π/2")
        #expect(model.parameterRangeError == nil)

        model.updateParameterRangeDraft(lower: "4", upper: "1")
        model.applyParameterRange()
        let rangeError = try #require(model.parameterRangeError)
        #expect(model.parameterRangeLowerText == "4")
        #expect(model.parameterRangeUpperText == "1")
        model.selectCurveAuthoringComponent(.parametricX)
        #expect(model.parameterRangeLowerText == "4")
        #expect(model.parameterRangeUpperText == "1")
        #expect(model.parameterRangeError == rangeError)

        model.selectCurveAuthoringMode(.polar)
        #expect(model.parameterRangeUpperText == "2π")
        #expect(model.parameterRangeError == nil)
        model.selectCurveAuthoringMode(.parametric)
        #expect(model.parameterRangeUpperText == "2π")
        #expect(model.parameterRangeError == nil)
    }

    @MainActor
    @Test func formulaPreviewPointerTransformMatchesRenderedFormulaGeometry() throws {
        let recorder = PlaneHostActivityRecorder()
        let model = try PlaneRealtimePlotModel(
            resourceActivityObserver: { recorder.values.append($0) }
        )
        let formula = model.host.currentEditingFormula
        let plan = try #require(model.frame.formula?.plan)
        let viewSize = CGSize(width: 760, height: max(72, plan.bounds.size.height + 36))
        let transform = try #require(FormulaPreviewCoordinateTransform(planBounds: plan.bounds, viewSize: viewSize))
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        let startRect = try #require(plan.caretStops.first { $0.position == start }?.caretBounds)
        let endRect = try #require(plan.caretStops.first { $0.position == end }?.caretBounds)
        let startPoint = transform.viewPoint(from: LayoutPoint(x: startRect.midX, y: startRect.midY))
        let endPoint = transform.viewPoint(from: LayoutPoint(x: endRect.midX, y: endRect.midY))

        let roundTripStart = try #require(transform.layoutPoint(from: startPoint))
        #expect(abs(roundTripStart.x - startRect.midX) < 0.001)
        #expect(abs(roundTripStart.y - startRect.midY) < 0.001)

        model.updateFormulaSelection(at: CanvasPoint(x: startPoint.x, y: startPoint.y), in: viewSize, extending: false)
        guard case .caret(let clickedAnchor) = model.host.selection else {
            Issue.record("A formula click should place a structural caret")
            return
        }
        model.updateFormulaSelection(at: CanvasPoint(x: endPoint.x, y: endPoint.y), in: viewSize, extending: true)

        guard case .range(let selection) = model.host.selection else {
            Issue.record("Dragging across the rendered Formula should install a structural selection")
            return
        }
        #expect(selection.anchor == clickedAnchor)
        #expect(model.frame.formula?.plan.formulaBasis == formula.basis)
        #expect(!model.frame.formulaSelectionRects.isEmpty)
        #expect(model.frame.formulaSelectionRects.allSatisfy { $0.minX >= plan.bounds.minX && $0.maxX <= plan.bounds.maxX })
        #expect(recorder.values.contains(.authoringInput))
    }

    @MainActor
    @Test func hostDepartureCancelsActiveSamplingAndClosesItsActivitySignal() async throws {
        let recorder = PlaneHostActivityRecorder()
        let model = try PlaneRealtimePlotModel(
            resourceActivityObserver: { recorder.values.append($0) }
        )
        await waitForCurrent(model)
        let viewport = model.viewConfiguration.viewport
        let resized = try CanvasSize(width: viewport.size.width + 24, height: viewport.size.height + 12)
        model.resizeViewport(to: resized)
        #expect(model.graphStatus == "sampling" || model.graphStatus == "samplingWithFallback")

        await model.cancelSamplingForHostDeparture()

        #expect(model.activeSamplingTicket == nil)
        #expect(recorder.values.last == .sampling(isActive: false))
        try await Task.sleep(for: .milliseconds(20))
        #expect(model.activeSamplingTicket == nil,
                "A superseded sampling completion must not restore an active ticket after host departure.")
    }

    @MainActor
    @Test func formulaSelectionDragReportsForegroundActivityToTheHost() throws {
        let recorder = PlaneHostActivityRecorder()
        let view = PlotNSView()
        view.showsFormula = true
        view.didChangeResourceActivity = { recorder.values.append($0) }
        let down = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
        ))
        let drag = try #require(NSEvent.mouseEvent(
            with: .leftMouseDragged, location: NSPoint(x: 12, y: 8), modifierFlags: [], timestamp: 0.1,
            windowNumber: 0, context: nil, eventNumber: 2, clickCount: 1, pressure: 1
        ))
        let up = try #require(NSEvent.mouseEvent(
            with: .leftMouseUp, location: NSPoint(x: 12, y: 8), modifierFlags: [], timestamp: 0.2,
            windowNumber: 0, context: nil, eventNumber: 3, clickCount: 1, pressure: 0
        ))

        view.mouseDown(with: down)
        view.mouseDragged(with: drag)
        view.mouseUp(with: up)

        #expect(recorder.values == [
            .formulaSelection(isActive: true),
            .formulaSelection(isActive: false),
        ])
    }

    @MainActor
    @Test func shiftArrowExtendsFormulaSelectionAndKeyboardTemplateWrapsIt() throws {
        let model = try PlaneRealtimePlotModel()
        let formula = model.host.currentEditingFormula
        let start = try formula.position(at: FormulaAddress(
            path: [.item(0), .superscriptContent], location: .sequenceGap(0)
        ))
        model.send(.selectionChange(.caret(start)))
        model.handleFormulaArrow(.right, extending: true)
        guard case .range = model.host.selection else {
            Issue.record("Shift+Right should create a Formula selection")
            return
        }
        #expect(!model.frame.formulaSelectionRects.isEmpty)

        // Route a production keyboard intent while the Shift-created selection is still active.
        model.receiveKeyboardIntent(.insertFraction)
        #expect(model.host.currentEditingFormula != formula)
        guard case .superscript(_, let script) = model.host.currentEditingFormula.content[0] else {
            Issue.record("The selected exponent must remain nested in its original power structure")
            return
        }
        #expect(script == [.fraction(numerator: [.number("2")], denominator: [])])
        guard case .caret(let caret) = model.host.selection else {
            Issue.record("Wrapping should move the caret into the expected fraction branch")
            return
        }
        #expect(caret.address.path.contains(.denominator))

        model.receiveKeyboardIntent(.undo)
        #expect(model.host.currentEditingFormula == formula)
        #expect(model.frame.formula?.plan.formulaBasis == formula.basis)
        if case .caret(let restoredCaret) = model.host.selection {
            #expect(restoredCaret.basis == formula.basis)
            #expect(model.frame.formulaCaretRect != nil)
        }
        model.receiveKeyboardIntent(.redo)
        #expect(model.host.currentEditingFormula.content[0] == .superscript(
            base: [.symbol("x")],
            script: [.fraction(numerator: [.number("2")], denominator: [])]
        ))
        #expect(model.frame.formulaSelectionRects.isEmpty)
    }

    @MainActor
    @Test func shiftArrowSelectionCanBeDeletedAndHistoryKeepsFormulaPositionsCurrent() throws {
        let model = try PlaneRealtimePlotModel()
        let formula = model.host.currentEditingFormula
        let start = try formula.position(at: FormulaAddress(
            path: [.item(0), .superscriptContent], location: .sequenceGap(0)
        ))
        model.send(.selectionChange(.caret(start)))
        model.handleFormulaArrow(.right, extending: true)
        guard case .range = model.host.selection else {
            Issue.record("Shift+Right should select the exponent number")
            return
        }

        model.receiveKeyboardIntent(.deleteBackward)
        let deletedFormula = model.host.currentEditingFormula
        #expect(deletedFormula != formula)
        #expect(model.frame.formula?.plan.formulaBasis == deletedFormula.basis)
        #expect(model.frame.formulaSelectionRects.isEmpty)

        model.receiveKeyboardIntent(.undo)
        #expect(model.host.currentEditingFormula == formula)
        #expect(model.frame.formula?.plan.formulaBasis == formula.basis)
        model.receiveKeyboardIntent(.redo)
        #expect(model.host.currentEditingFormula == deletedFormula)
        #expect(model.frame.formula?.plan.formulaBasis == deletedFormula.basis)
    }

    @MainActor
    @Test func shiftVerticalArrowsExtendAcrossRelatedScriptBranches() throws {
        let model = try PlaneRealtimePlotModel()
        let formula = model.host.currentEditingFormula
        let baseCaret = try formula.position(at: FormulaAddress(
            path: [.item(0), .scriptBase], location: .sequenceGap(0)
        ))
        model.send(.selectionChange(.caret(baseCaret)))

        model.handleFormulaArrow(.up, extending: true)
        guard case .range(let selection) = model.host.selection else {
            Issue.record("Shift+Up should retain the base anchor while extending into the exponent")
            return
        }
        #expect(selection.anchor == baseCaret)
        #expect(Array(selection.focus.address.path.prefix(2)) == [.item(0), .superscriptContent])

        model.handleFormulaArrow(.down, extending: true)
        switch model.host.selection {
        case .range(let returnedSelection):
            #expect(returnedSelection.anchor == baseCaret)
            #expect(Array(returnedSelection.focus.address.path.prefix(2)) == [.item(0), .scriptBase])
            #expect(!model.frame.formulaSelectionRects.isEmpty)
        case .caret(let collapsed):
            #expect(collapsed.address.path.contains(.scriptBase))
            #expect(model.frame.formulaSelectionRects.isEmpty)
            #expect(model.frame.formulaCaretRect != nil)
        }
    }

    @MainActor
    @Test func axesGridTracksViewportBasisEvenWithoutACompletedCurve() throws {
        let model = try PlaneRealtimePlotModel()
        let initialBasis = model.frame.axesGrid.sourceBasis
        #expect(initialBasis.revision == model.viewConfiguration.basis.revision)
        #expect(model.frame.axesGrid.viewport == model.viewConfiguration.viewport)
        model.panViewport(byScreenDelta: CanvasPoint(x: 12, y: 7))
        #expect(model.frame.axesGrid.sourceBasis.revision == model.viewConfiguration.basis.revision)
        #expect(model.frame.axesGrid.sourceBasis.viewIdentity == model.viewConfiguration.basis.viewIdentity.rawValue)
        #expect(model.frame.axesGrid.viewport == model.viewConfiguration.viewport)
        #expect(model.frame.axesGrid.sourceBasis.revision > initialBasis.revision)
    }

    @MainActor
    @Test func initialViewportResizeBeforeFirstAcceptanceStillSamplesCurrentDefinition() async throws {
        let model = try PlaneRealtimePlotModel()
        let initialSize = model.viewConfiguration.viewport.size

        // Match the first real view-size callback: it can supersede the constructor's request
        // before that request has installed a definition in the sampling coordinator.
        model.resizeViewport(to: try CanvasSize(width: initialSize.width + 40, height: initialSize.height + 20))
        markLatestFormulaFrame(model)
        await waitForCurrent(model)

        #expect(model.frame.curve.status == .current)
        #expect(model.activeSamplingTicket?.viewConfigurationBasis == model.viewConfiguration.basis)
        #expect(model.frame.curve.sourceBasis?.sourceIdentity == model.host.functionIdentity.rawValue)
        // The coordinator can return an already current state before the settled
        // continuation publishes timing. Wait for that separate observable event.
        for _ in 0..<100 where model.timingSummary.contains("sampling —") {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!model.timingSummary.contains("sampling —"))
    }

    @MainActor
    @Test func mathKeyboardIntentsEditFormulaAndPreserveLastAcceptedGraphWhenIncomplete() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        let initialDefinition = try #require(model.host.functionDefinitionBasis)

        model.receiveKeyboardIntent(.insertOperator(.add))
        model.receiveKeyboardIntent(.insertNumber("1"))
        #expect(model.host.currentEditingFormula.content == [
            .superscript(base: [.symbol("x")], script: [.number("2")]),
            .typedOperation(.add), .number("1")
        ])
        let updatedDefinition = try #require(model.host.functionDefinitionBasis)
        #expect(updatedDefinition.revision > initialDefinition.revision)
        markLatestFormulaFrame(model)
        await waitForCurrent(model)

        let graphBeforeIncomplete = model.frame.curve
        #expect(!model.graphShowsRetainedDefinition)
        model.receiveKeyboardIntent(.insertFraction)
        #expect(model.graphShowsRetainedDefinition)
        #expect(model.host.functionDefinitionBasis == updatedDefinition)
        #expect(model.frame.curve.sourceBasis == graphBeforeIncomplete.sourceBasis)
        #expect(model.frame.curve.paths == graphBeforeIncomplete.paths)
        #expect(model.host.currentEditingFormula.content.last == .fraction(numerator: [.number("1")], denominator: []))
    }

    @MainActor
    @Test func keypadDigitsComposeOneMultiDigitExponentBeforeConfirmation() async throws {
        let model = try PlaneRealtimePlotModel()
        await waitForCurrent(model)
        model.replaceWithX()
        #expect(model.host.currentEditingFormula.content == [.symbol("x")])

        model.receiveKeyboardIntent(.insertSuperscript)
        model.receiveKeyboardIntent(.insertNumber("2"))
        model.receiveKeyboardIntent(.insertNumber("0"))
        model.receiveKeyboardIntent(.confirm)

        #expect(model.host.currentEditingFormula.content == [
            .superscript(base: [.symbol("x")], script: [.number("20")])
        ])
        #expect(model.host.candidateStatus == .accepted)
        #expect(model.host.acceptedFunctionDefinition?.output == .binary(
            .power,
            .symbol(model.host.parameter.symbol),
            .number(try ExactNumber(decimalLexeme: "20"))
        ))
    }

    @MainActor
    @Test func selectedFormulaWrappingIsOneHostUndoRedoTransaction() throws {
        let model = try PlaneRealtimePlotModel()
        var host = model.host
        let original = host.currentEditingFormula
        let start = try original.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try original.position(at: FormulaAddress(location: .sequenceGap(original.content.count)))
        _ = try host.handle(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))

        guard case .proposal(let proposal, _) = try host.handle(.explicitVirtualKey(.fractionTemplate)) else {
            Issue.record("FormulaUI must produce a host-owned proposal for the selected range")
            return
        }
        guard case .applied = host.applyEditingProposal(proposal) else {
            Issue.record("The host must accept the selected-range wrap as one edit")
            return
        }
        #expect(host.currentEditingFormula.content == [
            .fraction(numerator: original.content, denominator: []),
        ])

        let didUndo = host.undoEditing()
        #expect(didUndo)
        #expect(host.currentEditingFormula == original)

        let didRedo = host.redoEditing()
        #expect(didRedo)
        #expect(host.currentEditingFormula.content == [
            .fraction(numerator: original.content, denominator: []),
        ])
    }

    @MainActor
    @Test func keyboardDivisionBuildsAndSamplesXSquaredOverTwo() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        model.toggleSlowEvaluator()
        await waitForCurrent(model)
        let originalBasis = try #require(model.host.functionDefinitionBasis)

        model.receiveKeyboardIntent(.insertOperator(.divide))
        #expect(model.host.functionDefinitionBasis == originalBasis)
        #expect(model.frame.curve.status == .current)
        model.receiveKeyboardIntent(.insertNumber("2"))

        let formula = model.host.currentEditingFormula
        #expect(formula.content == [
            .fraction(
                numerator: [.superscript(base: [.symbol("x")], script: [.number("2")])],
                denominator: [.number("2")]
            )
        ])
        let definitionBasis = try #require(model.host.functionDefinitionBasis)
        let input = try #require(model.host.downstreamInput)
        let ticket = try await waitForSamplingTicket(
            sourceIdentity: definitionBasis.identity.rawValue,
            sourceRevision: definitionBasis.revision.rawValue,
            expression: input.output,
            model: model
        )
        #expect(definitionBasis.revision > originalBasis.revision)
        #expect(ticket.functionDefinitionBasis == definitionBasis)
        #expect(ticket.request.expression == input.output)
        markLatestFormulaFrame(model)
        await waitForCurrentRequest(ticket.generationIdentity, model: model)
        #expect(model.frame.curve.status == .current)
        #expect(model.frame.curve.sourceBasis?.requestIdentity == ticket.generationIdentity)
        #expect(model.frame.curve.paths.count == 1)
    }

    @MainActor
    @Test func casesKeyboardIntentCreatesRenderedEditablePiecewiseFrame() throws {
        let model = try PlaneRealtimePlotModel()
        let initialFormulaBasis = model.formulaBasis
        let initialDefinitionBasis = model.host.functionDefinitionBasis

        let casesKey = try #require(MathKeyboardKeyCatalog.functionLayer.first { $0.id == "cases" })
        let casesIntent = try #require(MathKeyboardKeyCatalog.intent(for: casesKey, in: MathKeyboardState()))
        model.receiveKeyboardIntent(casesIntent)

        let formula = model.host.currentEditingFormula
        #expect(formula.basis != initialFormulaBasis)
        #expect(model.formulaBasis == formula.basis)
        guard case .template(let template) = formula.content.last else {
            Issue.record("The product keyboard route must append a Formula template")
            return
        }
        #expect(template.kind == .piecewise(caseCount: 2))
        #expect(template.branches.count == 4)
        #expect(template.branches.allSatisfy { $0.content == [.incomplete] })
        let plan = try #require(model.frame.formula?.plan)
        #expect(plan.formulaBasis == formula.basis)
        #expect(plan.fragments.contains { $0.kind == .groupDelimiter })
        #expect(plan.fragments.filter { $0.kind == .incomplete }.count == 4)
        #expect(model.host.functionDefinitionBasis == initialDefinitionBasis)
        guard case .caret(let caret) = model.host.selection else {
            Issue.record("A new cases template must leave an editable caret in its first value branch")
            return
        }
        #expect(caret.address.path.contains(.templateBranch(.caseValue(0))))
    }

    @MainActor
    @Test func casesKeyboardEditsValuesAndConditionsWithStructuralNavigationAndHostHistory() throws {
        let model = try PlaneRealtimePlotModel()
        let casesKey = try #require(MathKeyboardKeyCatalog.functionLayer.first { $0.id == "cases" })
        let casesIntent = try #require(MathKeyboardKeyCatalog.intent(for: casesKey, in: MathKeyboardState()))

        model.receiveKeyboardIntent(casesIntent)
        model.receiveKeyboardIntent(.insertNumber("1"))
        model.receiveKeyboardIntent(.navigate(.down))
        model.receiveKeyboardIntent(.insertNumber("2"))
        model.receiveKeyboardIntent(.navigate(.right))
        model.receiveKeyboardIntent(.insertSymbol("x"))
        model.receiveKeyboardIntent(.navigate(.up))
        model.receiveKeyboardIntent(.insertSymbol("x"))

        let edited = model.host.currentEditingFormula
        guard case .template(let template) = edited.content.last,
              template.kind == .piecewise(caseCount: 2) else {
            Issue.record("The cases keyboard sequence must retain its piecewise template")
            return
        }
        #expect(template.branches.first { $0.branch == .caseValue(0) }?.content == [.number("1")])
        #expect(template.branches.first { $0.branch == .caseCondition(0) }?.content == [.symbol("x")])
        #expect(template.branches.first { $0.branch == .caseValue(1) }?.content == [.number("2")])
        #expect(template.branches.first { $0.branch == .caseCondition(1) }?.content == [.symbol("x")])
        #expect(model.frame.formula?.plan.fragments.contains { $0.kind == .groupDelimiter } == true)

        model.receiveKeyboardIntent(.undo)
        guard case .template(let undoneTemplate) = model.host.currentEditingFormula.content.last else {
            Issue.record("Undo must retain the cases structure")
            return
        }
        #expect(undoneTemplate.branches.first { $0.branch == .caseCondition(0) }?.content == [.incomplete])
        #expect(undoneTemplate.branches.first { $0.branch == .caseCondition(1) }?.content == [.symbol("x")])

        model.receiveKeyboardIntent(.redo)
        #expect(model.host.currentEditingFormula == edited)
        #expect(model.frame.formula?.plan.fragments.filter { $0.kind == .incomplete }.isEmpty == true)
    }

    @MainActor
    @Test func deletingEmptyCasesTemplateAndUndoRedoRestoresWholeStructure() throws {
        let model = try PlaneRealtimePlotModel()
        let initial = model.host.currentEditingFormula
        let casesKey = try #require(MathKeyboardKeyCatalog.functionLayer.first { $0.id == "cases" })
        let casesIntent = try #require(MathKeyboardKeyCatalog.intent(for: casesKey, in: MathKeyboardState()))

        model.receiveKeyboardIntent(casesIntent)
        let withCases = model.host.currentEditingFormula
        #expect(withCases.content.count == initial.content.count + 1)
        model.receiveKeyboardIntent(.deleteBackward)
        #expect(model.host.currentEditingFormula.content == initial.content)

        model.receiveKeyboardIntent(.undo)
        guard case .template(let restored) = model.host.currentEditingFormula.content.last else {
            Issue.record("Undoing deletion must restore the whole empty cases template")
            return
        }
        #expect(restored.kind == .piecewise(caseCount: 2))
        #expect(restored.branches.count == 4)

        model.receiveKeyboardIntent(.redo)
        #expect(model.host.currentEditingFormula.content == initial.content)
    }

    @MainActor
    @Test func keyboardPresentationStateDoesNotEditFormulaAndUnsupportedOperationsKeepGraphAuthority() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        let formula = model.host.currentEditingFormula
        let definition = model.host.functionDefinitionBasis
        let ticket = model.activeSamplingTicket

        for intent in [
            MathKeyboardIntent.switchLayer(.alphabet),
            .switchAlphabet(.greek), .setShiftState(.oneShot),
            .setHandedness(.left), .beginHandwriting, .handwriting(.confirm), .confirm,
        ] {
            model.receiveKeyboardIntent(intent)
        }
        #expect(model.host.currentEditingFormula == formula)
        #expect(model.host.functionDefinitionBasis == definition)
        #expect(model.activeSamplingTicket == ticket)

        for intent in [
            MathKeyboardIntent.insertFunction(.tangent), .insertFunction(.naturalLog),
            .insertFunction(.logarithm), .insertFunction(.exponential), .insertGroup(.parentheses),
        ] {
            model.receiveKeyboardIntent(intent)
        }

        #expect(model.host.currentEditingFormula != formula)
        #expect(model.host.functionDefinitionBasis == definition)
        #expect(model.activeSamplingTicket == ticket)
        #expect(model.frame.curve.status == .current)
    }

    @MainActor
    @Test func keyboardUndoRedoRemainHostOwned() async throws {
        let model = try PlaneRealtimePlotModel()
        let original = model.host.currentEditingFormula
        let originalOutput = try #require(model.host.downstreamInput?.output)
        model.receiveKeyboardIntent(.insertOperator(.add))
        model.receiveKeyboardIntent(.insertNumber("1"))
        let edited = model.host.currentEditingFormula
        #expect(edited != original)

        model.receiveKeyboardIntent(.undo)
        #expect(model.host.currentEditingFormula.content.last == .typedOperation(.add))
        #expect(model.host.acceptedFunctionDefinition?.output == originalOutput)

        model.receiveKeyboardIntent(.redo)
        #expect(model.host.currentEditingFormula == edited)
        #expect(model.host.acceptedFunctionDefinition?.output != originalOutput)
    }

    @Test func lateRenderCompletionCannotReplaceNewerDesiredFrame() {
        var gate = PlanePlotFrameFreshness()
        let first = PlanePlotFrameIdentity(rawValue: 1)
        let second = PlanePlotFrameIdentity(rawValue: 2)
        gate.setDesired(first)
        let firstInstalled = gate.acceptRenderInput(first)
        #expect(firstInstalled)
        let firstAccepted = gate.markTransactionCompleted(first)
        #expect(firstAccepted)
        gate.setDesired(second)
        let secondInstalled = gate.acceptRenderInput(second)
        #expect(secondInstalled)
        let lateFirstAccepted = gate.markTransactionCompleted(first)
        #expect(!lateFirstAccepted)
        #expect(gate.lastTransactionCompleted == first)
        let secondAccepted = gate.markTransactionCompleted(second)
        #expect(secondAccepted)
        #expect(gate.lastTransactionCompleted == second)
    }

    @Test func oldFormulaFrameCannotReleasePendingGraphPresentation() {
        var formulaGate = FormulaFrameFreshness()
        let oldFrame = FormulaFrameIdentity(rawValue: 1)
        let newFrame = FormulaFrameIdentity(rawValue: 2)
        formulaGate.setDesired(oldFrame)
        let oldInputAccepted = formulaGate.acceptRenderInput(oldFrame)
        #expect(oldInputAccepted)
        formulaGate.setDesired(newFrame)
        let lateCompletionAccepted = formulaGate.markTransactionCompleted(oldFrame)
        #expect(!lateCompletionAccepted)
        #expect(formulaGate.transactionCompleted == nil)
        let newInputAccepted = formulaGate.acceptRenderInput(newFrame)
        #expect(newInputAccepted)
        let newCompletionAccepted = formulaGate.markTransactionCompleted(newFrame)
        #expect(newCompletionAccepted)
        #expect(formulaGate.transactionCompleted == newFrame)
    }

    @MainActor
    @Test func incompleteFormulaInstallsLayoutAndRetainsCurrentGraphDefinition() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        let originalDefinitionBasis = model.host.functionDefinitionBasis
        let originalCurveBasis = model.frame.curve.sourceBasis

        #expect(!model.graphShowsRetainedDefinition)
        model.appendDivision()
        #expect(model.graphShowsRetainedDefinition)
        let visibleFormulaBasis = model.host.currentEditingFormula.basis
        #expect(model.frame.formula?.plan.formulaBasis == visibleFormulaBasis)
        #expect(model.host.functionDefinitionBasis == originalDefinitionBasis)
        #expect(model.frame.curve.status == .current)
        #expect(model.graphShowsRetainedDefinition)

        #expect(model.frame.curve.sourceBasis == originalCurveBasis)

        let frame = model.frame.formulaFrameIdentity
        #expect(model.acceptFormulaRenderInput(frame))
        model.markFormulaFrameTransactionCompleted(frame)
        try await Task.sleep(nanoseconds: 80_000_000)
        #expect(model.host.functionDefinitionBasis == originalDefinitionBasis)
        #expect(model.frame.curve.status == .current)
        model.replaceWithX()
        #expect(!model.graphShowsRetainedDefinition)
    }

    @MainActor
    @Test func explicitDeleteClearsTheCanvasProjection() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        await model.deleteFunction()
        #expect(!model.graphShowsRetainedDefinition)
        #expect(model.frame.curve.status == .noGraph)
        #expect(model.frame.curve.paths.isEmpty)
        #expect(model.host.acceptedFunctionDefinition == nil)
    }

    @MainActor
    @Test func parametricFormulaInputsAndRangeChangesCreateFreshSamplingRequests() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)

        model.selectCurveAuthoringMode(.parametric)
        let firstParametricTicket = try await waitForNewTicket(model, after: nil) { ticket in
            if case .parametric = ticket.request.definition { return true }
            return false
        }
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        #expect(!model.graphShowsRetainedDefinition)
        #expect(model.activeAuthoringComponent == .parametricX)
        #expect(firstParametricTicket.request.definition.expressions.count == 2)
        #expect(firstParametricTicket.request.domain.lowerBound == 0)
        #expect(abs(firstParametricTicket.request.domain.upperBound - 2 * .pi) < 1e-12)

        model.selectCurveAuthoringComponent(.parametricY)
        let yInputTicket = try await waitForNewTicket(model, after: firstParametricTicket.generationIdentity) { ticket in
            if case .parametric = ticket.request.definition { return true }
            return false
        }
        markLatestFormulaFrame(model)
        await waitForCurrent(model)

        let yFormula = model.host.currentEditingFormula
        model.receiveKeyboardIntent(.insertOperator(.add))
        model.receiveKeyboardIntent(.insertNumber("1"))
        #expect(model.host.currentEditingFormula != yFormula)
        let editedTicket = try await waitForNewTicket(model, after: yInputTicket.generationIdentity) { ticket in
            guard case .parametric(_, let y) = ticket.request.definition,
                  let acceptedY = model.host.downstreamInput?.output else { return false }
            return y == acceptedY
        }
        #expect(editedTicket.functionDefinitionBasis.identity == firstParametricTicket.functionDefinitionBasis.identity)
        #expect(editedTicket.functionDefinitionBasis.revision > firstParametricTicket.functionDefinitionBasis.revision)
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        #expect(model.frame.curve.status == .current)
        if case .parametric(_, let y) = editedTicket.request.definition {
            #expect(y == model.host.downstreamInput?.output)
        } else {
            Issue.record("The accepted coordinate edits must produce a parametric Sampling request")
        }

        model.updateParameterRangeDraft(lower: "-1", upper: "1")
        model.applyParameterRange()
        let rangedTicket = try await waitForNewTicket(model, after: editedTicket.generationIdentity) { ticket in
            ticket.request.domain.lowerBound == -1 && ticket.request.domain.upperBound == 1
        }
        #expect(rangedTicket.functionDefinitionBasis == editedTicket.functionDefinitionBasis)
        await waitForCurrent(model)

        model.updateParameterRangeDraft(lower: "4", upper: "1")
        model.applyParameterRange()
        #expect(model.activeSamplingTicket == rangedTicket)
        #expect(model.authoringStatus == "Enter finite bounds with lower < upper")

        model.send(.explicitVirtualKey(.insertOperation("/")))
        #expect(model.activeSamplingTicket == rangedTicket)
        #expect(model.frame.curve.status == .current)
        #expect(model.authoringStatus.contains("accepted definition retained"))
    }

    @MainActor
    @Test func lateSamplingRequestCannotReplaceLatestParameterRangeTicket() async throws {
        let model = try PlaneRealtimePlotModel()
        await waitForCurrent(model)
        model.selectCurveAuthoringMode(.parametric)
        _ = try await waitForNewTicket(model, after: nil) { ticket in
            if case .parametric = ticket.request.definition { return true }
            return false
        }
        markLatestFormulaFrame(model)
        await waitForCurrent(model)

        let latestCanvasRange = try CanvasRange(lowerBound: 0, upperBound: 2)
        let gate = SamplingRequestAdoptionGate()
        model.samplingRequestLifecycleObserver = { event in
            switch event {
            case .coordinatorReturned(let generation, let ticket)
                where ticket.request.domain.lowerBound == 0 && ticket.request.domain.upperBound == 1:
                await gate.suspend(generation: generation)
            case .discarded(let generation):
                await gate.recordDiscarded(generation: generation)
            default:
                break
            }
        }

        model.updateParameterRangeDraft(lower: "0", upper: "1")
        model.applyParameterRange()
        let delayedGeneration = await gate.waitUntilSuspended()

        model.updateParameterRangeDraft(lower: "0", upper: "2")
        model.applyParameterRange()
        let latestTicket: PlaneFunctionSamplingTicket
        do {
            latestTicket = try await waitForNewTicket(model, after: nil) { ticket in
                ticket.request.domain.lowerBound == 0 && ticket.request.domain.upperBound == 2
            }
        } catch {
            await gate.resume(generation: delayedGeneration)
            throw error
        }
        await waitForCurrent(model)

        #expect(model.activeSamplingTicket == latestTicket)
        #expect(model.frame.curve.status == .current)
        #expect(model.frame.curve.sourceBasis?.samplingDomain == latestCanvasRange)

        await gate.resume(generation: delayedGeneration)
        await gate.waitUntilDiscarded(generation: delayedGeneration)

        #expect(model.activeSamplingTicket == latestTicket)
        #expect(model.frame.curve.status == .current)
        #expect(model.frame.curve.sourceBasis?.samplingDomain == latestCanvasRange)
    }

    @MainActor
    @Test func polarRadiusFormulaIsSampledAndEditsAdvanceCurveFreshness() async throws {
        let model = try PlaneRealtimePlotModel()
        model.selectCurveAuthoringMode(.polar)
        let circleTicket = try await waitForNewTicket(model, after: nil) { ticket in
            if case .polar = ticket.request.definition { return true }
            return false
        }
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        #expect(model.activeAuthoringComponent == .polarRadius)
        #expect(circleTicket.request.domain.lowerBound == 0)
        #expect(abs(circleTicket.request.domain.upperBound - 2 * .pi) < 1e-12)
        if case .polar(let radius) = circleTicket.request.definition {
            #expect(radius == model.host.downstreamInput?.output)
        } else {
            Issue.record("Polar authoring must produce a polar Sampling definition")
        }
        #expect(model.frame.curve.status == .current)
        #expect(!model.frame.curve.paths.isEmpty)

        let formula = model.host.currentEditingFormula
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        model.send(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))
        model.send(.typedGrapheme("2"))
        model.send(.boundary(.explicitCommit))
        let changedTicket = try await waitForNewTicket(model, after: circleTicket.generationIdentity) { ticket in
            guard case .polar(let radius) = ticket.request.definition,
                  let acceptedRadius = model.host.downstreamInput?.output else { return false }
            return radius == acceptedRadius
        }
        #expect(changedTicket.functionDefinitionBasis.identity == circleTicket.functionDefinitionBasis.identity)
        #expect(changedTicket.functionDefinitionBasis.revision > circleTicket.functionDefinitionBasis.revision)
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        if case .polar(let radius) = changedTicket.request.definition {
            #expect(radius == model.host.downstreamInput?.output)
        } else {
            Issue.record("Editing the polar radius must update the polar Sampling request")
        }
        #expect(model.frame.curve.status == .current)
        #expect(!model.frame.curve.paths.isEmpty)
    }

    @MainActor
    @Test func switchingCurveModesKeepsOriginCurvesVisibleAndRestoresExplicitViewport() async throws {
        let model = try PlaneRealtimePlotModel()
        let explicitYRange = model.viewConfiguration.visibleYRange

        model.selectCurveAuthoringMode(.polar)
        #expect(model.viewConfiguration.visibleYRange.lowerBound == -6)
        #expect(model.viewConfiguration.visibleYRange.upperBound == 4)
        _ = try await waitForNewTicket(model, after: nil) { ticket in
            if case .polar = ticket.request.definition { return true }
            return false
        }
        markLatestFormulaFrame(model)
        await waitForCurrent(model)

        model.selectCurveAuthoringMode(.explicit)
        #expect(model.viewConfiguration.visibleYRange == explicitYRange)
        let explicitTicket = try await waitForNewTicket(model, after: nil) { ticket in
            if case .explicit = ticket.request.definition { return true }
            return false
        }
        #expect(explicitTicket.request.viewport == model.activeSamplingTicket?.request.viewport)
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        #expect(model.frame.curve.status == .current)
    }

    @MainActor
    @Test func formulaUpdatesWhileSlowSamplingIsActiveAndLatestDefinitionWins() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        let oldBasis = model.host.functionDefinitionBasis
        model.toggleSlowEvaluator()
        await waitForStatus("samplingWithFallback", model: model)

        model.addOne()
        let editedFormulaBasis = model.host.currentEditingFormula.basis
        #expect(model.frame.formula?.plan.formulaBasis == editedFormulaBasis)
        let newBasis = model.host.functionDefinitionBasis
        #expect(oldBasis != nil && newBasis != nil && newBasis!.revision > oldBasis!.revision)

        let formulaFrame = model.frame.formulaFrameIdentity
        if case .samplingWithFallback(let target, let fallback) = model.frame.curve.status {
            #expect(target.sourceRevision > fallback.sourceRevision)
        } else {
            Issue.record("Accepted semantic input must immediately revoke the old curve's current label")
        }
        await waitForPendingGraph(model)
        #expect(model.hasPendingGraphPresentation)
        #expect(model.frame.curve.sourceBasis?.sourceRevision == oldBasis?.revision.rawValue)
        #expect(formulaFrame != model.formulaFrameFreshness.transactionCompleted)

        #expect(model.acceptFormulaRenderInput(formulaFrame))
        model.markFormulaFrameTransactionCompleted(formulaFrame)
        await waitForCurrent(model)
        #expect(!model.hasPendingGraphPresentation)
        if case .samplingWithFallback(let target, let fallback) = model.frame.curve.status {
            #expect(target.sourceRevision > fallback.sourceRevision)
        } else if case .current = model.frame.curve.status {
            // Fast sampling may publish in the same turn as the Formula milestone.
        } else {
            Issue.record("The graph should be fallback while resampling or current after acceptance")
        }
        await waitForCurrent(model)
        if case .current = model.frame.curve.status {
            #expect(model.frame.curve.sourceBasis?.sourceRevision == newBasis?.revision.rawValue)
        } else {
            Issue.record("The latest accepted FunctionDefinition should own the final curve presentation")
        }
    }

    @MainActor
    @Test func deleteDuringSlowSamplingKeepsNoGraphAfterLateCompletion() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        model.toggleSlowEvaluator()
        await waitForStatus("samplingWithFallback", model: model)
        await model.deleteFunction()
        #expect(model.frame.curve.status == .noGraph)
        try await Task.sleep(nanoseconds: 900_000_000)
        #expect(model.frame.curve.status == .noGraph)
        #expect(model.frame.curve.paths.isEmpty)
    }

    @MainActor
    @Test func samplingMayFinishBeforeFormulaFrameButWaitsAtPresentationBarrier() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)

        let originalDefinition = model.host.functionDefinitionBasis
        let originalCurveBasis = model.frame.curve.sourceBasis
        model.setSlowFormulaFrameEnabled(true)
        model.addOne()

        let newDefinition = model.host.functionDefinitionBasis
        #expect(originalDefinition != nil && newDefinition != nil && newDefinition!.revision > originalDefinition!.revision)
        let newFormulaFrame = model.frame.formulaFrameIdentity
        #expect(model.frame.formulaFrameCompletionDelayMilliseconds == 800)
        await waitForPendingGraph(model)

        #expect(model.hasPendingGraphPresentation)
        #expect(model.frame.curve.sourceBasis == originalCurveBasis)
        #expect(model.frame.curve.status != .current)
        #expect(model.formulaFrameFreshness.transactionCompleted != newFormulaFrame)

        #expect(model.acceptFormulaRenderInput(newFormulaFrame))
        model.markFormulaFrameTransactionCompleted(newFormulaFrame)
        #expect(!model.hasPendingGraphPresentation)
        #expect(model.frame.curve.status == .current)
        #expect(model.frame.curve.sourceBasis?.sourceRevision == newDefinition?.revision.rawValue)
    }

    @MainActor
    @Test func latestRapidFormulaDefinitionWinsAndDeleteClearsHeldGraph() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)

        let initialFrame = model.frame.formulaFrameIdentity
        model.setSlowFormulaFrameEnabled(true)
        model.addOne()
        let secondFormulaFrame = model.frame.formulaFrameIdentity
        model.addOne()
        let latestFormulaFrame = model.frame.formulaFrameIdentity
        #expect(initialFrame != secondFormulaFrame)
        #expect(secondFormulaFrame != latestFormulaFrame)
        #expect(!model.acceptFormulaRenderInput(secondFormulaFrame))

        let latestDefinition = model.host.functionDefinitionBasis
        await waitForPendingGraph(model)
        #expect(model.hasPendingGraphPresentation)
        #expect(model.host.functionDefinitionBasis == latestDefinition)
        model.markFormulaFrameTransactionCompleted(secondFormulaFrame)
        #expect(model.hasPendingGraphPresentation)
        #expect(model.frame.curve.sourceBasis?.sourceRevision != latestDefinition?.revision.rawValue)
        #expect(model.acceptFormulaRenderInput(latestFormulaFrame))
        model.markFormulaFrameTransactionCompleted(latestFormulaFrame)
        await waitForCurrent(model)
        #expect(model.frame.curve.sourceBasis?.sourceRevision == latestDefinition?.revision.rawValue)

        model.setSlowFormulaFrameEnabled(true)
        model.addOne()
        let heldFormulaFrame = model.frame.formulaFrameIdentity
        await waitForPendingGraph(model)
        #expect(model.hasPendingGraphPresentation)
        await model.deleteFunction()
        #expect(!model.hasPendingGraphPresentation)
        #expect(model.frame.curve.status == .noGraph)
        #expect(model.frame.curve.paths.isEmpty)
        #expect(model.acceptFormulaRenderInput(heldFormulaFrame))
        model.markFormulaFrameTransactionCompleted(heldFormulaFrame)
        #expect(model.frame.curve.status == .noGraph)
        #expect(model.frame.curve.paths.isEmpty)
    }

    @MainActor
    @Test func rapidXToXSquaredToPlusOneToPlusTwoEndsAtLatestCoherentPair() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        model.setSlowFormulaFrameEnabled(true)

        model.replaceWithX()
        let xDefinition = try #require(model.host.functionDefinitionBasis)
        #expect(model.host.currentEditingFormula.content == [.symbol("x")])

        try typeXSquared(model)
        let squaredDefinition = try #require(model.host.functionDefinitionBasis)
        #expect(squaredDefinition.revision > xDefinition.revision)

        model.addOne()
        let plusOneDefinition = try #require(model.host.functionDefinitionBasis)
        #expect(plusOneDefinition.revision > squaredDefinition.revision)

        try replaceTrailingNumber("1", with: "2", in: model)
        let latestDefinition = try #require(model.host.functionDefinitionBasis)
        let latestFrame = model.frame.formulaFrameIdentity
        #expect(latestDefinition.revision > plusOneDefinition.revision)
        #expect(model.host.currentEditingFormula.content == [
            .superscript(base: [.symbol("x")], script: [.number("2")]),
            .operation("+"),
            .number("2")
        ])

        await waitForPendingGraph(model)
        #expect(model.hasPendingGraphPresentation)
        #expect(model.frame.curve.status != .current)
        #expect(model.acceptFormulaRenderInput(latestFrame))
        model.markFormulaFrameTransactionCompleted(latestFrame)
        await waitForCurrent(model)
        #expect(!model.hasPendingGraphPresentation)
        #expect(model.frame.curve.sourceBasis?.sourceRevision == latestDefinition.revision.rawValue)
    }

    @MainActor
    @Test func panAndZoomReprojectImmediatelyAndResampleForTheCurrentViewportBasis() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        let originalFormulaBasis = model.formulaBasis
        let originalDefinitionBasis = model.host.functionDefinitionBasis
        let originalTicket = try #require(model.activeSamplingTicket)
        let oldPlaneFrame = model.frame.identity
        let originalFormulaFrame = model.frame.formulaFrameIdentity
        #expect(model.acceptRenderInput(oldPlaneFrame))
        model.markPlaneFrameTransactionCompleted(oldPlaneFrame)

        model.panViewport(byScreenDelta: CanvasPoint(x: 40, y: 25))
        let pannedPlaneFrame = model.frame.identity
        #expect(model.frame.curve.viewport == model.viewConfiguration.viewport)
        #expect(model.frame.axesGrid.viewport == model.viewConfiguration.viewport)
        #expect(model.frame.axesGrid.sourceBasis.revision == model.viewConfiguration.basis.revision)
        #expect(pannedPlaneFrame != oldPlaneFrame)
        #expect(model.acceptRenderInput(pannedPlaneFrame))
        model.markPlaneFrameTransactionCompleted(oldPlaneFrame)
        #expect(model.frameFreshness.lastTransactionCompleted == oldPlaneFrame)
        model.markPlaneFrameTransactionCompleted(pannedPlaneFrame)
        #expect(model.frameFreshness.lastTransactionCompleted == pannedPlaneFrame)
        #expect(model.frame.viewConfigurationBasis == model.viewConfiguration.basis)
        #expect(model.frame.axesGrid.sourceBasis.revision == model.viewConfiguration.basis.revision)
        #expect(model.frame.formulaFrameIdentity == originalFormulaFrame)
        #expect(model.frame.curve.sourceBasis?.requestIdentity == originalTicket.generationIdentity)
        #expect(model.formulaBasis == originalFormulaBasis)
        #expect(model.host.functionDefinitionBasis == originalDefinitionBasis)
        let panBasis = model.viewConfiguration.basis
        await waitForViewSamplingTicket(panBasis, model: model)
        let pannedTicket = try #require(model.activeSamplingTicket)
        #expect(pannedTicket != originalTicket)
        #expect(pannedTicket.viewConfigurationBasis == panBasis)
        await waitForCurrent(model)

        let anchor = CanvasPoint(x: 276, y: 118)
        let anchorMath = try model.viewConfiguration.viewport.unproject(anchor)
        let zoomReprojectStart = ProcessInfo.processInfo.systemUptime
        model.zoomViewport(by: 1.8, aroundScreenPoint: anchor)
        print("PLANE_VIEWPORT_ZOOM case=reprojection_only update_ms=\((ProcessInfo.processInfo.systemUptime - zoomReprojectStart) * 1_000)")
        let anchorAfter = try model.viewConfiguration.viewport.project(anchorMath)
        #expect(abs(anchorAfter.x - anchor.x) < 1e-8)
        #expect(abs(anchorAfter.y - anchor.y) < 1e-8)
        #expect(model.frame.axesGrid.sourceBasis.revision == model.viewConfiguration.basis.revision)
        let zoomBasis = model.viewConfiguration.basis
        await waitForViewSamplingTicket(zoomBasis, model: model)
        let zoomTicket = try #require(model.activeSamplingTicket)
        #expect(zoomTicket != pannedTicket)
        #expect(zoomTicket.viewConfigurationBasis == zoomBasis)
        await waitForCurrent(model)

        let priorFrame = model.frame.identity
        let zoomResampleStart = ProcessInfo.processInfo.systemUptime
        model.zoomViewport(by: 0.3, aroundScreenPoint: CanvasPoint(x: 500, y: 250))
        let targetViewBasis = model.viewConfiguration.basis
        #expect(model.frame.identity != priorFrame)
        #expect(model.frame.curve.viewport == model.viewConfiguration.viewport)
        #expect(model.frame.axesGrid.sourceBasis.revision == targetViewBasis.revision)
        if case .samplingWithFallback = model.frame.curve.status {
            // Existing samples are visible immediately but no longer claim adequate coverage.
        } else {
            Issue.record("Insufficient coverage should be identified as a fallback immediately")
        }
        await waitForViewSamplingTicket(targetViewBasis, model: model)
        let resamplingTicket = try #require(model.activeSamplingTicket)
        print("PLANE_VIEWPORT_ZOOM case=resampling request_ready_ms=\((ProcessInfo.processInfo.systemUptime - zoomResampleStart) * 1_000)")
        #expect(resamplingTicket != zoomTicket)
        #expect(resamplingTicket.viewConfigurationBasis == targetViewBasis)
        #expect(resamplingTicket.functionDefinitionBasis == originalDefinitionBasis)
        #expect(resamplingTicket.request.domain.lowerBound < originalTicket.request.domain.lowerBound)
        #expect(resamplingTicket.request.domain.upperBound > originalTicket.request.domain.upperBound)
        await waitForCurrent(model)
        #expect(model.frame.curve.sourceBasis?.requestIdentity == resamplingTicket.generationIdentity)
        #expect(model.frame.viewConfigurationBasis == targetViewBasis)
        #expect(!model.hasPendingGraphPresentation) // Camera-only change is not gated by a Formula frame.
    }

    @MainActor
    @Test func rapidViewportChangesRevokeOldCoverageAndLatestViewWins() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        model.toggleSlowEvaluator()
        await waitForStatus("samplingWithFallback", model: model)
        let obsoleteFrame = model.frame.identity

        model.panViewport(byScreenDelta: CanvasPoint(x: 2_000, y: 0))
        #expect(model.activeSamplingTicket == nil)
        #expect(model.frame.axesGrid.sourceBasis.revision == model.viewConfiguration.basis.revision)
        let intermediateBasis = model.viewConfiguration.basis
        model.panViewport(byScreenDelta: CanvasPoint(x: -2_400, y: 0))
        let latestConfiguration = model.viewConfiguration
        #expect(latestConfiguration.basis.revision > intermediateBasis.revision)
        let latestBasis = latestConfiguration.basis
        model.markPlaneFrameTransactionCompleted(obsoleteFrame)
        #expect(model.frame.axesGrid.sourceBasis.revision == latestBasis.revision)

        await waitForViewSamplingTicket(latestBasis, model: model)
        let latestTicket = try #require(model.activeSamplingTicket)
        #expect(latestTicket.viewConfigurationBasis == latestBasis)
        #expect(latestTicket.request.domain.lowerBound < latestConfiguration.visibleXRange.lowerBound)
        #expect(latestTicket.request.domain.upperBound > latestConfiguration.visibleXRange.upperBound)
        #expect(model.frame.curve.sourceBasis?.requestIdentity != latestTicket.generationIdentity)
        await waitForCurrentRequest(latestTicket.generationIdentity, model: model)
        #expect(model.frame.viewConfigurationBasis == latestBasis)
        #expect(model.frame.curve.viewport == latestConfiguration.viewport)
        #expect(model.frame.axesGrid.viewport == latestConfiguration.viewport)
        #expect(model.frame.axesGrid.sourceBasis.revision == latestBasis.revision)
        #expect(model.frame.curve.sourceBasis?.requestIdentity == latestTicket.generationIdentity)
    }

    @MainActor
    @Test func viewportReprojectionKeepsObservedDiscontinuityAndPartialProvenance() async throws {
        let model = try PlaneRealtimePlotModel()
        model.replaceWithReciprocalX()
        markLatestFormulaFrame(model)
        await waitForStatus("currentPartial", model: model)
        #expect(model.frame.curve.paths.count >= 2)
        let ticket = try #require(model.activeSamplingTicket)
        guard case .binary(.divide, .number(let numerator), .symbol(let denominator)) = ticket.request.expression else {
            Issue.record("The FormulaUI fixture must produce the exact 1/x sampling expression")
            return
        }
        #expect(numerator == (try ExactNumber(decimalLexeme: "1")))
        #expect(denominator == ticket.request.independentVariable)

        let pointCount = model.frame.curve.paths.reduce(0) { count, path in
            if case .polyline(let points) = path { return count + points.count }
            if case .isolatedPoint = path { return count + 1 }
            return count
        }
        var panMilliseconds: [Double] = []
        for _ in 0..<5 {
            let start = ProcessInfo.processInfo.systemUptime
            model.panViewport(byScreenDelta: CanvasPoint(x: 2, y: 0))
            panMilliseconds.append((ProcessInfo.processInfo.systemUptime - start) * 1_000)
        }
        await waitForViewSamplingTicket(model.viewConfiguration.basis, model: model)
        let refreshedTicket = try #require(model.activeSamplingTicket)
        await waitForCurrent(model)
        let median = panMilliseconds.sorted()[panMilliseconds.count / 2]
        print("PLANE_VIEWPORT_REPROJECT fixture=1/x points=\(pointCount) segments=\(model.frame.curve.paths.count) repeated_pan_frames=5 median_ms=\(median)")
        #expect(model.frame.curve.viewport == model.viewConfiguration.viewport)
        #expect(model.frame.curve.paths.count >= 2)
        #expect(model.frame.curve.status == .currentPartial(.budgetExceeded("maximumSubdivisions")))
        #expect(refreshedTicket != ticket)
        #expect(model.frame.curve.sourceBasis?.requestIdentity == refreshedTicket.generationIdentity)
        #expect(model.frame.curve.provenance.contains { $0.basis.requestIdentity == refreshedTicket.generationIdentity })
    }

    @MainActor
    @Test func workspaceInspectionUsesTheCurrentNativeContractGeneration() async throws {
        let workspace = try PlaneWorkspaceModel()
        let model = workspace.selectedPlot
        await waitForCurrent(model)
        let originalTicket = try #require(model.activeSamplingTicket)

        let snapshot = await workspace.inspectSelectedSampling(maximumEvents: 96)
        guard case .sampled(let observedTicket) = snapshot.start else {
            Issue.record("Inspection should return the observed run ticket for a submitted definition")
            return
        }
        #expect(observedTicket == originalTicket)
        #expect(snapshot.viewConfigurationBasis == model.viewConfiguration.basis)
        #expect(snapshot.displayedSourceBasis == model.frame.curve.sourceBasis)
        guard case .acceptedCurrentResult(let acceptedTicket, let result) = workspace.selectedSamplingState else {
            Issue.record("Enabling inspection should leave the observed sampling candidate current")
            return
        }
        #expect(acceptedTicket == observedTicket)
        #expect(snapshot.samplingState == workspace.selectedSamplingState)
        #expect(!result.coverage.branches.isEmpty)
        #expect(!result.evidence.isEmpty || !result.diagnostics.isEmpty)

        workspace.clearSamplingInspectionMarkers()
        #expect(workspace.currentSamplingInspectionMarkerSet == nil)
        #expect(model.activeSamplingTicket == originalTicket)
    }

    @MainActor
    @Test func deleteDuringViewportResamplingCannotRestoreGraph() async throws {
        let model = try PlaneRealtimePlotModel()
        markLatestFormulaFrame(model)
        await waitForCurrent(model)
        model.toggleSlowEvaluator()
        await waitForStatus("samplingWithFallback", model: model)

        model.panViewport(byScreenDelta: CanvasPoint(x: 2_000, y: 0))
        let viewBasis = model.viewConfiguration.basis
        await waitForViewSamplingTicket(viewBasis, model: model)
        await model.deleteFunction()
        #expect(model.frame.curve.status == .noGraph)
        #expect(model.frame.curve.paths.isEmpty)
        try await Task.sleep(nanoseconds: 1_200_000_000)
        #expect(model.frame.curve.status == .noGraph)
        #expect(model.frame.curve.paths.isEmpty)
    }

    @MainActor
    private func typeXSquared(_ model: PlaneRealtimePlotModel) throws {
        let formula = model.host.currentEditingFormula
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        model.send(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))
        model.send(.explicitVirtualKey(.superscriptTemplate))
        let template = model.host.currentEditingFormula
        let exponent = try template.position(at: FormulaAddress(
            path: [.item(0), .superscriptContent], location: .sequenceGap(0)
        ))
        model.send(.selectionChange(.caret(exponent)))
        model.send(.typedGrapheme("2"))
        model.send(.boundary(.explicitCommit))
        let completed = model.host.currentEditingFormula
        let afterPower = try completed.position(at: FormulaAddress(location: .sequenceGap(completed.content.count)))
        model.send(.selectionChange(.caret(afterPower)))
    }

    @MainActor
    private func replaceTrailingNumber(_ old: Character, with new: Character, in model: PlaneRealtimePlotModel) throws {
        let formula = model.host.currentEditingFormula
        guard case .number(let lexeme) = formula.content.last, lexeme == String(old) else {
            Issue.record("Expected the trailing Formula number \(old)")
            return
        }
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count - 1)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        model.send(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))
        model.send(.typedGrapheme(new))
        model.send(.boundary(.explicitCommit))
    }

    @MainActor
    private func markLatestFormulaFrame(_ model: PlaneRealtimePlotModel) {
        let identity = model.frame.formulaFrameIdentity
        #expect(model.acceptFormulaRenderInput(identity))
        model.markFormulaFrameTransactionCompleted(identity)
    }

    @MainActor
    private func waitForCurrent(_ model: PlaneRealtimePlotModel) async {
        for _ in 0..<100 {
            if model.frame.curve.status == .current { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    @MainActor
    private func waitForSamplingTicket(
        sourceIdentity: UUID,
        sourceRevision: UInt64,
        expression: Expr,
        model: PlaneRealtimePlotModel
    ) async throws -> PlaneFunctionSamplingTicket {
        for _ in 0..<300 {
            if let ticket = model.activeSamplingTicket,
               ticket.functionDefinitionBasis.identity.rawValue == sourceIdentity,
               ticket.functionDefinitionBasis.revision.rawValue == sourceRevision,
               ticket.request.expression == expression {
                return ticket
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        Issue.record("Expected a Sampling ticket for the latest keyboard-created FunctionDefinition")
        throw PlaneFunctionSamplingError.noCurrentDefinition
    }

    @MainActor
    private func waitForNewTicket(
        _ model: PlaneRealtimePlotModel,
        after generationIdentity: UUID?,
        matching predicate: (PlaneFunctionSamplingTicket) -> Bool
    ) async throws -> PlaneFunctionSamplingTicket {
        for _ in 0..<300 {
            if let ticket = model.activeSamplingTicket,
               ticket.generationIdentity != generationIdentity,
               predicate(ticket) {
                return ticket
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        Issue.record("Expected a fresh curve Sampling ticket after the authoring change")
        throw PlaneFunctionSamplingError.noCurrentDefinition
    }

    @MainActor
    private func waitForStatus(_ expected: String, model: PlaneRealtimePlotModel) async {
        for _ in 0..<100 {
            if model.graphStatus == expected { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    @MainActor
    private func waitForViewSamplingTicket(_ basis: ViewConfigurationBasis, model: PlaneRealtimePlotModel) async {
        for _ in 0..<300 {
            if model.activeSamplingTicket?.viewConfigurationBasis == basis { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    @MainActor
    private func waitForCurrentRequest(_ identity: UUID, model: PlaneRealtimePlotModel) async {
        for _ in 0..<300 {
            if model.frame.curve.sourceBasis?.requestIdentity == identity,
               model.frame.curve.status == .current || isCurrentPartial(model.frame.curve.status) {
                return
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        Issue.record("The latest viewport request did not produce the installed current curve")
    }

    private func isCurrentPartial(_ status: CanvasCurvePresentationStatus) -> Bool {
        if case .currentPartial = status { return true }
        return false
    }

    @MainActor
    private func waitForPendingGraph(_ model: PlaneRealtimePlotModel) async {
        for _ in 0..<300 {
            if model.hasPendingGraphPresentation { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}

private actor SamplingRequestAdoptionGate {
    private var suspendedGenerations: [UInt64] = []
    private var suspensionWaiters: [CheckedContinuation<UInt64, Never>] = []
    private var releaseContinuations: [UInt64: CheckedContinuation<Void, Never>] = [:]
    private var discardedGenerations = Set<UInt64>()
    private var discardWaiters: [UInt64: [CheckedContinuation<Void, Never>]] = [:]

    func suspend(generation: UInt64) async {
        await withCheckedContinuation { continuation in
            releaseContinuations[generation] = continuation
            if suspensionWaiters.isEmpty {
                suspendedGenerations.append(generation)
            } else {
                suspensionWaiters.removeFirst().resume(returning: generation)
            }
        }
    }

    func waitUntilSuspended() async -> UInt64 {
        if !suspendedGenerations.isEmpty { return suspendedGenerations.removeFirst() }
        return await withCheckedContinuation { suspensionWaiters.append($0) }
    }

    func resume(generation: UInt64) {
        releaseContinuations.removeValue(forKey: generation)?.resume()
    }

    func recordDiscarded(generation: UInt64) {
        discardedGenerations.insert(generation)
        for waiter in discardWaiters.removeValue(forKey: generation) ?? [] {
            waiter.resume()
        }
    }

    func waitUntilDiscarded(generation: UInt64) async {
        if discardedGenerations.contains(generation) { return }
        await withCheckedContinuation { discardWaiters[generation, default: []].append($0) }
    }
}

