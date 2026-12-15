import CoreGraphics
import DocumentModel
import Foundation
import Notebook
import Testing
@testable import eMathica

struct NotebookCanvasInkTests {
    @Test func crossingEraserRemovesInkWithoutChangingTextAndLassoSelectsInkOnly() throws {
        let from = CGPoint(x: 20, y: 20)
        let to = CGPoint(x: 100, y: 100)
        let stroke = try NotebookCanvasInk.newObject(points: [from, to], zIndex: 1)
        let text = try NotebookPreviewPlacement.textBox("Keep this", frame: CGRect(x: 15, y: 15, width: 110, height: 110))
        let page = try NotebookPage(title: "Ink").insertingCanvasObject(text).insertingCanvasObject(stroke)
        guard case .handwriting(let ink) = stroke.content, let saved = ink.strokes.first else {
            Issue.record("Expected native handwriting")
            return
        }
        let restored = NotebookCanvasInk.points(saved, in: stroke)
        #expect(restored.count == 2)
        for (actual, expected) in zip(restored, [from, to]) {
            #expect(abs(actual.x - expected.x) < 0.000001)
            #expect(abs(actual.y - expected.y) < 0.000001)
        }
        let polygon = [CGPoint(x: 16, y: 16), CGPoint(x: 28, y: 16),
                       CGPoint(x: 28, y: 28), CGPoint(x: 16, y: 28)]
        #expect(NotebookCanvasInk.lasso(path: polygon, objects: page.canvas.objects) == [stroke.id])
        #expect(try NotebookCanvasInk.erasing(path: [CGPoint(x: 300, y: 300)], from: page) == nil)
        let erased = try #require(try NotebookCanvasInk.erasing(
            path: [CGPoint(x: 20, y: 100), CGPoint(x: 100, y: 20)], from: page))
        #expect(erased.canvas.objects == [text])
    }

    @Test func lassoMovesInkAndTextTogetherAndUndoRestoresBoth() async throws {
        let ink = try NotebookCanvasInk.newObject(points: [.init(x: 20, y: 20), .init(x: 30, y: 30)], zIndex: 1)
        let text = try NotebookPreviewPlacement.textBox("正文", frame: CGRect(x: 60, y: 10, width: 80, height: 50))
        let other = try NotebookPreviewPlacement.textBox("不选", frame: CGRect(x: 200, y: 10, width: 80, height: 50))
        let page = try NotebookPage(title: "Lasso").insertingCanvasObject(ink)
            .insertingCanvasObject(text).insertingCanvasObject(other)
        let polygon = [CGPoint(x: 5, y: 5), CGPoint(x: 150, y: 5), CGPoint(x: 150, y: 80), CGPoint(x: 5, y: 80)]
        let ids = NotebookCanvasInk.lasso(path: polygon, objects: page.canvas.objects, visibleBlocks: [text.id, other.id])
        #expect(ids == [ink.id, text.id])
        let moved = try #require(try NotebookCanvasInk.moving(ids: ids, by: CGSize(width: 25, height: 19), on: page))
        #expect(moved.canvas.object(id: text.id)?.transform.x == 85)
        #expect(moved.canvas.object(id: ink.id)?.transform.y == ink.transform.y + 19)
        #expect(moved.canvas.object(id: text.id)?.content == text.content)
        #expect(moved.canvas.object(id: other.id) == other)
        #expect(try NotebookCanvasInk.moving(ids: ids, by: .zero, on: page) == nil)
        let workspace = try NotebookWorkspace(title: "Lasso", pages: [page])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let editor = try await NotebookWorkspaceEditingSession.create(workspace, at: folder.appendingPathComponent("Lasso.emathica"))
        let before = await editor.state()
        let after = try await editor.commit(workspace.replacingPage(moved), basedOn: before.basis)
        #expect(after.canUndo)
        let undo = try await editor.undo(basedOn: after.basis)
        #expect(undo.snapshot.content == workspace)
    }

    @Test func texturedStrokePersistsMaskAndSpacingAfterColdReopen() async throws {
        let brush = NotebookGBRBrushImport.Brush(name: "Synthetic", spacingPercent: 25, width: 2, height: 2,
                                                  alpha: Data([0, 64, 128, 255]))
        let style = try NotebookBrushStamp.style(for: brush)
        let tip = try #require(style.tip)
        #expect(tip.alpha == brush.alpha && tip.spacingPercent == 25)
        let image = try #require(NotebookBrushStamp.bitmap(tip, style: style))
        #expect(image.width == 2 && image.height == 2)
        #expect(NotebookBrushStamp.stampPoints([.zero, CGPoint(x: 3, y: 0), CGPoint(x: 7, y: 0)], step: 2)
                == [.zero, CGPoint(x: 2, y: 0), CGPoint(x: 4, y: 0), CGPoint(x: 6, y: 0)])
        let stroke = try NotebookCanvasInk.newObject(points: [CGPoint(x: 15, y: 15)], zIndex: 0, style: style)
        let page = try NotebookPage(title: "Brush").insertingCanvasObject(stroke)
        let workspace = try NotebookWorkspace(title: "Brush", pages: [page])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Brush.emathica")
        _ = try await NotebookWorkspaceEditingSession.create(workspace, at: url)
        let cold = try await NotebookWorkspaceEditingSession.open(at: url)
        let state = await cold.state()
        #expect(state.snapshot.content.page(id: page.id)?.canvas.object(id: stroke.id) == stroke)
    }

    @Test func importedSampleStrokePersistsAfterRemovingPreset() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = NotebookBrushLibrary(root: folder.appendingPathComponent("Presets"))
        var page = try NotebookPage(title: "Brush samples")
        var presetIDs: [UUID] = []
        var objects: [NotebookCanvasObject] = []
        for (i, format) in ["gbr", "vbr", "png"].enumerated() {
            let fixture = try #require(Bundle(for: NotebookInkFixtureBundleMarker.self)
                .url(forResource: "NotebookBrushSample", withExtension: format))
            let entry = try await library.importFile(at: fixture).entry
            let tip = try #require(entry.style.tip)
            #expect(tip.alpha.contains(where: { $0 > 0 }))
            presetIDs.append(entry.id)
            let object = try NotebookCanvasInk.newObject(
                points: [.init(x: 30, y: 30), .init(x: 50, y: 50)], zIndex: i, style: entry.style)
            objects.append(object)
            page = try page.insertingCanvasObject(object)
        }
        #expect(Set(presetIDs).count == 3)
        let url = folder.appendingPathComponent("Brushes.emathica")
        let workspace = try NotebookWorkspace(title: "Brush samples", pages: [page])
        _ = try await NotebookWorkspaceEditingSession.create(workspace, at: url)
        for presetID in presetIDs { _ = try await library.remove(id: presetID) }
        #expect(try await library.list().isEmpty)
        let reopened = try await NotebookWorkspaceEditingSession.open(at: url)
        let savedPage = try #require(await reopened.state().snapshot.content.page(id: page.id))
        for object in objects { #expect(savedPage.canvas.object(id: object.id) == object) }
    }

    @Test func brushAdjustmentOnlyAffectsNewStrokeAndPreservesTexturedTip() throws {
        let source = NotebookBrushTipSource(name: "Tip", spacingPercent: 35, width: 2, height: 1,
                                            alpha: Data([30, 220]))
        let base = try NotebookBrushStamp.style(for: source)
        let points = [CGPoint(x: 30, y: 30), CGPoint(x: 45, y: 44)]
        let oldStroke = try NotebookCanvasInk.newObject(points: points, zIndex: 0, style: base)
        let green = try NotebookCanvasColor(red: 0.03, green: 0.53, blue: 0.32)
        let adjusted = try NotebookBrushAdjustment.style(base, width: 24, opacity: 0.35, color: green)
        let newStroke = try NotebookCanvasInk.newObject(points: points, zIndex: 1, style: adjusted)
        guard case .handwriting(let old) = oldStroke.content,
              case .handwriting(let new) = newStroke.content else { Issue.record("Missing ink"); return }
        #expect(old.strokes.first?.style == base)
        #expect(new.strokes.first?.style.width == 24 && new.strokes.first?.style.opacity == 0.35)
        #expect(adjusted.tip == base.tip)
        #expect(new.strokes.first?.style.color == green)
        #expect(try NotebookBrushAdjustment.style(base, width: 24).color == base.color)
        #expect(newStroke.transform.width > oldStroke.transform.width)
        #expect(throws: NotebookCanvasError.invalidStyle) {
            try NotebookBrushAdjustment.style(base, width: .infinity)
        }
    }
}

private final class NotebookInkFixtureBundleMarker {}
