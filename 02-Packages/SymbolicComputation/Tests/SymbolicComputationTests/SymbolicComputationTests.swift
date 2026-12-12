import Foundation
import MathSemantics
@testable import SymbolicComputation
import Testing

private func number(_ numerator: Int64, _ denominator: Int64 = 1) -> Expr {
    .number(try! ExactNumber(numerator: numerator, denominator: denominator))
}

private func variable(_ name: String = "x") throws -> (SymbolScope, Symbol) {
    let (scope, declaration) = try SymbolScope().addingDeclaration(named: name)
    return (scope, try scope.symbol(for: declaration))
}

private func square(_ x: Symbol) -> Expr {
    .binary(.power, .symbol(x), number(2))
}

@Test func simplifiesExactRationalsWithoutFloatingPoint() throws {
    let input = Expr.binary(.add, number(1, 2), number(1, 3))
    let result = SymbolicComputationEngine().simplify(input)

    #expect(result.status == .completed)
    #expect(result.candidate == number(5, 6))
    #expect(result.diagnostics.isEmpty)
}

@Test func cancellationRetainsTheOriginalDomainRestriction() throws {
    let (_, x) = try variable()
    let input = Expr.binary(.divide, .symbol(x), .symbol(x))
    let result = SymbolicComputationEngine().simplify(input)

    #expect(result.status == .conditional)
    #expect(result.candidate == number(1))
    #expect(result.conditions.contains {
        $0.condition == .comparison(.notEqual, .symbol(x), number(0)) && $0.origin == .inputDomain
    })
}

@Test func normalizesRationalExpressionsWithoutDroppingTheirOriginalDomain() throws {
    let (_, x) = try variable()
    let X = Expr.symbol(x)
    let x2 = square(x)
    let engine = SymbolicComputationEngine()

    let xOverX = engine.normalizeRationalExpression(.binary(.divide, X, X))
    #expect(xOverX.candidate == number(1))
    #expect(xOverX.status == .conditional)
    #expect(xOverX.conditions.contains {
        $0.condition == .comparison(.notEqual, X, number(0)) && $0.origin == .inputDomain
    })

    let differenceOfSquaresOverXMinusOne = Expr.binary(.divide,
        .binary(.subtract, x2, number(1)), .binary(.subtract, X, number(1)))
    let reduced = engine.normalizeRationalExpression(differenceOfSquaresOverXMinusOne)
    #expect(reduced.candidate == .binary(.add, number(1), X))
    #expect(reduced.status == .conditional)
    #expect(reduced.conditions.contains {
        $0.condition == .comparison(.notEqual, .binary(.subtract, X, number(1)), number(0))
    })

    let repeated = Expr.binary(.divide,
        .binary(.add, .binary(.add, x2, .binary(.multiply, number(2), X)), number(1)),
        .binary(.add, X, number(1)))
    let repeatedReduced = engine.normalizeRationalExpression(repeated)
    #expect(repeatedReduced.candidate == .binary(.add, number(1), X))
    #expect(repeatedReduced.status == .conditional)

    let zeroDenominator = engine.normalizeRationalExpression(.binary(.divide, X, number(0)))
    #expect(zeroDenominator.status == .undefined)
    #expect(zeroDenominator.candidate == nil)
    #expect(zeroDenominator.diagnostics == [.divisionByZero])
}

@Test func rationalEquivalenceDistinguishesCommonDomainFromSameDomain() throws {
    let (_, x) = try variable()
    let X = Expr.symbol(x)
    let x2 = square(x)
    let engine = SymbolicComputationEngine()

    let xOverX = Expr.binary(.divide, X, X)
    let oneOnCommonDomain = engine.checkEquivalence(xOverX, number(1))
    #expect(oneOnCommonDomain.conclusion == .established)
    #expect(oneOnCommonDomain.leftDomainConditions.count == 1)
    #expect(oneOnCommonDomain.rules.contains(.establishRationalIdentity))

    let sameDomain = engine.checkEquivalence(xOverX, number(1), scope: .sameDomainAndValues)
    #expect(sameDomain.conclusion == .refuted)
    #expect(sameDomain.rules.contains(.refuteRationalDomainEquality))

    let noRealDenominatorRoots = Expr.binary(.divide, number(1), .binary(.add, x2, number(1)))
    let complexRootsDoNotChangeRealDomain = engine.checkEquivalence(
        noRealDenominatorRoots, number(1), scope: .sameDomainAndValues
    )
    #expect(complexRootsDoNotChangeRealDomain.conclusion == .refuted)
    #expect(complexRootsDoNotChangeRealDomain.rules.contains(.establishSameRationalDomain))

    let irrationalRealRoots = Expr.binary(.divide, number(1), .binary(.subtract, x2, number(2)))
    let irrationalDomainDiffers = engine.checkEquivalence(
        irrationalRealRoots, number(1), scope: .sameDomainAndValues
    )
    #expect(irrationalDomainDiffers.conclusion == .unknown)
    #expect(irrationalDomainDiffers.diagnostics.contains(.rationalDomainWitnessUnavailable))

    let cancelledDifference = Expr.binary(.divide,
        .binary(.subtract, x2, number(1)), .binary(.subtract, X, number(1)))
    let linearlyReduced = engine.checkEquivalence(
        cancelledDifference, .binary(.add, X, number(1))
    )
    #expect(linearlyReduced.conclusion == .established)
    #expect(linearlyReduced.leftDomainConditions.count == 1)

    let squaredNumerator = Expr.binary(.divide,
        .binary(.add, .binary(.add, x2, .binary(.multiply, number(2), X)), number(1)),
        .binary(.add, X, number(1)))
    #expect(engine.checkEquivalence(squaredNumerator, .binary(.add, X, number(1))).conclusion == .established)

    let rationalSum = Expr.binary(.add,
        .binary(.divide, number(1), .binary(.add, X, number(1))),
        .binary(.divide, number(1), .binary(.subtract, X, number(1))))
    let combined = Expr.binary(.divide,
        .binary(.multiply, number(2), X), .binary(.subtract, x2, number(1)))
    let equivalentForms = engine.checkEquivalence(rationalSum, combined, scope: .sameDomainAndValues)
    #expect(equivalentForms.conclusion == .established)
    #expect(equivalentForms.rules.contains(.establishSameRationalDomain))

    let unequal = engine.checkEquivalence(
        .binary(.divide, X, .binary(.add, X, number(1))), X
    )
    #expect(unequal.conclusion == .refuted)
    #expect(unequal.rules.contains(.refuteRationalIdentity))
}

@Test func rationalEquivalenceReturnsUnknownForUnsupportedEmptyAndBoundedCases() throws {
    let (_, x) = try variable()
    let (_, y) = try variable()
    let X = Expr.symbol(x)
    let engine = SymbolicComputationEngine()

    let parameterized = engine.checkEquivalence(.binary(.add, X, .symbol(y)), X)
    #expect(parameterized.conclusion == .unknown)
    #expect(parameterized.diagnostics == [.unsupportedPolynomialShape])

    let unsupportedNode = engine.checkEquivalence(.sine(X), .sine(X))
    #expect(unsupportedNode.conclusion == .unknown)
    #expect(unsupportedNode.diagnostics == [.rationalExpressionUnsupported])

    let zeroDenominator = engine.checkEquivalence(.binary(.divide, X, number(0)), number(1))
    #expect(zeroDenominator.conclusion == .unknown)
    #expect(zeroDenominator.diagnostics == [.emptyDomainForEquivalence])

    let emptyDomain = Expr.binary(.divide,
        number(1), .binary(.subtract, .binary(.divide, X, X), number(1)))
    let empty = engine.checkEquivalence(emptyDomain, number(0))
    #expect(empty.conclusion == .unknown)
    #expect(empty.diagnostics == [.emptyDomainForEquivalence])

    let underAssumption = engine.checkEquivalence(
        X, number(0), context: SymbolicComputationContext(
            assumptions: [.comparison(.equal, X, number(0))]
        )
    )
    #expect(underAssumption.conclusion == .established)
    #expect(underAssumption.diagnostics.isEmpty)
    #expect(underAssumption.assumptions.count == 1)
    #expect(underAssumption.rules.contains(.establishRationalIdentityUnderAssumptions))

    let unresolvedPremise = engine.checkEquivalence(
        X, number(0), context: SymbolicComputationContext(
            assumptions: [.comparison(.notEqual, X, number(0))]
        )
    )
    #expect(unresolvedPremise.conclusion == .unknown)
    #expect(unresolvedPremise.diagnostics == [.equivalenceUnresolvedUnderAssumptions])

    let lowBudget = SymbolicComputationEngine(
        budget: SymbolicComputationBudget(maximumSteps: 2)
    ).checkEquivalence(.binary(.divide, square(x), Expr.binary(.subtract, X, number(1))), X)
    #expect(lowBudget.conclusion == .unknown)
    #expect(lowBudget.diagnostics.contains(.stepBudgetExceeded))

    let cancellation = SymbolicCancellation()
    cancellation.cancel()
    let cancelled = engine.checkEquivalence(X, X, context: SymbolicComputationContext(cancellation: cancellation))
    #expect(cancelled.conclusion == .unknown)
    #expect(cancelled.diagnostics == [.cancelled])
}

@Test func sameNameDifferentDeclarationDoesNotDifferentiateAsTheTarget() throws {
    let (_, x) = try variable("x")
    let (_, sameName) = try variable("x")
    let result = SymbolicComputationEngine().differentiate(.symbol(sameName), withRespectTo: x)

    #expect(result.status == .completed)
    #expect(result.candidate == number(0))
}

@Test func expandsAndFactorsExactQuadratics() throws {
    let (_, x) = try variable()
    let x2 = square(x)
    let differenceOfSquares = Expr.binary(.subtract, x2, number(1))
    let expandedInput = Expr.binary(.multiply,
        .binary(.add, .symbol(x), number(1)),
        .binary(.subtract, .symbol(x), number(1)))

    let expanded = SymbolicComputationEngine().expand(expandedInput)
    let factored = SymbolicComputationEngine().factor(differenceOfSquares)

    #expect(expanded.status == .completed)
    #expect(factored.status == .completed)
    #expect(factored.candidate != differenceOfSquares)
    let engine = SymbolicComputationEngine()
    for integer in [-3, -1, 0, 2, 5] {
        let binding = [x: try ExactNumber(numerator: Int64(integer))]
        let originalExpandedValue = engine.evaluateExactly(expandedInput, substituting: binding)
        let candidateExpandedValue = engine.evaluateExactly(expanded.candidate ?? number(0), substituting: binding)
        let originalFactoredValue = engine.evaluateExactly(differenceOfSquares, substituting: binding)
        let candidateFactoredValue = engine.evaluateExactly(factored.candidate ?? differenceOfSquares, substituting: binding)
        #expect(candidateExpandedValue.value == originalExpandedValue.value)
        #expect(candidateFactoredValue.value == originalFactoredValue.value)
    }

    let beyondMaximum = engine.simplify(.binary(.add, number(Int64.max), number(1)))
    #expect(beyondMaximum.status == .numericalFailure)
    #expect(beyondMaximum.diagnostics == [.exactArithmeticOverflow])
}

@Test func factorsHigherDegreePerfectSquaresWithExactPolynomialGCD() throws {
    let (_, x) = try variable()
    let x2 = square(x)
    let base = Expr.binary(.add, number(1), x2)
    let input = Expr.binary(.add,
        Expr.binary(.add, Expr.binary(.power, .symbol(x), number(4)),
            Expr.binary(.multiply, number(2), x2)),
        number(1))
    let result = SymbolicComputationEngine().factor(input)

    #expect(result.status == .completed)
    #expect(result.rules.contains(.squareFreeDecomposition))
    #expect(result.candidate == .binary(.power, base, number(2)))

    let engine = SymbolicComputationEngine()
    for integer in [-5, -1, 0, 2, 7] {
        let binding = [x: try ExactNumber(numerator: Int64(integer))]
        let original = engine.evaluateExactly(input, substituting: binding)
        let factored = engine.evaluateExactly(result.candidate!, substituting: binding)
        #expect(original.value == factored.value)
    }

    let notSquare = Expr.binary(.add, Expr.binary(.power, .symbol(x), number(4)), .symbol(x))
    let untouched = engine.factor(notSquare)
    #expect(untouched.status == .completed)
    #expect(untouched.rules.contains(.factorRationalRoot))
}

private struct SageFactorFixture {
    let name: String
    let input: Expr
    let expectedStatus: SymbolicComputationStatus
    let expectedUnit: String
    let expectedFactors: [String]
}

private func sageLiteral(_ expression: Expr, variable: Symbol) -> String? {
    switch expression {
    case .number(let value):
        return value.denominator == 1 ? String(value.numerator) : "(\(value.numerator)/\(value.denominator))"
    case .symbol(let symbol):
        return symbol == variable ? "x" : nil
    case .unary(.positive, let value):
        return sageLiteral(value, variable: variable).map { "(+\($0))" }
    case .unary(.negate, let value):
        return sageLiteral(value, variable: variable).map { "(-\($0))" }
    case .binary(let operation, let lhs, let rhs):
        guard let left = sageLiteral(lhs, variable: variable),
              let right = sageLiteral(rhs, variable: variable) else { return nil }
        let token: String
        switch operation {
        case .add: token = "+"
        case .subtract: token = "-"
        case .multiply: token = "*"
        case .divide: token = "/"
        case .power: token = "^"
        }
        return "(\(left)\(token)\(right))"
    case .sine(let argument): return sageLiteral(argument, variable: variable).map { "sin(\($0))" }
    case .cosine(let argument): return sageLiteral(argument, variable: variable).map { "cos(\($0))" }
    case .naturalLogarithm(let argument): return sageLiteral(argument, variable: variable).map { "log(\($0))" }
    case .arctangent(let argument): return sageLiteral(argument, variable: variable).map { "arctan(\($0))" }
    case .unary(.squareRoot, let argument): return sageLiteral(argument, variable: variable).map { "sqrt(\($0))" }
    case .pi: return "pi"
    case .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent, .exponential, .absoluteValue, .logarithm, .floor, .ceiling, .sign, .minimum, .maximum: return nil
    }
}

#if os(macOS) || os(Linux)
@Test func sageBatchDifferentialForBoundedKroneckerFactorization() throws {
    let sage = try #require(ProcessInfo.processInfo.environment["SAGE_EXECUTABLE"], "Set SAGE_EXECUTABLE so the differential test actually runs.")
    #expect(FileManager.default.isExecutableFile(atPath: sage))
    let (_, x) = try variable()
    let X = Expr.symbol(x)
    let x2 = square(x)
    let minusOne = Expr.binary(.subtract, X, number(1))
    let plusTwo = Expr.binary(.add, X, number(2))
    let fixtures = [
        SageFactorFixture(
            name: "repeated-fourth-power",
            input: .binary(.power, minusOne, number(4)),
            expectedStatus: .completed,
            expectedUnit: "1",
            expectedFactors: ["-1,1:4"]
        ),
        SageFactorFixture(
            name: "rational-roots-fractional-unit",
            input: .binary(.multiply, number(3, 2),
                .binary(.multiply, .binary(.power, minusOne, number(2)),
                    .binary(.multiply, plusTwo, .binary(.add, x2, number(1))))),
            expectedStatus: .completed,
            expectedUnit: "3/2",
            expectedFactors: ["2,1:1", "-1,1:2", "1,0,1:1"]
        ),
        SageFactorFixture(
            name: "half-rational-root",
            input: .binary(.subtract, .binary(.multiply, number(2), X), number(1)),
            expectedStatus: .completed,
            expectedUnit: "2",
            expectedFactors: ["-1/2,1:1"]
        ),
        SageFactorFixture(
            name: "rational-root-with-unresolved-cubic",
            input: .binary(.multiply, .binary(.subtract, X, number(2)),
                .binary(.add, .binary(.power, X, number(3)), number(2))),
            expectedStatus: .completed,
            expectedUnit: "1",
            expectedFactors: ["-2,1:1", "2,0,0,1:1"]
        ),
        SageFactorFixture(
            name: "reducible-quartic-residual",
            input: .binary(.multiply, .binary(.add, x2, number(1)), .binary(.add, x2, number(2))),
            expectedStatus: .completed,
            expectedUnit: "1",
            expectedFactors: ["1,0,1:1", "2,0,1:1"]
        ),
        SageFactorFixture(
            name: "irreducible-cubic-residual",
            input: .binary(.add, .binary(.power, X, number(3)), number(2)),
            expectedStatus: .completed,
            expectedUnit: "1",
            expectedFactors: ["2,0,0,1:1"]
        ),
        SageFactorFixture(
            name: "quartic-with-no-rational-roots-splits",
            input: .binary(.add, .binary(.power, X, number(4)), number(4)),
            expectedStatus: .completed,
            expectedUnit: "1",
            expectedFactors: ["2,-2,1:1", "2,2,1:1"]
        ),
        SageFactorFixture(
            name: "irreducible-quartic-no-rational-roots",
            input: .binary(.add, .binary(.add, .binary(.power, X, number(4)), X), number(1)),
            expectedStatus: .completed,
            expectedUnit: "1",
            expectedFactors: ["1,1,0,0,1:1"]
        ),
        SageFactorFixture(
            name: "reducible-quintic-without-rational-roots",
            input: .binary(.add, .binary(.add, .binary(.power, X, number(5)), X), number(1)),
            expectedStatus: .completed,
            expectedUnit: "1",
            expectedFactors: ["1,1,1:1", "1,0,-1,1:1"]
        ),
        SageFactorFixture(
            name: "irreducible-sextic-no-rational-roots",
            input: .binary(.add, .binary(.add, .binary(.power, X, number(6)), X), number(1)),
            expectedStatus: .completed,
            expectedUnit: "1",
            expectedFactors: ["1,1,0,0,0,0,1:1"]
        ),
        SageFactorFixture(
            name: "difference-of-cubes",
            input: .binary(.subtract, .binary(.power, X, number(3)), number(1)),
            expectedStatus: .completed,
            expectedUnit: "1",
            expectedFactors: ["-1,1:1", "1,1,1:1"]
        ),
        SageFactorFixture(
            name: "negative-scalar",
            input: .binary(.multiply, number(-3), .binary(.multiply, minusOne, .binary(.add, x2, number(1)))),
            expectedStatus: .completed,
            expectedUnit: "-3",
            expectedFactors: ["-1,1:1", "1,0,1:1"]
        ),
        SageFactorFixture(
            name: "constant",
            input: number(-5),
            expectedStatus: .completed,
            expectedUnit: "-5",
            expectedFactors: []
        )
    ]

    var payload: [[String: String]] = []
    for fixture in fixtures {
        let result = SymbolicComputationEngine().factor(fixture.input)
        #expect(result.status == fixture.expectedStatus)
        #expect(result.candidate != nil)
        if ["reducible-quartic-residual", "quartic-with-no-rational-roots-splits", "reducible-quintic-without-rational-roots"].contains(fixture.name) {
            #expect(result.rules.contains(.splitKroneckerFactor))
        }
        if ["rational-root-with-unresolved-cubic", "irreducible-cubic-residual", "irreducible-quartic-no-rational-roots", "irreducible-sextic-no-rational-roots"].contains(fixture.name) {
            #expect(result.rules.contains(.proveIrreducibleByKronecker))
        }
        if fixture.name == "difference-of-cubes" {
            #expect(result.rules.contains(.factorRationalRoot))
        }
        guard let candidate = result.candidate,
              let inputLiteral = sageLiteral(fixture.input, variable: x),
              let candidateLiteral = sageLiteral(candidate, variable: x) else {
            Issue.record("fixture expression could not be serialized for SageMath")
            continue
        }
        payload.append(["name": fixture.name, "input": inputLiteral, "candidate": candidateLiteral])
    }

    let payloadData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    let encodedPayload = payloadData.base64EncodedString()
    let sageProgram = #"""
import base64
import json
from sage.all import PolynomialRing, QQ
R = PolynomialRing(QQ, 'x')
records = []
for case in json.loads(base64.b64decode("__PAYLOAD__")):
    original = R(case["input"])
    candidate = R(case["candidate"])
    factorization = original.factor()
    records.append({
        "name": case["name"],
        "unit": str(factorization.unit()),
        "factors": [
            ",".join(str(factor[i]) for i in range(factor.degree() + 1)) + ":" + str(int(exponent))
            for factor, exponent in factorization
        ],
        "candidateEqualsInput": candidate == original,
    })
print(json.dumps(records, sort_keys=True, separators=(",", ":")))
"""#.replacingOccurrences(of: "__PAYLOAD__", with: encodedPayload)

    let process = Process()
    process.executableURL = URL(fileURLWithPath: sage)
    process.arguments = ["-c", sageProgram]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let response = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)

    #expect(process.terminationStatus == 0)
    let records = try #require(JSONSerialization.jsonObject(with: Data(response.utf8)) as? [[String: Any]])
    #expect(records.count == fixtures.count)
    for fixture in fixtures {
        guard let record = records.first(where: { $0["name"] as? String == fixture.name }) else {
            Issue.record("SageMath omitted fixture \(fixture.name)")
            continue
        }
        #expect(record["unit"] as? String == fixture.expectedUnit)
        #expect(record["factors"] as? [String] == fixture.expectedFactors)
        #expect(record["candidateEqualsInput"] as? Bool == true)
    }
}

@Test func sageBatchDifferentialForRationalNormalizationAndEquivalence() throws {
    let sage = try #require(ProcessInfo.processInfo.environment["SAGE_EXECUTABLE"], "Set SAGE_EXECUTABLE so the differential test actually runs.")
    #expect(FileManager.default.isExecutableFile(atPath: sage))
    let (_, x) = try variable()
    let X = Expr.symbol(x)
    let x2 = square(x)
    let engine = SymbolicComputationEngine()
    let quotient = Expr.binary(.divide, .binary(.subtract, x2, number(1)), .binary(.subtract, X, number(1)))
    let squareQuotient = Expr.binary(.divide,
        .binary(.add, .binary(.add, x2, .binary(.multiply, number(2), X)), number(1)),
        .binary(.add, X, number(1)))
    let sum = Expr.binary(.add,
        .binary(.divide, number(1), .binary(.add, X, number(1))),
        .binary(.divide, number(1), .binary(.subtract, X, number(1))))
    let unequal = Expr.binary(.divide, X, .binary(.add, X, number(1)))
    let pairs: [(String, Expr, Expr, SymbolicEquivalenceConclusion)] = [
        ("x-over-x", .binary(.divide, X, X), number(1), .established),
        ("difference-square-quotient", quotient, .binary(.add, number(1), X), .established),
        ("repeated-square-quotient", squareQuotient, .binary(.add, number(1), X), .established),
        ("addition-of-rational-terms", sum,
            .binary(.divide, .binary(.multiply, number(2), X), .binary(.subtract, x2, number(1))), .established),
        ("non-equivalent-rational-values", unequal, X, .refuted)
    ]

    var payload: [[String: Any]] = []
    for (name, left, right, expected) in pairs {
        let result = engine.checkEquivalence(left, right)
        #expect(result.conclusion == expected)
        guard let leftLiteral = sageLiteral(left, variable: x),
              let rightLiteral = sageLiteral(right, variable: x),
              let normalized = engine.normalizeRationalExpression(left).candidate,
              let normalizedLiteral = sageLiteral(normalized, variable: x) else {
            Issue.record("rational fixture could not be serialized as an exact Sage polynomial/rational function")
            continue
        }
        payload.append([
            "name": name,
            "left": leftLiteral,
            "right": rightLiteral,
            "normalized": normalizedLiteral,
            "equivalent": expected == .established
        ])
    }

    let payloadData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    let sageProgram = #"""
import base64
import json
from sage.all import PolynomialRing, QQ, FractionField
R = PolynomialRing(QQ, 'x')
K = FractionField(R)
records = []
for case in json.loads(base64.b64decode("__PAYLOAD__")):
    left, right = K(case["left"]), K(case["right"])
    normalized = K(case["normalized"])
    records.append({
        "name": case["name"],
        "equivalent": bool(left == right),
        "normalizationExact": bool(left == normalized),
        "expected": case["equivalent"],
    })
print(json.dumps(records, sort_keys=True, separators=(",", ":")))
"""#.replacingOccurrences(of: "__PAYLOAD__", with: payloadData.base64EncodedString())

    let process = Process()
    process.executableURL = URL(fileURLWithPath: sage)
    process.arguments = ["-c", sageProgram]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let response = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    #expect(process.terminationStatus == 0)
    let records = try #require(JSONSerialization.jsonObject(with: Data(response.utf8)) as? [[String: Any]])
    #expect(records.count == pairs.count)
    for (name, _, _, expected) in pairs {
        guard let record = records.first(where: { $0["name"] as? String == name }) else {
            Issue.record("SageMath omitted rational fixture \(name)")
            continue
        }
        #expect(record["equivalent"] as? Bool == (expected == .established))
        #expect(record["normalizationExact"] as? Bool == true)
    }
}

@Test func sageBatchDifferentialForPrimitiveCandidates() throws {
    let sage = try #require(ProcessInfo.processInfo.environment["SAGE_EXECUTABLE"], "Set SAGE_EXECUTABLE so the integration differential test actually runs.")
    try #require(FileManager.default.isExecutableFile(atPath: sage), "SAGE_EXECUTABLE must name an executable file.")
    let (_, x) = try variable()
    let X = Expr.symbol(x)
    let engine = SymbolicComputationEngine()
    let inputs: [(String, Expr)] = [
        ("quadratic", .binary(.power, X, number(2))),
        ("linear-polynomial", .binary(.add, .binary(.multiply, number(2), X), number(3))),
        ("reciprocal-zero", .binary(.divide, number(1), X)),
        ("reciprocal-shift", .binary(.divide, number(1), .binary(.subtract, X, number(1)))),
        ("arctangent-kernel", .binary(.divide, number(1), .binary(.add, number(1), square(x)))),
        ("cosine", .cosine(X)),
        ("sine", .sine(X)),
        ("square-root", .unary(.squareRoot, X)),
        ("two-rational-poles", .binary(.divide, number(1), .binary(.subtract, square(x), number(1)))),
        ("two-factors", .binary(.divide, number(1), .binary(.multiply, X, .binary(.subtract, X, number(1))))),
        ("repeated-linear-pole", .binary(.divide, number(1), .binary(.power, .binary(.subtract, X, number(1)), number(2)))),
        ("improper-rational", .binary(.divide, .binary(.add, square(x), number(1)), .binary(.subtract, X, number(1)))),
        ("quadratic-log-atan", .binary(.divide, .binary(.add, .binary(.multiply, number(2), X), number(1)), .binary(.add, square(x), number(1)))),
        ("scaled-arctangent", .binary(.divide, number(1), .binary(.add, square(x), number(4)))),
        ("radical-arctangent", .binary(.divide, number(1), .binary(.add, square(x), number(2)))),
        ("canceled-pole", .binary(.divide, .binary(.subtract, square(x), number(1)), .binary(.subtract, X, number(1)))),
    ]
    var payload: [[String: String]] = []
    for (name, input) in inputs {
        let result = engine.integrate(input, withRespectTo: x)
        #expect(!result.components.isEmpty)
        let partialFractions = try engine.partialFractionDecomposition(input, withRespectTo: x)
        let reconstruction = partialFractions?.reconstruction ?? input
        guard let inputLiteral = sageLiteral(input, variable: x),
              let reconstructionLiteral = sageLiteral(reconstruction, variable: x) else {
            Issue.record("rational differential fixture could not be serialized to SageMath expressions")
            continue
        }
        for (index, component) in result.components.enumerated() {
            guard let primitiveLiteral = sageLiteral(component.representative, variable: x) else {
                Issue.record("integration fixture could not be serialized to SageMath expressions")
                continue
            }
            payload.append([
                "name": "\(name)-\(index)",
                "integrand": inputLiteral,
                "primitive": primitiveLiteral,
                "reconstruction": reconstructionLiteral,
                "hasPartialFractions": partialFractions.map { _ in "true" } ?? "false",
            ])
        }
    }
    let payloadData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    let program = #"""
import base64
import json
from sage.all import var, diff, sage_eval
x = var('x')
records = []
for case in json.loads(base64.b64decode("__PAYLOAD__")):
    integrand = sage_eval(case["integrand"], locals={"x": x})
    primitive = sage_eval(case["primitive"], locals={"x": x})
    residual = (diff(primitive, x) - integrand).simplify_full()
    reconstructed = sage_eval(case["reconstruction"], locals={"x": x})
    decomposition_residual = (reconstructed - integrand).simplify_full()
    decomposition_verified = (not (case["hasPartialFractions"] == "true")) or bool(decomposition_residual == 0)
    records.append({"name": case["name"], "verified": bool(residual == 0), "decompositionVerified": decomposition_verified})
print(json.dumps(records, sort_keys=True, separators=(",", ":")))
"""#.replacingOccurrences(of: "__PAYLOAD__", with: payloadData.base64EncodedString())

    let process = Process()
    process.executableURL = URL(fileURLWithPath: sage)
    process.arguments = ["-c", program]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let response = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    #expect(process.terminationStatus == 0)
    let records = try #require(JSONSerialization.jsonObject(with: Data(response.utf8)) as? [[String: Any]])
    #expect(records.count == payload.count)
    for record in records {
        #expect(record["verified"] as? Bool == true, "SageMath derivative check failed for \(record["name"] ?? "unknown")")
        #expect(record["decompositionVerified"] as? Bool == true, "SageMath partial-fraction check failed for \(record["name"] ?? "unknown")")
    }
}
#endif

@Test func zeroPolynomialFactorizationIsUndefinedAndBudgetIsBounded() throws {
    let (_, x) = try variable()
    let (_, y) = try variable()
    let zero = SymbolicComputationEngine().factor(.binary(.subtract, .symbol(x), .symbol(x)))
    #expect(zero.status == .undefined)
    #expect(zero.candidate == nil)
    #expect(zero.diagnostics == [.zeroPolynomialFactorization])

    let unsupportedShape = SymbolicComputationEngine().factor(
        .binary(.add, .symbol(x), .symbol(y))
    )
    #expect(unsupportedShape.status == .unsupported)
    #expect(unsupportedShape.diagnostics == [.unsupportedPolynomialShape])

    let expression = Expr.binary(.power, .binary(.subtract, .symbol(x), number(1)), number(4))
    let bounded = SymbolicComputationEngine(budget: SymbolicComputationBudget(maximumSteps: 3)).factor(expression)
    #expect(bounded.status == .budgetExceeded)
    #expect(bounded.candidate == nil)

    let quarticWithoutRationalRoots = Expr.binary(.add, .binary(.power, .symbol(x), number(4)), number(4))
    let kroneckerBudget = SymbolicComputationEngine(
        budget: SymbolicComputationBudget(maximumSteps: 100)
    ).factor(quarticWithoutRationalRoots)
    #expect(kroneckerBudget.status == .budgetExceeded)
    #expect(kroneckerBudget.diagnostics.contains(.stepBudgetExceeded))

    let cancellation = SymbolicCancellation()
    cancellation.cancel()
    let cancelled = SymbolicComputationEngine().factor(
        expression, context: SymbolicComputationContext(cancellation: cancellation)
    )
    #expect(cancelled.status == .cancelled)
    #expect(cancelled.candidate == nil)

    let p = try ExactNumber(numerator: 1, denominator: 3_037_000_493)
    let q = try ExactNumber(numerator: 1, denominator: 3_037_000_507)
    let overflowPolynomial = Expr.binary(.add,
        .binary(.add, .binary(.power, .symbol(x), number(3)), .binary(.multiply, .number(p), .symbol(x))),
        .number(q))
    let overflow = SymbolicComputationEngine().factor(overflowPolynomial)
    #expect(overflow.status == .numericalFailure)
    #expect(overflow.diagnostics == [.exactArithmeticOverflow])
}

@Test func differentiatesPowerAndTrigonometricComposition() throws {
    let (_, x) = try variable()
    let engine = SymbolicComputationEngine()
    let power = engine.differentiate(square(x), withRespectTo: x)
    let sine = engine.differentiate(.sine(.symbol(x)), withRespectTo: x)
    let tangent = engine.differentiate(.tangent(.symbol(x)), withRespectTo: x)
    let exponential = engine.differentiate(.exponential(.symbol(x)), withRespectTo: x)
    let logarithm = engine.differentiate(.naturalLogarithm(.symbol(x)), withRespectTo: x)
    let absolute = engine.differentiate(.absoluteValue(.symbol(x)), withRespectTo: x)

    #expect(power.status == .completed)
    #expect(power.candidate == .binary(.multiply, number(2), .symbol(x)))
    #expect(sine.status == .completed)
    #expect(sine.candidate == .cosine(.symbol(x)))
    #expect(tangent.status == .conditional)
    #expect(tangent.candidate == .binary(.divide, number(1), .binary(.power, .cosine(.symbol(x)), number(2))))
    #expect(tangent.conditions.contains {
        $0.condition == .comparison(.notEqual, .cosine(.symbol(x)), number(0))
            && $0.origin == .derivativeDomain
    })
    #expect(exponential.status == .completed)
    #expect(exponential.candidate == .exponential(.symbol(x)))
    #expect(logarithm.status == .conditional)
    #expect(logarithm.candidate == .binary(.divide, number(1), .symbol(x)))
    #expect(logarithm.conditions.contains {
        $0.condition == .comparison(.greaterThan, .symbol(x), number(0)) && $0.origin == .derivativeDomain
    })
    #expect(absolute.status == .conditional)
    #expect(absolute.candidate == .binary(
        .divide, .symbol(x), .absoluteValue(.symbol(x))
    ))
    #expect(absolute.conditions.contains {
        $0.condition == .comparison(.notEqual, .symbol(x), number(0)) && $0.origin == .derivativeDomain
    })
}

@Test func differentiatesExplicitBaseLogarithmAndCarriesItsDomain() throws {
    let (_, x) = try variable()
    let result = SymbolicComputationEngine().differentiate(
        .logarithm(base: .number(try ExactNumber(numerator: 2)), argument: .symbol(x)),
        withRespectTo: x
    )
    #expect(result.status == .conditional)
    #expect(result.candidate == .binary(
        .divide,
        .binary(.multiply, .binary(.divide, number(1), .symbol(x)), .naturalLogarithm(number(2))),
        .binary(.power, .naturalLogarithm(number(2)), number(2))
    ))
    #expect(result.conditions.contains { $0.condition == .comparison(.greaterThan, .symbol(x), number(0)) })
}

@Test func floorAndCeilingRemainTypedAndDoNotClaimAnOrdinaryDerivative() throws {
    let (_, x) = try variable()
    let engine = SymbolicComputationEngine()
    #expect(engine.simplify(.floor(.symbol(x))).candidate == .floor(.symbol(x)))
    #expect(engine.simplify(.ceiling(.symbol(x))).candidate == .ceiling(.symbol(x)))
    #expect(engine.differentiate(.floor(.symbol(x)), withRespectTo: x).status == .unsupported)
    #expect(engine.differentiate(.ceiling(.symbol(x)), withRespectTo: x).status == .unsupported)
}

@Test func signRemainsTypedAndDoesNotClaimAnOrdinaryDerivative() throws {
    let (_, x) = try variable()
    let engine = SymbolicComputationEngine()
    #expect(engine.simplify(.sign(.symbol(x))).candidate == .sign(.symbol(x)))
    #expect(engine.differentiate(.sign(.symbol(x)), withRespectTo: x).status == .unsupported)
}

@Test func minimumAndMaximumRemainTypedAndDoNotClaimAnOrdinaryDerivative() throws {
    let (_, x) = try variable()
    let engine = SymbolicComputationEngine()
    let minimum = Expr.minimum(.symbol(x), number(0))
    let maximum = Expr.maximum(.symbol(x), number(0))
    #expect(engine.simplify(minimum).candidate == minimum)
    #expect(engine.simplify(maximum).candidate == maximum)
    #expect(engine.differentiate(minimum, withRespectTo: x).status == .unsupported)
    #expect(engine.differentiate(maximum, withRespectTo: x).status == .unsupported)
}

@Test func arctangentDifferentiatesWithItsAllRealChainRule() throws {
    let (_, x) = try variable()
    let result = SymbolicComputationEngine().differentiate(.arctangent(.symbol(x)), withRespectTo: x)
    #expect(result.status == .completed)
    #expect(result.candidate == .binary(.divide, number(1), .binary(.add, number(1), .binary(.power, .symbol(x), number(2)))))
}

@Test func hyperbolicTangentDifferentiatesWithItsAllRealChainRule() throws {
    let (_, x) = try variable()
    let result = SymbolicComputationEngine().differentiate(.hyperbolicTangent(.symbol(x)), withRespectTo: x)
    #expect(result.status == .completed)
    #expect(result.candidate == .binary(.subtract, number(1), .binary(.power, .hyperbolicTangent(.symbol(x)), number(2))))
    #expect(result.conditions.isEmpty)
}

@Test func hyperbolicSineAndCosineDifferentiateOnAllReals() throws {
    let (_, x) = try variable()
    let engine = SymbolicComputationEngine()
    #expect(engine.differentiate(.hyperbolicSine(.symbol(x)), withRespectTo: x).candidate == .hyperbolicCosine(.symbol(x)))
    #expect(engine.differentiate(.hyperbolicCosine(.symbol(x)), withRespectTo: x).candidate == .hyperbolicSine(.symbol(x)))
}

@Test func squareRootDerivativeCarriesRealDifferentiabilityDomain() throws {
    let (_, x) = try variable()
    let result = SymbolicComputationEngine().differentiate(.unary(.squareRoot, .symbol(x)), withRespectTo: x)

    #expect(result.status == .conditional)
    #expect(result.conditions.contains {
        $0.condition == .comparison(.greaterThanOrEqual, .symbol(x), number(0)) && $0.origin == .inputDomain
    })
    #expect(result.conditions.contains {
        $0.condition == .comparison(.greaterThan, .symbol(x), number(0)) && $0.origin == .derivativeDomain
    })
}

@Test func constantAbsoluteValueDerivativeDoesNotInventADomainRestriction() throws {
    let (_, x) = try variable()
    for value in [number(0), number(-3)] {
        let result = SymbolicComputationEngine().differentiate(.absoluteValue(value), withRespectTo: x)
        #expect(result.status == .completed)
        #expect(result.candidate == number(0))
        #expect(result.conditions.isEmpty)
    }

    let cancelledArgument = Expr.binary(.subtract, .symbol(x), .symbol(x))
    let cancelled = SymbolicComputationEngine().differentiate(.absoluteValue(cancelledArgument), withRespectTo: x)
    #expect(cancelled.status == .completed)
    #expect(cancelled.candidate == number(0))
    #expect(cancelled.conditions.isEmpty)
}

@Test func differentiatingConstantSquareRootsDoesNotInventAnEmptyDomain() throws {
    let (_, x) = try variable()
    let zero = number(0)
    let constantRoot = SymbolicComputationEngine().differentiate(.unary(.squareRoot, zero), withRespectTo: x)
    let cancelledArgument = Expr.binary(.subtract, .symbol(x), .symbol(x))
    let simplifiedRoot = SymbolicComputationEngine().differentiate(.unary(.squareRoot, cancelledArgument), withRespectTo: x)

    #expect(constantRoot.status == .completed)
    #expect(constantRoot.candidate == zero)
    #expect(!constantRoot.conditions.contains { $0.origin == .derivativeDomain })
    #expect(simplifiedRoot.status == .conditional)
    #expect(simplifiedRoot.candidate == zero)
    #expect(!simplifiedRoot.conditions.contains { $0.origin == .derivativeDomain })
}

@Test func approximateEvaluationDistinguishesRealPowerDomainFailures() throws {
    let realCubeRoot = Expr.binary(.power, number(-8), number(1, 3))
    let invalidSquareRoot = Expr.binary(.power, number(-4), number(1, 2))
    let zeroToNegative = Expr.binary(.power, number(0), number(-1))
    let engine = SymbolicComputationEngine()

    #expect(engine.evaluateExactly(realCubeRoot).value == .exact(try ExactNumber(numerator: -2)))
    #expect(engine.evaluateApproximately(realCubeRoot).value == .approximate(-2))
    #expect(engine.evaluateApproximately(invalidSquareRoot).status == .undefined)
    #expect(engine.evaluateApproximately(invalidSquareRoot).diagnostics.contains(.invalidRealPower))
    #expect(engine.evaluateApproximately(zeroToNegative).status == .undefined)
    #expect(engine.evaluateApproximately(zeroToNegative).diagnostics.contains(.divisionByZero))
}

@Test func negativeRationalPowerKeepsItsRealDomainCondition() throws {
    let (_, x) = try variable()
    let exponent = Expr.unary(.negate, number(1))
    let expression = Expr.binary(.power, .symbol(x), exponent)
    let simplified = SymbolicComputationEngine().simplify(expression)
    let derivative = SymbolicComputationEngine().differentiate(expression, withRespectTo: x)

    #expect(simplified.status == .conditional)
    #expect(simplified.conditions.contains {
        $0.condition == .comparison(.notEqual, .symbol(x), number(0)) && $0.origin == .inputDomain
    })
    #expect(derivative.status == .conditional)
    #expect(derivative.conditions.contains {
        $0.condition == .comparison(.notEqual, .symbol(x), number(0)) && $0.origin == .inputDomain
    })
}

@Test func solvesLinearAndQuadraticEquationsAndRejectsInequalities() throws {
    let (_, x) = try variable()
    let engine = SymbolicComputationEngine()
    let linear = Condition.comparison(.equal, .binary(.add, .binary(.multiply, number(2), .symbol(x)), number(1)), number(0))
    let quadratic = Condition.comparison(.equal, Expr.binary(.subtract, square(x), number(2)), number(0))
    let inequality = Condition.comparison(.lessThan, .symbol(x), number(1))

    let linearResult = engine.solve(linear, for: x)
    let quadraticResult = engine.solve(quadratic, for: x)
    let unsupported = engine.solve(inequality, for: x)

    #expect(linearResult.status == .completed)
    #expect(linearResult.solutionSet == .finite([number(-1, 2)]))
    #expect(quadraticResult.status == .completed)
    if case .finite(let roots)? = quadraticResult.solutionSet {
        #expect(roots.count == 2)
        #expect(roots.allSatisfy { if case .unary(.negate, _) = $0 { return true }; if case .binary(.divide, _, _) = $0 { return true }; return false })
    } else {
        Issue.record("quadratic equation did not produce two real roots")
    }
    #expect(unsupported.status == .unsupported)
    #expect(unsupported.solutionSet == nil)
}

@Test func substitutionDetectsUndefinedResultAndUsesSymbolIdentity() throws {
    let (_, x) = try variable("x")
    let (_, sameName) = try variable("x")
    let engine = SymbolicComputationEngine()
    let quotient = Expr.binary(.divide, .symbol(x), .symbol(x))
    let invalid = engine.substitute(quotient, replacing: [x: number(0)])
    let untouchedOtherDeclaration = engine.substitute(.symbol(sameName), replacing: [x: number(4)])

    #expect(invalid.status == .undefined)
    #expect(invalid.candidate == nil)
    #expect(untouchedOtherDeclaration.candidate == .symbol(sameName))
}

@Test func exactAndApproximateEvaluationRemainDifferentOutcomes() throws {
    let expression: Expr = .binary(.divide, number(1), number(3))
    let engine = SymbolicComputationEngine()
    let exact = engine.evaluateExactly(expression)
    let approximate = engine.evaluateApproximately(expression)

    #expect(exact.mode == .exact)
    #expect(exact.value == .exact(try ExactNumber(numerator: 1, denominator: 3)))
    #expect(approximate.mode == .approximateBinary64)
    if case .approximate(let value)? = approximate.value { #expect(abs(value - 1.0 / 3.0) < 1e-15) }
    else { Issue.record("approximate evaluation did not return a binary64 result") }
}

@Test func exactArithmeticOverflowIsReturnedAsDiagnosticWithoutTrapping() throws {
    let minimum = try ExactNumber(numerator: Int64.min)
    let quotient = Expr.binary(.divide, number(1), .number(minimum))
    let result = SymbolicComputationEngine().simplify(quotient)

    #expect(result.status == .numericalFailure)
    #expect(result.candidate == nil)
    #expect(result.diagnostics.contains(.exactArithmeticOverflow))

    let largeRadicand = Expr.unary(.squareRoot, .number(try ExactNumber(numerator: Int64.max)))
    #expect(SymbolicComputationEngine().simplify(largeRadicand).status == .completed)
}

@Test func representableExactRationalBoundariesDoNotReportOverflow() throws {
    let engine = SymbolicComputationEngine()
    let minimum = try ExactNumber(numerator: Int64.min)
    let halfMaximum = try ExactNumber(numerator: Int64.max, denominator: 2)

    let sameMinimumSubtracted = engine.simplify(.binary(.subtract, .number(minimum), .number(minimum)))
    let halvesAdded = engine.simplify(.binary(.add, .number(halfMaximum), .number(halfMaximum)))
    let minimumDividedByItself = engine.simplify(.binary(.divide, .number(minimum), .number(minimum)))

    #expect(sameMinimumSubtracted.status == .completed)
    #expect(sameMinimumSubtracted.candidate == number(0))
    #expect(halvesAdded.status == .completed)
    #expect(halvesAdded.candidate == .number(try ExactNumber(numerator: Int64.max)))
    #expect(minimumDividedByItself.status == .completed)
    #expect(minimumDividedByItself.candidate == number(1))
}

@Test func boundedExpansionReturnsBudgetDiagnostic() throws {
    let (_, x) = try variable()
    let expr = Expr.binary(.power, .binary(.add, .symbol(x), number(1)), number(12))
    let engine = SymbolicComputationEngine(budget: SymbolicComputationBudget(maximumExpandedTerms: 8))
    let result = engine.expand(expr)

    #expect(result.status == .budgetExceeded)
    #expect(result.candidate == nil)
    #expect(result.diagnostics == [.expansionBudgetExceeded])
}

@Test func polynomialDegreeBudgetIsReportedByExpansionAndFactoring() throws {
    let (_, x) = try variable()
    let input = Expr.binary(.power, .binary(.add, .symbol(x), number(1)), number(65))
    let engine = SymbolicComputationEngine()

    let expanded = engine.expand(input)
    let factored = engine.factor(input)

    #expect(expanded.status == .budgetExceeded)
    #expect(expanded.candidate == nil)
    #expect(expanded.diagnostics == [.polynomialDegreeExceeded])
    #expect(factored.status == .budgetExceeded)
    #expect(factored.candidate == nil)
    #expect(factored.diagnostics == [.polynomialDegreeExceeded])
}

@Test func quadraticSolverReturnsVerifiedRepeatedAndNoRealRoots() throws {
    let (_, x) = try variable()
    let engine = SymbolicComputationEngine()
    let square = Expr.binary(.power, .symbol(x), number(2))
    let irrational = Condition.comparison(.equal, .binary(.subtract, square, number(2)), number(0))
    let shiftedIrrational = Condition.comparison(
        .equal,
        .binary(.subtract, .binary(.add, square, .binary(.multiply, number(-2), .symbol(x))), number(1)),
        number(0)
    )
    let repeated = Condition.comparison(.equal, square, number(0))
    let noRealRoots = Condition.comparison(.equal, .binary(.add, square, number(1)), number(0))

    let irrationalResult = engine.solve(irrational, for: x)
    let shiftedIrrationalResult = engine.solve(shiftedIrrational, for: x)
    let repeatedResult = engine.solve(repeated, for: x)
    let noRealRootResult = engine.solve(noRealRoots, for: x)

    if case .finite(let roots)? = irrationalResult.solutionSet {
        #expect(roots.count == 2)
        for root in roots {
            let residual = engine.evaluateApproximately(.binary(.subtract, .binary(.power, root, number(2)), number(2)), substituting: [:])
            if case .approximate(let value)? = residual.value {
                #expect(abs(value) < 1e-12)
            } else {
                Issue.record("irrational root did not evaluate to a finite residual")
            }
        }
    } else {
        Issue.record("x² = 2 did not produce two real roots")
    }
    if case .finite(let roots)? = shiftedIrrationalResult.solutionSet {
        #expect(roots.count == 2)
        for root in roots {
            let residualExpression = Expr.binary(
                .subtract,
                .binary(.add, .binary(.power, root, number(2)), .binary(.multiply, number(-2), root)),
                number(1)
            )
            let residual = engine.evaluateApproximately(residualExpression)
            if case .approximate(let value)? = residual.value {
                #expect(abs(value) < 1e-12)
            } else {
                Issue.record("shifted irrational root did not evaluate to a finite residual")
            }
        }
    } else {
        Issue.record("x² − 2x − 1 did not produce two real roots")
    }
    #expect(repeatedResult.solutionSet == .finite([number(0)]))
    #expect(noRealRootResult.solutionSet == .noValues)
}

@Test func contextKeepsFunctionDomainSeparateFromExplicitAssumptions() throws {
    let (_, x) = try variable()
    let domain = Condition.comparison(.greaterThan, .symbol(x), number(0))
    let assumption = Condition.comparison(.notEqual, .symbol(x), number(1))
    let context = SymbolicComputationContext(functionDomainCondition: domain, assumptions: [assumption])
    let result = SymbolicComputationEngine().differentiate(.symbol(x), withRespectTo: x, context: context)

    #expect(result.status == .conditional)
    #expect(result.conditions.contains { $0.condition == domain && $0.origin == .functionDomain })
    #expect(result.conditions.contains { $0.condition == assumption && $0.origin == .explicitAssumption })
}

@Test func substitutionRetainsAndChecksTheOriginalExpressionDomain() throws {
    let (_, x) = try variable()
    let quotient = Expr.binary(.divide, .symbol(x), .symbol(x))
    let result = SymbolicComputationEngine().substitute(quotient, replacing: [x: number(2)])

    #expect(result.status == .completed)
    #expect(result.candidate == .binary(.divide, number(2), number(2)))
    #expect(result.conditions.contains {
        $0.condition == .comparison(.notEqual, number(2), number(0)) && $0.origin == .inputDomain
    })
}

@Test func equationSolverDoesNotPromoteUnknownCandidatesToSolutions() throws {
    let (_, x) = try variable()
    let equation = Condition.comparison(.equal, .symbol(x), number(1))
    let satisfied = SymbolicComputationEngine().solve(
        equation,
        for: x,
        context: SymbolicComputationContext(
            functionDomainCondition: .comparison(.greaterThan, .symbol(x), number(0))
        )
    )
    let uncertainDomain = Condition.comparison(.greaterThan, .symbol(x), .unary(.squareRoot, number(2)))
    let result = SymbolicComputationEngine().solve(
        equation, for: x, context: SymbolicComputationContext(functionDomainCondition: uncertainDomain)
    )

    #expect(satisfied.status == .completed)
    #expect(satisfied.solutionSet == .finite([number(1)]))
    #expect(satisfied.candidates.first?.conditionStatus == .satisfied)
    #expect(result.status == .conditional)
    #expect(result.solutionSet == .finite([]))
    #expect(result.candidates.count == 1)
    #expect(result.candidates[0].value == number(1))
    #expect(result.candidates[0].conditionStatus == .unknown)
    #expect(result.candidates[0].conditions.contains { $0.origin == .functionDomain })
}

@Test func equationSolverRecordsRejectedAndUndefinedConditionStates() throws {
    let (_, x) = try variable()
    let equation = Condition.comparison(.equal, .symbol(x), number(1))
    let rejected = SymbolicComputationEngine().solve(
        equation,
        for: x,
        context: SymbolicComputationContext(
            functionDomainCondition: .comparison(.lessThan, .symbol(x), number(0))
        )
    )
    let undefinedCondition = Condition.comparison(
        .greaterThan,
        .binary(.divide, number(1), number(0)),
        number(0)
    )
    let undefined = SymbolicComputationEngine().differentiate(
        .symbol(x),
        withRespectTo: x,
        context: SymbolicComputationContext(functionDomainCondition: undefinedCondition)
    )

    #expect(rejected.status == .completed)
    #expect(rejected.solutionSet == .finite([]))
    #expect(rejected.candidates.first?.conditionStatus == .rejected)
    #expect(undefined.status == .undefined)
    #expect(undefined.candidate == nil)
    #expect(undefined.diagnostics == [.conditionUndefined])
}

@Test func exactAndApproximateResultsKeepFunctionConditions() throws {
    let (_, x) = try variable()
    let condition = Condition.comparison(.greaterThan, .symbol(x), number(0))
    let context = SymbolicComputationContext(functionDomainCondition: condition)
    let engine = SymbolicComputationEngine()

    let exact = engine.evaluateExactly(.symbol(x), substituting: [x: try ExactNumber(numerator: 2)], context: context)
    let approximate = engine.evaluateApproximately(.symbol(x), substituting: [x: 2], context: context)

    #expect(exact.status == .completed)
    #expect(exact.conditions.contains { $0.condition == condition && $0.origin == .functionDomain })
    #expect(approximate.status == .conditional)
    #expect(approximate.conditions.contains { $0.condition == condition && $0.origin == .functionDomain })
}

@Test func computationBudgetAndCancellationAreDistinctOutcomes() throws {
    let (_, x) = try variable()
    let expression = Expr.binary(.add, .symbol(x), number(1))
    let engine = SymbolicComputationEngine()
    let bounded = engine.simplify(
        expression,
        context: SymbolicComputationContext(budget: SymbolicComputationBudget(maximumNodeVisits: 1))
    )
    let cancellation = SymbolicCancellation()
    cancellation.cancel()
    let cancelled = engine.simplify(
        expression, context: SymbolicComputationContext(cancellation: cancellation)
    )

    #expect(bounded.status == .budgetExceeded)
    #expect(bounded.diagnostics == [.nodeBudgetExceeded])
    #expect(cancelled.status == .cancelled)
    #expect(cancelled.diagnostics == [.cancelled])
}

@Test func budgetFailureStillCarriesCollectedExpressionAndFunctionConditions() throws {
    let (_, x) = try variable()
    let functionCondition = Condition.comparison(.greaterThan, .symbol(x), number(0))
    let expression = Expr.unary(.squareRoot, .symbol(x))
    let result = SymbolicComputationEngine().simplify(
        expression,
        context: SymbolicComputationContext(
            functionDomainCondition: functionCondition,
            budget: SymbolicComputationBudget(maximumNodeVisits: 3)
        )
    )

    #expect(result.status == .budgetExceeded)
    #expect(result.conditions.contains { $0.origin == .functionDomain && $0.condition == functionCondition })
    #expect(result.conditions.contains {
        $0.origin == .inputDomain && $0.condition == .comparison(.greaterThanOrEqual, .symbol(x), number(0))
    })
}
