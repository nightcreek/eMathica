import AppKit
import CanvasApple
import CanvasCore
import DocumentModel
import Formula
import Geometry
import NumericalComputation
import Observation
import ProductUIApple
import SceneKit
import SpaceFeature
import SwiftUI
import os

/// 3D parametric curve `(x(t), y(t), z(t))` authoring and inspection view in Space's Plane-style workspace.
public struct SpaceParametricCurveView: View {
    @State private var model: SpaceParametricCurveModel
    @State private var standaloneMode: SpaceWorkspaceMode = .parametricCurve
    @State private var standaloneShowsObjects = true
    @State private var standaloneShowsInspector = false
    @State private var standaloneShowsComparisonView = false
    @State private var standaloneIsEditingFormula = false
    @State private var standaloneShowsKeyboard = true
    private let hostBindings: SpaceWorkspaceHostBindings?

    public init(pointStore: SpaceSpatialPointStore? = nil) {
        _model = State(initialValue: SpaceParametricCurveModel(pointStore: pointStore ?? SpaceSpatialPointStore()))
        self.hostBindings = nil
    }

    init(pointStore: SpaceSpatialPointStore, hostBindings: SpaceWorkspaceHostBindings) {
        _model = State(initialValue: SpaceParametricCurveModel(pointStore: pointStore))
        self.hostBindings = hostBindings
    }

    public var body: some View {
        SpaceWorkspaceShell(
            mode: .parametricCurve,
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
            components: SpaceCurveCoordinate.allCases.map { SpaceFormulaComponentOption(id: $0.rawValue, title: $0.title) },
            activeComponentID: model.activeCoordinate.rawValue,
            onSelectComponent: { id in
                if let coord = SpaceCurveCoordinate(rawValue: id) {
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
            draftRanges: [model.parameterLowerText, model.parameterUpperText],
            draftNotation: model.draftTuple
        ) {
            SpaceCurveSceneView(
                mesh: model.isCurveVisible ? model.mesh : nil,
                viewportPreview: model.isCurveVisible ? model.viewportPreview : nil,
                selectedPoint: model.isCurveVisible ? model.selectedPoint : nil,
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
                onViewportSamplingDomainChange: { domain, eventInstant in
                    model.updateViewportSamplingDomain(domain, eventInstant: eventInstant)
                },
                onPlotBoxMathPan: model.panPlotBox,
                onPlotBoxMathZoom: model.zoomPlotBox
            )
            .accessibilityLabel("Interactive three-dimensional parametric curve plot")
        } objectsContent: {
            if model.plottedDefinition != nil {
                SpaceObjectRowView(
                    isVisible: model.isCurveVisible,
                    isSelected: true,
                    color: Color(red: 0.22, green: 0.78, blue: 0.96),
                    visibilityAccessibilityLabel: model.isCurveVisible ? "隐藏曲线" : "显示曲线",
                    components: SpaceCurveCoordinate.allCases.map { coordinate in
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
                    onToggleVisibility: { model.isCurveVisible.toggle() },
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
                InspectorSection("参数范围与采样") {
                    DomainRangeInputRow(
                        axis: "t",
                        lowerText: $model.parameterLowerText,
                        upperText: $model.parameterUpperText,
                        lowerAccessibilityLabel: "Curve parameter minimum",
                        upperAccessibilityLabel: "Curve parameter maximum",
                        onSubmit: model.plot
                    )
                    InspectorStepperRow(
                        label: "采样点数",
                        value: $model.subdivisions,
                        in: 100...1600,
                        step: 100,
                        stepperWidth: 120
                    )
                    Button("应用并重绘", action: model.plot)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }

                Divider()

                InspectorSection("点求值") {
                    HStack(spacing: 6) {
                        Text("t =")
                            .font(.system(.callout, design: .serif))
                            .foregroundStyle(.secondary)
                        TextField("t expression", text: $model.parameterText)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Curve parameter value")
                            .onSubmit(model.evaluatePoint)
                        Button("求值", action: model.evaluatePoint)
                            .controlSize(.small)
                    }
                    .font(.callout)

                    Text(model.pointStatus)
                        .font(.caption)
                        .foregroundStyle(model.pointIsError ? .red : .secondary)
                        .lineLimit(3)
                        .textSelection(.enabled)
                        .accessibilityLabel("Curve point evaluation result: \(model.pointStatus)")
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
        .navigationTitle("Space Curve")
        .task {
            let incoming = hostBindings?.takeKeyboardTuple(.parametricCurve)
            model.restoreOrPlot(plotExisting: incoming == nil)
            if let incoming { _ = model.submitKeyboardTuple(incoming) }
        }
    }
}

private enum SpaceCurveCoordinate: String, CaseIterable, Identifiable {
    case x, y, z
    var id: String { rawValue }
    var title: String { "\(rawValue)(t)" }
}

@MainActor
@Observable
final class SpaceParametricCurveModel {
    var xText = ""
    var yText = ""
    var zText = ""
    private var xFormula: Formula
    private var yFormula: Formula
    private var zFormula: Formula
    fileprivate var activeCoordinate: SpaceCurveCoordinate = .x
    var parameterLowerText = "-2 * pi"
    var parameterUpperText = "2 * pi"
    var subdivisions = 400
    var showsReferenceGeometry = true
    var isCurveVisible = true
    var plotBoxMathBounds = SpacePlotBoxMathBounds(xRange: -4...4, yRange: -4...4, zRange: -4...4)
    var parameterText = "0"
    private(set) var mesh: SpaceParametricCurveMesh?
    private(set) var plottedDefinition: SpaceParametricCurvePlotDefinition?
    private(set) var plottedSubdivisions: Int?
    private(set) var selectedPoint: SpacePoint3D?
    private(set) var status = "请输入 (x(t), y(t), z(t)) 参数方程开始绘图"
    private(set) var pointStatus = "Enter t to inspect a point on the plotted curve."
    private(set) var isError = false
    private(set) var pointIsError = false
    private(set) var isSampling = false
    private(set) var resetRequest = UUID()
    private(set) var framePlotRequest = UUID()
    private(set) var cameraCommand: SpaceCameraCommand?
    let pointStore: SpaceSpatialPointStore
    private(set) var cameraStatus = ""
    var cameraConfiguration: CanvasCameraConfiguration3D? {
        pointStore.cameraConfiguration(for: .parametricCurve)
    }
    var spatialPoints: [GeometrySpatialPoint<UUID>] { pointStore.points }

    fileprivate func formula(for coordinate: SpaceCurveCoordinate) -> Formula {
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
        plotBoxMathBounds = SpacePlotBoxMathBounds(xRange: -4...4, yRange: -4...4, zRange: -4...4)
    }
    private var requestGate = SpacePlotRequestGate()
    private var viewportRequestGate = SpacePlotRequestGate()
    private var viewportSamplingTask: Task<Void, Never>?
    private var latestViewportDomain: SpaceViewportSamplingDomain?
    private(set) var viewportPreview: SpaceViewportCurvePreview?
    private(set) var viewportPreviewFreshness = SpaceViewportPreviewFreshness()
    @ObservationIgnored private var viewportCancelledRequestCount = 0
    @ObservationIgnored private var viewportStaleResultCount = 0
    @ObservationIgnored private let viewportDiagnostics = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "eMathica",
        category: "SpaceViewportSampling"
    )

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
                xText = SpaceParametricCurveNotationProjection.coordinate(newValue) ?? "Formula"
            case .y:
                yFormula = newValue
                yText = SpaceParametricCurveNotationProjection.coordinate(newValue) ?? "Formula"
            case .z:
                zFormula = newValue
                zText = SpaceParametricCurveNotationProjection.coordinate(newValue) ?? "Formula"
            }
        }
    }

    var hasUnplottedChanges: Bool {
        guard mesh != nil else { return false }
        let editedDefinition = "(\(xText.trimmingCharacters(in: .whitespacesAndNewlines)), \(yText.trimmingCharacters(in: .whitespacesAndNewlines)), \(zText.trimmingCharacters(in: .whitespacesAndNewlines)))"
        let lower = try? SpaceFormulaRealParser.parseFiniteConstant(parameterLowerText)
        let upper = try? SpaceFormulaRealParser.parseFiniteConstant(parameterUpperText)
        let formulasChanged = plottedDefinition.map {
            $0.xFormula.content != xFormula.content || $0.yFormula.content != yFormula.content
                || $0.zFormula.content != zFormula.content
        } ?? true
        return formulasChanged || plottedDefinition?.sourceText != editedDefinition
            || mesh?.parameterRange.lowerBound != lower
            || mesh?.parameterRange.upperBound != upper
            || plottedSubdivisions != subdivisions
    }

    func resetCamera() {
        resetRequest = UUID()
    }

    func framePlot() {
        framePlotRequest = UUID()
    }

    func acceptCameraConfiguration(_ configuration: CanvasCameraConfiguration3D) {
        do {
            try pointStore.setCameraConfiguration(configuration, for: .parametricCurve)
            cameraStatus = ""
        } catch {
            cameraStatus = "Camera state not saved: \(error)"
        }
    }

    func adjustCamera(_ action: SpaceCameraAction) {
        cameraCommand = SpaceCameraCommand(identity: UUID(), action: action)
    }

    func evaluatePoint() {
        let parameter: Double
        do {
            parameter = try SpaceFormulaRealParser.parseFiniteConstant(parameterText)
        } catch {
            selectedPoint = nil
            pointStatus = String(describing: error)
            pointIsError = true
            return
        }
        guard let plottedDefinition, let mesh else {
            selectedPoint = nil
            pointStatus = "Plot a valid curve first."
            pointIsError = true
            return
        }
        guard mesh.parameterRange.contains(parameter) else {
            selectedPoint = nil
            pointStatus = "t is outside the plotted parameter interval."
            pointIsError = true
            return
        }
        switch plottedDefinition.evaluate(parameterValue: parameter) {
        case .point(let point):
            selectedPoint = point
            pointStatus = String(format: "Point at t = %.8g: (%.8g, %.8g, %.8g)", parameter, point.x, point.y, point.z)
            pointIsError = false
        case .outsideDomain:
            selectedPoint = nil
            pointStatus = "t is in a gap between piecewise branches."
            pointIsError = true
        case .invalidParameter:
            selectedPoint = nil
            pointStatus = "Enter a finite real parameter expression."
            pointIsError = true
        case .componentFailure(let coordinate, let result):
            selectedPoint = nil
            pointStatus = "Could not evaluate \(coordinate.rawValue)(t): \(pointFailureDescription(result))."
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
        guard let document = pointStore.parametricCurveDocument else {
            status = "请输入 (x(t), y(t), z(t)) 参数方程开始绘图"
            isError = false
            return
        }
        guard let x = SpaceParametricCurveNotationProjection.coordinate(document.xFormula),
              let y = SpaceParametricCurveNotationProjection.coordinate(document.yFormula),
              let z = SpaceParametricCurveNotationProjection.coordinate(document.zFormula),
              let lower = SpaceFormulaInfixDescription.make(from: document.parameterLowerFormula),
              let upper = SpaceFormulaInfixDescription.make(from: document.parameterUpperFormula) else {
            status = "Saved curve formula cannot be displayed by the current Formula editor."
            isError = true
            return
        }
        xFormula = document.xFormula
        yFormula = document.yFormula
        zFormula = document.zFormula
        xText = x
        yText = y
        zText = z
        parameterLowerText = lower
        parameterUpperText = upper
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
            _ = try SpaceParametricCurvePlotDefinition.parse(
                xFormula: tuple.x, yFormula: tuple.y, zFormula: tuple.z
            )
            // Do not replace even one coordinate until all three are admitted.
            xFormula = tuple.x
            yFormula = tuple.y
            zFormula = tuple.z
            xText = SpaceParametricCurveNotationProjection.coordinate(tuple.x) ?? "Formula"
            yText = SpaceParametricCurveNotationProjection.coordinate(tuple.y) ?? "Formula"
            zText = SpaceParametricCurveNotationProjection.coordinate(tuple.z) ?? "Formula"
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
        let requestGeneration = requestGate.begin()
        guard let cancellation = requestGate.cancellation(for: requestGeneration) else { return }
        let formulas = (xFormula, yFormula, zFormula)
        let displayComponents = [formulas.0, formulas.1, formulas.2].map {
            SpaceParametricCurveNotationProjection.coordinate($0) ?? "Formula"
        }
        let displaySource = "(\(displayComponents[0]), \(displayComponents[1]), \(displayComponents[2]))"
        let parameterLower: Double
        let parameterUpper: Double
        do {
            parameterLower = try SpaceFormulaRealParser.parseFiniteConstant(parameterLowerText)
            parameterUpper = try SpaceFormulaRealParser.parseFiniteConstant(parameterUpperText)
        } catch {
            isSampling = false
            status = String(describing: error)
            isError = true
            return
        }
        guard parameterLower < parameterUpper else {
            isSampling = false
            status = "Enter a finite increasing parameter interval."
            isError = true
            return
        }
        let requestedSubdivisions = subdivisions

        let definition: SpaceParametricCurvePlotDefinition
        do {
            definition = try SpaceParametricCurvePlotDefinition.parse(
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

        let parameterLowerFormula: Formula
        let parameterUpperFormula: Formula
        do {
            parameterLowerFormula = try SpaceFormulaRealParser.parseFormula(parameterLowerText)
            parameterUpperFormula = try SpaceFormulaRealParser.parseFormula(parameterUpperText)
        } catch {
            isSampling = false
            status = String(describing: error)
            isError = true
            return
        }
        let definitionID = identity ?? pointStore.parametricCurveDocument?.id ?? UUID()
        let savedDefinition: SpaceParametricCurveDocument?
        if persist {
            do {
                savedDefinition = try SpaceParametricCurveDocument(
                    id: definitionID,
                    xFormula: definition.xFormula,
                    yFormula: definition.yFormula,
                    zFormula: definition.zFormula,
                    parameterLowerFormula: parameterLowerFormula,
                    parameterUpperFormula: parameterUpperFormula,
                    subdivisions: requestedSubdivisions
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
        status = "Sampling \(displaySource)…"
        let authorStore = pointStore
        let pending = persist ? authorStore.beginAuthoredPlot() : nil
        Task { [weak self] in
            defer { if let pending { authorStore.finishAuthoredPlot(pending) } }
            do {
                let candidate = try await Task.detached(priority: .userInitiated) {
                    let sampled = try definition.sample(
                        parameterRange: parameterLower...parameterUpper,
                        subdivisions: requestedSubdivisions,
                        identity: definitionID,
                        cancellation: cancellation
                    )
                    return (mesh: sampled, diagnostic: SpaceParametricCurveSceneRepresentability.diagnostic(for: sampled))
                }.value
                guard let self, self.requestGate.accepts(requestGeneration) else { return }
                if let diagnostic = candidate.diagnostic {
                    status = diagnostic
                    isError = true
                    isSampling = false
                    return
                }
                var persistenceFailure: String?
                if let savedDefinition {
                    do {
                        try pointStore.replaceParametricCurveDocument(savedDefinition)
                    } catch {
                        persistenceFailure = "Curve plotted, but its definition could not be saved: \(error)"
                    }
                }
                let sampled = candidate.mesh
                mesh = sampled
                viewportPreview = nil
                viewportPreviewFreshness.clear()
                updateViewportPreview(for: sampled)
                plottedDefinition = definition
                plottedSubdivisions = requestedSubdivisions
                selectedPoint = nil
                pointStatus = "Enter t to inspect a point on the plotted curve."
                pointIsError = false
                let scaleNote = sampled.displayCoordinateScale < 1
                    ? " · display scale ×\(String(format: "%.2e", sampled.displayCoordinateScale))"
                    : ""
                let coverage = SpaceSamplingStatusDescription.coverage(
                    omitted: sampled.omittedSamples,
                    expected: requestedSubdivisions + 1,
                    gaps: "curve segments break at undefined samples"
                )
                let plotStatus = "\(sampled.segmentCount) segments · \(coverage)\(scaleNote)"
                status = persistenceFailure.map { "\(plotStatus) · \($0)" } ?? plotStatus
                isError = persistenceFailure != nil
                isSampling = false
            } catch {
                guard let self, self.requestGate.accepts(requestGeneration) else { return }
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
            viewportPreview = nil
            viewportPreviewFreshness.clear()
            return
        }
        guard let domain else {
            cancelViewportSamplingTask()
            viewportPreview = nil
            viewportPreviewFreshness.clear()
            return
        }
        updateViewportPreview(for: mesh, domain: domain, eventInstant: eventInstant)
    }

    private func updateViewportPreview(
        for mesh: SpaceParametricCurveMesh,
        domain: SpaceViewportSamplingDomain? = nil,
        eventInstant: ContinuousClock.Instant = .now
    ) {
        guard let domain = domain ?? latestViewportDomain else { return }
        if viewportSamplingTask != nil {
            viewportCancelledRequestCount += 1
            viewportSamplingTask?.cancel()
        }
        let generation = viewportRequestGate.begin()
        guard let cancellation = viewportRequestGate.cancellation(for: generation) else { return }
        viewportPreviewFreshness.requestStarted(retainingCandidate: viewportPreview != nil)
        viewportSamplingTask = Task { [weak self] in
            let measured = await Task.detached(priority: .userInitiated) {
                let start = ContinuousClock.now
                let candidate = SpaceViewportCurvePreview.make(
                    from: mesh, clippedTo: domain, cancellation: cancellation
                )
                return (
                    candidate,
                    start.duration(to: ContinuousClock.now),
                    eventInstant.duration(to: start)
                )
            }.value
            guard let self else { return }
            guard self.viewportRequestGate.accepts(generation) else {
                self.viewportStaleResultCount += 1
                self.viewportDiagnostics.debug(
                    "curve viewport result discarded; stale=\(self.viewportStaleResultCount, privacy: .public), cancelled=\(self.viewportCancelledRequestCount, privacy: .public)"
                )
                return
            }
            self.viewportSamplingTask = nil
            guard let candidate = measured.0 else {
                self.viewportDiagnostics.error("curve viewport clipping could not construct a finite six-face domain")
                return
            }
            self.viewportPreview = candidate
            self.viewportPreviewFreshness.candidateAccepted()
            let elapsed = measured.1
            let eventToStart = measured.2
            self.viewportDiagnostics.debug(
                "curve viewport clip complete; event_to_start_ms=\(Self.milliseconds(eventToStart), privacy: .public), clip_ms=\(Self.milliseconds(elapsed), privacy: .public), source_segments=\(mesh.segmentCount, privacy: .public), output_segments=\(candidate.segmentIndices.count / 2, privacy: .public), cancelled=\(self.viewportCancelledRequestCount, privacy: .public), stale=\(self.viewportStaleResultCount, privacy: .public)"
            )
        }
    }

    private func cancelViewportSamplingTask() {
        if viewportSamplingTask != nil {
            viewportCancelledRequestCount += 1
            viewportSamplingTask?.cancel()
            viewportSamplingTask = nil
        }
        _ = viewportRequestGate.begin()
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
    }
}

private struct SpaceCurveSceneView: NSViewRepresentable {
    @Environment(\.spaceFormulaDraftPreview) private var draftPreview
    let mesh: SpaceParametricCurveMesh?
    let viewportPreview: SpaceViewportCurvePreview?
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
    let onViewportSamplingDomainChange: (SpaceViewportSamplingDomain?, ContinuousClock.Instant) -> Void
    let onPlotBoxMathPan: (SIMD2<Double>) -> Void
    let onPlotBoxMathZoom: (Double) -> Void

    func makeCoordinator() -> SpaceCurveSceneCoordinator {
        SpaceCurveSceneCoordinator()
    }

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
        context.coordinator.install(
            mesh,
            viewportPreview: viewportPreview,
            selectedPoint: selectedPoint,
            spatialPoints: spatialPoints,
            plotBoxMathBounds: plotBoxMathBounds,
            resetRequest: resetRequest,
            framePlotRequest: framePlotRequest,
            cameraCommand: cameraCommand,
            showsReferenceGeometry: showsReferenceGeometry,
            cameraConfiguration: cameraConfiguration,
            onCameraConfigurationChange: onCameraConfigurationChange
        )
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
        context.coordinator.refreshSamplingDomain(on: view)
        context.coordinator.install(
            mesh,
            viewportPreview: viewportPreview,
            selectedPoint: selectedPoint,
            spatialPoints: spatialPoints,
            plotBoxMathBounds: plotBoxMathBounds,
            resetRequest: resetRequest,
            framePlotRequest: framePlotRequest,
            cameraCommand: cameraCommand,
            showsReferenceGeometry: showsReferenceGeometry,
            cameraConfiguration: cameraConfiguration,
            onCameraConfigurationChange: onCameraConfigurationChange
        )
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
final class SpaceCurveSceneCoordinator {
    let scene = SCNScene()
    private let curveNode = SCNNode()
    private let selectedPointNode = SCNNode()
    private let spatialPointOverlay = SpaceSpatialPointSceneOverlay()
    private let pointDragController = SpaceSpatialPointDragController()
    private let cameraTarget = SCNNode()
    private let cameraNode = SpaceCameraNode()
    private lazy var sceneOverview = SpaceSceneOverviewController(scene: scene)
    private var sceneOverviewMeshBounds = SpaceSceneOverviewMeshBoundsCache()
    private var referenceNode: SCNNode?
    private var installedIdentity: UUID?
    private var installedRenderRevision: UUID?
    private var installedViewportPreviewIdentity: UUID?
    private var installedMesh: SpaceParametricCurveMesh?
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
        scene.rootNode.addChildNode(curveNode)
        scene.rootNode.addChildNode(selectedPointNode)
        scene.rootNode.addChildNode(spatialPointOverlay.rootNode)
        scene.rootNode.addChildNode(cameraTarget)
        let camera = SCNCamera()
        camera.fieldOfView = 50
        camera.projectionDirection = .vertical
        camera.zNear = 0.01
        camera.zFar = 10_000
        cameraNode.camera = camera
        let lookAt = SCNLookAtConstraint(target: cameraTarget)
        lookAt.isGimbalLockEnabled = true
        cameraNode.constraints = [lookAt]
        scene.rootNode.addChildNode(cameraNode)
    }

    func connectCamera(to view: SpaceControlledSceneView) {
        view.connect(cameraNode: cameraNode, target: cameraTarget)
        sceneOverview.connect(to: view)
    }

    func refreshSamplingDomain(on view: SpaceControlledSceneView) {
        let scale = installedMesh?.displayCoordinateScale ?? 1
        view.samplingDomainSceneAxisScale = SIMD3(repeating: scale)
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
        let scale = installedMesh?.displayCoordinateScale ?? 1
        pointDragController.connect(
            to: view,
            overlay: spatialPointOverlay,
            constraint: constraint,
            enabled: enabled,
            xyScale: scale,
            zScale: scale,
            documentRevision: documentRevision,
            onCommit: onCommit,
            onFailure: onFailure
        )
    }

    func install(
        _ mesh: SpaceParametricCurveMesh?,
        viewportPreview: SpaceViewportCurvePreview?,
        selectedPoint: SpacePoint3D?,
        spatialPoints: [GeometrySpatialPoint<UUID>],
        plotBoxMathBounds: SpacePlotBoxMathBounds? = nil,
        resetRequest: UUID,
        framePlotRequest: UUID,
        cameraCommand: SpaceCameraCommand?,
        showsReferenceGeometry: Bool,
        cameraConfiguration: CanvasCameraConfiguration3D?,
        onCameraConfigurationChange: @escaping (CanvasCameraConfiguration3D) -> Void
    ) {
        self.onCameraConfigurationChange = onCameraConfigurationChange
        let plotBoxChanged = installedPlotBoxBounds != plotBoxMathBounds || installedShowsReferenceGeometry != showsReferenceGeometry
        installedPlotBoxBounds = plotBoxMathBounds
        installedShowsReferenceGeometry = showsReferenceGeometry
        if let plotBoxMathBounds, (referenceNode == nil || plotBoxChanged) {
            referenceNode?.removeFromParentNode()
            let nextReferenceNode = SpacePlotBoxNodeBuilder.makePlotBoxNode(
                configuration: plotBoxConfiguration,
                mathBounds: plotBoxMathBounds,
                showsReferenceGeometry: showsReferenceGeometry
            )
            scene.rootNode.addChildNode(nextReferenceNode)
            referenceNode = nextReferenceNode
        }
        if let mesh, installedRenderRevision != mesh.renderRevision {
            let isNewDefinition = installedIdentity != mesh.identity || installedMesh == nil
            curveNode.geometry = makeCurveGeometry(mesh, preview: viewportPreview)
            installedViewportPreviewIdentity = viewportPreview?.identity
            curveNode.name = "curve: \(mesh.sourceText)"
            installedIdentity = mesh.identity
            installedRenderRevision = mesh.renderRevision
            installedMesh = mesh
            if plotBoxMathBounds == nil {
                referenceNode?.removeFromParentNode()
                let scale = mesh.displayCoordinateScale
                let extent = max(1, mesh.vertices.reduce(0.0) { max($0, abs($1.x * scale), abs($1.y * scale)) })
                let verticalExtent = max(extent, mesh.vertices.reduce(0.0) { max($0, abs($1.z * scale)) })
                let nextReferenceNode = makeReferenceGeometry(extent: Float(extent), verticalExtent: Float(verticalExtent))
                scene.rootNode.addChildNode(nextReferenceNode)
                referenceNode = nextReferenceNode
            }
            if isNewDefinition {
                fitCamera(mesh, scale: mesh.displayCoordinateScale, including: spatialPoints)
            }
        }
        if let mesh,
           (installedRenderRevision == mesh.renderRevision && installedViewportPreviewIdentity != viewportPreview?.identity) || (plotBoxMathBounds != nil && plotBoxChanged) {
            curveNode.geometry = makeCurveGeometry(mesh, preview: viewportPreview)
        }
        installedViewportPreviewIdentity = viewportPreview?.identity
        if let plotBoxMathBounds {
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
            if mesh != nil, let selectedPoint, clipping.contains(selectedPoint) {
                let mapped = transform.scenePosition(for: selectedPoint)
                selectedPointNode.geometry = makeSelectedPointGeometry()
                selectedPointNode.position = SCNVector3(Float(mapped.x), Float(mapped.y), Float(mapped.z))
            } else {
                selectedPointNode.geometry = nil
            }
        } else {
            let scale = mesh?.displayCoordinateScale ?? installedMesh?.displayCoordinateScale ?? 1
            let extent = mesh?.vertices.reduce(1.0) { max($0, abs($1.x * scale), abs($1.y * scale), abs($1.z * scale)) } ?? 1
            spatialPointOverlay.update(points: spatialPoints, displayScale: scale, markerRadius: extent * 0.025)
            let overviewMeshBounds = sceneOverviewMeshBounds.resolve(
                meshRevisions: Set(installedMesh.map { [$0.renderRevision] } ?? []),
                displayScale: scale
            ) {
                var bounds = SpaceSceneOverviewBounds()
                for vertex in installedMesh?.vertices ?? [] {
                    bounds.include(SCNVector3(vertex.x * scale, vertex.z * scale, vertex.y * scale))
                }
                return bounds
            }
            var overviewBounds = overviewMeshBounds
            for point in spatialPoints {
                if let position = SpaceSpatialPointSceneOverlay.scenePosition(of: point, displayScale: scale) {
                    overviewBounds.include(position)
                }
            }
            if mesh != nil, let selectedPoint {
                overviewBounds.include(SCNVector3(selectedPoint.x * scale, selectedPoint.z * scale, selectedPoint.y * scale))
            }
            sceneOverview.update(bounds: overviewBounds, hasSharedPoints: !spatialPoints.isEmpty)
            if installedSpatialPoints != spatialPoints {
                installedSpatialPoints = spatialPoints
                if let installedMesh {
                    fitCamera(installedMesh, scale: installedMesh.displayCoordinateScale, including: spatialPoints)
                }
            }
            referenceNode?.isHidden = !showsReferenceGeometry
            if let mesh, let selectedPoint {
                let scale = mesh.displayCoordinateScale
                selectedPointNode.geometry = makeSelectedPointGeometry()
                selectedPointNode.position = SCNVector3(selectedPoint.x * scale, selectedPoint.z * scale, selectedPoint.y * scale)
            } else {
                selectedPointNode.geometry = nil
            }
        }
        var explicitlyRefitCamera = false
        if installedResetRequest != resetRequest {
            let initialReset = !hasInstalledResetRequest
            installedResetRequest = resetRequest
            hasInstalledResetRequest = true
            if let installedMesh {
                fitCamera(installedMesh, scale: installedMesh.displayCoordinateScale, including: spatialPoints)
                if !initialReset {
                    explicitlyRefitCamera = true
                    publishCameraConfiguration()
                }
            }
        }
        if installedFramePlotRequest != framePlotRequest {
            let initialFrame = !hasInstalledFramePlotRequest
            installedFramePlotRequest = framePlotRequest
            hasInstalledFramePlotRequest = true
            if let installedMesh {
                fitCamera(installedMesh, scale: installedMesh.displayCoordinateScale, including: [])
                if !initialFrame {
                    explicitlyRefitCamera = true
                    publishCameraConfiguration()
                }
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
                let positions: [SCNVector3]
                if let installedPlotBoxBounds {
                    let transform = SpacePlotBoxCoordinateTransform(mathBounds: installedPlotBoxBounds, boxConfiguration: plotBoxConfiguration)
                    let clipping = SpacePlotBoxClippingBoundary(mathBounds: installedPlotBoxBounds)
                    positions = installedSpatialPoints.compactMap { point -> SCNVector3? in
                        let x = Double(point.definition.x.numerator) / Double(point.definition.x.denominator)
                        let y = Double(point.definition.y.numerator) / Double(point.definition.y.denominator)
                        let z = Double(point.definition.z.numerator) / Double(point.definition.z.denominator)
                        let mathPoint = SpacePoint3D(x: x, y: y, z: z)
                        guard clipping.contains(mathPoint) else { return nil }
                        let mapped = transform.scenePosition(for: mathPoint)
                        return SCNVector3(Float(mapped.x), Float(mapped.y), Float(mapped.z))
                    }
                } else {
                    let scale = installedMesh?.displayCoordinateScale ?? 1
                    positions = installedSpatialPoints.compactMap {
                        SpaceSpatialPointSceneOverlay.scenePosition(of: $0, displayScale: scale)
                    }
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

    private func makeCurveGeometry(
        _ mesh: SpaceParametricCurveMesh,
        preview: SpaceViewportCurvePreview?
    ) -> SCNGeometry {
        let sourceVertices = preview?.vertices ?? mesh.vertices
        let sourceIndices = preview?.segmentIndices ?? mesh.segmentIndices
        let vertices: [SCNVector3]
        var indices: [UInt32] = []
        if let installedPlotBoxBounds {
            let clipping = SpacePlotBoxClippingBoundary(mathBounds: installedPlotBoxBounds)
            let transform = SpacePlotBoxCoordinateTransform(
                mathBounds: installedPlotBoxBounds,
                boxConfiguration: plotBoxConfiguration
            )
            var mappedVertices: [SCNVector3] = []
            mappedVertices.reserveCapacity(sourceIndices.count)
            indices.reserveCapacity(sourceIndices.count)

            for offset in stride(from: 0, to: sourceIndices.count, by: 2) {
                guard offset + 1 < sourceIndices.count else { break }
                let i0 = Int(sourceIndices[offset])
                let i1 = Int(sourceIndices[offset + 1])
                guard sourceVertices.indices.contains(i0), sourceVertices.indices.contains(i1) else { continue }
                guard let (clippedA, clippedB) = clipping.clipSegment(sourceVertices[i0], sourceVertices[i1]) else {
                    continue
                }
                let p0 = transform.scenePosition(for: clippedA)
                let p1 = transform.scenePosition(for: clippedB)
                let base = UInt32(mappedVertices.count)
                mappedVertices.append(SCNVector3(Float(p0.x), Float(p0.y), Float(p0.z)))
                mappedVertices.append(SCNVector3(Float(p1.x), Float(p1.y), Float(p1.z)))
                indices.append(base)
                indices.append(base + 1)
            }
            vertices = mappedVertices
        } else {
            let scale = mesh.displayCoordinateScale
            vertices = sourceVertices.map { SCNVector3($0.x * scale, $0.z * scale, $0.y * scale) }
            indices = sourceIndices
        }
        let source = SCNGeometrySource(vertices: vertices)
        let indexData = indices.withUnsafeBufferPointer { Data(buffer: $0) }
        let lines = SCNGeometryElement(
            data: indexData,
            primitiveType: .line,
            primitiveCount: indices.count / 2,
            bytesPerIndex: MemoryLayout<UInt32>.size
        )
        let geometry = SCNGeometry(sources: [source], elements: [lines])
        let material = SCNMaterial()
        material.diffuse.contents = NSColor(calibratedRed: 0.22, green: 0.78, blue: 0.96, alpha: 1)
        material.emission.contents = NSColor(calibratedRed: 0.03, green: 0.16, blue: 0.2, alpha: 1)
        material.lightingModel = .constant
        geometry.materials = [material]
        return geometry
    }

    private func makeSelectedPointGeometry() -> SCNGeometry {
        let sphere = SCNSphere(radius: 0.12)
        let material = SCNMaterial()
        material.diffuse.contents = NSColor.systemYellow
        material.emission.contents = NSColor(calibratedRed: 0.35, green: 0.22, blue: 0, alpha: 1)
        material.lightingModel = .constant
        sphere.materials = [material]
        return sphere
    }

    private func makeReferenceGeometry(extent: Float, verticalExtent: Float) -> SCNNode {
        let root = SCNNode()
        let spacing = max(0.5, ceil(extent / 8))
        var gridVertices: [SCNVector3] = []
        var gridIndices: [UInt32] = []
        var coordinate = -extent
        while coordinate <= extent {
            let first = UInt32(gridVertices.count)
            gridVertices.append(SCNVector3(-extent, 0, coordinate))
            gridVertices.append(SCNVector3(extent, 0, coordinate))
            gridVertices.append(SCNVector3(coordinate, 0, -extent))
            gridVertices.append(SCNVector3(coordinate, 0, extent))
            gridIndices.append(contentsOf: [first, first + 1, first + 2, first + 3])
            coordinate += spacing
        }
        root.addChildNode(lineNode(
            vertices: gridVertices,
            indices: gridIndices,
            color: NSColor(calibratedWhite: 0.33, alpha: 0.65)
        ))
        root.addChildNode(lineNode(vertices: [SCNVector3(-extent, 0, 0), SCNVector3(extent, 0, 0)], indices: [0, 1], color: .systemRed))
        root.addChildNode(lineNode(vertices: [SCNVector3(0, 0, -extent), SCNVector3(0, 0, extent)], indices: [0, 1], color: .systemGreen))
        root.addChildNode(lineNode(vertices: [SCNVector3(0, -verticalExtent, 0), SCNVector3(0, verticalExtent, 0)], indices: [0, 1], color: .systemBlue))
        root.addChildNode(axisLabel("x", at: SCNVector3(extent + 0.2, 0, 0), color: .systemRed))
        root.addChildNode(axisLabel("y", at: SCNVector3(0, 0, extent + 0.2), color: .systemGreen))
        root.addChildNode(axisLabel("z", at: SCNVector3(0, verticalExtent + 0.2, 0), color: .systemBlue))
        return root
    }

    private func lineNode(vertices: [SCNVector3], indices: [UInt32], color: NSColor) -> SCNNode {
        let source = SCNGeometrySource(vertices: vertices)
        let data = indices.withUnsafeBufferPointer { Data(buffer: $0) }
        let lines = SCNGeometryElement(data: data, primitiveType: .line, primitiveCount: indices.count / 2, bytesPerIndex: MemoryLayout<UInt32>.size)
        let geometry = SCNGeometry(sources: [source], elements: [lines])
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.lightingModel = .constant
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }

    private func axisLabel(_ text: String, at position: SCNVector3, color: NSColor) -> SCNNode {
        let geometry = SCNText(string: text, extrusionDepth: 0.01)
        geometry.font = NSFont.systemFont(ofSize: 0.45, weight: .semibold)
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

    private func fitCamera(_ mesh: SpaceParametricCurveMesh, scale: Double,
                           including spatialPoints: [GeometrySpatialPoint<UUID>]) {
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
