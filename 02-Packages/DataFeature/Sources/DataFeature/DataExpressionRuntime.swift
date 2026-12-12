import DataAnalysis
import MathSemantics
import NumericalComputation

public enum DataExpressionRuntimeError: Error, Equatable, Sendable {
    case invalidNumber(String)
    case invalidColumnReference(ColumnID)
}

/// Bridges persisted column-keyed expressions to the shared mathematical and numerical packages.
public enum DataExpressionRuntime {
    private struct CompiledExpression {
        let expression: Expr
        let symbolsByColumnID: [ColumnID: Symbol]
    }

    public static func execute(on table: DataTable, pipeline: DataTransformPipeline) throws -> DataTransformResult {
        let evaluator = try makeEvaluator(for: pipeline)
        return try pipeline.execute(on: table, evaluateExpression: evaluator)
    }

    public static func makeEvaluator(for pipeline: DataTransformPipeline) throws -> DataExpressionEvaluator {
        var compiledExpressions: [DataExpression: CompiledExpression] = [:]
        for step in pipeline.steps {
            guard case let .computedNumericColumn(_, _, expression) = step else { continue }
            compiledExpressions[expression] = try compile(expression)
        }
        let preparedExpressions = compiledExpressions

        let evaluator: DataExpressionEvaluator = { expression, values in
            guard let compiled = preparedExpressions[expression] else {
                return .failed("The expression was not prepared for this analysis run.")
            }
            let bindings = Dictionary(uniqueKeysWithValues: compiled.symbolsByColumnID.compactMap { id, symbol in
                values[id].map { (symbol, $0) }
            })
            return switch RealScalarEvaluator().evaluate(compiled.expression, bindings: bindings) {
            case let .value(value): DataExpressionEvaluation.value(value)
            case let .undefined(reason): DataExpressionEvaluation.undefined(String(describing: reason))
            case let .unsupported(reason): DataExpressionEvaluation.failed(String(describing: reason))
            case .numericalFailure: DataExpressionEvaluation.failed("The expression produced a non-finite numerical result.")
            case .budgetExceeded: DataExpressionEvaluation.failed("The expression exceeded the numerical evaluation budget.")
            }
        }
        return evaluator
    }

    private static func compile(_ expression: DataExpression) throws -> CompiledExpression {
        var scope = SymbolScope()
        var declarations: [ColumnID: SymbolDeclaration] = [:]
        for columnID in expression.referencedColumnIDs.sorted(by: { $0.rawValue < $1.rawValue }) {
            let (updatedScope, declaration) = try scope.addingDeclaration(named: columnID.rawValue)
            scope = updatedScope
            declarations[columnID] = declaration
        }
        let symbols = try Dictionary(uniqueKeysWithValues: declarations.map { id, declaration in
            (id, try scope.symbol(for: declaration))
        })
        return CompiledExpression(expression: try semanticExpression(expression, symbols: symbols), symbolsByColumnID: symbols)
    }

    private static func semanticExpression(_ expression: DataExpression, symbols: [ColumnID: Symbol]) throws -> Expr {
        switch expression {
        case let .number(spelling):
            do { return .number(try ExactNumber(decimalLexeme: spelling)) }
            catch { throw DataExpressionRuntimeError.invalidNumber(spelling) }
        case .pi:
            return .pi
        case let .column(id):
            guard let symbol = symbols[id] else { throw DataExpressionRuntimeError.invalidColumnReference(id) }
            return .symbol(symbol)
        case let .negate(operand):
            return .unary(.negate, try semanticExpression(operand, symbols: symbols))
        case let .squareRoot(operand):
            return .unary(.squareRoot, try semanticExpression(operand, symbols: symbols))
        case let .sine(operand):
            return .sine(try semanticExpression(operand, symbols: symbols))
        case let .cosine(operand):
            return .cosine(try semanticExpression(operand, symbols: symbols))
        case let .add(lhs, rhs):
            return .binary(.add, try semanticExpression(lhs, symbols: symbols), try semanticExpression(rhs, symbols: symbols))
        case let .subtract(lhs, rhs):
            return .binary(.subtract, try semanticExpression(lhs, symbols: symbols), try semanticExpression(rhs, symbols: symbols))
        case let .multiply(lhs, rhs):
            return .binary(.multiply, try semanticExpression(lhs, symbols: symbols), try semanticExpression(rhs, symbols: symbols))
        case let .divide(lhs, rhs):
            return .binary(.divide, try semanticExpression(lhs, symbols: symbols), try semanticExpression(rhs, symbols: symbols))
        case let .power(lhs, rhs):
            return .binary(.power, try semanticExpression(lhs, symbols: symbols), try semanticExpression(rhs, symbols: symbols))
        }
    }
}
