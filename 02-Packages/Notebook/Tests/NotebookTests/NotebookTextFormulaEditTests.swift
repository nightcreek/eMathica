import DocumentModel
import DocumentRuntime
import Formula
import Foundation
import Notebook
import Testing

struct NotebookTextFormulaEditTests {
    @Test func editsOnlyNamedFormulaAndPreservesOrderedParagraphsThroughReopenAndUndo() async throws {
        let (page, object, text, formula, edit) = try fixture()
        let workspace = try NotebookWorkspace(title: "Mixed", pages: [page])
        var history = DocumentHistory(content: workspace)
        let initial = history.current
        let result = try page.replacingCanvasTextFormula(objectID: object.id, paragraphIndex: 1,
                                                         expectedBasis: formula.basis, with: edit)
        let changed = try #require(result.page.canvas.object(id: object.id))
        #expect(changed.transform == object.transform)
        #expect(changed.groupID == object.groupID)
        #expect(changed.zIndex == object.zIndex)
        #expect(result.editResult.caret == edit.caret)

        let expected = try text.replacingParagraph(at: 1, with: .init(formula: edit.formula))
        #expect(changed.content == .text(expected))
        let committed = try history.commit(workspace.replacingPage(result.page), basedOn: initial.revision)
        let bytes = try NotebookWorkspaceArchive.encode(committed)
        let restored = try NotebookWorkspaceArchive.decodeSnapshot(bytes)
        let restoredObject = try #require(restored.content.page(id: page.id)?.canvas.object(id: object.id))
        guard case .text(let reopened) = restoredObject.content else { throw NotebookCanvasError.invalidTextContent }
        #expect(reopened.paragraphs.map(\.runs) == expected.paragraphs.map(\.runs))
        #expect(reopened.paragraphs.map(\.listKind) == expected.paragraphs.map(\.listKind))
        #expect(reopened.paragraphs.map { $0.formula?.content } == expected.paragraphs.map { $0.formula?.content })
        #expect(reopened.paragraphs[1].formula?.basis != edit.formula.basis)

        let undone = try history.undo(basedOn: committed.revision)
        #expect(undone.content == workspace)
    }

    @Test func rejectsStaleCallbackAfterParagraphMovesOrFormulaChanges() throws {
        let (page, object, text, formula, edit) = try fixture()
        let shiftedText = try text.insertingParagraph(.init(formula: Formula(content: formula.content)), at: 1)
        let shiftedPage = try page.replacingCanvasObject(object.replacingText(shiftedText))
        #expect(throws: NotebookCanvasError.staleFormulaBasis) {
            try shiftedPage.replacingCanvasTextFormula(objectID: object.id, paragraphIndex: 1,
                                                       expectedBasis: formula.basis, with: edit)
        }
        let result = try page.replacingCanvasTextFormula(objectID: object.id, paragraphIndex: 1,
                                                         expectedBasis: formula.basis, with: edit)
        #expect(throws: NotebookCanvasError.staleFormulaBasis) {
            try result.page.replacingCanvasTextFormula(objectID: object.id, paragraphIndex: 1,
                                                       expectedBasis: formula.basis, with: edit)
        }
        #expect(throws: NotebookCanvasError.invalidFormulaContent) {
            try page.replacingCanvasTextFormula(objectID: object.id, paragraphIndex: 2,
                                                expectedBasis: formula.basis, with: edit)
        }
        #expect(throws: NotebookCanvasError.textIndexOutOfBounds) {
            try page.replacingCanvasTextFormula(objectID: object.id, paragraphIndex: 8,
                                                expectedBasis: formula.basis, with: edit)
        }
        #expect(shiftedPage.canvas.object(id: object.id)?.content == .text(shiftedText))
    }

    private func fixture() throws -> (NotebookPage, NotebookCanvasObject, NotebookTextContent, Formula, FormulaEditResult) {
        let formula = try Formula(content: [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])])
        let second = try Formula(content: [.symbol("y")])
        let text = NotebookTextContent(paragraphs: [
            .init(runs: [.init(text: "Start")], listKind: .ordered), .init(formula: formula),
            .init(runs: [.init(text: "Middle")]), .init(formula: second), .init(runs: [.init(text: "End")])
        ])
        let transform = try NotebookCanvasTransform(x: 12, y: 24, width: 180, height: 64, rotationRadians: 0.25)
        let object = NotebookCanvasObject(transform: transform, zIndex: 6, groupID: UUID(), content: .text(text))
        let page = try NotebookPage(title: "Example", canvas: NotebookCanvas(objects: [object]))
        let position = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        let edit = try formula.apply(.insert([.symbol("a")], at: position))
        return (page, object, text, formula, edit)
    }
}

struct NotebookTextParagraphArchiveTests {
    @Test func legacyStyledTextWithoutFormulaKeyStillDecodes() throws {
        let bytes = Data(#"{"runs":[{"text":"以前的文字","style":{"pointSize":16,"color":{"red":0,"green":0,"blue":0,"alpha":1},"bold":true,"italic":false,"underline":false}}],"listKind":"ordered"}"#.utf8)
        let text = try JSONDecoder().decode(NotebookTextParagraph.self, from: bytes)
        #expect(text.formula == nil)
        #expect(text.listKind == .ordered)
        #expect(text.runs.first?.text == "以前的文字")
        #expect(text.runs.first?.style?.bold == true)
    }

    @Test func acceptsFormulaOnlyButRejectsAmbiguousStandaloneParagraphs() throws {
        let formula = try Formula(content: [.fraction(numerator: [.number("1")], denominator: [.number("2")])])
        let encoded = try JSONEncoder().encode(NotebookTextParagraph(formula: formula))
        let decoded = try JSONDecoder().decode(NotebookTextParagraph.self, from: encoded)
        #expect(decoded.runs.isEmpty && decoded.listKind == nil)
        #expect(decoded.formula?.content == formula.content)
        let json = try JSONSerialization.jsonObject(with: encoded)
        let row = try #require(json as? [String: Any])
        var withText = row
        withText["runs"] = [["text": "do not drop"]]
        var withList = row
        withList["listKind"] = "ordered"
        for invalid in [withText, withList] {
            let bytes = try JSONSerialization.data(withJSONObject: invalid)
            #expect(throws: DecodingError.self) {
                try JSONDecoder().decode(NotebookTextParagraph.self, from: bytes)
            }
        }
    }
}
