import Foundation
import Formula
import MathKeyboard
import SpaceFeature
@testable import SpaceFeatureApple
import Testing

@MainActor
@Test func threeDimensionalKeyboardTupleProducesCurveSamples() throws {
    let editor = try SpaceFormulaEditorModel(formula: Formula(content: []))
    editor.receiveKeyboardIntent(.insertNamedOperation(.parametricThreeDimensional))
    func select(_ index: Int) throws {
        let point = try editor.formula.position(at: FormulaAddress(
            path: [.item(0), .templateBranch(.component(index))], location: .sequenceGap(0)
        ))
        editor.send(.selectionChange(.caret(point)))
    }
    try select(0)
    editor.receiveKeyboardIntent(.insertSymbol("t"))
    try select(1)
    editor.receiveKeyboardIntent(.insertSymbol("t"))
    editor.receiveKeyboardIntent(.insertSquare)
    try select(2)
    editor.receiveKeyboardIntent(.insertNumber("3"))
    editor.receiveKeyboardIntent(.confirm)
    #expect(SpaceKeyboardParametricFormula.hasTopLevelTuple(in: editor.formula))
    let tuple = try SpaceKeyboardParametricFormula(editor.formula)
    let curve = try SpaceParametricCurveExpressionParser.parse(
        xFormula: tuple.x, yFormula: tuple.y, zFormula: tuple.z
    )
    #expect(curve.evaluate(parameterValue: 2) == .point(SpacePoint3D(x: 2, y: 4, z: 3)))
    let mesh = try SpaceParametricCurveSampler().sample(curve, parameterRange: 0...2, subdivisions: 8)
    #expect(mesh.vertices.count == 9)
    #expect(mesh.vertices.last == SpacePoint3D(x: 2, y: 4, z: 3))
}

@Test func threeDimensionalTuplePreservesSurfaceParameterScopeAndRejectsIncompleteInput() throws {
    func tuple(_ dimensions: Int, _ components: [[FormulaNode]]) throws -> Formula {
        try Formula(content: [.template(try FormulaTemplate(kind: .parametric(dimensions: dimensions),
            branches: components.enumerated().map { FormulaTemplateBranchContent(.component($0.offset), content: $0.element) }
        ))])
    }
    let source = try tuple(3, [[.symbol("u")], [.symbol("v")], [.symbol("u"), .typedOperation(.add), .symbol("v")]])
    let complete = try SpaceKeyboardParametricFormula(source)
    let surface = try SpaceParametricSurfaceExpressionParser.parse(
        xFormula: complete.x, yFormula: complete.y, zFormula: complete.z
    )
    let mesh = try SpaceParametricSurfaceSampler().sample(surface, uRange: 0...1, vRange: 0...2, subdivisions: 4)
    #expect(mesh.vertices.count == 25)
    #expect(mesh.vertices.contains(SpacePoint3D(x: 1, y: 2, z: 3)))
    #expect(throws: SpaceKeyboardParametricFormula.Error.incompleteCoordinate(2)) {
        _ = try SpaceKeyboardParametricFormula(tuple(3, [[.symbol("u")], [.symbol("v")], []]))
    }
    #expect(throws: SpaceKeyboardParametricFormula.Error.threeCoordinatesRequired) {
        _ = try SpaceKeyboardParametricFormula(tuple(2, [[.symbol("u")], [.symbol("v")]]))
    }
    #expect(throws: SpaceSurfaceExpressionError.self) {
        _ = try SpaceParametricCurveExpressionParser.parse(xFormula: complete.x, yFormula: complete.y, zFormula: complete.z)
    }
    let mixed = try Formula(content: [.number("1")] + source.content)
    #expect(throws: SpaceKeyboardParametricFormula.Error.standaloneTupleRequired) {
        _ = try SpaceKeyboardParametricFormula(mixed)
    }
}

@MainActor
@Test func keyboardPiecewiseCurveSurvivesFileReopenAndSamplesSeparateIntervals() async throws {
    let editor = try SpaceFormulaEditorModel(formula: Formula(content: []))
    editor.receiveKeyboardIntent(.insertNamedOperation(.parametricThreeDimensional))
    func select(_ component: Int, _ nested: FormulaTemplateBranch? = nil) throws {
        // Match SpaceFormulaEditorModel.select: finalize an active number before obtaining the new position.
        if editor.activeRunText != nil { editor.send(.boundary(.tap)) }
        var path: [FormulaPathComponent] = [.item(0), .templateBranch(.component(component))]
        if let nested { path += [.item(0), .templateBranch(nested)] }
        let caret = try editor.formula.position(at: FormulaAddress(path: path, location: .sequenceGap(0)))
        editor.send(.selectionChange(.caret(caret)))
    }
    try select(0)
    editor.receiveKeyboardIntent(.insertSymbol("t"))
    try select(1)
    editor.receiveKeyboardIntent(.insertNamedOperation(.cases))
    try select(1, .caseValue(0))
    editor.receiveKeyboardIntent(.insertNumber("0"))
    try select(1, .caseCondition(0))
    editor.receiveKeyboardIntent(.insertSymbol("t"))
    editor.receiveKeyboardIntent(.insertComparison(.lessThan))
    editor.receiveKeyboardIntent(.insertNumber("0"))
    try select(1, .caseValue(1))
    editor.receiveKeyboardIntent(.insertNumber("3"))
    try select(1, .caseCondition(1))
    editor.receiveKeyboardIntent(.insertSymbol("t"))
    editor.receiveKeyboardIntent(.insertComparison(.greaterThanOrEqual))
    editor.receiveKeyboardIntent(.insertNumber("1"))
    try select(2)
    editor.receiveKeyboardIntent(.insertNumber("0"))
    editor.receiveKeyboardIntent(.confirm)

    let tuple = try SpaceKeyboardParametricFormula(editor.formula)
    let range = -2.0...2.0
    let authored = try SpaceParametricCurveDocument(xFormula: tuple.x, yFormula: tuple.y, zFormula: tuple.z,
        parameterLowerFormula: SpaceFormulaRealParser.parseFormula("-2"),
        parameterUpperFormula: SpaceFormulaRealParser.parseFormula("2"), subdivisions: 16)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("space.emathica")
    let store = SpaceSpatialPointStore()
    try store.replaceParametricCurveDocument(authored)
    try await store.save(to: url)
    let reopened = SpaceSpatialPointStore()
    try await reopened.open(from: url)
    let saved = try #require(reopened.parametricCurveDocument)
    #expect(saved == authored)
    let plot = try SpaceParametricCurvePlotDefinition.parse(xFormula: saved.xFormula, yFormula: saved.yFormula,
        zFormula: saved.zFormula)
    #expect(plot.evaluate(parameterValue: -1) == .point(.init(x: -1, y: 0, z: 0)))
    #expect(plot.evaluate(parameterValue: 0) == .outsideDomain)
    #expect(plot.evaluate(parameterValue: 0.5) == .outsideDomain)
    #expect(plot.evaluate(parameterValue: 1) == .point(.init(x: 1, y: 3, z: 0)))
    let mesh = try plot.sample(parameterRange: range, subdivisions: saved.subdivisions, identity: saved.id)
    #expect(mesh.identity == authored.id)
    #expect(mesh.vertices.count == 17)
    #expect(mesh.segmentCount == 15)
    for index in stride(from: 0, to: mesh.segmentIndices.count, by: 2) {
        #expect(mesh.vertices[Int(mesh.segmentIndices[index])].y == mesh.vertices[Int(mesh.segmentIndices[index + 1])].y)
    }
}

@MainActor
@Test func rebuildingCurveEditorRestoresCommittedGraphWithoutMixingSpaceSessions() async throws {
    let notebookBlockA = SpaceWorkspaceSession()
    let notebookBlockB = SpaceWorkspaceSession()
    notebookBlockA.mode = .parametricCurve
    let tuple = try Formula(content: [.template(try FormulaTemplate(kind: .parametric(dimensions: 3),
        branches: [
            .init(.component(0), content: [.symbol("t")]),
            .init(.component(1), content: [.number("1")]),
            .init(.component(2), content: [.number("3")])
        ]))])
    let clock = ContinuousClock()
    func awaitMesh(_ editor: SpaceParametricCurveModel) async throws -> SpaceParametricCurveMesh {
        let deadline = clock.now.advanced(by: .seconds(4))
        while editor.mesh == nil && !editor.isError && clock.now < deadline {
            try await clock.sleep(for: .milliseconds(10))
        }
        return try #require(editor.mesh)
    }

    // The value mesh is independent of the editor that produced it.
    let original: SpaceParametricCurveMesh
    do {
        let firstEditor = SpaceParametricCurveModel(pointStore: notebookBlockA.pointStore)
        #expect(firstEditor.submitKeyboardTuple(tuple))
        #expect(throws: SpaceEmbeddedCaptureError.plotInProgress) {
            _ = try notebookBlockA.captureEmbeddedSnapshot()
        }
        // A sibling block is unaffected even while the first sampler is awaiting its mesh.
        _ = try notebookBlockB.captureEmbeddedSnapshot()
        original = try await awaitMesh(firstEditor)
        _ = try notebookBlockA.captureEmbeddedSnapshot()
    }

    let committed = try #require(notebookBlockA.pointStore.parametricCurveDocument)
    let reopened = SpaceParametricCurveModel(pointStore: notebookBlockA.pointStore)
    reopened.restoreOrPlot()
    let restored = try await awaitMesh(reopened)
    #expect(restored.identity == committed.id)
    #expect(restored.vertices == original.vertices)
    #expect(restored.vertices.contains { abs($0.x) < 1e-10 && $0.y == 1 && $0.z == 3 })
    #expect(notebookBlockA.mode == .parametricCurve)
    #expect(notebookBlockA.pointStore.parametricCurveDocument == committed)

    let unrelated = SpaceParametricCurveModel(pointStore: notebookBlockB.pointStore)
    unrelated.restoreOrPlot()
    #expect(unrelated.mesh == nil)
    #expect(notebookBlockB.pointStore.parametricCurveDocument == nil)
    #expect(notebookBlockB.mode == .explicitSurface)
}
