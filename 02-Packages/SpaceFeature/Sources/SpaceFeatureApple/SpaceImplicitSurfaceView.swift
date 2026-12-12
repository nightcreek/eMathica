import CanvasCore
import DocumentModel
import Formula
import Geometry
import Observation
import NumericalComputation
import ProductUIApple
import SpaceFeature
import SwiftUI

/// Zero-set plotter for scalar expressions `F(x, y, z) = 0` in Space's Plane-style workspace.
public struct SpaceImplicitSurfaceView: View {
    @State private var model: SpaceImplicitSurfaceModel
    @State private var standaloneMode: SpaceWorkspaceMode = .implicitSurface
    @State private var standaloneShowsObjects = true
    @State private var standaloneShowsInspector = false
    @State private var standaloneShowsComparisonView = false
    @State private var standaloneIsEditingFormula = false
    @State private var standaloneShowsKeyboard = true
    private let hostBindings: SpaceWorkspaceHostBindings?

    public init(pointStore: SpaceSpatialPointStore) {
        _model = State(initialValue: SpaceImplicitSurfaceModel(pointStore: pointStore))
        self.hostBindings = nil
    }

    init(pointStore: SpaceSpatialPointStore, hostBindings: SpaceWorkspaceHostBindings) {
        _model = State(initialValue: SpaceImplicitSurfaceModel(pointStore: pointStore))
        self.hostBindings = hostBindings
    }

    public var body: some View {
        SpaceWorkspaceShell(
            mode: .implicitSurface,
            hostMode: hostBindings?.$mode ?? $standaloneMode,
            showsObjects: hostBindings?.$showsObjects ?? $standaloneShowsObjects,
            showsInspector: hostBindings?.$showsInspector ?? $standaloneShowsInspector,
            showsComparisonView: $standaloneShowsComparisonView,
            isEditingFormula: hostBindings?.$isEditingFormula ?? $standaloneIsEditingFormula,
            showsKeyboard: hostBindings?.$showsKeyboard ?? $standaloneShowsKeyboard,
            pointStore: model.pointStore,
            isWorking: hostBindings?.isWorking ?? false,
            showsReferenceGeometry: model.showsReferenceGeometry,
            canFramePlot: !model.visibleMeshes.isEmpty,
            formulaSummary: "\(model.expressionText) = 0",
            statusText: model.cameraStatus.isEmpty ? model.status : "\(model.status) · \(model.cameraStatus)",
            isError: model.isError || !model.cameraStatus.isEmpty,
            hasUnplottedChanges: model.hasUnplottedChanges,
            components: [],
            activeComponentID: nil,
            onSelectComponent: nil,
            formula: $model.formula,
            sourceText: $model.expressionText,
            onOpen: hostBindings?.onOpen ?? {},
            onSave: hostBindings?.onSave ?? {},
            onSaveAs: hostBindings?.onSaveAs ?? {},
            onFramePlot: model.framePlot,
            onResetView: model.resetCamera,
            onToggleReferenceGeometry: { model.showsReferenceGeometry.toggle() },
            onAddSpatialPoint: hostBindings?.onAddSpatialPoint ?? {},
            onUndo: hostBindings?.onUndo ?? { try? model.pointStore.undo() },
            onRedo: hostBindings?.onRedo ?? { try? model.pointStore.redo() },
            onSubmitFormula: model.plot
        ) {
            TriangleSurfaceSceneView(
                meshes: model.visibleMeshes,
                meshColorIndices: model.meshColorIndices,
                selectedPoint: model.selectedPoint,
                spatialPoints: model.pointStore.points,
                plotBoxMathBounds: model.plotBoxMathBounds,
                pointMoveConstraint: model.pointStore.pointMoveConstraint,
                pointMoveModeEnabled: model.pointStore.pointMoveModeEnabled,
                documentRevision: model.pointStore.documentRevision,
                onSpatialPointMoveCommit: model.pointStore.commitSpatialPointMove,
                onSpatialPointMoveFailure: model.pointStore.reportSpatialPointMoveFailure,
                resetRequest: model.resetRequest,
                framePlotRequest: model.framePlotRequest,
                cameraCommand: model.cameraCommand,
                showsReferenceGeometry: model.showsReferenceGeometry,
                cameraConfiguration: model.cameraConfiguration,
                onCameraConfigurationChange: model.acceptCameraConfiguration,
                viewportPreview: nil,
                onViewportSamplingDomainChange: { _, _ in },
                onPlotBoxMathPan: model.panPlotBox,
                onPlotBoxMathZoom: model.zoomPlotBox
            )
            .accessibilityLabel("Interactive three-dimensional implicit surface plot")
        } objectsContent: {
            if model.layers.isEmpty {
                SpaceObjectRowView(
                    isVisible: true,
                    isSelected: true,
                    color: Color(red: 0.22, green: 0.76, blue: 0.55),
                    visibilityAccessibilityLabel: "隐式曲面",
                    components: [
                        SpaceObjectRowComponent(
                            id: "implicit-draft",
                            label: "F =",
                            formula: model.formula,
                            fallbackText: model.expressionText,
                            onTap: {
                                if let hostBindings {
                                    hostBindings.isEditingFormula = true
                                    hostBindings.showsKeyboard = true
                                } else {
                                    standaloneIsEditingFormula = true
                                    standaloneShowsKeyboard = true
                                }
                            }
                        )
                    ],
                    onToggleVisibility: {},
                    onInspect: {
                        if let hostBindings {
                            hostBindings.showsInspector = true
                        } else {
                            standaloneShowsInspector = true
                        }
                    }
                )
            } else {
                ForEach(model.layers) { layer in
                    let isSelected = model.selectedLayerID == layer.id
                    SpaceObjectRowView(
                        isVisible: layer.isVisible,
                        isSelected: isSelected,
                        color: Self.paletteColor(for: layer.paletteIndex),
                        visibilityAccessibilityLabel: layer.isVisible ? "隐藏 \(layer.label)" : "显示 \(layer.label)",
                        components: [
                            SpaceObjectRowComponent(
                                id: layer.id.uuidString,
                                label: "F =",
                                formula: layer.definition.formula,
                                fallbackText: layer.label,
                                onTap: {
                                    model.selectLayer(layer.id)
                                    if let hostBindings {
                                        hostBindings.isEditingFormula = true
                                        hostBindings.showsKeyboard = true
                                    } else {
                                        standaloneIsEditingFormula = true
                                        standaloneShowsKeyboard = true
                                    }
                                }
                            )
                        ],
                        onToggleVisibility: { model.toggleLayer(layer.id) },
                        onInspect: {
                            model.selectLayer(layer.id)
                            if let hostBindings {
                                hostBindings.showsInspector = true
                            } else {
                                standaloneShowsInspector = true
                            }
                        }
                    )
                }
            }

            SpaceSpatialPointsPanelSection(store: model.pointStore)
        } inspectorContent: {
            VStack(alignment: .leading, spacing: 10) {
                InspectorSection("定义域与体素网格") {
                    DomainRangeInputRow(
                        axis: "x",
                        lowerText: $model.xLowerText,
                        upperText: $model.xUpperText,
                        lowerAccessibilityLabel: "Implicit surface x minimum",
                        upperAccessibilityLabel: "Implicit surface x maximum",
                        onSubmit: model.plot
                    )
                    DomainRangeInputRow(
                        axis: "y",
                        lowerText: $model.yLowerText,
                        upperText: $model.yUpperText,
                        lowerAccessibilityLabel: "Implicit surface y minimum",
                        upperAccessibilityLabel: "Implicit surface y maximum",
                        onSubmit: model.plot
                    )
                    DomainRangeInputRow(
                        axis: "z",
                        lowerText: $model.zLowerText,
                        upperText: $model.zUpperText,
                        lowerAccessibilityLabel: "Implicit surface z minimum",
                        upperAccessibilityLabel: "Implicit surface z maximum",
                        onSubmit: model.plot
                    )
                    InspectorStepperRow(
                        label: "体素细分",
                        value: $model.subdivisions,
                        in: 8...48,
                        step: 4,
                        valueText: "\(model.subdivisions)³"
                    )
                    Button("应用并重绘", action: model.plot)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }

                Divider()

                InspectorSection("点求值") {
                    HStack(spacing: 4) {
                        TextField("x", text: $model.probeXText).textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Implicit surface probe x")
                        TextField("y", text: $model.probeYText).textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Implicit surface probe y")
                        TextField("z", text: $model.probeZText).textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Implicit surface probe z")
                            .onSubmit(model.evaluatePoint)
                        Button("求值", action: model.evaluatePoint)
                            .disabled(model.plottedDefinition == nil)
                            .controlSize(.small)
                    }
                    .font(.callout)

                    Text(model.pointStatus)
                        .font(.caption)
                        .foregroundStyle(model.pointIsError ? .red : .secondary)
                        .lineLimit(3)
                        .accessibilityLabel("Implicit surface evaluation: \(model.pointStatus)")
                }

                Divider()

                SpacePlotBoxInspectorSection(
                    mathBounds: $model.plotBoxMathBounds,
                    onResetBounds: model.resetPlotBoxBounds
                )

                Divider()

                InspectorSection("场景与视角") {
                    Toggle("显示坐标轴与网格", isOn: $model.showsReferenceGeometry)
                        .font(.callout)

                    HStack(spacing: 8) {
                        Button("居中图形", action: model.framePlot)
                            .disabled(model.visibleMeshes.isEmpty)
                        Button("重置视角", action: model.resetCamera)
                    }
                    .controlSize(.small)

                    SpaceCameraControls(canFrameSpatialPoints: !model.pointStore.points.isEmpty) { action in
                        model.adjustCamera(action)
                    }
                }
            }
        }
        .navigationTitle("Space Implicit Surface")
        .task { await model.restoreOrPlot() }
    }
    private static func paletteColor(for index: Int) -> Color {
        let colors: [Color] = [
            Color(red: 0.22, green: 0.76, blue: 0.55),
            Color(red: 0.95, green: 0.48, blue: 0.27),
            Color(red: 0.45, green: 0.62, blue: 0.98),
            Color(red: 0.88, green: 0.54, blue: 0.88),
            Color(red: 0.92, green: 0.78, blue: 0.31),
        ]
        return colors[abs(index) % colors.count]
    }
}

@MainActor
@Observable
private final class SpaceImplicitSurfaceModel {
    var expressionText = "x^2 + y^2 + z^2 - 1"
    var formula: Formula = try! SpaceImplicitSurfaceExpressionParser.parse("x^2 + y^2 + z^2 - 1").formula {
        didSet {
            if let projection = SpaceFormulaInfixDescription.make(from: formula) { expressionText = projection }
        }
    }
    var xLowerText = "-1.5"
    var xUpperText = "1.5"
    var yLowerText = "-1.5"
    var yUpperText = "1.5"
    var zLowerText = "-1.5"
    var zUpperText = "1.5"
    var subdivisions = 24
    var probeXText = "1"
    var probeYText = "0"
    var probeZText = "0"
    var showsReferenceGeometry = true
    var plotBoxMathBounds = SpacePlotBoxMathBounds(xRange: -2...2, yRange: -2...2, zRange: -2...2)
    private(set) var collection = SpaceImplicitSurfaceCollection()
    private(set) var selectedPoint: SpacePoint3D?
    private(set) var status = "Preparing implicit surface…"
    private(set) var pointStatus = "Evaluate F(x,y,z) at a finite point."
    private(set) var isError = false
    private(set) var pointIsError = false
    private(set) var isSampling = false
    private(set) var resetRequest = UUID()
    private(set) var framePlotRequest = UUID()
    private(set) var cameraCommand: SpaceCameraCommand?
    let pointStore: SpaceSpatialPointStore
    private(set) var cameraStatus = ""
    var cameraConfiguration: CanvasCameraConfiguration3D? {
        pointStore.cameraConfiguration(for: .implicitSurface)
    }
    private var requestGate = SpacePlotRequestGate()

    init(pointStore: SpaceSpatialPointStore) { self.pointStore = pointStore }

    func panPlotBox(deltaPixels: SIMD2<Double>) {
        plotBoxMathBounds.pan(deltaNormalized: SIMD3(-deltaPixels.x * 0.004, deltaPixels.y * 0.004, 0))
    }

    func zoomPlotBox(factor: Double) {
        plotBoxMathBounds.zoom(factor: factor)
    }

    func resetPlotBoxBounds() {
        plotBoxMathBounds = SpacePlotBoxMathBounds(xRange: -2...2, yRange: -2...2, zRange: -2...2)
    }

    isolated deinit {
        requestGate.cancel()
    }

    var layers: [SpaceImplicitSurfaceLayer] { collection.layers }
    var selectedLayerID: UUID? { collection.selectedLayerID }
    var mesh: SpaceImplicitSurfaceMesh? { collection.selectedLayer?.mesh }
    var plottedDefinition: SpaceImplicitSurfaceExpression? { collection.selectedLayer?.definition }
    var visibleLayerCount: Int { collection.visibleLayers.count }
    var visibleTriangleCount: Int { collection.visibleTriangleCount }
    var visibleMeshes: [any SpaceTriangleMesh] { collection.visibleLayers.map { $0.mesh as any SpaceTriangleMesh } }
    var meshColorIndices: [UUID: Int] { Dictionary(uniqueKeysWithValues: collection.visibleLayers.map { ($0.id, $0.paletteIndex) }) }

    var hasUnplottedChanges: Bool {
        guard let mesh else { return false }
        guard let current = try? SpaceImplicitSurfaceExpressionParser.parse(formula, sourceText: expressionText),
              let xLower = try? SpaceFormulaRealParser.parseFiniteConstant(xLowerText),
              let xUpper = try? SpaceFormulaRealParser.parseFiniteConstant(xUpperText),
              let yLower = try? SpaceFormulaRealParser.parseFiniteConstant(yLowerText),
              let yUpper = try? SpaceFormulaRealParser.parseFiniteConstant(yUpperText),
              let zLower = try? SpaceFormulaRealParser.parseFiniteConstant(zLowerText),
              let zUpper = try? SpaceFormulaRealParser.parseFiniteConstant(zUpperText)
        else { return true }
        guard xLower < xUpper, yLower < yUpper, zLower < zUpper,
              let domain = try? SpaceImplicitSurfaceDomain(x: xLower...xUpper, y: yLower...yUpper, z: zLower...zUpper)
        else { return true }
        return plottedDefinition?.formula.content != formula.content
            || mesh.sourceText != current.sourceText
            || mesh.domain != domain
            || mesh.gridSideLength != subdivisions + 1
    }

    func resetCamera() { resetRequest = UUID() }
    func framePlot() { framePlotRequest = UUID() }
    func adjustCamera(_ action: SpaceCameraAction) { cameraCommand = SpaceCameraCommand(identity: UUID(), action: action) }

    func acceptCameraConfiguration(_ configuration: CanvasCameraConfiguration3D) {
        do {
            try pointStore.setCameraConfiguration(configuration, for: .implicitSurface)
            cameraStatus = ""
        } catch {
            cameraStatus = "Camera state not saved: \(error)"
        }
    }

    func selectLayer(_ id: UUID) {
        guard collection.select(id), let layer = collection.selectedLayer else { return }
        formula = layer.definition.formula
        expressionText = layer.definition.sourceText
        xLowerText = String(layer.mesh.domain.x.lowerBound)
        xUpperText = String(layer.mesh.domain.x.upperBound)
        yLowerText = String(layer.mesh.domain.y.lowerBound)
        yUpperText = String(layer.mesh.domain.y.upperBound)
        zLowerText = String(layer.mesh.domain.z.lowerBound)
        zUpperText = String(layer.mesh.domain.z.upperBound)
        subdivisions = layer.mesh.gridSideLength - 1
        selectedPoint = nil
        pointStatus = "Selected \(layer.label)."
        pointIsError = false
        persistCollection()
    }

    func toggleLayer(_ id: UUID) {
        guard let layer = collection.layers.first(where: { $0.id == id }) else { return }
        let willBeVisible = !layer.isVisible
        _ = collection.setVisible(willBeVisible, for: id)
        if id == collection.selectedLayerID, !willBeVisible { selectedPoint = nil }
        persistCollection()
    }

    func setLayerPalette(_ paletteIndex: Int, id: UUID) {
        guard collection.setPaletteIndex(paletteIndex, for: id) else { return }
        persistCollection()
    }

    func paletteName(for index: Int) -> String {
        let names = SpaceImplicitSurfaceCollection.displayPaletteNames
        guard !names.isEmpty else { return "Default" }
        return names[index % names.count]
    }

    func paletteIndexSymbol(_ index: Int, for layer: SpaceImplicitSurfaceLayer) -> String {
        index == layer.paletteIndex % SpaceImplicitSurfaceCollection.displayPaletteNames.count ? "✓ " : ""
    }

    func removeLayer(_ id: UUID) {
        guard collection.remove(id) else { return }
        selectedPoint = nil
        if let selected = collection.selectedLayer { selectLayer(selected.id) }
        else { pointStatus = "Plot an implicit surface to evaluate a point." }
        persistCollection()
    }

    func removeAllLayers() {
        collection.removeAll()
        selectedPoint = nil
        pointStatus = "Plot an implicit surface to evaluate a point."
        persistCollection()
    }

    func evaluatePoint() {
        guard let definition = plottedDefinition,
              let x = try? SpaceFormulaRealParser.parseFiniteConstant(probeXText),
              let y = try? SpaceFormulaRealParser.parseFiniteConstant(probeYText),
              let z = try? SpaceFormulaRealParser.parseFiniteConstant(probeZText) else {
            selectedPoint = nil
            pointStatus = "Enter finite real x, y, and z values."
            pointIsError = true
            return
        }
        guard let mesh, mesh.domain.x.contains(x), mesh.domain.y.contains(y), mesh.domain.z.contains(z) else {
            selectedPoint = nil
            pointStatus = "The probe point is outside the plotted bounds."
            pointIsError = true
            return
        }
        switch definition.evaluate(xValue: x, yValue: y, zValue: z) {
        case .value(let value) where value.isFinite:
            selectedPoint = SpacePoint3D(x: x, y: y, z: z)
            pointStatus = String(format: "F(%.5g, %.5g, %.5g) = %.7g", x, y, z, value)
            pointIsError = false
        case .undefined(let reason):
            selectedPoint = nil
            pointStatus = "F is undefined: \(reason)."
            pointIsError = true
        case .unsupported(let reason):
            selectedPoint = nil
            pointStatus = "F cannot be evaluated: \(reason)."
            pointIsError = true
        case .numericalFailure, .budgetExceeded, .value:
            selectedPoint = nil
            pointStatus = "F could not be evaluated at this point."
            pointIsError = true
        }
    }

    func restoreOrPlot() async {
        let document = pointStore.implicitSurfaceDocument
        guard !document.layers.isEmpty else {
            plot(persist: false)
            return
        }
        let generation = requestGate.begin()
        guard let cancellation = requestGate.cancellation(for: generation) else { return }
        isSampling = true
        status = "Restoring implicit-surface previews…"
        do {
            var restored = SpaceImplicitSurfaceCollection()
            for layer in document.layers {
                guard let sourceText = SpaceFormulaInfixDescription.make(from: layer.formula) else {
                    throw SpaceSpatialPointStoreError.invalidImplicitSurfaceDocument
                }
                let definition = try SpaceImplicitSurfaceExpressionParser.parse(layer.formula, sourceText: sourceText)
                let mesh = try await Task.detached(priority: .userInitiated) {
                    try SpaceImplicitSurfaceSampler().sample(
                        definition,
                        domain: layer.domain,
                        subdivisions: layer.subdivisions,
                        identity: layer.id,
                        cancellation: cancellation
                    )
                }.value
                guard requestGate.accepts(generation) else { return }
                try restored.restore(
                    id: layer.id,
                    definition: definition,
                    mesh: mesh,
                    paletteIndex: layer.paletteIndex,
                    isVisible: layer.isVisible
                )
            }
            try restored.selectRestored(document.selectedLayerID)
            collection = restored
            if let selected = collection.selectedLayer { apply(selected) }
            let failedCoverage = collection.layers.filter { layer in
                layer.mesh.vertices.isEmpty
            }.count
            status = "Restored \(collection.layers.count) implicit surface layer\(collection.layers.count == 1 ? "" : "s")\(failedCoverage == 0 ? "" : " · \(failedCoverage) have no sampled triangles")"
            isError = false
            isSampling = false
        } catch {
            guard requestGate.accepts(generation) else { return }
            status = "Could not rebuild saved implicit-surface previews: \(error.localizedDescription)"
            isError = true
            isSampling = false
        }
    }

    private func apply(_ layer: SpaceImplicitSurfaceLayer) {
        formula = layer.definition.formula
        expressionText = layer.definition.sourceText
        xLowerText = String(layer.mesh.domain.x.lowerBound)
        xUpperText = String(layer.mesh.domain.x.upperBound)
        yLowerText = String(layer.mesh.domain.y.lowerBound)
        yUpperText = String(layer.mesh.domain.y.upperBound)
        zLowerText = String(layer.mesh.domain.z.lowerBound)
        zUpperText = String(layer.mesh.domain.z.upperBound)
        subdivisions = layer.mesh.gridSideLength - 1
        selectedPoint = nil
    }

    @discardableResult
    private func persistCollection() -> Bool {
        do {
            let layers = try collection.layers.map { layer in
                try SpaceImplicitSurfaceLayerDefinition(
                    id: layer.id,
                    formula: layer.definition.formula,
                    domain: layer.mesh.domain,
                    subdivisions: layer.mesh.gridSideLength - 1,
                    paletteIndex: layer.paletteIndex,
                    isVisible: layer.isVisible
                )
            }
            let document = try SpaceImplicitSurfaceDocument(
                layers: layers,
                selectedLayerID: collection.selectedLayerID
            )
            try pointStore.replaceImplicitSurfaceDocument(document)
            return true
        } catch {
            status = "Could not commit implicit-surface document changes: \(error.localizedDescription)"
            isError = true
            return false
        }
    }

    func plot() { plot(persist: true) }

    private func plot(persist: Bool) {
        guard collection.layers.count < SpaceImplicitSurfaceCollection.maximumLayerCount else {
            status = "Remove a plotted surface before adding another (maximum \(SpaceImplicitSurfaceCollection.maximumLayerCount))."
            isError = true
            return
        }
        let generation = requestGate.begin()
        guard let cancellation = requestGate.cancellation(for: generation) else { return }
        let resolution = subdivisions
        let layerID = UUID()
        let definition: SpaceImplicitSurfaceExpression
        let domain: SpaceImplicitSurfaceDomain
        do {
            definition = try SpaceImplicitSurfaceExpressionParser.parse(formula, sourceText: expressionText)
            let xLower = try SpaceFormulaRealParser.parseFiniteConstant(xLowerText)
            let xUpper = try SpaceFormulaRealParser.parseFiniteConstant(xUpperText)
            let yLower = try SpaceFormulaRealParser.parseFiniteConstant(yLowerText)
            let yUpper = try SpaceFormulaRealParser.parseFiniteConstant(yUpperText)
            let zLower = try SpaceFormulaRealParser.parseFiniteConstant(zLowerText)
            let zUpper = try SpaceFormulaRealParser.parseFiniteConstant(zUpperText)
            guard xLower < xUpper, yLower < yUpper, zLower < zUpper else {
                throw SpaceImplicitSurfaceSamplingError.invalidDomain
            }
            domain = try SpaceImplicitSurfaceDomain(x: xLower...xUpper, y: yLower...yUpper, z: zLower...zUpper)
        } catch {
            isSampling = false
            status = String(describing: error)
            isError = true
            return
        }

        isSampling = true
        isError = false
        status = "Sampling implicit zero set…"
        Task { [weak self] in
            do {
                let candidate = try await Task.detached(priority: .userInitiated) {
                    try SpaceImplicitSurfaceSampler().sample(
                        definition, domain: domain, subdivisions: resolution, identity: layerID,
                        cancellation: cancellation
                    )
                }.value
                guard let self, requestGate.accepts(generation) else { return }
                do {
                    _ = try collection.add(definition: definition, mesh: candidate)
                } catch SpaceImplicitSurfaceCollectionError.layerLimitReached {
                    status = "Remove a plotted surface before adding another (maximum \(SpaceImplicitSurfaceCollection.maximumLayerCount))."
                    isError = true
                    isSampling = false
                    return
                }
                if persist, !persistCollection() {
                    _ = collection.remove(candidate.identity)
                    isSampling = false
                    return
                }
                selectedPoint = nil
                let coverage = SpaceSamplingStatusDescription.coverage(
                    omitted: candidate.omittedGridPoints,
                    expected: candidate.gridSideLength * candidate.gridSideLength * candidate.gridSideLength,
                    gaps: "cells touching undefined samples left open"
                )
                status = "\(candidate.gridSideLength)³ grid · \(candidate.triangleCount.formatted()) triangles · \(coverage) · \(candidate.skippedCells.formatted()) cells skipped"
                isSampling = false
            } catch {
                guard let self, requestGate.accepts(generation) else { return }
                status = String(describing: error)
                isError = true
                isSampling = false
            }
        }
    }
}
