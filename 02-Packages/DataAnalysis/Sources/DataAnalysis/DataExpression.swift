import Foundation

/// A persisted, real-valued expression for a derived numeric column.
/// Column references use stable table identities; display names are resolved by the host.
public indirect enum DataExpression: Codable, Equatable, Hashable, Sendable {
    /// Decimal spelling is retained so the numerical host can construct an exact literal.
    case number(String)
    /// The exact mathematical constant π.
    case pi
    case column(ColumnID)
    case negate(DataExpression)
    case squareRoot(DataExpression)
    case sine(DataExpression)
    case cosine(DataExpression)
    case add(DataExpression, DataExpression)
    case subtract(DataExpression, DataExpression)
    case multiply(DataExpression, DataExpression)
    case divide(DataExpression, DataExpression)
    case power(DataExpression, DataExpression)

    public var referencedColumnIDs: Set<ColumnID> {
        var result: Set<ColumnID> = []
        var pending = [self]
        while let expression = pending.popLast() {
            switch expression {
            case .number, .pi: break
            case let .column(id): result.insert(id)
            case let .negate(operand), let .squareRoot(operand), let .sine(operand), let .cosine(operand):
                pending.append(operand)
            case let .add(lhs, rhs), let .subtract(lhs, rhs), let .multiply(lhs, rhs), let .divide(lhs, rhs), let .power(lhs, rhs):
                pending.append(lhs)
                pending.append(rhs)
            }
        }
        return result
    }

    public var isWithinEvaluationBudget: Bool {
        var pending: [(DataExpression, Int)] = [(self, 0)]
        var visited = 0
        while let (expression, depth) = pending.popLast() {
            guard depth <= 128, visited < 10_000 else { return false }
            visited += 1
            switch expression {
            case let .number(value):
                guard let parsed = Double(value), parsed.isFinite,
                      !value.isEmpty,
                      value.utf8.allSatisfy({ (48...57).contains($0) || $0 == 46 }) else { return false }
            case .pi, .column: break
            case let .negate(operand), let .squareRoot(operand), let .sine(operand), let .cosine(operand):
                pending.append((operand, depth + 1))
            case let .add(lhs, rhs), let .subtract(lhs, rhs), let .multiply(lhs, rhs), let .divide(lhs, rhs), let .power(lhs, rhs):
                pending.append((lhs, depth + 1))
                pending.append((rhs, depth + 1))
            }
        }
        return true
    }
}

/// The injected numerical backend's row-level outcome.
public enum DataExpressionEvaluation: Equatable, Sendable {
    case value(Double)
    case undefined(String)
    case failed(String)
}

public typealias DataExpressionEvaluator = @Sendable (
    DataExpression,
    [ColumnID: Double]
) -> DataExpressionEvaluation
