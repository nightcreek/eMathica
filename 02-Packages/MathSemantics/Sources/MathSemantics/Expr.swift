/// A bounded exact rational value used by the first semantic-expression slice.
///
/// The public spelling and representation remain DRAFT. Arithmetic operations are
/// expression nodes and are not evaluated by this type.
public struct ExactNumber: Hashable, Sendable {
    public let numerator: Int64
    public let denominator: Int64

    public init(numerator: Int64, denominator: Int64 = 1) throws {
        guard denominator != 0 else {
            throw MathSemanticsConstructionError.zeroDenominator
        }

        let numeratorMagnitude = numerator.magnitude
        let denominatorMagnitude = denominator.magnitude
        let divisor = Self.greatestCommonDivisor(numeratorMagnitude, denominatorMagnitude)
        let reducedNumerator = numeratorMagnitude / divisor
        let reducedDenominator = denominatorMagnitude / divisor
        guard reducedDenominator <= UInt64(Int64.max) else {
            throw MathSemanticsConstructionError.numberOutOfRange
        }

        let isNegative = (numerator < 0) != (denominator < 0)
        if isNegative {
            guard reducedNumerator <= UInt64(Int64.max) + 1 else {
                throw MathSemanticsConstructionError.numberOutOfRange
            }
            self.numerator = reducedNumerator == UInt64(Int64.max) + 1
                ? Int64.min
                : -Int64(reducedNumerator)
        } else {
            guard reducedNumerator <= UInt64(Int64.max) else {
                throw MathSemanticsConstructionError.numberOutOfRange
            }
            self.numerator = Int64(reducedNumerator)
        }
        self.denominator = Int64(reducedDenominator)
    }

    /// Parses a non-negative base-10 integer or decimal lexeme exactly under the first-stage budget.
    /// A leading sign belongs to a separate unary expression node.
    public init(decimalLexeme: String) throws {
        try self.init(decimalLexeme: decimalLexeme, using: .firstStage)
    }

    /// Parses a non-negative base-10 integer or decimal lexeme after checking its input length.
    /// A leading sign belongs to a separate unary expression node.
    public init(decimalLexeme: String, using budget: MathSemanticsResourceBudget) throws {
        do {
            try MathSemanticsResourceCheck.checkLength(
                of: decimalLexeme,
                maximum: budget.maximumNumericLexemeLength,
                limit: .numericLexemeLength
            )
        } catch let limitError as MathSemanticsResourceLimitExceeded {
            throw MathSemanticsConstructionError.resourceLimitExceeded(limitError)
        }

        let parts = decimalLexeme.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, let wholePart = parts.first, !wholePart.isEmpty,
              Self.isASCIIDigits(wholePart) else {
            throw MathSemanticsConstructionError.invalidNumberLexeme
        }

        let fractionalPart: Substring?
        if parts.count == 2 {
            guard !parts[1].isEmpty else {
                throw MathSemanticsConstructionError.incompleteNumberLexeme
            }
            guard Self.isASCIIDigits(parts[1]) else {
                throw MathSemanticsConstructionError.invalidNumberLexeme
            }
            fractionalPart = parts[1]
        } else {
            fractionalPart = nil
        }

        let scale = fractionalPart?.count ?? 0
        guard scale <= 18 else {
            throw MathSemanticsConstructionError.numberOutOfRange
        }

        var denominator: Int64 = 1
        for _ in 0..<scale {
            let (next, overflow) = denominator.multipliedReportingOverflow(by: 10)
            guard !overflow else { throw MathSemanticsConstructionError.numberOutOfRange }
            denominator = next
        }

        let whole = try Self.parseDigits(wholePart)
        let (scaledWhole, wholeOverflow) = whole.multipliedReportingOverflow(by: denominator)
        guard !wholeOverflow else { throw MathSemanticsConstructionError.numberOutOfRange }

        let fractional = try fractionalPart.map(Self.parseDigits) ?? 0
        let (combined, fractionOverflow) = scaledWhole.addingReportingOverflow(fractional)
        guard !fractionOverflow else { throw MathSemanticsConstructionError.numberOutOfRange }

        try self.init(numerator: combined, denominator: denominator)
    }

    private static func isASCIIDigits(_ value: Substring) -> Bool {
        !value.isEmpty && value.utf8.allSatisfy { (48...57).contains($0) }
    }

    private static func parseDigits(_ value: Substring) throws -> Int64 {
        var result: Int64 = 0
        for byte in value.utf8 {
            let digit = Int64(byte - 48)
            let (scaled, scaleOverflow) = result.multipliedReportingOverflow(by: 10)
            let (next, addOverflow) = scaled.addingReportingOverflow(digit)
            guard !scaleOverflow, !addOverflow else {
                throw MathSemanticsConstructionError.numberOutOfRange
            }
            result = next
        }
        return result
    }

    private static func greatestCommonDivisor(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
        var a = lhs
        var b = rhs
        while b != 0 {
            (a, b) = (b, a % b)
        }
        return max(a, 1)
    }
}

public enum UnaryOperation: Hashable, Sendable {
    case positive
    case negate
    case squareRoot
}

public enum BinaryOperation: Hashable, Sendable {
    case add
    case subtract
    case multiply
    case divide
    /// Real power. Exact rational exponents use the reduced real root; symbolic noninteger
    /// exponents require a positive base. Zero-to-zero remains a consumer-reported unresolved case.
    case power
}

/// Immutable semantic expression structure. No evaluation or simplification is performed.
public indirect enum Expr: Hashable, Sendable {
    case number(ExactNumber)
    /// The exact mathematical constant pi; this case stores no floating-point approximation.
    case pi
    case symbol(Symbol)
    case unary(UnaryOperation, Expr)
    case binary(BinaryOperation, Expr, Expr)
    /// Built-in real sine with an argument measured in radians.
    case sine(Expr)
    /// Built-in real cosine with an argument measured in radians.
    case cosine(Expr)
    /// Built-in real tangent with an argument measured in radians.
    case tangent(Expr)
    /// Built-in real hyperbolic sine.
    case hyperbolicSine(Expr)
    /// Built-in real hyperbolic cosine.
    case hyperbolicCosine(Expr)
    /// Real hyperbolic tangent, with range strictly between -1 and 1.
    case hyperbolicTangent(Expr)
    /// Principal real inverse tangent, with result measured in radians.
    case arctangent(Expr)
    /// Built-in real exponential function `e^x`.
    case exponential(Expr)
    /// Built-in real natural logarithm over the positive reals.
    case naturalLogarithm(Expr)
    /// Built-in absolute value over the real numbers.
    case absoluteValue(Expr)
    /// Real logarithm with an explicit positive base other than one and a positive argument.
    case logarithm(base: Expr, argument: Expr)
    /// Greatest integer less than or equal to a real expression.
    case floor(Expr)
    /// Least integer greater than or equal to a real expression.
    case ceiling(Expr)
    /// Sign of a real expression: −1 below zero, 0 at zero, and 1 above zero.
    case sign(Expr)
    /// Pointwise minimum of two real expressions.
    case minimum(Expr, Expr)
    /// Pointwise maximum of two real expressions.
    case maximum(Expr, Expr)
}

public enum MathSemanticsConstructionError: Error, Equatable, Sendable {
    case zeroDenominator
    case invalidNumberLexeme
    case incompleteNumberLexeme
    case numberOutOfRange
    case invalidSymbolName
    case resourceLimitExceeded(MathSemanticsResourceLimitExceeded)
}
