import Formula

public struct AuthoringSessionIdentity: Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

public struct AuthoringObjectIdentity: Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

public struct FormulaAuthoringProposalIdentity: Hashable, Sendable {
    public let session: AuthoringSessionIdentity
    public let object: AuthoringObjectIdentity
    public let sequence: UInt64

    public init(session: AuthoringSessionIdentity, object: AuthoringObjectIdentity, sequence: UInt64) {
        self.session = session
        self.object = object
        self.sequence = sequence
    }
}

/// Deliberately supplied by the caller; this first slice does not choose product precedence.
public enum AuthoringShortcutPolicy: Equatable, Sendable {
    case shortcutPriority
    case identifierPriority
}

public enum AuthoringSelectionState: Hashable, Sendable {
    case caret(FormulaPosition)
    case range(FormulaSelection)
}

public enum AuthoringBoundary: Sendable {
    case space
    case punctuation(Character)
    case enter
    case explicitCommit
    case tap
}

public enum ExplicitFormulaKeyCommand: Sendable {
    case insertSymbol(String)
    case insertOperation(String)
    case insertTypedOperation(FormulaOperator)
    case insertTemplate(FormulaTemplateKind)
    case insertPi
    case fractionTemplate
    case sineTemplate
    case cosineTemplate
    case groupTemplate(FormulaGroupDelimiter)
    case comparisonTemplate(FormulaComparisonOperator)
    case allOfTemplate
    case isDefinedTemplate
    case squareRoot
    case superscriptTemplate
    case squareTemplate
    case subscriptTemplate
}

/// Input source is retained on the proposal so hosts can distinguish typing from direct commands.
public enum FormulaAuthoringInputSource: Equatable, Sendable {
    case typedText
    case explicitVirtualKey
    case compositionCommit
    case paste
}

public enum FormulaAuthoringActionKind: Equatable, Sendable {
    case ordinaryText
    case numberRun
    case namedOperator
    case symbolShortcut
    case structuralShortcut
    case relationShortcut
    case explicitCommand
    case paste
}

/// Events keep platform-neutral sources distinct; platform key and IME APIs are outside this package slice.
public enum FormulaAuthoringInputEvent: Sendable {
    case typedGrapheme(Character)
    case explicitVirtualKey(ExplicitFormulaKeyCommand)
    case boundary(AuthoringBoundary)
    case backspace
    case moveHorizontal(FormulaHorizontalDirection)
    case selectionChange(AuthoringSelectionState)
    case paste(String)
    case compositionUpdate(String)
    case compositionCommit(String)
    case compositionCancel
    case hostExternalReplacement(formula: Formula, selection: AuthoringSelectionState)
    case hostObjectSwitch(
        object: AuthoringObjectIdentity,
        formula: Formula,
        selection: AuthoringSelectionState
    )
    case sessionInvalidated
}

/// Immutable typed edit intent. The host alone applies it to its accepted Formula.
public struct FormulaAuthoringProposal: Sendable {
    public let identity: FormulaAuthoringProposalIdentity
    public let sourceBasis: FormulaBasis
    public let source: FormulaAuthoringInputSource
    public let kind: FormulaAuthoringActionKind
    public let edit: FormulaEdit

    init(
        identity: FormulaAuthoringProposalIdentity,
        sourceBasis: FormulaBasis,
        source: FormulaAuthoringInputSource,
        kind: FormulaAuthoringActionKind,
        edit: FormulaEdit
    ) {
        self.identity = identity
        self.sourceBasis = sourceBasis
        self.source = source
        self.kind = kind
        self.edit = edit
    }
}

public enum FormulaAuthoringEventResult: Sendable {
    case preview(String)
    case compositionPreview(String)
    case compositionCleared
    case runCleared
    /// A non-nil retry is safe to replay after acceptance. Position-bound selection events require a fresh position.
    case proposal(FormulaAuthoringProposal, retryAfterAcceptance: FormulaAuthoringInputEvent?)
    case selectionChanged
    case noChange
    case unhandled
    /// The event was not consumed; the caller owns retaining, retrying, or discarding it after the host reply.
    case backpressured
    case sessionClosed
}

public enum FormulaAuthoringPlacementFailure: Sendable {
    case targetCouldNotBeProven
    case formulaRejectedTarget
}

public enum FormulaAuthoringPlacementResult: Sendable {
    case notRequested
    case placed(FormulaPosition)
    case fallbackToEditCaret(FormulaAuthoringPlacementFailure)
}

public enum FormulaAuthoringHostReply: Sendable {
    case accepted(
        identity: FormulaAuthoringProposalIdentity,
        sourceBasis: FormulaBasis,
        result: FormulaEditResult
    )
    case rejected(
        identity: FormulaAuthoringProposalIdentity,
        sourceBasis: FormulaBasis
    )
    case stale(
        identity: FormulaAuthoringProposalIdentity,
        sourceBasis: FormulaBasis,
        acceptedFormula: Formula,
        selection: AuthoringSelectionState
    )
}

public enum FormulaAuthoringHostReplyResult: Sendable {
    case accepted(FormulaAuthoringPlacementResult)
    case rejected
    case stale
    case ignored
    case invalidHostResult
    case invalidHostSnapshot
}

/// Non-visual authoring state. It stores one host-accepted Formula and transient input state only.
public struct AuthoringSession {
    public private(set) var acceptedFormula: Formula
    public private(set) var selection: AuthoringSelectionState
    public private(set) var activeRunText: String?
    public private(set) var compositionPreview: String?
    public private(set) var pendingProposalIdentity: FormulaAuthoringProposalIdentity?
    public let shortcutPolicy: AuthoringShortcutPolicy
    public private(set) var sessionIdentity: AuthoringSessionIdentity
    public private(set) var objectIdentity: AuthoringObjectIdentity
    public private(set) var isClosed = false

    private var activeRun: ActiveRun?
    private var pendingProposal: PendingProposal?
    private var numericContinuationCaret: FormulaPosition?
    private var nextProposalSequence: UInt64 = 1
    private let resolver = ShortcutResolver()

    public var sourceBasis: FormulaBasis { acceptedFormula.basis }

    public init(
        acceptedFormula: Formula,
        selection: AuthoringSelectionState,
        sessionIdentity: AuthoringSessionIdentity,
        objectIdentity: AuthoringObjectIdentity,
        shortcutPolicy: AuthoringShortcutPolicy
    ) throws {
        self.acceptedFormula = acceptedFormula
        self.selection = try Self.canonicalize(selection, in: acceptedFormula)
        self.sessionIdentity = sessionIdentity
        self.objectIdentity = objectIdentity
        self.shortcutPolicy = shortcutPolicy
    }

    @discardableResult
    public mutating func handle(_ event: FormulaAuthoringInputEvent) throws -> FormulaAuthoringEventResult {
        if isClosed { return .sessionClosed }

        switch event {
        case .hostExternalReplacement(let formula, let selection):
            try installExternal(formula: formula, selection: selection)
            return .selectionChanged

        case .hostObjectSwitch(let object, let formula, let selection):
            let canonical = try Self.canonicalize(selection, in: formula)
            objectIdentity = object
            install(formula: formula, selection: canonical)
            return .selectionChanged

        case .sessionInvalidated:
            isClosed = true
            clearTransientState()
            return .sessionClosed

        default:
            break
        }

        guard pendingProposal == nil else { return .backpressured }

        switch event {
        case .typedGrapheme(let grapheme):
            if resolver.alphabet(for: grapheme) != .digits { numericContinuationCaret = nil }
        case .boundary(.explicitCommit):
            break
        default:
            numericContinuationCaret = nil
        }

        switch event {
        case .compositionUpdate, .compositionCommit, .compositionCancel:
            break
        default:
            compositionPreview = nil
        }

        switch event {
        case .typedGrapheme(let grapheme):
            return try receiveTyped(grapheme, originalEvent: event)

        case .explicitVirtualKey(let command):
            if activeRun != nil { return try sealForRetry(event) }
            if case .insertTypedOperation(let operation) = command, operation.comparison != nil {
                return try makeLinearComparisonProposal(operation)
            }
            if case .range = selection {
                switch command {
                case .fractionTemplate:
                    return try wrapCurrentSelection(using: .fraction, branchPath: [.denominator])
                case .squareRoot:
                    return try wrapCurrentSelection(using: .squareRoot, branchPath: [.radicand])
                case .sineTemplate:
                    return try wrapCurrentSelection(using: .sine, branchPath: [.sineArgument])
                case .cosineTemplate:
                    return try wrapCurrentSelection(using: .cosine, branchPath: [.cosineArgument])
                case .groupTemplate(let delimiter):
                    return try wrapCurrentSelection(using: .group(delimiter), branchPath: [.groupContent])
                case .superscriptTemplate:
                    return try wrapCurrentSelection(using: .superscript(exponent: []), branchPath: [.superscriptContent])
                case .squareTemplate:
                    return try wrapCurrentSelection(
                        using: .superscript(exponent: [.number("2")]),
                        afterInsertedNode: true
                    )
                case .subscriptTemplate:
                    return try wrapCurrentSelection(using: .subscripted, branchPath: [.subscriptContent])
                case .insertTemplate(let templateKind):
                    guard let branch = selectionWrappingBranch(for: templateKind) else { return .unhandled }
                    let nextBranch = selectionWrappingNextBranch(for: templateKind, after: branch)
                    return try wrapCurrentSelection(
                        using: .template(kind: templateKind, branch: branch),
                        branchPath: [.templateBranch(nextBranch)]
                    )
                case .comparisonTemplate, .allOfTemplate, .isDefinedTemplate:
                    // These condition constructors do not have a single expression branch
                    // into which an arbitrary selected Formula sequence can be moved.
                    return .unhandled
                default:
                    break
                }
            }
            if case .fractionTemplate = command {
                return try makeTemplateWrappingPrevious(
                    emptyNode: .fraction(numerator: [], denominator: []),
                    wrapping: { .fraction(numerator: [$0], denominator: []) },
                    emptyPlacement: [.numerator],
                    wrappedPlacement: [.denominator]
                )
            }
            if case .squareRoot = command {
                return try makeTemplateWrappingPrevious(
                    emptyNode: .squareRoot(radicand: [.slot(role: .radicand, content: [])]),
                    wrapping: { .squareRoot(radicand: [.slot(role: .radicand, content: [$0])]) },
                    emptyPlacement: [.radicand, .item(0), .slotContent],
                    wrappedPlacement: [.radicand, .item(0), .slotContent]
                )
            }
            if case .sineTemplate = command {
                return try makeTemplateWrappingPrevious(
                    emptyNode: .sine(argument: []),
                    wrapping: { .sine(argument: [$0]) },
                    emptyPlacement: [.sineArgument],
                    wrappedPlacement: [.sineArgument]
                )
            }
            if case .cosineTemplate = command {
                return try makeTemplateWrappingPrevious(
                    emptyNode: .cosine(argument: []),
                    wrapping: { .cosine(argument: [$0]) },
                    emptyPlacement: [.cosineArgument],
                    wrappedPlacement: [.cosineArgument]
                )
            }
            if case .groupTemplate(let delimiter) = command {
                return try makeTemplateWrappingPrevious(
                    emptyNode: .group(delimiter: delimiter, content: []),
                    wrapping: { .group(delimiter: delimiter, content: [$0]) },
                    emptyPlacement: [.groupContent],
                    wrappedPlacement: [.groupContent]
                )
            }
            if case .superscriptTemplate = command {
                return try makeSuperscriptTemplateProposal(exponent: [])
            }
            if case .squareTemplate = command {
                return try makeSuperscriptTemplateProposal(exponent: [.number("2")])
            }
            if case .subscriptTemplate = command {
                return try makeSubscriptTemplateProposal()
            }
            if case .comparisonTemplate(let relation) = command {
                return try makeComparisonTemplateProposal(relation: relation)
            }
            let (nodes, kind, placement) = try commandPayload(command)
            return makeProposal(
                nodes: nodes,
                kind: kind,
                source: .explicitVirtualKey,
                target: selection,
                placement: placement
            )

        case .boundary(let boundary):
            let allowsNumericContinuation: Bool
            if case .explicitCommit = boundary { allowsNumericContinuation = true }
            else { allowsNumericContinuation = false }
            return sealActiveRun(
                retryAfterAcceptance: nil,
                allowsNumericContinuation: allowsNumericContinuation
            )

        case .backspace:
            if activeRun != nil { return backspaceActiveRun() }
            switch selection {
            case .range(let range):
                return makeDeletionProposal(for: range)
            case .caret(let caret):
                if let unwrap = try comparisonUnwrapProposal(at: caret) {
                    return unwrap
                }
                if let edit = try acceptedFormula.removingEmptyTemplate(at: caret) {
                    return makeProposal(
                        nodes: [],
                        kind: .explicitCommand,
                        source: .explicitVirtualKey,
                        target: .caret(caret),
                        placement: nil,
                        editOverride: edit
                    )
                }
                // Match arrow navigation at coincident stops, but never turn an
                // actual cross-branch move into a deletion (e.g. denominator → numerator).
                var effective = caret
                for _ in 0..<16 {
                    guard let previous = try acceptedFormula.logicalNeighbor(of: effective, direction: .left),
                          previous != effective else { return .noChange }
                    if try isZeroAdvanceTransition(from: effective, to: previous, direction: .left) {
                        effective = previous
                        continue
                    }
                    if case .sequenceGap = previous.address.location,
                       case .sequenceGap = effective.address.location,
                       previous.address.path != effective.address.path {
                        selection = .caret(previous)
                        return .selectionChanged
                    }
                    return makeDeletionProposal(for: FormulaSelection(anchor: previous, focus: effective))
                }
                return .noChange
            }

        case .moveHorizontal(let direction):
            if activeRun != nil { return try sealForRetry(event) }
            return try moveCaret(direction)

        case .selectionChange(let newSelection):
            if activeRun != nil { return try sealForRetry(event) }
            selection = try Self.canonicalize(newSelection, in: acceptedFormula)
            return .selectionChanged

        case .paste(let text):
            if activeRun != nil { return try sealForRetry(event) }
            let nodes = text.split(whereSeparator: \.isWhitespace).map { FormulaNode.symbol(String($0)) }
            guard !nodes.isEmpty else { return .noChange }
            return makeProposal(
                nodes: nodes,
                kind: .paste,
                source: .paste,
                target: selection,
                placement: nil
            )

        case .compositionUpdate(let text):
            if activeRun != nil { return try sealForRetry(event) }
            compositionPreview = text
            return .compositionPreview(text)

        case .compositionCommit(let text):
            if activeRun != nil { return try sealForRetry(event) }
            compositionPreview = nil
            return try commitComposition(text)

        case .compositionCancel:
            let hadPreview = compositionPreview != nil
            compositionPreview = nil
            return hadPreview ? .compositionCleared : .noChange

        case .hostExternalReplacement, .hostObjectSwitch, .sessionInvalidated:
            preconditionFailure("Lifecycle events are handled before pending-proposal backpressure")
        }
    }

    @discardableResult
    public mutating func receive(_ reply: FormulaAuthoringHostReply) -> FormulaAuthoringHostReplyResult {
        guard !isClosed, let pending = pendingProposal else { return .ignored }

        switch reply {
        case .accepted(let identity, let sourceBasis, let result):
            guard matches(identity: identity, sourceBasis: sourceBasis, pending: pending) else {
                return .ignored
            }
            guard result.mapping.sourceBasis == pending.sourceBasis,
                  result.mapping.targetBasis == result.formula.basis,
                  result.caret.basis == result.formula.basis,
                  let canonicalCaret = try? result.formula.position(at: result.caret.address),
                  canonicalCaret == result.caret else {
                clearPendingState()
                return .invalidHostResult
            }

            acceptedFormula = result.formula
            selection = .caret(canonicalCaret)
            let previousItem = try? result.formula.precedingItem(before: canonicalCaret)
            let caretFollowsNumber: Bool
            if let previousItem, case .number = previousItem.node {
                caretFollowsNumber = true
            } else {
                caretFollowsNumber = false
            }
            numericContinuationCaret = pending.allowsNumericContinuation && caretFollowsNumber
                ? canonicalCaret : nil
            clearPendingState()

            guard let placement = pending.placement else { return .accepted(.notRequested) }
            switch placement {
            case .afterInsertedNode:
                selection = .caret(canonicalCaret)
                return .accepted(.placed(canonicalCaret))
            case .sequenceGap(let path, let offset):
                if let target = try? result.formula.position(at: FormulaAddress(path: path, location: .sequenceGap(offset))) {
                    selection = .caret(target)
                    return .accepted(.placed(target))
                }
                return .accepted(.fallbackToEditCaret(.targetCouldNotBeProven))
            case .insertedBranch(let branchPath):
                guard case .sequenceGap(let endIndex) = result.caret.address.location,
                      endIndex >= pending.insertedNodeCount else {
                    return .accepted(.fallbackToEditCaret(.targetCouldNotBeProven))
                }
                let insertedNodeIndex = endIndex - pending.insertedNodeCount
                let address = FormulaAddress(
                    path: result.caret.address.path + [.item(insertedNodeIndex)] + branchPath,
                    location: .sequenceGap(0)
                )
                guard let position = try? acceptedFormula.position(at: address) else {
                    return .accepted(.fallbackToEditCaret(.formulaRejectedTarget))
                }
                selection = .caret(position)
                return .accepted(.placed(position))
            }

        case .rejected(let identity, let sourceBasis):
            guard matches(identity: identity, sourceBasis: sourceBasis, pending: pending),
                  sourceBasis == acceptedFormula.basis else { return .ignored }
            numericContinuationCaret = nil
            clearPendingState()
            return .rejected

        case .stale(let identity, let sourceBasis, let formula, let hostSelection):
            guard matches(identity: identity, sourceBasis: sourceBasis, pending: pending) else {
                return .ignored
            }
            guard let canonical = try? Self.canonicalize(hostSelection, in: formula) else {
                clearPendingState()
                return .invalidHostSnapshot
            }
            install(formula: formula, selection: canonical)
            return .stale
        }
    }

    private func matches(
        identity: FormulaAuthoringProposalIdentity,
        sourceBasis: FormulaBasis,
        pending: PendingProposal
    ) -> Bool {
        identity == pending.identity
            && identity.session == sessionIdentity
            && identity.object == objectIdentity
            && sourceBasis == pending.sourceBasis
            && pending.identity == pendingProposalIdentity
            && acceptedFormula.basis == pending.sourceBasis
    }

    private mutating func receiveTyped(
        _ grapheme: Character,
        originalEvent: FormulaAuthoringInputEvent
    ) throws -> FormulaAuthoringEventResult {
        let alphabet = resolver.alphabet(for: grapheme)
        if var run = activeRun {
            guard run.alphabet == alphabet else { return try sealForRetry(originalEvent) }
            run.graphemes.append(grapheme)
            run.candidateState = resolver.state(for: run.text, alphabet: alphabet)
            if let resolution = resolver.update(run, policy: shortcutPolicy) {
                activeRun = nil
                activeRunText = nil
                return makeProposal(
                    nodes: resolution.nodes,
                    kind: resolution.kind,
                    source: run.source,
                    target: run.target,
                    placement: resolution.kind == .structuralShortcut
                        ? .insertedBranch([.radicand, .item(0), .slotContent])
                        : nil
                )
            }
            activeRun = run
            activeRunText = run.text
            return .preview(run.text)
        }

        let numericContinuation = numericContinuationTarget(for: grapheme)
        let initialText = (numericContinuation?.lexeme ?? "") + String(grapheme)
        let run = ActiveRun(
            graphemes: Array(initialText),
            alphabet: alphabet,
            target: numericContinuation?.selection ?? selection,
            sourceBasis: acceptedFormula.basis,
            source: .typedText,
            candidateState: resolver.state(for: initialText, alphabet: alphabet)
        )
        if let resolution = resolver.update(run, policy: shortcutPolicy) {
            return makeProposal(
                nodes: resolution.nodes,
                kind: resolution.kind,
                source: run.source,
                target: run.target,
                placement: resolution.kind == .structuralShortcut
                    ? .insertedBranch([.radicand, .item(0), .slotContent])
                    : nil
            )
        }
        activeRun = run
        activeRunText = run.text
        return .preview(run.text)
    }

    /// Adjacent numeric keypad commits should keep editing one Formula number run.
    /// A caller may commit each virtual-key tap independently; when its caret remains just
    /// after a number, seed the next digit run with that number and replace it atomically.
    private mutating func numericContinuationTarget(
        for grapheme: Character
    ) -> (lexeme: String, selection: AuthoringSelectionState)? {
        guard resolver.alphabet(for: grapheme) == .digits,
              let continuationCaret = numericContinuationCaret,
              continuationCaret.basis == acceptedFormula.basis,
              selection == .caret(continuationCaret),
              let (node, range) = try? acceptedFormula.precedingItem(before: continuationCaret),
              case .number(let lexeme) = node else {
            numericContinuationCaret = nil
            return nil
        }
        numericContinuationCaret = nil
        guard grapheme != "." || !lexeme.contains(".") else { return nil }
        return (lexeme, .range(range))
    }

    private mutating func backspaceActiveRun() -> FormulaAuthoringEventResult {
        guard var run = activeRun else { return .unhandled }
        guard !run.graphemes.isEmpty else { return .unhandled }
        run.graphemes.removeLast()
        guard !run.graphemes.isEmpty else {
            activeRun = nil
            activeRunText = nil
            return .runCleared
        }
        run.candidateState = resolver.state(for: run.text, alphabet: run.alphabet)
        activeRun = run
        activeRunText = run.text
        return .preview(run.text)
    }

    private mutating func makeDeletionProposal(for range: FormulaSelection) -> FormulaAuthoringEventResult {
        makeProposal(
            nodes: [],
            kind: .explicitCommand,
            source: .explicitVirtualKey,
            target: .range(range),
            placement: nil,
            editOverride: .delete(range)
        )
    }

    private mutating func sealActiveRun(
        retryAfterAcceptance: FormulaAuthoringInputEvent?,
        allowsNumericContinuation: Bool = false
    ) -> FormulaAuthoringEventResult {
        guard let run = activeRun else { return .noChange }
        activeRun = nil
        activeRunText = nil
        guard run.sourceBasis == acceptedFormula.basis,
              let resolution = resolver.seal(run, policy: shortcutPolicy) else {
            return .noChange
        }
        return makeProposal(
            nodes: resolution.nodes,
            kind: resolution.kind,
            source: run.source,
            target: run.target,
            placement: resolution.kind == .structuralShortcut
                ? .insertedBranch([.radicand, .item(0), .slotContent])
                : nil,
            allowsNumericContinuation: allowsNumericContinuation && run.alphabet == .digits,
            retryAfterAcceptance: retryAfterAcceptance
        )
    }

    private mutating func sealForRetry(_ event: FormulaAuthoringInputEvent) throws -> FormulaAuthoringEventResult {
        if case .selectionChange = event {
            return sealActiveRun(retryAfterAcceptance: nil)
        }
        return sealActiveRun(retryAfterAcceptance: event)
    }

    private mutating func commitComposition(_ text: String) throws -> FormulaAuthoringEventResult {
        guard let first = text.first else { return .noChange }
        let alphabet = resolver.alphabet(for: first)
        guard text.allSatisfy({ resolver.alphabet(for: $0) == alphabet }) else {
            return .unhandled
        }
        let run = ActiveRun(
            graphemes: Array(text),
            alphabet: alphabet,
            target: selection,
            sourceBasis: acceptedFormula.basis,
            source: .compositionCommit,
            candidateState: resolver.state(for: text, alphabet: alphabet)
        )
        guard let resolution = resolver.seal(run, policy: shortcutPolicy) else { return .noChange }
        return makeProposal(
            nodes: resolution.nodes,
            kind: resolution.kind,
            source: .compositionCommit,
            target: run.target,
            placement: resolution.kind == .structuralShortcut
                ? .insertedBranch([.radicand, .item(0), .slotContent])
                : nil
        )
    }

    private mutating func makeProposal(
        nodes: [FormulaNode],
        kind: FormulaAuthoringActionKind,
        source: FormulaAuthoringInputSource,
        target: AuthoringSelectionState,
        placement: PlacementIntent?,
        editOverride: FormulaEdit? = nil,
        insertedNodeCount: Int? = nil,
        allowsNumericContinuation: Bool = false,
        retryAfterAcceptance: FormulaAuthoringInputEvent? = nil
    ) -> FormulaAuthoringEventResult {
        let edit: FormulaEdit
        if let editOverride {
            edit = editOverride
        } else {
            switch target {
            case .caret(let position):
                edit = .insert(nodes, at: position)
            case .range(let range):
                edit = .replace(range, with: nodes)
            }
        }
        let identity = FormulaAuthoringProposalIdentity(
            session: sessionIdentity,
            object: objectIdentity,
            sequence: nextProposalSequence
        )
        nextProposalSequence &+= 1
        let proposal = FormulaAuthoringProposal(
            identity: identity,
            sourceBasis: acceptedFormula.basis,
            source: source,
            kind: kind,
            edit: edit
        )
        let pending = PendingProposal(
            identity: identity,
            sourceBasis: acceptedFormula.basis,
            placement: placement,
            insertedNodeCount: insertedNodeCount ?? nodes.count,
            allowsNumericContinuation: allowsNumericContinuation
        )
        pendingProposal = pending
        pendingProposalIdentity = identity
        compositionPreview = nil
        return .proposal(proposal, retryAfterAcceptance: retryAfterAcceptance)
    }

    private mutating func wrapCurrentSelection(
        using wrapper: FormulaSelectionWrapper,
        branchPath: [FormulaPathComponent]? = nil,
        afterInsertedNode: Bool = false
    ) throws -> FormulaAuthoringEventResult {
        guard case .range(let range) = selection else { return .unhandled }
        let normalized = try acceptedFormula.normalize(range)
        guard normalized.lower != normalized.upper,
              selectionSequencePath(normalized.lower) == selectionSequencePath(normalized.upper) else {
            return .unhandled
        }
        let placement: PlacementIntent?
        if afterInsertedNode {
            placement = .afterInsertedNode
        } else if let branchPath {
            placement = .insertedBranch(branchPath)
        } else {
            placement = nil
        }
        return makeProposal(
            nodes: [],
            kind: .explicitCommand,
            source: .explicitVirtualKey,
            target: .range(range),
            placement: placement,
            editOverride: .wrap(range, using: wrapper),
            insertedNodeCount: 1
        )
    }

    private func selectionWrappingBranch(for kind: FormulaTemplateKind) -> FormulaTemplateBranch? {
        switch kind {
        case .application(let function):
            switch function {
            case .minimum, .maximum: .component(0)
            default: .argument
            }
        case .logarithmWithBase:
            .argument
        case .indexedRoot, .cubeRoot:
            .radicand
        case .vector, .overline:
            .value
        case .powerSet, .power:
            .base
        case .integral, .summation, .product, .derivative, .limit, .gradientApplication:
            .body
        case .binomial, .matrix, .parenthesizedMatrix, .piecewise, .quantifier,
             .parametric, .setBuilder:
            nil
        }
    }

    private func selectionWrappingNextBranch(
        for kind: FormulaTemplateKind,
        after selectedBranch: FormulaTemplateBranch
    ) -> FormulaTemplateBranch {
        guard let index = kind.branchOrder.firstIndex(of: selectedBranch) else { return selectedBranch }
        let nextIndex = kind.branchOrder.index(after: index)
        return nextIndex < kind.branchOrder.endIndex ? kind.branchOrder[nextIndex] : selectedBranch
    }

    private func selectionSequencePath(_ position: FormulaPosition) -> [FormulaPathComponent] {
        if case .leafOffset = position.address.location { return Array(position.address.path.dropLast()) }
        return position.address.path
    }

    /// Wraps a selected top-level Formula range as the power base; with a caret, inserts an empty
    /// typed template and places the next input in its base branch.
    private mutating func makeSuperscriptTemplateProposal(exponent: [FormulaNode]) throws -> FormulaAuthoringEventResult {
        if case .range(let range) = selection {
            let normalized = try acceptedFormula.normalize(range)
            let lower = normalized.lower.address
            let upper = normalized.upper.address
            guard lower.path.isEmpty, upper.path.isEmpty,
                  case .sequenceGap(let start) = lower.location,
                  case .sequenceGap(let end) = upper.location,
                  end <= acceptedFormula.content.count else {
                return .unhandled
            }
            if start < end {
                let base = Array(acceptedFormula.content[start..<end])
                return makeProposal(
                    nodes: [.superscript(base: base, script: exponent)],
                    kind: .explicitCommand,
                    source: .explicitVirtualKey,
                    target: selection,
                    placement: exponent.isEmpty
                        ? .insertedBranch([.superscriptContent])
                        : .afterInsertedNode
                )
            }
        }

        // Bind the preceding complete item in the caret's own Formula sequence.
        // This works identically in the root, a group/radical branch, or a template branch.
        if let previous = try precedingBindableExpression() {
            return makeProposal(
                nodes: [.superscript(base: [previous.node], script: exponent)],
                kind: .explicitCommand,
                source: .explicitVirtualKey,
                target: .range(previous.range),
                placement: exponent.isEmpty
                    ? .insertedBranch([.superscriptContent])
                    : .afterInsertedNode
            )
        }

        return makeProposal(
            nodes: [.superscript(base: [], script: exponent)],
            kind: .explicitCommand,
            source: .explicitVirtualKey,
            target: selection,
            placement: .insertedBranch([.scriptBase])
        )
    }

    private mutating func makeSubscriptTemplateProposal() throws -> FormulaAuthoringEventResult {
        if case .range(let range) = selection {
            let normalized = try acceptedFormula.normalize(range)
            let lower = normalized.lower.address
            let upper = normalized.upper.address
            guard lower.path.isEmpty, upper.path.isEmpty,
                  case .sequenceGap(let start) = lower.location,
                  case .sequenceGap(let end) = upper.location,
                  end <= acceptedFormula.content.count else {
                return .unhandled
            }
            if start < end {
                let base = Array(acceptedFormula.content[start..<end])
                return makeProposal(
                    nodes: [.subscripted(base: base, script: [])],
                    kind: .explicitCommand,
                    source: .explicitVirtualKey,
                    target: selection,
                    placement: .insertedBranch([.subscriptContent])
                )
            }
        }

        if let previous = try precedingBindableExpression() {
            return makeProposal(
                nodes: [.subscripted(base: [previous.node], script: [])],
                kind: .explicitCommand,
                source: .explicitVirtualKey,
                target: .range(previous.range),
                placement: .insertedBranch([.subscriptContent])
            )
        }

        return makeProposal(
            nodes: [.subscripted(base: [], script: [])],
            kind: .explicitCommand,
            source: .explicitVirtualKey,
            target: selection,
            placement: .insertedBranch([.scriptBase])
        )
    }

    private mutating func comparisonUnwrapProposal(at caret: FormulaPosition) throws -> FormulaAuthoringEventResult? {
        guard case .sequenceGap(0) = caret.address.location,
              caret.address.path.count >= 2,
              caret.address.path.last == .conditionRight,
              case .item(let itemIndex) = caret.address.path[caret.address.path.count - 2] else {
            return nil
        }
        let ownerPath = Array(caret.address.path.dropLast())
        let parentSeqPath = Array(ownerPath.dropLast())
        let parentNodes = try sequenceNodes(at: parentSeqPath, in: acceptedFormula)
        guard !ownerPath.contains(.conditionItems),
              parentNodes.indices.contains(itemIndex),
              case .condition(.comparison(_, let lhs, let rhs)) = parentNodes[itemIndex] else {
            return nil
        }
        let start = try acceptedFormula.position(at: FormulaAddress(path: parentSeqPath, location: .sequenceGap(itemIndex)))
        let end = try acceptedFormula.position(at: FormulaAddress(path: parentSeqPath, location: .sequenceGap(itemIndex + 1)))
        let combined = lhs + rhs
        let edit = FormulaEdit.replace(FormulaSelection(anchor: start, focus: end), with: combined)
        return makeProposal(
            nodes: combined,
            kind: .explicitCommand,
            source: .explicitVirtualKey,
            target: .range(FormulaSelection(anchor: start, focus: end)),
            placement: .sequenceGap(path: parentSeqPath, offset: itemIndex + lhs.count),
            editOverride: edit
        )
    }

    private mutating func inclusiveComparisonProposal(at caret:FormulaPosition) throws -> FormulaAuthoringEventResult? {
        let path=caret.address.path
        guard caret.address.location == .sequenceGap(0),path.count>=2,
              path.last == .conditionRight,!path.contains(.conditionItems),
              case .item(let i)=path[path.count-2] else { return nil }
        let parent=Array(path.dropLast(2))
        let nodes=try sequenceNodes(at:parent,in:acceptedFormula)
        guard nodes.indices.contains(i),case .condition(.comparison(let rel,let lhs,let rhs))=nodes[i],
              !lhs.isEmpty,rhs.isEmpty else { return nil }
        let inclusive:FormulaComparisonOperator
        switch rel {
        case .lessThan: inclusive = .lessThanOrEqual
        case .greaterThan: inclusive = .greaterThanOrEqual
        default: return nil
        }
        let start=try acceptedFormula.position(at:.init(path:parent,location:.sequenceGap(i)))
        let end=try acceptedFormula.position(at:.init(path:parent,location:.sequenceGap(i+1)))
        return makeProposal(nodes:[.condition(.comparison(inclusive,lhs:lhs,rhs:[]))],
                            kind:.explicitCommand,source:.explicitVirtualKey,
                            target:.range(.init(anchor:start,focus:end)),placement:.insertedBranch([.conditionRight]))
    }

    private mutating func makeLinearComparisonProposal(_ operation: FormulaOperator) throws -> FormulaAuthoringEventResult {
        var target = selection
        var replacement = operation
        if operation == .equal, case .caret(let caret) = selection,
           let preceding = try acceptedFormula.precedingItem(before: caret),
           case .typedOperation(let prior) = preceding.node {
            switch prior {
            case .lessThan: replacement = .lessThanOrEqual
            case .greaterThan: replacement = .greaterThanOrEqual
            default: break
            }
            if replacement != operation { target = .range(preceding.range) }
        }
        return makeProposal(nodes: [.typedOperation(replacement)], kind: .explicitCommand,
                            source: .explicitVirtualKey, target: target, placement: nil)
    }

    private mutating func makeComparisonTemplateProposal(
        relation: FormulaComparisonOperator
    ) throws -> FormulaAuthoringEventResult {
        // ASCII <= and >= are two inputs; when the right slot is pristine,
        // '=' upgrades the owning comparator rather than nesting an equality.
        if relation == .equal,case .caret(let caret)=selection,
           let inclusive=try inclusiveComparisonProposal(at:caret) { return inclusive }
        if case .caret(let caret) = selection,
           case .sequenceGap(let boundary) = caret.address.location,
           boundary > 0 {
            let path = caret.address.path
            let start = try acceptedFormula.position(at: FormulaAddress(path: path, location: .sequenceGap(0)))
            let range = FormulaSelection(anchor: start, focus: caret)
            let wrapped = try acceptedFormula.apply(.wrap(range, using: .group(.parentheses)))
            let container = try sequenceNodes(at: path, in: wrapped.formula)
            if case .group(_, let prefixNodes)? = container.first {
                return makeProposal(
                    nodes: [.condition(.comparison(relation, lhs: prefixNodes, rhs: []))],
                    kind: .explicitCommand,
                    source: .explicitVirtualKey,
                    target: .range(range),
                    placement: .insertedBranch([.conditionRight])
                )
            }
        }
        let (nodes, kind, placement) = try commandPayload(.comparisonTemplate(relation))
        return makeProposal(
            nodes: nodes,
            kind: kind,
            source: .explicitVirtualKey,
            target: selection,
            placement: placement
        )
    }

    private func sequenceNodes(at path: [FormulaPathComponent], in formula: Formula) throws -> [FormulaNode] {
        var nodes = formula.content
        var cursor = 0
        while cursor + 1 < path.count {
            guard case .item(let index) = path[cursor], nodes.indices.contains(index) else { return [] }
            let node = nodes[index]
            let branch = path[cursor + 1]
            switch (node, branch) {
            case (.fraction(let n, _), .numerator): nodes = n
            case (.fraction(_, let d), .denominator): nodes = d
            case (.squareRoot(let r), .radicand): nodes = r
            case (.group(_, let c), .groupContent): nodes = c
            case (.superscript(let b, _), .scriptBase): nodes = b
            case (.superscript(_, let s), .superscriptContent): nodes = s
            case (.subscripted(let b, _), .scriptBase): nodes = b
            case (.subscripted(_, let s), .subscriptContent): nodes = s
            case (.scripts(let b, _, _), .scriptBase): nodes = b
            case (.scripts(_, let sub, _), .subscriptContent): nodes = sub ?? []
            case (.scripts(_, _, let sup), .superscriptContent): nodes = sup ?? []
            case (.slot(_, let c), .slotContent): nodes = c
            case (.sine(let a), .sineArgument): nodes = a
            case (.cosine(let a), .cosineArgument): nodes = a
            case (.template(let t), .templateBranch(let b)): nodes = t.content(for: b) ?? []
            case (.condition(.comparison(_, let lhs, _)), .conditionLeft): nodes = lhs
            case (.condition(.comparison(_, _, let rhs)), .conditionRight): nodes = rhs
            case (.condition(.allOf(let c)), .conditionItems): nodes = c
            case (.condition(.isDefined(let e)), .conditionExpression): nodes = e
            default: return []
            }
            cursor += 2
        }
        return nodes
    }

    /// At a collapsed caret after an expression, common structural keys wrap that expression.
    /// At an empty/non-expression location, they insert an empty typed template at the caret.
    private mutating func makeTemplateWrappingPrevious(
        emptyNode: FormulaNode,
        wrapping: (FormulaNode) -> FormulaNode,
        emptyPlacement: [FormulaPathComponent],
        wrappedPlacement: [FormulaPathComponent]
    ) throws -> FormulaAuthoringEventResult {
        if case .caret(let caret) = selection,
           caret.address.path.isEmpty,
           case .sequenceGap(let index) = caret.address.location,
           index > 0 {
            let previous = acceptedFormula.content[index - 1]
            if isBindableExpression(previous) {
                let lower = try acceptedFormula.position(at: FormulaAddress(location: .sequenceGap(index - 1)))
                let upper = try acceptedFormula.position(at: FormulaAddress(location: .sequenceGap(index)))
                return makeProposal(
                    nodes: [wrapping(previous)],
                    kind: .explicitCommand,
                    source: .explicitVirtualKey,
                    target: .range(FormulaSelection(anchor: lower, focus: upper)),
                    placement: .insertedBranch(wrappedPlacement)
                )
            }
        }

        return makeProposal(
            nodes: [emptyNode],
            kind: .explicitCommand,
            source: .explicitVirtualKey,
            target: selection,
            placement: .insertedBranch(emptyPlacement)
        )
    }

    private func isBindableExpression(_ node: FormulaNode) -> Bool {
        switch node {
        case .symbol, .number, .pi, .sine, .cosine, .fraction, .squareRoot, .group, .superscript, .subscripted, .scripts, .template:
            true
        case .operation, .typedOperation, .condition, .slot, .incomplete:
            false
        }
    }

    private func precedingBindableExpression() throws -> (node: FormulaNode, range: FormulaSelection)? {
        guard case .caret(let caret) = selection,
              let previous = try acceptedFormula.precedingItem(before: caret),
              isCompleteScriptBase(previous.node) else { return nil }
        return previous
    }

    private func isCompleteScriptBase(_ node: FormulaNode) -> Bool {
        switch node {
        case .symbol, .number, .pi:
            true
        case .group(_, let content):
            isCompleteExpressionSequence(content)
        case .fraction(let numerator, let denominator):
            isCompleteExpressionSequence(numerator) && isCompleteExpressionSequence(denominator)
        case .squareRoot(let radicand):
            isCompleteExpressionSequence(radicand)
        case .sine(let argument), .cosine(let argument):
            isCompleteExpressionSequence(argument)
        case .superscript(let base, let script), .subscripted(let base, let script):
            isCompleteExpressionSequence(base) && isCompleteExpressionSequence(script)
        case .scripts(let base, let subScript, let supScript):
            isCompleteExpressionSequence(base)
                && (subScript.map(isCompleteExpressionSequence) ?? true)
                && (supScript.map(isCompleteExpressionSequence) ?? true)
        case .template(let template):
            !template.branches.isEmpty && template.branches.allSatisfy {
                isCompleteExpressionSequence($0.content)
            }
        case .operation, .typedOperation, .condition, .slot, .incomplete:
            false
        }
    }

    private func isCompleteExpressionSequence(_ nodes: [FormulaNode]) -> Bool {
        guard let first = nodes.first, let last = nodes.last,
              isCompleteScriptBase(first), isCompleteScriptBase(last) else { return false }
        return nodes.allSatisfy { node in
            switch node {
            case .operation, .typedOperation:
                true
            default:
                isCompleteScriptBase(node)
            }
        }
    }

    private func commandPayload(
        _ command: ExplicitFormulaKeyCommand
    ) throws -> (nodes: [FormulaNode], kind: FormulaAuthoringActionKind, placement: PlacementIntent?) {
        switch command {
        case .insertSymbol(let symbol):
            return ([.symbol(symbol)], .explicitCommand, nil)
        case .insertOperation(let operation):
            return ([.operation(operation)], .explicitCommand, nil)
        case .insertTypedOperation(let operation):
            return ([.typedOperation(operation)], .explicitCommand, nil)
        case .insertTemplate(let templateKind):
            let template = try FormulaTemplate(kind: templateKind)
            guard let firstBranch = template.kind.branchOrder.first else { return ([], .explicitCommand, nil) }
            return ([.template(template)], .explicitCommand, .insertedBranch([.templateBranch(firstBranch)]))
        case .insertPi:
            return ([.pi], .explicitCommand, nil)
        case .fractionTemplate:
            return (
                [.fraction(numerator: [], denominator: [])],
                .explicitCommand,
                .insertedBranch([.numerator])
            )
        case .sineTemplate:
            return ([.sine(argument: [])], .explicitCommand, .insertedBranch([.sineArgument]))
        case .cosineTemplate:
            return ([.cosine(argument: [])], .explicitCommand, .insertedBranch([.cosineArgument]))
        case .groupTemplate(let delimiter):
            return ([.group(delimiter: delimiter, content: [])], .explicitCommand, .insertedBranch([.groupContent]))
        case .comparisonTemplate(let relation):
            return (
                [.condition(.comparison(relation, lhs: [], rhs: []))],
                .explicitCommand,
                .insertedBranch([.conditionLeft])
            )
        case .allOfTemplate:
            return ([.condition(.allOf([]))], .explicitCommand, .insertedBranch([.conditionItems]))
        case .isDefinedTemplate:
            return ([.condition(.isDefined([]))], .explicitCommand, .insertedBranch([.conditionExpression]))
        case .squareRoot:
            return (
                [.squareRoot(radicand: [.slot(role: .radicand, content: [])])],
                .explicitCommand,
                .insertedBranch([.radicand, .item(0), .slotContent])
            )
        case .superscriptTemplate:
            return ([.superscript(base: [], script: [])], .explicitCommand, .insertedBranch([.scriptBase]))
        case .squareTemplate:
            return ([.superscript(base: [], script: [.number("2")])], .explicitCommand, .insertedBranch([.scriptBase]))
        case .subscriptTemplate:
            return ([.subscripted(base: [], script: [])], .explicitCommand, .insertedBranch([.scriptBase]))
        }
    }

    private mutating func moveCaret(_ direction: FormulaHorizontalDirection) throws -> FormulaAuthoringEventResult {
        switch selection {
        case .caret(let caret):
            var current = caret
            var steps = 0
            while steps < 16 {
                steps += 1
                guard let next = try acceptedFormula.logicalNeighbor(of: current, direction: direction) else {
                    return .noChange
                }
                if try isZeroAdvanceTransition(from: current, to: next, direction: direction) {
                    current = next
                    continue
                }
                selection = .caret(next)
                return .selectionChanged
            }
            return .noChange
        case .range(let range):
            let normalized = try acceptedFormula.normalize(range)
            selection = .caret(direction == .left ? normalized.lower : normalized.upper)
        }
        return .selectionChanged
    }

    /// Returns `true` when stepping between an outer sequence gap and the start/end of an
    /// un-delimited non-empty child branch keeps the caret at the exact same visual `(x, baseline)`.
    private func isZeroAdvanceTransition(
        from current: FormulaPosition,
        to next: FormulaPosition,
        direction: FormulaHorizontalDirection
    ) throws -> Bool {
        let (outer, inner): (FormulaPosition, FormulaPosition)
        if next.address.path.count == current.address.path.count + 2,
           next.address.path.dropLast(2) == current.address.path[...] {
            outer = current
            inner = next
        } else if current.address.path.count == next.address.path.count + 2,
                  current.address.path.dropLast(2) == next.address.path[...] {
            outer = next
            inner = current
        } else {
            return false
        }

        guard let branch = inner.address.path.last else { return false }
        let isLeadingBoundary = (direction == .right && outer.address.path == current.address.path)
            || (direction == .left && inner.address.path == current.address.path)

        if isLeadingBoundary {
            switch branch {
            case .scriptBase, .conditionLeft, .conditionItems, .slotContent:
                guard inner.address.location == .sequenceGap(0),
                      let after = try acceptedFormula.logicalNeighbor(of: inner, direction: .right),
                      after.address.path.starts(with: inner.address.path) else {
                    return false
                }
                return true
            default:
                return false
            }
        } else {
            switch branch {
            case .conditionRight, .conditionItems, .slotContent:
                guard let before = try acceptedFormula.logicalNeighbor(of: inner, direction: .left),
                      before.address.path.starts(with: inner.address.path) else {
                    return false
                }
                return true
            default:
                return false
            }
        }
    }

    private mutating func installExternal(
        formula: Formula,
        selection: AuthoringSelectionState
    ) throws {
        let canonical = try Self.canonicalize(selection, in: formula)
        install(formula: formula, selection: canonical)
    }

    private mutating func install(formula: Formula, selection: AuthoringSelectionState) {
        acceptedFormula = formula
        self.selection = selection
        clearTransientState()
    }

    private mutating func clearTransientState() {
        activeRun = nil
        activeRunText = nil
        compositionPreview = nil
        numericContinuationCaret = nil
        clearPendingState()
    }

    private mutating func clearPendingState() {
        pendingProposal = nil
        pendingProposalIdentity = nil
    }

    private static func canonicalize(
        _ selection: AuthoringSelectionState,
        in formula: Formula
    ) throws -> AuthoringSelectionState {
        switch selection {
        case .caret(let position):
            guard position.basis == formula.basis else { throw FormulaError.staleBasis }
            return .caret(try formula.position(at: position.address))
        case .range(let range):
            let normalized = try formula.normalize(range)
            if normalized.lower == normalized.upper {
                return .caret(normalized.lower)
            }
            let canonicalRange = normalized.isForward
                ? FormulaSelection(anchor: normalized.lower, focus: normalized.upper)
                : FormulaSelection(anchor: normalized.upper, focus: normalized.lower)
            return .range(canonicalRange)
        }
    }
}

private enum RunAlphabet: Equatable, Sendable {
    case letters
    case digits
    case relation
}

private struct ActiveRun {
    var graphemes: [Character]
    let alphabet: RunAlphabet
    let target: AuthoringSelectionState
    let sourceBasis: FormulaBasis
    let source: FormulaAuthoringInputSource
    var candidateState: ResolverCandidateState

    var text: String { String(graphemes) }
}

private struct ResolverCandidateState {
    let exactMatch: String?
    let longerPrefixes: [String]
}

private struct ResolverResolution {
    let kind: FormulaAuthoringActionKind
    let nodes: [FormulaNode]
}

private enum PlacementIntent {
    case insertedBranch([FormulaPathComponent])
    case afterInsertedNode
    case sequenceGap(path: [FormulaPathComponent], offset: Int)
}

private struct PendingProposal {
    let identity: FormulaAuthoringProposalIdentity
    let sourceBasis: FormulaBasis
    let placement: PlacementIntent?
    let insertedNodeCount: Int
    let allowsNumericContinuation: Bool
}

private struct ShortcutResolver {
    private struct Entry {
        let kind: FormulaAuthoringActionKind
        let nodes: [FormulaNode]
    }

    private let entries: [String: Entry] = [
        "sin": Entry(kind: .namedOperator, nodes: [.operation("sin")]),
        "sinh": Entry(kind: .namedOperator, nodes: [.operation("sinh")]),
        "arcsin": Entry(kind: .namedOperator, nodes: [.operation("arcsin")]),
        "pi": Entry(kind: .symbolShortcut, nodes: [.symbol("π")]),
        "sqrt": Entry(
            kind: .structuralShortcut,
            nodes: [.squareRoot(radicand: [.slot(role: .radicand, content: [])])]
        ),
        "<=": Entry(kind: .relationShortcut, nodes: [.operation("≤")]),
    ]

    func alphabet(for grapheme: Character) -> RunAlphabet {
        if grapheme.isNumber || grapheme == "." { return .digits }
        if grapheme == "<" || grapheme == "=" { return .relation }
        return .letters
    }

    func state(for text: String, alphabet: RunAlphabet) -> ResolverCandidateState {
        guard alphabet == .letters else {
            return ResolverCandidateState(exactMatch: nil, longerPrefixes: [])
        }
        let exact = entries[text] == nil ? nil : text
        let prefixes = entries.keys.filter { $0.hasPrefix(text) }.sorted()
        return ResolverCandidateState(
            exactMatch: exact,
            longerPrefixes: prefixes.filter { $0 != text }
        )
    }

    func update(_ run: ActiveRun, policy: AuthoringShortcutPolicy) -> ResolverResolution? {
        switch run.alphabet {
        case .digits:
            return nil
        case .relation:
            guard run.text == "<=" else { return nil }
            return ResolverResolution(kind: .relationShortcut, nodes: [.operation("≤")])
        case .letters:
            if let exact = entries[run.text] {
                let longer = entries.keys.contains { $0 != run.text && $0.hasPrefix(run.text) }
                if longer || policy == .identifierPriority { return nil }
                return ResolverResolution(kind: exact.kind, nodes: exact.nodes)
            }

            if entries.keys.contains(where: { $0.hasPrefix(run.text) }) { return nil }
            guard policy == .shortcutPriority,
                  let prefix = entries.keys
                    .filter({ run.text.hasPrefix($0) })
                    .max(by: { $0.count < $1.count }),
                  let entry = entries[prefix] else { return nil }
            let tail = run.text.dropFirst(prefix.count).map { FormulaNode.symbol(String($0)) }
            return ResolverResolution(kind: entry.kind, nodes: entry.nodes + tail)
        }
    }

    func seal(_ run: ActiveRun, policy: AuthoringShortcutPolicy) -> ResolverResolution? {
        guard !run.graphemes.isEmpty else { return nil }
        switch run.alphabet {
        case .digits:
            return ResolverResolution(kind: .numberRun, nodes: [.number(run.text)])
        case .relation:
            return ResolverResolution(
                kind: .relationShortcut,
                nodes: [.operation(run.text == "<=" ? "≤" : run.text)]
            )
        case .letters:
            if let exact = entries[run.text] {
                return ResolverResolution(kind: exact.kind, nodes: exact.nodes)
            }
            if policy == .shortcutPriority,
               let prefix = entries.keys
                .filter({ run.text.hasPrefix($0) })
                .max(by: { $0.count < $1.count }),
               let entry = entries[prefix] {
                let tail = run.text.dropFirst(prefix.count).map { FormulaNode.symbol(String($0)) }
                return ResolverResolution(kind: entry.kind, nodes: entry.nodes + tail)
            }
            let nodes: [FormulaNode] = policy == .shortcutPriority
                ? run.graphemes.map { .symbol(String($0)) }
                : [.symbol(run.text)]
            return ResolverResolution(kind: .ordinaryText, nodes: nodes)
        }
    }
}
