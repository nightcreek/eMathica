import Foundation
import MathSemantics
import NumericalComputation
import Sampling

/// Flat stack-VM bytecode evaluator for `MathSemantics.Expr`, matching `RealScalarEvaluator`
/// semantics without per-point `[Symbol: Double]` dictionary allocations or recursive AST walks.
struct PlaneCompiledScalarProgram: Sendable {
    enum Op: Sendable {
        case pushConstant(Double)
        case pushFirstVariable
        case pushSecondVariable
        case negate
        case squareRoot
        case add
        case subtract
        case multiply
        case divide
        case power
        case rationalPower(numerator: Int64, denominator: Int64)
        case sin
        case cos
        case tan
        case sinh
        case cosh
        case tanh
        case atan
        case exp
        case ln
        case abs
        case logBase
        case floor
        case ceil
        case sign
        case min
        case max
    }

    private let ops: [Op]
    private let maxStackDepth: Int

    private init(ops: [Op], maxStackDepth: Int) {
        self.ops = ops
        self.maxStackDepth = maxStackDepth
    }

    static func compile(
        _ expression: Expr,
        firstVariable: Symbol,
        secondVariable: Symbol? = nil,
        constantBindings: [Symbol: Double] = [:],
        budget: RealScalarEvaluationBudget = RealScalarEvaluationBudget()
    ) -> PlaneCompiledScalarProgram? {
        var ops: [Op] = []
        var visited: UInt = 0
        var stackDepth = 0
        var maxStackDepth = 0

        func push() {
            stackDepth += 1
            if stackDepth > maxStackDepth { maxStackDepth = stackDepth }
        }

        func emit(_ node: Expr, depth: UInt) -> Bool {
            guard depth <= budget.maximumDepth, visited < budget.maximumNodeVisits else { return false }
            visited += 1
            switch node {
            case .number(let number):
                let value = Double(number.numerator) / Double(number.denominator)
                guard value.isFinite else { return false }
                ops.append(.pushConstant(value))
                push()
                return true
            case .pi:
                ops.append(.pushConstant(Double.pi))
                push()
                return true
            case .symbol(let symbol):
                if symbol == firstVariable {
                    ops.append(.pushFirstVariable)
                } else if let secondVariable, symbol == secondVariable {
                    ops.append(.pushSecondVariable)
                } else if let constant = constantBindings[symbol], constant.isFinite {
                    ops.append(.pushConstant(constant))
                } else {
                    return false
                }
                push()
                return true
            case .unary(let operation, let operand):
                guard emit(operand, depth: depth + 1) else { return false }
                switch operation {
                case .positive: break
                case .negate: ops.append(.negate)
                case .squareRoot: ops.append(.squareRoot)
                }
                return true
            case .binary(let operation, let lhs, let rhs):
                guard emit(lhs, depth: depth + 1) else { return false }
                if operation == .power, let exponent = exactRationalExponent(rhs) {
                    // Still enforce node-visit count on rhs to match RealScalarEvaluator budget.
                    var rhsVisits: UInt = 0
                    guard countNodes(rhs, depth: depth + 1, budget: budget, totalVisits: &visited, localVisits: &rhsVisits) else {
                        return false
                    }
                    // If rhs had a non-finite rational, fall back; otherwise emit rationalPower.
                    let expDouble = Double(exponent.numerator) / Double(exponent.denominator)
                    guard expDouble.isFinite else { return false }
                    ops.append(.rationalPower(numerator: exponent.numerator, denominator: exponent.denominator))
                    return true
                }
                guard emit(rhs, depth: depth + 1) else { return false }
                switch operation {
                case .add: ops.append(.add)
                case .subtract: ops.append(.subtract)
                case .multiply: ops.append(.multiply)
                case .divide: ops.append(.divide)
                case .power: ops.append(.power)
                }
                stackDepth -= 1
                return true
            case .sine(let arg):
                guard emit(arg, depth: depth + 1) else { return false }
                ops.append(.sin); return true
            case .cosine(let arg):
                guard emit(arg, depth: depth + 1) else { return false }
                ops.append(.cos); return true
            case .tangent(let arg):
                guard emit(arg, depth: depth + 1) else { return false }
                ops.append(.tan); return true
            case .hyperbolicSine(let arg):
                guard emit(arg, depth: depth + 1) else { return false }
                ops.append(.sinh); return true
            case .hyperbolicCosine(let arg):
                guard emit(arg, depth: depth + 1) else { return false }
                ops.append(.cosh); return true
            case .hyperbolicTangent(let arg):
                guard emit(arg, depth: depth + 1) else { return false }
                ops.append(.tanh); return true
            case .arctangent(let arg):
                guard emit(arg, depth: depth + 1) else { return false }
                ops.append(.atan); return true
            case .exponential(let arg):
                guard emit(arg, depth: depth + 1) else { return false }
                ops.append(.exp); return true
            case .naturalLogarithm(let arg):
                guard emit(arg, depth: depth + 1) else { return false }
                ops.append(.ln); return true
            case .absoluteValue(let arg):
                guard emit(arg, depth: depth + 1) else { return false }
                ops.append(.abs); return true
            case .logarithm(let base, let arg):
                guard emit(base, depth: depth + 1), emit(arg, depth: depth + 1) else { return false }
                ops.append(.logBase)
                stackDepth -= 1
                return true
            case .floor(let arg):
                guard emit(arg, depth: depth + 1) else { return false }
                ops.append(.floor); return true
            case .ceiling(let arg):
                guard emit(arg, depth: depth + 1) else { return false }
                ops.append(.ceil); return true
            case .sign(let arg):
                guard emit(arg, depth: depth + 1) else { return false }
                ops.append(.sign); return true
            case .minimum(let lhs, let rhs):
                guard emit(lhs, depth: depth + 1), emit(rhs, depth: depth + 1) else { return false }
                ops.append(.min)
                stackDepth -= 1
                return true
            case .maximum(let lhs, let rhs):
                guard emit(lhs, depth: depth + 1), emit(rhs, depth: depth + 1) else { return false }
                ops.append(.max)
                stackDepth -= 1
                return true
            }
        }

        guard emit(expression, depth: 0) else { return nil }
        return PlaneCompiledScalarProgram(ops: ops, maxStackDepth: maxStackDepth)
    }

    func evaluate(first: Double, second: Double = 0) -> SamplingPointEvaluation {
        guard first.isFinite, second.isFinite else {
            return .indeterminate("non-finite or unrepresentable real result")
        }
        var stack = [Double](repeating: 0, count: max(1, maxStackDepth))
        var sp = 0
        for op in ops {
            switch op {
            case .pushConstant(let c):
                stack[sp] = c; sp += 1
            case .pushFirstVariable:
                stack[sp] = first; sp += 1
            case .pushSecondVariable:
                stack[sp] = second; sp += 1
            case .negate:
                stack[sp - 1] = -stack[sp - 1]
            case .squareRoot:
                let v = stack[sp - 1]
                guard v >= 0 else { return .undefined(String(describing: RealScalarUndefinedReason.negativeSquareRoot)) }
                let r = sqrt(v)
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .add:
                sp -= 1
                let r = stack[sp - 1] + stack[sp]
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .subtract:
                sp -= 1
                let r = stack[sp - 1] - stack[sp]
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .multiply:
                sp -= 1
                let r = stack[sp - 1] * stack[sp]
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .divide:
                sp -= 1
                let rhs = stack[sp]
                guard rhs != 0 else { return .undefined(String(describing: RealScalarUndefinedReason.divisionByZero)) }
                let r = stack[sp - 1] / rhs
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .power:
                sp -= 1
                let lhs = stack[sp - 1], rhs = stack[sp]
                if lhs == 0 && rhs == 0 {
                    return .unsupported(String(describing: RealScalarUnsupportedReason.zeroToZeroPowerSemanticsUnresolved))
                }
                if lhs == 0 && rhs < 0 {
                    return .undefined(String(describing: RealScalarUndefinedReason.divisionByZero))
                }
                let r = Foundation.pow(lhs, rhs)
                if r.isNaN { return .undefined(String(describing: RealScalarUndefinedReason.nonRealPower)) }
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .rationalPower(let num, let den):
                let lhs = stack[sp - 1]
                let expDouble = Double(num) / Double(den)
                if lhs == 0 && expDouble == 0 {
                    return .unsupported(String(describing: RealScalarUnsupportedReason.zeroToZeroPowerSemanticsUnresolved))
                }
                if lhs == 0 && expDouble < 0 {
                    return .undefined(String(describing: RealScalarUndefinedReason.divisionByZero))
                }
                if lhs < 0 {
                    guard !den.isMultiple(of: 2) else {
                        return .undefined(String(describing: RealScalarUndefinedReason.nonRealPower))
                    }
                    let magnitude = Foundation.pow(-lhs, expDouble)
                    let negative = !num.magnitude.isMultiple(of: 2)
                    let r = negative ? -magnitude : magnitude
                    guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                    stack[sp - 1] = r
                } else {
                    let r = Foundation.pow(lhs, expDouble)
                    if r.isNaN { return .undefined(String(describing: RealScalarUndefinedReason.nonRealPower)) }
                    guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                    stack[sp - 1] = r
                }
            case .sin:
                let r = Foundation.sin(stack[sp - 1])
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .cos:
                let r = Foundation.cos(stack[sp - 1])
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .tan:
                let v = stack[sp - 1]
                let phaseResolution = max(abs(v).ulp, Double.ulpOfOne)
                guard abs(Foundation.cos(v)) > sqrt(phaseResolution) else {
                    return .indeterminate("non-finite or unrepresentable real result")
                }
                let r = Foundation.tan(v)
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .sinh:
                let r = Foundation.sinh(stack[sp - 1])
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .cosh:
                let r = Foundation.cosh(stack[sp - 1])
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .tanh:
                let r = Foundation.tanh(stack[sp - 1])
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .atan:
                let r = Foundation.atan(stack[sp - 1])
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .exp:
                let r = Foundation.exp(stack[sp - 1])
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .ln:
                let v = stack[sp - 1]
                guard v > 0 else { return .undefined(String(describing: RealScalarUndefinedReason.nonPositiveNaturalLogarithm)) }
                let r = Foundation.log(v)
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .abs:
                let r = Foundation.fabs(stack[sp - 1])
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .logBase:
                sp -= 1
                let base = stack[sp - 1], arg = stack[sp]
                guard base > 0, base != 1 else {
                    return .undefined(String(describing: RealScalarUndefinedReason.invalidRealLogarithmBase))
                }
                guard arg > 0 else {
                    return .undefined(String(describing: RealScalarUndefinedReason.nonPositiveLogarithmArgument))
                }
                let r = Foundation.log(arg) / Foundation.log(base)
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .floor:
                let r = Foundation.floor(stack[sp - 1])
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .ceil:
                let r = Foundation.ceil(stack[sp - 1])
                guard r.isFinite else { return .indeterminate("non-finite or unrepresentable real result") }
                stack[sp - 1] = r
            case .sign:
                let v = stack[sp - 1]
                stack[sp - 1] = v == 0 ? 0 : (v.sign == .minus ? -1 : 1)
            case .min:
                sp -= 1
                stack[sp - 1] = Swift.min(stack[sp - 1], stack[sp])
            case .max:
                sp -= 1
                stack[sp - 1] = Swift.max(stack[sp - 1], stack[sp])
            }
        }
        return .value(stack[0])
    }

    private static func exactRationalExponent(_ expression: Expr) -> ExactNumber? {
        switch expression {
        case .number(let value): return value
        case .unary(.positive, let value): return exactRationalExponent(value)
        case .unary(.negate, let value):
            guard let exponent = exactRationalExponent(value), exponent.numerator != Int64.min else { return nil }
            return try? ExactNumber(numerator: -exponent.numerator, denominator: exponent.denominator)
        default: return nil
        }
    }

    private static func countNodes(
        _ expression: Expr,
        depth: UInt,
        budget: RealScalarEvaluationBudget,
        totalVisits: inout UInt,
        localVisits: inout UInt
    ) -> Bool {
        guard depth <= budget.maximumDepth, totalVisits < budget.maximumNodeVisits else { return false }
        totalVisits += 1
        localVisits += 1
        switch expression {
        case .number, .pi, .symbol:
            return true
        case .unary(_, let op), .sine(let op), .cosine(let op), .tangent(let op),
             .hyperbolicSine(let op), .hyperbolicCosine(let op), .hyperbolicTangent(let op),
             .arctangent(let op), .exponential(let op), .naturalLogarithm(let op),
             .absoluteValue(let op), .floor(let op), .ceiling(let op), .sign(let op):
            return countNodes(op, depth: depth + 1, budget: budget, totalVisits: &totalVisits, localVisits: &localVisits)
        case .binary(_, let l, let r), .logarithm(base: let l, argument: let r),
             .minimum(let l, let r), .maximum(let l, let r):
            return countNodes(l, depth: depth + 1, budget: budget, totalVisits: &totalVisits, localVisits: &localVisits)
                && countNodes(r, depth: depth + 1, budget: budget, totalVisits: &totalVisits, localVisits: &localVisits)
        }
    }
}

final class PlaneCompiledScalarCache: @unchecked Sendable {
    private struct Key: Hashable {
        let expression: Expr
        let first: Symbol
        let second: Symbol?
        let constants: [Symbol: Double]
    }

    private let lock = NSLock()
    private var entries: [Key: PlaneCompiledScalarProgram?] = [:]
    private let budget: RealScalarEvaluationBudget

    init(budget: RealScalarEvaluationBudget) {
        self.budget = budget
    }

    func program(
        for expression: Expr,
        first: Symbol,
        second: Symbol? = nil,
        constants: [Symbol: Double] = [:]
    ) -> PlaneCompiledScalarProgram? {
        let key = Key(expression: expression, first: first, second: second, constants: constants)
        lock.lock()
        if let cached = entries[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let compiled = PlaneCompiledScalarProgram.compile(
            expression, firstVariable: first, secondVariable: second, constantBindings: constants, budget: budget
        )
        lock.lock()
        if entries.count >= 256 { entries.removeAll(keepingCapacity: true) }
        entries[key] = compiled
        lock.unlock()
        return compiled
    }
}
