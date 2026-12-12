@testable import MathSemantics
import Testing

@Test func validationAcceptsNestedExpressionAndConditionReferencesFromTheScope() throws {
    var scope = SymbolScope()
    scope = try scope.addingDeclaration(named: "x").scope
    scope = try scope.addingDeclaration(named: "y").scope
    scope = try scope.addingDeclaration(named: "z").scope
    guard case .unique(let x) = scope.lookup(named: "x"),
          case .unique(let y) = scope.lookup(named: "y"),
          case .unique(let z) = scope.lookup(named: "z") else {
        Issue.record("Expected one declaration for each test symbol")
        return
    }

    let one = Expr.number(try ExactNumber(numerator: 1))
    let expression = Expr.binary(
        .add,
        .symbol(x),
        .binary(.multiply, .symbol(y), .symbol(x))
    )
    try scope.validate(expression)
    #expect(try expression.symbols() == [x, y, x])

    let condition = Condition.allOf([
        .comparison(.notEqual, .symbol(x), .symbol(z)),
        .isDefined(.binary(.divide, .symbol(y), one)),
    ])
    try scope.validate(condition)
    #expect(try condition.symbols() == [x, z, y])
}

@Test func validationDistinguishesForeignScopeFromMissingDeclaration() throws {
    let (sourceScope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    guard case .unique(let foreignReference) = sourceScope.lookup(named: "x") else {
        Issue.record("Expected a resolved source reference")
        return
    }

    let targetScope = SymbolScope()
    let foreign = MathSemanticsValidationError.invalidReference(
        MathSemanticsInvalidReference(
            reason: .foreignScope,
            targetScopeIdentity: targetScope.identity,
            referenceScopeIdentity: sourceScope.identity,
            declarationIdentity: declaration.identity
        )
    )
    #expect(throws: foreign) {
        try targetScope.validate(.symbol(foreignReference))
    }

    let missing = MathSemanticsValidationError.invalidReference(
        MathSemanticsInvalidReference(
            reason: .missingDeclaration,
            targetScopeIdentity: targetScope.identity,
            referenceScopeIdentity: targetScope.identity,
            declarationIdentity: declaration.identity
        )
    )
    #expect(throws: missing) {
        try targetScope.validateReference(
            scopeIdentity: targetScope.identity,
            declarationIdentity: declaration.identity,
            declarationIdentities: []
        )
    }
}

@Test func scopeCanCreateAReferenceFromAnExactRestoredDeclarationHandle() throws {
    var original = SymbolScope()
    let first = try original.addingDeclaration(named: "x")
    original = first.scope
    let second = try original.addingDeclaration(named: "x")
    let restoredFirst = try second.scope.symbol(for: first.declaration)
    let restoredSecond = try second.scope.symbol(for: second.declaration)

    #expect(restoredFirst.name == restoredSecond.name)
    #expect(restoredFirst != restoredSecond)
    guard case .ambiguous(let declarations) = second.scope.lookup(named: "x") else {
        Issue.record("Exact declaration references must not weaken ambiguous name lookup")
        return
    }
    #expect(declarations.count == 2)
    try second.scope.validate(.binary(.add, .symbol(restoredFirst), .symbol(restoredSecond)))

    let otherScope = SymbolScope()
    #expect(throws: MathSemanticsValidationError.self) {
        try otherScope.symbol(for: first.declaration)
    }
}

@Test func validationChecksExpressionDepthAndTotalNodeCountAtBoundaries() throws {
    func nestedNegation(depth: Int) -> Expr {
        precondition(depth > 0)
        var expression = Expr.pi
        for _ in 1..<depth {
            expression = .unary(.negate, expression)
        }
        return expression
    }

    let scope = SymbolScope()
    let depthTen = MathSemanticsResourceBudget(maximumExpressionDepth: 10)
    try scope.validate(nestedNegation(depth: 10), using: depthTen)
    let depthFailure = MathSemanticsValidationError.resourceLimitExceeded(
        MathSemanticsResourceLimitExceeded(
            limit: .expressionDepth,
            maximum: 10,
            observedAtLeast: 11
        )
    )
    #expect(throws: depthFailure) {
        try scope.validate(nestedNegation(depth: 11), using: depthTen)
    }

    let defaults = MathSemanticsResourceBudget.firstStage
    try scope.validate(nestedNegation(depth: 10), using: defaults)
    try scope.validate(nestedNegation(depth: 100), using: defaults)
    try scope.validate(nestedNegation(depth: Int(defaults.maximumExpressionDepth)), using: defaults)
    #expect(throws: MathSemanticsValidationError.self) {
        try scope.validate(nestedNegation(depth: Int(defaults.maximumExpressionDepth + 1)), using: defaults)
    }

    let exactNodeLimit = MathSemanticsResourceBudget(maximumSemanticNodeCount: 3)
    let threeNodes = Expr.binary(
        .add,
        .pi,
        .number(try ExactNumber(numerator: 1))
    )
    try scope.validate(threeNodes, using: exactNodeLimit)
    let fourNodeFailure = MathSemanticsValidationError.resourceLimitExceeded(
        MathSemanticsResourceLimitExceeded(
            limit: .semanticNodeCount,
            maximum: 3,
            observedAtLeast: 4
        )
    )
    #expect(throws: fourNodeFailure) {
        try scope.validate(.unary(.negate, threeNodes), using: exactNodeLimit)
    }
}

@Test func validationBoundsConditionDepthAndScopeDeclarationCount() throws {
    func nestedCondition(depth: Int) -> Condition {
        precondition(depth > 0)
        var condition = Condition.isDefined(.pi)
        for _ in 1..<depth {
            condition = .allOf([condition])
        }
        return condition
    }

    let scope = SymbolScope()
    let depthLimit = MathSemanticsResourceBudget(maximumConditionDepth: 10)
    try scope.validate(nestedCondition(depth: 10), using: depthLimit)
    let conditionFailure = MathSemanticsValidationError.resourceLimitExceeded(
        MathSemanticsResourceLimitExceeded(
            limit: .conditionDepth,
            maximum: 10,
            observedAtLeast: 11
        )
    )
    #expect(throws: conditionFailure) {
        try scope.validate(nestedCondition(depth: 11), using: depthLimit)
    }

    try scope.validate(nestedCondition(depth: 10), using: .firstStage)
    try scope.validate(nestedCondition(depth: 100), using: .firstStage)
    try scope.validate(nestedCondition(depth: Int(MathSemanticsResourceBudget.firstStage.maximumConditionDepth)), using: .firstStage)
    #expect(throws: MathSemanticsValidationError.self) {
        try scope.validate(
            nestedCondition(depth: Int(MathSemanticsResourceBudget.firstStage.maximumConditionDepth + 1)),
            using: .firstStage
        )
    }

    var exactLimitScope = SymbolScope()
    exactLimitScope = try exactLimitScope.addingDeclaration(named: "x").scope
    exactLimitScope = try exactLimitScope.addingDeclaration(named: "y").scope
    let scopeBudget = MathSemanticsResourceBudget(maximumScopeDeclarationCount: 2)
    try exactLimitScope.validate(.pi, using: scopeBudget)

    let overLimitScope = try exactLimitScope.addingDeclaration(named: "z").scope
    let scopeFailure = MathSemanticsValidationError.resourceLimitExceeded(
        MathSemanticsResourceLimitExceeded(
            limit: .scopeDeclarationCount,
            maximum: 2,
            observedAtLeast: 3
        )
    )
    #expect(throws: scopeFailure) {
        try overLimitScope.validate(.pi, using: scopeBudget)
    }
}

@Test func validationChecksDeclarationAndSymbolDisplayNameBoundariesWithoutUsingNamesAsIdentity() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "abcd")
    let budget = MathSemanticsResourceBudget(maximumDisplayNameLength: 4)
    guard case .unique(let reference) = scope.lookup(named: "abcd") else {
        Issue.record("Expected the exact-limit declaration to resolve")
        return
    }
    try scope.validate(.symbol(reference), using: budget)

    let nameFailure = MathSemanticsValidationError.resourceLimitExceeded(
        MathSemanticsResourceLimitExceeded(
            limit: .displayNameLength,
            maximum: 4,
            observedAtLeast: 5
        )
    )
    let (tooLongScope, _) = try SymbolScope().addingDeclaration(named: "abcde")
    #expect(throws: nameFailure) {
        try tooLongScope.validate(.pi, using: budget)
    }
    #expect(reference.name == declaration.name)
}

@Test func numericLexemeLengthIsRejectedBeforeDecimalParsing() throws {
    let budget = MathSemanticsResourceBudget(maximumNumericLexemeLength: 4)
    let atLimit = try ExactNumber(decimalLexeme: "0001", using: budget)
    let one = try ExactNumber(numerator: 1)
    #expect(atLimit == one)

    let failure = MathSemanticsConstructionError.resourceLimitExceeded(
        MathSemanticsResourceLimitExceeded(
            limit: .numericLexemeLength,
            maximum: 4,
            observedAtLeast: 5
        )
    )
    #expect(throws: failure) {
        _ = try ExactNumber(decimalLexeme: "00001", using: budget)
    }
}

@Test func symbolTraversalIsIterativeOrderedAndPreservesRepeatedReferences() throws {
    var scope = SymbolScope()
    scope = try scope.addingDeclaration(named: "x").scope
    scope = try scope.addingDeclaration(named: "y").scope
    guard case .unique(let x) = scope.lookup(named: "x"),
          case .unique(let y) = scope.lookup(named: "y") else {
        Issue.record("Expected unique test declarations")
        return
    }

    var expression = Expr.symbol(x)
    let additions = 3_000
    for index in 0..<additions {
        expression = .binary(.add, expression, .symbol(index.isMultiple(of: 2) ? y : x))
    }

    let budget = MathSemanticsResourceBudget(
        maximumExpressionDepth: 4_000,
        maximumSemanticNodeCount: UInt(additions * 2 + 1)
    )
    let symbols = try expression.symbols(using: budget)
    #expect(symbols.count == additions + 1)
    #expect(symbols.first == x)
    #expect(symbols.dropFirst().enumerated().allSatisfy { index, symbol in
        symbol == (index.isMultiple(of: 2) ? y : x)
    })
    try scope.validate(expression, using: budget)

    let oneNodeShort = MathSemanticsResourceBudget(
        maximumExpressionDepth: 4_000,
        maximumSemanticNodeCount: UInt(additions * 2)
    )
    #expect(throws: MathSemanticsResourceLimitExceeded.self) {
        _ = try expression.symbols(using: oneNodeShort)
    }
}

@Test func equalityIsStructuralAndDoesNotImplyMathematicalEquivalence() throws {
    let (scopeA, _) = try SymbolScope().addingDeclaration(named: "x")
    let (scopeB, _) = try SymbolScope().addingDeclaration(named: "x")
    guard case .unique(let xA) = scopeA.lookup(named: "x"),
          case .unique(let xB) = scopeB.lookup(named: "x") else {
        Issue.record("Expected one same-named declaration in each scope")
        return
    }

    let one = Expr.number(try ExactNumber(numerator: 1))
    let two = Expr.number(try ExactNumber(numerator: 2))
    let sum = Expr.binary(.add, .symbol(xA), one)
    #expect(sum == Expr.binary(.add, .symbol(xA), one))
    #expect(Expr.binary(.add, .symbol(xA), one) != Expr.binary(.subtract, .symbol(xA), one))
    #expect(Expr.symbol(xA) == Expr.symbol(xA))
    #expect(Expr.symbol(xA) != Expr.symbol(xB))
    #expect(Expr.number(try ExactNumber(numerator: 1, denominator: 2)) ==
            Expr.number(try ExactNumber(numerator: 2, denominator: 4)))
    #expect(Expr.unary(.squareRoot, Expr.number(try ExactNumber(numerator: 4))) != two)

    let lessThan = Condition.comparison(.lessThan, .symbol(xA), one)
    let greaterThan = Condition.comparison(.greaterThan, .symbol(xA), one)
    let ordered = Condition.allOf([lessThan, greaterThan])
    #expect(ordered == Condition.allOf([lessThan, greaterThan]))
    #expect(ordered != Condition.allOf([greaterThan, lessThan]))
    #expect(lessThan != greaterThan)
    #expect(sum != Expr.binary(.add, .symbol(xB), one))

    let (oneDeclarationScope, firstDeclaration) = try SymbolScope().addingDeclaration(named: "x")
    let (twoDeclarationScope, secondDeclaration) = try oneDeclarationScope.addingDeclaration(named: "x")
    #expect(firstDeclaration.name == secondDeclaration.name)
    #expect(firstDeclaration.identity != secondDeclaration.identity)
    #expect(Symbol(declaration: firstDeclaration) != Symbol(declaration: secondDeclaration))
    guard case .ambiguous = twoDeclarationScope.lookup(named: "x") else {
        Issue.record("Duplicate display names must not collapse distinct declarations")
        return
    }
    try twoDeclarationScope.validate(.symbol(Symbol(declaration: firstDeclaration)))
}
