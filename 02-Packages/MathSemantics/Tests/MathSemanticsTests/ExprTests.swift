import MathSemantics
import Testing

@Test func exactIntegerAndDecimalValuesNormalizeWithoutFloatingPoint() throws {
    let integer = try ExactNumber(decimalLexeme: "12")
    let decimal = try ExactNumber(decimalLexeme: "1.250")

    #expect(integer.numerator == 12)
    #expect(integer.denominator == 1)
    #expect(decimal.numerator == 5)
    #expect(decimal.denominator == 4)
}

@Test func rationalConstructionRejectsZeroDenominatorAndNormalizesSign() throws {
    let rational = try ExactNumber(numerator: 6, denominator: -8)
    #expect(rational.numerator == -3)
    #expect(rational.denominator == 4)

    let minimumRatio = try ExactNumber(numerator: .min, denominator: .min)
    #expect(minimumRatio.numerator == 1)
    #expect(minimumRatio.denominator == 1)

    #expect(throws: MathSemanticsConstructionError.zeroDenominator) {
        _ = try ExactNumber(numerator: 1, denominator: 0)
    }
    #expect(throws: MathSemanticsConstructionError.numberOutOfRange) {
        _ = try ExactNumber(numerator: .min, denominator: -1)
    }
}

@Test func expressionCanRepresentArithmeticFractionRootAndPowerStructure() throws {
    let one = Expr.number(try ExactNumber(decimalLexeme: "1"))
    let two = Expr.number(try ExactNumber(decimalLexeme: "2"))
    let sum = Expr.binary(.add, one, two)
    let fraction = Expr.binary(.divide, sum, two)
    let root = Expr.unary(.squareRoot, fraction)
    let power = Expr.binary(.power, root, two)

    guard case .binary(.power, .unary(.squareRoot, .binary(.divide, .binary(.add, _, _), _)), _) = power else {
        Issue.record("Expected the requested semantic structure to remain explicit")
        return
    }
}

@Test func expressionCanRepresentNaturalLogarithmWithoutApproximatingIt() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    #expect(Expr.naturalLogarithm(.symbol(x)) == .naturalLogarithm(.symbol(x)))
}

@Test func expressionCanRepresentAbsoluteValueWithoutApproximatingIt() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    #expect(Expr.absoluteValue(.symbol(x)) == .absoluteValue(.symbol(x)))
}

@Test func expressionCanRepresentLogarithmWithAnExplicitBase() throws {
    let base = Expr.number(try ExactNumber(numerator: 2))
    let argument = Expr.number(try ExactNumber(numerator: 8))
    #expect(Expr.logarithm(base: base, argument: argument) == .logarithm(base: base, argument: argument))
}

@Test func expressionCanRepresentFloorAndCeilingWithoutEvaluatingThem() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    #expect(Expr.floor(.symbol(x)) == .floor(.symbol(x)))
    #expect(Expr.ceiling(.symbol(x)) == .ceiling(.symbol(x)))
    #expect(try Expr.ceiling(.symbol(x)).symbols(using: .firstStage) == [x])
}

@Test func expressionCanRepresentSignWithoutEvaluatingIt() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    #expect(Expr.sign(.symbol(x)) == .sign(.symbol(x)))
    #expect(try Expr.sign(.symbol(x)).symbols(using: .firstStage) == [x])
}

@Test func expressionCanRepresentMinimumAndMaximumWithoutEvaluatingThem() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let one = Expr.number(try ExactNumber(numerator: 1))
    #expect(Expr.minimum(.symbol(x), one) == .minimum(.symbol(x), one))
    #expect(Expr.maximum(one, .symbol(x)) == .maximum(one, .symbol(x)))
    #expect(try Expr.maximum(one, .symbol(x)).symbols(using: .firstStage) == [x])
}

@Test func expressionCanRepresentArctangentWithoutEvaluatingIt() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    #expect(Expr.arctangent(.symbol(x)) == .arctangent(.symbol(x)))
    #expect(try Expr.arctangent(.symbol(x)).symbols(using: .firstStage) == [x])
}

@Test func expressionCanRepresentHyperbolicTangentWithoutEvaluatingIt() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    #expect(Expr.hyperbolicTangent(.symbol(x)) == .hyperbolicTangent(.symbol(x)))
    #expect(try Expr.hyperbolicTangent(.symbol(x)).symbols(using: .firstStage) == [x])
}

@Test func scopeLookupDistinguishesUnresolvedUniqueAndAmbiguousNames() throws {
    let empty = SymbolScope()
    #expect(empty.lookup(named: "x") == .unresolved)

    let (withX, x1) = try empty.addingDeclaration(named: "x")
    guard case .unique(let firstReference) = withX.lookup(named: "x") else {
        Issue.record("Expected one visible declaration")
        return
    }
    guard case .unique(let repeatedReference) = withX.lookup(named: "x") else {
        Issue.record("Expected the same declaration to resolve again")
        return
    }
    #expect(firstReference == repeatedReference)
    #expect(firstReference.declarationIdentity == x1.identity)
    #expect(firstReference.scopeIdentity == x1.scopeIdentity)

    let (ambiguous, x2) = try withX.addingDeclaration(named: "x")
    #expect(x1 != x2)
    guard case .ambiguous(let candidates) = ambiguous.lookup(named: "x") else {
        Issue.record("Expected duplicate names to remain ambiguous")
        return
    }
    #expect(candidates.map(\.identity) == [x1.identity, x2.identity])
    #expect(ambiguous.identity == withX.identity)
    #expect(ambiguous.basis != withX.basis)

    #expect(throws: MathSemanticsConstructionError.invalidSymbolName) {
        _ = try empty.addingDeclaration(named: "")
    }
}

@Test func equalNamesInDifferentScopesHaveDifferentResolvedIdentities() throws {
    let (scopeA, declarationA) = try SymbolScope().addingDeclaration(named: "x")
    let (scopeB, declarationB) = try SymbolScope().addingDeclaration(named: "x")
    guard case .unique(let x1) = scopeA.lookup(named: "x"),
          case .unique(let x2) = scopeB.lookup(named: "x") else {
        Issue.record("Expected one declaration in each scope")
        return
    }

    #expect(declarationA.name == declarationB.name)
    #expect(scopeA.identity != scopeB.identity)
    #expect(x1 != x2)
    #expect(Expr.symbol(x1) != Expr.symbol(x2))
    #expect(Expr.symbol(x1) == Expr.symbol(x1))
}

@Test func exactDecimalReportsIncompleteAndOutOfRangeLexemesSeparately() throws {
    #expect(throws: MathSemanticsConstructionError.incompleteNumberLexeme) {
        _ = try ExactNumber(decimalLexeme: "12.")
    }
    #expect(throws: MathSemanticsConstructionError.numberOutOfRange) {
        _ = try ExactNumber(decimalLexeme: "9223372036854775808")
    }
}

@Test func piAndBuiltInTrigonometricExpressionsRemainTypedAndUnevaluated() throws {
    let pi = Expr.pi
    let one = Expr.number(try ExactNumber(decimalLexeme: "1"))
    #expect(pi == Expr.pi)
    #expect(pi != one)
    #expect(Expr.sine(.pi) == .sine(.pi))
    #expect(Expr.sine(.pi) != .number(try ExactNumber(decimalLexeme: "0")))
    #expect(Expr.cosine(.pi) == .cosine(.pi))
    #expect(Expr.tangent(.pi) == .tangent(.pi))
    #expect(Expr.exponential(.pi) == .exponential(.pi))
}

@Test func symbolTraversalIncludesBuiltInTangentArguments() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    #expect(try Expr.tangent(.symbol(x)).symbols(using: .firstStage) == [x])
}

@Test func symbolTraversalIncludesBuiltInExponentialArguments() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    #expect(try Expr.exponential(.symbol(x)).symbols(using: .firstStage) == [x])
}

@Test func symbolTraversalVisitsLogarithmBaseBeforeArgument() throws {
    var scope = SymbolScope()
    let baseDeclaration = try scope.addingDeclaration(named: "b")
    scope = baseDeclaration.scope
    let argumentDeclaration = try scope.addingDeclaration(named: "x")
    scope = argumentDeclaration.scope
    let base = try scope.symbol(for: baseDeclaration.declaration)
    let argument = try scope.symbol(for: argumentDeclaration.declaration)

    #expect(try Expr.logarithm(base: .symbol(base), argument: .symbol(argument)).symbols(using: .firstStage) == [base, argument])
}

@Test func naturalLogAndPrincipalArctangentAreTypedUnaryExpressions() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let logarithm = Expr.naturalLogarithm(.symbol(x))
    let arctangent = Expr.arctangent(.symbol(x))

    #expect(logarithm == .naturalLogarithm(.symbol(x)))
    #expect(arctangent == .arctangent(.symbol(x)))
    #expect(try logarithm.symbols() == [x])
    #expect(try arctangent.symbols() == [x])
}

@Test func conditionsAreSeparateOrderedStructuresAndCollectTheirSymbols() throws {
    var scope = SymbolScope()
    scope = try scope.addingDeclaration(named: "x").scope
    scope = try scope.addingDeclaration(named: "y").scope
    scope = try scope.addingDeclaration(named: "z").scope
    guard case .unique(let x) = scope.lookup(named: "x"),
          case .unique(let y) = scope.lookup(named: "y"),
          case .unique(let z) = scope.lookup(named: "z") else {
        Issue.record("Expected unique declared symbols")
        return
    }

    let zero = Expr.number(try ExactNumber(decimalLexeme: "0"))
    let one = Expr.number(try ExactNumber(decimalLexeme: "1"))
    let first = Condition.comparison(.greaterThan, .symbol(x), zero)
    let second = Condition.comparison(.lessThan, .symbol(y), one)
    let joined = Condition.allOf([first, second])
    let conditionOnly = Condition.comparison(.notEqual, .symbol(x), .symbol(z))

    #expect(joined == .allOf([first, second]))
    #expect(Condition.allOf([]) == .allOf([]))
    #expect(try joined.symbols() == [x, y])
    #expect(try conditionOnly.symbols() == [x, z])
    #expect(try Expr.symbol(x).symbols() == [x])
    #expect(try Condition.isDefined(.binary(.divide, .symbol(x), zero)).symbols() == [x])
}

@Test func undefinedMathematicalFormsRemainStructurallyConstructible() throws {
    let one = Expr.number(try ExactNumber(decimalLexeme: "1"))
    let zero = Expr.number(try ExactNumber(decimalLexeme: "0"))
    let negativeOne = Expr.unary(.negate, one)

    #expect(Expr.binary(.divide, one, zero) == .binary(.divide, one, zero))
    #expect(Expr.unary(.squareRoot, negativeOne) == .unary(.squareRoot, negativeOne))
    #expect(throws: MathSemanticsConstructionError.zeroDenominator) {
        _ = try ExactNumber(numerator: 1, denominator: 0)
    }
}
