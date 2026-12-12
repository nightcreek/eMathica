/// Finite limits for validating and traversing MathSemantics values.
///
/// These values limit work and input size; they do not change mathematical meaning.
public struct MathSemanticsResourceBudget: Hashable, Sendable {
    public let maximumExpressionDepth: UInt
    public let maximumConditionDepth: UInt
    public let maximumSemanticNodeCount: UInt
    public let maximumScopeDeclarationCount: UInt
    public let maximumDisplayNameLength: UInt
    public let maximumNumericLexemeLength: UInt

    /// Creates a set of resource limits. A zero limit permits no values of that category.
    public init(
        maximumExpressionDepth: UInt = 128,
        maximumConditionDepth: UInt = 128,
        maximumSemanticNodeCount: UInt = 100_000,
        maximumScopeDeclarationCount: UInt = 10_000,
        maximumDisplayNameLength: UInt = 256,
        maximumNumericLexemeLength: UInt = 256
    ) {
        self.maximumExpressionDepth = maximumExpressionDepth
        self.maximumConditionDepth = maximumConditionDepth
        self.maximumSemanticNodeCount = maximumSemanticNodeCount
        self.maximumScopeDeclarationCount = maximumScopeDeclarationCount
        self.maximumDisplayNameLength = maximumDisplayNameLength
        self.maximumNumericLexemeLength = maximumNumericLexemeLength
    }

    /// The initial package defaults. Callers may supply tighter limits for a specific operation.
    public static let firstStage = MathSemanticsResourceBudget()
}

/// The resource dimension that exceeded a configured budget.
public enum MathSemanticsResourceLimit: Hashable, Sendable {
    case expressionDepth
    case conditionDepth
    case semanticNodeCount
    case scopeDeclarationCount
    case displayNameLength
    case numericLexemeLength
}

/// A resource failure with the configured maximum and the smallest observed value known to exceed it.
public struct MathSemanticsResourceLimitExceeded: Error, Hashable, Sendable {
    public let limit: MathSemanticsResourceLimit
    public let maximum: UInt
    /// Exact for collection counts; a lower bound for string lengths rejected at the first excess scalar.
    public let observedAtLeast: UInt

    init(limit: MathSemanticsResourceLimit, maximum: UInt, observedAtLeast: UInt) {
        self.limit = limit
        self.maximum = maximum
        self.observedAtLeast = observedAtLeast
    }
}

enum MathSemanticsResourceCheck {
    static func checkLength(
        of value: String,
        maximum: UInt,
        limit: MathSemanticsResourceLimit
    ) throws {
        var length: UInt = 0
        for _ in value.unicodeScalars {
            guard length < maximum else {
                let observed = maximum == UInt.max ? UInt.max : maximum + 1
                throw MathSemanticsResourceLimitExceeded(
                    limit: limit,
                    maximum: maximum,
                    observedAtLeast: observed
                )
            }
            length += 1
        }
    }
}
