import AppKit
import Combine
import DataFeature
import DataAnalysis
import Dispatch
import PlaneFeatureApple
import PluginSystemPackage
import SpaceFeatureApple
import Persistence
import SwiftUI
import UniformTypeIdentifiers

private extension UTType {
    static let emathicaDocument = UTType(exportedAs: "org.emathica.document", conformingTo: .data)
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var dataDocument: DataDocumentStore
    @StateObject private var computeResources: AppComputeResourceCoordinator
    @State private var isDataWorkspaceActive = false
    @State private var openedPluginPackage: PluginPackageOpenRequest?

    init() {
        let store = DataDocumentStore()
        _dataDocument = StateObject(wrappedValue: store)
        _computeResources = StateObject(wrappedValue: AppComputeResourceCoordinator(dataStore: store))
    }

    var body: some View {
        VStack(spacing: 0) {
            DataBackgroundTrainingStatusView(
                store: dataDocument,
                isDataWorkspaceActive: isDataWorkspaceActive
            )

            NavigationStack {
                List {
                    NavigationLink("Data") {
                        DataWorkspaceHostView(
                            store: dataDocument,
                            computeResources: computeResources
                        )
                            .onAppear {
                                isDataWorkspaceActive = true
                                computeResources.setDataWorkspaceActive(true)
                            }
                            .onDisappear {
                                isDataWorkspaceActive = false
                                computeResources.setDataWorkspaceActive(false)
                            }
                    }
                    NavigationLink("Plane") {
                        PlaneCompositionView(computeResources: computeResources)
                            .navigationTitle("Plane")
                    }
                    NavigationLink("Space") {
                        SpaceFeatureHomeView(host: MacSpaceDocumentHost())
                            .navigationTitle("Space")
                    }
                    NavigationLink("Plugins") {
                        PluginManagementView()
                    }
#if DEBUG
                    NavigationLink("Material Lab") {
                        MaterialLabView()
                            .navigationTitle("Material Lab")
                    }
                    NavigationLink("Formula Editor Playground") {
                        FormulaEditorPlaygroundView()
                            .navigationTitle("Formula Editor Playground")
                    }
#endif
                }
                .navigationTitle("eMathica")
            }
        }
        .frame(minWidth: 960, minHeight: 720)
        .onChange(of: scenePhase) { _, phase in
            computeResources.applicationSceneChanged(phase)
        }
        .onChange(of: dataDocument.neuralNetworkTrainingState.phase) { _, _ in
            computeResources.trainingStateChanged()
        }
        .onOpenURL { url in
            let supportedExtensions = [
                PluginPackageInspector.singleFileExtension,
                PluginPackageInspector.fileExtension
            ]
            guard supportedExtensions.contains(url.pathExtension.lowercased()) else { return }
            openedPluginPackage = PluginPackageOpenRequest(url: url)
        }
        .sheet(item: $openedPluginPackage) { request in
            PluginPackagePreviewView(packageURL: request.url)
        }
    }
}

/// App-host owner of cross-feature resource signals and scheduling policy.
private enum PlaneActivityKind: Hashable {
    case viewportGesture
    case formulaSelection
    case sampling
    case authoringInput
}

private struct PlaneWorkspaceSession {
    let id: UUID
    var activeActivities: Set<PlaneActivityKind> = []
}

@MainActor
final class AppComputeResourceCoordinator: ObservableObject {
    @Published private(set) var statusMessage: String?

    private let dataStore: DataDocumentStore
    private var thermalObserver: NSObjectProtocol?
    private var powerObserver: NSObjectProtocol?
    private var memoryPressureSource: (any DispatchSourceMemoryPressure)?
    private var resumeTask: Task<Void, Never>?
    private var planeWorkspace: PlaneWorkspaceSession?
    private var authoringIdleTask: Task<Void, Never>?
    private var dataInteractionIdleTask: Task<Void, Never>?
    private var dataForegroundInteractionActive = false
    private var dataWorkspaceIsActive = false
    private var lastDataInteractionSignal: ContinuousClock.Instant?
    private let interactionClock = ContinuousClock()
    private var trainingYieldTask: Task<Void, Never>?
    private var applicationIsActive = true
    private var resourceConstraintActive = false
    private var memoryPressureIsElevated = false
    private var observedThermalState: ProcessInfo.ThermalState
    private let stableResourceInterval: Duration

    init(dataStore: DataDocumentStore, stableResourceInterval: Duration = .seconds(3)) {
        self.dataStore = dataStore
        self.stableResourceInterval = stableResourceInterval
        observedThermalState = ProcessInfo.processInfo.thermalState
        observeSystemResources()
        handleThermalState(observedThermalState)
        handleLowPowerMode(ProcessInfo.processInfo.isLowPowerModeEnabled)
    }

    deinit {
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
        if let powerObserver { NotificationCenter.default.removeObserver(powerObserver) }
        memoryPressureSource?.cancel()
        resumeTask?.cancel()
        authoringIdleTask?.cancel()
        dataInteractionIdleTask?.cancel()
        trainingYieldTask?.cancel()
    }

    private func observeSystemResources() {
        _ = ProcessInfo.processInfo.thermalState
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleThermalState(ProcessInfo.processInfo.thermalState)
            }
        }
        powerObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleLowPowerMode(ProcessInfo.processInfo.isLowPowerModeEnabled)
            }
        }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: .all, queue: .main)
        source.setEventHandler { [weak self, weak source] in
            let pressure = source?.data ?? []
            Task { @MainActor [weak self] in self?.handleMemoryPressure(pressure) }
        }
        memoryPressureSource = source
        source.resume()
    }

    func applicationSceneChanged(_ phase: ScenePhase) {
        applicationIsActive = phase == .active
        if phase == .background {
            resourceConstraintActive = true
            resumeTask?.cancel()
            Task { await dataStore.handleApplicationBackgrounded() }
            statusMessage = "应用进入后台，训练将在安全批次边界暂停。"
        } else if phase == .active {
            handleThermalState(ProcessInfo.processInfo.thermalState)
            handleLowPowerMode(ProcessInfo.processInfo.isLowPowerModeEnabled)
        }
    }

    func enterPlaneWorkspace() async -> Bool {
        await enterPlaneWorkspaceSession() != nil
    }

    func enterPlaneWorkspaceSession() async -> UUID? {
        guard !Task.isCancelled else { return nil }
        let entryID = UUID()
        planeWorkspace = PlaneWorkspaceSession(id: entryID)
        authoringIdleTask?.cancel()
        authoringIdleTask = nil
        resumeTask?.cancel()
        guard !hasSystemSafetyConstraint, applicationIsActive else {
            statusMessage = "系统资源条件暂不适合启动 Plane 实时采样，可稍后重试。"
            finishPlaneWorkspaceEntry(entryID)
            return nil
        }
        guard !Task.isCancelled, planeWorkspace?.id == entryID else {
            finishPlaneWorkspaceEntry(entryID)
            return nil
        }
        statusMessage = nil
        scheduleAutomaticResume()
        return entryID
    }

    func leavePlaneWorkspace() {
        guard let entryID = planeWorkspace?.id else { return }
        leavePlaneWorkspace(entryID: entryID)
    }

    func leavePlaneWorkspace(entryID: UUID) {
        guard planeWorkspace?.id == entryID else { return }
        planeWorkspace = nil
        authoringIdleTask?.cancel()
        authoringIdleTask = nil
        scheduleAutomaticResume()
    }

    private func finishPlaneWorkspaceEntry(_ entryID: UUID) {
        if planeWorkspace?.id == entryID {
            planeWorkspace = nil
            scheduleAutomaticResume()
        }
    }

    func makePlaneActivityHandler(
        for workspaceID: UUID? = nil
    ) -> @MainActor @Sendable (PlaneHostResourceActivity) -> Void {
        let workspaceID = workspaceID ?? planeWorkspace?.id
        return { [weak self] activity in
            self?.planeActivityChanged(activity, workspaceID: workspaceID)
        }
    }

    /// Records a Data workbench input pulse and yields GPU training until interaction settles.
    func reportDataForegroundInteraction() {
        guard dataWorkspaceIsActive else { return }
        lastDataInteractionSignal = interactionClock.now
        dataForegroundInteractionActive = true
        if dataInteractionIdleTask == nil {
            let idlePollInterval = max(.milliseconds(1), min(stableResourceInterval, .milliseconds(100)))
            dataInteractionIdleTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: idlePollInterval)
                    guard !Task.isCancelled else { return }
                    guard let self else { return }
                    if self.finishDataForegroundInteractionIfQuiet() { return }
                }
            }
        }
        if dataStore.isGPUFloat32TrainingRunning {
            requestGPUTrainingYield(reason: "Data 正在响应前台操作；GPU 训练将在安全批次边界让渡。")
        }
    }

    private func finishDataForegroundInteractionIfQuiet() -> Bool {
        guard let lastSignal = lastDataInteractionSignal,
              lastSignal.duration(to: interactionClock.now) >= stableResourceInterval else { return false }
        dataForegroundInteractionActive = false
        dataInteractionIdleTask = nil
        lastDataInteractionSignal = nil
        scheduleAutomaticResume()
        return true
    }

    func setDataWorkspaceActive(_ isActive: Bool) {
        dataWorkspaceIsActive = isActive
        guard !isActive else { return }
        dataInteractionIdleTask?.cancel()
        dataInteractionIdleTask = nil
        dataForegroundInteractionActive = false
        lastDataInteractionSignal = nil
        scheduleAutomaticResume()
    }

    private func planeActivityChanged(_ activity: PlaneHostResourceActivity, workspaceID: UUID?) {
        guard let workspaceID, workspaceID == planeWorkspace?.id else { return }
        switch activity {
        case .viewportGesture(let isActive):
            setPlaneActivity(.viewportGesture, active: isActive)
        case .formulaSelection(let isActive):
            setPlaneActivity(.formulaSelection, active: isActive)
        case .sampling(let isActive):
            setPlaneActivity(.sampling, active: isActive)
        case .authoringInput:
            planeWorkspace?.activeActivities.insert(.authoringInput)
            authoringIdleTask?.cancel()
            authoringIdleTask = Task { [weak self] in
                guard let self else { return }
                try? await Task.sleep(for: stableResourceInterval)
                guard !Task.isCancelled else { return }
                guard planeWorkspace?.id == workspaceID else { return }
                planeWorkspace?.activeActivities.remove(.authoringInput)
                scheduleAutomaticResume()
            }
        }
        if foregroundInteractionActive {
            resumeTask?.cancel()
            requestGPUTrainingYield(reason: "前台交互正在进行；GPU 训练将在安全批次边界让渡。")
        } else {
            scheduleAutomaticResume()
        }
    }

    private var planeRealtimeActivityActive: Bool {
        planeWorkspace.map { !$0.activeActivities.isEmpty } ?? false
    }

    private var foregroundInteractionActive: Bool {
        planeRealtimeActivityActive || dataForegroundInteractionActive
    }

    private func setPlaneActivity(_ activity: PlaneActivityKind, active: Bool) {
        if active {
            planeWorkspace?.activeActivities.insert(activity)
        } else {
            planeWorkspace?.activeActivities.remove(activity)
        }
    }

    private func requestGPUTrainingYield(reason: String) {
        guard dataStore.isGPUFloat32TrainingRunning else { return }
        requestTrainingYield(reason: reason)
    }

    private func requestTrainingYield(reason: String) {
        guard dataStore.isNeuralNetworkTrainingRunning, trainingYieldTask == nil,
              !dataStore.neuralNetworkTrainingWasUserPaused else { return }
        statusMessage = reason
        trainingYieldTask = Task { [weak self] in
            guard let self else { return }
            defer { trainingYieldTask = nil }
            _ = await dataStore.pauseNeuralNetworkTrainingForResourceDemand(reason: reason)
            trainingStateChanged()
        }
    }

    func trainingStateChanged() {
        if dataStore.isNeuralNetworkTrainingRunning,
           resourceConstraintActive,
           !dataStore.neuralNetworkTrainingWasUserPaused {
            requestTrainingYield(reason: "系统资源约束仍生效；训练将在当前完整批次后安全暂停。")
        } else if dataStore.isGPUFloat32TrainingRunning,
                  foregroundInteractionActive,
                  !dataStore.neuralNetworkTrainingWasUserPaused {
            requestGPUTrainingYield(reason: "前台交互正在进行；GPU 训练将在当前完整批次后安全暂停。")
        }
        if !dataStore.isNeuralNetworkTrainingRunning,
           dataStore.neuralNetworkTrainingState.phase == .failed {
            statusMessage = "Data 训练无法继续，请在 Data 中查看具体诊断。"
        }
        scheduleAutomaticResume()
    }

    func handleThermalState(_ state: ProcessInfo.ThermalState) {
        dataStore.handleThermalStateChange(state)
        observedThermalState = state
        guard state == .serious || state == .critical else {
            if !ProcessInfo.processInfo.isLowPowerModeEnabled { clearConstraintAfterStability() }
            return
        }
        resourceConstraintActive = true
        resumeTask?.cancel()
        statusMessage = "系统热状态偏高，后台训练将在安全批次边界暂停。"
    }

    func handleLowPowerMode(_ enabled: Bool) {
        dataStore.handleLowPowerModeChange(enabled)
        guard enabled else {
            if thermalStateAllowsBackgroundWork(observedThermalState) {
                clearConstraintAfterStability()
            }
            return
        }
        resourceConstraintActive = true
        resumeTask?.cancel()
        statusMessage = "低电量模式已启用，后台训练将在安全批次边界暂停。"
    }

    func handleMemoryPressure(_ pressure: DispatchSource.MemoryPressureEvent) {
        dataStore.handleMemoryPressureChange(pressure)
        if pressure.contains(.warning) || pressure.contains(.critical) {
            memoryPressureIsElevated = true
            resourceConstraintActive = true
            resumeTask?.cancel()
            statusMessage = "系统内存压力偏高，后台训练将在安全批次边界暂停。"
        } else if pressure.contains(.normal) {
            memoryPressureIsElevated = false
            clearConstraintAfterStability()
        }
    }

    private func clearConstraintAfterStability() {
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled,
              thermalStateAllowsBackgroundWork(observedThermalState),
              !memoryPressureIsElevated else { return }
        resourceConstraintActive = false
        scheduleAutomaticResume()
    }

    private var hasSystemSafetyConstraint: Bool {
        !applicationIsActive || memoryPressureIsElevated
            || !thermalStateAllowsBackgroundWork(observedThermalState)
    }

    private func scheduleAutomaticResume() {
        guard !foregroundInteractionActive, applicationIsActive, !resourceConstraintActive,
              dataStore.canAutomaticallyResumeNeuralNetworkTraining else { return }
        resumeTask?.cancel()
        resumeTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: stableResourceInterval)
            guard !Task.isCancelled, !foregroundInteractionActive, applicationIsActive,
                  !resourceConstraintActive,
                  thermalStateAllowsBackgroundWork(observedThermalState),
                  !ProcessInfo.processInfo.isLowPowerModeEnabled,
                  dataStore.canAutomaticallyResumeNeuralNetworkTraining else { return }
            _ = dataStore.resumeNeuralNetworkTrainingForResourceAvailability()
            statusMessage = nil
        }
    }

    private func thermalStateAllowsBackgroundWork(_ state: ProcessInfo.ThermalState) -> Bool {
        state != .serious && state != .critical
    }
}

@MainActor
private struct DataForegroundInputMonitor: NSViewRepresentable {
    let onInteraction: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PassThroughInputView {
        let view = PassThroughInputView(frame: .zero)
        view.windowDidChange = { [weak coordinator = context.coordinator] window in
            coordinator?.setWindow(window)
        }
        return view
    }

    func updateNSView(_ view: PassThroughInputView, context: Context) {
        context.coordinator.update(onInteraction: onInteraction)
        context.coordinator.setWindow(view.window)
    }

    static func dismantleNSView(_ view: PassThroughInputView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator {
        private weak var window: NSWindow?
        private var monitor: Any?
        private var onInteraction: (@MainActor () -> Void)?

        func update(onInteraction: @escaping @MainActor () -> Void) {
            self.onInteraction = onInteraction
            installMonitorIfNeeded()
        }

        func setWindow(_ window: NSWindow?) {
            guard self.window !== window else { return }
            removeMonitor()
            self.window = window
            installMonitorIfNeeded()
        }

        func stop() {
            onInteraction = nil
            removeMonitor()
            window = nil
        }

        private func installMonitorIfNeeded() {
            guard monitor == nil, window != nil else { return }
            let inputEvents: NSEvent.EventTypeMask = [
                .leftMouseDown, .rightMouseDown, .otherMouseDown,
                .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                .scrollWheel, .keyDown
            ]
            monitor = NSEvent.addLocalMonitorForEvents(matching: inputEvents) { [weak self] event in
                let eventWindowNumber = event.window?.windowNumber
                MainActor.assumeIsolated {
                    guard let self,
                          self.window?.windowNumber == eventWindowNumber else { return }
                    self.onInteraction?()
                }
                return event
            }
        }

        private func removeMonitor() {
            guard let monitor else { return }
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    @MainActor
    final class PassThroughInputView: NSView {
        var windowDidChange: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            windowDidChange?(window)
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }
}

@MainActor
private struct DataWorkspaceHostView: View {
    @ObservedObject var store: DataDocumentStore
    @ObservedObject var computeResources: AppComputeResourceCoordinator
    @State private var pendingReplacement: DataReplacementAction?
    @State private var pendingSaveDirectory: URL?
    @State private var pendingSaveTarget: URL?
    @State private var saveName = "Untitled"
    @State private var isSaveNamePromptPresented = false
    @State private var isOverwriteConfirmationPresented = false
    @State private var errorMessage: String?
    @State private var pendingCSVArtifact: CSVExportArtifact?
    @State private var csvExportCompletion: ((DataCSVExportOutcome) -> Void)?
    @State private var pendingCSVExportDirectory: URL?
    @State private var pendingCSVExportTarget: URL?
    @State private var csvExportName = ""
    @State private var isCSVExportNamePromptPresented = false
    @State private var isCSVOverwriteConfirmationPresented = false

    var body: some View {
        let transformResult = store.analysisTransformResult
        let documentSessionID = store.documentSessionID
        return DataWorkbenchView(
            table: store.table,
            documentName: store.documentName,
            documentSessionID: store.documentSessionID,
            isSaved: store.isSaved,
            isSaving: store.isSaving,
            canUndo: store.canUndo,
            canRedo: store.canRedo,
            bernoulliStudy: store.bernoulliStudy,
            continuousUniformStudy: store.continuousUniformStudy,
            normalStudy: store.normalStudy,
            exponentialStudy: store.exponentialStudy,
            binomialStudy: store.binomialStudy,
            poissonStudy: store.poissonStudy,
            binomialSamplingStudy: store.binomialSamplingStudy,
            poissonSamplingStudy: store.poissonSamplingStudy,
            linearRegressionConfiguration: store.linearRegressionConfiguration,
            savedLinearSVMModel: store.linearSVMModel,
            savedLinearSVMExperiment: store.linearSVMExperiment,
            savedNeuralNetworkExperiment: store.neuralNetworkExperiment,
            savedNeuralNetworkFloat32Experiment: store.neuralNetworkFloat32Experiment,
            linearSVMExecutionState: store.linearSVMExecutionState,
            neuralNetworkTrainingState: store.neuralNetworkTrainingState,
            samplingExecutionState: store.samplingExecutionState,
            projectedAttentionStudy: store.projectedAttentionStudy,
            crossAttentionStudy: store.crossAttentionStudy,
            crossAttentionResult: store.crossAttentionResult,
            isEvaluatingCrossAttention: store.isEvaluatingCrossAttention,
            crossAttentionError: store.crossAttentionError,
            attentionLessonResult: store.attentionLessonResult,
            isEvaluatingAttentionLesson: store.isEvaluatingAttentionLesson,
            attentionLessonError: store.attentionLessonError,
            transformerEncoderStackResult: store.transformerEncoderStackResult,
            isEvaluatingTransformerEncoderStack: store.isEvaluatingTransformerEncoderStack,
            transformerEncoderStackDiagnostic: store.transformerEncoderStackDiagnostic,
            transformerEncoderDecoderStudy: store.transformerEncoderDecoderStudy,
            transformerEncoderDecoderResult: store.transformerEncoderDecoderResult,
            isEvaluatingTransformerEncoderDecoder: store.isEvaluatingTransformerEncoderDecoder,
            transformerEncoderDecoderDiagnostic: store.transformerEncoderDecoderDiagnostic,
            materializationProvenance: store.materializationProvenance,
            analysisBasisRevision: store.analysisBasisRevision,
            analysisTable: transformResult?.table ?? store.table,
            transformPipeline: store.transformPipeline,
            transformReceipts: transformResult?.receipts ?? [],
            groupedNumericSummary: transformResult?.groupedNumericSummary,
            onEdit: { rowID, columnID, rawValue in
                store.edit(rowID: rowID, columnID: columnID, rawValue: rawValue, forDocumentSession: documentSessionID)
            },
            onPaste: { rowID, columnID, text in
                store.pasteCells(rowID: rowID, columnID: columnID, text: text, forDocumentSession: documentSessionID)
            },
            onCreateTable: requestNewTable,
            onCreateClassificationPracticeTable: requestClassificationPracticeTable,
            onLoadAttentionPracticeTable: requestAttentionPracticeTable,
            onMaterialize: store.materializeAnalysisAsNewDocument,
            onAddRow: store.addRow,
            onAddColumn: store.addColumn,
            onRenameColumn: store.renameColumn,
            onDeleteRow: store.removeRow,
            onDeleteColumn: store.removeColumn,
            onImport: store.importTable,
            onChooseCSV: chooseCSV,
            onOpenDocument: requestOpen,
            onSaveDocument: save,
            onExportCSV: exportCSV,
            onUndo: store.undo,
            onRedo: store.redo,
            onBernoulliStudyChange: store.setBernoulliStudy,
            onContinuousUniformStudyChange: store.setContinuousUniformStudy,
            onNormalStudyChange: store.setNormalStudy,
            onExponentialStudyChange: store.setExponentialStudy,
            onBinomialStudyChange: store.setBinomialStudy,
            onPoissonStudyChange: store.setPoissonStudy,
            onBinomialSamplingStudyChange: store.setBinomialSamplingStudy,
            onPoissonSamplingStudyChange: store.setPoissonSamplingStudy,
            onRunSampling: { request in
                store.startSamplingExecution(request, forDocumentSession: documentSessionID)
            },
            onCancelSampling: { store.cancelSamplingExecution() },
            onInvalidateSampling: { message in store.invalidateSamplingExecution(message: message) },
            onLinearRegressionConfigurationChange: { configuration in
                store.setLinearRegressionConfiguration(configuration, forDocumentSession: documentSessionID)
            },
            onKeepLinearSVMModel: store.keepLinearSVMModel,
            onRunLinearSVM: { request in
                store.startLinearSVMExecution(request, forDocumentSession: documentSessionID)
            },
            onCancelLinearSVM: { store.cancelLinearSVMExecution() },
            onInvalidateLinearSVM: { message in store.invalidateLinearSVMExecution(message: message) },
            onKeepLinearSVMExperiment: store.keepLinearSVMExperiment,
            onKeepNeuralNetworkExperiment: store.keepNeuralNetworkExperiment,
            onStartNeuralNetworkTrainingWithProfile: { split, configuration, profile in
                store.startNeuralNetworkTraining(split: split, configuration: configuration, profile: profile,
                                                 forDocumentSession: documentSessionID)
            },
            onKeepNeuralNetworkFloat32Experiment: store.keepNeuralNetworkFloat32Experiment,
            onPauseNeuralNetworkTraining: store.pauseNeuralNetworkTraining,
            onCancelNeuralNetworkTraining: store.cancelNeuralNetworkTraining,
            onInvalidateNeuralNetworkTraining: store.invalidateNeuralNetworkTrainingForInputChange,
            onProjectedAttentionStudyChange: { study in
                store.setProjectedAttentionStudy(study, forDocumentSession: documentSessionID)
            },
            onCrossAttentionStudyChange: { study in
                store.setCrossAttentionStudy(study, forDocumentSession: documentSessionID)
            },
            onEvaluateAttentionLesson: { request in
                store.evaluateAttentionLesson(request, forDocumentSession: documentSessionID)
            },
            onCancelAttentionLessonEvaluation: {
                guard store.documentSessionID == documentSessionID else { return }
                store.cancelAttentionLessonEvaluation()
            },
            onSelectTransformerEncoderStackQueryRow: { row in
                store.selectTransformerEncoderStackQueryRow(row, forDocumentSession: documentSessionID)
            },
            onEvaluateTransformerEncoderStack: {
                store.evaluateTransformerEncoderStack(forDocumentSession: documentSessionID)
            },
            onCancelTransformerEncoderStackEvaluation: { store.cancelTransformerEncoderStackEvaluation() },
            onSaveTransformerEncoderDecoderStudy: { study in
                store.setTransformerEncoderDecoderStudy(study, forDocumentSession: documentSessionID)
            },
            onEvaluateTransformerEncoderDecoder: {
                store.evaluateTransformerEncoderDecoder(forDocumentSession: documentSessionID)
            },
            onCancelTransformerEncoderDecoder: {
                guard store.documentSessionID == documentSessionID else { return }
                store.cancelTransformerEncoderDecoderEvaluation()
            },
            onAddCategoryFilter: store.appendCategoryFilter,
            onAddTextFilter: store.appendTextFilter,
            onAddNumericRangeFilter: store.appendNumericRangeFilter,
            onAddValidValueFilter: store.appendValidValueFilter,
            onAddMissingNumberReplacement: store.appendMissingNumberReplacement,
            onAddMissingCategoryReplacement: store.appendMissingCategoryReplacement,
            onAddMissingTextReplacement: store.appendMissingTextReplacement,
            onAddTextNormalization: store.appendTextNormalization,
            onAddColumnProjection: store.appendColumnProjection,
            onAddComputedNumericColumn: store.appendComputedNumericColumn,
            onUpdateComputedNumericColumn: store.updateComputedNumericColumn,
            onAddGroupedNumericSummary: store.appendGroupedNumericSummary,
            onRemoveTransformStep: store.removeTransformStep,
            onMoveTransformStep: store.moveTransformStep,
            onClearTransformPipeline: store.clearTransformPipeline
        )
        .disabled(store.isOpeningDocument)
        .background(
            DataForegroundInputMonitor(
                onInteraction: computeResources.reportDataForegroundInteraction
            )
        )
        .overlay {
            if store.isOpeningDocument {
                ProgressView("正在读取 Data 文档…")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .alert("替换当前 Data 文档？", isPresented: Binding(
            get: { pendingReplacement != nil },
            set: { if !$0 { pendingReplacement = nil } }
        )) {
            Button(replacementConfirmationTitle, role: .destructive) {
                let action = pendingReplacement
                pendingReplacement = nil
                switch action {
                case .some(.open): openPanel()
                case .some(.newTable): store.createEmptyTable()
                case .some(.classificationPractice):
                    if let error = store.createClassificationPracticeTable() { errorMessage = error }
                case .some(.attentionPractice):
                    if let error = store.createAttentionPracticeTable() { errorMessage = error }
                case nil: break
                }
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("载入新数据会替换当前表格及其已保存的学习配置，并丢弃所有未保存的修改。")
        }
        .alert("Data 文档", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("保存 Data 文档", isPresented: $isSaveNamePromptPresented) {
            TextField("文档名称", text: $saveName)
            Button("保存") { saveNewDocument() }
            Button("取消", role: .cancel) { pendingSaveDirectory = nil }
        } message: {
            Text("请为所选文件夹中的 .emathica 文档命名。")
        }
        .alert("替换现有文档？", isPresented: $isOverwriteConfirmationPresented) {
            Button("替换", role: .destructive) { confirmSaveNewDocument() }
            Button("取消", role: .cancel) { pendingSaveTarget = nil }
        } message: {
            Text("所选文件夹中已存在同名文档。")
        }
        .alert("导出 CSV", isPresented: $isCSVExportNamePromptPresented) {
            TextField("CSV 文件名", text: $csvExportName)
            Button("导出") { confirmCSVExportName() }
            Button("取消", role: .cancel) { finishCSVExport(.cancelled) }
        } message: {
            Text("请为所选文件夹中的 CSV 文件命名。")
        }
        .alert("替换现有 CSV 文件？", isPresented: $isCSVOverwriteConfirmationPresented) {
            Button("替换", role: .destructive) { publishCSVExport() }
            Button("取消", role: .cancel) { finishCSVExport(.cancelled) }
        } message: {
            Text("所选文件夹中已存在同名文件。")
        }
    }

    private func chooseCSV(completion: @escaping (DataCSVFileSelection) -> Void) {
        let panel = NSOpenPanel()
        panel.title = "导入 CSV"
        panel.message = "选择 CSV 或纯文本文件进行预览和导入。"
        panel.prompt = "选择文件"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        guard panel.runModal() == .OK, let url = panel.url else {
            completion(.cancelled)
            return
        }
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing { url.stopAccessingSecurityScopedResource() }
        }
        do {
            completion(.selected(data: try Data(contentsOf: url), fileName: url.lastPathComponent))
        } catch {
            completion(.failed("无法读取 CSV：\(error.localizedDescription)"))
        }
    }

    private func requestOpen() {
        if store.isSaved { openPanel() }
        else { pendingReplacement = .open }
    }

    private func requestNewTable() {
        if store.isSaved { store.createEmptyTable() }
        else { pendingReplacement = .newTable }
    }

    private func requestClassificationPracticeTable() {
        if store.isSaved {
            if let error = store.createClassificationPracticeTable() { errorMessage = error }
        } else {
            pendingReplacement = .classificationPractice
        }
    }

    private func requestAttentionPracticeTable() {
        if store.isSaved {
            if let error = store.createAttentionPracticeTable() { errorMessage = error }
        } else {
            pendingReplacement = .attentionPractice
        }
    }

    private var replacementConfirmationTitle: String {
        switch pendingReplacement {
        case .open: "打开并替换…"
        case .newTable: "新建表格并替换"
        case .classificationPractice: "载入分类练习并替换"
        case .attentionPractice: "载入 Attention 练习并替换"
        case nil: "继续"
        }
    }

    private func openPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.emathicaDocument]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let directoryURL = panel.directoryURL
        Task {
            do { try await store.openAsynchronously(from: url, directoryURL: directoryURL) }
            catch { errorMessage = "无法打开此 .emathica 文档：\(error.localizedDescription)" }
        }
    }

    private func save() {
        if let url = store.currentURL, !store.requiresDirectoryAuthorization {
            Task { await publishDataDocument(url, in: nil) }
            return
        }

        let panel = NSOpenPanel()
        panel.title = "Choose Data document folder"
        panel.message = "Select a folder where eMathica can save the document."
        panel.prompt = "Choose Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = store.currentURL?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        pendingSaveDirectory = directory
        saveName = store.currentURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
        isSaveNamePromptPresented = true
    }

    private func saveNewDocument() {
        guard let directory = pendingSaveDirectory else { return }
        let name = saveName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains(":"), name != ".", name != ".." else {
            pendingSaveDirectory = nil
            errorMessage = "Enter a valid document name."
            return
        }
        let fileName = name.lowercased().hasSuffix(".emathica") ? name : "\(name).emathica"
        let destination = directory.appendingPathComponent(fileName, isDirectory: false)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            pendingSaveTarget = destination
            isOverwriteConfirmationPresented = true
            return
        }
        pendingSaveDirectory = nil
        Task { await publishDataDocument(destination, in: directory) }
    }

    private func confirmSaveNewDocument() {
        guard let destination = pendingSaveTarget,
              let directory = pendingSaveDirectory else { return }
        pendingSaveTarget = nil
        pendingSaveDirectory = nil
        Task { await publishDataDocument(destination, in: directory) }
    }

    private func publishDataDocument(_ url: URL, in directoryURL: URL?) async {
        do { try await store.save(to: url, directoryURL: directoryURL) }
        catch { errorMessage = "Save could not be confirmed: \(error)" }
    }

    private func exportCSV(
        _ artifact: CSVExportArtifact,
        defaultFilename: String,
        completion: @escaping (DataCSVExportOutcome) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.title = "Choose CSV export folder"
        panel.message = "Select a folder where eMathica can save the CSV file."
        panel.prompt = "Choose Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = store.currentURL?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let directory = panel.url else {
            completion(.cancelled)
            return
        }
        pendingCSVArtifact = artifact
        csvExportCompletion = completion
        pendingCSVExportDirectory = directory
        csvExportName = defaultFilename
        isCSVExportNamePromptPresented = true
    }

    private func confirmCSVExportName() {
        guard let directory = pendingCSVExportDirectory else {
            finishCSVExport(.failed("The CSV export folder is no longer available."))
            return
        }
        let didStartAccessing = directory.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing { directory.stopAccessingSecurityScopedResource() }
        }
        let name = csvExportName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains(":"), name != ".", name != ".." else {
            finishCSVExport(.failed("Enter a valid CSV file name."))
            return
        }
        let fileName = name.lowercased().hasSuffix(".csv") ? name : "\(name).csv"
        let destination = directory.appendingPathComponent(fileName, isDirectory: false)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            pendingCSVExportTarget = destination
            isCSVOverwriteConfirmationPresented = true
            return
        }
        pendingCSVExportTarget = destination
        publishCSVExport()
    }

    private func publishCSVExport() {
        guard let artifact = pendingCSVArtifact,
              let destination = pendingCSVExportTarget,
              let directory = pendingCSVExportDirectory else {
            finishCSVExport(.failed("The CSV export is no longer available."))
            return
        }
        let didStartAccessing = directory.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing { directory.stopAccessingSecurityScopedResource() }
        }
        do {
            try artifact.data.write(to: destination, options: .atomic)
            finishCSVExport(.completed)
        } catch {
            finishCSVExport(.failed("Could not export CSV: \(error.localizedDescription)"))
        }
    }

    private func finishCSVExport(_ outcome: DataCSVExportOutcome) {
        let completion = csvExportCompletion
        pendingCSVArtifact = nil
        csvExportCompletion = nil
        pendingCSVExportDirectory = nil
        pendingCSVExportTarget = nil
        isCSVExportNamePromptPresented = false
        isCSVOverwriteConfirmationPresented = false
        completion?(outcome)
    }

    private static func normalized(_ url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath()
    }

}

private enum DataReplacementAction: Equatable {
    case open
    case newTable
    case classificationPractice
    case attentionPractice
}

#Preview {
    ContentView()
}
