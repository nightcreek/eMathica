import Foundation
import MathSemantics
import NumericalComputation
import Testing

@Test func evaluatesBoundRealArithmeticAndReportsDivisionByZero() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let square = Expr.binary(.power, .symbol(x), .number(try ExactNumber(numerator: 2)))
    let evaluator = RealScalarEvaluator()

    #expect(evaluator.evaluate(square, bindings: [x: -3]) == .value(9))
    #expect(evaluator.evaluate(.binary(.divide, .number(try ExactNumber(numerator: 1)), .symbol(x)), bindings: [x: 0]) == .undefined(.divisionByZero))
    #expect(evaluator.evaluate(.sine(.pi), bindings: [:]) == .value(Foundation.sin(Double.pi)))
    #expect(evaluator.evaluate(.tangent(.binary(
        .divide, .pi, .number(try ExactNumber(numerator: 4))
    )), bindings: [:]) == .value(Foundation.tan(Double.pi / 4)))
    #expect(evaluator.evaluate(.tangent(.binary(
        .divide, .pi, .number(try ExactNumber(numerator: 2))
    )), bindings: [:]) == .numericalFailure)
    #expect(evaluator.evaluate(.hyperbolicTangent(.number(try ExactNumber(numerator: 1))), bindings: [:]) == .value(Foundation.tanh(1)))
    #expect(evaluator.evaluate(.hyperbolicTangent(.number(try ExactNumber(numerator: 1000))), bindings: [:]) == .value(1))
    #expect(evaluator.evaluate(.hyperbolicSine(.number(try ExactNumber(numerator: 1))), bindings: [:]) == .value(Foundation.sinh(1)))
    #expect(evaluator.evaluate(.hyperbolicCosine(.number(try ExactNumber(numerator: 1))), bindings: [:]) == .value(Foundation.cosh(1)))
    #expect(evaluator.evaluate(.hyperbolicSine(.number(try ExactNumber(numerator: 1000))), bindings: [:]) == .numericalFailure)
    #expect(evaluator.evaluate(.arctangent(.number(try ExactNumber(numerator: 1))), bindings: [:]) == .value(Double.pi / 4))
    #expect(evaluator.evaluate(.exponential(.number(try ExactNumber(numerator: 1))), bindings: [:]) == .value(Foundation.exp(1)))
    #expect(evaluator.evaluate(.exponential(.number(try ExactNumber(numerator: 1000))), bindings: [:]) == .numericalFailure)
    #expect(evaluator.evaluate(.naturalLogarithm(.number(try ExactNumber(numerator: 1))), bindings: [:]) == .value(0))
    #expect(evaluator.evaluate(.naturalLogarithm(.number(try ExactNumber(numerator: 0))), bindings: [:]) == .undefined(.nonPositiveNaturalLogarithm))
    #expect(evaluator.evaluate(.naturalLogarithm(.number(try ExactNumber(numerator: -1))), bindings: [:]) == .undefined(.nonPositiveNaturalLogarithm))
    #expect(evaluator.evaluate(.logarithm(base: .number(try ExactNumber(numerator: 2)), argument: .number(try ExactNumber(numerator: 8))), bindings: [:]) == .value(3))
    #expect(evaluator.evaluate(.logarithm(base: .number(try ExactNumber(numerator: 1)), argument: .number(try ExactNumber(numerator: 8))), bindings: [:]) == .undefined(.invalidRealLogarithmBase))
    #expect(evaluator.evaluate(.logarithm(base: .number(try ExactNumber(numerator: 0)), argument: .number(try ExactNumber(numerator: 8))), bindings: [:]) == .undefined(.invalidRealLogarithmBase))
    #expect(evaluator.evaluate(.logarithm(base: .number(try ExactNumber(numerator: 2)), argument: .number(try ExactNumber(numerator: 0))), bindings: [:]) == .undefined(.nonPositiveLogarithmArgument))
    #expect(evaluator.evaluate(.logarithm(base: .number(try ExactNumber(numerator: 2)), argument: .number(try ExactNumber(numerator: -1))), bindings: [:]) == .undefined(.nonPositiveLogarithmArgument))
    #expect(evaluator.evaluate(.absoluteValue(.number(try ExactNumber(numerator: -7))), bindings: [:]) == .value(7))
    #expect(evaluator.evaluate(.absoluteValue(.number(try ExactNumber(numerator: 0))), bindings: [:]) == .value(0))
    let negativeOnePointTwo = Expr.unary(.negate, .number(try ExactNumber(decimalLexeme: "1.2")))
    #expect(evaluator.evaluate(.floor(negativeOnePointTwo), bindings: [:]) == .value(-2))
    #expect(evaluator.evaluate(.ceiling(negativeOnePointTwo), bindings: [:]) == .value(-1))
    #expect(evaluator.evaluate(.floor(.number(try ExactNumber(decimalLexeme: "2.0"))), bindings: [:]) == .value(2))
    #expect(evaluator.evaluate(.sign(.unary(.negate, .number(try ExactNumber(decimalLexeme: "1.2")))), bindings: [:]) == .value(-1))
    #expect(evaluator.evaluate(.sign(.number(try ExactNumber(numerator: 0))), bindings: [:]) == .value(0))
    #expect(evaluator.evaluate(.sign(.number(try ExactNumber(decimalLexeme: "1.2"))), bindings: [:]) == .value(1))
    let (signScope, signDeclaration) = try SymbolScope().addingDeclaration(named: "signInput")
    let signInput = try signScope.symbol(for: signDeclaration)
    #expect(evaluator.evaluate(.sign(.symbol(signInput)), bindings: [signInput: -0.0]) == .value(0))
    #expect(evaluator.evaluate(.minimum(.number(try ExactNumber(numerator: 3)), .number(try ExactNumber(numerator: -2))), bindings: [:]) == .value(-2))
    #expect(evaluator.evaluate(.maximum(.number(try ExactNumber(numerator: 3)), .number(try ExactNumber(numerator: -2))), bindings: [:]) == .value(3))
    #expect(evaluator.evaluate(.binary(.power, .number(try ExactNumber(numerator: 0)), .number(try ExactNumber(numerator: 0))), bindings: [:]) == .unsupported(.zeroToZeroPowerSemanticsUnresolved))
}

@Test func evaluatesNaturalLogAndPrincipalArctangentWithTheirRealDomains() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let evaluator = RealScalarEvaluator()

    #expect(evaluator.evaluate(.naturalLogarithm(.symbol(x)), bindings: [x: 1]) == .value(0))
    #expect(evaluator.evaluate(.naturalLogarithm(.symbol(x)), bindings: [x: 0]) == .undefined(.nonPositiveNaturalLogarithm))
    #expect(evaluator.evaluate(.arctangent(.symbol(x)), bindings: [x: 0]) == .value(0))
    guard case .value(let negativeQuarterTurn) = evaluator.evaluate(.arctangent(.symbol(x)), bindings: [x: -1]) else {
        Issue.record("Expected a real arctangent value")
        return
    }
    #expect(abs(negativeQuarterTurn + Double.pi / 4) < 1e-15)
}

@Test func rationalPowersRespectReducedDenominatorParityOnNegativeBases() throws {
    let evaluator = RealScalarEvaluator()
    let negativeEight = Expr.number(try ExactNumber(numerator: -8))
    let cubeRoot = Expr.number(try ExactNumber(numerator: 1, denominator: 3))
    let twoThirds = Expr.number(try ExactNumber(numerator: 2, denominator: 3))
    let negativeThird = Expr.number(try ExactNumber(numerator: -1, denominator: 3))
    let half = Expr.number(try ExactNumber(numerator: 1, denominator: 2))

    #expect(evaluator.evaluate(.binary(.power, negativeEight, cubeRoot), bindings: [:]) == .value(-2))
    guard case .value(let twoThirdsValue) = evaluator.evaluate(.binary(.power, negativeEight, twoThirds), bindings: [:]) else {
        Issue.record("Expected the real value for (-8)^(2/3)")
        return
    }
    #expect(abs(twoThirdsValue - 4) < 1e-14)
    #expect(evaluator.evaluate(.binary(.power, negativeEight, negativeThird), bindings: [:]) == .value(-0.5))
    #expect(evaluator.evaluate(.binary(.power, negativeEight, half), bindings: [:]) == .undefined(.nonRealPower))
}

@Test func missingBindingIsNotGuessedByDisplayName() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let symbol = try scope.symbol(for: declaration)
    let evaluator = RealScalarEvaluator()

    #expect(evaluator.evaluate(.symbol(symbol), bindings: [:]) == .unsupported(.missingSymbolBinding(symbol)))
}

@Test func evaluationBudgetRejectsDeepWorkExplicitly() throws {
    var expression = Expr.number(try ExactNumber(numerator: 1))
    for _ in 0..<10 {
        expression = .unary(.negate, expression)
    }
    let evaluator = RealScalarEvaluator(budget: RealScalarEvaluationBudget(maximumNodeVisits: 4, maximumDepth: 8))

    #expect(evaluator.evaluate(expression, bindings: [:]) == .budgetExceeded)
}

@Test func conditionEvaluationReportsOnlyPointwiseObservationsAndFailsClosed() throws {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: declaration)
    let condition = Condition.allOf([
        .comparison(.greaterThanOrEqual, .symbol(x), .number(try ExactNumber(numerator: 0))),
        .isDefined(.binary(.divide, .number(try ExactNumber(numerator: 1)), .symbol(x))),
    ])
    let evaluator = RealConditionEvaluator()

    #expect(evaluator.evaluate(condition, bindings: [x: 2]) == .observed(true))
    #expect(evaluator.evaluate(condition, bindings: [x: 0]) == .observed(false))
    #expect(evaluator.evaluate(condition, bindings: [:]) == .unsupported(.missingSymbolBinding(x)))
    #expect(RealConditionEvaluator(maximumConditionNodes: 1).evaluate(condition, bindings: [x: 2]) == .budgetExceeded)
}
