import Foundation
import Formula

enum AuthoringCandidateKind: Hashable {
    case ordinaryLetters
    case numberRun
    case namedOperator
    case constantSymbolShortcut
    case structuralShortcut
    case punctuationRelationShortcut
    case explicitCommand
}

enum ShortcutPolicy: Hashable {
    /// Resolves the longest complete shortcut as soon as later input rules out a longer candidate.
    case shortcutPriority
    /// Resolves a shortcut only when the whole letter run exactly matches at a boundary.
    case identifierPriority
}

enum RunAlphabet: Hashable {
    case letters
    case digits
    case relation
}

enum CandidateStatus: Hashable {
    case prefix
    case ambiguousExact
    case ordinary
}

struct ResolverCandidateState: Hashable {
    var kind: AuthoringCandidateKind
    var status: CandidateStatus
    var exactMatch: String?
    var longerCandidates: [String]
}

struct ActiveRun: Hashable {
    var rawGraphemes: [Character]
    let alphabet: RunAlphabet
    let start: FormulaPosition
    let sourceBasis: FormulaBasis
    var candidateState: ResolverCandidateState

    var text: String { String(rawGraphemes) }
}

struct Resolution {
    var kind: AuthoringCandidateKind
    var nodes: [FormulaNode]
}

struct AuthoringIntent {
    var kind: AuthoringCandidateKind
    var sourceBasis: FormulaBasis
    var edit: FormulaEdit
}

enum ResolverOutcome {
    case pending(ResolverCandidateState)
    case resolved(Resolution)
    case canceled
}

struct ShortcutResolver {
    private enum Entry {
        case nodes(AuthoringCandidateKind, [FormulaNode])

        var kind: AuthoringCandidateKind {
            switch self {
            case .nodes(let kind, _): return kind
            }
        }

        var nodes: [FormulaNode] {
            switch self {
            case .nodes(_, let nodes): return nodes
            }
        }
    }

    private let entries: [String: Entry] = [
        "sin": .nodes(.namedOperator, [.operation("sin")]),
        "sinh": .nodes(.namedOperator, [.operation("sinh")]),
        "arcsin": .nodes(.namedOperator, [.operation("arcsin")]),
        "pi": .nodes(.constantSymbolShortcut, [.symbol("π")]),
        "sqrt": .nodes(.structuralShortcut, [
            .squareRoot(radicand: [.slot(role: .radicand, content: [])]),
        ]),
        "<=": .nodes(.punctuationRelationShortcut, [.operation("≤")]),
    ]

    func alphabet(for grapheme: Character) -> RunAlphabet {
        if grapheme.isNumber { return .digits }
        if grapheme == "<" || grapheme == "=" { return .relation }
        return .letters
    }

    func initialState(for grapheme: Character) -> ResolverCandidateState {
        let alphabet = alphabet(for: grapheme)
        switch alphabet {
        case .digits:
            return ResolverCandidateState(kind: .numberRun, status: .prefix, exactMatch: nil, longerCandidates: [])
        case .relation:
            return relationState(String(grapheme))
        case .letters:
            return letterState(String(grapheme))
        }
    }

    func state(for text: String, alphabet: RunAlphabet) -> ResolverCandidateState {
        switch alphabet {
        case .digits:
            return ResolverCandidateState(kind: .numberRun, status: .prefix, exactMatch: nil, longerCandidates: [])
        case .relation:
            return relationState(text)
        case .letters:
            let exact = entries[text]
            let longer = entries.keys.filter { $0 != text && $0.hasPrefix(text) }.sorted()
            if let exact, !longer.isEmpty {
                return ResolverCandidateState(kind: exact.kind, status: .ambiguousExact, exactMatch: text, longerCandidates: longer)
            }
            let candidates = entries.keys.filter { $0.hasPrefix(text) }.sorted()
            guard !candidates.isEmpty else {
                return ResolverCandidateState(kind: .ordinaryLetters, status: .ordinary, exactMatch: nil, longerCandidates: [])
            }
            let kind = candidates.compactMap { entries[$0]?.kind }.first ?? .ordinaryLetters
            return ResolverCandidateState(kind: kind, status: .prefix, exactMatch: exact == nil ? nil : text, longerCandidates: candidates.filter { $0 != text })
        }
    }

    func update(_ run: ActiveRun, policy: ShortcutPolicy) -> ResolverOutcome {
        let text = run.text
        switch run.alphabet {
        case .digits:
            return .pending(ResolverCandidateState(kind: .numberRun, status: .prefix, exactMatch: nil, longerCandidates: []))
        case .relation:
            if text == "<=" {
                return .resolved(Resolution(kind: .punctuationRelationShortcut, nodes: [.operation("≤")]))
            }
            return .pending(relationState(text))
        case .letters:
            let exact = entries[text]
            let longer = entries.keys.filter { $0 != text && $0.hasPrefix(text) }.sorted()
            if let exact, !longer.isEmpty {
                return .pending(ResolverCandidateState(
                    kind: exact.kind,
                    status: .ambiguousExact,
                    exactMatch: text,
                    longerCandidates: longer
                ))
            }
            if let exact, longer.isEmpty {
                return .resolved(Resolution(kind: exact.kind, nodes: exact.nodes))
            }

            let prefixes = entries.keys.filter { $0.hasPrefix(text) }.sorted()
            if !prefixes.isEmpty {
                return .pending(letterState(text))
            }

            if policy == .shortcutPriority,
               let shortcut = entries.keys
                .filter({ text.hasPrefix($0) })
                .max(by: { $0.count < $1.count }),
               let entry = entries[shortcut] {
                let tail = text.dropFirst(shortcut.count).map { FormulaNode.symbol(String($0)) }
                return .resolved(Resolution(kind: entry.kind, nodes: entry.nodes + tail))
            }

            return .pending(ResolverCandidateState(
                kind: .ordinaryLetters,
                status: .ordinary,
                exactMatch: nil,
                longerCandidates: []
            ))
        }
    }

    func seal(_ run: ActiveRun, policy: ShortcutPolicy) -> ResolverOutcome {
        guard !run.rawGraphemes.isEmpty else { return .canceled }
        switch run.alphabet {
        case .digits:
            return .resolved(Resolution(kind: .numberRun, nodes: [.number(run.text)]))
        case .relation:
            if run.text == "<=" {
                return .resolved(Resolution(kind: .punctuationRelationShortcut, nodes: [.operation("≤")]))
            }
            return .resolved(Resolution(kind: .punctuationRelationShortcut, nodes: [.operation(run.text)]))
        case .letters:
            if let exact = entries[run.text] {
                return .resolved(Resolution(kind: exact.kind, nodes: exact.nodes))
            }
            if policy == .shortcutPriority {
                if let shortcut = entries.keys
                    .filter({ run.text.hasPrefix($0) })
                    .max(by: { $0.count < $1.count }),
                   let entry = entries[shortcut] {
                    let tail = run.text.dropFirst(shortcut.count).map { FormulaNode.symbol(String($0)) }
                    return .resolved(Resolution(kind: entry.kind, nodes: entry.nodes + tail))
                }
                return .resolved(Resolution(kind: .ordinaryLetters, nodes: run.rawGraphemes.map { .symbol(String($0)) }))
            }
            return .resolved(Resolution(kind: .ordinaryLetters, nodes: [.symbol(run.text)]))
        }
    }

    private func letterState(_ text: String) -> ResolverCandidateState { state(for: text, alphabet: .letters) }

    private func relationState(_ text: String) -> ResolverCandidateState {
        ResolverCandidateState(
            kind: .punctuationRelationShortcut,
            status: text == "<" ? .ambiguousExact : .prefix,
            exactMatch: text == "<" ? text : nil,
            longerCandidates: text == "<" ? ["<="] : []
        )
    }
}

struct ProposalIdentity: Hashable {
    let rawValue: Int
}

struct SessionIdentity: Hashable {
    let rawValue: Int
}

struct ObjectIdentity: Hashable {
    let rawValue: String
}

struct ProbeMetrics {
    var proposalCount = 0
    var acceptedBasisChanges = 0
    var acceptedMappings = 0
    var undoTransactions = 0
}

struct PendingHostEdit {
    let identity: ProposalIdentity
    let session: SessionIdentity
    let object: ObjectIdentity
    let sourceBasis: FormulaBasis
    let result: FormulaEditResult
    let kind: AuthoringCandidateKind
}

enum HostReply {
    case accepted(PendingHostEdit)
    case rejected(identity: ProposalIdentity, session: SessionIdentity, object: ObjectIdentity, sourceBasis: FormulaBasis, accepted: Formula)
    case stale(identity: ProposalIdentity, session: SessionIdentity, object: ObjectIdentity, sourceBasis: FormulaBasis, accepted: Formula)

    var identity: ProposalIdentity {
        switch self {
        case .accepted(let pending): return pending.identity
        case .rejected(let identity, _, _, _, _), .stale(let identity, _, _, _, _): return identity
        }
    }

    var session: SessionIdentity {
        switch self {
        case .accepted(let pending): return pending.session
        case .rejected(_, let session, _, _, _), .stale(_, let session, _, _, _): return session
        }
    }

    var object: ObjectIdentity {
        switch self {
        case .accepted(let pending): return pending.object
        case .rejected(_, _, let object, _, _), .stale(_, _, let object, _, _): return object
        }
    }
}

struct FakeHost {
    private(set) var acceptedFormula: Formula
    private var nextIdentity = 1
    private var pending: [ProposalIdentity: PendingHostEdit] = [:]
    private(set) var metrics = ProbeMetrics()

    init(formula: Formula) { acceptedFormula = formula }

    mutating func propose(
        _ edit: FormulaEdit,
        kind: AuthoringCandidateKind,
        sourceBasis: FormulaBasis,
        session: SessionIdentity,
        object: ObjectIdentity
    ) throws -> ProposalIdentity {
        guard sourceBasis == acceptedFormula.basis else { throw FormulaError.staleBasis }
        let result = try acceptedFormula.apply(edit)
        let identity = ProposalIdentity(rawValue: nextIdentity)
        nextIdentity += 1
        pending[identity] = PendingHostEdit(
            identity: identity,
            session: session,
            object: object,
            sourceBasis: sourceBasis,
            result: result,
            kind: kind
        )
        metrics.proposalCount += 1
        return identity
    }

    mutating func respond(_ identity: ProposalIdentity, accept: Bool) -> HostReply? {
        guard let proposal = pending.removeValue(forKey: identity) else { return nil }
        guard acceptedFormula.basis == proposal.sourceBasis else {
            return .stale(
                identity: identity,
                session: proposal.session,
                object: proposal.object,
                sourceBasis: proposal.sourceBasis,
                accepted: acceptedFormula
            )
        }
        guard accept else {
            return .rejected(
                identity: identity,
                session: proposal.session,
                object: proposal.object,
                sourceBasis: proposal.sourceBasis,
                accepted: acceptedFormula
            )
        }
        let changed = acceptedFormula.basis != proposal.result.formula.basis
        acceptedFormula = proposal.result.formula
        if changed {
            metrics.acceptedBasisChanges += 1
            metrics.acceptedMappings += 1
            metrics.undoTransactions += 1
        }
        return .accepted(proposal)
    }

    mutating func externalReplace(with formula: Formula) {
        acceptedFormula = formula
    }
}

struct AuthoringSession {
    private(set) var acceptedFormula: Formula
    private(set) var caret: FormulaPosition?
    private(set) var selection: FormulaSelection?
    private(set) var sourceBasis: FormulaBasis
    private(set) var activeRun: ActiveRun?
    private(set) var pendingProposalIdentity: ProposalIdentity?
    private(set) var compositionText: String?
    private(set) var sessionIdentity: SessionIdentity
    private(set) var objectIdentity: ObjectIdentity

    var previewText: String? { activeRun?.text }

    init(formula: Formula, session: Int = 1, object: String = "object") throws {
        acceptedFormula = formula
        sourceBasis = formula.basis
        caret = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        selection = nil
        activeRun = nil
        pendingProposalIdentity = nil
        compositionText = nil
        sessionIdentity = SessionIdentity(rawValue: session)
        objectIdentity = ObjectIdentity(rawValue: object)
    }

    mutating func input(_ grapheme: Character, resolver: ShortcutResolver, policy: ShortcutPolicy) throws -> ResolverOutcome {
        guard pendingProposalIdentity == nil else { throw ProbeError.backpressured }
        guard sourceBasis == acceptedFormula.basis else { throw FormulaError.staleBasis }
        let alphabet = resolver.alphabet(for: grapheme)
        if activeRun == nil {
            guard let caret else { throw ProbeError.noCaret }
            let initial = ActiveRun(
                rawGraphemes: [grapheme],
                alphabet: alphabet,
                start: caret,
                sourceBasis: sourceBasis,
                candidateState: resolver.initialState(for: grapheme)
            )
            return applyResolver(resolver.update(initial, policy: policy), run: initial)
        }
        guard var run = activeRun else { throw ProbeError.noRun }
        guard run.alphabet == alphabet else { throw ProbeError.boundaryRequired }
        run.rawGraphemes.append(grapheme)
        return applyResolver(resolver.update(run, policy: policy), run: run)
    }

    mutating func backspace(resolver: ShortcutResolver, policy: ShortcutPolicy) -> ResolverOutcome {
        guard var run = activeRun, !run.rawGraphemes.isEmpty else { return .canceled }
        run.rawGraphemes.removeLast()
        guard !run.rawGraphemes.isEmpty else {
            activeRun = nil
            return .canceled
        }
        run.candidateState = stateAfterBackspace(run, resolver: resolver, policy: policy)
        activeRun = run
        return .pending(run.candidateState)
    }

    mutating func sealRun(resolver: ShortcutResolver, policy: ShortcutPolicy) -> AuthoringIntent? {
        guard let run = activeRun else { return nil }
        activeRun = nil
        guard run.sourceBasis == sourceBasis, run.start.basis == sourceBasis else { return nil }
        switch resolver.seal(run, policy: policy) {
        case .resolved(let resolution):
            return AuthoringIntent(
                kind: resolution.kind,
                sourceBasis: run.sourceBasis,
                edit: .insert(resolution.nodes, at: run.start)
            )
        case .pending, .canceled:
            return nil
        }
    }

    mutating func explicitCommand(_ nodes: [FormulaNode]) throws -> AuthoringIntent {
        guard activeRun == nil else { throw ProbeError.boundaryRequired }
        guard pendingProposalIdentity == nil else { throw ProbeError.backpressured }
        guard let caret else { throw ProbeError.noCaret }
        return AuthoringIntent(
            kind: .explicitCommand,
            sourceBasis: sourceBasis,
            edit: .insert(nodes, at: caret)
        )
    }

    mutating func literalPaste(_ text: String) throws -> AuthoringIntent {
        guard activeRun == nil else { throw ProbeError.boundaryRequired }
        guard pendingProposalIdentity == nil else { throw ProbeError.backpressured }
        guard let caret else { throw ProbeError.noCaret }
        // Probe-only source policy: whitespace-delimited paste tokens remain literal symbol names.
        let nodes = text.split(whereSeparator: \.isWhitespace).map { FormulaNode.symbol(String($0)) }
        return AuthoringIntent(kind: .ordinaryLetters, sourceBasis: sourceBasis, edit: .insert(nodes, at: caret))
    }

    mutating func compositionUpdate(_ text: String) {
        compositionText = text
    }

    mutating func compositionCancel() { compositionText = nil }

    mutating func compositionCommit(_ text: String, resolver: ShortcutResolver, policy: ShortcutPolicy) throws -> AuthoringIntent? {
        compositionText = nil
        guard activeRun == nil else { throw ProbeError.boundaryRequired }
        guard pendingProposalIdentity == nil else { throw ProbeError.backpressured }
        guard let first = text.first else { return nil }
        let alphabet = resolver.alphabet(for: first)
        guard text.allSatisfy({ resolver.alphabet(for: $0) == alphabet }) else {
            throw ProbeError.mixedCompositionNotCovered
        }
        guard let caret else { throw ProbeError.noCaret }
        var run = ActiveRun(
            rawGraphemes: [],
            alphabet: alphabet,
            start: caret,
            sourceBasis: sourceBasis,
            candidateState: resolver.initialState(for: first)
        )
        for grapheme in text {
            run.rawGraphemes.append(grapheme)
            run.candidateState = stateAfterBackspace(run, resolver: resolver, policy: policy)
        }
        activeRun = run
        return sealRun(resolver: resolver, policy: policy)
    }

    mutating func markSubmitted(_ identity: ProposalIdentity) throws {
        guard pendingProposalIdentity == nil else { throw ProbeError.backpressured }
        pendingProposalIdentity = identity
    }

    @discardableResult
    mutating func receive(_ reply: HostReply) -> Bool {
        guard pendingProposalIdentity == reply.identity,
              sessionIdentity == reply.session,
              objectIdentity == reply.object else { return false }
        switch reply {
        case .accepted(let pending):
            guard pending.sourceBasis == sourceBasis else { return false }
            acceptedFormula = pending.result.formula
            sourceBasis = acceptedFormula.basis
            caret = pending.result.caret
            selection = nil
        case .rejected(_, _, _, _, let accepted):
            acceptedFormula = accepted
            sourceBasis = accepted.basis
            if caret?.basis != sourceBasis {
                caret = try? accepted.position(at: FormulaAddress(location: .sequenceGap(0)))
            }
            selection = nil
        case .stale(_, _, _, _, let accepted):
            acceptedFormula = accepted
            sourceBasis = accepted.basis
            caret = try? accepted.position(at: FormulaAddress(location: .sequenceGap(0)))
            selection = nil
        }
        pendingProposalIdentity = nil
        activeRun = nil
        return true
    }

    mutating func moveCaret(_ direction: FormulaHorizontalDirection) throws {
        activeRun = nil
        guard let caret else { throw ProbeError.noCaret }
        if let neighbor = try acceptedFormula.logicalNeighbor(of: caret, direction: direction) {
            self.caret = neighbor
            selection = nil
        }
    }

    mutating func setSelection(anchor: FormulaAddress, focus: FormulaAddress) throws {
        activeRun = nil
        let selection = FormulaSelection(
            anchor: try acceptedFormula.position(at: anchor),
            focus: try acceptedFormula.position(at: focus)
        )
        _ = try acceptedFormula.normalize(selection)
        self.selection = selection
        caret = nil
    }

    mutating func tap(at address: FormulaAddress) throws {
        activeRun = nil
        caret = try acceptedFormula.position(at: address)
        selection = nil
    }

    mutating func placeCaret(at address: FormulaAddress) throws {
        activeRun = nil
        caret = try acceptedFormula.position(at: address)
        selection = nil
    }

    mutating func externalUpdate(_ formula: Formula) throws {
        acceptedFormula = formula
        sourceBasis = formula.basis
        activeRun = nil
        pendingProposalIdentity = nil
        selection = nil
        compositionText = nil
        caret = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
    }

    mutating func switchObject(to formula: Formula, object: String) throws {
        sessionIdentity = SessionIdentity(rawValue: sessionIdentity.rawValue + 1)
        objectIdentity = ObjectIdentity(rawValue: object)
        try externalUpdate(formula)
    }

    private mutating func applyResolver(_ outcome: ResolverOutcome, run: ActiveRun) -> ResolverOutcome {
        switch outcome {
        case .pending(let state):
            var updated = run
            updated.candidateState = state
            activeRun = updated
            return .pending(state)
        case .resolved:
            activeRun = nil
            return outcome
        case .canceled:
            activeRun = nil
            return .canceled
        }
    }

    private func stateAfterBackspace(_ run: ActiveRun, resolver: ShortcutResolver, policy: ShortcutPolicy) -> ResolverCandidateState {
        _ = policy
        return resolver.state(for: run.text, alphabet: run.alphabet)
    }
}

enum ProbeError: Error {
    case noCaret
    case noRun
    case boundaryRequired
    case backpressured
    case mixedCompositionNotCovered
}

final class ProbeRig {
    var host: FakeHost
    var session: AuthoringSession
    let resolver = ShortcutResolver()
    let policy: ShortcutPolicy

    init(content: [FormulaNode] = [], policy: ShortcutPolicy = .shortcutPriority) throws {
        let formula = try Formula(content: content)
        host = FakeHost(formula: formula)
        session = try AuthoringSession(formula: formula)
        self.policy = policy
    }

    func type(_ text: String) throws -> [ProposalIdentity] {
        var identities: [ProposalIdentity] = []
        for grapheme in text {
            if case .resolved(let resolution) = try session.input(grapheme, resolver: resolver, policy: policy) {
                guard let start = session.caret else { throw ProbeError.noCaret }
                let intent = AuthoringIntent(kind: resolution.kind, sourceBasis: session.sourceBasis, edit: .insert(resolution.nodes, at: start))
                identities.append(try submit(intent))
            }
        }
        return identities
    }

    func seal() throws -> ProposalIdentity? {
        guard let intent = session.sealRun(resolver: resolver, policy: policy) else { return nil }
        return try submit(intent)
    }

    func submit(_ intent: AuthoringIntent) throws -> ProposalIdentity {
        let identity = try host.propose(
            intent.edit,
            kind: intent.kind,
            sourceBasis: intent.sourceBasis,
            session: session.sessionIdentity,
            object: session.objectIdentity
        )
        try session.markSubmitted(identity)
        return identity
    }

    @discardableResult
    func answer(_ identity: ProposalIdentity, accept: Bool) -> Bool {
        guard let reply = host.respond(identity, accept: accept) else { return false }
        return session.receive(reply)
    }

    func accept(_ identities: [ProposalIdentity]) {
        for identity in identities { _ = answer(identity, accept: true) }
    }

    func resolveWithoutDelivery(_ identity: ProposalIdentity, accept: Bool) -> HostReply? {
        host.respond(identity, accept: accept)
    }
}

/// Deliberately small comparison: submit `sin`, then replace its accepted token with `sinh`.
struct ImmediateUpgradeProbe {
    var host: FakeHost
    private(set) var proposalIDs: [ProposalIdentity] = []

    init() throws { host = FakeHost(formula: try Formula()) }

    mutating func submitSin() throws {
        let position = try host.acceptedFormula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let id = try host.propose(
            .insert([.operation("sin")], at: position),
            kind: .namedOperator,
            sourceBasis: host.acceptedFormula.basis,
            session: SessionIdentity(rawValue: 1),
            object: ObjectIdentity(rawValue: "object")
        )
        proposalIDs.append(id)
        _ = host.respond(id, accept: true)
    }

    mutating func upgradeToSinh(accept: Bool) throws {
        let start = try host.acceptedFormula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try host.acceptedFormula.position(at: FormulaAddress(location: .sequenceGap(1)))
        let selection = FormulaSelection(anchor: start, focus: end)
        let id = try host.propose(
            .replace(selection, with: [.operation("sinh")]),
            kind: .namedOperator,
            sourceBasis: host.acceptedFormula.basis,
            session: SessionIdentity(rawValue: 1),
            object: ObjectIdentity(rawValue: "object")
        )
        proposalIDs.append(id)
        _ = host.respond(id, accept: accept)
    }

    mutating func backspaceAcceptedSin() throws {
        let start = try host.acceptedFormula.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try host.acceptedFormula.position(at: FormulaAddress(location: .sequenceGap(1)))
        let selection = FormulaSelection(anchor: start, focus: end)
        let id = try host.propose(
            .delete(selection),
            kind: .namedOperator,
            sourceBasis: host.acceptedFormula.basis,
            session: SessionIdentity(rawValue: 1),
            object: ObjectIdentity(rawValue: "object")
        )
        proposalIDs.append(id)
        _ = host.respond(id, accept: true)
    }
}
