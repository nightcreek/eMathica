import Formula
import Notebook
import DocumentModel
import Foundation
import Testing

@Suite("Notebook formula block content")
struct NotebookContentTests {
    @Test func formulaReplacementPreservesBlockIdentityAndMapping() throws {
        let blockID = NotebookBlockID()
        let original = try Formula(content: [.symbol("x"), .operation("+")])
        let content = try NotebookContent(blocks: [.formula(FormulaBlock(id: blockID, formula: original))])
        let survivingPosition = try original.position(at: FormulaAddress(location: .sequenceGap(0)))
        let end = try original.position(at: FormulaAddress(location: .sequenceGap(2)))
        let edit = try original.apply(.insert([.number("2")], at: end))
        let update = try content.replacingFormula(blockID: blockID, expectedBasis: original.basis, with: edit)

        #expect(update.content.formulaBlock(id: blockID)?.id == blockID)
        #expect(update.content.formulaBlock(id: blockID)?.formula == edit.formula)
        #expect(update.editResult.mapping.sourceBasis == original.basis)
        #expect(update.editResult.mapping.map(survivingPosition) != nil)
    }

    @Test func staleFormulaAndDeletedBlockAreRejected() throws {
        let blockID = NotebookBlockID()
        let original = try Formula(content: [.symbol("x")])
        let content = try NotebookContent(blocks: [.formula(FormulaBlock(id: blockID, formula: original))])
        let replaced = try Formula(content: [.symbol("y")])
        let insertionPoint = try replaced.position(at: FormulaAddress(location: .sequenceGap(1)))
        let replacementEdit = try replaced.apply(.insert([.symbol("z")], at: insertionPoint))

        #expect(throws: NotebookContentError.staleFormulaBasis) {
            try content.replacingFormula(blockID: blockID, expectedBasis: original.basis, with: replacementEdit)
        }

        let removed = try content.removingBlock(id: blockID)
        #expect(removed.blocks.isEmpty)
        #expect(throws: NotebookContentError.blockNotFound(blockID)) {
            try removed.replacingFormula(blockID: blockID, expectedBasis: original.basis, with: replacementEdit)
        }
    }

    @Test func duplicateBlockIdentityIsRejected() throws {
        let id = NotebookBlockID()
        let formula = try Formula()
        #expect(throws: NotebookContentError.duplicateBlockIdentity(id)) {
            try NotebookContent(blocks: [
                .formula(FormulaBlock(id: id, formula: formula)),
                .formula(FormulaBlock(id: id, formula: formula)),
            ])
        }
    }

    @Test func contentSnapshotArchivePreservesFormulaDocumentIdentityAndRevision() throws {
        let formula = try Formula(content: [.symbol("x"), .operation("+")])
        let content = try NotebookContent(blocks: [.formula(FormulaBlock(formula: formula))])
        let documentID = DocumentID()
        let snapshot = NotebookSnapshot(
            documentID: documentID,
            revision: DocumentRevision(rawValue: 7),
            content: content
        )

        let encoded = try NotebookContentArchive.encode(snapshot)
        let restored = try NotebookContentArchive.decodeSnapshot(encoded)

        #expect(restored.documentID == documentID)
        #expect(restored.revision == DocumentRevision(rawValue: 7))
        #expect(restored.content.blocks.map(\.id) == content.blocks.map(\.id))
        #expect(restored.content.formulaBlock(id: content.blocks[0].id)?.formula.content == formula.content)
        #expect(restored.content.formulaBlock(id: content.blocks[0].id)?.formula.basis != formula.basis)
    }

    @Test func directCodableDecodeRejectsDuplicateBlockIdentities() throws {
        let formula = try Formula(content: [.symbol("x")])
        let content = try NotebookContent(blocks: [.formula(FormulaBlock(formula: formula))])
        let encoded = try JSONEncoder().encode(content)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let blocks = try #require(object["blocks"] as? [[String: Any]])
        object["blocks"] = [blocks[0], blocks[0]]
        let duplicated = try JSONSerialization.data(withJSONObject: object)

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NotebookContent.self, from: duplicated)
        }
    }
}
