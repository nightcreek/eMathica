/// One of the supported typed real-expression comparisons.
public enum ComparisonRelation: Hashable, Sendable {
    case equal
    case notEqual
    case lessThan
    case lessThanOrEqual
    case greaterThan
    case greaterThanOrEqual
}

/// Immutable condition structure. Conditions are not expressions and are never evaluated here.
public indirect enum Condition: Hashable, Sendable {
    case comparison(ComparisonRelation, Expr, Expr)
    /// Ordered conjunction. An empty array means no additional restrictions.
    case allOf([Condition])
    /// A structural definedness condition; this package does not decide its truth value.
    case isDefined(Expr)
}
