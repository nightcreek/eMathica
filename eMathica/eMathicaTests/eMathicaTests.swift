import AppKit
import CoreText
import Formula
import MathKeyboard
import FormulaUI
import FormulaUIApple
import MathSemantics
import PlaneFeature
import PlaneFeatureApple
import SymbolicComputation
import Testing
@testable import eMathica

@MainActor
struct eMathicaTests {
#if DEBUG
    @Test func playgroundViewportKeepsLongAndTallFormulaCoordinatesAlignedAcrossScrollZoomAndMetrics() throws {
        let nestedFraction: FormulaNode = .fraction(
            numerator: [.fraction(numerator: [.fraction(numerator: [.number("123")], denominator: [.number("4")])], denominator: [.number("56")])],
            denominator: [.fraction(numerator: [.number("7")], denominator: [.number("89")])]
        )
        let formula = try Formula(content:
            (0..<36).flatMap { _ in [FormulaNode.symbol("x"), .typedOperation(.add)] }
                + [nestedFraction]
        )
        let request = LayoutRequest(availableWidth: 260)
        func makeLayout(size: CGFloat, revision: UInt64) throws -> (CoreTextFormulaLayoutMetrics, CoreTextFormulaLayout) {
            let font = try CoreTextFormulaFont.xitsMath(size: size)
            let metrics = CoreTextFormulaLayoutMetrics(font: font, revision: revision)
            let layout = try metrics.makeLayout {
                try FormulaLayoutEngine.makePlan(for: formula, metrics: $0, request: request)
            }
            return (metrics, layout)
        }

        let (_, smallLayout) = try makeLayout(size: 22, revision: 1)
        let (largeMetrics, largeLayout) = try makeLayout(size: 42, revision: 2)
        let viewport = CGSize(width: 280, height: 170)
        let smallProjection = try #require(FormulaEditorViewportTransform(
            planBounds: smallLayout.plan.bounds, viewportSize: viewport, scale: 0.75
        ))
        let projection = try #require(FormulaEditorViewportTransform(
            planBounds: largeLayout.plan.bounds, viewportSize: viewport, scale: 1.4
        ))
        #expect(largeLayout.plan.bounds.size.width > Double(viewport.width))
        #expect(largeLayout.plan.bounds.size.height > smallLayout.plan.bounds.size.height)
        #expect(projection.documentSize.width > viewport.width)
        #expect(projection.documentSize.height > viewport.height)
        #expect(projection.documentSize.width > smallProjection.documentSize.width)

        let positions = formula.logicalPositions()
        let target = try #require(positions.first(where: {
            $0.address.location == .sequenceGap(70)
        }))
        let caret = try largeLayout.plan.caretGeometry(
            for: target, formula: formula, metrics: largeMetrics, request: request
        )
        let layoutPoint = LayoutPoint(x: caret.midX, y: caret.midY)
        let lowerBoundPoint = projection.documentPoint(from: LayoutPoint(
            x: largeLayout.plan.bounds.minX,
            y: largeLayout.plan.bounds.minY
        ))
        let upperBoundPoint = projection.documentPoint(from: LayoutPoint(
            x: largeLayout.plan.bounds.maxX,
            y: largeLayout.plan.bounds.maxY
        ))
        #expect(upperBoundPoint.x > lowerBoundPoint.x)
        #expect(upperBoundPoint.y > lowerBoundPoint.y, "AppKit's non-flipped document view must keep FormulaUI's y-up layout direction")
        let projectedCaretRect = projection.documentRect(from: caret)
        let projectedCaretPoint = projection.documentPoint(from: layoutPoint)
        #expect(abs(projectedCaretPoint.x - projectedCaretRect.midX) < 0.0001)
        #expect(abs(projectedCaretPoint.y - projectedCaretRect.midY) < 0.0001)
        let scrollOrigin = CGPoint(x: projection.documentSize.width - viewport.width, y: 180)
        let viewportPoint = projection.viewportPoint(from: layoutPoint, scrollOrigin: scrollOrigin)
        let recovered = try #require(projection.layoutPoint(fromViewportPoint: viewportPoint, scrollOrigin: scrollOrigin))
        #expect(abs(recovered.x - layoutPoint.x) < 0.0001)
        #expect(abs(recovered.y - layoutPoint.y) < 0.0001)
        let unscrolledHit = try largeLayout.plan.hitTest(
            layoutPoint, formula: formula, metrics: largeMetrics, request: request
        )
        let hit = try largeLayout.plan.hitTest(
            recovered, formula: formula, metrics: largeMetrics, request: request
        )
        #expect(hit == unscrolledHit, "scroll projection should preserve the same hit result in FormulaUI geometry")

        let selection = FormulaSelection(anchor: try #require(positions.first), focus: try #require(positions.last))
        let selectionRects = try largeLayout.plan.selectionGeometry(
            for: selection, formula: formula, metrics: largeMetrics, request: request
        )
        #expect(!selectionRects.isEmpty)
        let selectedDocumentRect = projection.documentRect(from: try #require(selectionRects.last))
        let selectionScrollOrigin = CGPoint(
            x: max(0, selectedDocumentRect.midX - viewport.width / 2),
            y: max(0, selectedDocumentRect.midY - viewport.height / 2)
        )
        let visibleSelection = projection.viewportRect(
            from: try #require(selectionRects.last), scrollOrigin: selectionScrollOrigin
        )
        #expect(visibleSelection.intersects(CGRect(origin: .zero, size: viewport)))

        let caretRevealRect = projection.documentRect(from: caret).insetBy(dx: -12, dy: -8)
        let revealOrigin = projection.scrollOrigin(revealing: caretRevealRect, from: .zero)
        let visibleDocumentRect = CGRect(origin: revealOrigin, size: viewport)
        #expect(visibleDocumentRect.intersects(caretRevealRect))
        #expect(revealOrigin.x > 0, "a caret beyond the initial viewport should advance the host scroll origin")
        #expect(projection.scrollOrigin(revealing: caretRevealRect, from: revealOrigin) == revealOrigin)

        let resizedProjection = try #require(FormulaEditorViewportTransform(
            planBounds: largeLayout.plan.bounds, viewportSize: CGSize(width: 900, height: 520), scale: 1.4
        ))
        #expect(resizedProjection.documentSize.width >= 900)
        #expect(resizedProjection.documentSize.height >= 520)
        let resizedRoundTrip = try #require(resizedProjection.layoutPoint(
            fromDocumentPoint: resizedProjection.documentPoint(from: layoutPoint)
        ))
        #expect(abs(resizedRoundTrip.x - layoutPoint.x) < 0.0001)
        #expect(abs(resizedRoundTrip.y - layoutPoint.y) < 0.0001)
    }

    @Test func playgroundUndoRedoRebuildsDocumentExtentFromTheCurrentFormulaLayout() throws {
        let editor = try FormulaEditorPlaygroundModel()
        for _ in 0..<48 { editor.receive(.insertSymbol("x")) }

        let viewport = CGSize(width: 280, height: 170)
        let expanded = try #require(FormulaEditorViewportTransform(
            planBounds: editor.layout.plan.bounds, viewportSize: viewport, scale: 1
        ))
        #expect(expanded.documentSize.width > viewport.width)

        editor.undo()
        let undone = try #require(FormulaEditorViewportTransform(
            planBounds: editor.layout.plan.bounds, viewportSize: viewport, scale: 1
        ))
        #expect(undone.documentSize.width < expanded.documentSize.width)

        editor.redo()
        let redone = try #require(FormulaEditorViewportTransform(
            planBounds: editor.layout.plan.bounds, viewportSize: viewport, scale: 1
        ))
        #expect(abs(redone.documentSize.width - expanded.documentSize.width) < 0.0001)
    }

    @Test func keyboardCanBuildAndWrapAnExpressionWithoutPlaneSemantics() throws {
        let editor = try FormulaEditorPlaygroundModel()
        editor.receive(.insertSymbol("x"))
        editor.receive(.insertOperator(.add))
        editor.receive(.insertNumber("1"))

        #expect(editor.formula.content.count == 3)
        editor.selectAll()
        editor.receive(.insertFraction)

        guard case .fraction(numerator: let numerator, denominator: let denominator) = editor.formula.content.first else {
            Issue.record("Fraction intent did not create a structural fraction")
            return
        }
        #expect(numerator.count == 3)
        #expect(denominator.isEmpty)
        #expect(editor.status.contains("no semantic interpretation requested"))

        editor.undo()
        #expect(editor.formula.content.count == 3)
        editor.redo()
        guard case .fraction = try #require(editor.formula.content.first) else {
            Issue.record("Redo did not restore the fraction edit")
            return
        }
    }

    @Test func playgroundKeyboardBindsSquareToThePreviousRootItem() throws {
        let editor = try FormulaEditorPlaygroundModel()
        editor.receive(.insertSymbol("x"))
        editor.receive(.insertSquare)
        #expect(editor.formula.content == [
            .superscript(base: [.symbol("x")], script: [.number("2")]),
        ])

        editor.undo()
        #expect(editor.formula.content == [.symbol("x")])
        editor.redo()
        #expect(editor.formula.content == [
            .superscript(base: [.symbol("x")], script: [.number("2")]),
        ])
    }

    @Test func playgroundKeyboardSquareBindsOnlyTheNearestPrecedingExpression() throws {
        let editor = try FormulaEditorPlaygroundModel()
        editor.receive(.insertSymbol("x"))
        editor.receive(.insertOperator(.add))
        editor.receive(.insertNumber("1"))
        editor.receive(.insertSquare)
        #expect(editor.formula.content == [
            .symbol("x"), .typedOperation(.add),
            .superscript(base: [.number("1")], script: [.number("2")]),
        ])
        editor.undo()
        #expect(editor.formula.content == [.symbol("x"), .typedOperation(.add), .number("1")])
        editor.redo()
        #expect(editor.formula.content.last == .superscript(base: [.number("1")], script: [.number("2")]))
    }

    @Test func playgroundKeyboardCanSquareAGroupedSelectionAsOneObject() throws {
        let editor = try FormulaEditorPlaygroundModel()
        editor.receive(.insertSymbol("x"))
        editor.receive(.insertOperator(.add))
        editor.receive(.insertNumber("1"))
        editor.selectAll()
        editor.receive(.insertGroup(.parentheses))
        let afterGroup = try editor.formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        editor.send(.selectionChange(.caret(afterGroup)))
        editor.receive(.insertSquare)

        let expectedGroup = FormulaNode.group(delimiter: .parentheses, content: [
            .symbol("x"), .typedOperation(.add), .number("1"),
        ])
        #expect(editor.formula.content == [
            .superscript(base: [expectedGroup], script: [.number("2")]),
        ])

        let squaredFormula = editor.formula.content
        editor.undo()
        #expect(editor.formula.content == [expectedGroup])
        editor.redo()
        #expect(editor.formula.content == squaredFormula)
    }

    @Test func keyboardCreatesEditableTwoCasePiecewiseStructure() throws {
        let editor = try FormulaEditorPlaygroundModel()
        editor.receive(.insertNamedOperation(.cases))
        editor.receive(.insertSymbol("x"))
        let valuePath: [FormulaPathComponent] = [.item(0), .templateBranch(.caseValue(0))]
        let valueStart = try editor.formula.position(at: FormulaAddress(path: valuePath, location: .sequenceGap(0)))
        let valueEnd = try editor.formula.position(at: FormulaAddress(path: valuePath, location: .sequenceGap(1)))
        editor.send(.selectionChange(.range(FormulaSelection(anchor: valueStart, focus: valueEnd))))
        editor.receive(.insertSquare)

        guard case .template(let template) = editor.formula.content.first!,
              case .piecewise(caseCount: 2) = template.kind else {
            Issue.record("Cases key did not create a two-case Formula template")
            return
        }
        guard let firstValue = template.content(for: .caseValue(0)), firstValue.count == 1,
              case .superscript(base: [.symbol("x")], script: [.number("2")]) = firstValue[0] else {
            Issue.record("The first case value should be the editable structural expression x²")
            return
        }

        func setCaret(in branch: FormulaTemplateBranch, offset: Int = 0) throws {
            let position = try editor.formula.position(at: FormulaAddress(
                path: [.item(0), .templateBranch(branch)],
                location: .sequenceGap(offset)
            ))
            editor.send(.selectionChange(.caret(position)))
        }

        try setCaret(in: .caseCondition(0))
        editor.receive(.insertComparison(.greaterThanOrEqual))
        editor.receive(.insertSymbol("x"))
        let firstConditionRight = try editor.formula.position(at: FormulaAddress(
            path: [.item(0), .templateBranch(.caseCondition(0)), .item(0), .conditionRight],
            location: .sequenceGap(0)
        ))
        editor.send(.selectionChange(.caret(firstConditionRight)))
        editor.receive(.insertNumber("0"))

        try setCaret(in: .caseValue(1))
        editor.receive(.insertOperator(.subtract))
        editor.receive(.insertSymbol("x"))
        try setCaret(in: .caseCondition(1))
        editor.receive(.insertComparison(.lessThan))
        editor.receive(.insertSymbol("x"))
        let secondConditionRight = try editor.formula.position(at: FormulaAddress(
            path: [.item(0), .templateBranch(.caseCondition(1)), .item(0), .conditionRight],
            location: .sequenceGap(0)
        ))
        editor.send(.selectionChange(.caret(secondConditionRight)))
        editor.receive(.insertNumber("0"))

        guard case .template(let completed) = editor.formula.content.first,
              completed.content(for: .caseValue(0)) == [.superscript(base: [.symbol("x")], script: [.number("2")])],
              completed.content(for: .caseCondition(0)) == [.condition(.comparison(.greaterThanOrEqual, lhs: [.symbol("x")], rhs: [.number("0")]))],
              completed.content(for: .caseValue(1)) == [.typedOperation(.subtract), .symbol("x")],
              completed.content(for: .caseCondition(1)) == [.condition(.comparison(.lessThan, lhs: [.symbol("x")], rhs: [.number("0")]))] else {
            Issue.record("Keyboard intents did not build the complete two-branch piecewise structure")
            return
        }

        editor.receive(.navigate(.down))
        guard case .caret(let position) = editor.selection else {
            Issue.record("Vertical navigation should leave a caret in a template branch")
            return
        }
        #expect(position.basis == editor.formula.basis)
        #expect(editor.structureDebugText.contains("caseCondition"))

        let completedFormula = editor.formula
        editor.undo()
        guard case .template(let undoneTemplate) = try #require(editor.formula.content.first) else {
            Issue.record("Undo should restore the prior incomplete branch")
            return
        }
        #expect(undoneTemplate.content(for: .caseCondition(1)) == [.condition(.comparison(.lessThan, lhs: [.symbol("x")], rhs: []))])
        editor.redo()
        #expect(editor.formula.content.first == completedFormula.content.first)
    }

    @Test func selectionDeletionAndHistoryStayInTheFormulaHost() throws {
        let editor = try FormulaEditorPlaygroundModel()
        editor.receive(.insertSymbol("x"))
        editor.selectAll()
        editor.receive(.deleteBackward)
        #expect(editor.formula.content.isEmpty)
        editor.undo()
        #expect(editor.formula.content.count == 1)
        editor.redo()
        #expect(editor.formula.content.isEmpty)
    }
#endif

    @Test func acceptedPlaneFormulaCanProduceTypedCASCandidateWithoutReplacingSource() throws {
        let model = try PlaneRealtimePlotModel()
        let source = try #require(model.host.downstreamInput)
        let candidate = PlaneCASAction.differentiate(source)

        #expect(candidate.matches(source))
        #expect(candidate.result.status == .completed)
        #expect(candidate.result.input == source.output)
        #expect(candidate.result.candidate == .binary(
            .multiply,
            .number(try ExactNumber(numerator: 2)),
            .symbol(source.parameter)
        ))
        #expect(model.host.downstreamInput?.output == source.output)
    }

#if DEBUG
    @Test func playgroundCaretRevealKeepsFormulaEdgesInsideTheViewport() throws {
        let bounds = LayoutRect(x: 0, y: 0, width: 1_200, height: 800)
        let viewport = CGSize(width: 300, height: 200)
        let projection = try #require(FormulaEditorViewportTransform(
            planBounds: bounds, viewportSize: viewport, scale: 1
        ))
        let content = projection.documentRect(from: bounds)
        let maximumOrigin = CGPoint(
            x: projection.documentSize.width - viewport.width,
            y: projection.documentSize.height - viewport.height
        )

        let beginningCaret = CGRect(x: content.minX, y: content.minY, width: 1, height: 1)
            .insetBy(dx: -12, dy: -8)
        let originCaret = projection.scrollOrigin(revealing: beginningCaret, from: maximumOrigin)
        #expect(originCaret == .zero, "revealing the first caret must restore the document's leading edge")

        let endingCaret = CGRect(x: content.maxX - 1, y: content.maxY - 1, width: 1, height: 1)
            .insetBy(dx: -12, dy: -8)
        let endingOrigin = projection.scrollOrigin(revealing: endingCaret, from: .zero)
        #expect(endingOrigin == maximumOrigin, "revealing the last caret must stop at the document's trailing edge")
    }
#endif
}
