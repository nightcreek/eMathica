import DocumentModel
import DocumentRuntime
import Formula
import Foundation
import MathSemantics
import Notebook
import Persistence

/// Host/test composition of two real payloads, not a mathematical DTO or Document public schema.
public struct TypedPartitions: Equatable, Sendable {
    public let notebook: NotebookContent
    public let expression: Expr

    public init(notebook: NotebookContent, expression: Expr) {
        self.notebook = notebook
        self.expression = expression
    }

    public func editingFirstFormula() throws -> Self {
        guard let block = notebook.blocks.first, let formula = block.formula else {
            throw ReopenSliceError.missingPartition("formula block")
        }
        let caret = try formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)))
        let result = try formula.apply(.insert([.number("7")], at: caret))
        let update = try notebook.replacingFormula(blockID: block.id, expectedBasis: formula.basis, with: result)
        return Self(notebook: update.content, expression: expression)
    }

    public func editingExpression() -> Self {
        Self(notebook: notebook, expression: .binary(.add, expression, .pi))
    }
}

public enum ReopenComparison {
    public static func fixture(blocks: Int, terms: Int) throws -> TypedPartitions {
        let values = try (0..<blocks).map { index in
            NotebookBlock.formula(FormulaBlock(formula: try Formula(content: [
                .symbol("x"), .operation("+"), .number("123456"),
                .fraction(numerator: [.pi], denominator: []),
                .squareRoot(radicand: [.slot(role: .radicand, content: [])]),
                .group(delimiter: .parentheses, content: [.number(String(index + 1))]),
                .superscript(base: [.symbol("x")], script: [.number("2")]),
                .subscripted(base: [.symbol("x")], script: [.number("1")]),
                .sine(argument: []), .cosine(argument: [.pi]), .incomplete, .number("1."),
                .condition(.comparison(.lessThanOrEqual, lhs: [.symbol("x")], rhs: [.number("1")])),
                .condition(.allOf([.condition(.isDefined([.fraction(numerator: [.number("1")], denominator: [])]))])),
            ])))
        }
        var level: [Expr] = try (0..<max(terms, 1)).map { index in
            .binary(.multiply, .number(try ExactNumber(numerator: Int64(index + 1), denominator: 7)),
                    index.isMultiple(of: 2) ? .sine(.pi) : .cosine(.pi))
        }
        while level.count > 1 {
            var next: [Expr] = []
            for i in stride(from: 0, to: level.count, by: 2) {
                next.append(i + 1 < level.count ? .binary(.add, level[i], level[i + 1]) : level[i])
            }
            level = next
        }
        let expression = level[0]
        try SymbolScope().validate(expression)
        return TypedPartitions(notebook: try NotebookContent(blocks: values), expression: expression)
    }

    public static func encode(_ value: TypedPartitions) throws -> [PartitionPayload] {
        [try FixtureCodecs.notebook.encode(value.notebook), try FixtureCodecs.encodeExpression(value.expression)]
    }

    public static func decode(_ payloads: [PartitionPayload]) throws -> TypedPartitions {
        guard payloads.count == 2 else { throw ReopenSliceError.unknownPartition("strict candidate B accepts exactly its two known partitions") }
        return TypedPartitions(
            notebook: try FixtureCodecs.notebook.decode(payload("notebook", in: payloads)),
            expression: try FixtureCodecs.expression.decode(payload("plane-expression", in: payloads))
        )
    }

    public static func payload(_ id: String, in payloads: [PartitionPayload]) throws -> PartitionPayload {
        guard let value = payloads.first(where: { $0.identifier == id }) else { throw ReopenSliceError.missingPartition(id) }
        return value
    }

    public static func encodedSnapshot(_ snapshot: DocumentSnapshot<TypedPartitions>) throws -> DocumentSnapshot<[PartitionPayload]> {
        DocumentSnapshot(documentID: snapshot.documentID, revision: snapshot.revision, content: try encode(snapshot.content))
    }

    public static func typedSnapshot(_ snapshot: DocumentSnapshot<[PartitionPayload]>) throws -> DocumentSnapshot<TypedPartitions> {
        DocumentSnapshot(documentID: snapshot.documentID, revision: snapshot.revision, content: try decode(snapshot.content))
    }

    /// Candidate A decodes the edited partition and replaces only that partition's bytes.
    public static func editBytes(_ snapshot: DocumentSnapshot<[PartitionPayload]>, notebook: Bool) throws -> [PartitionPayload] {
        var partitions = snapshot.content
        let id = notebook ? "notebook" : "plane-expression"
        guard let index = partitions.firstIndex(where: { $0.identifier == id }) else { throw ReopenSliceError.missingPartition(id) }
        if notebook {
            let old = try FixtureCodecs.notebook.decode(partitions[index])
            let temporary = TypedPartitions(notebook: old, expression: .pi)
            partitions[index] = try FixtureCodecs.notebook.encode(temporary.editingFirstFormula().notebook)
        } else {
            let old = try FixtureCodecs.expression.decode(partitions[index])
            partitions[index] = try FixtureCodecs.encodeExpression(.binary(.add, old, .pi))
        }
        return partitions
    }

    public static func write(_ snapshot: DocumentSnapshot<TypedPartitions>, to url: URL) throws {
        let bytes = try SnapshotArchive.encode(encodedSnapshot(snapshot))
        try Data(bytes).write(to: url)
    }

    public static func reopen(_ url: URL) throws -> DocumentHistory<TypedPartitions> {
        let encoded = try SnapshotArchive.decode(Array(Data(contentsOf: url)))
        return DocumentHistory(restoring: try typedSnapshot(encoded))
    }

    public static func sameAuthorContent(_ lhs: NotebookContent, _ rhs: NotebookContent) -> Bool {
        guard lhs.blocks.count == rhs.blocks.count else { return false }
        return zip(lhs.blocks, rhs.blocks).allSatisfy { a, b in a.id == b.id && a.formula?.content == b.formula?.content }
    }
}

/// Candidate C, added after strict B's unknown-installation failure was reproduced.
/// Known values stay typed; unknown bytes remain opaque. No inactive/lazy cache exists.
public struct HybridPartitions: Equatable, Sendable {
    public let known: TypedPartitions
    public let opaque: [PartitionPayload]

    public init(decoding payloads: [PartitionPayload]) throws {
        let recognized = try [ReopenComparison.payload("notebook", in: payloads), ReopenComparison.payload("plane-expression", in: payloads)]
        known = try ReopenComparison.decode(recognized)
        opaque = payloads.filter { $0.identifier != "notebook" && $0.identifier != "plane-expression" }
    }

    private init(known: TypedPartitions, opaque: [PartitionPayload]) {
        self.known = known
        self.opaque = opaque
    }

    public func encoded() throws -> [PartitionPayload] { try ReopenComparison.encode(known) + opaque }

    public func editingFirstFormula() throws -> Self {
        guard opaque.isEmpty else { throw ReopenSliceError.unknownPartition("impactUnknown: editing is blocked") }
        return Self(known: try known.editingFirstFormula(), opaque: opaque)
    }

    public func editingExpression() throws -> Self {
        guard opaque.isEmpty else { throw ReopenSliceError.unknownPartition("impactUnknown: editing is blocked") }
        return Self(known: known.editingExpression(), opaque: opaque)
    }
}
