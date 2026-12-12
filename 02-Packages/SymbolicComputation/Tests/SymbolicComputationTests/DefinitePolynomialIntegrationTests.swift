import MathSemantics
@testable import SymbolicComputation
import Testing

private func rational(_ numerator: Int64, _ denominator: Int64 = 1) -> ExactNumber {
    try! ExactNumber(numerator: numerator, denominator: denominator)
}

@Test func definitePolynomialIntegralRespectsOrientationAndEndpoints() {
    let engine = SymbolicComputationEngine()
    let xSquared = [2: rational(1)]
    let forward = engine.integratePolynomialExactly(coefficients: xSquared, from: rational(0), to: rational(1))
    let reverse = engine.integratePolynomialExactly(coefficients: xSquared, from: rational(1), to: rational(0))
    let same = engine.integratePolynomialExactly(coefficients: xSquared, from: rational(-2), to: rational(-2))
    #expect(forward.status == .completed && forward.value == rational(1, 3))
    #expect(reverse.status == .completed && reverse.value == rational(-1, 3))
    #expect(same.status == .completed && same.value == rational(0))

    // Integral of x² + 2x + 1 from -2 to 1 is 3.
    let shifted = engine.integratePolynomialExactly(
        coefficients: [2: rational(1), 1: rational(2), 0: rational(1)],
        from: rational(-2), to: rational(1)
    )
    #expect(shifted.status == .completed && shifted.value == rational(3))
    let rationalCoefficient = engine.integratePolynomialExactly(
        coefficients: [1: rational(1, 2)], from: rational(-2), to: rational(0)
    )
    #expect(rationalCoefficient.status == .completed && rationalCoefficient.value == rational(-1))
    let zero = engine.integratePolynomialExactly(coefficients: [:], from: rational(-1, 2), to: rational(2))
    #expect(zero.status == .completed && zero.value == rational(0))
}

@Test func definitePolynomialIntegralReportsBoundariesAndOverflow() {
    let engine = SymbolicComputationEngine(budget: SymbolicComputationBudget(maximumPolynomialDegree: 3))
    let within = engine.integratePolynomialExactly(coefficients: [2: rational(1)], from: rational(0), to: rational(1))
    #expect(within.status == .completed && within.value == rational(1, 3))
    let beyond = engine.integratePolynomialExactly(coefficients: [3: rational(1)], from: rational(0), to: rational(1))
    #expect(beyond.status == .budgetExceeded && beyond.diagnostic == .polynomialDegreeExceeded && beyond.value == nil)
    let invalid = engine.integratePolynomialExactly(coefficients: [-1: rational(1)], from: rational(0), to: rational(1))
    #expect(invalid.status == .unsupported && invalid.diagnostic == .unsupportedPolynomialShape && invalid.value == nil)
    let overflow = engine.integratePolynomialExactly(coefficients: [0: rational(Int64.max)], from: rational(0), to: rational(2))
    #expect(overflow.status == .numericalFailure && overflow.diagnostic == .exactArithmeticOverflow && overflow.value == nil)
    let primitiveOverflow = engine.integratePolynomialExactly(
        coefficients: [1: rational(1, Int64.max)], from: rational(0), to: rational(1)
    )
    #expect(primitiveOverflow.status == .numericalFailure && primitiveOverflow.diagnostic == .exactArithmeticOverflow && primitiveOverflow.value == nil)
    let lowBudget = SymbolicComputationEngine(budget: SymbolicComputationBudget(maximumSteps: 1))
        .integratePolynomialExactly(coefficients: [0: rational(1)], from: rational(0), to: rational(1))
    #expect(lowBudget.status == .budgetExceeded && lowBudget.diagnostic == .stepBudgetExceeded && lowBudget.value == nil)
    let cancellation = SymbolicCancellation()
    cancellation.cancel()
    let cancelled = engine.integratePolynomialExactly(coefficients: [:], from: rational(0), to: rational(0), cancellation: cancellation)
    #expect(cancelled.status == .cancelled && cancelled.diagnostic == .cancelled && cancelled.value == nil)
}

@Test func declaredPolynomialTestEntryReturnsExactRational() throws {
    let half=try ExactNumber(numerator:1,denominator:2)
    let zero=try ExactNumber(numerator:0)
    let one=try ExactNumber(numerator:1)
    let expected=try ExactNumber(numerator:7,denominator:6)
    let r=SymbolicComputationEngine().integrateDeclaredPolynomialForTesting(
        coefficients:[0:half,1:one,2:half],from:zero,to:one)
    #expect(r.status == .completed && r.value == expected)
}
