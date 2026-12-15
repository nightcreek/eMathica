import AppKit
import DocumentModel
import Foundation
import Formula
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
        let changed = #"""
        # 改过
        - *新内容*
        $$\frac{x}{2}$$
        """#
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
        #expect(rows.map(\.kind) == [.heading(1), .list, .math])
        #expect(rows.prefix(2).map { String($0.text.characters) } == ["改过", "• 新内容"])
        let formula = try Formula(latexMath: #"\frac{x}{2}"#)
        #expect(rows.last?.formula?.content == formula.content)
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

    @Test func multilineMathRendersButCodeAndUnsupportedCommandsStayLiteral() throws {
        let rows = NotebookMarkdownProjection.rows(#"""
        $5 或 $x$
        $$
        \frac{\sqrt{x}}{y^2}
        $$
        ~~~
        $$x^3$$
        ~~~
        $$
        \unknown{x}
        $$
        """#)
        #expect(rows.compactMap(\.formula).map(\.content) == [
            try Formula(latexMath: #"\frac{\sqrt{x}}{y^2}"#).content
        ])
        #expect(rows.contains { $0.kind == .code && String($0.text.characters) == "$$x^3$$" })
        #expect(rows.first.map { String($0.text.characters) } == "$5 或 $x$")
        #expect(rows.suffix(3).map { String($0.text.characters) } == ["$$", #"\unknown{x}"#, "$$"])
        let unclosed = NotebookMarkdownProjection.rows("$$\n- 字面内容")
        #expect(unclosed.map { String($0.text.characters) } == ["$$", "• 字面内容"])
    }

    @Test func headingListAndQuotePreserveMarkupAndRenderExplicitInlineMath() throws {
        let rows = NotebookMarkdownProjection.rows("""
        # \\(x^2\\) 的性质
        - *第一条*：\\(x+1\\)。
        > 推论 \\(x-1\\)。
        `\\(x+2\\)`
        """)
        #expect(rows.map(\.kind) == [.heading(1), .list, .quote, .body])
        let found = rows.flatMap(\.inlineParts).compactMap { part -> Formula? in
            if case .math(let formula, _) = part { return formula }
            return nil
        }
        let expected = try ["x^2", "x+1", "x-1"].map { try Formula(latexMath: $0).content }
        #expect(found.map(\.content) == expected)
        #expect(rows[1].inlineParts.contains { part in
            guard case .text(let text) = part else { return false }
            return text.runs.contains { $0.inlinePresentationIntent?.contains(.emphasized) == true }
        })
        #expect(rows[3].inlineParts.isEmpty)
    }

    @Test @MainActor func explicitInlineMathRendersBetweenTextAndLeavesCurrencyCodeAndLinksAlone() throws {
        let rows = NotebookMarkdownProjection.rows(#"""
        设 \(\frac{x}{2}\)；价格 $5。未支持 \(\unknown{x}\)。
        `\(x\)` 是代码
        [链接](https://example.invalid) 和 \(x\)
        """#)
        let first = try #require(rows.first)
        #expect(first.inlineParts.count == 5)
        guard case .text(let before) = first.inlineParts.first,
              case .math(let math, let literal) = first.inlineParts.dropFirst().first else {
            Issue.record("Expected a formula between text runs"); return
        }
        #expect(String(before.characters) == "设 ")
        #expect(literal == #"\(\frac{x}{2}\)"#)
        #expect(math.content == (try Formula(latexMath: #"\frac{x}{2}"#)).content)
        #expect(first.inlineParts.contains { part in
            if case .text(let text) = part { return String(text.characters).contains("$5") }
            return false
        })
        #expect(first.inlineParts.contains { part in
            if case .text(let text) = part { return String(text.characters) == #"\(\unknown{x}\)"# }
            return false
        })
        #expect(rows.dropFirst().allSatisfy { $0.inlineParts.isEmpty })
        #expect(rows[2].text.runs.allSatisfy { $0.link == nil })
        let light = try #require(NotebookMarkdownInlineFormula.image(math, dark: false))
        let dark = try #require(NotebookMarkdownInlineFormula.image(math, dark: true))
        #expect(light.size == dark.size)
        #expect(light.tiffRepresentation != dark.tiffRepresentation)
    }

}
