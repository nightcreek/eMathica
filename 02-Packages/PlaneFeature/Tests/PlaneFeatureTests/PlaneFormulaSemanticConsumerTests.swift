import DocumentModel
import Formula
import FormulaUI
import MathSemantics
import PlaneFeature
import Testing

@Suite("Plane Formula semantic consumer first slice")
struct PlaneFormulaSemanticConsumerTests {
    private let metrics = FixedLayoutMetrics()
    private let request = LayoutRequest(availableWidth: 480)

    @Test func expressionNotationFixturesCommitAsMathSemanticsValues() throws {
        let (scope, x, a) = try scopeWithXAndA()
        let fixtures: [(String, [FormulaNode])] = [
            ("x", [.symbol("x")]),
            ("x+1", [.symbol("x"), .operation("+"), .number("1")]),
            ("2*x", [.number("2"), .operation("*"), .symbol("x")]),
            ("a*x", [.symbol("a"), .operation("*"), .symbol("x")]),
            ("fraction", [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])]),
            ("sqrt", [.squareRoot(radicand: [.symbol("x")])]),
            ("sqrt(-1)", [.squareRoot(radicand: [.operation("-"), .number("1")])]),
            ("power", [.superscript(base: [.symbol("x")], script: [.number("2")])]),
            ("1/0", [.fraction(numerator: [.number("1")], denominator: [.number("0")])]),
            ("pi", [.pi]),
            ("sin", [.sine(argument: [.symbol("x")])]),
            ("cos", [.cosine(argument: [.symbol("x")])]),
        ]

        for (name, nodes) in fixtures {
            let formula = try Formula(content: nodes)
            guard case .expression(let initial) = formula.interpret(as: .expression, in: scope) else {
                Issue.record("Fixture \(name) did not interpret as Expr")
                continue
            }
            if name == "a*x" {
                #expect(try initial.expression.symbols().map(\.declarationIdentity) == [a.declarationIdentity, x.declarationIdentity])
            }
            var host = try PlaneExpressionHost(
                committedExpression: initial.expression,
                projection: formula,
                scope: scope,
                sessionIdentity: AuthoringSessionIdentity(rawValue: "session-\(name)"),
                objectIdentity: AuthoringObjectIdentity(rawValue: "plane-expression-\(name)")
            )
            let initialRevision = host.domainRevision
            let trackedPosition = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))

            let operatorProposal = try proposal(
                from: host.handle(.explicitVirtualKey(.insertOperation("+")))
            )
            guard case .editingCandidateRetained(let incomplete, let mapping) = host.resolve(operatorProposal) else {
                Issue.record("The temporary trailing operator should remain an editing candidate")
                continue
            }
            #expect(incomplete.category == .incomplete)
            #expect(mapping.sourceBasis == formula.basis)
            #expect(mapping.targetBasis == host.editingProjection.basis)
            if let mapped = mapping.map(trackedPosition) {
                #expect(try host.editingProjection.position(at: mapped.address) == mapped)
            } else {
                Issue.record("An untouched source position should survive appending an operator")
            }
            #expect(host.committedExpression == initial.expression)
            #expect(host.domainRevision == initialRevision)

            let numberSourceBasis = host.editingProjection.basis
            let numberProposal = try typedProposal("1", in: &host)
            guard case .committed(let committed, let revision, let completedMapping) = host.resolve(numberProposal) else {
                Issue.record("Fixture \(name) did not commit after completing the expression")
                continue
            }
            #expect(completedMapping.sourceBasis == numberSourceBasis)
            #expect(completedMapping.targetBasis == host.editingProjection.basis)
            #expect(revision > initialRevision)
            #expect(committed == host.committedExpression)
            guard case .expression(let confirmed) = host.editingProjection.interpret(as: .expression, in: scope) else {
                Issue.record("Confirmed Formula projection for \(name) should still interpret")
                continue
            }
            #expect(confirmed.expression == committed)
            #expect(confirmed.basis == host.editingProjection.basis)
            #expect(confirmed.scopeBasis == scope.basis)
        }
    }

    @Test func explicitPiAndSineTemplatesProduceTypedSemanticValues() throws {
        let (scope, x, _) = try scopeWithXAndA()
        let initial = try Formula(content: [.symbol("x")])
        let selection = try wholeFormulaSelection(initial)
        var sineHost = try makeHost(
            formula: initial,
            scope: scope,
            expression: .symbol(x),
            selection: .range(selection),
            session: "typed-sine"
        )
        let oldPlan = try sineHost.makeLayoutPlan(metrics: metrics, request: request)

        let template = try proposal(from: sineHost.handle(.explicitVirtualKey(.sineTemplate)))
        guard case .committed(let wrappedSine, _, _) = sineHost.resolve(template) else {
            Issue.record("The selected expression should be moved into the sine argument and committed")
            return
        }
        #expect(wrappedSine == .sine(.symbol(x)))
        #expect(sineHost.committedExpression == .sine(.symbol(x)))
        #expect(sineHost.editingProjection.content == [.sine(argument: [.symbol("x")])])
        #expect(throws: LayoutPlanError.stalePlan) {
            try oldPlan.hitTest(
                LayoutPoint(x: oldPlan.bounds.midX, y: oldPlan.bounds.midY),
                formula: sineHost.editingProjection,
                metrics: metrics,
                request: request
            )
        }
        var piHost = try makeHost(
            formula: initial,
            scope: scope,
            expression: .symbol(x),
            selection: .range(selection),
            session: "typed-pi"
        )
        let piProposal = try proposal(from: piHost.handle(.explicitVirtualKey(.insertPi)))
        guard case .committed(.pi, _, _) = piHost.resolve(piProposal) else {
            Issue.record("The explicit π key should commit the typed pi constant")
            return
        }
        #expect(piHost.editingProjection.content == [.pi])
    }

    @Test func incompleteCandidateAdvancesProjectionButDoesNotReplaceCommittedExpr() throws {
        let (scope, symbol, _) = try scopeWithXAndA()
        let formula = try Formula(content: [.symbol("x")])
        var host = try makeHost(formula: formula, scope: scope, expression: .symbol(symbol))
        let initialRevision = host.domainRevision

        let proposal = try proposal(from: host.handle(.explicitVirtualKey(.insertOperation("+"))))
        guard case .editingCandidateRetained(let diagnostic, _) = host.resolve(proposal) else {
            Issue.record("Incomplete Formula should be retained only as an editing projection")
            return
        }
        #expect(diagnostic.category == .incomplete)
        #expect(host.committedExpression == .symbol(symbol))
        #expect(host.domainRevision == initialRevision)
        #expect(host.editingProjection.content == [.symbol("x"), .operation("+")])
        #expect(host.hasUncommittedSemanticCandidate)
    }

    @Test func conditionCandidateIsNeverCoercedIntoExprAndDiagnosticMapsToLayout() throws {
        let (scope, symbol, _) = try scopeWithXAndA()
        let initial = try Formula(content: [.symbol("x")])
        let range = try wholeFormulaSelection(initial)
        var host = try makeHost(
            formula: initial,
            scope: scope,
            expression: .symbol(symbol),
            selection: .range(range)
        )
        let initialRevision = host.domainRevision

        // Comparison templates are condition constructors, not wrappers for arbitrary
        // selected expression sequences. Clear the selection first, then build the
        // condition in its own Formula branches.
        let clear = try proposal(from: host.handle(.backspace))
        guard case .editingCandidateRetained = host.resolve(clear) else {
            Issue.record("Clearing the selected expression should keep the committed Expr")
            return
        }
        let comparison = try proposal(
            from: host.handle(.explicitVirtualKey(.comparisonTemplate(.greaterThan)))
        )
        guard case .editingCandidateRetained(let emptyDiagnostic, _) = host.resolve(comparison) else {
            Issue.record("Empty comparison must remain an uncommitted Formula candidate")
            return
        }
        #expect(emptyDiagnostic.category == .typeMismatch || emptyDiagnostic.category == .incomplete)

        let leftProposal = try typedProposal("x", in: &host)
        guard case .editingCandidateRetained(_, _) = host.resolve(leftProposal) else {
            Issue.record("Condition notation must not enter the Expr field")
            return
        }

        let current = host.editingProjection
        let right = try current.position(at: FormulaAddress(
            path: [.item(0), .conditionRight],
            location: .sequenceGap(0)
        ))
        _ = try host.handle(.selectionChange(.caret(right)))
        let rightProposal = try typedProposal("0", in: &host)
        guard case .editingCandidateRetained(let typeDiagnostic, _) = host.resolve(rightProposal) else {
            Issue.record("Comparison must remain a Condition candidate, not become a truthy Expr")
            return
        }

        #expect(typeDiagnostic.category == .typeMismatch)
        #expect(host.committedExpression == .symbol(symbol))
        #expect(host.domainRevision == initialRevision)
        guard case .condition(let conditionResult) = host.editingProjection.interpret(as: .condition, in: scope) else {
            Issue.record("The typed comparison should be valid in a Condition context")
            return
        }
        #expect(conditionResult.condition == .comparison(.greaterThan, .symbol(symbol), .number(try ExactNumber(decimalLexeme: "0"))))

        let plan = try host.makeLayoutPlan(metrics: metrics, request: request)
        let geometry = try plan.selectionGeometry(
            for: FormulaSelection(
                anchor: typeDiagnostic.source.selection.lower,
                focus: typeDiagnostic.source.selection.upper
            ),
            formula: host.editingProjection,
            metrics: metrics,
            request: request
        )
        #expect(!geometry.isEmpty)
    }

    @Test func unresolvedAndAmbiguousCandidatesKeepPreciseFormulaSources() throws {
        let emptyScope = SymbolScope()
        let initial = try Formula(content: [.number("1")])
        let one = try ExactNumber(decimalLexeme: "1")

        var unresolvedHost = try makeHost(
            formula: initial,
            scope: emptyScope,
            expression: .number(one),
            selection: .range(try wholeFormulaSelection(initial))
        )
        let unresolvedProposal = try typedProposal("x", in: &unresolvedHost)
        guard case .editingCandidateRetained(let unresolved, _) = unresolvedHost.resolve(unresolvedProposal) else {
            Issue.record("Unresolved identifier should not replace the committed Expr")
            return
        }
        #expect(unresolved.category == .unresolved)
        #expect(unresolvedHost.committedExpression == .number(one))

        let (scopeWithX, _, _) = try scopeWithXAndA()
        let (ambiguousScope, _) = try scopeWithX.addingDeclaration(named: "x")
        var ambiguousHost = try makeHost(
            formula: initial,
            scope: ambiguousScope,
            expression: .number(one),
            selection: .range(try wholeFormulaSelection(initial))
        )
        let ambiguousProposal = try typedProposal("x", in: &ambiguousHost)
        guard case .editingCandidateRetained(let ambiguous, _) = ambiguousHost.resolve(ambiguousProposal) else {
            Issue.record("Ambiguous identifier should not select an arbitrary declaration")
            return
        }
        #expect(ambiguous.category == .ambiguous)
        #expect(ambiguousHost.committedExpression == .number(one))

        for (host, diagnostic) in [(unresolvedHost, unresolved), (ambiguousHost, ambiguous)] {
            #expect(diagnostic.source.basis == host.editingProjection.basis)
            let plan = try host.makeLayoutPlan(metrics: metrics, request: request)
            let geometry = try plan.selectionGeometry(
                for: FormulaSelection(
                    anchor: diagnostic.source.selection.lower,
                    focus: diagnostic.source.selection.upper
                ),
                formula: host.editingProjection,
                metrics: metrics,
                request: request
            )
            #expect(!geometry.isEmpty)
        }
    }

    @Test func scopeBasisChangeRejectsAnInFlightProposal() throws {
        let (scope, symbol, _) = try scopeWithXAndA()
        let formula = try Formula(content: [.symbol("x")])
        var host = try makeHost(formula: formula, scope: scope, expression: .symbol(symbol))
        let proposal = try proposal(from: host.handle(.explicitVirtualKey(.insertOperation("+"))))
        let (newScope, _) = try scope.addingDeclaration(named: "b")
        try host.updateScope(newScope)

        guard case .stale(.scopeBasis) = host.resolve(proposal) else {
            Issue.record("An in-flight Formula interpretation must be rejected after scope revision")
            return
        }
        #expect(host.committedExpression == .symbol(symbol))
        #expect(host.editingProjection == formula)
        #expect(host.domainRevision == .initial)
    }

    @Test func externalDomainReplacementInvalidatesLateFormulaReply() throws {
        let (scope, symbol, _) = try scopeWithXAndA()
        let formula = try Formula(content: [.symbol("x")])
        var host = try makeHost(formula: formula, scope: scope, expression: .symbol(symbol))
        let lateProposal = try proposal(from: host.handle(.explicitVirtualKey(.insertOperation("+"))))

        let piFormula = try Formula(content: [.pi])
        #expect(try host.replaceCommittedExpression(with: .pi, projection: piFormula, scope: scope).revision > .initial)
        guard case .ignored = host.resolve(lateProposal) else {
            Issue.record("A reply from the previous domain revision must be ignored")
            return
        }
        #expect(host.committedExpression == .pi)
        #expect(host.editingProjection == piFormula)
        #expect(host.domainRevision > .initial)
    }

    @Test func objectSwitchAndCloseDoNotReviveOldProposal() throws {
        let (scope, symbol, _) = try scopeWithXAndA()
        let formula = try Formula(content: [.symbol("x")])
        var host = try makeHost(formula: formula, scope: scope, expression: .symbol(symbol))
        let oldProposal = try proposal(from: host.handle(.explicitVirtualKey(.insertOperation("+"))))

        let oneFormula = try Formula(content: [.number("1")])
        try host.switchObject(
            to: .number(try ExactNumber(decimalLexeme: "1")),
            projection: oneFormula,
            scope: scope,
            objectIdentity: AuthoringObjectIdentity(rawValue: "other-expression")
        )
        guard case .ignored = host.resolve(oldProposal) else {
            Issue.record("A previous object proposal must not affect the switched expression")
            return
        }
        #expect(host.committedExpression == .number(try ExactNumber(decimalLexeme: "1")))
        #expect(host.editingProjection == oneFormula)

        let currentProposal = try proposal(from: host.handle(.explicitVirtualKey(.insertOperation("+"))))
        host.close()
        guard case .ignored = host.resolve(currentProposal) else {
            Issue.record("A closed session must ignore its delayed reply")
            return
        }
        #expect(host.committedExpression == .number(try ExactNumber(decimalLexeme: "1")))
    }

    @Test func interpretationAndSourceMapBecomeStaleWithFormulaOrScope() throws {
        let (scope, _, _) = try scopeWithXAndA()
        let formula = try Formula(content: [.number("1")])
        guard case .expression(let interpretation) = formula.interpret(as: .expression, in: scope) else {
            Issue.record("Fixture should interpret")
            return
        }
        let changedFormula = try Formula(content: [.number("2")])
        #expect(!interpretation.isCurrent(for: changedFormula, in: scope))
        #expect(throws: FormulaSourceMappingError.staleBasis) {
            try interpretation.sourceMap.ranges(for: [], in: changedFormula, scope: scope)
        }

        let (changedScope, _) = try scope.addingDeclaration(named: "z")
        #expect(!interpretation.isCurrent(for: formula, in: changedScope))
        #expect(throws: FormulaSourceMappingError.staleScopeBasis) {
            try interpretation.sourceMap.ranges(for: [], in: formula, scope: changedScope)
        }
    }

    @Test func subscriptNotationIsExplicitlyUnsupportedByExpressionInterpretation() throws {
        let (scope, _, _) = try scopeWithXAndA()
        let formula = try Formula(content: [
            .subscripted(base: [.symbol("x")], script: [.number("1")]),
        ])
        guard case .failure(let diagnostic) = formula.interpret(as: .expression, in: scope) else {
            Issue.record("Subscript notation must not be guessed as power or a function argument")
            return
        }
        #expect(diagnostic.category == .unsupported)
        #expect(diagnostic.reason == .unsupportedSubscript)
        #expect(diagnostic.source.basis == formula.basis)
    }

    private func makeHost(
        formula: Formula,
        scope: SymbolScope,
        expression: Expr,
        selection: AuthoringSelectionState? = nil,
        session: String = "plane-session",
        object: String = "plane-expression"
    ) throws -> PlaneExpressionHost {
        try PlaneExpressionHost(
            committedExpression: expression,
            projection: formula,
            scope: scope,
            sessionIdentity: AuthoringSessionIdentity(rawValue: session),
            objectIdentity: AuthoringObjectIdentity(rawValue: object),
            shortcutPolicy: .identifierPriority,
            initialSelection: selection
        )
    }

    private func scopeWithXAndA() throws -> (SymbolScope, Symbol, Symbol) {
        var scope = SymbolScope()
        let (withX, xDeclaration) = try scope.addingDeclaration(named: "x")
        scope = withX
        let (withA, aDeclaration) = try scope.addingDeclaration(named: "a")
        scope = withA
        guard case .unique(let x) = scope.lookup(named: "x"),
              case .unique(let a) = scope.lookup(named: "a") else {
            throw TestSetupError.invalidScope
        }
        #expect(x.declarationIdentity == xDeclaration.identity)
        #expect(a.declarationIdentity == aDeclaration.identity)
        return (scope, x, a)
    }

    private func wholeFormulaSelection(_ formula: Formula) throws -> FormulaSelection {
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        return FormulaSelection(anchor: start, focus: end)
    }

    private func typedProposal(
        _ character: Character,
        in host: inout PlaneExpressionHost
    ) throws -> FormulaAuthoringProposal {
        _ = try host.handle(.typedGrapheme(character))
        return try proposal(from: host.handle(.boundary(.explicitCommit)))
    }

    private func proposal(from result: FormulaAuthoringEventResult) throws -> FormulaAuthoringProposal {
        guard case .proposal(let proposal, _) = result else {
            throw TestSetupError.expectedProposal
        }
        return proposal
    }
}

private enum TestSetupError: Error {
    case invalidScope
    case expectedProposal
}
