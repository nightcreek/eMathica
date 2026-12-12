import Foundation
import Formula
import Testing

@Test func precedingItemUsesTheCaretStructuralSequence() throws {
    let formula = try Formula(content: [
        .fraction(numerator: [.symbol("x")], denominator: []),
        .template(try FormulaTemplate(
            kind: .matrix(rows: 1, columns: 1, determinant: false),
            branches: [.init(.matrixCell(row: 0, column: 0), content: [.number("12")])]
        )),
    ])
    let numeratorCaret = try formula.position(at: FormulaAddress(
        path: [.item(0), .numerator], location: .sequenceGap(1)
    ))
    let numeratorPrevious = try #require(try formula.precedingItem(before: numeratorCaret))
    #expect(numeratorPrevious.node == .symbol("x"))
    #expect(numeratorPrevious.range.anchor.address == FormulaAddress(
        path: [.item(0), .numerator], location: .sequenceGap(0)
    ))
    #expect(numeratorPrevious.range.focus == numeratorCaret)

    let cellCaret = try formula.position(at: FormulaAddress(
        path: [.item(1), .templateBranch(.matrixCell(row: 0, column: 0))],
        location: .sequenceGap(1)
    ))
    let cellPrevious = try #require(try formula.precedingItem(before: cellCaret))
    #expect(cellPrevious.node == .number("12"))
    #expect(cellPrevious.range.anchor.address.path == cellCaret.address.path)
    #expect(cellPrevious.range.focus.address.path == cellCaret.address.path)

    let emptyCellCaret = try formula.position(at: FormulaAddress(
        path: [.item(1), .templateBranch(.matrixCell(row: 0, column: 0))],
        location: .sequenceGap(0)
    ))
    let emptyPrevious = try formula.precedingItem(before: emptyCellCaret)
    #expect(emptyPrevious == nil)
}

@Test func logicalPositionTraversalMatchesNeighborWalkForSupportedStructures() throws {
    let formulas = [
        try Formula(),
        try Formula(content: [.symbol("x"), .operation("+"), .number("123")]),
        try Formula(content: [
            .fraction(
                numerator: [.group(delimiter: .parentheses, content: [.number("12")])],
                denominator: [.squareRoot(radicand: [.slot(role: .radicand, content: [])])]
            ),
            .superscript(base: [.symbol("x")], script: [.number("2")]),
            .subscripted(base: [.symbol("y")], script: [.symbol("i")]),
            .incomplete,
            .sine(argument: [.symbol("a"), .number("12")]),
            .cosine(argument: []),
            .condition(.comparison(.lessThan, lhs: [.symbol("x")], rhs: [])),
            .condition(.allOf([
                .condition(.comparison(.greaterThan, lhs: [.symbol("y")], rhs: [.number("0")])),
                .condition(.isDefined([])),
            ])),
        ]),
    ]

    for formula in formulas {
        let positions = formula.logicalPositions()
        let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
        var neighborWalk = [start]
        var cursor = start
        while let next = try formula.logicalNeighbor(of: cursor, direction: .right) {
            neighborWalk.append(next)
            cursor = next
        }

        #expect(positions == neighborWalk)
        #expect(positions.allSatisfy { $0.basis == formula.basis })
        for position in positions {
            #expect(try formula.position(at: position.address) == position)
        }
    }
}

@Test func keyboardTemplateFamiliesRoundTripAndExposeEditableBranchPositions() throws {
    let kinds: [FormulaTemplateKind] = [
        .application(.tangent), .application(.naturalLog), .logarithmWithBase, .indexedRoot,
        .cubeRoot, .binomial, .matrix(rows: 2, columns: 2, determinant: false),
        .parenthesizedMatrix(rows: 2, columns: 2), .matrix(rows: 2, columns: 2, determinant: true),
        .piecewise(caseCount: 3), .parametric(dimensions: 3), .vector, .overline,
        .setBuilder, .powerSet, .integral(.bounded), .integral(.double),
        .summation(bounded: true), .product(bounded: false), .limit,
        .derivative(order: 0, partial: false), .gradientApplication, .power(.reciprocal),
        .quantifier(.uniqueExistential),
    ]
    let rootTemplate = try FormulaTemplate(kind: .matrix(rows: 2, columns: 2, determinant: false), branches: [
        .init(.matrixCell(row: 0, column: 0), content: [.symbol("x")]),
        .init(.matrixCell(row: 0, column: 1), content: [.template(try FormulaTemplate(kind: .quantifier(.universal)))]),
        .init(.matrixCell(row: 1, column: 0), content: [.number("2")]),
        .init(.matrixCell(row: 1, column: 1), content: [.incomplete]),
    ])
    let templates = try kinds.map { try FormulaTemplate(kind: $0) }
    let formula = try Formula(content: [.template(rootTemplate)] + templates.map(FormulaNode.template))
    let data = try JSONEncoder().encode(formula)
    let restored = try JSONDecoder().decode(Formula.self, from: data)
    #expect(restored.content == formula.content)
    #expect(restored.basis != formula.basis)

    let positions = formula.logicalPositions()
    #expect(!positions.isEmpty)
    #expect(positions.allSatisfy { (try? formula.position(at: $0.address)) == $0 })
    for (current, next) in zip(positions, positions.dropFirst()) {
        #expect(try formula.logicalNeighbor(of: current, direction: .right) == next)
    }
}

@Test func emptyMultiBranchTemplateCanBeDeletedAsOneStructureAndVerticalNavigationVisitsRows() throws {
    let template = try FormulaTemplate(kind: .matrix(rows: 2, columns: 2, determinant: false))
    let formula = try Formula(content: [.template(template)])
    let firstCell = try formula.position(at: FormulaAddress(
        path: [.item(0), .templateBranch(.matrixCell(row: 0, column: 0))], location: .sequenceGap(0)
    ))
    let target = try #require(try formula.verticalTarget(from: firstCell, direction: .down))
    #expect(target.scope == [.item(0), .templateBranch(.matrixCell(row: 1, column: 0))])
    let removal = try #require(try formula.removingEmptyTemplate(at: firstCell))
    #expect(try formula.apply(removal).formula.content.isEmpty)
}

@Test func matrixTemplateCellCanBeEditedWithoutLosingSiblingStructure() throws {
    let formula = try Formula(content: [.template(try FormulaTemplate(kind: .matrix(rows: 2, columns: 2, determinant: false)))])
    let start = try formula.position(at: FormulaAddress(
        path: [.item(0), .templateBranch(.matrixCell(row: 1, column: 0))], location: .sequenceGap(0)
    ))
    let edit = try formula.apply(.insert([.symbol("z")], at: start))
    guard case .template(let matrix) = edit.formula.content[0] else {
        Issue.record("Editing a matrix cell must preserve the matrix node")
        return
    }
    #expect(matrix.content(for: .matrixCell(row: 1, column: 0)) == [.symbol("z")])
    #expect(matrix.content(for: .matrixCell(row: 0, column: 0)) == [.incomplete])
    #expect(try edit.formula.position(at: edit.caret.address) == edit.caret)
}

@Test func wrapMovesSelectedSequenceNodesIntoFormulaWrapperWithoutChangingNestedNodes() throws {
    let selected = [
        FormulaNode.symbol("a"),
        .typedOperation(.add),
        .fraction(numerator: [.symbol("x")], denominator: [.number("2")]),
    ]
    let formula = try Formula(content: selected + [.symbol("z")])
    let start = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
    let end = try formula.position(at: FormulaAddress(location: .sequenceGap(3)))

    let result = try formula.apply(.wrap(
        FormulaSelection(anchor: start, focus: end),
        using: .group(.parentheses)
    ))

    #expect(result.formula.content == [
        .group(delimiter: .parentheses, content: selected),
        .symbol("z"),
    ])
    #expect(result.mapping.sourceBasis == formula.basis)
    #expect(result.mapping.targetBasis == result.formula.basis)
    #expect(result.caret.address == FormulaAddress(location: .sequenceGap(1)))
}

@Test func wrapSupportsPartialNumberSelectionAndPreservesUnselectedPrefixAndSuffix() throws {
    let formula = try Formula(content: [.symbol("a"), .number("1234"), .symbol("z")])
    let start = try formula.position(at: FormulaAddress(path: [.item(1)], location: .leafOffset(1)))
    let end = try formula.position(at: FormulaAddress(path: [.item(1)], location: .leafOffset(3)))

    let result = try formula.apply(.wrap(
        FormulaSelection(anchor: start, focus: end),
        using: .fraction
    ))

    #expect(result.formula.content == [
        .symbol("a"), .number("1"), .fraction(numerator: [.number("23")], denominator: []),
        .number("4"), .symbol("z"),
    ])
}

@Test func wrapSupportsNestedSameSequenceSelectionAndTemplateBranchTargets() throws {
    let formula = try Formula(content: [
        .group(delimiter: .brackets, content: [.symbol("u"), .symbol("v")]),
        .symbol("z"),
    ])
    let start = try formula.position(at: FormulaAddress(
        path: [.item(0), .groupContent], location: .sequenceGap(0)
    ))
    let end = try formula.position(at: FormulaAddress(
        path: [.item(0), .groupContent], location: .sequenceGap(2)
    ))
    let result = try formula.apply(.wrap(
        FormulaSelection(anchor: start, focus: end),
        using: .template(kind: .integral(.bounded), branch: .body)
    ))

    guard case .group(.brackets, let content) = result.formula.content[0],
          case .template(let integral) = content.first else {
        Issue.record("A nested selection should be preserved in the selected wrapper branch")
        return
    }
    #expect(integral.content(for: .body) == [.symbol("u"), .symbol("v")])
    #expect(integral.content(for: .lowerBound) == [.incomplete])
    #expect(integral.content(for: .upperBound) == [.incomplete])
    #expect(result.formula.content[1] == .symbol("z"))
}

@Test func wrapRejectsEmptyAndCrossBranchSelectionsAtomically() throws {
    let formula = try Formula(content: [
        .fraction(numerator: [.symbol("a")], denominator: [.symbol("b")]),
    ])
    let same = try formula.position(at: FormulaAddress(path: [.item(0), .numerator], location: .sequenceGap(0)))
    #expect(throws: FormulaError.self) {
        try formula.apply(.wrap(FormulaSelection(anchor: same, focus: same), using: .squareRoot))
    }

    let numeratorEnd = try formula.position(at: FormulaAddress(path: [.item(0), .numerator], location: .sequenceGap(1)))
    let denominatorEnd = try formula.position(at: FormulaAddress(path: [.item(0), .denominator], location: .sequenceGap(1)))
    #expect(throws: FormulaError.self) {
        try formula.apply(.wrap(
            FormulaSelection(anchor: same, focus: denominatorEnd),
            using: .group(.parentheses)
        ))
    }
    #expect(try formula.position(at: numeratorEnd.address) == numeratorEnd)
    #expect(formula.content == [.fraction(numerator: [.symbol("a")], denominator: [.symbol("b")])])
}

@Test func insertingAtEitherSideOfEmptyTemplateBranchReplacesItsPlaceholder() throws {
    let formula = try Formula(content: [
        .template(try FormulaTemplate(kind: .piecewise(caseCount: 2)))
    ])
    let conditionPath: [FormulaPathComponent] = [
        .item(0), .templateBranch(.caseCondition(0))
    ]
    let afterPlaceholder = try formula.position(at: FormulaAddress(
        path: conditionPath, location: .sequenceGap(1)
    ))

    let edit = try formula.apply(.insert([.symbol("x")], at: afterPlaceholder))
    guard case .template(let cases) = edit.formula.content[0] else {
        Issue.record("Filling a cases branch must preserve its template")
        return
    }
    #expect(cases.content(for: .caseCondition(0)) == [.symbol("x")])
    #expect(cases.content(for: .caseValue(0)) == [.incomplete])
    #expect(try edit.formula.position(at: edit.caret.address) == edit.caret)
}

@Test func everyKeyboardTemplateBranchCanBeFilledIndependently() throws {
    let kinds: [FormulaTemplateKind] = [
        .application(.tangent), .application(.minimum), .logarithmWithBase, .indexedRoot, .cubeRoot,
        .binomial, .matrix(rows: 2, columns: 2, determinant: false), .parenthesizedMatrix(rows: 2, columns: 2),
        .matrix(rows: 2, columns: 2, determinant: true), .piecewise(caseCount: 3),
        .quantifier(.universal), .parametric(dimensions: 3), .vector, .overline, .setBuilder, .powerSet,
        .integral(.bounded), .integral(.double), .summation(bounded: true), .product(bounded: false), .limit,
        .derivative(order: 2, partial: true), .gradientApplication, .power(.general),
    ]

    for kind in kinds {
        var formula = try Formula(content: [.template(try FormulaTemplate(kind: kind))])
        var expected: [FormulaTemplateBranch: [FormulaNode]] = Dictionary(
            uniqueKeysWithValues: kind.branchOrder.map { ($0, [.incomplete]) }
        )

        for branch in kind.branchOrder {
            let position = try formula.position(at: FormulaAddress(
                path: [.item(0), .templateBranch(branch)], location: .sequenceGap(0)
            ))
            let edit = try formula.apply(.insert([.symbol("q")], at: position))
            formula = edit.formula
            expected[branch] = [.symbol("q")]

            guard case .template(let template)? = formula.content.first else {
                Issue.record("Editing \(kind) branch \(branch) must preserve its Formula template")
                continue
            }
            for (expectedBranch, expectedContent) in expected {
                #expect(template.content(for: expectedBranch) == expectedContent)
            }
        }
    }
}

@Test func logicalPositionTraversalUsesCurrentBasisAndOldPositionsRemainStale() throws {
    let formula = try Formula(content: [.symbol("x"), .number("123")])
    let oldPosition = try #require(formula.logicalPositions().first)
    let edit = try formula.apply(.insert([.operation("+")], at: oldPosition))
    let newPositions = edit.formula.logicalPositions()

    #expect(!newPositions.isEmpty)
    #expect(newPositions.allSatisfy { $0.basis == edit.formula.basis })
    #expect(newPositions.allSatisfy { (try? edit.formula.position(at: $0.address)) == $0 })
    #expect(edit.formula.basis != formula.basis)

    var rejectedAsStale = false
    do {
        _ = try edit.formula.logicalNeighbor(of: oldPosition, direction: .right)
    } catch FormulaError.staleBasis {
        rejectedAsStale = true
    }
    #expect(rejectedAsStale)
}

@Test func nestedEmptySlotSurvivesAndCanBeFilled() throws {
    let formula = try Formula(content: [
        .fraction(
            numerator: [.symbol("x")],
            denominator: [
                .squareRoot(radicand: [
                    .slot(role: .radicand, content: []),
                ]),
            ]
        ),
        .incomplete,
    ])
    let slotGap = try formula.position(at: FormulaAddress(
        path: [.item(0), .denominator, .item(0), .radicand, .item(0), .slotContent],
        location: .sequenceGap(0)
    ))

    let result = try formula.apply(.fillSlot(at: slotGap, with: [.number("4")]))

    #expect(result.formula.content == [
        .fraction(
            numerator: [.symbol("x")],
            denominator: [
                .squareRoot(radicand: [
                    .slot(role: .radicand, content: [.number("4")]),
                ]),
            ]
        ),
        .incomplete,
    ])
    #expect(result.caret.address == FormulaAddress(
        path: [.item(0), .denominator, .item(0), .radicand, .item(0), .slotContent],
        location: .sequenceGap(1)
    ))
}

@Test func numericLeafSupportsMiddleInsertionAndOffsetMapping() throws {
    let formula = try Formula(content: [
        .symbol("x"), .operation("+"), .number("123"),
    ])
    let insertionPoint = try formula.position(at: FormulaAddress(
        path: [.item(2)],
        location: .leafOffset(1)
    ))
    let oldSuffixPosition = try formula.position(at: FormulaAddress(
        path: [.item(2)],
        location: .leafOffset(2)
    ))

    let result = try formula.apply(.insert([.number("9")], at: insertionPoint))

    #expect(result.formula.content == [
        .symbol("x"), .operation("+"), .number("1923"),
    ])
    #expect(result.caret.address == FormulaAddress(path: [.item(2)], location: .leafOffset(2)))
    #expect(result.mapping.map(oldSuffixPosition)?.address == FormulaAddress(
        path: [.item(2)],
        location: .leafOffset(3)
    ))

    let digitRange = FormulaSelection(
        anchor: try result.formula.position(at: FormulaAddress(path: [.item(2)], location: .leafOffset(2))),
        focus: try result.formula.position(at: FormulaAddress(path: [.item(2)], location: .leafOffset(3)))
    )
    let deletion = try result.formula.apply(.delete(digitRange))
    #expect(deletion.formula.content == [.symbol("x"), .operation("+"), .number("193")])
}

@Test func numberEdgesUseSequenceGapsForTypingAndHorizontalNavigation() throws {
    // A hit-test may identify the raw leaf edge; Formula turns it into the same stop as the sequence gap.
    let formula = try Formula(content: [.number("123")])
    let before = try formula.position(at: FormulaAddress(path: [.item(0)], location: .leafOffset(0)))
    let beforeGap = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
    let after = try formula.position(at: FormulaAddress(path: [.item(0)], location: .leafOffset(3)))
    let afterGap = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
    let firstInterior = try formula.position(at: FormulaAddress(path: [.item(0)], location: .leafOffset(1)))
    let lastInterior = try formula.position(at: FormulaAddress(path: [.item(0)], location: .leafOffset(2)))

    #expect(before == beforeGap)
    #expect(after == afterGap)
    #expect(before.address.location == .sequenceGap(0))
    #expect(after.address.location == .sequenceGap(1))

    let leadingDigit = try formula.apply(.insert([.number("9")], at: before))
    #expect(leadingDigit.formula.content == [.number("9"), .number("123")])
    #expect(leadingDigit.caret.address == FormulaAddress(location: .sequenceGap(1)))

    let trailingDigit = try formula.apply(.insert([.number("9")], at: after))
    #expect(trailingDigit.formula.content == [.number("123"), .number("9")])
    #expect(trailingDigit.caret.address == FormulaAddress(location: .sequenceGap(2)))

    let leadingOperator = try formula.apply(.insert([.operation("+")], at: beforeGap))
    #expect(leadingOperator.formula.content == [.operation("+"), .number("123")])
    let trailingSymbol = try formula.apply(.insert([.symbol("x")], at: afterGap))
    #expect(trailingSymbol.formula.content == [.number("123"), .symbol("x")])

    #expect(try formula.logicalNeighbor(of: beforeGap, direction: .right) == firstInterior)
    #expect(try formula.logicalNeighbor(of: firstInterior, direction: .left) == beforeGap)
    #expect(try formula.logicalNeighbor(of: lastInterior, direction: .right) == afterGap)
    #expect(try formula.logicalNeighbor(of: afterGap, direction: .left) == lastInterior)
}

@Test func verticalNumberTargetsContainOnlyCanonicalCaretStops() throws {
    let formula = try Formula(content: [
        .fraction(numerator: [.symbol("x")], denominator: [.number("123")]),
    ])
    let numeratorStart = try formula.position(at: FormulaAddress(
        path: [.item(0), .numerator],
        location: .sequenceGap(0)
    ))

    let candidateTarget = try formula.verticalTarget(from: numeratorStart, direction: .down)
    let target = try #require(candidateTarget)
    let expected: Set<FormulaAddress> = [
        FormulaAddress(path: [.item(0), .denominator], location: .sequenceGap(0)),
        FormulaAddress(path: [.item(0), .denominator, .item(0)], location: .leafOffset(1)),
        FormulaAddress(path: [.item(0), .denominator, .item(0)], location: .leafOffset(2)),
        FormulaAddress(path: [.item(0), .denominator], location: .sequenceGap(1)),
    ]
    #expect(Set(target.positions.map(\.address)) == expected)
    #expect(target.positions.count == Set(target.positions.map(\.address)).count)
    #expect(target.positions.allSatisfy { position in
        guard case .leafOffset(let offset) = position.address.location else { return true }
        return offset > 0 && offset < 3
    })
}

@Test func gapToNumberInteriorSelectionAndEditMappingStayCanonical() throws {
    let formula = try Formula(content: [.number("123"), .operation("+")])
    let beforeNumber = try formula.position(at: FormulaAddress(location: .sequenceGap(0)))
    let numberInterior = try formula.position(at: FormulaAddress(
        path: [.item(0)],
        location: .leafOffset(2)
    ))
    let afterNumber = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
    let selection = FormulaSelection(anchor: beforeNumber, focus: numberInterior)

    let normalized = try formula.normalize(selection)
    #expect(normalized.lower == beforeNumber)
    #expect(normalized.upper == numberInterior)
    #expect(normalized.isForward)

    let result = try formula.apply(.delete(selection))
    #expect(result.formula.content == [.number("3"), .operation("+")])
    #expect(result.mapping.map(beforeNumber) == result.caret)
    #expect(result.mapping.map(numberInterior) == result.caret)
    #expect(result.mapping.map(afterNumber)?.address == FormulaAddress(location: .sequenceGap(1)))
    #expect(result.caret.address.location == .sequenceGap(0))

    let insertionPoint = try formula.position(at: FormulaAddress(
        path: [.item(0)],
        location: .leafOffset(1)
    ))
    let inserted = try formula.apply(.insert([.number("9")], at: insertionPoint))
    let sourceStops = try [
        beforeNumber,
        numberInterior,
        afterNumber,
        formula.position(at: FormulaAddress(location: .sequenceGap(2))),
    ]
    let mappedPositions = sourceStops.compactMap(inserted.mapping.map)
    for mappedPosition in mappedPositions {
        let canonical = try inserted.formula.position(at: mappedPosition.address)
        #expect(canonical.address == mappedPosition.address)
    }
    #expect(inserted.caret.address.location != .leafOffset(0))
    #expect(inserted.caret.address.location != .leafOffset(4))
}

@Test func backspaceCanRemoveAnEmptyComparisonTemplateFromEitherBranch() throws {
    let formula = try Formula(content: [
        .condition(.comparison(.equal, lhs: [], rhs: [])),
    ])
    let leftBranch = try formula.position(at: FormulaAddress(
        path: [.item(0), .conditionLeft], location: .sequenceGap(0)
    ))
    let rightBranch = try formula.position(at: FormulaAddress(
        path: [.item(0), .conditionRight], location: .sequenceGap(0)
    ))

    for caret in [leftBranch, rightBranch] {
        guard let edit = try formula.removingEmptyTemplate(at: caret) else {
            Issue.record("Backspace inside an empty equality template should remove it")
            continue
        }
        #expect(try formula.apply(edit).formula.content.isEmpty)
    }

    let incomplete = try Formula(content: [
        .condition(.comparison(.equal, lhs: [.symbol("x")], rhs: [])),
    ])
    let incompleteRightBranch = try incomplete.position(at: FormulaAddress(
        path: [.item(0), .conditionRight], location: .sequenceGap(0)
    ))
    let removeEquality = try #require(try incomplete.removingEmptyTemplate(at: incompleteRightBranch))
    #expect(try incomplete.apply(removeEquality).formula.content == [.symbol("x")])

    let complete = try Formula(content: [
        .condition(.comparison(.equal, lhs: [.symbol("x")], rhs: [.number("1")])),
    ])
    let completeRightBranch = try complete.position(at: FormulaAddress(
        path: [.item(0), .conditionRight], location: .sequenceGap(0)
    ))
    #expect(try complete.removingEmptyTemplate(at: completeRightBranch) == nil)
}

@Test func staleBasisIsRejectedBeforeProducingAnEditResult() throws {
    let original = try Formula(content: [.symbol("x")])
    let oldPosition = try original.position(at: FormulaAddress(location: .sequenceGap(1)))
    let newer = try original.apply(.insert([.operation("+")], at: oldPosition)).formula

    do {
        _ = try newer.apply(.insert([.symbol("y")], at: oldPosition))
        Issue.record("Expected an old-basis position to be rejected")
    } catch let error as FormulaError {
        #expect(error == .staleBasis)
    }
    #expect(newer.content == [.symbol("x"), .operation("+")])
}

@Test func emptyDeletePreservesFormulaSnapshotBasis() throws {
    let formula = try Formula(content: [.symbol("x")])
    let caret = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))

    let result = try formula.apply(.delete(FormulaSelection(anchor: caret, focus: caret)))

    #expect(result.formula.basis == formula.basis)
    #expect(result.mapping.sourceBasis == result.mapping.targetBasis)
    #expect(result.caret == caret)
}

@Test func invalidTypedPathIsRejected() throws {
    let formula = try Formula(content: [.symbol("x")])
    do {
        _ = try formula.position(at: FormulaAddress(
            path: [.item(8)],
            location: .sequenceGap(0)
        ))
        Issue.record("Expected an out-of-bounds path to be rejected")
    } catch let error as FormulaError {
        #expect(error == .invalidPosition("Address does not identify a caret stop in this Formula"))
    }
}

@Test func sameLevelAndCrossBranchSelectionsNormalizeAndPreserveTemplates() throws {
    let formula = try Formula(content: [
        .symbol("a"), .operation("+"),
        .fraction(
            numerator: [.symbol("x"), .operation("+")],
            denominator: [.symbol("y"), .number("12")]
        ),
        .symbol("z"),
    ])
    let sameLevel = FormulaSelection(
        anchor: try formula.position(at: FormulaAddress(location: .sequenceGap(0))),
        focus: try formula.position(at: FormulaAddress(location: .sequenceGap(2)))
    )
    let sameLevelResult = try formula.apply(.delete(sameLevel))
    #expect(sameLevelResult.formula.content == [
        .fraction(
            numerator: [.symbol("x"), .operation("+")],
            denominator: [.symbol("y"), .number("12")]
        ),
        .symbol("z"),
    ])

    let crossBranch = FormulaSelection(
        anchor: try sameLevelResult.formula.position(at: FormulaAddress(
            path: [.item(0), .numerator],
            location: .sequenceGap(1)
        )),
        focus: try sameLevelResult.formula.position(at: FormulaAddress(
            path: [.item(0), .denominator],
            location: .sequenceGap(1)
        ))
    )
    let normalized = try sameLevelResult.formula.normalize(crossBranch)
    #expect(normalized.isForward)

    let crossResult = try sameLevelResult.formula.apply(.delete(crossBranch))
    #expect(crossResult.formula.content == [
        .fraction(numerator: [.symbol("x")], denominator: [.number("12")]),
        .symbol("z"),
    ])
    #expect(crossResult.mapping.map(crossBranch.anchor) == crossResult.caret)
    #expect(crossResult.mapping.map(crossBranch.focus) == crossResult.caret)

    let crossReplacement = try sameLevelResult.formula.apply(.replace(crossBranch, with: [.symbol("w")]))
    #expect(crossReplacement.formula.content == [
        .fraction(numerator: [.symbol("x"), .symbol("w")], denominator: [.number("12")]),
        .symbol("z"),
    ])
}

@Test func nestedEditingPreservesGroupFractionRootAndScriptStructure() throws {
    let formula = try Formula(content: [
        .group(delimiter: .parentheses, content: [
            .superscript(
                base: [.symbol("x")],
                script: [
                    .fraction(
                        numerator: [.squareRoot(radicand: [.symbol("a"), .symbol("b")])],
                        denominator: [.symbol("c")]
                    ),
                ]
            ),
        ]),
        .subscripted(base: [.symbol("y")], script: [.number("12")]),
    ])
    let selection = FormulaSelection(
        anchor: try formula.position(at: FormulaAddress(
            path: [.item(0), .groupContent, .item(0), .superscriptContent, .item(0), .numerator, .item(0), .radicand],
            location: .sequenceGap(0)
        )),
        focus: try formula.position(at: FormulaAddress(
            path: [.item(0), .groupContent, .item(0), .superscriptContent, .item(0), .numerator, .item(0), .radicand],
            location: .sequenceGap(1)
        ))
    )

    let result = try formula.apply(.replace(selection, with: [.symbol("q")]))

    #expect(result.formula.content == [
        .group(delimiter: .parentheses, content: [
            .superscript(
                base: [.symbol("x")],
                script: [
                    .fraction(
                        numerator: [.squareRoot(radicand: [.symbol("q"), .symbol("b")])],
                        denominator: [.symbol("c")]
                    ),
                ]
            ),
        ]),
        .subscripted(base: [.symbol("y")], script: [.number("12")]),
    ])

    let subscriptSelection = FormulaSelection(
        anchor: try formula.position(at: FormulaAddress(
            path: [.item(1), .subscriptContent, .item(0)],
            location: .leafOffset(1)
        )),
        focus: try formula.position(at: FormulaAddress(
            path: [.item(1), .subscriptContent, .item(0)],
            location: .leafOffset(2)
        ))
    )
    let subscriptResult = try formula.apply(.replace(subscriptSelection, with: [.number("3")]))
    #expect(subscriptResult.formula.content == [
        .group(delimiter: .parentheses, content: [
            .superscript(
                base: [.symbol("x")],
                script: [
                    .fraction(
                        numerator: [.squareRoot(radicand: [.symbol("a"), .symbol("b")])],
                        denominator: [.symbol("c")]
                    ),
                ]
            ),
        ]),
        .subscripted(base: [.symbol("y")], script: [.number("13")]),
    ])
}

@Test func editMappingRebasesSurvivingNestedPathsAfterSiblingRemoval() throws {
    let formula = try Formula(content: [
        .symbol("p"),
        .fraction(numerator: [.symbol("x"), .symbol("y")], denominator: [.symbol("z")]),
    ])
    let selection = FormulaSelection(
        anchor: try formula.position(at: FormulaAddress(location: .sequenceGap(0))),
        focus: try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
    )
    let oldNestedPosition = try formula.position(at: FormulaAddress(
        path: [.item(1), .numerator],
        location: .sequenceGap(1)
    ))

    let result = try formula.apply(.delete(selection))

    #expect(result.formula.content == [
        .fraction(numerator: [.symbol("x"), .symbol("y")], denominator: [.symbol("z")]),
    ])
    #expect(result.mapping.map(oldNestedPosition)?.address == FormulaAddress(
        path: [.item(0), .numerator],
        location: .sequenceGap(1)
    ))
}

@Test func deletingWholeStructureContractsParentAndInvalidatesInteriorPositions() throws {
    let formula = try Formula(content: [
        .symbol("a"),
        .fraction(numerator: [.squareRoot(radicand: [.symbol("x")])], denominator: [.symbol("y")]),
        .symbol("b"),
    ])
    let selection = FormulaSelection(
        anchor: try formula.position(at: FormulaAddress(location: .sequenceGap(1))),
        focus: try formula.position(at: FormulaAddress(location: .sequenceGap(2)))
    )
    let interior = try formula.position(at: FormulaAddress(
        path: [.item(1), .numerator, .item(0), .radicand],
        location: .sequenceGap(0)
    ))

    let result = try formula.apply(.delete(selection))

    #expect(result.formula.content == [.symbol("a"), .symbol("b")])
    #expect(result.caret.address == FormulaAddress(location: .sequenceGap(1)))
    #expect(result.mapping.map(selection.anchor) == result.caret)
    #expect(result.mapping.map(selection.focus) == result.caret)
    #expect(result.mapping.map(interior) == nil)
}

@Test func unsupportedEditIsAtomicAndDoesNotCreateANewBasis() throws {
    let formula = try Formula(content: [
        .slot(role: .generic, content: [.symbol("already filled")]),
    ])
    let position = try formula.position(at: FormulaAddress(
        path: [.item(0), .slotContent],
        location: .sequenceGap(0)
    ))
    let originalBasis = formula.basis

    do {
        _ = try formula.apply(.fillSlot(at: position, with: [.symbol("replacement")]))
        Issue.record("Expected a non-empty slot fill to be unsupported")
    } catch let error as FormulaError {
        #expect(error == .unsupported("fillSlot only fills an empty slot"))
    }
    #expect(formula.content == [.slot(role: .generic, content: [.symbol("already filled")])])
    #expect(formula.basis == originalBasis)
}

@Test func logicalNavigationAndStructuralVerticalTargetsStayInFormula() throws {
    let formula = try Formula(content: [
        .fraction(numerator: [.symbol("a")], denominator: [.symbol("b")]),
        .superscript(base: [.symbol("x")], script: [.number("2")]),
        .subscripted(base: [.symbol("y")], script: [.number("3")]),
    ])
    let numeratorPosition = try formula.position(at: FormulaAddress(
        path: [.item(0), .numerator],
        location: .sequenceGap(0)
    ))
    let next = try formula.logicalNeighbor(of: numeratorPosition, direction: .right)
    #expect(next?.address == FormulaAddress(
        path: [.item(0), .numerator],
        location: .sequenceGap(1)
    ))

    let scriptBasePosition = try formula.position(at: FormulaAddress(
        path: [.item(1), .scriptBase],
        location: .sequenceGap(0)
    ))
    let vertical = try formula.verticalTarget(from: scriptBasePosition, direction: .up)
    #expect(vertical?.scope == [.item(1), .superscriptContent])
    #expect(vertical?.positions.contains(where: {
        $0.address == FormulaAddress(path: [.item(1), .superscriptContent], location: .sequenceGap(0))
    }) == true)

    let subscriptBasePosition = try formula.position(at: FormulaAddress(
        path: [.item(2), .scriptBase],
        location: .sequenceGap(0)
    ))
    let downward = try formula.verticalTarget(from: subscriptBasePosition, direction: .down)
    #expect(downward?.scope == [.item(2), .subscriptContent])

    let numberStart = try formula.position(at: FormulaAddress(
        path: [.item(1), .superscriptContent, .item(0)],
        location: .leafOffset(0)
    ))
    #expect(try formula.logicalNeighbor(of: numberStart, direction: .right)?.address == FormulaAddress(
        path: [.item(1), .superscriptContent],
        location: .sequenceGap(1)
    ))
}

@Test func sineAndCosineBranchesPreserveWrappersAndMapSurvivingPositions() throws {
    let formula = try Formula(content: [
        .sine(argument: [.symbol("a"), .symbol("b")]),
        .cosine(argument: [.symbol("c"), .symbol("d")]),
        .symbol("z"),
    ])
    func position(_ formula: Formula, _ path: [FormulaPathComponent], _ gap: Int) throws -> FormulaPosition {
        try formula.position(at: FormulaAddress(path: path, location: .sequenceGap(gap)))
    }

    let sineEnd = try position(formula, [.item(0), .sineArgument], 2)
    let cosineBeforeC = try position(formula, [.item(1), .cosineArgument], 0)
    let cosineAfterC = try position(formula, [.item(1), .cosineArgument], 1)
    let cosineAfterD = try position(formula, [.item(1), .cosineArgument], 2)
    let crossBranch = FormulaSelection(anchor: sineEnd, focus: cosineAfterC)
    let edited = try formula.apply(.delete(crossBranch))

    #expect(edited.formula.content == [
        .sine(argument: [.symbol("a"), .symbol("b")]),
        .cosine(argument: [.symbol("d")]),
        .symbol("z"),
    ])
    #expect(edited.mapping.map(sineEnd) == edited.caret)
    #expect(edited.mapping.map(cosineAfterC) == edited.caret)
    #expect(edited.mapping.map(cosineBeforeC) == nil)
    #expect(edited.mapping.map(cosineAfterD)?.address == FormulaAddress(
        path: [.item(1), .cosineArgument], location: .sequenceGap(1)
    ))
    #expect(throws: FormulaError.staleBasis) {
        _ = try edited.formula.apply(.delete(FormulaSelection(
            anchor: cosineAfterD, focus: cosineAfterD
        )))
    }
    let nextEdit = try edited.formula.apply(.insert([.symbol("e")], at: edited.caret))
    #expect(nextEdit.mapping.map(cosineAfterD) == nil)

    let cosineRange = FormulaSelection(
        anchor: try position(formula, [.item(1), .cosineArgument], 0),
        focus: cosineAfterC
    )
    let replacedCosine = try formula.apply(.replace(cosineRange, with: [.symbol("q")]))
    #expect(replacedCosine.formula.content[1] == .cosine(argument: [.symbol("q"), .symbol("d")]))
    #expect(replacedCosine.mapping.map(cosineAfterD)?.address == FormulaAddress(
        path: [.item(1), .cosineArgument], location: .sequenceGap(2)
    ))

    let sineRange = FormulaSelection(
        anchor: try position(formula, [.item(0), .sineArgument], 0),
        focus: try position(formula, [.item(0), .sineArgument], 1)
    )
    let replacedSine = try formula.apply(.replace(sineRange, with: [.symbol("q")]))
    #expect(replacedSine.formula.content[0] == .sine(argument: [.symbol("q"), .symbol("b")]))

    let deleteSineArgument = try formula.apply(.delete(FormulaSelection(
        anchor: try position(formula, [.item(0), .sineArgument], 0),
        focus: sineEnd
    )))
    #expect(deleteSineArgument.formula.content[0] == .sine(argument: []))
    #expect(deleteSineArgument.formula.content[1] == .cosine(argument: [.symbol("c"), .symbol("d")]))
    #expect(deleteSineArgument.mapping.map(sineEnd) == deleteSineArgument.caret)

    let wholeSine = FormulaSelection(
        anchor: try formula.position(at: FormulaAddress(location: .sequenceGap(0))),
        focus: try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
    )
    let removedSine = try formula.apply(.delete(wholeSine))
    #expect(removedSine.formula.content == [
        .cosine(argument: [.symbol("c"), .symbol("d")]), .symbol("z"),
    ])
    #expect(removedSine.mapping.map(try position(formula, [.item(0), .sineArgument], 1)) == nil)
    #expect(removedSine.mapping.map(cosineAfterD)?.address == FormulaAddress(
        path: [.item(0), .cosineArgument], location: .sequenceGap(2)
    ))

    let emptyBranches = try Formula(content: [
        .sine(argument: []), .cosine(argument: []), .incomplete,
    ])
    for path in [[FormulaPathComponent.item(0), .sineArgument], [.item(1), .cosineArgument]] {
        let emptyStop = try position(emptyBranches, path, 0)
        let noOp = try emptyBranches.apply(.delete(FormulaSelection(anchor: emptyStop, focus: emptyStop)))
        #expect(noOp.formula.content == emptyBranches.content)
        #expect(noOp.formula.basis == emptyBranches.basis)
    }
    #expect(emptyBranches.content.last == .incomplete)
    #expect(emptyBranches.logicalPositions().allSatisfy {
        (try? emptyBranches.position(at: $0.address)) == $0
    })
}

@Test func comparisonBranchesSupportCrossSelectionWrapperDeletionAndMapping() throws {
    let formula = try Formula(content: [
        .condition(.comparison(
            .equal,
            lhs: [.symbol("x"), .symbol("y")],
            rhs: [.number("1"), .number("2")]
        )),
        .symbol("tail"),
    ])
    func position(_ path: [FormulaPathComponent], _ gap: Int) throws -> FormulaPosition {
        try formula.position(at: FormulaAddress(path: path, location: .sequenceGap(gap)))
    }

    let lhsStart = try position([.item(0), .conditionLeft], 0)
    let lhsAfterX = try position([.item(0), .conditionLeft], 1)
    let lhsAfterY = try position([.item(0), .conditionLeft], 2)
    let rhsStart = try position([.item(0), .conditionRight], 0)
    let rhsAfterOne = try position([.item(0), .conditionRight], 1)
    let rhsEnd = try position([.item(0), .conditionRight], 2)
    let crossBranch = FormulaSelection(anchor: lhsAfterX, focus: rhsAfterOne)
    let edited = try formula.apply(.delete(crossBranch))

    #expect(edited.formula.content == [
        .condition(.comparison(.equal, lhs: [.symbol("x")], rhs: [.number("2")])),
        .symbol("tail"),
    ])
    #expect(edited.mapping.map(lhsStart)?.address == FormulaAddress(
        path: [.item(0), .conditionLeft], location: .sequenceGap(0)
    ))
    #expect(edited.mapping.map(lhsAfterX) == edited.caret)
    #expect(edited.mapping.map(rhsAfterOne) == edited.caret)
    #expect(edited.mapping.map(lhsAfterY) == nil)
    #expect(edited.mapping.map(rhsStart) == nil)
    #expect(edited.mapping.map(rhsEnd)?.address == FormulaAddress(
        path: [.item(0), .conditionRight], location: .sequenceGap(1)
    ))

    let emptyLeftSelection = FormulaSelection(
        anchor: try position([.item(0), .conditionLeft], 0),
        focus: try position([.item(0), .conditionLeft], 1)
    )
    let emptyLeft = try formula.apply(.delete(emptyLeftSelection))
    #expect(emptyLeft.formula.content[0] == .condition(.comparison(
        .equal, lhs: [.symbol("y")], rhs: [.number("1"), .number("2")]
    )))
    let rightStartAfterLeftEdit = try emptyLeft.formula.position(at: FormulaAddress(
        path: [.item(0), .conditionRight], location: .sequenceGap(0)
    ))
    #expect(emptyLeft.mapping.map(rhsStart)?.address == rightStartAfterLeftEdit.address)

    let clearLeft = try formula.apply(.delete(FormulaSelection(anchor: lhsStart, focus: lhsAfterY)))
    #expect(clearLeft.formula.content[0] == .condition(.comparison(
        .equal, lhs: [], rhs: [.number("1"), .number("2")]
    )))
    #expect(clearLeft.formula.content[1] == .symbol("tail"))
    #expect(clearLeft.mapping.map(rhsEnd)?.address == FormulaAddress(
        path: [.item(0), .conditionRight], location: .sequenceGap(2)
    ))

    let wholeComparison = FormulaSelection(
        anchor: try formula.position(at: FormulaAddress(location: .sequenceGap(0))),
        focus: try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
    )
    let removed = try formula.apply(.delete(wholeComparison))
    #expect(removed.formula.content == [.symbol("tail")])
    #expect(removed.mapping.map(lhsStart) == nil)
    #expect(removed.mapping.map(rhsEnd) == nil)
    #expect(removed.mapping.map(try formula.position(at: FormulaAddress(location: .sequenceGap(2))))?.address ==
        FormulaAddress(location: .sequenceGap(1)))

    let emptyComparison = try Formula(content: [
        .condition(.comparison(.equal, lhs: [], rhs: [])),
    ])
    let emptyLeftPosition = try emptyComparison.position(at: FormulaAddress(
        path: [.item(0), .conditionLeft], location: .sequenceGap(0)
    ))
    #expect(try emptyComparison.position(at: emptyLeftPosition.address) == emptyLeftPosition)
}

@Test func allOfAndIsDefinedBranchesPreserveWrappersAndMapSiblingPaths() throws {
    let allOf = try Formula(content: [
        .condition(.allOf([
            .condition(.comparison(.greaterThan, lhs: [.symbol("x")], rhs: [.number("0")])),
            .condition(.isDefined([.symbol("y"), .symbol("w")])),
        ])),
        .symbol("tail"),
    ])
    let firstChild = try allOf.position(at: FormulaAddress(
        path: [.item(0), .conditionItems], location: .sequenceGap(0)
    ))
    let afterFirstChild = try allOf.position(at: FormulaAddress(
        path: [.item(0), .conditionItems], location: .sequenceGap(1)
    ))
    let secondChildExpression = try allOf.position(at: FormulaAddress(
        path: [.item(0), .conditionItems, .item(1), .conditionExpression],
        location: .sequenceGap(1)
    ))
    let firstChildExpression = try allOf.position(at: FormulaAddress(
        path: [.item(0), .conditionItems, .item(0), .conditionLeft],
        location: .sequenceGap(0)
    ))

    let removeFirstChild = try allOf.apply(.delete(FormulaSelection(anchor: firstChild, focus: afterFirstChild)))
    #expect(removeFirstChild.formula.content == [
        .condition(.allOf([
            .condition(.isDefined([.symbol("y"), .symbol("w")])),
        ])),
        .symbol("tail"),
    ])
    #expect(removeFirstChild.mapping.map(firstChildExpression) == nil)
    #expect(removeFirstChild.mapping.map(secondChildExpression)?.address == FormulaAddress(
        path: [.item(0), .conditionItems, .item(0), .conditionExpression],
        location: .sequenceGap(1)
    ))

    let emptyAllOf = try Formula(content: [.condition(.allOf([]))])
    let emptyAllOfStop = try emptyAllOf.position(at: FormulaAddress(
        path: [.item(0), .conditionItems], location: .sequenceGap(0)
    ))
    let emptyAllOfNoOp = try emptyAllOf.apply(.delete(FormulaSelection(
        anchor: emptyAllOfStop, focus: emptyAllOfStop
    )))
    #expect(emptyAllOfNoOp.formula.content == [.condition(.allOf([]))])

    let allChildrenSelection = FormulaSelection(
        anchor: try allOf.position(at: FormulaAddress(
            path: [.item(0), .conditionItems], location: .sequenceGap(0)
        )),
        focus: try allOf.position(at: FormulaAddress(
            path: [.item(0), .conditionItems], location: .sequenceGap(2)
        ))
    )
    let removedChildren = try allOf.apply(.delete(allChildrenSelection))
    #expect(removedChildren.formula.content == [
        .condition(.allOf([])), .symbol("tail"),
    ])
    #expect(removedChildren.mapping.map(firstChildExpression) == nil)
    #expect(removedChildren.mapping.map(secondChildExpression) == nil)

    let wholeAllOf = FormulaSelection(
        anchor: try allOf.position(at: FormulaAddress(location: .sequenceGap(0))),
        focus: try allOf.position(at: FormulaAddress(location: .sequenceGap(1)))
    )
    let removedAllOf = try allOf.apply(.delete(wholeAllOf))
    #expect(removedAllOf.formula.content == [.symbol("tail")])
    #expect(removedAllOf.mapping.map(secondChildExpression) == nil)

    let isDefined = try Formula(content: [
        .condition(.isDefined([.symbol("a"), .symbol("b")])),
        .symbol("tail"),
    ])
    let expressionStart = try isDefined.position(at: FormulaAddress(
        path: [.item(0), .conditionExpression], location: .sequenceGap(0)
    ))
    let expressionMiddle = try isDefined.position(at: FormulaAddress(
        path: [.item(0), .conditionExpression], location: .sequenceGap(1)
    ))
    let expressionEnd = try isDefined.position(at: FormulaAddress(
        path: [.item(0), .conditionExpression], location: .sequenceGap(2)
    ))
    let editExpression = try isDefined.apply(.delete(FormulaSelection(
        anchor: expressionStart, focus: expressionMiddle
    )))
    #expect(editExpression.formula.content == [
        .condition(.isDefined([.symbol("b")])), .symbol("tail"),
    ])
    #expect(editExpression.mapping.map(expressionEnd)?.address == FormulaAddress(
        path: [.item(0), .conditionExpression], location: .sequenceGap(1)
    ))

    let clearExpression = try isDefined.apply(.delete(FormulaSelection(
        anchor: expressionStart, focus: expressionEnd
    )))
    #expect(clearExpression.formula.content == [
        .condition(.isDefined([])), .symbol("tail"),
    ])
    #expect(clearExpression.mapping.map(expressionEnd) == clearExpression.caret)

    let wholeIsDefined = FormulaSelection(
        anchor: try isDefined.position(at: FormulaAddress(location: .sequenceGap(0))),
        focus: try isDefined.position(at: FormulaAddress(location: .sequenceGap(1)))
    )
    let removedIsDefined = try isDefined.apply(.delete(wholeIsDefined))
    #expect(removedIsDefined.formula.content == [.symbol("tail")])
    #expect(removedIsDefined.mapping.map(expressionEnd) == nil)

    let emptyIsDefined = try Formula(content: [.condition(.isDefined([]))])
    let emptyExpressionStop = try emptyIsDefined.position(at: FormulaAddress(
        path: [.item(0), .conditionExpression], location: .sequenceGap(0)
    ))
    #expect(try emptyIsDefined.position(at: emptyExpressionStop.address) == emptyExpressionStop)
}

@Test func deletingSeparatorCoalescesAdjacentNumbersAndPowerUnwrapsAndBoundedOperatorVerticalNavStaysInBounds() throws {
    let splitNumbers = try Formula(content: [.number("12"), .typedOperation(.add), .number("34")])
    let opStart = try splitNumbers.position(at: FormulaAddress(location: .sequenceGap(1)))
    let opEnd = try splitNumbers.position(at: FormulaAddress(location: .sequenceGap(2)))
    let rightInterior = try splitNumbers.position(at: FormulaAddress(path: [.item(2)], location: .leafOffset(1)))
    let deleted = try splitNumbers.apply(.delete(FormulaSelection(anchor: opStart, focus: opEnd)))
    #expect(deleted.formula.content == [.number("1234")])
    #expect(deleted.caret.address == FormulaAddress(path: [.item(0)], location: .leafOffset(2)))
    #expect(deleted.mapping.map(rightInterior)?.address == FormulaAddress(path: [.item(0)], location: .leafOffset(3)))

    let power = try Formula(content: [
        .template(try FormulaTemplate(kind: .power(.general), branches: [
            .init(.base, content: [.symbol("x")]),
            .init(.exponent, content: [.incomplete]),
        ])),
    ])
    let expCaret = try power.position(at: FormulaAddress(path: [.item(0), .templateBranch(.exponent)], location: .sequenceGap(0)))
    let unwrapEdit = try #require(try power.removingEmptyTemplate(at: expCaret))
    #expect(try power.apply(unwrapEdit).formula.content == [.symbol("x")])

    let boundedSum = try Formula(content: [.template(try FormulaTemplate(kind: .summation(bounded: true)))])
    let upper = try boundedSum.position(at: FormulaAddress(path: [.item(0), .templateBranch(.upperBound)], location: .sequenceGap(0)))
    let lower = try boundedSum.position(at: FormulaAddress(path: [.item(0), .templateBranch(.lowerBound)], location: .sequenceGap(0)))
    let body = try boundedSum.position(at: FormulaAddress(path: [.item(0), .templateBranch(.body)], location: .sequenceGap(0)))
    #expect(try boundedSum.verticalTarget(from: upper, direction: .down)?.scope == [.item(0), .templateBranch(.lowerBound)])
    #expect(try boundedSum.verticalTarget(from: upper, direction: .up) == nil)
    #expect(try boundedSum.verticalTarget(from: lower, direction: .up)?.scope == [.item(0), .templateBranch(.upperBound)])
    #expect(try boundedSum.verticalTarget(from: body, direction: .up) == nil)
}

@Test func unifiedScriptsAndNestedBranchesSupportDirectVerticalNavAndUniformIncompleteReplacement() throws {
    let scripts = try Formula(content: [
        .scripts(base: [.symbol("x")], subscriptScript: [.symbol("i")], superscriptScript: [.number("2")]),
    ])
    let supStop = try scripts.position(at: FormulaAddress(path: [.item(0), .superscriptContent], location: .sequenceGap(0)))
    let subStop = try scripts.position(at: FormulaAddress(path: [.item(0), .subscriptContent], location: .sequenceGap(0)))
    #expect(try scripts.verticalTarget(from: supStop, direction: .down)?.scope == [.item(0), .subscriptContent])
    #expect(try scripts.verticalTarget(from: subStop, direction: .up)?.scope == [.item(0), .superscriptContent])

    let legacyCombined = try Formula(content: [
        .superscript(base: [.subscripted(base: [.symbol("x")], script: [.symbol("i")])], script: [.number("2")]),
    ])
    let legacySup = try legacyCombined.position(at: FormulaAddress(path: [.item(0), .superscriptContent], location: .sequenceGap(0)))
    let legacySub = try legacyCombined.position(at: FormulaAddress(
        path: [.item(0), .scriptBase, .item(0), .subscriptContent], location: .sequenceGap(0)
    ))
    #expect(try legacyCombined.verticalTarget(from: legacySup, direction: .down)?.scope == [.item(0), .scriptBase, .item(0), .subscriptContent])
    #expect(try legacyCombined.verticalTarget(from: legacySub, direction: .up)?.scope == [.item(0), .superscriptContent])

    let halfEmptyScripts = try Formula(content: [
        .scripts(base: [.symbol("x")], subscriptScript: [.symbol("i")], superscriptScript: [.incomplete]),
    ])
    let emptySup = try halfEmptyScripts.position(at: FormulaAddress(path: [.item(0), .superscriptContent], location: .sequenceGap(0)))
    let dropSup = try #require(try halfEmptyScripts.removingEmptyTemplate(at: emptySup))
    #expect(try halfEmptyScripts.apply(dropSup).formula.content == [
        .scripts(base: [.symbol("x")], subscriptScript: [.symbol("i")], superscriptScript: nil),
    ])

    let fractionWithIncomplete = try Formula(content: [
        .fraction(numerator: [.incomplete], denominator: [.number("2")]),
    ])
    let numGap = try fractionWithIncomplete.position(at: FormulaAddress(path: [.item(0), .numerator], location: .sequenceGap(1)))
    let filledFraction = try fractionWithIncomplete.apply(.insert([.symbol("x")], at: numGap))
    #expect(filledFraction.formula.content == [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])])
}

@Test func formulaExportsStandardLaTeXAndPresentationMathML() throws {
    let formula = try Formula(content: [
        .fraction(numerator: [.symbol("α"), .typedOperation(.add), .number("1")], denominator: [.number("2")]),
        .typedOperation(.add),
        .scripts(base: [.symbol("x")], subscriptScript: [.symbol("i")], superscriptScript: [.number("2")]),
    ])
    #expect(formula.toLaTeX() == "\\frac{\\alpha + 1}{2} + {x}_{i}^{2}")
    let mathML = formula.toMathML()
    #expect(mathML.hasPrefix("<math xmlns=\"http://www.w3.org/1998/Math/MathML\">"))
    #expect(mathML.contains("<mfrac>"))
    #expect(mathML.contains("<msubsup><mi>x</mi><mi>i</mi><mn>2</mn></msubsup>"))

    let matrix = try Formula(content: [
        .template(try FormulaTemplate(kind: .matrix(rows: 2, columns: 2, determinant: false), branches: [
            .init(.matrixCell(row: 0, column: 0), content: [.number("1")]),
            .init(.matrixCell(row: 0, column: 1), content: [.number("0")]),
            .init(.matrixCell(row: 1, column: 0), content: [.number("0")]),
            .init(.matrixCell(row: 1, column: 1), content: [.number("1")]),
        ])),
    ])
    #expect(matrix.toLaTeX() == "\\begin{bmatrix}1 & 0 \\\\ 0 & 1\\end{bmatrix}")
    #expect(matrix.toMathML().contains("<mtable>"))

    let comparison = try Formula(content: [
        .condition(.comparison(.lessThan, lhs: [.symbol("x")], rhs: [.number("5")])),
    ])
    #expect(comparison.toLaTeX() == "x < 5")
    #expect(comparison.toMathML().contains("<mo>&lt;</mo>"))
}
