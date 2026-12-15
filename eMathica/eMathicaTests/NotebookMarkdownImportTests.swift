import DocumentModel
import Foundation
import Notebook
import Testing
@testable import eMathica

struct NotebookMarkdownImportTests {
    @Test func sourceEditsRenderAndSurviveReopenWithoutOriginalFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appendingPathComponent("note.md")
        let original = "# 标题\r\n- **重点**\r\n"
        try Data(original.utf8).write(to: input)
        let source = try NotebookTextFileImport.read(at: input)
        #expect(source == original)
        let url = folder.appendingPathComponent("Notebook.emathica")
        let transform = try NotebookCanvasTransform(x: 2, y: 2, width: 200, height: 150)
        let box = NotebookCanvasObject(transform: transform, content: .text(try .init(markdownSource: source)))
        let page = try NotebookPage(title: "Note").insertingCanvasObject(box)
        let workspace = try NotebookWorkspace(title: "Math", pages: [page])
        let editor = try await NotebookWorkspaceEditingSession.create(workspace, at: url)
        let before = await editor.state()
        let changed = "# 改过\n- *新内容*"
        let candidate = try NotebookPreviewPlacement.editingText([box.id: changed], on: page.id, in: before.snapshot.content)
        let saved = try await editor.commit(candidate, basedOn: before.basis)
        #expect(try Data(contentsOf: input) == Data(original.utf8))
        try FileManager.default.moveItem(at: input, to: folder.appendingPathComponent("moved.md"))
        let reopened = try await NotebookWorkspaceEditingSession.open(at: url)
        let state = await reopened.state()
        let restored = try #require(state.snapshot.content.page(id: page.id)?.canvas.object(id: box.id))
        #expect(NotebookPreviewPlacement.text(in: restored) == changed)
        #expect(restored.transform == transform)
        let rows = NotebookMarkdownProjection.rows(changed)
        #expect(rows.map(\.kind) == [.heading(1), .list])
        #expect(rows.map { String($0.text.characters) } == ["改过", "• 新内容"])
        #expect(rows[1].text.runs.contains { $0.inlinePresentationIntent?.contains(.emphasized) == true })
        let undo = try await editor.undo(basedOn: saved.basis)
        #expect(NotebookPreviewPlacement.text(in: try #require(undo.snapshot.content.page(id: page.id)?.canvas.object(id: box.id))) == original)
    }

    @Test func codeStaysLiteralAndPreviewDoesNotExposeLiveLinks() throws {
        let rows = NotebookMarkdownProjection.rows("""
        [校外](https://example.invalid/) ![图片](https://example.invalid/image.png)
        ```tex
        **literal**
        ```
        """)
        #expect(rows[0].text.runs.allSatisfy { $0.link == nil })
        #expect(rows[2].kind == .code)
        #expect(String(rows[2].text.characters) == "**literal**")
        #expect(throws: NotebookCanvasError.invalidTextContent) {
            _ = try NotebookTextContent(markdownSource: String(repeating: "a", count: NotebookTextContent.maximumMarkdownBytes + 1))
        }
    }
}
