import AppKit
import SceneKit
import DocumentModel
import Foundation
import Formula
import FormulaUI
import SpaceFeature
import Testing
@testable import SpaceFeatureApple

@MainActor
struct SpaceFormulaLivePreviewTests {
    @Test func typedRunCanPreviewWithoutCommittingItsNotation() throws {
        let formula = try Formula(content: [])
        let editor = try SpaceFormulaEditorModel(formula: formula)
        editor.send(.typedGrapheme("x"))
        #expect(editor.activeRunText == "x")
        #expect(editor.formula.content.isEmpty)
        let projected = try #require(editor.draftPreviewFormula())
        #expect(projected.content == [.symbol("x")])
        #expect(editor.activeRunText == "x")
        #expect(editor.formula.basis == formula.basis)
    }

    @Test func pendingDraftDrawsWithoutTouchingDocumentAndCancelsCleanly() async throws {
        let session = SpaceWorkspaceSession()
        let before = try session.captureEmbeddedSnapshot().document
        let formula = try SpaceFormulaRealParser.parseFormula("x^2+y^2")
        let controller = SpaceFormulaDraftPreviewController()
        controller.submit(formula, mode: .explicitSurface, ranges: ["-1","1","-1","1"])
        for _ in 0..<150 {
            if controller.preview != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let preview = try #require(controller.preview)
        #expect(preview.mode == .explicitSurface && !preview.indices.isEmpty)
        #expect(try session.captureEmbeddedSnapshot().document == before)

        let cube = SpaceControlledSceneView()
        cube.scene = SCNScene()
        cube.installFormulaDraftPreview(preview, bounds: .default)
        #expect(cube.scene?.rootNode.childNode(withName: "space-formula-draft-preview", recursively: false) != nil)
        controller.submit(formula, mode: .explicitSurface, ranges: [])
        controller.submit(nil, mode: .explicitSurface, ranges: [])
        cube.installFormulaDraftPreview(nil, bounds: .default)
        try await Task.sleep(for: .milliseconds(150))
        #expect(controller.preview == nil)
        #expect(cube.scene?.rootNode.childNode(withName: "space-formula-draft-preview", recursively: false) == nil)
        #expect(try session.captureEmbeddedSnapshot().document == before)
    }

    @Test func changedInputDropsPreviousMeshAndIdenticalInputDoesNotResample() async throws {
        let controller = SpaceFormulaDraftPreviewController()
        let formula = try SpaceFormulaRealParser.parseFormula("x+y")
        let ranges = ["-1", "1", "-1", "1"]
        controller.submit(formula, mode: .explicitSurface, ranges: ranges)
        for _ in 0..<150 {
            if controller.preview != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let first = try #require(controller.preview)

        let identical = try SpaceFormulaRealParser.parseFormula("x+y")
        controller.submit(identical, mode: .explicitSurface, ranges: ranges)
        #expect(controller.preview?.id == first.id)

        let changed = try SpaceFormulaRealParser.parseFormula("5")
        controller.submit(changed, mode: .explicitSurface, ranges: ranges)
        #expect(controller.preview == nil)
        for _ in 0..<150 {
            if controller.preview != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let latest = try #require(controller.preview)
        #expect(latest.id != first.id)
        #expect(latest.vertices.allSatisfy { $0.z == 5 })

        controller.submit(changed, mode: .explicitSurface, ranges: ["-2", "2", "-1", "1"])
        #expect(controller.preview == nil)
        controller.submit(nil, mode: .explicitSurface, ranges: [])
        try await Task.sleep(for: .milliseconds(150))
        #expect(controller.preview == nil)
    }

    @Test func confirmedDraftSurvivesEditorResetAndTracksOnlyItsOwnPlot() async throws {
        let controller = SpaceFormulaDraftPreviewController()
        let store = SpaceSpatialPointStore()
        let formula = try SpaceFormulaRealParser.parseFormula("x+y")
        let ranges = ["-1", "1", "-1", "1"]
        controller.submit(formula, mode: .explicitSurface, ranges: ranges)
        for _ in 0..<150 {
            if controller.preview != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let draft = try #require(controller.preview)
        let older = store.beginAuthoredPlot()
        let current = store.beginAuthoredPlot()
        #expect(store.latestAuthoredPlotID == current)
        controller.confirm(formula, mode: .explicitSurface, ranges: ranges, plotID: current)
        controller.submit(nil, mode: .explicitSurface, ranges: [])
        #expect(controller.preview?.id == draft.id)
        #expect(controller.retainedPlotID == current)
        store.finishAuthoredPlot(older)
        controller.finish(older)
        #expect(store.isAuthoredPlotPending(current))
        #expect(controller.preview?.id == draft.id)

        store.finishAuthoredPlot(current)
        #expect(!store.isAuthoredPlotPending(current))
        controller.finish(current)
        #expect(controller.preview == nil)
        #expect(controller.retainedPlotID == nil)
    }

    @Test func matchingDraftCannotBeRetainedForRejectedOrChangedSubmission() async throws {
        let controller = SpaceFormulaDraftPreviewController()
        let formula = try SpaceFormulaRealParser.parseFormula("x+y")
        let ranges = ["-1", "1", "-1", "1"]
        for id in [Optional<UUID>.none, UUID()] {
            controller.submit(formula, mode: .explicitSurface, ranges: ranges)
            for _ in 0..<150 {
                if controller.preview != nil { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            _ = try #require(controller.preview)
            controller.confirm(formula, mode: .explicitSurface,
                               ranges: id == nil ? ranges : ["-2", "2", "-1", "1"], plotID: id)
            #expect(controller.preview == nil)
            #expect(controller.retainedPlotID == nil)
        }
    }

    @Test func tuplePreviewsBeforeSwitchingMode() throws {
        let coordinates: [[FormulaNode]] = [[.symbol("t")], [.symbol("t")], [.number("0")]]
        let formula = try Formula(content: [.template(FormulaTemplate(kind: .parametric(dimensions: 3),
            branches: coordinates.enumerated().map { .init(.component($0.offset), content: $0.element) }))])
        let session = SpaceWorkspaceSession()
        let preview = try #require(try SpaceFormulaDraftPreview.sample(
            formula, mode: session.mode, ranges: [], cancellation: SpaceSamplingCancellation()))
        #expect(preview.mode == .parametricCurve)
        #expect(!preview.indices.isEmpty)
        #expect(session.mode == .explicitSurface)
    }
}
