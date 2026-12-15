import DocumentModel
import DocumentRuntime
import Formula
import Foundation
import Notebook
import Testing
@testable import eMathica

struct NotebookTextLockTests {
    @Test func locksNativeTextWithoutChangingPositionAndPersistsAcrossUndoAndReopen() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Lock.emathica")
        let frame = try NotebookCanvasTransform(x: 7, y: 8, width: 320, height: 190)
        let formula = try Formula(content: [.symbol("x")])
        let text = NotebookTextContent(paragraphs: [.init(runs: [.init(text: "001 原文")]), .init(formula: formula)])
        let object = NotebookCanvasObject(transform: frame, zIndex: 7, content: .text(text))
        #expect(!object.isTextEditingLocked)
        let page = try NotebookPage(title: "Office").insertingCanvasObject(object)
        let editor = try await NotebookWorkspaceEditingSession.create(NotebookWorkspace(title: "Test", pages: [page]), at: url)
        let initial = await editor.state()
        let locked = try await editor.setTextEditingLocked(true, objectID: object.id, on: page.id, basedOn: initial.basis)
        let lockedPage = try #require(locked.snapshot.content.page(id: page.id))
        let protected = try #require(lockedPage.canvas.object(id: object.id))
        #expect(protected.isTextEditingLocked)
        #expect(protected.transform == frame && protected.zIndex == 7)
        #expect(try protected.settingTextEditingLocked(false) == object)
        #expect(throws: NotebookCanvasError.textEditingLocked) {
            try NotebookPreviewPlacement.editingText([object.id: "误改"], on: page.id, in: locked.snapshot.content)
        }
        let tampered = NotebookCanvasObject(id: object.id, transform: frame,
                                           content: .text(.init(paragraphs: [.init(runs: [.init(text: "误改")])])))
        #expect(throws: NotebookCanvasError.textEditingLocked) { try lockedPage.replacingCanvasObject(tampered) }
        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        let edit = try formula.apply(.insert([.typedOperation(.add), .number("1")], at: end))
        await #expect(throws: NotebookCanvasError.textEditingLocked) {
            try await editor.commitTextFormulaEdits([edit], objectID: object.id, paragraphIndex: 1,
                on: page.id, basedOn: locked.basis)
        }
        #expect(await editor.state().basis == locked.basis)
        let undone = try await editor.undo(basedOn: locked.basis)
        #expect(undone.snapshot.content.page(id: page.id)?.canvas.object(id: object.id)?.isTextEditingLocked == false)
        let redone = try await editor.redo(basedOn: undone.basis)
        #expect(redone.snapshot.content.page(id: page.id)?.canvas.object(id: object.id)?.isTextEditingLocked == true)
        let cold = try await NotebookWorkspaceEditingSession.open(at: url)
        let snapshot = await cold.state()
        #expect(snapshot.snapshot.content.page(id: page.id)?.canvas.object(id: object.id)?.isTextEditingLocked == true)
        let unlocked = try await cold.setTextEditingLocked(false, objectID: object.id, on: page.id, basedOn: snapshot.basis)
        let edited = try NotebookPreviewPlacement.editingText([object.id: "可编辑"], on: page.id, in: unlocked.snapshot.content)
        let saved = try await cold.commit(edited, basedOn: unlocked.basis)
        let final = try #require(saved.snapshot.content.page(id: page.id)?.canvas.object(id: object.id))
        #expect(NotebookPreviewPlacement.text(in: final) == "可编辑")
        #expect(final.transform == frame && final.zIndex == 7)
        guard case .text(let finalText) = final.content else { Issue.record("Expected text"); return }
        #expect(finalText.paragraphs.compactMap(\.formula).map(\.content) == [formula.content])
    }

    @Test func legacyTextDefaultsToEditableAndMarkdownSourceRemainsIntact() throws {
        let legacy = try JSONDecoder().decode(NotebookTextContent.self, from: Data(#"{"paragraphs":[]}"#.utf8))
        #expect(!legacy.isEditingLocked)
        let source = "# 题目\n**正文**"
        let frame = try NotebookCanvasTransform(x: 0, y: 0, width: 320, height: 190)
        let object = NotebookCanvasObject(transform: frame, content: .text(try .init(markdownSource: source)))
        let locked = try object.settingTextEditingLocked(true)
        let restored = try JSONDecoder().decode(NotebookCanvasObject.self, from: JSONEncoder().encode(locked))
        #expect(restored.isTextEditingLocked)
        #expect(NotebookPreviewPlacement.text(in: restored) == source)
        #expect(restored.moving(to: frame).isTextEditingLocked)
        #expect(try restored.settingTextEditingLocked(false) == object)
    }
}
