import AppKit
import CanvasApple
import CanvasCore
import DocumentModel
import Formula
import Geometry
import Observation
import NumericalComputation
import ProductUIApple
import os
import SceneKit
import SpaceFeature
import SwiftUI

/// Authoring view for a surface parameterized by `(u, v)` in Space's Plane-style workspace.
public struct SpaceParametricSurfaceView: View {
    @State private var model: SpaceParametricSurfaceModel
    @State private var standaloneMode: SpaceWorkspaceMode = .parametricSurface
    @State private var standaloneShowsObjects = true
    @State private var standaloneShowsInspector = false
    @State private var standaloneShowsComparisonView = false
    @State private var standaloneIsEditingFormula = false
    @State private var standaloneShowsKeyboard = true
    private let hostBindings: SpaceWorkspaceHostBindings?

    public init(pointStore: SpaceSpatialPointStore? = nil) {
        _model = State(initialValue: SpaceParametricSurfaceModel(pointStore: pointStore ?? SpaceSpatialPointStore()))
        self.hostBindings = nil
    }

    init(pointStore: SpaceSpatialPointStore, hostBindings: SpaceWorkspaceHostBindings) {
        _model = State(initialValue: SpaceParametricSurfaceModel(pointStore: pointStore))
        self.hostBindings = hostBindings
    }

    public var body: some View {
        SpaceWorkspaceShell(
            mode: .parametricSurface,
            hostMode: hostBindings?.$mode ?? $standaloneMode,
            showsObjects: hostBindings?.$showsObjects ?? $standaloneShowsObjects,
            showsInspector: hostBindings?.$showsInspector ?? $standaloneShowsInspector,
            showsComparisonView: $standaloneShowsComparisonView,
            isEditingFormula: hostBindings?.$isEditingFormula ?? $standaloneIsEditingFormula,
            showsKeyboard: hostBindings?.$showsKeyboard ?? $standaloneShowsKeyboard,
            pointStore: model.pointStore,
            hasObjects: model.plottedDefinition != nil || !model.spatialPoints.isEmpty,
            isWorking: hostBindings?.isWorking ?? false,
            showsReferenceGeometry: model.showsReferenceGeometry,
            canFramePlot: model.mesh != nil,
            formulaSummary: "(\(model.xText), \(model.yText), \(model.zText))",
            statusText: model.cameraStatus.isEmpty ? model.status : "\(model.status) · \(model.cameraStatus)",
            isError: model.isError || !model.cameraStatus.isEmpty,
            hasUnplottedChanges: model.hasUnplottedChanges,
            components: SpaceSurfaceCoordinate.allCases.map { SpaceFormulaComponentOption(id: $0.rawValue, title: $0.title) },
            activeComponentID: model.activeCoordinate.rawValue,
            onSelectComponent: { id in
                if let coord = SpaceSurfaceCoordinate(rawValue: id) {
                    model.activeCoordinate = coord
                }
            },
            formula: $model.activeFormula,
            sourceText: $model.activeExpressionText,
            onOpen: hostBindings?.onOpen ?? {},
            onSave: hostBindings?.onSave ?? {},
            onSaveAs: hostBindings?.onSaveAs ?? {},
            onFramePlot: model.framePlot,
            onResetView: model.resetCamera,
            onToggleReferenceGeometry: { model.showsReferenceGeometry.toggle() },
            onAddSpatialPoint: hostBindings?.onAddSpatialPoint ?? {},
            onUndo: hostBindings?.onUndo ?? { try? model.pointStore.undo() },
            onRedo: hostBindings?.onRedo ?? { try? model.pointStore.redo() },
            onSubmitFormula: model.plot,
            onSubmitKeyboardTuple: model.submitKeyboardTuple,
            stageKeyboardTuple: hostBindings?.stageKeyboardTuple,
            draftRanges: [model.uLowerText, model.uUpperText, model.vLowerText, model.vUpperText],
            draftNotation: model.draftTuple
        ) {
            TriangleSurfaceSceneView(
                meshes: model.isSurfaceVisible ? (model.mesh.map { [$0 as any SpaceTriangleMesh] } ?? []) : [],
                meshColorIndices: [:],
                selectedPoint: model.isSurfaceVisible ? model.selectedPoint : nil,
                spatialPoints: model.spatialPoints,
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
                viewportPreview: model.viewportPreview,
                onViewportSamplingDomainChange: model.updateViewportSamplingDomain,
                onPlotBoxMathPan: model.panPlotBox,
                onPlotBoxMathZoom: model.zoomPlotBox
            )
            .accessibilityLabel("Interactive three-dimensional parametric surface plot")
        } objectsContent: {
            if model.plottedDefinition != nil {
                SpaceObjectRowView(
                    isVisible: model.isSurfaceVisible,
                    isSelected: true,
                    color: Color(red: 0.22, green: 0.76, blue: 0.55),
                    visibilityAccessibilityLabel: model.isSurfaceVisible ? "隐藏参数曲面" : "显示参数曲面",
                    components: SpaceSurfaceCoordinate.allCases.map { coordinate in
                        let text: String = switch coordinate {
                        case .x: model.xText
                        case .y: model.yText
                        case .z: model.zText
                        }
                        return SpaceObjectRowComponent(
                            id: coordinate.rawValue,
                            label: "\(coordinate.title) =",
                            formula: model.formula(for: coordinate),
                            fallbackText: text,
                            onTap: {
                                model.activeCoordinate = coordinate
                                if let hostBindings {
                                    hostBindings.isEditingFormula = true
                                    hostBindings.showsKeyboard = true
                                } else {
                                    standaloneIsEditingFormula = true
                                    standaloneShowsKeyboard = true
                                }
                            }
                        )
                    },
                    onToggleVisibility: { model.isSurfaceVisible.toggle() },
                    onInspect: {
                        if let hostBindings {
                            hostBindings.showsInspector = true
                        } else {
                            standaloneShowsInspector = true
                        }
                    }
                )
            }

            SpaceSpatialPointsPanelSection(store: model.pointStore)
        } inspectorContent: {
            VStack(alignment: .leading, spacing: 10) {
                InspectorSection("参数范围与网格") {
                    DomainRangeInputRow(
                        axis: "u",
                        lowerText: $model.uLowerText,
                        upperText: $model.uUpperText,
                        lowerAccessibilityLabel: "Surface u minimum",
                        upperAccessibilityLabel: "Surface u maximum",
                        onSubmit: model.plot
                    )
                    DomainRangeInputRow(
                        axis: "v",
                        lowerText: $model.vLowerText,
                        upperText: $model.vUpperText,
                        lowerAccessibilityLabel: "Surface v minimum",
                        upperAccessibilityLabel: "Surface v maximum",
                        onSubmit: model.plot
                    )
                    InspectorStepperRow(
                        label: "网格细分",
                        value: $model.subdivisions,
                        in: 20...160,
                        step: 20
                    )
                    Button("应用并重绘", action: model.plot)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }

                Divider()

                InspectorSection("点求值") {
                    HStack(spacing: 6) {
                        Text("u").foregroundStyle(.secondary)
                        TextField("u", text: $model.parameterUText)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Surface evaluation parameter u")
                            .onSubmit(model.evaluatePoint)
                        Text("v").foregroundStyle(.secondary)
                        TextField("v", text: $model.parameterVText)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Surface evaluation parameter v")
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
                        .accessibilityLabel("Surface point evaluation result: \(model.pointStatus)")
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
                            .disabled(model.mesh == nil)
                        Button("重置视角", action: model.resetCamera)
                    }
                    .controlSize(.small)

                    SpaceCameraControls(canFrameSpatialPoints: !model.spatialPoints.isEmpty) { action in
                        model.adjustCamera(action)
                    }
                }
            }
        }
        .navigationTitle("Space Parametric Surface")
        .task {
            let incoming = hostBindings?.takeKeyboardTuple(.parametricSurface)
            model.restoreOrPlot(plotExisting: incoming == nil)
            if let incoming { _ = model.submitKeyboardTuple(incoming) }
        }
    }
}

private enum SpaceSurfaceCoordinate: String, CaseIterable, Identifiable {
    case x, y, z
    var id: String { rawValue }
    var title: String { "\(rawValue)(u,v)" }
}

@MainActor
@Observable
private final class SpaceParametricSurfaceModel {
    var xText = ""
    var yText = ""
    var zText = ""
    private var xFormula: Formula
    private var yFormula: Formula
    private var zFormula: Formula
    var activeCoordinate: SpaceSurfaceCoordinate = .x
    var uLowerText = "0"
    var uUpperText = "2 * pi"
    var vLowerText = "-pi / 2"
    var vUpperText = "pi / 2"
    var subdivisions = 60
    var showsReferenceGeometry = true
    var isSurfaceVisible = true
    var plotBoxMathBounds = SpacePlotBoxMathBounds(xRange: -2...2, yRange: -2...2, zRange: -2...2)
    var parameterUText = "0"
    var parameterVText = "0"
    private(set) var mesh: SpaceParametricSurfaceMesh?
    private var viewportRequestGate = SpacePlotRequestGate()
    private var viewportSamplingTask: Task<Void, Never>?
    private var latestViewportDomain: SpaceViewportSamplingDomain?
    private(set) var viewportPreview: SpaceViewportSurfacePreview?
    private(set) var viewportPreviewFreshness = SpaceViewportPreviewFreshness()
    @ObservationIgnored private var viewportCancelledRequestCount = 0
    @ObservationIgnored private var viewportStaleResultCount = 0
    @ObservationIgnored private var didLogViewportMeasurement = false
    @ObservationIgnored private let viewportDiagnostics = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "eMathica",
        category: "SpaceViewportSampling"
    )
    private(set) var plottedDefinition: SpaceParametricSurfacePlotDefinition?
    private(set) var selectedPoint: SpacePoint3D?
    private(set) var status = "请输入 (x(u, v), y(u, v), z(u, v)) 参数方程开始绘图"
    private(set) var pointStatus = "Enter (u, v) to inspect a point on the plotted surface."
    private(set) var isError = false
    private(set) var pointIsError = false
    private(set) var isSampling = false
    private(set) var resetRequest = UUID()
    private(set) var framePlotRequest = UUID()
    private(set) var cameraCommand: SpaceCameraCommand?
    let pointStore: SpaceSpatialPointStore
    private(set) var cameraStatus = ""
    var cameraConfiguration: CanvasCameraConfiguration3D? {
        pointStore.cameraConfiguration(for: .parametricSurface)
    }
    var spatialPoints: [GeometrySpatialPoint<UUID>] { pointStore.points }

    func formula(for coordinate: SpaceSurfaceCoordinate) -> Formula {
        switch coordinate {
        case .x: xFormula
        case .y: yFormula
        case .z: zFormula
        }
    }

    func panPlotBox(deltaPixels: SIMD2<Double>) {
        plotBoxMathBounds.pan(deltaNormalized: SIMD3(-deltaPixels.x * 0.004, deltaPixels.y * 0.004, 0))
    }

    func zoomPlotBox(factor: Double) {
        plotBoxMathBounds.zoom(factor: factor)
    }

    func resetPlotBoxBounds() {
        plotBoxMathBounds = SpacePlotBoxMathBounds(xRange: -2...2, yRange: -2...2, zRange: -2...2)
    }

    init(pointStore: SpaceSpatialPointStore) {
        self.pointStore = pointStore
        xFormula = try! Formula(content: [])
        yFormula = try! Formula(content: [])
        zFormula = try! Formula(content: [])
    }

    isolated deinit {
        viewportSamplingTask?.cancel()
        requestGate.cancel()
        viewportRequestGate.cancel()
    }

    var activeExpressionText: String {
        get {
            switch activeCoordinate {
            case .x: xText
            case .y: yText
            case .z: zText
            }
        }
        set {
            switch activeCoordinate {
            case .x: xText = newValue
            case .y: yText = newValue
            case .z: zText = newValue
            }
        }
    }

    var activeFormula: Formula {
        get {
            switch activeCoordinate {
            case .x: xFormula
            case .y: yFormula
            case .z: zFormula
            }
        }
        set {
            switch activeCoordinate {
            case .x:
                xFormula = newValue
                if let projection = SpaceFormulaInfixDescription.make(from: newValue) { xText = projection }
            case .y:
                yFormula = newValue
                if let projection = SpaceFormulaInfixDescription.make(from: newValue) { yText = projection }
            case .z:
                zFormula = newValue
                if let projection = SpaceFormulaInfixDescription.make(from: newValue) { zText = projection }
            }
        }
    }
    private var requestGate = SpacePlotRequestGate()

    var hasUnplottedChanges: Bool {
        guard let mesh else { return false }
        let source = "(\(xText.trimmingCharacters(in: .whitespacesAndNewlines)), \(yText.trimmingCharacters(in: .whitespacesAndNewlines)), \(zText.trimmingCharacters(in: .whitespacesAndNewlines)))"
        guard let uLower = try? SpaceFormulaRealParser.parseFiniteConstant(uLowerText),
              let uUpper = try? SpaceFormulaRealParser.parseFiniteConstant(uUpperText),
              let vLower = try? SpaceFormulaRealParser.parseFiniteConstant(vLowerText),
              let vUpper = try? SpaceFormulaRealParser.parseFiniteConstant(vUpperText) else { return true }
        return mesh.sourceText != source
            || mesh.uRange.lowerBound != uLower
            || mesh.uRange.upperBound != uUpper
            || mesh.vRange.lowerBound != vLower
            || mesh.vRange.upperBound != vUpper
            || mesh.gridSideLength != subdivisions + 1
    }

    func resetCamera() { resetRequest = UUID() }

    func framePlot() { framePlotRequest = UUID() }

    func acceptCameraConfiguration(_ configuration: CanvasCameraConfiguration3D) {
        do {
            try pointStore.setCameraConfiguration(configuration, for: .parametricSurface)
            cameraStatus = ""
        } catch {
            cameraStatus = "Camera state not saved: \(error)"
        }
    }

    func adjustCamera(_ action: SpaceCameraAction) {
        cameraCommand = SpaceCameraCommand(identity: UUID(), action: action)
    }

    func evaluatePoint() {
        let u: Double
        let v: Double
        do {
            u = try SpaceFormulaRealParser.parseFiniteConstant(parameterUText)
            v = try SpaceFormulaRealParser.parseFiniteConstant(parameterVText)
        } catch {
            selectedPoint = nil
            pointStatus = String(describing: error)
            pointIsError = true
            return
        }
        guard let plottedDefinition, let mesh else {
            selectedPoint = nil
            pointStatus = "Plot a valid parameter surface first."
            pointIsError = true
            return
        }
        guard mesh.uRange.contains(u), mesh.vRange.contains(v) else {
            selectedPoint = nil
            pointStatus = "(u, v) is outside the plotted parameter ranges."
            pointIsError = true
            return
        }
        switch plottedDefinition.evaluate(uValue: u, vValue: v) {
        case .point(let point):
            selectedPoint = point
            pointStatus = String(format: "Approx. point at (u,v) = (%.7g, %.7g): (%.7g, %.7g, %.7g)", u, v, point.x, point.y, point.z)
            pointIsError = false
        case .outsideDomain:
            selectedPoint = nil
            pointStatus = "u is in a gap between piecewise branches."
            pointIsError = true
        case .invalidParameter:
            selectedPoint = nil
            pointStatus = "Enter finite real u and v expressions."
            pointIsError = true
        case .componentFailure(let coordinate, let result):
            selectedPoint = nil
            pointStatus = "Could not evaluate \(coordinate.rawValue)(u,v): \(pointFailureDescription(result))."
            pointIsError = true
        }
    }

    private func pointFailureDescription(_ result: RealScalarEvaluation) -> String {
        switch result {
        case .value:
            "non-finite numeric result"
        case .undefined(let reason):
            switch reason {
            case .divisionByZero: "division by zero"
            case .negativeSquareRoot: "negative square root"
            case .nonRealPower: "non-real power"
            case .nonPositiveNaturalLogarithm: "natural logarithm requires a positive value"
            case .invalidRealLogarithmBase: "logarithm base must be positive and different from one"
            case .nonPositiveLogarithmArgument: "logarithm argument must be positive"
            }
        case .unsupported(let reason):
            switch reason {
            case .missingSymbolBinding: "a required parameter value is missing"
            case .zeroToZeroPowerSemanticsUnresolved: "the value 0^0 is unresolved"
            }
        case .numericalFailure:
            "numeric evaluation failed"
        case .budgetExceeded:
            "evaluation limit reached"
        }
    }

    func restoreOrPlot(plotExisting: Bool = true) {
        guard let document = pointStore.parametricSurfaceDocument else {
            status = "请输入 (x(u, v), y(u, v), z(u, v)) 参数方程开始绘图"
            isError = false
            return
        }
        guard let x = SpaceParametricCurveNotationProjection.coordinate(document.xFormula),
              let y = SpaceParametricCurveNotationProjection.coordinate(document.yFormula),
              let z = SpaceParametricCurveNotationProjection.coordinate(document.zFormula),
              let uLower = SpaceFormulaInfixDescription.make(from: document.uLowerFormula),
              let uUpper = SpaceFormulaInfixDescription.make(from: document.uUpperFormula),
              let vLower = SpaceFormulaInfixDescription.make(from: document.vLowerFormula),
              let vUpper = SpaceFormulaInfixDescription.make(from: document.vUpperFormula) else {
            status = "Saved surface formula cannot be displayed by the current Formula editor."
            isError = true
            return
        }
        xFormula = document.xFormula
        yFormula = document.yFormula
        zFormula = document.zFormula
        xText = x
        yText = y
        zText = z
        uLowerText = uLower
        uUpperText = uUpper
        vLowerText = vLower
        vUpperText = vUpper
        subdivisions = document.subdivisions
        if plotExisting { plot(persist: false, identity: document.id) }
    }

    func draftTuple(replacing formula: Formula) -> Formula? {
        let coordinates = [
            activeCoordinate == .x ? formula : xFormula,
            activeCoordinate == .y ? formula : yFormula,
            activeCoordinate == .z ? formula : zFormula
        ]
        guard coordinates.allSatisfy({ !$0.content.isEmpty }) else { return nil }
        return try? Formula(content: [.template(FormulaTemplate(kind: .parametric(dimensions: 3),
            branches: coordinates.enumerated().map { .init(.component($0.offset), content: $0.element.content) }))])
    }

    func submitKeyboardTuple(_ input: Formula) -> Bool {
        do {
            let tuple = try SpaceKeyboardParametricFormula(input)
            _ = try SpaceParametricSurfacePlotDefinition.parse(
                xFormula: tuple.x, yFormula: tuple.y, zFormula: tuple.z
            )
            // Do not replace even one coordinate until all three are admitted.
            xFormula = tuple.x
            yFormula = tuple.y
            zFormula = tuple.z
            xText = SpaceFormulaInfixDescription.make(from: tuple.x) ?? "Formula"
            yText = SpaceFormulaInfixDescription.make(from: tuple.y) ?? "Formula"
            zText = SpaceFormulaInfixDescription.make(from: tuple.z) ?? "Formula"
            plot()
            return true
        } catch {
            status = String(describing: error)
            isError = true
            return false
        }
    }

    func plot() {
        plot(persist: true)
    }

    private func plot(persist: Bool, identity: UUID? = nil) {
        let generation = requestGate.begin()
        guard let cancellation = requestGate.cancellation(for: generation) else { return }
        let formulas = (xFormula, yFormula, zFormula)
        let displayComponents = [formulas.0, formulas.1, formulas.2].map {
            SpaceFormulaInfixDescription.make(from: $0) ?? "Formula"
        }
        let displaySource = "(\(displayComponents[0]), \(displayComponents[1]), \(displayComponents[2]))"
        let resolution = subdivisions
        let definition: SpaceParametricSurfacePlotDefinition
        do {
            definition = try SpaceParametricSurfacePlotDefinition.parse(
                xFormula: formulas.0,
                yFormula: formulas.1,
                zFormula: formulas.2,
                sourceText: displaySource
            )
        } catch {
            isSampling = false
            status = String(describing: error)
            isError = true
            return
        }
        let uLower: Double
        let uUpper: Double
        let vLower: Double
        let vUpper: Double
        do {
            uLower = try SpaceFormulaRealParser.parseFiniteConstant(uLowerText)
            uUpper = try SpaceFormulaRealParser.parseFiniteConstant(uUpperText)
            vLower = try SpaceFormulaRealParser.parseFiniteConstant(vLowerText)
            vUpper = try SpaceFormulaRealParser.parseFiniteConstant(vUpperText)
        } catch {
            isSampling = false
            status = String(describing: error)
            isError = true
            return
        }
        guard uLower < uUpper, vLower < vUpper else {
            isSampling = false
            status = "Enter finite increasing ranges for both u and v."
            isError = true
            return
        }
        let uRange = uLower...uUpper
        let vRange = vLower...vUpper
        let parameterFormulas: [Formula]
        do {
            parameterFormulas = [
                try SpaceFormulaRealParser.parseFormula(uLowerText),
                try SpaceFormulaRealParser.parseFormula(uUpperText),
                try SpaceFormulaRealParser.parseFormula(vLowerText),
                try SpaceFormulaRealParser.parseFormula(vUpperText),
            ]
        } catch {
            isSampling = false
            status = String(describing: error)
            isError = true
            return
        }
        let definitionID = identity ?? pointStore.parametricSurfaceDocument?.id ?? UUID()
        let savedDefinition: SpaceParametricSurfaceDocument?
        if persist {
            do {
                savedDefinition = try SpaceParametricSurfaceDocument(
                    id: definitionID,
                    xFormula: definition.xFormula,
                    yFormula: definition.yFormula,
                    zFormula: definition.zFormula,
                    uLowerFormula: parameterFormulas[0],
                    uUpperFormula: parameterFormulas[1],
                    vLowerFormula: parameterFormulas[2],
                    vUpperFormula: parameterFormulas[3],
                    subdivisions: resolution
                )
            } catch {
                isSampling = false
                status = String(describing: error)
                isError = true
                return
            }
        } else {
            savedDefinition = nil
        }
        isSampling = true
        isError = false
        status = "Sampling parameter surface…"
        let authorStore = pointStore
        let pending = persist ? authorStore.beginAuthoredPlot() : nil
        Task { [weak self] in
            defer { if let pending { authorStore.finishAuthoredPlot(pending) } }
            do {
                let candidate = try await Task.detached(priority: .userInitiated) {
                    try SpaceParametricSurfaceSampler().sample(
                        definition, uRange: uRange, vRange: vRange, subdivisions: resolution,
                        identity: definitionID, cancellation: cancellation
                    )
                }.value
                guard let self, requestGate.accepts(generation) else { return }
                var persistenceFailure: String?
                if let savedDefinition {
                    do {
                        try pointStore.replaceParametricSurfaceDocument(savedDefinition)
                    } catch {
                        persistenceFailure = "Surface plotted, but its definition could not be saved: \(error)"
                    }
                }
                mesh = candidate
                viewportPreview = nil
                viewportPreviewFreshness.clear()
                updateViewportPreview(for: candidate)
                plottedDefinition = definition
                selectedPoint = nil
                pointStatus = "Enter (u, v) to inspect a point on the plotted surface."
                pointIsError = false
                let scale = candidate.displayCoordinateScale < 1
                    ? " · display scale ×\(String(format: "%.2e", candidate.displayCoordinateScale))" : ""
                let coverage = SpaceSamplingStatusDescription.coverage(
                    omitted: candidate.omittedParameterSamples,
                    expected: candidate.gridSideLength * candidate.gridSideLength,
                    gaps: "cells touching undefined samples left open"
                )
                let plotStatus = "\(candidate.gridSideLength)×\(candidate.gridSideLength) grid · \(candidate.triangleCount.formatted()) triangles · \(coverage)\(scale)"
                status = persistenceFailure.map { "\(plotStatus) · \($0)" } ?? plotStatus
                isError = persistenceFailure != nil
                isSampling = false
            } catch {
                guard let self, requestGate.accepts(generation) else { return }
                status = String(describing: error)
                isError = true
                isSampling = false
            }
        }
    }

    func updateViewportSamplingDomain(
        _ domain: SpaceViewportSamplingDomain?,
        eventInstant: ContinuousClock.Instant
    ) {
        latestViewportDomain = domain
        guard let mesh else {
            cancelViewportSamplingTask()
            _ = viewportRequestGate.begin()
            viewportPreview = nil
            viewportPreviewFreshness.clear()
            return
        }
        guard let domain else {
            cancelViewportSamplingTask()
            _ = viewportRequestGate.begin()
            viewportPreview = SpaceViewportSurfacePreview(identity: UUID(), vertices: [], triangleIndices: [])
            viewportPreviewFreshness.clear()
            return
        }
        updateViewportPreview(for: mesh, domain: domain, eventInstant: eventInstant)
    }

    private func updateViewportPreview(
        for mesh: SpaceParametricSurfaceMesh,
        domain: SpaceViewportSamplingDomain? = nil,
        eventInstant: ContinuousClock.Instant = .now
    ) {
        guard let domain = domain ?? latestViewportDomain else { return }
        cancelViewportSamplingTask()
        let generation = viewportRequestGate.begin()
        guard let cancellation = viewportRequestGate.cancellation(for: generation) else { return }
        viewportPreviewFreshness.requestStarted(retainingCandidate: viewportPreview != nil)
        viewportSamplingTask = Task { [weak self] in
            // SceneKit can report several intermediate domains while a window is resizing.
            // Coalesce those updates at roughly one display frame before starting the clip.
            do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            let measured = await Task.detached(priority: .userInitiated) {
                let start = ContinuousClock.now
                let candidate = SpaceViewportSurfacePreview.make(
                    from: mesh, clippedTo: domain, cancellation: cancellation
                )
                return (candidate, eventInstant.duration(to: start), start.duration(to: ContinuousClock.now))
            }.value
            guard let self else { return }
            guard self.viewportRequestGate.accepts(generation) else {
                self.viewportStaleResultCount += 1
                self.viewportDiagnostics.debug(
                    "parametric surface viewport result discarded; stale=\(self.viewportStaleResultCount, privacy: .public), cancelled=\(self.viewportCancelledRequestCount, privacy: .public)"
                )
                return
            }
            self.viewportSamplingTask = nil
            guard let candidate = measured.0 else {
                self.viewportDiagnostics.error("parametric surface viewport clipping did not produce a finite preview")
                return
            }
            self.viewportPreview = candidate
            self.viewportPreviewFreshness.candidateAccepted()
            if self.didLogViewportMeasurement {
                self.viewportDiagnostics.debug(
                    "parametric surface viewport clip complete; event_to_start_ms=\(Self.milliseconds(measured.1), privacy: .public), clip_ms=\(Self.milliseconds(measured.2), privacy: .public), source_vertices=\(mesh.vertices.count, privacy: .public), source_triangles=\(mesh.triangleIndices.count / 3, privacy: .public), output_vertices=\(candidate.vertices.count, privacy: .public), output_triangles=\(candidate.triangleIndices.count / 3, privacy: .public), cancelled=\(self.viewportCancelledRequestCount, privacy: .public), stale=\(self.viewportStaleResultCount, privacy: .public)"
                )
            } else {
                self.didLogViewportMeasurement = true
                self.viewportDiagnostics.notice(
                    "first parametric surface viewport clip; event_to_start_ms=\(Self.milliseconds(measured.1), privacy: .public), clip_ms=\(Self.milliseconds(measured.2), privacy: .public), source_vertices=\(mesh.vertices.count, privacy: .public), source_triangles=\(mesh.triangleIndices.count / 3, privacy: .public), output_vertices=\(candidate.vertices.count, privacy: .public), output_triangles=\(candidate.triangleIndices.count / 3, privacy: .public), cancelled=\(self.viewportCancelledRequestCount, privacy: .public), stale=\(self.viewportStaleResultCount, privacy: .public)"
                )
            }
        }
    }

    private func cancelViewportSamplingTask() {
        guard viewportSamplingTask != nil else { return }
        viewportCancelledRequestCount += 1
        viewportSamplingTask?.cancel()
        viewportSamplingTask = nil
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
    }
}

struct TriangleSurfaceSceneView: NSViewRepresentable {
    @Environment(\.spaceFormulaDraftPreview) private var draftPreview
    let meshes: [any SpaceTriangleMesh]
    let meshColorIndices: [UUID: Int]
    let selectedPoint: SpacePoint3D?
    let spatialPoints: [GeometrySpatialPoint<UUID>]
    let plotBoxMathBounds: SpacePlotBoxMathBounds
    let pointMoveConstraint: SpatialPointMoveConstraint?
    let pointMoveModeEnabled: Bool
    let documentRevision: DocumentRevision
    let onSpatialPointMoveCommit: (UUID, SpatialPoint3D, SpatialPoint3DErrorRadius?, SpatialPointMoveConstraint, DocumentRevision) -> Bool
    let onSpatialPointMoveFailure: (String) -> Void
    let resetRequest: UUID
    let framePlotRequest: UUID
    let cameraCommand: SpaceCameraCommand?
    let showsReferenceGeometry: Bool
    let cameraConfiguration: CanvasCameraConfiguration3D?
    let onCameraConfigurationChange: (CanvasCameraConfiguration3D) -> Void
    let viewportPreview: SpaceViewportSurfacePreview?
    let onViewportSamplingDomainChange: (SpaceViewportSamplingDomain?, ContinuousClock.Instant) -> Void
    let onPlotBoxMathPan: (SIMD2<Double>) -> Void
    let onPlotBoxMathZoom: (Double) -> Void

    func makeCoordinator() -> TriangleSurfaceSceneCoordinator { TriangleSurfaceSceneCoordinator() }

    func makeNSView(context: Context) -> SpaceControlledSceneView {
        let view = SpaceControlledSceneView()
        view.scene = context.coordinator.scene
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.applyCalculatorBackground(CalculatorCanvasPalette.background(isDark: context.environment.colorScheme == .dark))
        view.antialiasingMode = .multisampling4X
        context.coordinator.connectCamera(to: view)
        view.onCameraConfigurationChange = onCameraConfigurationChange
        view.onViewportSamplingDomainChange = onViewportSamplingDomainChange
        view.onPlotBoxMathPan = onPlotBoxMathPan
        view.onPlotBoxMathZoom = onPlotBoxMathZoom
        context.coordinator.refreshSamplingDomain(on: view)
        context.coordinator.install(meshes, meshColorIndices: meshColorIndices,
                                    selectedPoint: selectedPoint, spatialPoints: spatialPoints,
                                    plotBoxMathBounds: plotBoxMathBounds,
                                    resetRequest: resetRequest, framePlotRequest: framePlotRequest,
                                    cameraCommand: cameraCommand,
                                    showsReferenceGeometry: showsReferenceGeometry,
                                    cameraConfiguration: cameraConfiguration,
                                    viewportPreview: viewportPreview,
                                    onCameraConfigurationChange: onCameraConfigurationChange)
        context.coordinator.refreshSamplingDomain(on: view)
        context.coordinator.connectPointMovement(
            to: view,
            constraint: pointMoveConstraint,
            enabled: pointMoveModeEnabled,
            documentRevision: documentRevision,
            onCommit: onSpatialPointMoveCommit,
            onFailure: onSpatialPointMoveFailure
        )
        view.installFormulaDraftPreview(draftPreview, bounds: plotBoxMathBounds)
        return view
    }

    func updateNSView(_ view: SpaceControlledSceneView, context: Context) {
        view.applyCalculatorBackground(CalculatorCanvasPalette.background(isDark: context.environment.colorScheme == .dark))
        view.onCameraConfigurationChange = onCameraConfigurationChange
        view.onViewportSamplingDomainChange = onViewportSamplingDomainChange
        view.onPlotBoxMathPan = onPlotBoxMathPan
        view.onPlotBoxMathZoom = onPlotBoxMathZoom
        context.coordinator.install(meshes, meshColorIndices: meshColorIndices,
                                    selectedPoint: selectedPoint, spatialPoints: spatialPoints,
                                    plotBoxMathBounds: plotBoxMathBounds,
                                    resetRequest: resetRequest, framePlotRequest: framePlotRequest,
                                    cameraCommand: cameraCommand,
                                    showsReferenceGeometry: showsReferenceGeometry,
                                    cameraConfiguration: cameraConfiguration,
                                    viewportPreview: viewportPreview,
                                    onCameraConfigurationChange: onCameraConfigurationChange)
        context.coordinator.refreshSamplingDomain(on: view)
        context.coordinator.connectPointMovement(
            to: view,
            constraint: pointMoveConstraint,
            enabled: pointMoveModeEnabled,
            documentRevision: documentRevision,
            onCommit: onSpatialPointMoveCommit,
            onFailure: onSpatialPointMoveFailure
        )
        view.installFormulaDraftPreview(draftPreview, bounds: plotBoxMathBounds)
    }
}

@MainActor
final class TriangleSurfaceSceneCoordinator {
    let scene = SCNScene()
    private var surfaceNodes: [UUID: SCNNode] = [:]
    private let selectedPointNode = SCNNode()
    private let spatialPointOverlay = SpaceSpatialPointSceneOverlay()
    private let pointDragController = SpaceSpatialPointDragController()
    private let cameraTarget = SCNNode()
    private let cameraNode = SpaceCameraNode()
    private lazy var sceneOverview = SpaceSceneOverviewController(scene: scene)
    private var sceneOverviewMeshBounds = SpaceSceneOverviewMeshBoundsCache()
    private var referenceNode: SCNNode?
    private var installedMeshes: [UUID: any SpaceTriangleMesh] = [:]
    private var installedMeshColorIndices: [UUID: Int] = [:]
    private var installedMeshRevisions: [UUID: UUID] = [:]
    private var installedViewportPreviewIdentity: UUID?
    private struct MeshExtentCacheEntry {
        let revision: UUID
        let maximumCoordinate: Double
    }
    private var installedMeshExtents: [UUID: MeshExtentCacheEntry] = [:]
    private var displayScale = 1.0
    private var installedSpatialPoints: [GeometrySpatialPoint<UUID>] = []
    private var installedResetRequest: UUID?
    private var installedFramePlotRequest: UUID?
    private var installedCameraCommand: UUID?
    private var cameraConfigurationEchoGate = SpaceCameraConfigurationEchoGate()
    private var hasInstalledResetRequest = false
    private var hasInstalledFramePlotRequest = false
    private var installedPlotBoxBounds: SpacePlotBoxMathBounds?
    private var installedShowsReferenceGeometry = true
    private let plotBoxConfiguration = SpacePlotBoxConfiguration.default
    private var onCameraConfigurationChange: ((CanvasCameraConfiguration3D) -> Void)?

    init() {
        scene.rootNode.addChildNode(selectedPointNode)
        scene.rootNode.addChildNode(spatialPointOverlay.rootNode)
        scene.rootNode.addChildNode(cameraTarget)
        let camera = SCNCamera()
        camera.fieldOfView = 50
        camera.projectionDirection = .vertical
        camera.zNear = 0.01
        camera.zFar = 10_000
        cameraNode.camera = camera
        let constraint = SCNLookAtConstraint(target: cameraTarget)
        constraint.isGimbalLockEnabled = true
        cameraNode.constraints = [constraint]
        scene.rootNode.addChildNode(cameraNode)
    }

    func connectCamera(to view: SpaceControlledSceneView) {
        view.connect(cameraNode: cameraNode, target: cameraTarget)
        sceneOverview.connect(to: view)
    }

    func refreshSamplingDomain(on view: SpaceControlledSceneView) {
        view.samplingDomainSceneAxisScale = SIMD3(repeating: displayScale)
        view.refreshViewportSamplingDomain()
    }

    func connectPointMovement(
        to view: SpaceControlledSceneView,
        constraint: SpatialPointMoveConstraint?,
        enabled: Bool,
        documentRevision: DocumentRevision,
        onCommit: @escaping (UUID, SpatialPoint3D, SpatialPoint3DErrorRadius?, SpatialPointMoveConstraint, DocumentRevision) -> Bool,
        onFailure: @escaping (String) -> Void
    ) {
        pointDragController.connect(
            to: view,
            overlay: spatialPointOverlay,
            constraint: constraint,
            enabled: enabled,
            xyScale: displayScale,
            zScale: displayScale,
            documentRevision: documentRevision,
            onCommit: onCommit,
            onFailure: onFailure
        )
    }

    func install(_ meshes: [any SpaceTriangleMesh], meshColorIndices: [UUID: Int], selectedPoint: SpacePoint3D?,
                 spatialPoints: [GeometrySpatialPoint<UUID>], plotBoxMathBounds: SpacePlotBoxMathBounds? = nil,
                 resetRequest: UUID, framePlotRequest: UUID,
                 cameraCommand: SpaceCameraCommand?, showsReferenceGeometry: Bool,
                 cameraConfiguration: CanvasCameraConfiguration3D?,
                 viewportPreview: SpaceViewportSurfacePreview?,
                 onCameraConfigurationChange: @escaping (CanvasCameraConfiguration3D) -> Void) {
        self.onCameraConfigurationChange = onCameraConfigurationChange
        let plotBoxChanged = installedPlotBoxBounds != plotBoxMathBounds || installedShowsReferenceGeometry != showsReferenceGeometry
        installedPlotBoxBounds = plotBoxMathBounds
        installedShowsReferenceGeometry = showsReferenceGeometry
        let meshByID = Dictionary(uniqueKeysWithValues: meshes.map { ($0.identity, $0) })
        let incomingIDs = Set(meshByID.keys)
        let sceneChanged = incomingIDs != Set(installedMeshes.keys)
        let meshRevisionsChanged = meshes.contains { installedMeshRevisions[$0.identity] != $0.renderRevision }
        for id in surfaceNodes.keys where !incomingIDs.contains(id) {
            surfaceNodes[id]?.removeFromParentNode()
            surfaceNodes[id] = nil
        }

        var maximumCoordinate = 0.0
        let scaleChanged: Bool
        if plotBoxMathBounds != nil {
            scaleChanged = false
            displayScale = 1.0
        } else {
            for mesh in meshes {
                let extent: Double
                if let cached = installedMeshExtents[mesh.identity], cached.revision == mesh.renderRevision {
                    extent = cached.maximumCoordinate
                } else {
                    extent = mesh.vertices.reduce(0.0) {
                        max($0, abs($1.x), abs($1.y), abs($1.z))
                    }
                    installedMeshExtents[mesh.identity] = MeshExtentCacheEntry(
                        revision: mesh.renderRevision, maximumCoordinate: extent
                    )
                }
                maximumCoordinate = max(maximumCoordinate, extent)
            }
            installedMeshExtents = installedMeshExtents.filter { incomingIDs.contains($0.key) }
            let nextDisplayScale = maximumCoordinate > 100 ? 100 / maximumCoordinate : 1
            scaleChanged = nextDisplayScale != displayScale
            displayScale = nextDisplayScale
        }

        for mesh in meshes {
            let isNew = surfaceNodes[mesh.identity] == nil
            let revisionChanged = installedMeshRevisions[mesh.identity] != mesh.renderRevision
            let colorIndex = meshColorIndices[mesh.identity]
            let colorChanged = installedMeshColorIndices[mesh.identity] != colorIndex
            let node: SCNNode
            if let existing = surfaceNodes[mesh.identity] {
                node = existing
            } else {
                node = SCNNode()
                scene.rootNode.addChildNode(node)
                surfaceNodes[mesh.identity] = node
            }
            if isNew || revisionChanged || scaleChanged || colorChanged || (plotBoxMathBounds != nil && plotBoxChanged) || installedViewportPreviewIdentity != viewportPreview?.identity {
                node.geometry = geometry(for: mesh, displayScale: displayScale, colorIndex: colorIndex, preview: viewportPreview)
                node.name = "surface: \(mesh.sourceText)"
            }
            installedMeshRevisions[mesh.identity] = mesh.renderRevision
        }
        installedMeshRevisions = installedMeshRevisions.filter { incomingIDs.contains($0.key) }
        installedMeshes = meshByID
        installedMeshColorIndices = meshColorIndices
        installedViewportPreviewIdentity = viewportPreview?.identity

        if let plotBoxMathBounds {
            if referenceNode == nil || plotBoxChanged {
                referenceNode?.removeFromParentNode()
                let replacement = SpacePlotBoxNodeBuilder.makePlotBoxNode(
                    configuration: plotBoxConfiguration,
                    mathBounds: plotBoxMathBounds,
                    showsReferenceGeometry: showsReferenceGeometry
                )
                scene.rootNode.addChildNode(replacement)
                referenceNode = replacement
            }
            if sceneChanged && !meshes.isEmpty {
                fitCamera(meshes, including: spatialPoints)
            }
            let transform = SpacePlotBoxCoordinateTransform(mathBounds: plotBoxMathBounds, boxConfiguration: plotBoxConfiguration)
            let clipping = SpacePlotBoxClippingBoundary(mathBounds: plotBoxMathBounds)
            spatialPointOverlay.update(
                points: spatialPoints,
                transform: transform,
                clipping: clipping,
                markerRadius: plotBoxConfiguration.halfExtent * 0.03
            )
            let half = Float(plotBoxConfiguration.halfExtent)
            var overviewBounds = SpaceSceneOverviewBounds()
            overviewBounds.include(SCNVector3(-half, -half, -half))
            overviewBounds.include(SCNVector3(half, half, half))
            sceneOverview.update(bounds: overviewBounds, hasSharedPoints: !spatialPoints.isEmpty)
            if installedSpatialPoints != spatialPoints {
                installedSpatialPoints = spatialPoints
            }
            if !meshes.isEmpty, let selectedPoint, clipping.contains(selectedPoint) {
                let mapped = transform.scenePosition(for: selectedPoint)
                let sphere = SCNSphere(radius: CGFloat(max(plotBoxConfiguration.halfExtent * 0.032, 0.05)))
                let material = SCNMaterial()
                material.diffuse.contents = NSColor.systemYellow
                material.emission.contents = NSColor.systemYellow.withAlphaComponent(0.25)
                material.lightingModel = .constant
                sphere.materials = [material]
                selectedPointNode.geometry = sphere
                selectedPointNode.position = SCNVector3(Float(mapped.x), Float(mapped.y), Float(mapped.z))
            } else {
                selectedPointNode.geometry = nil
            }
        } else {
            if sceneChanged || meshRevisionsChanged || scaleChanged {
                referenceNode?.removeFromParentNode()
                let extent = Float(max(1, maximumCoordinate * displayScale))
                let replacement = makeReference(extent: extent)
                scene.rootNode.addChildNode(replacement)
                referenceNode = replacement
                if sceneChanged || scaleChanged {
                    fitCamera(meshes, including: spatialPoints)
                }
            }
            let extent = max(1, maximumCoordinate * displayScale)
            spatialPointOverlay.update(points: spatialPoints, displayScale: displayScale, markerRadius: extent * 0.025)
            let overviewMeshBounds = sceneOverviewMeshBounds.resolve(
                meshRevisions: Set(meshes.map(\.renderRevision)),
                displayScale: displayScale
            ) {
                var bounds = SpaceSceneOverviewBounds()
                for mesh in meshes {
                    for vertex in mesh.vertices {
                        bounds.include(SCNVector3(
                            vertex.x * displayScale,
                            vertex.z * displayScale,
                            vertex.y * displayScale
                        ))
                    }
                }
                return bounds
            }
            var overviewBounds = overviewMeshBounds
            for point in spatialPoints {
                if let position = SpaceSpatialPointSceneOverlay.scenePosition(of: point, displayScale: displayScale) {
                    overviewBounds.include(position)
                }
            }
            if !meshes.isEmpty, let selectedPoint {
                overviewBounds.include(SCNVector3(
                    selectedPoint.x * displayScale,
                    selectedPoint.z * displayScale,
                    selectedPoint.y * displayScale
                ))
            }
            sceneOverview.update(bounds: overviewBounds, hasSharedPoints: !spatialPoints.isEmpty)
            if installedSpatialPoints != spatialPoints {
                installedSpatialPoints = spatialPoints
                if !sceneChanged { fitCamera(meshes, including: spatialPoints) }
            }
            referenceNode?.isHidden = !showsReferenceGeometry
            if !meshes.isEmpty, let selectedPoint {
                let sphere = SCNSphere(radius: CGFloat(max(extent * 0.025, 0.025)))
                let material = SCNMaterial()
                material.diffuse.contents = NSColor.systemYellow
                material.emission.contents = NSColor.systemYellow.withAlphaComponent(0.25)
                material.lightingModel = .constant
                sphere.materials = [material]
                selectedPointNode.geometry = sphere
                selectedPointNode.position = SCNVector3(selectedPoint.x * displayScale, selectedPoint.z * displayScale, selectedPoint.y * displayScale)
            } else {
                selectedPointNode.geometry = nil
            }
        }
        var explicitlyRefitCamera = false
        if installedResetRequest != resetRequest {
            let initialReset = !hasInstalledResetRequest
            installedResetRequest = resetRequest
            hasInstalledResetRequest = true
            fitCamera(meshes, including: spatialPoints)
            if !initialReset {
                explicitlyRefitCamera = true
                publishCameraConfiguration()
            }
        }
        if installedFramePlotRequest != framePlotRequest {
            let initialFrame = !hasInstalledFramePlotRequest
            installedFramePlotRequest = framePlotRequest
            hasInstalledFramePlotRequest = true
            fitCamera(meshes, including: [])
            if !initialFrame {
                explicitlyRefitCamera = true
                publishCameraConfiguration()
            }
        }
        let suppressStaleCameraConfiguration = cameraConfigurationEchoGate.shouldSuppress(cameraConfiguration)
        if !explicitlyRefitCamera, !suppressStaleCameraConfiguration, let cameraConfiguration,
           !SpaceSceneCameraController.matches(
               cameraConfiguration, cameraNode: cameraNode, target: cameraTarget
           ) {
            _ = SpaceSceneCameraController.apply(cameraConfiguration, cameraNode: cameraNode, target: cameraTarget)
        }
        if let cameraCommand, installedCameraCommand != cameraCommand.identity {
            installedCameraCommand = cameraCommand.identity
            if cameraCommand.action == .frameSpatialPoints {
                let positions = installedSpatialPoints.compactMap {
                    SpaceSpatialPointSceneOverlay.scenePosition(of: $0, displayScale: displayScale)
                }
                _ = SpaceSceneCameraController.frame(points: positions, cameraNode: cameraNode, target: cameraTarget)
            } else {
                SpaceSceneCameraController.apply(cameraCommand.action, cameraNode: cameraNode, target: cameraTarget)
            }
            publishCameraConfiguration()
        }
    }

    private func publishCameraConfiguration() {
        guard let configuration = SpaceSceneCameraController.configuration(
            cameraNode: cameraNode, target: cameraTarget
        ) else { return }
        cameraConfigurationEchoGate.recordLocal(configuration)
        Task { @MainActor [weak self] in
            self?.onCameraConfigurationChange?(configuration)
        }
    }

    private func geometry(for mesh: any SpaceTriangleMesh, displayScale: Double, colorIndex: Int?, preview: SpaceViewportSurfacePreview?) -> SCNGeometry {
        let sourceVertices = preview?.vertices ?? mesh.vertices
        let sourceIndices = preview?.triangleIndices ?? mesh.triangleIndices
        let vertices: [SCNVector3]
        var indices = [UInt32]()
        let normals: SCNGeometrySource
        if let installedPlotBoxBounds {
            let clipping = SpacePlotBoxClippingBoundary(mathBounds: installedPlotBoxBounds)
            let clipped = clipping.clipTriangles(vertices: sourceVertices, triangleIndices: sourceIndices)
            let transform = SpacePlotBoxCoordinateTransform(
                mathBounds: installedPlotBoxBounds,
                boxConfiguration: plotBoxConfiguration
            )
            vertices = clipped.vertices.map { vertex -> SCNVector3 in
                let p = transform.scenePosition(for: vertex)
                return SCNVector3(Float(p.x), Float(p.y), Float(p.z))
            }
            indices.reserveCapacity(clipped.triangleIndices.count)
            for offset in stride(from: 0, to: clipped.triangleIndices.count, by: 3) {
                indices.append(contentsOf: [
                    clipped.triangleIndices[offset],
                    clipped.triangleIndices[offset + 2],
                    clipped.triangleIndices[offset + 1],
                ])
            }
            normals = SCNGeometrySource(normals: smoothNormals(vertices: vertices, indices: indices))
        } else {
            vertices = sourceVertices.map { SCNVector3($0.x * displayScale, $0.z * displayScale, $0.y * displayScale) }
            indices.reserveCapacity(sourceIndices.count)
            for offset in stride(from: 0, to: sourceIndices.count, by: 3) {
                indices.append(contentsOf: [sourceIndices[offset], sourceIndices[offset + 2], sourceIndices[offset + 1]])
            }
            normals = preview.map {
                SpaceSceneGeometry.normalSource(data: $0.normalData, vectorCount: vertices.count)
            } ?? SCNGeometrySource(normals: smoothNormals(vertices: vertices, indices: indices))
        }
        let source = SCNGeometrySource(vertices: vertices)
        let data = indices.withUnsafeBufferPointer { Data(buffer: $0) }
        let element = SCNGeometryElement(data: data, primitiveType: .triangles, primitiveCount: indices.count / 3, bytesPerIndex: MemoryLayout<UInt32>.size)
        let geometry = SCNGeometry(sources: [source, normals], elements: [element])
        let material = SCNMaterial()
        let palette: [NSColor] = [
            NSColor(calibratedRed: 0.22, green: 0.76, blue: 0.55, alpha: 0.96),
            NSColor(calibratedRed: 0.95, green: 0.48, blue: 0.27, alpha: 0.96),
            NSColor(calibratedRed: 0.45, green: 0.62, blue: 0.98, alpha: 0.96),
            NSColor(calibratedRed: 0.88, green: 0.54, blue: 0.88, alpha: 0.96),
            NSColor(calibratedRed: 0.92, green: 0.78, blue: 0.31, alpha: 0.96),
        ]
        material.diffuse.contents = colorIndex.map { palette[$0 % palette.count] } ?? palette[0]
        material.lightingModel = .phong
        material.isDoubleSided = true
        geometry.materials = [material]
        return geometry
    }

    private func smoothNormals(vertices: [SCNVector3], indices: [UInt32]) -> [SCNVector3] {
        var accumulated = Array(repeating: SCNVector3Zero, count: vertices.count)
        for offset in stride(from: 0, to: indices.count, by: 3) {
            let first = Int(indices[offset])
            let second = Int(indices[offset + 1])
            let third = Int(indices[offset + 2])
            let a = vertices[first]
            let b = vertices[second]
            let c = vertices[third]
            let ab = SCNVector3(b.x - a.x, b.y - a.y, b.z - a.z)
            let ac = SCNVector3(c.x - a.x, c.y - a.y, c.z - a.z)
            let faceNormal = SCNVector3(
                ab.y * ac.z - ab.z * ac.y,
                ab.z * ac.x - ab.x * ac.z,
                ab.x * ac.y - ab.y * ac.x
            )
            accumulated[first] = add(accumulated[first], faceNormal)
            accumulated[second] = add(accumulated[second], faceNormal)
            accumulated[third] = add(accumulated[third], faceNormal)
        }
        return accumulated.map { normal in
            let length = sqrt(normal.x * normal.x + normal.y * normal.y + normal.z * normal.z)
            guard length.isFinite, length > 0 else { return SCNVector3(0, 1, 0) }
            return SCNVector3(normal.x / length, normal.y / length, normal.z / length)
        }
    }

    private func add(_ lhs: SCNVector3, _ rhs: SCNVector3) -> SCNVector3 {
        SCNVector3(lhs.x + rhs.x, lhs.y + rhs.y, lhs.z + rhs.z)
    }

    private func makeReference(extent: Float) -> SCNNode {
        let root = SCNNode()
        let material = SCNMaterial()
        material.diffuse.contents = NSColor(calibratedWhite: 0.62, alpha: 0.35)
        for tick in stride(from: -Int(extent), through: Int(extent), by: 1) {
            let value = Float(tick)
            for axis in 0..<2 {
                let points: [SCNVector3] = axis == 0
                    ? [SCNVector3(-extent, 0, value), SCNVector3(extent, 0, value)]
                    : [SCNVector3(value, 0, -extent), SCNVector3(value, 0, extent)]
                let source = SCNGeometrySource(vertices: points)
                let element = SCNGeometryElement(indices: [UInt32(0), 1], primitiveType: .line)
                let line = SCNGeometry(sources: [source], elements: [element])
                line.materials = [material]
                root.addChildNode(SCNNode(geometry: line))
            }
        }
        for (start, end, color) in [
            (SCNVector3(-extent, 0, 0), SCNVector3(extent, 0, 0), NSColor.systemRed),
            (SCNVector3(0, 0, -extent), SCNVector3(0, 0, extent), NSColor.systemGreen),
            (SCNVector3(0, -extent, 0), SCNVector3(0, extent, 0), NSColor.systemBlue),
        ] {
            let source = SCNGeometrySource(vertices: [start, end])
            let element = SCNGeometryElement(indices: [UInt32(0), 1], primitiveType: .line)
            let geometry = SCNGeometry(sources: [source], elements: [element])
            let axisMaterial = SCNMaterial()
            axisMaterial.diffuse.contents = color
            geometry.materials = [axisMaterial]
            root.addChildNode(SCNNode(geometry: geometry))
        }
        root.addChildNode(axisLabel("x", at: SCNVector3(extent + 0.2, 0, 0), color: .systemRed))
        root.addChildNode(axisLabel("y", at: SCNVector3(0, 0, extent + 0.2), color: .systemGreen))
        root.addChildNode(axisLabel("z", at: SCNVector3(0, extent + 0.2, 0), color: .systemBlue))
        return root
    }

    private func axisLabel(_ text: String, at position: SCNVector3, color: NSColor) -> SCNNode {
        let geometry = SCNText(string: text, extrusionDepth: 0.01)
        geometry.font = NSFont.systemFont(ofSize: 0.5, weight: .semibold)
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.lightingModel = .constant
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.position = position
        node.scale = SCNVector3(0.7, 0.7, 0.7)
        node.constraints = [SCNBillboardConstraint()]
        return node
    }

    private func fitCamera(_ meshes: [any SpaceTriangleMesh], including spatialPoints: [GeometrySpatialPoint<UUID>]) {
        cameraTarget.position = SCNVector3Zero
        let halfDiagonal = simd_length(plotBoxConfiguration.sceneHalfExtents)
        let fov = Double(cameraNode.camera?.fieldOfView ?? 50) * Double.pi / 180
        let distance = max(halfDiagonal / sin(fov / 2) * 1.35, 6.5)
        let directionLength = sqrt(2 + pow(0.72, 2))
        cameraNode.position = SCNVector3(
            distance / directionLength,
            distance * 0.72 / directionLength,
            distance / directionLength
        )
        SpaceSceneCameraController.recordFittedDistance(cameraNode: cameraNode, target: cameraTarget)
    }
}
