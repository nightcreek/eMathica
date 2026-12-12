import Foundation
import Formula
import Notebook
import MathSemantics
import Persistence

public enum ReopenSliceError: Error, Equatable {
    case symbolIdentityNotPersistable
    case unsupportedWireValue
    case missingPartition(String)
    case unknownPartition(String)
}

/// Validation-only codecs. The tagged JSON here is a measurement control, not a
/// proposed replacement for the eMathica LaTeX-like codec or a frozen wire schema.
public enum FixtureCodecs {
    public static let notebook = PersistenceCodec<NotebookContent>(
        identifier: "notebook", contentType: "validation.notebook", version: 0,
        encode: { value in try encodeJSON(value.blocks.map { block in
            switch block {
            case .formula(let formula):
                return BlockWire(id: formula.id.rawValue, nodes: formula.formula.content.map(NodeWire.init))
            }
        }) },
        decode: { bytes in
            let wire = try JSONDecoder().decode([BlockWire].self, from: Data(bytes))
            return try NotebookContent(blocks: wire.map { block in
                .formula(FormulaBlock(id: NotebookBlockID(rawValue: block.id), formula: try Formula(content: block.nodes.map { try $0.value() })))
            })
        }
    )

    public static let expression = PersistenceCodec<Expr>(
        identifier: "plane-expression", contentType: "validation.expr", version: 0,
        encode: { value in
            guard try value.symbols().isEmpty else { throw ReopenSliceError.symbolIdentityNotPersistable }
            // Enforce the real package's bounded structural validation before serialization.
            try SymbolScope().validate(value)
            return try encodeJSON(ExprWire(value))
        },
        decode: { bytes in
            let wire = try JSONDecoder().decode(ExprWire.self, from: Data(bytes))
            let value = try wire.value()
            try SymbolScope().validate(value)
            return value
        }
    )

    /// Separate gate before empty-scope validation, so Symbol failure is explicit.
    public static func encodeExpression(_ value: Expr) throws -> PartitionPayload {
        guard try value.symbols().isEmpty else { throw ReopenSliceError.symbolIdentityNotPersistable }
        return try expression.encode(value)
    }

    private static func encodeJSON<Value: Encodable>(_ value: Value) throws -> [UInt8] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return Array(try encoder.encode(value))
    }
}

private struct BlockWire: Codable {
    let id: UUID
    let nodes: [NodeWire]
}

private indirect enum NodeWire: Codable {
    case symbol(String), operation(String), number(String), pi, incomplete
    case sine([NodeWire]), cosine([NodeWire]), root([NodeWire])
    case fraction([NodeWire], [NodeWire])
    case group(String, [NodeWire])
    case superscript([NodeWire], [NodeWire]), subscripted([NodeWire], [NodeWire])
    case slot(String, [NodeWire])
    case comparison(String, [NodeWire], [NodeWire]), allOf([NodeWire]), isDefined([NodeWire])

    init(_ node: FormulaNode) {
        switch node {
        case .symbol(let s): self = .symbol(s)
        case .operation(let s): self = .operation(s)
        case .number(let s): self = .number(s)
        case .pi: self = .pi
        case .incomplete: self = .incomplete
        case .sine(let a): self = .sine(a.map(Self.init))
        case .cosine(let a): self = .cosine(a.map(Self.init))
        case .squareRoot(let a): self = .root(a.map(Self.init))
        case .fraction(let a, let b): self = .fraction(a.map(Self.init), b.map(Self.init))
        case .group(let delimiter, let a): self = .group(delimiter.rawValue, a.map(Self.init))
        case .superscript(let a, let b): self = .superscript(a.map(Self.init), b.map(Self.init))
        case .subscripted(let a, let b): self = .subscripted(a.map(Self.init), b.map(Self.init))
        case .slot(let role, let a): self = .slot(role.rawValue, a.map(Self.init))
        case .condition(let condition):
            switch condition {
            case .comparison(let relation, let a, let b):
                self = .comparison(Self.relationName(relation), a.map(Self.init), b.map(Self.init))
            case .allOf(let children): self = .allOf(children.map(Self.init))
            case .isDefined(let a): self = .isDefined(a.map(Self.init))
            }
        }
    }

    func value() throws -> FormulaNode {
        func nodes(_ input: [NodeWire]) throws -> [FormulaNode] { try input.map { try $0.value() } }
        switch self {
        case .symbol(let s): return .symbol(s)
        case .operation(let s): return .operation(s)
        case .number(let s): return .number(s)
        case .pi: return .pi
        case .incomplete: return .incomplete
        case .sine(let a): return .sine(argument: try nodes(a))
        case .cosine(let a): return .cosine(argument: try nodes(a))
        case .root(let a): return .squareRoot(radicand: try nodes(a))
        case .fraction(let a, let b): return .fraction(numerator: try nodes(a), denominator: try nodes(b))
        case .group(let raw, let a):
            guard let delimiter = FormulaGroupDelimiter(rawValue: raw) else { throw ReopenSliceError.unsupportedWireValue }
            return .group(delimiter: delimiter, content: try nodes(a))
        case .superscript(let a, let b): return .superscript(base: try nodes(a), script: try nodes(b))
        case .subscripted(let a, let b): return .subscripted(base: try nodes(a), script: try nodes(b))
        case .slot(let raw, let a):
            guard let role = FormulaSlotRole(rawValue: raw) else { throw ReopenSliceError.unsupportedWireValue }
            return .slot(role: role, content: try nodes(a))
        case .comparison(let relation, let a, let b):
            let op: FormulaComparisonOperator
            switch relation {
            case "eq": op = .equal
            case "ne": op = .notEqual
            case "lt": op = .lessThan
            case "le": op = .lessThanOrEqual
            case "gt": op = .greaterThan
            case "ge": op = .greaterThanOrEqual
            default: throw ReopenSliceError.unsupportedWireValue
            }
            return .condition(.comparison(op, lhs: try nodes(a), rhs: try nodes(b)))
        case .allOf(let a): return .condition(.allOf(try nodes(a)))
        case .isDefined(let a): return .condition(.isDefined(try nodes(a)))
        }
    }

    static func relationName(_ relation: FormulaComparisonOperator) -> String {
        switch relation {
        case .equal: "eq"
        case .notEqual: "ne"
        case .lessThan: "lt"
        case .lessThanOrEqual: "le"
        case .greaterThan: "gt"
        case .greaterThanOrEqual: "ge"
        }
    }
}

private indirect enum ExprWire: Codable {
    case number(Int64, Int64), pi
    case unary(String, ExprWire), binary(String, ExprWire, ExprWire)
    case sine(ExprWire), cosine(ExprWire)

    init(_ expression: Expr) throws {
        switch expression {
        case .number(let number): self = .number(number.numerator, number.denominator)
        case .pi: self = .pi
        case .symbol: throw ReopenSliceError.symbolIdentityNotPersistable
        case .sine(let a): self = .sine(try Self(a))
        case .cosine(let a): self = .cosine(try Self(a))
        case .unary(let op, let a):
            let name: String
            switch op { case .positive: name = "positive"; case .negate: name = "negate"; case .squareRoot: name = "sqrt" }
            self = .unary(name, try Self(a))
        case .binary(let op, let a, let b):
            let name: String
            switch op { case .add: name = "add"; case .subtract: name = "subtract"; case .multiply: name = "multiply"; case .divide: name = "divide"; case .power: name = "power" }
            self = .binary(name, try Self(a), try Self(b))
        }
    }

    func value() throws -> Expr {
        switch self {
        case .number(let n, let d): return .number(try ExactNumber(numerator: n, denominator: d))
        case .pi: return .pi
        case .sine(let a): return .sine(try a.value())
        case .cosine(let a): return .cosine(try a.value())
        case .unary(let name, let a):
            let op: UnaryOperation
            switch name { case "positive": op = .positive; case "negate": op = .negate; case "sqrt": op = .squareRoot; default: throw ReopenSliceError.unsupportedWireValue }
            return .unary(op, try a.value())
        case .binary(let name, let a, let b):
            let op: BinaryOperation
            switch name { case "add": op = .add; case "subtract": op = .subtract; case "multiply": op = .multiply; case "divide": op = .divide; case "power": op = .power; default: throw ReopenSliceError.unsupportedWireValue }
            return .binary(op, try a.value(), try b.value())
        }
    }
}
