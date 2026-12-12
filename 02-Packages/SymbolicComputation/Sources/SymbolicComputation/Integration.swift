import Foundation
import MathSemantics

/// Opaque identity for one arbitrary constant in an antiderivative component.
public struct IntegrationConstantIdentity: Hashable, Sendable {
    private let value: UUID

    /// Creates a fresh in-memory identity for one arbitrary integration constant.
    public init() { value = UUID() }
}

/// Independent conclusion about how much of the requested real domain is represented.
public enum IntegrationDomainCoverage: Hashable, Sendable {
    /// The returned branches are proved to cover the requested real domain.
    case complete
    /// Only a strict subset of the requested real domain is represented.
    case partial
    /// The implementation could not establish branch coverage.
    case unknown
}

/// Independent conclusion about whether the returned components describe every primitive.
public enum PrimitiveFamilyCompleteness: Hashable, Sendable {
    /// Every primitive on the represented domain is described by the returned family.
    case complete
    /// Some candidate primitives or domain components remain unaccounted for.
    case partial
    /// The implementation could not establish family completeness.
    case unknown
}

/// Evidence attached to one returned primitive representative.
public enum PrimitiveVerificationState: Hashable, Sendable {
    /// Exact differentiation and comparison established the identity on the component's verification domain.
    case verified
    /// The identity holds only under an explicitly narrower domain or additional condition.
    case conditional
    /// A supported integration rule produced the candidate, but exact comparison was unavailable.
    case trustedRuleCandidate
    /// The implementation could not verify the derivative identity.
    case unknown
}

/// One connected-domain representative and its independent additive constant.
public struct PrimitiveComponent: Sendable {
    /// The real domain branch on which this representative is offered.
    public let domain: Condition
    /// One primitive representative; its arbitrary constant is carried separately.
    public let representative: Expr
    /// Identity for this component's independent arbitrary constant.
    public let constantIdentity: IntegrationConstantIdentity
    /// Symbols other than the integration variable on which this constant may depend.
    public let constantParameterDependencies: [Symbol]
    /// Domain on which exact derivative comparison was performed.
    public let verificationDomain: Condition
    /// Evidence level for the derivative identity of this representative.
    public let verification: PrimitiveVerificationState
}

/// Typed result for an indefinite integration request.
public struct SymbolicIntegrationResult: Sendable {
    /// The exact integrand submitted by the caller.
    public let input: Expr
    /// The declaration-identity symbol with respect to which integration was requested.
    public let variable: Symbol
    /// Primitive representatives with their component domains, constants, and evidence.
    public let components: [PrimitiveComponent]
    /// Input-domain restrictions, function-domain restrictions, and caller assumptions.
    public let preservedConditions: [SymbolicCondition]
    /// Free symbols other than the integration variable that can parameterize the family.
    public let parameterDependencies: [Symbol]
    /// Execution state, independent of derivative verification and family completeness.
    public let status: SymbolicComputationStatus
    /// Whether the represented components cover the requested real domain.
    public let domainCoverage: IntegrationDomainCoverage
    /// Whether every primitive on the requested domain is represented.
    public let familyCompleteness: PrimitiveFamilyCompleteness
    /// Typed reasons for incomplete or failed work.
    public let diagnostics: [SymbolicDiagnosticCode]
    /// Algorithm trace only; the verification field carries the mathematical evidence level.
    public let rules: [SymbolicRule]
}

private struct IntegrationDraft {
    let domain: Condition
    let representative: Expr
    let verification: PrimitiveVerificationState
    let verificationDomain: Condition
    var partitionComplete: Bool = true
}

private struct AlgebraicTerm {
    var coefficient: ExactNumber
    var factors: [Expr: ExactNumber]
}

struct IntegrationPartialFractionDecomposition {
    let polynomialPart: Expr
    let terms: [Expr]
    let reconstruction: Expr
    fileprivate let partialTerms: [RationalPartialTerm]
}

private struct RationalFactorTerm {
    let polynomial: [Int: ExactNumber]
    let multiplicity: Int
}

private struct RationalPartialTerm {
    let factor: [Int: ExactNumber]
    let denominatorPower: Int
    let numerator: [Int: ExactNumber]
}

extension SymbolicComputationEngine {
    /// Returns a typed family of real primitive representatives for the supported expression subset.
    public func integrate(
        _ input: Expr,
        withRespectTo variable: Symbol,
        context: SymbolicComputationContext? = nil
    ) -> SymbolicIntegrationResult {
        let resolved = resolvedContext(context)
        var counter = WorkCounter(budget: resolved.budget, cancellation: resolved.cancellation)
        var rules: [SymbolicRule] = []
        var diagnostics: [SymbolicDiagnosticCode] = []
        var preserved: [SymbolicCondition] = contextConditions(resolved)
        var parameters: [Symbol] = []
        do {
            try counter.visit(depth: 0)
            preserved = uniqueConditions(try domainConditions(in: input, counter: &counter) + preserved)
            parameters = try parameterSymbols(in: input, variable: variable, context: resolved, counter: &counter)
            let generatedDrafts = try integrateSupported(
                input, variable: variable, context: resolved, counter: &counter, rules: &rules
            )
            var drafts: [IntegrationDraft] = []
            for draft in generatedDrafts {
                try counter.step()
                if try !provablyEmptyIntersection(
                    draft.domain, with: preserved.map(\.condition), variable: variable, counter: &counter
                ) { drafts.append(draft) }
            }
            guard !drafts.isEmpty else { throw EngineFault.unsupported(.unsupportedExpression) }

            let contextIsUnrestricted = resolved.functionDomainCondition == nil && resolved.assumptions.isEmpty
            let partitionIsProven = drafts.allSatisfy(\.partitionComplete)
            let coverage: IntegrationDomainCoverage = contextIsUnrestricted && partitionIsProven ? .complete : .unknown
            var components: [PrimitiveComponent] = []
            var everyCandidateVerified = true
            var hasBoundaryLimitedCandidate = false

            for draft in drafts {
                try counter.step()
                let differentiated = try differentiate(
                    draft.representative, variable: variable, depth: 0,
                    counter: &counter, rules: &rules
                )
                let simplified = try simplifyExpression(differentiated, depth: 0, counter: &counter, rules: &rules)
                let normalizedIntegrand = canonicalizeSquareRoots(input)
                let normalizedDerivative = canonicalizeSquareRoots(simplified)
                let exact = try exactEquivalent(
                    normalizedDerivative, normalizedIntegrand,
                    counter: &counter, variable: variable, context: resolved, rules: &rules
                )
                let verification: PrimitiveVerificationState
                if exact && contextIsUnrestricted && (
                    draft.verification == PrimitiveVerificationState.verified
                        || draft.verification == PrimitiveVerificationState.trustedRuleCandidate
                ) {
                    verification = .verified
                } else if exact && draft.verification == PrimitiveVerificationState.conditional {
                    verification = .conditional
                    hasBoundaryLimitedCandidate = true
                    everyCandidateVerified = false
                } else if !exact && draft.verification == PrimitiveVerificationState.trustedRuleCandidate {
                    verification = .trustedRuleCandidate
                    everyCandidateVerified = false
                } else if exact {
                    verification = .conditional
                    everyCandidateVerified = false
                } else {
                    verification = .unknown
                    everyCandidateVerified = false
                }
                let constantDependencies = parameters.filter { $0 != variable }
                components.append(PrimitiveComponent(
                    domain: combineConditions(preserved.map(\.condition) + [draft.domain]),
                    representative: draft.representative,
                    constantIdentity: IntegrationConstantIdentity(),
                    constantParameterDependencies: constantDependencies,
                    verificationDomain: draft.verificationDomain,
                    verification: verification
                ))
            }

            if drafts.count > 1 {
                // The only multi-component rule in this first slice proves its split at an exact linear root.
                rules.append(.preserveOriginalDomain)
            }
            let family: PrimitiveFamilyCompleteness =
                coverage == .complete && everyCandidateVerified ? .complete :
                    (coverage == .unknown || hasBoundaryLimitedCandidate ? .partial : .unknown)
            let status: SymbolicComputationStatus =
                family == .complete ? .completed : .partial
            if hasBoundaryLimitedCandidate { diagnostics.append(.conditionCouldNotBeResolved) }
            if coverage == .unknown { diagnostics.append(.conditionCouldNotBeResolved) }
            return SymbolicIntegrationResult(
                input: input, variable: variable, components: components,
                preservedConditions: preserved, parameterDependencies: parameters,
                status: status, domainCoverage: coverage, familyCompleteness: family,
                diagnostics: uniqueDiagnostics(diagnostics), rules: rules
            )
        } catch let fault as EngineFault {
            diagnostics.append(fault.diagnostic)
            return integrationFailure(
                input: input, variable: variable, parameters: parameters,
                conditions: preserved, fault: fault, rules: rules, diagnostics: diagnostics
            )
        } catch {
            diagnostics.append(.computationFailed)
            return integrationFailure(
                input: input, variable: variable, parameters: parameters,
                conditions: preserved, fault: .failed(.computationFailed), rules: rules, diagnostics: diagnostics
            )
        }
    }

    private func integrateSupported(
        _ expression: Expr, variable: Symbol, context: SymbolicComputationContext,
        counter: inout WorkCounter, rules: inout [SymbolicRule]
    ) throws -> [IntegrationDraft] {
        try counter.visit(depth: 0)
        let x = Expr.symbol(variable)
        let everywhere = Condition.allOf([])
        let verificationEverywhere = everywhere

        if let polynomial = try polynomial(expression, in: variable, depth: 0, counter: &counter) {
            var terms: [Expr] = []
            for (degree, coefficient) in polynomial.sorted(by: { $0.key < $1.key }) where coefficient != Self.zero {
                guard degree >= 0, degree < counter.budget.maximumPolynomialDegree else {
                    throw EngineFault.budgetExceeded(.polynomialDegreeExceeded)
                }
                let nextExponent = try ExactNumber(numerator: Int64(degree + 1))
                let scale = try divide(coefficient, by: nextExponent)
                let power = Expr.binary(.power, x, .number(nextExponent))
                terms.append(scale == Self.one ? power : .binary(.multiply, .number(scale), power))
                rules.append(.powerIntegrationRule)
            }
            let candidate = terms.dropFirst().reduce(terms.first ?? .number(Self.zero)) {
                .binary(.add, $0, $1)
            }
            if polynomial.isEmpty { return [IntegrationDraft(domain: everywhere, representative: .number(Self.zero), verification: .verified, verificationDomain: verificationEverywhere)] }
            return [IntegrationDraft(domain: everywhere, representative: candidate, verification: .verified, verificationDomain: verificationEverywhere)]
        }

        if try !depends(on: expression, variable: variable, depth: 0, counter: &counter) {
            rules.append(.constantIntegrationRule)
            return [IntegrationDraft(domain: everywhere, representative: .binary(.multiply, expression, x), verification: .verified, verificationDomain: verificationEverywhere)]
        }

        if case .binary(.divide, let numerator, let denominator) = expression,
           exactNumberLiteral(numerator) == nil,
           try !depends(on: numerator, variable: variable, depth: 0, counter: &counter),
           try depends(on: denominator, variable: variable, depth: 0, counter: &counter) {
            let reciprocal = Expr.binary(.divide, .number(Self.one), denominator)
            let drafts = try integrateSupported(
                reciprocal, variable: variable, context: context, counter: &counter, rules: &rules
            )
            return drafts.map {
                IntegrationDraft(
                    domain: $0.domain,
                    representative: .binary(.multiply, numerator, $0.representative),
                    verification: $0.verification,
                    verificationDomain: $0.verificationDomain,
                    partitionComplete: $0.partitionComplete
                )
            }
        }

        if containsRationalOperation(expression),
           try depends(on: expression, variable: variable, depth: 0, counter: &counter) {
            if let drafts = try integrateRationalFunction(
                expression, variable: variable, context: context, counter: &counter, rules: &rules
            ) { return drafts }
        }

        if let shifted = reciprocalLinearShift(expression, variable: variable) {
            rules.append(.logarithmIntegrationRule)
            let negativeDomain = Condition.comparison(.lessThan, x, .number(shifted))
            let positiveDomain = Condition.comparison(.greaterThan, x, .number(shifted))
            let negativeArgument = Expr.binary(.subtract, .number(shifted), x)
            let positiveArgument = Expr.binary(.subtract, x, .number(shifted))
            return [
                IntegrationDraft(domain: negativeDomain, representative: .naturalLogarithm(negativeArgument), verification: .verified, verificationDomain: negativeDomain),
                IntegrationDraft(domain: positiveDomain, representative: .naturalLogarithm(positiveArgument), verification: .verified, verificationDomain: positiveDomain),
            ]
        }

        if expression == .sine(x) {
            rules.append(.sineIntegrationRule)
            return [IntegrationDraft(domain: everywhere, representative: .unary(.negate, .cosine(x)), verification: .verified, verificationDomain: everywhere)]
        }
        if expression == .cosine(x) {
            rules.append(.cosineIntegrationRule)
            return [IntegrationDraft(domain: everywhere, representative: .sine(x), verification: .verified, verificationDomain: everywhere)]
        }

        if expression == .unary(.squareRoot, x) {
            let exponent = Expr.number(try ExactNumber(numerator: 3, denominator: 2))
            let coefficient = Expr.number(try ExactNumber(numerator: 2, denominator: 3))
            let candidate = Expr.binary(.multiply, coefficient, .binary(.power, x, exponent))
            rules.append(.powerIntegrationRule)
            return [IntegrationDraft(
                domain: .comparison(.greaterThanOrEqual, x, .number(Self.zero)),
                representative: candidate,
                verification: .conditional,
                verificationDomain: .comparison(.greaterThan, x, .number(Self.zero))
            )]
        }

        if case .binary(.power, .symbol(let base), .number(let exponent)) = expression,
           base == variable, exponent.denominator > 1, exponent.denominator.isMultiple(of: 2),
           exponent.numerator > 0 {
            let incremented = try add(exponent, Self.one)
            guard incremented.numerator != 0 else { throw EngineFault.unsupported(.unsupportedExponent) }
            let coefficient = try divide(Self.one, by: incremented)
            let candidate = Expr.binary(.multiply, .number(coefficient), .binary(.power, x, .number(incremented)))
            rules.append(.powerIntegrationRule)
            let positive = Condition.comparison(.greaterThan, x, .number(Self.zero))
            return [IntegrationDraft(
                domain: .comparison(.greaterThanOrEqual, x, .number(Self.zero)),
                representative: candidate, verification: .conditional, verificationDomain: positive
            )]
        }

        if case .binary(.add, let lhs, let rhs) = expression {
            return try combineIntegrals(
                integrateSupported(lhs, variable: variable, context: context, counter: &counter, rules: &rules),
                integrateSupported(rhs, variable: variable, context: context, counter: &counter, rules: &rules),
                operation: .add, counter: &counter
            )
        }
        if case .binary(.subtract, let lhs, let rhs) = expression {
            return try combineIntegrals(
                integrateSupported(lhs, variable: variable, context: context, counter: &counter, rules: &rules),
                integrateSupported(rhs, variable: variable, context: context, counter: &counter, rules: &rules),
                operation: .subtract, counter: &counter
            )
        }
        if case .binary(.multiply, let lhs, let rhs) = expression {
            let lhsDepends = try depends(on: lhs, variable: variable, depth: 0, counter: &counter)
            let rhsDepends = try depends(on: rhs, variable: variable, depth: 0, counter: &counter)
            if lhsDepends != rhsDepends {
                let constant = lhsDepends ? rhs : lhs
                let varying = lhsDepends ? lhs : rhs
                return try integrateSupported(varying, variable: variable, context: context, counter: &counter, rules: &rules).map {
                    IntegrationDraft(
                        domain: $0.domain,
                        representative: .binary(.multiply, constant, $0.representative),
                        verification: $0.verification,
                        verificationDomain: $0.verificationDomain
                    )
                }
            }
        }
        if case .binary(.power, _, let exponent) = expression,
           exactNumberLiteral(exponent) == nil {
            throw EngineFault.unsupported(.unsupportedExponent)
        }
        throw EngineFault.unsupported(.unsupportedExpression)
    }

    func partialFractionDecomposition(
        _ expression: Expr, withRespectTo variable: Symbol,
        context: SymbolicComputationContext? = nil
    ) throws -> IntegrationPartialFractionDecomposition? {
        let resolved = resolvedContext(context)
        var counter = WorkCounter(budget: resolved.budget, cancellation: resolved.cancellation)
        var rules: [SymbolicRule] = []
        return try decomposeRationalFunction(expression, variable: variable, counter: &counter, rules: &rules)
    }

    private func integrateRationalFunction(
        _ expression: Expr, variable: Symbol, context: SymbolicComputationContext,
        counter: inout WorkCounter, rules: inout [SymbolicRule]
    ) throws -> [IntegrationDraft]? {
        guard let decomposition = try decomposeRationalFunction(
            expression, variable: variable, counter: &counter, rules: &rules
        ) else { return nil }

        let inputForm = try rationalFunctionForm(
            expression, variable: variable, depth: 0, counter: &counter, rules: &rules
        )
        guard let inputForm, !inputForm.hasEmptyDomain else { throw EngineFault.undefined(.divisionByZero) }

        var cuts = Set<ExactNumber>()
        for polynomial in inputForm.excludedPolynomials + [inputForm.denominator] {
            let roots = try rationalRealRoots(of: polynomial, variable: variable, counter: &counter, rules: &rules)
            guard let roots else { throw EngineFault.unsupported(.unsupportedExpression) }
            cuts.formUnion(roots)
        }
        let callerConditions = ([context.functionDomainCondition].compactMap { $0 } + context.assumptions)
        for condition in callerConditions {
            cuts.formUnion(try rationalExcludedPoints(in: condition, variable: variable, depth: 0, counter: &counter))
        }
        let orderedCuts = cuts.sorted { compareExactRationals($0, $1) < 0 }
        let intervals = rationalIntervals(cuts: orderedCuts, variable: variable)
        let polynomialCandidate: Expr
        if let coefficients = try polynomial(decomposition.polynomialPart, in: variable, depth: 0, counter: &counter) {
            let polynomialDrafts = try integrateSupported(
                decomposition.polynomialPart, variable: variable, context: context,
                counter: &counter, rules: &rules
            )
            guard polynomialDrafts.count == 1, let only = polynomialDrafts.first else {
                throw EngineFault.unsupported(.unsupportedExpression)
            }
            _ = coefficients
            polynomialCandidate = only.representative
        } else {
            throw EngineFault.failed(.computationFailed)
        }

        var drafts: [IntegrationDraft] = []
        for (intervalIndex, interval) in intervals.enumerated() {
            try counter.step()
            var terms: [Expr] = [polynomialCandidate]
            var verification: PrimitiveVerificationState = .verified
            for partial in decomposition.partialTerms {
                terms.append(try integratePartialTerm(
                    partial, variable: variable, intervalIndex: intervalIndex,
                    cuts: orderedCuts, counter: &counter, rules: &rules
                ))
                if try partialTermNeedsTrustedVerification(partial, counter: &counter) {
                    verification = .trustedRuleCandidate
                }
            }
            let representative = terms.dropFirst().reduce(terms.first ?? .number(Self.zero)) {
                .binary(.add, $0, $1)
            }
            drafts.append(IntegrationDraft(
                domain: interval,
                representative: representative,
                verification: verification,
                verificationDomain: interval
            ))
        }
        rules.append(.partialFractionDecomposition)
        return drafts
    }

    private func decomposeRationalFunction(
        _ expression: Expr, variable: Symbol, counter: inout WorkCounter, rules: inout [SymbolicRule]
    ) throws -> IntegrationPartialFractionDecomposition? {
        guard let form = try rationalFunctionForm(
            expression, variable: variable, depth: 0, counter: &counter, rules: &rules
        ), !form.hasEmptyDomain,
        let denominatorDegree = form.denominator.keys.max() else { return nil }

        if denominatorDegree == 0 {
            let polynomialExpression = polynomialExpressionForIntegration(form.numerator, variable: variable)
            return IntegrationPartialFractionDecomposition(
                polynomialPart: polynomialExpression, terms: [], reconstruction: polynomialExpression,
                partialTerms: []
            )
        }

        let (polynomialPart, properNumerator) = try polynomialQuotientAndRemainderForIntegration(
            form.numerator, dividedBy: form.denominator, counter: &counter
        )
        let factorization = try factorExpression(
            polynomialExpressionForIntegration(form.denominator, variable: variable),
            counter: &counter, rules: &rules
        )
        guard factorization.complete else { throw EngineFault.unsupported(.unsupportedExpression) }
        let factors = try rationalFactors(in: factorization.expression, variable: variable, counter: &counter)
        guard !factors.isEmpty else { throw EngineFault.unsupported(.unsupportedExpression) }

        var factorProduct: [Int: ExactNumber] = [0: Self.one]
        for factor in factors {
            let powered = try polynomialPowerForIntegration(
                factor.polynomial, exponent: UInt64(factor.multiplicity), counter: &counter
            )
            factorProduct = try polynomialMultiplyForIntegration(factorProduct, powered, counter: &counter)
        }
        guard factorProduct == form.denominator else { throw EngineFault.failed(.computationFailed) }

        var unknowns: [(factorIndex: Int, denominatorPower: Int, numeratorPower: Int)] = []
        for (factorIndex, factor) in factors.enumerated() {
            guard let degree = factor.polynomial.keys.max(), degree > 0 else {
                throw EngineFault.unsupported(.unsupportedExpression)
            }
            for denominatorPower in 1...factor.multiplicity {
                for numeratorPower in 0..<degree {
                    unknowns.append((factorIndex, denominatorPower, numeratorPower))
                }
            }
        }
        guard unknowns.count == denominatorDegree,
              unknowns.count <= counter.budget.maximumExpandedTerms else {
            throw EngineFault.budgetExceeded(.expansionBudgetExceeded)
        }

        var basisPolynomials: [[Int: ExactNumber]] = []
        for unknown in unknowns {
            let factor = factors[unknown.factorIndex].polynomial
            var quotient = form.denominator
            for _ in 0..<unknown.denominatorPower {
                let division = try polynomialQuotientAndRemainderForIntegration(
                    quotient, dividedBy: factor, counter: &counter
                )
                guard division.remainder.isEmpty else { throw EngineFault.failed(.computationFailed) }
                quotient = division.quotient
            }
            let monomial = [unknown.numeratorPower: Self.one]
            basisPolynomials.append(try polynomialMultiplyForIntegration(quotient, monomial, counter: &counter))
        }

        let solution = try solveExactLinearSystem(
            basis: basisPolynomials, target: properNumerator,
            dimension: denominatorDegree, counter: &counter
        )
        guard solution.count == unknowns.count else { throw EngineFault.failed(.computationFailed) }

        var reconstructedRemainder: [Int: ExactNumber] = [:]
        for (index, coefficient) in solution.enumerated() where coefficient != Self.zero {
            reconstructedRemainder = try polynomialAddForIntegration(
                reconstructedRemainder,
                try polynomialScaleForIntegration(basisPolynomials[index], by: coefficient, counter: &counter),
                counter: &counter
            )
        }
        guard reconstructedRemainder == properNumerator else { throw EngineFault.failed(.computationFailed) }

        var grouped: [String: [Int: ExactNumber]] = [:]
        var partialTerms: [RationalPartialTerm] = []
        var keys: [(factorIndex: Int, denominatorPower: Int)] = []
        for (index, unknown) in unknowns.enumerated() {
            let key = "\(unknown.factorIndex):\(unknown.denominatorPower)"
            if grouped[key] == nil {
                grouped[key] = [:]
                keys.append((unknown.factorIndex, unknown.denominatorPower))
            }
            if solution[index] != Self.zero { grouped[key]?[unknown.numeratorPower] = solution[index] }
        }
        for key in keys {
            let numerator = grouped["\(key.factorIndex):\(key.denominatorPower)"] ?? [:]
            if numerator.isEmpty { continue }
            partialTerms.append(RationalPartialTerm(
                factor: factors[key.factorIndex].polynomial,
                denominatorPower: key.denominatorPower,
                numerator: numerator
            ))
        }
        let polynomialExpression = polynomialExpressionForIntegration(polynomialPart, variable: variable)
        let exprTerms = partialTerms.map { partial -> Expr in
            let numerator = polynomialExpressionForIntegration(partial.numerator, variable: variable)
            let factor = polynomialExpressionForIntegration(partial.factor, variable: variable)
            let denominator = partial.denominatorPower == 1
                ? factor
                : Expr.binary(.power, factor, .number(try! ExactNumber(numerator: Int64(partial.denominatorPower))))
            return .binary(.divide, numerator, denominator)
        }
        let reconstruction = exprTerms.reduce(polynomialExpression) { .binary(.add, $0, $1) }
        return IntegrationPartialFractionDecomposition(
            polynomialPart: polynomialExpression, terms: exprTerms, reconstruction: reconstruction,
            partialTerms: partialTerms
        )
    }

    private func rationalFactors(
        in expression: Expr, variable: Symbol, counter: inout WorkCounter
    ) throws -> [RationalFactorTerm] {
        var factors: [RationalFactorTerm] = []
        func collect(_ expression: Expr, _ multiplicity: Int) throws {
            try counter.step()
            switch expression {
            case .number:
                return
            case .binary(.multiply, let lhs, let rhs):
                try collect(lhs, multiplicity)
                try collect(rhs, multiplicity)
            case .binary(.power, let base, .number(let exponent)) where exponent.denominator == 1 && exponent.numerator > 0:
                guard exponent.numerator <= Int64(counter.budget.maximumPolynomialDegree) else {
                    throw EngineFault.budgetExceeded(.polynomialDegreeExceeded)
                }
                try collect(base, Int(exponent.numerator))
            default:
                guard let parsed = try polynomial(expression, in: variable, depth: 0, counter: &counter),
                      let degree = parsed.keys.max(), degree > 0 else {
                    throw EngineFault.unsupported(.unsupportedExpression)
                }
                let leading = parsed[degree] ?? Self.zero
                guard leading == Self.one else { throw EngineFault.failed(.computationFailed) }
                factors.append(RationalFactorTerm(polynomial: parsed, multiplicity: multiplicity))
            }
        }
        try collect(expression, 1)
        return factors
    }

    private func solveExactLinearSystem(
        basis: [[Int: ExactNumber]], target: [Int: ExactNumber], dimension: Int,
        counter: inout WorkCounter
    ) throws -> [ExactNumber] {
        guard dimension == basis.count,
              dimension <= counter.budget.maximumExpandedTerms else {
            throw EngineFault.budgetExceeded(.expansionBudgetExceeded)
        }
        var matrix = Array(
            repeating: Array(repeating: Self.zero, count: dimension + 1), count: dimension
        )
        for row in 0..<dimension {
            for column in 0..<dimension {
                try counter.step()
                matrix[row][column] = basis[column][row] ?? Self.zero
            }
            matrix[row][dimension] = target[row] ?? Self.zero
        }

        for column in 0..<dimension {
            try counter.step()
            guard let pivot = (column..<dimension).first(where: { matrix[$0][column] != Self.zero }) else {
                throw EngineFault.failed(.computationFailed)
            }
            if pivot != column { matrix.swapAt(pivot, column) }
            let pivotValue = matrix[column][column]
            for index in column...dimension {
                matrix[column][index] = try divide(matrix[column][index], by: pivotValue)
            }
            for row in 0..<dimension where row != column {
                let multiplier = matrix[row][column]
                if multiplier == Self.zero { continue }
                for index in column...dimension {
                    try counter.step()
                    matrix[row][index] = try subtract(
                        matrix[row][index], multiply(multiplier, matrix[column][index])
                    )
                }
            }
        }
        return (0..<dimension).map { matrix[$0][dimension] }
    }

    private func rationalRealRoots(
        of polynomial: [Int: ExactNumber], variable: Symbol,
        counter: inout WorkCounter, rules: inout [SymbolicRule]
    ) throws -> [ExactNumber]? {
        guard let degree = polynomial.keys.max(), degree > 0 else { return [] }
        let factorization = try factorExpression(
            polynomialExpressionForIntegration(polynomial, variable: variable),
            counter: &counter, rules: &rules
        )
        guard factorization.complete else { return nil }
        let factors = try rationalFactors(in: factorization.expression, variable: variable, counter: &counter)
        var roots: [ExactNumber] = []
        for factor in factors {
            try counter.step()
            guard let factorDegree = factor.polynomial.keys.max() else { continue }
            if factorDegree == 1 {
                let root = try divide(try negate(factor.polynomial[0] ?? Self.zero), by: factor.polynomial[1] ?? Self.one)
                roots.append(root)
            } else if factorDegree == 2 {
                let a = factor.polynomial[2] ?? Self.zero
                let b = factor.polynomial[1] ?? Self.zero
                let c = factor.polynomial[0] ?? Self.zero
                let discriminant = try subtract(multiply(b, b), multiply(Self.four, multiply(a, c)))
                if discriminant.numerator > 0, exactSquareRoot(discriminant) == nil { return nil }
                // A positive rational square would already have been split into linear factors.
                if discriminant.numerator >= 0 { return nil }
            } else {
                return nil
            }
        }
        return roots
    }

    private func rationalIntervals(cuts: [ExactNumber], variable: Symbol) -> [Condition] {
        let x = Expr.symbol(variable)
        guard !cuts.isEmpty else { return [.allOf([])] }
        var intervals: [Condition] = []
        for index in 0...cuts.count {
            var bounds: [Condition] = []
            if index > 0 {
                bounds.append(.comparison(.greaterThan, x, .number(cuts[index - 1])))
            }
            if index < cuts.count {
                bounds.append(.comparison(.lessThan, x, .number(cuts[index])))
            }
            intervals.append(bounds.isEmpty ? .allOf([]) : (bounds.count == 1 ? bounds[0] : .allOf(bounds)))
        }
        return intervals
    }

    private func provablyEmptyIntersection(
        _ branch: Condition, with conditions: [Condition], variable: Symbol, counter: inout WorkCounter
    ) throws -> Bool {
        enum Bound {
            case lower(ExactNumber, inclusive: Bool)
            case upper(ExactNumber, inclusive: Bool)
            case equal(ExactNumber)
            case notEqual(ExactNumber)
        }
        func collect(_ condition: Condition, into bounds: inout [Bound], depth: Int) throws {
            try counter.visit(depth: depth)
            switch condition {
            case .allOf(let children):
                for child in children { try collect(child, into: &bounds, depth: depth + 1) }
            case .comparison(let inputRelation, let lhs, let rhs):
                let relation: ComparisonRelation
                let value: ExactNumber
                if case .symbol(let symbol) = lhs, symbol == variable, case .number(let number) = rhs {
                    relation = inputRelation
                    value = number
                } else if case .number(let number) = lhs, case .symbol(let symbol) = rhs, symbol == variable {
                    value = number
                    switch inputRelation {
                    case .lessThan: relation = .greaterThan
                    case .lessThanOrEqual: relation = .greaterThanOrEqual
                    case .greaterThan: relation = .lessThan
                    case .greaterThanOrEqual: relation = .lessThanOrEqual
                    case .equal, .notEqual: relation = inputRelation
                    }
                } else {
                    return
                }
                switch relation {
                case .lessThan: bounds.append(.upper(value, inclusive: false))
                case .lessThanOrEqual: bounds.append(.upper(value, inclusive: true))
                case .greaterThan: bounds.append(.lower(value, inclusive: false))
                case .greaterThanOrEqual: bounds.append(.lower(value, inclusive: true))
                case .equal: bounds.append(.equal(value))
                case .notEqual: bounds.append(.notEqual(value))
                }
            case .isDefined: return
            }
        }
        var bounds: [Bound] = []
        try collect(branch, into: &bounds, depth: 0)
        for condition in conditions { try collect(condition, into: &bounds, depth: 0) }
        var lower: (ExactNumber, Bool)?
        var upper: (ExactNumber, Bool)?
        var equality: ExactNumber?
        var excluded: [ExactNumber] = []
        for bound in bounds {
            switch bound {
            case .lower(let value, let inclusive):
                if let current = lower {
                    let order = compareExactRationals(value, current.0)
                    if order > 0 { lower = (value, inclusive) }
                    else if order == 0 { lower = (value, current.1 && inclusive) }
                } else { lower = (value, inclusive) }
            case .upper(let value, let inclusive):
                if let current = upper {
                    let order = compareExactRationals(value, current.0)
                    if order < 0 { upper = (value, inclusive) }
                    else if order == 0 { upper = (value, current.1 && inclusive) }
                } else { upper = (value, inclusive) }
            case .equal(let value): equality = value
            case .notEqual(let value): excluded.append(value)
            }
        }
        if let equality {
            if let lower {
                let order = compareExactRationals(equality, lower.0)
                if order < 0 || (order == 0 && !lower.1) { return true }
            }
            if let upper {
                let order = compareExactRationals(equality, upper.0)
                if order > 0 || (order == 0 && !upper.1) { return true }
            }
            return excluded.contains(equality)
        }
        if let lower, let upper {
            let order = compareExactRationals(lower.0, upper.0)
            return order > 0 || (order == 0 && (!lower.1 || !upper.1))
        }
        return false
    }

    private func integratePartialTerm(
        _ term: RationalPartialTerm, variable: Symbol, intervalIndex: Int,
        cuts: [ExactNumber], counter: inout WorkCounter, rules: inout [SymbolicRule]
    ) throws -> Expr {
        try counter.step()
        let x = Expr.symbol(variable)
        guard let degree = term.factor.keys.max() else { throw EngineFault.failed(.computationFailed) }
        if degree == 1 {
            let leading = term.factor[1] ?? Self.zero
            let root = try divide(try negate(term.factor[0] ?? Self.zero), by: leading)
            let q: Expr = .binary(.subtract, x, .number(root))
            guard term.factor[1] == Self.one, term.numerator.keys.allSatisfy({ $0 == 0 }) else {
                throw EngineFault.unsupported(.unsupportedExpression)
            }
            let coefficient = term.numerator[0] ?? Self.zero
            if term.denominatorPower == 1 {
                let cutIndex = cuts.firstIndex(of: root)
                guard let cutIndex else { throw EngineFault.failed(.computationFailed) }
                let belowPole = intervalIndex <= cutIndex
                let positiveArgument = belowPole
                    ? Expr.binary(.subtract, .number(root), x)
                    : q
                let logarithm = Expr.naturalLogarithm(positiveArgument)
                rules.append(.logarithmIntegrationRule)
                return coefficient == Self.one
                    ? logarithm
                    : .binary(.multiply, .number(coefficient), logarithm)
            }
            let oneMinusPower = 1 - term.denominatorPower
            let scale = try divide(coefficient, by: ExactNumber(numerator: Int64(oneMinusPower)))
            let power = Expr.binary(.power, q, .number(try ExactNumber(numerator: Int64(oneMinusPower))))
            rules.append(.powerIntegrationRule)
            return scale == Self.one ? power : .binary(.multiply, .number(scale), power)
        }

        guard degree == 2, term.denominatorPower == 1,
              let a = term.factor[2], a == Self.one else {
            throw EngineFault.unsupported(.unsupportedExpression)
        }
        let linear = term.factor[1] ?? Self.zero
        let constant = term.factor[0] ?? Self.zero
        let discriminant = try subtract(multiply(linear, linear), multiply(Self.four, constant))
        guard discriminant.numerator < 0 else {
            throw EngineFault.unsupported(.unsupportedExpression)
        }
        let delta = try divide(try negate(discriminant), by: Self.four)
        let square: Expr = exactSquareRoot(delta).map(Expr.number) ?? .unary(.squareRoot, .number(delta))
        let xCoefficient = term.numerator[1] ?? Self.zero
        let constantCoefficient = term.numerator[0] ?? Self.zero
        let logarithmScale = try divide(xCoefficient, by: Self.two)
        let atanScale = try subtract(constantCoefficient, multiply(logarithmScale, linear))
        let q = polynomialExpressionForIntegration(term.factor, variable: variable)
        var outputs: [Expr] = []
        if logarithmScale != Self.zero {
            let logarithm = Expr.naturalLogarithm(q)
            outputs.append(logarithmScale == Self.one ? logarithm : .binary(.multiply, .number(logarithmScale), logarithm))
            rules.append(.logarithmIntegrationRule)
        }
        if atanScale != Self.zero {
            let twoXPlusB = Expr.binary(.add, .binary(.multiply, .number(Self.two), x), .number(linear))
            let denominator = Expr.binary(.multiply, .number(Self.two), square)
            let argument = Expr.binary(.divide, twoXPlusB, denominator)
            let scale = Expr.binary(.divide, .number(atanScale), square)
            let arctangent = Expr.arctangent(argument)
            outputs.append(scale == .number(Self.one) ? arctangent : .binary(.multiply, scale, arctangent))
            rules.append(.arctangentIntegrationRule)
        }
        return outputs.dropFirst().reduce(outputs.first ?? .number(Self.zero)) { .binary(.add, $0, $1) }
    }

    private func partialTermNeedsTrustedVerification(
        _ term: RationalPartialTerm, counter: inout WorkCounter
    ) throws -> Bool {
        guard term.denominatorPower == 1, term.factor.keys.max() == 2 else { return false }
        try counter.step()
        let linear = term.factor[1] ?? Self.zero
        let constant = term.factor[0] ?? Self.zero
        let discriminant = try subtract(multiply(linear, linear), multiply(Self.four, constant))
        let delta = try divide(try negate(discriminant), by: Self.four)
        return exactSquareRoot(delta) == nil
    }

    private func containsRationalOperation(_ expression: Expr) -> Bool {
        switch expression {
        case .binary(.divide, _, _): return true
        case .binary(.power, _, .number(let exponent)) where exponent.denominator == 1 && exponent.numerator < 0:
            return true
        case .binary(_, let lhs, let rhs): return containsRationalOperation(lhs) || containsRationalOperation(rhs)
        case .unary(_, let value), .sine(let value), .cosine(let value), .naturalLogarithm(let value), .arctangent(let value):
            return containsRationalOperation(value)
        case .tangent(let value), .hyperbolicSine(let value), .hyperbolicCosine(let value),
             .hyperbolicTangent(let value), .exponential(let value), .absoluteValue(let value),
             .floor(let value), .ceiling(let value), .sign(let value):
            return containsRationalOperation(value)
        case .logarithm(let lhs, let rhs), .minimum(let lhs, let rhs), .maximum(let lhs, let rhs):
            return containsRationalOperation(lhs) || containsRationalOperation(rhs)
        case .number, .pi, .symbol: return false
        }
    }

    private func rationalExcludedPoints(
        in condition: Condition, variable: Symbol, depth: Int, counter: inout WorkCounter
    ) throws -> [ExactNumber] {
        try counter.visit(depth: depth)
        switch condition {
        case .allOf(let conditions):
            var points: [ExactNumber] = []
            for child in conditions {
                points.append(contentsOf: try rationalExcludedPoints(
                    in: child, variable: variable, depth: depth + 1, counter: &counter
                ))
            }
            return points
        case .comparison(.notEqual, .symbol(let symbol), .number(let point)) where symbol == variable:
            return [point]
        case .comparison(.notEqual, .number(let point), .symbol(let symbol)) where symbol == variable:
            return [point]
        case .isDefined, .comparison:
            return []
        }
    }

    private func compareExactRationals(_ lhs: ExactNumber, _ rhs: ExactNumber) -> Int {
        if lhs.numerator < 0, rhs.numerator >= 0 { return -1 }
        if lhs.numerator >= 0, rhs.numerator < 0 { return 1 }
        let left = lhs.numerator.magnitude.multipliedFullWidth(by: UInt64(rhs.denominator))
        let right = rhs.numerator.magnitude.multipliedFullWidth(by: UInt64(lhs.denominator))
        let magnitudeOrder: Int
        if left.high != right.high { magnitudeOrder = left.high < right.high ? -1 : 1 }
        else if left.low != right.low { magnitudeOrder = left.low < right.low ? -1 : 1 }
        else { magnitudeOrder = 0 }
        return lhs.numerator < 0 ? -magnitudeOrder : magnitudeOrder
    }

    private func combineIntegrals(
        _ lhs: [IntegrationDraft], _ rhs: [IntegrationDraft], operation: BinaryOperation,
        counter: inout WorkCounter
    ) throws -> [IntegrationDraft] {
        let (count, overflow) = lhs.count.multipliedReportingOverflow(by: rhs.count)
        guard !overflow, count <= counter.budget.maximumExpandedTerms else {
            throw EngineFault.budgetExceeded(.expansionBudgetExceeded)
        }
        var combined: [IntegrationDraft] = []
        for left in lhs {
            for right in rhs {
                try counter.step()
                let domain = combineConditions([left.domain, right.domain])
                let verification: PrimitiveVerificationState =
                    left.verification == PrimitiveVerificationState.verified && right.verification == PrimitiveVerificationState.verified
                    ? .verified : .conditional
                combined.append(IntegrationDraft(
                    domain: domain,
                    representative: .binary(operation, left.representative, right.representative),
                    verification: verification,
                    verificationDomain: combineConditions([left.verificationDomain, right.verificationDomain]),
                    partitionComplete: left.partitionComplete && right.partitionComplete && (lhs.count == 1 || rhs.count == 1)
                ))
            }
        }
        return combined
    }

    private func reciprocalLinearShift(_ expression: Expr, variable: Symbol) -> ExactNumber? {
        guard case .binary(.divide, let numerator, let denominator) = expression,
              exactNumberLiteral(numerator) == Self.one,
              let root = linearShiftRoot(denominator, variable: variable) else { return nil }
        return root
    }

    private func linearShiftRoot(_ expression: Expr, variable: Symbol) -> ExactNumber? {
        let x = Expr.symbol(variable)
        if expression == x { return Self.zero }
        guard case .binary(let op, let lhs, let rhs) = expression else { return nil }
        if op == .subtract, lhs == x, let offset = exactNumberLiteral(rhs) { return offset }
        if op == .add {
            if lhs == x, let offset = exactNumberLiteral(rhs) { return try? negate(offset) }
            if rhs == x, let offset = exactNumberLiteral(lhs) { return try? negate(offset) }
        }
        return nil
    }

    private func isUnitReciprocalQuadratic(_ expression: Expr, variable: Symbol) -> Bool {
        guard case .binary(.divide, let numerator, let denominator) = expression,
              exactNumberLiteral(numerator) == Self.one,
              case .binary(.add, let lhs, let rhs) = denominator else { return false }
        let x2 = Expr.binary(.power, .symbol(variable), .number(Self.two))
        return (lhs == x2 && exactNumberLiteral(rhs) == Self.one)
            || (rhs == x2 && exactNumberLiteral(lhs) == Self.one)
    }

    private func exactEquivalent(
        _ lhs: Expr, _ rhs: Expr, counter: inout WorkCounter,
        variable: Symbol, context: SymbolicComputationContext, rules: inout [SymbolicRule]
    ) throws -> Bool {
        if lhs == rhs { return true }
        let rational = checkEquivalence(lhs, rhs, scope: .equalOnCommonDomain, context: context)
        if rational.conclusion == .established {
            rules.append(.establishRationalIdentity)
            return true
        }
        if try polynomialIdentity(lhs, rhs, variable: variable, counter: &counter) {
            rules.append(.establishRationalIdentity)
            return true
        }
        return false
    }

    private func polynomialIdentity(
        _ lhs: Expr, _ rhs: Expr, variable: Symbol, counter: inout WorkCounter
    ) throws -> Bool {
        guard let left = try algebraicPolynomial(lhs, variable: variable, counter: &counter),
              let right = try algebraicPolynomial(rhs, variable: variable, counter: &counter) else { return false }
        return left.count == right.count && left.allSatisfy { term in
            right.contains { $0.factors == term.factors && $0.coefficient == term.coefficient }
        }
    }

    private func canonicalLinearDenominator(_ expression: Expr, variable: Symbol) -> (factor: Expr, sign: ExactNumber)? {
        let x = Expr.symbol(variable)
        if expression == x { return (x, Self.one) }
        guard case .binary(let operation, let lhs, let rhs) = expression else { return nil }
        if operation == .subtract {
            if lhs == x, exactNumberLiteral(rhs) != nil { return (expression, Self.one) }
            if rhs == x, let root = exactNumberLiteral(lhs) {
                return (.binary(.subtract, x, .number(root)), try! ExactNumber(numerator: -1))
            }
        }
        if operation == .add {
            if lhs == x, exactNumberLiteral(rhs) != nil { return (expression, Self.one) }
            if rhs == x, exactNumberLiteral(lhs) != nil {
                return (.binary(.add, x, lhs), Self.one)
            }
        }
        return nil
    }

    private func algebraicPolynomial(
        _ expression: Expr, variable: Symbol, counter: inout WorkCounter
    ) throws -> [AlgebraicTerm]? {
        try counter.visit(depth: 0)
        switch expression {
        case .number(let value):
            return [AlgebraicTerm(coefficient: value, factors: [:])]
        case .unary(.positive, let value): return try algebraicPolynomial(value, variable: variable, counter: &counter)
        case .unary(.negate, let value):
            guard let terms = try algebraicPolynomial(value, variable: variable, counter: &counter) else { return nil }
            return try terms.map { AlgebraicTerm(coefficient: try negate($0.coefficient), factors: $0.factors) }
        case .symbol, .pi, .sine, .cosine, .naturalLogarithm, .arctangent, .unary(.squareRoot, _):
            return [AlgebraicTerm(coefficient: Self.one, factors: [expression: Self.one])]
        case .binary(.add, let lhs, let rhs), .binary(.subtract, let lhs, let rhs):
            guard let left = try algebraicPolynomial(lhs, variable: variable, counter: &counter),
                  let right = try algebraicPolynomial(rhs, variable: variable, counter: &counter) else { return nil }
            return try addPolynomials(left, right, subtracting: {
                if case .binary(.subtract, _, _) = expression { return true }
                return false
            }(), counter: &counter)
        case .binary(.multiply, let lhs, let rhs):
            guard let left = try algebraicPolynomial(lhs, variable: variable, counter: &counter),
                  let right = try algebraicPolynomial(rhs, variable: variable, counter: &counter) else { return nil }
            let (count, overflow) = left.count.multipliedReportingOverflow(by: right.count)
            guard !overflow, count <= counter.budget.maximumExpandedTerms else {
                throw EngineFault.budgetExceeded(.expansionBudgetExceeded)
            }
            var products: [AlgebraicTerm] = []
            for a in left {
                for b in right {
                    try counter.step()
                    var factors = a.factors
                    for (factor, exponent) in b.factors {
                        let old = factors[factor] ?? Self.zero
                        factors[factor] = try add(old, exponent)
                        if factors[factor] == Self.zero { factors.removeValue(forKey: factor) }
                    }
                    products.append(AlgebraicTerm(coefficient: try multiply(a.coefficient, b.coefficient), factors: factors))
                }
            }
            return try mergeLikeTerms(products, counter: &counter)
        case .binary(.divide, let numerator, let denominatorExpression):
            guard let terms = try algebraicPolynomial(numerator, variable: variable, counter: &counter) else { return nil }
            if let denominator = exactNumberLiteral(denominatorExpression) {
                guard denominator != Self.zero else { return nil }
                return try terms.map { AlgebraicTerm(coefficient: try divide($0.coefficient, by: denominator), factors: $0.factors) }
            }
            let canonical = canonicalLinearDenominator(denominatorExpression, variable: variable)
            let denominator = canonical?.factor ?? denominatorExpression
            let denominatorSign = canonical?.sign ?? Self.one
            return try terms.map { term in
                var factors = term.factors
                factors[denominator] = try add(factors[denominator] ?? Self.zero, try negate(Self.one))
                if factors[denominator] == Self.zero { factors.removeValue(forKey: denominator) }
                return AlgebraicTerm(
                    coefficient: try divide(term.coefficient, by: denominatorSign), factors: factors
                )
            }
        case .binary(.power, let base, .number(let exponent)):
            guard exponent.numerator >= 0 || exponent.denominator > 1,
                  exponent.numerator.magnitude <= UInt64(counter.budget.maximumPolynomialDegree * 4) else { return nil }
            if exponent.denominator == 1, exponent.numerator >= 0 {
                guard let baseTerms = try algebraicPolynomial(base, variable: variable, counter: &counter) else { return nil }
                var result = [AlgebraicTerm(coefficient: Self.one, factors: [:])]
                for _ in 0..<Int(exponent.numerator) {
                    result = try multiplyPolynomials(result, baseTerms, counter: &counter)
                }
                return result
            }
            return [AlgebraicTerm(coefficient: Self.one, factors: [base: exponent])]
        case .binary(.power, _, _):
            return nil
        case .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent, .exponential, .absoluteValue, .logarithm, .floor, .ceiling, .sign, .minimum, .maximum:
            return nil
        }
    }

    private func multiplyPolynomials(
        _ lhs: [AlgebraicTerm], _ rhs: [AlgebraicTerm], counter: inout WorkCounter
    ) throws -> [AlgebraicTerm] {
        let (count, overflow) = lhs.count.multipliedReportingOverflow(by: rhs.count)
        guard !overflow, count <= counter.budget.maximumExpandedTerms else {
            throw EngineFault.budgetExceeded(.expansionBudgetExceeded)
        }
        var terms: [AlgebraicTerm] = []
        for a in lhs {
            for b in rhs {
                try counter.step()
                var factors = a.factors
                for (factor, exponent) in b.factors {
                    factors[factor] = try add(factors[factor] ?? Self.zero, exponent)
                    if factors[factor] == Self.zero { factors.removeValue(forKey: factor) }
                }
                terms.append(AlgebraicTerm(coefficient: try multiply(a.coefficient, b.coefficient), factors: factors))
            }
        }
        return try mergeLikeTerms(terms, counter: &counter)
    }

    private func addPolynomials(
        _ lhs: [AlgebraicTerm], _ rhs: [AlgebraicTerm], subtracting: Bool,
        counter: inout WorkCounter
    ) throws -> [AlgebraicTerm] {
        let signed = try rhs.map { term -> AlgebraicTerm in
            AlgebraicTerm(coefficient: subtracting ? try negate(term.coefficient) : term.coefficient, factors: term.factors)
        }
        return try mergeLikeTerms(lhs + signed, counter: &counter)
    }

    private func mergeLikeTerms(
        _ terms: [AlgebraicTerm], counter: inout WorkCounter
    ) throws -> [AlgebraicTerm] {
        var result: [AlgebraicTerm] = []
        for term in terms {
            try counter.step()
            if let index = result.firstIndex(where: { $0.factors == term.factors }) {
                result[index].coefficient = try add(result[index].coefficient, term.coefficient)
                if result[index].coefficient == Self.zero { result.remove(at: index) }
            } else if term.coefficient != Self.zero {
                result.append(term)
            }
        }
        return result
    }

    private func canonicalizeSquareRoots(_ expression: Expr) -> Expr {
        switch expression {
        case .number, .pi, .symbol: return expression
        case .unary(.squareRoot, let argument):
            return .binary(.power, canonicalizeSquareRoots(argument), .number(try! ExactNumber(numerator: 1, denominator: 2)))
        case .unary(let operation, let argument): return .unary(operation, canonicalizeSquareRoots(argument))
        case .binary(let operation, let lhs, let rhs):
            return .binary(operation, canonicalizeSquareRoots(lhs), canonicalizeSquareRoots(rhs))
        case .sine(let argument): return .sine(canonicalizeSquareRoots(argument))
        case .cosine(let argument): return .cosine(canonicalizeSquareRoots(argument))
        case .naturalLogarithm(let argument): return .naturalLogarithm(canonicalizeSquareRoots(argument))
        case .arctangent(let argument): return .arctangent(canonicalizeSquareRoots(argument))
        case .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent, .exponential, .absoluteValue, .logarithm, .floor, .ceiling, .sign, .minimum, .maximum:
            // These nodes are outside the bounded algebraic verifier.
            return expression
        }
    }

    private func combineConditions(_ conditions: [Condition]) -> Condition {
        let flattened = conditions.flatMap { condition -> [Condition] in
            if case .allOf(let children) = condition { return children }
            return [condition]
        }
        var seen: Set<Condition> = []
        let unique = flattened.filter { seen.insert($0).inserted }
        return unique.isEmpty ? .allOf([]) : (unique.count == 1 ? unique[0] : .allOf(unique))
    }

    private func parameterSymbols(
        in expression: Expr, variable: Symbol, context: SymbolicComputationContext,
        counter: inout WorkCounter
    ) throws -> [Symbol] {
        var result: [Symbol] = []
        var seen: Set<Symbol> = []
        let all = try expression.symbols()
        let conditions = ([context.functionDomainCondition].compactMap { $0 } + context.assumptions)
        let constrained = try conditions.flatMap { try $0.symbols() }
        for symbol in all + constrained where symbol != variable && seen.insert(symbol).inserted {
            try counter.visit(depth: 0)
            result.append(symbol)
        }
        return result
    }

    private func uniqueDiagnostics(_ diagnostics: [SymbolicDiagnosticCode]) -> [SymbolicDiagnosticCode] {
        var seen: Set<SymbolicDiagnosticCode> = []
        return diagnostics.filter { seen.insert($0).inserted }
    }

    private func integrationFailure(
        input: Expr, variable: Symbol, parameters: [Symbol], conditions: [SymbolicCondition],
        fault: EngineFault, rules: [SymbolicRule], diagnostics: [SymbolicDiagnosticCode]
    ) -> SymbolicIntegrationResult {
        let status: SymbolicComputationStatus
        switch fault {
        case .unsupported(let code): status = code == .unsupportedExpression ? .unresolved : .unsupported
        case .undefined: status = .undefined
        case .budgetExceeded: status = .budgetExceeded
        case .cancelled: status = .cancelled
        case .numericalFailure: status = .numericalFailure
        case .failed: status = .failed
        }
        let resultDiagnostics = fault.diagnostic == .unsupportedExpression
            ? uniqueDiagnostics(diagnostics + [.integrationUnresolved]) : uniqueDiagnostics(diagnostics)
        return SymbolicIntegrationResult(
            input: input, variable: variable, components: [], preservedConditions: conditions,
            parameterDependencies: parameters, status: status, domainCoverage: .unknown,
            familyCompleteness: .unknown, diagnostics: resultDiagnostics, rules: rules
        )
    }
}
