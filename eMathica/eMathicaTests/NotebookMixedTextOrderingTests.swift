import Formula
import Notebook
import Testing
@testable import eMathica

struct NotebookMixedTextOrderingTests {
    @Test func segmentEditsLeaveTheFormulaAndAdjacentTextInOrder() throws {
        let formula = try Formula(content: [.number("2")])
        let text = NotebookTextContent(paragraphs: [
            .init(runs: [.init(text: "Before")]),
            .init(formula: formula),
            .init(runs: [.init(text: "After")])
        ])
        let frame = try NotebookCanvasTransform(x: 1, y: 2, width: 300, height: 150)
        let object = NotebookCanvasObject(transform: frame, content: .text(text))
        #expect(NotebookPreviewPlacement.textSegment(0, in: object) == "Before")
        #expect(NotebookPreviewPlacement.textSegment(1, in: object) == "After")
        #expect(NotebookPreviewPlacement.textSegment(2, in: object) == nil)
        let edited = try NotebookPreviewPlacement.textApplying([0: "New\nBefore"], to: object)
        #expect(edited.paragraphs == [
            .init(runs: [.init(text: "New")]), .init(runs: [.init(text: "Before")]),
            .init(formula: formula), .init(runs: [.init(text: "After")])
        ])
        let cleared = try NotebookPreviewPlacement.textApplying([1: ""], to: object)
        #expect(cleared.paragraphs[1].formula?.basis == formula.basis)
        #expect(cleared.paragraphs[0] == text.paragraphs[0])
    }

    @Test func mixedSegmentEditHonorsObjectLock() throws {
        let formula = try Formula(content: [.number("2")])
        let frame = try NotebookCanvasTransform(x: 1, y: 2, width: 300, height: 150)
        let object = try NotebookCanvasObject(transform: frame,
            content: .text(.init(paragraphs: [.init(formula: formula)]))).settingTextEditingLocked(true)
        let page = try NotebookPage(title: "Mixed").insertingCanvasObject(object)
        let workspace = try NotebookWorkspace(title: "Mixed", pages: [page])
        #expect(throws: NotebookCanvasError.textEditingLocked) {
            try NotebookPreviewPlacement.editingTextSegments([object.id: [1: "After"]], on: page.id, in: workspace)
        }
    }
}
