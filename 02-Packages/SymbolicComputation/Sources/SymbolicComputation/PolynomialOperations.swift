import MathSemantics

struct PolynomialFactorizationOutcome {
    let expression: Expr
    let complete: Bool
}

private struct PolynomialFactor {
    let coefficients: [Int: ExactNumber]
    let multiplicity: Int
}

private struct PrimitiveIntegerPolynomial {
    let coefficients: [Int: Int64]
    let denominatorLCM: Int64
    let integerContent: UInt64
}

private struct RationalRootSearch {
    let root: ExactNumber?
}

struct RationalFunctionForm {
    let numerator: [Int: ExactNumber]
    let denominator: [Int: ExactNumber]
    let excludedPolynomials: [[Int: ExactNumber]]
    let hasEmptyDomain: Bool
}

extension SymbolicComputationEngine {
    func expandExpression(_ expression: Expr, depth: Int, counter: inout WorkCounter, rules: inout [SymbolicRule]) throws -> Expr {
        try counter.visit(depth: depth)
        switch expression {
        case .number, .pi, .symbol:
            return expression
        case .sine(let value): return .sine(try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .cosine(let value): return .cosine(try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .tangent(let value): return .tangent(try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .hyperbolicTangent(let value): return .hyperbolicTangent(try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .hyperbolicSine(let value): return .hyperbolicSine(try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .hyperbolicCosine(let value): return .hyperbolicCosine(try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .arctangent(let value): return .arctangent(try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .exponential(let value): return .exponential(try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .naturalLogarithm(let value): return .naturalLogarithm(try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .logarithm(let base, let argument):
            return .logarithm(base: try expandExpression(base, depth: depth + 1, counter: &counter, rules: &rules), argument: try expandExpression(argument, depth: depth + 1, counter: &counter, rules: &rules))
        case .absoluteValue(let value): return .absoluteValue(try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .floor(let value): return .floor(try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .ceiling(let value): return .ceiling(try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .sign(let value): return .sign(try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .minimum(let lhs, let rhs):
            return .minimum(
                try expandExpression(lhs, depth: depth + 1, counter: &counter, rules: &rules),
                try expandExpression(rhs, depth: depth + 1, counter: &counter, rules: &rules)
            )
        case .maximum(let lhs, let rhs):
            return .maximum(
                try expandExpression(lhs, depth: depth + 1, counter: &counter, rules: &rules),
                try expandExpression(rhs, depth: depth + 1, counter: &counter, rules: &rules)
            )
        case .unary(let operation, let value):
            return .unary(operation, try expandExpression(value, depth: depth + 1, counter: &counter, rules: &rules))
        case .binary(let operation, let lhs, let rhs):
            let left = try expandExpression(lhs, depth: depth + 1, counter: &counter, rules: &rules)
            let right = try expandExpression(rhs, depth: depth + 1, counter: &counter, rules: &rules)
            if operation == .power, let exponent = exactNumberLiteral(right), exponent.denominator == 1 {
                guard exponent.numerator >= 0 else {
                    return .binary(operation, left, right)
                }
                guard exponent.numerator <= Int64(counter.budget.maximumPolynomialDegree) else {
                    throw EngineFault.budgetExceeded(.polynomialDegreeExceeded)
                }
                var result: Expr = .number(Self.one)
                for _ in 0..<Int(exponent.numerator) {
                    result = try expandedProduct(result, left, counter: &counter, rules: &rules)
                }
                return try simplifyExpression(result, depth: depth, counter: &counter, rules: &rules)
            }
            if operation == .multiply {
                return try expandedProduct(left, right, counter: &counter, rules: &rules)
            }
            return try simplifyExpression(.binary(operation, left, right), depth: depth, counter: &counter, rules: &rules)
        }
    }

    private func expandedProduct(_ lhs: Expr, _ rhs: Expr, counter: inout WorkCounter, rules: inout [SymbolicRule]) throws -> Expr {
        let leftTerms = additiveTerms(lhs)
        let rightTerms = additiveTerms(rhs)
        let (count, overflow) = leftTerms.count.multipliedReportingOverflow(by: rightTerms.count)
        guard !overflow, count <= counter.budget.maximumExpandedTerms else {
            throw EngineFault.budgetExceeded(.expansionBudgetExceeded)
        }
        if leftTerms.count > 1 || rightTerms.count > 1 { rules.append(.distributeProduct) }
        var terms: [Expr] = []
        for left in leftTerms {
            for right in rightTerms {
                try counter.step()
                terms.append(try simplifyExpression(.binary(.multiply, left, right), depth: 0, counter: &counter, rules: &rules))
            }
        }
        return sum(terms)
    }

    private func additiveTerms(_ expression: Expr) -> [Expr] {
        switch expression {
        case .binary(.add, let lhs, let rhs): additiveTerms(lhs) + additiveTerms(rhs)
        case .binary(.subtract, let lhs, let rhs): additiveTerms(lhs) + [.unary(.negate, rhs)]
        default: [expression]
        }
    }

    private func sum(_ terms: [Expr]) -> Expr {
        terms.dropFirst().reduce(terms.first ?? .number(Self.zero)) { .binary(.add, $0, $1) }
    }

    func factorExpression(
        _ expression: Expr, counter: inout WorkCounter, rules: inout [SymbolicRule]
    ) throws -> PolynomialFactorizationOutcome {
        let symbols = try expression.symbols(using: .firstStage)
        let distinct = Set(symbols)
        guard distinct.count <= 1 else { throw EngineFault.unsupported(.unsupportedPolynomialShape) }
        guard let variable = distinct.first else {
            let constant = try simplifyExpression(expression, depth: 0, counter: &counter, rules: &rules)
            if exactNumberLiteral(constant) == Self.zero {
                throw EngineFault.undefined(.zeroPolynomialFactorization)
            }
            return PolynomialFactorizationOutcome(expression: constant, complete: true)
        }
        guard let parsed = try polynomial(expression, in: variable, depth: 0, counter: &counter) else {
            throw EngineFault.unsupported(.unsupportedPolynomialShape)
        }
        let coefficients = parsed.filter { $0.value != Self.zero }
        guard !coefficients.isEmpty else { throw EngineFault.undefined(.zeroPolynomialFactorization) }
        guard let degree = coefficients.keys.max(), degree <= counter.budget.maximumPolynomialDegree else {
            throw EngineFault.budgetExceeded(.polynomialDegreeExceeded)
        }
        guard let unit = coefficients[degree] else { throw EngineFault.failed(.computationFailed) }
        if degree == 0 {
            return PolynomialFactorizationOutcome(expression: .number(unit), complete: true)
        }

        let monic = try polynomialScale(coefficients, by: divide(Self.one, by: unit), counter: &counter)
        let squareFreeFactors = try squareFreeDecomposition(monic, counter: &counter)
        rules.append(.squareFreeDecomposition)

        var factors: [PolynomialFactor] = []
        var complete = true
        for (squareFree, multiplicity) in squareFreeFactors {
            var remaining = squareFree
            if (remaining[0] ?? Self.zero) == Self.zero {
                factors.append(PolynomialFactor(coefficients: [1: Self.one], multiplicity: multiplicity))
                remaining = Dictionary(uniqueKeysWithValues: remaining.compactMap { power, coefficient in
                    power > 0 ? (power - 1, coefficient) : nil
                })
                rules.append(.factorRationalRoot)
            }
            if !remaining.isEmpty {
                let result = try factorSquareFreeComponent(
                    remaining, multiplicity: multiplicity, counter: &counter, rules: &rules
                )
                factors.append(contentsOf: result.factors)
                complete = complete && result.complete
            }
        }

        var terms: [Expr] = unit == Self.one ? [] : [.number(unit)]
        for factor in factors {
            guard let exponent = Int64(exactly: factor.multiplicity) else {
                throw EngineFault.budgetExceeded(.polynomialDegreeExceeded)
            }
            let factorExpression = polynomialExpression(factor.coefficients, variable: variable)
            terms.append(exponent == 1
                ? factorExpression
                : .binary(.power, factorExpression, .number(try ExactNumber(numerator: exponent))))
        }
        let expression = terms.dropFirst().reduce(terms.first ?? .number(Self.one)) { .binary(.multiply, $0, $1) }
        return PolynomialFactorizationOutcome(expression: expression, complete: complete)
    }

    func normalizeRationalExpression(
        _ expression: Expr, counter: inout WorkCounter, rules: inout [SymbolicRule]
    ) throws -> Expr {
        let symbols = try expression.symbols(using: .firstStage)
        let distinct = Set(symbols)
        guard distinct.count <= 1 else { throw EngineFault.unsupported(.unsupportedPolynomialShape) }
        guard let form = try rationalFunctionForm(
            expression, variable: distinct.first, depth: 0, counter: &counter, rules: &rules
        ) else {
            throw EngineFault.unsupported(.rationalExpressionUnsupported)
        }
        guard !form.hasEmptyDomain else { throw EngineFault.undefined(.divisionByZero) }
        rules.append(.normalizeRationalFunction)
        return rationalFunctionExpression(form, variable: distinct.first)
    }

    func rationalFunctionForm(
        _ expression: Expr, variable: Symbol?, depth: Int,
        counter: inout WorkCounter, rules: inout [SymbolicRule]
    ) throws -> RationalFunctionForm? {
        try counter.visit(depth: depth)
        switch expression {
        case .number(let number):
            return RationalFunctionForm(numerator: [0: number], denominator: [0: Self.one], excludedPolynomials: [], hasEmptyDomain: false)
        case .symbol(let symbol):
            guard variable == symbol else { return nil }
            return RationalFunctionForm(numerator: [1: Self.one], denominator: [0: Self.one], excludedPolynomials: [], hasEmptyDomain: false)
        case .unary(.positive, let value):
            return try rationalFunctionForm(value, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
        case .unary(.negate, let value):
            guard let form = try rationalFunctionForm(value, variable: variable, depth: depth + 1, counter: &counter, rules: &rules) else { return nil }
            return try rationalFunction(
                numerator: polynomialScale(form.numerator, by: try negate(Self.one), counter: &counter),
                denominator: form.denominator, inherited: form, counter: &counter, rules: &rules
            )
        case .unary(.squareRoot, _), .pi, .sine, .cosine, .naturalLogarithm, .arctangent, .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent, .exponential, .absoluteValue, .logarithm, .floor, .ceiling, .sign, .minimum, .maximum:
            return nil
        case .binary(let operation, let lhs, let rhs):
            if operation == .power {
                guard let exponent = exactNumberLiteral(rhs), exponent.denominator == 1,
                      let base = try rationalFunctionForm(lhs, variable: variable, depth: depth + 1, counter: &counter, rules: &rules) else {
                    return nil
                }
                let magnitude = exponent.numerator.magnitude
                guard magnitude <= UInt64(counter.budget.maximumPolynomialDegree) else {
                    throw EngineFault.budgetExceeded(.polynomialDegreeExceeded)
                }
                var exclusions = base.excludedPolynomials
                var empty = base.hasEmptyDomain
                if exponent.numerator <= 0 {
                    appendExclusion(base.numerator, to: &exclusions, empty: &empty)
                }
                if empty { return emptyRationalFunction(exclusions: exclusions) }
                if exponent.numerator < 0 {
                    let numerator = try polynomialPower(base.denominator, exponent: magnitude, counter: &counter)
                    let denominator = try polynomialPower(base.numerator, exponent: magnitude, counter: &counter)
                    return try rationalFunction(numerator: numerator, denominator: denominator, exclusions: exclusions, counter: &counter, rules: &rules)
                }
                let numerator = try polynomialPower(base.numerator, exponent: magnitude, counter: &counter)
                let denominator = try polynomialPower(base.denominator, exponent: magnitude, counter: &counter)
                return try rationalFunction(numerator: numerator, denominator: denominator, exclusions: exclusions, counter: &counter, rules: &rules)
            }

            guard let left = try rationalFunctionForm(lhs, variable: variable, depth: depth + 1, counter: &counter, rules: &rules),
                  let right = try rationalFunctionForm(rhs, variable: variable, depth: depth + 1, counter: &counter, rules: &rules) else {
                return nil
            }
            var exclusions = left.excludedPolynomials + right.excludedPolynomials
            var empty = left.hasEmptyDomain || right.hasEmptyDomain
            if empty { return emptyRationalFunction(exclusions: exclusions) }
            let numerator: [Int: ExactNumber]
            let denominator: [Int: ExactNumber]
            switch operation {
            case .add, .subtract:
                let leftNumerator = try polynomialMultiply(left.numerator, right.denominator, counter: &counter)
                let rightNumerator = try polynomialMultiply(right.numerator, left.denominator, counter: &counter)
                let signedRight = operation == .add
                    ? rightNumerator
                    : try polynomialScale(rightNumerator, by: negate(Self.one), counter: &counter)
                numerator = try polynomialAdd(leftNumerator, signedRight, counter: &counter)
                denominator = try polynomialMultiply(left.denominator, right.denominator, counter: &counter)
            case .multiply:
                numerator = try polynomialMultiply(left.numerator, right.numerator, counter: &counter)
                denominator = try polynomialMultiply(left.denominator, right.denominator, counter: &counter)
            case .divide:
                appendExclusion(right.numerator, to: &exclusions, empty: &empty)
                if empty { return emptyRationalFunction(exclusions: exclusions) }
                numerator = try polynomialMultiply(left.numerator, right.denominator, counter: &counter)
                denominator = try polynomialMultiply(left.denominator, right.numerator, counter: &counter)
            case .power:
                return nil
            }
            return try rationalFunction(numerator: numerator, denominator: denominator, exclusions: exclusions, counter: &counter, rules: &rules)
        }
    }

    private func rationalFunction(
        numerator: [Int: ExactNumber], denominator: [Int: ExactNumber], inherited: RationalFunctionForm? = nil,
        exclusions: [[Int: ExactNumber]]? = nil,
        counter: inout WorkCounter, rules: inout [SymbolicRule]
    ) throws -> RationalFunctionForm {
        let restrictions = exclusions ?? inherited?.excludedPolynomials ?? []
        let empty = inherited?.hasEmptyDomain ?? false
        guard !denominator.isEmpty else { return emptyRationalFunction(exclusions: restrictions) }
        if numerator.isEmpty {
            return RationalFunctionForm(numerator: [:], denominator: [0: Self.one], excludedPolynomials: restrictions, hasEmptyDomain: empty)
        }
        let common = try polynomialGCD(numerator, denominator, counter: &counter)
        let reducedNumerator = try exactPolynomialQuotient(numerator, dividedBy: common, counter: &counter)
        let reducedDenominator = try exactPolynomialQuotient(denominator, dividedBy: common, counter: &counter)
        guard let leadingDegree = reducedDenominator.keys.max(), let leading = reducedDenominator[leadingDegree] else {
            return emptyRationalFunction(exclusions: restrictions)
        }
        let scale = try divide(Self.one, by: leading)
        let canonicalNumerator = try polynomialScale(reducedNumerator, by: scale, counter: &counter)
        let canonicalDenominator = try polynomialScale(reducedDenominator, by: scale, counter: &counter)
        rules.append(.reduceRationalFunction)
        return RationalFunctionForm(
            numerator: canonicalNumerator, denominator: canonicalDenominator,
            excludedPolynomials: restrictions, hasEmptyDomain: empty
        )
    }

    private func emptyRationalFunction(exclusions: [[Int: ExactNumber]]) -> RationalFunctionForm {
        RationalFunctionForm(numerator: [:], denominator: [0: Self.one], excludedPolynomials: exclusions, hasEmptyDomain: true)
    }

    private func appendExclusion(
        _ polynomial: [Int: ExactNumber], to exclusions: inout [[Int: ExactNumber]], empty: inout Bool
    ) {
        if polynomial.isEmpty {
            empty = true
        } else if polynomial.keys.max() != 0 {
            exclusions.append(polynomial)
        } else if polynomial[0] == Self.zero {
            empty = true
        }
    }

    private func polynomialPower(
        _ polynomial: [Int: ExactNumber], exponent: UInt64, counter: inout WorkCounter
    ) throws -> [Int: ExactNumber] {
        if exponent == 0 { return [0: Self.one] }
        guard let degree = polynomial.keys.max(),
              degree == 0 || exponent <= UInt64(counter.budget.maximumPolynomialDegree / degree) else {
            throw EngineFault.budgetExceeded(.polynomialDegreeExceeded)
        }
        var remaining = exponent
        var base = polynomial
        var result: [Int: ExactNumber] = [0: Self.one]
        while remaining > 0 {
            try counter.step()
            if remaining & 1 == 1 { result = try polynomialMultiply(result, base, counter: &counter) }
            remaining >>= 1
            if remaining > 0 { base = try polynomialMultiply(base, base, counter: &counter) }
        }
        return result
    }

    private func rationalFunctionExpression(_ form: RationalFunctionForm, variable: Symbol?) -> Expr {
        func polynomialExpr(_ coefficients: [Int: ExactNumber]) -> Expr {
            guard let variable else { return .number(coefficients[0] ?? Self.zero) }
            return polynomialExpression(coefficients, variable: variable)
        }
        let numerator = polynomialExpr(form.numerator)
        if form.denominator == [0: Self.one] { return numerator }
        return .binary(.divide, numerator, polynomialExpr(form.denominator))
    }

    func rationalDomainsAreEqual(
        _ left: RationalFunctionForm, _ right: RationalFunctionForm, counter: inout WorkCounter
    ) throws -> Bool {
        let (leftOnly, rightOnly) = try rationalDomainDifferences(left, right, counter: &counter)
        return try realRootCount(leftOnly, counter: &counter) == 0
            && realRootCount(rightOnly, counter: &counter) == 0
    }

    func rationalDomainDifferences(
        _ left: RationalFunctionForm, _ right: RationalFunctionForm, counter: inout WorkCounter
    ) throws -> (leftOnly: [Int: ExactNumber], rightOnly: [Int: ExactNumber]) {
        let leftRadical = try radicalDomainPolynomial(left.excludedPolynomials, counter: &counter)
        let rightRadical = try radicalDomainPolynomial(right.excludedPolynomials, counter: &counter)
        let common = try polynomialGCD(leftRadical, rightRadical, counter: &counter)
        return (
            try exactPolynomialQuotient(leftRadical, dividedBy: common, counter: &counter),
            try exactPolynomialQuotient(rightRadical, dividedBy: common, counter: &counter)
        )
    }

    func rationalDomainWitness(
        _ leftOnly: [Int: ExactNumber], _ rightOnly: [Int: ExactNumber], variable: Symbol,
        left: RationalFunctionForm, right: RationalFunctionForm, counter: inout WorkCounter
    ) throws -> SymbolicEquivalenceWitness {
        // A rational root is a directly checkable domain counterexample. Irrational roots
        // remain unresolved until an isolating-interval witness can be certified.
        for (polynomial, excludedSide, availableSide) in [
            (leftOnly, SymbolicEquivalenceSide.left, right),
            (rightOnly, SymbolicEquivalenceSide.right, left)
        ] {
            guard !polynomial.isEmpty else { continue }
            for candidateInt in -64...64 {
                try counter.step()
                let candidate = try ExactNumber(numerator: Int64(candidateInt))
                guard try evaluatePolynomial(polynomial, at: candidate, counter: &counter) == Self.zero else { continue }
                var defined = true
                for exclusion in availableSide.excludedPolynomials {
                    if try evaluatePolynomial(exclusion, at: candidate, counter: &counter) == Self.zero { defined = false; break }
                }
                if defined {
                    return .rationalDomainMismatch(variable: variable, at: candidate, excludedOn: excludedSide)
                }
            }
        }
        throw EngineFault.unsupported(.rationalDomainWitnessUnavailable)
    }

    func unequalRationalValueWitness(
        _ left: RationalFunctionForm, _ right: RationalFunctionForm,
        variable: Symbol?, counter: inout WorkCounter
    ) throws -> SymbolicEquivalenceWitness {
        let leftCross = try polynomialMultiply(left.numerator, right.denominator, counter: &counter)
        let rightCross = try polynomialMultiply(right.numerator, left.denominator, counter: &counter)
        let difference = try polynomialAdd(
            leftCross, polynomialScale(rightCross, by: negate(Self.one), counter: &counter), counter: &counter
        )
        guard !difference.isEmpty else { throw EngineFault.failed(.computationFailed) }
        var value: Int64 = 0
        while true {
            try counter.step()
            let point = try ExactNumber(numerator: value)
            var isDefined = true
            for exclusion in left.excludedPolynomials + right.excludedPolynomials {
                if try evaluatePolynomial(exclusion, at: point, counter: &counter) == Self.zero {
                    isDefined = false
                    break
                }
            }
            if isDefined, try evaluatePolynomial(difference, at: point, counter: &counter) != Self.zero {
                let leftValue = try divide(
                    evaluatePolynomial(left.numerator, at: point, counter: &counter),
                    by: evaluatePolynomial(left.denominator, at: point, counter: &counter)
                )
                let rightValue = try divide(
                    evaluatePolynomial(right.numerator, at: point, counter: &counter),
                    by: evaluatePolynomial(right.denominator, at: point, counter: &counter)
                )
                guard leftValue != rightValue else { throw EngineFault.failed(.computationFailed) }
                return .unequalValues(variable: variable, at: point, leftValue: leftValue, rightValue: rightValue)
            }
            let (next, overflow) = value.addingReportingOverflow(1)
            guard !overflow else { throw EngineFault.numericalFailure(.exactArithmeticOverflow) }
            value = next
        }
    }

    func rationalEqualityFollowsFromAssumptions(
        _ left: RationalFunctionForm, _ right: RationalFunctionForm,
        assumptions: [Condition], variable: Symbol?, counter: inout WorkCounter,
        rules: inout [SymbolicRule]
    ) throws -> Bool {
        var equalities: [[Int: ExactNumber]] = []
        for assumption in assumptions {
            try collectRationalEqualityPremises(
                assumption, variable: variable, output: &equalities, depth: 0,
                counter: &counter, rules: &rules
            )
        }
        guard var commonZeros = equalities.first else { return false }
        for equality in equalities.dropFirst() {
            commonZeros = try polynomialGCD(commonZeros, equality, counter: &counter)
            guard (commonZeros.keys.max() ?? 0) > 0 else { return false }
        }
        commonZeros = try radicalDomainPolynomial([commonZeros], counter: &counter)
        let excludedRoots = try radicalDomainPolynomial(
            left.excludedPolynomials + right.excludedPolynomials, counter: &counter
        )
        let excludedPremiseRoots = try polynomialGCD(commonZeros, excludedRoots, counter: &counter)
        let permittedPremiseRoots = try exactPolynomialQuotient(
            commonZeros, dividedBy: excludedPremiseRoots, counter: &counter
        )
        guard try realRootCount(permittedPremiseRoots, counter: &counter) > 0 else { return false }

        let leftCross = try polynomialMultiply(left.numerator, right.denominator, counter: &counter)
        let rightCross = try polynomialMultiply(right.numerator, left.denominator, counter: &counter)
        let difference = try polynomialAdd(
            leftCross, polynomialScale(rightCross, by: negate(Self.one), counter: &counter), counter: &counter
        )
        guard !difference.isEmpty else { return true }
        let (_, remainder) = try polynomialQuotientAndRemainder(difference, dividedBy: commonZeros, counter: &counter)
        return remainder.isEmpty
    }

    private func collectRationalEqualityPremises(
        _ condition: Condition, variable: Symbol?, output: inout [[Int: ExactNumber]], depth: Int,
        counter: inout WorkCounter, rules: inout [SymbolicRule]
    ) throws {
        try counter.visit(depth: depth)
        switch condition {
        case .allOf(let conditions):
            for nested in conditions {
                try collectRationalEqualityPremises(
                    nested, variable: variable, output: &output, depth: depth + 1,
                    counter: &counter, rules: &rules
                )
            }
        case .comparison(.equal, let lhs, let rhs):
            guard let left = try rationalFunctionForm(lhs, variable: variable, depth: depth + 1, counter: &counter, rules: &rules),
                  let right = try rationalFunctionForm(rhs, variable: variable, depth: depth + 1, counter: &counter, rules: &rules),
                  !left.hasEmptyDomain, !right.hasEmptyDomain else { return }
            let leftCross = try polynomialMultiply(left.numerator, right.denominator, counter: &counter)
            let rightCross = try polynomialMultiply(right.numerator, left.denominator, counter: &counter)
            let equality = try polynomialAdd(
                leftCross, polynomialScale(rightCross, by: negate(Self.one), counter: &counter), counter: &counter
            )
            if !equality.isEmpty { output.append(equality) }
        case .comparison, .isDefined:
            return
        }
    }

    private func radicalDomainPolynomial(
        _ exclusions: [[Int: ExactNumber]], counter: inout WorkCounter
    ) throws -> [Int: ExactNumber] {
        var combined: [Int: ExactNumber] = [0: Self.one]
        for exclusion in exclusions {
            try counter.step()
            guard let degree = exclusion.keys.max(), let leading = exclusion[degree] else { continue }
            if degree == 0 { continue }
            let monicExclusion = try polynomialScale(exclusion, by: divide(Self.one, by: leading), counter: &counter)
            let common = try polynomialGCD(combined, monicExclusion, counter: &counter)
            let coprimePart = try exactPolynomialQuotient(combined, dividedBy: common, counter: &counter)
            combined = try monicPolynomial(
                polynomialMultiply(coprimePart, monicExclusion, counter: &counter), counter: &counter
            )
        }
        guard let degree = combined.keys.max(), degree > 0 else { return [0: Self.one] }
        let derivative = try polynomialDerivative(combined, counter: &counter)
        let repeatedPart = try polynomialGCD(combined, derivative, counter: &counter)
        return try monicPolynomial(exactPolynomialQuotient(combined, dividedBy: repeatedPart, counter: &counter), counter: &counter)
    }

    private func realRootCount(
        _ polynomial: [Int: ExactNumber], counter: inout WorkCounter
    ) throws -> Int {
        guard let degree = polynomial.keys.max(), degree > 0 else { return 0 }
        var sequence = [polynomial, try polynomialDerivative(polynomial, counter: &counter)]
        while let lastDegree = sequence.last?.keys.max(), lastDegree > 0 {
            try counter.step()
            let (quotient, remainder) = try polynomialQuotientAndRemainder(
                sequence[sequence.count - 2], dividedBy: sequence[sequence.count - 1], counter: &counter
            )
            _ = quotient
            if remainder.isEmpty { break }
            sequence.append(try polynomialScale(remainder, by: negate(Self.one), counter: &counter))
        }
        let negativeInfinitySigns = sequence.compactMap { polynomial -> Int? in
            guard let degree = polynomial.keys.max(), let leading = polynomial[degree] else { return nil }
            let sign = leading.numerator < 0 ? -1 : 1
            return degree.isMultiple(of: 2) ? sign : -sign
        }
        let positiveInfinitySigns = sequence.compactMap { polynomial -> Int? in
            guard let degree = polynomial.keys.max(), let leading = polynomial[degree] else { return nil }
            return leading.numerator < 0 ? -1 : 1
        }
        return signVariations(negativeInfinitySigns) - signVariations(positiveInfinitySigns)
    }

    private func signVariations(_ signs: [Int]) -> Int {
        var variations = 0
        var previous: Int?
        for sign in signs where sign != 0 {
            if let previous, previous != sign { variations += 1 }
            previous = sign
        }
        return variations
    }

    private func factorSquareFreeComponent(
        _ polynomial: [Int: ExactNumber], multiplicity: Int,
        counter: inout WorkCounter, rules: inout [SymbolicRule]
    ) throws -> (factors: [PolynomialFactor], complete: Bool) {
        guard let degree = polynomial.keys.max(), degree > 0 else { return ([], true) }
        if degree == 1 {
            return ([PolynomialFactor(coefficients: try monicPolynomial(polynomial, counter: &counter), multiplicity: multiplicity)], true)
        }
        if degree == 2 {
            if let roots = try quadraticRationalRoots(polynomial) {
                let (rootMultiplicity, overflow) = multiplicity.multipliedReportingOverflow(by: roots.0 == roots.1 ? 2 : 1)
                guard !overflow, rootMultiplicity > 0 else { throw EngineFault.budgetExceeded(.polynomialDegreeExceeded) }
                var factors = [PolynomialFactor(coefficients: try linearPolynomial(withRoot: roots.0), multiplicity: rootMultiplicity)]
                if roots.0 != roots.1 {
                    factors.append(PolynomialFactor(coefficients: try linearPolynomial(withRoot: roots.1), multiplicity: multiplicity))
                }
                rules.append(.factorQuadratic)
                return (factors, true)
            }
            rules.append(.retainIrreducibleQuadratic)
            return ([PolynomialFactor(coefficients: try monicPolynomial(polynomial, counter: &counter), multiplicity: multiplicity)], true)
        }

        let rootSearch = try firstRationalRoot(in: polynomial, counter: &counter, rules: &rules)
        if let root = rootSearch.root {
            let linear = try linearPolynomial(withRoot: root)
            let (quotient, remainder) = try polynomialQuotientAndRemainder(polynomial, dividedBy: linear, counter: &counter)
            guard remainder.isEmpty else { throw EngineFault.failed(.computationFailed) }
            rules.append(.factorRationalRoot)
            let tail = try factorSquareFreeComponent(quotient, multiplicity: multiplicity, counter: &counter, rules: &rules)
            return ([PolynomialFactor(coefficients: linear, multiplicity: multiplicity)] + tail.factors, tail.complete)
        }

        if let divisor = try firstKroneckerFactor(in: polynomial, counter: &counter) {
            let (quotient, remainder) = try polynomialQuotientAndRemainder(polynomial, dividedBy: divisor, counter: &counter)
            guard remainder.isEmpty, (quotient.keys.max() ?? 0) > 0 else { throw EngineFault.failed(.computationFailed) }
            rules.append(.splitKroneckerFactor)
            let left = try factorSquareFreeComponent(divisor, multiplicity: multiplicity, counter: &counter, rules: &rules)
            let right = try factorSquareFreeComponent(quotient, multiplicity: multiplicity, counter: &counter, rules: &rules)
            return (left.factors + right.factors, left.complete && right.complete)
        }

        rules.append(.proveIrreducibleByKronecker)
        return ([PolynomialFactor(coefficients: try monicPolynomial(polynomial, counter: &counter), multiplicity: multiplicity)], true)
    }

    /// Yun's characteristic-zero square-free decomposition over Q.
    private func squareFreeDecomposition(
        _ polynomial: [Int: ExactNumber], counter: inout WorkCounter
    ) throws -> [([Int: ExactNumber], Int)] {
        let derivative = try polynomialDerivative(polynomial, counter: &counter)
        var repeatedPart = try polynomialGCD(polynomial, derivative, counter: &counter)
        var remaining = try exactPolynomialQuotient(polynomial, dividedBy: repeatedPart, counter: &counter)
        let (maximumMultiplicity, multiplicityBoundOverflow) = (polynomial.keys.max() ?? 0).addingReportingOverflow(1)
        guard !multiplicityBoundOverflow else { throw EngineFault.budgetExceeded(.polynomialDegreeExceeded) }
        var multiplicity = 1
        var factors: [([Int: ExactNumber], Int)] = []

        while !isOnePolynomial(remaining) {
            try counter.step()
            let shared = try polynomialGCD(remaining, repeatedPart, counter: &counter)
            let squareFree = try exactPolynomialQuotient(remaining, dividedBy: shared, counter: &counter)
            if (squareFree.keys.max() ?? 0) > 0 { factors.append((squareFree, multiplicity)) }
            remaining = shared
            repeatedPart = try exactPolynomialQuotient(repeatedPart, dividedBy: shared, counter: &counter)
            let (nextMultiplicity, multiplicityOverflow) = multiplicity.addingReportingOverflow(1)
            guard !multiplicityOverflow else { throw EngineFault.budgetExceeded(.polynomialDegreeExceeded) }
            multiplicity = nextMultiplicity
            guard multiplicity <= maximumMultiplicity else { throw EngineFault.failed(.computationFailed) }
        }
        guard isOnePolynomial(repeatedPart) else { throw EngineFault.failed(.computationFailed) }
        return factors
    }

    private func exactPolynomialQuotient(
        _ dividend: [Int: ExactNumber], dividedBy divisor: [Int: ExactNumber], counter: inout WorkCounter
    ) throws -> [Int: ExactNumber] {
        let (quotient, remainder) = try polynomialQuotientAndRemainder(dividend, dividedBy: divisor, counter: &counter)
        guard remainder.isEmpty else { throw EngineFault.failed(.computationFailed) }
        return quotient
    }

    private func isOnePolynomial(_ polynomial: [Int: ExactNumber]) -> Bool {
        polynomial.count == 1 && polynomial[0] == Self.one
    }

    private func monicPolynomial(
        _ polynomial: [Int: ExactNumber], counter: inout WorkCounter
    ) throws -> [Int: ExactNumber] {
        guard let degree = polynomial.keys.max(), let leading = polynomial[degree] else { return [:] }
        return try polynomialScale(polynomial, by: divide(Self.one, by: leading), counter: &counter)
    }

    private func linearPolynomial(withRoot root: ExactNumber) throws -> [Int: ExactNumber] {
        [0: try negate(root), 1: Self.one]
    }

    private func quadraticRationalRoots(
        _ coefficients: [Int: ExactNumber]
    ) throws -> (ExactNumber, ExactNumber)? {
        guard let a = coefficients[2], a != Self.zero else { return nil }
        let b = coefficients[1] ?? Self.zero
        let c = coefficients[0] ?? Self.zero
        let discriminant = try subtract(multiply(b, b), multiply(try multiply(Self.four, a), c))
        guard discriminant.numerator >= 0, let square = exactSquareRoot(discriminant) else { return nil }
        let divisor = try multiply(Self.two, a)
        return (
            try divide(try add(try negate(b), square), by: divisor),
            try divide(try subtract(try negate(b), square), by: divisor)
        )
    }

    private func primitiveIntegerPolynomial(
        _ polynomial: [Int: ExactNumber], counter: inout WorkCounter
    ) throws -> PrimitiveIntegerPolynomial {
        var denominatorLCM: Int64 = 1
        for coefficient in polynomial.values {
            try counter.step()
            let common = gcd(UInt64(denominatorLCM), UInt64(coefficient.denominator))
            let multiplier = coefficient.denominator / Int64(common)
            let (next, overflow) = denominatorLCM.multipliedReportingOverflow(by: multiplier)
            guard !overflow else { throw EngineFault.numericalFailure(.exactArithmeticOverflow) }
            denominatorLCM = next
        }

        var cleared: [Int: Int64] = [:]
        var integerContent: UInt64 = 0
        for (power, coefficient) in polynomial {
            try counter.step()
            let scale = denominatorLCM / coefficient.denominator
            let value = try checkedMultiply(coefficient.numerator, scale)
            cleared[power] = value
            integerContent = gcd(integerContent, value.magnitude)
        }
        guard integerContent != 0 else { throw EngineFault.failed(.computationFailed) }

        var primitive: [Int: Int64] = [:]
        for (power, value) in cleared {
            try counter.step()
            let quotient: Int64
            if integerContent == (UInt64(1) << 63) {
                guard value == Int64.min || value == 0 else { throw EngineFault.failed(.computationFailed) }
                quotient = value == Int64.min ? -1 : 0
            } else {
                quotient = value / Int64(integerContent)
            }
            if quotient != 0 { primitive[power] = quotient }
        }
        return PrimitiveIntegerPolynomial(coefficients: primitive, denominatorLCM: denominatorLCM, integerContent: integerContent)
    }

    private func positiveDivisors(of value: UInt64, counter: inout WorkCounter) throws -> [UInt64] {
        guard value > 0 else { return [] }
        var low: [UInt64] = []
        var high: [UInt64] = []
        var divisor: UInt64 = 1
        while divisor <= value / divisor {
            try counter.step()
            if value % divisor == 0 {
                low.append(divisor)
                let paired = value / divisor
                if paired != divisor { high.append(paired) }
            }
            divisor += 1
        }
        return low + high.reversed()
    }

    /// Exhaustive Kronecker search over primitive integer factors of degree at most n/2.
    /// Returning nil therefore proves irreducibility over Q, provided checked arithmetic and
    /// the work budget allowed every divisor tuple and exact division check to finish.
    private func firstKroneckerFactor(
        in polynomial: [Int: ExactNumber], counter: inout WorkCounter
    ) throws -> [Int: ExactNumber]? {
        guard let degree = polynomial.keys.max(), degree >= 3 else { return nil }
        let primitive = try primitiveIntegerPolynomial(polynomial, counter: &counter)
        let integerPolynomial = try Dictionary(uniqueKeysWithValues: primitive.coefficients.map { power, coefficient in
            (power, try ExactNumber(numerator: coefficient))
        })

        for factorDegree in 1...degree / 2 {
            var points: [Int64] = []
            var values: [Int64] = []
            var point: Int64 = 0
            while points.count <= factorDegree {
                try counter.step()
                let value = try evaluatePolynomial(integerPolynomial, at: ExactNumber(numerator: point), counter: &counter)
                if value != Self.zero {
                    guard value.denominator == 1, value.numerator != Int64.min else {
                        throw EngineFault.numericalFailure(.exactArithmeticOverflow)
                    }
                    points.append(point)
                    values.append(value.numerator)
                }
                let (next, overflow) = point.addingReportingOverflow(1)
                guard !overflow else { throw EngineFault.numericalFailure(.exactArithmeticOverflow) }
                point = next
            }

            var choices: [[Int64]] = []
            for value in values {
                let divisors = try positiveDivisors(of: value.magnitude, counter: &counter)
                var signed: [Int64] = []
                for divisor in divisors {
                    guard let positive = Int64(exactly: divisor) else {
                        throw EngineFault.numericalFailure(.exactArithmeticOverflow)
                    }
                    signed.append(positive)
                    signed.append(-positive)
                }
                choices.append(signed)
            }

            var indices = Array(repeating: 0, count: choices.count)
            var exhausted = false
            while !exhausted {
                try counter.step()
                let candidateValues = choices.indices.map { choices[$0][indices[$0]] }
                if let candidate = try interpolateIntegerPolynomial(
                    points: points, values: candidateValues, degree: factorDegree, counter: &counter
                ), isPrimitiveIntegerPolynomial(candidate) {
                    let (quotient, remainder) = try polynomialQuotientAndRemainder(
                        polynomial, dividedBy: candidate, counter: &counter
                    )
                    if remainder.isEmpty, (quotient.keys.max() ?? 0) > 0 {
                        return try monicPolynomial(candidate, counter: &counter)
                    }
                }

                var position = indices.count - 1
                while true {
                    indices[position] += 1
                    if indices[position] < choices[position].count { break }
                    indices[position] = 0
                    if position == 0 {
                        exhausted = true
                        break
                    }
                    position -= 1
                }
            }
        }
        return nil
    }

    private func interpolateIntegerPolynomial(
        points: [Int64], values: [Int64], degree: Int, counter: inout WorkCounter
    ) throws -> [Int: ExactNumber]? {
        var result: [Int: ExactNumber] = [:]
        for index in points.indices {
            var basis: [Int: ExactNumber] = [0: Self.one]
            var denominator = Self.one
            for other in points.indices where other != index {
                try counter.step()
                let difference = points[index] - points[other]
                denominator = try multiply(denominator, ExactNumber(numerator: difference))
                basis = try polynomialMultiply(
                    basis,
                    [0: try negate(ExactNumber(numerator: points[other])), 1: Self.one],
                    counter: &counter
                )
            }
            let scale = try divide(ExactNumber(numerator: values[index]), by: denominator)
            result = try polynomialAdd(result, polynomialScale(basis, by: scale, counter: &counter), counter: &counter)
        }
        guard (result.keys.max() ?? 0) == degree,
              result.values.allSatisfy({ $0.denominator == 1 }) else { return nil }
        return result
    }

    private func isPrimitiveIntegerPolynomial(_ polynomial: [Int: ExactNumber]) -> Bool {
        var content: UInt64 = 0
        for coefficient in polynomial.values {
            guard coefficient.denominator == 1 else { return false }
            content = gcd(content, coefficient.numerator.magnitude)
        }
        return content == 1
    }

    private func firstRationalRoot(
        in polynomial: [Int: ExactNumber], counter: inout WorkCounter, rules: inout [SymbolicRule]
    ) throws -> RationalRootSearch {
        guard let degree = polynomial.keys.max(), degree > 0,
              polynomial[0] != nil, polynomial[0] != Self.zero else {
            return RationalRootSearch(root: nil)
        }
        let primitive = try primitiveIntegerPolynomial(polynomial, counter: &counter)
        rules.append(.extractPolynomialContent)
        guard let primitiveLeading = primitive.coefficients[degree],
              let primitiveConstant = primitive.coefficients[0], primitiveConstant != 0 else {
            return RationalRootSearch(root: nil)
        }
        let numerators = try positiveDivisors(of: primitiveConstant.magnitude, counter: &counter)
        let denominators = try positiveDivisors(of: primitiveLeading.magnitude, counter: &counter)
        var seen: Set<ExactNumber> = []

        for numeratorDivisor in numerators {
            for denominatorDivisor in denominators {
                try counter.step()
                let reduction = gcd(numeratorDivisor, denominatorDivisor)
                let numeratorMagnitude = numeratorDivisor / reduction
                let denominatorMagnitude = denominatorDivisor / reduction
                guard denominatorMagnitude <= UInt64(Int64.max) else { continue }
                let signedNumerators: [Int64]
                if numeratorMagnitude <= UInt64(Int64.max) {
                    let value = Int64(numeratorMagnitude)
                    signedNumerators = [-value, value]
                } else if numeratorMagnitude == (UInt64(1) << 63) {
                    signedNumerators = [Int64.min]
                } else {
                    continue
                }

                for numerator in signedNumerators {
                    let candidate = try ExactNumber(numerator: numerator, denominator: Int64(denominatorMagnitude))
                    guard seen.insert(candidate).inserted else { continue }
                    if try evaluatePolynomial(polynomial, at: candidate, counter: &counter) == Self.zero {
                        return RationalRootSearch(root: candidate)
                    }
                }
            }
        }
        return RationalRootSearch(root: nil)
    }

    private func evaluatePolynomial(
        _ polynomial: [Int: ExactNumber], at value: ExactNumber, counter: inout WorkCounter
    ) throws -> ExactNumber {
        guard let degree = polynomial.keys.max() else { return Self.zero }
        var result = Self.zero
        for power in stride(from: degree, through: 0, by: -1) {
            try counter.step()
            result = try add(multiply(result, value), polynomial[power] ?? Self.zero)
        }
        return result
    }

    private func polynomialDerivative(
        _ polynomial: [Int: ExactNumber], counter: inout WorkCounter
    ) throws -> [Int: ExactNumber] {
        var derivative: [Int: ExactNumber] = [:]
        for (degree, coefficient) in polynomial where degree > 0 {
            try counter.step()
            guard let multiplier = Int64(exactly: degree) else {
                throw EngineFault.budgetExceeded(.polynomialDegreeExceeded)
            }
            let value = try multiply(coefficient, ExactNumber(numerator: multiplier))
            if value != Self.zero { derivative[degree - 1] = value }
        }
        return derivative
    }

    private func polynomialGCD(
        _ lhs: [Int: ExactNumber], _ rhs: [Int: ExactNumber], counter: inout WorkCounter
    ) throws -> [Int: ExactNumber] {
        var a = lhs
        var b = rhs
        while !b.isEmpty {
            try counter.step()
            let (_, remainder) = try polynomialQuotientAndRemainder(a, dividedBy: b, counter: &counter)
            a = b
            b = remainder
        }
        guard let degree = a.keys.max(), let leading = a[degree] else { return [:] }
        return try polynomialScale(a, by: divide(Self.one, by: leading), counter: &counter)
    }

    private func polynomialQuotientAndRemainder(
        _ dividend: [Int: ExactNumber], dividedBy divisor: [Int: ExactNumber], counter: inout WorkCounter
    ) throws -> (quotient: [Int: ExactNumber], remainder: [Int: ExactNumber]) {
        guard let divisorDegree = divisor.keys.max(), let divisorLeading = divisor[divisorDegree], divisorLeading != Self.zero else {
            throw EngineFault.failed(.computationFailed)
        }
        var quotient: [Int: ExactNumber] = [:]
        var remainder = dividend
        while let remainderDegree = remainder.keys.max(), remainderDegree >= divisorDegree {
            try counter.step()
            let shift = remainderDegree - divisorDegree
            let factor = try divide(remainder[remainderDegree] ?? Self.zero, by: divisorLeading)
            quotient[shift] = try add(quotient[shift] ?? Self.zero, factor)
            for (degree, coefficient) in divisor {
                try counter.step()
                let targetDegree = degree + shift
                let product = try multiply(factor, coefficient)
                let value = try subtract(remainder[targetDegree] ?? Self.zero, product)
                if value == Self.zero { remainder.removeValue(forKey: targetDegree) }
                else { remainder[targetDegree] = value }
            }
        }
        return (quotient, remainder)
    }

    func polynomialQuotientAndRemainderForIntegration(
        _ dividend: [Int: ExactNumber], dividedBy divisor: [Int: ExactNumber], counter: inout WorkCounter
    ) throws -> (quotient: [Int: ExactNumber], remainder: [Int: ExactNumber]) {
        try polynomialQuotientAndRemainder(dividend, dividedBy: divisor, counter: &counter)
    }

    func polynomialMultiplyForIntegration(
        _ lhs: [Int: ExactNumber], _ rhs: [Int: ExactNumber], counter: inout WorkCounter
    ) throws -> [Int: ExactNumber] {
        try polynomialMultiply(lhs, rhs, counter: &counter)
    }

    func polynomialAddForIntegration(
        _ lhs: [Int: ExactNumber], _ rhs: [Int: ExactNumber], counter: inout WorkCounter
    ) throws -> [Int: ExactNumber] {
        try polynomialAdd(lhs, rhs, counter: &counter)
    }

    func polynomialScaleForIntegration(
        _ polynomial: [Int: ExactNumber], by scalar: ExactNumber, counter: inout WorkCounter
    ) throws -> [Int: ExactNumber] {
        try polynomialScale(polynomial, by: scalar, counter: &counter)
    }

    func polynomialPowerForIntegration(
        _ polynomial: [Int: ExactNumber], exponent: UInt64, counter: inout WorkCounter
    ) throws -> [Int: ExactNumber] {
        try polynomialPower(polynomial, exponent: exponent, counter: &counter)
    }

    func polynomialExpressionForIntegration(_ coefficients: [Int: ExactNumber], variable: Symbol) -> Expr {
        polynomialExpression(coefficients, variable: variable)
    }

    private func factorQuadratic(_ coefficients: [Int: ExactNumber], variable: Symbol) throws -> Expr? {
        guard coefficients.keys.max() == 2,
              let a = coefficients[2], a != Self.zero else { return nil }
        let b = coefficients[1] ?? Self.zero
        let c = coefficients[0] ?? Self.zero
        let discriminant = try subtract(
            multiply(b, b),
            multiply(try multiply(Self.four, a), c)
        )
        guard discriminant.numerator >= 0, let square = exactSquareRoot(discriminant) else { return nil }
        let divisor = try multiply(Self.two, a)
        let first = try divide(try add(try negate(b), square), by: divisor)
        let second = try divide(try subtract(try negate(b), square), by: divisor)
        let x = Expr.symbol(variable)
        let firstFactor = Expr.binary(.subtract, x, .number(first))
        let factors: Expr
        if first == second {
            factors = .binary(.power, firstFactor, .number(Self.two))
        } else {
            factors = .binary(.multiply, firstFactor, .binary(.subtract, x, .number(second)))
        }
        return .binary(.multiply, .number(a), factors)
    }

    func polynomial(
        _ expression: Expr, in variable: Symbol, depth: Int, counter: inout WorkCounter
    ) throws -> [Int: ExactNumber]? {
        try counter.visit(depth: depth)
        switch expression {
        case .number(let value): return [0: value]
        case .symbol(let symbol):
            guard symbol == variable else { return nil }
            return [1: Self.one]
        case .binary(let operation, let lhs, let rhs):
            guard let left = try polynomial(lhs, in: variable, depth: depth + 1, counter: &counter),
                  let right = try polynomial(rhs, in: variable, depth: depth + 1, counter: &counter) else { return nil }
            switch operation {
            case .add: return try polynomialAdd(left, right, counter: &counter)
            case .subtract: return try polynomialAdd(left, polynomialScale(right, by: try negate(Self.one)), counter: &counter)
            case .multiply: return try polynomialMultiply(left, right, counter: &counter)
            case .divide:
                guard right.keys.allSatisfy({ $0 == 0 }), let denominator = right[0], denominator != Self.zero else { return nil }
                return try polynomialScale(left, by: try divide(Self.one, by: denominator), counter: &counter)
            case .power:
                guard right.keys.allSatisfy({ $0 == 0 }), let exponent = right[0], exponent.denominator == 1,
                      exponent.numerator >= 0 else { return nil }
                guard exponent.numerator <= Int64(counter.budget.maximumPolynomialDegree) else {
                    throw EngineFault.budgetExceeded(.polynomialDegreeExceeded)
                }
                var result: [Int: ExactNumber] = [0: Self.one]
                for _ in 0..<Int(exponent.numerator) {
                    result = try polynomialMultiply(result, left, counter: &counter)
                }
                return result
            }
        case .unary(.positive, let value): return try polynomial(value, in: variable, depth: depth + 1, counter: &counter)
        case .unary(.negate, let value):
            guard let polynomial = try polynomial(value, in: variable, depth: depth + 1, counter: &counter) else { return nil }
            return try polynomialScale(polynomial, by: try negate(Self.one), counter: &counter)
        case .unary(.squareRoot, _), .pi, .sine, .cosine, .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent, .arctangent, .exponential, .naturalLogarithm, .logarithm, .absoluteValue, .floor, .ceiling, .sign, .minimum, .maximum:
            return nil
        }
    }

    private func polynomialAdd(_ lhs: [Int: ExactNumber], _ rhs: [Int: ExactNumber], counter: inout WorkCounter) throws -> [Int: ExactNumber] {
        var output = lhs
        for (power, coefficient) in rhs {
            try counter.step()
            let value = try add(output[power] ?? Self.zero, coefficient)
            if value == Self.zero { output.removeValue(forKey: power) } else { output[power] = value }
        }
        return output
    }

    private func polynomialScale(_ value: [Int: ExactNumber], by scalar: ExactNumber, counter: inout WorkCounter) throws -> [Int: ExactNumber] {
        var output: [Int: ExactNumber] = [:]
        for (power, coefficient) in value {
            try counter.step()
            let product = try multiply(coefficient, scalar)
            if product != Self.zero { output[power] = product }
        }
        return output
    }

    private func polynomialScale(_ value: [Int: ExactNumber], by scalar: ExactNumber) throws -> [Int: ExactNumber] {
        var counter = WorkCounter(budget: budget)
        return try polynomialScale(value, by: scalar, counter: &counter)
    }

    private func polynomialMultiply(_ lhs: [Int: ExactNumber], _ rhs: [Int: ExactNumber], counter: inout WorkCounter) throws -> [Int: ExactNumber] {
        let (count, overflow) = lhs.count.multipliedReportingOverflow(by: rhs.count)
        guard !overflow, count <= counter.budget.maximumExpandedTerms else { throw EngineFault.budgetExceeded(.expansionBudgetExceeded) }
        var output: [Int: ExactNumber] = [:]
        for (leftPower, leftValue) in lhs {
            for (rightPower, rightValue) in rhs {
                try counter.step()
                let (power, powerOverflow) = leftPower.addingReportingOverflow(rightPower)
                guard !powerOverflow, power <= counter.budget.maximumPolynomialDegree else { throw EngineFault.budgetExceeded(.polynomialDegreeExceeded) }
                let product = try multiply(leftValue, rightValue)
                let coefficient = try add(output[power] ?? Self.zero, product)
                if coefficient == Self.zero { output.removeValue(forKey: power) } else { output[power] = coefficient }
            }
        }
        return output
    }

    private func polynomialExpression(_ coefficients: [Int: ExactNumber], variable: Symbol) -> Expr {
        let terms = coefficients.keys.sorted().compactMap { degree -> Expr? in
            guard let coefficient = coefficients[degree], coefficient != Self.zero else { return nil }
            if degree == 0 { return .number(coefficient) }
            let base: Expr = degree == 1 ? .symbol(variable) : .binary(.power, .symbol(variable), .number(try! ExactNumber(numerator: Int64(degree))))
            if coefficient == Self.one { return base }
            if coefficient == (try? ExactNumber(numerator: -1)) { return .unary(.negate, base) }
            return .binary(.multiply, .number(coefficient), base)
        }
        return terms.dropFirst().reduce(terms.first ?? .number(Self.zero)) { .binary(.add, $0, $1) }
    }

    func differentiate(
        _ expression: Expr, variable: Symbol, depth: Int, counter: inout WorkCounter, rules: inout [SymbolicRule]
    ) throws -> Expr {
        try counter.visit(depth: depth)
        switch expression {
        case .number, .pi:
            rules.append(.differentiateConstant)
            return .number(Self.zero)
        case .symbol(let symbol):
            rules.append(.differentiateSymbol)
            return .number(symbol == variable ? Self.one : Self.zero)
        case .unary(.positive, let value): return try differentiate(value, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
        case .unary(.negate, let value): return .unary(.negate, try differentiate(value, variable: variable, depth: depth + 1, counter: &counter, rules: &rules))
        case .unary(.squareRoot, let value):
            let rawDerivative = try differentiate(value, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            let derivative = try simplifyExpression(rawDerivative, depth: depth + 1, counter: &counter, rules: &rules)
            if derivative == .number(Self.zero) { return .number(Self.zero) }
            return .binary(.divide, derivative, .binary(.multiply, .number(Self.two), .unary(.squareRoot, value)))
        case .binary(let operation, let lhs, let rhs):
            let dl = try differentiate(lhs, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            let dr = try differentiate(rhs, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            switch operation {
            case .add: rules.append(.sumRule); return .binary(.add, dl, dr)
            case .subtract: rules.append(.sumRule); return .binary(.subtract, dl, dr)
            case .multiply:
                rules.append(.productRule)
                return .binary(.add, .binary(.multiply, dl, rhs), .binary(.multiply, lhs, dr))
            case .divide:
                rules.append(.quotientRule)
                let numerator = Expr.binary(.subtract, .binary(.multiply, dl, rhs), .binary(.multiply, lhs, dr))
                return .binary(.divide, numerator, .binary(.power, rhs, .number(Self.two)))
            case .power:
                guard let exponent = exactNumberLiteral(rhs),
                      exponent.numerator.magnitude <= UInt64(counter.budget.maximumPolynomialDegree) else {
                    throw EngineFault.unsupported(.unsupportedExponent)
                }
                rules.append(.powerRule)
                let previous = try subtract(exponent, Self.one)
                return .binary(.multiply, .binary(.multiply, .number(exponent), .binary(.power, lhs, .number(previous))), dl)
            }
        case .sine(let argument):
            let derivative = try differentiate(argument, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            rules.append(.sineChainRule)
            return .binary(.multiply, .cosine(argument), derivative)
        case .cosine(let argument):
            let derivative = try differentiate(argument, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            rules.append(.cosineChainRule)
            return .unary(.negate, .binary(.multiply, .sine(argument), derivative))
        case .tangent(let argument):
            let derivative = try differentiate(argument, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            rules.append(.tangentChainRule)
            let cosine = Expr.cosine(argument)
            return .binary(.divide, derivative, .binary(.power, cosine, .number(Self.two)))
        case .hyperbolicTangent(let argument):
            let derivative = try differentiate(argument, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            return .binary(.multiply, .binary(.subtract, .number(Self.one), .binary(.power, .hyperbolicTangent(argument), .number(Self.two))), derivative)
        case .hyperbolicSine(let argument):
            let derivative = try differentiate(argument, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            return .binary(.multiply, .hyperbolicCosine(argument), derivative)
        case .hyperbolicCosine(let argument):
            let derivative = try differentiate(argument, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            return .binary(.multiply, .hyperbolicSine(argument), derivative)
        case .arctangent(let argument):
            let derivative = try differentiate(argument, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            rules.append(.arctangentChainRule)
            return .binary(.divide, derivative, .binary(.add, .number(Self.one), .binary(.power, argument, .number(Self.two))))
        case .exponential(let argument):
            let derivative = try differentiate(argument, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            rules.append(.exponentialChainRule)
            return .binary(.multiply, .exponential(argument), derivative)
        case .naturalLogarithm(let argument):
            let derivative = try differentiate(argument, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            rules.append(.naturalLogChainRule)
            return .binary(.divide, derivative, argument)
        case .logarithm(let base, let argument):
            let baseDerivative = try differentiate(base, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            let argumentDerivative = try differentiate(argument, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            rules.append(.logarithmChainRule)
            let numerator = Expr.binary(.subtract,
                .binary(.multiply, .binary(.divide, argumentDerivative, argument), .naturalLogarithm(base)),
                .binary(.multiply, .naturalLogarithm(argument), .binary(.divide, baseDerivative, base)))
            return .binary(.divide, numerator, .binary(.power, .naturalLogarithm(base), .number(Self.two)))
        case .absoluteValue(let argument):
            let dependsOnVariable = try depends(on: argument, variable: variable, depth: depth + 1, counter: &counter)
            if !dependsOnVariable {
                return .number(Self.zero)
            }
            let derivative = try differentiate(argument, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            let simplifiedDerivative = try simplifyExpression(derivative, depth: depth + 1, counter: &counter, rules: &rules)
            if simplifiedDerivative == .number(Self.zero) { return .number(Self.zero) }
            rules.append(.absoluteValueChainRule)
            return .binary(.multiply, .binary(.divide, argument, .absoluteValue(argument)), simplifiedDerivative)
        case .floor, .ceiling, .sign, .minimum, .maximum:
            throw EngineFault.unsupported(.unsupportedExpression)
        }
    }

    func filterSolutions(
        _ set: SymbolicSolutionSet, conditions: [SymbolicCondition], variable: Symbol, counter: inout WorkCounter
    ) throws -> (set: SymbolicSolutionSet, candidates: [SymbolicSolutionCandidate], unresolved: Bool) {
        switch set {
        case .allValues:
            return conditions.isEmpty
                ? (.allValues, [], false)
                : (.conditionalAllValues(conditions), [], true)
        case .conditionalAllValues(let conditions):
            return (.conditionalAllValues(conditions), [], true)
        case .noValues:
            return (.noValues, [], false)
        case .finite:
            break
        }
        guard case .finite(let roots) = set else { return (set, [], false) }
        var accepted: [Expr] = []
        var classified: [SymbolicSolutionCandidate] = []
        var unresolved = false
        for candidate in roots {
            let bindings = [variable: candidate]
            var candidateConditions: [SymbolicCondition] = []
            var state: SymbolicSolutionConditionStatus = .satisfied
            for requirement in conditions {
                let substituted = try substitute(requirement.condition, bindings: bindings, depth: 0, counter: &counter)
                candidateConditions.append(SymbolicCondition(condition: substituted, origin: requirement.origin))
                switch try exactTruth(of: substituted, depth: 0, counter: &counter) {
                    case .unknown:
                        state = .unknown
                        unresolved = true
                        continue
                    case .undefined:
                        state = .undefined
                        break
                    case .rejected:
                        state = .rejected
                        break
                    case .satisfied:
                        break
                }
                if state == .undefined || state == .rejected { break }
            }
            classified.append(SymbolicSolutionCandidate(value: candidate, conditions: candidateConditions, conditionStatus: state))
            if state == .satisfied { accepted.append(candidate) }
        }
        return (.finite(accepted), classified, unresolved)
    }
}
