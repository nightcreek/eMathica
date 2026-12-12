import Foundation
import DocumentModel
import DocumentRuntime
import Formula
import FormulaUI
import FunctionDefinitions
import MathSemantics
import Sampling

/// Freshness of the interpretation attempt that produced a candidate definition.
public struct SemanticAcceptanceBasis: Hashable, Sendable {
    public let formulaBasis: FormulaBasis
    public let scopeBasis: ScopeBasis
    public let attemptRevision: UInt64

    public init(formulaBasis: FormulaBasis, scopeBasis: ScopeBasis, attemptRevision: UInt64) {
        self.formulaBasis = formulaBasis
        self.scopeBasis = scopeBasis
        self.attemptRevision = attemptRevision
    }
}

/// Host-owned revision basis for one FunctionDefinition object.
public struct FunctionDefinitionBasis: Hashable, Sendable {
    public let identity: FunctionDefinitionIdentity
    public let revision: DocumentRevision

    public init(identity: FunctionDefinitionIdentity, revision: DocumentRevision) {
        self.identity = identity
        self.revision = revision
    }
}

/// Formula/scope provenance for the currently accepted function definition.
/// This is host metadata; it is not part of FunctionDefinition's mathematical value.
public struct AcceptedFunctionDefinitionSource: Sendable {
    public let acceptanceBasis: SemanticAcceptanceBasis
    public let sourceMap: FormulaSourceMap

    public init(acceptanceBasis: SemanticAcceptanceBasis, sourceMap: FormulaSourceMap) {
        self.acceptanceBasis = acceptanceBasis
        self.sourceMap = sourceMap
    }
}

/// Current interpretation or definition validation state for a Formula candidate.
public enum PlaneFunctionCandidateStatus: Equatable, Sendable {
    case noDefinition
    case accepted
    case pendingSemanticAcceptance
    case incomplete(FormulaInterpretationDiagnostic)
    case unsupported(FormulaInterpretationDiagnostic)
    case unresolved(FormulaInterpretationDiagnostic)
    case ambiguous(FormulaInterpretationDiagnostic)
    case typeMismatch(FormulaInterpretationDiagnostic)
    case conditionWhereExpressionRequired
    case interpretationFailure(FormulaInterpretationDiagnostic)
    case definitionRejected(FunctionDefinitionError)
    case functionDeleted
}

/// Result of synchronously rebuilding Formula layout for a host-confirmed Formula snapshot.
public enum PlaneFunctionLayoutRefresh: Sendable {
    case updated(LayoutPlan)
    case failed(LayoutPlanError)
}

/// Resolution of one FormulaUI proposal in the single-parameter Plane function editor.
public enum PlaneFunctionProposalResolution: Sendable {
    case definitionAccepted(
        definition: FunctionDefinition,
        definitionBasis: FunctionDefinitionBasis,
        acceptanceBasis: SemanticAcceptanceBasis,
        mapping: FormulaPositionMapping,
        layout: PlaneFunctionLayoutRefresh
    )
    case editingFormulaRetained(
        status: PlaneFunctionCandidateStatus,
        currentDefinition: FunctionDefinition?,
        definitionBasis: FunctionDefinitionBasis?,
        acceptanceBasis: SemanticAcceptanceBasis,
        mapping: FormulaPositionMapping,
        layout: PlaneFunctionLayoutRefresh
    )
    case rejectedFormulaEdit(FormulaError)
    case stale(PlaneFunctionStaleReason)
    case ignored
}

/// Immediate Formula/UI update produced before a semantic definition acceptance attempt.
public enum PlaneFunctionEditingUpdate: Sendable {
    case applied(formula: Formula, mapping: FormulaPositionMapping, layout: PlaneFunctionLayoutRefresh)
    case rejected(FormulaError)
    case stale(PlaneFunctionStaleReason)
    case ignored
}

/// Stale basis dimension detected while resolving an authoring proposal.
public enum PlaneFunctionStaleReason: Equatable, Sendable {
    case formulaBasis
    case scopeBasis
    case functionDefinitionRevision
}

public enum PlaneFunctionDefinitionHostError: Error, Equatable, Sendable {
    case initialFormulaDoesNotInterpret
    case invalidInitialSelection
    case noCurrentFunction
    case staleFunctionDefinition
    case formulaProposalPending
    case conditionRejected(FunctionDefinitionError)
}

/// Minimal host joining FormulaUI editing with a committed one-real-parameter FunctionDefinition.
///
/// Each accepted Formula edit is laid out immediately. Only a current, supported Expr that passes
/// FunctionDefinition construction updates DocumentHistory; incomplete or rejected candidates keep
/// the latest editing Formula while the prior function remains the mathematical authority.
public struct PlaneFunctionDefinitionHost {
    public let sessionIdentity: AuthoringSessionIdentity
    public private(set) var objectIdentity: AuthoringObjectIdentity
    public private(set) var scope: SymbolScope
    public private(set) var externalSymbols: Set<DeclarationIdentity> = []
    public let parameter: FunctionDefinitionParameter
    public let secondaryParameter: Symbol?
    public let functionIdentity: FunctionDefinitionIdentity
    public private(set) var candidateStatus: PlaneFunctionCandidateStatus
    public private(set) var semanticAcceptanceBasis: SemanticAcceptanceBasis
    public private(set) var acceptedSource: AcceptedFunctionDefinitionSource?
    public private(set) var currentLayoutPlan: LayoutPlan?
    public private(set) var layoutError: LayoutPlanError?

    private var definitionHistory: DocumentHistory<AcceptedDefinitionHistoryContent>
    private var authoringSession: AuthoringSession
    private var pending: PendingFunctionProposal?
    private var pendingSemanticCandidate: PendingSemanticCandidate?
    private var editingHistory: [EditingHistoryEntry]
    private var editingHistoryIndex: Int

    public var canUndoEditing: Bool { editingHistoryIndex > 0 }
    public var canRedoEditing: Bool { editingHistoryIndex + 1 < editingHistory.count }
    private var metrics: any FormulaLayoutMetrics
    private var layoutRequest: LayoutRequest
    private var layoutNavigation = LayoutNavigationState()

    public var currentEditingFormula: Formula { authoringSession.acceptedFormula }
    public var selection: AuthoringSelectionState { authoringSession.selection }
    public var hasActiveTypedRun: Bool { authoringSession.activeRunText != nil }
    public var activeTypedRunText: String? { authoringSession.activeRunText }
    public var acceptedFunctionDefinition: FunctionDefinition? {
        if case .function(let definition) = definitionHistory.current.content {
            return definition
        }
        return nil
    }
    private var acceptedImplicitExpression: Expr? {
        if case .implicit(let expression) = definitionHistory.current.content {
            return expression
        }
        return nil
    }
    public var graphDefinitionRevision: DocumentRevision { definitionHistory.current.revision }
    public var functionDefinitionBasis: FunctionDefinitionBasis? {
        if let definition = acceptedFunctionDefinition {
            return FunctionDefinitionBasis(identity: definition.identity, revision: graphDefinitionRevision)
        }
        if acceptedImplicitExpression != nil {
            return FunctionDefinitionBasis(identity: functionIdentity, revision: graphDefinitionRevision)
        }
        return nil
    }
    public var pendingProposalIdentity: FormulaAuthoringProposalIdentity? {
        authoringSession.pendingProposalIdentity
    }
    public var documentID: DocumentID { definitionHistory.current.documentID }

    /// Builds the initial accepted definition from a current, interpreted Formula projection.
    public init(
        projection: Formula,
        scope: SymbolScope,
        parameter: Symbol,
        secondaryParameter: Symbol? = nil,
        domainCondition: Condition?,
        functionIdentity: FunctionDefinitionIdentity,
        sessionIdentity: AuthoringSessionIdentity,
        objectIdentity: AuthoringObjectIdentity,
        metrics: any FormulaLayoutMetrics,
        layoutRequest: LayoutRequest,
        shortcutPolicy: AuthoringShortcutPolicy = .identifierPriority,
        initialSelection: AuthoringSelectionState? = nil,
        externalSymbols: Set<DeclarationIdentity> = []
    ) throws {
        self.externalSymbols = externalSymbols
        let interpretation: FormulaExpressionInterpretationResult?
        switch projection.interpret(as: .expression, in: scope) {
        case .expression(let current) where current.isCurrent(for: projection, in: scope):
            interpretation = current
        case .failure(_) where projection.content.isEmpty:
            interpretation = nil
        default:
            throw PlaneFunctionDefinitionHostError.initialFormulaDoesNotInterpret
        }

        let definition: FunctionDefinition?
        if let interpretation {
            do {
                definition = try FunctionDefinition(
                    identity: functionIdentity,
                    parameters: [FunctionDefinitionParameter(parameter)],
                    output: interpretation.expression,
                    condition: domainCondition,
                    in: scope,
                    allowedExternalSymbols: externalSymbols
                )
            } catch {
                throw PlaneFunctionDefinitionHostError.initialFormulaDoesNotInterpret
            }
        } else {
            definition = nil
        }

        let selection = try Self.canonicalSelection(initialSelection, in: projection)
        do {
            authoringSession = try AuthoringSession(
                acceptedFormula: projection,
                selection: selection,
                sessionIdentity: sessionIdentity,
                objectIdentity: objectIdentity,
                shortcutPolicy: shortcutPolicy
            )
        } catch {
            throw PlaneFunctionDefinitionHostError.invalidInitialSelection
        }

        self.sessionIdentity = sessionIdentity
        self.objectIdentity = objectIdentity
        self.scope = scope
        self.parameter = FunctionDefinitionParameter(parameter)
        self.secondaryParameter = secondaryParameter
        self.functionIdentity = functionIdentity
        self.candidateStatus = interpretation.map { _ in PlaneFunctionCandidateStatus.accepted } ?? .noDefinition
        self.semanticAcceptanceBasis = SemanticAcceptanceBasis(
            formulaBasis: interpretation?.basis ?? projection.basis,
            scopeBasis: interpretation?.scopeBasis ?? scope.basis,
            attemptRevision: interpretation.map { _ in UInt64(1) } ?? 0
        )
        self.acceptedSource = interpretation.map { accepted in
            AcceptedFunctionDefinitionSource(
                acceptanceBasis: SemanticAcceptanceBasis(
                    formulaBasis: accepted.basis,
                    scopeBasis: accepted.scopeBasis,
                    attemptRevision: 1
                ),
                sourceMap: accepted.sourceMap
            )
        }
        let initialHistoryContent: AcceptedDefinitionHistoryContent = definition.map { .function($0) } ?? .empty
        self.definitionHistory = DocumentHistory(content: initialHistoryContent)
        let initialEntry = EditingHistoryEntry(
            formula: projection,
            selection: selection,
            historyContent: initialHistoryContent,
            acceptedSource: self.acceptedSource,
            candidateStatus: self.candidateStatus
        )
        editingHistory = [initialEntry]
        editingHistoryIndex = 0
        self.metrics = metrics
        self.layoutRequest = layoutRequest

        do {
            currentLayoutPlan = try FormulaLayoutEngine.makePlan(
                for: projection,
                metrics: metrics,
                request: layoutRequest
            )
            layoutError = nil
        } catch let error as LayoutPlanError {
            currentLayoutPlan = nil
            layoutError = error
        }
    }

    /// Routes platform-neutral authoring events and captures all commit-relevant bases.
    @discardableResult
    public mutating func handle(_ event: FormulaAuthoringInputEvent) throws -> FormulaAuthoringEventResult {
        switch event {
        case .moveHorizontal:
            layoutNavigation.horizontalMoveCompleted()
        case .selectionChange:
            layoutNavigation.selectionChanged()
        case .boundary where authoringSession.activeRunText != nil:
            layoutNavigation.selectionChanged()
        default:
            break
        }
        let result = try authoringSession.handle(event)
        if case .proposal(let proposal, _) = result {
            pending = PendingFunctionProposal(
                identity: proposal.identity,
                sourceFormulaBasis: proposal.sourceBasis,
                scopeBasis: scope.basis,
                definitionRevision: graphDefinitionRevision,
                session: sessionIdentity,
                object: objectIdentity
            )
        }
        return result
    }

    /// Moves a collapsed caret between Formula's related structural branches using the current
    /// layout geometry. Unsupported positions and range selections remain unchanged.
    @discardableResult
    public mutating func moveVertically(_ direction: FormulaVerticalDirection) throws -> Bool {
        guard case .caret(let position) = selection,
              let target = try verticalDestination(from: position, direction: direction) else {
            layoutNavigation.selectionChanged()
            return false
        }
        guard target != position else { return false }
        _ = try authoringSession.handle(.selectionChange(.caret(target)))
        return true
    }

    /// Resolves a vertical navigation destination without changing the current selection.
    /// Hosts use this to extend ranges while keeping their anchor stable.
    public mutating func verticalDestination(
        from position: FormulaPosition,
        direction: FormulaVerticalDirection
    ) throws -> FormulaPosition? {
        guard let plan = currentLayoutPlan else {
            layoutNavigation.selectionChanged()
            return nil
        }
        return try layoutNavigation.moveVertically(
            from: position,
            direction: direction,
            formula: currentEditingFormula,
            plan: plan,
            metrics: metrics,
            request: layoutRequest
        )
    }

    /// Applies, interprets, conditionally commits, and immediately lays out one Formula proposal.
    @discardableResult
    public mutating func resolve(_ proposal: FormulaAuthoringProposal) -> PlaneFunctionProposalResolution {
        switch applyEditingProposal(proposal) {
        case .applied:
            return resolveCurrentEditingFormula() ?? .ignored
        case .rejected(let error):
            return .rejectedFormulaEdit(error)
        case .stale(let reason):
            return .stale(reason)
        case .ignored:
            return .ignored
        }
    }

    /// Applies a FormulaUI proposal and rebuilds its LayoutPlan without interpreting or committing
    /// a FunctionDefinition. UI hosts can install this result immediately, then request semantic
    /// acceptance independently from graph sampling and rendering.
    @discardableResult
    public mutating func applyEditingProposal(_ proposal: FormulaAuthoringProposal) -> PlaneFunctionEditingUpdate {
        guard let pending,
              pending.identity == proposal.identity,
              pending.sourceFormulaBasis == proposal.sourceBasis,
              pending.session == sessionIdentity,
              pending.object == objectIdentity else {
            return .ignored
        }
        guard pending.sourceFormulaBasis == currentEditingFormula.basis else {
            _ = replyStale(proposal, reason: .formulaBasis)
            return .stale(.formulaBasis)
        }
        guard pending.scopeBasis == scope.basis else {
            _ = replyStale(proposal, reason: .scopeBasis)
            return .stale(.scopeBasis)
        }
        guard pending.definitionRevision == graphDefinitionRevision else {
            _ = replyStale(proposal, reason: .functionDefinitionRevision)
            return .stale(.functionDefinitionRevision)
        }

        let edit: FormulaEditResult
        do {
            edit = try currentEditingFormula.apply(proposal.edit)
        } catch let error as FormulaError {
            reject(proposal)
            return .rejected(error)
        } catch {
            reject(proposal)
            return .rejected(.unsupported("Formula edit failed"))
        }

        acceptProjection(edit, proposal: proposal)
        let layout = refreshLayout(for: edit.formula)
        editingHistory = Array(editingHistory.prefix(editingHistoryIndex + 1))
        editingHistory.append(EditingHistoryEntry(
            formula: edit.formula,
            selection: authoringSession.selection,
            historyContent: definitionHistory.current.content,
            acceptedSource: acceptedSource,
            candidateStatus: .pendingSemanticAcceptance
        ))
        editingHistoryIndex = editingHistory.count - 1
        pendingSemanticCandidate = PendingSemanticCandidate(
            formulaBasis: edit.formula.basis,
            scopeBasis: pending.scopeBasis,
            definitionRevision: pending.definitionRevision,
            mapping: edit.mapping,
            layout: layout
        )
        editingHistory[editingHistoryIndex].workspaceCandidate = pendingSemanticCandidate
        candidateStatus = .pendingSemanticAcceptance
        return .applied(formula: edit.formula, mapping: edit.mapping, layout: layout)
    }

    /// Interprets the latest host-accepted Formula candidate and, if valid, commits a new
    /// FunctionDefinition. A changed Formula, scope, or definition revision makes the attempt stale.
    @discardableResult
    public mutating func resolveCurrentEditingFormula() -> PlaneFunctionProposalResolution? {
        guard let candidate = pendingSemanticCandidate else { return nil }
        guard candidate.formulaBasis == currentEditingFormula.basis else {
            pendingSemanticCandidate = nil
            return .stale(.formulaBasis)
        }
        guard candidate.scopeBasis == scope.basis else {
            pendingSemanticCandidate = nil
            return .stale(.scopeBasis)
        }
        guard candidate.definitionRevision == graphDefinitionRevision else {
            pendingSemanticCandidate = nil
            return .stale(.functionDefinitionRevision)
        }
        pendingSemanticCandidate = nil

        let formula = currentEditingFormula
        let nextAttempt = semanticAcceptanceBasis.attemptRevision &+ 1
        let layout = candidate.layout
        switch formula.interpret(as: .expression, in: scope) {
        case .failure(let diagnostic):
            if let secondaryParameter,
               diagnostic.category == .typeMismatch,
               diagnostic.reason == .expectedExpression {
                return resolveEquationCondition(
                    formula: formula,
                    candidate: candidate,
                    secondaryParameter: secondaryParameter,
                    nextAttempt: nextAttempt,
                    layout: layout
                )
            }
            let basis = SemanticAcceptanceBasis(
                formulaBasis: formula.basis,
                scopeBasis: scope.basis,
                attemptRevision: nextAttempt
            )
            semanticAcceptanceBasis = basis
            candidateStatus = Self.status(for: diagnostic)
            return retainedResolution(for: candidate, basis: basis, layout: layout)

        case .condition:
            if let secondaryParameter {
                return resolveEquationCondition(
                    formula: formula,
                    candidate: candidate,
                    secondaryParameter: secondaryParameter,
                    nextAttempt: nextAttempt,
                    layout: layout
                )
            }
            let basis = SemanticAcceptanceBasis(
                formulaBasis: formula.basis,
                scopeBasis: scope.basis,
                attemptRevision: nextAttempt
            )
            semanticAcceptanceBasis = basis
            candidateStatus = .conditionWhereExpressionRequired
            return retainedResolution(for: candidate, basis: basis, layout: layout)

        case .expression(let interpretation):
            guard interpretation.isCurrent(for: formula, in: scope) else {
                return .stale(.scopeBasis)
            }
            let basis = SemanticAcceptanceBasis(
                formulaBasis: interpretation.basis,
                scopeBasis: interpretation.scopeBasis,
                attemptRevision: nextAttempt
            )
            let definition: FunctionDefinition
            do {
                definition = try FunctionDefinition(
                    identity: functionIdentity,
                    parameters: [parameter],
                    output: interpretation.expression,
                    condition: acceptedFunctionDefinition?.condition,
                    in: scope,
                    allowedExternalSymbols: externalSymbols
                )
            } catch let error as FunctionDefinitionError {
                semanticAcceptanceBasis = basis
                candidateStatus = .definitionRejected(error)
                return retainedResolution(for: candidate, basis: basis, layout: layout)
            } catch {
                return .rejectedFormulaEdit(.unsupported("FunctionDefinition validation failed"))
            }

            do {
                _ = try definitionHistory.commit(.function(definition), basedOn: candidate.definitionRevision)
            } catch {
                return .stale(.functionDefinitionRevision)
            }
            semanticAcceptanceBasis = basis
            candidateStatus = .accepted
            acceptedSource = AcceptedFunctionDefinitionSource(
                acceptanceBasis: basis,
                sourceMap: interpretation.sourceMap
            )
            editingHistory[editingHistoryIndex].historyContent = definitionHistory.current.content
            editingHistory[editingHistoryIndex].acceptedSource = acceptedSource
            editingHistory[editingHistoryIndex].candidateStatus = .accepted
            guard let committed = acceptedFunctionDefinition,
                  let committedBasis = functionDefinitionBasis else { return .ignored }
            return .definitionAccepted(
                definition: committed,
                definitionBasis: committedBasis,
                acceptanceBasis: basis,
                mapping: candidate.mapping,
                layout: layout
            )
        }
    }

    /// Navigates only the draft-local steps. The starting definition and its revision are fixed.
    public mutating func moveWorkspaceEditingHistory(
        undo: Bool, from startingHost: PlaneFunctionDefinitionHost
    ) -> Bool {
        guard functionIdentity == startingHost.functionIdentity,
              graphDefinitionRevision == startingHost.graphDefinitionRevision,
              scope.basis == startingHost.scope.basis else { return false }
        let target = editingHistoryIndex + (undo ? -1 : 1)
        guard target >= startingHost.editingHistoryIndex, editingHistory.indices.contains(target) else { return false }
        let entry = editingHistory[target]
        guard entry.historyContent == definitionHistory.current.content,
              restoreEditingHistoryEntry(entry, moving: undo ? .undo : .redo) else { return false }
        editingHistoryIndex = target
        pendingSemanticCandidate = target == startingHost.editingHistoryIndex ? nil : entry.workspaceCandidate
        return true
    }

    /// Publishes one history entry for a workspace draft. Intermediate Formula edits are local
    /// to the draft and do not become document undo steps.
    public mutating func commitWorkspaceEditingFormula(
        from startingHost: PlaneFunctionDefinitionHost
    ) -> PlaneFunctionProposalResolution? {
        guard functionIdentity == startingHost.functionIdentity,
              graphDefinitionRevision == startingHost.graphDefinitionRevision,
              scope.basis == startingHost.scope.basis,
              editingHistory.indices.contains(editingHistoryIndex) else { return nil }
        let entry = editingHistory[editingHistoryIndex]
        let draftHistory = editingHistory
        let draftIndex = editingHistoryIndex
        editingHistory = Array(startingHost.editingHistory.prefix(startingHost.editingHistoryIndex + 1))
        editingHistory.append(entry)
        editingHistoryIndex = editingHistory.count - 1
        let resolution = resolveCurrentEditingFormula()
        if case .definitionAccepted? = resolution { return resolution }
        editingHistory = draftHistory
        editingHistoryIndex = draftIndex
        return resolution
    }

    private mutating func retainedResolution(
        for candidate: PendingSemanticCandidate,
        basis: SemanticAcceptanceBasis,
        layout: PlaneFunctionLayoutRefresh
    ) -> PlaneFunctionProposalResolution {
        editingHistory[editingHistoryIndex].candidateStatus = candidateStatus
        return .editingFormulaRetained(
            status: candidateStatus,
            currentDefinition: acceptedFunctionDefinition,
            definitionBasis: functionDefinitionBasis,
            acceptanceBasis: basis,
            mapping: candidate.mapping,
            layout: layout
        )
    }

    /// Replaces only layout configuration; the next accepted Formula edit uses this configuration.
    public mutating func updateLayout(metrics: any FormulaLayoutMetrics, request: LayoutRequest) {
        layoutNavigation.formulaOrLayoutBasisChanged()
        self.metrics = metrics
        layoutRequest = request
        _ = refreshLayout(for: currentEditingFormula)
    }

    /// Installs a new interpretation scope without changing the accepted function definition.
    public mutating func updateScope(_ newScope: SymbolScope) {
        scope = newScope
    }

    /// Installs a new interpretation scope and allowed external slider/parameter symbol identities.
    public mutating func updateScope(_ newScope: SymbolScope, externalSymbols: Set<DeclarationIdentity>) {
        scope = newScope
        self.externalSymbols = externalSymbols
    }

    /// Replaces the function's input-domain restriction and advances its definition revision.
    ///
    /// The condition is validated against the current scope and committed with the existing output
    /// expression. A pending Formula proposal must settle first so it cannot overwrite this update.
    @discardableResult
    public mutating func updateDomainCondition(
        _ condition: Condition?,
        basedOn basis: FunctionDefinitionBasis
    ) throws -> FunctionDefinitionBasis {
        guard functionDefinitionBasis == basis else {
            throw PlaneFunctionDefinitionHostError.staleFunctionDefinition
        }
        guard pending == nil, pendingSemanticCandidate == nil else {
            throw PlaneFunctionDefinitionHostError.formulaProposalPending
        }
        guard let current = acceptedFunctionDefinition else {
            throw PlaneFunctionDefinitionHostError.noCurrentFunction
        }
        guard current.condition != condition else { return basis }

        let updated: FunctionDefinition
        do {
            updated = try FunctionDefinition(
                identity: current.identity,
                parameters: current.parameters,
                output: current.output,
                condition: condition,
                in: scope,
                allowedExternalSymbols: externalSymbols
            )
        } catch let error as FunctionDefinitionError {
            throw PlaneFunctionDefinitionHostError.conditionRejected(error)
        }

        let snapshot = try definitionHistory.commit(.function(updated), basedOn: basis.revision)
        editingHistory = Array(editingHistory.prefix(editingHistoryIndex + 1))
        editingHistory.append(EditingHistoryEntry(
            formula: currentEditingFormula,
            selection: selection,
            historyContent: snapshot.content,
            acceptedSource: acceptedSource,
            candidateStatus: candidateStatus
        ))
        editingHistoryIndex = editingHistory.count - 1
        return FunctionDefinitionBasis(identity: updated.identity, revision: snapshot.revision)
    }

    /// Deletes graph authority explicitly without interpreting or clearing the editing Formula.
    @discardableResult
    public mutating func deleteFunction(basedOn basis: FunctionDefinitionBasis) throws -> DocumentRevision {
        guard functionDefinitionBasis == basis else {
            throw PlaneFunctionDefinitionHostError.staleFunctionDefinition
        }
        if let pending {
            _ = authoringSession.receive(.rejected(
                identity: pending.identity,
                sourceBasis: pending.sourceFormulaBasis
            ))
        }
        pending = nil
        pendingSemanticCandidate = nil
        let snapshot = try definitionHistory.commit(.empty, basedOn: graphDefinitionRevision)
        acceptedSource = nil
        candidateStatus = .functionDeleted
        editingHistory = Array(editingHistory.prefix(editingHistoryIndex + 1))
        editingHistory.append(EditingHistoryEntry(
            formula: currentEditingFormula,
            selection: selection,
            historyContent: .empty,
            acceptedSource: nil,
            candidateStatus: .functionDeleted
        ))
        editingHistoryIndex = editingHistory.count - 1
        return snapshot.revision
    }

    /// Host-owned editing history. FormulaUI and MathKeyboard only request these operations.
    @discardableResult
    public mutating func undoEditing() -> Bool {
        layoutNavigation.formulaOrLayoutBasisChanged()
        guard editingHistoryIndex > 0 else { return false }
        editingHistoryIndex -= 1
        return restoreEditingHistoryEntry(editingHistory[editingHistoryIndex], moving: .undo)
    }

    @discardableResult
    public mutating func redoEditing() -> Bool {
        layoutNavigation.formulaOrLayoutBasisChanged()
        guard editingHistoryIndex + 1 < editingHistory.count else { return false }
        editingHistoryIndex += 1
        return restoreEditingHistoryEntry(editingHistory[editingHistoryIndex], moving: .redo)
    }

    private mutating func restoreEditingHistoryEntry(
        _ entry: EditingHistoryEntry,
        moving direction: HistoryDirection
    ) -> Bool {
        if definitionHistory.current.content != entry.historyContent {
            do {
                switch direction {
                case .undo: _ = try definitionHistory.undo(basedOn: graphDefinitionRevision)
                case .redo: _ = try definitionHistory.redo(basedOn: graphDefinitionRevision)
                }
            } catch {
                return false
            }
            guard definitionHistory.current.content == entry.historyContent else { return false }
        }
        do {
            _ = try authoringSession.handle(.hostExternalReplacement(
                formula: entry.formula,
                selection: entry.selection
            ))
        } catch {
            return false
        }
        pending = nil
        pendingSemanticCandidate = nil
        acceptedSource = entry.acceptedSource
        candidateStatus = entry.candidateStatus
        _ = refreshLayout(for: entry.formula)
        return true
    }

    /// Produces the narrow stable input needed by the later Plane/Sampling adapter.
    public var downstreamInput: PlaneFunctionDownstreamInput? {
        guard let basis = functionDefinitionBasis else { return nil }
        if let definition = acceptedFunctionDefinition,
           let argument = definition.parameters.first {
            return PlaneFunctionDownstreamInput(
                functionIdentity: definition.identity,
                definition: .explicit(definition.output),
                parameter: argument.symbol,
                domainCondition: definition.condition,
                sourceRevision: basis.revision
            )
        }
        if let implicitExpression = acceptedImplicitExpression,
           let secondaryParameter {
            return PlaneFunctionDownstreamInput(
                functionIdentity: functionIdentity,
                definition: .implicit(implicitExpression, secondaryVariable: secondaryParameter),
                parameter: parameter.symbol,
                domainCondition: nil,
                sourceRevision: basis.revision
            )
        }
        return nil
    }

    private mutating func resolveEquationCondition(
        formula: Formula,
        candidate: PendingSemanticCandidate,
        secondaryParameter: Symbol,
        nextAttempt: UInt64,
        layout: PlaneFunctionLayoutRefresh
    ) -> PlaneFunctionProposalResolution {
        switch formula.interpret(as: .condition, in: scope) {
        case .failure(let diagnostic):
            let basis = SemanticAcceptanceBasis(
                formulaBasis: formula.basis,
                scopeBasis: scope.basis,
                attemptRevision: nextAttempt
            )
            semanticAcceptanceBasis = basis
            candidateStatus = Self.status(for: diagnostic)
            return retainedResolution(for: candidate, basis: basis, layout: layout)

        case .expression:
            let basis = SemanticAcceptanceBasis(
                formulaBasis: formula.basis,
                scopeBasis: scope.basis,
                attemptRevision: nextAttempt
            )
            semanticAcceptanceBasis = basis
            candidateStatus = .conditionWhereExpressionRequired
            return retainedResolution(for: candidate, basis: basis, layout: layout)

        case .condition(let interpretation):
            guard interpretation.isCurrent(for: formula, in: scope) else {
                return .stale(.scopeBasis)
            }
            let basis = SemanticAcceptanceBasis(
                formulaBasis: interpretation.basis,
                scopeBasis: interpretation.scopeBasis,
                attemptRevision: nextAttempt
            )
            guard case .comparison(.equal, let lhs, let rhs) = interpretation.condition else {
                semanticAcceptanceBasis = basis
                candidateStatus = .conditionWhereExpressionRequired
                return retainedResolution(for: candidate, basis: basis, layout: layout)
            }

            let yIdentity = secondaryParameter.declarationIdentity
            let xIdentity = parameter.symbol.declarationIdentity
            let lhsSymbols: [Symbol]
            let rhsSymbols: [Symbol]
            do {
                lhsSymbols = try lhs.symbols(using: .firstStage)
                rhsSymbols = try rhs.symbols(using: .firstStage)
            } catch {
                semanticAcceptanceBasis = basis
                candidateStatus = .conditionWhereExpressionRequired
                return .rejectedFormulaEdit(.unsupported("Equation symbol analysis failed"))
            }

            let explicitOutput: Expr?
            if lhs == .symbol(secondaryParameter), !rhsSymbols.contains(where: { $0.declarationIdentity == yIdentity }) {
                explicitOutput = rhs
            } else if rhs == .symbol(secondaryParameter), !lhsSymbols.contains(where: { $0.declarationIdentity == yIdentity }) {
                explicitOutput = lhs
            } else {
                explicitOutput = nil
            }

            if let explicitOutput {
                let definition: FunctionDefinition
                do {
                    definition = try FunctionDefinition(
                        identity: functionIdentity,
                        parameters: [parameter],
                        output: explicitOutput,
                        condition: acceptedFunctionDefinition?.condition,
                        in: scope,
                        allowedExternalSymbols: externalSymbols
                    )
                } catch let error as FunctionDefinitionError {
                    semanticAcceptanceBasis = basis
                    candidateStatus = .definitionRejected(error)
                    return retainedResolution(for: candidate, basis: basis, layout: layout)
                } catch {
                    return .rejectedFormulaEdit(.unsupported("FunctionDefinition validation failed"))
                }
                do {
                    _ = try definitionHistory.commit(.function(definition), basedOn: candidate.definitionRevision)
                } catch {
                    return .stale(.functionDefinitionRevision)
                }
                semanticAcceptanceBasis = basis
                candidateStatus = .accepted
                acceptedSource = AcceptedFunctionDefinitionSource(
                    acceptanceBasis: basis,
                    sourceMap: interpretation.sourceMap
                )
                editingHistory[editingHistoryIndex].historyContent = definitionHistory.current.content
                editingHistory[editingHistoryIndex].acceptedSource = acceptedSource
                editingHistory[editingHistoryIndex].candidateStatus = .accepted
                guard let committed = acceptedFunctionDefinition,
                      let committedBasis = functionDefinitionBasis else { return .ignored }
                return .definitionAccepted(
                    definition: committed,
                    definitionBasis: committedBasis,
                    acceptanceBasis: basis,
                    mapping: candidate.mapping,
                    layout: layout
                )
            }

            // General implicit equation F(x, y) = lhs - rhs = 0
            let allSymbols = lhsSymbols + rhsSymbols
            if let foreign = allSymbols.first(where: {
                $0.declarationIdentity != xIdentity
                    && $0.declarationIdentity != yIdentity
                    && !externalSymbols.contains($0.declarationIdentity)
            }) {
                semanticAcceptanceBasis = basis
                candidateStatus = .definitionRejected(.unsupportedExternalSymbol(foreign.name))
                return retainedResolution(for: candidate, basis: basis, layout: layout)
            }

            let implicitExpr = Expr.binary(.subtract, lhs, rhs)
            let placeholderDefinition: FunctionDefinition
            do {
                try scope.validate(implicitExpr, using: .firstStage)
                placeholderDefinition = try FunctionDefinition(
                    identity: functionIdentity,
                    parameters: [parameter],
                    output: .number(try ExactNumber(numerator: 0)),
                    condition: nil,
                    in: scope
                )
            } catch let error as FunctionDefinitionError {
                semanticAcceptanceBasis = basis
                candidateStatus = .definitionRejected(error)
                return retainedResolution(for: candidate, basis: basis, layout: layout)
            } catch {
                semanticAcceptanceBasis = basis
                candidateStatus = .definitionRejected(.invalidScopeReference)
                return retainedResolution(for: candidate, basis: basis, layout: layout)
            }

            do {
                _ = try definitionHistory.commit(.implicit(implicitExpr), basedOn: candidate.definitionRevision)
            } catch {
                return .stale(.functionDefinitionRevision)
            }
            semanticAcceptanceBasis = basis
            candidateStatus = .accepted
            acceptedSource = AcceptedFunctionDefinitionSource(
                acceptanceBasis: basis,
                sourceMap: interpretation.sourceMap
            )
            editingHistory[editingHistoryIndex].historyContent = definitionHistory.current.content
            editingHistory[editingHistoryIndex].acceptedSource = acceptedSource
            editingHistory[editingHistoryIndex].candidateStatus = .accepted
            guard let committedBasis = functionDefinitionBasis else { return .ignored }
            return .definitionAccepted(
                definition: placeholderDefinition,
                definitionBasis: committedBasis,
                acceptanceBasis: basis,
                mapping: candidate.mapping,
                layout: layout
            )
        }
    }

    private mutating func acceptProjection(_ result: FormulaEditResult, proposal: FormulaAuthoringProposal) {
        _ = authoringSession.receive(.accepted(
            identity: proposal.identity,
            sourceBasis: proposal.sourceBasis,
            result: result
        ))
        pending = nil
    }

    private mutating func reject(_ proposal: FormulaAuthoringProposal) {
        _ = authoringSession.receive(.rejected(identity: proposal.identity, sourceBasis: proposal.sourceBasis))
        pending = nil
    }

    private mutating func replyStale(
        _ proposal: FormulaAuthoringProposal,
        reason: PlaneFunctionStaleReason
    ) -> PlaneFunctionProposalResolution {
        _ = authoringSession.receive(.stale(
            identity: proposal.identity,
            sourceBasis: proposal.sourceBasis,
            acceptedFormula: currentEditingFormula,
            selection: selection
        ))
        pending = nil
        return .stale(reason)
    }

    private mutating func refreshLayout(for formula: Formula) -> PlaneFunctionLayoutRefresh {
        currentLayoutPlan = nil
        layoutError = nil
        do {
            let plan = try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: layoutRequest)
            currentLayoutPlan = plan
            return .updated(plan)
        } catch let error as LayoutPlanError {
            layoutError = error
            return .failed(error)
        } catch {
            layoutError = .invalidGeometry
            return .failed(.invalidGeometry)
        }
    }

    private static func status(for diagnostic: FormulaInterpretationDiagnostic) -> PlaneFunctionCandidateStatus {
        switch diagnostic.category {
        case .incomplete: .incomplete(diagnostic)
        case .unsupported: .unsupported(diagnostic)
        case .unresolved: .unresolved(diagnostic)
        case .ambiguous: .ambiguous(diagnostic)
        case .typeMismatch:
            if diagnostic.reason == .expectedExpression {
                .conditionWhereExpressionRequired
            } else {
                .typeMismatch(diagnostic)
            }
        case .invalidSyntax, .constructionFailure, .resourceLimitExceeded: .interpretationFailure(diagnostic)
        }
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

/// The already accepted mathematical input exposed to a downstream Plane adapter.
public struct PlaneFunctionDownstreamInput: Sendable {
    public let functionIdentity: FunctionDefinitionIdentity
    public let definition: CurveSamplingDefinition
    /// The first scalar component, retained for CAS actions that operate on one authored component.
    public var output: Expr { definition.primaryExpression }
    public let parameter: Symbol
    /// The accepted FunctionDefinition input-domain restriction, including explicit `nil`.
    public let domainCondition: Condition?
    public let sourceRevision: DocumentRevision
    public var definitionBasis: FunctionDefinitionBasis {
        FunctionDefinitionBasis(identity: functionIdentity, revision: sourceRevision)
    }

    public init(
        functionIdentity: FunctionDefinitionIdentity,
        definition: CurveSamplingDefinition,
        parameter: Symbol,
        domainCondition: Condition?,
        sourceRevision: DocumentRevision
    ) {
        self.functionIdentity = functionIdentity
        self.definition = definition
        self.parameter = parameter
        self.domainCondition = domainCondition
        self.sourceRevision = sourceRevision
    }

    public init(
        functionIdentity: FunctionDefinitionIdentity,
        definition: CurveSamplingDefinition,
        parameter: Symbol,
        domainCondition: Condition?,
        sourceRevision: UInt64
    ) {
        self.init(
            functionIdentity: functionIdentity,
            definition: definition,
            parameter: parameter,
            domainCondition: domainCondition,
            sourceRevision: DocumentRevision(rawValue: sourceRevision)
        )
    }
}

private struct PendingFunctionProposal {
    let identity: FormulaAuthoringProposalIdentity
    let sourceFormulaBasis: FormulaBasis
    let scopeBasis: ScopeBasis
    let definitionRevision: DocumentRevision
    let session: AuthoringSessionIdentity
    let object: AuthoringObjectIdentity
}

private struct PendingSemanticCandidate {
    let formulaBasis: FormulaBasis
    let scopeBasis: ScopeBasis
    let definitionRevision: DocumentRevision
    let mapping: FormulaPositionMapping
    let layout: PlaneFunctionLayoutRefresh
}

private enum HistoryDirection {
    case undo
    case redo
}

private enum AcceptedDefinitionHistoryContent: Equatable, Sendable {
    case function(FunctionDefinition)
    case implicit(Expr)
    case empty
}

private struct EditingHistoryEntry {
    let formula: Formula
    let selection: AuthoringSelectionState
    var historyContent: AcceptedDefinitionHistoryContent
    var acceptedSource: AcceptedFunctionDefinitionSource?
    var candidateStatus: PlaneFunctionCandidateStatus
    var workspaceCandidate: PendingSemanticCandidate? = nil
}
