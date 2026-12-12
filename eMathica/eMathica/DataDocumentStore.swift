import DataAnalysis
import DataFeature
import DocumentModel
@_spi(SavePublicationAdapter) import DocumentRuntime
import Combine
import Dispatch
import Foundation
import Persistence
import SwiftUI
import Metal

#if canImport(Darwin)
import Darwin
#endif

private enum NeuralNetworkCheckpointPauseOrigin: String, Codable {
    case unknown
    case userRequested
    case hostYield
}

private enum RestoredDataStudyRecomputation {
    case transformerEncoderDecoder(TransformerEncoderDecoderStudy)
    case crossAttention(CrossAttentionStudy)
    case projectedAttention(ProjectedAttentionStudy)
}

@MainActor
final class DataDocumentStore: ObservableObject {
    @Published private(set) var table: DataTable
    @Published private(set) var transformPipeline: DataTransformPipeline
    @Published private(set) var bernoulliStudy: BernoulliStudy?
    @Published private(set) var continuousUniformStudy: ContinuousUniformStudy?
    @Published private(set) var normalStudy: NormalStudy?
    @Published private(set) var exponentialStudy: ExponentialStudy?
    @Published private(set) var binomialStudy: BinomialDistribution?
    @Published private(set) var poissonStudy: PoissonDistributionStudy?
    @Published private(set) var binomialSamplingStudy: BinomialSamplingStudy?
    @Published private(set) var poissonSamplingStudy: PoissonSamplingStudy?
    @Published private(set) var linearRegressionConfiguration: SimpleLinearRegressionConfiguration?
    @Published private(set) var linearSVMModel: LinearSVMModel?
    @Published private(set) var linearSVMExperiment: LinearSVMExperimentRecord?
    @Published private(set) var linearSVMExecutionState = LinearSVMExecutionState()
    @Published private(set) var neuralNetworkExperiment: NeuralBinaryNetworkExperimentRecord?
    @Published private(set) var neuralNetworkFloat32Experiment: NeuralBinaryNetworkFloat32ExperimentRecord?
    @Published private(set) var neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState()
    // Checkpoints advance at every mini-batch but are persistence/control state, not UI state.
    // Publishing each update would invalidate every ObservableObject subscriber during training.
    private(set) var neuralNetworkTrainingCheckpoint: NeuralBinaryNetworkTrainingCheckpointRecord?
    @Published private(set) var projectedAttentionStudy: ProjectedAttentionStudy?
    @Published private(set) var crossAttentionStudy: CrossAttentionStudy?
    @Published private(set) var transformerEncoderDecoderStudy: TransformerEncoderDecoderStudy?
    @Published private(set) var transformerEncoderDecoderResult: TransformerEncoderDecoderResult?
    @Published private(set) var isEvaluatingTransformerEncoderDecoder = false
    @Published private(set) var transformerEncoderDecoderDiagnostic: String?
    @Published private(set) var attentionLessonResult: AttentionLessonEvaluationResult?
    @Published private(set) var isEvaluatingAttentionLesson = false
    @Published private(set) var attentionLessonError: AttentionLessonEvaluationError?
    @Published private(set) var crossAttentionResult: CrossAttentionResult?
    @Published private(set) var isEvaluatingCrossAttention = false
    @Published private(set) var crossAttentionError: AttentionLessonEvaluationError?
    @Published private(set) var transformerEncoderStackResult: TransformerEncoderStackResult?
    @Published private(set) var isEvaluatingTransformerEncoderStack = false
    @Published private(set) var transformerEncoderStackDiagnostic: String?
    @Published private(set) var activeComputeTaskDescription: String?
    @Published private(set) var samplingExecutionState = DataSamplingExecutionState()
    @Published private(set) var materializationProvenance: DataMaterializationProvenance?
    @Published private(set) var documentSessionID = UUID() {
        willSet {
            if newValue != documentSessionID {
                invalidateTransformerEncoderStackEvaluation()
                invalidateTransformerEncoderDecoderEvaluation()
                invalidateAttentionLessonEvaluation()
                invalidateCrossAttentionEvaluation()
                pendingDocumentStudyRecomputations.removeAll()
                pendingDocumentStudyRecomputationSessionID = nil
                invalidateLinearSVMExecution(message: nil)
                invalidateSamplingExecution(message: nil)
                invalidateNeuralNetworkTraining(clearCheckpoint: true)
            }
        }
    }
    @Published private(set) var documentName: String
    @Published private(set) var isSaved: Bool
    @Published private(set) var isSaving: Bool
    @Published private(set) var isOpeningDocument = false
    @Published private(set) var currentURL: URL?
    @Published private(set) var diagnostic: String?

    private var history: DocumentHistory<DataDocumentContent>
    private var cachedAnalysisTransformBasisRevision: UInt64?
    private var cachedAnalysisTransformResult: DataTransformResult?
    private var hasCachedAnalysisTransformResult = false
    private var transformerEncoderStackTask: Task<TransformerEncoderStackResult, Error>?
    private var transformerEncoderStackRequestID: UUID?
    private var transformerEncoderDecoderTask: Task<TransformerEncoderDecoderResult, Error>?
    private var transformerEncoderDecoderRequestID: UUID?
    private var attentionLessonTask: Task<AttentionLessonEvaluationResult, Error>?
    private var attentionLessonRequestID: UUID?
    private var crossAttentionTask: Task<AttentionLessonEvaluationResult, Error>?
    private var crossAttentionRequestID: UUID?
    private var pendingDocumentStudyRecomputations: [RestoredDataStudyRecomputation] = []
    private var pendingDocumentStudyRecomputationSessionID: UUID?
    private var isDispatchingRestoredStudyRecomputation = false
    private var neuralNetworkTrainingTask: Task<Void, Never>?
    private var neuralNetworkCheckpointRemovalTask: Task<Void, Never>?
    private var neuralNetworkWorkerCancellation: (@Sendable () -> Void)?
    private var neuralNetworkRetiringTask: Task<Void, Never>?
    private var neuralNetworkTrainingRequestID: UUID?
    private var activeComputeTaskRequestID: UUID?
    private var linearSVMTask: Task<LinearSVMExperimentRecord, Error>?
    private var linearSVMRequestID: UUID?
    private var samplingTask: Task<Void, Never>?
    private var samplingRequestID: UUID?
    private var samplingCancellationDiagnostic: String?
    private var linearSVMCancellationDiagnostic: String?
    private var neuralNetworkPauseRequested = false
    private var neuralNetworkPauseReason: String?
    private var lastObservedMemoryPressure: DispatchSource.MemoryPressureEvent?
    private var lastDurableNeuralNetworkTrainingCheckpoint: NeuralBinaryNetworkTrainingCheckpointRecord?
    private var neuralNetworkPauseWasUserInitiated = false
    private var neuralNetworkCheckpointPauseOrigin: NeuralNetworkCheckpointPauseOrigin = .unknown
    private let neuralNetworkCheckpointSaveInterval: Duration = .seconds(10)
    private var lastNeuralNetworkCheckpointSave = ContinuousClock.now
    private let neuralNetworkViewUpdateInterval: Duration = .milliseconds(100)
    private var lastNeuralNetworkProgressViewUpdate = ContinuousClock.now
    private var lastNeuralNetworkResourceViewUpdate = ContinuousClock.now
    private var neuralNetworkCheckpointPersistenceDiagnostic: String?
    // Distinguishes an unpublished in-memory pause from a failed publication to an existing document.
    private var neuralNetworkCheckpointPublicationFailed = false
    private var currentDirectoryURL: URL?
    private(set) var requiresDirectoryAuthorization = true

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }
    private(set) var analysisBasisRevision: UInt64 = 0

    init() {
        let sample = """
        study_hours,score,student
        1,60,Ada
        2,70,Lin
        3,80,Grace
        ,90,Edsger
        not-recorded,not-recorded,Alan
        """
        let initial = try! CSVImporter.importTable(
            Data(sample.utf8),
            options: CSVImportOptions(numericColumns: ["study_hours", "score"])
        )
        table = initial
        transformPipeline = DataTransformPipeline()
        bernoulliStudy = nil
        continuousUniformStudy = nil
        normalStudy = nil
        exponentialStudy = nil
        binomialStudy = nil
        poissonStudy = nil
        binomialSamplingStudy = nil
        poissonSamplingStudy = nil
        linearRegressionConfiguration = nil
        linearSVMModel = nil
        linearSVMExperiment = nil
        neuralNetworkExperiment = nil
        neuralNetworkFloat32Experiment = nil
        projectedAttentionStudy = nil
        crossAttentionStudy = nil
        transformerEncoderDecoderStudy = nil
        transformerEncoderDecoderResult = nil
        isEvaluatingTransformerEncoderDecoder = false
        transformerEncoderDecoderDiagnostic = nil
        materializationProvenance = nil
        documentName = "示例数据"
        isSaved = false
        isSaving = false
        currentURL = nil
        history = DocumentHistory(content: DataDocumentContent(
            table: initial, bernoulliStudy: nil, continuousUniformStudy: nil, normalStudy: nil, exponentialStudy: nil,
            binomialStudy: nil,
            poissonStudy: nil,
            binomialSamplingStudy: nil,
            poissonSamplingStudy: nil,
            transformPipeline: DataTransformPipeline()
        ))
    }

    func handleThermalStateChange(_ state: ProcessInfo.ThermalState) {
        let reason: String
        switch state {
        case .serious: reason = "系统热状态偏高"
        case .critical: reason = "系统热状态达到临界"
        default: return
        }
        if neuralNetworkTrainingTask != nil {
            requestNeuralNetworkPause(reason: "\(reason)；训练将在当前完整批次后安全暂停。")
        } else {
            cancelActiveNonResumableComputeTask(reason: "\(reason)，不可恢复的计算任务已请求取消。")
        }
    }

    func handleLowPowerModeChange(_ isEnabled: Bool) {
        guard isEnabled else { return }
        if neuralNetworkTrainingTask != nil {
            requestNeuralNetworkPause(reason: "系统已启用低电量模式；训练将在当前完整批次后安全暂停。")
        } else {
            cancelActiveNonResumableComputeTask(reason: "系统已启用低电量模式，不可恢复的计算任务已请求取消。")
        }
    }

    func handleMemoryPressureChange(_ pressure: DispatchSource.MemoryPressureEvent) {
        // If Dispatch coalesces transitions, retain any elevated level until a normal-only event arrives.
        if pressure.contains(.critical) {
            lastObservedMemoryPressure = .critical
        } else if pressure.contains(.warning) {
            lastObservedMemoryPressure = .warning
        } else if pressure.contains(.normal) {
            lastObservedMemoryPressure = .normal
            return
        }
        let reason: String
        if pressure.contains(.critical) {
            reason = "系统内存压力达到临界"
        } else if pressure.contains(.warning) {
            reason = "系统内存压力进入警告状态"
        } else {
            return
        }
        if neuralNetworkTrainingTask != nil {
            requestNeuralNetworkPause(reason: "\(reason)；训练将在当前完整批次后安全暂停。")
        } else {
            cancelActiveNonResumableComputeTask(reason: "\(reason)，不可恢复的计算任务已请求取消。")
        }
    }

    func handleApplicationBackgrounded() async {
        cancelActiveNonResumableComputeTask(reason: "应用进入后台，不可恢复的计算任务已请求取消。")
        if neuralNetworkTrainingTask != nil {
            _ = await pauseNeuralNetworkTrainingForResourceDemand(
                reason: "应用进入后台；训练将在当前完整批次后安全暂停。"
            )
        }
    }

    private func requestPauseForPreviouslyObservedMemoryPressure() {
        guard !neuralNetworkPauseRequested, let lastObservedMemoryPressure else { return }
        let reason: String
        if lastObservedMemoryPressure.contains(.critical) {
            reason = "训练启动前系统内存压力已达到临界"
        } else if lastObservedMemoryPressure.contains(.warning) {
            reason = "训练启动前系统内存压力仍处于警告状态"
        } else {
            return
        }
        requestNeuralNetworkPause(reason: reason)
    }

    private func cancelActiveNonResumableComputeTask(reason: String) {
        if samplingRequestID != nil {
            cancelSamplingExecution(reason: reason)
        } else if linearSVMRequestID != nil {
            cancelLinearSVMExecution(reason: reason)
        } else if isEvaluatingAttentionLesson {
            cancelAttentionLessonEvaluation(reason: reason)
        } else if isEvaluatingTransformerEncoderStack {
            cancelTransformerEncoderStackEvaluation(reason: reason)
        }
    }

    private func requestNeuralNetworkPause(reason: String? = nil) {
        guard neuralNetworkTrainingTask != nil else { return }
        if reason == nil {
            neuralNetworkPauseWasUserInitiated = true
            neuralNetworkCheckpointPauseOrigin = .userRequested
            neuralNetworkPauseReason = nil
        } else if !neuralNetworkPauseWasUserInitiated {
            neuralNetworkCheckpointPauseOrigin = .hostYield
            neuralNetworkPauseReason = reason
        }
        neuralNetworkPauseRequested = true
        guard let reason = neuralNetworkPauseReason else { return }
        let state = neuralNetworkTrainingState
        neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
            phase: .running,
            progress: state.progress,
            lossTrace: state.lossTrace,
            result: state.result,
            float32Result: state.float32Result,
            executionProfile: state.executionProfile,
            gpuResourceObservation: state.gpuResourceObservation,
            memoryEstimate: state.memoryEstimate,
            diagnostic: reason,
            resumeConfiguration: state.resumeConfiguration,
            resumeFeatureColumnIDs: state.resumeFeatureColumnIDs,
            resumeTargetColumnID: state.resumeTargetColumnID,
            resumeNegativeLabel: state.resumeNegativeLabel,
            resumePositiveLabel: state.resumePositiveLabel
        )
    }

    @discardableResult
    func undo() -> String? {
        guard !isOpeningDocument else { return "正在打开 Data 文档，加载完成后再撤销。" }
        do {
            let previous = history.current.content
            let snapshot = try history.undo(basedOn: history.current.revision)
            let basisChanged = previous.table != snapshot.content.table
                || previous.transformPipeline != snapshot.content.transformPipeline
            install(snapshot.content, forceBasisChange: basisChanged)
            updateSavedStateForCurrentDestination()
            diagnostic = nil
            return nil
        } catch { return "Could not undo the last data change: \(error)" }
    }

    @discardableResult
    func redo() -> String? {
        guard !isOpeningDocument else { return "正在打开 Data 文档，加载完成后再重做。" }
        do {
            let previous = history.current.content
            let snapshot = try history.redo(basedOn: history.current.revision)
            let basisChanged = previous.table != snapshot.content.table
                || previous.transformPipeline != snapshot.content.transformPipeline
            install(snapshot.content, forceBasisChange: basisChanged)
            updateSavedStateForCurrentDestination()
            diagnostic = nil
            return nil
        } catch { return "Could not redo the data change: \(error)" }
    }

    @discardableResult
    func edit(rowID: RowID, columnID: ColumnID, rawValue: String) -> String? {
        guard let column = table.column(id: columnID), let rowIndex = table.rowIDs.firstIndex(of: rowID) else {
            return "The selected cell is no longer available."
        }
        let cell: TableCell
        switch column.kind {
        case .number:
            if rawValue.isEmpty {
                cell = .missing
            } else if let number = Double(rawValue.trimmingCharacters(in: .whitespacesAndNewlines)), number.isFinite {
                cell = .number(number)
            } else {
                let issue: CellIssue = Double(rawValue) == nil ? .notNumeric : .nonFiniteNumber
                cell = .invalid(rawValue: rawValue, issue: issue)
            }
        case .text:
            cell = rawValue.isEmpty ? .missing : .text(rawValue)
        case .category:
            cell = rawValue.isEmpty ? .missing : .category(rawValue)
        case .boolean:
            if rawValue.isEmpty { cell = .missing }
            else if ["true", "yes", "1"].contains(rawValue.lowercased()) { cell = .boolean(true) }
            else if ["false", "no", "0"].contains(rawValue.lowercased()) { cell = .boolean(false) }
            else { return "Enter true or false for this Boolean column." }
        }
        guard column.cells[rowIndex] != cell else {
            diagnostic = nil
            return nil
        }
        do {
            let candidate = try table.replacingCell(at: rowID, columnID: columnID, with: cell)
            try commit(candidate)
            diagnostic = nil
            return nil
        } catch {
            return tableMutationDiagnostic(for: error, fallback: "Cell edit was rejected: \(error)")
        }
    }

    @discardableResult
    func edit(
        rowID: RowID,
        columnID: ColumnID,
        rawValue: String,
        forDocumentSession sessionID: UUID
    ) -> String? {
        guard documentSessionID == sessionID else { return nil }
        return edit(rowID: rowID, columnID: columnID, rawValue: rawValue)
    }

    @discardableResult
    func pasteCells(rowID: RowID, columnID: ColumnID, text: String) -> String? {
        do {
            let matrix = try DataTablePaste.parse(text)
            guard let startingRow = table.rowIDs.firstIndex(of: rowID) else {
                return "Paste rejected: the starting row is no longer available."
            }
            let additionalRows = max(0, startingRow + matrix.rows.count - table.rowIDs.count)
            let newRowIDs = (0 ..< additionalRows).map { _ in
                RowID(rawValue: "data-row-\(UUID().uuidString)")
            }
            let candidate = try DataTablePaste.applying(
                matrix,
                to: table,
                startingAt: rowID,
                columnID: columnID,
                newRowIDs: newRowIDs
            )
            if candidate != table { try commit(candidate) }
            diagnostic = nil
            return nil
        } catch let error as DataTablePasteError {
            return pasteErrorDescription(error, startingRowID: rowID)
        } catch {
            return tableMutationDiagnostic(for: error, fallback: "Paste rejected without changing the table: \(error)")
        }
    }

    @discardableResult
    func pasteCells(
        rowID: RowID,
        columnID: ColumnID,
        text: String,
        forDocumentSession sessionID: UUID
    ) -> String? {
        guard documentSessionID == sessionID else { return nil }
        return pasteCells(rowID: rowID, columnID: columnID, text: text)
    }

    private func pasteErrorDescription(_ error: DataTablePasteError, startingRowID: RowID) -> String {
        let tableRow = table.rowIDs.firstIndex(of: startingRowID).map { $0 + 1 } ?? 1
        return switch error {
        case .emptyPaste:
            "Paste rejected: the clipboard contains no cell values."
        case let .unterminatedQuotedField(row, column):
            "Paste rejected: the quoted field at pasted row \(row), column \(column) is not closed."
        case let .charactersAfterQuotedField(row, column):
            "Paste rejected: unexpected text after a quoted field at pasted row \(row), column \(column)."
        case let .nonRectangularRow(row, expected, actual):
            "Paste rejected: pasted row \(row) has \(actual) fields; the first row has \(expected)."
        case .startCellNotFound:
            "Paste rejected: the starting cell is no longer available."
        case let .pasteExceedsColumns(startColumn, pastedColumnCount, availableColumnCount):
            "Paste rejected: starting at \(startColumn), the \(pastedColumnCount)-column block exceeds the \(availableColumnCount) remaining columns."
        case let .newRowCountMismatch(expected, actual):
            "Paste rejected: table extension needs \(expected) new row identities, received \(actual)."
        case let .invalidValue(row, column, value, expected):
            "Paste rejected: destination row \(tableRow + row - 1), column ‘\(column)’ cannot accept ‘\(value)’ as \(expected.rawValue). No cells were changed."
        }
    }

    @discardableResult
    func importTable(_ candidate: DataTable) -> String? {
        guard !isOpeningDocument else { return "正在打开 Data 文档，加载完成后再载入其他数据。" }
        let importedContent = DataDocumentContent(
            table: candidate,
            bernoulliStudy: nil,
            continuousUniformStudy: nil,
            normalStudy: nil,
            exponentialStudy: nil,
            binomialStudy: nil,
            poissonStudy: nil,
            binomialSamplingStudy: nil,
            transformPipeline: DataTransformPipeline()
        )
        documentSessionID = UUID()
        history = DocumentHistory(content: importedContent)
        install(importedContent, forceBasisChange: true)
        documentName = "Imported data"
        currentURL = nil
        currentDirectoryURL = nil
        requiresDirectoryAuthorization = true
        isSaved = false
        diagnostic = nil
        return nil
    }

    @discardableResult
    func createClassificationPracticeTable() -> String? {
        let hours = [1.0, 1.5, 2.0, 2.5, 3.5, 4.0, 4.5, 5.0]
        let quizScores = [2.0, 3.0, 4.0, 4.5, 6.0, 7.0, 8.0, 9.0]
        let labels = Array(repeating: "继续练习", count: 4) + Array(repeating: "准备充分", count: 4)
        let rowIDs = hours.indices.map { _ in RowID(rawValue: "classification-practice-row-\(UUID().uuidString)") }
        let table: DataTable
        do {
            table = try DataTable(rowIDs: rowIDs, columns: [
                DataColumn(
                    id: ColumnID(rawValue: "classification-practice-hours-\(UUID().uuidString)"),
                    name: "练习时长（小时）", kind: .number,
                    cells: hours.map(TableCell.number)
                ),
                DataColumn(
                    id: ColumnID(rawValue: "classification-practice-score-\(UUID().uuidString)"),
                    name: "模拟测验分", kind: .number,
                    cells: quizScores.map(TableCell.number)
                ),
                DataColumn(
                    id: ColumnID(rawValue: "classification-practice-outcome-\(UUID().uuidString)"),
                    name: "学习准备度", kind: .category,
                    cells: labels.map(TableCell.category)
                )
            ])
        } catch {
            return "无法创建二分类练习表：\(error.localizedDescription)"
        }

        guard importTable(table) == nil else {
            return "无法载入二分类练习表。"
        }
        documentName = "二分类练习"
        return nil
    }

    @discardableResult
    func createAttentionPracticeTable() -> String? {
        let vectors = [[1.0, 0.0], [0.0, 1.0], [1.0, 1.0], [2.0, 1.0]]
        let rowIDs = vectors.indices.map { _ in RowID(rawValue: "attention-practice-row-\(UUID().uuidString)") }
        let table: DataTable
        do {
            table = try DataTable(rowIDs: rowIDs, columns: [
                DataColumn(
                    id: ColumnID(rawValue: "attention-practice-feature-1-\(UUID().uuidString)"),
                    name: "向量维度 1",
                    kind: .number,
                    cells: vectors.map { .number($0[0]) }
                ),
                DataColumn(
                    id: ColumnID(rawValue: "attention-practice-feature-2-\(UUID().uuidString)"),
                    name: "向量维度 2",
                    kind: .number,
                    cells: vectors.map { .number($0[1]) }
                )
            ])
        } catch {
            return "无法创建 Attention 练习表：\(error.localizedDescription)"
        }

        guard importTable(table) == nil else {
            return "无法载入 Attention 练习表。"
        }
        documentName = "Attention 向量练习"
        return nil
    }

    @discardableResult
    func setBernoulliStudy(_ candidate: BernoulliStudy) -> String? {
        do {
            try commit(DataDocumentContent(table: table, bernoulliStudy: candidate, continuousUniformStudy: continuousUniformStudy, normalStudy: normalStudy, exponentialStudy: exponentialStudy,
                binomialStudy: binomialStudy,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: binomialSamplingStudy, linearRegressionConfiguration: linearRegressionConfiguration, transformPipeline: transformPipeline))
            diagnostic = nil
            return nil
        } catch { return "Could not record Bernoulli study: \(error)" }
    }

    @discardableResult
    func setContinuousUniformStudy(_ candidate: ContinuousUniformStudy) -> String? {
        do {
            try commit(DataDocumentContent(table: table, bernoulliStudy: bernoulliStudy, continuousUniformStudy: candidate, normalStudy: normalStudy, exponentialStudy: exponentialStudy,
                binomialStudy: binomialStudy,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: binomialSamplingStudy, linearRegressionConfiguration: linearRegressionConfiguration, transformPipeline: transformPipeline))
            diagnostic = nil
            return nil
        } catch { return "Could not record continuous-uniform study: \(error)" }
    }

    @discardableResult
    func setNormalStudy(_ candidate: NormalStudy) -> String? {
        do {
            try commit(DataDocumentContent(
                table: table,
                bernoulliStudy: bernoulliStudy,
                continuousUniformStudy: continuousUniformStudy,
                normalStudy: candidate,
                exponentialStudy: exponentialStudy,
                binomialStudy: binomialStudy,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: binomialSamplingStudy,
                linearRegressionConfiguration: linearRegressionConfiguration,
                transformPipeline: transformPipeline
            ))
            diagnostic = nil
            return nil
        } catch { return "Could not record normal-distribution study: \(error)" }
    }

    @discardableResult
    func setExponentialStudy(_ candidate: ExponentialStudy) -> String? {
        do {
            try commit(DataDocumentContent(
                table: table,
                bernoulliStudy: bernoulliStudy,
                continuousUniformStudy: continuousUniformStudy,
                normalStudy: normalStudy,
                exponentialStudy: candidate,
                binomialStudy: binomialStudy,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: binomialSamplingStudy,
                linearRegressionConfiguration: linearRegressionConfiguration,
                transformPipeline: transformPipeline
            ))
            diagnostic = nil
            return nil
        } catch { return "Could not record exponential-distribution study: \(error)" }
    }

    @discardableResult
    func setBinomialStudy(_ candidate: BinomialDistribution) -> String? {
        do {
            try commit(DataDocumentContent(
                table: table,
                bernoulliStudy: bernoulliStudy,
                continuousUniformStudy: continuousUniformStudy,
                normalStudy: normalStudy,
                exponentialStudy: exponentialStudy,
                binomialStudy: candidate,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: binomialSamplingStudy,
                linearRegressionConfiguration: linearRegressionConfiguration,
                transformPipeline: transformPipeline
            ))
            diagnostic = nil
            return nil
        } catch { return "Could not record binomial distribution study: \(error)" }
    }

    @discardableResult
    func setPoissonStudy(_ candidate: PoissonDistributionStudy) -> String? {
        do {
            try commit(DataDocumentContent(
                table: table,
                bernoulliStudy: bernoulliStudy,
                continuousUniformStudy: continuousUniformStudy,
                normalStudy: normalStudy,
                exponentialStudy: exponentialStudy,
                binomialStudy: binomialStudy,
                poissonStudy: candidate,
                binomialSamplingStudy: binomialSamplingStudy,
                linearRegressionConfiguration: linearRegressionConfiguration,
                transformPipeline: transformPipeline
            ))
            diagnostic = nil
            return nil
        } catch { return "Could not record Poisson distribution study: \(error)" }
    }

    @discardableResult
    func setBinomialSamplingStudy(_ candidate: BinomialSamplingStudy) -> String? {
        do {
            try commit(DataDocumentContent(
                table: table,
                bernoulliStudy: bernoulliStudy,
                continuousUniformStudy: continuousUniformStudy,
                normalStudy: normalStudy,
                exponentialStudy: exponentialStudy,
                binomialStudy: binomialStudy,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: candidate,
                linearRegressionConfiguration: linearRegressionConfiguration,
                transformPipeline: transformPipeline
            ))
            diagnostic = nil
            return nil
        } catch { return "Could not record binomial sampling study: \(error)" }
    }

    @discardableResult
    func setPoissonSamplingStudy(_ candidate: PoissonSamplingStudy) -> String? {
        do {
            try commit(DataDocumentContent(
                table: table,
                bernoulliStudy: bernoulliStudy,
                continuousUniformStudy: continuousUniformStudy,
                normalStudy: normalStudy,
                exponentialStudy: exponentialStudy,
                binomialStudy: binomialStudy,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: binomialSamplingStudy,
                poissonSamplingStudy: candidate,
                linearRegressionConfiguration: linearRegressionConfiguration,
                transformPipeline: transformPipeline
            ))
            diagnostic = nil
            return nil
        } catch { return "Could not record Poisson sampling study: \(error)" }
    }

    @discardableResult
    func setLinearRegressionConfiguration(_ candidate: SimpleLinearRegressionConfiguration) -> String? {
        do {
            try commit(DataDocumentContent(
                table: table,
                bernoulliStudy: bernoulliStudy,
                continuousUniformStudy: continuousUniformStudy,
                normalStudy: normalStudy, exponentialStudy: exponentialStudy,
                binomialStudy: binomialStudy,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: binomialSamplingStudy,
                linearRegressionConfiguration: candidate,
                transformPipeline: transformPipeline
            ))
            diagnostic = nil
            return nil
        } catch { return "无法保存线性回归配置：\(error)" }
    }

    @discardableResult
    func setLinearRegressionConfiguration(
        _ candidate: SimpleLinearRegressionConfiguration,
        forDocumentSession sessionID: UUID
    ) -> String? {
        guard documentSessionID == sessionID else { return nil }
        return setLinearRegressionConfiguration(candidate)
    }

    func createEmptyTable() {
        guard !isOpeningDocument else {
            diagnostic = "正在打开 Data 文档，加载完成后再新建表格。"
            return
        }
        let empty = DataTable()
        history = DocumentHistory(content: DataDocumentContent(
            table: empty, bernoulliStudy: nil, continuousUniformStudy: nil, normalStudy: nil, exponentialStudy: nil,
            binomialStudy: nil,
            poissonStudy: nil,
            binomialSamplingStudy: nil,
            transformPipeline: DataTransformPipeline()
        ))
        install(history.current.content, forceBasisChange: true)
        documentSessionID = UUID()
        documentName = "New table"
        isSaved = false
        currentURL = nil
        currentDirectoryURL = nil
        requiresDirectoryAuthorization = true
        diagnostic = nil
    }

    @discardableResult
    func addRow() -> String? {
        do {
            let candidate = try table.addingRow(id: RowID(rawValue: "data-row-\(UUID().uuidString)"))
            try commit(candidate)
            diagnostic = nil
            return nil
        } catch { return tableMutationDiagnostic(for: error, fallback: "Could not add a row: \(error)") }
    }

    @discardableResult
    func addColumn(name: String, kind: ColumnKind) -> String? {
        do {
            let candidate = try table.addingColumn(
                id: ColumnID(rawValue: "data-column-\(UUID().uuidString)"),
                name: name,
                kind: kind
            )
            try commit(candidate)
            diagnostic = nil
            return nil
        } catch { return tableMutationDiagnostic(for: error, fallback: "Could not add column: \(error)") }
    }

    @discardableResult
    func removeRow(id: RowID) -> String? {
        do {
            try commit(table.removingRow(id: id))
            diagnostic = nil
            return nil
        } catch { return tableMutationDiagnostic(for: error, fallback: "Could not remove row: \(error)") }
    }

    @discardableResult
    func removeColumn(id: ColumnID) -> String? {
        guard !transformPipeline.referencedColumnIDs.contains(id) else {
            return "Clear analysis filters that reference this column before deleting it."
        }
        do {
            try commit(table.removingColumn(id: id))
            diagnostic = nil
            return nil
        } catch { return tableMutationDiagnostic(for: error, fallback: "Could not remove column: \(error)") }
    }

    @discardableResult
    func renameColumn(id: ColumnID, name: String) -> String? {
        do {
            try commit(table.renamingColumn(id: id, to: name))
            diagnostic = nil
            return nil
        } catch { return tableMutationDiagnostic(for: error, fallback: "Could not rename column: \(error)") }
    }

    @discardableResult
    func appendCategoryFilter(columnID: ColumnID, value: String) -> String? {
        do {
            let candidate = transformPipeline.appending(.categoryEquals(columnID: columnID, value: value))
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch { return "Could not add analysis filter: \(error)" }
    }

    @discardableResult
    func appendTextFilter(columnID: ColumnID, value: String) -> String? {
        do {
            let candidate = transformPipeline.appending(.textEquals(columnID: columnID, value: value))
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch { return "Could not filter text values: \(error)" }
    }

    @discardableResult
    func appendNumericRangeFilter(columnID: ColumnID, minimum: Double, maximum: Double) -> String? {
        do {
            let candidate = transformPipeline.appending(
                .numberBetween(columnID: columnID, minimum: minimum, maximum: maximum)
            )
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch { return "Could not add numeric range filter: \(error)" }
    }

    @discardableResult
    func appendValidValueFilter(columnID: ColumnID) -> String? {
        do {
            let candidate = transformPipeline.appending(.requireValidValue(columnID: columnID))
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch { return "Could not add valid-value filter: \(error)" }
    }

    @discardableResult
    func appendMissingNumberReplacement(columnID: ColumnID, value: Double) -> String? {
        do {
            let candidate = transformPipeline.appending(
                .replaceMissingNumber(columnID: columnID, value: value)
            )
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch { return "Could not fill missing numeric values: \(error)" }
    }

    @discardableResult
    func appendMissingCategoryReplacement(columnID: ColumnID, value: String) -> String? {
        do {
            let candidate = transformPipeline.appending(
                .replaceMissingCategory(columnID: columnID, value: value)
            )
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch { return "Could not fill missing category values: \(error)" }
    }

    @discardableResult
    func appendMissingTextReplacement(columnID: ColumnID, value: String) -> String? {
        do {
            let candidate = transformPipeline.appending(
                .replaceMissingText(columnID: columnID, value: value)
            )
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch { return "Could not fill missing text values: \(error)" }
    }

    @discardableResult
    func appendTextNormalization(columnID: ColumnID, mode: TextNormalizationMode) -> String? {
        do {
            let candidate = transformPipeline.appending(.normalizeText(columnID: columnID, mode: mode))
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch { return "Could not normalize text values: \(error)" }
    }

    @discardableResult
    func appendComputedNumericColumn(name: String, expression: DataExpression) -> String? {
        do {
            let id = ColumnID(rawValue: "derived-\(UUID().uuidString.lowercased())")
            let candidate = transformPipeline.appending(
                .computedNumericColumn(id: id, name: name, expression: expression)
            )
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch { return "Could not add calculated column: \(error)" }
    }

    @discardableResult
    func updateComputedNumericColumn(at index: Int, name: String, expression: DataExpression) -> String? {
        do {
            let candidate = try transformPipeline.replacingComputedNumericColumn(
                at: index,
                name: name,
                expression: expression
            )
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch { return "Could not update calculated column: \(error)" }
    }

    @discardableResult
    func appendColumnProjection(columnIDs: [ColumnID]) -> String? {
        do {
            let candidate = transformPipeline.appending(.projectColumns(columnIDs: columnIDs))
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch { return "Could not select analysis columns: \(error)" }
    }

    @discardableResult
    func appendGroupedNumericSummary(
        groupColumnID: ColumnID,
        valueColumnID: ColumnID,
        missingPolicy: MissingValuePolicy,
        varianceConvention: VarianceConvention
    ) -> String? {
        do {
            let candidate = transformPipeline.appending(.groupedNumericSummary(
                groupColumnID: groupColumnID,
                valueColumnID: valueColumnID,
                missingPolicy: missingPolicy,
                varianceConvention: varianceConvention
            ))
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch { return "Could not summarize values by category: \(error)" }
    }

    @discardableResult
    func clearTransformPipeline() -> String? {
        do {
            try commitTransformPipeline(DataTransformPipeline())
            diagnostic = nil
            return nil
        } catch { return "Could not clear analysis filters: \(error)" }
    }

    @discardableResult
    func removeTransformStep(at index: Int) -> String? {
        do {
            let candidate = try transformPipeline.removingStep(at: index)
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch {
            return "无法移除该分析步骤：移除后流水线无法执行；当前步骤和分析样本均未更改。"
        }
    }

    @discardableResult
    func moveTransformStep(from sourceIndex: Int, to destinationIndex: Int) -> String? {
        do {
            let candidate = try transformPipeline.movingStep(from: sourceIndex, to: destinationIndex)
            try commitTransformPipeline(candidate)
            diagnostic = nil
            return nil
        } catch { return "Could not reorder analysis steps: \(error)" }
    }

    private func commitTransformPipeline(_ candidate: DataTransformPipeline) throws {
        let result = try DataExpressionRuntime.execute(on: table, pipeline: candidate)
        try commit(DataDocumentContent(
            table: table,
            bernoulliStudy: bernoulliStudy,
            continuousUniformStudy: continuousUniformStudy,
            normalStudy: normalStudy,
            exponentialStudy: exponentialStudy,
            binomialStudy: binomialStudy,
            poissonStudy: poissonStudy,
            binomialSamplingStudy: binomialSamplingStudy,
            linearRegressionConfiguration: linearRegressionConfiguration,
            transformPipeline: candidate
        ), changesAnalysisBasis: true)
        cacheAnalysisTransformResult(candidate.isEmpty ? nil : result)
    }

    private func cacheAnalysisTransformResult(_ result: DataTransformResult?) {
        cachedAnalysisTransformBasisRevision = analysisBasisRevision
        cachedAnalysisTransformResult = result
        hasCachedAnalysisTransformResult = true
    }

    var analysisTransformResult: DataTransformResult? {
        if hasCachedAnalysisTransformResult,
           cachedAnalysisTransformBasisRevision == analysisBasisRevision {
            return cachedAnalysisTransformResult
        }
        let result = transformPipeline.isEmpty
            ? nil
            : try? DataExpressionRuntime.execute(on: table, pipeline: transformPipeline)
        cacheAnalysisTransformResult(result)
        return result
    }

    var analysisTable: DataTable {
        analysisTransformResult?.table ?? table
    }

    @discardableResult
    func materializeAnalysisAsNewDocument() -> String? {
        guard !isOpeningDocument else { return "正在打开 Data 文档，加载完成后再物化分析结果。" }
        guard !isSaving else { return "Wait for the current save to finish before creating a materialized document." }
        guard !transformPipeline.isEmpty else { return "Add at least one analysis step before materializing a new table." }
        do {
            let materialization = try DataTableMaterialization.make(
                from: table,
                applying: transformPipeline,
                evaluateExpression: try DataExpressionRuntime.makeEvaluator(for: transformPipeline)
            )
            let content = DataDocumentContent(
                table: materialization.table,
                bernoulliStudy: nil,
                continuousUniformStudy: nil,
                normalStudy: nil,
                exponentialStudy: nil,
                binomialStudy: nil,
                poissonStudy: nil,
                binomialSamplingStudy: nil,
                transformPipeline: DataTransformPipeline(),
                materializationProvenance: materialization.provenance
            )
            history = DocumentHistory(content: content)
            install(content, forceBasisChange: true)
            documentSessionID = UUID()
            documentName = "Materialized data"
            currentURL = nil
            currentDirectoryURL = nil
            requiresDirectoryAuthorization = true
            isSaved = false
            diagnostic = nil
            return nil
        } catch {
            return "Could not create a materialized table: \(error)"
        }
    }

    func save(to url: URL, directoryURL: URL? = nil) async throws {
        guard !isOpeningDocument else { throw DataDocumentStoreError.documentAlreadyOpening }
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        let hasSecurityScopedAccess = url.startAccessingSecurityScopedResource()
        let destinationDirectory = directoryURL ?? currentDirectoryURL ?? url.deletingLastPathComponent()
        let hasDirectoryAccess = destinationDirectory.startAccessingSecurityScopedResource()
        defer {
            if hasDirectoryAccess { destinationDirectory.stopAccessingSecurityScopedResource() }
            if hasSecurityScopedAccess { url.stopAccessingSecurityScopedResource() }
        }
        let destination = DataDocumentPublisher.normalizedURL(url)
        guard destination.pathExtension.lowercased() == EmathicaDocumentArchive.fileExtension else {
            throw DataDocumentStoreError.invalidFileExtension
        }
        let identity = SaveDestinationIdentity(token: destination.path)
        let capture = history.captureCommittedForSave(to: identity)
        let neuralCheckpoint = neuralNetworkTrainingCheckpoint
        let checkpointPauseOrigin = neuralNetworkCheckpointPauseOrigin
        let snapshot = DocumentSnapshot(
            documentID: capture.snapshot.documentID,
            revision: capture.snapshot.revision,
            content: capture.snapshot.content
        )
        let receipt: DocumentSavePublicationReceipt
        do {
            receipt = try await Task.detached(priority: .userInitiated) {
                let partitions = try DataDocumentPartitionCodec.encodeStreamed(
                    snapshot.content, neuralNetworkTrainingCheckpoint: neuralCheckpoint,
                    checkpointPauseOrigin: checkpointPauseOrigin
                )
                let archiveSnapshot = DocumentSnapshot(
                    documentID: snapshot.documentID,
                    revision: snapshot.revision,
                    content: partitions
                )
                return try DataDocumentPublisher.publish(archiveSnapshot, capture: capture, to: url)
            }.value
        } catch let failure as DataDocumentPublishError {
            if case let .publicationUnknown(stage, code) = failure,
               stage == "opening parent directory", (code == EPERM || code == EACCES) {
                requiresDirectoryAuthorization = true
            }
            throw failure
        }
        let acknowledgement = try history.acknowledgeSave(capture, receipt: receipt)
        currentURL = url
        currentDirectoryURL = destinationDirectory
        if directoryURL != nil { requiresDirectoryAuthorization = false }
        documentName = destination.deletingPathExtension().lastPathComponent
        isSaved = acknowledgement.currentRevisionIsSaved
        diagnostic = nil
        lastDurableNeuralNetworkTrainingCheckpoint = neuralCheckpoint
        reconcileNeuralNetworkCheckpointPersistenceAfterSuccessfulSave(neuralCheckpoint)
    }

    private func reconcileNeuralNetworkCheckpointPersistenceAfterSuccessfulSave(
        _ savedCheckpoint: NeuralBinaryNetworkTrainingCheckpointRecord?
    ) {
        guard isSaved, let savedCheckpoint,
              neuralNetworkTrainingCheckpoint == savedCheckpoint else { return }

        neuralNetworkCheckpointPersistenceDiagnostic = nil
        neuralNetworkCheckpointPublicationFailed = false
        guard let current = neuralNetworkTrainingState.diagnostic else { return }

        let updatedDiagnostic: String
        if let marker = current.range(of: "训练已安全暂停，检查点暂时只在内存中。") {
            updatedDiagnostic = String(current[..<marker.lowerBound])
                + "训练已安全暂停，检查点已写入当前 Data 文档，可继续训练。"
        } else if current.hasPrefix("训练已暂停；检查点暂时只在内存中。") {
            updatedDiagnostic = "训练已暂停；检查点已写入当前 Data 文档，可继续训练。"
        } else if current.contains("暂时只在内存中")
                    || current.contains("无法持久化训练检查点")
                    || current.contains("当前 Data 文档尚未保存到文件")
                    || current.contains("重新授权文档文件夹") {
            updatedDiagnostic = "当前训练检查点已写入 Data 文档；重开后可继续训练。"
        } else {
            return
        }

        let state = neuralNetworkTrainingState
        neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
            phase: state.phase == .failed ? .paused : state.phase,
            progress: state.progress,
            lossTrace: state.lossTrace,
            result: state.result,
            float32Result: state.float32Result,
            executionProfile: state.executionProfile,
            gpuResourceObservation: state.gpuResourceObservation,
            memoryEstimate: state.memoryEstimate,
            diagnostic: updatedDiagnostic,
            resumeConfiguration: state.resumeConfiguration,
            resumeFeatureColumnIDs: state.resumeFeatureColumnIDs,
            resumeTargetColumnID: state.resumeTargetColumnID,
            resumeNegativeLabel: state.resumeNegativeLabel,
            resumePositiveLabel: state.resumePositiveLabel
        )
    }

    func open(from url: URL, directoryURL: URL? = nil) throws {
        guard !isOpeningDocument else { throw DataDocumentStoreError.documentAlreadyOpening }
        guard !isSaving else { throw DataDocumentStoreError.documentSaveInProgress }
        guard neuralNetworkCheckpointRemovalTask == nil else {
            throw DataDocumentStoreError.trainingCheckpointCancellationInProgress
        }
        let hasSecurityScopedAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasSecurityScopedAccess { url.stopAccessingSecurityScopedResource() }
        }
        let source = Self.normalizedURL(url)
        let selectedDirectory = directoryURL ?? url.deletingLastPathComponent()
        let hasDirectoryAccess = selectedDirectory.startAccessingSecurityScopedResource()
        defer {
            if hasDirectoryAccess { selectedDirectory.stopAccessingSecurityScopedResource() }
        }
        guard source.pathExtension.lowercased() == EmathicaDocumentArchive.fileExtension else {
            throw DataDocumentStoreError.invalidFileExtension
        }
        let decoded = try DataDocumentPartitionCodec.decodeDocument(from: url)
        installOpenedDocument(decoded, from: source, directoryURL: selectedDirectory)
    }

    func openAsynchronously(from url: URL, directoryURL: URL? = nil) async throws {
        guard !isOpeningDocument else { throw DataDocumentStoreError.documentAlreadyOpening }
        guard !isSaving else { throw DataDocumentStoreError.documentSaveInProgress }
        guard neuralNetworkCheckpointRemovalTask == nil else {
            throw DataDocumentStoreError.trainingCheckpointCancellationInProgress
        }
        isOpeningDocument = true
        defer { isOpeningDocument = false }
        let hasSecurityScopedAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasSecurityScopedAccess { url.stopAccessingSecurityScopedResource() }
        }
        let source = Self.normalizedURL(url)
        let selectedDirectory = directoryURL ?? url.deletingLastPathComponent()
        let hasDirectoryAccess = selectedDirectory.startAccessingSecurityScopedResource()
        defer {
            if hasDirectoryAccess { selectedDirectory.stopAccessingSecurityScopedResource() }
        }
        guard source.pathExtension.lowercased() == EmathicaDocumentArchive.fileExtension else {
            throw DataDocumentStoreError.invalidFileExtension
        }
        let decoded = try await Task.detached(priority: .userInitiated) {
            try DataDocumentPartitionCodec.decodeDocument(from: url)
        }.value
        // Decoding has completed; restored studies can now enter the normal compute slot.
        // No suspension occurs between releasing the gate and installing the decoded state.
        isOpeningDocument = false
        installOpenedDocument(decoded, from: source, directoryURL: selectedDirectory)
    }

    private func installOpenedDocument(
        _ decoded: (documentID: DocumentID, revision: DocumentRevision, content: DataDocumentContent,
                    neuralNetworkTrainingCheckpoint: NeuralBinaryNetworkTrainingCheckpointRecord?,
                    checkpointPauseOrigin: NeuralNetworkCheckpointPauseOrigin),
        from source: URL,
        directoryURL selectedDirectory: URL
    ) {
        let restored = decoded.content
        history = DocumentHistory(restoring: DocumentSnapshot(
            documentID: decoded.documentID,
            revision: decoded.revision,
            content: restored
        ))
        install(restored, forceBasisChange: true)
        documentSessionID = UUID()
        currentURL = source
        currentDirectoryURL = selectedDirectory
        requiresDirectoryAuthorization = true
        documentName = source.deletingPathExtension().lastPathComponent
        isSaved = true
        diagnostic = nil
        neuralNetworkTrainingCheckpoint = decoded.neuralNetworkTrainingCheckpoint
        lastDurableNeuralNetworkTrainingCheckpoint = decoded.neuralNetworkTrainingCheckpoint
        neuralNetworkCheckpointPauseOrigin = decoded.checkpointPauseOrigin
        neuralNetworkPauseWasUserInitiated = decoded.checkpointPauseOrigin != .hostYield
        restoreNeuralNetworkTrainingCheckpointIfValid()
        enqueueRestoredStudyRecomputations(forDocumentSession: documentSessionID)
    }

    private func enqueueRestoredStudyRecomputations(forDocumentSession sessionID: UUID) {
        var requests: [RestoredDataStudyRecomputation] = []
        if let study = transformerEncoderDecoderStudy {
            requests.append(.transformerEncoderDecoder(study))
        }
        if let study = crossAttentionStudy {
            requests.append(.crossAttention(study))
        }
        if let study = projectedAttentionStudy {
            requests.append(.projectedAttention(study))
        }
        pendingDocumentStudyRecomputations = requests
        pendingDocumentStudyRecomputationSessionID = sessionID
        startNextRestoredStudyRecomputationIfPossible()
    }

    private func startNextRestoredStudyRecomputationIfPossible() {
        guard activeComputeTaskRequestID == nil,
              let sessionID = pendingDocumentStudyRecomputationSessionID,
              sessionID == documentSessionID else { return }
        while !pendingDocumentStudyRecomputations.isEmpty {
            let request = pendingDocumentStudyRecomputations.removeFirst()
            switch request {
            case let .transformerEncoderDecoder(study):
                guard transformerEncoderDecoderStudy == study else { continue }
                isDispatchingRestoredStudyRecomputation = true
                evaluateTransformerEncoderDecoder(forDocumentSession: sessionID)
                isDispatchingRestoredStudyRecomputation = false
            case let .crossAttention(study):
                guard crossAttentionStudy == study else { continue }
                isDispatchingRestoredStudyRecomputation = true
                evaluateCrossAttention(study, forDocumentSession: sessionID)
                isDispatchingRestoredStudyRecomputation = false
            case let .projectedAttention(study):
                guard projectedAttentionStudy == study else { continue }
                let request: AttentionLessonRequest = study.multiHeadConfiguration == nil
                    ? .projectedStudy(study)
                    : .multiHeadStudy(study)
                isDispatchingRestoredStudyRecomputation = true
                evaluateAttentionLesson(request, forDocumentSession: sessionID)
                isDispatchingRestoredStudyRecomputation = false
            }
            if activeComputeTaskRequestID != nil { return }
        }
        pendingDocumentStudyRecomputationSessionID = nil
    }

    private func cancelPendingRestoredStudyRecomputationsForUserAction() {
        guard !isDispatchingRestoredStudyRecomputation else { return }
        pendingDocumentStudyRecomputations.removeAll()
        pendingDocumentStudyRecomputationSessionID = nil
    }

    private func commit(_ candidate: DataTable) throws {
        let schemaChanged = table.columns.count != candidate.columns.count
            || zip(table.columns, candidate.columns).contains { pair in
                let (currentColumn, candidateColumn) = pair
                return currentColumn.id != candidateColumn.id
                    || currentColumn.name != candidateColumn.name
                    || currentColumn.kind != candidateColumn.kind
            }
        let containsGroupedSummary = transformPipeline.steps.contains { step in
            if case .groupedNumericSummary = step { return true }
            return false
        }
        let containsComputedColumn = transformPipeline.steps.contains { step in
            if case .computedNumericColumn = step { return true }
            return false
        }
        if containsGroupedSummary || (schemaChanged && containsComputedColumn) {
            do {
                _ = try DataExpressionRuntime.execute(on: candidate, pipeline: transformPipeline)
            } catch {
                throw DataDocumentStoreError.analysisPipelineWouldBecomeInvalid
            }
        }
        try commit(DataDocumentContent(table: candidate, bernoulliStudy: bernoulliStudy, continuousUniformStudy: continuousUniformStudy, normalStudy: normalStudy, exponentialStudy: exponentialStudy,
                binomialStudy: binomialStudy,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: binomialSamplingStudy, linearRegressionConfiguration: linearRegressionConfiguration, transformPipeline: transformPipeline), changesAnalysisBasis: true)
    }

    private func tableMutationDiagnostic(for error: Error, fallback: @autoclosure () -> String) -> String {
        guard let storeError = error as? DataDocumentStoreError,
              case .analysisPipelineWouldBecomeInvalid = storeError else {
            return fallback()
        }
        return storeError.localizedDescription
    }

    private func commit(
        _ candidate: DataDocumentContent,
        changesAnalysisBasis: Bool = false,
        clearsLinearSVMExperiment: Bool = false,
        clearsPoissonSamplingStudy: Bool = false,
        preservesMaterializationProvenance: Bool = true
    ) throws {
        guard !isOpeningDocument else { throw DataDocumentStoreError.documentAlreadyOpening }
        let current = history.current.content
        if changesAnalysisBasis { invalidateNeuralNetworkTraining(clearCheckpoint: true) }
        let committed = DataDocumentContent(
            table: candidate.table,
            bernoulliStudy: candidate.bernoulliStudy,
            continuousUniformStudy: candidate.continuousUniformStudy,
            normalStudy: candidate.normalStudy,
            exponentialStudy: candidate.exponentialStudy,
            binomialStudy: candidate.binomialStudy,
            poissonStudy: candidate.poissonStudy,
            binomialSamplingStudy: candidate.binomialSamplingStudy,
            poissonSamplingStudy: candidate.poissonSamplingStudy
                ?? (clearsPoissonSamplingStudy ? nil : current.poissonSamplingStudy),
            linearRegressionConfiguration: candidate.linearRegressionConfiguration,
            transformPipeline: candidate.transformPipeline,
            linearSVMModel: candidate.linearSVMExperiment?.model ?? candidate.linearSVMModel ?? current.linearSVMModel,
            linearSVMExperiment: candidate.linearSVMExperiment ?? (clearsLinearSVMExperiment ? nil : current.linearSVMExperiment),
            neuralNetworkExperiment: candidate.neuralNetworkExperiment ?? current.neuralNetworkExperiment,
            neuralNetworkFloat32Experiment: candidate.neuralNetworkFloat32Experiment ?? current.neuralNetworkFloat32Experiment,
            projectedAttentionStudy: candidate.projectedAttentionStudy ?? current.projectedAttentionStudy,
            crossAttentionStudy: candidate.crossAttentionStudy ?? current.crossAttentionStudy,
            transformerEncoderDecoderStudy: candidate.transformerEncoderDecoderStudy
                ?? current.transformerEncoderDecoderStudy,
            materializationProvenance: candidate.materializationProvenance
                ?? (preservesMaterializationProvenance ? current.materializationProvenance : nil)
        )
        let previousRevision = history.current.revision
        _ = try history.commit(committed, basedOn: previousRevision)
        guard history.current.revision != previousRevision else { return }
        install(committed, forceBasisChange: changesAnalysisBasis)
        isSaved = false
    }

    private func install(_ content: DataDocumentContent, forceBasisChange: Bool = false) {
        if projectedAttentionStudy != content.projectedAttentionStudy {
            invalidateTransformerEncoderStackEvaluation()
            invalidateAttentionLessonEvaluation()
        }
        if crossAttentionStudy != content.crossAttentionStudy {
            invalidateCrossAttentionEvaluation()
        }
        if transformerEncoderDecoderStudy != content.transformerEncoderDecoderStudy {
            invalidateTransformerEncoderDecoderEvaluation()
        }
        if forceBasisChange { analysisBasisRevision &+= 1 }
        table = content.table
        bernoulliStudy = content.bernoulliStudy
        continuousUniformStudy = content.continuousUniformStudy
        normalStudy = content.normalStudy
        exponentialStudy = content.exponentialStudy
        binomialStudy = content.binomialStudy
        poissonStudy = content.poissonStudy
        binomialSamplingStudy = content.binomialSamplingStudy
        poissonSamplingStudy = content.poissonSamplingStudy
        linearRegressionConfiguration = content.linearRegressionConfiguration
        transformPipeline = content.transformPipeline
        linearSVMModel = content.linearSVMModel
        linearSVMExperiment = content.linearSVMExperiment
        neuralNetworkExperiment = content.neuralNetworkExperiment
        neuralNetworkFloat32Experiment = content.neuralNetworkFloat32Experiment
        projectedAttentionStudy = content.projectedAttentionStudy
        crossAttentionStudy = content.crossAttentionStudy
        transformerEncoderDecoderStudy = content.transformerEncoderDecoderStudy
        materializationProvenance = content.materializationProvenance
    }

    func keepLinearSVMModel(_ model: LinearSVMModel) -> String? {
        guard model.convergence == .converged else { return "只有已收敛的 SVM 模型才能保存用于预测。" }
        do {
            try commit(DataDocumentContent(
                table: table,
                bernoulliStudy: bernoulliStudy,
                continuousUniformStudy: continuousUniformStudy,
                normalStudy: normalStudy, exponentialStudy: exponentialStudy,
                binomialStudy: binomialStudy,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: binomialSamplingStudy, linearRegressionConfiguration: linearRegressionConfiguration,
                transformPipeline: transformPipeline,
                linearSVMModel: model
            ), clearsLinearSVMExperiment: true)
            diagnostic = nil
            return nil
        } catch {
            return "无法保存 SVM 预测模型：\(error)"
        }
    }

    func keepLinearSVMExperiment(_ record: LinearSVMExperimentRecord) -> String? {
        do {
            try commit(DataDocumentContent(
                table: table,
                bernoulliStudy: bernoulliStudy,
                continuousUniformStudy: continuousUniformStudy,
                normalStudy: normalStudy, exponentialStudy: exponentialStudy,
                binomialStudy: binomialStudy,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: binomialSamplingStudy, linearRegressionConfiguration: linearRegressionConfiguration,
                transformPipeline: transformPipeline,
                linearSVMModel: record.model,
                linearSVMExperiment: record
            ))
            diagnostic = nil
            return nil
        } catch {
            return "无法保存 SVM 实验报告：\(error)"
        }
    }

    func startLinearSVMExecution(
        _ request: LinearSVMExecutionRequest,
        forDocumentSession sessionID: UUID
    ) {
        guard documentSessionID == sessionID else { return }
        if case let .fit(_, _, _, _, _, _, _, requestedBasisRevision) = request,
           let requestedBasisRevision, requestedBasisRevision != analysisBasisRevision {
            linearSVMExecutionState = LinearSVMExecutionState(
                phase: .failed, diagnostic: "Data 分析样本已更新，请重新提交 SVM 训练。"
            )
            return
        }
        guard linearSVMTask == nil else {
            linearSVMExecutionState = LinearSVMExecutionState(
                phase: .failed, diagnostic: "SVM 任务仍在结束，请稍后重试。"
            )
            return
        }
        let requestID = UUID()
        guard acquireComputeTask("线性 SVM", requestID: requestID) else {
            linearSVMExecutionState = LinearSVMExecutionState(
                phase: .failed, diagnostic: computeTaskBusyDiagnostic(for: "线性 SVM")
            )
            return
        }
        linearSVMRequestID = requestID
        linearSVMCancellationDiagnostic = nil
        linearSVMExecutionState = LinearSVMExecutionState(phase: .running)
        let tableSnapshot = analysisTable
        let task = Task.detached(priority: .userInitiated) { [weak self] () throws -> LinearSVMExperimentRecord in
            let split: LinearSVMDataSplit
            let trainingData: LinearSVMTrainingData
            let testData: LinearSVMTrainingData
            let configuration: LinearSVMConfiguration
            switch request {
            case let .fit(featureColumnIDs, targetColumnID, negativeLabel, positiveLabel, testFraction, seed, requestedConfiguration, _):
                split = try LinearSVMDataSplit.stratifiedHoldout(
                    table: tableSnapshot, targetColumnID: targetColumnID, negativeLabel: negativeLabel,
                    positiveLabel: positiveLabel, testFraction: testFraction, seed: seed
                )
                trainingData = try LinearSVMTrainingData(
                    table: tableSnapshot, selectedRowIDs: split.trainingRowIDs, featureColumnIDs: featureColumnIDs,
                    targetColumnID: targetColumnID, negativeLabel: negativeLabel, positiveLabel: positiveLabel
                )
                testData = try LinearSVMTrainingData(
                    table: tableSnapshot, selectedRowIDs: split.testRowIDs, featureColumnIDs: featureColumnIDs,
                    targetColumnID: targetColumnID, negativeLabel: negativeLabel, positiveLabel: positiveLabel
                )
                configuration = requestedConfiguration
            case let .retrain(record):
                guard let savedTrainingData = record.trainingData, let savedTestData = record.testData else {
                    throw LinearSVMError.invalidExperimentRecord
                }
                split = record.split
                trainingData = savedTrainingData
                testData = savedTestData
                configuration = record.model.configuration
            }
            let model = try await LinearSVMTrainer.fit(trainingData, configuration: configuration) { [weak store = self] progress in
                await store?.receiveLinearSVMProgress(progress, requestID: requestID, sessionID: sessionID)
            }
            try Task.checkCancellation()
            let report = try LinearSVMEvaluator.evaluate(model, testData: testData)
            return try LinearSVMExperimentRecord(
                split: split, model: model, report: report,
                trainingData: trainingData, testData: testData
            )
        }
        linearSVMTask = task
        Task { [weak self] in
            defer {
                self?.linearSVMTask = nil
                self?.releaseComputeTask(requestID: requestID)
            }
            do {
                let experiment = try await task.value
                guard let self, self.linearSVMRequestID == requestID,
                      self.documentSessionID == sessionID else { return }
                self.linearSVMExecutionState = LinearSVMExecutionState(phase: .completed, experiment: experiment)
                self.linearSVMRequestID = nil
            } catch is CancellationError {
                guard let self else { return }
                if self.linearSVMRequestID == requestID {
                    self.linearSVMExecutionState = LinearSVMExecutionState(
                        phase: .cancelled,
                        diagnostic: [self.linearSVMCancellationDiagnostic,
                                     "SVM 训练已取消，未完成的模型或评价结果未保留。"]
                            .compactMap { $0 }.joined(separator: "；")
                    )
                    self.linearSVMRequestID = nil
                }
                self.linearSVMCancellationDiagnostic = nil
            } catch {
                guard let self, self.linearSVMRequestID == requestID else { return }
                self.linearSVMExecutionState = LinearSVMExecutionState(
                    phase: .failed, diagnostic: "无法训练当前数据划分：\(error)"
                )
                self.linearSVMRequestID = nil
            }
        }
    }

    func cancelLinearSVMExecution(reason: String? = nil) {
        guard linearSVMRequestID != nil else { return }
        linearSVMCancellationDiagnostic = reason
        linearSVMTask?.cancel()
        if let reason, linearSVMRequestID != nil {
            linearSVMExecutionState = LinearSVMExecutionState(phase: .running, diagnostic: reason)
        }
    }

    private func receiveLinearSVMProgress(
        _ progress: LinearSVMTrainingProgress, requestID: UUID, sessionID: UUID
    ) {
        guard linearSVMRequestID == requestID, documentSessionID == sessionID else { return }
        linearSVMExecutionState = LinearSVMExecutionState(phase: .running, progress: progress)
    }

    func invalidateLinearSVMExecution(message: String?) {
        guard linearSVMRequestID != nil || linearSVMExecutionState.experiment != nil else { return }
        linearSVMRequestID = nil
        linearSVMTask?.cancel()
        linearSVMCancellationDiagnostic = message
        linearSVMExecutionState = LinearSVMExecutionState(phase: .cancelled, diagnostic: message)
    }

    func startSamplingExecution(
        _ request: DataSamplingExecutionRequest,
        forDocumentSession sessionID: UUID
    ) {
        guard documentSessionID == sessionID else { return }
        guard samplingTask == nil else {
            samplingExecutionState = DataSamplingExecutionState(
                kind: request.kind, phase: .failed, diagnostic: "抽样任务仍在结束，请稍后重试。"
            )
            return
        }
        let requestID = UUID()
        guard acquireComputeTask("\(samplingTaskName(request.kind))抽样", requestID: requestID) else {
            samplingExecutionState = DataSamplingExecutionState(
                kind: request.kind, phase: .failed,
                diagnostic: computeTaskBusyDiagnostic(for: "\(samplingTaskName(request.kind))抽样")
            )
            return
        }
        samplingRequestID = requestID
        samplingCancellationDiagnostic = nil
        samplingExecutionState = DataSamplingExecutionState(
            requestID: requestID, kind: request.kind, phase: .running
        )
        samplingTask = Task { [weak self] in
            await self?.executeSampling(request, requestID: requestID, sessionID: sessionID)
        }
    }

    func cancelSamplingExecution(reason: String? = nil) {
        guard let requestID = samplingRequestID else { return }
        samplingCancellationDiagnostic = reason
        samplingTask?.cancel()
        samplingExecutionState = DataSamplingExecutionState(
            requestID: requestID, kind: samplingExecutionState.kind, phase: .running,
            progress: samplingExecutionState.progress, diagnostic: reason ?? "正在安全取消抽样…"
        )
    }

    func invalidateSamplingExecution(message: String?) {
        guard let requestID = samplingRequestID else { return }
        samplingRequestID = nil
        samplingCancellationDiagnostic = message
        samplingTask?.cancel()
        samplingExecutionState = DataSamplingExecutionState(
            requestID: requestID, kind: samplingExecutionState.kind, phase: .cancelled, diagnostic: message
        )
    }

    private func executeSampling(
        _ request: DataSamplingExecutionRequest,
        requestID: UUID,
        sessionID: UUID
    ) async {
        defer {
            if samplingRequestID == requestID { samplingRequestID = nil }
            samplingTask = nil
            releaseComputeTask(requestID: requestID)
        }
        do {
            switch request {
            case let .bernoulli(study):
                let result = try await BernoulliSampler.sample(
                    study.distribution, sampleCount: study.sampleCount, seed: study.seed
                ) { [weak self] completed in
                    Task { @MainActor [weak self] in
                        self?.receiveSamplingProgress(.sampleCount(completed), requestID: requestID, sessionID: sessionID)
                    }
                }
                try Task.checkCancellation()
                let saveError = setBernoulliStudy(try study.completed(with: result))
                completeSampling(.bernoulli(result), requestID: requestID, sessionID: sessionID, saveError: saveError)

            case let .binomial(study):
                let result = try await BinomialSampler.sample(
                    study.distribution, sampleCount: study.sampleCount, seed: study.seed
                ) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.receiveSamplingProgress(.binomial(progress), requestID: requestID, sessionID: sessionID)
                    }
                }
                try Task.checkCancellation()
                let saveError = setBinomialSamplingStudy(try study.completed(with: result))
                completeSampling(.binomial(result), requestID: requestID, sessionID: sessionID, saveError: saveError)

            case let .continuousUniform(study):
                let result = try await ContinuousUniformSampler.sample(
                    study.distribution, sampleCount: study.sampleCount, seed: study.seed
                ) { [weak self] completed in
                    Task { @MainActor [weak self] in
                        self?.receiveSamplingProgress(.sampleCount(completed), requestID: requestID, sessionID: sessionID)
                    }
                }
                try Task.checkCancellation()
                let saveError = setContinuousUniformStudy(try study.completed(with: result))
                completeSampling(.continuousUniform(result), requestID: requestID, sessionID: sessionID, saveError: saveError)

            case let .normal(study):
                let result = try await NormalSampler.sample(
                    study.distribution, sampleCount: study.sampleCount, seed: study.seed
                ) { [weak self] completed in
                    Task { @MainActor [weak self] in
                        self?.receiveSamplingProgress(.sampleCount(completed), requestID: requestID, sessionID: sessionID)
                    }
                }
                try Task.checkCancellation()
                let saveError = setNormalStudy(try study.completed(with: result))
                completeSampling(.normal(result), requestID: requestID, sessionID: sessionID, saveError: saveError)

            case let .exponential(study):
                let result = try await ExponentialSampler.sample(
                    study.distribution, sampleCount: study.sampleCount, seed: study.seed
                ) { [weak self] completed in
                    Task { @MainActor [weak self] in
                        self?.receiveSamplingProgress(.sampleCount(completed), requestID: requestID, sessionID: sessionID)
                    }
                }
                try Task.checkCancellation()
                let saveError = setExponentialStudy(try study.completed(with: result))
                completeSampling(.exponential(result), requestID: requestID, sessionID: sessionID, saveError: saveError)

            case let .poisson(study):
                let result = try await PoissonSampler.sample(
                    study.distribution, sampleCount: study.sampleCount, seed: study.seed
                ) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.receiveSamplingProgress(.poisson(progress), requestID: requestID, sessionID: sessionID)
                    }
                }
                try Task.checkCancellation()
                let saveError = setPoissonSamplingStudy(try study.completed(with: result))
                completeSampling(.poisson(result), requestID: requestID, sessionID: sessionID, saveError: saveError)
            }
        } catch is CancellationError {
            guard samplingRequestID == requestID, documentSessionID == sessionID else { return }
            samplingExecutionState = DataSamplingExecutionState(
                requestID: requestID, kind: request.kind, phase: .cancelled,
                diagnostic: [samplingCancellationDiagnostic, "抽样已取消，未完成的部分结果已丢弃。"]
                    .compactMap { $0 }.joined(separator: "；")
            )
            samplingCancellationDiagnostic = nil
        } catch {
            guard samplingRequestID == requestID, documentSessionID == sessionID else { return }
            samplingExecutionState = DataSamplingExecutionState(
                requestID: requestID, kind: request.kind, phase: .failed,
                diagnostic: "抽样失败：\(error)"
            )
        }
    }

    private func receiveSamplingProgress(
        _ progress: DataSamplingExecutionProgress, requestID: UUID, sessionID: UUID
    ) {
        guard samplingRequestID == requestID, documentSessionID == sessionID,
              samplingExecutionState.phase == .running else { return }
        samplingExecutionState = DataSamplingExecutionState(
            requestID: requestID, kind: samplingExecutionState.kind, phase: .running,
            progress: progress, diagnostic: samplingExecutionState.diagnostic
        )
    }

    private func completeSampling(
        _ result: DataSamplingExecutionResult,
        requestID: UUID,
        sessionID: UUID,
        saveError: String?
    ) {
        guard samplingRequestID == requestID, documentSessionID == sessionID else { return }
        samplingExecutionState = DataSamplingExecutionState(
            requestID: requestID, kind: samplingExecutionState.kind, phase: .completed,
            result: result,
            diagnostic: saveError.map { "抽样已完成，但结果未能写入 Data 文档：\($0)" }
        )
    }

    private func samplingTaskName(_ kind: DataSamplingKind) -> String {
        switch kind {
        case .bernoulli: "Bernoulli"
        case .binomial: "Binomial"
        case .continuousUniform: "连续均匀分布"
        case .normal: "正态分布"
        case .exponential: "指数分布"
        case .poisson: "Poisson"
        }
    }

    func keepNeuralNetworkExperiment(_ record: NeuralBinaryNetworkExperimentRecord) -> String? {
        do {
            try commit(DataDocumentContent(
                table: table, bernoulliStudy: bernoulliStudy, continuousUniformStudy: continuousUniformStudy,
                normalStudy: normalStudy, exponentialStudy: exponentialStudy, binomialStudy: binomialStudy,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: binomialSamplingStudy, linearRegressionConfiguration: linearRegressionConfiguration,
                transformPipeline: transformPipeline, linearSVMModel: linearSVMModel,
                linearSVMExperiment: linearSVMExperiment, neuralNetworkExperiment: record,
                neuralNetworkFloat32Experiment: neuralNetworkFloat32Experiment
            ))
            diagnostic = nil
            return nil
        } catch { return "无法保存 Float64 神经网络实验：\(error)" }
    }

    func keepNeuralNetworkFloat32Experiment(_ record: NeuralBinaryNetworkFloat32ExperimentRecord) -> String? {
        do {
            try commit(DataDocumentContent(
                table: table, bernoulliStudy: bernoulliStudy, continuousUniformStudy: continuousUniformStudy,
                normalStudy: normalStudy, exponentialStudy: exponentialStudy, binomialStudy: binomialStudy,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: binomialSamplingStudy, linearRegressionConfiguration: linearRegressionConfiguration,
                transformPipeline: transformPipeline, linearSVMModel: linearSVMModel,
                linearSVMExperiment: linearSVMExperiment, neuralNetworkExperiment: neuralNetworkExperiment,
                neuralNetworkFloat32Experiment: record
            ))
            diagnostic = nil
            return nil
        } catch { return "无法保存 Float32 神经网络实验：\(error)" }
    }

    func startNeuralNetworkTraining(
        split: NeuralBinaryNetworkSplit,
        configuration: NeuralBinaryNetworkConfiguration,
        profile requestedProfile: NeuralBinaryNetworkTrainingProfile? = nil,
        forDocumentSession sessionID: UUID
    ) {
        guard sessionID == documentSessionID,
              neuralNetworkTrainingTask == nil,
              neuralNetworkCheckpointRemovalTask == nil else { return }
        let requestID = UUID()
        neuralNetworkTrainingRequestID = requestID
        neuralNetworkPauseRequested = false
        neuralNetworkPauseReason = nil
        neuralNetworkPauseWasUserInitiated = false
        neuralNetworkCheckpointPauseOrigin = .unknown
        neuralNetworkCheckpointPublicationFailed = false
        lastNeuralNetworkCheckpointSave = .now
        lastNeuralNetworkProgressViewUpdate = .now
        lastNeuralNetworkResourceViewUpdate = .now
        let memory: NeuralBinaryNetworkMemoryEstimate
        do {
            memory = try NeuralBinaryNetworkMemoryEstimate.estimate(
                featureCount: split.trainingData.featureNames.count,
                rowCount: split.trainingData.rowIDs.count,
                hiddenUnitCount: configuration.hiddenUnitCount,
                batchSize: min(configuration.batchSize, split.trainingData.rowIDs.count)
            )
        } catch {
            neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(phase: .failed, diagnostic: "无法估算训练工作区：\(error)")
            return
        }
        guard acquireComputeTask("神经网络训练", requestID: requestID) else {
            neuralNetworkTrainingRequestID = nil
            neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
                phase: .failed, diagnostic: computeTaskBusyDiagnostic(for: "神经网络训练")
            )
            return
        }
        if let savedCheckpoint = neuralNetworkTrainingCheckpoint,
           savedCheckpoint.trainingData != split.trainingData || savedCheckpoint.configuration != configuration {
            releaseComputeTask(requestID: requestID)
            neuralNetworkTrainingRequestID = nil
            neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
                phase: .failed,
                diagnostic: "当前数据或训练配置与已保存检查点不一致；为保留原训练进度，未覆盖检查点，也未启动新运行。",
                resumeConfiguration: savedCheckpoint.configuration,
                resumeFeatureColumnIDs: savedCheckpoint.trainingData.featureColumnIDs,
                resumeTargetColumnID: savedCheckpoint.trainingData.targetColumnID,
                resumeNegativeLabel: savedCheckpoint.trainingData.negativeLabel,
                resumePositiveLabel: savedCheckpoint.trainingData.positiveLabel
            )
            return
        }
        let savedCheckpoint = neuralNetworkTrainingCheckpoint
        let savedProfile: NeuralBinaryNetworkTrainingProfile? = savedCheckpoint.map { record in
            if case .gpuFloat32 = record { return .singlePrecisionGPUFloat32 }
            return .highPrecisionCPUFloat64
        }
        if let savedProfile, let requestedProfile, savedProfile != requestedProfile {
            releaseComputeTask(requestID: requestID)
            neuralNetworkTrainingRequestID = nil
            neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
                phase: .failed, diagnostic: "已保存的训练检查点精度与所选训练模式不同；为保护原训练进度，未自动转换或降级。",
                resumeConfiguration: configuration,
                resumeFeatureColumnIDs: split.trainingData.featureColumnIDs,
                resumeTargetColumnID: split.trainingData.targetColumnID,
                resumeNegativeLabel: split.trainingData.negativeLabel,
                resumePositiveLabel: split.trainingData.positiveLabel
            )
            return
        }
        let profile = requestedProfile ?? savedProfile ?? .highPrecisionCPUFloat64
        let cpuCheckpoint: NeuralBinaryNetworkTrainingCheckpoint?
        let gpuCheckpoint: NeuralBinaryNetworkFloat32Checkpoint?
        switch (profile, savedCheckpoint) {
        case (.highPrecisionCPUFloat64, .cpuFloat64(let value)): cpuCheckpoint = value; gpuCheckpoint = nil
        case (.singlePrecisionGPUFloat32, .gpuFloat32(let value)): cpuCheckpoint = nil; gpuCheckpoint = value
        default: cpuCheckpoint = nil; gpuCheckpoint = nil
        }
        let metalDevice: (any MTLDevice)?
        if profile == .singlePrecisionGPUFloat32 {
            guard let selectedDevice = MTLCreateSystemDefaultDevice(),
                  gpuCheckpoint == nil || String(selectedDevice.registryID) == gpuCheckpoint?.execution.deviceIdentifier else {
                releaseComputeTask(requestID: requestID)
                neuralNetworkTrainingRequestID = nil
                neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
                    phase: .failed,
                    diagnostic: "当前无法使用检查点所绑定的 GPU；训练精度不会自动切换。",
                    resumeConfiguration: configuration,
                    resumeFeatureColumnIDs: split.trainingData.featureColumnIDs,
                    resumeTargetColumnID: split.trainingData.targetColumnID,
                    resumeNegativeLabel: split.trainingData.negativeLabel,
                    resumePositiveLabel: split.trainingData.positiveLabel
                )
                return
            }
            metalDevice = selectedDevice
        } else { metalDevice = nil }
        neuralNetworkTrainingCheckpoint = savedCheckpoint
        neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
            phase: .running,
            progress: savedCheckpoint.map { NeuralBinaryNetworkProgress(completedEpochs: $0.completedEpochs, epochCount: configuration.epochCount, meanTrainingLoss: $0.finalTrainingLoss) },
            lossTrace: [], executionProfile: profile, memoryEstimate: memory,
            resumeConfiguration: configuration,
            resumeFeatureColumnIDs: split.trainingData.featureColumnIDs,
            resumeTargetColumnID: split.trainingData.targetColumnID,
            resumeNegativeLabel: split.trainingData.negativeLabel,
            resumePositiveLabel: split.trainingData.positiveLabel
        )
        let retiringTask = neuralNetworkRetiringTask
        neuralNetworkRetiringTask = nil
        neuralNetworkTrainingTask = Task { [weak self] in
            await retiringTask?.value
            guard let self else { return }
            guard self.neuralNetworkTrainingRequestID == requestID, !Task.isCancelled else {
                // Cancellation can arrive while waiting for a prior worker to retire.
                // This path runs before the main do/catch below, so it must perform
                // the same ownership cleanup instead of leaving a phantom running task.
                self.releaseComputeTask(requestID: requestID)
                if self.neuralNetworkTrainingRequestID == requestID {
                    await self.finishNeuralNetworkTrainingCancellation()
                    self.neuralNetworkWorkerCancellation = nil
                    self.neuralNetworkTrainingTask = nil
                    self.neuralNetworkTrainingRequestID = nil
                }
                return
            }
            do {
                let progressHandler: @Sendable (NeuralBinaryNetworkProgress) async -> Void = { [weak self] progress in
                    await self?.receiveNeuralNetworkProgress(progress, memory: memory, configuration: configuration, split: split, requestID: requestID)
                }
                let outcome: NeuralBinaryNetworkTrainingCheckpointRecord?
                if profile == .highPrecisionCPUFloat64 {
                    let worker = Task.detached(priority: .utility) {
                        try await NeuralBinaryNetworkTrainer.run(
                            split.trainingData, configuration: configuration, restoringFrom: cpuCheckpoint,
                            onProgress: progressHandler,
                            onCheckpoint: { [weak store = self] checkpoint in
                                await store?.receiveNeuralNetworkCheckpoint(.cpuFloat64(checkpoint), memory: memory, configuration: configuration, split: split, requestID: requestID)
                                    ?? .continueTraining
                            }
                        )
                    }
                    self.neuralNetworkWorkerCancellation = { worker.cancel() }
                    let cpuOutcome = try await worker.value
                    self.neuralNetworkWorkerCancellation = nil
                    switch cpuOutcome {
                    case let .paused(checkpoint): outcome = .cpuFloat64(checkpoint)
                    case let .completed(model):
                        try Task.checkCancellation()
                        guard self.neuralNetworkTrainingRequestID == requestID else { return }
                        let report = try NeuralBinaryNetworkEvaluator.evaluate(model, on: split.testData)
                        let record = try NeuralBinaryNetworkExperimentRecord(split: split, configuration: configuration, model: model, report: report)
                        self.neuralNetworkTrainingCheckpoint = nil
                        self.scheduleNeuralNetworkCheckpointOverlayPersistence()
                        self.neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
                            phase: .completed, progress: self.neuralNetworkTrainingState.progress,
                            lossTrace: self.neuralNetworkTrainingState.lossTrace, result: record,
                            executionProfile: profile,
                            memoryEstimate: memory, resumeConfiguration: configuration,
                            resumeFeatureColumnIDs: split.trainingData.featureColumnIDs,
                            resumeTargetColumnID: split.trainingData.targetColumnID,
                            resumeNegativeLabel: split.trainingData.negativeLabel,
                            resumePositiveLabel: split.trainingData.positiveLabel
                        )
                        outcome = nil
                    }
                } else if let metalDevice {
                    let worker = Task.detached(priority: .utility) {
                        try await NeuralBinaryNetworkMPSGraphTrainer.run(
                            split.trainingData, configuration: configuration, on: metalDevice,
                            restoringFrom: gpuCheckpoint, onProgress: progressHandler,
                            onCheckpoint: { [weak store = self] checkpoint in
                                await store?.receiveNeuralNetworkCheckpoint(.gpuFloat32(checkpoint), memory: memory, configuration: configuration, split: split, requestID: requestID)
                                    ?? .continueTraining
                            },
                            onGPUResourceObservation: { [weak store = self] observation in
                                await store?.receiveNeuralNetworkGPUResourceObservation(
                                    observation, memory: memory, configuration: configuration,
                                    split: split, requestID: requestID
                                )
                            }
                        )
                    }
                    self.neuralNetworkWorkerCancellation = { worker.cancel() }
                    let gpuOutcome = try await worker.value
                    self.neuralNetworkWorkerCancellation = nil
                    switch gpuOutcome {
                    case let .paused(checkpoint): outcome = .gpuFloat32(checkpoint)
                    case let .completed(model):
                        try Task.checkCancellation()
                        guard self.neuralNetworkTrainingRequestID == requestID else { return }
                        let report = try NeuralBinaryNetworkEvaluator.evaluate(model, on: split.testData)
                        let record = try NeuralBinaryNetworkFloat32ExperimentRecord(split: split, configuration: configuration, model: model, report: report)
                        self.neuralNetworkTrainingCheckpoint = nil
                        self.scheduleNeuralNetworkCheckpointOverlayPersistence()
                        self.neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
                            phase: .completed, progress: self.neuralNetworkTrainingState.progress,
                            lossTrace: self.neuralNetworkTrainingState.lossTrace, float32Result: record,
                            executionProfile: profile,
                            gpuResourceObservation: self.neuralNetworkTrainingState.gpuResourceObservation,
                            memoryEstimate: memory, resumeConfiguration: configuration,
                            resumeFeatureColumnIDs: split.trainingData.featureColumnIDs,
                            resumeTargetColumnID: split.trainingData.targetColumnID,
                            resumeNegativeLabel: split.trainingData.negativeLabel,
                            resumePositiveLabel: split.trainingData.positiveLabel
                        )
                        outcome = nil
                    }
                } else {
                    throw NeuralBinaryNetworkError.gpuDeviceUnavailable
                }
                try Task.checkCancellation()
                guard self.neuralNetworkTrainingRequestID == requestID else { return }
                if let outcome {
                    self.neuralNetworkTrainingCheckpoint = outcome
                    let pauseDiagnostic = self.neuralNetworkTrainingState.diagnostic
                    let checkpointIsDurable = self.lastDurableNeuralNetworkTrainingCheckpoint == outcome
                    let checkpointPublicationFailed = self.neuralNetworkCheckpointPublicationFailed
                    self.neuralNetworkTrainingState = self.trainingViewState(
                        phase: checkpointIsDurable || !checkpointPublicationFailed ? .paused : .failed,
                        memory: memory, configuration: configuration, split: split,
                        progress: self.neuralNetworkTrainingState.progress,
                        lossTrace: self.neuralNetworkTrainingState.lossTrace,
                        canDiscardUnpublishedCheckpoint: !checkpointIsDurable && checkpointPublicationFailed,
                        diagnostic: pauseDiagnostic ?? (checkpointIsDurable
                            ? "训练已在完整批次后暂停；检查点保留，可继续训练。"
                            : "训练已暂停，但新检查点尚未写入 Data 文档；请保存成功后再继续。")
                    )
                }
            } catch is CancellationError {
                self.neuralNetworkWorkerCancellation = nil
                guard self.neuralNetworkTrainingRequestID == requestID else {
                    self.releaseComputeTask(requestID: requestID)
                    return
                }
                await self.finishNeuralNetworkTrainingCancellation()
            } catch {
                self.neuralNetworkWorkerCancellation = nil
                guard self.neuralNetworkTrainingRequestID == requestID else {
                    self.releaseComputeTask(requestID: requestID)
                    return
                }
                let failureDiagnostic: String
                if case let NeuralBinaryNetworkError.float32FeatureOutOfRange(columnID) = error,
                   let index = split.trainingData.featureColumnIDs.firstIndex(of: columnID) {
                    failureDiagnostic = "单精度 GPU（Float32）无法表示数值列“\(split.trainingData.featureNames[index])”中的输入值；训练已停止，训练配置和已保存检查点均未改变。"
                } else {
                    failureDiagnostic = "训练未能完成：\(error)"
                }
                self.neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
                    phase: .failed, executionProfile: profile, diagnostic: failureDiagnostic,
                    resumeConfiguration: configuration,
                    resumeFeatureColumnIDs: split.trainingData.featureColumnIDs,
                    resumeTargetColumnID: split.trainingData.targetColumnID,
                    resumeNegativeLabel: split.trainingData.negativeLabel,
                    resumePositiveLabel: split.trainingData.positiveLabel
                )
            }
            guard self.neuralNetworkTrainingRequestID == requestID else {
                self.releaseComputeTask(requestID: requestID)
                return
            }
            self.releaseComputeTask(requestID: requestID)
            self.neuralNetworkWorkerCancellation = nil
            self.neuralNetworkTrainingTask = nil
            self.neuralNetworkTrainingRequestID = nil
        }
        requestPauseForPreviouslyObservedMemoryPressure()
    }

    func pauseNeuralNetworkTraining() {
        requestNeuralNetworkPause()
    }

    var isNeuralNetworkTrainingRunning: Bool { neuralNetworkTrainingTask != nil }
    var neuralNetworkTrainingWasUserPaused: Bool { neuralNetworkPauseWasUserInitiated }

    var isGPUFloat32TrainingRunning: Bool {
        guard neuralNetworkTrainingTask != nil else { return false }
        return neuralNetworkTrainingState.executionProfile == .singlePrecisionGPUFloat32
    }

    var canAutomaticallyResumeNeuralNetworkTraining: Bool {
        guard neuralNetworkCheckpointPauseOrigin == .hostYield,
              neuralNetworkCheckpointRemovalTask == nil,
              !neuralNetworkPauseWasUserInitiated,
              neuralNetworkTrainingState.canResume,
              let checkpoint = neuralNetworkTrainingCheckpoint else { return false }
        return checkpoint == lastDurableNeuralNetworkTrainingCheckpoint
    }

    func pauseNeuralNetworkTrainingForResourceDemand(reason: String) async -> Bool {
        guard let task = neuralNetworkTrainingTask else { return false }
        requestNeuralNetworkPause(reason: reason)
        await task.value
        return neuralNetworkTrainingState.phase == .paused || neuralNetworkTrainingState.phase == .failed
    }

    @discardableResult
    func resumeNeuralNetworkTrainingForResourceAvailability() -> Bool {
        guard neuralNetworkCheckpointRemovalTask == nil,
              canAutomaticallyResumeNeuralNetworkTraining,
              let checkpoint = neuralNetworkTrainingCheckpoint,
              let split = splitForCheckpoint(checkpoint),
              let configuration = neuralNetworkTrainingState.resumeConfiguration else { return false }
        let profile = neuralNetworkTrainingState.executionProfile
        startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: profile,
            forDocumentSession: documentSessionID
        )
        return neuralNetworkTrainingState.phase == .running
    }

    func cancelNeuralNetworkTraining() {
        if let task = neuralNetworkTrainingTask {
            task.cancel()
            neuralNetworkWorkerCancellation?()
            return
        }
        guard neuralNetworkCheckpointRemovalTask == nil,
              (neuralNetworkTrainingState.canResume || neuralNetworkTrainingState.canDiscardUnpublishedCheckpoint),
              neuralNetworkTrainingCheckpoint != nil else { return }

        let state = neuralNetworkTrainingState
        neuralNetworkCheckpointPauseOrigin = .unknown
        neuralNetworkPauseWasUserInitiated = true
        neuralNetworkTrainingCheckpoint = nil
        neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
            phase: .paused,
            progress: state.progress,
            lossTrace: state.lossTrace,
            result: state.result,
            float32Result: state.float32Result,
            executionProfile: state.executionProfile,
            gpuResourceObservation: state.gpuResourceObservation,
            memoryEstimate: state.memoryEstimate,
            diagnostic: "正在取消训练并清除恢复检查点…",
            isCancelling: true
        )
        neuralNetworkCheckpointRemovalTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await finishNeuralNetworkTrainingCancellation()
            neuralNetworkCheckpointRemovalTask = nil
        }
    }

    private func finishNeuralNetworkTrainingCancellation() async {
        neuralNetworkTrainingCheckpoint = nil
        neuralNetworkCheckpointPauseOrigin = .unknown
        neuralNetworkPauseWasUserInitiated = false
        guard currentURL != nil else {
            neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
                phase: .idle, diagnostic: "训练已安全取消；未完成批次和部分模型均未保留。"
            )
            return
        }
        let didClearDurableCheckpoint = await persistNeuralNetworkCheckpointOverlay(respectCancellation: false)
        if didClearDurableCheckpoint {
            neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
                phase: .idle, diagnostic: "训练已安全取消，文档中的恢复检查点已清除；未完成批次和部分模型均未保留。"
            )
        } else {
            neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
                phase: .failed,
                diagnostic: "训练已停止，但无法清除文档中的旧检查点。请先修复文档写入权限并成功保存，再关闭或重开文档；否则旧检查点仍可能在下次打开时恢复。\(neuralNetworkCheckpointPersistenceDiagnostic ?? "")"
            )
        }
    }

    func invalidateNeuralNetworkTrainingForInputChange() {
        invalidateNeuralNetworkTraining(clearCheckpoint: true)
    }

    private func receiveNeuralNetworkProgress(
        _ progress: NeuralBinaryNetworkProgress, memory: NeuralBinaryNetworkMemoryEstimate,
        configuration: NeuralBinaryNetworkConfiguration, split: NeuralBinaryNetworkSplit, requestID: UUID
    ) {
        guard neuralNetworkTrainingRequestID == requestID else { return }
        let now = ContinuousClock.now
        let isFinalProgress = progress.completedEpochs == progress.epochCount
        guard isFinalProgress || now - lastNeuralNetworkProgressViewUpdate >= neuralNetworkViewUpdateInterval else { return }
        lastNeuralNetworkProgressViewUpdate = now
        var trace = neuralNetworkTrainingState.lossTrace
        let stride = max(1, configuration.epochCount / 256 + (configuration.epochCount % 256 == 0 ? 0 : 1))
        if progress.completedEpochs % stride == 0 || progress.completedEpochs == progress.epochCount { trace.append(progress) }
        neuralNetworkTrainingState = trainingViewState(
            phase: .running, memory: memory, configuration: configuration, split: split,
            progress: progress, lossTrace: trace, diagnostic: neuralNetworkPauseReason
        )
    }

    private func receiveNeuralNetworkGPUResourceObservation(
        _ observation: NeuralBinaryNetworkGPUResourceObservation,
        memory: NeuralBinaryNetworkMemoryEstimate,
        configuration: NeuralBinaryNetworkConfiguration,
        split: NeuralBinaryNetworkSplit,
        requestID: UUID
    ) {
        guard neuralNetworkTrainingRequestID == requestID else { return }
        let now = ContinuousClock.now
        guard observation.shouldRequestSafePause
                || now - lastNeuralNetworkResourceViewUpdate >= neuralNetworkViewUpdateInterval else { return }
        lastNeuralNetworkResourceViewUpdate = now
        handleNeuralNetworkGPUResourceObservation(observation, memory: memory, configuration: configuration, split: split)
    }

    func handleNeuralNetworkGPUResourceObservation(
        _ observation: NeuralBinaryNetworkGPUResourceObservation,
        memory: NeuralBinaryNetworkMemoryEstimate,
        configuration: NeuralBinaryNetworkConfiguration,
        split: NeuralBinaryNetworkSplit
    ) {
        guard neuralNetworkTrainingTask != nil,
              neuralNetworkTrainingState.executionProfile == .singlePrecisionGPUFloat32 else { return }
        let state = neuralNetworkTrainingState
        let status = observation.shouldRequestSafePause
            ? "GPU 当前 Metal 分配量已达到设备建议工作集值；将在完整批次后安全暂停。"
            : state.diagnostic
        neuralNetworkTrainingState = trainingViewState(
            phase: state.phase, memory: memory, configuration: configuration, split: split,
            progress: state.progress, lossTrace: state.lossTrace,
            gpuResourceObservation: observation, diagnostic: status
        )
        guard observation.shouldRequestSafePause else { return }
        requestNeuralNetworkPause(reason: "GPU Metal 分配量已达到设备建议工作集值；训练已在批次边界请求安全暂停。")
    }

    private func receiveNeuralNetworkCheckpoint(
        _ checkpoint: NeuralBinaryNetworkTrainingCheckpointRecord, memory: NeuralBinaryNetworkMemoryEstimate,
        configuration: NeuralBinaryNetworkConfiguration, split: NeuralBinaryNetworkSplit, requestID: UUID
    ) async -> NeuralBinaryNetworkTrainingDirective {
        guard neuralNetworkTrainingRequestID == requestID else { return .pause }
        neuralNetworkTrainingCheckpoint = checkpoint
        let now = ContinuousClock.now
        let shouldPersist = neuralNetworkPauseRequested || now - lastNeuralNetworkCheckpointSave >= neuralNetworkCheckpointSaveInterval
        var didPersist = false
        if shouldPersist, !Task.isCancelled {
            lastNeuralNetworkCheckpointSave = now
            didPersist = await persistNeuralNetworkCheckpointOverlay()
            if !didPersist, !neuralNetworkPauseRequested {
                neuralNetworkTrainingState = trainingViewState(
                    phase: .running, memory: memory,
                    configuration: configuration, split: split,
                    progress: neuralNetworkTrainingState.progress,
                    lossTrace: neuralNetworkTrainingState.lossTrace,
                    diagnostic: neuralNetworkCheckpointPersistenceDiagnostic
                )
            }
        }
        guard neuralNetworkPauseRequested else { return .continueTraining }
        neuralNetworkPauseRequested = false
        // Running progress is throttled for UI responsiveness, but the paused state must
        // describe the exact checkpoint that was retained and (when possible) persisted.
        let checkpointProgress = NeuralBinaryNetworkProgress(
            completedEpochs: checkpoint.completedEpochs,
            epochCount: configuration.epochCount,
            meanTrainingLoss: checkpoint.finalTrainingLoss
        )
        let status: String
        if let reason = neuralNetworkPauseReason {
            status = didPersist
                ? "\(reason)训练已安全暂停，检查点已写入当前 Data 文档，可继续训练。"
                : "\(reason)训练已安全暂停，检查点暂时只在内存中。\(neuralNetworkCheckpointPersistenceDiagnostic ?? "请先保存 Data 文档以启用自动恢复。")"
        } else {
            status = didPersist
                ? "检查点已写入当前 Data 文档；重开后可继续训练。"
                : "训练已暂停；检查点暂时只在内存中。\(neuralNetworkCheckpointPersistenceDiagnostic ?? "请先保存 Data 文档以启用自动恢复。")"
        }
        neuralNetworkPauseReason = nil
        neuralNetworkTrainingState = trainingViewState(
            phase: .running, memory: memory,
            configuration: configuration, split: split,
            progress: checkpointProgress,
            lossTrace: neuralNetworkTrainingState.lossTrace,
            diagnostic: status
        )
        return .pause
    }

    private func splitForCheckpoint(_ checkpoint: NeuralBinaryNetworkTrainingCheckpointRecord) -> NeuralBinaryNetworkSplit? {
        guard checkpoint.trainingData.matchesArchivedSource() else { return nil }
        guard let split = try? NeuralBinaryNetworkSplit.make(
            table: analysisTable,
            featureColumnIDs: checkpoint.trainingData.featureColumnIDs,
            targetColumnID: checkpoint.trainingData.targetColumnID,
            negativeLabel: checkpoint.trainingData.negativeLabel,
            positiveLabel: checkpoint.trainingData.positiveLabel,
            testFraction: checkpoint.configuration.testFraction,
            seed: checkpoint.configuration.seed
        ), split.trainingData == checkpoint.trainingData else { return nil }
        return split
    }

    private func persistNeuralNetworkCheckpointOverlay(respectCancellation: Bool = true) async -> Bool {
        guard let currentURL else {
            neuralNetworkCheckpointPersistenceDiagnostic = "当前 Data 文档尚未保存到文件。"
            neuralNetworkCheckpointPublicationFailed = false
            return false
        }
        guard !requiresDirectoryAuthorization else {
            neuralNetworkCheckpointPersistenceDiagnostic = "请先通过保存面板重新授权文档文件夹。"
            neuralNetworkCheckpointPublicationFailed = true
            return false
        }
        do {
            while isSaving {
                if respectCancellation { try Task.checkCancellation() }
                try await Task.sleep(for: .milliseconds(50))
            }
            if respectCancellation { try Task.checkCancellation() }
            try await save(to: currentURL, directoryURL: currentDirectoryURL)
            neuralNetworkCheckpointPersistenceDiagnostic = nil
            neuralNetworkCheckpointPublicationFailed = false
            return true
        } catch {
            neuralNetworkCheckpointPersistenceDiagnostic = "无法持久化训练检查点；最近的完整磁盘检查点仍保留：\(error)"
            neuralNetworkCheckpointPublicationFailed = true
            return false
        }
    }

    private func scheduleNeuralNetworkCheckpointOverlayPersistence() {
        Task { @MainActor [weak self] in
            _ = await self?.persistNeuralNetworkCheckpointOverlay()
        }
    }

    private func restoreNeuralNetworkTrainingCheckpointIfValid() {
        neuralNetworkPauseWasUserInitiated = neuralNetworkCheckpointPauseOrigin != .hostYield
        guard let checkpoint = neuralNetworkTrainingCheckpoint else {
            neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState()
            return
        }
        guard let split = splitForCheckpoint(checkpoint),
              let memory = try? NeuralBinaryNetworkMemoryEstimate.estimate(
                  featureCount: split.trainingData.featureNames.count,
                  rowCount: split.trainingData.rowIDs.count,
                  hiddenUnitCount: checkpoint.configuration.hiddenUnitCount,
                  batchSize: min(checkpoint.configuration.batchSize, split.trainingData.rowIDs.count)
              ) else {
            neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
                phase: .failed, diagnostic: "保存的训练检查点与当前分析数据不匹配；为保留训练进度，未清除检查点且不会恢复训练。"
            )
            return
        }
        if case let .gpuFloat32(gpuCheckpoint) = checkpoint {
            guard let device = MTLCreateSystemDefaultDevice(),
                  String(device.registryID) == gpuCheckpoint.execution.deviceIdentifier else {
                neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState(
                    phase: .failed, memoryEstimate: memory,
                    diagnostic: "已恢复 Float32 GPU 检查点，但绑定的 GPU 当前不可用；检查点仍保留，不会自动切换到 CPU。",
                    resumeConfiguration: checkpoint.configuration,
                    resumeFeatureColumnIDs: split.trainingData.featureColumnIDs,
                    resumeTargetColumnID: split.trainingData.targetColumnID,
                    resumeNegativeLabel: split.trainingData.negativeLabel,
                    resumePositiveLabel: split.trainingData.positiveLabel
                )
                return
            }
        }
        let progress = NeuralBinaryNetworkProgress(
            completedEpochs: checkpoint.completedEpochs,
            epochCount: checkpoint.configuration.epochCount,
            meanTrainingLoss: checkpoint.finalTrainingLoss
        )
        neuralNetworkTrainingState = trainingViewState(
            phase: .paused, memory: memory, configuration: checkpoint.configuration,
            split: split, progress: progress,
            lossTrace: checkpoint.completedEpochs > 0 ? [progress] : [],
            profile: {
                if case .gpuFloat32 = checkpoint { return .singlePrecisionGPUFloat32 }
                return .highPrecisionCPUFloat64
            }(),
            diagnostic: "已从 Data 文档恢复训练检查点；可继续训练。"
        )
    }

    private func trainingViewState(
        phase: NeuralBinaryNetworkTrainingViewState.Phase,
        memory: NeuralBinaryNetworkMemoryEstimate,
        configuration: NeuralBinaryNetworkConfiguration,
        split: NeuralBinaryNetworkSplit,
        progress: NeuralBinaryNetworkProgress?,
        lossTrace: [NeuralBinaryNetworkProgress],
        profile: NeuralBinaryNetworkTrainingProfile? = nil,
        gpuResourceObservation: NeuralBinaryNetworkGPUResourceObservation? = nil,
        canDiscardUnpublishedCheckpoint: Bool = false,
        diagnostic: String? = nil
    ) -> NeuralBinaryNetworkTrainingViewState {
        NeuralBinaryNetworkTrainingViewState(
            phase: phase, progress: progress, lossTrace: lossTrace,
            executionProfile: profile ?? neuralNetworkTrainingState.executionProfile ?? .highPrecisionCPUFloat64,
            gpuResourceObservation: gpuResourceObservation ?? neuralNetworkTrainingState.gpuResourceObservation,
            memoryEstimate: memory, diagnostic: diagnostic,
            canDiscardUnpublishedCheckpoint: canDiscardUnpublishedCheckpoint,
            resumeConfiguration: configuration,
            resumeFeatureColumnIDs: split.trainingData.featureColumnIDs,
            resumeTargetColumnID: split.trainingData.targetColumnID,
            resumeNegativeLabel: split.trainingData.negativeLabel,
            resumePositiveLabel: split.trainingData.positiveLabel
        )
    }

    private func invalidateNeuralNetworkTraining(clearCheckpoint: Bool) {
        neuralNetworkTrainingRequestID = nil
        neuralNetworkPauseRequested = false
        neuralNetworkPauseReason = nil
        if let task = neuralNetworkTrainingTask {
            task.cancel()
            neuralNetworkWorkerCancellation?()
            neuralNetworkRetiringTask = task
        }
        neuralNetworkTrainingTask = nil
        if clearCheckpoint {
            neuralNetworkTrainingCheckpoint = nil
            neuralNetworkCheckpointPauseOrigin = .unknown
            neuralNetworkCheckpointPublicationFailed = false
        }
        neuralNetworkTrainingState = NeuralBinaryNetworkTrainingViewState()
    }

    func setProjectedAttentionStudy(_ study: ProjectedAttentionStudy) -> String? {
        do {
            try commit(DataDocumentContent(
                table: table, bernoulliStudy: bernoulliStudy, continuousUniformStudy: continuousUniformStudy,
                normalStudy: normalStudy, exponentialStudy: exponentialStudy, binomialStudy: binomialStudy,
                poissonStudy: poissonStudy, binomialSamplingStudy: binomialSamplingStudy,
                linearRegressionConfiguration: linearRegressionConfiguration, transformPipeline: transformPipeline,
                linearSVMModel: linearSVMModel, linearSVMExperiment: linearSVMExperiment,
                neuralNetworkExperiment: neuralNetworkExperiment,
                neuralNetworkFloat32Experiment: neuralNetworkFloat32Experiment,
                projectedAttentionStudy: study
            ))
            return nil
        } catch let error as DataDocumentStoreError {
            return "无法保存 Attention 配置：\(error.localizedDescription)"
        } catch {
            return "Attention 配置未能保存，当前文档仍保留上次有效配置。"
        }
    }

    func setProjectedAttentionStudy(
        _ study: ProjectedAttentionStudy,
        forDocumentSession sessionID: UUID
    ) -> String? {
        guard documentSessionID == sessionID else {
            return "The Data document changed before this Attention configuration could be saved."
        }
        return setProjectedAttentionStudy(study)
    }

    func setCrossAttentionStudy(_ study: CrossAttentionStudy) -> String? {
        do {
            try commit(DataDocumentContent(
                table: table, bernoulliStudy: bernoulliStudy, continuousUniformStudy: continuousUniformStudy,
                normalStudy: normalStudy, exponentialStudy: exponentialStudy, binomialStudy: binomialStudy,
                poissonStudy: poissonStudy, binomialSamplingStudy: binomialSamplingStudy,
                linearRegressionConfiguration: linearRegressionConfiguration, transformPipeline: transformPipeline,
                linearSVMModel: linearSVMModel, linearSVMExperiment: linearSVMExperiment,
                neuralNetworkExperiment: neuralNetworkExperiment,
                neuralNetworkFloat32Experiment: neuralNetworkFloat32Experiment,
                projectedAttentionStudy: projectedAttentionStudy,
                crossAttentionStudy: study
            ))
            return nil
        } catch { return "无法保存交叉注意力配置：\(error)" }
    }

    func setCrossAttentionStudy(_ study: CrossAttentionStudy, forDocumentSession sessionID: UUID) -> String? {
        guard documentSessionID == sessionID else { return "Data 文档已切换，未保存该交叉注意力配置。" }
        return setCrossAttentionStudy(study)
    }

    func setTransformerEncoderDecoderStudy(
        _ study: TransformerEncoderDecoderStudy, forDocumentSession sessionID: UUID
    ) -> String? {
        guard documentSessionID == sessionID else { return "Data 文档已切换，未保存该编码器—解码器配置。" }
        do {
            try commit(DataDocumentContent(
                table: table, bernoulliStudy: bernoulliStudy, continuousUniformStudy: continuousUniformStudy,
                normalStudy: normalStudy, exponentialStudy: exponentialStudy, binomialStudy: binomialStudy,
                poissonStudy: poissonStudy, binomialSamplingStudy: binomialSamplingStudy,
                linearRegressionConfiguration: linearRegressionConfiguration, transformPipeline: transformPipeline,
                projectedAttentionStudy: projectedAttentionStudy, crossAttentionStudy: crossAttentionStudy,
                transformerEncoderDecoderStudy: study
            ))
            return nil
        } catch {
            return "无法保存编码器—解码器配置：\(error.localizedDescription)"
        }
    }

    func evaluateTransformerEncoderStack(forDocumentSession sessionID: UUID) {
        guard documentSessionID == sessionID else { return }
        guard let study = projectedAttentionStudy, study.encoderStackConfiguration != nil else {
            transformerEncoderStackDiagnostic = "请先配置至少一个有效的编码器层。"
            return
        }

        let requestID = UUID()
        guard acquireComputeTask("Transformer 编码器栈", requestID: requestID) else {
            transformerEncoderStackDiagnostic = computeTaskBusyDiagnostic(for: "Transformer 编码器栈")
            return
        }
        invalidateTransformerEncoderStackEvaluation()
        transformerEncoderStackRequestID = requestID
        isEvaluatingTransformerEncoderStack = true
        let worker = Task.detached(priority: .userInitiated) {
            try TransformerEncoderStack.evaluate(study: study)
        }
        transformerEncoderStackTask = worker

        Task { [weak self] in
            defer { self?.releaseComputeTask(requestID: requestID) }
            do {
                let result = try await worker.value
                guard let self,
                      self.transformerEncoderStackRequestID == requestID,
                      self.documentSessionID == sessionID,
                      self.projectedAttentionStudy == study else { return }
                self.transformerEncoderStackResult = result
                self.isEvaluatingTransformerEncoderStack = false
                self.transformerEncoderStackDiagnostic = nil
                self.transformerEncoderStackTask = nil
            } catch {
                guard let self, self.transformerEncoderStackRequestID == requestID else { return }
                self.isEvaluatingTransformerEncoderStack = false
                self.transformerEncoderStackTask = nil
                if error is CancellationError || (error as? TransformerEncoderStackError) == .cancelled {
                    self.transformerEncoderStackDiagnostic = nil
                } else {
                    self.transformerEncoderStackDiagnostic = "编码器栈计算失败：\(error)"
                }
            }
        }
    }

    func evaluateTransformerEncoderDecoder(forDocumentSession sessionID: UUID) {
        guard documentSessionID == sessionID else { return }
        cancelPendingRestoredStudyRecomputationsForUserAction()
        guard let study = transformerEncoderDecoderStudy else {
            transformerEncoderDecoderDiagnostic = "请先配置有效的编码器与解码器参数。"
            return
        }
        let requestID = UUID()
        guard acquireComputeTask("Transformer 编码器—解码器", requestID: requestID) else {
            transformerEncoderDecoderDiagnostic = computeTaskBusyDiagnostic(for: "编码器—解码器计算")
            return
        }
        invalidateTransformerEncoderDecoderEvaluation()
        transformerEncoderDecoderRequestID = requestID
        isEvaluatingTransformerEncoderDecoder = true
        let worker = Task.detached(priority: .userInitiated) {
            try TransformerEncoderDecoder.evaluate(study)
        }
        transformerEncoderDecoderTask = worker
        Task { [weak self] in
            defer { self?.releaseComputeTask(requestID: requestID) }
            do {
                let result = try await worker.value
                guard let self,
                      self.transformerEncoderDecoderRequestID == requestID,
                      self.documentSessionID == sessionID,
                      self.transformerEncoderDecoderStudy == study else { return }
                self.transformerEncoderDecoderResult = result
                self.isEvaluatingTransformerEncoderDecoder = false
                self.transformerEncoderDecoderDiagnostic = nil
                self.transformerEncoderDecoderTask = nil
            } catch {
                guard let self,
                      self.transformerEncoderDecoderRequestID == requestID,
                      self.documentSessionID == sessionID else { return }
                self.transformerEncoderDecoderResult = nil
                self.isEvaluatingTransformerEncoderDecoder = false
                self.transformerEncoderDecoderTask = nil
                if (error as? TransformerEncoderDecoderError) != .cancelled && !(error is CancellationError) {
                    self.transformerEncoderDecoderDiagnostic = self.transformerEncoderDecoderMessage(error)
                }
            }
        }
    }

    func cancelTransformerEncoderDecoderEvaluation(reason: String? = nil) {
        cancelPendingRestoredStudyRecomputationsForUserAction()
        invalidateTransformerEncoderDecoderEvaluation()
        transformerEncoderDecoderDiagnostic = reason
    }

    private func invalidateTransformerEncoderDecoderEvaluation() {
        transformerEncoderDecoderRequestID = nil
        transformerEncoderDecoderTask?.cancel()
        transformerEncoderDecoderTask = nil
        transformerEncoderDecoderResult = nil
        isEvaluatingTransformerEncoderDecoder = false
        transformerEncoderDecoderDiagnostic = nil
    }

    private func transformerEncoderDecoderMessage(_ error: Error) -> String {
        switch error as? TransformerEncoderDecoderError {
        case .invalidStudyConfiguration:
            "编码器—解码器参数无效，请检查输入形状、标签与层矩阵维数。"
        case .encoderFailed:
            "编码器计算失败：\(error.localizedDescription)"
        case .decoderPositionEncodingFailed:
            "解码器位置编码失败：\(error.localizedDescription)"
        case .selfAttentionFailed:
            "解码器因果自注意力计算失败：\(error.localizedDescription)"
        case .crossAttentionFailed:
            "解码器与编码器上下文的交叉注意力计算失败：\(error.localizedDescription)"
        case .outputProjectionFailed(let outputError):
            outputProjectionMessage(outputError)
        case .invalidIntermediate:
            "解码器中间结果超出有效数值范围，请检查参数。"
        case .cancelled:
            ""
        case nil:
            "编码器—解码器计算失败：\(error.localizedDescription)"
        }
    }

    private func outputProjectionMessage(_ error: TransformerOutputProjectionError) -> String {
        switch error {
        case .invalidConfiguration:
            "候选输出映射参数无效，请检查标签、权重矩阵与偏置维数。"
        case .projectionOverflow(let candidate):
            "第 \(candidate + 1) 个候选的 logit 超出有限数值范围，请调整输出映射参数。"
        case .softmaxFailure:
            "候选 softmax 归一化失败，请检查输出映射参数。"
        case .cancelled:
            ""
        }
    }

    func evaluateAttentionLesson(
        _ request: AttentionLessonRequest,
        forDocumentSession sessionID: UUID
    ) {
        if case let .crossAttentionStudy(study) = request {
            evaluateCrossAttention(study, forDocumentSession: sessionID)
            return
        }
        guard documentSessionID == sessionID else { return }
        cancelPendingRestoredStudyRecomputationsForUserAction()
        let requestID = UUID()
        guard acquireComputeTask("Attention 学习计算", requestID: requestID) else {
            attentionLessonResult = nil
            isEvaluatingAttentionLesson = false
            attentionLessonError = .unexpected(computeTaskBusyDiagnostic(for: "Attention 学习计算"))
            return
        }
        invalidateAttentionLessonEvaluation()
        attentionLessonRequestID = requestID
        isEvaluatingAttentionLesson = true
        let expectedStudy: ProjectedAttentionStudy?
        switch request {
        case let .projectedStudy(study), let .multiHeadStudy(study): expectedStudy = study
        case .singleQuery, .selectedQuery, .crossAttentionStudy: expectedStudy = nil
        }
        let worker = Task.detached(priority: .userInitiated) {
            try AttentionLessonEvaluator.evaluate(request)
        }
        attentionLessonTask = worker
        Task { [weak self] in
            defer { self?.releaseComputeTask(requestID: requestID) }
            do {
                let result = try await worker.value
                guard let self,
                      self.attentionLessonRequestID == requestID,
                      self.documentSessionID == sessionID,
                      expectedStudy == nil || self.projectedAttentionStudy == expectedStudy else { return }
                self.attentionLessonResult = result
                self.isEvaluatingAttentionLesson = false
                self.attentionLessonError = nil
                self.attentionLessonTask = nil
            } catch let error as AttentionLessonEvaluationError {
                guard let self, self.attentionLessonRequestID == requestID,
                      self.documentSessionID == sessionID else { return }
                self.attentionLessonResult = nil
                self.isEvaluatingAttentionLesson = false
                self.attentionLessonError = error == .cancelled ? nil : error
                self.attentionLessonTask = nil
            } catch {
                guard let self, self.attentionLessonRequestID == requestID,
                      self.documentSessionID == sessionID else { return }
                self.attentionLessonResult = nil
                self.isEvaluatingAttentionLesson = false
                self.attentionLessonError = .unexpected(error.localizedDescription)
                self.attentionLessonTask = nil
            }
        }
    }

    func cancelAttentionLessonEvaluation(reason: String? = nil) {
        // Input changes must invalidate a completed result too; otherwise the panel can label
        // values computed for an old query with the newly edited query position.
        cancelPendingRestoredStudyRecomputationsForUserAction()
        invalidateAttentionLessonEvaluation()
        if let reason { attentionLessonError = .unexpected(reason) }
    }

    func evaluateCrossAttention(
        _ study: CrossAttentionStudy,
        forDocumentSession sessionID: UUID
    ) {
        guard documentSessionID == sessionID else { return }
        cancelPendingRestoredStudyRecomputationsForUserAction()
        let requestID = UUID()
        guard acquireComputeTask("交叉注意力学习计算", requestID: requestID) else {
            crossAttentionError = .unexpected(computeTaskBusyDiagnostic(for: "交叉注意力学习计算"))
            isEvaluatingCrossAttention = false
            return
        }
        invalidateCrossAttentionEvaluation()
        crossAttentionRequestID = requestID
        isEvaluatingCrossAttention = true
        let worker = Task.detached(priority: .userInitiated) {
            try AttentionLessonEvaluator.evaluate(.crossAttentionStudy(study))
        }
        crossAttentionTask = worker
        Task { [weak self] in
            defer { self?.releaseComputeTask(requestID: requestID) }
            do {
                let evaluation = try await worker.value
                guard let self,
                      self.crossAttentionRequestID == requestID,
                      self.documentSessionID == sessionID,
                      self.crossAttentionStudy == study else { return }
                guard let result = evaluation.crossAttention else {
                    self.crossAttentionResult = nil
                    self.crossAttentionError = .unexpected("交叉注意力计算没有返回对应结果。")
                    self.isEvaluatingCrossAttention = false
                    self.crossAttentionTask = nil
                    return
                }
                self.crossAttentionResult = result
                self.isEvaluatingCrossAttention = false
                self.crossAttentionError = nil
                self.crossAttentionTask = nil
            } catch let error as AttentionLessonEvaluationError {
                guard let self,
                      self.crossAttentionRequestID == requestID,
                      self.documentSessionID == sessionID else { return }
                self.crossAttentionResult = nil
                self.isEvaluatingCrossAttention = false
                self.crossAttentionError = error == .cancelled ? nil : error
                self.crossAttentionTask = nil
            } catch {
                guard let self,
                      self.crossAttentionRequestID == requestID,
                      self.documentSessionID == sessionID else { return }
                self.crossAttentionResult = nil
                self.isEvaluatingCrossAttention = false
                self.crossAttentionError = .unexpected(error.localizedDescription)
                self.crossAttentionTask = nil
            }
        }
    }

    func cancelCrossAttentionEvaluation(reason: String? = nil) {
        cancelPendingRestoredStudyRecomputationsForUserAction()
        invalidateCrossAttentionEvaluation()
        if let reason { crossAttentionError = .unexpected(reason) }
    }

    private func invalidateAttentionLessonEvaluation() {
        attentionLessonRequestID = nil
        attentionLessonTask?.cancel()
        attentionLessonTask = nil
        attentionLessonResult = nil
        isEvaluatingAttentionLesson = false
        attentionLessonError = nil
    }

    private func invalidateCrossAttentionEvaluation() {
        crossAttentionRequestID = nil
        crossAttentionTask?.cancel()
        crossAttentionTask = nil
        crossAttentionResult = nil
        isEvaluatingCrossAttention = false
        crossAttentionError = nil
    }

    func cancelTransformerEncoderStackEvaluation(reason: String? = nil) {
        guard isEvaluatingTransformerEncoderStack else { return }
        invalidateTransformerEncoderStackEvaluation()
        transformerEncoderStackDiagnostic = reason
    }

    func selectTransformerEncoderStackQueryRow(_ row: Int, forDocumentSession sessionID: UUID) {
        guard documentSessionID == sessionID,
              let study = projectedAttentionStudy,
              let result = transformerEncoderStackResult,
              study.tokenVectors.indices.contains(row) else { return }

        do {
            let selectedResult = try result.selecting(queryRow: row)
            let updatedStudy = try ProjectedAttentionStudy(
                tokenVectors: study.tokenVectors,
                queryWeights: study.queryWeights,
                keyWeights: study.keyWeights,
                valueWeights: study.valueWeights,
                tokenLabels: study.tokenLabels,
                selectedQueryRow: row,
                usesSinusoidalPositionEncoding: study.usesSinusoidalPositionEncoding,
                usesCausalVisibility: study.usesCausalVisibility,
                inputSource: study.inputSource,
                multiHeadConfiguration: study.multiHeadConfiguration,
                encoderBlockConfiguration: study.encoderBlockConfiguration,
                encoderStackConfiguration: study.encoderStackConfiguration
            )
            if let error = setProjectedAttentionStudy(updatedStudy) {
                transformerEncoderStackDiagnostic = "查询位置未能保存：\(error)"
                return
            }
            transformerEncoderStackResult = selectedResult
            transformerEncoderStackDiagnostic = nil
        } catch {
            transformerEncoderStackDiagnostic = "无法切换查询位置：\(error)"
        }
    }

    private func invalidateTransformerEncoderStackEvaluation() {
        transformerEncoderStackRequestID = nil
        transformerEncoderStackTask?.cancel()
        transformerEncoderStackTask = nil
        transformerEncoderStackResult = nil
        isEvaluatingTransformerEncoderStack = false
        transformerEncoderStackDiagnostic = nil
    }

    private func acquireComputeTask(_ description: String, requestID: UUID) -> Bool {
        guard activeComputeTaskRequestID == nil else { return false }
        activeComputeTaskRequestID = requestID
        activeComputeTaskDescription = description
        return true
    }

    private func releaseComputeTask(requestID: UUID) {
        guard activeComputeTaskRequestID == requestID else { return }
        activeComputeTaskRequestID = nil
        activeComputeTaskDescription = nil
        startNextRestoredStudyRecomputationIfPossible()
    }

    private func computeTaskBusyDiagnostic(for requestedTask: String) -> String {
        "当前正在执行\(activeComputeTaskDescription ?? "其他计算任务")，暂不能启动\(requestedTask)；请等待完成或安全取消后重试。"
    }

    private func updateSavedStateForCurrentDestination() {
        guard let currentURL else {
            isSaved = false
            return
        }
        let destination = DataDocumentPublisher.normalizedURL(currentURL)
        isSaved = !history.hasUnsavedChanges(for: SaveDestinationIdentity(token: destination.path))
    }

    private static func normalizedURL(_ url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath()
    }
}

private enum DataDocumentStoreError: LocalizedError, CustomStringConvertible {
    case invalidFileExtension
    case unsupportedContent(String = "文档包含当前版本不支持的内容。")
    case documentAlreadyOpening
    case documentSaveInProgress
    case trainingCheckpointCancellationInProgress
    case analysisPipelineWouldBecomeInvalid

    var errorDescription: String? {
        switch self {
        case .invalidFileExtension:
            "所选文件不是 .emathica 文档。"
        case let .unsupportedContent(reason):
            reason
        case .documentAlreadyOpening:
            "正在打开另一个 Data 文档，加载完成后再保存或打开文档。"
        case .documentSaveInProgress:
            "Data 文档正在保存；保存完成后再打开其他文档。"
        case .trainingCheckpointCancellationInProgress:
            "正在取消训练并清除检查点，完成后再打开文档。"
        case .analysisPipelineWouldBecomeInvalid:
            "这项数据更改会使当前分析步骤无法执行；数据未更改。请先调整或清除相关分析步骤。"
        }
    }

    var description: String { errorDescription ?? "Data 文档操作失败。" }
}

nonisolated private struct DataDocumentContent: Equatable, Sendable {
    let table: DataTable
    let bernoulliStudy: BernoulliStudy?
    let continuousUniformStudy: ContinuousUniformStudy?
    let normalStudy: NormalStudy?
    let exponentialStudy: ExponentialStudy?
    let binomialStudy: BinomialDistribution?
    let poissonStudy: PoissonDistributionStudy?
    let binomialSamplingStudy: BinomialSamplingStudy?
    let poissonSamplingStudy: PoissonSamplingStudy?
    let linearRegressionConfiguration: SimpleLinearRegressionConfiguration?
    let transformPipeline: DataTransformPipeline
    let linearSVMModel: LinearSVMModel?
    let linearSVMExperiment: LinearSVMExperimentRecord?
    let neuralNetworkExperiment: NeuralBinaryNetworkExperimentRecord?
    let neuralNetworkFloat32Experiment: NeuralBinaryNetworkFloat32ExperimentRecord?
    let projectedAttentionStudy: ProjectedAttentionStudy?
    let crossAttentionStudy: CrossAttentionStudy?
    let transformerEncoderDecoderStudy: TransformerEncoderDecoderStudy?
    let materializationProvenance: DataMaterializationProvenance?

    init(
        table: DataTable,
        bernoulliStudy: BernoulliStudy?,
        continuousUniformStudy: ContinuousUniformStudy?,
        normalStudy: NormalStudy?,
        exponentialStudy: ExponentialStudy? = nil,
        binomialStudy: BinomialDistribution? = nil,
        poissonStudy: PoissonDistributionStudy? = nil,
        binomialSamplingStudy: BinomialSamplingStudy? = nil,
        poissonSamplingStudy: PoissonSamplingStudy? = nil,
        linearRegressionConfiguration: SimpleLinearRegressionConfiguration? = nil,
        transformPipeline: DataTransformPipeline,
        linearSVMModel: LinearSVMModel? = nil,
        linearSVMExperiment: LinearSVMExperimentRecord? = nil,
        neuralNetworkExperiment: NeuralBinaryNetworkExperimentRecord? = nil,
        neuralNetworkFloat32Experiment: NeuralBinaryNetworkFloat32ExperimentRecord? = nil,
        projectedAttentionStudy: ProjectedAttentionStudy? = nil,
        crossAttentionStudy: CrossAttentionStudy? = nil,
        transformerEncoderDecoderStudy: TransformerEncoderDecoderStudy? = nil,
        materializationProvenance: DataMaterializationProvenance? = nil
    ) {
        self.table = table
        self.bernoulliStudy = bernoulliStudy
        self.continuousUniformStudy = continuousUniformStudy
        self.normalStudy = normalStudy
        self.exponentialStudy = exponentialStudy
        self.binomialStudy = binomialStudy
        self.poissonStudy = poissonStudy
        self.binomialSamplingStudy = binomialSamplingStudy
        self.poissonSamplingStudy = poissonSamplingStudy
        self.linearRegressionConfiguration = linearRegressionConfiguration
        self.transformPipeline = transformPipeline
        self.linearSVMModel = linearSVMModel
        self.linearSVMExperiment = linearSVMExperiment
        self.neuralNetworkExperiment = neuralNetworkExperiment
        self.neuralNetworkFloat32Experiment = neuralNetworkFloat32Experiment
        self.projectedAttentionStudy = projectedAttentionStudy
        self.crossAttentionStudy = crossAttentionStudy
        self.transformerEncoderDecoderStudy = transformerEncoderDecoderStudy
        self.materializationProvenance = materializationProvenance
    }
}

private enum DataDocumentPartitionCodec {
    nonisolated private static let tableIdentifier = "data.table"
    nonisolated private static let tableLegacyContentType = "org.emathica.data.table+json"
    nonisolated private static let tableLegacyVersion: UInt32 = 1
    nonisolated private static let tableContentType = DataTableDocumentBinaryCodec.contentType
    nonisolated private static let tableVersion = DataTableDocumentBinaryCodec.version
    nonisolated private static let studyIdentifier = "data.bernoulli-study"
    nonisolated private static let studyContentType = "org.emathica.data.bernoulli-study+json"
    nonisolated private static let uniformStudyIdentifier = "data.continuous-uniform-study"
    nonisolated private static let uniformStudyContentType = "org.emathica.data.continuous-uniform-study+json"
    nonisolated private static let normalStudyIdentifier = "data.normal-study"
    nonisolated private static let normalStudyContentType = "org.emathica.data.normal-study+json"
    nonisolated private static let exponentialStudyIdentifier = "data.exponential-study"
    nonisolated private static let exponentialStudyContentType = "org.emathica.data.exponential-study+json"
    nonisolated private static let binomialStudyIdentifier = "data.binomial-study"
    nonisolated private static let binomialStudyContentType = "org.emathica.data.binomial-study+json"
    nonisolated private static let poissonStudyIdentifier = "data.poisson-study"
    nonisolated private static let poissonStudyContentType = "org.emathica.data.poisson-study+json"
    nonisolated private static let binomialSamplingStudyIdentifier = "data.binomial-sampling-study"
    nonisolated private static let binomialSamplingStudyContentType = "org.emathica.data.binomial-sampling-study+json"
    nonisolated private static let poissonSamplingStudyIdentifier = "data.poisson-sampling-study"
    nonisolated private static let poissonSamplingStudyContentType = "org.emathica.data.poisson-sampling-study+json"
    nonisolated private static let linearRegressionConfigurationIdentifier = "data.simple-linear-regression"
    nonisolated private static let linearRegressionConfigurationContentType = "org.emathica.data.simple-linear-regression+json"
    nonisolated private static let linearSVMModelIdentifier = "data.linear-svm-model"
    nonisolated private static let linearSVMModelContentType = "org.emathica.data.linear-svm-model+json"
    nonisolated private static let linearSVMExperimentIdentifier = "data.linear-svm-experiment"
    nonisolated private static let linearSVMExperimentContentType = "org.emathica.data.linear-svm-experiment+json"
    nonisolated private static let neuralNetworkExperimentIdentifier = "data.neural-network-experiment"
    nonisolated private static let neuralNetworkExperimentContentType = "org.emathica.data.neural-network-experiment+json"
    nonisolated private static let neuralNetworkFloat32ExperimentIdentifier = "data.neural-network-float32-experiment"
    nonisolated private static let neuralNetworkFloat32ExperimentContentType = "org.emathica.data.neural-network-float32-experiment+json"
    nonisolated private static let neuralNetworkCheckpointIdentifier = "data.neural-network-training-checkpoint"
    nonisolated private static let neuralNetworkCheckpointLegacyContentType = "org.emathica.data.neural-network-training-checkpoint+json"
    nonisolated private static let neuralNetworkCheckpointContentType = "org.emathica.data.neural-network-training-checkpoint+binary"
    nonisolated private static let neuralNetworkCheckpointLegacyVersion: UInt32 = 1
    nonisolated private static let neuralNetworkCheckpointBoundJSONVersion: UInt32 = 2
    nonisolated private static let neuralNetworkCheckpointVersion: UInt32 = 3
    nonisolated private static let neuralNetworkCheckpointPauseOriginIdentifier = "data.neural-network-checkpoint-pause-origin"
    nonisolated private static let neuralNetworkCheckpointPauseOriginContentType = "org.emathica.data.neural-network-checkpoint-pause-origin+json"
    nonisolated private static let projectedAttentionStudyIdentifier = "data.projected-attention-study"
    nonisolated private static let projectedAttentionStudyContentType = "org.emathica.data.projected-attention-study+json"
    nonisolated private static let crossAttentionStudyIdentifier = "data.cross-attention-study"
    nonisolated private static let crossAttentionStudyContentType = "org.emathica.data.cross-attention-study+json"
    nonisolated private static let transformerEncoderDecoderStudyIdentifier = "data.transformer-encoder-decoder-study"
    nonisolated private static let transformerEncoderDecoderStudyContentType = "org.emathica.data.transformer-encoder-decoder-study+json"
    nonisolated private static let transformIdentifier = "data.transform-pipeline"
    nonisolated private static let transformContentType = "org.emathica.data.transform-pipeline+json"
    nonisolated private static let materializationIdentifier = "data.materialization-provenance"
    nonisolated private static let materializationContentType = "org.emathica.data.materialization-provenance+json"
    nonisolated private static let version: UInt32 = 1

    nonisolated static func encode(
        _ content: DataDocumentContent,
        neuralNetworkTrainingCheckpoint: NeuralBinaryNetworkTrainingCheckpointRecord? = nil,
        checkpointPauseOrigin: NeuralNetworkCheckpointPauseOrigin = .unknown
    ) throws -> [PartitionPayload] {
        let tablePayload = PartitionPayload(
            identifier: tableIdentifier,
            contentType: tableContentType,
            version: tableVersion,
            bytes: try DataTableDocumentBinaryCodec.encode(content.table)
        )
        return [tablePayload] + (try encodeNonTablePartitions(
            content, neuralNetworkTrainingCheckpoint: neuralNetworkTrainingCheckpoint,
            checkpointPauseOrigin: checkpointPauseOrigin
        ))
    }

    nonisolated private static func encodeNonTablePartitions(
        _ content: DataDocumentContent,
        neuralNetworkTrainingCheckpoint: NeuralBinaryNetworkTrainingCheckpointRecord? = nil,
        checkpointPauseOrigin: NeuralNetworkCheckpointPauseOrigin = .unknown
    ) throws -> [PartitionPayload] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var payloads: [PartitionPayload] = []
        if let bernoulliStudy = content.bernoulliStudy {
            payloads.append(PartitionPayload(
                identifier: studyIdentifier,
                contentType: studyContentType,
                version: version,
                bytes: Array(try encoder.encode(bernoulliStudy))
            ))
        }
        if let uniformStudy = content.continuousUniformStudy {
            payloads.append(PartitionPayload(
                identifier: uniformStudyIdentifier,
                contentType: uniformStudyContentType,
                version: version,
                bytes: Array(try encoder.encode(uniformStudy))
            ))
        }
        if let normalStudy = content.normalStudy {
            payloads.append(PartitionPayload(
                identifier: normalStudyIdentifier,
                contentType: normalStudyContentType,
                version: version,
                bytes: Array(try encoder.encode(normalStudy))
            ))
        }
        if let exponentialStudy = content.exponentialStudy {
            payloads.append(PartitionPayload(
                identifier: exponentialStudyIdentifier,
                contentType: exponentialStudyContentType,
                version: version,
                bytes: Array(try encoder.encode(exponentialStudy))
            ))
        }
        if let binomialStudy = content.binomialStudy {
            payloads.append(PartitionPayload(
                identifier: binomialStudyIdentifier,
                contentType: binomialStudyContentType,
                version: version,
                bytes: Array(try encoder.encode(binomialStudy))
            ))
        }
        if let poissonStudy = content.poissonStudy {
            payloads.append(PartitionPayload(
                identifier: poissonStudyIdentifier,
                contentType: poissonStudyContentType,
                version: version,
                bytes: Array(try encoder.encode(poissonStudy))
            ))
        }
        if let binomialSamplingStudy = content.binomialSamplingStudy {
            payloads.append(PartitionPayload(
                identifier: binomialSamplingStudyIdentifier,
                contentType: binomialSamplingStudyContentType,
                version: version,
                bytes: Array(try encoder.encode(binomialSamplingStudy))
            ))
        }
        if let poissonSamplingStudy = content.poissonSamplingStudy {
            payloads.append(PartitionPayload(
                identifier: poissonSamplingStudyIdentifier,
                contentType: poissonSamplingStudyContentType,
                version: version,
                bytes: Array(try encoder.encode(poissonSamplingStudy))
            ))
        }
        if let linearRegressionConfiguration = content.linearRegressionConfiguration {
            payloads.append(PartitionPayload(
                identifier: linearRegressionConfigurationIdentifier,
                contentType: linearRegressionConfigurationContentType,
                version: version,
                bytes: Array(try encoder.encode(linearRegressionConfiguration))
            ))
        }
        if let linearSVMModel = content.linearSVMModel {
            payloads.append(PartitionPayload(
                identifier: linearSVMModelIdentifier,
                contentType: linearSVMModelContentType,
                version: version,
                bytes: Array(try encoder.encode(LinearSVMModelArtifact(model: linearSVMModel)))
            ))
        }
        if let linearSVMExperiment = content.linearSVMExperiment {
            payloads.append(PartitionPayload(
                identifier: linearSVMExperimentIdentifier,
                contentType: linearSVMExperimentContentType,
                version: version,
                bytes: Array(try encoder.encode(LinearSVMExperimentArtifact(record: linearSVMExperiment)))
            ))
        }
        if let neuralNetworkExperiment = content.neuralNetworkExperiment {
            payloads.append(PartitionPayload(
                identifier: neuralNetworkExperimentIdentifier,
                contentType: neuralNetworkExperimentContentType,
                version: version,
                bytes: Array(try encoder.encode(NeuralBinaryNetworkExperimentArtifact(record: neuralNetworkExperiment)))
            ))
        }
        if let neuralNetworkFloat32Experiment = content.neuralNetworkFloat32Experiment {
            payloads.append(PartitionPayload(
                identifier: neuralNetworkFloat32ExperimentIdentifier,
                contentType: neuralNetworkFloat32ExperimentContentType,
                version: version,
                bytes: Array(try encoder.encode(neuralNetworkFloat32Experiment))
            ))
        }
        if let neuralNetworkTrainingCheckpoint {
            let checkpointBytes = try NeuralBinaryNetworkCheckpointDocumentCodec.encode(
                neuralNetworkTrainingCheckpoint, table: content.table
            )
            payloads.append(PartitionPayload(
                identifier: neuralNetworkCheckpointIdentifier,
                contentType: neuralNetworkCheckpointContentType,
                version: neuralNetworkCheckpointVersion,
                bytes: Array(checkpointBytes)
            ))
            payloads.append(PartitionPayload(
                identifier: neuralNetworkCheckpointPauseOriginIdentifier,
                contentType: neuralNetworkCheckpointPauseOriginContentType,
                version: version,
                bytes: Array(try encoder.encode(checkpointPauseOrigin))
            ))
        }
        if let projectedAttentionStudy = content.projectedAttentionStudy {
            payloads.append(PartitionPayload(
                identifier: projectedAttentionStudyIdentifier,
                contentType: projectedAttentionStudyContentType,
                version: version,
                bytes: Array(try encoder.encode(projectedAttentionStudy))
            ))
        }
        if let crossAttentionStudy = content.crossAttentionStudy {
            payloads.append(PartitionPayload(
                identifier: crossAttentionStudyIdentifier,
                contentType: crossAttentionStudyContentType,
                version: version,
                bytes: Array(try encoder.encode(crossAttentionStudy))
            ))
        }
        if let transformerEncoderDecoderStudy = content.transformerEncoderDecoderStudy {
            payloads.append(PartitionPayload(
                identifier: transformerEncoderDecoderStudyIdentifier,
                contentType: transformerEncoderDecoderStudyContentType,
                version: version,
                bytes: Array(try encoder.encode(transformerEncoderDecoderStudy))
            ))
        }
        if !content.transformPipeline.isEmpty {
            payloads.append(PartitionPayload(
                identifier: transformIdentifier,
                contentType: transformContentType,
                version: version,
                bytes: Array(try encoder.encode(content.transformPipeline))
            ))
        }
        if let materializationProvenance = content.materializationProvenance {
            payloads.append(PartitionPayload(
                identifier: materializationIdentifier,
                contentType: materializationContentType,
                version: version,
                bytes: Array(try encoder.encode(materializationProvenance))
            ))
        }
        return payloads
    }

    nonisolated static func encodeStreamed(
        _ content: DataDocumentContent,
        neuralNetworkTrainingCheckpoint: NeuralBinaryNetworkTrainingCheckpointRecord?,
        checkpointPauseOrigin: NeuralNetworkCheckpointPauseOrigin = .unknown
    ) throws -> [StreamedPartitionPayload] {
        let inMemoryPayloads = try encodeNonTablePartitions(content)
        var streamed = [try DataTableDocumentBinaryCodec.makeStreamedPayload(content.table)]
        streamed += inMemoryPayloads.map { payload in
            StreamedPartitionPayload(
                identifier: payload.identifier, contentType: payload.contentType, version: payload.version,
                byteCount: UInt64(payload.bytes.count)
            ) { sink in
                var lowerBound = 0
                while lowerBound < payload.bytes.count {
                    let upperBound = min(lowerBound + 64 * 1024, payload.bytes.count)
                    try sink.write(Data(payload.bytes[lowerBound ..< upperBound]))
                    lowerBound = upperBound
                }
            }
        }
        if let neuralNetworkTrainingCheckpoint {
            let table = content.table
            let byteCount = try NeuralBinaryNetworkCheckpointDocumentCodec.encodedByteCount(
                neuralNetworkTrainingCheckpoint, table: table
            )
            streamed.append(StreamedPartitionPayload(
                identifier: neuralNetworkCheckpointIdentifier,
                contentType: neuralNetworkCheckpointContentType,
                version: neuralNetworkCheckpointVersion,
                byteCount: byteCount
            ) { sink in
                try NeuralBinaryNetworkCheckpointDocumentCodec.encodeChunks(
                    neuralNetworkTrainingCheckpoint, table: table
                ) { chunk in
                    try sink.write(chunk)
                }
            })
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let originBytes = try encoder.encode(checkpointPauseOrigin)
            streamed.append(StreamedPartitionPayload(
                identifier: neuralNetworkCheckpointPauseOriginIdentifier,
                contentType: neuralNetworkCheckpointPauseOriginContentType,
                version: version,
                byteCount: UInt64(originBytes.count)
            ) { sink in try sink.write(originBytes) })
        }
        return streamed
    }

    nonisolated static func decodeDocument(from url: URL) throws -> (
        documentID: DocumentID,
        revision: DocumentRevision,
        content: DataDocumentContent,
        neuralNetworkTrainingCheckpoint: NeuralBinaryNetworkTrainingCheckpointRecord?,
        checkpointPauseOrigin: NeuralNetworkCheckpointPauseOrigin
    ) {
        var streamedCheckpointDecoder: NeuralBinaryNetworkCheckpointDocumentCodec.StreamDecoder?
        var streamedTableDecoder: DataTableDocumentBinaryCodec.StreamDecoder?
        var legacyTableBytes = Data()
        var legacyCheckpointBytes = Data()
        var receivedDescriptors: [String: EmathicaDocumentArchiveMetadata.Partition] = [:]
        let archive = try EmathicaDocumentArchive.decodeStreaming(
            from: url,
            streamingPartitionIdentifiers: [tableIdentifier, neuralNetworkCheckpointIdentifier]
        ) { descriptor, chunk in
            receivedDescriptors[descriptor.identifier] = descriptor
            switch descriptor.identifier {
            case tableIdentifier:
                switch (descriptor.version, descriptor.contentType) {
                case (tableVersion, tableContentType):
                    if streamedTableDecoder == nil {
                        streamedTableDecoder = DataTableDocumentBinaryCodec.StreamDecoder(
                            expectedByteCount: descriptor.payloadBytes
                        )
                    }
                    try streamedTableDecoder?.append(chunk)
                case (tableLegacyVersion, tableLegacyContentType):
                    legacyTableBytes.append(chunk)
                default:
                    throw DataDocumentStoreError.unsupportedContent(
                        "数据表分区版本或内容类型不受支持（版本 \(descriptor.version)，类型 \(descriptor.contentType)）。"
                    )
                }
            case neuralNetworkCheckpointIdentifier:
                switch (descriptor.version, descriptor.contentType) {
                case (neuralNetworkCheckpointVersion, neuralNetworkCheckpointContentType):
                    if streamedCheckpointDecoder == nil {
                        streamedCheckpointDecoder = NeuralBinaryNetworkCheckpointDocumentCodec.StreamDecoder(
                            expectedByteCount: descriptor.payloadBytes
                        )
                    }
                    try streamedCheckpointDecoder?.append(chunk)
                case (neuralNetworkCheckpointLegacyVersion, neuralNetworkCheckpointLegacyContentType),
                     (neuralNetworkCheckpointBoundJSONVersion, neuralNetworkCheckpointLegacyContentType):
                    legacyCheckpointBytes.append(chunk)
                default:
                    throw DataDocumentStoreError.unsupportedContent(
                        "检查点分区版本或内容类型不受支持（版本 \(descriptor.version)，类型 \(descriptor.contentType)）。"
                    )
                }
            default:
                throw DataDocumentStoreError.unsupportedContent("文档包含未请求的流式分区。")
            }
        }
        var payloads = archive.partitions
        var restoreStreamedTable: (() throws -> DataTable)?
        var restoreStreamedCheckpoint: ((DataTable) throws -> NeuralBinaryNetworkTrainingCheckpointRecord?)?
        for descriptor in archive.streamedPartitions {
            switch descriptor.identifier {
            case tableIdentifier:
                switch (descriptor.version, descriptor.contentType) {
                case (tableVersion, tableContentType):
                    payloads.append(PartitionPayload(
                        identifier: tableIdentifier, contentType: tableContentType,
                        version: tableVersion, bytes: []
                    ))
                    let decoder = streamedTableDecoder ?? DataTableDocumentBinaryCodec.StreamDecoder(
                        expectedByteCount: descriptor.payloadBytes
                    )
                    restoreStreamedTable = { try decoder.finish() }
                case (tableLegacyVersion, tableLegacyContentType):
                    payloads.append(PartitionPayload(
                        identifier: tableIdentifier, contentType: tableLegacyContentType,
                        version: tableLegacyVersion, bytes: Array(legacyTableBytes)
                    ))
                default:
                    throw DataDocumentStoreError.unsupportedContent(
                        "数据表分区版本或内容类型不受支持（版本 \(descriptor.version)，类型 \(descriptor.contentType)）。"
                    )
                }
            case neuralNetworkCheckpointIdentifier:
                switch (descriptor.version, descriptor.contentType) {
                case (neuralNetworkCheckpointVersion, neuralNetworkCheckpointContentType):
                    payloads.append(PartitionPayload(
                        identifier: neuralNetworkCheckpointIdentifier,
                        contentType: neuralNetworkCheckpointContentType,
                        version: neuralNetworkCheckpointVersion,
                        bytes: []
                    ))
                    let decoder = streamedCheckpointDecoder ?? NeuralBinaryNetworkCheckpointDocumentCodec.StreamDecoder(
                        expectedByteCount: descriptor.payloadBytes
                    )
                    restoreStreamedCheckpoint = { table in try decoder.finish(table: table) }
                case (neuralNetworkCheckpointLegacyVersion, neuralNetworkCheckpointLegacyContentType),
                     (neuralNetworkCheckpointBoundJSONVersion, neuralNetworkCheckpointLegacyContentType):
                    payloads.append(PartitionPayload(
                        identifier: neuralNetworkCheckpointIdentifier, contentType: descriptor.contentType,
                        version: descriptor.version, bytes: Array(legacyCheckpointBytes)
                    ))
                default:
                    throw DataDocumentStoreError.unsupportedContent(
                        "检查点分区版本或内容类型不受支持（版本 \(descriptor.version)，类型 \(descriptor.contentType)）。"
                    )
                }
            default:
                throw DataDocumentStoreError.unsupportedContent("文档包含未请求的流式分区。")
            }
            guard receivedDescriptors[descriptor.identifier] == descriptor else {
                throw DataDocumentStoreError.unsupportedContent("流式分区元数据前后不一致。")
            }
        }
        let decoded = try decode(
            payloads, streamedTable: try restoreStreamedTable?(), streamedCheckpoint: restoreStreamedCheckpoint
        )
        return (archive.documentID, archive.revision, decoded.content,
                decoded.neuralNetworkTrainingCheckpoint, decoded.checkpointPauseOrigin)
    }

    nonisolated static func decode(
        _ payloads: [PartitionPayload],
        streamedTable: DataTable? = nil,
        streamedCheckpoint: ((DataTable) throws -> NeuralBinaryNetworkTrainingCheckpointRecord?)? = nil
    ) throws -> (content: DataDocumentContent, neuralNetworkTrainingCheckpoint: NeuralBinaryNetworkTrainingCheckpointRecord?,
                 checkpointPauseOrigin: NeuralNetworkCheckpointPauseOrigin) {
        guard let tablePayload = payloads.first(where: { $0.identifier == tableIdentifier }) else {
            throw DataDocumentStoreError.unsupportedContent("文档缺少数据表分区。")
        }
        let knownIdentifiers: Set<String> = [
            tableIdentifier, studyIdentifier, uniformStudyIdentifier, normalStudyIdentifier,
            exponentialStudyIdentifier, binomialStudyIdentifier, poissonStudyIdentifier,
            binomialSamplingStudyIdentifier, poissonSamplingStudyIdentifier,
            linearRegressionConfigurationIdentifier, linearSVMModelIdentifier,
            linearSVMExperimentIdentifier, neuralNetworkExperimentIdentifier,
            neuralNetworkFloat32ExperimentIdentifier, neuralNetworkCheckpointIdentifier,
            projectedAttentionStudyIdentifier, crossAttentionStudyIdentifier, transformerEncoderDecoderStudyIdentifier,
            transformIdentifier, materializationIdentifier,
            neuralNetworkCheckpointPauseOriginIdentifier,
        ]
        let unknownIdentifiers = payloads.map(\.identifier).filter { !knownIdentifiers.contains($0) }
        guard unknownIdentifiers.isEmpty else {
            throw DataDocumentStoreError.unsupportedContent(
                "文档包含未知分区：\(unknownIdentifiers.joined(separator: "、"))。"
            )
        }
        guard payloads.count <= knownIdentifiers.count else {
            throw DataDocumentStoreError.unsupportedContent("文档分区数量超出当前版本支持范围。")
        }
        guard Set(payloads.map(\.identifier)).count == payloads.count else {
            throw DataDocumentStoreError.unsupportedContent("文档包含重复分区。")
        }
        let table = try streamedTable ?? decodeTable(tablePayload)
        let study: BernoulliStudy?
        if let studyPayload = payloads.first(where: { $0.identifier == studyIdentifier }) {
            study = try decodeStudy(studyPayload)
        } else { study = nil }
        let uniformStudy: ContinuousUniformStudy?
        if let uniformStudyPayload = payloads.first(where: { $0.identifier == uniformStudyIdentifier }) {
            uniformStudy = try decodeUniformStudy(uniformStudyPayload)
        } else { uniformStudy = nil }
        let normalStudy: NormalStudy?
        if let normalStudyPayload = payloads.first(where: { $0.identifier == normalStudyIdentifier }) {
            normalStudy = try decodeNormalStudy(normalStudyPayload)
        } else { normalStudy = nil }
        let exponentialStudy: ExponentialStudy?
        if let exponentialPayload = payloads.first(where: { $0.identifier == exponentialStudyIdentifier }) {
            exponentialStudy = try decodeExponentialStudy(exponentialPayload)
        } else { exponentialStudy = nil }
        let binomialStudy: BinomialDistribution?
        if let binomialPayload = payloads.first(where: { $0.identifier == binomialStudyIdentifier }) {
            binomialStudy = try decodeBinomialStudy(binomialPayload)
        } else { binomialStudy = nil }
        let poissonStudy: PoissonDistributionStudy?
        if let poissonPayload = payloads.first(where: { $0.identifier == poissonStudyIdentifier }) {
            poissonStudy = try decodePoissonStudy(poissonPayload)
        } else { poissonStudy = nil }
        let binomialSamplingStudy: BinomialSamplingStudy?
        if let samplingPayload = payloads.first(where: { $0.identifier == binomialSamplingStudyIdentifier }) {
            binomialSamplingStudy = try decodeBinomialSamplingStudy(samplingPayload)
        } else { binomialSamplingStudy = nil }
        let poissonSamplingStudy: PoissonSamplingStudy?
        if let samplingPayload = payloads.first(where: { $0.identifier == poissonSamplingStudyIdentifier }) {
            guard samplingPayload.contentType == poissonSamplingStudyContentType, samplingPayload.version == version else {
                throw DataDocumentStoreError.unsupportedContent()
            }
            poissonSamplingStudy = try JSONDecoder().decode(PoissonSamplingStudy.self, from: Data(samplingPayload.bytes))
        } else { poissonSamplingStudy = nil }
        let linearRegressionConfiguration: SimpleLinearRegressionConfiguration?
        if let regressionPayload = payloads.first(where: { $0.identifier == linearRegressionConfigurationIdentifier }) {
            linearRegressionConfiguration = try decodeLinearRegressionConfiguration(regressionPayload)
        } else { linearRegressionConfiguration = nil }
        let linearSVMModel: LinearSVMModel?
        if let modelPayload = payloads.first(where: { $0.identifier == linearSVMModelIdentifier }) {
            linearSVMModel = try decodeLinearSVMModel(modelPayload).model
        } else { linearSVMModel = nil }
        let linearSVMExperiment: LinearSVMExperimentRecord?
        if let experimentPayload = payloads.first(where: { $0.identifier == linearSVMExperimentIdentifier }) {
            linearSVMExperiment = try decodeLinearSVMExperiment(experimentPayload).record
        } else { linearSVMExperiment = nil }
        if let linearSVMExperiment, let linearSVMModel, linearSVMExperiment.model != linearSVMModel {
            throw DataDocumentStoreError.unsupportedContent()
        }
        let neuralNetworkExperiment: NeuralBinaryNetworkExperimentRecord?
        if let experimentPayload = payloads.first(where: { $0.identifier == neuralNetworkExperimentIdentifier }) {
            neuralNetworkExperiment = try decodeNeuralNetworkExperiment(experimentPayload).record
        } else { neuralNetworkExperiment = nil }
        let neuralNetworkFloat32Experiment: NeuralBinaryNetworkFloat32ExperimentRecord?
        if let experimentPayload = payloads.first(where: { $0.identifier == neuralNetworkFloat32ExperimentIdentifier }) {
            guard experimentPayload.contentType == neuralNetworkFloat32ExperimentContentType,
                  experimentPayload.version == version else {
                throw DataDocumentStoreError.unsupportedContent()
            }
            neuralNetworkFloat32Experiment = try JSONDecoder().decode(
                NeuralBinaryNetworkFloat32ExperimentRecord.self, from: Data(experimentPayload.bytes)
            )
        } else { neuralNetworkFloat32Experiment = nil }
        let neuralNetworkTrainingCheckpoint: NeuralBinaryNetworkTrainingCheckpointRecord?
        if let checkpointPayload = payloads.first(where: { $0.identifier == neuralNetworkCheckpointIdentifier }) {
            switch (checkpointPayload.version, checkpointPayload.contentType) {
            case (neuralNetworkCheckpointLegacyVersion, neuralNetworkCheckpointLegacyContentType):
                neuralNetworkTrainingCheckpoint = try JSONDecoder().decode(
                    NeuralBinaryNetworkTrainingCheckpointRecord.self, from: Data(checkpointPayload.bytes)
                )
            case (neuralNetworkCheckpointBoundJSONVersion, neuralNetworkCheckpointLegacyContentType):
                let checkpointDecoder = JSONDecoder()
                checkpointDecoder.userInfo[NeuralBinaryNetworkData.archiveTableCodingUserInfoKey] = table
                neuralNetworkTrainingCheckpoint = try checkpointDecoder.decode(
                    NeuralBinaryNetworkTrainingCheckpointRecord.self, from: Data(checkpointPayload.bytes)
                )
            case (neuralNetworkCheckpointVersion, neuralNetworkCheckpointContentType):
                if let streamedCheckpoint, let restored = try streamedCheckpoint(table) {
                    neuralNetworkTrainingCheckpoint = restored
                } else {
                    neuralNetworkTrainingCheckpoint = try NeuralBinaryNetworkCheckpointDocumentCodec.decode(
                        Data(checkpointPayload.bytes), table: table
                    )
                }
            default:
                throw DataDocumentStoreError.unsupportedContent("检查点分区版本或内容类型不受支持。")
            }
        } else { neuralNetworkTrainingCheckpoint = nil }
        let checkpointPauseOrigin: NeuralNetworkCheckpointPauseOrigin
        if let originPayload = payloads.first(where: { $0.identifier == neuralNetworkCheckpointPauseOriginIdentifier }) {
            guard neuralNetworkTrainingCheckpoint != nil,
                  originPayload.contentType == neuralNetworkCheckpointPauseOriginContentType,
                  originPayload.version == version else {
                throw DataDocumentStoreError.unsupportedContent("检查点暂停来源元数据与训练检查点不匹配。")
            }
            checkpointPauseOrigin = try JSONDecoder().decode(
                NeuralNetworkCheckpointPauseOrigin.self, from: Data(originPayload.bytes)
            )
        } else {
            checkpointPauseOrigin = .unknown
        }
        let projectedAttentionStudy: ProjectedAttentionStudy?
        if let studyPayload = payloads.first(where: { $0.identifier == projectedAttentionStudyIdentifier }) {
            guard studyPayload.contentType == projectedAttentionStudyContentType, studyPayload.version == version else {
                throw DataDocumentStoreError.unsupportedContent()
            }
            projectedAttentionStudy = try JSONDecoder().decode(ProjectedAttentionStudy.self, from: Data(studyPayload.bytes))
        } else { projectedAttentionStudy = nil }
        let crossAttentionStudy: CrossAttentionStudy?
        if let payload = payloads.first(where: { $0.identifier == crossAttentionStudyIdentifier }) {
            guard payload.contentType == crossAttentionStudyContentType, payload.version == version else {
                throw DataDocumentStoreError.unsupportedContent()
            }
            crossAttentionStudy = try JSONDecoder().decode(CrossAttentionStudy.self, from: Data(payload.bytes))
        } else { crossAttentionStudy = nil }
        let transformerEncoderDecoderStudy: TransformerEncoderDecoderStudy?
        if let payload = payloads.first(where: { $0.identifier == transformerEncoderDecoderStudyIdentifier }) {
            guard payload.contentType == transformerEncoderDecoderStudyContentType, payload.version == version else {
                throw DataDocumentStoreError.unsupportedContent("编码器—解码器学习配置分区版本或内容类型不受支持。")
            }
            transformerEncoderDecoderStudy = try JSONDecoder().decode(
                TransformerEncoderDecoderStudy.self, from: Data(payload.bytes)
            )
        } else { transformerEncoderDecoderStudy = nil }
        let transform: DataTransformPipeline
        if let transformPayload = payloads.first(where: { $0.identifier == transformIdentifier }) {
            transform = try decodeTransform(transformPayload)
        } else { transform = DataTransformPipeline() }
        let materializationProvenance: DataMaterializationProvenance?
        if let payload = payloads.first(where: { $0.identifier == materializationIdentifier }) {
            guard payload.contentType == materializationContentType, payload.version == version else {
                throw DataDocumentStoreError.unsupportedContent()
            }
            let provenance = try JSONDecoder().decode(DataMaterializationProvenance.self, from: Data(payload.bytes))
            let sourceResult = try DataExpressionRuntime.execute(on: provenance.sourceTable, pipeline: provenance.sourcePipeline)
            try provenance.validate(against: sourceResult)
            materializationProvenance = provenance
        } else {
            materializationProvenance = nil
        }
        _ = try DataExpressionRuntime.execute(on: table, pipeline: transform)
        let content = DataDocumentContent(
            table: table, bernoulliStudy: study, continuousUniformStudy: uniformStudy,
            normalStudy: normalStudy, exponentialStudy: exponentialStudy,
                binomialStudy: binomialStudy,
                poissonStudy: poissonStudy,
                binomialSamplingStudy: binomialSamplingStudy,
                poissonSamplingStudy: poissonSamplingStudy,
                linearRegressionConfiguration: linearRegressionConfiguration,
                transformPipeline: transform,
            linearSVMModel: linearSVMExperiment?.model ?? linearSVMModel,
            linearSVMExperiment: linearSVMExperiment,
            neuralNetworkExperiment: neuralNetworkExperiment,
            neuralNetworkFloat32Experiment: neuralNetworkFloat32Experiment,
            projectedAttentionStudy: projectedAttentionStudy,
            crossAttentionStudy: crossAttentionStudy,
            transformerEncoderDecoderStudy: transformerEncoderDecoderStudy,
            materializationProvenance: materializationProvenance
        )
        return (content, neuralNetworkTrainingCheckpoint, checkpointPauseOrigin)
    }

    nonisolated private static func decodeTable(_ payload: PartitionPayload) throws -> DataTable {
        switch (payload.version, payload.contentType) {
        case (tableVersion, tableContentType):
            return try DataTableDocumentBinaryCodec.decode(payload)
        case (tableLegacyVersion, tableLegacyContentType):
            return try JSONDecoder().decode(DataTable.self, from: Data(payload.bytes))
        default:
            throw DataDocumentStoreError.unsupportedContent(
                "数据表分区版本或内容类型不受支持（版本 \(payload.version)，类型 \(payload.contentType)）。"
            )
        }
    }

    nonisolated private static func decodeStudy(_ payload: PartitionPayload) throws -> BernoulliStudy {
        guard payload.contentType == studyContentType, payload.version == version else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        return try JSONDecoder().decode(BernoulliStudy.self, from: Data(payload.bytes))
    }

    nonisolated private static func decodeUniformStudy(_ payload: PartitionPayload) throws -> ContinuousUniformStudy {
        guard payload.contentType == uniformStudyContentType, payload.version == version else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        return try JSONDecoder().decode(ContinuousUniformStudy.self, from: Data(payload.bytes))
    }

    nonisolated private static func decodeNormalStudy(_ payload: PartitionPayload) throws -> NormalStudy {
        guard payload.contentType == normalStudyContentType, payload.version == version else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        return try JSONDecoder().decode(NormalStudy.self, from: Data(payload.bytes))
    }

    nonisolated private static func decodeExponentialStudy(_ payload: PartitionPayload) throws -> ExponentialStudy {
        guard payload.contentType == exponentialStudyContentType, payload.version == version else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        return try JSONDecoder().decode(ExponentialStudy.self, from: Data(payload.bytes))
    }

    nonisolated private static func decodeBinomialStudy(_ payload: PartitionPayload) throws -> BinomialDistribution {
        guard payload.contentType == binomialStudyContentType, payload.version == version else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        return try JSONDecoder().decode(BinomialDistribution.self, from: Data(payload.bytes))
    }

    nonisolated private static func decodePoissonStudy(_ payload: PartitionPayload) throws -> PoissonDistributionStudy {
        guard payload.contentType == poissonStudyContentType, payload.version == version else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        return try JSONDecoder().decode(PoissonDistributionStudy.self, from: Data(payload.bytes))
    }

    nonisolated private static func decodeBinomialSamplingStudy(_ payload: PartitionPayload) throws -> BinomialSamplingStudy {
        guard payload.contentType == binomialSamplingStudyContentType, payload.version == version else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        return try JSONDecoder().decode(BinomialSamplingStudy.self, from: Data(payload.bytes))
    }

    nonisolated private static func decodeLinearRegressionConfiguration(_ payload: PartitionPayload) throws -> SimpleLinearRegressionConfiguration {
        guard payload.contentType == linearRegressionConfigurationContentType, payload.version == version else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        return try JSONDecoder().decode(SimpleLinearRegressionConfiguration.self, from: Data(payload.bytes))
    }

    nonisolated private static func decodeTransform(_ payload: PartitionPayload) throws -> DataTransformPipeline {
        guard payload.contentType == transformContentType, payload.version == version else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        return try JSONDecoder().decode(DataTransformPipeline.self, from: Data(payload.bytes))
    }

    nonisolated private static func decodeLinearSVMModel(_ payload: PartitionPayload) throws -> LinearSVMModelArtifact {
        guard payload.contentType == linearSVMModelContentType, payload.version == version else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        let artifact = try JSONDecoder().decode(LinearSVMModelArtifact.self, from: Data(payload.bytes))
        guard artifact.methodVersion == LinearSVMModel.methodVersion else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        return artifact
    }

    nonisolated private static func decodeLinearSVMExperiment(_ payload: PartitionPayload) throws -> LinearSVMExperimentArtifact {
        guard payload.contentType == linearSVMExperimentContentType, payload.version == version else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        let artifact = try JSONDecoder().decode(LinearSVMExperimentArtifact.self, from: Data(payload.bytes))
        guard artifact.methodVersion == LinearSVMModel.methodVersion else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        return artifact
    }

    nonisolated private static func decodeNeuralNetworkExperiment(_ payload: PartitionPayload) throws -> NeuralBinaryNetworkExperimentArtifact {
        guard payload.contentType == neuralNetworkExperimentContentType, payload.version == version else {
            throw DataDocumentStoreError.unsupportedContent()
        }
        return try JSONDecoder().decode(NeuralBinaryNetworkExperimentArtifact.self, from: Data(payload.bytes))
    }
}

nonisolated private struct LinearSVMModelArtifact: Codable, Sendable {
    let methodVersion: String
    let model: LinearSVMModel

    init(model: LinearSVMModel) {
        methodVersion = LinearSVMModel.methodVersion
        self.model = model
    }
}

nonisolated private struct LinearSVMExperimentArtifact: Codable, Sendable {
    let methodVersion: String
    let record: LinearSVMExperimentRecord

    init(record: LinearSVMExperimentRecord) {
        methodVersion = LinearSVMModel.methodVersion
        self.record = record
    }
}

nonisolated private struct NeuralBinaryNetworkExperimentArtifact: Codable, Sendable {
    let methodVersion: String
    let record: NeuralBinaryNetworkExperimentRecord

    init(record: NeuralBinaryNetworkExperimentRecord) {
        methodVersion = NeuralBinaryNetworkTrainer.algorithmVersion
        self.record = record
    }

    private enum CodingKeys: String, CodingKey { case methodVersion, record }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let methodVersion = try c.decode(String.self, forKey: .methodVersion)
        let record = try c.decode(NeuralBinaryNetworkExperimentRecord.self, forKey: .record)
        guard methodVersion == NeuralBinaryNetworkTrainer.algorithmVersion else {
            throw DecodingError.dataCorruptedError(forKey: .methodVersion, in: c, debugDescription: "Unsupported neural-network algorithm version.")
        }
        self.methodVersion = methodVersion
        self.record = record
    }
}

private enum DataDocumentPublisher {
    static func normalizedURL(_ url: URL) -> URL { url.standardizedFileURL.resolvingSymlinksInPath() }

    nonisolated static func publish<Content: Sendable>(
        _ archive: DocumentSnapshot<[StreamedPartitionPayload]>,
        capture: DocumentSaveCapture<Content>,
        to destination: URL
    ) throws -> DocumentSavePublicationReceipt {
#if canImport(Darwin)
        try publishAtomically(archive, capture: capture, to: destination)
#else
        throw DataDocumentPublishError.unsupportedPlatform
#endif
    }

#if canImport(Darwin)
    private nonisolated static func publishAtomically<Content: Sendable>(
        _ archive: DocumentSnapshot<[StreamedPartitionPayload]>,
        capture: DocumentSaveCapture<Content>,
        to destination: URL
    ) throws -> DocumentSavePublicationReceipt {
        let directory = destination.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            let existing = try EmathicaDocumentArchive.inspect(from: destination)
            guard existing.documentID == capture.snapshot.documentID,
                  existing.revision <= capture.snapshot.revision else {
                throw DataDocumentPublishError.destinationConflict
            }
        }

        let temporary = directory.appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).tmp")
        var temporaryExists = false
        defer {
            if temporaryExists { try? FileManager.default.removeItem(at: temporary) }
        }
        temporaryExists = true
        try EmathicaDocumentArchive.write(archive, to: temporary)

        let fileDescriptor = temporary.path.withCString { Darwin.open($0, O_RDONLY) }
        guard fileDescriptor >= 0 else { throw DataDocumentPublishError.systemCall("open temporary archive", errno) }
        defer { _ = Darwin.close(fileDescriptor) }
        guard Darwin.fsync(fileDescriptor) == 0 else { throw DataDocumentPublishError.systemCall("sync temporary archive", errno) }
        guard Darwin.fcntl(fileDescriptor, F_FULLFSYNC) == 0 else {
            throw DataDocumentPublishError.systemCall("full-sync temporary archive", errno)
        }

        let renameResult = temporary.path.withCString { source in
            destination.path.withCString { target in Darwin.rename(source, target) }
        }
        guard renameResult == 0 else { throw DataDocumentPublishError.systemCall("atomically replace Data document", errno) }
        temporaryExists = false

        let directoryDescriptor = directory.path.withCString { Darwin.open($0, O_RDONLY) }
        guard directoryDescriptor >= 0 else { throw DataDocumentPublishError.publicationUnknown(stage: "opening parent directory", code: errno) }
        defer { _ = Darwin.close(directoryDescriptor) }
        guard Darwin.fsync(directoryDescriptor) == 0 else { throw DataDocumentPublishError.publicationUnknown(stage: "syncing parent directory", code: errno) }

        return DocumentSavePublicationReceipt(
            destination: capture.destination,
            documentID: capture.snapshot.documentID,
            revision: capture.snapshot.revision,
            operationID: capture.operationID,
            status: .published(.fileAndDirectorySynced)
        )
    }
#endif
}

private enum DataDocumentPublishError: Error {
    case destinationConflict
    case systemCall(String, Int32)
    case publicationUnknown(stage: String, code: Int32)
    case unsupportedPlatform
}

extension DataDocumentPublishError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .destinationConflict: "The destination contains a newer or unrelated Data document."
        case let .systemCall(operation, code): "Could not \(operation): \(String(cString: strerror(code)))."
        case let .publicationUnknown(stage, code): "Publication result is unknown while \(stage): \(String(cString: strerror(code)))."
        case .unsupportedPlatform: "Atomic Data document publishing is not supported on this platform."
        }
    }
}
