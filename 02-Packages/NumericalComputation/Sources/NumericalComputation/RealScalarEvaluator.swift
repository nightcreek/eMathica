import Foundation
import MathSemantics

/// A finite binary64 result or a typed reason real-valued evaluation could not complete.
public enum RealScalarEvaluation: Equatable, Sendable {
    case value(Double)
    case undefined(RealScalarUndefinedReason)
    case unsupported(RealScalarUnsupportedReason)
    case numericalFailure
    case budgetExceeded
}

/// A mathematical reason that an expression has no real value at the supplied bindings.
public enum RealScalarUndefinedReason: Equatable, Sendable {
    case divisionByZero
    case negativeSquareRoot
    case nonRealPower
    case nonPositiveNaturalLogarithm
    case invalidRealLogarithmBase
    case nonPositiveLogarithmArgument
}

/// A supported real expression could not be evaluated because a required input is absent.
public enum RealScalarUnsupportedReason: Equatable, Sendable {
    case missingSymbolBinding(Symbol)
    case zeroToZeroPowerSemanticsUnresolved
}

/// A pointwise binary64 observation of a typed MathSemantics condition.
///
/// `observed(true)` and `observed(false)` describe only the supplied bindings and evaluator; they
/// are not symbolic proofs and do not establish truth over an interval.
public enum RealConditionEvaluation: Equatable, Sendable {
    case observed(Bool)
    case undefined(RealScalarUndefinedReason)
    case unsupported(RealScalarUnsupportedReason)
    case numericalFailure
    case budgetExceeded
}

/// Limits recursive scalar evaluation work for one expression.
public struct RealScalarEvaluationBudget: Equatable, Sendable {
    public let maximumNodeVisits: UInt
    public let maximumDepth: UInt

    public init(maximumNodeVisits: UInt = 10_000, maximumDepth: UInt = 128) {
        self.maximumNodeVisits = maximumNodeVisits
        self.maximumDepth = maximumDepth
    }
}

/// Evaluates a bounded subset of MathSemantics expressions over binary64 real values.
/// Results are approximate numerical outputs and never rewrite the source expression.
public struct RealScalarEvaluator: Sendable {
    public let budget: RealScalarEvaluationBudget

    public init(budget: RealScalarEvaluationBudget = RealScalarEvaluationBudget()) {
        self.budget = budget
    }

    /// Evaluates one expression using declaration-identity keyed bindings.
    public func evaluate(_ expression: Expr, bindings: [Symbol: Double]) -> RealScalarEvaluation {
        guard bindings.values.allSatisfy(\.isFinite) else { return .numericalFailure }
        var nodeVisits: UInt = 0
        return evaluate(expression, bindings: bindings, depth: 0, nodeVisits: &nodeVisits)
    }

    private func evaluate(
        _ expression: Expr,
        bindings: [Symbol: Double],
        depth: UInt,
        nodeVisits: inout UInt
    ) -> RealScalarEvaluation {
        guard depth <= budget.maximumDepth, nodeVisits < budget.maximumNodeVisits else {
            return .budgetExceeded
        }
        nodeVisits += 1

        switch expression {
        case .number(let number):
            let value = Double(number.numerator) / Double(number.denominator)
            return value.isFinite ? .value(value) : .numericalFailure
        case .pi:
            return .value(Double.pi)
        case .symbol(let symbol):
            guard let value = bindings[symbol] else { return .unsupported(.missingSymbolBinding(symbol)) }
            return value.isFinite ? .value(value) : .numericalFailure
        case .unary(let operation, let operand):
            let result = evaluate(operand, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            switch operation {
            case .positive: return finite(value)
            case .negate: return finite(-value)
            case .squareRoot:
                guard value >= 0 else { return .undefined(.negativeSquareRoot) }
                return finite(sqrt(value))
            }
        case .binary(let operation, let lhs, let rhs):
            let left = evaluate(lhs, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let leftValue) = left else { return left }
            let right = evaluate(rhs, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let rightValue) = right else { return right }
            if operation == .power, leftValue == 0, rightValue == 0 {
                return .unsupported(.zeroToZeroPowerSemanticsUnresolved)
            }
            switch operation {
            case .add: return finite(leftValue + rightValue)
            case .subtract: return finite(leftValue - rightValue)
            case .multiply: return finite(leftValue * rightValue)
            case .divide:
                guard rightValue != 0 else { return .undefined(.divisionByZero) }
                return finite(leftValue / rightValue)
            case .power:
                if leftValue == 0, rightValue < 0 { return .undefined(.divisionByZero) }
                if leftValue < 0, let exponent = exactRationalExponent(rhs) {
                    guard !exponent.denominator.isMultiple(of: 2) else { return .undefined(.nonRealPower) }
                    let magnitude = Foundation.pow(-leftValue, Double(exponent.numerator) / Double(exponent.denominator))
                    let negative = !exponent.numerator.magnitude.isMultiple(of: 2)
                    return finite(negative ? -magnitude : magnitude)
                }
                let value = Foundation.pow(leftValue, rightValue)
                if value.isNaN { return .undefined(.nonRealPower) }
                return finite(value)
            }
        case .sine(let argument):
            let result = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            return finite(Foundation.sin(value))
        case .cosine(let argument):
            let result = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            return finite(Foundation.cos(value))
        case .tangent(let argument):
            let result = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            // A finite tan result near a pole can be dominated by binary64 phase
            // resolution. Refuse values whose cosine is no larger than the square
            // root of one input ULP; this is a numerical-quality failure, not a
            // claim that the represented binary64 input is an exact pole.
            let phaseResolution = max(abs(value).ulp, Double.ulpOfOne)
            guard abs(Foundation.cos(value)) > sqrt(phaseResolution) else { return .numericalFailure }
            return finite(Foundation.tan(value))
        case .hyperbolicTangent(let argument):
            let result = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            return finite(Foundation.tanh(value))
        case .hyperbolicSine(let argument):
            let result = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            return finite(Foundation.sinh(value))
        case .hyperbolicCosine(let argument):
            let result = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            return finite(Foundation.cosh(value))
        case .arctangent(let argument):
            let result = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            return finite(Foundation.atan(value))
        case .exponential(let argument):
            let result = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            return finite(Foundation.exp(value))
        case .naturalLogarithm(let argument):
            let result = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            guard value > 0 else { return .undefined(.nonPositiveNaturalLogarithm) }
            return finite(Foundation.log(value))
        case .absoluteValue(let argument):
            let result = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            return finite(Foundation.fabs(value))
        case .logarithm(let base, let argument):
            let baseResult = evaluate(base, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let baseValue) = baseResult else { return baseResult }
            let argumentResult = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let argumentValue) = argumentResult else { return argumentResult }
            guard baseValue > 0, baseValue != 1 else { return .undefined(.invalidRealLogarithmBase) }
            guard argumentValue > 0 else { return .undefined(.nonPositiveLogarithmArgument) }
            return finite(Foundation.log(argumentValue) / Foundation.log(baseValue))
        case .floor(let argument):
            let result = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            return finite(Foundation.floor(value))
        case .ceiling(let argument):
            let result = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            return finite(Foundation.ceil(value))
        case .sign(let argument):
            let result = evaluate(argument, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let value) = result else { return result }
            if value == 0 { return .value(0) }
            return .value(value.sign == .minus ? -1 : 1)
        case .minimum(let lhs, let rhs), .maximum(let lhs, let rhs):
            let left = evaluate(lhs, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let leftValue) = left else { return left }
            let right = evaluate(rhs, bindings: bindings, depth: depth + 1, nodeVisits: &nodeVisits)
            guard case .value(let rightValue) = right else { return right }
            if case .minimum = expression { return .value(min(leftValue, rightValue)) }
            return .value(max(leftValue, rightValue))
        }
    }

    private func finite(_ value: Double) -> RealScalarEvaluation {
        value.isFinite ? .value(value) : .numericalFailure
    }

    private func exactRationalExponent(_ expression: Expr) -> ExactNumber? {
        switch expression {
        case .number(let value): return value
        case .unary(.positive, let value): return exactRationalExponent(value)
        case .unary(.negate, let value):
            guard let exponent = exactRationalExponent(value), exponent.numerator != Int64.min else { return nil }
            return try? ExactNumber(numerator: -exponent.numerator, denominator: exponent.denominator)
        default: return nil
        }
    }
}

/// Evaluates the existing typed Condition tree at one fixed set of binary64 bindings.
///
/// The result reports numerical observations only. It never changes a Condition into an `Expr`
/// or claims a proof over values other than the supplied point.
public struct RealConditionEvaluator: Sendable {
    public let scalarEvaluator: RealScalarEvaluator
    public let maximumConditionNodes: UInt

    public init(
        scalarEvaluator: RealScalarEvaluator = RealScalarEvaluator(),
        maximumConditionNodes: UInt = 10_000
    ) {
        self.scalarEvaluator = scalarEvaluator
        self.maximumConditionNodes = maximumConditionNodes
    }

    /// Observes one typed condition using declaration-identity keyed bindings.
    public func evaluate(_ condition: Condition, bindings: [Symbol: Double]) -> RealConditionEvaluation {
        guard bindings.values.allSatisfy(\.isFinite) else { return .numericalFailure }
        var visited: UInt = 0
        return evaluate(condition, bindings: bindings, depth: 0, visited: &visited)
    }

    private func evaluate(
        _ condition: Condition,
        bindings: [Symbol: Double],
        depth: UInt,
        visited: inout UInt
    ) -> RealConditionEvaluation {
        guard depth <= 128, visited < maximumConditionNodes else { return .budgetExceeded }
        visited += 1

        switch condition {
        case .comparison(let relation, let lhs, let rhs):
            let left = scalarEvaluator.evaluate(lhs, bindings: bindings)
            guard case .value(let leftValue) = left else { return Self.map(left) }
            let right = scalarEvaluator.evaluate(rhs, bindings: bindings)
            guard case .value(let rightValue) = right else { return Self.map(right) }
            let result: Bool
            switch relation {
            case .equal: result = leftValue == rightValue
            case .notEqual: result = leftValue != rightValue
            case .lessThan: result = leftValue < rightValue
            case .lessThanOrEqual: result = leftValue <= rightValue
            case .greaterThan: result = leftValue > rightValue
            case .greaterThanOrEqual: result = leftValue >= rightValue
            }
            return .observed(result)

        case .allOf(let conditions):
            var unresolved: RealConditionEvaluation?
            for item in conditions {
                let result = evaluate(item, bindings: bindings, depth: depth + 1, visited: &visited)
                if result == .observed(false) { return .observed(false) }
                if result != .observed(true), unresolved == nil { unresolved = result }
            }
            return unresolved ?? .observed(true)

        case .isDefined(let expression):
            return switch scalarEvaluator.evaluate(expression, bindings: bindings) {
            case .value: .observed(true)
            case .undefined: .observed(false)
            case .unsupported(let reason): .unsupported(reason)
            case .numericalFailure: .numericalFailure
            case .budgetExceeded: .budgetExceeded
            }
        }
    }

    private static func map(_ evaluation: RealScalarEvaluation) -> RealConditionEvaluation {
        switch evaluation {
        case .value: .numericalFailure
        case .undefined(let reason): .undefined(reason)
        case .unsupported(let reason): .unsupported(reason)
        case .numericalFailure: .numericalFailure
        case .budgetExceeded: .budgetExceeded
        }
    }
}
