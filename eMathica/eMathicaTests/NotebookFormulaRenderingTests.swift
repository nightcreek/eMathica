import DocumentModel
#if os(macOS)
import CoreGraphics
import CoreText
import Formula
import FormulaUI
import FormulaUIApple
import Foundation
import Notebook
import Testing
@testable import eMathica

@MainActor
struct NotebookFormulaRenderingTests {
    @Test func renderedNotationSurvivesReopenAndTracksStructuredEdit() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Notebook.emathica")
        let page = try NotebookPage(title: "Derivation")
        let workspace = try NotebookWorkspace(title: "Math notes", pages: [page])
        let session = try await NotebookWorkspaceEditingSession.create(workspace, at: url)
        let initial = await session.state()
        let transform = try NotebookCanvasTransform(x: 24, y: 36, width: 240, height: 96)
        let notation = try Formula(content: [
            .fraction(
                numerator: [.squareRoot(radicand: [.symbol("x")])],
                denominator: [.superscript(base: [.symbol("y")], script: [.number("2")])]
            ),
        ])
        let inserted = try await session.insertFormulaBlock(
            notation, on: page.id, transform: transform, basedOn: initial.basis
        )
        let insertedFormula = try readFormula(in: inserted.state, page: page.id, object: inserted.objectID)
        let originalPixels = try pixels(of: insertedFormula)
        let reopened = try await NotebookWorkspaceEditingSession.open(at: url)
        let restored = await reopened.state()
        let formula = try readFormula(in: restored, page: page.id, object: inserted.objectID)
        #expect(formula.content == insertedFormula.content)
        #expect(formula.basis != insertedFormula.basis)
        #expect(try pixels(of: formula) == originalPixels)

        let end = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        let plus = try formula.apply(.insert([.operation("+")], at: end))
        let addThree = try plus.formula.apply(.insert([.number("3")], at: plus.caret))
        let saved = try await reopened.commitFormulaEdits(
            [plus, addThree], objectID: inserted.objectID, on: page.id, basedOn: restored.basis
        )
        let modified = try readFormula(in: saved.state, page: page.id, object: inserted.objectID)
        let modifiedPixels = try pixels(of: modified)
        #expect(modifiedPixels != originalPixels)
        let undo = try await reopened.undo(basedOn: saved.state.basis)
        #expect(try pixels(of: readFormula(in: undo, page: page.id, object: inserted.objectID)) == originalPixels)
    }

    @Test func mathMLFileBecomesAnEditableNativeFormulaAfterReopen() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("等式.mml")
        let bytes = Data(#"<math xmlns="http://www.w3.org/1998/Math/MathML"><mfrac><mi>x</mi><mn>2</mn></mfrac></math>"#.utf8)
        try bytes.write(to: source)
        #expect(NotebookMathMLFileImport.accepts(source))
        #expect(!NotebookMathMLFileImport.accepts(folder.appendingPathComponent("settings.xml")))
        let url = folder.appendingPathComponent("Notebook.emathica")
        let page = try NotebookPage(title: "MathML")
        let editor = try await NotebookWorkspaceEditingSession.create(NotebookWorkspace(title: "Math", pages: [page]), at: url)
        let initial = await editor.state()
        let frame = try NotebookCanvasTransform(x: 10, y: 20, width: 280, height: 130)
        let invalid = folder.appendingPathComponent("invalid.mathml")
        try Data(#"<math xmlns="http://www.w3.org/1998/Math/MathML"><mfrac><mi>x</mi></mfrac></math>"#.utf8).write(to: invalid)
        await #expect(throws: NotebookMathMLFileImport.Failure.self) {
            try await NotebookMathMLFileImport.insert(at: invalid, into: editor, pageID: page.id,
                transform: frame, zIndex: 0, basedOn: initial.basis)
        }
        #expect(await editor.state().basis == initial.basis)
        let receipt = try await NotebookMathMLFileImport.insert(at: source, into: editor, pageID: page.id,
            transform: frame, zIndex: 0, basedOn: initial.basis)
        #expect(try Data(contentsOf: source) == bytes)
        try FileManager.default.moveItem(at: source, to: folder.appendingPathComponent("moved.mml"))
        let reopened = try await NotebookWorkspaceEditingSession.open(at: url)
        let state = await reopened.state()
        let imported = try readFormula(in: state, page: page.id, object: receipt.objectID)
        let expected = try Formula(content: [.fraction(numerator: [.symbol("x")], denominator: [.number("2")])])
        #expect(imported.content == expected.content)
        #expect(try pixels(of: imported) == pixels(of: expected))
        let end = try imported.position(at: FormulaAddress(location: .sequenceGap(1)))
        let edit = try imported.apply(.insert([.typedOperation(.add), .number("1")], at: end))
        let saved = try await reopened.commitFormulaEdits([edit], objectID: receipt.objectID,
            on: page.id, basedOn: state.basis)
        #expect(try readFormula(in: saved.state, page: page.id, object: receipt.objectID).content == edit.formula.content)
    }

    private func readFormula(in state: NotebookWorkspaceEditingState, page: NotebookPageID, object: UUID) throws -> Formula {
        let block = try #require(state.snapshot.content.page(id: page)?.canvas.object(id: object))
        guard case .formula(let formula) = block.content else { throw NotebookCanvasError.invalidFormulaContent }
        return formula
    }

    private func pixels(of formula: Formula) throws -> Data {
        let font = CTFontCreateWithName("TimesNewRomanPSMT" as CFString, 24, nil)
        let metrics = CoreTextFormulaLayoutMetrics(font: font, revision: 1)
        let layout = try metrics.makeLayout { provider in
            try FormulaLayoutEngine.makePlan(for: formula, metrics: provider, request: LayoutRequest(availableWidth: 480))
        }
        #expect(layout.plan.layoutBasis.formulaBasis == formula.basis)
        let bounds = CGRect(x: 0, y: 0, width: 512, height: 192)
        let context = try #require(CGContext(
            data: nil, width: 512, height: 192, bitsPerComponent: 8, bytesPerRow: 512 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.clear(bounds)
        context.translateBy(x: 16, y: 16)
        try CoreGraphicsFormulaRenderer().draw(plan: layout.plan, resources: layout.fontResources, in: context)
        let bitmap = try #require(context.makeImage()?.dataProvider?.data as Data?)
        #expect(bitmap.contains { $0 != 0 })
        return bitmap
    }
}
#endif
