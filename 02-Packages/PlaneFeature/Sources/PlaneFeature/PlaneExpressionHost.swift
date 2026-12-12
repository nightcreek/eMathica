import DocumentModel
import DocumentRuntime
import Formula
import FormulaUI
import MathSemantics

/// Failures opening an editor from a committed semantic value and its notation projection.
public enum PlaneExpressionHostError: Error, Sendable {
    /// The supplied Formula does not currently interpret to the committed Expr in the supplied scope.
    case projectionDoesNotInterpretToCommittedExpression
    /// The requested initial caret or selection is not valid in the supplied Formula.
    case invalidInitialSelection
}

/// The captured basis or lifecycle dimension that made a proposal stale.
public enum PlaneExpressionStaleReason: Equatable, Sendable {
    case formulaBasis
    case scopeBasis
    case domainRevision
    case sessionOrObject
}

/// Semantic relation of the current Formula editing projection to the committed Expr.
public enum PlaneExpressionProjectionStatus: Equatable, Sendable {
    case matchesCommittedExpression
    case validButUncommittedExpression
    case rejectedCandidate(FormulaInterpretationDiagnostic)
    case semanticValidationRejected(MathSemanticsValidationError)
}

/// Resolution of one FormulaUI edit. An interpretation failure can still advance the
/// host-confirmed editing projection while leaving the committed semantic expression intact.
public enum PlaneExpressionProposalResolution: Sendable {
    case committed(expression: Expr, revision: DocumentRevision, mapping: FormulaPositionMapping)
    case editingCandidateRetained(FormulaInterpretationDiagnostic, mapping: FormulaPositionMapping)
    case rejectedFormulaEdit(FormulaError)
    case rejectedSemanticValue(MathSemanticsValidationError, mapping: FormulaPositionMapping)
    case stale(PlaneExpressionStaleReason)
    case ignored
}

/// Minimal Plane expression-input host. The committed value is a MathSemantics Expr;
/// FormulaUI owns the single host-confirmed Formula editing projection for this session.
/// This slice validates semantic structure and scope only; it does not evaluate or sample.
public struct PlaneExpressionHost {
    /// The FormulaUI session coordinated by this host.
    public let sessionIdentity: AuthoringSessionIdentity
    /// The active Plane expression object identity.
    public private(set) var objectIdentity: AuthoringObjectIdentity
    /// The explicit immutable declaration environment for Formula interpretation.
    public private(set) var scope: SymbolScope
    /// The domain revision from which the current editing projection was opened.
    public private(set) var projectionBaseDomainRevision: DocumentRevision
    /// Whether the current Formula projection matches, proposes, or fails semantic commitment.
    public private(set) var projectionStatus: PlaneExpressionProjectionStatus

    private var semanticHistory: DocumentHistory<Expr>
    private var authoringSession: AuthoringSession
    private var pending: PendingHostProposal?

    public var committedExpression: Expr { semanticHistory.current.content }
    public var domainRevision: DocumentRevision { semanticHistory.current.revision }
    public var documentID: DocumentID { semanticHistory.current.documentID }
    public var editingProjection: Formula { authoringSession.acceptedFormula }
    public var selection: AuthoringSelectionState { authoringSession.selection }
    public var pendingProposalIdentity: FormulaAuthoringProposalIdentity? {
        authoringSession.pendingProposalIdentity
    }
    /// Whether the editing projection is not aligned with the committed semantic value.
    public var hasUncommittedSemanticCandidate: Bool {
        projectionStatus != .matchesCommittedExpression
    }
    /// The current Formula interpretation diagnostic, if semantic interpretation failed.
    public var interpretationDiagnostic: FormulaInterpretationDiagnostic? {
        guard case .rejectedCandidate(let diagnostic) = projectionStatus else { return nil }
        return diagnostic
    }

    public init(
        committedExpression: Expr,
        projection: Formula,
        scope: SymbolScope,
        sessionIdentity: AuthoringSessionIdentity,
        objectIdentity: AuthoringObjectIdentity,
        shortcutPolicy: AuthoringShortcutPolicy = .identifierPriority,
        initialSelection: AuthoringSelectionState? = nil
    ) throws {
        guard case .expression(let interpretation) = projection.interpret(as: .expression, in: scope),
              interpretation.isCurrent(for: projection, in: scope),
              interpretation.expression == committedExpression else {
            throw PlaneExpressionHostError.projectionDoesNotInterpretToCommittedExpression
        }

        let selection = try Self.canonicalSelection(initialSelection, in: projection)
        do {
            self.authoringSession = try AuthoringSession(
                acceptedFormula: projection,
                selection: selection,
                sessionIdentity: sessionIdentity,
                objectIdentity: objectIdentity,
                shortcutPolicy: shortcutPolicy
            )
        } catch {
            throw PlaneExpressionHostError.invalidInitialSelection
        }
        self.sessionIdentity = sessionIdentity
        self.objectIdentity = objectIdentity
        self.scope = scope
        self.semanticHistory = DocumentHistory(content: committedExpression)
        self.projectionBaseDomainRevision = .initial
        self.projectionStatus = .matchesCommittedExpression
    }

    /// Sends a platform-neutral input event to FormulaUI and captures the host-side
    /// Formula, scope, object, and domain bases when it produces a proposal.
    @discardableResult
    public mutating func handle(_ event: FormulaAuthoringInputEvent) throws -> FormulaAuthoringEventResult {
        let result = try authoringSession.handle(event)
        if case .proposal(let proposal, _) = result {
            pending = PendingHostProposal(
                identity: proposal.identity,
                sourceFormulaBasis: proposal.sourceBasis,
                scopeBasis: scope.basis,
                domainRevision: domainRevision,
                session: sessionIdentity,
                object: objectIdentity
            )
        }
        return result
    }

    /// Applies the Formula edit, interprets it as an Expr, and commits only a current,
    /// scope-valid semantic value. FormulaUI receives a confirmed projection even when
    /// semantic interpretation is incomplete or unsupported.
    @discardableResult
    public mutating func resolve(_ proposal: FormulaAuthoringProposal) -> PlaneExpressionProposalResolution {
        guard let pending,
              pending.identity == proposal.identity,
              pending.sourceFormulaBasis == proposal.sourceBasis,
              pending.session == sessionIdentity,
              pending.object == objectIdentity else {
            return .ignored
        }

        guard pending.sourceFormulaBasis == editingProjection.basis else {
            return replyStale(proposal, reason: .formulaBasis)
        }
        guard pending.scopeBasis == scope.basis else {
            return replyStale(proposal, reason: .scopeBasis)
        }
        guard pending.domainRevision == domainRevision else {
            return replyStale(proposal, reason: .domainRevision)
        }

        let editResult: FormulaEditResult
        do {
            editResult = try editingProjection.apply(proposal.edit)
        } catch let error as FormulaError {
            self.pending = nil
            _ = authoringSession.receive(.rejected(
                identity: proposal.identity,
                sourceBasis: proposal.sourceBasis
            ))
            return .rejectedFormulaEdit(error)
        } catch {
            self.pending = nil
            _ = authoringSession.receive(.rejected(
                identity: proposal.identity,
                sourceBasis: proposal.sourceBasis
            ))
            return .rejectedFormulaEdit(.unsupported("Formula edit failed"))
        }

        switch editResult.formula.interpret(as: .expression, in: scope) {
        case .failure(let diagnostic):
            guard diagnostic.isCurrent(for: editResult.formula, in: scope) else {
                return replyStale(proposal, reason: .formulaBasis)
            }
            acceptProjection(editResult, proposal: proposal)
            projectionStatus = .rejectedCandidate(diagnostic)
            return .editingCandidateRetained(diagnostic, mapping: editResult.mapping)

        case .condition:
            // The expression interpretation API normally reports this as typeMismatch.
            // Keep this defensive branch explicit rather than coercing Condition to Expr.
            self.pending = nil
            _ = authoringSession.receive(.rejected(
                identity: proposal.identity,
                sourceBasis: proposal.sourceBasis
            ))
            return .rejectedFormulaEdit(.unsupported("Condition notation cannot occupy an Expr input"))

        case .expression(let interpretation):
            guard interpretation.isCurrent(for: editResult.formula, in: scope) else {
                return replyStale(proposal, reason: .scopeBasis)
            }
            do {
                try scope.validate(interpretation.expression, using: .firstStage)
            } catch let error as MathSemanticsValidationError {
                acceptProjection(editResult, proposal: proposal)
                projectionStatus = .semanticValidationRejected(error)
                return .rejectedSemanticValue(error, mapping: editResult.mapping)
            } catch {
                acceptProjection(editResult, proposal: proposal)
                projectionStatus = .validButUncommittedExpression
                return .rejectedFormulaEdit(.unsupported("MathSemantics validation failed"))
            }

            do {
                let committed = try semanticHistory.commit(
                    interpretation.expression,
                    basedOn: pending.domainRevision
                )
                acceptProjection(editResult, proposal: proposal)
                projectionBaseDomainRevision = committed.revision
                projectionStatus = .matchesCommittedExpression
                return .committed(
                    expression: committed.content,
                    revision: committed.revision,
                    mapping: editResult.mapping
                )
            } catch {
                return replyStale(proposal, reason: .domainRevision)
            }
        }
    }

    /// Updates the interpretation environment. Any already-created proposal remains
    /// subject to the captured ScopeBasis check when delivered.
    public mutating func updateScope(_ newScope: SymbolScope) throws {
        try newScope.validate(committedExpression, using: .firstStage)
        scope = newScope
        switch editingProjection.interpret(as: .expression, in: newScope) {
        case .expression(let interpretation):
            projectionStatus = interpretation.expression == committedExpression
                ? .matchesCommittedExpression
                : .validButUncommittedExpression
        case .failure(let diagnostic):
            projectionStatus = .rejectedCandidate(diagnostic)
        case .condition:
            projectionStatus = .validButUncommittedExpression
        }
    }

    /// Installs an external committed semantic update together with its explicit Formula
    /// projection. No Expr-to-Formula reverse conversion is attempted.
    @discardableResult
    public mutating func replaceCommittedExpression(
        with expression: Expr,
        projection: Formula,
        scope newScope: SymbolScope
    ) throws -> DocumentSnapshot<Expr> {
        guard case .expression(let interpretation) = projection.interpret(as: .expression, in: newScope),
              interpretation.isCurrent(for: projection, in: newScope),
              interpretation.expression == expression else {
            throw PlaneExpressionHostError.projectionDoesNotInterpretToCommittedExpression
        }
        try newScope.validate(expression, using: .firstStage)
        let snapshot = try semanticHistory.commit(expression, basedOn: domainRevision)
        scope = newScope
        projectionBaseDomainRevision = snapshot.revision
        projectionStatus = .matchesCommittedExpression
        pending = nil
        let end = try projection.position(at: FormulaAddress(location: .sequenceGap(projection.content.count)))
        _ = try authoringSession.handle(.hostExternalReplacement(
            formula: projection,
            selection: .caret(end)
        ))
        return snapshot
    }

    /// Switches the session to another Plane expression object. A late reply from the
    /// previous object cannot match the new session state.
    public mutating func switchObject(
        to expression: Expr,
        projection: Formula,
        scope newScope: SymbolScope,
        objectIdentity newObjectIdentity: AuthoringObjectIdentity
    ) throws {
        guard case .expression(let interpretation) = projection.interpret(as: .expression, in: newScope),
              interpretation.isCurrent(for: projection, in: newScope),
              interpretation.expression == expression else {
            throw PlaneExpressionHostError.projectionDoesNotInterpretToCommittedExpression
        }
        try newScope.validate(expression, using: .firstStage)
        semanticHistory = DocumentHistory(content: expression)
        scope = newScope
        objectIdentity = newObjectIdentity
        projectionBaseDomainRevision = .initial
        projectionStatus = .matchesCommittedExpression
        pending = nil
        let end = try projection.position(at: FormulaAddress(location: .sequenceGap(projection.content.count)))
        _ = try authoringSession.handle(.hostObjectSwitch(
            object: newObjectIdentity,
            formula: projection,
            selection: .caret(end)
        ))
    }

    public mutating func close() {
        pending = nil
        _ = try? authoringSession.handle(.sessionInvalidated)
    }

    public func makeLayoutPlan(
        metrics: any FormulaLayoutMetrics,
        request: LayoutRequest
    ) throws -> LayoutPlan {
        try FormulaLayoutEngine.makePlan(for: editingProjection, metrics: metrics, request: request)
    }

    private mutating func acceptProjection(
        _ editResult: FormulaEditResult,
        proposal: FormulaAuthoringProposal
    ) {
        _ = authoringSession.receive(.accepted(
            identity: proposal.identity,
            sourceBasis: proposal.sourceBasis,
            result: editResult
        ))
        projectionBaseDomainRevision = domainRevision
        pending = nil
    }

    private mutating func replyStale(
        _ proposal: FormulaAuthoringProposal,
        reason: PlaneExpressionStaleReason
    ) -> PlaneExpressionProposalResolution {
        _ = authoringSession.receive(.stale(
            identity: proposal.identity,
            sourceBasis: proposal.sourceBasis,
            acceptedFormula: editingProjection,
            selection: selection
        ))
        pending = nil
        return .stale(reason)
    }

    private static func canonicalSelection(
        _ proposed: AuthoringSelectionState?,
        in formula: Formula
    ) throws -> AuthoringSelectionState {
        guard let proposed else {
            let end = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
            return .caret(end)
        }
        switch proposed {
        case .caret(let position):
            return .caret(try formula.position(at: position.address))
        case .range(let selection):
            _ = try formula.normalize(selection)
            return .range(selection)
        }
    }
}

private struct PendingHostProposal {
    let identity: FormulaAuthoringProposalIdentity
    let sourceFormulaBasis: FormulaBasis
    let scopeBasis: ScopeBasis
    let domainRevision: DocumentRevision
    let session: AuthoringSessionIdentity
    let object: AuthoringObjectIdentity
}
