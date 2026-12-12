import MathSemantics

/// Conditional interval-Hessian provider for polynomial height graphs `z=f(u,v)`.
/// Unsupported expression nodes or unusable intervals fail closed with `nil`.
enum PolynomialGraphIntervalHessianBound {
    /// Conditional Hessian Frobenius bound for a polynomial vector surface
    /// `S(u,v)=(x(u,v), y(u,v), z(u,v))`. This also bounds the bilinear
    /// operator norm of `D²S` on the parameter cell.
    static func vectorFrobeniusNormUpperBound(
        x: Expr, y: Expr, z: Expr,
        variableU: Symbol,
        variableV: Symbol,
        over cell: ParameterCell
    ) -> Double? {
        guard cell.u.lowerBound.isFinite, cell.u.upperBound.isFinite,
              cell.v.lowerBound.isFinite, cell.v.upperBound.isFinite,
              cell.u.lowerBound <= cell.u.upperBound,
              cell.v.lowerBound <= cell.v.upperBound,
              let uRange = IntervalRange(cell.u.lowerBound, cell.u.upperBound),
              let vRange = IntervalRange(cell.v.lowerBound, cell.v.upperBound) else { return nil }
        let jets = [x, y, z].compactMap {
            evaluate($0, variableU: variableU, variableV: variableV,
                     uRange: uRange, vRange: vRange, depth: 0)
        }
        guard jets.count == 3 else { return nil }
        var sum = 0.0
        for jet in jets {
            guard let uu = jet.duu.maximumMagnitude,
                  let uv = jet.duv.maximumMagnitude,
                  let vv = jet.dvv.maximumMagnitude else { return nil }
            for (magnitude, multiplicity) in [(uu, 1.0), (uv, 2.0), (vv, 1.0)] {
                if magnitude == 0 { continue }
                let square = (magnitude * magnitude).nextUp
                let term = multiplicity == 1 ? square : (square * multiplicity).nextUp
                sum = (sum + term).nextUp
                guard sum.isFinite else { return nil }
            }
        }
        guard sum >= 0 else { return nil }
        if sum == 0 { return 0 }
        let result = sum.squareRoot().nextUp
        return result.isFinite ? result : nil
    }

    static func frobeniusNormUpperBound(
        of expression: Expr,
        variableU: Symbol,
        variableV: Symbol,
        over cell: ParameterCell
    ) -> Double? {
        guard cell.u.lowerBound.isFinite, cell.u.upperBound.isFinite,
              cell.v.lowerBound.isFinite, cell.v.upperBound.isFinite,
              cell.u.lowerBound <= cell.u.upperBound,
              cell.v.lowerBound <= cell.v.upperBound,
              let uRange = IntervalRange(cell.u.lowerBound, cell.u.upperBound),
              let vRange = IntervalRange(cell.v.lowerBound, cell.v.upperBound),
              let jet = evaluate(
                expression,
                variableU: variableU,
                variableV: variableV,
                uRange: uRange,
                vRange: vRange,
                depth: 0
              ),
              let uu = jet.duu.maximumMagnitude,
              let uv = jet.duv.maximumMagnitude,
              let vv = jet.dvv.maximumMagnitude else { return nil }
        if uu == 0, uv == 0, vv == 0 { return 0 }
        let uuSquared = (uu * uu).nextUp
        let uvSquared = (uv * uv).nextUp
        let vvSquared = (vv * vv).nextUp
        let twiceUV = (2 * uvSquared).nextUp
        let firstSum = (uuSquared + twiceUV).nextUp
        let sum = (firstSum + vvSquared).nextUp
        guard sum.isFinite, sum >= 0 else { return nil }
        let result = sum.squareRoot().nextUp
        return result.isFinite ? result : nil
    }

    private static func evaluate(
        _ expression: Expr,
        variableU: Symbol,
        variableV: Symbol,
        uRange: IntervalRange,
        vRange: IntervalRange,
        depth: Int
    ) -> Jet? {
        guard depth <= 128 else { return nil }
        switch expression {
        case .number(let exact):
            guard let value = IntervalRange.enclosing(exact) else { return nil }
            return .constant(value)
        case .pi:
            guard let pi = IntervalRange(Double.pi.nextDown, Double.pi.nextUp) else { return nil }
            return .constant(pi)
        case .symbol(let symbol):
            if symbol == variableU { return .variable(uRange, axis: .u) }
            if symbol == variableV { return .variable(vRange, axis: .v) }
            return nil
        case .unary(let operation, let operand):
            guard let value = evaluate(operand, variableU: variableU, variableV: variableV,
                                       uRange: uRange, vRange: vRange, depth: depth + 1) else { return nil }
            switch operation {
            case .positive: return value
            case .negate: return value.negated()
            case .squareRoot: return nil
            }
        case .binary(let operation, let lhs, let rhs):
            guard let left = evaluate(lhs, variableU: variableU, variableV: variableV,
                                      uRange: uRange, vRange: vRange, depth: depth + 1),
                  let right = evaluate(rhs, variableU: variableU, variableV: variableV,
                                       uRange: uRange, vRange: vRange, depth: depth + 1) else { return nil }
            switch operation {
            case .add: return left.adding(right)
            case .subtract: return left.subtracting(right)
            case .multiply: return left.multiplied(by: right)
            case .power:
                guard case .number(let exponent) = rhs,
                      exponent.denominator == 1,
                      (0...16).contains(exponent.numerator) else { return nil }
                return left.raised(to: Int(exponent.numerator))
            case .divide: return nil
            }
        case .sine, .cosine:
            return nil
        }
    }
}

private enum Axis { case u, v }

private struct IntervalRange {
    let lower: Double
    let upper: Double

    init?(_ lower: Double, _ upper: Double) {
        guard lower.isFinite, upper.isFinite, lower <= upper else { return nil }
        self.lower = lower
        self.upper = upper
    }

    static let zero = IntervalRange(0, 0)!
    static let one = IntervalRange(1, 1)!

    var isZero: Bool { lower == 0 && upper == 0 }
    var isOne: Bool { lower == 1 && upper == 1 }
    var maximumMagnitude: Double? {
        let magnitude = max(abs(lower), abs(upper))
        guard magnitude.isFinite else { return nil }
        return magnitude == 0 ? 0 : magnitude.nextUp
    }

    static func enclosing(_ exact: ExactNumber) -> IntervalRange? {
        guard let numerator = enclosing(exact.numerator),
              let denominator = enclosing(exact.denominator) else { return nil }
        return numerator.divided(by: denominator)
    }

    private static func enclosing(_ integer: Int64) -> IntervalRange? {
        let nearest = Double(integer)
        guard nearest.isFinite else { return nil }
        let exactLimit: Int64 = 9_007_199_254_740_992
        if (-exactLimit...exactLimit).contains(integer) {
            return IntervalRange(nearest, nearest)
        }
        return IntervalRange(nearest.nextDown, nearest.nextUp)
    }

    func adding(_ other: IntervalRange) -> IntervalRange? {
        if isZero { return other }
        if other.isZero { return self }
        return IntervalRange((lower + other.lower).nextDown, (upper + other.upper).nextUp)
    }

    func subtracting(_ other: IntervalRange) -> IntervalRange? {
        if other.isZero { return self }
        return IntervalRange((lower - other.upper).nextDown, (upper - other.lower).nextUp)
    }

    func negated() -> IntervalRange? {
        // Sign reversal of finite binary64 endpoints is exact.
        IntervalRange(-upper, -lower)
    }

    func multiplied(by other: IntervalRange) -> IntervalRange? {
        if isZero || other.isZero { return .zero }
        if isOne { return other }
        if other.isOne { return self }
        let products = [lower * other.lower, lower * other.upper,
                        upper * other.lower, upper * other.upper]
        guard products.allSatisfy(\.isFinite),
              let minimum = products.min(), let maximum = products.max() else { return nil }
        return IntervalRange(minimum.nextDown, maximum.nextUp)
    }

    func divided(by other: IntervalRange) -> IntervalRange? {
        guard other.lower > 0 || other.upper < 0 else { return nil }
        let reciprocalLower = (1 / other.upper).nextDown
        let reciprocalUpper = (1 / other.lower).nextUp
        guard let reciprocal = IntervalRange(reciprocalLower, reciprocalUpper) else { return nil }
        return multiplied(by: reciprocal)
    }

    func scaled(by factor: Double) -> IntervalRange? {
        if factor == 0 || isZero { return .zero }
        if factor == 1 { return self }
        guard let scale = IntervalRange(factor, factor) else { return nil }
        return multiplied(by: scale)
    }
}

private struct Jet {
    let value: IntervalRange
    let du: IntervalRange
    let dv: IntervalRange
    let duu: IntervalRange
    let duv: IntervalRange
    let dvv: IntervalRange

    static func constant(_ value: IntervalRange) -> Jet {
        Jet(value: value, du: .zero, dv: .zero, duu: .zero, duv: .zero, dvv: .zero)
    }

    static func variable(_ range: IntervalRange, axis: Axis) -> Jet {
        Jet(value: range,
            du: axis == .u ? .one : .zero,
            dv: axis == .v ? .one : .zero,
            duu: .zero, duv: .zero, dvv: .zero)
    }

    func adding(_ other: Jet) -> Jet? {
        guard let value = value.adding(other.value), let du = du.adding(other.du),
              let dv = dv.adding(other.dv), let duu = duu.adding(other.duu),
              let duv = duv.adding(other.duv), let dvv = dvv.adding(other.dvv) else { return nil }
        return Jet(value: value, du: du, dv: dv, duu: duu, duv: duv, dvv: dvv)
    }

    func subtracting(_ other: Jet) -> Jet? {
        guard let value = value.subtracting(other.value), let du = du.subtracting(other.du),
              let dv = dv.subtracting(other.dv), let duu = duu.subtracting(other.duu),
              let duv = duv.subtracting(other.duv), let dvv = dvv.subtracting(other.dvv) else { return nil }
        return Jet(value: value, du: du, dv: dv, duu: duu, duv: duv, dvv: dvv)
    }

    func negated() -> Jet? {
        guard let value = value.negated(), let du = du.negated(), let dv = dv.negated(),
              let duu = duu.negated(), let duv = duv.negated(), let dvv = dvv.negated() else { return nil }
        return Jet(value: value, du: du, dv: dv, duu: duu, duv: duv, dvv: dvv)
    }

    func multiplied(by other: Jet) -> Jet? {
        guard let resultValue = value.multiplied(by: other.value),
              let resultULeft = du.multiplied(by: other.value),
              let resultURight = value.multiplied(by: other.du),
              let resultU = resultULeft.adding(resultURight),
              let resultVLeft = dv.multiplied(by: other.value),
              let resultVRight = value.multiplied(by: other.dv),
              let resultV = resultVLeft.adding(resultVRight),
              let uuLeft = duu.multiplied(by: other.value),
              let uuMiddle = du.multiplied(by: other.du)?.scaled(by: 2),
              let uuRight = value.multiplied(by: other.duu),
              let uuPartial = uuLeft.adding(uuMiddle),
              let resultUU = uuPartial.adding(uuRight),
              let uvLeft = duv.multiplied(by: other.value),
              let uvA = du.multiplied(by: other.dv),
              let uvB = dv.multiplied(by: other.du),
              let uvMiddle = uvA.adding(uvB),
              let uvRight = value.multiplied(by: other.duv),
              let uvPartial = uvLeft.adding(uvMiddle),
              let resultUV = uvPartial.adding(uvRight),
              let vvLeft = dvv.multiplied(by: other.value),
              let vvMiddle = dv.multiplied(by: other.dv)?.scaled(by: 2),
              let vvRight = value.multiplied(by: other.dvv),
              let vvPartial = vvLeft.adding(vvMiddle),
              let resultVV = vvPartial.adding(vvRight) else { return nil }
        return Jet(value: resultValue, du: resultU, dv: resultV,
                   duu: resultUU, duv: resultUV, dvv: resultVV)
    }

    func raised(to exponent: Int) -> Jet? {
        if exponent == 0 { return .constant(.one) }
        var result = Jet.constant(.one)
        for _ in 0..<exponent {
            guard let next = result.multiplied(by: self) else { return nil }
            result = next
        }
        return result
    }
}
