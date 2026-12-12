import MathSemantics
@testable import SymbolicComputation
import Testing

private func exprRational(_ n: Int64, _ d: Int64 = 1) -> ExactNumber {
    try! ExactNumber(numerator: n, denominator: d)
}

private func exprSymbol() throws -> Symbol {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
    return try scope.symbol(for: declaration)
}

@Test func rawPolynomialIntegralUsesExactValuesAndOrientation() throws {
    let x = try exprSymbol()
    let X = Expr.symbol(x)
    let one = Expr.number(exprRational(1))
    let two = Expr.number(exprRational(2))
    let shifted = Expr.binary(.divide, .binary(.power, .binary(.add, X, one), two), two)
    let engine = SymbolicComputationEngine()
    for (a, b, expected) in [(0, 1, exprRational(7, 6)), (1, 0, exprRational(-7, 6)), (1, 1, exprRational(0))] {
        let result = engine.integrateRawPolynomialExactly(shifted, withRespectTo: x, from: exprRational(Int64(a)), to: exprRational(Int64(b)))
        #expect(result.status == .completed && result.value == expected && result.diagnostic == nil)
    }
    let zeroPower = Expr.binary(.power, .binary(.subtract, X, X), two)
    let zero = engine.integrateRawPolynomialExactly(zeroPower, withRespectTo: x, from: exprRational(-1), to: exprRational(1))
    #expect(zero.status == .completed && zero.value == exprRational(0))
    let signedDivisor = Expr.binary(.divide, .unary(.negate, X), .unary(.negate, two))
    let signed = engine.integrateRawPolynomialExactly(signedDivisor, withRespectTo: x, from: exprRational(0), to: exprRational(2))
    #expect(signed.status == .completed && signed.value == exprRational(1))
}

@Test func rawPolynomialIntegralRejectsDomainHolesAndUnapprovedSyntaxBeforeShortcuts() throws {
    let x = try exprSymbol()
    let otherX = try exprSymbol()
    let X = Expr.symbol(x)
    let zero = Expr.number(exprRational(0))
    let one = Expr.number(exprRational(1))
    let two = Expr.number(exprRational(2))
    let xMinusOne = Expr.binary(.subtract, X, one)
    let inputs: [Expr] = [
        .binary(.divide, X, X),
        .binary(.divide, .binary(.subtract, .binary(.power, X, two), one), xMinusOne),
        .binary(.multiply, zero, .binary(.divide, one, X)),
        .binary(.divide, X, .binary(.add, one, one)),
        .binary(.power, X, zero),
        .symbol(otherX),
        .binary(.multiply, zero, .symbol(otherX)),
        .sine(X),
    ]
    let engine = SymbolicComputationEngine()
    for input in inputs {
        for end in [exprRational(0), exprRational(1)] {
            let result = engine.integrateRawPolynomialExactly(input, withRespectTo: x, from: exprRational(0), to: end)
            #expect(result.status == .unsupported && result.diagnostic != nil && result.value == nil)
        }
    }
    let zeroExponent = engine.integrateRawPolynomialExactly(.binary(.power, X, zero), withRespectTo: x, from: exprRational(0), to: exprRational(0))
    #expect(zeroExponent.diagnostic == .unsupportedExponent && zeroExponent.value == nil)
    let undefined = engine.integrateRawPolynomialExactly(.binary(.divide, X, .unary(.negate, zero)), withRespectTo: x, from: exprRational(0), to: exprRational(0))
    #expect(undefined.status == .undefined && undefined.diagnostic == .divisionByZero && undefined.value == nil)
}

@Test func rawPolynomialIntegralEnforcesSharedBudgetsAndReportsFailures() throws {
    let x = try exprSymbol()
    let X = Expr.symbol(x)
    let one = Expr.number(exprRational(1))
    let engine = SymbolicComputationEngine(budget: SymbolicComputationBudget(maximumSteps: 8))
    let coefficients = engine.integratePolynomialExactly(coefficients: [0: exprRational(1)], from: exprRational(0), to: exprRational(1))
    #expect(coefficients.status == .completed && coefficients.value == exprRational(1))
    let conversionAndEqualBounds = engine.integrateRawPolynomialExactly(one, withRespectTo: x, from: exprRational(0), to: exprRational(0))
    #expect(conversionAndEqualBounds.status == .completed && conversionAndEqualBounds.value == exprRational(0))
    let combined = engine.integrateRawPolynomialExactly(one, withRespectTo: x, from: exprRational(0), to: exprRational(1))
    #expect(combined.status == .budgetExceeded && combined.diagnostic == .stepBudgetExceeded && combined.value == nil)

    let degreeEngine = SymbolicComputationEngine(budget: SymbolicComputationBudget(maximumPolynomialDegree: 3))
    let tooHigh = degreeEngine.integrateRawPolynomialExactly(.binary(.power, X, .number(exprRational(3))), withRespectTo: x, from: exprRational(0), to: exprRational(0))
    #expect(tooHigh.status == .budgetExceeded && tooHigh.diagnostic == .polynomialDegreeExceeded && tooHigh.value == nil)
    let expansionEngine = SymbolicComputationEngine(budget: SymbolicComputationBudget(maximumExpandedTerms: 2))
    let sum = Expr.binary(.add, X, one)
    let expansion = expansionEngine.integrateRawPolynomialExactly(.binary(.multiply, sum, sum), withRespectTo: x, from: exprRational(0), to: exprRational(1))
    #expect(expansion.status == .budgetExceeded && expansion.diagnostic == .expansionBudgetExceeded && expansion.value == nil)
    let overflow = SymbolicComputationEngine().integrateRawPolynomialExactly(.binary(.multiply, .number(exprRational(Int64.max)), .number(exprRational(2))), withRespectTo: x, from: exprRational(0), to: exprRational(0))
    #expect(overflow.status == .numericalFailure && overflow.diagnostic == .exactArithmeticOverflow && overflow.value == nil)
    let cancellation = SymbolicCancellation()
    cancellation.cancel()
    let cancelled = SymbolicComputationEngine().integrateRawPolynomialExactly(one, withRespectTo: x, from: exprRational(0), to: exprRational(0), cancellation: cancellation)
    #expect(cancelled.status == .cancelled && cancelled.diagnostic == .cancelled && cancelled.value == nil)
}

@Test func rawPolynomialIntegralLimitsTraversalDepthAndNodeVisits() throws {
    let x = try exprSymbol()
    var deep = Expr.number(exprRational(1))
    for _ in 0..<129 { deep = .unary(.positive, deep) }
    let depth = SymbolicComputationEngine().integrateRawPolynomialExactly(deep, withRespectTo: x, from: exprRational(0), to: exprRational(0))
    #expect(depth.status == .budgetExceeded && depth.diagnostic == .nodeBudgetExceeded && depth.value == nil)
    let visits = SymbolicComputationEngine(budget: SymbolicComputationBudget(maximumNodeVisits: 1))
        .integrateRawPolynomialExactly(.unary(.positive, .number(exprRational(1))), withRespectTo: x, from: exprRational(0), to: exprRational(0))
    #expect(visits.status == .budgetExceeded && visits.diagnostic == .nodeBudgetExceeded && visits.value == nil)
}
