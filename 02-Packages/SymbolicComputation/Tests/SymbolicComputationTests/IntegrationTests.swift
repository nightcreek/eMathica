import MathSemantics
@testable import SymbolicComputation
import Testing

private func integrationNumber(_ numerator: Int64, _ denominator: Int64 = 1) -> Expr {
    .number(try! ExactNumber(numerator: numerator, denominator: denominator))
}

private func integrationVariable(_ name: String = "x", in scope: SymbolScope = SymbolScope()) throws -> (SymbolScope, Symbol) {
    let (next, declaration) = try scope.addingDeclaration(named: name)
    return (next, try next.symbol(for: declaration))
}

private func integrationPower(_ variable: Symbol, _ exponent: Int64, _ denominator: Int64 = 1) -> Expr {
    .binary(.power, .symbol(variable), integrationNumber(exponent, denominator))
}

private func containsCondition(_ expected: Condition, in condition: Condition) -> Bool {
    if expected == condition { return true }
    if case .allOf(let conditions) = condition {
        return conditions.contains { containsCondition(expected, in: $0) }
    }
    return false
}

@Test func integratesPolynomialsAndChecksEachPrimitiveByDifferentiation() throws {
    let (_, x) = try integrationVariable()
    let engine = SymbolicComputationEngine()
    let x2 = integrationPower(x, 2)
    let result = engine.integrate(x2, withRespectTo: x)

    #expect(result.status == .completed)
    #expect(result.domainCoverage == .complete)
    #expect(result.familyCompleteness == .complete)
    #expect(result.components.count == 1)
    #expect(result.components[0].representative == .binary(
        .multiply, integrationNumber(1, 3), integrationPower(x, 3)
    ))
    #expect(result.components[0].verification == .verified)
    #expect(result.components[0].domain == .allOf([]))

    let repeated = engine.integrate(x2, withRespectTo: x)
    #expect(result.components[0].constantIdentity != repeated.components[0].constantIdentity)
}

@Test func integratesLinearPolynomialAndParameterDependentCoefficient() throws {
    let (scope, x) = try integrationVariable()
    let (_, y) = try integrationVariable("y", in: scope)
    let X = Expr.symbol(x)
    let Y = Expr.symbol(y)
    let engine = SymbolicComputationEngine()
    let linear = Expr.binary(.add, Expr.binary(.multiply, integrationNumber(2), X), integrationNumber(3))
    let result = engine.integrate(linear, withRespectTo: x)
    #expect(result.status == .completed)
    #expect(result.components[0].verification == .verified)

    let parameterized = engine.integrate(.binary(.multiply, X, Y), withRespectTo: x)
    #expect(parameterized.status == .completed)
    #expect(parameterized.parameterDependencies == [y])
    #expect(parameterized.components[0].constantParameterDependencies == [y])
    #expect(parameterized.components[0].verification == .verified)

    let parameterizedReciprocal = SymbolicComputationEngine().integrate(
        .binary(.divide, Y, .binary(.subtract, X, integrationNumber(1))), withRespectTo: x
    )
    #expect(parameterizedReciprocal.parameterDependencies == [y])
    #expect(parameterizedReciprocal.status == .completed)
    #expect(parameterizedReciprocal.domainCoverage == .complete)
    #expect(parameterizedReciprocal.familyCompleteness == .complete)
    #expect(parameterizedReciprocal.components.count == 2)
    #expect(parameterizedReciprocal.components.allSatisfy { $0.constantParameterDependencies == [y] })
    #expect(parameterizedReciprocal.components.allSatisfy { $0.verification == .verified })
}

@Test func reciprocalLinearIntegralsKeepTwoIndependentRealBranches() throws {
    let (_, x) = try integrationVariable()
    let X = Expr.symbol(x)
    let engine = SymbolicComputationEngine()
    for shift: Int64 in [0, 1] {
        let denominator: Expr = shift == 0 ? X : .binary(.subtract, X, integrationNumber(shift))
        let input = Expr.binary(.divide, integrationNumber(1), denominator)
        let result = engine.integrate(input, withRespectTo: x)

        #expect(result.status == .completed)
        #expect(result.domainCoverage == .complete)
        #expect(result.familyCompleteness == .complete)
        #expect(result.components.count == 2)
        #expect(result.components[0].constantIdentity != result.components[1].constantIdentity)
        #expect(result.components.allSatisfy { $0.verification == .verified })
        #expect(result.components.contains { containsCondition(.comparison(.lessThan, X, integrationNumber(shift)), in: $0.domain) })
        #expect(result.components.contains { containsCondition(.comparison(.greaterThan, X, integrationNumber(shift)), in: $0.domain) })
    }
}

@Test func rationalSumWithTwoPolesBuildsThreeCompleteIndependentBranches() throws {
    let (_, x) = try integrationVariable()
    let X = Expr.symbol(x)
    let first = Expr.binary(.divide, integrationNumber(1), X)
    let second = Expr.binary(.divide, integrationNumber(1), .binary(.subtract, X, integrationNumber(1)))
    let result = SymbolicComputationEngine().integrate(.binary(.add, first, second), withRespectTo: x)

    #expect(result.status == .completed)
    #expect(result.domainCoverage == .complete)
    #expect(result.familyCompleteness == .complete)
    #expect(result.components.count == 3)
    #expect(Set(result.components.map(\.constantIdentity)).count == 3)
    #expect(result.components.allSatisfy { $0.verification == .verified })
    #expect(containsCondition(.comparison(.lessThan, X, integrationNumber(0)), in: result.components[0].domain))
    #expect(containsCondition(.comparison(.greaterThan, X, integrationNumber(0)), in: result.components[1].domain))
    #expect(containsCondition(.comparison(.lessThan, X, integrationNumber(1)), in: result.components[1].domain))
    #expect(containsCondition(.comparison(.greaterThan, X, integrationNumber(1)), in: result.components[2].domain))
}

@Test func partialFractionsExactlyReconstructProperAndImproperRationalFunctions() throws {
    let (_, x) = try integrationVariable()
    let X = Expr.symbol(x)
    let x2 = integrationPower(x, 2)
    let xMinusOne = Expr.binary(.subtract, X, integrationNumber(1))
    let fixtures: [Expr] = [
        .binary(.divide, integrationNumber(1), .binary(.subtract, x2, integrationNumber(1))),
        .binary(.divide, integrationNumber(1), .binary(.multiply, X, xMinusOne)),
        .binary(.divide, .binary(.add, x2, integrationNumber(1)), xMinusOne),
        .binary(.divide, .binary(.add, .binary(.multiply, integrationNumber(2), X), integrationNumber(1)), .binary(.add, x2, integrationNumber(1))),
        .binary(.divide, integrationNumber(-3, 2), .binary(.add, X, integrationNumber(2))),
    ]
    let engine = SymbolicComputationEngine()
    for input in fixtures {
        let decomposition = try #require(try engine.partialFractionDecomposition(input, withRespectTo: x))
        let equivalence = engine.checkEquivalence(decomposition.reconstruction, input)
        #expect(equivalence.conclusion == .established)
    }
}

@Test func integratesRationalMultiPoleAndRepeatedLinearFactors() throws {
    let (_, x) = try integrationVariable()
    let X = Expr.symbol(x)
    let x2 = integrationPower(x, 2)
    let xMinusOne = Expr.binary(.subtract, X, integrationNumber(1))
    let fixtures: [(Expr, Int)] = [
        (.binary(.divide, integrationNumber(1), .binary(.subtract, x2, integrationNumber(1))), 3),
        (.binary(.divide, integrationNumber(1), .binary(.multiply, X, xMinusOne)), 3),
        (.binary(.divide, integrationNumber(1), .binary(.power, xMinusOne, integrationNumber(2))), 2),
        (.binary(.divide, .binary(.add, x2, integrationNumber(1)), xMinusOne), 2),
    ]
    let engine = SymbolicComputationEngine()
    let reciprocalDifference = engine.integrate(
        .binary(.divide, integrationNumber(1), .binary(.subtract, x2, integrationNumber(1))),
        withRespectTo: x
    )
    #expect(containsCondition(.comparison(.lessThan, X, integrationNumber(-1)), in: reciprocalDifference.components[0].domain))
    #expect(containsCondition(.comparison(.greaterThan, X, integrationNumber(-1)), in: reciprocalDifference.components[1].domain))
    #expect(containsCondition(.comparison(.lessThan, X, integrationNumber(1)), in: reciprocalDifference.components[1].domain))
    #expect(containsCondition(.comparison(.greaterThan, X, integrationNumber(1)), in: reciprocalDifference.components[2].domain))
    for (input, branchCount) in fixtures {
        let result = engine.integrate(input, withRespectTo: x)
        #expect(result.status == .completed)
        #expect(result.domainCoverage == .complete)
        #expect(result.familyCompleteness == .complete)
        #expect(result.components.count == branchCount)
        #expect(result.components.allSatisfy { $0.verification == .verified })
        #expect(Set(result.components.map(\.constantIdentity)).count == branchCount)
    }

    let rationalCoefficient = Expr.binary(
        .divide, integrationNumber(-3, 2), .binary(.add, X, integrationNumber(2))
    )
    let rationalResult = engine.integrate(rationalCoefficient, withRespectTo: x)
    #expect(rationalResult.status == .completed)
    #expect(rationalResult.components.count == 2)
    #expect(rationalResult.components.allSatisfy { $0.verification == .verified })
}

@Test func rationalBranchIntersectionRemovesProvablyEmptyComponentButStaysConservative() throws {
    let (_, x) = try integrationVariable()
    let X = Expr.symbol(x)
    let input = Expr.binary(
        .add,
        .binary(.divide, integrationNumber(1), X),
        .binary(.divide, integrationNumber(1), .binary(.subtract, X, integrationNumber(1)))
    )
    let positiveDomain = Condition.comparison(.greaterThan, X, integrationNumber(0))
    let result = SymbolicComputationEngine().integrate(
        input, withRespectTo: x,
        context: SymbolicComputationContext(functionDomainCondition: positiveDomain)
    )
    #expect(result.status == .partial)
    #expect(result.domainCoverage == .unknown)
    #expect(result.familyCompleteness != .complete)
    #expect(result.components.count == 2)
    #expect(result.components.allSatisfy { containsCondition(positiveDomain, in: $0.domain) })

    let disconnectedDomain = Condition.comparison(.notEqual, X, integrationNumber(0))
    let atanKernel = Expr.binary(.divide, integrationNumber(1), .binary(.add, integrationPower(x, 2), integrationNumber(1)))
    let disconnected = SymbolicComputationEngine().integrate(
        atanKernel, withRespectTo: x,
        context: SymbolicComputationContext(assumptions: [disconnectedDomain])
    )
    #expect(disconnected.components.count == 2)
    #expect(disconnected.components.allSatisfy { containsCondition(disconnectedDomain, in: $0.domain) })
    #expect(Set(disconnected.components.map(\.constantIdentity)).count == 2)
    #expect(disconnected.domainCoverage == .unknown)
}

@Test func integratesQuadraticNumeratorsWithExactLogAndArctangentCoefficients() throws {
    let (_, x) = try integrationVariable()
    let X = Expr.symbol(x)
    let x2 = integrationPower(x, 2)
    let engine = SymbolicComputationEngine()
    for input in [
        Expr.binary(.divide, .binary(.add, .binary(.multiply, integrationNumber(2), X), integrationNumber(1)), .binary(.add, x2, integrationNumber(1))),
        .binary(.divide, integrationNumber(1), .binary(.add, x2, integrationNumber(4))),
    ] {
        let result = engine.integrate(input, withRespectTo: x)
        #expect(result.status == .completed)
        #expect(result.domainCoverage == .complete)
        #expect(result.familyCompleteness == .complete)
        #expect(result.components.count == 1)
        #expect(result.components[0].verification == .verified)
    }

    let irrationalScale = engine.integrate(
        .binary(.divide, integrationNumber(1), .binary(.add, x2, integrationNumber(2))),
        withRespectTo: x
    )
    #expect(!irrationalScale.components.isEmpty)
    #expect(irrationalScale.domainCoverage == .complete)
    #expect(irrationalScale.components[0].verification == .verified
        || irrationalScale.components[0].verification == .trustedRuleCandidate)
    #expect(irrationalScale.familyCompleteness == .complete
        || irrationalScale.familyCompleteness == .unknown)
}

@Test func canceledRationalPoleRemainsASplitPointAndIrrationalPolesStayUnresolved() throws {
    let (_, x) = try integrationVariable()
    let X = Expr.symbol(x)
    let canceled = Expr.binary(.divide, .binary(.subtract, integrationPower(x, 2), integrationNumber(1)), .binary(.subtract, X, integrationNumber(1)))
    let canceledResult = SymbolicComputationEngine().integrate(canceled, withRespectTo: x)
    #expect(canceledResult.status == .completed)
    #expect(canceledResult.components.count == 2)
    #expect(canceledResult.components.allSatisfy { component in
        containsCondition(.comparison(.notEqual, .binary(.subtract, X, integrationNumber(1)), integrationNumber(0)), in: component.domain)
    })
    #expect(Set(canceledResult.components.map(\.constantIdentity)).count == 2)

    let irrationalPole = Expr.binary(.divide, integrationNumber(1), .binary(.subtract, integrationPower(x, 2), integrationNumber(2)))
    let unresolved = SymbolicComputationEngine().integrate(irrationalPole, withRespectTo: x)
    #expect(unresolved.status == .unresolved)
    #expect(unresolved.domainCoverage == .unknown)
    #expect(unresolved.familyCompleteness == .unknown)
    #expect(unresolved.components.isEmpty)

    let highDegree = Expr.binary(
        .divide, integrationNumber(1),
        .binary(.add, .binary(.add, integrationPower(x, 3), X), integrationNumber(1))
    )
    let highDegreeResult = SymbolicComputationEngine().integrate(highDegree, withRespectTo: x)
    #expect(highDegreeResult.status == .unresolved || highDegreeResult.status == .unsupported)
    #expect(highDegreeResult.domainCoverage != .complete)
    #expect(highDegreeResult.familyCompleteness != .complete)
}

@Test func functionDomainAndAssumptionsRemainSeparateFromCoverageClaims() throws {
    let (_, x) = try integrationVariable()
    let X = Expr.symbol(x)
    let restriction = Condition.comparison(.greaterThan, X, integrationNumber(0))
    let result = SymbolicComputationEngine().integrate(
        .cosine(X), withRespectTo: x,
        context: SymbolicComputationContext(functionDomainCondition: restriction)
    )

    #expect(result.status == .partial)
    #expect(result.domainCoverage == .unknown)
    #expect(result.preservedConditions.contains {
        $0.condition == restriction && $0.origin == .functionDomain
    })
    #expect(result.components[0].verification == .conditional)
}

@Test func integratesArctangentKernelAndTrigonometricFunctions() throws {
    let (_, x) = try integrationVariable()
    let X = Expr.symbol(x)
    let x2 = integrationPower(x, 2)
    let engine = SymbolicComputationEngine()
    let arctangent = engine.integrate(.binary(.divide, integrationNumber(1), .binary(.add, integrationNumber(1), x2)), withRespectTo: x)
    #expect(arctangent.status == .completed)
    #expect(arctangent.components[0].verification == .verified)

    let sine = engine.integrate(.sine(X), withRespectTo: x)
    #expect(sine.status == .completed)
    #expect(sine.components[0].representative == .unary(.negate, .cosine(X)))
    #expect(sine.components[0].verification == .verified)

    let cosine = engine.integrate(.cosine(X), withRespectTo: x)
    #expect(cosine.status == .completed)
    #expect(cosine.components[0].representative == .sine(X))
    #expect(cosine.components[0].verification == .verified)
}

@Test func squareRootPrimitiveIsVerifiedOnlyOnItsOpenInterior() throws {
    let (_, x) = try integrationVariable()
    let X = Expr.symbol(x)
    let result = SymbolicComputationEngine().integrate(.unary(.squareRoot, X), withRespectTo: x)

    #expect(result.status == .partial)
    #expect(result.domainCoverage == .complete)
    #expect(result.familyCompleteness == .partial)
    #expect(result.components[0].domain == .comparison(.greaterThanOrEqual, X, integrationNumber(0)))
    #expect(result.components[0].verificationDomain == .comparison(.greaterThan, X, integrationNumber(0)))
    #expect(result.components[0].verification == .conditional)
    #expect(result.components[0].representative == .binary(
        .multiply, integrationNumber(2, 3), integrationPower(x, 3, 2)
    ))
}

@Test func integrationSeparatesUnresolvedUnsupportedBudgetAndCancellation() throws {
    let (_, x) = try integrationVariable()
    let X = Expr.symbol(x)
    let engine = SymbolicComputationEngine()
    let unresolved = engine.integrate(.sine(integrationPower(x, 2)), withRespectTo: x)
    #expect(unresolved.status == .unresolved)
    #expect(unresolved.components.isEmpty)
    #expect(unresolved.diagnostics.contains(.integrationUnresolved))

    let unsupported = engine.integrate(.binary(.power, X, .symbol(x)), withRespectTo: x)
    #expect(unsupported.status == .unsupported)
    #expect(unsupported.components.isEmpty)

    let lowBudget = SymbolicComputationEngine(budget: SymbolicComputationBudget(maximumSteps: 2))
        .integrate(integrationPower(x, 5), withRespectTo: x)
    #expect(lowBudget.status == .budgetExceeded)
    #expect(lowBudget.components.isEmpty)

    let rationalLowBudget = SymbolicComputationEngine(
        budget: SymbolicComputationBudget(maximumSteps: 8)
    ).integrate(
        .binary(.divide, integrationNumber(1), .binary(.subtract, integrationPower(x, 2), integrationNumber(1))),
        withRespectTo: x
    )
    #expect(rationalLowBudget.status == .budgetExceeded)
    #expect(rationalLowBudget.domainCoverage == .unknown)
    #expect(rationalLowBudget.components.isEmpty)

    let cancellation = SymbolicCancellation()
    cancellation.cancel()
    let cancelled = engine.integrate(integrationPower(x, 2), withRespectTo: x,
                                     context: SymbolicComputationContext(cancellation: cancellation))
    #expect(cancelled.status == .cancelled)
    #expect(cancelled.components.isEmpty)
}

@Test func rationalPowerDomainAndDerivativeRulesDistinguishEvenAndOddDenominators() throws {
    let (_, x) = try integrationVariable()
    let X = Expr.symbol(x)
    let engine = SymbolicComputationEngine()
    let evenRoot = engine.differentiate(integrationPower(x, 3, 2), withRespectTo: x)
    #expect(evenRoot.conditions.contains {
        $0.condition == .comparison(.greaterThan, X, integrationNumber(0)) && $0.origin == .derivativeDomain
    })

    let oddRoot = engine.differentiate(integrationPower(x, 2, 3), withRespectTo: x)
    #expect(oddRoot.conditions.contains {
        $0.condition == .comparison(.notEqual, X, integrationNumber(0)) && $0.origin == .derivativeDomain
    })
}
