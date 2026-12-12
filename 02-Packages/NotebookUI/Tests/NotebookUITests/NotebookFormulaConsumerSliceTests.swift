import DocumentRuntime
import DocumentModel
import Formula
import FormulaUI
import MathSemantics
import Notebook
import NotebookUI
import Testing

@Suite("Notebook formula consumer vertical slice")
struct NotebookFormulaConsumerSliceTests {
    private let metrics = FixedLayoutMetrics()
    private let request = LayoutRequest(availableWidth: 480)

    @Test func typedSymbolProposalCommitsThroughNotebookAndDocumentThenRelayouts() throws {
        let block = FormulaBlock(formula: try Formula())
        var host = try NotebookFormulaHost(blocks: [block])
        try host.open(blockID: block.id, session: "edit-A", editable: true)
        let oldFormula = try #require(host.editor?.formula)
        let oldPlan = try host.makePlan(metrics: metrics, request: request)
        let tracked = try oldFormula.position(at: FormulaAddress(location: .sequenceGap(0)))
        host.track(tracked)

        let proposal = try sealedTypedInput("x", in: &host)
        #expect(host.document.current.content.formulaBlock(id: block.id)?.formula == oldFormula)
        #expect(host.editor?.formula == oldFormula)
        #expect(host.document.canUndo == false)

        #expect(try host.accept(proposal) == .accepted)
        let accepted = try #require(host.document.current.content.formulaBlock(id: block.id)?.formula)
        #expect(accepted.content == [.symbol("x")])
        #expect(host.editor?.formula == accepted)
        let confirmedCaret = try #require(host.editor?.selection?.caret)
        #expect(confirmedCaret.basis == accepted.basis)
        #expect(try accepted.position(at: confirmedCaret.address) == confirmedCaret)
        #expect(host.document.current.revision > .initial)
        #expect(host.document.canUndo)
        #expect(host.lastMapping?.sourceBasis == oldFormula.basis)
        #expect(host.lastMappedTrackedPosition?.basis == accepted.basis)
        #expect(try accepted.position(at: host.lastMappedTrackedPosition?.address ?? FormulaAddress(location: .sequenceGap(0))) == host.lastMappedTrackedPosition)

        #expect(throws: LayoutPlanError.stalePlan) {
            try oldPlan.hitTest(
                LayoutPoint(x: oldPlan.bounds.midX, y: oldPlan.bounds.midY),
                formula: accepted,
                metrics: metrics,
                request: request
            )
        }
        let newPlan = try host.makePlan(metrics: metrics, request: request)
        #expect(newPlan.formulaBasis == accepted.basis)
        #expect(newPlan.caretStops.map(\.position) == accepted.logicalPositions())
    }

    @Test func numberInteriorEditUsesFormulaMappingAndIsAcceptedOnce() throws {
        let formula = try Formula(content: [.number("123")])
        let block = FormulaBlock(formula: formula)
        var host = try NotebookFormulaHost(blocks: [block])
        let interior = try formula.position(at: FormulaAddress(path: [.item(0)], location: .leafOffset(1)))
        try host.open(blockID: block.id, session: "number-edit", editable: true, selection: .caret(interior))
        let proposal = try sealedTypedInput("9", in: &host)

        #expect(host.document.current.content.formulaBlock(id: block.id)?.formula == formula)
        #expect(try host.accept(proposal) == .accepted)
        #expect(host.document.current.content.formulaBlock(id: block.id)?.formula.content == [.number("1923")])
        #expect(host.document.canUndo)
    }

    @Test func explicitTemplatesAreTypedAndPlacementWaitsForDocumentAcceptance() throws {
        let cases: [(String, ExplicitFormulaKeyCommand, FormulaNode)] = [
            ("pi", .insertPi, .pi),
            ("fraction", .fractionTemplate, .fraction(numerator: [], denominator: [])),
            ("sine", .sineTemplate, .sine(argument: [])),
            ("cosine", .cosineTemplate, .cosine(argument: [])),
            ("comparison", .comparisonTemplate(.lessThanOrEqual), .condition(.comparison(.lessThanOrEqual, lhs: [], rhs: []))),
            ("allOf", .allOfTemplate, .condition(.allOf([]))),
            ("isDefined", .isDefinedTemplate, .condition(.isDefined([]))),
        ]

        for (label, command, expectedNode) in cases {
            let block = FormulaBlock(formula: try Formula())
            var host = try NotebookFormulaHost(blocks: [block])
            try host.open(blockID: block.id, session: "template-\(label)", editable: true)
            let oldBasis = try #require(host.editor?.formula?.basis)
            let proposal = try explicitProposal(command, in: &host)

            #expect(proposal.sourceBasis == oldBasis)
            #expect(host.document.current.content.formulaBlock(id: block.id)?.formula.content.isEmpty == true)
            #expect(host.editor?.formula?.content.isEmpty == true)
            #expect(try host.accept(proposal) == .accepted)

            let accepted = try #require(host.editor?.formula)
            #expect(accepted.content == [expectedNode], "Unexpected typed node for \(label)")
            #expect(host.document.current.content.formulaBlock(id: block.id)?.formula == accepted)
            let plan = try host.makePlan(metrics: metrics, request: request)
            #expect(plan.formulaBasis == accepted.basis)
            #expect(plan.caretStops.allSatisfy { (try? accepted.position(at: $0.position.address)) == $0.position })

            switch command {
            case .fractionTemplate:
                #expect(host.editor?.selection?.caret?.address.path == [.item(0), .numerator])
            case .sineTemplate:
                #expect(host.editor?.selection?.caret?.address.path == [.item(0), .sineArgument])
            case .cosineTemplate:
                #expect(host.editor?.selection?.caret?.address.path == [.item(0), .cosineArgument])
            case .comparisonTemplate:
                #expect(host.editor?.selection?.caret?.address.path == [.item(0), .conditionLeft])
            case .allOfTemplate:
                #expect(host.editor?.selection?.caret?.address.path == [.item(0), .conditionItems])
            case .isDefinedTemplate:
                #expect(host.editor?.selection?.caret?.address.path == [.item(0), .conditionExpression])
            case .insertPi:
                #expect(host.editor?.selection?.caret?.address.path.isEmpty == true)
            case .insertSymbol, .insertOperation, .insertTypedOperation, .insertTemplate,
                 .squareRoot, .groupTemplate, .squareTemplate,
                 .superscriptTemplate, .subscriptTemplate:
                Issue.record("Unexpected command in the typed-template fixture")
            }
        }
    }

    @Test func fractionBranchEditRemainsIncompleteAndSurvivesReopen() throws {
        let block = FormulaBlock(formula: try Formula())
        var host = try NotebookFormulaHost(blocks: [block])
        try host.open(blockID: block.id, session: "fraction", editable: true)
        let template = try explicitProposal(.fractionTemplate, in: &host)
        #expect(try host.accept(template) == .accepted)

        let numeratorCaret = try #require(host.editor?.selection?.caret)
        #expect(numeratorCaret.address.path == [.item(0), .numerator])
        let numberProposal = try sealedTypedInput("7", in: &host)
        #expect(try host.accept(numberProposal) == .accepted)

        let expected = try Formula(content: [.fraction(numerator: [.number("7")], denominator: [])])
        let accepted = try #require(host.document.current.content.formulaBlock(id: block.id)?.formula)
        #expect(accepted.content == expected.content)
        #expect(try host.makePlan(metrics: metrics, request: request).formulaBasis == accepted.basis)

        host.closeSession()
        try host.open(blockID: block.id, session: "fraction-reopened", editable: true)
        #expect(host.editor?.formula?.content == expected.content)
        #expect(try host.makePlan(metrics: metrics, request: request).formulaBasis == accepted.basis)
    }

    @Test func acceptedSineTemplateLowersWithSourceMapAndPreservedSymbolIdentity() throws {
        var scope = SymbolScope()
        let (extendedScope, declaration) = try scope.addingDeclaration(named: "x")
        scope = extendedScope

        let block = FormulaBlock(formula: try Formula())
        var host = try NotebookFormulaHost(blocks: [block])
        try host.open(blockID: block.id, session: "sine-semantics", editable: true)
        let template = try explicitProposal(.sineTemplate, in: &host)
        #expect(try host.accept(template) == .accepted)
        let oldPlan = try host.makePlan(metrics: metrics, request: request)

        let argumentInput = try sealedTypedInput("x", in: &host)
        #expect(try host.accept(argumentInput) == .accepted)
        let formula = try #require(host.document.current.content.formulaBlock(id: block.id)?.formula)
        #expect(formula.content == [.sine(argument: [.symbol("x")])])

        #expect(throws: LayoutPlanError.stalePlan) {
            try oldPlan.hitTest(
                LayoutPoint(x: oldPlan.bounds.midX, y: oldPlan.bounds.midY),
                formula: formula,
                metrics: metrics,
                request: request
            )
        }
        let plan = try host.makePlan(metrics: metrics, request: request)
        guard case .expression(let interpretation) = formula.interpret(as: .expression, in: scope) else {
            Issue.record("Typed sine notation should interpret as an Expr")
            return
        }
        guard case .sine(.symbol(let symbol)) = interpretation.expression else {
            Issue.record("Interpretation should preserve the typed sine and resolved symbol")
            return
        }
        #expect(symbol.declarationIdentity == declaration.identity)
        #expect(interpretation.basis == formula.basis)
        #expect(!interpretation.sourceMap.entries.isEmpty)
        #expect(plan.structureRegions.contains { $0.path == [.item(0), .sineArgument] })
    }

    @Test func acceptedComparisonConditionLowersWithoutExpressionCoercion() throws {
        var scope = SymbolScope()
        let (extendedScope, declaration) = try scope.addingDeclaration(named: "x")
        scope = extendedScope

        let block = FormulaBlock(formula: try Formula())
        var host = try NotebookFormulaHost(blocks: [block])
        try host.open(blockID: block.id, session: "comparison-semantics", editable: true)
        let template = try explicitProposal(.comparisonTemplate(.lessThanOrEqual), in: &host)
        #expect(try host.accept(template) == .accepted)

        let leftInput = try sealedTypedInput("x", in: &host)
        #expect(try host.accept(leftInput) == .accepted)
        let afterLeft = try #require(host.editor?.formula)
        let rightCaret = try afterLeft.position(at: FormulaAddress(
            path: [.item(0), .conditionRight],
            location: .sequenceGap(0)
        ))
        _ = try host.send(.selectionChange(.caret(rightCaret)))
        let rightInput = try sealedTypedInput("1", in: &host)
        #expect(try host.accept(rightInput) == .accepted)

        let formula = try #require(host.document.current.content.formulaBlock(id: block.id)?.formula)
        guard case .condition(let interpretation) = formula.interpret(as: .condition, in: scope) else {
            Issue.record("Typed comparison notation should interpret as a Condition")
            return
        }
        guard case .comparison(.lessThanOrEqual, .symbol(let symbol), .number(let number)) = interpretation.condition else {
            Issue.record("Comparison lowering should preserve relation and both typed operands")
            return
        }
        #expect(symbol.declarationIdentity == declaration.identity)
        #expect(number == (try ExactNumber(decimalLexeme: "1")))
        #expect(interpretation.basis == formula.basis)
        #expect(!interpretation.sourceMap.entries.isEmpty)

        guard case .failure(let mismatch) = formula.interpret(as: .expression, in: scope) else {
            Issue.record("A Condition must not be silently coerced into an Expr")
            return
        }
        #expect(mismatch.category == .typeMismatch)
    }

    @Test func hostRejectLeavesAcceptedValueAndHistoryUntouched() throws {
        let original = try Formula(content: [.symbol("x")])
        let block = FormulaBlock(formula: original)
        var host = try NotebookFormulaHost(blocks: [block])
        try host.open(blockID: block.id, session: "reject", editable: true)
        let proposal = try explicitProposal(.insertPi, in: &host)
        let delayedCandidate = try original.apply(proposal.edit)
        let initialRevision = host.document.current.revision

        #expect(try host.reject(proposal) == .rejected)
        guard case .editing(.ignored) = host.deliver(.accepted(
            identity: proposal.identity,
            sourceBasis: proposal.sourceBasis,
            result: delayedCandidate
        )) else {
            Issue.record("A late reply after rejection must be ignored")
            return
        }
        #expect(try host.accept(proposal) == .ignored)
        #expect(host.document.current.content.formulaBlock(id: block.id)?.formula == original)
        #expect(host.editor?.formula == original)
        #expect(host.editor?.pendingProposalIdentity == nil)
        #expect(host.document.canUndo == false)
        #expect(host.document.current.revision == initialRevision)
    }

    @Test func staleFormulaBasisReturnsLatestSnapshotWithoutApplyingProposal() throws {
        let original = try Formula(content: [.symbol("x")])
        let block = FormulaBlock(formula: original)
        var host = try NotebookFormulaHost(blocks: [block])
        try host.open(blockID: block.id, session: "stale", editable: true)
        let proposal = try explicitProposal(.insertPi, in: &host)
        let replacement = try Formula(content: [.symbol("y")])
        try host.externallyReplaceFormula(blockID: block.id, with: replacement)
        let revisionAfterExternalUpdate = host.document.current.revision

        #expect(try host.accept(proposal) == .stale)
        let current = try #require(host.document.current.content.formulaBlock(id: block.id)?.formula)
        #expect(current.content == [.symbol("y")])
        #expect(host.editor?.formula == current)
        #expect(host.editor?.pendingProposalIdentity == nil)
        #expect(host.document.current.revision == revisionAfterExternalUpdate)
        #expect(host.document.canUndo)
    }

    @Test func closedAndReopenedBlockRejectsOldReplyAndInvalidatesOldPlan() throws {
        let original = try Formula(content: [.symbol("x")])
        let block = FormulaBlock(formula: original)
        var host = try NotebookFormulaHost(blocks: [block])
        try host.open(blockID: block.id, session: "before-reopen", editable: true)
        let oldPlan = try host.makePlan(metrics: metrics, request: request)
        let proposal = try explicitProposal(.insertPi, in: &host)
        let delayedResult = try original.apply(proposal.edit)

        host.closeSession()
        let replacement = try Formula(content: [.symbol("y")])
        try host.externallyReplaceFormula(blockID: block.id, with: replacement)
        try host.open(blockID: block.id, session: "after-reopen", editable: true)

        guard case .editing(.ignored) = host.deliver(.accepted(
            identity: proposal.identity,
            sourceBasis: proposal.sourceBasis,
            result: delayedResult
        )) else {
            Issue.record("The reopened session must ignore the old session reply")
            return
        }
        #expect(try host.accept(proposal) == .ignored)
        #expect(host.editor?.formula?.content == [.symbol("y")])
        #expect(throws: LayoutPlanError.stalePlan) {
            try oldPlan.hitTest(
                LayoutPoint(x: oldPlan.bounds.midX, y: oldPlan.bounds.midY),
                formula: replacement,
                metrics: metrics,
                request: request
            )
        }
    }

    @Test func switchingBlocksAndDeletingBlockInvalidateLateProposal() throws {
        let blockA = FormulaBlock(formula: try Formula())
        let blockB = FormulaBlock(formula: try Formula(content: [.symbol("b")]))
        var host = try NotebookFormulaHost(blocks: [blockA, blockB])
        try host.open(blockID: blockA.id, session: "session-A", editable: true)
        let planA = try host.makePlan(metrics: metrics, request: request)
        let delayedProposal = try explicitProposal(.insertPi, in: &host)
        let formulaA = try #require(host.editor?.formula)
        let delayedResult = try formulaA.apply(delayedProposal.edit)

        try host.open(blockID: blockB.id, session: "session-B", editable: true)
        let formulaB = try #require(host.editor?.formula)
        #expect(throws: LayoutPlanError.stalePlan) {
            try planA.hitTest(
                LayoutPoint(x: planA.bounds.midX, y: planA.bounds.midY),
                formula: formulaB,
                metrics: metrics,
                request: request
            )
        }
        guard case .editing(.ignored) = host.deliver(.accepted(
            identity: delayedProposal.identity,
            sourceBasis: delayedProposal.sourceBasis,
            result: delayedResult
        )) else {
            Issue.record("A late A reply must be ignored by the active B editor")
            return
        }
        #expect(try host.accept(delayedProposal) == .ignored)
        #expect(host.editor?.blockID == blockB.id)
        #expect(host.editor?.formula?.content == [.symbol("b")])
        #expect(host.document.current.content.formulaBlock(id: blockA.id)?.formula.content.isEmpty == true)

        let blockBProposal = try explicitProposal(.insertPi, in: &host)
        try host.externallyRemoveBlock(id: blockB.id)
        #expect(try host.accept(blockBProposal) == .blockDeleted)
        #expect(host.editor?.isClosed == true)
        #expect(host.document.current.content.formulaBlock(id: blockB.id) == nil)
        #expect(throws: NotebookFormulaSessionError.closed) {
            try host.makePlan(metrics: metrics, request: request)
        }
    }

    @Test func documentHistoryOwnsAcceptedUndoRedoAndIgnoresCaretOrHitTest() throws {
        let block = FormulaBlock(formula: try Formula())
        var host = try NotebookFormulaHost(blocks: [block])
        try host.open(blockID: block.id, session: "history", editable: true)
        let initialRevision = host.document.current.revision
        let initialPlan = try host.makePlan(metrics: metrics, request: request)
        let initialHit = try initialPlan.hitTest(
            LayoutPoint(x: initialPlan.bounds.midX, y: initialPlan.bounds.midY),
            formula: try #require(host.editor?.formula),
            metrics: metrics,
            request: request
        )
        _ = try host.send(.selectionChange(.caret(initialHit)))
        _ = try host.send(.boundary(.tap))
        _ = try host.send(.moveHorizontal(.right))
        #expect(host.document.current.revision == initialRevision)
        #expect(host.document.canUndo == false)

        let xProposal = try sealedTypedInput("x", in: &host)
        #expect(try host.accept(xProposal) == .accepted)
        let afterX = try #require(host.document.current.content.formulaBlock(id: block.id)?.formula)
        #expect(afterX.content == [.symbol("x")])

        let plusProposal = try explicitProposal(.insertOperation("+"), in: &host)
        #expect(try host.accept(plusProposal) == .accepted)
        let afterPlus = try #require(host.document.current.content.formulaBlock(id: block.id)?.formula)
        #expect(afterPlus.content == [.symbol("x"), .operation("+")])

        let revisionBeforeNavigation = host.document.current.revision
        _ = try host.send(.moveHorizontal(.left))
        let currentPlan = try host.makePlan(metrics: metrics, request: request)
        let currentFormula = try #require(host.editor?.formula)
        let stop = try #require(host.editor?.selection?.caret)
        _ = try currentPlan.caretGeometry(for: stop, formula: currentFormula, metrics: metrics, request: request)
        #expect(host.document.current.revision == revisionBeforeNavigation)

        try host.undo()
        #expect(host.document.current.content.formulaBlock(id: block.id)?.formula.content == [.symbol("x")])
        #expect(host.editor?.formula?.content == [.symbol("x")])
        try host.redo()
        #expect(host.document.current.content.formulaBlock(id: block.id)?.formula.content == [.symbol("x"), .operation("+")])
        #expect(host.editor?.formula?.content == [.symbol("x"), .operation("+")])
    }

    @Test func readOnlyFormulaBlockCanLayoutButCannotOpenAuthoringOrPropose() throws {
        let formula = try Formula(content: [.pi, .sine(argument: [])])
        let block = FormulaBlock(formula: formula)
        var host = try NotebookFormulaHost(blocks: [block])
        try host.open(blockID: block.id, session: "readonly", editable: false)

        #expect(host.editor?.isEditable == false)
        #expect(host.editor?.hasAuthoringSession == false)
        let plan = try host.makePlan(metrics: metrics, request: request)
        #expect(plan.formulaBasis == formula.basis)
        #expect(plan.fragments.contains { $0.shapedRun?.text == "π" })
        #expect(plan.structureRegions.contains { $0.path == [.item(1), .sineArgument] })

        guard case .readOnly = try host.send(.explicitVirtualKey(.insertPi)) else {
            Issue.record("Read-only sessions must not create Formula proposals")
            return
        }
        #expect(host.document.canUndo == false)
        #expect(host.document.current.content.formulaBlock(id: block.id)?.formula == formula)
    }

    @Test func incompleteFormulasPersistReopenAndDoNotInterpretAsComplete() throws {
        let fixtures: [(String, Formula, FormulaInterpretationKind)] = [
            ("empty fraction branch", try Formula(content: [.fraction(numerator: [], denominator: [.number("2")])]), .expression),
            ("empty sine argument", try Formula(content: [.sine(argument: [])]), .expression),
            ("incomplete number", try Formula(content: [.number("1.")]), .expression),
            ("empty comparison side", try Formula(content: [.condition(.comparison(.equal, lhs: [], rhs: [.number("1")]))]), .condition),
        ]

        for (label, formula, kind) in fixtures {
            let block = FormulaBlock(formula: formula)
            let content = try NotebookContent(blocks: [.formula(block)])
            let document = DocumentHistory(content: content)
            let savedSnapshot = document.current
            var session = try NotebookFormulaSession(
                block: block,
                mode: .readOnly,
                sessionIdentity: AuthoringSessionIdentity(rawValue: "reopen-\(label)")
            )
            #expect(try session.makeLayoutPlan(metrics: metrics, request: request).formulaBasis == formula.basis)
            #expect(document.current.content.formulaBlock(id: block.id)?.formula == formula)

            let reopenedBlock = try #require(savedSnapshot.content.formulaBlock(id: block.id))
            session.close()
            let reopened = try NotebookFormulaSession(
                block: reopenedBlock,
                mode: .readOnly,
                sessionIdentity: AuthoringSessionIdentity(rawValue: "reopened-\(label)")
            )
            #expect(try reopened.makeLayoutPlan(metrics: metrics, request: request).formulaBasis == formula.basis)

            guard case .failure(let diagnostic) = formula.interpret(as: kind, in: SymbolScope()) else {
                Issue.record("Incomplete fixture unexpectedly interpreted: \(label)")
                continue
            }
            #expect(diagnostic.category == .incomplete, "\(label) must remain incomplete")
            #expect(diagnostic.source.basis == formula.basis)
        }
    }

    @Test func interpretationDiagnosticSourceMapsThroughBlockLayoutGeometry() throws {
        let formula = try Formula(content: [.symbol("missing")])
        let block = FormulaBlock(formula: formula)
        var host = try NotebookFormulaHost(blocks: [block])
        try host.open(blockID: block.id, session: "diagnostic", editable: false)
        let plan = try host.makePlan(metrics: metrics, request: request)

        guard case .failure(let diagnostic) = formula.interpret(as: .expression, in: SymbolScope()) else {
            Issue.record("Expected an unresolved-symbol diagnostic")
            return
        }
        #expect(diagnostic.category == .unresolved)
        #expect(diagnostic.source.basis == formula.basis)
        let range = diagnostic.source.selection
        let selection = FormulaSelection(anchor: range.lower, focus: range.upper)
        let geometry = try plan.selectionGeometry(for: selection, formula: formula, metrics: metrics, request: request)
        #expect(!geometry.isEmpty)
    }
}

private enum NotebookHostReceipt: Equatable {
    case accepted
    case rejected
    case stale
    case ignored
    case blockDeleted
}

private struct NotebookFormulaHost {
    var document: DocumentHistory<NotebookContent>
    private(set) var editor: NotebookFormulaSession?
    private var editorDocumentRevision: DocumentRevision?
    private var trackedPosition: FormulaPosition?
    private(set) var lastMapping: FormulaPositionMapping?
    private(set) var lastMappedTrackedPosition: FormulaPosition?

    init(blocks: [FormulaBlock]) throws {
        let content = try NotebookContent(blocks: blocks.map(NotebookBlock.formula))
        document = DocumentHistory(content: content)
    }

    mutating func open(
        blockID: NotebookBlockID,
        session sessionID: String,
        editable: Bool,
        selection: AuthoringSelectionState? = nil
    ) throws {
        editor?.close()
        guard let block = document.current.content.formulaBlock(id: blockID) else {
            throw NotebookHostError.blockNotFound
        }
        let mode: NotebookFormulaSessionMode = editable
            ? .editable(shortcutPolicy: .shortcutPriority)
            : .readOnly
        editor = try NotebookFormulaSession(
            block: block,
            mode: mode,
            sessionIdentity: AuthoringSessionIdentity(rawValue: sessionID),
            initialSelection: selection
        )
        editorDocumentRevision = document.current.revision
        trackedPosition = nil
        lastMapping = nil
        lastMappedTrackedPosition = nil
    }

    mutating func send(_ event: FormulaAuthoringInputEvent) throws -> NotebookFormulaInputResult {
        guard var editor else { throw NotebookHostError.noEditor }
        let result = try editor.handle(event)
        self.editor = editor
        return result
    }

    mutating func deliver(_ reply: FormulaAuthoringHostReply) -> NotebookFormulaReplyResult {
        guard var editor else { return .closed }
        let result = editor.receive(reply)
        self.editor = editor
        return result
    }

    mutating func accept(_ proposal: FormulaAuthoringProposal) throws -> NotebookHostReceipt {
        guard var editor,
              editor.isEditable,
              proposal.identity.session == editor.sessionIdentity,
              proposal.identity.object.rawValue == editor.blockID.rawValue.uuidString,
              editor.pendingProposalIdentity == proposal.identity else {
            return .ignored
        }

        guard let block = document.current.content.formulaBlock(id: editor.blockID) else {
            editor.close()
            self.editor = editor
            return .blockDeleted
        }

        guard editorDocumentRevision == document.current.revision,
              block.formula.basis == proposal.sourceBasis else {
            let caret = try block.formula.position(at: FormulaAddress(location: .sequenceGap(0)))
            _ = editor.receive(.stale(
                identity: proposal.identity,
                sourceBasis: proposal.sourceBasis,
                acceptedFormula: block.formula,
                selection: .caret(caret)
            ))
            self.editor = editor
            editorDocumentRevision = document.current.revision
            return .stale
        }

        let editResult = try block.formula.apply(proposal.edit)
        let update = try document.current.content.replacingFormula(
            blockID: editor.blockID,
            expectedBasis: proposal.sourceBasis,
            with: editResult
        )
        lastMapping = editResult.mapping
        if let trackedPosition {
            lastMappedTrackedPosition = editResult.mapping.map(trackedPosition)
        }
        let committed = try document.commit(update.content, basedOn: document.current.revision)
        _ = editor.receive(.accepted(
            identity: proposal.identity,
            sourceBasis: proposal.sourceBasis,
            result: update.editResult
        ))
        self.editor = editor
        editorDocumentRevision = committed.revision
        return .accepted
    }

    mutating func reject(_ proposal: FormulaAuthoringProposal) throws -> NotebookHostReceipt {
        guard var editor,
              editor.isEditable,
              proposal.identity.session == editor.sessionIdentity,
              proposal.identity.object.rawValue == editor.blockID.rawValue.uuidString,
              editor.pendingProposalIdentity == proposal.identity else {
            return .ignored
        }
        guard editorDocumentRevision == document.current.revision,
              document.current.content.formulaBlock(id: editor.blockID)?.formula.basis == proposal.sourceBasis else {
            return try acceptAsStale(proposal, editor: &editor)
        }
        _ = editor.receive(.rejected(identity: proposal.identity, sourceBasis: proposal.sourceBasis))
        self.editor = editor
        return .rejected
    }

    mutating func track(_ position: FormulaPosition) {
        trackedPosition = position
    }

    func makePlan(metrics: any FormulaLayoutMetrics, request: LayoutRequest) throws -> LayoutPlan {
        guard let editor else { throw NotebookHostError.noEditor }
        return try editor.makeLayoutPlan(metrics: metrics, request: request)
    }

    mutating func externallyReplaceFormula(blockID: NotebookBlockID, with replacement: Formula) throws {
        guard let block = document.current.content.formulaBlock(id: blockID) else {
            throw NotebookHostError.blockNotFound
        }
        let start = try block.formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try block.formula.position(at: FormulaAddress(location: .sequenceGap(block.formula.content.count)))
        let result = try block.formula.apply(.replace(
            FormulaSelection(anchor: start, focus: end),
            with: replacement.content
        ))
        let update = try document.current.content.replacingFormula(
            blockID: blockID,
            expectedBasis: block.formula.basis,
            with: result
        )
        _ = try document.commit(update.content, basedOn: document.current.revision)
    }

    mutating func externallyRemoveBlock(id: NotebookBlockID) throws {
        let content = try document.current.content.removingBlock(id: id)
        _ = try document.commit(content, basedOn: document.current.revision)
    }

    mutating func closeSession() {
        editor?.close()
    }

    mutating func undo() throws {
        let snapshot = try document.undo(basedOn: document.current.revision)
        try refreshEditor(from: snapshot.content, revision: snapshot.revision)
    }

    mutating func redo() throws {
        let snapshot = try document.redo(basedOn: document.current.revision)
        try refreshEditor(from: snapshot.content, revision: snapshot.revision)
    }

    private mutating func acceptAsStale(
        _ proposal: FormulaAuthoringProposal,
        editor: inout NotebookFormulaSession
    ) throws -> NotebookHostReceipt {
        guard let block = document.current.content.formulaBlock(id: editor.blockID) else {
            editor.close()
            self.editor = editor
            return .blockDeleted
        }
        let caret = try block.formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        _ = editor.receive(.stale(
            identity: proposal.identity,
            sourceBasis: proposal.sourceBasis,
            acceptedFormula: block.formula,
            selection: .caret(caret)
        ))
        self.editor = editor
        editorDocumentRevision = document.current.revision
        return .stale
    }

    private mutating func refreshEditor(from content: NotebookContent, revision: DocumentRevision) throws {
        guard var editor else { return }
        guard let block = content.formulaBlock(id: editor.blockID) else {
            editor.close()
            self.editor = editor
            editorDocumentRevision = revision
            return
        }
        let caret = try block.formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        _ = try editor.handle(.hostExternalReplacement(formula: block.formula, selection: .caret(caret)))
        self.editor = editor
        editorDocumentRevision = revision
    }
}

private enum NotebookHostError: Error {
    case noEditor
    case blockNotFound
    case expectedProposal
}

private extension AuthoringSelectionState {
    var caret: FormulaPosition? {
        guard case .caret(let position) = self else { return nil }
        return position
    }
}

private func explicitProposal(
    _ command: ExplicitFormulaKeyCommand,
    in host: inout NotebookFormulaHost
) throws -> FormulaAuthoringProposal {
    guard case .editing(.proposal(let proposal, _)) = try host.send(.explicitVirtualKey(command)) else {
        throw NotebookHostError.expectedProposal
    }
    return proposal
}

private func sealedTypedInput(
    _ text: String,
    in host: inout NotebookFormulaHost
) throws -> FormulaAuthoringProposal {
    var proposal: FormulaAuthoringProposal?
    for grapheme in text {
        if case .editing(.proposal(let emitted, _)) = try host.send(.typedGrapheme(grapheme)) {
            proposal = emitted
        }
    }
    if proposal == nil,
       case .editing(.proposal(let emitted, _)) = try host.send(.boundary(.explicitCommit)) {
        proposal = emitted
    }
    guard let proposal else { throw NotebookHostError.expectedProposal }
    return proposal
}
