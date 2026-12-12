import Formula
import MathSemantics
import Testing

@Test func firstStageBudgetAcceptsExactWideAndLexemeBoundaries() throws {
    let budget = FormulaResourceBudget.firstStage
    #expect(budget.maximumStructuralDepth == 32)
    #expect(budget.maximumTotalNodeCount == 16_384)
    #expect(budget.maximumSequenceChildCount == 256)
    #expect(budget.maximumRawLexemeScalarCount == 4_096)
    #expect(budget.maximumConditionChildCount == 256)
    #expect(budget.maximumCanonicalPositionCount == 65_536)

    let wideRoot = try Formula(content: Array(repeating: .pi, count: budget.maximumSequenceChildCount))
    #expect(wideRoot.content.count == budget.maximumSequenceChildCount)
    #expect(wideRoot.logicalPositions().count == budget.maximumSequenceChildCount + 1)

    let wideBranch = try Formula(content: [
        .group(delimiter: .parentheses, content: Array(repeating: .pi, count: budget.maximumSequenceChildCount)),
    ])
    #expect(wideBranch.logicalPositions().count > budget.maximumSequenceChildCount)
    #expect(throws: FormulaError.resourceLimitExceeded(
        limit: .sequenceChildCount,
        maximum: budget.maximumSequenceChildCount,
        observedAtLeast: budget.maximumSequenceChildCount + 1
    )) {
        _ = try Formula(content: [
            .group(delimiter: .parentheses, content: Array(repeating: .pi, count: budget.maximumSequenceChildCount + 1)),
        ])
    }

    let exactScalarLexeme = String(repeating: "a", count: budget.maximumRawLexemeScalarCount - 1) + "\u{0301}"
    #expect(exactScalarLexeme.unicodeScalars.count == budget.maximumRawLexemeScalarCount)
    _ = try Formula(content: [
        .symbol(exactScalarLexeme),
        .operation(exactScalarLexeme),
        .number(exactScalarLexeme),
    ])
}

@Test func constructionRejectsOnePastStructuralAndCollectionLimits() throws {
    let budget = FormulaResourceBudget.firstStage

    #expect(throws: FormulaError.resourceLimitExceeded(
        limit: .sequenceChildCount,
        maximum: budget.maximumSequenceChildCount,
        observedAtLeast: budget.maximumSequenceChildCount + 1
    )) {
        _ = try Formula(content: Array(repeating: .pi, count: budget.maximumSequenceChildCount + 1))
    }

    let exactConditionChildren = Array(
        repeating: FormulaNode.condition(.allOf([])),
        count: budget.maximumConditionChildCount
    )
    _ = try Formula(content: [.condition(.allOf(exactConditionChildren))])
    #expect(throws: FormulaError.resourceLimitExceeded(
        limit: .conditionChildCount,
        maximum: budget.maximumConditionChildCount,
        observedAtLeast: budget.maximumConditionChildCount + 1
    )) {
        _ = try Formula(content: [.condition(.allOf(exactConditionChildren + [.condition(.allOf([]))]))])
    }

    let groupNodeCount = budget.maximumSequenceChildCount
    let groupCount = budget.maximumTotalNodeCount / groupNodeCount
    let nodesAtLimit = (0..<groupCount).map { _ in
        FormulaNode.group(delimiter: .parentheses, content: Array(repeating: .pi, count: groupNodeCount - 1))
    }
    let maximumNodeFormula = try Formula(content: nodesAtLimit)
    #expect(maximumNodeFormula.content.count == groupCount)
    #expect(throws: FormulaError.resourceLimitExceeded(
        limit: .totalNodeCount,
        maximum: budget.maximumTotalNodeCount,
        observedAtLeast: budget.maximumTotalNodeCount + 1
    )) {
        let oneMoreNode = FormulaNode.group(delimiter: .parentheses, content: Array(repeating: .pi, count: groupNodeCount))
        _ = try Formula(content: [oneMoreNode] + Array(nodesAtLimit.dropFirst()))
    }

    func nestedSquareRoots(_ wrapperCount: Int) -> FormulaNode {
        var node: FormulaNode = .pi
        for _ in 0..<wrapperCount {
            node = .squareRoot(radicand: [node])
        }
        return node
    }

    for wrapperCount in [9, budget.maximumStructuralDepth - 1] {
        let formula = try Formula(content: [nestedSquareRoots(wrapperCount)])
        let positions = formula.logicalPositions()
        #expect(!positions.isEmpty)
        #expect(positions.allSatisfy { (try? formula.position(at: $0.address)) == $0 })
    }

    #expect(throws: FormulaError.resourceLimitExceeded(
        limit: .structuralDepth,
        maximum: budget.maximumStructuralDepth,
        observedAtLeast: budget.maximumStructuralDepth + 1
    )) {
        _ = try Formula(content: [nestedSquareRoots(99)])
    }

    let emptyFormula = try Formula()
    #expect(throws: FormulaError.invalidPosition("Address path exceeds Formula's bounded structural depth")) {
        _ = try emptyFormula.position(at: FormulaAddress(
            path: Array(repeating: .item(0), count: budget.maximumStructuralDepth * 2 + 1),
            location: .sequenceGap(0)
        ))
    }

    #expect(throws: FormulaError.resourceLimitExceeded(
        limit: .structuralDepth,
        maximum: budget.maximumStructuralDepth,
        observedAtLeast: budget.maximumStructuralDepth + 1
    )) {
        _ = try Formula(content: [nestedSquareRoots(budget.maximumStructuralDepth)])
    }
}

@Test func rawLexemeLimitCountsUnicodeScalarsAndHasDistinctResourceError() throws {
    let budget = FormulaResourceBudget.firstStage
    let overLimit = String(repeating: "π", count: budget.maximumRawLexemeScalarCount + 1)

    for node in [FormulaNode.symbol(overLimit), .operation(overLimit), .number(overLimit)] {
        #expect(throws: FormulaError.resourceLimitExceeded(
            limit: .rawLexemeScalarCount,
            maximum: budget.maximumRawLexemeScalarCount,
            observedAtLeast: budget.maximumRawLexemeScalarCount + 1
        )) {
            _ = try Formula(content: [node])
        }
    }

    #expect(throws: FormulaError.invalidNotation("Symbol and operation lexemes must not be empty")) {
        _ = try Formula(content: [.symbol("")])
    }
    #expect(throws: FormulaError.invalidNotation("Raw number lexemes must not be empty")) {
        _ = try Formula(content: [.number("")])
    }
}

@Test func constructionBoundsTheCanonicalPositionArray() throws {
    let budget = FormulaResourceBudget.firstStage
    let maximumLexeme = String(repeating: "1", count: budget.maximumRawLexemeScalarCount)
    let atLimit = try Formula(content: Array(repeating: .number(maximumLexeme), count: 15))
    #expect(atLimit.logicalPositions().count == 61_441)

    #expect(throws: FormulaError.resourceLimitExceeded(
        limit: .canonicalPositionCount,
        maximum: budget.maximumCanonicalPositionCount,
        observedAtLeast: budget.maximumCanonicalPositionCount + 1
    )) {
        _ = try Formula(content: Array(repeating: .number(maximumLexeme), count: 16))
    }
}

@Test func boundedDepthSupportsTraversalEditMappingAndInterpretationAtTheLimit() throws {
    let depth = FormulaResourceBudget.firstStage.maximumStructuralDepth

    func nestedFractions(_ wrapperCount: Int) -> FormulaNode {
        if wrapperCount == 1 {
            return .fraction(numerator: [.pi], denominator: [])
        }
        return .fraction(numerator: [nestedFractions(wrapperCount - 1)], denominator: [])
    }

    func deepestFractionPath(_ wrapperCount: Int) -> [FormulaPathComponent] {
        var path: [FormulaPathComponent] = [.item(0)]
        for _ in 1..<wrapperCount {
            path.append(.numerator)
            path.append(.item(0))
        }
        return path
    }

    let formula = try Formula(content: [nestedFractions(depth - 1)])
    let ordered = formula.logicalPositions()
    #expect(!ordered.isEmpty)
    #expect(ordered.allSatisfy { (try? formula.position(at: $0.address)) == $0 })

    let rootSelection = try formula.normalize(FormulaSelection(
        anchor: formula.position(at: FormulaAddress(location: .sequenceGap(0))),
        focus: formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
    ))
    #expect(rootSelection.isForward)
    #expect(try formula.logicalNeighbor(of: ordered[0], direction: .right) != nil)

    let deepBranch = deepestFractionPath(depth - 1) + [.denominator]
    let emptyDenominator = try formula.position(at: FormulaAddress(path: deepBranch, location: .sequenceGap(0)))
    let inserted = try formula.apply(.insert([.pi], at: emptyDenominator))
    #expect(inserted.formula.content != formula.content)
    #expect(inserted.mapping.map(emptyDenominator) == inserted.caret)
    #expect(formula.basis == emptyDenominator.basis)

    let nestedRoots = try Formula(content: [nestedSquareRoots(depth - 1)])
    guard case .expression = nestedRoots.interpret(as: .expression, in: SymbolScope()) else {
        Issue.record("A complete Formula at the structural depth limit should lower within the semantic depth limit")
        return
    }

    func nestedConjunction(_ depth: Int) -> FormulaNode {
        var node: FormulaNode = .condition(.allOf([]))
        for _ in 1..<depth {
            node = .condition(.allOf([node]))
        }
        return node
    }
    let nestedConditions = try Formula(content: [nestedConjunction(depth)])
    guard case .condition = nestedConditions.interpret(as: .condition, in: SymbolScope()) else {
        Issue.record("A typed Condition at the structural depth limit should lower within the semantic depth limit")
        return
    }
}

@Test func editsThatExceedBudgetRejectAtomicallyWithoutChangingBasis() throws {
    let budget = FormulaResourceBudget.firstStage
    let groupNodeCount = budget.maximumSequenceChildCount
    let groupCount = budget.maximumTotalNodeCount / groupNodeCount
    let nodesAtLimit = (0..<groupCount).map { _ in
        FormulaNode.group(delimiter: .parentheses, content: Array(repeating: .pi, count: groupNodeCount - 1))
    }
    let formula = try Formula(content: nodesAtLimit)
    let originalBasis = formula.basis
    let insertionPoint = try formula.position(at: FormulaAddress(
        path: [.item(0), .groupContent],
        location: .sequenceGap(groupNodeCount - 1)
    ))

    #expect(throws: FormulaError.resourceLimitExceeded(
        limit: .totalNodeCount,
        maximum: budget.maximumTotalNodeCount,
        observedAtLeast: budget.maximumTotalNodeCount + 1
    )) {
        _ = try formula.apply(.insert([FormulaNode.pi], at: insertionPoint))
    }
    #expect(formula.basis == originalBasis)
    #expect(formula.content == nodesAtLimit)

    func nestedSquareRoots(_ wrapperCount: Int) -> FormulaNode {
        var node: FormulaNode = .pi
        for _ in 0..<wrapperCount {
            node = .squareRoot(radicand: [node])
        }
        return node
    }

    let deepFormula = try Formula(content: [nestedSquareRoots(budget.maximumStructuralDepth - 1)])
    let deepestPath = (0..<(budget.maximumStructuralDepth - 2)).reduce([FormulaPathComponent.item(0)]) { path, _ in
        path + [.radicand, .item(0)]
    } + [.radicand]
    let selection = FormulaSelection(
        anchor: try deepFormula.position(at: FormulaAddress(path: deepestPath, location: .sequenceGap(0))),
        focus: try deepFormula.position(at: FormulaAddress(path: deepestPath, location: .sequenceGap(1)))
    )
    let deepBasis = deepFormula.basis
    #expect(throws: FormulaError.resourceLimitExceeded(
        limit: .structuralDepth,
        maximum: budget.maximumStructuralDepth,
        observedAtLeast: budget.maximumStructuralDepth + 1
    )) {
        _ = try deepFormula.apply(.replace(selection, with: [.squareRoot(radicand: [.pi])]))
    }
    #expect(deepFormula.basis == deepBasis)

    let slotFormula = try Formula(content: [.slot(role: .radicand, content: [])])
    let slotPosition = try slotFormula.position(at: FormulaAddress(
        path: [.item(0), .slotContent],
        location: .sequenceGap(0)
    ))
    #expect(throws: FormulaError.resourceLimitExceeded(
        limit: .sequenceChildCount,
        maximum: budget.maximumSequenceChildCount,
        observedAtLeast: budget.maximumSequenceChildCount + 1
    )) {
        _ = try slotFormula.apply(.fillSlot(
            at: slotPosition,
            with: Array(repeating: .pi, count: budget.maximumSequenceChildCount + 1)
        ))
    }

    let allOfChildren = Array(repeating: FormulaNode.condition(.allOf([])), count: budget.maximumConditionChildCount)
    let allOf = try Formula(content: [.condition(.allOf(allOfChildren))])
    let allOfEnd = try allOf.position(at: FormulaAddress(
        path: [.item(0), .conditionItems],
        location: .sequenceGap(allOfChildren.count)
    ))
    #expect(throws: FormulaError.resourceLimitExceeded(
        limit: .conditionChildCount,
        maximum: budget.maximumConditionChildCount,
        observedAtLeast: budget.maximumConditionChildCount + 1
    )) {
        _ = try allOf.apply(.insert([.condition(.allOf([]))], at: allOfEnd))
    }
    #expect(allOf.content == [.condition(.allOf(allOfChildren))])

    let maximumLexeme = String(repeating: "1", count: budget.maximumRawLexemeScalarCount)
    let positionLimitedFormula = try Formula(content: Array(repeating: .number(maximumLexeme), count: 15))
    let positionLimitBasis = positionLimitedFormula.basis
    let positionLimitCaret = try positionLimitedFormula.position(at: FormulaAddress(
        location: .sequenceGap(positionLimitedFormula.content.count)
    ))
    #expect(throws: FormulaError.resourceLimitExceeded(
        limit: .canonicalPositionCount,
        maximum: budget.maximumCanonicalPositionCount,
        observedAtLeast: budget.maximumCanonicalPositionCount + 1
    )) {
        _ = try positionLimitedFormula.apply(.insert([.number(maximumLexeme)], at: positionLimitCaret))
    }
    #expect(positionLimitedFormula.basis == positionLimitBasis)
}

@Test func interpretationEnforcesMathSemanticsBudgetSeparately() throws {
    let semanticNumberLimit = Int(MathSemanticsResourceBudget.firstStage.maximumNumericLexemeLength)
    let longNumber = String(repeating: "7", count: semanticNumberLimit + 1)
    let numberFormula = try Formula(content: [.number(longNumber)])
    guard case .failure(let numberFailure) = numberFormula.interpret(as: .expression, in: SymbolScope()) else {
        Issue.record("A Formula-valid number exceeding MathSemantics numeric budget must fail explicitly")
        return
    }
    #expect(numberFailure.category == .resourceLimitExceeded)
    #expect(numberFailure.reason == .semanticResourceLimitExceeded(
        limit: .numericLexemeLength,
        maximum: UInt(semanticNumberLimit),
        observedAtLeast: UInt(semanticNumberLimit + 1)
    ))

    let semanticNameLimit = Int(MathSemanticsResourceBudget.firstStage.maximumDisplayNameLength)
    let longName = String(repeating: "x", count: semanticNameLimit + 1)
    let symbolFormula = try Formula(content: [.symbol(longName)])
    guard case .failure(let symbolFailure) = symbolFormula.interpret(as: .expression, in: SymbolScope()) else {
        Issue.record("A Formula-valid symbol exceeding MathSemantics display-name budget must fail explicitly")
        return
    }
    #expect(symbolFailure.category == .resourceLimitExceeded)
    #expect(symbolFailure.reason == .semanticResourceLimitExceeded(
        limit: .displayNameLength,
        maximum: UInt(semanticNameLimit),
        observedAtLeast: UInt(semanticNameLimit + 1)
    ))

    let longUnaryRun = Array(repeating: FormulaNode.operation("-"), count: 129) + [.number("1")]
    let deepSemantics = try Formula(content: longUnaryRun)
    guard case .failure(let depthFailure) = deepSemantics.interpret(as: .expression, in: SymbolScope()) else {
        Issue.record("A Formula-bounded unary run deeper than MathSemantics budget must fail explicitly")
        return
    }
    #expect(depthFailure.category == .resourceLimitExceeded)
    #expect(depthFailure.reason == .semanticResourceLimitExceeded(
        limit: .expressionDepth,
        maximum: MathSemanticsResourceBudget.firstStage.maximumExpressionDepth,
        observedAtLeast: MathSemanticsResourceBudget.firstStage.maximumExpressionDepth + 1
    ))
}

private func nestedSquareRoots(_ wrapperCount: Int) -> FormulaNode {
    var node: FormulaNode = .pi
    for _ in 0..<wrapperCount {
        node = .squareRoot(radicand: [node])
    }
    return node
}
