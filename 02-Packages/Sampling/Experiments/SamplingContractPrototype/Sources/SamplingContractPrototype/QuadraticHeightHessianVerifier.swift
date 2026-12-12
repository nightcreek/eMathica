import MathSemantics

/// Independently derives the exact constant Hessian of a deliberately narrow rational
/// quadratic expression, then encloses its Frobenius norm in Binary64. Unsupported AST
/// nodes, foreign symbols, and exact-arithmetic overflow fail closed.
enum QuadraticHeightHessianVerifier {
    static func frobeniusNormUpperBound(expression: Expr, variableU: Symbol,
                                        variableV: Symbol) -> Double? {
        guard variableU != variableV else { return nil }
        var remainingNodes = 4_096
        guard let polynomial = parse(expression, variableU: variableU,
            variableV: variableV, depth: 0, remainingNodes: &remainingNodes) else { return nil }
        let uv = polynomial[Monomial(u: 1, v: 1)] ?? .zero
        guard let uu = (polynomial[Monomial(u: 2, v: 0)] ?? .zero).multipliedByTwo(),
              let vv = (polynomial[Monomial(u: 0, v: 2)] ?? .zero).multipliedByTwo(),
              let uuBound = uu.absoluteUpperBound,
              let uvBound = uv.absoluteUpperBound,
              let vvBound = vv.absoluteUpperBound else { return nil }
        if uuBound == 0, uvBound == 0, vvBound == 0 { return 0 }
        guard let uuSquared = outwardSquare(uuBound),
              let uvSquared = outwardSquare(uvBound),
              let vvSquared = outwardSquare(vvBound),
              let twiceUV = outwardMultiplyByTwo(uvSquared),
              let first = outwardAdd(uuSquared, twiceUV),
              let sum = outwardAdd(first, vvSquared), sum.isFinite, sum >= 0 else { return nil }
        let result = sum.squareRoot().nextUp
        return result.isFinite ? result : nil
    }

    private static func parse(_ expression: Expr, variableU: Symbol, variableV: Symbol,
                              depth: Int, remainingNodes: inout Int) -> Polynomial? {
        guard depth <= 64, remainingNodes > 0 else { return nil }
        remainingNodes -= 1
        switch expression {
        case .number(let value): return .constant(Rational(value))
        case .symbol(let symbol):
            if symbol == variableU { return .variableU }
            if symbol == variableV { return .variableV }
            return nil
        case .unary(let operation, let operand):
            guard let value = parse(operand, variableU: variableU, variableV: variableV,
                                    depth: depth + 1, remainingNodes: &remainingNodes) else { return nil }
            switch operation {
            case .positive: return value
            case .negate: return value.negated()
            case .squareRoot: return nil
            }
        case .binary(let operation, let lhs, let rhs):
            if operation == .power {
                guard case .number(let exponent) = rhs, exponent.denominator == 1,
                      (0...2).contains(exponent.numerator),
                      let base = parse(lhs, variableU: variableU, variableV: variableV,
                                      depth: depth + 1, remainingNodes: &remainingNodes) else { return nil }
                return base.raised(to: Int(exponent.numerator))
            }
            guard let left = parse(lhs, variableU: variableU, variableV: variableV,
                                   depth: depth + 1, remainingNodes: &remainingNodes),
                  let right = parse(rhs, variableU: variableU, variableV: variableV,
                                    depth: depth + 1, remainingNodes: &remainingNodes) else { return nil }
            switch operation {
            case .add: return left.adding(right)
            case .subtract:
                guard let negative = right.negated() else { return nil }
                return left.adding(negative)
            case .multiply: return left.multiplied(by: right)
            case .divide, .power: return nil
            }
        case .pi, .sine, .cosine:
            return nil
        }
    }

    private static func outwardSquare(_ value: Double) -> Double? {
        if value == 0 { return 0 }
        let result = (value * value).nextUp
        return result.isFinite ? result : nil
    }

    private static func outwardMultiplyByTwo(_ value: Double) -> Double? {
        if value == 0 { return 0 }
        let result = (value * 2).nextUp
        return result.isFinite ? result : nil
    }

    private static func outwardAdd(_ lhs: Double, _ rhs: Double) -> Double? {
        if lhs == 0 { return rhs }
        if rhs == 0 { return lhs }
        let result = (lhs + rhs).nextUp
        return result.isFinite ? result : nil
    }
}

private struct Monomial: Hashable {
    let u: Int
    let v: Int
    var degree: Int { u + v }
}

private struct Polynomial {
    private var terms: [Monomial: Rational]

    init(_ terms: [Monomial: Rational] = [:]) { self.terms = terms.filter { !$0.value.isZero } }
    subscript(_ monomial: Monomial) -> Rational? { terms[monomial] }

    static func constant(_ value: Rational) -> Self {
        Self([Monomial(u: 0, v: 0): value])
    }
    static var variableU: Self { Self([Monomial(u: 1, v: 0): .one]) }
    static var variableV: Self { Self([Monomial(u: 0, v: 1): .one]) }

    func negated() -> Self? {
        var output: [Monomial: Rational] = [:]
        for (monomial, value) in terms {
            guard let negative = value.negated() else { return nil }
            output[monomial] = negative
        }
        return Self(output)
    }

    func raised(to exponent: Int) -> Self? {
        guard (0...2).contains(exponent) else { return nil }
        var result = Self.constant(.one)
        for _ in 0..<exponent {
            guard let next = result.multiplied(by: self) else { return nil }
            result = next
        }
        return result
    }

    func adding(_ other: Self) -> Self? {
        var output = terms
        for (monomial, value) in other.terms {
            if let existing = output[monomial] {
                guard let sum = existing.adding(value) else { return nil }
                if sum.isZero { output.removeValue(forKey: monomial) }
                else { output[monomial] = sum }
            } else {
                output[monomial] = value
            }
        }
        return Self(output)
    }

    func multiplied(by other: Self) -> Self? {
        var output: [Monomial: Rational] = [:]
        for (leftMonomial, leftValue) in terms {
            for (rightMonomial, rightValue) in other.terms {
                let monomial = Monomial(u: leftMonomial.u + rightMonomial.u,
                    v: leftMonomial.v + rightMonomial.v)
                guard monomial.degree <= 2,
                      let product = leftValue.multiplied(by: rightValue) else { return nil }
                if let existing = output[monomial] {
                    guard let sum = existing.adding(product) else { return nil }
                    if sum.isZero { output.removeValue(forKey: monomial) }
                    else { output[monomial] = sum }
                } else if !product.isZero {
                    output[monomial] = product
                }
            }
        }
        return Self(output)
    }
}

private struct Rational: Hashable {
    let numerator: Int64
    let denominator: Int64

    init(_ exact: ExactNumber) {
        numerator = exact.numerator
        denominator = exact.denominator
    }

    private init?(numerator: Int64, denominator: Int64) {
        guard let reduced = try? ExactNumber(numerator: numerator, denominator: denominator) else { return nil }
        self.numerator = reduced.numerator
        self.denominator = reduced.denominator
    }

    static let one = Rational(numerator: 1, denominator: 1)!
    static let zero = Rational(numerator: 0, denominator: 1)!
    var isZero: Bool { numerator == 0 }

    func negated() -> Self? {
        guard numerator != .min else { return nil }
        return Self(numerator: -numerator, denominator: denominator)
    }

    func adding(_ other: Self) -> Self? {
        let common = Self.gcd(UInt64(denominator), UInt64(other.denominator))
        let lhsScale = other.denominator / Int64(common)
        let rhsScale = denominator / Int64(common)
        let (lhs, lhsOverflow) = numerator.multipliedReportingOverflow(by: lhsScale)
        let (rhs, rhsOverflow) = other.numerator.multipliedReportingOverflow(by: rhsScale)
        let (sum, sumOverflow) = lhs.addingReportingOverflow(rhs)
        let (den, denOverflow) = denominator.multipliedReportingOverflow(by: lhsScale)
        guard !lhsOverflow, !rhsOverflow, !sumOverflow, !denOverflow else { return nil }
        return Self(numerator: sum, denominator: den)
    }

    func multiplied(by other: Self) -> Self? {
        let crossA = Self.gcd(numerator.magnitude, UInt64(other.denominator))
        let crossB = Self.gcd(other.numerator.magnitude, UInt64(denominator))
        guard crossA <= UInt64(Int64.max), crossB <= UInt64(Int64.max) else { return nil }
        let lhsNumerator = numerator / Int64(crossA)
        let rhsNumerator = other.numerator / Int64(crossB)
        let lhsDenominator = denominator / Int64(crossB)
        let rhsDenominator = other.denominator / Int64(crossA)
        let (n, nOverflow) = lhsNumerator.multipliedReportingOverflow(by: rhsNumerator)
        let (d, dOverflow) = lhsDenominator.multipliedReportingOverflow(by: rhsDenominator)
        guard !nOverflow, !dOverflow else { return nil }
        return Self(numerator: n, denominator: d)
    }

    func multipliedByTwo() -> Self? {
        let (value, overflow) = numerator.multipliedReportingOverflow(by: 2)
        guard !overflow else { return nil }
        return Self(numerator: value, denominator: denominator)
    }

    var absoluteUpperBound: Double? {
        if numerator == 0 { return 0 }
        let magnitude = numerator.magnitude
        let exactIntegerLimit: UInt64 = 9_007_199_254_740_992
        let numeratorNearest = Double(magnitude)
        let numeratorUpper = magnitude <= exactIntegerLimit ? numeratorNearest : numeratorNearest.nextUp
        let denominatorNearest = Double(denominator)
        let denominatorLower = UInt64(denominator) <= exactIntegerLimit
            ? denominatorNearest : denominatorNearest.nextDown
        guard denominatorLower > 0 else { return nil }
        let result = (numeratorUpper / denominatorLower).nextUp
        return result.isFinite ? result : nil
    }

    private static func gcd(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
        var a = lhs, b = rhs
        while b != 0 { (a, b) = (b, a % b) }
        return max(a, 1)
    }
}
