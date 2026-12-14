import Combine
import DocumentModel
import DocumentRuntime
import Formula
import FormulaUI
import Foundation
import MathKeyboard
import Notebook
import SpaceFeature
import Testing
@testable import SpaceFeatureApple
@testable import eMathica

@MainActor
struct NotebookSpaceKeyboardRoundTripTests {
    @Test func piecewiseKeyboardPlotSurvivesColdNotebookReopenWithoutConnectingTheGap() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Curves.emathica")
        let resourceRoot = folder.appendingPathComponent("Space")
        let resources = NotebookSpaceResourceStore(root: resourceRoot)
        let page = try NotebookPage(title: "Keyboard")
        let instance = try NotebookModuleInstance(moduleType: NotebookSpaceResourceStore.moduleType, moduleVersion: "1")
        let workspace = try NotebookWorkspace(title: "Keyboard plot", pages: [page])
            .addingModuleInstance(instance, to: page.id)

        func waitForMesh(_ model: SpaceParametricCurveModel) async throws -> SpaceParametricCurveMesh {
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(4))
            while model.mesh == nil && !model.isError && clock.now < deadline {
                try await clock.sleep(for: .milliseconds(10))
            }
            return try #require(model.mesh)
        }

        let original: SpaceParametricCurveMesh
        do {
            let notebook = try await NotebookWorkspaceEditingSession.create(workspace, at: url)
            let state = await notebook.state()
            let draft = try await NotebookSpaceEditingDraft.open(moduleID: instance.id, state: state, using: resources)
            draft.session.mode = .parametricCurve
            let graph = SpaceParametricCurveModel(pointStore: draft.session.pointStore)
            graph.parameterLowerText = "-2"
            graph.parameterUpperText = "2"
            graph.subdivisions = 16

            let keyboard = SpaceEmbeddedMathKeyboardRelay()
            let editor = try SpaceFormulaEditorModel(formula: Formula(content: []))
            let recipient = UUID()
            let subscription = keyboard.deliveries.sink { delivery in
                guard delivery.recipient == recipient, case .intent(let intent) = delivery.input else { return }
                editor.receiveKeyboardIntent(intent)
            }
            defer { subscription.cancel() }
            keyboard.attach(recipient)
            func select(_ coordinate: Int, _ nested: FormulaTemplateBranch? = nil) throws {
                if editor.activeRunText != nil { editor.send(.boundary(.tap)) }
                var path: [FormulaPathComponent] = [.item(0), .templateBranch(.component(coordinate))]
                if let nested { path += [.item(0), .templateBranch(nested)] }
                let caret = try editor.formula.position(at: FormulaAddress(path: path, location: .sequenceGap(0)))
                editor.send(.selectionChange(.caret(caret)))
            }
            keyboard.send(.insertNamedOperation(.parametricThreeDimensional))
            try select(0)
            keyboard.send(.insertSymbol("t"))
            try select(1)
            keyboard.send(.insertNamedOperation(.cases))
            try select(1, .caseValue(0))
            keyboard.send(.insertNumber("0"))
            try select(1, .caseCondition(0))
            keyboard.send(.insertSymbol("t"))
            keyboard.send(.insertComparison(.lessThan))
            keyboard.send(.insertNumber("0"))
            try select(1, .caseValue(1))
            keyboard.send(.insertNumber("3"))
            try select(1, .caseCondition(1))
            keyboard.send(.insertSymbol("t"))
            keyboard.send(.insertComparison(.greaterThanOrEqual))
            keyboard.send(.insertNumber("1"))
            try select(2)
            keyboard.send(.insertNumber("0"))
            keyboard.send(.confirm)
            #expect(graph.submitKeyboardTuple(editor.formula))
            #expect(throws: SpaceEmbeddedCaptureError.plotInProgress) {
                _ = try draft.session.captureEmbeddedSnapshot()
            }
            original = try await waitForMesh(graph)
            let saved = try await draft.save(to: notebook, using: resources)
            #expect(saved?.snapshot.revision.rawValue == 1)
            keyboard.deactivate()
        }

        // Open a fresh editor from the saved revision, then display a visibly different
        // unconfirmed curve. Leaving the module must not archive its preview as a plot.
        do {
            let notebook = try await NotebookWorkspaceEditingSession.open(at: url)
            let before = await notebook.state()
            let draft = try await NotebookSpaceEditingDraft.open(
                moduleID: instance.id, state: before, using: resources)
            let draftFormula = try Formula(content: [.template(.init(kind: .parametric(dimensions: 3),
                branches: [
                    .init(.component(0), content: [.symbol("t")]),
                    .init(.component(1), content: [.number("9")]),
                    .init(.component(2), content: [.number("0")])
                ]))])
            let display = SpaceFormulaDraftPreviewController()
            display.submit(draftFormula, mode: .parametricCurve, ranges: ["-2", "2"])
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(4))
            while display.preview == nil && clock.now < deadline {
                try await clock.sleep(for: .milliseconds(10))
            }
            let preview = try #require(display.preview)
            #expect(preview.mode == .parametricCurve)
            #expect(!preview.indices.isEmpty)
            #expect(preview.vertices.allSatisfy { $0.y == 9 })
            let beforeInstance = try #require(before.snapshot.content.moduleInstance(id: instance.id))
            let beforeReference = try NotebookSpaceResourceStore.reference(in: beforeInstance)
            #expect(beforeReference != nil)
            let noChange = try await draft.save(to: notebook, using: resources)
            #expect(noChange == nil)
            let after = await notebook.state()
            #expect(after.snapshot.revision == before.snapshot.revision)
            let afterInstance = try #require(after.snapshot.content.moduleInstance(id: instance.id))
            #expect(try NotebookSpaceResourceStore.reference(in: afterInstance) == beforeReference)
        }

        let cold = try await NotebookWorkspaceEditingSession.open(at: url)
        let coldState = await cold.state()
        let reopened = try await NotebookSpaceEditingDraft.open(
            moduleID: instance.id, state: coldState, using: NotebookSpaceResourceStore(root: resourceRoot))
        #expect(reopened.session.mode == .parametricCurve)
        let graph = SpaceParametricCurveModel(pointStore: reopened.session.pointStore)
        graph.restoreOrPlot()
        let restored = try await waitForMesh(graph)
        #expect(restored.identity == original.identity)
        #expect(restored.vertices == original.vertices)
        #expect(restored.segmentIndices == original.segmentIndices)
        #expect(restored.vertices.count == 17)
        #expect(restored.segmentCount == 15)
        let definition = try #require(graph.plottedDefinition)
        #expect(definition.evaluate(parameterValue: 0.5) == .outsideDomain)
        #expect(definition.evaluate(parameterValue: -1) == .point(.init(x: -1, y: 0, z: 0)))
        #expect(definition.evaluate(parameterValue: 1) == .point(.init(x: 1, y: 3, z: 0)))
    }
}
