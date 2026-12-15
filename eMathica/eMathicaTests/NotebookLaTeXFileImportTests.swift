import DocumentModel
import Foundation
import Formula
import Notebook
import Testing
@testable import eMathica

struct NotebookLaTeXFileImportTests {
    @Test func mixedTeXReopensWithoutSourceAndUndoesAsOneChange() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("练习.TEX")
        #expect(NotebookLaTeXFileImport.accepts(source))
        #expect(!NotebookLaTeXFileImport.accepts(root.appendingPathComponent("练习.txt")))
        #expect(!NotebookLaTeXFileImport.pickerTypes.isEmpty)
        let bytes = Data(#"""
        \documentclass{article}
        \usepackage{amsmath}
        \begin{document}
        设 $x_i^2$，则有
        \[\frac{\sqrt{2}}{3}\]
        结束。
        \end{document}
        """#.utf8)
        try bytes.write(to: source)
        let url = root.appendingPathComponent("Notebook.emathica")
        let page = try NotebookPage(title: "Notes")
        let editor = try await NotebookWorkspaceEditingSession.create(NotebookWorkspace(title: "TeX", pages: [page]), at: url)
        let before = await editor.state()
        let transform = try NotebookCanvasTransform(x: 5, y: 7, width: 400, height: 300)
        let saved = try await NotebookLaTeXFileImport.insert(at: source, into: editor, pageID: page.id,
            transform: transform, zIndex: 0, basedOn: before.basis)
        #expect(saved.snapshot.revision.rawValue == before.snapshot.revision.rawValue + 1)
        #expect(try Data(contentsOf: source) == bytes)
        try FileManager.default.moveItem(at: source, to: root.appendingPathComponent("moved.tex"))
        let undone = try await editor.undo(basedOn: saved.basis)
        #expect(undone.snapshot.content == before.snapshot.content)
        _ = try await editor.redo(basedOn: undone.basis)
        let reopened = try await NotebookWorkspaceEditingSession.open(at: url)
        let current = await reopened.state()
        let box = try #require(current.snapshot.content.page(id: page.id)?.canvas.objects.first)
        #expect(box.transform == transform)
        guard case .text(let mixed) = box.content else { Issue.record("Expected editable text"); return }
        #expect(mixed.paragraphs.count == 5)
        #expect(mixed.paragraphs.map { $0.runs.map(\.text).joined() } == ["设 ", "", "，则有", "", "结束。"])
        #expect(mixed.paragraphs[1].formula?.content == (try Formula(latexMath: "x_i^2")).content)
        #expect(mixed.paragraphs[3].formula?.content == (try Formula(latexMath: #"\frac{\sqrt{2}}{3}"#)).content)
    }

    @Test func unsupportedFormulaLeavesNotebookUnchanged() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("unsupported.tex")
        try #"已知 $x^2$，但这里有不支持的公式 $\unknown$。"#.write(to: source, atomically: true, encoding: .utf8)
        let page = try NotebookPage(title: "Notes")
        let editor = try await NotebookWorkspaceEditingSession.create(
            NotebookWorkspace(title: "TeX", pages: [page]), at: root.appendingPathComponent("Notes.emathica"))
        let before = await editor.state()
        let transform = try NotebookCanvasTransform(x: 5, y: 7, width: 400, height: 300)
        await #expect(throws: (any Error).self) {
            try await NotebookLaTeXFileImport.insert(at: source, into: editor, pageID: page.id,
                transform: transform, zIndex: 0, basedOn: before.basis)
        }
        let after = await editor.state()
        #expect(after.basis == before.basis)
        #expect(after.snapshot.content == before.snapshot.content)
    }

    @Test func unsupportedInputsRefuseRatherThanLoseMathematics() throws {
        for invalid in [#"正文\input{data}"#, #"开头 $x"#, #"先成功 $x$ 后失败 $\unknown$"#,
                        #"\documentclass{book}\begin{document}x\end{document}"#] {
            #expect(throws: (any Error).self) { _ = try NotebookLaTeXFileImport.parse(invalid) }
        }
        let value = try NotebookLaTeXFileImport.parse(#"价格\$5。\(x^2\) $$\sqrt{2}$$"#)
        #expect(value.paragraphs.first?.runs.first?.text == "价格$5。")
        #expect(value.paragraphs.compactMap(\.formula).count == 2)
    }
}
