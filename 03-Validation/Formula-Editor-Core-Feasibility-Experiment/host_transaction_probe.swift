import Foundation

// A deterministic protocol probe, not product code. Formula is represented by
// a plain String stand-in so this file can isolate host/session semantics from
// the Formula tree and its structural edit algorithm.

struct FormulaValue: Equatable {
    let basis: Int
    let text: String
}

struct FormulaSelection: Equatable {
    let anchor: Int
    let focus: Int

    var range: Range<Int> { min(anchor, focus)..<max(anchor, focus) }
    var isCaret: Bool { anchor == focus }
}

struct AcceptedSnapshot: Equatable {
    let objectID: String
    let formula: FormulaValue
    let selection: FormulaSelection
}

struct EditProposal: Equatable {
    let id: String
    let sessionID: String
    let objectID: String
    let sequence: Int
    let sourceBasis: Int
    let selection: FormulaSelection
    let insertedText: String
    // A grouping hint from the input session; FakeHost alone mutates history.
    let inputTransactionID: String
}

enum Rejection: Equatable {
    case staleBasis
    case staleSessionOrObject
    case invalidSelection
    case hostPolicy
}

enum HostOutcome: Equatable {
    case accepted(AcceptedSnapshot)
    case rejected(AcceptedSnapshot, Rejection)
}

struct HostReply: Equatable {
    let proposalID: String
    let sessionID: String
    let objectID: String
    let sequence: Int
    let sourceBasis: Int
    let outcome: HostOutcome
}

enum HostDecision: Equatable { case accept, reject }

struct HistoryEntry {
    let beforeText: String
    var afterText: String
    let beforeSelection: FormulaSelection
    var afterSelection: FormulaSelection
    let groupID: String?
}

final class FakeHost {
    private(set) var snapshot: AcceptedSnapshot
    private(set) var history: [HistoryEntry] = []
    private(set) var historyCursor = 0
    private var activeSessionID: String?
    private var nextBasis: Int

    init(objectID: String, text: String) {
        let value = FormulaValue(basis: 1, text: text)
        snapshot = AcceptedSnapshot(
            objectID: objectID,
            formula: value,
            selection: FormulaSelection(anchor: text.count, focus: text.count)
        )
        nextBasis = 2
    }

    func activate(sessionID: String) { activeSessionID = sessionID }
    func deactivate(sessionID: String) {
        if activeSessionID == sessionID { activeSessionID = nil }
    }

    func process(_ proposal: EditProposal, decision: HostDecision) -> HostReply {
        if proposal.sessionID != activeSessionID || proposal.objectID != snapshot.objectID {
            return reply(for: proposal, outcome: .rejected(snapshot, .staleSessionOrObject))
        }
        guard proposal.sourceBasis == snapshot.formula.basis else {
            return reply(for: proposal, outcome: .rejected(snapshot, .staleBasis))
        }
        let range = proposal.selection.range
        guard range.lowerBound >= 0,
              range.upperBound <= snapshot.formula.text.count else {
            return reply(for: proposal, outcome: .rejected(snapshot, .invalidSelection))
        }

        guard decision == .accept else {
            return reply(for: proposal, outcome: .rejected(snapshot, .hostPolicy))
        }

        let old = snapshot
        let lower = old.formula.text.index(old.formula.text.startIndex, offsetBy: range.lowerBound)
        let upper = old.formula.text.index(old.formula.text.startIndex, offsetBy: range.upperBound)
        var newText = old.formula.text
        newText.replaceSubrange(lower..<upper, with: proposal.insertedText)
        let caret = range.lowerBound + proposal.insertedText.count
        let newSelection = FormulaSelection(anchor: caret, focus: caret)
        snapshot = AcceptedSnapshot(
            objectID: old.objectID,
            formula: FormulaValue(basis: nextBasis, text: newText),
            selection: newSelection
        )
        nextBasis += 1
        recordAcceptedChange(from: old, to: snapshot, groupID: proposal.inputTransactionID)
        return reply(for: proposal, outcome: .accepted(snapshot))
    }

    // Selection is transient state: it changes no Formula basis and creates no
    // content-history record.
    func publishSelection(_ selection: FormulaSelection) {
        snapshot = AcceptedSnapshot(
            objectID: snapshot.objectID,
            formula: snapshot.formula,
            selection: selection
        )
    }

    func replaceExternally(with text: String) -> AcceptedSnapshot {
        let old = snapshot
        let caret = text.count
        snapshot = AcceptedSnapshot(
            objectID: old.objectID,
            formula: FormulaValue(basis: nextBasis, text: text),
            selection: FormulaSelection(anchor: caret, focus: caret)
        )
        nextBasis += 1
        recordAcceptedChange(from: old, to: snapshot, groupID: nil)
        return snapshot
    }

    @discardableResult
    func undo() -> AcceptedSnapshot? {
        guard historyCursor > 0 else { return nil }
        let entry = history[historyCursor - 1]
        historyCursor -= 1
        snapshot = AcceptedSnapshot(
            objectID: snapshot.objectID,
            formula: FormulaValue(basis: nextBasis, text: entry.beforeText),
            selection: entry.beforeSelection
        )
        nextBasis += 1
        return snapshot
    }

    @discardableResult
    func redo() -> AcceptedSnapshot? {
        guard historyCursor < history.count else { return nil }
        let entry = history[historyCursor]
        historyCursor += 1
        snapshot = AcceptedSnapshot(
            objectID: snapshot.objectID,
            formula: FormulaValue(basis: nextBasis, text: entry.afterText),
            selection: entry.afterSelection
        )
        nextBasis += 1
        return snapshot
    }

    private func recordAcceptedChange(from old: AcceptedSnapshot,
                                     to new: AcceptedSnapshot,
                                     groupID: String?) {
        if historyCursor < history.count {
            history.removeSubrange(historyCursor..<history.count)
        }
        if let groupID,
           historyCursor == history.count,
           let last = history.indices.last,
           history[last].groupID == groupID {
            history[last].afterText = new.formula.text
            history[last].afterSelection = new.selection
        } else {
            history.append(HistoryEntry(
                beforeText: old.formula.text,
                afterText: new.formula.text,
                beforeSelection: old.selection,
                afterSelection: new.selection,
                groupID: groupID
            ))
        }
        historyCursor = history.count
    }

    private func reply(for proposal: EditProposal, outcome: HostOutcome) -> HostReply {
        HostReply(
            proposalID: proposal.id,
            sessionID: proposal.sessionID,
            objectID: proposal.objectID,
            sequence: proposal.sequence,
            sourceBasis: proposal.sourceBasis,
            outcome: outcome
        )
    }
}

struct CompositionState {
    let id: String
    let sourceBasis: Int
    let selection: FormulaSelection
    var preview: String
}

enum InputResult {
    case proposed(EditProposal)
    case queued
    case blocked
    case ignored
}

enum ReplyResult {
    case applied(AcceptedSnapshot, next: EditProposal?)
    case rejected(AcceptedSnapshot)
    case ignored
}

final class InputSession {
    let sessionID: String
    private(set) var accepted: AcceptedSnapshot
    private(set) var isClosed = false
    private(set) var composition: CompositionState?
    private(set) var pending: EditProposal?
    private(set) var ignoredReason: String?

    private struct QueuedText {
        var text: String
        let inputTransactionID: String
    }
    private var queuedText: QueuedText?
    private var sequence = 0
    private var typingGroupID: String?
    private var nextTypingGroup = 1
    private var committedCompositionIDs: Set<String> = []
    private let maxQueuedCharacters = 256

    init(sessionID: String, accepted: AcceptedSnapshot) {
        self.sessionID = sessionID
        self.accepted = accepted
    }

    func typeText(_ text: String) -> InputResult {
        guard !isClosed, composition == nil, !text.isEmpty else { return .blocked }
        let group = currentTypingGroup()
        guard pending != nil else {
            return .proposed(issue(text, selection: accepted.selection, inputTransactionID: group))
        }
        if var queue = queuedText {
            guard queue.inputTransactionID == group,
                  queue.text.count + text.count <= maxQueuedCharacters else { return .blocked }
            queue.text += text
            queuedText = queue
        } else {
            guard text.count <= maxQueuedCharacters else { return .blocked }
            queuedText = QueuedText(text: text, inputTransactionID: group)
        }
        return .queued
    }

    // The experiment blocks navigation while a structural proposal is pending;
    // it never moves a queued edit against a guessed position.
    func moveSelection(_ selection: FormulaSelection, host: FakeHost) -> Bool {
        guard !isClosed, pending == nil, composition == nil,
              selection.range.lowerBound >= 0,
              selection.range.upperBound <= accepted.formula.text.count else { return false }
        typingGroupID = nil
        host.publishSelection(selection)
        accepted = host.snapshot
        return true
    }

    func beginComposition(id: String) -> Bool {
        guard !isClosed, pending == nil, composition == nil else { return false }
        composition = CompositionState(
            id: id,
            sourceBasis: accepted.formula.basis,
            selection: accepted.selection,
            preview: ""
        )
        typingGroupID = nil
        return true
    }

    func updateComposition(_ preview: String, id: String) -> Bool {
        guard !isClosed, var current = composition, current.id == id,
              current.sourceBasis == accepted.formula.basis else { return false }
        current.preview = preview
        composition = current
        return true
    }

    func commitComposition(id: String) -> InputResult {
        guard !isClosed, !committedCompositionIDs.contains(id),
              let current = composition, current.id == id,
              current.sourceBasis == accepted.formula.basis,
              pending == nil else { return .ignored }
        composition = nil
        committedCompositionIDs.insert(id)
        typingGroupID = nil
        return .proposed(issue(current.preview, selection: current.selection, inputTransactionID: "ime:\(id)"))
    }

    func cancelComposition(id: String) -> Bool {
        guard !isClosed, composition?.id == id else { return false }
        composition = nil
        return true
    }

    func receive(_ reply: HostReply) -> ReplyResult {
        guard !isClosed,
              let current = pending,
              current.id == reply.proposalID,
              current.sessionID == reply.sessionID,
              current.objectID == reply.objectID,
              current.sequence == reply.sequence,
              current.sourceBasis == reply.sourceBasis,
              accepted.objectID == reply.objectID,
              accepted.formula.basis == reply.sourceBasis else {
            ignoredReason = "no matching live proposal/session/object/basis"
            return .ignored
        }

        pending = nil
        switch reply.outcome {
        case .accepted(let snapshot):
            guard snapshot.objectID == accepted.objectID,
                  snapshot.formula.basis > reply.sourceBasis else {
                ignoredReason = "invalid accepted snapshot"
                queuedText = nil
                typingGroupID = nil
                return .ignored
            }
            accepted = snapshot
            if let queued = queuedText {
                queuedText = nil
                let next = issue(queued.text, selection: accepted.selection, inputTransactionID: queued.inputTransactionID)
                return .applied(accepted, next: next)
            }
            return .applied(accepted, next: nil)

        case .rejected(let confirmed, _):
            guard confirmed.objectID == accepted.objectID,
                  confirmed.formula.basis >= reply.sourceBasis else {
                queuedText = nil
                typingGroupID = nil
                ignoredReason = "rejection snapshot belongs to another object or older basis"
                return .ignored
            }
            accepted = confirmed
            queuedText = nil
            typingGroupID = nil
            return .rejected(accepted)
        }
    }

    func receiveExternal(_ snapshot: AcceptedSnapshot) -> Bool {
        guard !isClosed, snapshot.objectID == accepted.objectID,
              snapshot.formula.basis > accepted.formula.basis else { return false }
        accepted = snapshot
        pending = nil
        queuedText = nil
        composition = nil
        typingGroupID = nil
        return true
    }

    func installHistorySnapshot(_ snapshot: AcceptedSnapshot) -> Bool {
        guard !isClosed, pending == nil, composition == nil,
              snapshot.objectID == accepted.objectID,
              snapshot.formula.basis > accepted.formula.basis else { return false }
        accepted = snapshot
        typingGroupID = nil
        return true
    }

    func close() {
        isClosed = true
        pending = nil
        queuedText = nil
        composition = nil
        typingGroupID = nil
    }

    private func currentTypingGroup() -> String {
        if let typingGroupID { return typingGroupID }
        let value = "typing:\(nextTypingGroup)"
        nextTypingGroup += 1
        typingGroupID = value
        return value
    }

    private func issue(_ text: String, selection: FormulaSelection, inputTransactionID: String) -> EditProposal {
        sequence += 1
        let proposal = EditProposal(
            id: "\(sessionID):\(sequence)",
            sessionID: sessionID,
            objectID: accepted.objectID,
            sequence: sequence,
            sourceBasis: accepted.formula.basis,
            selection: selection,
            insertedText: text,
            inputTransactionID: inputTransactionID
        )
        pending = proposal
        return proposal
    }
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError("FAIL: \(message)") }
}

func open(_ host: FakeHost, sessionID: String) -> InputSession {
    host.activate(sessionID: sessionID)
    return InputSession(sessionID: sessionID, accepted: host.snapshot)
}

func proposal(from result: InputResult) -> EditProposal? {
    if case .proposed(let value) = result { return value }
    return nil
}

func acceptedReply(_ host: FakeHost, _ proposal: EditProposal) -> HostReply {
    host.process(proposal, decision: .accept)
}

func testAcceptThenNextEditAndLateDuplicate() {
    let host = FakeHost(objectID: "f", text: "")
    let ui = open(host, sessionID: "s")
    let a = proposal(from: ui.typeText("1"))!
    expect(a.sourceBasis == 1, "first proposal binds accepted basis")
    guard case .queued = ui.typeText("2") else { fatalError("second input should queue") }
    guard case .queued = ui.typeText("3") else { fatalError("compatible queued input should merge") }
    expect(ui.pending?.id == a.id, "later typing does not create another in-flight proposal")
    guard case .blocked = ui.typeText(String(repeating: "4", count: 255)) else {
        fatalError("queue overflow must backpressure without replacing buffered text")
    }
    let replyA = acceptedReply(host, a)
    guard case .applied(_, let next?) = ui.receive(replyA) else { fatalError("accepted A should dispatch queued B") }
    expect(next.sourceBasis == host.snapshot.formula.basis, "B is rebuilt against A's accepted basis")
    expect(next.insertedText == "23", "compatible queued text is coalesced into one fresh proposal")
    let replyB = acceptedReply(host, next)
    guard case .applied = ui.receive(replyB) else { fatalError("B should be accepted") }
    expect(ui.accepted.formula.text == "123", "sequential accepted typing")
    guard case .ignored = ui.receive(replyA) else { fatalError("late duplicate A must be ignored") }
    expect(ui.accepted.formula.text == "123", "late response cannot overwrite newer state")
}

func testRejectDropsDependentQueue() {
    let host = FakeHost(objectID: "f", text: "x")
    let ui = open(host, sessionID: "s")
    let a = proposal(from: ui.typeText("1"))!
    _ = ui.typeText("2")
    let reply = host.process(a, decision: .reject)
    guard case .rejected(let confirmed) = ui.receive(reply) else { fatalError("A should reject") }
    expect(confirmed.formula.text == "x" && confirmed.formula.basis == 1, "reject restores confirmed snapshot")
    expect(host.history.isEmpty, "rejected proposal is absent from content history")
    expect(ui.pending == nil, "rejection clears in-flight proposal")
    guard case .proposed(let fresh) = ui.typeText("3") else { fatalError("fresh input should start from confirmed basis") }
    expect(fresh.sourceBasis == 1, "fresh input after rejection uses last confirmed basis")
}

func testExternalUpdateInvalidatesProposalAndComposition() {
    let host = FakeHost(objectID: "f", text: "a")
    let ui = open(host, sessionID: "s")
    let old = proposal(from: ui.typeText("b"))!
    let delayedAccepted = acceptedReply(host, old)
    let external = host.replaceExternally(with: "host")
    expect(ui.receiveExternal(external), "external update installs newer host basis")
    guard case .ignored = ui.receive(delayedAccepted) else { fatalError("UI must ignore accepted response older than external update") }
    expect(ui.accepted.formula.text == "host", "late response cannot overwrite external update")

    let stale = proposal(from: ui.typeText("c"))!
    _ = host.replaceExternally(with: "newer host")
    let staleReply = host.process(stale, decision: .accept)
    if case .rejected(_, .staleBasis) = staleReply.outcome {} else { fatalError("host must reject stale basis") }
    guard case .rejected(let latest) = ui.receive(staleReply) else { fatalError("matching stale rejection returns current host state") }
    expect(latest.formula.text == "newer host", "stale rejection carries newest host snapshot")
    expect(ui.accepted.formula.text == "newer host", "stale proposal never changes host value")

    expect(ui.beginComposition(id: "ime-interrupted"), "composition starts")
    expect(ui.updateComposition("候", id: "ime-interrupted"), "composition preview updates locally")
    let secondExternal = host.replaceExternally(with: "new host")
    expect(ui.receiveExternal(secondExternal), "external update interrupts composition")
    expect(ui.composition == nil && ui.accepted.formula.text == "new host", "composition overlay is discarded")
}

func testCloseAndObjectSwitchIgnoreOldReply() {
    let host = FakeHost(objectID: "old-object", text: "")
    let oldUI = open(host, sessionID: "old-session")
    let p = proposal(from: oldUI.typeText("x"))!
    let delayedAccepted = acceptedReply(host, p)
    oldUI.close()
    host.deactivate(sessionID: "old-session")
    guard case .ignored = oldUI.receive(delayedAccepted) else { fatalError("closed session cannot revive") }
    expect(oldUI.isClosed, "closed state remains terminal")

    let newHost = FakeHost(objectID: "new-object", text: "n")
    let newUI = open(newHost, sessionID: "new-session")
    guard case .ignored = newUI.receive(delayedAccepted) else { fatalError("old object/session response must be ignored") }
    expect(newUI.accepted.objectID == "new-object" && newUI.accepted.formula.text == "n", "object switch is isolated")

    let switchedHost = FakeHost(objectID: "old-object", text: "o")
    let switchedUI = open(switchedHost, sessionID: "switch-session")
    let pending = proposal(from: switchedUI.typeText("p"))!
    let foreign = AcceptedSnapshot(
        objectID: "replacement-object",
        formula: FormulaValue(basis: 9, text: "foreign"),
        selection: FormulaSelection(anchor: 7, focus: 7)
    )
    let mismatchedReject = HostReply(
        proposalID: pending.id,
        sessionID: pending.sessionID,
        objectID: pending.objectID,
        sequence: pending.sequence,
        sourceBasis: pending.sourceBasis,
        outcome: .rejected(foreign, .staleSessionOrObject)
    )
    guard case .ignored = switchedUI.receive(mismatchedReject) else { fatalError("rejection for another object cannot rebind a live session") }
    expect(switchedUI.accepted.objectID == "old-object", "foreign rejection snapshot cannot change object identity")
}

func testUndoGroupingAndSelectionAreContentIndependent() {
    let host = FakeHost(objectID: "f", text: "")
    let ui = open(host, sessionID: "s")
    let first = proposal(from: ui.typeText("1"))!
    guard case .applied(_, nil) = ui.receive(acceptedReply(host, first)) else { fatalError("first digit accepted") }
    let second = proposal(from: ui.typeText("2"))!
    guard case .applied(_, nil) = ui.receive(acceptedReply(host, second)) else { fatalError("second digit accepted") }
    expect(host.history.count == 1, "consecutive digits share one host history group")
    expect(ui.moveSelection(FormulaSelection(anchor: 0, focus: 0), host: host), "caret movement is allowed while idle")
    expect(host.history.count == 1, "caret movement adds no content history")
    guard let undone = host.undo() else { fatalError("undo accepted content") }
    expect(undone.formula.text.isEmpty, "one undo removes the accepted typing run")
    expect(ui.installHistorySnapshot(undone), "UI adopts host undo snapshot")
    guard let redone = host.redo() else { fatalError("redo accepted content") }
    expect(redone.formula.text == "12", "redo restores accepted typing run")
    expect(ui.installHistorySnapshot(redone), "UI adopts host redo snapshot")
}

func testCompositionCommitAndCancel() {
    let host = FakeHost(objectID: "f", text: "x")
    let ui = open(host, sessionID: "s")
    expect(ui.beginComposition(id: "ime-1"), "IME begins")
    expect(ui.updateComposition("に", id: "ime-1"), "IME update is local overlay")
    expect(ui.accepted.formula.text == "x" && host.history.isEmpty && ui.pending == nil,
           "composition update creates no Formula proposal or history")
    guard let commit = proposal(from: ui.commitComposition(id: "ime-1")) else { fatalError("IME commit creates proposal") }
    expect(commit.insertedText == "に" && commit.inputTransactionID == "ime:ime-1", "IME commit is one grouped replacement")
    guard case .ignored = ui.commitComposition(id: "ime-1") else { fatalError("duplicate commit must be deduplicated") }
    guard case .applied = ui.receive(acceptedReply(host, commit)) else { fatalError("IME commit accepted") }
    expect(host.history.count == 1 && ui.accepted.formula.text == "xに", "commit creates one accepted history entry")

    let cancelHost = FakeHost(objectID: "g", text: "base")
    let cancelUI = open(cancelHost, sessionID: "cancel-session")
    expect(cancelUI.beginComposition(id: "ime-cancel"), "cancel case composition begins")
    expect(cancelUI.updateComposition("候補", id: "ime-cancel"), "cancel case preview updates")
    expect(cancelUI.cancelComposition(id: "ime-cancel"), "IME cancel clears overlay")
    expect(cancelUI.accepted.formula.text == "base" && cancelHost.history.isEmpty,
           "IME cancel has no Formula or history effect")
}

func testHostRejectsBasisMismatchEvenWithoutUI() {
    let host = FakeHost(objectID: "f", text: "a")
    let ui = open(host, sessionID: "s")
    let p = proposal(from: ui.typeText("b"))!
    _ = host.replaceExternally(with: "external")
    let reply = host.process(p, decision: .accept)
    if case .rejected(let current, .staleBasis) = reply.outcome {
        expect(current.formula.text == "external", "stale rejection carries latest host snapshot")
    } else { fatalError("host validates basis at apply time") }
    expect(host.history.count == 1, "stale candidate does not add history")
}

testAcceptThenNextEditAndLateDuplicate()
testRejectDropsDependentQueue()
testExternalUpdateInvalidatesProposalAndComposition()
testCloseAndObjectSwitchIgnoreOldReply()
testUndoGroupingAndSelectionAreContentIndependent()
testCompositionCommitAndCancel()
testHostRejectsBasisMismatchEvenWithoutUI()
print("host transaction probe: 7 scenarios passed")
