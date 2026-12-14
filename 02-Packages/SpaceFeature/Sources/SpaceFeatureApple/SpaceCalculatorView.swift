import AppKit
import CanvasApple
import CanvasCore
import DocumentModel
import Formula
import Geometry
import Observation
import NumericalComputation
import ProductUIApple
import SceneKit
import SpaceFeature
import SwiftUI
import os

/// Explicit scalar surfaces `z = f(x, y)` in Space's Plane-style workspace.
public struct SpaceCalculatorView: View {
    @State private var model: SpaceSurfaceModel
    @State private var showsComparisonView = false
    @State private var standaloneMode: SpaceWorkspaceMode = .explicitSurface
    @State private var standaloneShowsObjects = true
    @State private var standaloneShowsInspector = false
    @State private var standaloneIsEditingFormula = false
    @State private var standaloneShowsKeyboard = true
    private let hostBindings: SpaceWorkspaceHostBindings?

    public init(pointStore: SpaceSpatialPointStore? = nil) {
        _model = State(initialValue: SpaceSurfaceModel(pointStore: pointStore ?? SpaceSpatialPointStore()))
        self.hostBindings = nil
    }

    init(pointStore: SpaceSpatialPointStore, hostBindings: SpaceWorkspaceHostBindings) {
        _model = State(initialValue: SpaceSurfaceModel(pointStore: pointStore))
        self.hostBindings = hostBindings
    }

    public var body: some View {
        SpaceWorkspaceShell(
            mode: .explicitSurface,
            hostMode: hostBindings?.$mode ?? $standaloneMode,
            showsObjects: hostBindings?.$showsObjects ?? $standaloneShowsObjects,
            showsInspector: hostBindings?.$showsInspector ?? $standaloneShowsInspector,
            showsComparisonView: $showsComparisonView,
            isEditingFormula: hostBindings?.$isEditingFormula ?? $standaloneIsEditingFormula,
            showsKeyboard: hostBindings?.$showsKeyboard ?? $standaloneShowsKeyboard,
            pointStore: model.pointStore,
            hasObjects: model.plottedDefinition != nil || !model.spatialPoints.isEmpty,
            isWorking: hostBindings?.isWorking ?? false,
            showsReferenceGeometry: model.showsReferenceGeometry,
            canFramePlot: model.mesh != nil,
            formulaSummary: model.expressionText,
            statusText: model.cameraStatus.isEmpty ? model.status : "\(model.status) · \(model.cameraStatus)",
            isError: model.isError || !model.cameraStatus.isEmpty,
            hasUnplottedChanges: model.hasUnplottedChanges,
            components: [],
            activeComponentID: nil,
            onSelectComponent: nil,
            formula: $model.expressionFormula,
            sourceText: $model.expressionText,
            onOpen: hostBindings?.onOpen ?? {},
            onSave: hostBindings?.onSave ?? {},
            onSaveAs: hostBindings?.onSaveAs ?? {},
            onFramePlot: { model.framePlot() },
            onResetView: { model.resetCamera() },
            onToggleReferenceGeometry: { model.showsReferenceGeometry.toggle() },
            onAddSpatialPoint: hostBindings?.onAddSpatialPoint ?? {},
            onUndo: hostBindings?.onUndo ?? { try? model.pointStore.undo() },
            onRedo: hostBindings?.onRedo ?? { try? model.pointStore.redo() },
            onSubmitFormula: model.plot,
            stageKeyboardTuple: hostBindings?.stageKeyboardTuple,
            draftRanges: [model.xDomainLowerText, model.xDomainUpperText, model.yDomainLowerText, model.yDomainUpperText]
        ) {
            SplitComparisonViewport(showsComparison: showsComparisonView) {
                surfaceViewport(
                    key: .explicitSurface,
                    accessibilityLabel: showsComparisonView
                        ? "Primary three-dimensional surface view"
                        : "Interactive three-dimensional surface plot",
                    showsViewActions: showsComparisonView
                )
            } secondary: {
                surfaceViewport(
                    key: .explicitSurfaceComparison,
                    accessibilityLabel: "Comparison three-dimensional surface view",
                    showsViewActions: true
                )
            }
        } objectsContent: {
            if model.plottedDefinition != nil {
                SpaceObjectRowView(
                    isVisible: model.isSurfaceVisible,
                    isSelected: true,
                    color: Color(red: 0.15, green: 0.62, blue: 0.91),
                    visibilityAccessibilityLabel: model.isSurfaceVisible ? "隐藏曲面" : "显示曲面",
                    components: [
                        SpaceObjectRowComponent(
                            id: "explicit-z",
                            label: "z =",
                            formula: model.expressionFormula,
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
                InspectorSection("定义域与网格") {
                    DomainRangeInputRow(
                        axis: "x",
                        lowerText: $model.xDomainLowerText,
                        upperText: $model.xDomainUpperText,
                        lowerAccessibilityLabel: "Surface x minimum",
                        upperAccessibilityLabel: "Surface x maximum",
                        onSubmit: model.plot
                    )
                    DomainRangeInputRow(
                        axis: "y",
                        lowerText: $model.yDomainLowerText,
                        upperText: $model.yDomainUpperText,
                        lowerAccessibilityLabel: "Surface y minimum",
                        upperAccessibilityLabel: "Surface y maximum",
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
                        Text("x").foregroundStyle(.secondary)
                        TextField("x", text: $model.probeXText)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Evaluation x coordinate")
                            .onSubmit(model.evaluatePoint)
                        Text("y").foregroundStyle(.secondary)
                        TextField("y", text: $model.probeYText)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Evaluation y coordinate")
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
                        .accessibilityLabel("Point evaluation result: \(model.pointStatus)")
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
                    Toggle("双视图对比", isOn: $showsComparisonView)
                        .font(.callout)

                    HStack(spacing: 8) {
                        Button("居中图形") { model.framePlot() }
                            .disabled(model.mesh == nil)
                        Button("重置视角") { model.resetCamera() }
                    }
                    .controlSize(.small)

                    SpaceCameraControls(canFrameSpatialPoints: !model.spatialPoints.isEmpty) { action in
                        model.adjustCamera(action, for: .explicitSurface)
                    }
                }
            }
        }
        .navigationTitle("Space")
        .task { model.restoreOrPlot() }
    }

    private func surfaceViewport(
        key: SpaceCameraViewKey,
        accessibilityLabel: String,
        showsViewActions: Bool
    ) -> some View {
        let domainChanged: ((SpaceViewportSamplingDomain?, ContinuousClock.Instant) -> Void)? = key == .explicitSurface
            ? { domain, eventInstant in model.updateViewportSamplingDomain(domain, eventInstant: eventInstant) }
            : nil
        return VStack(spacing: 0) {
            if showsViewActions {
                HStack(spacing: 8) {
                    Text(key == .explicitSurface ? "Primary view" : "Second view")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Button("Frame Plot") { model.framePlot(for: key) }
                        .disabled(model.mesh == nil)
                    Button("Reset View") { model.resetCamera(for: key) }
                        .disabled(model.mesh == nil)
                }
                .controlSize(.small)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
            }
            SpaceSceneView(
                mesh: model.isSurfaceVisible ? model.mesh : nil,
                selectedPoint: model.isSurfaceVisible ? model.selectedPoint : nil,
                spatialPoints: model.spatialPoints,
                plotBoxMathBounds: model.plotBoxMathBounds,
                pointMoveConstraint: model.pointStore.pointMoveConstraint,
                pointMoveModeEnabled: model.pointStore.pointMoveModeEnabled,
                documentRevision: model.pointStore.documentRevision,
                resetRequest: model.cameraResetRequest(for: key),
                framePlotRequest: model.framePlotRequest(for: key),
                cameraCommand: model.cameraCommand(for: key),
                showsReferenceGeometry: model.showsReferenceGeometry,
                cameraConfiguration: model.cameraConfiguration(for: key),
                onCameraConfigurationChange: { model.acceptCameraConfiguration($0, for: key) },
                viewportPreview: key == .explicitSurface ? model.viewportPreview : nil,
                onViewportSamplingDomainChange: domainChanged,
                onSpatialPointMoveCommit: model.pointStore.commitSpatialPointMove,
                onSpatialPointMoveFailure: model.pointStore.reportSpatialPointMoveFailure,
                onPlotBoxMathPan: model.panPlotBox,
                onPlotBoxMathZoom: model.zoomPlotBox
            )
            .accessibilityLabel(accessibilityLabel)
        }
    }
}
@MainActor
@Observable
private final class SpaceSurfaceModel {
    private static let viewportResampleCoalescingDelay: Duration = .milliseconds(16)

    var expressionText = ""
    var expressionFormula = try! Formula(content: [])
    var xDomainLowerText = "-3"
    var xDomainUpperText = "3"
    var yDomainLowerText = "-3"
    var yDomainUpperText = "3"
    var subdivisions = 40
    private var currentDefinitionID: UUID?
    var showsReferenceGeometry = true
    var isSurfaceVisible = true
    var plotBoxMathBounds = SpacePlotBoxMathBounds(xRange: -3...3, yRange: -3...3, zRange: -3...3)
    private(set) var mesh: SpaceSurfaceMesh?
    private(set) var viewportPreview: SpaceViewportSurfacePreview?
    /// View-domain freshness only; this does not certify mathematical coverage or error.
    private(set) var viewportPreviewFreshness = SpaceViewportPreviewFreshness()
    private var plottedXDomain: ClosedRange<Double>?
    private var plottedYDomain: ClosedRange<Double>?
    private(set) var status = "请输入 z = f(x, y) 公式开始绘图"
    private(set) var isError = false
    private(set) var isSampling = false
    private var cameraResetRequests: [SpaceCameraViewKey: UUID]
    private var framePlotRequests: [SpaceCameraViewKey: UUID]
    private var cameraCommands: [SpaceCameraViewKey: SpaceCameraCommand] = [:]
    private let comparisonCameraSeed = SpaceCameraCommand(identity: UUID(), action: .orbitUp)
    var probeXText = "0"
    var probeYText = "0"
    private(set) var pointStatus = "Enter x and y to inspect a point on the plotted surface."
    private(set) var pointIsError = false
    private(set) var plottedDefinition: SpaceSurfaceExpression?
    private(set) var selectedPoint: SpacePoint3D?
    let pointStore: SpaceSpatialPointStore
    private(set) var cameraStatus = ""
    var spatialPoints: [GeometrySpatialPoint<UUID>] { pointStore.points }

    func panPlotBox(deltaPixels: SIMD2<Double>) {
        plotBoxMathBounds.pan(deltaNormalized: SIMD3(-deltaPixels.x * 0.004, deltaPixels.y * 0.004, 0))
    }

    func zoomPlotBox(factor: Double) {
        plotBoxMathBounds.zoom(factor: factor)
    }

    func resetPlotBoxBounds() {
        plotBoxMathBounds = SpacePlotBoxMathBounds(xRange: -3...3, yRange: -3...3, zRange: -3...3)
    }

    private var requestGate = SpacePlotRequestGate()
    @ObservationIgnored private var viewportRequestGate = SpacePlotRequestGate()
    @ObservationIgnored private var viewportSamplingTask: Task<Void, Never>?
    @ObservationIgnored private var lastViewportDomain: SpaceViewportSamplingDomain?
    @ObservationIgnored private var hasReceivedViewportDomain = false
    @ObservationIgnored private var viewportCoalescedRequestCount = 0
    @ObservationIgnored private var viewportCancelledRequestCount = 0
    @ObservationIgnored private var viewportStaleResultCount = 0
    @ObservationIgnored private var viewportReusedResultCount = 0
    @ObservationIgnored private var viewportResampledResultCount = 0
    @ObservationIgnored private var viewportSampleCache: (mesh: SpaceSurfaceMesh, domain: SpaceViewportSamplingDomain)?
    @ObservationIgnored private let viewportDiagnostics = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "eMathica",
        category: "SpaceViewportSampling"
    )

    init(pointStore: SpaceSpatialPointStore) {
        self.pointStore = pointStore
        cameraResetRequests = Dictionary(uniqueKeysWithValues: SpaceCameraViewKey.allCases.map { ($0, UUID()) })
        framePlotRequests = Dictionary(uniqueKeysWithValues: SpaceCameraViewKey.allCases.map { ($0, UUID()) })
    }

    isolated deinit {
        viewportSamplingTask?.cancel()
        requestGate.cancel()
        viewportRequestGate.cancel()
    }

    var hasUnplottedChanges: Bool {
        guard mesh != nil else { return false }
        let xLower = try? SpaceFormulaRealParser.parseFiniteConstant(xDomainLowerText)
        let xUpper = try? SpaceFormulaRealParser.parseFiniteConstant(xDomainUpperText)
        let yLower = try? SpaceFormulaRealParser.parseFiniteConstant(yDomainLowerText)
        let yUpper = try? SpaceFormulaRealParser.parseFiniteConstant(yDomainUpperText)
        return plottedDefinition?.formula.content != expressionFormula.content
            || expressionText != SpaceFormulaInfixDescription.make(from: expressionFormula)
            || plottedXDomain?.lowerBound != xLower
            || plottedXDomain?.upperBound != xUpper
            || plottedYDomain?.lowerBound != yLower
            || plottedYDomain?.upperBound != yUpper
            || mesh?.gridSideLength != subdivisions + 1
    }

    func updateViewportSamplingDomain(
        _ domain: SpaceViewportSamplingDomain?, eventInstant: ContinuousClock.Instant
    ) {
        guard !hasReceivedViewportDomain || domain != lastViewportDomain else { return }
        hasReceivedViewportDomain = true
        lastViewportDomain = domain
        guard let domain else {
            _ = viewportRequestGate.begin()
            if viewportSamplingTask != nil {
                viewportCancelledRequestCount += 1
                viewportDiagnostics.debug("viewport request cancelled; total=\(self.viewportCancelledRequestCount)")
            }
            viewportSamplingTask?.cancel()
            viewportSamplingTask = nil
            viewportPreviewFreshness.requestStarted(retainingCandidate: viewportPreview != nil)
            return
        }
        startViewportPreviewSampling(in: domain, eventInstant: eventInstant)
    }

    private func startViewportPreviewSampling(
        in domain: SpaceViewportSamplingDomain, eventInstant: ContinuousClock.Instant
    ) {
        guard let definition = plottedDefinition,
              let xDomain = plottedXDomain, let yDomain = plottedYDomain else { return }
        if viewportSamplingTask != nil {
            viewportCoalescedRequestCount += 1
            viewportCancelledRequestCount += 1
            viewportDiagnostics.debug(
                "viewport request coalesced/cancelled; coalesced=\(self.viewportCoalescedRequestCount), cancelled=\(self.viewportCancelledRequestCount)"
            )
        }
        let generation = viewportRequestGate.begin()
        guard let cancellation = viewportRequestGate.cancellation(for: generation) else { return }
        viewportSamplingTask?.cancel()
        viewportSamplingTask = nil
        viewportPreviewFreshness.requestStarted(retainingCandidate: viewportPreview != nil)
        guard let window = domain.parameterWindow(xDomain: xDomain, yDomain: yDomain) else {
            viewportPreview = SpaceViewportSurfacePreview(identity: UUID(), vertices: [], triangleIndices: [])
            viewportPreviewFreshness.candidateAccepted()
            viewportSamplingTask = nil
            return
        }
        let cached = viewportSampleCache
        let authoredSubdivisions = min(max(mesh?.gridSideLength ?? self.subdivisions + 1, 4) - 1, 256)
        let subdivisions = SpaceViewportSampleReuse.requestedSubdivisions(
            authoredSubdivisions: authoredSubdivisions,
            cachedMesh: cached?.mesh,
            sampledFor: cached?.domain,
            current: domain
        )
        let identity = mesh?.identity ?? UUID()
        let reusable: SpaceSurfaceMesh? = cached.flatMap { cached in
            guard let visibleWindow = domain.targetParameterWindow(xDomain: xDomain, yDomain: yDomain) else {
                return nil
            }
            return SpaceViewportSampleReuse.canReuse(
                cached.mesh, sampledFor: cached.domain, current: domain, requiredWindow: visibleWindow,
                requiredSubdivisions: subdivisions
            )
                ? cached.mesh : nil
        }
        if reusable != nil { viewportReusedResultCount += 1 } else { viewportResampledResultCount += 1 }
        viewportSamplingTask = Task { [weak self] in
            let coalescingDelay = reusable == nil ? Self.viewportResampleCoalescingDelay : .zero
            do { try await Task.sleep(for: coalescingDelay) } catch { return }
            let requestStart = ContinuousClock.now
            let eventToStart = eventInstant.duration(to: requestStart)
            do {
                let measured = try await Task.detached(priority: .userInitiated) {
                    let sampleStart = ContinuousClock.now
                    let sampled: SpaceSurfaceMesh
                    if let reusable {
                        sampled = reusable
                    } else {
                        sampled = try SpaceSurfaceSampler().sample(
                            definition, xDomain: window.x, yDomain: window.y,
                            subdivisions: subdivisions, identity: identity, cancellation: cancellation
                        )
                    }
                    let sampleDuration = sampleStart.duration(to: ContinuousClock.now)
                    let clipStart = ContinuousClock.now
                    let candidate = SpaceViewportSurfacePreview.make(
                        from: sampled, clippedTo: domain, cancellation: cancellation
                    )
                    let clipDuration = clipStart.duration(to: ContinuousClock.now)
                    return (sampled, candidate, sampleDuration, clipDuration)
                }.value
                guard let self else { return }
                guard let candidate = measured.1,
                      self.viewportRequestGate.accepts(generation) else {
                    self.viewportStaleResultCount += 1
                    self.viewportDiagnostics.debug("viewport stale/cancelled result discarded; total=\(self.viewportStaleResultCount)")
                    return
                }
                self.viewportPreview = candidate
                self.viewportPreviewFreshness.candidateAccepted()
                if reusable == nil {
                    self.viewportSampleCache = (measured.0, domain)
                }
                let evaluationSide = subdivisions + 1
                let elapsed = requestStart.duration(to: ContinuousClock.now)
                self.viewportDiagnostics.notice(
                    "viewport request complete; reused=\(reusable != nil, privacy: .public), event_to_start_ms=\(Self.milliseconds(eventToStart), privacy: .public), sample_ms=\(Self.milliseconds(measured.2), privacy: .public), clip_ms=\(Self.milliseconds(measured.3), privacy: .public), total_ms=\(Self.milliseconds(elapsed), privacy: .public), evaluations=\(reusable == nil ? evaluationSide * evaluationSide : 0, privacy: .public), source_vertices=\(measured.0.vertices.count, privacy: .public), source_triangles=\(measured.0.triangleCount, privacy: .public), output_vertices=\(candidate.vertices.count, privacy: .public), output_triangles=\(candidate.triangleIndices.count / 3, privacy: .public), reused_total=\(self.viewportReusedResultCount, privacy: .public), resampled_total=\(self.viewportResampledResultCount, privacy: .public), coalesced=\(self.viewportCoalescedRequestCount, privacy: .public), cancelled=\(self.viewportCancelledRequestCount, privacy: .public), stale=\(self.viewportStaleResultCount, privacy: .public)"
                )
                self.viewportSamplingTask = nil
            } catch {
                // Preserve the last display candidate; it is tracked as stale while a newer view is pending.
                guard let self else { return }
                if self.viewportRequestGate.accepts(generation) {
                    self.viewportDiagnostics.error("viewport request failed: \(String(describing: error), privacy: .public)")
                    self.viewportSamplingTask = nil
                }
            }
        }
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
    }

    func cameraConfiguration(for key: SpaceCameraViewKey) -> CanvasCameraConfiguration3D? {
        pointStore.cameraConfiguration(for: key)
    }

    func cameraResetRequest(for key: SpaceCameraViewKey) -> UUID {
        cameraResetRequests[key, default: UUID()]
    }

    func framePlotRequest(for key: SpaceCameraViewKey) -> UUID {
        framePlotRequests[key, default: UUID()]
    }

    func cameraCommand(for key: SpaceCameraViewKey) -> SpaceCameraCommand? {
        if let cameraCommand = cameraCommands[key] { return cameraCommand }
        guard key == .explicitSurfaceComparison,
              cameraConfiguration(for: key) == nil,
              mesh != nil else { return nil }
        return comparisonCameraSeed
    }

    func resetCamera(for key: SpaceCameraViewKey = .explicitSurface) {
        cameraResetRequests[key] = UUID()
    }

    func framePlot(for key: SpaceCameraViewKey = .explicitSurface) {
        framePlotRequests[key] = UUID()
    }

    func acceptCameraConfiguration(
        _ configuration: CanvasCameraConfiguration3D,
        for key: SpaceCameraViewKey = .explicitSurface
    ) {
        do {
            try pointStore.setCameraConfiguration(configuration, for: key)
            cameraCommands[key] = nil
            cameraStatus = ""
        } catch {
            cameraStatus = "Camera state not saved: \(error)"
        }
    }

    func adjustCamera(_ action: SpaceCameraAction, for key: SpaceCameraViewKey = .explicitSurface) {
        cameraCommands[key] = SpaceCameraCommand(identity: UUID(), action: action)
    }

    func evaluatePoint() {
        let x: Double
        let y: Double
        do {
            x = try SpaceFormulaRealParser.parseFiniteConstant(probeXText)
            y = try SpaceFormulaRealParser.parseFiniteConstant(probeYText)
        } catch {
            selectedPoint = nil
            pointStatus = String(describing: error)
            pointIsError = true
            return
        }
        guard let plottedDefinition else {
            selectedPoint = nil
            pointStatus = "Plot a valid surface first."
            pointIsError = true
            return
        }
        switch plottedDefinition.evaluate(xValue: x, yValue: y) {
        case .value(let z):
            selectedPoint = SpacePoint3D(x: x, y: y, z: z)
            pointStatus = "Approx. z = \(String(format: "%.8g", z)) at (\(String(format: "%.8g", x)), \(String(format: "%.8g", y))) on \(plottedDefinition.sourceText)"
            pointIsError = false
        case .undefined(let reason):
            selectedPoint = nil
            let explanation: String = switch reason {
            case .divisionByZero: "division by zero"
            case .negativeSquareRoot: "negative square root"
            case .nonRealPower: "non-real power"
            case .nonPositiveNaturalLogarithm: "natural logarithm requires a positive value"
            case .invalidRealLogarithmBase: "logarithm base must be positive and different from one"
            case .nonPositiveLogarithmArgument: "logarithm argument must be positive"
            }
            pointStatus = "Undefined here (\(explanation))."
            pointIsError = true
        case .unsupported(let reason):
            selectedPoint = nil
            switch reason {
            case .missingSymbolBinding:
                pointStatus = "Cannot evaluate: a symbol value is missing."
            case .zeroToZeroPowerSemanticsUnresolved:
                pointStatus = "Cannot evaluate 0^0: semantics are unresolved."
            }
            pointIsError = true
        case .numericalFailure:
            selectedPoint = nil
            pointStatus = "Numerical failure at this point."
            pointIsError = true
        case .budgetExceeded:
            selectedPoint = nil
            pointStatus = "Evaluation budget exceeded."
            pointIsError = true
        }
    }

    func plot() {
        plot(persist: true)
    }

    func restoreOrPlot() {
        guard let document = pointStore.explicitSurfaceDocument else {
            status = "请输入 z = f(x, y) 公式开始绘图"
            isError = false
            return
        }
        guard let xLower = SpaceFormulaInfixDescription.make(from: document.xLowerFormula),
              let xUpper = SpaceFormulaInfixDescription.make(from: document.xUpperFormula),
              let yLower = SpaceFormulaInfixDescription.make(from: document.yLowerFormula),
              let yUpper = SpaceFormulaInfixDescription.make(from: document.yUpperFormula) else {
            status = "Saved surface formula cannot be displayed by the current Formula editor."
            isError = true
            return
        }
        expressionFormula = document.formula
        expressionText = SpaceParametricCurveNotationProjection.coordinate(document.formula) ?? "结构化公式"
        xDomainLowerText = xLower
        xDomainUpperText = xUpper
        yDomainLowerText = yLower
        yDomainUpperText = yUpper
        subdivisions = document.subdivisions
        currentDefinitionID = document.id
        plot(persist: false, identity: document.id)
    }

    private func plot(persist: Bool, identity: UUID? = nil) {
        viewportSamplingTask?.cancel()
        viewportSamplingTask = nil
        viewportPreview = nil
        viewportPreviewFreshness.clear()
        _ = viewportRequestGate.begin()
        let requestGeneration = requestGate.begin()
        guard let cancellation = requestGate.cancellation(for: requestGeneration) else { return }
        let source = expressionText
        let xLower: Double
        let xUpper: Double
        let yLower: Double
        let yUpper: Double
        do {
            xLower = try SpaceFormulaRealParser.parseFiniteConstant(xDomainLowerText)
            xUpper = try SpaceFormulaRealParser.parseFiniteConstant(xDomainUpperText)
            yLower = try SpaceFormulaRealParser.parseFiniteConstant(yDomainLowerText)
            yUpper = try SpaceFormulaRealParser.parseFiniteConstant(yDomainUpperText)
        } catch {
            isSampling = false
            status = String(describing: error)
            isError = true
            return
        }
        guard Self.isValid(lower: xLower, upper: xUpper),
              Self.isValid(lower: yLower, upper: yUpper) else {
            isSampling = false
            status = "Enter finite, increasing x and y domains."
            isError = true
            return
        }
        let xDomain = xLower...xUpper
        let yDomain = yLower...yUpper
        let requestedSubdivisions = subdivisions
        let definition: SpaceSurfaceExpression
        do {
            definition = try SpaceSurfaceExpressionParser.parse(expressionFormula, sourceText: source)
        } catch {
            isSampling = false
            status = String(describing: error)
            isError = true
            return
        }

        let parameterFormulas: [Formula]
        do {
            parameterFormulas = [
                try SpaceFormulaRealParser.parseFormula(xDomainLowerText),
                try SpaceFormulaRealParser.parseFormula(xDomainUpperText),
                try SpaceFormulaRealParser.parseFormula(yDomainLowerText),
                try SpaceFormulaRealParser.parseFormula(yDomainUpperText),
            ]
        } catch {
            isSampling = false
            status = String(describing: error)
            isError = true
            return
        }
        let definitionID = identity ?? currentDefinitionID ?? pointStore.explicitSurfaceDocument?.id ?? UUID()
        let savedDefinition: SpaceExplicitSurfaceDocument?
        if persist {
            do {
                savedDefinition = try SpaceExplicitSurfaceDocument(
                    id: definitionID,
                    formula: definition.formula,
                    xLowerFormula: parameterFormulas[0], xUpperFormula: parameterFormulas[1],
                    yLowerFormula: parameterFormulas[2], yUpperFormula: parameterFormulas[3],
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
        status = "Sampling z = \(source)…"
        let authorStore = pointStore
        let pending = persist ? authorStore.beginAuthoredPlot() : nil
        Task { [weak self] in
            defer { if let pending { authorStore.finishAuthoredPlot(pending) } }
            do {
                let sampledResult = try await Task.detached(priority: .userInitiated) { () throws -> (mesh: SpaceSurfaceMesh, displayDiagnostic: String?) in
                    let mesh = try SpaceSurfaceSampler().sample(
                        definition,
                        xDomain: xDomain,
                        yDomain: yDomain,
                        subdivisions: requestedSubdivisions,
                        identity: definitionID,
                        cancellation: cancellation
                    )
                    return (mesh, SpaceSurfaceSceneRepresentability.diagnostic(for: mesh))
                }.value
                guard let self, self.requestGate.accepts(requestGeneration) else { return }
                if let diagnostic = sampledResult.displayDiagnostic {
                    status = diagnostic
                    isError = true
                    isSampling = false
                    return
                }
                let sampled = sampledResult.mesh
                var persistenceFailure: String?
                if let savedDefinition {
                    do {
                        try pointStore.replaceExplicitSurfaceDocument(savedDefinition)
                        currentDefinitionID = savedDefinition.id
                    } catch {
                        persistenceFailure = "Surface plotted, but its definition could not be saved: \(error)"
                    }
                }
                viewportSampleCache = nil
                mesh = sampled
                plottedDefinition = definition
                plottedXDomain = xDomain
                plottedYDomain = yDomain
                if let lastViewportDomain {
                    startViewportPreviewSampling(in: lastViewportDomain, eventInstant: ContinuousClock.now)
                }
                selectedPoint = nil
                pointStatus = "Enter x and y to inspect a point on the plotted surface."
                pointIsError = false
                let heightScale = sampled.displayHeightScale
                let scaleNote = heightScale < 1 ? " · z display ×\(String(format: "%.2e", heightScale))" : ""
                let expectedSamples = sampled.gridSideLength * sampled.gridSideLength
                let coverage = SpaceSamplingStatusDescription.coverage(
                    omitted: sampled.omittedGridPoints,
                    expected: expectedSamples,
                    gaps: "cells touching undefined samples left open"
                )
                let plotStatus = "\(requestedSubdivisions)×\(requestedSubdivisions) grid · \(sampled.triangleCount.formatted()) triangles · \(coverage)\(scaleNote)"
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

    private static func isValid(lower: Double, upper: Double) -> Bool {
        lower.isFinite
            && upper.isFinite
            && lower < upper
    }
}

private struct SpaceSceneView: NSViewRepresentable {
    @Environment(\.spaceFormulaDraftPreview) private var draftPreview
    let mesh: SpaceSurfaceMesh?
    let selectedPoint: SpacePoint3D?
    let spatialPoints: [GeometrySpatialPoint<UUID>]
    let plotBoxMathBounds: SpacePlotBoxMathBounds
    let pointMoveConstraint: SpatialPointMoveConstraint?
    let pointMoveModeEnabled: Bool
    let documentRevision: DocumentRevision
    let resetRequest: UUID
    let framePlotRequest: UUID
    let cameraCommand: SpaceCameraCommand?
    let showsReferenceGeometry: Bool
    let cameraConfiguration: CanvasCameraConfiguration3D?
    let onCameraConfigurationChange: (CanvasCameraConfiguration3D) -> Void
    let viewportPreview: SpaceViewportSurfacePreview?
    let onViewportSamplingDomainChange: ((SpaceViewportSamplingDomain?, ContinuousClock.Instant) -> Void)?
    let onSpatialPointMoveCommit: (UUID, SpatialPoint3D, SpatialPoint3DErrorRadius?, SpatialPointMoveConstraint, DocumentRevision) -> Bool
    let onSpatialPointMoveFailure: (String) -> Void
    let onPlotBoxMathPan: (SIMD2<Double>) -> Void
    let onPlotBoxMathZoom: (Double) -> Void

    func makeCoordinator() -> SpaceSceneCoordinator {
        SpaceSceneCoordinator()
    }

    func makeNSView(context: Context) -> SpaceControlledSceneView {
        let view = SpaceControlledSceneView()
        view.scene = context.coordinator.scene
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.applyCalculatorBackground(CalculatorCanvasPalette.background(isDark: context.environment.colorScheme == .dark))
        view.antialiasingMode = .multisampling4X
        context.coordinator.connectCamera(to: view)
        context.coordinator.connectPointMovement(
            to: view,
            constraint: pointMoveConstraint,
            enabled: pointMoveModeEnabled,
            documentRevision: documentRevision,
            onCommit: onSpatialPointMoveCommit,
            onFailure: onSpatialPointMoveFailure
        )
        view.onCameraConfigurationChange = onCameraConfigurationChange
        view.onViewportSamplingDomainChange = onViewportSamplingDomainChange
        view.onPlotBoxMathPan = onPlotBoxMathPan
        view.onPlotBoxMathZoom = onPlotBoxMathZoom
        context.coordinator.install(mesh, selectedPoint: selectedPoint, spatialPoints: spatialPoints,
                                    plotBoxMathBounds: plotBoxMathBounds,
                                    resetRequest: resetRequest, framePlotRequest: framePlotRequest,
                                    cameraCommand: cameraCommand,
                                    showsReferenceGeometry: showsReferenceGeometry,
                                    cameraConfiguration: cameraConfiguration,
                                    onCameraConfigurationChange: onCameraConfigurationChange,
                                    viewportPreview: viewportPreview)
        context.coordinator.refreshSamplingDomain(on: view)
        view.installFormulaDraftPreview(draftPreview, bounds: plotBoxMathBounds)
        return view
    }

    func updateNSView(_ view: SpaceControlledSceneView, context: Context) {
        view.applyCalculatorBackground(CalculatorCanvasPalette.background(isDark: context.environment.colorScheme == .dark))
        view.onCameraConfigurationChange = onCameraConfigurationChange
        view.onViewportSamplingDomainChange = onViewportSamplingDomainChange
        view.onPlotBoxMathPan = onPlotBoxMathPan
        view.onPlotBoxMathZoom = onPlotBoxMathZoom
        context.coordinator.connectPointMovement(
            to: view,
            constraint: pointMoveConstraint,
            enabled: pointMoveModeEnabled,
            documentRevision: documentRevision,
            onCommit: onSpatialPointMoveCommit,
            onFailure: onSpatialPointMoveFailure
        )
        context.coordinator.install(mesh, selectedPoint: selectedPoint, spatialPoints: spatialPoints,
                                    plotBoxMathBounds: plotBoxMathBounds,
                                    resetRequest: resetRequest, framePlotRequest: framePlotRequest,
                                    cameraCommand: cameraCommand,
                                    showsReferenceGeometry: showsReferenceGeometry,
                                    cameraConfiguration: cameraConfiguration,
                                    onCameraConfigurationChange: onCameraConfigurationChange,
                                    viewportPreview: viewportPreview)
        context.coordinator.refreshSamplingDomain(on: view)
        view.installFormulaDraftPreview(draftPreview, bounds: plotBoxMathBounds)
    }
}

enum SpaceSceneGeometry {
    static let normalDataStride = 3 * MemoryLayout<Float>.size

    static func normalSource(data: Data, vectorCount: Int) -> SCNGeometrySource {
        SCNGeometrySource(
            data: data, semantic: .normal, vectorCount: vectorCount,
            usesFloatComponents: true, componentsPerVector: 3,
            bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0,
            dataStride: normalDataStride
        )
    }

    static func normalData(
        vertices: [SCNVector3], indices: [UInt32], cancellation: SpaceSamplingCancellation? = nil
    ) -> Data? {
        var accumulated = Array(repeating: SCNVector3Zero, count: vertices.count)
        for offset in stride(from: 0, to: indices.count, by: 3) {
            if offset.isMultiple(of: 3_072), cancellation?.isCancelled == true { return nil }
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
        let normals = accumulated.map { normal in
            let length = sqrt(normal.x * normal.x + normal.y * normal.y + normal.z * normal.z)
            guard length.isFinite, length > 0 else { return SCNVector3(0, 1, 0) }
            return SCNVector3(normal.x / length, normal.y / length, normal.z / length)
        }
        let components = normals.flatMap { [Float($0.x), Float($0.y), Float($0.z)] }
        return components.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    private static func add(_ lhs: SCNVector3, _ rhs: SCNVector3) -> SCNVector3 {
        SCNVector3(lhs.x + rhs.x, lhs.y + rhs.y, lhs.z + rhs.z)
    }
}

@MainActor
final class SpaceSceneCoordinator {
    let scene = SCNScene()
    private let surfaceNode = SCNNode()
    private let selectedPointNode = SCNNode()
    private let spatialPointsNode = SCNNode()
    private var installedSpatialPointNodes: [UUID: SCNNode] = [:]
    private var referenceNode: SCNNode?
    private let cameraTarget = SCNNode()
    private let cameraNode = SpaceCameraNode()
    private lazy var sceneOverview = SpaceSceneOverviewController(scene: scene)
    private var sceneOverviewMeshBounds = SpaceSceneOverviewMeshBoundsCache()
    private var installedMeshIdentity: UUID?
    private var installedMeshRevision: UUID?
    private var installedMesh: SpaceSurfaceMesh?
    private var installedViewportPreview: SpaceViewportSurfacePreview?
    private var installedSpatialPoints: [GeometrySpatialPoint<UUID>] = []
    private var installedResetRequest: UUID?
    private var installedFramePlotRequest: UUID?
    private var installedCameraCommand: UUID?
    private var cameraConfigurationEchoGate = SpaceCameraConfigurationEchoGate()
    private var hasInstalledFramePlotRequest = false
    private var installedHeightScale = 1.0
    private var installedDisplayExtent = 1.0
    private var installedPlotBoxBounds: SpacePlotBoxMathBounds?
    private var installedShowsReferenceGeometry = true
    private let plotBoxConfiguration = SpacePlotBoxConfiguration.default
    private var hasInstalledResetRequest = false
    private var onCameraConfigurationChange: ((CanvasCameraConfiguration3D) -> Void)?
    private var pointMoveConstraint: SpatialPointMoveConstraint?
    private var documentRevision = DocumentRevision.initial
    private var onSpatialPointMoveCommit: ((UUID, SpatialPoint3D, SpatialPoint3DErrorRadius?, SpatialPointMoveConstraint, DocumentRevision) -> Bool)?
    private var onSpatialPointMoveFailure: ((String) -> Void)?
    private var activePointDrag: ActiveSpatialPointDrag?
    private let viewportInstallDiagnostics = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "eMathica",
        category: "SpaceViewportSampling"
    )

    private struct ActiveSpatialPointDrag {
        let id: UUID
        let originalScenePosition: SCNVector3
        let constraint: SpatialPointMoveConstraint
        let constraintPlane: SpatialPlane3D
        let heightScale: Double
        let documentRevision: DocumentRevision
        var hasMoved = false
    }

    init() {
        scene.rootNode.addChildNode(surfaceNode)
        scene.rootNode.addChildNode(selectedPointNode)
        scene.rootNode.addChildNode(spatialPointsNode)
        addCamera(to: scene.rootNode)
    }

    func connectCamera(to view: SpaceControlledSceneView) {
        view.connect(cameraNode: cameraNode, target: cameraTarget)
        sceneOverview.connect(to: view)
    }

    func refreshSamplingDomain(on view: SpaceControlledSceneView) {
        view.samplingDomainSceneAxisScale = SIMD3(1, installedHeightScale, 1)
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
        pointMoveConstraint = constraint
        self.documentRevision = documentRevision
        onSpatialPointMoveCommit = onCommit
        onSpatialPointMoveFailure = onFailure
        view.spatialPointMoveModeEnabled = enabled && constraint != nil
        view.onSpatialPointDrag = { [weak self] sceneView, phase, location in
            self?.handlePointDrag(in: sceneView, phase: phase, location: location) ?? false
        }
        if !view.spatialPointMoveModeEnabled {
            restoreActivePointDrag()
        }
    }

    private func handlePointDrag(
        in view: SpaceControlledSceneView,
        phase: SpaceSpatialPointDragPhase,
        location: NSPoint
    ) -> Bool {
        switch phase {
        case .began:
            guard let pointID = spatialPointID(at: location, in: view),
                  let node = installedSpatialPointNodes[pointID] else {
                onSpatialPointMoveFailure?("drag directly from a shared point marker.")
                return false
            }
            guard let constraint = pointMoveConstraint else {
                onSpatialPointMoveFailure?("choose an XY, XZ, or YZ constraint plane first.")
                return false
            }
            guard installedHeightScale.isFinite, installedHeightScale > 0,
                  let anchor = SpatialPoint3D(
                    x: Double(node.position.x), y: Double(node.position.y), z: Double(node.position.z)
                  ),
                  let constraintPlane = SpaceSpatialPointDragConstraintPlane.make(
                    through: anchor, constraint: constraint
                  ) else {
                onSpatialPointMoveFailure?("the selected spatial constraint is unavailable.")
                return false
            }
            activePointDrag = ActiveSpatialPointDrag(
                id: pointID,
                originalScenePosition: node.position,
                constraint: constraint,
                constraintPlane: constraintPlane,
                heightScale: installedHeightScale,
                documentRevision: documentRevision
            )
            return true
        case .changed:
            guard var active = activePointDrag else { return false }
            active.hasMoved = true
            activePointDrag = active
            guard case let .success(intersection) = pointMoveIntersection(at: location, in: view, drag: active) else {
                installedSpatialPointNodes[active.id]?.position = active.originalScenePosition
                return true
            }
            installedSpatialPointNodes[active.id]?.position = intersection.scenePoint
            activePointDrag = active
            return true
        case .ended:
            guard let active = activePointDrag else { return false }
            defer { activePointDrag = nil }
            guard active.hasMoved else {
                installedSpatialPointNodes[active.id]?.position = active.originalScenePosition
                return true
            }
            let intersection: (scenePoint: SCNVector3, mathPoint: SpatialPoint3D, mathErrorRadius: SpatialPoint3DErrorRadius?)
            switch pointMoveIntersection(at: location, in: view, drag: active) {
            case .success(let hit): intersection = hit
            case .failure(let failure):
                onSpatialPointMoveFailure?(failure.message)
                installedSpatialPointNodes[active.id]?.position = active.originalScenePosition
                return true
            }
            guard let onCommit = onSpatialPointMoveCommit,
                  onCommit(active.id, intersection.mathPoint, intersection.mathErrorRadius, active.constraint, active.documentRevision) else {
                installedSpatialPointNodes[active.id]?.position = active.originalScenePosition
                return true
            }
            return true
        }
    }

    private func spatialPointID(at location: NSPoint, in view: SpaceControlledSceneView) -> UUID? {
        let hits = view.hitTest(location, options: [.searchMode: SCNHitTestSearchMode.all.rawValue])
        for hit in hits {
            var node: SCNNode? = hit.node
            while let current = node {
                if let id = installedSpatialPointNodes.first(where: { $0.value === current })?.key {
                    return id
                }
                node = current.parent
            }
        }
        return nil
    }

    private func pointMoveIntersection(
        at location: NSPoint,
        in view: SpaceControlledSceneView,
        drag: ActiveSpatialPointDrag
    ) -> Result<(scenePoint: SCNVector3, mathPoint: SpatialPoint3D, mathErrorRadius: SpatialPoint3DErrorRadius?), SpatialPointMoveFailure> {
        let screenX = Float(location.x)
        let screenY = Float(location.y)
        guard screenX.isFinite, screenY.isFinite else { return .failure(.invalidRay) }
        let near = view.unprojectPoint(SCNVector3(screenX, screenY, 0))
        let far = view.unprojectPoint(SCNVector3(screenX, screenY, 1))
        guard let ray = SpaceSpatialPointDragRayBuilder.make(near: near, far: far) else {
            return .failure(.invalidRay)
        }
        let intersection: SpatialRayPlaneIntersection
        switch SpatialInteractionSolver.intersect(ray: ray, plane: drag.constraintPlane) {
        case .success(let hit):
            guard SpaceSpatialPointDragPolicy.accepts(incidence: hit.incidence) else {
                return .failure(.nearParallel)
            }
            intersection = hit
        case .failure(.parallel): return .failure(.parallel)
        case .failure(.containedInPlane): return .failure(.containedInPlane)
        case .failure(.behindRay): return .failure(.behindRay)
        case .failure(.nonFiniteResult): return .failure(.nonFiniteResult)
        }
        let world = intersection.point
        let mathX: Double
        let mathY: Double
        let mathZ: Double
        if let installedPlotBoxBounds {
            let transform = SpacePlotBoxCoordinateTransform(
                mathBounds: installedPlotBoxBounds,
                boxConfiguration: plotBoxConfiguration
            )
            let mapped = transform.mathPoint(forScenePosition: SIMD3(world.x, world.y, world.z))
            mathX = mapped.x
            mathY = mapped.y
            mathZ = mapped.z
        } else {
            mathX = world.x
            mathY = world.z
            mathZ = world.y / drag.heightScale
        }
        guard mathX.isFinite, mathY.isFinite, mathZ.isFinite,
              let mathPoint = SpatialPoint3D(x: mathX, y: mathY, z: mathZ) else {
            return .failure(.nonFiniteResult)
        }
        let scenePoint = SCNVector3(Float(world.x), Float(world.y), Float(world.z))
        guard [scenePoint.x, scenePoint.y, scenePoint.z].allSatisfy(\.isFinite) else {
            return .failure(.nonFiniteResult)
        }
        let mathErrorRadius: SpatialPoint3DErrorRadius?
        if let radius = intersection.arithmeticErrorBound?.point,
           let x = SpaceSpatialPointDragPolicy.mappedRadius(radius.x, center: world.x, scale: 1),
           let y = SpaceSpatialPointDragPolicy.mappedRadius(radius.z, center: world.z, scale: 1),
           let z = SpaceSpatialPointDragPolicy.mappedRadius(radius.y, center: world.y, scale: drag.heightScale) {
            mathErrorRadius = SpatialPoint3DErrorRadius(x: x, y: y, z: z)
        } else {
            mathErrorRadius = nil
        }
        return .success((scenePoint, mathPoint, mathErrorRadius))
    }

    private enum SpatialPointMoveFailure: Error {
        case invalidConstraint
        case invalidRay
        case nearParallel
        case parallel
        case containedInPlane
        case behindRay
        case nonFiniteResult

        var message: String {
            switch self {
            case .invalidConstraint: "the selected spatial constraint is unavailable."
            case .invalidRay: "the pointer could not be mapped to a spatial ray."
            case .nearParallel: SpaceSpatialPointDragPolicy.rejectionMessage
            case .parallel: "the pointer ray is parallel to the selected plane."
            case .containedInPlane: "the pointer ray lies within the selected plane, so there is no unique hit."
            case .behindRay: "the selected plane lies behind the pointer ray."
            case .nonFiniteResult: "the pointer intersection is outside the finite display range."
            }
        }
    }

    private func restoreActivePointDrag() {
        guard let activePointDrag else { return }
        installedSpatialPointNodes[activePointDrag.id]?.position = activePointDrag.originalScenePosition
        self.activePointDrag = nil
    }

    func install(_ mesh: SpaceSurfaceMesh?, selectedPoint: SpacePoint3D?, spatialPoints: [GeometrySpatialPoint<UUID>],
                 plotBoxMathBounds: SpacePlotBoxMathBounds? = nil,
                 resetRequest: UUID, framePlotRequest: UUID, cameraCommand: SpaceCameraCommand?,
                 showsReferenceGeometry: Bool, cameraConfiguration: CanvasCameraConfiguration3D?,
                 onCameraConfigurationChange: @escaping (CanvasCameraConfiguration3D) -> Void,
                 viewportPreview: SpaceViewportSurfacePreview?) {
        self.onCameraConfigurationChange = onCameraConfigurationChange
        let viewportPreviewChanged = installedViewportPreview?.identity != viewportPreview?.identity
        let plotBoxChanged = installedPlotBoxBounds != plotBoxMathBounds || installedShowsReferenceGeometry != showsReferenceGeometry
        installedPlotBoxBounds = plotBoxMathBounds
        installedShowsReferenceGeometry = showsReferenceGeometry
        installedViewportPreview = viewportPreview
        if let plotBoxMathBounds {
            if referenceNode == nil || plotBoxChanged {
                referenceNode?.removeFromParentNode()
                let nextReferenceNode = SpacePlotBoxNodeBuilder.makePlotBoxNode(
                    configuration: plotBoxConfiguration,
                    mathBounds: plotBoxMathBounds,
                    showsReferenceGeometry: showsReferenceGeometry
                )
                scene.rootNode.addChildNode(nextReferenceNode)
                referenceNode = nextReferenceNode
            }
        }
        if let mesh, installedMeshRevision != mesh.renderRevision {
            let isNewDefinition = installedMeshIdentity != mesh.identity || installedMesh == nil
            installSurfaceGeometry(from: mesh, preview: viewportPreview)
            surfaceNode.name = "surface: z = \(mesh.sourceText)"
            installedMeshIdentity = mesh.identity
            installedMeshRevision = mesh.renderRevision
            installedMesh = mesh
            installedHeightScale = mesh.displayHeightScale
            if plotBoxMathBounds != nil {
                installedDisplayExtent = plotBoxConfiguration.halfExtent
            } else {
                installedDisplayExtent = mesh.vertices.reduce(1.0) {
                    max($0, abs($1.x), abs($1.y), abs($1.z * installedHeightScale))
                }
                referenceNode?.removeFromParentNode()
                let extent = Float(max(
                    abs(mesh.xDomain.lowerBound), abs(mesh.xDomain.upperBound),
                    abs(mesh.yDomain.lowerBound), abs(mesh.yDomain.upperBound)
                ))
                let verticalExtent = max(extent, Float(mesh.vertices.map { abs($0.z * installedHeightScale) }.max() ?? 0))
                let nextReferenceNode = SCNNode()
                addGridAndAxes(extent: extent, verticalExtent: verticalExtent, to: nextReferenceNode)
                scene.rootNode.addChildNode(nextReferenceNode)
                referenceNode = nextReferenceNode
            }
            if isNewDefinition {
                fitCamera(to: mesh, heightScale: installedHeightScale, including: spatialPoints)
            }
        } else if let mesh, let installedMesh, installedMesh.renderRevision == mesh.renderRevision,
                  viewportPreviewChanged || (plotBoxMathBounds != nil && plotBoxChanged) {
            installSurfaceGeometry(from: mesh, preview: viewportPreview)
        }
        installSelectedPoint(selectedPoint, mesh: mesh ?? installedMesh)
        installSpatialPoints(spatialPoints)
        if plotBoxMathBounds != nil {
            let half = Float(plotBoxConfiguration.halfExtent)
            var overviewBounds = SpaceSceneOverviewBounds()
            overviewBounds.include(SCNVector3(-half, -half, -half))
            overviewBounds.include(SCNVector3(half, half, half))
            sceneOverview.update(bounds: overviewBounds, hasSharedPoints: !spatialPoints.isEmpty)
        } else {
            let overviewMesh = mesh ?? installedMesh
            let overviewMeshBounds = sceneOverviewMeshBounds.resolve(
                meshRevisions: Set(overviewMesh.map { [$0.renderRevision] } ?? []),
                displayScale: Double(installedHeightScale)
            ) {
                var bounds = SpaceSceneOverviewBounds()
                for vertex in overviewMesh?.vertices ?? [] {
                    bounds.include(SCNVector3(vertex.x, vertex.z * installedHeightScale, vertex.y))
                }
                return bounds
            }
            var overviewBounds = overviewMeshBounds
            for point in spatialPoints {
                if let position = scenePosition(of: point, heightScale: installedHeightScale) {
                    overviewBounds.include(position)
                }
            }
            if installedMesh != nil, let selectedPoint {
                overviewBounds.include(SCNVector3(
                    selectedPoint.x,
                    selectedPoint.z * installedHeightScale,
                    selectedPoint.y
                ))
            }
            sceneOverview.update(bounds: overviewBounds, hasSharedPoints: !spatialPoints.isEmpty)
            referenceNode?.isHidden = !showsReferenceGeometry
        }
        if installedSpatialPoints != spatialPoints {
            installedSpatialPoints = spatialPoints
            if plotBoxMathBounds == nil, let installedMesh {
                fitCamera(to: installedMesh, heightScale: installedHeightScale, including: spatialPoints)
            }
        }
        var explicitlyRefitCamera = false
        if installedResetRequest != resetRequest {
            let isInitialReset = !hasInstalledResetRequest
            installedResetRequest = resetRequest
            hasInstalledResetRequest = true
            if let installedMesh {
                fitCamera(to: installedMesh, heightScale: installedHeightScale, including: spatialPoints)
                if !isInitialReset {
                    explicitlyRefitCamera = true
                    publishCameraConfiguration()
                }
            }
        }
        if installedFramePlotRequest != framePlotRequest {
            let isInitialFrame = !hasInstalledFramePlotRequest
            installedFramePlotRequest = framePlotRequest
            hasInstalledFramePlotRequest = true
            if let installedMesh {
                fitCamera(to: installedMesh, heightScale: installedHeightScale, including: [])
                if !isInitialFrame {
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
            apply(cameraCommand.action)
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

    private func installSpatialPoints(_ points: [GeometrySpatialPoint<UUID>]) {
        let identities = Set(points.map(\.id))
        let removedIDs = installedSpatialPointNodes.keys.filter { !identities.contains($0) }
        for id in removedIDs {
            installedSpatialPointNodes[id]?.removeFromParentNode()
            installedSpatialPointNodes[id] = nil
        }
        guard !points.isEmpty else { return }
        if let installedPlotBoxBounds {
            let clipping = SpacePlotBoxClippingBoundary(mathBounds: installedPlotBoxBounds)
            let radius = CGFloat(max(plotBoxConfiguration.halfExtent * 0.03, 0.045))
            for point in points {
                let x = Double(point.definition.x.numerator) / Double(point.definition.x.denominator)
                let y = Double(point.definition.y.numerator) / Double(point.definition.y.denominator)
                let z = Double(point.definition.z.numerator) / Double(point.definition.z.denominator)
                let mathPoint = SpacePoint3D(x: x, y: y, z: z)
                let node: SCNNode
                if let existing = installedSpatialPointNodes[point.id] {
                    node = existing
                } else {
                    let sphere = SCNSphere(radius: radius)
                    let material = SCNMaterial()
                    material.diffuse.contents = NSColor.systemTeal
                    material.emission.contents = NSColor.systemTeal.withAlphaComponent(0.3)
                    material.lightingModel = .constant
                    sphere.materials = [material]
                    node = SCNNode(geometry: sphere)
                    node.name = "spatial point \(point.label)"
                    spatialPointsNode.addChildNode(node)
                    installedSpatialPointNodes[point.id] = node
                }
                if clipping.contains(mathPoint),
                   let position = scenePosition(of: point, heightScale: installedHeightScale) {
                    node.isHidden = false
                    node.position = position
                    (node.geometry as? SCNSphere)?.radius = radius
                } else {
                    node.isHidden = true
                }
            }
            return
        }
        var extent = installedDisplayExtent
        let visiblePoints = points.compactMap { point -> (GeometrySpatialPoint<UUID>, SCNVector3)? in
            guard let position = scenePosition(of: point, heightScale: installedHeightScale) else { return nil }
            return (point, position)
        }
        for (_, position) in visiblePoints {
            extent = max(extent, abs(Double(position.x)), abs(Double(position.y)), abs(Double(position.z)))
        }
        let radius = CGFloat(max(extent * 0.025, 0.035))
        for (point, position) in visiblePoints {
            let node: SCNNode
            if let existing = installedSpatialPointNodes[point.id] {
                node = existing
            } else {
                let sphere = SCNSphere(radius: 0.035)
                let material = SCNMaterial()
                material.diffuse.contents = NSColor.systemTeal
                material.emission.contents = NSColor.systemTeal.withAlphaComponent(0.3)
                material.lightingModel = .constant
                sphere.materials = [material]
                node = SCNNode(geometry: sphere)
                node.name = "spatial point \(point.label)"
                spatialPointsNode.addChildNode(node)
                installedSpatialPointNodes[point.id] = node
            }
            node.isHidden = false
            node.position = position
            (node.geometry as? SCNSphere)?.radius = radius
        }
    }

    private func installSelectedPoint(_ point: SpacePoint3D?, mesh: SpaceSurfaceMesh?) {
        guard let point, mesh != nil else {
            selectedPointNode.geometry = nil
            return
        }
        if let installedPlotBoxBounds {
            let clipping = SpacePlotBoxClippingBoundary(mathBounds: installedPlotBoxBounds)
            guard clipping.contains(point) else {
                selectedPointNode.geometry = nil
                return
            }
            let transform = SpacePlotBoxCoordinateTransform(
                mathBounds: installedPlotBoxBounds,
                boxConfiguration: plotBoxConfiguration
            )
            let mapped = transform.scenePosition(for: point)
            let sceneX = Float(mapped.x)
            let sceneY = Float(mapped.y)
            let sceneZ = Float(mapped.z)
            guard sceneX.isFinite, sceneY.isFinite, sceneZ.isFinite else {
                selectedPointNode.geometry = nil
                return
            }
            let sphere = SCNSphere(radius: CGFloat(max(plotBoxConfiguration.halfExtent * 0.032, 0.05)))
            let material = SCNMaterial()
            material.diffuse.contents = NSColor.systemYellow
            material.emission.contents = NSColor.systemYellow.withAlphaComponent(0.25)
            material.lightingModel = .constant
            sphere.materials = [material]
            selectedPointNode.geometry = sphere
            selectedPointNode.position = SCNVector3(sceneX, sceneY, sceneZ)
            selectedPointNode.name = "evaluated point (\(point.x), \(point.y), \(point.z))"
            return
        }
        let sceneX = Float(point.x)
        let sceneY = Float(point.z * installedHeightScale)
        let sceneZ = Float(point.y)
        guard sceneX.isFinite, sceneY.isFinite, sceneZ.isFinite else {
            selectedPointNode.geometry = nil
            return
        }
        let extent = installedDisplayExtent
        let sphere = SCNSphere(radius: CGFloat(max(extent * 0.025, 0.025)))
        let material = SCNMaterial()
        material.diffuse.contents = NSColor.systemYellow
        material.emission.contents = NSColor.systemYellow.withAlphaComponent(0.25)
        material.lightingModel = .constant
        sphere.materials = [material]
        selectedPointNode.geometry = sphere
        selectedPointNode.position = SCNVector3(sceneX, sceneY, sceneZ)
        selectedPointNode.name = "evaluated point (\(point.x), \(point.y), \(point.z))"
    }

    private func scenePosition(of point: GeometrySpatialPoint<UUID>, heightScale: Double) -> SCNVector3? {
        let x = Double(point.definition.x.numerator) / Double(point.definition.x.denominator)
        let y = Double(point.definition.y.numerator) / Double(point.definition.y.denominator)
        let z = Double(point.definition.z.numerator) / Double(point.definition.z.denominator)
        if let installedPlotBoxBounds {
            let transform = SpacePlotBoxCoordinateTransform(
                mathBounds: installedPlotBoxBounds,
                boxConfiguration: plotBoxConfiguration
            )
            let mapped = transform.scenePosition(for: SpacePoint3D(x: x, y: y, z: z))
            let coordinates = [Float(mapped.x), Float(mapped.y), Float(mapped.z)]
            guard coordinates.allSatisfy(\.isFinite) else { return nil }
            return SCNVector3(coordinates[0], coordinates[1], coordinates[2])
        }
        let coordinates = [Float(x), Float(z * heightScale), Float(y)]
        guard coordinates.allSatisfy(\.isFinite) else { return nil }
        return SCNVector3(coordinates[0], coordinates[1], coordinates[2])
    }

    private func apply(_ action: SpaceCameraAction) {
        if action == .frameSpatialPoints {
            let positions = installedSpatialPoints.compactMap { scenePosition(of: $0, heightScale: installedHeightScale) }
            _ = SpaceSceneCameraController.frame(points: positions, cameraNode: cameraNode, target: cameraTarget)
        } else {
            SpaceSceneCameraController.apply(action, cameraNode: cameraNode, target: cameraTarget)
        }
    }

    private func makeGeometry(from mesh: SpaceSurfaceMesh, preview: SpaceViewportSurfacePreview? = nil) -> SCNGeometry {
        let sourceVertices = preview?.vertices ?? mesh.vertices
        let sourceIndices = preview?.triangleIndices ?? mesh.triangleIndices
        let vertices: [SCNVector3]
        var indices: [UInt32] = []
        let normalData: Data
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
            normalData = SpaceSceneGeometry.normalData(vertices: vertices, indices: indices) ?? Data()
        } else {
            let heightScale = mesh.displayHeightScale
            vertices = sourceVertices.map { SCNVector3($0.x, $0.z * heightScale, $0.y) }
            indices.reserveCapacity(sourceIndices.count)
            for offset in stride(from: 0, to: sourceIndices.count, by: 3) {
                indices.append(contentsOf: [
                    sourceIndices[offset],
                    sourceIndices[offset + 2],
                    sourceIndices[offset + 1],
                ])
            }
            if let preview {
                normalData = preview.normalData
            } else {
                normalData = SpaceSceneGeometry.normalData(vertices: vertices, indices: indices) ?? Data()
            }
        }
        let vertexSource = SCNGeometrySource(vertices: vertices)
        let normalSource = SpaceSceneGeometry.normalSource(data: normalData, vectorCount: vertices.count)
        let indexData = indices.withUnsafeBufferPointer { Data(buffer: $0) }
        let triangles = SCNGeometryElement(
            data: indexData,
            primitiveType: .triangles,
            primitiveCount: indices.count / 3,
            bytesPerIndex: MemoryLayout<UInt32>.size
        )
        let geometry = SCNGeometry(sources: [vertexSource, normalSource], elements: [triangles])
        let material = SCNMaterial()
        material.diffuse.contents = NSColor(calibratedRed: 0.15, green: 0.62, blue: 0.91, alpha: 0.96)
        material.emission.contents = NSColor(calibratedRed: 0.015, green: 0.045, blue: 0.075, alpha: 1)
        material.lightingModel = .phong
        material.isDoubleSided = true
        geometry.materials = [material]
        return geometry
    }

    private func installSurfaceGeometry(from mesh: SpaceSurfaceMesh, preview: SpaceViewportSurfacePreview?) {
        let start = preview == nil ? nil : ContinuousClock.now
        surfaceNode.geometry = makeGeometry(from: mesh, preview: preview)
        guard let preview, let start else { return }
        let duration = start.duration(to: ContinuousClock.now)
        let parts = duration.components
        let milliseconds = Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
        viewportInstallDiagnostics.notice(
            "viewport scene install complete; main_actor_ms=\(milliseconds, privacy: .public), vertices=\(preview.vertices.count, privacy: .public), triangles=\(preview.triangleIndices.count / 3, privacy: .public)"
        )
    }

    private func addGridAndAxes(extent: Float, verticalExtent: Float, to root: SCNNode) {
        let spacing = max(1, ceil(extent / 8))
        var vertices: [SCNVector3] = []
        var indices: [UInt32] = []
        var coordinate = -extent
        while coordinate <= extent {
            let first = UInt32(vertices.count)
            vertices.append(SCNVector3(-extent, 0, coordinate))
            vertices.append(SCNVector3(extent, 0, coordinate))
            vertices.append(SCNVector3(coordinate, 0, -extent))
            vertices.append(SCNVector3(coordinate, 0, extent))
            indices.append(contentsOf: [first, first + 1, first + 2, first + 3])
            coordinate += spacing
        }
        let source = SCNGeometrySource(vertices: vertices)
        let data = indices.withUnsafeBufferPointer { Data(buffer: $0) }
        let element = SCNGeometryElement(
            data: data,
            primitiveType: .line,
            primitiveCount: indices.count / 2,
            bytesPerIndex: MemoryLayout<UInt32>.size
        )
        let grid = SCNGeometry(sources: [source], elements: [element])
        let gridMaterial = SCNMaterial()
        gridMaterial.diffuse.contents = NSColor(calibratedWhite: 0.33, alpha: 0.65)
        gridMaterial.lightingModel = .constant
        grid.materials = [gridMaterial]
        root.addChildNode(SCNNode(geometry: grid))

        root.addChildNode(axis(length: extent * 2, color: .systemRed, rotation: SCNVector3(0, 0, Float.pi / 2)))
        root.addChildNode(axis(length: extent * 2, color: .systemGreen, rotation: SCNVector3(Float.pi / 2, 0, 0)))
        root.addChildNode(axis(length: verticalExtent * 2, color: .systemBlue, rotation: SCNVector3(0, 0, 0)))
        root.addChildNode(axisLabel("x", at: SCNVector3(extent + 0.2, 0, 0), color: .systemRed))
        root.addChildNode(axisLabel("y", at: SCNVector3(0, 0, extent + 0.2), color: .systemGreen))
        root.addChildNode(axisLabel("z", at: SCNVector3(0, verticalExtent + 0.2, 0), color: .systemBlue))
    }

    private func axis(length: Float, color: NSColor, rotation: SCNVector3) -> SCNNode {
        let cylinder = SCNCylinder(radius: 0.018, height: CGFloat(length))
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.emission.contents = color.withAlphaComponent(0.15)
        material.lightingModel = .constant
        cylinder.materials = [material]
        let node = SCNNode(geometry: cylinder)
        node.eulerAngles = rotation
        return node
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

    private func addCamera(to root: SCNNode) {
        root.addChildNode(cameraTarget)
        let camera = SCNCamera()
        camera.fieldOfView = 50
        camera.projectionDirection = .vertical
        camera.zNear = 0.01
        camera.zFar = 2_000
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(10, 8, 10)
        let lookAt = SCNLookAtConstraint(target: cameraTarget)
        lookAt.isGimbalLockEnabled = true
        cameraNode.constraints = [lookAt]
        root.addChildNode(cameraNode)
    }

    private func fitCamera(to mesh: SpaceSurfaceMesh, heightScale: Double,
                           including spatialPoints: [GeometrySpatialPoint<UUID>]) {
        cameraTarget.position = SCNVector3Zero
        let half = plotBoxConfiguration.sceneHalfExtents
        let halfDiagonal = simd_length(half)
        let fieldOfViewRadians = Double(cameraNode.camera?.fieldOfView ?? 50) * Double.pi / 180
        let distance = max(halfDiagonal / sin(fieldOfViewRadians / 2) * 1.35, 6.5)
        let directionLength = sqrt(2 + pow(0.72, 2))
        let horizontalOffset = distance / directionLength
        let verticalOffset = distance * 0.72 / directionLength
        cameraNode.position = SCNVector3(
            horizontalOffset,
            verticalOffset,
            horizontalOffset
        )
        SpaceSceneCameraController.recordFittedDistance(cameraNode: cameraNode, target: cameraTarget)
    }

}
