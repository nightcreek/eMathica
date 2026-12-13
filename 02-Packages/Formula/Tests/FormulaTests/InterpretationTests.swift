import Formula
import MathSemantics
import Testing

private enum InterpretationTestError: Error {
    case expectedSuccess
}

private let defaultScope: SymbolScope = {
    var scope = SymbolScope()
    for name in ["a", "b", "x", "y", "i", "sin", "cos"] {
        do {
            scope = try scope.addingDeclaration(named: name).scope
        } catch {
            preconditionFailure("Test symbol names must be valid")
        }
    }
    return scope
}()

private func interpreted(
    _ formula: Formula,
    in scope: SymbolScope = defaultScope
) throws -> FormulaExpressionInterpretationResult {
    switch formula.interpret(as: .expression, in: scope) {
    case .expression(let result):
        return result
    case .condition:
        Issue.record("Expected Expr interpretation")
        throw InterpretationTestError.expectedSuccess
    case .failure(let diagnostic):
        Issue.record("Expected interpretation success; got \(diagnostic.category): \(diagnostic.reason)")
        throw InterpretationTestError.expectedSuccess
    }
}

private func failed(
    _ formula: Formula,
    in scope: SymbolScope = defaultScope
) throws -> FormulaInterpretationDiagnostic {
    switch formula.interpret(as: .expression, in: scope) {
    case .failure(let diagnostic):
        return diagnostic
    case .expression, .condition:
        Issue.record("Expected interpretation failure")
        throw InterpretationTestError.expectedSuccess
    }
}

private func interpretedCondition(
    _ formula: Formula,
    in scope: SymbolScope = defaultScope
) throws -> FormulaConditionInterpretationResult {
    switch formula.interpret(as: .condition, in: scope) {
    case .condition(let result):
        return result
    case .expression:
        Issue.record("Expected Condition interpretation")
        throw InterpretationTestError.expectedSuccess
    case .failure(let diagnostic):
        Issue.record("Expected condition success; got \(diagnostic.category): \(diagnostic.reason)")
        throw InterpretationTestError.expectedSuccess
    }
}

private func n(_ lexeme: String) throws -> Expr {
    .number(try ExactNumber(decimalLexeme: lexeme))
}

private func resolvedSymbol(
    _ name: String,
    in scope: SymbolScope = defaultScope
) throws -> Symbol {
    guard case .unique(let symbol) = scope.lookup(named: name) else {
        throw InterpretationTestError.expectedSuccess
    }
    return symbol
}

private func s(_ name: String, in scope: SymbolScope = defaultScope) throws -> Expr {
    .symbol(try resolvedSymbol(name, in: scope))
}

@Test func additiveAndMultiplicativePrecedenceBuildTypedExpressionAndMappings() throws {
    let formula = try Formula(content: [
        .number("1"), .operation("+"), .number("2"), .operation("*"), .number("3"),
    ])

    let result = try interpreted(formula)
    #expect(result.expression == .binary(.add, try n("1"), .binary(.multiply, try n("2"), try n("3"))))
    #expect(result.basis == formula.basis)
    #expect(result.sourceMap.basis == formula.basis)

    let whole = try #require(result.sourceMap.ranges(for: [], in: formula, scope: defaultScope).first)
    #expect(whole.selection.lower.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(whole.selection.upper.address == FormulaAddress(location: .sequenceGap(5)))

    let multiply = try #require(result.sourceMap.ranges(for: [.rightOperand], in: formula, scope: defaultScope).first)
    #expect(multiply.selection.lower.address == FormulaAddress(location: .sequenceGap(2)))
    #expect(multiply.selection.upper.address == FormulaAddress(location: .sequenceGap(5)))
}

@Test func explicitGroupControlsPrecedenceAndKeepsWrapperSource() throws {
    let formula = try Formula(content: [
        .group(delimiter: .parentheses, content: [
            .number("1"), .operation("+"), .number("2"),
        ]),
        .operation("*"),
        .number("3"),
    ])

    let result = try interpreted(formula)
    #expect(result.expression == .binary(.multiply, .binary(.add, try n("1"), try n("2")), try n("3")))
    let grouped = try result.sourceMap.ranges(for: [.leftOperand], in: formula, scope: defaultScope)
    #expect(grouped.count == 2)
    #expect(grouped.contains { $0.selection.lower.address == FormulaAddress(location: .sequenceGap(0)) &&
        $0.selection.upper.address == FormulaAddress(location: .sequenceGap(1)) })
}

@Test func unarySignsAreDistinctFromBinaryOperators() throws {
    let formula = try Formula(content: [.operation("-"), .symbol("x")])
    #expect(try interpreted(formula).expression == .unary(.negate, try s("x")))

    let positive = try Formula(content: [.operation("+"), .number("2")])
    #expect(try interpreted(positive).expression == .unary(.positive, try n("2")))
}

@Test func divisionFractionSquareRootAndSuperscriptUseExistingSemanticNodes() throws {
    let slash = try Formula(content: [.number("1"), .operation("/"), .number("2")])
    #expect(try interpreted(slash).expression == .binary(.divide, try n("1"), try n("2")))

    let fraction = try Formula(content: [
        .fraction(numerator: [.number("1")], denominator: [.number("2")]),
    ])
    let fractionResult = try interpreted(fraction)
    #expect(fractionResult.expression == .binary(.divide, try n("1"), try n("2")))
    let fullFraction = try #require(fractionResult.sourceMap.ranges(for: [], in: fraction, scope: defaultScope).first)
    #expect(fullFraction.selection.lower.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(fullFraction.selection.upper.address == FormulaAddress(location: .sequenceGap(1)))
    let top = try #require(fractionResult.sourceMap.ranges(for: [.leftOperand], in: fraction, scope: defaultScope).first)
    #expect(top.selection.lower.address.path == [.item(0), .numerator])
    #expect(top.selection.upper.address.path == [.item(0), .numerator])
    #expect(top.selection.lower.address.location == .sequenceGap(0))
    #expect(top.selection.upper.address.location == .sequenceGap(1))

    let root = try Formula(content: [.squareRoot(radicand: [.symbol("x")])])
    #expect(try interpreted(root).expression == .unary(.squareRoot, try s("x")))

    let power = try Formula(content: [
        .superscript(base: [.symbol("x")], script: [.number("2")]),
    ])
    #expect(try interpreted(power).expression == .binary(.power, try s("x"), try n("2")))
}

@Test func exactDecimalNotationIsRepresentedAsARationalValue() throws {
    let formula = try Formula(content: [.number("1.250")])
    #expect(try interpreted(formula).expression == .number(ExactNumber(numerator: 5, denominator: 4)))

    let unfinished = try Formula(content: [.number("1.")])
    let diagnostic = try failed(unfinished)
    #expect(diagnostic.category == .incomplete)
    #expect(diagnostic.reason == .incompleteNumber)
    #expect(diagnostic.source.selection.lower.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(diagnostic.source.selection.upper.address == FormulaAddress(location: .sequenceGap(1)))
}

@Test func trailingOperatorEmptySlotAndIncompleteNodeAreIncompleteWithStructuralSources() throws {
    let trailing = try Formula(content: [.number("1"), .operation("+")])
    let trailingDiagnostic = try failed(trailing)
    #expect(trailingDiagnostic.category == .incomplete)
    #expect(trailingDiagnostic.reason == .missingOperand)
    #expect(trailingDiagnostic.source.selection.lower.address == FormulaAddress(location: .sequenceGap(2)))
    #expect(trailingDiagnostic.source.selection.upper.address == FormulaAddress(location: .sequenceGap(2)))

    let emptySlot = try Formula(content: [.squareRoot(radicand: [.slot(role: .radicand, content: [])])])
    let slotDiagnostic = try failed(emptySlot)
    #expect(slotDiagnostic.category == .incomplete)
    #expect(slotDiagnostic.reason == .emptySlot)
    #expect(slotDiagnostic.source.selection.lower.address.path == [.item(0), .radicand, .item(0), .slotContent])
    #expect(slotDiagnostic.source.selection.lower.address.location == .sequenceGap(0))

    let incomplete = try Formula(content: [.incomplete])
    #expect(try failed(incomplete).category == .incomplete)
}

@Test func malformedOperatorSequenceIsInvalidRatherThanIncompleteOrUnsupported() throws {
    let formula = try Formula(content: [.operation("+"), .operation("*")])
    let diagnostic = try failed(formula)
    #expect(diagnostic.category == .invalidSyntax)
    #expect(diagnostic.reason == .unexpectedOperator("*"))
    #expect(diagnostic.source.selection.lower.address == FormulaAddress(location: .sequenceGap(1)))
    #expect(diagnostic.source.selection.upper.address == FormulaAddress(location: .sequenceGap(2)))
}

@Test func adjacentSymbolsAndNamedMultiLetterVariablesInterpretAsExpected() throws {
    let separateNodes = try Formula(content: [.symbol("a"), .symbol("b")])
    let productResult = try interpreted(separateNodes)
    #expect(productResult.expression == .binary(.multiply, try s("a"), try s("b")))

    // Order independence: x y^2 and y^2 x both interpret via implicit multiplication.
    let xBeforeYSquared = try Formula(content: [
        .symbol("x"),
        .superscript(base: [.symbol("y")], script: [.number("2")]),
    ])
    let ySquaredBeforeX = try Formula(content: [
        .superscript(base: [.symbol("y")], script: [.number("2")]),
        .symbol("x"),
    ])
    #expect(try interpreted(xBeforeYSquared).expression == .binary(.multiply, try s("x"), .binary(.power, try s("y"), try n("2"))))
    #expect(try interpreted(ySquaredBeforeX).expression == .binary(.multiply, .binary(.power, try s("y"), try n("2")), try s("x")))

    // Multi-character symbol: if "ab" is declared as its own variable in scope, use it directly;
    // if "xy" is not declared while "x" and "y" are declared, split into x * y.
    var scope = SymbolScope()
    let (s1, aDecl) = try scope.addingDeclaration(named: "a")
    let (s2, bDecl) = try s1.addingDeclaration(named: "b")
    let (s3, abDecl) = try s2.addingDeclaration(named: "ab")
    let (s4, xDecl) = try s3.addingDeclaration(named: "x")
    let (s5, yDecl) = try s4.addingDeclaration(named: "y")
    scope = s5
    _ = (aDecl, bDecl)

    let abFormula = try Formula(content: [.symbol("ab")])
    guard case .expression(let abInterp) = abFormula.interpret(as: .expression, in: scope) else {
        Issue.record("Expected ab to interpret as declared variable")
        return
    }
    #expect(abInterp.expression == .symbol(try scope.symbol(for: abDecl)))

    let xyFormula = try Formula(content: [.symbol("xy")])
    guard case .expression(let xyInterp) = xyFormula.interpret(as: .expression, in: scope) else {
        Issue.record("Expected xy to split into x * y")
        return
    }
    #expect(xyInterp.expression == .binary(.multiply, .symbol(try scope.symbol(for: xDecl)), .symbol(try scope.symbol(for: yDecl))))
}

@Test func namedOperatorNotationDoesNotBecomeFunctionApplication() throws {
    let formula = try Formula(content: [
        .operation("sin"),
        .group(delimiter: .parentheses, content: [.symbol("x")]),
    ])
    let diagnostic = try failed(formula)
    #expect(diagnostic.category == .ambiguous)
    #expect(diagnostic.reason == .namedOperatorNeedsApplication("sin"))
    #expect(diagnostic.source.selection.lower.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(diagnostic.source.selection.upper.address == FormulaAddress(location: .sequenceGap(1)))

    let bareName = try Formula(content: [.symbol("sin")])
    #expect(try interpreted(bareName).expression == s("sin"))
}

@Test func unsupportedSubscriptIsNotDropped() throws {
    let formula = try Formula(content: [
        .subscripted(base: [.symbol("x")], script: [.symbol("i")]),
    ])
    let diagnostic = try failed(formula)
    #expect(diagnostic.category == .unsupported)
    #expect(diagnostic.reason == .unsupportedSubscript)
    #expect(diagnostic.source.selection.lower.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(diagnostic.source.selection.upper.address == FormulaAddress(location: .sequenceGap(1)))
}

@Test func filledSlotIsExplicitlyUnsupportedInsteadOfBeingStripped() throws {
    let formula = try Formula(content: [.slot(role: .generic, content: [.symbol("x")])])
    let diagnostic = try failed(formula)

    #expect(diagnostic.category == .unsupported)
    #expect(diagnostic.reason == .unsupportedSlot)
    #expect(diagnostic.source.selection.lower.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(diagnostic.source.selection.upper.address == FormulaAddress(location: .sequenceGap(1)))
}

@Test func malformedAndOutOfRangeNumberFailuresStayDistinct() throws {
    let malformed = try Formula(content: [.number("1..2")])
    #expect(try failed(malformed).category == .invalidSyntax)

    let tooLarge = try Formula(content: [.number("9223372036854775808")])
    let diagnostic = try failed(tooLarge)
    #expect(diagnostic.category == .constructionFailure)
    #expect(diagnostic.reason == .numberOutOfRange)
    #expect(diagnostic.source.selection.lower.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(diagnostic.source.selection.upper.address == FormulaAddress(location: .sequenceGap(1)))
}

@Test func sourceMapEntriesUseCanonicalPositionsAndFormulaBasis() throws {
    let formula = try Formula(content: [
        .fraction(numerator: [.number("1")], denominator: [.squareRoot(radicand: [.symbol("x")])]),
    ])
    let result = try interpreted(formula)

    #expect(result.sourceMap.entries.allSatisfy { entry in
        entry.range.basis == formula.basis &&
        entry.range.selection.lower.basis == formula.basis &&
        entry.range.selection.upper.basis == formula.basis &&
        (try? formula.position(at: entry.range.selection.lower.address)) == entry.range.selection.lower &&
        (try? formula.position(at: entry.range.selection.upper.address)) == entry.range.selection.upper
    })
}

@Test func oldSourceMappingRejectsAnEditedFormulaBasis() throws {
    let formula = try Formula(content: [.symbol("x")])
    let result = try interpreted(formula)
    let caret = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
    let edited = try formula.apply(.insert([.operation("+"), .number("1")], at: caret)).formula

    #expect(throws: FormulaSourceMappingError.staleBasis) {
        _ = try result.sourceMap.ranges(for: [], in: edited, scope: defaultScope)
    }
    #expect(result.basis == formula.basis)
    #expect(edited.basis != result.basis)
}

@Test func repeatedReferencesResolveToTheSameDeclarationIdentity() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let formula = try Formula(content: [.symbol("x"), .operation("+"), .symbol("x")])
    let result = try interpreted(formula, in: scope)

    guard case .binary(.add, .symbol(let first), .symbol(let second)) = result.expression else {
        Issue.record("Expected both Formula names to become resolved symbol references")
        return
    }
    #expect(first == second)
    #expect(first.declarationIdentity == declaration.identity)
    #expect(result.scopeBasis == scope.basis)
    #expect(result.isCurrent(for: formula, in: scope))
}

@Test func sameSpellingInDifferentScopesProducesDifferentSemanticSymbols() throws {
    let formula = try Formula(content: [.symbol("x")])
    let (scopeA, declarationA) = try SymbolScope().addingDeclaration(named: "x")
    let (scopeB, declarationB) = try SymbolScope().addingDeclaration(named: "x")
    let resultA = try interpreted(formula, in: scopeA)
    let resultB = try interpreted(formula, in: scopeB)

    #expect(declarationA.name == declarationB.name)
    #expect(resultA.basis == resultB.basis)
    #expect(resultA.expression != resultB.expression)
}

@Test func missingAndAmbiguousNamesHaveDistinctSourceMappedDiagnostics() throws {
    let formula = try Formula(content: [.symbol("x"), .operation("+"), .number("1")])
    let emptyScope = SymbolScope()
    let unresolved = try failed(formula, in: emptyScope)
    #expect(unresolved.category == .unresolved)
    #expect(unresolved.reason == .unresolvedSymbol("x"))
    #expect(unresolved.source.selection.lower.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(unresolved.source.selection.upper.address == FormulaAddress(location: .sequenceGap(1)))
    #expect(unresolved.isCurrent(for: formula, in: emptyScope))

    let (scopeWithX, _) = try emptyScope.addingDeclaration(named: "x")
    let (ambiguousScope, _) = try scopeWithX.addingDeclaration(named: "x")
    let ambiguous = try failed(formula, in: ambiguousScope)
    #expect(ambiguous.category == .ambiguous)
    #expect(ambiguous.reason == .ambiguousSymbol("x"))
    #expect(ambiguous.source.selection.lower.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(ambiguous.source.selection.upper.address == FormulaAddress(location: .sequenceGap(1)))
    #expect(!unresolved.isCurrent(for: formula, in: ambiguousScope))
}

@Test func multipleNamesKeepDeclarationReferencesAndStructuralSourcePaths() throws {
    var scope = SymbolScope()
    let (withX, xDeclaration) = try scope.addingDeclaration(named: "x")
    scope = withX
    let (withY, yDeclaration) = try scope.addingDeclaration(named: "y")
    scope = withY
    let formula = try Formula(content: [
        .symbol("x"), .operation("+"), .symbol("y"), .operation("*"), .symbol("x"),
    ])

    let result = try interpreted(formula, in: scope)
    guard case .binary(.add, .symbol(let firstX), .binary(.multiply, .symbol(let y), .symbol(let secondX))) = result.expression else {
        Issue.record("Expected the requested precedence tree")
        return
    }
    #expect(firstX.declarationIdentity == xDeclaration.identity)
    #expect(secondX.declarationIdentity == xDeclaration.identity)
    #expect(y.declarationIdentity == yDeclaration.identity)

    let mappedY = try #require(result.sourceMap.ranges(
        for: [.rightOperand, .leftOperand],
        in: formula,
        scope: scope
    ).first)
    #expect(mappedY.selection.lower.address == FormulaAddress(location: .sequenceGap(2)))
    #expect(mappedY.selection.upper.address == FormulaAddress(location: .sequenceGap(3)))
}

@Test func changingOnlyScopeRevisionStalesInterpretationAndSourceMap() throws {
    let formula = try Formula(content: [.symbol("x")])
    let (scope, _) = try SymbolScope().addingDeclaration(named: "x")
    let result = try interpreted(formula, in: scope)
    let (updatedScope, _) = try scope.addingDeclaration(named: "y")

    #expect(formula.basis == result.basis)
    #expect(scope.identity == updatedScope.identity)
    #expect(scope.basis != updatedScope.basis)
    #expect(!result.isCurrent(for: formula, in: updatedScope))
    #expect(throws: FormulaSourceMappingError.staleScopeBasis) {
        _ = try result.sourceMap.ranges(for: [], in: formula, scope: updatedScope)
    }
}

@Test func explicitPiAndBuiltInTrigNotationDoesNotUseSpellingInference() throws {
    let piFormula = try Formula(content: [.pi])
    #expect(try interpreted(piFormula).expression == .pi)
    let piSource = try #require(try interpreted(piFormula).sourceMap.ranges(
        for: [], in: piFormula, scope: defaultScope
    ).first)
    #expect(piSource.selection.lower.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(piSource.selection.upper.address == FormulaAddress(location: .sequenceGap(1)))

    let (piScope, _) = try defaultScope.addingDeclaration(named: "pi")
    let spelledPi = try Formula(content: [.symbol("pi")])
    #expect(try interpreted(spelledPi, in: piScope).expression == s("pi", in: piScope))

    let sine = try Formula(content: [.sine(argument: [.symbol("x")])])
    let sineResult = try interpreted(sine)
    #expect(sineResult.expression == .sine(try s("x")))
    #expect(try sineResult.sourceMap.ranges(for: [], in: sine, scope: defaultScope).count == 1)
    let sineArgument = try #require(sineResult.sourceMap.ranges(
        for: [.operand], in: sine, scope: defaultScope
    ).first)
    #expect(sineArgument.selection.lower.address.path == [.item(0), .sineArgument])

    let cosine = try Formula(content: [.cosine(argument: [.pi])])
    #expect(try interpreted(cosine).expression == .cosine(.pi))

    let squareRootTwo = try Formula(content: [.squareRoot(radicand: [.number("2")])])
    #expect(try interpreted(squareRootTwo).expression == .unary(.squareRoot, try n("2")))

    let composite = try Formula(content: [
        .sine(argument: [.symbol("x")]), .operation("+"), .number("1"),
    ])
    #expect(try interpreted(composite).expression == .binary(.add, .sine(try s("x")), try n("1")))

    let ordinarySin = try Formula(content: [.symbol("sin")])
    #expect(try interpreted(ordinarySin).expression == s("sin"))
    let operationSin = try Formula(content: [.operation("sin"), .group(delimiter: .parentheses, content: [.symbol("x")])])
    #expect(try failed(operationSin).category == .ambiguous)

    let genericCall = try Formula(content: [.symbol("f"), .group(delimiter: .parentheses, content: [.symbol("x")])])
    let fScope = try defaultScope.addingDeclaration(named: "f").scope
    #expect(try failed(genericCall, in: fScope).category == .ambiguous)
}

@Test func keyboardBuiltInFunctionTemplatesRetainTheirTypedSemanticInterpretation() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    for function in [FormulaFunction.sine, .cosine, .tangent, .exponential, .naturalLog, .absoluteValue] {
        let template = try FormulaTemplate(kind: .application(function), branches: [
            .init(.argument, content: [.symbol("x")]),
        ])
        let formula = try Formula(content: [.template(template)])
        let result = try interpreted(formula, in: scope)
        switch (function, result.expression) {
        case (.sine, .sine(.symbol(let symbol))), (.cosine, .cosine(.symbol(let symbol))),
             (.tangent, .tangent(.symbol(let symbol))),
             (.exponential, .exponential(.symbol(let symbol))),
             (.naturalLog, .naturalLogarithm(.symbol(let symbol))),
             (.absoluteValue, .absoluteValue(.symbol(let symbol))):
            #expect(symbol.declarationIdentity == declaration.identity)
        default:
            Issue.record("Keyboard function templates must lower through their typed real-function semantics")
        }
        #expect(try result.sourceMap.ranges(for: [.operand], in: formula, scope: scope).count == 1)
    }
}

@Test func keyboardBaseLogarithmTemplateLowersBothBranchesWithSourcePaths() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let template = try FormulaTemplate(kind: .logarithmWithBase, branches: [
        .init(.lower, content: [.number("2")]),
        .init(.argument, content: [.symbol("x")]),
    ])
    let formula = try Formula(content: [.template(template)])
    let result = try interpreted(formula, in: scope)
    #expect(result.expression == .logarithm(base: try n("2"), argument: .symbol(try scope.symbol(for: declaration))))
    #expect(try result.sourceMap.ranges(for: [.leftOperand], in: formula, scope: scope).count == 1)
    #expect(try result.sourceMap.ranges(for: [.rightOperand], in: formula, scope: scope).count == 1)
}

@Test func keyboardFloorAndCeilingTemplatesLowerToTypedRealExpressions() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let symbol = try scope.symbol(for: declaration)
    for (function, expected) in [(FormulaFunction.floor, Expr.floor(.symbol(symbol))), (.ceiling, .ceiling(.symbol(symbol)))] {
        let template = try FormulaTemplate(kind: .application(function), branches: [
            .init(.argument, content: [.symbol("x")]),
        ])
        let formula = try Formula(content: [.template(template)])
        let result = try interpreted(formula, in: scope)
        #expect(result.expression == expected)
        #expect(try result.sourceMap.ranges(for: [.operand], in: formula, scope: scope).count == 1)
    }
}

@Test func keyboardSignTemplateLowersToTypedRealExpression() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let symbol = try scope.symbol(for: declaration)
    let template = try FormulaTemplate(kind: .application(.sign), branches: [
        .init(.argument, content: [.symbol("x")]),
    ])
    let formula = try Formula(content: [.template(template)])
    let result = try interpreted(formula, in: scope)
    #expect(result.expression == .sign(.symbol(symbol)))
    #expect(try result.sourceMap.ranges(for: [.operand], in: formula, scope: scope).count == 1)
}

@Test func keyboardMinimumAndMaximumTemplatesLowerBothTypedBranches() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let symbol = try scope.symbol(for: declaration)
    for (function, expected) in [
        (FormulaFunction.minimum, Expr.minimum(.symbol(symbol), .number(try ExactNumber(numerator: 1)))),
        (.maximum, Expr.maximum(.symbol(symbol), .number(try ExactNumber(numerator: 1)))),
    ] {
        let template = try FormulaTemplate(kind: .application(function), branches: [
            .init(.component(0), content: [.symbol("x")]),
            .init(.component(1), content: [.number("1")]),
        ])
        let formula = try Formula(content: [.template(template)])
        let result = try interpreted(formula, in: scope)
        #expect(result.expression == expected)
        #expect(try result.sourceMap.ranges(for: [.leftOperand], in: formula, scope: scope).count == 1)
        #expect(try result.sourceMap.ranges(for: [.rightOperand], in: formula, scope: scope).count == 1)
    }
}

@Test func keyboardArctangentTemplateLowersToTypedRealExpression() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let symbol = try scope.symbol(for: declaration)
    let template = try FormulaTemplate(kind: .application(.arctangent), branches: [
        .init(.argument, content: [.symbol("x")]),
    ])
    let result = try interpreted(Formula(content: [.template(template)]), in: scope)
    #expect(result.expression == .arctangent(.symbol(symbol)))
}

@Test func keyboardHyperbolicTangentTemplateLowersToTypedRealExpression() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let symbol = try scope.symbol(for: declaration)
    let template = try FormulaTemplate(kind: .application(.hyperbolicTangent), branches: [
        .init(.argument, content: [.symbol("x")]),
    ])
    #expect(try interpreted(Formula(content: [.template(template)]), in: scope).expression == .hyperbolicTangent(.symbol(symbol)))
}

@Test func keyboardHyperbolicSineAndCosineTemplatesLowerToTypedRealExpressions() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let symbol = try scope.symbol(for: declaration)
    for (function, expected) in [(FormulaFunction.hyperbolicSine, Expr.hyperbolicSine(.symbol(symbol))), (.hyperbolicCosine, .hyperbolicCosine(.symbol(symbol)))] {
        let template = try FormulaTemplate(kind: .application(function), branches: [
            .init(.argument, content: [.symbol("x")]),
        ])
        #expect(try interpreted(Formula(content: [.template(template)]), in: scope).expression == expected)
    }
}

@Test func typedComparisonsAndAllOfInterpretOnlyAsConditions() throws {
    let x = try s("x")
    let y = try s("y")
    let zero = try n("0")
    let one = try n("1")
    let fixtures: [(FormulaComparisonOperator, ComparisonRelation, [FormulaNode], [FormulaNode])] = [
        (.equal, .equal, [.symbol("x")], [.number("1")]),
        (.notEqual, .notEqual, [.symbol("x")], [.number("0")]),
        (.lessThan, .lessThan, [.symbol("x")], [.symbol("y")]),
        (.lessThanOrEqual, .lessThanOrEqual, [.symbol("x")], [.number("1")]),
        (.greaterThan, .greaterThan, [.symbol("x")], [.number("0")]),
        (.greaterThanOrEqual, .greaterThanOrEqual, [.symbol("x")], [.number("0")]),
    ]
    for (formulaOperator, semanticRelation, lhs, rhs) in fixtures {
        let formula = try Formula(content: [
            .condition(.comparison(formulaOperator, lhs: lhs, rhs: rhs)),
        ])
        let result = try interpretedCondition(formula)
        let expectedLeft: Expr = lhs == [.symbol("x")] ? x : lhs == [.symbol("y")] ? y : zero
        let expectedRight: Expr = rhs == [.number("1")] ? one : rhs == [.number("0")] ? zero : y
        #expect(result.condition == .comparison(semanticRelation, expectedLeft, expectedRight))
        #expect(result.basis == formula.basis)
        #expect(result.scopeBasis == defaultScope.basis)
    }

    let mappedComparison = try Formula(content: [
        .condition(.comparison(.lessThan, lhs: [.symbol("x")], rhs: [.symbol("y")])),
    ])
    let mappedResult = try interpretedCondition(mappedComparison)
    #expect(try mappedResult.sourceMap.ranges(
        for: [.comparisonOperator], in: mappedComparison, scope: defaultScope
    ).count == 1)
    let lhsRange = try #require(mappedResult.sourceMap.ranges(
        for: [.comparisonLeftExpression], in: mappedComparison, scope: defaultScope
    ).first)
    let rhsRange = try #require(mappedResult.sourceMap.ranges(
        for: [.comparisonRightExpression], in: mappedComparison, scope: defaultScope
    ).first)
    #expect(lhsRange.selection.lower.address.path == [.item(0), .conditionLeft])
    #expect(rhsRange.selection.lower.address.path == [.item(0), .conditionRight])

    let conjunction = try Formula(content: [
        .condition(.allOf([
            .condition(.comparison(.greaterThan, lhs: [.symbol("x")], rhs: [.number("0")])),
            .condition(.comparison(.lessThan, lhs: [.symbol("x")], rhs: [.number("1")])),
        ])),
    ])
    let conjunctionResult = try interpretedCondition(conjunction)
    #expect(conjunctionResult.condition == .allOf([
        .comparison(.greaterThan, x, zero),
        .comparison(.lessThan, x, one),
    ]))
    #expect(try conjunctionResult.sourceMap.ranges(
        for: [.allOfCondition(1)], in: conjunction, scope: defaultScope
    ).count == 1)
    #expect(try conjunctionResult.sourceMap.ranges(
        for: [.allOfCondition(1), .comparisonOperator], in: conjunction, scope: defaultScope
    ).count == 1)

    let emptyConjunction = try Formula(content: [.condition(.allOf([]))])
    #expect(try interpretedCondition(emptyConjunction).condition == .allOf([]))
    let repeated = try Formula(content: [.condition(.allOf([
        .condition(.comparison(.greaterThan, lhs: [.symbol("x")], rhs: [.number("0")])),
        .condition(.comparison(.greaterThan, lhs: [.symbol("x")], rhs: [.number("0")])),
    ]))])
    let repeatedCondition = try interpretedCondition(repeated).condition
    #expect(repeatedCondition == .allOf([
        .comparison(.greaterThan, x, zero), .comparison(.greaterThan, x, zero),
    ]))
}

@Test func isDefinedMapsItsExpressionAndConditionOnlySymbols() throws {
    let formula = try Formula(content: [
        .condition(.isDefined([
            .fraction(numerator: [.number("1")], denominator: [.symbol("z")]),
        ])),
    ])
    var scope = defaultScope
    let (withZ, zDeclaration) = try scope.addingDeclaration(named: "z")
    scope = withZ
    let result = try interpretedCondition(formula, in: scope)
    guard case .isDefined(.binary(.divide, .number, .symbol(let z))) = result.condition else {
        Issue.record("Expected isDefined around the structural fraction expression")
        return
    }
    #expect(z.declarationIdentity == zDeclaration.identity)
    #expect(try result.condition.symbols() == [z])
    #expect(try result.sourceMap.ranges(
        for: [.isDefinedExpression], in: formula, scope: scope
    ).count == 1)
    let fractionArgument = try #require(result.sourceMap.ranges(
        for: [.isDefinedExpression, .rightOperand], in: formula, scope: scope
    ).first)
    #expect(fractionArgument.selection.lower.address.path == [.item(0), .conditionExpression, .item(0), .denominator])
}

@Test func expectedInterpretationKindRejectsImplicitBooleanAndConditionCoercion() throws {
    let comparison = try Formula(content: [
        .condition(.comparison(.equal, lhs: [.symbol("x")], rhs: [.number("1")])),
    ])
    guard case .failure(let exprFailure) = comparison.interpret(as: .expression, in: defaultScope) else {
        Issue.record("Condition notation must not be returned as Expr")
        return
    }
    #expect(exprFailure.category == .typeMismatch)
    #expect(exprFailure.reason == .expectedExpression)

    let arithmetic = try Formula(content: [.symbol("x"), .operation("+"), .number("1")])
    guard case .failure(let conditionFailure) = arithmetic.interpret(as: .condition, in: defaultScope) else {
        Issue.record("Ordinary Expr must not become a truth-valued Condition")
        return
    }
    #expect(conditionFailure.category == .typeMismatch)
    #expect(conditionFailure.reason == .expectedCondition)

    let ordinaryPi = try Formula(content: [.symbol("pi")])
    let piScope = try defaultScope.addingDeclaration(named: "pi").scope
    #expect(try interpreted(ordinaryPi, in: piScope).expression == s("pi", in: piScope))
}

@Test func conditionAndExpressionKeepUndefinedMathAsStructureAndValidateSourceBases() throws {
    let division = try Formula(content: [.fraction(numerator: [.number("1")], denominator: [.number("0")])])
    #expect(try interpreted(division).expression == .binary(.divide, try n("1"), try n("0")))

    let negativeRoot = try Formula(content: [
        .squareRoot(radicand: [.operation("-"), .number("1")]),
    ])
    #expect(try interpreted(negativeRoot).expression == .unary(.squareRoot, .unary(.negate, try n("1"))))

    let formula = try Formula(content: [
        .condition(.comparison(.notEqual, lhs: [.symbol("x")], rhs: [.symbol("z")])),
    ])
    var scope = defaultScope
    scope = try scope.addingDeclaration(named: "z").scope
    let result = try interpretedCondition(formula, in: scope)
    #expect(try result.condition.symbols().map(\.name) == ["x", "z"])
    #expect(result.sourceMap.entries.allSatisfy {
        $0.range.basis == formula.basis &&
        $0.range.selection.lower.basis == formula.basis &&
        $0.range.selection.upper.basis == formula.basis &&
        (try? formula.position(at: $0.range.selection.lower.address)) == $0.range.selection.lower &&
        (try? formula.position(at: $0.range.selection.upper.address)) == $0.range.selection.upper
    })

    let edited = try Formula(content: [.condition(.allOf([])), .symbol("x")])
    #expect(throws: FormulaSourceMappingError.staleBasis) {
        _ = try result.sourceMap.ranges(for: [], in: edited, scope: scope)
    }
    let nextScope = try scope.addingDeclaration(named: "w").scope
    #expect(!result.isCurrent(for: formula, in: nextScope))
    #expect(throws: FormulaSourceMappingError.staleScopeBasis) {
        _ = try result.sourceMap.ranges(for: [], in: formula, scope: nextScope)
    }
}

@Test func typedNotationBranchesRemainEditableAndConditionChildrenStayTyped() throws {
    let sine = try Formula(content: [.sine(argument: [.symbol("x")])])
    let sineEnd = try sine.position(at: FormulaAddress(
        path: [.item(0), .sineArgument], location: .sequenceGap(1)
    ))
    let editedSine = try sine.apply(.insert([.operation("+"), .number("1")], at: sineEnd)).formula
    #expect(editedSine.content == [.sine(argument: [.symbol("x"), .operation("+"), .number("1")])])
    #expect(try interpreted(editedSine).expression == .sine(.binary(.add, try s("x"), try n("1"))))

    let conjunction = try Formula(content: [.condition(.allOf([
        .condition(.comparison(.greaterThan, lhs: [.symbol("x")], rhs: [.number("0")])),
    ]))])
    let insertion = try conjunction.position(at: FormulaAddress(
        path: [.item(0), .conditionItems], location: .sequenceGap(1)
    ))
    let originalBasis = conjunction.basis
    #expect(throws: FormulaError.invalidNotation("allOf children must be explicit condition nodes")) {
        _ = try conjunction.apply(.insert([.number("2")], at: insertion))
    }
    #expect(conjunction.basis == originalBasis)
}

@Test func incompleteTypedBuiltinsAndConditionsHaveSourceMappedDiagnostics() throws {
    let emptySine = try Formula(content: [.sine(argument: [])])
    let sineFailure = try failed(emptySine)
    #expect(sineFailure.category == .incomplete)
    #expect(sineFailure.reason == .missingOperand)
    #expect(sineFailure.source.selection.lower.address.path == [.item(0), .sineArgument])

    let emptyComparison = try Formula(content: [
        .condition(.comparison(.equal, lhs: [.symbol("x")], rhs: [])),
    ])
    guard case .failure(let conditionFailure) = emptyComparison.interpret(as: .condition, in: defaultScope) else {
        Issue.record("An empty comparison side must remain incomplete")
        return
    }
    #expect(conditionFailure.category == .incomplete)
    #expect(conditionFailure.reason == .missingOperand)
    #expect(conditionFailure.source.selection.lower.address.path == [.item(0), .conditionRight])

    let slotCondition = try Formula(content: [
        .condition(.comparison(.lessThan, lhs: [.symbol("x")], rhs: [.slot(role: .generic, content: [])])),
    ])
    guard case .failure(let slotFailure) = slotCondition.interpret(as: .condition, in: defaultScope) else {
        Issue.record("An empty comparison slot must remain incomplete")
        return
    }
    #expect(slotFailure.category == .incomplete)
    #expect(slotFailure.reason == .emptySlot)
    #expect(slotFailure.source.selection.lower.address.path == [.item(0), .conditionRight, .item(0), .slotContent])

    #expect(throws: FormulaError.invalidNotation("allOf children must be explicit condition nodes")) {
        _ = try Formula(content: [.condition(.allOf([.number("1")]))])
    }
}

@Test func implicitMultiplicationPowerCubeAndIndexedRootsAndUnicodeOperatorsInterpret() throws {
    let coefficientAndGroup = try Formula(content: [
        .number("2"), .symbol("x"),
        .operation("−"),
        .group(delimiter: .parentheses, content: [.symbol("a"), .typedOperation(.add), .number("1")]),
        .group(delimiter: .parentheses, content: [.symbol("b"), .operation("÷"), .number("2")]),
    ])
    let result = try interpreted(coefficientAndGroup)
    let expected = Expr.binary(
        .subtract,
        .binary(.multiply, try n("2"), try s("x")),
        .binary(
            .multiply,
            .binary(.add, try s("a"), try n("1")),
            .binary(.divide, try s("b"), try n("2"))
        )
    )
    #expect(result.expression == expected)

    let powerSquare = try Formula(content: [
        .template(try FormulaTemplate(kind: .power(.square), branches: [
            .init(.base, content: [.symbol("x")]),
        ])),
    ])
    #expect(try interpreted(powerSquare).expression == .binary(.power, try s("x"), try n("2")))

    let cubeRoot = try Formula(content: [
        .template(try FormulaTemplate(kind: .cubeRoot, branches: [
            .init(.radicand, content: [.symbol("x")]),
        ])),
    ])
    #expect(try interpreted(cubeRoot).expression == .binary(.power, try s("x"), .binary(.divide, try n("1"), try n("3"))))

    let indexedRoot = try Formula(content: [
        .template(try FormulaTemplate(kind: .indexedRoot, branches: [
            .init(.rootIndex, content: [.number("4")]),
            .init(.radicand, content: [.symbol("y")]),
        ])),
    ])
    #expect(try interpreted(indexedRoot).expression == .binary(.power, try s("y"), .binary(.divide, try n("1"), try n("4"))))
}

@Test func linearComparisonsKeepOperatorAndNestedOperandSourceRanges() throws {
    let fraction = FormulaNode.fraction(numerator: [.number("1")], denominator: [.number("2")])
    let formula = try Formula(content: [.symbol("y"), .typedOperation(.lessThanOrEqual), fraction])
    let structured = try Formula(content: [.condition(.comparison(.lessThanOrEqual, lhs: [.symbol("y")], rhs: [fraction]))])
    let result = try interpretedCondition(formula)
    #expect(try result.condition == interpretedCondition(structured).condition)
    let operators = try result.sourceMap.ranges(for: [.comparisonOperator], in: formula, scope: defaultScope)
    let op = try #require(operators.first)
    #expect(op.selection.lower.address == .init(location: .sequenceGap(1)))
    #expect(op.selection.upper.address == .init(location: .sequenceGap(2)))
    let numerator = try result.sourceMap.ranges(for: [.comparisonRightExpression, .leftOperand], in: formula, scope: defaultScope)
    #expect(numerator.contains { $0.selection.lower.address.path == [.item(2), .numerator] })
    guard case .failure(let wrongKind) = formula.interpret(as: .expression, in: defaultScope) else {
        Issue.record("Comparison must not be accepted as an arithmetic expression")
        return
    }
    #expect(wrongKind.reason == .expectedExpression)
}

@Test func twoMonotoneLinearRelationsUseAdjacentOperandsAndPreserveTheirSources() throws {
    let ratio = FormulaNode.fraction(numerator: [.symbol("x")], denominator: [.number("2")])
    let formula = try Formula(content: [.number("0"), .typedOperation(.lessThan), ratio,
        .typedOperation(.lessThanOrEqual), .number("1")])
    let result = try interpretedCondition(formula)
    let middle = Expr.binary(.divide, try s("x"), try n("2"))
    #expect(result.condition == .allOf([
        .comparison(.lessThan, try n("0"), middle), .comparison(.lessThanOrEqual, middle, try n("1")),
    ]))

    let map = result.sourceMap
    let root = try #require(map.ranges(for: [], in: formula, scope: defaultScope).first)
    #expect(root.selection.lower.address.location == .sequenceGap(0))
    #expect(root.selection.upper.address.location == .sequenceGap(5))
    for i in 0...1 {
        let part = try #require(map.ranges(for: [.allOfCondition(i)], in: formula, scope: defaultScope).first)
        #expect(part.selection.lower.address.location == .sequenceGap(i * 2))
        #expect(part.selection.upper.address.location == .sequenceGap(i * 2 + 3))
        let op = try #require(map.ranges(for: [.allOfCondition(i), .comparisonOperator],
                                        in: formula, scope: defaultScope).first)
        #expect(op.selection.lower.address.location == .sequenceGap(i * 2 + 1))
        #expect(op.selection.upper.address.location == .sequenceGap(i * 2 + 2))
    }

    let firstUse = try map.ranges(for: [.allOfCondition(0), .comparisonRightExpression],
                                 in: formula, scope: defaultScope)
    let secondUse = try map.ranges(for: [.allOfCondition(1), .comparisonLeftExpression],
                                  in: formula, scope: defaultScope)
    #expect(!firstUse.isEmpty && firstUse == secondUse)
    let firstNumerator = try map.ranges(for: [.allOfCondition(0), .comparisonRightExpression, .leftOperand],
                                       in: formula, scope: defaultScope)
    let secondNumerator = try map.ranges(for: [.allOfCondition(1), .comparisonLeftExpression, .leftOperand],
                                        in: formula, scope: defaultScope)
    #expect(firstNumerator == secondNumerator)
    #expect(firstNumerator.contains { $0.selection.lower.address.path == [.item(2), .numerator] })
    #expect(try failed(formula).reason == .expectedExpression)

    let decreasing = try Formula(content: [.number("3"), .typedOperation(.greaterThanOrEqual), .symbol("x"),
        .typedOperation(.greaterThan), .number("0")])
    #expect(try interpretedCondition(decreasing).condition == .allOf([
        .comparison(.greaterThanOrEqual, try n("3"), try s("x")),
        .comparison(.greaterThan, try s("x"), try n("0")),
    ]))
}

@Test func unsupportedAndIncompleteLinearRelationsStayRejected() throws {
    let lt = FormulaNode.typedOperation(.lessThan)
    let n0 = FormulaNode.number("0"), n1 = FormulaNode.number("1"), x = FormulaNode.symbol("x")
    for (nodes, gap) in [([x, lt], 2), ([lt, x, lt, n1], 0), ([n0, lt, lt, n1], 2), ([n0, lt, x, lt], 4)] {
        let formula = try Formula(content: nodes)
        guard case .failure(let missing) = formula.interpret(as: .condition, in: defaultScope) else {
            Issue.record("Expected missing operand"); continue
        }
        #expect(missing.category == .incomplete && missing.reason == .missingOperand)
        #expect(missing.source.selection.lower.address == .init(location: .sequenceGap(gap)))
        #expect(missing.source.selection.upper.address == .init(location: .sequenceGap(gap)))
    }
    for nodes in [
        [n0, lt, x, .typedOperation(.greaterThan), n1],
        [n0, lt, x, .typedOperation(.equal), n1],
        [n0, .typedOperation(.notEqual), x, lt, n1],
        [n0, lt, x, lt, n1, lt, .number("2")],
    ] {
        let formula = try Formula(content: nodes)
        guard case .failure(let unsupported) = formula.interpret(as: .condition, in: defaultScope) else {
            Issue.record("Expected unsupported chain"); continue
        }
        #expect(unsupported.category == .unsupported && unsupported.reason == .unsupportedOperation("chained comparison"))
    }
}
