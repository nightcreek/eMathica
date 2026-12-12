import MathSemantics

extension SymbolicComputationEngine {
    /// Internal candidate: `input` MUST be the original, unsimplified AST. Expr cannot
    /// certify its provenance. This operation accepts no assumptions or function-domain
    /// context; it must not be used for a function restricted by either. Only the syntax
    /// checked below is supported, so no cancellation of an original domain hole occurs.
    func integrateRawPolynomialExactly(
        _ input: Expr, withRespectTo variable: Symbol, from lower: ExactNumber, to upper: ExactNumber,
        cancellation: SymbolicCancellation? = nil
    ) -> DefinitePolynomialIntegralResult {
        var counter = WorkCounter(budget: budget, cancellation: cancellation)
        do {
            let coefficients = try rawPolynomial(input, variable: variable, depth: 0, counter: &counter)
            let value = try definitePolynomialValue(coefficients, from: lower, to: upper, counter: &counter)
            return DefinitePolynomialIntegralResult(status: .completed, value: value, diagnostic: nil)
        } catch let fault as EngineFault {
            return definitePolynomialFailure(fault)
        } catch {
            return DefinitePolynomialIntegralResult(status: .failed, value: nil, diagnostic: .computationFailed)
        }
    }

    private func rawPolynomial(
        _ input: Expr, variable: Symbol, depth: Int, counter: inout WorkCounter
    ) throws -> [Int: ExactNumber] {
        try counter.visit(depth: depth)
        switch input {
        case .number(let n):
            return n == Self.zero ? [:] : [0: n]
        case .symbol(let symbol):
            guard symbol == variable else { throw EngineFault.unsupported(.unsupportedPolynomialShape) }
            guard 1 < counter.budget.maximumPolynomialDegree else {
                throw EngineFault.budgetExceeded(.polynomialDegreeExceeded)
            }
            return [1: Self.one]
        case .unary(let operation, let operand):
            guard operation == .positive || operation == .negate else {
                throw EngineFault.unsupported(.unsupportedExpression)
            }
            let value = try rawPolynomial(operand, variable: variable, depth: depth + 1, counter: &counter)
            guard operation == .negate else { return value }
            var result: [Int: ExactNumber] = [:]
            for (degree, coefficient) in value.sorted(by: { $0.key < $1.key }) {
                try counter.step()
                result[degree] = try subtract(Self.zero, coefficient)
            }
            return result
        case .binary(let operation, let lhs, let rhs):
            let left = try rawPolynomial(lhs, variable: variable, depth: depth + 1, counter: &counter)
            switch operation {
            case .add, .subtract, .multiply:
                let right = try rawPolynomial(rhs, variable: variable, depth: depth + 1, counter: &counter)
                if operation == .multiply { return try rawProduct(left, right, counter: &counter) }
                var result = left
                for (degree, coefficient) in right.sorted(by: { $0.key < $1.key }) {
                    try counter.step()
                    let old = result[degree] ?? Self.zero
                    let value: ExactNumber
                    if operation == .add { value = try add(old, coefficient) }
                    else { value = try subtract(old, coefficient) }
                    if value == Self.zero { result.removeValue(forKey: degree) } else { result[degree] = value }
                    guard result.count <= counter.budget.maximumExpandedTerms else {
                        throw EngineFault.budgetExceeded(.expansionBudgetExceeded)
                    }
                }
                return result
            case .divide:
                let divisor = try rawSignedLiteral(rhs, depth: depth + 1, counter: &counter)
                guard divisor != Self.zero else { throw EngineFault.undefined(.divisionByZero) }
                var result: [Int: ExactNumber] = [:]
                for (degree, coefficient) in left.sorted(by: { $0.key < $1.key }) {
                    try counter.step()
                    result[degree] = try divide(coefficient, by: divisor)
                }
                return result
            case .power:
                try counter.visit(depth: depth + 1)
                guard case .number(let exponent) = rhs, exponent.denominator == 1,
                      exponent.numerator > 0 else { throw EngineFault.unsupported(.unsupportedExponent) }
                guard exponent.numerator <= Int64(counter.budget.maximumPolynomialDegree) else {
                    throw EngineFault.budgetExceeded(.polynomialDegreeExceeded)
                }
                var result: [Int: ExactNumber] = [0: Self.one]
                // Every product, including a zero polynomial, remains inside this counter.
                for _ in 0..<Int(exponent.numerator) {
                    try counter.step()
                    result = try rawProduct(result, left, counter: &counter)
                }
                return result
            }
        default:
            throw EngineFault.unsupported(.unsupportedExpression)
        }
    }

    private func rawSignedLiteral(_ input: Expr, depth: Int, counter: inout WorkCounter) throws -> ExactNumber {
        try counter.visit(depth: depth)
        switch input {
        case .number(let value): return value
        case .unary(let operation, let inner) where operation == .positive || operation == .negate:
            try counter.visit(depth: depth + 1)
            guard case .number(let value) = inner else { throw EngineFault.unsupported(.unsupportedPolynomialShape) }
            if operation == .positive { return value }
            return try subtract(Self.zero, value)
        default: throw EngineFault.unsupported(.unsupportedPolynomialShape)
        }
    }

    private func rawProduct(
        _ lhs: [Int: ExactNumber], _ rhs: [Int: ExactNumber], counter: inout WorkCounter
    ) throws -> [Int: ExactNumber] {
        try counter.step()
        let (pairs, overflow) = lhs.count.multipliedReportingOverflow(by: rhs.count)
        guard !overflow, pairs <= counter.budget.maximumExpandedTerms else {
            throw EngineFault.budgetExceeded(.expansionBudgetExceeded)
        }
        var result: [Int: ExactNumber] = [:]
        for (leftDegree, left) in lhs.sorted(by: { $0.key < $1.key }) {
            for (rightDegree, right) in rhs.sorted(by: { $0.key < $1.key }) {
                try counter.step()
                let (degree, overflow) = leftDegree.addingReportingOverflow(rightDegree)
                guard !overflow, degree < counter.budget.maximumPolynomialDegree else {
                    throw EngineFault.budgetExceeded(.polynomialDegreeExceeded)
                }
                let coefficient = try add(result[degree] ?? Self.zero, multiply(left, right))
                if coefficient == Self.zero { result.removeValue(forKey: degree) } else { result[degree] = coefficient }
            }
        }
        return result
    }
}
