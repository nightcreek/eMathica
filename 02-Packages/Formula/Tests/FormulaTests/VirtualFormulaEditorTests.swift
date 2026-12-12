import Formula
import Testing

@Test func virtualEditorRunsOrdinaryExpressionEditsAcrossAcceptedSnapshots() throws {
    var editor = try VirtualFormulaEditor()
    try editor.type([.symbol("x")])
    try editor.type([.operation("+")])
    try editor.type([.number("123")])
    #expect(editor.formula.content == [.symbol("x"), .operation("+"), .number("123")])

    let oldBeforeThree = try editor.position(at: FormulaAddress(
        path: [.item(2)], location: .leafOffset(2)
    ))
    try editor.placeCaret(at: FormulaAddress(path: [.item(2)], location: .leafOffset(1)))
    try editor.type([.number("9")])
    #expect(editor.formula.content == [.symbol("x"), .operation("+"), .number("1923")])
    #expect(editor.lastMapping?.map(oldBeforeThree)?.address == FormulaAddress(
        path: [.item(2)], location: .leafOffset(3)
    ))

    let survivingNumberPosition = try editor.position(at: FormulaAddress(
        path: [.item(2)], location: .leafOffset(1)
    ))
    try editor.select(
        anchor: FormulaAddress(path: [.item(2)], location: .leafOffset(3)),
        focus: FormulaAddress(path: [.item(2)], location: .leafOffset(4))
    )
    try editor.deleteSelection()
    #expect(editor.formula.content == [.symbol("x"), .operation("+"), .number("192")])
    #expect(editor.lastMapping?.map(survivingNumberPosition)?.address == FormulaAddress(
        path: [.item(2)], location: .leafOffset(1)
    ))

    let afterNumber = try editor.position(at: FormulaAddress(location: .sequenceGap(3)))
    #expect(try editor.move(.left)?.address == FormulaAddress(
        path: [.item(2)], location: .leafOffset(2)
    ))
    #expect(try editor.move(.right) == afterNumber)

    let survivingAfterDelete = try editor.position(at: FormulaAddress(
        path: [.item(2)], location: .leafOffset(1)
    ))
    let normalized = try editor.select(
        anchor: FormulaAddress(location: .sequenceGap(0)),
        focus: FormulaAddress(location: .sequenceGap(2))
    )
    #expect(normalized.isForward)
    try editor.type([.symbol("y")])
    #expect(editor.formula.content == [.symbol("y"), .number("192")])
    #expect(editor.caret?.address == FormulaAddress(location: .sequenceGap(1)))
    #expect(editor.lastMapping?.map(survivingAfterDelete)?.address == FormulaAddress(
        path: [.item(1)], location: .leafOffset(1)
    ))
}

@Test func virtualEditorEditsFractionBranchesAndContractsOnlyWholeNode() throws {
    var editor = try VirtualFormulaEditor()
    try editor.type([.fraction(numerator: [], denominator: [])])
    try editor.placeCaret(at: FormulaAddress(
        path: [.item(0), .numerator], location: .sequenceGap(0)
    ))
    try editor.type([.symbol("x"), .operation("+")])
    try editor.placeCaret(at: FormulaAddress(
        path: [.item(0), .denominator], location: .sequenceGap(0)
    ))
    try editor.type([.number("2")])
    #expect(editor.formula.content == [
        .fraction(numerator: [.symbol("x"), .operation("+")], denominator: [.number("2")]),
    ])

    let numeratorStart = try editor.position(at: FormulaAddress(
        path: [.item(0), .numerator], location: .sequenceGap(0)
    ))
    try editor.placeCaret(at: FormulaAddress(
        path: [.item(0), .numerator], location: .sequenceGap(1)
    ))
    let downward = try editor.verticalTarget(.down)
    #expect(downward?.scope == [.item(0), .denominator])
    #expect(downward?.positions.contains(try editor.position(at: FormulaAddress(
        path: [.item(0), .denominator], location: .sequenceGap(0)
    ))) == true)
    try editor.placeCaret(at: FormulaAddress(
        path: [.item(0), .denominator], location: .sequenceGap(0)
    ))
    #expect(try editor.verticalTarget(.up)?.scope == [.item(0), .numerator])

    let numeratorSelectionStart = try editor.position(at: FormulaAddress(
        path: [.item(0), .numerator], location: .sequenceGap(0)
    ))
    let numeratorSelectionEnd = try editor.position(at: FormulaAddress(
        path: [.item(0), .numerator], location: .sequenceGap(1)
    ))
    let normalized = try editor.select(
        anchor: numeratorSelectionStart.address,
        focus: numeratorSelectionEnd.address
    )
    #expect(normalized.isForward)
    try editor.deleteSelection()
    #expect(editor.formula.content == [
        .fraction(numerator: [.operation("+")], denominator: [.number("2")]),
    ])
    #expect(editor.caret?.address == FormulaAddress(
        path: [.item(0), .numerator], location: .sequenceGap(0)
    ))
    #expect(editor.lastMapping?.map(numeratorSelectionStart) == editor.caret)
    #expect(editor.lastMapping?.map(numeratorSelectionEnd) == editor.caret)
    #expect(numeratorStart.address.location == .sequenceGap(0))

    let wholeFractionStart = try editor.position(at: FormulaAddress(location: .sequenceGap(0)))
    let wholeFractionEnd = try editor.position(at: FormulaAddress(location: .sequenceGap(1)))
    try editor.select(anchor: wholeFractionStart.address, focus: wholeFractionEnd.address)
    try editor.deleteSelection()
    #expect(editor.formula.content.isEmpty)
    #expect(editor.caret?.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(editor.lastMapping?.map(wholeFractionStart) == editor.caret)
    #expect(editor.lastMapping?.map(wholeFractionEnd) == editor.caret)
}

@Test func virtualEditorKeepsRootSlotAndIncompleteStateThroughEmptyingAndRefill() throws {
    var editor = try VirtualFormulaEditor()
    try editor.type([
        .squareRoot(radicand: [.slot(role: .radicand, content: [])]),
        .incomplete,
    ])
    let slotPath: [FormulaPathComponent] = [
        .item(0), .radicand, .item(0), .slotContent,
    ]
    try editor.placeCaret(at: FormulaAddress(path: slotPath, location: .sequenceGap(0)))
    try editor.fillSlot(with: [.number("4")])
    #expect(editor.formula.content == [
        .squareRoot(radicand: [.slot(role: .radicand, content: [.number("4")])]),
        .incomplete,
    ])

    let slotStart = try editor.position(at: FormulaAddress(path: slotPath, location: .sequenceGap(0)))
    let slotEnd = try editor.position(at: FormulaAddress(path: slotPath, location: .sequenceGap(1)))
    try editor.select(anchor: slotStart.address, focus: slotEnd.address)
    try editor.deleteSelection()
    #expect(editor.formula.content == [
        .squareRoot(radicand: [.slot(role: .radicand, content: [])]),
        .incomplete,
    ])
    #expect(editor.caret?.address == FormulaAddress(path: slotPath, location: .sequenceGap(0)))
    #expect(editor.lastMapping?.map(slotStart) == editor.caret)
    #expect(editor.lastMapping?.map(slotEnd) == editor.caret)

    try editor.fillSlot(with: [.symbol("x")])
    #expect(editor.formula.content == [
        .squareRoot(radicand: [.slot(role: .radicand, content: [.symbol("x")])]),
        .incomplete,
    ])
}

@Test func virtualEditorNavigatesSuperscriptAndSubscriptBranches() throws {
    var superscriptEditor = try VirtualFormulaEditor(content: [.symbol("x")])
    try superscriptEditor.select(
        anchor: FormulaAddress(location: .sequenceGap(0)),
        focus: FormulaAddress(location: .sequenceGap(1))
    )
    try superscriptEditor.type([.superscript(base: [.symbol("x")], script: [])])
    try superscriptEditor.placeCaret(at: FormulaAddress(
        path: [.item(0), .superscriptContent], location: .sequenceGap(0)
    ))
    try superscriptEditor.type([.number("2")])
    #expect(superscriptEditor.formula.content == [
        .superscript(base: [.symbol("x")], script: [.number("2")]),
    ])

    let baseEnd = try superscriptEditor.position(at: FormulaAddress(
        path: [.item(0), .scriptBase], location: .sequenceGap(1)
    ))
    try superscriptEditor.placeCaret(at: FormulaAddress(
        path: [.item(0), .superscriptContent], location: .sequenceGap(0)
    ))
    #expect(try superscriptEditor.move(.left) == baseEnd)
    #expect(try superscriptEditor.verticalTarget(.up)?.scope == [.item(0), .superscriptContent])

    var subscriptEditor = try VirtualFormulaEditor(content: [.symbol("y")])
    try subscriptEditor.select(
        anchor: FormulaAddress(location: .sequenceGap(0)),
        focus: FormulaAddress(location: .sequenceGap(1))
    )
    try subscriptEditor.type([.subscripted(base: [.symbol("y")], script: [])])
    try subscriptEditor.placeCaret(at: FormulaAddress(
        path: [.item(0), .subscriptContent], location: .sequenceGap(0)
    ))
    try subscriptEditor.type([.symbol("i")])
    #expect(subscriptEditor.formula.content == [
        .subscripted(base: [.symbol("y")], script: [.symbol("i")]),
    ])
    try subscriptEditor.placeCaret(at: FormulaAddress(
        path: [.item(0), .scriptBase], location: .sequenceGap(0)
    ))
    #expect(try subscriptEditor.verticalTarget(.down)?.scope == [.item(0), .subscriptContent])

    // Combined superscript/subscript is absent from FormulaNode: UNSUPPORTED_AS_DESIGNED / UNVERIFIED.
}

@Test func virtualEditorNormalizesAndMapsCrossLayerSelections() throws {
    let fixture: [FormulaNode] = [
        .symbol("a"), .operation("+"),
        .fraction(
            numerator: [
                .squareRoot(radicand: [
                    .superscript(base: [.symbol("x")], script: [.number("2")]),
                ]),
                .operation("+"),
            ],
            denominator: [.symbol("y"), .symbol("z")]
        ),
        .symbol("z"),
    ]

    var siblingToNested = try VirtualFormulaEditor(content: fixture)
    let oldOuterEnd = try siblingToNested.position(at: FormulaAddress(location: .sequenceGap(4)))
    let normalized = try siblingToNested.select(
        anchor: FormulaAddress(location: .sequenceGap(1)),
        focus: FormulaAddress(path: [.item(2), .numerator], location: .sequenceGap(1))
    )
    #expect(normalized.isForward)
    try siblingToNested.type([.symbol("q")])
    #expect(siblingToNested.formula.content == [
        .symbol("a"), .symbol("q"),
        .fraction(numerator: [.operation("+")], denominator: [.symbol("y"), .symbol("z")]),
        .symbol("z"),
    ])
    #expect(siblingToNested.lastMapping?.map(oldOuterEnd)?.address == FormulaAddress(location: .sequenceGap(4)))

    var numeratorToDenominator = try VirtualFormulaEditor(content: fixture)
    let crossAnchor = try numeratorToDenominator.position(at: FormulaAddress(
        path: [.item(2), .numerator], location: .sequenceGap(1)
    ))
    let crossFocus = try numeratorToDenominator.position(at: FormulaAddress(
        path: [.item(2), .denominator], location: .sequenceGap(1)
    ))
    #expect(try numeratorToDenominator.select(
        anchor: crossAnchor.address, focus: crossFocus.address
    ).isForward)
    try numeratorToDenominator.deleteSelection()
    #expect(numeratorToDenominator.formula.content == [
        .symbol("a"), .operation("+"),
        .fraction(
            numerator: [
                .squareRoot(radicand: [
                    .superscript(base: [.symbol("x")], script: [.number("2")]),
                ]),
            ],
            denominator: [.symbol("z")]
        ),
        .symbol("z"),
    ])
    #expect(numeratorToDenominator.lastMapping?.map(crossAnchor) == numeratorToDenominator.caret)
    #expect(numeratorToDenominator.lastMapping?.map(crossFocus) == numeratorToDenominator.caret)

    var nestedToOuter = try VirtualFormulaEditor(content: fixture)
    let removedBranchPosition = try nestedToOuter.position(at: FormulaAddress(
        path: [.item(2), .denominator], location: .sequenceGap(0)
    ))
    let nestedStart = try nestedToOuter.position(at: FormulaAddress(
        path: [.item(2), .numerator], location: .sequenceGap(0)
    ))
    let outerEnd = try nestedToOuter.position(at: FormulaAddress(location: .sequenceGap(4)))
    #expect(try nestedToOuter.select(
        anchor: nestedStart.address, focus: outerEnd.address
    ).isForward)
    try nestedToOuter.type([.symbol("r")])
    #expect(nestedToOuter.formula.content == [
        .symbol("a"), .operation("+"),
        .fraction(numerator: [.symbol("r")], denominator: []),
    ])
    #expect(nestedToOuter.caret?.address == FormulaAddress(
        path: [.item(2), .numerator], location: .sequenceGap(1)
    ))
    #expect(nestedToOuter.lastMapping?.map(nestedStart) == nestedToOuter.caret)
    #expect(nestedToOuter.lastMapping?.map(outerEnd) == nestedToOuter.caret)
    #expect(nestedToOuter.lastMapping?.map(removedBranchPosition) == nil)
}

@Test func virtualEditorRejectsStaleCaretAndUsesOnlyLatestSnapshotForNextEdits() throws {
    var editor = try VirtualFormulaEditor(content: [.symbol("x")])
    try editor.placeCaret(at: FormulaAddress(location: .sequenceGap(1)))
    let oldCaret = try #require(editor.caret)

    try editor.type([.operation("+")])
    let firstAcceptedBasis = editor.formula.basis
    let firstAcceptedCaret = try #require(editor.caret)
    #expect(firstAcceptedCaret.basis == firstAcceptedBasis)
    #expect(editor.lastMapping?.sourceBasis == oldCaret.basis)
    #expect(editor.lastMapping?.targetBasis == firstAcceptedBasis)

    do {
        try editor.type([.number("999")], at: oldCaret)
        Issue.record("Expected the old caret basis to be rejected")
    } catch let error as FormulaError {
        #expect(error == .staleBasis)
    }
    #expect(editor.formula.basis == firstAcceptedBasis)
    #expect(editor.caret == firstAcceptedCaret)
    #expect(editor.formula.content == [.symbol("x"), .operation("+")])

    try editor.type([.number("12")])
    let secondAcceptedBasis = editor.formula.basis
    let secondAcceptedCaret = try #require(editor.caret)
    #expect(secondAcceptedCaret.basis == secondAcceptedBasis)
    #expect(editor.lastMapping?.sourceBasis == firstAcceptedBasis)
    #expect(editor.lastMapping?.targetBasis == secondAcceptedBasis)
    try editor.type([.operation("*"), .number("3")])
    #expect(editor.formula.content == [
        .symbol("x"), .operation("+"), .number("12"), .operation("*"), .number("3"),
    ])
    #expect(editor.caret?.basis == editor.formula.basis)
}

@Test func virtualEditorRecordsNumberBoundaryPolicyWithoutMergingLeaves() throws {
    // POLICY_GAP: adjacent-number lexical policy. These are current Formula structures, not a grammar decision.
    let cases: [(FormulaPositionLocation, FormulaNode, [FormulaNode])] = [
        (.leafOffset(0), .number("4"), [.number("4"), .number("123")]),
        (.leafOffset(0), .symbol("a"), [.symbol("a"), .number("123")]),
        (.leafOffset(0), .operation("+"), [.operation("+"), .number("123")]),
        (.leafOffset(3), .number("4"), [.number("123"), .number("4")]),
        (.leafOffset(3), .symbol("a"), [.number("123"), .symbol("a")]),
        (.leafOffset(3), .operation("+"), [.number("123"), .operation("+")]),
        (.leafOffset(2), .number("9"), [.number("1293")]),
        (.leafOffset(2), .symbol("a"), [.number("12"), .symbol("a"), .number("3")]),
        (.leafOffset(2), .operation("+"), [.number("12"), .operation("+"), .number("3")]),
    ]

    for (location, input, expected) in cases {
        var editor = try VirtualFormulaEditor(content: [.number("123")])
        try editor.placeCaret(at: FormulaAddress(path: [.item(0)], location: location))
        if location == .leafOffset(0) {
            #expect(editor.caret?.address.location == .sequenceGap(0))
        } else if location == .leafOffset(3) {
            #expect(editor.caret?.address.location == .sequenceGap(1))
        }
        try editor.type([input])
        #expect(editor.formula.content == expected)
        #expect(editor.caret?.basis == editor.formula.basis)
    }
}
