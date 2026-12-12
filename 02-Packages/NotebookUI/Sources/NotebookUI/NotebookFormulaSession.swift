import Formula
import FormulaUI
import Notebook

public enum NotebookFormulaSessionMode: Sendable {
    case readOnly
    case editable(shortcutPolicy: AuthoringShortcutPolicy)
}

public enum NotebookFormulaInputResult: Sendable {
    case readOnly
    case closed
    case editing(FormulaAuthoringEventResult)
}

public enum NotebookFormulaReplyResult: Sendable {
    case readOnly
    case closed
    case editing(FormulaAuthoringHostReplyResult)
}

/// A block-scoped FormulaUI adapter. It never writes the Notebook or Document.
public struct NotebookFormulaSession {
    public let blockID: NotebookBlockID
    public let sessionIdentity: AuthoringSessionIdentity
    public private(set) var isClosed = false

    private var authoringSession: AuthoringSession?
    private var readOnlyFormula: Formula?
    private var readOnlySelection: AuthoringSelectionState?

    public var isEditable: Bool { authoringSession != nil && !isClosed }
    public var hasAuthoringSession: Bool { isEditable }
    public var formula: Formula? { authoringSession?.acceptedFormula ?? readOnlyFormula }
    public var selection: AuthoringSelectionState? { authoringSession?.selection ?? readOnlySelection }
    public var pendingProposalIdentity: FormulaAuthoringProposalIdentity? {
        authoringSession?.pendingProposalIdentity
    }

    public init(
        block: FormulaBlock,
        mode: NotebookFormulaSessionMode,
        sessionIdentity: AuthoringSessionIdentity,
        initialSelection: AuthoringSelectionState? = nil
    ) throws {
        self.blockID = block.id
        self.sessionIdentity = sessionIdentity
        let formula = block.formula
        let selection = try Self.canonicalSelection(initialSelection, in: formula)

        switch mode {
        case .readOnly:
            readOnlyFormula = formula
            readOnlySelection = selection
        case .editable(let shortcutPolicy):
            authoringSession = try AuthoringSession(
                acceptedFormula: formula,
                selection: selection,
                sessionIdentity: sessionIdentity,
                objectIdentity: AuthoringObjectIdentity(rawValue: block.id.rawValue.uuidString),
                shortcutPolicy: shortcutPolicy
            )
        }
    }

    @discardableResult
    public mutating func handle(_ event: FormulaAuthoringInputEvent) throws -> NotebookFormulaInputResult {
        guard !isClosed else { return .closed }
        guard var authoringSession else { return .readOnly }
        let result = try authoringSession.handle(event)
        self.authoringSession = authoringSession
        return .editing(result)
    }

    @discardableResult
    public mutating func receive(_ reply: FormulaAuthoringHostReply) -> NotebookFormulaReplyResult {
        guard !isClosed else { return .closed }
        guard var authoringSession else { return .readOnly }
        let result = authoringSession.receive(reply)
        self.authoringSession = authoringSession
        return .editing(result)
    }

    public mutating func close() {
        guard !isClosed else { return }
        if var authoringSession {
            _ = try? authoringSession.handle(.sessionInvalidated)
            self.authoringSession = authoringSession
        }
        isClosed = true
    }

    /// Rebuilds from the currently accepted Formula snapshot; no LayoutPlan is stored as author content.
    public func makeLayoutPlan(
        metrics: any FormulaLayoutMetrics,
        request: LayoutRequest
    ) throws -> LayoutPlan {
        guard !isClosed else { throw NotebookFormulaSessionError.closed }
        guard let formula else { throw NotebookFormulaSessionError.formulaUnavailable }
        return try FormulaLayoutEngine.makePlan(for: formula, metrics: metrics, request: request)
    }

    private static func canonicalSelection(
        _ selection: AuthoringSelectionState?,
        in formula: Formula
    ) throws -> AuthoringSelectionState {
        guard let selection else {
            return .caret(try formula.position(at: FormulaAddress(location: .sequenceGap(0))))
        }
        switch selection {
        case .caret(let position):
            return .caret(try formula.position(at: position.address))
        case .range(let range):
            _ = try formula.normalize(range)
            return .range(range)
        }
    }
}

public enum NotebookFormulaSessionError: Error, Equatable, Sendable {
    case closed
    case formulaUnavailable
}
