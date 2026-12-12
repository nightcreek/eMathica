import MathSemantics

/// Internal candidate only: coefficients describe a polynomial on all real numbers.
/// This is not an Expr adapter: callers must not discard an original expression's domain
/// restrictions when constructing coefficients. Parameters, rational functions and improper
/// integrals are outside this operation. Arithmetic and intermediate values remain bounded.
struct DefinitePolynomialIntegralResult {
    let status: SymbolicComputationStatus
    let value: ExactNumber?
    let diagnostic: SymbolicDiagnosticCode?
}

extension SymbolicComputationEngine {
    func integratePolynomialExactly(
        coefficients: [Int: ExactNumber], from lower: ExactNumber, to upper: ExactNumber,
        cancellation: SymbolicCancellation? = nil
    ) -> DefinitePolynomialIntegralResult {
        var counter = WorkCounter(budget: budget, cancellation: cancellation)
        do {
            let value = try definitePolynomialValue(coefficients, from: lower, to: upper, counter: &counter)
            return DefinitePolynomialIntegralResult(status: .completed, value: value, diagnostic: nil)
        } catch let fault as EngineFault {
            return definitePolynomialFailure(fault)
        } catch {
            return DefinitePolynomialIntegralResult(status: .failed, value: nil, diagnostic: .computationFailed)
        }
    }

    func definitePolynomialValue(
        _ coefficients: [Int: ExactNumber], from lower: ExactNumber, to upper: ExactNumber,
        counter: inout WorkCounter
    ) throws -> ExactNumber {
        try counter.step()
        for degree in coefficients.keys {
            try counter.step()
            guard degree >= 0 else { throw EngineFault.unsupported(.unsupportedPolynomialShape) }
            guard degree < counter.budget.maximumPolynomialDegree,
                  Int64(exactly: degree + 1) != nil else {
                throw EngineFault.budgetExceeded(.polynomialDegreeExceeded)
            }
        }
        try counter.step() // Includes cancellation after conversion, before the equal-endpoint return.
        if lower == upper { return Self.zero }
        var primitive: [Int: ExactNumber] = [:]
        for (degree, coefficient) in coefficients.sorted(by: { $0.key < $1.key }) where coefficient != Self.zero {
            try counter.step()
            let exponent = degree + 1
            primitive[exponent] = try divide(coefficient, by: ExactNumber(numerator: Int64(exponent)))
        }
        let atUpper = try evaluatePolynomial(primitive, at: upper, counter: &counter)
        let atLower = try evaluatePolynomial(primitive, at: lower, counter: &counter)
        return try subtract(atUpper, atLower)
    }

    func definitePolynomialFailure(_ fault: EngineFault) -> DefinitePolynomialIntegralResult {
        let status: SymbolicComputationStatus
        switch fault {
        case .unsupported: status = .unsupported
        case .undefined: status = .undefined
        case .budgetExceeded: status = .budgetExceeded
        case .numericalFailure: status = .numericalFailure
        case .cancelled: status = .cancelled
        case .failed: status = .failed
        }
        return DefinitePolynomialIntegralResult(status: status, value: nil, diagnostic: fault.diagnostic)
    }
}

extension SymbolicComputationEngine {
    /// Test-build entry for a polynomial explicitly supplied by its coefficients.
    /// Does not accept a simplified expression or infer its original domain.
    public func integrateDeclaredPolynomialForTesting(
        coefficients: [Int: ExactNumber], from lower: ExactNumber, to upper: ExactNumber
    ) -> (status: SymbolicComputationStatus, value: ExactNumber?) {
        let result = integratePolynomialExactly(coefficients: coefficients, from: lower, to: upper)
        return (result.status, result.value)
    }
}
