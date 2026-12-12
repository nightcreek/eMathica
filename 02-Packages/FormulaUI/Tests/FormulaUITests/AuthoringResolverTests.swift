import Formula
import MathSemantics
import FormulaUI
import Testing

@Suite("FormulaUI authoring resolver")
struct AuthoringResolverTests {
    @Test func ambiguousSinWaitsAndSinhProducesOneAcceptedProposal() throws {
        var session = try makeSession(policy: .shortcutPriority)
        for character in "sin" {
            guard case .preview = try session.handle(.typedGrapheme(character)) else {
                Issue.record("sin must remain transient while sinh is a longer candidate")
                return
            }
        }
        #expect(session.acceptedFormula.content.isEmpty)
        #expect(session.pendingProposalIdentity == nil)
        #expect(session.activeRunText == "sin")

        guard case .proposal(let proposal, _) = try session.handle(.typedGrapheme("h")) else {
            Issue.record("sinh should seal exactly once")
            return
        }
        #expect(proposal.kind == .namedOperator)
        #expect(proposal.source == .typedText)
        #expect(session.acceptedFormula.basis == proposal.sourceBasis)
        guard case .backpressured = try session.handle(.typedGrapheme("x")) else {
            Issue.record("a second event must not create another in-flight proposal")
            return
        }
        _ = try accept(proposal, in: &session)
        #expect(session.acceptedFormula.content == [.operation("sinh")])
        #expect(session.acceptedFormula.basis != proposal.sourceBasis)
        #expect(session.pendingProposalIdentity == nil)
        #expect(session.activeRunText == nil)
    }

    @Test func arcsinUsesNamedOperatorCategory() throws {
        var session = try makeSession(policy: .shortcutPriority)
        guard let proposal = try typeUntilProposal("arcsin", in: &session) else {
            Issue.record("arcsin should resolve as a named operator")
            return
        }
        #expect(proposal.kind == .namedOperator)
        _ = try accept(proposal, in: &session)
        #expect(session.acceptedFormula.content == [.operation("arcsin")])
    }

    @Test func boundarySealsSinAndIncompatibleTailSharesOneProposal() throws {
        var boundarySession = try makeSession(policy: .shortcutPriority)
        try type("sin", into: &boundarySession)
        guard case .proposal(let sinProposal, _) = try boundarySession.handle(.boundary(.space)) else {
            Issue.record("boundary should seal sin")
            return
        }
        _ = try accept(sinProposal, in: &boundarySession)
        #expect(boundarySession.acceptedFormula.content == [.operation("sin")])

        var tailSession = try makeSession(policy: .shortcutPriority)
        try type("sin", into: &tailSession)
        guard case .proposal(let combined, _) = try tailSession.handle(.typedGrapheme("x")) else {
            Issue.record("an incompatible tail should seal the run as one edit")
            return
        }
        _ = try accept(combined, in: &tailSession)
        #expect(tailSession.acceptedFormula.content == [.operation("sin"), .symbol("x")])
    }

    @Test func identifierConflictsRemainPolicyParameterized() throws {
        let cases: [(AuthoringShortcutPolicy, String, [FormulaNode])] = [
            (.shortcutPriority, "abc", [.symbol("a"), .symbol("b"), .symbol("c")]),
            (.identifierPriority, "abc", [.symbol("abc")]),
            (.shortcutPriority, "sinx", [.operation("sin"), .symbol("x")]),
            (.identifierPriority, "sinx", [.symbol("sinx")]),
            (.shortcutPriority, "sine", [.operation("sin"), .symbol("e")]),
            (.identifierPriority, "sine", [.symbol("sine")]),
        ]

        for (policy, spelling, expected) in cases {
            var session = try makeSession(policy: policy)
            var proposal: FormulaAuthoringProposal?
            for character in spelling {
                if case .proposal(let emitted, _) = try session.handle(.typedGrapheme(character)) {
                    proposal = emitted
                    break
                }
            }
            if proposal == nil,
               case .proposal(let emitted, _) = try session.handle(.boundary(.explicitCommit)) {
                proposal = emitted
            }
            guard let proposal else {
                Issue.record("expected a sealed proposal for \(spelling)")
                continue
            }
            _ = try accept(proposal, in: &session)
            #expect(session.acceptedFormula.content == expected)
        }
    }

    @Test func backspaceEditsPendingShortcutSpellingWithoutCommitting() throws {
        var session = try makeSession(policy: .shortcutPriority)
        try type("sin", into: &session)
        guard case .preview("si") = try session.handle(.backspace) else {
            Issue.record("Backspace should edit the transient spelling")
            return
        }
        #expect(session.activeRunText == "si")
        guard case .proposal(let proposal, _) = try session.handle(.boundary(.space)) else {
            Issue.record("boundary should seal the remaining ordinary spelling")
            return
        }
        _ = try accept(proposal, in: &session)
        #expect(session.acceptedFormula.content == [.symbol("s"), .symbol("i")])
    }

    @Test func backspaceCreatesDeleteProposalForSelectedFormulaRange() throws {
        let formula = try Formula(content: [.symbol("x")])
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        var session = try makeSession(
            formula: formula,
            policy: .identifierPriority
        )
        _ = try session.handle(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))

        guard case .proposal(let proposal, _) = try session.handle(.backspace) else {
            Issue.record("Backspace over a selected Formula range should create a host proposal")
            return
        }
        guard case .delete = proposal.edit else {
            Issue.record("Selected-range backspace should preserve delete semantics")
            return
        }
        let result = try formula.apply(proposal.edit)
        _ = session.receive(.accepted(
            identity: proposal.identity,
            sourceBasis: proposal.sourceBasis,
            result: result
        ))
        #expect(session.acceptedFormula.content.isEmpty)
    }

    @Test func backspaceAtVisualStartOfPowerBaseDeletesPrecedingOperatorOnce() throws {
        let power = FormulaNode.superscript(base: [.symbol("x")], script: [.number("2")])
        let formula = try Formula(content: [.typedOperation(.subtract), power, .typedOperation(.add), .symbol("y")])
        let start = try formula.position(at: .init(path: [.item(1), .scriptBase], location: .sequenceGap(0)))
        var session = try makeSession(formula: formula, caret: start, policy: .identifierPriority)
        guard case .proposal(let proposal, _) = try session.handle(.backspace) else {
            Issue.record("A single backspace must delete the preceding minus")
            return
        }
        _ = try accept(proposal, in: &session)
        #expect(session.acceptedFormula.content == [power, .typedOperation(.add), .symbol("y")])
        #expect(session.selection == .caret(try session.acceptedFormula.position(at: .init(location: .sequenceGap(0)))))
    }

    @Test func backspaceSkipsNestedCoincidentBasesAndStopsAtTrueDocumentStart() throws {
        let inner = FormulaNode.superscript(base: [.symbol("x")], script: [.number("2")])
        let nested = FormulaNode.superscript(base: [inner], script: [.number("3")])
        let formula = try Formula(content: [.typedOperation(.subtract), nested])
        let start = try formula.position(at: .init(path: [.item(1), .scriptBase, .item(0), .scriptBase], location: .sequenceGap(0)))
        var session = try makeSession(formula: formula, caret: start, policy: .identifierPriority)
        guard case .proposal(let proposal, _) = try session.handle(.backspace) else {
            Issue.record("Nested coincident edges must not consume a keypress")
            return
        }
        _ = try accept(proposal, in: &session)
        #expect(session.acceptedFormula.content == [nested])
        guard case .noChange = try session.handle(.backspace) else {
            Issue.record("Backspace at the true start should do nothing")
            return
        }
    }

    @Test func backspaceDoesNotDeleteAcrossTrueBranchBoundaries() throws {
        let f = FormulaNode.fraction(numerator: [.symbol("a")], denominator: [.symbol("b")])
        let p = FormulaNode.superscript(base: [.symbol("x")], script: [.number("2")])
        for (node, branch) in [(f,FormulaPathComponent.denominator),(p,.superscriptContent)] {
            let formula = try Formula(content: [node])
            let start = try formula.position(at: .init(path: [.item(0), branch], location: .sequenceGap(0)))
            var session = try makeSession(formula: formula, caret: start, policy: .identifierPriority)
            guard case .selectionChanged = try session.handle(.backspace) else {
                Issue.record("A visibly distinct math branch must not delete its neighbor as a side effect")
                continue
            }
            #expect(session.acceptedFormula.content == [node])
        }
    }

    @Test func backspaceRemovesAnEmptyComparisonInsertedByTheEqualityKey() throws {
        let formula = try Formula(content: [.condition(.comparison(.equal, lhs: [], rhs: []))])
        let caret = try formula.position(at: FormulaAddress(
            path: [.item(0), .conditionLeft], location: .sequenceGap(0)
        ))
        var session = try makeSession(formula: formula, policy: .identifierPriority)
        _ = try session.handle(.selectionChange(.caret(caret)))

        guard case .proposal(let proposal, _) = try session.handle(.backspace) else {
            Issue.record("Deleting an empty equality relation should create a FormulaUI proposal")
            return
        }
        _ = try accept(proposal, in: &session)
        #expect(session.acceptedFormula.content.isEmpty)
    }

    @Test func piExplicitKeyAndSquareRootPlacementUseAcceptedFormula() throws {
        var session = try makeSession(policy: .shortcutPriority)
        guard let piProposal = try typeUntilProposal("pi", in: &session) else {
            Issue.record("pi should resolve on its final grapheme")
            return
        }
        _ = try accept(piProposal, in: &session)
        #expect(session.acceptedFormula.content == [.symbol("π")])

        guard case .proposal(let explicitPi, _) = try session.handle(.explicitVirtualKey(.insertSymbol("π"))) else {
            Issue.record("explicit pi key should bypass a character run")
            return
        }
        _ = try accept(explicitPi, in: &session)
        #expect(session.acceptedFormula.content == [.symbol("π"), .symbol("π")])

        var rootSession = try makeSession(policy: .shortcutPriority)
        guard let rootProposal = try typeUntilProposal("sqrt", in: &rootSession) else {
            Issue.record("sqrt should create a proposal")
            return
        }
        let rootReceipt = try accept(rootProposal, in: &rootSession)
        guard case .accepted(.placed(let radicandCaret)) = rootReceipt else {
            Issue.record("accepted root should place the caret in its validated radicand slot")
            return
        }
        #expect(radicandCaret.address.path == [.item(0), .radicand, .item(0), .slotContent])
        #expect(radicandCaret.address.location == .sequenceGap(0))

        try type("x", into: &rootSession)
        guard case .proposal(let xProposal, _) = try rootSession.handle(.boundary(.space)) else {
            Issue.record("the first post-accept character should remain available in the radicand")
            return
        }
        _ = try accept(xProposal, in: &rootSession)
        #expect(rootSession.acceptedFormula.content == [
            .squareRoot(radicand: [.slot(role: .radicand, content: [.symbol("x")])]),
        ])
    }

    @Test func explicitRootKeyUsesValidatedPlacementAndExplicitCaret() throws {
        var session = try makeSession(policy: .identifierPriority)
        guard case .proposal(let proposal, _) = try session.handle(.explicitVirtualKey(.squareRoot)) else {
            Issue.record("explicit root key should create a typed structural proposal")
            return
        }
        guard case .accepted(.placed(let position)) = try accept(proposal, in: &session) else {
            Issue.record("explicit root should enter its empty radicand only after acceptance")
            return
        }
        #expect(try session.acceptedFormula.position(at: position.address) == position)
    }

    @Test func explicitTypedActionsCreateCanonicalNodesAndPlaceBranchesAfterAcceptance() throws {
        let cases: [(ExplicitFormulaKeyCommand, FormulaNode, [FormulaPathComponent]?)] = [
            (.insertPi, .pi, nil),
            (.sineTemplate, .sine(argument: []), [.sineArgument]),
            (.cosineTemplate, .cosine(argument: []), [.cosineArgument]),
            (.comparisonTemplate(.lessThanOrEqual), .condition(.comparison(.lessThanOrEqual, lhs: [], rhs: [])), [.conditionLeft]),
            (.allOfTemplate, .condition(.allOf([])), [.conditionItems]),
            (.isDefinedTemplate, .condition(.isDefined([])), [.conditionExpression]),
            (.squareRoot, .squareRoot(radicand: [.slot(role: .radicand, content: [])]), [.radicand, .item(0), .slotContent]),
            (.groupTemplate(.parentheses), .group(delimiter: .parentheses, content: []), [.groupContent]),
            (.superscriptTemplate, .superscript(base: [], script: []), [.scriptBase]),
            (.subscriptTemplate, .subscripted(base: [], script: []), [.scriptBase]),
        ]

        for (command, expectedNode, expectedBranch) in cases {
            var session = try makeSession(policy: .identifierPriority)
            let sourceFormula = session.acceptedFormula
            guard case .proposal(let proposal, _) = try session.handle(.explicitVirtualKey(command)) else {
                Issue.record("explicit typed action must produce a host proposal")
                continue
            }
            #expect(proposal.source == .explicitVirtualKey)
            #expect(proposal.kind == .explicitCommand)
            #expect(session.acceptedFormula == sourceFormula)
            #expect(session.acceptedFormula.basis == proposal.sourceBasis)

            let receipt = try accept(proposal, in: &session)
            #expect(session.acceptedFormula.content == [expectedNode])
            if let expectedBranch {
                guard case .accepted(.placed(let position)) = receipt else {
                    Issue.record("accepted typed template should enter its validated branch")
                    continue
                }
                #expect(position.address.path == [.item(0)] + expectedBranch)
                #expect(position.address.location == .sequenceGap(0))
                #expect(try session.acceptedFormula.position(at: position.address) == position)
            } else {
                guard case .accepted(.notRequested) = receipt else {
                    Issue.record("atomic pi has no inner branch placement")
                    continue
                }
            }
        }
    }

    @Test func superscriptTemplateWrapsSelectedTopLevelFormulaAsPowerBase() throws {
        let formula = try Formula(content: [.symbol("x")])
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        var session = try makeSession(
            formula: formula,
            caret: start,
            policy: .identifierPriority
        )
        _ = try session.handle(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))

        guard case .proposal(let proposal, _) = try session.handle(.explicitVirtualKey(.superscriptTemplate)) else {
            Issue.record("The superscript command should create a typed Formula proposal")
            return
        }
        let receipt = try accept(proposal, in: &session)
        #expect(session.acceptedFormula.content == [.superscript(base: [.symbol("x")], script: [])])
        guard case .accepted(.placed(let caret)) = receipt else {
            Issue.record("A wrapped power should place input in its exponent branch")
            return
        }
        #expect(caret.address.path == [.item(0), .superscriptContent])
    }

    @Test func superscriptTemplateWrapsNestedSameSequenceSelection() throws {
        let formula = try Formula(content: [.group(delimiter: .parentheses, content: [.symbol("x")])])
        let start = try formula.position(at: FormulaAddress(path: [.item(0), .groupContent], location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(path: [.item(0), .groupContent], location: .sequenceGap(1)))
        var session = try makeSession(formula: formula, policy: .identifierPriority)
        _ = try session.handle(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))

        guard case .proposal(let proposal, _) = try session.handle(.explicitVirtualKey(.superscriptTemplate)) else {
            Issue.record("A nested same-sequence selection should be wrapped as a power base")
            return
        }
        #expect(session.acceptedFormula == formula)
        guard case .wrap(_, .superscript(exponent: [])) = proposal.edit else {
            Issue.record("Selection wrapping should be one typed Formula edit")
            return
        }
        guard case .accepted(.placed(let caret)) = try accept(proposal, in: &session) else {
            Issue.record("Power wrapping should put the caret in the exponent after host acceptance")
            return
        }
        #expect(session.acceptedFormula.content == [
            .group(delimiter: .parentheses, content: [
                .superscript(base: [.symbol("x")], script: []),
            ]),
        ])
        #expect(caret.address.path == [.item(0), .groupContent, .item(0), .superscriptContent])
    }

    @Test func collapsedScriptsBindPreviousItemInTheCurrentStructuralSequence() throws {
        let matrix = try FormulaTemplate(
            kind: .matrix(rows: 1, columns: 1, determinant: false),
            branches: [.init(.matrixCell(row: 0, column: 0), content: [.number("7")])]
        )
        let cases = try FormulaTemplate(
            kind: .piecewise(caseCount: 1),
            branches: [.init(.caseValue(0), content: [.squareRoot(radicand: [.symbol("r")])]),
                       .init(.caseCondition(0), content: [])]
        )
        let scenarios: [(Formula, FormulaAddress, ExplicitFormulaKeyCommand, Formula, FormulaAddress)] = [
            (
                try Formula(content: [.group(delimiter: .parentheses, content: [.symbol("x"), .number("1")])]),
                FormulaAddress(path: [.item(0), .groupContent], location: .sequenceGap(2)),
                .squareTemplate,
                try Formula(content: [.group(delimiter: .parentheses, content: [
                    .symbol("x"), .superscript(base: [.number("1")], script: [.number("2")]),
                ])]),
                FormulaAddress(path: [.item(0), .groupContent], location: .sequenceGap(2))
            ),
            (
                try Formula(content: [.fraction(numerator: [.symbol("a")], denominator: [.symbol("d")])]),
                FormulaAddress(path: [.item(0), .denominator], location: .sequenceGap(1)),
                .superscriptTemplate,
                try Formula(content: [.fraction(numerator: [.symbol("a")], denominator: [
                    .superscript(base: [.symbol("d")], script: []),
                ])]),
                FormulaAddress(path: [.item(0), .denominator, .item(0), .superscriptContent], location: .sequenceGap(0))
            ),
            (
                try Formula(content: [.squareRoot(radicand: [.symbol("r")])]),
                FormulaAddress(path: [.item(0), .radicand], location: .sequenceGap(1)),
                .subscriptTemplate,
                try Formula(content: [.squareRoot(radicand: [.subscripted(base: [.symbol("r")], script: [])])]),
                FormulaAddress(path: [.item(0), .radicand, .item(0), .subscriptContent], location: .sequenceGap(0))
            ),
            (
                try Formula(content: [.template(matrix)]),
                FormulaAddress(path: [.item(0), .templateBranch(.matrixCell(row: 0, column: 0))], location: .sequenceGap(1)),
                .squareTemplate,
                try Formula(content: [.template(FormulaTemplate(
                    kind: .matrix(rows: 1, columns: 1, determinant: false),
                    branches: [.init(.matrixCell(row: 0, column: 0), content: [
                        .superscript(base: [.number("7")], script: [.number("2")]),
                    ])]
                ))]),
                FormulaAddress(path: [.item(0), .templateBranch(.matrixCell(row: 0, column: 0))], location: .sequenceGap(1))
            ),
            (
                try Formula(content: [.template(cases)]),
                FormulaAddress(
                    path: [.item(0), .templateBranch(.caseValue(0)), .item(0), .radicand],
                    location: .sequenceGap(1)
                ),
                .superscriptTemplate,
                try Formula(content: [.template(FormulaTemplate(
                    kind: .piecewise(caseCount: 1),
                    branches: [
                        .init(.caseValue(0), content: [.squareRoot(radicand: [.superscript(base: [.symbol("r")], script: [])])]),
                        .init(.caseCondition(0), content: []),
                    ]
                ))]),
                FormulaAddress(
                    path: [.item(0), .templateBranch(.caseValue(0)), .item(0), .radicand, .item(0), .superscriptContent],
                    location: .sequenceGap(0)
                )
            ),
        ]

        for (formula, caretAddress, command, expectedFormula, expectedCaretAddress) in scenarios {
            let caret = try formula.position(at: caretAddress)
            var session = try makeSession(formula: formula, caret: caret, policy: .identifierPriority)
            guard case .proposal(let proposal, _) = try session.handle(.explicitVirtualKey(command)) else {
                Issue.record("A complete expression before a nested caret should be script-bindable")
                continue
            }
            let receipt = try accept(proposal, in: &session)
            #expect(session.acceptedFormula.content == expectedFormula.content)
            if case .accepted(.placed(let placed)) = receipt {
                #expect(placed.address == expectedCaretAddress)
                #expect(try session.acceptedFormula.position(at: placed.address) == placed)
            } else {
                Issue.record("Script insertion must return a valid caret placement")
            }
        }
    }

    @Test func collapsedScriptAtEmptyOrAfterOperatorInsertsAnEmptyBaseSafely() throws {
        for formula in [
            try Formula(),
            try Formula(content: [.symbol("x"), .typedOperation(.add)]),
            try Formula(content: [.group(delimiter: .parentheses, content: [.symbol("x"), .incomplete])]),
        ] {
            let caret = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
            var session = try makeSession(formula: formula, caret: caret, policy: .identifierPriority)
            guard case .proposal(let proposal, _) = try session.handle(.explicitVirtualKey(.squareTemplate)) else {
                Issue.record("Square at an unbindable location should remain a safe empty-base template")
                continue
            }
            _ = try accept(proposal, in: &session)
            #expect(session.acceptedFormula.content.last == .superscript(base: [], script: [.number("2")]))
        }
    }

    @Test func selectionWrappingUsesTemplateBranchRulesAndEntersFollowingBranch() throws {
        let selected: [FormulaNode] = [.symbol("x"), .typedOperation(.add), .number("1")]
        let source = try Formula(content: selected)
        let start = try source.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try source.position(at: FormulaAddress(location: .sequenceGap(3)))

        let scenarios: [(ExplicitFormulaKeyCommand, FormulaNode, [FormulaPathComponent])] = [
            (.fractionTemplate, .fraction(numerator: selected, denominator: []), [.denominator]),
            (.squareRoot, .squareRoot(radicand: selected), [.radicand]),
            (.groupTemplate(.braces), .group(delimiter: .braces, content: selected), [.groupContent]),
            (.sineTemplate, .sine(argument: selected), [.sineArgument]),
            (.insertTemplate(.application(.tangent)), .template(try FormulaTemplate(
                kind: .application(.tangent),
                branches: [.init(.argument, content: selected)]
            )), [.templateBranch(.argument)]),
            (.insertTemplate(.application(.minimum)), .template(try FormulaTemplate(
                kind: .application(.minimum),
                branches: [
                    .init(.component(0), content: selected),
                    .init(.component(1), content: [.incomplete]),
                ]
            )), [.templateBranch(.component(1))]),
            (.subscriptTemplate, .subscripted(base: selected, script: []), [.subscriptContent]),
        ]

        for (command, expectedNode, branchPath) in scenarios {
            var session = try makeSession(formula: source, policy: .identifierPriority)
            _ = try session.handle(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))
            guard case .proposal(let proposal, _) = try session.handle(.explicitVirtualKey(command)) else {
                Issue.record("\(String(describing: command)) should propose wrapping for a legal same-sequence selection")
                continue
            }
            guard case .accepted(.placed(let caret)) = try accept(proposal, in: &session) else {
                Issue.record("The wrapped template should place the caret in its next editable branch")
                continue
            }
            #expect(session.acceptedFormula.content == [expectedNode])
            #expect(caret.address.path == [.item(0)] + branchPath)
            #expect(caret.address.location == .sequenceGap(0))
        }
    }

    @Test func squareWrapKeepsSelectedExpressionAsBaseAndPlacesCaretAfterPower() throws {
        let formula = try Formula(content: [.symbol("x"), .typedOperation(.add), .number("1")])
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(3)))
        var session = try makeSession(formula: formula, policy: .identifierPriority)
        _ = try session.handle(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))

        guard case .proposal(let proposal, _) = try session.handle(.explicitVirtualKey(.squareTemplate)),
              case .accepted(.placed(let caret)) = try accept(proposal, in: &session) else {
            Issue.record("Square selection wrap should be accepted as a single template edit")
            return
        }
        #expect(session.acceptedFormula.content == [
            .superscript(base: [.symbol("x"), .typedOperation(.add), .number("1")], script: [.number("2")]),
        ])
        #expect(caret.address == FormulaAddress(location: .sequenceGap(1)))
    }

    @Test func crossBranchSelectionIsRejectedWithoutProposalOrFormulaChange() throws {
        let formula = try Formula(content: [
            .fraction(numerator: [.symbol("a")], denominator: [.symbol("b")]),
        ])
        let numeratorStart = try formula.position(at: FormulaAddress(path: [.item(0), .numerator], location: .sequenceGap(0)))
        let denominatorEnd = try formula.position(at: FormulaAddress(path: [.item(0), .denominator], location: .sequenceGap(1)))
        var session = try makeSession(formula: formula, policy: .identifierPriority)
        _ = try session.handle(.selectionChange(.range(FormulaSelection(anchor: numeratorStart, focus: denominatorEnd))))

        guard case .unhandled = try session.handle(.explicitVirtualKey(.fractionTemplate)) else {
            Issue.record("Cross-branch selection must be explicitly rejected")
            return
        }
        #expect(session.acceptedFormula == formula)
        #expect(session.pendingProposalIdentity == nil)
        guard case .range = session.selection else {
            Issue.record("Rejected selection must remain available for the user")
            return
        }
    }

    @Test func collapsedCaretKeepsExistingWrapPreviousExpressionPolicy() throws {
        let formula = try Formula(content: [.symbol("x")])
        let caret = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        var session = try makeSession(formula: formula, caret: caret, policy: .identifierPriority)

        guard case .proposal(let proposal, _) = try session.handle(.explicitVirtualKey(.fractionTemplate)) else {
            Issue.record("A collapsed caret after an expression should use the existing wrap-previous policy")
            return
        }
        #expect(session.acceptedFormula == formula)
        guard case .accepted(.placed(let numeratorCaret)) = try accept(proposal, in: &session) else {
            Issue.record("A wrapped fraction should place the next input in its denominator")
            return
        }
        #expect(session.acceptedFormula.content == [.fraction(numerator: [.symbol("x")], denominator: [])])
        #expect(numeratorCaret.address.path == [.item(0), .denominator])
    }

    @Test func namedOperatorAndOrdinaryCosTextRemainSeparateFromTypedApplication() throws {
        var sine = try makeSession(policy: .shortcutPriority)
        try type("sin", into: &sine)
        guard case .proposal(let sineProposal, _) = try sine.handle(.boundary(.explicitCommit)) else {
            Issue.record("typed sin remains the existing named-operator shortcut")
            return
        }
        _ = try accept(sineProposal, in: &sine)
        #expect(sine.acceptedFormula.content == [.operation("sin")])

        var cosineText = try makeSession(policy: .shortcutPriority)
        try type("cos", into: &cosineText)
        guard case .proposal(let textProposal, _) = try cosineText.handle(.boundary(.explicitCommit)) else {
            Issue.record("cos text should keep its existing ordinary-text behavior")
            return
        }
        _ = try accept(textProposal, in: &cosineText)
        #expect(cosineText.acceptedFormula.content == [.symbol("c"), .symbol("o"), .symbol("s")])
        #expect(cosineText.acceptedFormula.content != [.cosine(argument: [])])
    }

    @Test func acceptedTypedFunctionTemplateFlowsThroughFormulaToMathSemantics() throws {
        let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
        var session = try makeSession(policy: .identifierPriority)

        guard case .proposal(let templateProposal, _) = try session.handle(.explicitVirtualKey(.sineTemplate)) else {
            Issue.record("explicit sine template should propose a typed Formula node")
            return
        }
        #expect(session.acceptedFormula.content.isEmpty)
        guard case .accepted(.placed(let argumentCaret)) = try accept(templateProposal, in: &session) else {
            Issue.record("host acceptance should install the typed sine and enter its validated argument branch")
            return
        }
        #expect(try session.acceptedFormula.position(at: argumentCaret.address) == argumentCaret)

        try type("x", into: &session)
        guard case .proposal(let argumentProposal, _) = try session.handle(.boundary(.explicitCommit)) else {
            Issue.record("argument text must become a separate host proposal based on the accepted template basis")
            return
        }
        #expect(argumentProposal.sourceBasis == session.acceptedFormula.basis)
        _ = try accept(argumentProposal, in: &session)
        #expect(session.acceptedFormula.content == [.sine(argument: [.symbol("x")])])

        guard case .expression(let interpretation) = session.acceptedFormula.interpret(as: .expression, in: scope) else {
            Issue.record("accepted Formula should lower its explicit typed sine to MathSemantics")
            return
        }
        guard case .sine(.symbol(let symbol)) = interpretation.expression else {
            Issue.record("typed sine should produce an Expr.sine with the scoped declaration identity")
            return
        }
        #expect(symbol.name == "x")
        #expect(symbol.declarationIdentity == declaration.identity)
        #expect(interpretation.basis == session.acceptedFormula.basis)
        #expect(interpretation.isCurrent(for: session.acceptedFormula, in: scope))
        #expect(try interpretation.sourceMap.ranges(for: [.operand], in: session.acceptedFormula, scope: scope).count == 1)
    }

    @Test func numberRunIsRawAndExistingNumberEdgesDoNotMerge() throws {
        var session = try makeSession(policy: .shortcutPriority)
        try type("123", into: &session)
        #expect(session.acceptedFormula.content.isEmpty)
        guard case .proposal(let proposal, _) = try session.handle(.boundary(.explicitCommit)) else {
            Issue.record("boundary should seal one raw number run")
            return
        }
        #expect(proposal.kind == .numberRun)
        _ = try accept(proposal, in: &session)
        #expect(session.acceptedFormula.content == [.number("123")])

        let existing = try Formula(content: [.number("123")])
        let edgeCases: [(Int, [FormulaNode])] = [
            (0, [.number("4"), .number("123")]),
            (1, [.number("123"), .number("4")]),
        ]
        for (gap, expected) in edgeCases {
            let caret = try existing.position(at: FormulaAddress(location: .sequenceGap(gap)))
            var edgeSession = try makeSession(formula: existing, caret: caret, policy: .shortcutPriority)
            try type("4", into: &edgeSession)
            guard case .proposal(let edgeProposal, _) = try edgeSession.handle(.boundary(.space)) else {
                Issue.record("number boundary should create one proposal")
                continue
            }
            _ = try accept(edgeProposal, in: &edgeSession)
            #expect(edgeSession.acceptedFormula.content == expected)
        }

        let interior = try existing.position(at: FormulaAddress(path: [.item(0)], location: .leafOffset(2)))
        var interiorSession = try makeSession(formula: existing, caret: interior, policy: .shortcutPriority)
        try type("4", into: &interiorSession)
        guard case .proposal(let interiorProposal, _) = try interiorSession.handle(.boundary(.space)) else {
            Issue.record("number interior edit should create one proposal")
            return
        }
        _ = try accept(interiorProposal, in: &interiorSession)
        #expect(interiorSession.acceptedFormula.content == [.number("1243")])
    }

    @Test func decimalPointStaysInsideOneNumberRun() throws {
        var session = try makeSession(policy: .shortcutPriority)
        try type("0.25", into: &session)
        #expect(session.activeRunText == "0.25")

        guard case .proposal(let proposal, _) = try session.handle(.boundary(.explicitCommit)) else {
            Issue.record("A decimal number should seal as one Formula number")
            return
        }
        _ = try accept(proposal, in: &session)
        #expect(session.acceptedFormula.content == [.number("0.25")])

        var leadingDecimal = try makeSession(policy: .shortcutPriority)
        try type(".5", into: &leadingDecimal)
        guard case .proposal(let leadingProposal, _) = try leadingDecimal.handle(.boundary(.explicitCommit)) else {
            Issue.record("A leading decimal should remain one Formula number run")
            return
        }
        _ = try accept(leadingProposal, in: &leadingDecimal)
        #expect(leadingDecimal.acceptedFormula.content == [.number(".5")])
    }

    @Test func keypadDigitAfterCommittedNumberContinuesTheSameNumberRun() throws {
        let formula = try Formula(content: [
            .superscript(base: [.symbol("x")], script: [])
        ])
        let caret = try formula.position(at: FormulaAddress(
            path: [.item(0), .superscriptContent],
            location: .sequenceGap(0)
        ))
        var session = try makeSession(formula: formula, caret: caret, policy: .shortcutPriority)

        guard case .preview("2") = try session.handle(.typedGrapheme("2")),
              case .proposal(let firstDigit, _) = try session.handle(.boundary(.explicitCommit)) else {
            Issue.record("The first keypad digit should commit as the initial exponent")
            return
        }
        _ = try accept(firstDigit, in: &session)

        guard case .preview("20") = try session.handle(.typedGrapheme("0")) else {
            Issue.record("A keypad digit after a committed exponent should preview the full number run")
            return
        }
        guard case .proposal(let proposal, _) = try session.handle(.boundary(.explicitCommit)) else {
            Issue.record("The extended exponent number should seal as one Formula edit")
            return
        }
        _ = try accept(proposal, in: &session)
        #expect(session.acceptedFormula.content == [
            .superscript(base: [.symbol("x")], script: [.number("20")])
        ])
    }

    @Test func relationPrefixBackspaceAndContinuationAreSeparateRuns() throws {
        var session = try makeSession(policy: .shortcutPriority)
        guard case .preview("<") = try session.handle(.typedGrapheme("<")) else {
            Issue.record("less-than should wait as a relation prefix")
            return
        }
        guard case .proposal(let lessEqual, _) = try session.handle(.typedGrapheme("=")) else {
            Issue.record("<= should resolve as one relation proposal")
            return
        }
        _ = try accept(lessEqual, in: &session)
        #expect(session.acceptedFormula.content == [.operation("≤")])

        var canceled = try makeSession(policy: .shortcutPriority)
        _ = try canceled.handle(.typedGrapheme("<"))
        guard case .runCleared = try canceled.handle(.backspace) else {
            Issue.record("Backspace should cancel pending less-than")
            return
        }
        #expect(canceled.acceptedFormula.content.isEmpty)
        try type("x", into: &canceled)
        guard case .proposal(let xProposal, _) = try canceled.handle(.boundary(.space)) else {
            Issue.record("ordinary input after canceled relation should start a fresh run")
            return
        }
        _ = try accept(xProposal, in: &canceled)
        #expect(canceled.acceptedFormula.content == [.symbol("x")])
    }

    @Test func selectionReplacementUsesValidatedFormulaPositions() throws {
        let formula = try Formula(content: [.symbol("x"), .operation("+"), .symbol("z")])
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(2)))
        let range = FormulaSelection(anchor: start, focus: end)
        var session = try AuthoringSession(
            acceptedFormula: formula,
            selection: .range(range),
            sessionIdentity: AuthoringSessionIdentity(rawValue: "selection-session"),
            objectIdentity: AuthoringObjectIdentity(rawValue: "selection-object"),
            shortcutPolicy: .shortcutPriority
        )
        try type("sin", into: &session)
        guard case .proposal(let proposal, _) = try session.handle(.boundary(.explicitCommit)) else {
            Issue.record("sealed shortcut should replace the selected Formula range")
            return
        }
        _ = try accept(proposal, in: &session)
        #expect(session.acceptedFormula.content == [.operation("sin"), .symbol("z")])
        guard case .caret(let caret) = session.selection else {
            Issue.record("accepted replacement should collapse selection at Formula's returned caret")
            return
        }
        #expect(caret.basis == session.acceptedFormula.basis)
    }

    @Test func staleCaretCannotBeRebasedByMatchingAddress() throws {
        let oldFormula = try Formula(content: [.symbol("a")])
        let oldCaret = try oldFormula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let replacement = try Formula(content: [.symbol("b")])
        let currentCaret = try replacement.position(at: FormulaAddress(location: .sequenceGap(0)))
        var session = try makeSession(formula: replacement, caret: currentCaret, policy: .shortcutPriority)

        do {
            _ = try session.handle(.selectionChange(.caret(oldCaret)))
            Issue.record("a stale FormulaPosition must not be accepted just because its address is valid")
        } catch let error as FormulaError {
            #expect(error == .staleBasis)
        }
    }

    @Test func positionBoundSelectionWaitsForARefreshedFormulaBasis() throws {
        var session = try makeSession(policy: .shortcutPriority)
        let oldCaret = try session.acceptedFormula.position(at: FormulaAddress(location: .sequenceGap(0)))
        _ = try session.handle(.typedGrapheme("x"))
        let oldTap = FormulaAuthoringInputEvent.selectionChange(.caret(oldCaret))
        guard case .proposal(let proposal, retryAfterAcceptance: nil) = try session.handle(oldTap) else {
            Issue.record("a tap tied to the old Formula cannot be blindly replayed after acceptance")
            return
        }
        _ = try accept(proposal, in: &session)

        do {
            _ = try session.handle(oldTap)
            Issue.record("old tap position must be rejected as stale")
        } catch let error as FormulaError {
            #expect(error == .staleBasis)
        }
        let freshCaret = try session.acceptedFormula.position(at: FormulaAddress(location: .sequenceGap(0)))
        _ = try session.handle(.selectionChange(.caret(freshCaret)))
        #expect(session.selection == .caret(freshCaret))
    }

    @Test func rejectStaleExternalReplacementAndObjectSwitchDoNotLeakRuns() throws {
        var rejected = try makeSession(policy: .shortcutPriority)
        try type("sin", into: &rejected)
        guard case .proposal(let rejectedProposal, _) = try rejected.handle(.boundary(.space)) else {
            Issue.record("expected sin proposal")
            return
        }
        guard case .rejected = rejected.receive(.rejected(
            identity: rejectedProposal.identity,
            sourceBasis: rejectedProposal.sourceBasis
        )) else {
            Issue.record("host rejection should preserve the accepted Formula")
            return
        }
        #expect(rejected.acceptedFormula.content.isEmpty)
        #expect(rejected.activeRunText == nil)
        #expect(rejected.pendingProposalIdentity == nil)

        var staleSession = try makeSession(policy: .shortcutPriority)
        try type("x", into: &staleSession)
        guard case .proposal(let staleProposal, _) = try staleSession.handle(.boundary(.space)) else {
            Issue.record("expected x proposal")
            return
        }
        let replacement = try Formula(content: [.symbol("y")])
        let replacementCaret = try replacement.position(at: FormulaAddress(location: .sequenceGap(1)))
        guard case .stale = staleSession.receive(.stale(
            identity: staleProposal.identity,
            sourceBasis: staleProposal.sourceBasis,
            acceptedFormula: replacement,
            selection: .caret(replacementCaret)
        )) else {
            Issue.record("matching stale reply should install the host snapshot")
            return
        }
        #expect(staleSession.acceptedFormula.content == [.symbol("y")])

        var external = try makeSession(policy: .shortcutPriority)
        try type("x", into: &external)
        guard case .proposal(let oldProposal, _) = try external.handle(.boundary(.space)) else {
            Issue.record("expected proposal before external replacement")
            return
        }
        let oldHostResult = try external.acceptedFormula.apply(oldProposal.edit)
        let externalFormula = try Formula(content: [.symbol("z")])
        let externalCaret = try externalFormula.position(at: FormulaAddress(location: .sequenceGap(1)))
        _ = try external.handle(.hostExternalReplacement(formula: externalFormula, selection: .caret(externalCaret)))
        guard case .ignored = external.receive(.accepted(
            identity: oldProposal.identity,
            sourceBasis: oldProposal.sourceBasis,
            result: oldHostResult
        )) else {
            Issue.record("late reply must not replace a newer host Formula")
            return
        }
        #expect(external.acceptedFormula.content == [.symbol("z")])

        var switched = try makeSession(policy: .shortcutPriority)
        try type("x", into: &switched)
        guard case .proposal(let switchedProposal, _) = try switched.handle(.boundary(.space)) else {
            Issue.record("expected proposal before object switch")
            return
        }
        let oldObjectResult = try switched.acceptedFormula.apply(switchedProposal.edit)
        let switchedFormula = try Formula(content: [.symbol("w")])
        let switchedCaret = try switchedFormula.position(at: FormulaAddress(location: .sequenceGap(1)))
        _ = try switched.handle(.hostObjectSwitch(
            object: AuthoringObjectIdentity(rawValue: "object-B"),
            formula: switchedFormula,
            selection: .caret(switchedCaret)
        ))
        guard case .ignored = switched.receive(.accepted(
            identity: switchedProposal.identity,
            sourceBasis: switchedProposal.sourceBasis,
            result: oldObjectResult
        )) else {
            Issue.record("reply from the previous object must be ignored")
            return
        }
        #expect(switched.acceptedFormula.content == [.symbol("w")])
    }

    @Test func compositionIsPreviewThenOneCommitAndPasteDoesNotResolveShortcuts() throws {
        var composition = try makeSession(policy: .shortcutPriority)
        guard case .compositionPreview("sinh") = try composition.handle(.compositionUpdate("sinh")) else {
            Issue.record("composition updates are preview only")
            return
        }
        #expect(composition.acceptedFormula.content.isEmpty)
        #expect(composition.pendingProposalIdentity == nil)
        guard case .compositionCleared = try composition.handle(.compositionCancel) else {
            Issue.record("cancel should clear the composition preview")
            return
        }
        #expect(composition.compositionPreview == nil)

        _ = try composition.handle(.compositionUpdate("sinh"))
        guard case .proposal(let committed, _) = try composition.handle(.compositionCommit("sinh")) else {
            Issue.record("composition commit should become one proposal")
            return
        }
        #expect(committed.source == .compositionCommit)
        _ = try accept(committed, in: &composition)
        #expect(composition.acceptedFormula.content == [.operation("sinh")])

        var paste = try makeSession(policy: .shortcutPriority)
        guard case .proposal(let pasteProposal, _) = try paste.handle(.paste("pi sqrt")) else {
            Issue.record("paste should take one independent source path")
            return
        }
        #expect(pasteProposal.source == .paste)
        #expect(pasteProposal.kind == .paste)
        _ = try accept(pasteProposal, in: &paste)
        #expect(paste.acceptedFormula.content == [.symbol("pi"), .symbol("sqrt")])
    }

    @Test func incompatibleRunReturnsRetryEventAndRootInteriorPlacementUsesEditResult() throws {
        var session = try makeSession(policy: .shortcutPriority)
        guard case .preview("1") = try session.handle(.typedGrapheme("1")) else {
            Issue.record("first digit should form a transient number run")
            return
        }
        let result = try session.handle(.typedGrapheme("x"))
        guard case .proposal(let numberProposal, retryAfterAcceptance: .typedGrapheme("x")) = result else {
            Issue.record("boundary event must be returned for retry after host acceptance")
            return
        }
        _ = try accept(numberProposal, in: &session)
        #expect(session.acceptedFormula.content == [.number("1")])
        guard case .preview("x") = try session.handle(.typedGrapheme("x")) else {
            Issue.record("the retried character should start at the accepted caret")
            return
        }

        let formula = try Formula(content: [.number("123")])
        let interior = try formula.position(at: FormulaAddress(path: [.item(0)], location: .leafOffset(1)))
        var rootSession = try makeSession(formula: formula, caret: interior, policy: .shortcutPriority)
        guard case .proposal(let root, _) = try rootSession.handle(.explicitVirtualKey(.squareRoot)) else {
            Issue.record("explicit root key should create a proposal at an interior number position")
            return
        }
        let rootReceipt = try accept(root, in: &rootSession)
        guard case .accepted(.placed(let rootCaret)) = rootReceipt else {
            Issue.record("Formula's returned sequence gap should prove the new radical branch")
            return
        }
        #expect(try rootSession.acceptedFormula.position(at: rootCaret.address) == rootCaret)
    }

    @Test func sessionInvalidationIgnoresLateReply() throws {
        var session = try makeSession(policy: .shortcutPriority)
        try type("x", into: &session)
        guard case .proposal(let proposal, _) = try session.handle(.boundary(.space)) else {
            Issue.record("expected proposal before invalidation")
            return
        }
        let hostResult = try session.acceptedFormula.apply(proposal.edit)
        _ = try session.handle(.sessionInvalidated)
        guard case .ignored = session.receive(.accepted(
            identity: proposal.identity,
            sourceBasis: proposal.sourceBasis,
            result: hostResult
        )) else {
            Issue.record("late reply must be ignored after invalidation")
            return
        }
        #expect(session.isClosed)
        #expect(session.acceptedFormula.content.isEmpty)
        guard case .sessionClosed = try session.handle(.typedGrapheme("y")) else {
            Issue.record("closed session must reject further input")
            return
        }
    }

    @Test func backspaceAfterEqualsUnwrapsComparisonAndPreservesRightOperand() throws {
        let formula = try Formula(content: [
            .condition(.comparison(.equal, lhs: [.symbol("y")], rhs: [.symbol("x")]))
        ])
        let afterEquals = try formula.position(at: FormulaAddress(
            path: [.item(0), .conditionRight], location: .sequenceGap(0)
        ))
        var session = try makeSession(formula: formula, caret: afterEquals, policy: .identifierPriority)

        // 1st backspace: removes '=' and places caret between y and x.
        guard case .proposal(let p1, _) = try session.handle(.backspace) else {
            Issue.record("1st backspace after '=' should unwrap comparison")
            return
        }
        guard case .accepted(.placed(let caret1)) = try accept(p1, in: &session) else {
            Issue.record("expected placed caret after unwrapping comparison")
            return
        }
        #expect(session.acceptedFormula.content == [.symbol("y"), .symbol("x")])
        #expect(caret1.address == FormulaAddress(path: [], location: .sequenceGap(1)))

        // 2nd backspace: deletes y, leaving caret before x.
        guard case .proposal(let p2, _) = try session.handle(.backspace) else {
            Issue.record("2nd backspace should delete y")
            return
        }
        _ = try accept(p2, in: &session)
        #expect(session.acceptedFormula.content == [.symbol("x")])
        #expect(session.selection == .caret(try session.acceptedFormula.position(at: FormulaAddress(path: [], location: .sequenceGap(0)))))

        // 3rd backspace: caret is before x, so x must remain untouched.
        guard case .noChange = try session.handle(.backspace) else {
            Issue.record("3rd backspace before x must be a no-op")
            return
        }
        #expect(session.acceptedFormula.content == [.symbol("x")])
    }

    @Test func horizontalCaretSkipsZeroAdvanceScriptBaseBoundary() throws {
        let formula = try Formula(content: [
            .symbol("x"),
            .superscript(base: [.symbol("y")], script: [.number("2")]),
        ])
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        var session = try AuthoringSession(
            acceptedFormula: formula,
            selection: .caret(start),
            sessionIdentity: AuthoringSessionIdentity(rawValue: "script-nav-session"),
            objectIdentity: AuthoringObjectIdentity(rawValue: "script-nav-object"),
            shortcutPolicy: .identifierPriority
        )

        _ = try session.handle(.moveHorizontal(.right))
        #expect(session.selection == .caret(try formula.position(at: FormulaAddress(location: .sequenceGap(1)))))

        // Second right arrow skips the zero-advance [.item(1), .scriptBase] gap 0 and lands after `y`.
        _ = try session.handle(.moveHorizontal(.right))
        #expect(session.selection == .caret(try formula.position(at: FormulaAddress(
            path: [.item(1), .scriptBase],
            location: .sequenceGap(1)
        ))))

        // Moving left returns to [.item(1), .scriptBase] gap 0, then skips outer gap 1 back to start.
        _ = try session.handle(.moveHorizontal(.left))
        #expect(session.selection == .caret(try formula.position(at: FormulaAddress(
            path: [.item(1), .scriptBase],
            location: .sequenceGap(0)
        ))))
        _ = try session.handle(.moveHorizontal(.left))
        #expect(session.selection == .caret(start))

        // Equation boundaries: pressing left at start of `x^2 = 1` is a no-op,
        // pressing right immediately steps past `x`, and pressing right at `= 1|` is a no-op.
        let eqFormula = try Formula(content: [
            .condition(.comparison(
                .equal,
                lhs: [.superscript(base: [.symbol("x")], script: [.number("2")])],
                rhs: [.number("1")]
            )),
        ])
        let eqVisualStart = try eqFormula.position(at: FormulaAddress(
            path: [.item(0), .conditionLeft, .item(0), .scriptBase],
            location: .sequenceGap(0)
        ))
        var eqSession = try AuthoringSession(
            acceptedFormula: eqFormula,
            selection: .caret(eqVisualStart),
            sessionIdentity: AuthoringSessionIdentity(rawValue: "eq-nav-session"),
            objectIdentity: AuthoringObjectIdentity(rawValue: "eq-nav-object"),
            shortcutPolicy: .identifierPriority
        )
        guard case .noChange = try eqSession.handle(.moveHorizontal(.left)) else {
            Issue.record("Pressing left at visual start of equation should be a no-op")
            return
        }
        _ = try eqSession.handle(.moveHorizontal(.right))
        #expect(eqSession.selection == .caret(try eqFormula.position(at: FormulaAddress(
            path: [.item(0), .conditionLeft, .item(0), .scriptBase],
            location: .sequenceGap(1)
        ))))

        let eqVisualEnd = try eqFormula.position(at: FormulaAddress(
            path: [.item(0), .conditionRight],
            location: .sequenceGap(1)
        ))
        eqSession = try AuthoringSession(
            acceptedFormula: eqFormula,
            selection: .caret(eqVisualEnd),
            sessionIdentity: AuthoringSessionIdentity(rawValue: "eq-nav-end-session"),
            objectIdentity: AuthoringObjectIdentity(rawValue: "eq-nav-end-object"),
            shortcutPolicy: .identifierPriority
        )
        guard case .noChange = try eqSession.handle(.moveHorizontal(.right)) else {
            Issue.record("Pressing right at visual end of equation should be a no-op")
            return
        }
    }
}

private func makeSession(
    formula: Formula? = nil,
    caret suppliedCaret: FormulaPosition? = nil,
    policy: AuthoringShortcutPolicy,
    object: String = "object-A"
) throws -> AuthoringSession {
    let accepted: Formula
    if let formula { accepted = formula }
    else { accepted = try Formula() }
    let caret: FormulaPosition
    if let suppliedCaret { caret = suppliedCaret }
    else { caret = try accepted.position(at: FormulaAddress(location: .sequenceGap(0))) }
    return try AuthoringSession(
        acceptedFormula: accepted,
        selection: .caret(caret),
        sessionIdentity: AuthoringSessionIdentity(rawValue: "session-A"),
        objectIdentity: AuthoringObjectIdentity(rawValue: object),
        shortcutPolicy: policy
    )
}

private func type(_ text: String, into session: inout AuthoringSession) throws {
    for character in text {
        guard case .preview = try session.handle(.typedGrapheme(character)) else {
            Issue.record("\(text) unexpectedly sealed before its explicit boundary")
            return
        }
    }
}

private func typeUntilProposal(
    _ text: String,
    in session: inout AuthoringSession
) throws -> FormulaAuthoringProposal? {
    for character in text {
        if case .proposal(let proposal, _) = try session.handle(.typedGrapheme(character)) {
            return proposal
        }
    }
    return nil
}

private func accept(
    _ proposal: FormulaAuthoringProposal,
    in session: inout AuthoringSession
) throws -> FormulaAuthoringHostReplyResult {
    let hostResult = try session.acceptedFormula.apply(proposal.edit)
    return session.receive(.accepted(
        identity: proposal.identity,
        sourceBasis: proposal.sourceBasis,
        result: hostResult
    ))
}
