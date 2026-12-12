import Foundation
import MathSemantics

private struct WideUnsigned: Equatable, Comparable {
    let high: UInt64
    let low: UInt64

    static let zero = WideUnsigned(high: 0, low: 0)

    static func product(_ lhs: UInt64, _ rhs: UInt64) -> WideUnsigned {
        let product = lhs.multipliedFullWidth(by: rhs)
        return WideUnsigned(high: product.high, low: product.low)
    }

    static func < (lhs: WideUnsigned, rhs: WideUnsigned) -> Bool {
        lhs.high == rhs.high ? lhs.low < rhs.low : lhs.high < rhs.high
    }

    func adding(_ other: WideUnsigned) -> (value: WideUnsigned, overflow: Bool) {
        let (low, carry) = self.low.addingReportingOverflow(other.low)
        let (partialHigh, firstOverflow) = high.addingReportingOverflow(other.high)
        let (newHigh, secondOverflow) = partialHigh.addingReportingOverflow(carry ? 1 : 0)
        return (WideUnsigned(high: newHigh, low: low), firstOverflow || secondOverflow)
    }

    func subtracting(_ other: WideUnsigned) -> WideUnsigned {
        let (low, borrow) = self.low.subtractingReportingOverflow(other.low)
        let high = self.high - other.high - (borrow ? 1 : 0)
        return WideUnsigned(high: high, low: low)
    }

    func dividing(by divisor: UInt64) -> (quotient: WideUnsigned, remainder: UInt64) {
        precondition(divisor > 0)
        if divisor == 1 { return (self, 0) }
        if high == 0 {
            return (WideUnsigned(high: 0, low: low / divisor), low % divisor)
        }
        var quotientHigh: UInt64 = 0
        var quotientLow: UInt64 = 0
        var remainder: UInt64 = 0

        for position in stride(from: 127, through: 0, by: -1) {
            let bit = position >= 64
                ? (high >> UInt64(position - 64)) & 1
                : (low >> UInt64(position)) & 1
            remainder = remainder * 2 + bit
            if remainder >= divisor {
                remainder -= divisor
                if position >= 64 {
                    quotientHigh |= UInt64(1) << UInt64(position - 64)
                } else {
                    quotientLow |= UInt64(1) << UInt64(position)
                }
            }
        }

        return (WideUnsigned(high: quotientHigh, low: quotientLow), remainder)
    }
}

private struct WideSigned {
    let isNegative: Bool
    let magnitude: WideUnsigned

    init(isNegative: Bool, magnitude: WideUnsigned) {
        self.isNegative = isNegative && magnitude != .zero
        self.magnitude = magnitude
    }

    init(productOf value: Int64, by scale: UInt64) {
        self.init(
            isNegative: value < 0,
            magnitude: WideUnsigned.product(value.magnitude, scale)
        )
    }

    func negated() -> WideSigned {
        WideSigned(isNegative: !isNegative, magnitude: magnitude)
    }

    func adding(_ other: WideSigned) -> WideSigned? {
        if isNegative == other.isNegative {
            let sum = magnitude.adding(other.magnitude)
            guard sum.overflow == false else { return nil }
            return WideSigned(isNegative: isNegative, magnitude: sum.value)
        }
        if magnitude >= other.magnitude {
            return WideSigned(isNegative: isNegative, magnitude: magnitude.subtracting(other.magnitude))
        }
        return WideSigned(isNegative: other.isNegative, magnitude: other.magnitude.subtracting(magnitude))
    }
}

/// Bounded work limits for the first exact, single-variable symbolic-computation slice.
public struct SymbolicComputationBudget: Hashable, Sendable {
    public let maximumNodeVisits: Int
    public let maximumSteps: Int
    public let maximumExpandedTerms: Int
    public let maximumPolynomialDegree: Int

    public init(
        maximumNodeVisits: Int = 20_000,
        maximumSteps: Int = 20_000,
        maximumExpandedTerms: Int = 4_096,
        maximumPolynomialDegree: Int = 64
    ) {
        self.maximumNodeVisits = max(1, maximumNodeVisits)
        self.maximumSteps = max(1, maximumSteps)
        self.maximumExpandedTerms = max(1, maximumExpandedTerms)
        self.maximumPolynomialDegree = max(1, maximumPolynomialDegree)
    }

    public static let standard = SymbolicComputationBudget()
}

/// A cooperative cancellation signal for one synchronous symbolic operation.
public final class SymbolicCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

/// Immutable, per-operation constraints and execution controls for the synchronous CAS kernel.
public struct SymbolicComputationContext: Sendable {
    /// A function's inherited input-domain restriction, distinct from caller assumptions.
    public let functionDomainCondition: Condition?
    /// Explicit premises supplied by this CAS operation; they never mutate FunctionDefinition.
    public let assumptions: [Condition]
    public let budget: SymbolicComputationBudget
    public let cancellation: SymbolicCancellation?

    public init(
        functionDomainCondition: Condition? = nil,
        assumptions: [Condition] = [],
        budget: SymbolicComputationBudget = .standard,
        cancellation: SymbolicCancellation? = nil
    ) {
        self.functionDomainCondition = functionDomainCondition
        self.assumptions = assumptions
        self.budget = budget
        self.cancellation = cancellation
    }
}

public enum SymbolicComputationStatus: Hashable, Sendable {
    case completed
    case conditional
    case partial
    case unresolved
    case unsupported
    case undefined
    case budgetExceeded
    case cancelled
    case numericalFailure
    case failed
}

public enum SymbolicDiagnosticCode: Hashable, Sendable {
    case unsupportedExpression
    case unsupportedEquation
    case unsupportedExponent
    case unsupportedPolynomialShape
    case zeroPolynomialFactorization
    case factorizationIncomplete
    case exactArithmeticOverflow
    case divisionByZero
    case negativeSquareRoot
    case nonPositiveLogarithmArgument
    case invalidRealPower
    case undefinedAfterSubstitution
    case missingExactBinding(Symbol)
    case missingApproximateBinding(Symbol)
    case nonFiniteApproximation
    case nodeBudgetExceeded
    case stepBudgetExceeded
    case expansionBudgetExceeded
    case polynomialDegreeExceeded
    case conditionCouldNotBeResolved
    case conditionUndefined
    case conditionNotSatisfied
    case rationalExpressionUnsupported
    case integrationUnresolved
    case emptyDomainForEquivalence
    case equivalenceUnresolvedUnderAssumptions
    case rationalDomainWitnessUnavailable
    case cancelled
    case computationFailed
}

/// Typed rule provenance. This is an algorithm trace, not a proof certificate.
public enum SymbolicRule: Hashable, Sendable {
    case combineExactConstants
    case removeAdditiveIdentity
    case removeMultiplicativeIdentity
    case annihilateByZero
    case eliminateDoubleNegation
    case cancelIdenticalQuotient
    case preserveOriginalDomain
    case distributeProduct
    case collectCommonMonomial
    case factorQuadratic
    case factorRepeatedSquare
    case extractPolynomialContent
    case squareFreeDecomposition
    case factorRationalRoot
    case retainIrreducibleQuadratic
    case retainUnresolvedResidual
    case splitKroneckerFactor
    case proveIrreducibleByKronecker
    case normalizeRationalFunction
    case reduceRationalFunction
    case establishRationalIdentity
    case establishRationalIdentityUnderAssumptions
    case refuteRationalIdentity
    case compareRationalDomains
    case countRealPolynomialRoots
    case establishSameRationalDomain
    case refuteRationalDomainEquality
    case substituteByDeclarationIdentity
    case differentiateConstant
    case differentiateSymbol
    case sumRule
    case productRule
    case quotientRule
    case powerRule
    case sineChainRule
    case cosineChainRule
    case tangentChainRule
    case arctangentChainRule
    case exponentialChainRule
    case naturalLogChainRule
    case logarithmChainRule
    case absoluteValueChainRule
    case constantIntegrationRule
    case powerIntegrationRule
    case sineIntegrationRule
    case cosineIntegrationRule
    case logarithmIntegrationRule
    case arctangentIntegrationRule
    case partialFractionDecomposition
    case linearEquationRule
    case quadraticEquationRule
}

public enum SymbolicConditionOrigin: Hashable, Sendable {
    case inputDomain
    case functionDomain
    case explicitAssumption
    case transformationPrecondition
    case derivativeDomain
    case solutionDomain
}

/// A condition remains a typed `MathSemantics.Condition` with its mathematical role attached.
public struct SymbolicCondition: Hashable, Sendable {
    public let condition: Condition
    public let origin: SymbolicConditionOrigin

    public init(condition: Condition, origin: SymbolicConditionOrigin) {
        self.condition = condition
        self.origin = origin
    }
}

public struct SymbolicTransformationResult: Sendable {
    public let input: Expr
    public let candidate: Expr?
    public let conditions: [SymbolicCondition]
    public let status: SymbolicComputationStatus
    public let diagnostics: [SymbolicDiagnosticCode]
    public let rules: [SymbolicRule]
}

/// The mathematical domain on which an equivalence claim is being made.
public enum SymbolicEquivalenceScope: Hashable, Sendable {
    /// Compare values only where both original expressions are defined.
    case equalOnCommonDomain
    /// Require identical real domains as well as equal values throughout that domain.
    case sameDomainAndValues
}

public enum SymbolicEquivalenceConclusion: Hashable, Sendable {
    case established
    case refuted
    case unknown
}

public enum SymbolicEquivalenceSide: Hashable, Sendable {
    case left
    case right
}

/// Exact counterexample data for a `.refuted` result.
public enum SymbolicEquivalenceWitness: Hashable, Sendable {
    case unequalValues(variable: Symbol?, at: ExactNumber, leftValue: ExactNumber, rightValue: ExactNumber)
    case rationalDomainMismatch(variable: Symbol, at: ExactNumber, excludedOn: SymbolicEquivalenceSide)
}

/// A bounded equivalence result. Domain conditions remain separated by operand; assumptions are
/// retained as caller-provided restrictions and are not silently treated as proven facts.
public struct SymbolicEquivalenceResult: Sendable {
    public let left: Expr
    public let right: Expr
    public let scope: SymbolicEquivalenceScope
    public let conclusion: SymbolicEquivalenceConclusion
    public let leftDomainConditions: [SymbolicCondition]
    public let rightDomainConditions: [SymbolicCondition]
    public let assumptions: [SymbolicCondition]
    public let witness: SymbolicEquivalenceWitness?
    public let diagnostics: [SymbolicDiagnosticCode]
    public let rules: [SymbolicRule]

    public var applicableConditions: [SymbolicCondition] {
        var seen: Set<SymbolicCondition> = []
        return (leftDomainConditions + rightDomainConditions + assumptions).filter { seen.insert($0).inserted }
    }
}

public enum SymbolicEvaluationMode: Hashable, Sendable {
    case exact
    case approximateBinary64
}

public enum SymbolicScalarValue: Hashable, Sendable {
    case exact(ExactNumber)
    case approximate(Double)
}

public struct SymbolicEvaluationResult: Sendable {
    public let input: Expr
    public let value: SymbolicScalarValue?
    public let mode: SymbolicEvaluationMode
    public let conditions: [SymbolicCondition]
    public let status: SymbolicComputationStatus
    public let diagnostics: [SymbolicDiagnosticCode]
}

public enum SymbolicSolutionSet: Hashable, Sendable {
    case finite([Expr])
    case allValues
    case conditionalAllValues([SymbolicCondition])
    case noValues
}

/// The condition state for one algebraic candidate produced by equation solving.
public enum SymbolicSolutionConditionStatus: Hashable, Sendable {
    case satisfied
    case rejected
    case undefined
    case unknown
}

enum ExactConditionTruth {
    case satisfied
    case rejected
    case undefined
    case unknown
}

enum ExactConditionOperand {
    case value(ExactNumber)
    case undefined
    case unknown
}

/// One candidate together with the inherited conditions checked for that candidate.
public struct SymbolicSolutionCandidate: Hashable, Sendable {
    public let value: Expr
    public let conditions: [SymbolicCondition]
    public let conditionStatus: SymbolicSolutionConditionStatus
}

public struct SymbolicEquationResult: Sendable {
    public let equation: Condition
    public let variable: Symbol
    public let solutionSet: SymbolicSolutionSet?
    public let candidates: [SymbolicSolutionCandidate]
    public let conditions: [SymbolicCondition]
    public let status: SymbolicComputationStatus
    public let diagnostics: [SymbolicDiagnosticCode]
    public let rules: [SymbolicRule]
}

/// A deterministic, bounded symbolic engine over the authoritative MathSemantics tree.
///
/// Exact arithmetic overflow is reported. This engine never falls back to floating point during
/// symbolic rewriting, and approximate evaluation is a separately named operation.
public struct SymbolicComputationEngine: Sendable {
    public let budget: SymbolicComputationBudget

    public init(budget: SymbolicComputationBudget = .standard) {
        self.budget = budget
    }

    public func simplify(_ input: Expr, context: SymbolicComputationContext? = nil) -> SymbolicTransformationResult {
        transform(input, operation: .simplify, context: context)
    }

    public func expand(_ input: Expr, context: SymbolicComputationContext? = nil) -> SymbolicTransformationResult {
        transform(input, operation: .expand, context: context)
    }

    public func factor(_ input: Expr, context: SymbolicComputationContext? = nil) -> SymbolicTransformationResult {
        transform(input, operation: .factor, context: context)
    }

    /// Normalize an exact single-variable rational expression while retaining its original domain.
    public func normalizeRationalExpression(
        _ input: Expr, context: SymbolicComputationContext? = nil
    ) -> SymbolicTransformationResult {
        transform(input, operation: .normalizeRationalExpression, context: context)
    }

    /// Compare exact rational expressions without sampling. Unsupported forms and unproved
    /// assumption-dependent conclusions are returned as `.unknown` with diagnostics.
    public func checkEquivalence(
        _ left: Expr, _ right: Expr,
        scope: SymbolicEquivalenceScope = .equalOnCommonDomain,
        context: SymbolicComputationContext? = nil
    ) -> SymbolicEquivalenceResult {
        compareEquivalence(left, right, scope: scope, context: context)
    }

    public func substitute(
        _ input: Expr, replacing bindings: [Symbol: Expr], context: SymbolicComputationContext? = nil
    ) -> SymbolicTransformationResult {
        let context = resolvedContext(context)
        var rules: [SymbolicRule] = []
        var preservedConditions = contextConditions(context)
        do {
            var counter = WorkCounter(budget: context.budget, cancellation: context.cancellation)
            let originalConditions = try domainConditions(in: input, counter: &counter)
            preservedConditions = uniqueConditions(originalConditions + contextConditions(context))
            let substituted = try substitute(input, bindings: bindings, depth: 0, counter: &counter)
            let inherited = try operationConditions(context, counter: &counter)
            preservedConditions = uniqueConditions(originalConditions + inherited)
            let transformedConditions = uniqueConditions(try (originalConditions + inherited).map {
                SymbolicCondition(
                    condition: try substitute($0.condition, bindings: bindings, depth: 0, counter: &counter),
                    origin: $0.origin
                )
            })
            var unresolved = false
            for condition in transformedConditions {
                let truth = try exactTruth(of: condition.condition, depth: 0, counter: &counter)
                if truth == .rejected || truth == .undefined {
                    return SymbolicTransformationResult(
                        input: input, candidate: nil, conditions: transformedConditions,
                        status: .undefined, diagnostics: [.undefinedAfterSubstitution], rules: [.substituteByDeclarationIdentity]
                    )
                }
                if truth == .unknown { unresolved = true }
            }
            rules.append(.substituteByDeclarationIdentity)
            return SymbolicTransformationResult(
                input: input, candidate: substituted, conditions: transformedConditions,
                status: unresolved ? .conditional : .completed,
                diagnostics: unresolved ? [.conditionCouldNotBeResolved] : [], rules: rules
            )
        } catch let fault as EngineFault {
            return failedTransformation(input, fault: fault, rules: rules, conditions: preservedConditions)
        } catch {
            return failedTransformation(input, fault: .failed(.computationFailed), rules: rules, conditions: preservedConditions)
        }
    }

    public func evaluateExactly(
        _ input: Expr, substituting bindings: [Symbol: ExactNumber] = [:], context: SymbolicComputationContext? = nil
    ) -> SymbolicEvaluationResult {
        let context = resolvedContext(context)
        var preservedConditions = contextConditions(context)
        do {
            var counter = WorkCounter(budget: context.budget, cancellation: context.cancellation)
            let ownConditions = try domainConditions(in: input, counter: &counter)
            let inherited = try operationConditions(context, counter: &counter)
            let conditions = uniqueConditions(ownConditions + inherited)
            preservedConditions = conditions
            let conditionBindings = bindings.mapValues(Expr.number)
            var unresolved = false
            for item in conditions {
                let condition = try substitute(item.condition, bindings: conditionBindings, depth: 0, counter: &counter)
                switch try exactTruth(of: condition, depth: 0, counter: &counter) {
                case .rejected, .undefined:
                    return SymbolicEvaluationResult(input: input, value: nil, mode: .exact, conditions: conditions, status: .undefined, diagnostics: [.undefinedAfterSubstitution])
                case .unknown: unresolved = true
                case .satisfied: break
                }
            }
            let value = try evaluateExact(input, bindings: bindings, depth: 0, counter: &counter)
            return SymbolicEvaluationResult(
                input: input, value: .exact(value), mode: .exact, conditions: conditions,
                status: unresolved ? .conditional : .completed,
                diagnostics: unresolved ? [.conditionCouldNotBeResolved] : []
            )
        } catch let fault as EngineFault {
            return evaluationFailure(input, mode: .exact, fault: fault, conditions: preservedConditions)
        } catch {
            return evaluationFailure(input, mode: .exact, fault: .failed(.computationFailed), conditions: preservedConditions)
        }
    }

    public func evaluateApproximately(
        _ input: Expr, substituting bindings: [Symbol: Double] = [:], context: SymbolicComputationContext? = nil
    ) -> SymbolicEvaluationResult {
        let context = resolvedContext(context)
        var preservedConditions = contextConditions(context)
        do {
            var counter = WorkCounter(budget: context.budget, cancellation: context.cancellation)
            let ownConditions = try domainConditions(in: input, counter: &counter)
            preservedConditions = uniqueConditions(ownConditions + contextConditions(context))
            let conditions = uniqueConditions(ownConditions + (try operationConditions(context, counter: &counter)))
            preservedConditions = conditions
            guard bindings.values.allSatisfy(\.isFinite) else {
                return SymbolicEvaluationResult(input: input, value: nil, mode: .approximateBinary64, conditions: conditions, status: .numericalFailure, diagnostics: [.nonFiniteApproximation])
            }
            let value = try evaluateApproximate(input, bindings: bindings, depth: 0, counter: &counter)
            let hasConditions = !conditions.isEmpty
            return SymbolicEvaluationResult(
                input: input, value: .approximate(value), mode: .approximateBinary64, conditions: conditions,
                status: hasConditions ? .conditional : .completed,
                diagnostics: hasConditions ? [.conditionCouldNotBeResolved] : []
            )
        } catch let fault as EngineFault {
            return evaluationFailure(input, mode: .approximateBinary64, fault: fault, conditions: preservedConditions)
        } catch {
            return evaluationFailure(input, mode: .approximateBinary64, fault: .failed(.computationFailed), conditions: preservedConditions)
        }
    }

    public func differentiate(
        _ input: Expr, withRespectTo variable: Symbol, context: SymbolicComputationContext? = nil
    ) -> SymbolicTransformationResult {
        let context = resolvedContext(context)
        var preservedConditions = contextConditions(context)
        do {
            var counter = WorkCounter(budget: context.budget, cancellation: context.cancellation)
            var rules: [SymbolicRule] = []
            var conditions = try domainConditions(in: input, counter: &counter)
            preservedConditions = uniqueConditions(conditions + contextConditions(context))
            let inheritedConditions = try operationConditions(context, counter: &counter)
            conditions = uniqueConditions(conditions + inheritedConditions)
            preservedConditions = conditions
            let derivative = try differentiate(input, variable: variable, depth: 0, counter: &counter, rules: &rules)
            conditions += try derivativeConditions(in: input, variable: variable, rules: &rules, counter: &counter)
            preservedConditions = uniqueConditions(conditions)
            let candidate = try simplifyExpression(derivative, depth: 0, counter: &counter, rules: &rules)
            let unique = uniqueConditions(conditions)
            let resolution = try resolveConditions(unique, counter: &counter)
            return SymbolicTransformationResult(
                input: input, candidate: resolution == .impossible || resolution == .undefined ? nil : candidate,
                conditions: unique,
                status: resolution == .impossible || resolution == .undefined ? .undefined : (resolution == .unresolved ? .conditional : .completed),
                diagnostics: resolution == .undefined ? [.conditionUndefined] : (resolution == .impossible ? [.conditionNotSatisfied] : (resolution == .unresolved ? [.conditionCouldNotBeResolved] : [])), rules: rules
            )
        } catch let fault as EngineFault {
            return failedTransformation(input, fault: fault, rules: [], conditions: preservedConditions)
        } catch {
            return failedTransformation(input, fault: .failed(.computationFailed), rules: [], conditions: preservedConditions)
        }
    }

    /// Solves real equalities with rational coefficients up to degree two.
    ///
    /// Conditions inherited from denominators and real square roots remain attached to the result.
    /// Unsupported shapes never become an empty solution set.
    public func solve(
        _ equation: Condition, for variable: Symbol, context: SymbolicComputationContext? = nil
    ) -> SymbolicEquationResult {
        let context = resolvedContext(context)
        var preservedConditions = contextConditions(context)
        do {
            guard case .comparison(.equal, let lhs, let rhs) = equation else {
                throw EngineFault.unsupported(.unsupportedEquation)
            }
            var counter = WorkCounter(budget: context.budget, cancellation: context.cancellation)
            let lhsConditions = try domainConditions(in: lhs, counter: &counter)
            let rhsConditions = try domainConditions(in: rhs, counter: &counter)
            let solutionDomain = (lhsConditions + rhsConditions).map {
                SymbolicCondition(condition: $0.condition, origin: .solutionDomain)
            }
            preservedConditions = uniqueConditions(solutionDomain + contextConditions(context))
            let conditions = uniqueConditions(solutionDomain + (try operationConditions(context, counter: &counter)))
            preservedConditions = conditions
            let difference = Expr.binary(.subtract, lhs, rhs)
            guard let polynomial = try polynomial(difference, in: variable, depth: 0, counter: &counter) else {
                throw EngineFault.unsupported(.unsupportedPolynomialShape)
            }
            let constant = polynomial[0] ?? Self.zero
            let linear = polynomial[1] ?? Self.zero
            let quadratic = polynomial[2] ?? Self.zero
            guard polynomial.keys.allSatisfy({ $0 <= 2 }) else {
                throw EngineFault.unsupported(.unsupportedPolynomialShape)
            }

            var rules: [SymbolicRule] = []
            let solutions: SymbolicSolutionSet
            if quadratic == Self.zero {
                if linear == Self.zero {
                    solutions = constant == Self.zero ? .allValues : .noValues
                } else {
                    let root = try divide(try negate(constant), by: linear)
                    solutions = .finite([.number(root)])
                }
                rules.append(.linearEquationRule)
            } else {
                let discriminant = try subtract(
                    multiply(linear, linear),
                    multiply(multiply(Self.four, quadratic), constant)
                )
                if discriminant.numerator < 0 {
                    solutions = .noValues
                } else {
                    let denominator = try multiply(Self.two, quadratic)
                    let negativeB = try negate(linear)
                    if let squareRoot = exactSquareRoot(discriminant) {
                        let first = try divide(try add(negativeB, squareRoot), by: denominator)
                        let second = try divide(try subtract(negativeB, squareRoot), by: denominator)
                        solutions = first == second ? .finite([.number(first)]) : .finite([.number(first), .number(second)])
                    } else {
                        let root = Expr.unary(.squareRoot, .number(discriminant))
                        let first = Expr.binary(.divide, .binary(.add, .number(negativeB), root), .number(denominator))
                        let second = Expr.binary(.divide, .binary(.subtract, .number(negativeB), root), .number(denominator))
                        solutions = .finite([
                            try simplifyExpression(first, depth: 0, counter: &counter, rules: &rules),
                            try simplifyExpression(second, depth: 0, counter: &counter, rules: &rules),
                        ])
                    }
                }
                rules.append(.quadraticEquationRule)
            }

            let filtered = try filterSolutions(solutions, conditions: conditions, variable: variable, counter: &counter)
            let resultConditions = conditions
            return SymbolicEquationResult(
                equation: equation, variable: variable, solutionSet: filtered.set,
                candidates: filtered.candidates,
                conditions: resultConditions,
                status: filtered.unresolved ? .conditional : .completed,
                diagnostics: filtered.unresolved ? [.conditionCouldNotBeResolved] : [], rules: rules
            )
        } catch let fault as EngineFault {
            return SymbolicEquationResult(
                equation: equation, variable: variable, solutionSet: nil, candidates: [], conditions: preservedConditions,
                status: status(for: fault), diagnostics: [fault.diagnostic], rules: []
            )
        } catch {
            return SymbolicEquationResult(
                equation: equation, variable: variable, solutionSet: nil, candidates: [], conditions: preservedConditions,
                status: .failed, diagnostics: [.computationFailed], rules: []
            )
        }
    }

    private enum TransformOperation { case simplify, expand, factor, normalizeRationalExpression }

    private func transform(_ input: Expr, operation: TransformOperation, context requestedContext: SymbolicComputationContext?) -> SymbolicTransformationResult {
        let context = resolvedContext(requestedContext)
        var preservedConditions = contextConditions(context)
        do {
            var counter = WorkCounter(budget: context.budget, cancellation: context.cancellation)
            var rules: [SymbolicRule] = []
            var factorizationIncomplete = false
            let inputConditions = try domainConditions(in: input, counter: &counter)
            preservedConditions = uniqueConditions(inputConditions + contextConditions(context))
            let conditions = uniqueConditions(inputConditions + (try operationConditions(context, counter: &counter)))
            preservedConditions = conditions
            let candidate: Expr
            switch operation {
            case .simplify:
                candidate = try simplifyExpression(input, depth: 0, counter: &counter, rules: &rules)
            case .expand:
                candidate = try expandExpression(input, depth: 0, counter: &counter, rules: &rules)
            case .factor:
                let factorization = try factorExpression(input, counter: &counter, rules: &rules)
                candidate = factorization.expression
                factorizationIncomplete = !factorization.complete
            case .normalizeRationalExpression:
                candidate = try normalizeRationalExpression(input, counter: &counter, rules: &rules)
            }
            let resolution = try resolveConditions(conditions, counter: &counter)
            var diagnostics: [SymbolicDiagnosticCode] = []
            if factorizationIncomplete { diagnostics.append(.factorizationIncomplete) }
            if resolution == .undefined { diagnostics.append(.conditionUndefined) }
            else if resolution == .impossible { diagnostics.append(.conditionNotSatisfied) }
            else if resolution == .unresolved { diagnostics.append(.conditionCouldNotBeResolved) }
            return SymbolicTransformationResult(
                input: input, candidate: resolution == .impossible || resolution == .undefined ? nil : candidate,
                conditions: conditions,
                status: resolution == .impossible || resolution == .undefined ? .undefined : (factorizationIncomplete ? .partial : (resolution == .unresolved ? .conditional : .completed)),
                diagnostics: diagnostics, rules: rules
            )
        } catch let fault as EngineFault {
            return failedTransformation(input, fault: fault, rules: [], conditions: preservedConditions)
        } catch {
            return failedTransformation(input, fault: .failed(.computationFailed), rules: [], conditions: preservedConditions)
        }
    }

    func compareEquivalence(
        _ left: Expr, _ right: Expr, scope: SymbolicEquivalenceScope,
        context requestedContext: SymbolicComputationContext?
    ) -> SymbolicEquivalenceResult {
        let context = resolvedContext(requestedContext)
        var leftConditions: [SymbolicCondition] = []
        var rightConditions: [SymbolicCondition] = []
        var assumptions = contextConditions(context)
        var rules: [SymbolicRule] = []
        do {
            var counter = WorkCounter(budget: context.budget, cancellation: context.cancellation)
            leftConditions = try domainConditions(in: left, counter: &counter)
            rightConditions = try domainConditions(in: right, counter: &counter)
            assumptions = try operationConditions(context, counter: &counter)

            let symbols = Set(try left.symbols(using: .firstStage) + right.symbols(using: .firstStage))
            guard symbols.count <= 1 else {
                return SymbolicEquivalenceResult(
                    left: left, right: right, scope: scope, conclusion: .unknown,
                    leftDomainConditions: leftConditions, rightDomainConditions: rightConditions,
                    assumptions: assumptions, witness: nil, diagnostics: [.unsupportedPolynomialShape], rules: rules
                )
            }
            let variable = symbols.first
            guard let leftForm = try rationalFunctionForm(
                left, variable: variable, depth: 0, counter: &counter, rules: &rules
            ), let rightForm = try rationalFunctionForm(
                right, variable: variable, depth: 0, counter: &counter, rules: &rules
            ) else {
                return SymbolicEquivalenceResult(
                    left: left, right: right, scope: scope, conclusion: .unknown,
                    leftDomainConditions: leftConditions, rightDomainConditions: rightConditions,
                    assumptions: assumptions, witness: nil, diagnostics: [.rationalExpressionUnsupported], rules: rules
                )
            }
            rules.append(.normalizeRationalFunction)
            guard !leftForm.hasEmptyDomain, !rightForm.hasEmptyDomain else {
                return SymbolicEquivalenceResult(
                    left: left, right: right, scope: scope, conclusion: .unknown,
                    leftDomainConditions: leftConditions, rightDomainConditions: rightConditions,
                    assumptions: assumptions, witness: nil, diagnostics: [.emptyDomainForEquivalence], rules: rules
                )
            }

            let valuesEqual = leftForm.numerator == rightForm.numerator
                && leftForm.denominator == rightForm.denominator
            if scope == .equalOnCommonDomain {
                if valuesEqual {
                    rules.append(.establishRationalIdentity)
                    return equivalenceResult(left, right, scope, .established, leftConditions, rightConditions, assumptions, [], rules)
                }
                if assumptions.isEmpty {
                    rules.append(.refuteRationalIdentity)
                    let witness = try unequalRationalValueWitness(leftForm, rightForm, variable: variable, counter: &counter)
                    return equivalenceResult(left, right, scope, .refuted, leftConditions, rightConditions, assumptions, [], rules, witness)
                }
                if try rationalEqualityFollowsFromAssumptions(
                    leftForm, rightForm, assumptions: assumptions.map(\.condition), variable: variable,
                    counter: &counter, rules: &rules
                ) {
                    rules.append(.establishRationalIdentityUnderAssumptions)
                    return equivalenceResult(left, right, scope, .established, leftConditions, rightConditions, assumptions, [], rules)
                }
                return equivalenceResult(
                    left, right, scope, .unknown, leftConditions, rightConditions, assumptions,
                    [.equivalenceUnresolvedUnderAssumptions], rules
                )
            }

            rules.append(.compareRationalDomains)
            rules.append(.countRealPolynomialRoots)
            let domainsEqual = try rationalDomainsAreEqual(leftForm, rightForm, counter: &counter)
            if assumptions.isEmpty {
                if !domainsEqual {
                    rules.append(.refuteRationalDomainEquality)
                    let (leftOnly, rightOnly) = try rationalDomainDifferences(leftForm, rightForm, counter: &counter)
                    guard let variable else {
                        return equivalenceResult(left, right, scope, .unknown, leftConditions, rightConditions, assumptions, [.rationalDomainWitnessUnavailable], rules)
                    }
                    let witness = try rationalDomainWitness(leftOnly, rightOnly, variable: variable, left: leftForm, right: rightForm, counter: &counter)
                    return equivalenceResult(left, right, scope, .refuted, leftConditions, rightConditions, assumptions, [], rules, witness)
                }
                rules.append(.establishSameRationalDomain)
                if valuesEqual {
                    rules.append(.establishRationalIdentity)
                    return equivalenceResult(left, right, scope, .established, leftConditions, rightConditions, assumptions, [], rules)
                }
                rules.append(.refuteRationalIdentity)
                let witness = try unequalRationalValueWitness(leftForm, rightForm, variable: variable, counter: &counter)
                return equivalenceResult(left, right, scope, .refuted, leftConditions, rightConditions, assumptions, [], rules, witness)
            }
            if domainsEqual && valuesEqual {
                rules.append(.establishSameRationalDomain)
                rules.append(.establishRationalIdentity)
                return equivalenceResult(left, right, scope, .established, leftConditions, rightConditions, assumptions, [], rules)
            }
            if domainsEqual {
                let establishedUnderPremises = try rationalEqualityFollowsFromAssumptions(
                    leftForm, rightForm, assumptions: assumptions.map(\.condition), variable: variable,
                    counter: &counter, rules: &rules
                )
                if establishedUnderPremises {
                    rules.append(.establishRationalIdentityUnderAssumptions)
                    return equivalenceResult(left, right, scope, .established, leftConditions, rightConditions, assumptions, [], rules)
                }
            }
            return equivalenceResult(
                left, right, scope, .unknown, leftConditions, rightConditions, assumptions,
                [.equivalenceUnresolvedUnderAssumptions], rules
            )
        } catch let fault as EngineFault {
            return equivalenceResult(
                left, right, scope, .unknown, leftConditions, rightConditions, assumptions,
                [fault.diagnostic], rules
            )
        } catch {
            return equivalenceResult(
                left, right, scope, .unknown, leftConditions, rightConditions, assumptions,
                [.computationFailed], rules
            )
        }
    }

    private func equivalenceResult(
        _ left: Expr, _ right: Expr, _ scope: SymbolicEquivalenceScope,
        _ conclusion: SymbolicEquivalenceConclusion,
        _ leftConditions: [SymbolicCondition], _ rightConditions: [SymbolicCondition],
        _ assumptions: [SymbolicCondition], _ diagnostics: [SymbolicDiagnosticCode], _ rules: [SymbolicRule],
        _ witness: SymbolicEquivalenceWitness? = nil
    ) -> SymbolicEquivalenceResult {
        SymbolicEquivalenceResult(
            left: left, right: right, scope: scope, conclusion: conclusion,
            leftDomainConditions: leftConditions, rightDomainConditions: rightConditions,
            assumptions: assumptions, witness: witness, diagnostics: diagnostics, rules: rules
        )
    }

    private func failedTransformation(
        _ input: Expr, fault: EngineFault, rules: [SymbolicRule], conditions: [SymbolicCondition] = []
    ) -> SymbolicTransformationResult {
        SymbolicTransformationResult(input: input, candidate: nil, conditions: conditions, status: status(for: fault), diagnostics: [fault.diagnostic], rules: rules)
    }

    private func evaluationFailure(
        _ input: Expr, mode: SymbolicEvaluationMode, fault: EngineFault, conditions: [SymbolicCondition] = []
    ) -> SymbolicEvaluationResult {
        SymbolicEvaluationResult(input: input, value: nil, mode: mode, conditions: conditions, status: status(for: fault), diagnostics: [fault.diagnostic])
    }

    private func status(for fault: EngineFault) -> SymbolicComputationStatus {
        switch fault {
        case .unsupported: .unsupported
        case .undefined: .undefined
        case .budgetExceeded: .budgetExceeded
        case .numericalFailure: .numericalFailure
        case .cancelled: .cancelled
        case .failed: .failed
        }
    }

    func resolvedContext(_ context: SymbolicComputationContext?) -> SymbolicComputationContext {
        context ?? SymbolicComputationContext(budget: budget)
    }

    func contextConditions(_ context: SymbolicComputationContext) -> [SymbolicCondition] {
        var output: [SymbolicCondition] = []
        if let condition = context.functionDomainCondition {
            output.append(SymbolicCondition(condition: condition, origin: .functionDomain))
        }
        output += context.assumptions.map {
            SymbolicCondition(condition: $0, origin: .explicitAssumption)
        }
        return uniqueConditions(output)
    }

    private func operationConditions(_ context: SymbolicComputationContext, counter: inout WorkCounter) throws -> [SymbolicCondition] {
        let conditions = contextConditions(context)
        for _ in conditions { try counter.visit(depth: 0) }
        return conditions
    }

    private enum ConditionResolution: Equatable { case satisfied, unresolved, impossible, undefined }

    private func resolveConditions(_ conditions: [SymbolicCondition], counter: inout WorkCounter) throws -> ConditionResolution {
        var unresolved = false
        for item in conditions {
            switch try exactTruth(of: item.condition, depth: 0, counter: &counter) {
            case .satisfied: break
            case .rejected: return .impossible
            case .undefined: return .undefined
            case .unknown: unresolved = true
            }
        }
        return unresolved ? .unresolved : .satisfied
    }
}

struct WorkCounter {
    let budget: SymbolicComputationBudget
    let cancellation: SymbolicCancellation?
    var nodeVisits = 0
    var steps = 0

    init(budget: SymbolicComputationBudget, cancellation: SymbolicCancellation? = nil) {
        self.budget = budget
        self.cancellation = cancellation
    }

    mutating func visit(depth: Int) throws {
        guard depth <= 128, nodeVisits < budget.maximumNodeVisits else { throw EngineFault.budgetExceeded(.nodeBudgetExceeded) }
        nodeVisits += 1
        try step()
    }

    mutating func step() throws {
        if cancellation?.isCancelled == true { throw EngineFault.cancelled(.cancelled) }
        guard steps < budget.maximumSteps else { throw EngineFault.budgetExceeded(.stepBudgetExceeded) }
        steps += 1
        if cancellation?.isCancelled == true { throw EngineFault.cancelled(.cancelled) }
    }
}

enum EngineFault: Error {
    case unsupported(SymbolicDiagnosticCode)
    case undefined(SymbolicDiagnosticCode)
    case budgetExceeded(SymbolicDiagnosticCode)
    case numericalFailure(SymbolicDiagnosticCode)
    case cancelled(SymbolicDiagnosticCode)
    case failed(SymbolicDiagnosticCode)

    var diagnostic: SymbolicDiagnosticCode {
        switch self {
        case .unsupported(let code), .undefined(let code), .budgetExceeded(let code), .numericalFailure(let code), .cancelled(let code), .failed(let code): code
        }
    }
}

extension SymbolicComputationEngine {
    static var zero: ExactNumber { try! ExactNumber(numerator: 0) }
    static var one: ExactNumber { try! ExactNumber(numerator: 1) }
    static var two: ExactNumber { try! ExactNumber(numerator: 2) }
    static var four: ExactNumber { try! ExactNumber(numerator: 4) }

    func simplifyExpression(_ expression: Expr, depth: Int, counter: inout WorkCounter, rules: inout [SymbolicRule]) throws -> Expr {
        try counter.visit(depth: depth)
        switch expression {
        case .number, .pi, .symbol:
            return expression
        case .sine(let argument):
            let value = try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules)
            if value == .number(Self.zero) { rules.append(.combineExactConstants); return .number(Self.zero) }
            return .sine(value)
        case .cosine(let argument):
            let value = try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules)
            if value == .number(Self.zero) { rules.append(.combineExactConstants); return .number(Self.one) }
            return .cosine(value)
        case .tangent(let argument):
            let value = try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules)
            if value == .number(Self.zero) { rules.append(.combineExactConstants); return .number(Self.zero) }
            return .tangent(value)
        case .hyperbolicTangent(let argument):
            let value = try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules)
            if value == .number(Self.zero) { rules.append(.combineExactConstants); return .number(Self.zero) }
            return .hyperbolicTangent(value)
        case .hyperbolicSine(let argument):
            let value = try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules)
            if value == .number(Self.zero) { rules.append(.combineExactConstants); return .number(Self.zero) }
            return .hyperbolicSine(value)
        case .hyperbolicCosine(let argument):
            let value = try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules)
            if value == .number(Self.zero) { rules.append(.combineExactConstants); return .number(Self.one) }
            return .hyperbolicCosine(value)
        case .exponential(let argument):
            let value = try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules)
            if value == .number(Self.zero) { rules.append(.combineExactConstants); return .number(Self.one) }
            return .exponential(value)
        case .naturalLogarithm(let argument):
            let value = try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules)
            if value == .number(Self.one) { rules.append(.combineExactConstants); return .number(Self.zero) }
            return .naturalLogarithm(value)
        case .logarithm(let base, let argument):
            return .logarithm(
                base: try simplifyExpression(base, depth: depth + 1, counter: &counter, rules: &rules),
                argument: try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules)
            )
        case .absoluteValue(let argument):
            let value = try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules)
            if value == .number(Self.zero) { rules.append(.combineExactConstants); return .number(Self.zero) }
            return .absoluteValue(value)
        case .floor(let argument):
            return .floor(try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules))
        case .ceiling(let argument):
            return .ceiling(try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules))
        case .sign(let argument):
            return .sign(try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules))
        case .arctangent(let argument):
            let value = try simplifyExpression(argument, depth: depth + 1, counter: &counter, rules: &rules)
            if value == .number(Self.zero) { rules.append(.combineExactConstants); return .number(Self.zero) }
            return .arctangent(value)
        case .minimum(let lhs, let rhs):
            return .minimum(
                try simplifyExpression(lhs, depth: depth + 1, counter: &counter, rules: &rules),
                try simplifyExpression(rhs, depth: depth + 1, counter: &counter, rules: &rules)
            )
        case .maximum(let lhs, let rhs):
            return .maximum(
                try simplifyExpression(lhs, depth: depth + 1, counter: &counter, rules: &rules),
                try simplifyExpression(rhs, depth: depth + 1, counter: &counter, rules: &rules)
            )
        case .unary(let operation, let operand):
            let value = try simplifyExpression(operand, depth: depth + 1, counter: &counter, rules: &rules)
            switch (operation, value) {
            case (.positive, .number): rules.append(.removeAdditiveIdentity); return value
            case (.positive, .unary(.positive, let nested)): return nested
            case (.negate, .number(let number)): rules.append(.combineExactConstants); return .number(try negate(number))
            case (.negate, .unary(.negate, let nested)): rules.append(.eliminateDoubleNegation); return nested
            case (.squareRoot, .number(let number)):
                guard number.numerator >= 0 else { throw EngineFault.undefined(.negativeSquareRoot) }
                if let root = exactSquareRoot(number) { rules.append(.combineExactConstants); return .number(root) }
                return .unary(operation, value)
            default:
                return .unary(operation, value)
            }
        case .binary(let operation, let lhs, let rhs):
            let left = try simplifyExpression(lhs, depth: depth + 1, counter: &counter, rules: &rules)
            let right = try simplifyExpression(rhs, depth: depth + 1, counter: &counter, rules: &rules)
            if case .number(let a) = left, case .number(let b) = right {
                if let result = try exactBinary(operation, a, b) { rules.append(.combineExactConstants); return .number(result) }
            }
            switch operation {
            case .add:
                if left == .number(Self.zero) { rules.append(.removeAdditiveIdentity); return right }
                if right == .number(Self.zero) { rules.append(.removeAdditiveIdentity); return left }
            case .subtract:
                if right == .number(Self.zero) { rules.append(.removeAdditiveIdentity); return left }
                if left == right { rules.append(.annihilateByZero); return .number(Self.zero) }
            case .multiply:
                if left == .number(Self.zero) || right == .number(Self.zero) { rules.append(.annihilateByZero); return .number(Self.zero) }
                if left == .number(Self.one) { rules.append(.removeMultiplicativeIdentity); return right }
                if right == .number(Self.one) { rules.append(.removeMultiplicativeIdentity); return left }
            case .divide:
                if right == .number(Self.zero) { throw EngineFault.undefined(.divisionByZero) }
                if left == .number(Self.zero) { rules.append(.annihilateByZero); return .number(Self.zero) }
                if right == .number(Self.one) { rules.append(.removeMultiplicativeIdentity); return left }
                if left == right { rules.append(.cancelIdenticalQuotient); return .number(Self.one) }
            case .power:
                if right == .number(Self.one) { rules.append(.removeMultiplicativeIdentity); return left }
                if right == .number(Self.zero), left != .number(Self.zero) { rules.append(.removeMultiplicativeIdentity); return .number(Self.one) }
                if right == .number(Self.zero), left == .number(Self.zero) { throw EngineFault.undefined(.invalidRealPower) }
            }
            return .binary(operation, left, right)
        }
    }

    func exactBinary(_ operation: BinaryOperation, _ lhs: ExactNumber, _ rhs: ExactNumber) throws -> ExactNumber? {
        switch operation {
        case .add: return try add(lhs, rhs)
        case .subtract: return try subtract(lhs, rhs)
        case .multiply: return try multiply(lhs, rhs)
        case .divide:
            guard rhs.numerator != 0 else { throw EngineFault.undefined(.divisionByZero) }
            return try divide(lhs, by: rhs)
        case .power:
            if rhs.denominator != 1 {
                return try exactRationalPower(lhs, numerator: rhs.numerator, denominator: rhs.denominator)
            }
            let exponent = rhs.numerator
            guard exponent.magnitude <= 128 else { throw EngineFault.unsupported(.unsupportedExponent) }
            return try power(lhs, exponent: Int(exponent))
        }
    }

    func exactNumberLiteral(_ expression: Expr) -> ExactNumber? {
        switch expression {
        case .number(let number): return number
        case .unary(.positive, let value): return exactNumberLiteral(value)
        case .unary(.negate, let value):
            guard let number = exactNumberLiteral(value), number.numerator != Int64.min else { return nil }
            return try? ExactNumber(numerator: -number.numerator, denominator: number.denominator)
        default: return nil
        }
    }

    func add(_ lhs: ExactNumber, _ rhs: ExactNumber) throws -> ExactNumber {
        try add(lhs, rhs, subtracting: false)
    }

    func subtract(_ lhs: ExactNumber, _ rhs: ExactNumber) throws -> ExactNumber {
        try add(lhs, rhs, subtracting: true)
    }

    private func add(_ lhs: ExactNumber, _ rhs: ExactNumber, subtracting: Bool) throws -> ExactNumber {
        let commonDenominator = gcd(UInt64(lhs.denominator), UInt64(rhs.denominator))
        let leftScale = UInt64(rhs.denominator) / commonDenominator
        let rightScale = UInt64(lhs.denominator) / commonDenominator
        let left = WideSigned(productOf: lhs.numerator, by: leftScale)
        let rightTerm = WideSigned(productOf: rhs.numerator, by: rightScale)
        guard let numerator = left.adding(subtracting ? rightTerm.negated() : rightTerm) else {
            throw EngineFault.numericalFailure(.exactArithmeticOverflow)
        }

        let numeratorReduction = gcd(numerator.magnitude.dividing(by: commonDenominator).remainder, commonDenominator)
        let denominator = WideUnsigned.product(UInt64(lhs.denominator), leftScale)
        let reducedNumerator = numerator.magnitude.dividing(by: numeratorReduction).quotient
        let reducedDenominator = denominator.dividing(by: numeratorReduction).quotient
        return try makeRational(
            numerator.isNegative,
            numerator: reducedNumerator,
            denominator: reducedDenominator
        )
    }

    func multiply(_ lhs: ExactNumber, _ rhs: ExactNumber) throws -> ExactNumber {
        let g1 = gcd(lhs.numerator.magnitude, UInt64(rhs.denominator))
        let g2 = gcd(rhs.numerator.magnitude, UInt64(lhs.denominator))
        let a = lhs.numerator / Int64(g1)
        let b = rhs.numerator / Int64(g2)
        let c = lhs.denominator / Int64(g2)
        let d = rhs.denominator / Int64(g1)
        return try makeRational(checkedMultiply(a, b), checkedMultiply(c, d))
    }

    func divide(_ lhs: ExactNumber, by rhs: ExactNumber) throws -> ExactNumber {
        guard rhs.numerator != 0 else { throw EngineFault.undefined(.divisionByZero) }
        let numeratorCancellation = gcd(lhs.numerator.magnitude, rhs.numerator.magnitude)
        let denominatorCancellation = gcd(UInt64(lhs.denominator), UInt64(rhs.denominator))
        let numerator = WideUnsigned.product(
            lhs.numerator.magnitude / numeratorCancellation,
            UInt64(rhs.denominator) / denominatorCancellation
        )
        let denominator = WideUnsigned.product(
            UInt64(lhs.denominator) / denominatorCancellation,
            rhs.numerator.magnitude / numeratorCancellation
        )
        let isNegative = (lhs.numerator < 0) != (rhs.numerator < 0)
        return try makeRational(isNegative, numerator: numerator, denominator: denominator)
    }

    func power(_ number: ExactNumber, exponent: Int) throws -> ExactNumber {
        if exponent == 0 {
            guard number.numerator != 0 else { throw EngineFault.undefined(.invalidRealPower) }
            return Self.one
        }
        if exponent < 0 {
            guard number.numerator != 0 else { throw EngineFault.undefined(.divisionByZero) }
            return try divide(Self.one, by: power(number, exponent: -exponent))
        }
        var result = Self.one
        var base = number
        var remaining = exponent
        while remaining > 0 {
            if remaining & 1 == 1 { result = try multiply(result, base) }
            remaining >>= 1
            if remaining > 0 { base = try multiply(base, base) }
        }
        return result
    }

    func exactRationalPower(_ base: ExactNumber, numerator: Int64, denominator: Int64) throws -> ExactNumber? {
        guard denominator > 1, denominator <= 128, numerator.magnitude <= 128 else {
            throw EngineFault.unsupported(.unsupportedExponent)
        }
        if numerator < 0, base.numerator == 0 { throw EngineFault.undefined(.divisionByZero) }
        if base.numerator < 0, denominator.isMultiple(of: 2) { throw EngineFault.undefined(.invalidRealPower) }
        guard let numeratorRoot = exactIntegerRoot(base.numerator.magnitude, degree: Int(denominator)),
              let denominatorRoot = exactIntegerRoot(UInt64(base.denominator), degree: Int(denominator)) else { return nil }
        let isNegative = base.numerator < 0 && numerator.magnitude.isMultiple(of: 2) == false
        let signedNumerator: Int64
        if isNegative, numeratorRoot == UInt64(Int64.max) + 1 {
            signedNumerator = Int64.min
        } else {
            guard numeratorRoot <= UInt64(Int64.max), denominatorRoot <= UInt64(Int64.max) else {
                throw EngineFault.numericalFailure(.exactArithmeticOverflow)
            }
            signedNumerator = isNegative ? -Int64(numeratorRoot) : Int64(numeratorRoot)
        }
        let root = try makeRational(signedNumerator, Int64(denominatorRoot))
        return try power(root, exponent: Int(numerator))
    }

    func exactIntegerRoot(_ value: UInt64, degree: Int) -> UInt64? {
        guard degree > 0 else { return nil }
        if value < 2 || degree == 1 { return value }
        var lower: UInt64 = 0
        var upper = value
        while lower <= upper {
            let candidate = lower + (upper - lower) / 2
            guard let candidatePower = integerPower(candidate, exponent: degree, limit: value) else {
                if candidate == 0 { return nil }
                upper = candidate - 1
                continue
            }
            if candidatePower == value { return candidate }
            if candidatePower < value { lower = candidate + 1 }
            else {
                if candidate == 0 { return nil }
                upper = candidate - 1
            }
        }
        return nil
    }

    func integerPower(_ base: UInt64, exponent: Int, limit: UInt64) -> UInt64? {
        var result: UInt64 = 1
        for _ in 0..<exponent {
            let (product, overflow) = result.multipliedReportingOverflow(by: base)
            guard !overflow, product <= limit else { return nil }
            result = product
        }
        return result
    }

    func negate(_ value: ExactNumber) throws -> ExactNumber {
        try ExactNumber(numerator: checkedNegate(value.numerator), denominator: value.denominator)
    }

    func checkedNegate(_ value: Int64) throws -> Int64 {
        let (result, overflow) = Int64.zero.subtractingReportingOverflow(value)
        guard !overflow else { throw EngineFault.numericalFailure(.exactArithmeticOverflow) }
        return result
    }

    func checkedMultiply(_ lhs: Int64, _ rhs: Int64) throws -> Int64 {
        let (result, overflow) = lhs.multipliedReportingOverflow(by: rhs)
        guard !overflow else { throw EngineFault.numericalFailure(.exactArithmeticOverflow) }
        return result
    }

    func makeRational(_ numerator: Int64, _ denominator: Int64) throws -> ExactNumber {
        do { return try ExactNumber(numerator: numerator, denominator: denominator) }
        catch { throw EngineFault.numericalFailure(.exactArithmeticOverflow) }
    }

    fileprivate func makeRational(_ isNegative: Bool, numerator: WideUnsigned, denominator: WideUnsigned) throws -> ExactNumber {
        guard numerator.high == 0, denominator.high == 0,
              denominator.low > 0, denominator.low <= UInt64(Int64.max) else {
            throw EngineFault.numericalFailure(.exactArithmeticOverflow)
        }
        let maximumNegativeMagnitude = UInt64(Int64.max) + 1
        let signedNumerator: Int64
        if isNegative {
            guard numerator.low <= maximumNegativeMagnitude else {
                throw EngineFault.numericalFailure(.exactArithmeticOverflow)
            }
            signedNumerator = numerator.low == maximumNegativeMagnitude
                ? Int64.min
                : -Int64(numerator.low)
        } else {
            guard numerator.low <= UInt64(Int64.max) else {
                throw EngineFault.numericalFailure(.exactArithmeticOverflow)
            }
            signedNumerator = Int64(numerator.low)
        }
        return try makeRational(signedNumerator, Int64(denominator.low))
    }

    func gcd(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
        var a = lhs
        var b = rhs
        while b != 0 { (a, b) = (b, a % b) }
        return max(a, 1)
    }

    func exactSquareRoot(_ value: ExactNumber) -> ExactNumber? {
        guard value.numerator >= 0 else { return nil }
        let n = UInt64(value.numerator)
        let d = UInt64(value.denominator)
        let nr = integerSquareRoot(n)
        let dr = integerSquareRoot(d)
        guard nr * nr == n, dr * dr == d,
              nr <= UInt64(Int64.max), dr > 0, dr <= UInt64(Int64.max) else { return nil }
        return try? ExactNumber(numerator: Int64(nr), denominator: Int64(dr))
    }

    func integerSquareRoot(_ value: UInt64) -> UInt64 {
        if value < 2 { return value }
        var x = value
        var y = x / 2 + 1
        while y < x { x = y; y = (x + value / x) / 2 }
        return x
    }

    func domainConditions(in expression: Expr, counter: inout WorkCounter) throws -> [SymbolicCondition] {
        var output: [SymbolicCondition] = []
        try collectDomainConditions(expression, origin: .inputDomain, output: &output, depth: 0, counter: &counter)
        return uniqueConditions(output)
    }

    func derivativeConditions(in expression: Expr, variable: Symbol, rules: inout [SymbolicRule], counter: inout WorkCounter) throws -> [SymbolicCondition] {
        var output: [SymbolicCondition] = []
        try collectDerivativeConditions(expression, variable: variable, output: &output, rules: &rules, depth: 0, counter: &counter)
        return uniqueConditions(output)
    }

    func collectDomainConditions(
        _ expression: Expr, origin: SymbolicConditionOrigin, output: inout [SymbolicCondition], depth: Int, counter: inout WorkCounter
    ) throws {
        try counter.visit(depth: depth)
        switch expression {
        case .number, .pi, .symbol: return
        case .sine(let arg), .cosine(let arg), .hyperbolicSine(let arg), .hyperbolicCosine(let arg), .hyperbolicTangent(let arg), .exponential(let arg), .floor(let arg), .ceiling(let arg), .sign(let arg), .arctangent(let arg): try collectDomainConditions(arg, origin: origin, output: &output, depth: depth + 1, counter: &counter)
        case .naturalLogarithm(let arg):
            try collectDomainConditions(arg, origin: origin, output: &output, depth: depth + 1, counter: &counter)
            output.append(SymbolicCondition(condition: .comparison(.greaterThan, arg, .number(Self.zero)), origin: origin))
        case .logarithm(let base, let argument):
            try collectDomainConditions(base, origin: origin, output: &output, depth: depth + 1, counter: &counter)
            try collectDomainConditions(argument, origin: origin, output: &output, depth: depth + 1, counter: &counter)
            output.append(SymbolicCondition(condition: .comparison(.greaterThan, base, .number(Self.zero)), origin: origin))
            output.append(SymbolicCondition(condition: .comparison(.notEqual, base, .number(Self.one)), origin: origin))
            output.append(SymbolicCondition(condition: .comparison(.greaterThan, argument, .number(Self.zero)), origin: origin))
        case .absoluteValue(let arg):
            try collectDomainConditions(arg, origin: origin, output: &output, depth: depth + 1, counter: &counter)
        case .tangent(let arg):
            try collectDomainConditions(arg, origin: origin, output: &output, depth: depth + 1, counter: &counter)
            output.append(SymbolicCondition(
                condition: .comparison(.notEqual, .cosine(arg), .number(Self.zero)),
                origin: origin
            ))
        case .unary(let op, let arg):
            try collectDomainConditions(arg, origin: origin, output: &output, depth: depth + 1, counter: &counter)
            if op == .squareRoot { output.append(SymbolicCondition(condition: .comparison(.greaterThanOrEqual, arg, .number(Self.zero)), origin: origin)) }
        case .binary(let op, let lhs, let rhs):
            try collectDomainConditions(lhs, origin: origin, output: &output, depth: depth + 1, counter: &counter)
            try collectDomainConditions(rhs, origin: origin, output: &output, depth: depth + 1, counter: &counter)
            if op == .divide { output.append(SymbolicCondition(condition: .comparison(.notEqual, rhs, .number(Self.zero)), origin: origin)) }
            if op == .power {
                if let exponent = exactNumberLiteral(rhs) {
                    if exponent.denominator == 1, exponent.numerator <= 0 {
                        output.append(SymbolicCondition(condition: .comparison(.notEqual, lhs, .number(Self.zero)), origin: origin))
                    } else if exponent.denominator > 1 {
                        let relation: ComparisonRelation?
                        if exponent.numerator < 0 {
                            relation = exponent.denominator.isMultiple(of: 2) ? .greaterThan : .notEqual
                        } else {
                            relation = exponent.denominator.isMultiple(of: 2) ? .greaterThanOrEqual : nil
                        }
                        if let relation {
                            output.append(SymbolicCondition(condition: .comparison(relation, lhs, .number(Self.zero)), origin: origin))
                        }
                    }
                } else {
                    output.append(SymbolicCondition(condition: .comparison(.greaterThan, lhs, .number(Self.zero)), origin: origin))
                }
            }
        case .minimum(let lhs, let rhs), .maximum(let lhs, let rhs):
            try collectDomainConditions(lhs, origin: origin, output: &output, depth: depth + 1, counter: &counter)
            try collectDomainConditions(rhs, origin: origin, output: &output, depth: depth + 1, counter: &counter)
        }
    }

    func collectDerivativeConditions(
        _ expression: Expr, variable: Symbol, output: inout [SymbolicCondition], rules: inout [SymbolicRule], depth: Int, counter: inout WorkCounter
    ) throws {
        try counter.visit(depth: depth)
        switch expression {
        case .number, .pi, .symbol: return
        case .sine(let arg), .cosine(let arg), .hyperbolicSine(let arg), .hyperbolicCosine(let arg), .hyperbolicTangent(let arg), .exponential(let arg), .floor(let arg), .ceiling(let arg), .sign(let arg), .arctangent(let arg): try collectDerivativeConditions(arg, variable: variable, output: &output, rules: &rules, depth: depth + 1, counter: &counter)
        case .naturalLogarithm(let arg):
            try collectDerivativeConditions(arg, variable: variable, output: &output, rules: &rules, depth: depth + 1, counter: &counter)
            output.append(SymbolicCondition(condition: .comparison(.greaterThan, arg, .number(Self.zero)), origin: .derivativeDomain))
        case .logarithm(let base, let argument):
            try collectDerivativeConditions(base, variable: variable, output: &output, rules: &rules, depth: depth + 1, counter: &counter)
            try collectDerivativeConditions(argument, variable: variable, output: &output, rules: &rules, depth: depth + 1, counter: &counter)
            output.append(SymbolicCondition(condition: .comparison(.greaterThan, base, .number(Self.zero)), origin: .derivativeDomain))
            output.append(SymbolicCondition(condition: .comparison(.notEqual, base, .number(Self.one)), origin: .derivativeDomain))
            output.append(SymbolicCondition(condition: .comparison(.greaterThan, argument, .number(Self.zero)), origin: .derivativeDomain))
        case .absoluteValue(let arg):
            try collectDerivativeConditions(arg, variable: variable, output: &output, rules: &rules, depth: depth + 1, counter: &counter)
            let argumentDerivative = try differentiate(arg, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
            let simplifiedArgumentDerivative = try simplifyExpression(argumentDerivative, depth: depth + 1, counter: &counter, rules: &rules)
            if simplifiedArgumentDerivative != .number(Self.zero) {
                output.append(SymbolicCondition(condition: .comparison(.notEqual, arg, .number(Self.zero)), origin: .derivativeDomain))
            }
        case .tangent(let arg):
            try collectDerivativeConditions(arg, variable: variable, output: &output, rules: &rules, depth: depth + 1, counter: &counter)
            output.append(SymbolicCondition(
                condition: .comparison(.notEqual, .cosine(arg), .number(Self.zero)),
                origin: .derivativeDomain
            ))
        case .unary(let op, let arg):
            try collectDerivativeConditions(arg, variable: variable, output: &output, rules: &rules, depth: depth + 1, counter: &counter)
            var needsStrictRootDomain = false
            if op == .squareRoot {
                let argumentDerivative = try differentiate(arg, variable: variable, depth: depth + 1, counter: &counter, rules: &rules)
                let simplifiedArgumentDerivative = try simplifyExpression(argumentDerivative, depth: depth + 1, counter: &counter, rules: &rules)
                needsStrictRootDomain = simplifiedArgumentDerivative != .number(Self.zero)
            }
            if needsStrictRootDomain {
                output.append(SymbolicCondition(condition: .comparison(.greaterThan, arg, .number(Self.zero)), origin: .derivativeDomain))
            }
        case .binary(let op, let lhs, let rhs):
            try collectDerivativeConditions(lhs, variable: variable, output: &output, rules: &rules, depth: depth + 1, counter: &counter)
            try collectDerivativeConditions(rhs, variable: variable, output: &output, rules: &rules, depth: depth + 1, counter: &counter)
            if op == .divide, try depends(on: rhs, variable: variable, depth: depth + 1, counter: &counter) {
                output.append(SymbolicCondition(condition: .comparison(.notEqual, rhs, .number(Self.zero)), origin: .derivativeDomain))
            }
            if op == .power, let exponent = exactNumberLiteral(rhs), exponent.denominator > 1,
               try depends(on: lhs, variable: variable, depth: depth + 1, counter: &counter) {
                let relation: ComparisonRelation = exponent.denominator.isMultiple(of: 2) ? .greaterThan : .notEqual
                output.append(SymbolicCondition(condition: .comparison(relation, lhs, .number(Self.zero)), origin: .derivativeDomain))
            }
        case .minimum(let lhs, let rhs), .maximum(let lhs, let rhs):
            try collectDerivativeConditions(lhs, variable: variable, output: &output, rules: &rules, depth: depth + 1, counter: &counter)
            try collectDerivativeConditions(rhs, variable: variable, output: &output, rules: &rules, depth: depth + 1, counter: &counter)
        }
    }

    func uniqueConditions(_ values: [SymbolicCondition]) -> [SymbolicCondition] {
        var seen: Set<SymbolicCondition> = []
        return values.filter { seen.insert($0).inserted }
    }

    func substitute(_ expression: Expr, bindings: [Symbol: Expr], depth: Int, counter: inout WorkCounter) throws -> Expr {
        try counter.visit(depth: depth)
        switch expression {
        case .number, .pi: return expression
        case .symbol(let symbol): return bindings[symbol] ?? expression
        case .unary(let op, let arg): return .unary(op, try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .sine(let arg): return .sine(try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .cosine(let arg): return .cosine(try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .tangent(let arg): return .tangent(try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .hyperbolicTangent(let arg): return .hyperbolicTangent(try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .hyperbolicSine(let arg): return .hyperbolicSine(try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .hyperbolicCosine(let arg): return .hyperbolicCosine(try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .exponential(let arg): return .exponential(try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .naturalLogarithm(let arg): return .naturalLogarithm(try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .logarithm(let base, let argument):
            return .logarithm(base: try substitute(base, bindings: bindings, depth: depth + 1, counter: &counter), argument: try substitute(argument, bindings: bindings, depth: depth + 1, counter: &counter))
        case .absoluteValue(let arg): return .absoluteValue(try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .floor(let arg): return .floor(try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .ceiling(let arg): return .ceiling(try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .sign(let arg): return .sign(try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .arctangent(let arg): return .arctangent(try substitute(arg, bindings: bindings, depth: depth + 1, counter: &counter))
        case .minimum(let lhs, let rhs):
            return .minimum(
                try substitute(lhs, bindings: bindings, depth: depth + 1, counter: &counter),
                try substitute(rhs, bindings: bindings, depth: depth + 1, counter: &counter)
            )
        case .maximum(let lhs, let rhs):
            return .maximum(
                try substitute(lhs, bindings: bindings, depth: depth + 1, counter: &counter),
                try substitute(rhs, bindings: bindings, depth: depth + 1, counter: &counter)
            )
        case .binary(let op, let lhs, let rhs):
            return .binary(op, try substitute(lhs, bindings: bindings, depth: depth + 1, counter: &counter), try substitute(rhs, bindings: bindings, depth: depth + 1, counter: &counter))
        }
    }

    func substitute(_ condition: Condition, bindings: [Symbol: Expr], depth: Int, counter: inout WorkCounter) throws -> Condition {
        switch condition {
        case .comparison(let relation, let lhs, let rhs):
            return .comparison(relation, try substitute(lhs, bindings: bindings, depth: depth + 1, counter: &counter), try substitute(rhs, bindings: bindings, depth: depth + 1, counter: &counter))
        case .allOf(let conditions):
            return .allOf(try conditions.map { try substitute($0, bindings: bindings, depth: depth + 1, counter: &counter) })
        case .isDefined(let expression):
            return .isDefined(try substitute(expression, bindings: bindings, depth: depth + 1, counter: &counter))
        }
    }

    func exactTruth(of condition: Condition, depth: Int, counter: inout WorkCounter) throws -> ExactConditionTruth {
        try counter.visit(depth: depth)
        switch condition {
        case .allOf(let conditions):
            var containsUndefined = false
            var containsUnknown = false
            for condition in conditions {
                switch try exactTruth(of: condition, depth: depth + 1, counter: &counter) {
                case .rejected: return .rejected
                case .undefined: containsUndefined = true
                case .unknown: containsUnknown = true
                case .satisfied: break
                }
            }
            if containsUndefined { return .undefined }
            return containsUnknown ? .unknown : .satisfied
        case .isDefined(let expression):
            do { _ = try evaluateExact(expression, bindings: [:], depth: depth + 1, counter: &counter); return .satisfied }
            catch EngineFault.undefined { return .rejected }
            catch let fault as EngineFault {
                switch fault {
                case .budgetExceeded, .cancelled, .numericalFailure, .failed: throw fault
                case .unsupported, .undefined: return .unknown
                }
            }
            catch { throw EngineFault.failed(.computationFailed) }
        case .comparison(let relation, let lhs, let rhs):
            let left: ExactNumber
            let right: ExactNumber
            switch try exactOptionalValue(lhs, depth: depth + 1, counter: &counter) {
            case .value(let value): left = value
            case .undefined: return .undefined
            case .unknown: return .unknown
            }
            switch try exactOptionalValue(rhs, depth: depth + 1, counter: &counter) {
            case .value(let value): right = value
            case .undefined: return .undefined
            case .unknown: return .unknown
            }
            let comparison = try compare(left, right)
            switch relation {
            case .equal: return comparison == 0 ? .satisfied : .rejected
            case .notEqual: return comparison != 0 ? .satisfied : .rejected
            case .lessThan: return comparison < 0 ? .satisfied : .rejected
            case .lessThanOrEqual: return comparison <= 0 ? .satisfied : .rejected
            case .greaterThan: return comparison > 0 ? .satisfied : .rejected
            case .greaterThanOrEqual: return comparison >= 0 ? .satisfied : .rejected
            }
        }
    }

    private func exactOptionalValue(_ expression: Expr, depth: Int, counter: inout WorkCounter) throws -> ExactConditionOperand {
        do {
            return .value(try evaluateExact(expression, bindings: [:], depth: depth, counter: &counter))
        } catch let fault as EngineFault {
            switch fault {
            case .budgetExceeded, .cancelled, .numericalFailure, .failed: throw fault
            case .unsupported: return .unknown
            case .undefined: return .undefined
            }
        } catch {
            throw EngineFault.failed(.computationFailed)
        }
    }

    func compare(_ lhs: ExactNumber, _ rhs: ExactNumber) throws -> Int {
        let left = try checkedMultiply(lhs.numerator, rhs.denominator)
        let right = try checkedMultiply(rhs.numerator, lhs.denominator)
        return left == right ? 0 : (left < right ? -1 : 1)
    }

    func evaluateExact(_ expression: Expr, bindings: [Symbol: ExactNumber], depth: Int, counter: inout WorkCounter) throws -> ExactNumber {
        try counter.visit(depth: depth)
        switch expression {
        case .number(let number): return number
        case .pi: throw EngineFault.unsupported(.unsupportedExpression)
        case .symbol(let symbol):
            guard let value = bindings[symbol] else { throw EngineFault.unsupported(.missingExactBinding(symbol)) }
            return value
        case .unary(let operation, let operand):
            let value = try evaluateExact(operand, bindings: bindings, depth: depth + 1, counter: &counter)
            switch operation {
            case .positive: return value
            case .negate: return try negate(value)
            case .squareRoot:
                guard value.numerator >= 0 else { throw EngineFault.undefined(.negativeSquareRoot) }
                guard let root = exactSquareRoot(value) else { throw EngineFault.unsupported(.unsupportedExpression) }
                return root
            }
        case .binary(let operation, let lhs, let rhs):
            let left = try evaluateExact(lhs, bindings: bindings, depth: depth + 1, counter: &counter)
            let right = try evaluateExact(rhs, bindings: bindings, depth: depth + 1, counter: &counter)
            guard let result = try exactBinary(operation, left, right) else { throw EngineFault.unsupported(.unsupportedExponent) }
            return result
        case .naturalLogarithm(let argument):
            let value = try evaluateExact(argument, bindings: bindings, depth: depth + 1, counter: &counter)
            guard value.numerator > 0 else { throw EngineFault.undefined(.nonPositiveLogarithmArgument) }
            guard value == Self.one else { throw EngineFault.unsupported(.unsupportedExpression) }
            return Self.zero
        case .arctangent(let argument):
            let value = try evaluateExact(argument, bindings: bindings, depth: depth + 1, counter: &counter)
            guard value == Self.zero else { throw EngineFault.unsupported(.unsupportedExpression) }
            return Self.zero
        case .sine, .cosine, .tangent, .hyperbolicSine, .hyperbolicCosine, .hyperbolicTangent, .exponential, .logarithm, .absoluteValue, .floor, .ceiling, .sign, .minimum, .maximum: throw EngineFault.unsupported(.unsupportedExpression)
        }
    }

    func evaluateApproximate(_ expression: Expr, bindings: [Symbol: Double], depth: Int, counter: inout WorkCounter) throws -> Double {
        try counter.visit(depth: depth)
        let result: Double
        switch expression {
        case .number(let value): result = Double(value.numerator) / Double(value.denominator)
        case .pi: result = Double.pi
        case .symbol(let symbol):
            guard let value = bindings[symbol] else { throw EngineFault.unsupported(.missingApproximateBinding(symbol)) }
            result = value
        case .unary(let operation, let operand):
            let value = try evaluateApproximate(operand, bindings: bindings, depth: depth + 1, counter: &counter)
            switch operation {
            case .positive: result = value
            case .negate: result = -value
            case .squareRoot:
                guard value >= 0 else { throw EngineFault.undefined(.negativeSquareRoot) }
                result = Foundation.sqrt(value)
            }
        case .binary(let operation, let lhs, let rhs):
            let left = try evaluateApproximate(lhs, bindings: bindings, depth: depth + 1, counter: &counter)
            let right = try evaluateApproximate(rhs, bindings: bindings, depth: depth + 1, counter: &counter)
            switch operation {
            case .add: result = left + right
            case .subtract: result = left - right
            case .multiply: result = left * right
            case .divide:
                guard right != 0 else { throw EngineFault.undefined(.divisionByZero) }
                result = left / right
            case .power:
                guard !(left == 0 && right == 0) else { throw EngineFault.undefined(.invalidRealPower) }
                if left == 0, right < 0 { throw EngineFault.undefined(.divisionByZero) }
                if left < 0, right.rounded(.towardZero) != right {
                    guard let exactExponent = try? evaluateExact(rhs, bindings: [:], depth: depth + 1, counter: &counter) else {
                        throw EngineFault.unsupported(.unsupportedExponent)
                    }
                    guard exactExponent.denominator % 2 == 1 else { throw EngineFault.undefined(.invalidRealPower) }
                    let sign = exactExponent.numerator.magnitude % 2 == 1 ? -1.0 : 1.0
                    result = sign * Foundation.pow(-left, right)
                } else {
                    result = Foundation.pow(left, right)
                }
            }
        case .sine(let argument):
            result = Foundation.sin(try evaluateApproximate(argument, bindings: bindings, depth: depth + 1, counter: &counter))
        case .cosine(let argument):
            result = Foundation.cos(try evaluateApproximate(argument, bindings: bindings, depth: depth + 1, counter: &counter))
        case .hyperbolicTangent(let argument):
            result = Foundation.tanh(try evaluateApproximate(argument, bindings: bindings, depth: depth + 1, counter: &counter))
        case .hyperbolicSine(let argument):
            result = Foundation.sinh(try evaluateApproximate(argument, bindings: bindings, depth: depth + 1, counter: &counter))
        case .hyperbolicCosine(let argument):
            result = Foundation.cosh(try evaluateApproximate(argument, bindings: bindings, depth: depth + 1, counter: &counter))
        case .tangent:
            throw EngineFault.unsupported(.unsupportedExpression)
        case .arctangent(let argument):
            let value = try evaluateApproximate(argument, bindings: bindings, depth: depth + 1, counter: &counter)
            result = Foundation.atan(value)
        case .exponential:
            throw EngineFault.unsupported(.unsupportedExpression)
        case .naturalLogarithm(let argument):
            let value = try evaluateApproximate(argument, bindings: bindings, depth: depth + 1, counter: &counter)
            guard value > 0 else { throw EngineFault.undefined(.nonPositiveLogarithmArgument) }
            result = Foundation.log(value)
        case .logarithm:
            throw EngineFault.unsupported(.unsupportedExpression)
        case .floor, .ceiling, .sign:
            throw EngineFault.unsupported(.unsupportedExpression)
        case .minimum(let lhs, let rhs):
            result = min(
                try evaluateApproximate(lhs, bindings: bindings, depth: depth + 1, counter: &counter),
                try evaluateApproximate(rhs, bindings: bindings, depth: depth + 1, counter: &counter)
            )
        case .maximum(let lhs, let rhs):
            result = max(
                try evaluateApproximate(lhs, bindings: bindings, depth: depth + 1, counter: &counter),
                try evaluateApproximate(rhs, bindings: bindings, depth: depth + 1, counter: &counter)
            )
        case .absoluteValue(let argument):
            result = Foundation.fabs(try evaluateApproximate(argument, bindings: bindings, depth: depth + 1, counter: &counter))
        }
        guard result.isFinite else { throw EngineFault.numericalFailure(.nonFiniteApproximation) }
        return result
    }

    func depends(on expression: Expr, variable: Symbol, depth: Int, counter: inout WorkCounter) throws -> Bool {
        try counter.visit(depth: depth)
        switch expression {
        case .number, .pi: return false
        case .symbol(let symbol): return symbol == variable
        case .unary(_, let value), .sine(let value), .cosine(let value), .tangent(let value), .hyperbolicSine(let value), .hyperbolicCosine(let value), .hyperbolicTangent(let value), .arctangent(let value), .exponential(let value), .naturalLogarithm(let value), .absoluteValue(let value), .floor(let value), .ceiling(let value), .sign(let value):
            return try depends(on: value, variable: variable, depth: depth + 1, counter: &counter)
        case .logarithm(let base, let argument):
            return try depends(on: base, variable: variable, depth: depth + 1, counter: &counter)
                || depends(on: argument, variable: variable, depth: depth + 1, counter: &counter)
        case .binary(_, let lhs, let rhs):
            return try depends(on: lhs, variable: variable, depth: depth + 1, counter: &counter)
                || depends(on: rhs, variable: variable, depth: depth + 1, counter: &counter)
        case .minimum(let lhs, let rhs), .maximum(let lhs, let rhs):
            return try depends(on: lhs, variable: variable, depth: depth + 1, counter: &counter)
                || depends(on: rhs, variable: variable, depth: depth + 1, counter: &counter)
        }
    }
}
