import Formula
import Foundation
import MathKeyboard
import Notebook
import Testing
@testable import PlaneFeatureApple
@testable import eMathica

@MainActor
struct PlaneFormulaToNotebookTests {
    @Test func twoConfirmedPlaneSnapshotsStayIndependentAfterNotebookReopen() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Derivation.emathica")
        let page = try NotebookPage(title: "Two inequalities")
        let workspace = try NotebookWorkspace(title: "Derivation", pages: [page])
        let notebook = try await NotebookWorkspaceEditingSession.create(workspace, at: url)
        let initial = await notebook.state()
        let plane = try PlaneWorkspaceModel()
        let plot = plane.selectedPlot

        plot.beginWorkspaceDraft()
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        plot.receiveKeyboardIntent(.insertComparison(.lessThan))
        plot.receiveKeyboardIntent(.insertNumber("1"))
        try #require(plot.commitWorkspaceDraft())
        plot.beginWorkspaceDraft()
        plot.receiveKeyboardIntent(.deleteBackward)
        plot.receiveKeyboardIntent(.insertNumber("2"))

        let copyWhileDrafting = try plane.copySelectedCommittedFormula()
        let old = try #require(copyWhileDrafting)
        #expect(old.content == [.symbol("x"), .typedOperation(.lessThan), .number("1")])
        let firstTransform = try NotebookCanvasTransform(x: 20, y: 30, width: 140, height: 48)
        let first = try await notebook.insertFormulaBlock(old, on: page.id, transform: firstTransform, basedOn: initial.basis)
        #expect(plane.hasActiveFormulaDraft)
        try #require(plot.commitWorkspaceDraft())

        let confirmedCopy = try plane.copySelectedCommittedFormula()
        let new = try #require(confirmedCopy)
        #expect(new.content == [.symbol("x"), .typedOperation(.lessThan), .number("2")])
        let secondTransform = try NotebookCanvasTransform(x: 20, y: 100, width: 140, height: 48)
        let second = try await notebook.insertFormulaBlock(new, on: page.id, transform: secondTransform, basedOn: first.state.basis)
        await plane.cancelSamplingForHostDeparture()

        let reopened = try await NotebookWorkspaceEditingSession.open(at: url)
        let restored = await reopened.state()
        let blocks = try #require(restored.snapshot.content.page(id: page.id)).canvas.objects
        #expect(blocks.map(\.id) == [first.objectID, second.objectID])
        #expect(blocks.map(\.transform) == [firstTransform, secondTransform])
        let firstBlock = try #require(blocks.first)
        let secondBlock = try #require(blocks.last)
        guard case .formula(let persistedOld) = firstBlock.content,
              case .formula(let persistedNew) = secondBlock.content else {
            throw NotebookCanvasError.invalidFormulaContent
        }
        #expect(persistedOld.content == old.content)
        #expect(persistedNew.content == new.content)
        #expect(persistedOld.basis != persistedNew.basis)
    }
}
