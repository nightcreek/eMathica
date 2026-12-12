import DocumentModel
import Foundation
import Formula

/// Notebook-local identity for one content block. It is distinct from a Document or Entity ID.
public struct NotebookBlockID: Hashable, Codable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

/// Formula author content owned by a Notebook block.
public struct FormulaBlock: Hashable, Codable, Sendable {
    public let id: NotebookBlockID
    public let formula: Formula

    public init(id: NotebookBlockID = NotebookBlockID(), formula: Formula) {
        self.id = id
        self.formula = formula
    }
}

/// This first consumer slice intentionally models only formula blocks.
public enum NotebookBlock: Hashable, Codable, Sendable {
    case formula(FormulaBlock)

    public var id: NotebookBlockID {
        switch self {
        case .formula(let block): block.id
        }
    }

    public var formula: Formula? {
        switch self {
        case .formula(let block): block.formula
        }
    }
}

public enum NotebookContentError: Error, Equatable, Sendable {
    case duplicateBlockIdentity(NotebookBlockID)
    case blockNotFound(NotebookBlockID)
    case staleFormulaBasis
    case invalidFormulaEditResult
}

/// Immutable ordered Notebook author content for the first formula-block consumer.
public struct NotebookContent: Hashable, Codable, Sendable {
    public let blocks: [NotebookBlock]

    public init(blocks: [NotebookBlock]) throws {
        var seen = Set<NotebookBlockID>()
        for block in blocks where !seen.insert(block.id).inserted {
            throw NotebookContentError.duplicateBlockIdentity(block.id)
        }
        self.blocks = blocks
    }

    public func block(id: NotebookBlockID) -> NotebookBlock? {
        blocks.first { $0.id == id }
    }

    public func formulaBlock(id: NotebookBlockID) -> FormulaBlock? {
        guard case .formula(let block)? = block(id: id) else { return nil }
        return block
    }

    /// Returns an uncommitted candidate; Document remains the committed-value and history owner.
    public func replacingFormula(
        blockID: NotebookBlockID,
        expectedBasis: FormulaBasis,
        with editResult: FormulaEditResult
    ) throws -> NotebookFormulaUpdate {
        guard let index = blocks.firstIndex(where: { $0.id == blockID }),
              case .formula(let currentBlock) = blocks[index] else {
            throw NotebookContentError.blockNotFound(blockID)
        }
        guard currentBlock.formula.basis == expectedBasis,
              editResult.mapping.sourceBasis == expectedBasis else {
            throw NotebookContentError.staleFormulaBasis
        }
        guard editResult.mapping.targetBasis == editResult.formula.basis,
              editResult.caret.basis == editResult.formula.basis,
              (try? editResult.formula.position(at: editResult.caret.address)) == editResult.caret else {
            throw NotebookContentError.invalidFormulaEditResult
        }

        var nextBlocks = blocks
        nextBlocks[index] = .formula(FormulaBlock(id: blockID, formula: editResult.formula))
        return NotebookFormulaUpdate(
            content: try NotebookContent(blocks: nextBlocks),
            editResult: editResult
        )
    }

    public func removingBlock(id: NotebookBlockID) throws -> NotebookContent {
        guard blocks.contains(where: { $0.id == id }) else {
            throw NotebookContentError.blockNotFound(id)
        }
        return try NotebookContent(blocks: blocks.filter { $0.id != id })
    }

    private enum CodingKeys: String, CodingKey { case blocks }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(blocks: values.decode([NotebookBlock].self, forKey: .blocks))
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .blocks,
                in: values,
                debugDescription: "Notebook content contains invalid or duplicate block identities."
            )
        }
    }
}

/// Candidate content plus the Formula-produced position mapping needed by the host reply.
public struct NotebookFormulaUpdate: Sendable {
    public let content: NotebookContent
    public let editResult: FormulaEditResult

    fileprivate init(content: NotebookContent, editResult: FormulaEditResult) {
        self.content = content
        self.editResult = editResult
    }
}

/// Read-only Notebook content captured from a Document revision.
public typealias NotebookSnapshot = DocumentSnapshot<NotebookContent>
