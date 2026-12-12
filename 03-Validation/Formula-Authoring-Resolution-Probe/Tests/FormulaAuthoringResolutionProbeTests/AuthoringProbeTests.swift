import Formula
import Testing

@Test func delayedSinSinhKeepsPreviewTransientAndSealsOnce() throws {
    let rig = try ProbeRig()
    #expect(try rig.type("s").isEmpty)
    #expect(rig.session.previewText == "s")
    #expect(rig.session.acceptedFormula.content.isEmpty)
    #expect(rig.session.sourceBasis == rig.host.acceptedFormula.basis)

    #expect(try rig.type("i").isEmpty)
    #expect(try rig.type("n").isEmpty)
    #expect(rig.session.activeRun?.candidateState.status == .ambiguousExact)
    #expect(rig.session.previewText == "sin")
    #expect(rig.host.metrics.proposalCount == 0)

    let hCandidates = try rig.type("h")
    let id = try #require(hCandidates.first)
    #expect(rig.session.activeRun == nil)
    #expect(rig.session.acceptedFormula.content.isEmpty) // host has not accepted yet
    #expect(rig.host.metrics.proposalCount == 1)
    #expect(rig.answer(id, accept: true))
    #expect(rig.session.acceptedFormula.content == [.operation("sinh")])
    #expect(rig.host.metrics.acceptedBasisChanges == 1)
    #expect(rig.host.metrics.acceptedMappings == 1)
    #expect(rig.host.metrics.undoTransactions == 1)
}

@Test func delayedSinBoundaryIncompatibleCharacterAndBackspace() throws {
    let boundaryRig = try ProbeRig()
    #expect(try boundaryRig.type("sin").isEmpty)
    let possibleBoundaryID = try boundaryRig.seal()
    let boundaryID = try #require(possibleBoundaryID)
    #expect(boundaryRig.host.metrics.proposalCount == 1)
    #expect(boundaryRig.answer(boundaryID, accept: true))
    #expect(boundaryRig.session.acceptedFormula.content == [.operation("sin")])

    let incompatibleRig = try ProbeRig()
    #expect(try incompatibleRig.type("sin").isEmpty)
    let incompatibleCandidates = try incompatibleRig.type("x")
    let incompatibleID = try #require(incompatibleCandidates.first)
    #expect(incompatibleRig.answer(incompatibleID, accept: true))
    #expect(incompatibleRig.session.acceptedFormula.content == [.operation("sin"), .symbol("x")])
    #expect(incompatibleRig.host.metrics.proposalCount == 1)

    let backspaceRig = try ProbeRig()
    #expect(try backspaceRig.type("sin").isEmpty)
    _ = backspaceRig.session.backspace(resolver: backspaceRig.resolver, policy: backspaceRig.policy)
    #expect(backspaceRig.session.previewText == "si")
    let possibleBackspaceID = try backspaceRig.seal()
    let backspaceID = try #require(possibleBackspaceID)
    #expect(backspaceRig.answer(backspaceID, accept: true))
    #expect(backspaceRig.session.acceptedFormula.content == [.symbol("s"), .symbol("i")])
    #expect(backspaceRig.host.metrics.proposalCount == 1)

    let longExactRig = try ProbeRig()
    let longCandidates = try longExactRig.type("sinh")
    let longID = try #require(longCandidates.first)
    #expect(longExactRig.answer(longID, accept: true))
    #expect(try longExactRig.seal() == nil)
    #expect(longExactRig.session.acceptedFormula.content == [.operation("sinh")])
    #expect(longExactRig.host.metrics.proposalCount == 1)
}

@Test func identifierAndShortcutPriorityRemainDistinctPolicies() throws {
    for text in ["abc", "sinx", "sine"] {
        let shortcutRig = try ProbeRig(policy: .shortcutPriority)
        let immediate = try shortcutRig.type(text)
        shortcutRig.accept(immediate)
        if let final = try shortcutRig.seal() { _ = shortcutRig.answer(final, accept: true) }

        let identifierRig = try ProbeRig(policy: .identifierPriority)
        let identifierImmediate = try identifierRig.type(text)
        identifierRig.accept(identifierImmediate)
        if let final = try identifierRig.seal() { _ = identifierRig.answer(final, accept: true) }

        switch text {
        case "abc":
            #expect(shortcutRig.session.acceptedFormula.content == [.symbol("a"), .symbol("b"), .symbol("c")])
            #expect(identifierRig.session.acceptedFormula.content == [.symbol("abc")])
        case "sinx":
            #expect(shortcutRig.session.acceptedFormula.content == [.operation("sin"), .symbol("x")])
            #expect(identifierRig.session.acceptedFormula.content == [.symbol("sinx")])
        case "sine":
            #expect(shortcutRig.session.acceptedFormula.content == [.operation("sin"), .symbol("e")])
            #expect(identifierRig.session.acceptedFormula.content == [.symbol("sine")])
        default:
            Issue.record("Unexpected fixture")
        }
    }

    let exactAtBoundary = try ProbeRig(policy: .identifierPriority)
    #expect(try exactAtBoundary.type("sin").isEmpty)
    let possibleExactID = try exactAtBoundary.seal()
    let exactID = try #require(possibleExactID)
    #expect(exactAtBoundary.answer(exactID, accept: true))
    #expect(exactAtBoundary.session.acceptedFormula.content == [.operation("sin")])
}

@Test func symbolAndStructuralShortcutsAndExplicitKeysUseSeparateRoutes() throws {
    let piRig = try ProbeRig()
    #expect(try piRig.type("p").isEmpty)
    #expect(piRig.session.activeRun?.candidateState.kind == .constantSymbolShortcut)
    let piCandidates = try piRig.type("i")
    let piID = try #require(piCandidates.first)
    #expect(piRig.answer(piID, accept: true))
    #expect(piRig.session.acceptedFormula.content == [.symbol("π")])

    let rootRig = try ProbeRig()
    let rootCandidates = try rootRig.type("sqrt")
    let rootID = try #require(rootCandidates.first)
    #expect(rootRig.session.acceptedFormula.content.isEmpty)
    #expect(rootRig.answer(rootID, accept: true))
    #expect(rootRig.session.acceptedFormula.content == [
        .squareRoot(radicand: [.slot(role: .radicand, content: [])]),
    ])
    #expect(rootRig.session.caret?.address == FormulaAddress(location: .sequenceGap(1)))
    let slotAddress = FormulaAddress(
        path: [.item(0), .radicand, .item(0), .slotContent],
        location: .sequenceGap(0)
    )
    try rootRig.session.placeCaret(at: slotAddress)
    #expect(try rootRig.type("x").isEmpty)
    let possibleRadicandID = try rootRig.seal()
    let radicandID = try #require(possibleRadicandID)
    #expect(rootRig.answer(radicandID, accept: true))
    #expect(rootRig.session.acceptedFormula.content == [
        .squareRoot(radicand: [.slot(role: .radicand, content: [.symbol("x")])]),
    ])

    let explicitPiRig = try ProbeRig()
    let explicitPi = try explicitPiRig.session.explicitCommand([.symbol("π")])
    #expect(explicitPiRig.session.activeRun == nil)
    let explicitPiID = try explicitPiRig.submit(explicitPi)
    #expect(explicitPiRig.answer(explicitPiID, accept: true))
    #expect(explicitPiRig.session.acceptedFormula.content == [.symbol("π")])

    let explicitRootRig = try ProbeRig()
    let explicitRoot = try explicitRootRig.session.explicitCommand([
        .squareRoot(radicand: [.slot(role: .radicand, content: [])]),
    ])
    #expect(explicitRootRig.session.activeRun == nil)
    let explicitRootID = try explicitRootRig.submit(explicitRoot)
    #expect(explicitRootRig.answer(explicitRootID, accept: true))
    #expect(explicitRootRig.session.acceptedFormula.content.first == .squareRoot(radicand: [.slot(role: .radicand, content: [])]))
}

@Test func numberRunsUseRawLexemeAndDoNotRescanAcceptedNeighbors() throws {
    let typing = try ProbeRig()
    #expect(try typing.type("1").isEmpty)
    #expect(try typing.type("2").isEmpty)
    #expect(try typing.type("3").isEmpty)
    #expect(typing.session.previewText == "123")
    #expect(typing.session.acceptedFormula.content.isEmpty)
    let possibleNumberID = try typing.seal()
    let numberID = try #require(possibleNumberID)
    #expect(typing.answer(numberID, accept: true))
    #expect(typing.session.acceptedFormula.content == [.number("123")])
    #expect(typing.host.metrics.proposalCount == 1)
    #expect(typing.host.metrics.undoTransactions == 1)

    let afterExisting = try ProbeRig(content: [.number("123")])
    try afterExisting.session.tap(at: FormulaAddress(location: .sequenceGap(1)))
    #expect(try afterExisting.type("4").isEmpty)
    let possibleAfterID = try afterExisting.seal()
    let afterID = try #require(possibleAfterID)
    #expect(afterExisting.answer(afterID, accept: true))
    #expect(afterExisting.session.acceptedFormula.content == [.number("123"), .number("4")])

    let movedCaret = try ProbeRig()
    #expect(try movedCaret.type("1").isEmpty)
    let possibleFirstID = try movedCaret.seal()
    let firstID = try #require(possibleFirstID)
    #expect(movedCaret.answer(firstID, accept: true))
    try movedCaret.session.moveCaret(.left)
    #expect(movedCaret.session.caret?.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(try movedCaret.type("2").isEmpty)
    let possibleSecondID = try movedCaret.seal()
    let secondID = try #require(possibleSecondID)
    #expect(movedCaret.answer(secondID, accept: true))
    #expect(movedCaret.session.acceptedFormula.content == [.number("2"), .number("1")])

    let interior = try ProbeRig(content: [.number("123")])
    try interior.session.tap(at: FormulaAddress(path: [.item(0)], location: .leafOffset(1)))
    #expect(try interior.type("4").isEmpty)
    let possibleInteriorID = try interior.seal()
    let interiorID = try #require(possibleInteriorID)
    #expect(interior.answer(interiorID, accept: true))
    #expect(interior.session.acceptedFormula.content == [.number("1423")])

    let historicalSiblings = try ProbeRig(content: [.number("12"), .number("3")])
    try historicalSiblings.session.tap(at: FormulaAddress(location: .sequenceGap(1)))
    #expect(try historicalSiblings.type("4").isEmpty)
    let possibleSiblingID = try historicalSiblings.seal()
    let siblingID = try #require(possibleSiblingID)
    #expect(historicalSiblings.answer(siblingID, accept: true))
    #expect(historicalSiblings.session.acceptedFormula.content == [.number("12"), .number("4"), .number("3")])
}

@Test func relationRunResolvesAndBackspaceCancelsTransientPrefix() throws {
    let relation = try ProbeRig()
    #expect(try relation.type("<").isEmpty)
    #expect(relation.session.previewText == "<")
    let lessEqualCandidates = try relation.type("=")
    let lessEqualID = try #require(lessEqualCandidates.first)
    #expect(relation.answer(lessEqualID, accept: true))
    #expect(relation.session.acceptedFormula.content == [.operation("≤")])

    let canceled = try ProbeRig()
    #expect(try canceled.type("<").isEmpty)
    _ = canceled.session.backspace(resolver: canceled.resolver, policy: canceled.policy)
    #expect(canceled.session.activeRun == nil)
    #expect(try canceled.seal() == nil)
    #expect(canceled.host.metrics.proposalCount == 0)
    #expect(canceled.session.acceptedFormula.content.isEmpty)

    let relationThenLetter = try ProbeRig()
    let relationCandidates = try relationThenLetter.type("<=")
    let relationID = try #require(relationCandidates.first)
    #expect(relationThenLetter.answer(relationID, accept: true))
    #expect(try relationThenLetter.type("x").isEmpty)
    let possibleLetterID = try relationThenLetter.seal()
    let letterID = try #require(possibleLetterID)
    #expect(relationThenLetter.answer(letterID, accept: true))
    #expect(relationThenLetter.session.acceptedFormula.content == [.operation("≤"), .symbol("x")])
    #expect(relationThenLetter.host.metrics.proposalCount == 2)
}

@Test func delayedCommitCostsOneProposalWhileImmediateUpgradeCostsTwo() throws {
    let delayed = try ProbeRig()
    #expect(try delayed.type("sin").isEmpty)
    let delayedCandidates = try delayed.type("h")
    let delayedID = try #require(delayedCandidates.first)
    #expect(delayed.answer(delayedID, accept: true))
    #expect(delayed.session.acceptedFormula.content == [.operation("sinh")])
    #expect(delayed.host.metrics.proposalCount == 1)
    #expect(delayed.host.metrics.acceptedBasisChanges == 1)
    #expect(delayed.host.metrics.acceptedMappings == 1)
    #expect(delayed.host.metrics.undoTransactions == 1)

    var immediate = try ImmediateUpgradeProbe()
    try immediate.submitSin()
    try immediate.upgradeToSinh(accept: true)
    #expect(immediate.host.acceptedFormula.content == [.operation("sinh")])
    #expect(immediate.host.metrics.proposalCount == 2)
    #expect(immediate.host.metrics.acceptedBasisChanges == 2)
    #expect(immediate.host.metrics.acceptedMappings == 2)
    #expect(immediate.host.metrics.undoTransactions == 2)

    var rejectedUpgrade = try ImmediateUpgradeProbe()
    try rejectedUpgrade.submitSin()
    try rejectedUpgrade.upgradeToSinh(accept: false)
    #expect(rejectedUpgrade.host.acceptedFormula.content == [.operation("sin")])
    #expect(rejectedUpgrade.host.metrics.proposalCount == 2)
    #expect(rejectedUpgrade.host.metrics.acceptedBasisChanges == 1)

    var immediateBackspace = try ImmediateUpgradeProbe()
    try immediateBackspace.submitSin()
    try immediateBackspace.backspaceAcceptedSin()
    #expect(immediateBackspace.host.acceptedFormula.content.isEmpty)
    #expect(immediateBackspace.host.metrics.proposalCount == 2)
}

@Test func everyActiveRunKindClearsAtSessionAndHostBoundaries() throws {
    enum Boundary: CaseIterable {
        case caretMove, selectionChange, structuralCommand, tap, explicitBoundary
        case hostAccept, hostReject, externalFormulaReplacement, sessionObjectSwitch
    }
    let seeds: [(String, AuthoringCandidateKind)] = [
        ("w", .ordinaryLetters),
        ("1", .numberRun),
        ("sin", .namedOperator),
        ("p", .constantSymbolShortcut),
        ("sq", .structuralShortcut),
        ("<", .punctuationRelationShortcut),
    ]

    for (seed, expectedKind) in seeds {
        for boundary in Boundary.allCases {
            let rig = try ProbeRig()
            #expect(try rig.type(seed).isEmpty)
            #expect(rig.session.activeRun?.candidateState.kind == expectedKind)

            switch boundary {
            case .externalFormulaReplacement:
                let replacement = try Formula(content: [.symbol("external")])
                rig.host.externalReplace(with: replacement)
                try rig.session.externalUpdate(replacement)
                #expect(rig.session.activeRun == nil)
                #expect(rig.session.sourceBasis == replacement.basis)
                #expect(try rig.type("n").isEmpty)
                #expect(rig.session.previewText == "n")

            case .sessionObjectSwitch:
                let possibleIntent = rig.session.sealRun(resolver: rig.resolver, policy: rig.policy)
                let intent = try #require(possibleIntent)
                let id = try rig.submit(intent)
                let possibleReply = rig.resolveWithoutDelivery(id, accept: true)
                let oldReply = try #require(possibleReply)
                let replacement = try Formula(content: [.symbol("new-object")])
                rig.host.externalReplace(with: replacement)
                try rig.session.switchObject(to: replacement, object: "other")
                #expect(rig.session.activeRun == nil)
                #expect(rig.session.pendingProposalIdentity == nil)
                #expect(rig.session.receive(oldReply) == false)
                #expect(rig.session.acceptedFormula.content == [.symbol("new-object")])

            case .hostAccept, .hostReject:
                let possibleIntent = rig.session.sealRun(resolver: rig.resolver, policy: rig.policy)
                let intent = try #require(possibleIntent)
                let id = try rig.submit(intent)
                let shouldAccept = boundary == .hostAccept
                #expect(rig.answer(id, accept: shouldAccept))
                #expect(rig.session.activeRun == nil)
                #expect(rig.session.pendingProposalIdentity == nil)
                if !shouldAccept { #expect(rig.session.acceptedFormula.content.isEmpty) }

            case .caretMove, .selectionChange, .structuralCommand, .tap, .explicitBoundary:
                if let id = try rig.seal() { #expect(rig.answer(id, accept: true)) }
                #expect(rig.session.activeRun == nil)
                switch boundary {
                case .caretMove:
                    try rig.session.moveCaret(.left)
                case .selectionChange:
                    let count = rig.session.acceptedFormula.content.count
                    try rig.session.setSelection(
                        anchor: FormulaAddress(location: .sequenceGap(0)),
                        focus: FormulaAddress(location: .sequenceGap(count))
                    )
                    #expect(rig.session.selection != nil)
                case .structuralCommand:
                    let intent = try rig.session.explicitCommand([.operation("+")])
                    let id = try rig.submit(intent)
                    #expect(rig.answer(id, accept: true))
                case .tap:
                    try rig.session.tap(at: FormulaAddress(location: .sequenceGap(0)))
                case .explicitBoundary:
                    break
                default:
                    Issue.record("Unexpected boundary branch")
                }
                #expect(rig.session.activeRun == nil)
            }
        }
    }
}

@Test func staleRejectAndSingleInFlightNeverLeaveHalfShortcut() throws {
    let rejected = try ProbeRig()
    #expect(try rejected.type("sin").isEmpty)
    let possibleRejectID = try rejected.seal()
    let rejectID = try #require(possibleRejectID)
    #expect(throws: ProbeError.self) { try rejected.type("x") }
    #expect(rejected.answer(rejectID, accept: false))
    #expect(rejected.session.acceptedFormula.content.isEmpty)
    #expect(rejected.session.previewText == nil)
    #expect(rejected.session.pendingProposalIdentity == nil)
    #expect(rejected.host.metrics.acceptedMappings == 0)
    #expect(rejected.host.metrics.undoTransactions == 0)

    let stale = try ProbeRig()
    #expect(try stale.type("sin").isEmpty)
    let possibleOldIntent = stale.session.sealRun(resolver: stale.resolver, policy: stale.policy)
    let oldIntent = try #require(possibleOldIntent)
    let replacement = try Formula(content: [.symbol("host")])
    stale.host.externalReplace(with: replacement)
    try stale.session.externalUpdate(replacement)
    do {
        _ = try stale.submit(oldIntent)
        Issue.record("Expected the old source basis to be rejected")
    } catch let error as FormulaError {
        #expect(error == .staleBasis)
    }
    #expect(stale.host.acceptedFormula.content == [.symbol("host")])
    #expect(stale.session.activeRun == nil)
}

@Test func externalReplacementWhileProposalIsPendingRejectsLateHostResult() throws {
    let rig = try ProbeRig()
    #expect(try rig.type("sin").isEmpty)
    let possibleIntent = rig.session.sealRun(resolver: rig.resolver, policy: rig.policy)
    let intent = try #require(possibleIntent)
    let proposal = try rig.submit(intent)
    #expect(rig.session.pendingProposalIdentity == proposal)

    let replacement = try Formula(content: [.symbol("external")])
    rig.host.externalReplace(with: replacement)
    try rig.session.externalUpdate(replacement)
    let staleReply = rig.resolveWithoutDelivery(proposal, accept: true)
    let reply = try #require(staleReply)
    #expect(rig.session.receive(reply) == false)
    #expect(rig.session.acceptedFormula.content == [.symbol("external")])
    #expect(rig.session.pendingProposalIdentity == nil)
    #expect(rig.host.metrics.acceptedBasisChanges == 0)
}

@Test func compositionAndPasteUseIndependentSourcePolicies() throws {
    let composition = try ProbeRig()
    composition.session.compositionUpdate("s")
    composition.session.compositionUpdate("si")
    composition.session.compositionUpdate("sin")
    #expect(composition.session.activeRun == nil)
    #expect(composition.session.acceptedFormula.content.isEmpty)
    #expect(composition.host.metrics.proposalCount == 0)
    composition.session.compositionCancel()
    #expect(composition.session.compositionText == nil)
    #expect(composition.host.metrics.proposalCount == 0)

    composition.session.compositionUpdate("sinh")
    let possibleCommit = try composition.session.compositionCommit(
        "sinh", resolver: composition.resolver, policy: composition.policy
    )
    let commit = try #require(possibleCommit)
    #expect(composition.session.activeRun == nil)
    let commitID = try composition.submit(commit)
    #expect(composition.answer(commitID, accept: true))
    #expect(composition.session.acceptedFormula.content == [.operation("sinh")])
    #expect(composition.host.metrics.proposalCount == 1)

    let paste = try ProbeRig()
    let pasteIntent = try paste.session.literalPaste("pi sqrt")
    #expect(paste.session.activeRun == nil)
    let pasteID = try paste.submit(pasteIntent)
    #expect(paste.answer(pasteID, accept: true))
    #expect(paste.session.acceptedFormula.content == [.symbol("pi"), .symbol("sqrt")])
    #expect(paste.host.metrics.proposalCount == 1)
}

@Test func candidateRunCanOnlyProduceOneAcceptedEditAndNoSemanticsAreConsulted() throws {
    let rig = try ProbeRig()
    #expect(try rig.type("arcsin").count == 1)
    let id = try #require(rig.session.pendingProposalIdentity)
    #expect(rig.host.metrics.proposalCount == 1)
    #expect(rig.answer(id, accept: true))
    #expect(rig.session.acceptedFormula.content == [.operation("arcsin")])
    #expect(rig.host.metrics.proposalCount == 1)
    // The isolated target imports Formula only; no MathSemantics interpretation entry point is linked or called.
}
