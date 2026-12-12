import Foundation
import DocumentModel
import Formula
import FormulaUI
import FunctionDefinitions
import MathKeyboard
import MathSemantics
import PlaneFeature
import Testing

@Suite("Formula to accepted FunctionDefinition first slice")
struct PlaneFunctionDefinitionHostTests {
    @Test func typedRunIsExposedAsTransientHostState() throws {
        let (scope, x) = try scopeWithX()
        let formula = try Formula(content: [.superscript(base: [.symbol("x")], script: [.number("2")])])
        var host = try makeHost(formula: formula, scope: scope, parameter: x, session: "typed-run-preview")

        guard case .preview("1") = try host.handle(.typedGrapheme("1")),
              case .preview("12") = try host.handle(.typedGrapheme("2")) else {
            Issue.record("Typed digits should remain a transient preview until a boundary commits them")
            return
        }

        #expect(host.activeTypedRunText == "12")
        #expect(host.currentEditingFormula == formula)
    }

    private let metrics = FixedLayoutMetrics()
    private let layoutRequest = LayoutRequest(availableWidth: 480)

    @Test func acceptsTheBoundedSingleVariableExpressionFixtures() throws {
        let (scope, x) = try scopeWithX()
        let two = try ExactNumber(decimalLexeme: "2")
        let one = try ExactNumber(decimalLexeme: "1")
        let fixtures: [(Formula, Expr)] = [
            (try Formula(content: [.symbol("x")]), .symbol(x)),
            (try Formula(content: [.superscript(base: [.symbol("x")], script: [.number("2")])]),
             .binary(.power, .symbol(x), .number(two))),
            (try Formula(content: [
                .superscript(base: [.symbol("x")], script: [.number("2")]),
                .operation("+"), .number("1"),
            ]), .binary(.add, .binary(.power, .symbol(x), .number(two)), .number(one))),
            (try Formula(content: [.sine(argument: [.symbol("x")])]), .sine(.symbol(x))),
            (try Formula(content: [.fraction(numerator: [.number("1")], denominator: [.symbol("x")])]),
             .binary(.divide, .number(one), .symbol(x))),
        ]

        for (index, fixture) in fixtures.enumerated() {
            let host = try makeHost(formula: fixture.0, scope: scope, parameter: x, session: "fixture-\(index)")
            #expect(host.acceptedFunctionDefinition?.output == fixture.1)
            #expect(host.acceptedFunctionDefinition?.parameters == [FunctionDefinitionParameter(x)])
            #expect(host.acceptedSource?.sourceMap.basis == fixture.0.basis)
            #expect(host.currentLayoutPlan?.formulaBasis == fixture.0.basis)
            #expect(host.downstreamInput?.output == fixture.1)
            #expect(host.downstreamInput?.parameter == x)
            #expect(host.downstreamInput?.sourceRevision == host.functionDefinitionBasis?.revision)
        }
    }

    @Test func everyFormulaProposalRebuildsLayoutAndIncompleteKeepsDefinition() throws {
        let (scope, x) = try scopeWithX()
        let initial = try Formula(content: [.superscript(base: [.symbol("x")], script: [.number("2")])])
        var host = try makeHost(formula: initial, scope: scope, parameter: x, session: "fraction-edit")
        let originalDefinition = try #require(host.acceptedFunctionDefinition)
        let originalBasis = try #require(host.functionDefinitionBasis)
        let originalSourceBasis = try #require(host.acceptedSource?.acceptanceBasis)

        let slashProposal = try proposal(from: host.handle(.explicitVirtualKey(.insertOperation("/"))))
        guard case .editingFormulaRetained(let status, let retained, let retainedBasis, let attempt, let mapping, let layout) = host.resolve(slashProposal) else {
            Issue.record("Trailing division must remain an editing Formula candidate")
            return
        }
        #expect(status.isIncomplete)
        #expect(retained == originalDefinition)
        #expect(retainedBasis == originalBasis)
        #expect(attempt.formulaBasis == host.currentEditingFormula.basis)
        #expect(attempt.scopeBasis == scope.basis)
        #expect(attempt.attemptRevision == originalSourceBasis.attemptRevision + 1)
        #expect(mapping.targetBasis == host.currentEditingFormula.basis)
        assertUpdatedLayout(layout, for: host.currentEditingFormula)
        #expect(host.graphDefinitionRevision == originalBasis.revision)
        #expect(host.acceptedSource?.acceptanceBasis == originalSourceBasis)

        _ = try host.handle(.typedGrapheme("2"))
        let numberProposal = try proposal(from: host.handle(.boundary(.explicitCommit)))
        guard case .definitionAccepted(let quotient, let quotientBasis, let acceptedAttempt, let acceptedMapping, let acceptedLayout) = host.resolve(numberProposal) else {
            Issue.record("Completing the denominator must accept a new function definition")
            return
        }
        #expect(quotient.output == .binary(.divide, originalDefinition.output, .number(try ExactNumber(decimalLexeme: "2"))))
        #expect(quotientBasis.revision > originalBasis.revision)
        #expect(acceptedAttempt.attemptRevision == attempt.attemptRevision + 1)
        #expect(acceptedMapping.targetBasis == host.currentEditingFormula.basis)
        assertUpdatedLayout(acceptedLayout, for: host.currentEditingFormula)
        #expect(host.graphDefinitionRevision == quotientBasis.revision)
        #expect(host.acceptedSource?.acceptanceBasis == acceptedAttempt)
        #expect(host.acceptedSource?.sourceMap.basis == host.currentEditingFormula.basis)
    }

    @Test func emptyFractionTemplateAtCaretIsLaidOutBeforeItsBranchesInterpret() throws {
        let (scope, x) = try scopeWithX()
        let initial = try Formula(content: [.superscript(base: [.symbol("x")], script: [.number("2")])])
        var host = try makeHost(formula: initial, scope: scope, parameter: x, session: "empty-fraction")
        let definition = try #require(host.acceptedFunctionDefinition)
        // Keep the caret before the existing expression. A non-empty selection now means
        // “wrap this expression in a fraction”, so it is not an empty-template insertion.
        let start = try host.currentEditingFormula.position(at: FormulaAddress(location: .sequenceGap(0)))
        _ = try host.handle(.selectionChange(.caret(start)))
        let proposal = try proposal(from: host.handle(.explicitVirtualKey(.fractionTemplate)))

        guard case .editingFormulaRetained(let status, let retained, _, let attempt, _, let layout) = host.resolve(proposal) else {
            Issue.record("An empty fraction template should remain an editable projection")
            return
        }
        #expect(status.isIncomplete)
        #expect(retained == definition)
        #expect(attempt.formulaBasis == host.currentEditingFormula.basis)
        if case .fraction(numerator: [], denominator: []) = host.currentEditingFormula.content.first {
            // The canonical Formula retains both empty branches while layout updates.
        } else {
            Issue.record("The edit should retain the typed empty fraction branches")
        }
        assertUpdatedLayout(layout, for: host.currentEditingFormula)
    }

    @Test func casesKeyboardIntentInstallsVisibleEditableTwoCaseTemplate() throws {
        let (scope, x) = try scopeWithX()
        let initial = try Formula(content: [.superscript(base: [.symbol("x")], script: [.number("2")])])
        var host = try makeHost(formula: initial, scope: scope, parameter: x, session: "keyboard-cases")
        let acceptedDefinition = try #require(host.acceptedFunctionDefinition)
        let acceptedDefinitionBasis = try #require(host.functionDefinitionBasis)

        guard case .formula(let event) = MathKeyboardFormulaUIAdapter.route(.insertNamedOperation(.cases)) else {
            Issue.record("The cases key must enter the FormulaUI event path")
            return
        }
        let proposal = try proposal(from: host.handle(event))
        guard case .applied(let editedFormula, _, let layout) = host.applyEditingProposal(proposal) else {
            Issue.record("The host must accept the typed cases edit and synchronously rebuild layout")
            return
        }

        guard case .template(let template) = try #require(editedFormula.content.last),
              template.kind == .piecewise(caseCount: 2) else {
            Issue.record("The Formula must contain a two-case piecewise template")
            return
        }
        #expect(template.kind.branchOrder == [
            .caseValue(0), .caseCondition(0), .caseValue(1), .caseCondition(1),
        ])
        #expect(template.branches.allSatisfy { $0.content == [.incomplete] })
        assertUpdatedLayout(layout, for: editedFormula)
        #expect(host.currentLayoutPlan?.formulaBasis == editedFormula.basis)
        #expect(host.currentLayoutPlan?.fragments.contains { $0.kind == .groupDelimiter } == true)
        for branch in template.kind.branchOrder {
            let path: [FormulaPathComponent] = [
                .item(1), .templateBranch(branch),
            ]
            #expect(host.currentLayoutPlan?.fragments.contains {
                $0.kind == .incomplete && $0.sourcePath.starts(with: path)
            } == true, "Each empty cases branch needs a visible placeholder: \(branch)")
            let caret = try editedFormula.position(at: FormulaAddress(
                path: path, location: .sequenceGap(0)
            ))
            #expect(host.currentLayoutPlan?.caretStops.contains { $0.position == caret } == true)
        }

        let maybeResolution = host.resolveCurrentEditingFormula()
        let resolution = try #require(maybeResolution)
        guard case .editingFormulaRetained(_, let retainedDefinition, let retainedBasis, _, _, let retainedLayout) = resolution else {
            Issue.record("A piecewise editing candidate must retain the prior scalar FunctionDefinition")
            return
        }
        #expect(retainedDefinition == acceptedDefinition)
        #expect(retainedBasis == acceptedDefinitionBasis)
        assertUpdatedLayout(retainedLayout, for: editedFormula)

        // The empty scaffold has a before/after stop; cross both stops into the condition.
        _ = try host.handle(.moveHorizontal(.right))
        _ = try host.handle(.moveHorizontal(.right))
        guard case .caret(let conditionCaret) = host.selection else {
            Issue.record("Right navigation should remain a collapsed caret")
            return
        }
        #expect(conditionCaret.address.path.contains(.templateBranch(.caseCondition(0))))
        #expect(try host.moveVertically(.down))
        guard case .caret(let secondConditionCaret) = host.selection else {
            Issue.record("Down navigation should remain a collapsed caret")
            return
        }
        #expect(secondConditionCaret.address.path.contains(.templateBranch(.caseCondition(1))))
        #expect(host.acceptedFunctionDefinition == acceptedDefinition)
    }

    @Test func sourceEditCanAdvanceWithoutAdvancingFunctionDefinition() throws {
        let (scope, x) = try scopeWithX()
        let initial = try Formula(content: [.superscript(base: [.symbol("x")], script: [.number("2")])])
        var host = try makeHost(formula: initial, scope: scope, parameter: x, session: "plus-edit")
        let originalBasis = try #require(host.functionDefinitionBasis)

        let plus = try proposal(from: host.handle(.explicitVirtualKey(.insertOperation("+"))))
        guard case .editingFormulaRetained(let status, _, let definitionBasis, let acceptanceBasis, _, let layout) = host.resolve(plus) else {
            Issue.record("A trailing plus must leave the accepted definition intact")
            return
        }
        #expect(status.isIncomplete)
        #expect(acceptanceBasis.formulaBasis == host.currentEditingFormula.basis)
        #expect(definitionBasis == originalBasis)
        assertUpdatedLayout(layout, for: host.currentEditingFormula)
        #expect(host.functionDefinitionBasis == originalBasis)

        _ = try host.handle(.typedGrapheme("1"))
        let one = try proposal(from: host.handle(.boundary(.explicitCommit)))
        guard case .definitionAccepted(let nextDefinition, let nextBasis, _, _, let nextLayout) = host.resolve(one) else {
            Issue.record("Completing the Formula should advance the FunctionDefinition")
            return
        }
        #expect(nextDefinition.output == .binary(
            .add,
            originalBasisOutput(x: x),
            .number(try ExactNumber(decimalLexeme: "1"))
        ))
        #expect(nextBasis.revision > originalBasis.revision)
        assertUpdatedLayout(nextLayout, for: host.currentEditingFormula)
    }

    @Test func unresolvedAmbiguousAndConditionCandidatesDoNotReplaceAcceptedDefinition() throws {
        let (scope, x) = try scopeWithX()
        let initial = try Formula(content: [.superscript(base: [.symbol("x")], script: [.number("2")])])
        var host = try makeHost(formula: initial, scope: scope, parameter: x, session: "diagnostics")
        let original = try #require(host.acceptedFunctionDefinition)
        let originalBasis = try #require(host.functionDefinitionBasis)

        try replaceWholeFormulaWithSymbol("z", in: &host)
        #expect(host.candidateStatus.isUnresolved)
        #expect(host.acceptedFunctionDefinition == original)
        #expect(host.functionDefinitionBasis == originalBasis)
        #expect(host.currentLayoutPlan?.formulaBasis == host.currentEditingFormula.basis)

        let (ambiguousScope, _) = try scope.addingDeclaration(named: "x")
        host.updateScope(ambiguousScope)
        try replaceWholeFormulaWithSymbol("x", in: &host)
        #expect(host.candidateStatus.isAmbiguous)
        #expect(host.acceptedFunctionDefinition == original)
        #expect(host.functionDefinitionBasis == originalBasis)

        let selection = try wholeFormulaSelection(host.currentEditingFormula)
        _ = try host.handle(.selectionChange(.range(selection)))
        let clearProposal = try proposal(from: host.handle(.backspace))
        guard case .editingFormulaRetained = host.resolve(clearProposal) else {
            Issue.record("Clearing the selected expression should retain the prior graph definition")
            return
        }
        let relation = try proposal(from: host.handle(.explicitVirtualKey(.comparisonTemplate(.greaterThan))))
        guard case .editingFormulaRetained(let status, let retained, let basis, _, _, let layout) = host.resolve(relation) else {
            Issue.record("Condition notation must remain editable but cannot enter the Expr definition")
            return
        }
        #expect(status.isConditionWhereExpressionRequired)
        #expect(retained == original)
        #expect(basis == originalBasis)
        assertUpdatedLayout(layout, for: host.currentEditingFormula)
    }

    @Test func unsupportedSubscriptCandidateKeepsLayoutAndAcceptedDefinition() throws {
        let (scope, x) = try scopeWithX()
        let initial = try Formula(content: [.symbol("x")])
        var host = try makeHost(formula: initial, scope: scope, parameter: x, session: "unsupported")
        let original = try #require(host.acceptedFunctionDefinition)
        let originalBasis = try #require(host.functionDefinitionBasis)
        let selected = try wholeFormulaSelection(host.currentEditingFormula)
        _ = try host.handle(.selectionChange(.range(selected)))

        let proposal = try proposal(from: host.handle(.explicitVirtualKey(.subscriptTemplate)))
        guard case .editingFormulaRetained(let status, let retained, let basis, _, _, let layout) = host.resolve(proposal) else {
            Issue.record("Unsupported notation remains an editable Formula candidate")
            return
        }
        #expect(status.isUnsupported)
        #expect(retained == original)
        #expect(basis == originalBasis)
        #expect(host.acceptedFunctionDefinition == original)
        assertUpdatedLayout(layout, for: host.currentEditingFormula)
    }

    @Test func explicitDeleteIsSeparateFromEmptyEditingAndCaretMovement() throws {
        let (scope, x) = try scopeWithX()
        let initial = try Formula(content: [.symbol("x")])
        var host = try makeHost(formula: initial, scope: scope, parameter: x, session: "delete")
        let originalBasis = try #require(host.functionDefinitionBasis)
        let revision = host.graphDefinitionRevision

        _ = try host.handle(.moveHorizontal(.left))
        #expect(host.functionDefinitionBasis == originalBasis)
        #expect(host.graphDefinitionRevision == revision)

        let whole = try wholeFormulaSelection(host.currentEditingFormula)
        _ = try host.handle(.selectionChange(.range(whole)))
        let deletion = try proposal(from: host.handle(.backspace))
        guard case .editingFormulaRetained(let status, let retained, let retainedBasis, _, _, let layout) = host.resolve(deletion) else {
            Issue.record("Deleting all written notation is an incomplete edit, not a function delete")
            return
        }
        #expect(status.isIncomplete)
        #expect(retained?.output == .symbol(x))
        #expect(retainedBasis == originalBasis)
        assertUpdatedLayout(layout, for: host.currentEditingFormula)
        #expect(host.graphDefinitionRevision == revision)

        _ = try host.deleteFunction(basedOn: originalBasis)
        #expect(host.acceptedFunctionDefinition == nil)
        #expect(host.functionDefinitionBasis == nil)
        #expect(host.graphDefinitionRevision > revision)
        #expect(host.currentEditingFormula.content.isEmpty)
        #expect(host.downstreamInput == nil)
    }

    @Test func verticalKeyboardNavigationMovesBetweenFractionBranches() throws {
        let (scope, x) = try scopeWithX()
        let formula = try Formula(content: [
            .fraction(numerator: [.number("123")], denominator: [.symbol("x")])
        ])
        var host = try makeHost(formula: formula, scope: scope, parameter: x, session: "vertical-navigation")
        let definitionBeforeNavigation = host.acceptedFunctionDefinition
        let numeratorCaret = try formula.position(at: FormulaAddress(
            path: [.item(0), .numerator, .item(0)],
            location: .leafOffset(2)
        ))
        _ = try host.handle(.selectionChange(.caret(numeratorCaret)))

        let movedDown = try host.moveVertically(.down)
        #expect(movedDown)
        guard case .caret(let denominatorCaret) = host.selection else {
            Issue.record("Down should keep a collapsed caret")
            return
        }
        #expect(Array(denominatorCaret.address.path.prefix(2)) == [.item(0), .denominator])

        let movedUp = try host.moveVertically(.up)
        #expect(movedUp)
        guard case .caret(let returnedCaret) = host.selection else {
            Issue.record("Up should keep a collapsed caret")
            return
        }
        #expect(Array(returnedCaret.address.path.prefix(2)) == [.item(0), .numerator])
        #expect(host.currentEditingFormula == formula)
        #expect(host.acceptedFunctionDefinition == definitionBeforeNavigation)
    }

    @Test func keyboardArrowIntentsReachTheCurrentFormulaStructuralBranch() throws {
        let (scope, x) = try scopeWithX()
        let formula = try Formula(content: [
            .fraction(numerator: [.number("12")], denominator: [.symbol("x")]),
        ])
        var host = try makeHost(formula: formula, scope: scope, parameter: x, session: "keyboard-arrow-route")
        let numeratorCaret = try formula.position(at: FormulaAddress(
            path: [.item(0), .numerator, .item(0)], location: .leafOffset(1)
        ))
        _ = try host.handle(.selectionChange(.caret(numeratorCaret)))

        guard case .verticalNavigation(.down) = MathKeyboardFormulaUIAdapter.route(.navigate(.down)) else {
            Issue.record("Down arrow must route to FormulaUI structural navigation")
            return
        }
        #expect(try host.moveVertically(.down))
        guard case .caret(let denominatorCaret) = host.selection else {
            Issue.record("Down arrow must move the caret into the fraction denominator")
            return
        }
        #expect(Array(denominatorCaret.address.path.prefix(2)) == [.item(0), .denominator])

        guard case .verticalNavigation(.up) = MathKeyboardFormulaUIAdapter.route(.navigate(.up)) else {
            Issue.record("Up arrow must route to FormulaUI structural navigation")
            return
        }
        #expect(try host.moveVertically(.up))
        guard case .caret(let returnedCaret) = host.selection else {
            Issue.record("Up arrow must return the caret to the numerator")
            return
        }
        #expect(Array(returnedCaret.address.path.prefix(2)) == [.item(0), .numerator])
        #expect(host.currentEditingFormula == formula)
    }

    @Test func verticalKeyboardNavigationMovesBetweenScriptBaseAndExponent() throws {
        let (scope, x) = try scopeWithX()
        let formula = try Formula(content: [
            .superscript(base: [.symbol("x")], script: [.number("2")])
        ])
        var host = try makeHost(formula: formula, scope: scope, parameter: x, session: "script-navigation")
        let baseCaret = try formula.position(at: FormulaAddress(
            path: [.item(0), .scriptBase],
            location: .sequenceGap(0)
        ))
        _ = try host.handle(.selectionChange(.caret(baseCaret)))

        #expect(try host.moveVertically(.up))
        guard case .caret(let exponentCaret) = host.selection else {
            Issue.record("Up should move from the script base to its exponent")
            return
        }
        #expect(Array(exponentCaret.address.path.prefix(2)) == [.item(0), .superscriptContent])

        #expect(try host.moveVertically(.down))
        guard case .caret(let returnedCaret) = host.selection else {
            Issue.record("Down should move from the exponent to its base")
            return
        }
        #expect(Array(returnedCaret.address.path.prefix(2)) == [.item(0), .scriptBase])
    }

    @Test func staleFunctionDefinitionBasisCannotDeleteAReplacedDefinition() throws {
        let (scope, x) = try scopeWithX()
        let initial = try Formula(content: [.symbol("x")])
        var host = try makeHost(formula: initial, scope: scope, parameter: x, session: "stale-delete")
        let staleBasis = try #require(host.functionDefinitionBasis)
        let operation = try proposal(from: host.handle(.explicitVirtualKey(.insertOperation("+"))))
        _ = host.resolve(operation)
        _ = try host.handle(.typedGrapheme("1"))
        let one = try proposal(from: host.handle(.boundary(.explicitCommit)))
        _ = host.resolve(one)
        #expect(throws: PlaneFunctionDefinitionHostError.staleFunctionDefinition) {
            try host.deleteFunction(basedOn: staleBasis)
        }
        #expect(host.acceptedFunctionDefinition != nil)
    }

    @Test func changingFunctionDomainConditionAdvancesFreshnessWithoutChangingFormula() throws {
        let (scope, x) = try scopeWithX()
        let formula = try Formula(content: [.symbol("x")])
        var host = try makeHost(formula: formula, scope: scope, parameter: x, session: "condition-revision")
        let oldBasis = try #require(host.functionDefinitionBasis)
        let condition = Condition.comparison(.greaterThan, .symbol(x), .number(try ExactNumber(numerator: 0)))

        let newBasis = try host.updateDomainCondition(condition, basedOn: oldBasis)

        #expect(newBasis.identity == oldBasis.identity)
        #expect(newBasis.revision > oldBasis.revision)
        #expect(host.functionDefinitionBasis == newBasis)
        #expect(host.downstreamInput?.domainCondition == condition)
        #expect(host.currentEditingFormula == formula)
        #expect(host.acceptedFunctionDefinition?.output == .symbol(x))
    }

    private func makeHost(
        formula: Formula,
        scope: SymbolScope,
        parameter: Symbol,
        session: String
    ) throws -> PlaneFunctionDefinitionHost {
        try PlaneFunctionDefinitionHost(
            projection: formula,
            scope: scope,
            parameter: parameter,
            domainCondition: nil,
            functionIdentity: FunctionDefinitionIdentity(rawValue: UUID()),
            sessionIdentity: AuthoringSessionIdentity(rawValue: session),
            objectIdentity: AuthoringObjectIdentity(rawValue: "function-\(session)"),
            metrics: metrics,
            layoutRequest: layoutRequest
        )
    }

    private func scopeWithX() throws -> (SymbolScope, Symbol) {
        let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
        return (scope, try scope.symbol(for: declaration))
    }

    private func wholeFormulaSelection(_ formula: Formula) throws -> FormulaSelection {
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        return FormulaSelection(anchor: start, focus: end)
    }

    private func replaceWholeFormulaWithSymbol(_ name: String, in host: inout PlaneFunctionDefinitionHost) throws {
        let range = try wholeFormulaSelection(host.currentEditingFormula)
        _ = try host.handle(.selectionChange(.range(range)))
        _ = try host.handle(.typedGrapheme(Character(name)))
        let proposal = try proposal(from: host.handle(.boundary(.explicitCommit)))
        guard case .editingFormulaRetained(_, _, _, _, _, let layout) = host.resolve(proposal) else {
            Issue.record("Symbol candidate should retain the current definition when not accepted")
            return
        }
        assertUpdatedLayout(layout, for: host.currentEditingFormula)
    }

    private func proposal(from result: FormulaAuthoringEventResult) throws -> FormulaAuthoringProposal {
        guard case .proposal(let proposal, _) = result else {
            throw HostTestError.expectedProposal
        }
        return proposal
    }

    private func assertUpdatedLayout(_ result: PlaneFunctionLayoutRefresh, for formula: Formula) {
        guard case .updated(let plan) = result else {
            Issue.record("Each accepted Formula edit should synchronously produce a LayoutPlan")
            return
        }
        #expect(plan.formulaBasis == formula.basis)
    }

    private func originalBasisOutput(x: Symbol) -> Expr {
        .binary(.power, .symbol(x), .number(try! ExactNumber(decimalLexeme: "2")))
    }
}

private extension PlaneFunctionCandidateStatus {
    var isIncomplete: Bool {
        if case .incomplete = self { return true }
        return false
    }

    var isUnresolved: Bool {
        if case .unresolved = self { return true }
        return false
    }

    var isAmbiguous: Bool {
        if case .ambiguous = self { return true }
        return false
    }

    var isUnsupported: Bool {
        if case .unsupported = self { return true }
        return false
    }

    var isConditionWhereExpressionRequired: Bool {
        if case .conditionWhereExpressionRequired = self { return true }
        return false
    }
}

private enum HostTestError: Error {
    case expectedProposal
}
