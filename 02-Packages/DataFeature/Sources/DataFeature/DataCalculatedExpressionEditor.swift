import DataAnalysis
import SwiftUI

private enum DataCalculatedExpressionKind: String, CaseIterable, Identifiable {
    case column
    case number
    case pi
    case negate
    case squareRoot
    case sine
    case cosine
    case add
    case subtract
    case multiply
    case divide
    case power

    var id: Self { self }

    var title: String {
        switch self {
        case .column: "数值列"
        case .number: "数值常量"
        case .pi: "π"
        case .negate: "取相反数"
        case .squareRoot: "平方根"
        case .sine: "正弦（弧度）"
        case .cosine: "余弦（弧度）"
        case .add: "加法"
        case .subtract: "减法"
        case .multiply: "乘法"
        case .divide: "除法"
        case .power: "乘方"
        }
    }

    init(_ expression: DataExpression) {
        switch expression {
        case .number: self = .number
        case .pi: self = .pi
        case .column: self = .column
        case .negate: self = .negate
        case .squareRoot: self = .squareRoot
        case .sine: self = .sine
        case .cosine: self = .cosine
        case .add: self = .add
        case .subtract: self = .subtract
        case .multiply: self = .multiply
        case .divide: self = .divide
        case .power: self = .power
        }
    }
}

/// A recursively editable, identity-bound real expression tree for a calculated data column.
struct DataCalculatedExpressionEditor: View {
    @Binding var expression: DataExpression
    let columns: [DataColumn]
    let path: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text(path == "root" ? "表达式" : expressionPositionTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Picker("表达式类型", selection: kindSelection) {
                    ForEach(DataCalculatedExpressionKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .labelsHidden()
                .accessibilityLabel(path == "root" ? "表达式类型" : "\(expressionPositionTitle)的表达式类型")
                .accessibilityIdentifier("analysis-expression-\(path)-kind")
            }

            switch expression {
            case .number:
                TextField("有限十进制数", text: numberBinding)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("analysis-expression-\(path)-number")
            case .pi:
                Label("精确常数 π", systemImage: "function")
                    .font(.caption)
                    .accessibilityIdentifier("analysis-expression-\(path)-pi")
            case .column:
                Picker("数值列", selection: columnSelection) {
                    ForEach(columns, id: \.id) { column in
                        Text(column.name).tag(Optional(column.id))
                    }
                }
                .accessibilityIdentifier("analysis-expression-\(path)-column")
            case .negate: unaryEditor(label: "−", childPath: "\(path)-operand")
            case .squareRoot: unaryEditor(label: "√", childPath: "\(path)-radicand")
            case .sine: unaryEditor(label: "sin", childPath: "\(path)-argument")
            case .cosine: unaryEditor(label: "cos", childPath: "\(path)-argument")
            case .add: binaryEditor(symbol: "+")
            case .subtract: binaryEditor(symbol: "−")
            case .multiply: binaryEditor(symbol: "×")
            case .divide: binaryEditor(symbol: "÷")
            case .power: binaryEditor(symbol: "^")
            }
        }
        .padding(.leading, path == "root" ? 0 : 10)
        .accessibilityIdentifier("analysis-expression-\(path)")
    }

    private var expressionPositionTitle: String {
        if path.hasSuffix("-left") { return "左项" }
        if path.hasSuffix("-right") { return "右项" }
        if path.contains("-operand") { return "运算数" }
        if path.contains("-radicand") { return "被开方数" }
        if path.contains("-argument") { return "函数输入" }
        return "子表达式"
    }

    private var kindSelection: Binding<DataCalculatedExpressionKind> {
        Binding(
            get: { DataCalculatedExpressionKind(expression) },
            set: { expression = expression.replacingKind(with: $0, defaultColumnID: columns.first?.id) }
        )
    }

    private var numberBinding: Binding<String> {
        Binding(
            get: { if case let .number(value) = expression { value } else { "0" } },
            set: { expression = .number($0) }
        )
    }

    private var columnSelection: Binding<ColumnID?> {
        Binding(
            get: {
                if case let .column(id) = expression, columns.contains(where: { $0.id == id }) { return id }
                return columns.first?.id
            },
            set: { if let id = $0 { expression = .column(id) } }
        )
    }

    @ViewBuilder
    private func unaryEditor(label: String, childPath: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(label).font(.title3).frame(minWidth: 24)
            DataCalculatedExpressionEditor(
                expression: unaryOperandBinding,
                columns: columns,
                path: childPath
            )
        }
    }

    private var unaryOperandBinding: Binding<DataExpression> {
        Binding(
            get: {
                switch expression {
                case let .negate(value), let .squareRoot(value), let .sine(value), let .cosine(value): value
                default: .number("0")
                }
            },
            set: { value in
                switch expression {
                case .negate: expression = .negate(value)
                case .squareRoot: expression = .squareRoot(value)
                case .sine: expression = .sine(value)
                case .cosine: expression = .cosine(value)
                default: break
                }
            }
        )
    }

    @ViewBuilder
    private func binaryEditor(symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 6) {
                Text("左项").font(.caption).foregroundStyle(.secondary).frame(minWidth: 30)
                DataCalculatedExpressionEditor(expression: leftOperandBinding, columns: columns, path: "\(path)-left")
            }
            HStack(alignment: .top, spacing: 6) {
                Text(symbol).font(.title3).frame(minWidth: 30)
                DataCalculatedExpressionEditor(expression: rightOperandBinding, columns: columns, path: "\(path)-right")
            }
        }
    }

    private var leftOperandBinding: Binding<DataExpression> {
        binaryOperandBinding(isLeft: true)
    }

    private var rightOperandBinding: Binding<DataExpression> {
        binaryOperandBinding(isLeft: false)
    }

    private func binaryOperandBinding(isLeft: Bool) -> Binding<DataExpression> {
        Binding(
            get: {
                switch expression {
                case let .add(lhs, rhs), let .subtract(lhs, rhs), let .multiply(lhs, rhs),
                     let .divide(lhs, rhs), let .power(lhs, rhs): isLeft ? lhs : rhs
                default: .number("0")
                }
            },
            set: { value in
                switch expression {
                case let .add(lhs, rhs): expression = .add(isLeft ? value : lhs, isLeft ? rhs : value)
                case let .subtract(lhs, rhs): expression = .subtract(isLeft ? value : lhs, isLeft ? rhs : value)
                case let .multiply(lhs, rhs): expression = .multiply(isLeft ? value : lhs, isLeft ? rhs : value)
                case let .divide(lhs, rhs): expression = .divide(isLeft ? value : lhs, isLeft ? rhs : value)
                case let .power(lhs, rhs): expression = .power(isLeft ? value : lhs, isLeft ? rhs : value)
                default: break
                }
            }
        )
    }
}

private extension DataExpression {
    func replacingKind(with kind: DataCalculatedExpressionKind, defaultColumnID: ColumnID?) -> DataExpression {
        switch kind {
        case .column:
            if let defaultColumnID { .column(defaultColumnID) }
            else { .number("0") }
        case .number: .number("0")
        case .pi: .pi
        case .negate: .negate(self)
        case .squareRoot: .squareRoot(self)
        case .sine: .sine(self)
        case .cosine: .cosine(self)
        case .add: .add(self, .number("1"))
        case .subtract: .subtract(self, .number("1"))
        case .multiply: .multiply(self, .number("1"))
        case .divide: .divide(self, .number("1"))
        case .power: .power(self, .number("2"))
        }
    }
}

extension DataExpression {
    func replacingColumnIDs(outside allowed: Set<ColumnID>, fallback: ColumnID?) -> DataExpression {
        switch self {
        case .number, .pi: self
        case let .column(id):
            allowed.contains(id) ? self : fallback.map(DataExpression.column) ?? .number("0")
        case let .negate(value): .negate(value.replacingColumnIDs(outside: allowed, fallback: fallback))
        case let .squareRoot(value): .squareRoot(value.replacingColumnIDs(outside: allowed, fallback: fallback))
        case let .sine(value): .sine(value.replacingColumnIDs(outside: allowed, fallback: fallback))
        case let .cosine(value): .cosine(value.replacingColumnIDs(outside: allowed, fallback: fallback))
        case let .add(lhs, rhs):
            .add(lhs.replacingColumnIDs(outside: allowed, fallback: fallback), rhs.replacingColumnIDs(outside: allowed, fallback: fallback))
        case let .subtract(lhs, rhs):
            .subtract(lhs.replacingColumnIDs(outside: allowed, fallback: fallback), rhs.replacingColumnIDs(outside: allowed, fallback: fallback))
        case let .multiply(lhs, rhs):
            .multiply(lhs.replacingColumnIDs(outside: allowed, fallback: fallback), rhs.replacingColumnIDs(outside: allowed, fallback: fallback))
        case let .divide(lhs, rhs):
            .divide(lhs.replacingColumnIDs(outside: allowed, fallback: fallback), rhs.replacingColumnIDs(outside: allowed, fallback: fallback))
        case let .power(lhs, rhs):
            .power(lhs.replacingColumnIDs(outside: allowed, fallback: fallback), rhs.replacingColumnIDs(outside: allowed, fallback: fallback))
        }
    }
}
