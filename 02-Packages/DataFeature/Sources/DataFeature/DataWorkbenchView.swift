import Charts
import DataAnalysis
import Foundation
import SwiftUI

public enum DataCSVExportOutcome: Equatable {
    case cancelled
    case completed
    case failed(String)
}

public enum DataCSVFileSelection: Sendable {
    case cancelled
    case selected(data: Data, fileName: String)
    case failed(String)
}

private struct PendingDataCSVExport: Equatable {
    let artifact: CSVExportArtifact
    let scopeName: String
    let defaultFilename: String
}

enum BinomialProbabilityValueFormatting {
    static func string(from probability: Double, logMass: Double) -> String {
        if probability == 0 {
            if logMass.isFinite {
                let logProbability: String
                if abs(logMass) >= 1_000_000 {
                    logProbability = logMass.formatted(.number.notation(.scientific).precision(.significantDigits(4)))
                } else {
                    logProbability = logMass.formatted(.number.precision(.fractionLength(2)))
                }
                return "概率数值下溢（log P = \(logProbability)）"
            }
            if logMass == -.infinity { return "0" }
        }
        if probability < 0.000_001 {
            return probability.formatted(.number.notation(.scientific).precision(.significantDigits(4)))
        }
        return probability.formatted(.number.precision(.significantDigits(6)))
    }
}

private struct CSVImportSession: Identifiable {
    let id = UUID()
    let data: Data
    let fileName: String
    let preview: CSVImportPreview
}

/// Product-facing data table, descriptive statistics, and chart workflow.
/// The host owns committed data and file/document lifecycle; this view emits explicit intents.
public struct DataWorkbenchView: View {
    public let table: DataTable
    public let analysisTable: DataTable
    public let transformPipeline: DataTransformPipeline
    public let transformReceipts: [DataTransformStepReceipt]
    public let groupedNumericSummary: GroupedNumericSummary?
    public let bernoulliStudy: BernoulliStudy?
    public let continuousUniformStudy: ContinuousUniformStudy?
    public let normalStudy: NormalStudy?
    public let exponentialStudy: ExponentialStudy?
    public let binomialStudy: BinomialDistribution?
    public let poissonStudy: PoissonDistributionStudy?
    public let binomialSamplingStudy: BinomialSamplingStudy?
    public let poissonSamplingStudy: PoissonSamplingStudy?
    public let linearRegressionConfiguration: SimpleLinearRegressionConfiguration?
    public let savedLinearSVMModel: LinearSVMModel?
    public let savedLinearSVMExperiment: LinearSVMExperimentRecord?
    public let savedNeuralNetworkExperiment: NeuralBinaryNetworkExperimentRecord?
    public let savedNeuralNetworkFloat32Experiment: NeuralBinaryNetworkFloat32ExperimentRecord?
    public let linearSVMExecutionState: LinearSVMExecutionState
    public let neuralNetworkTrainingState: NeuralBinaryNetworkTrainingViewState
    public let samplingExecutionState: DataSamplingExecutionState
    public let projectedAttentionStudy: ProjectedAttentionStudy?
    public let crossAttentionStudy: CrossAttentionStudy?
    public let crossAttentionResult: CrossAttentionResult?
    public let isEvaluatingCrossAttention: Bool
    public let crossAttentionError: AttentionLessonEvaluationError?
    public let attentionLessonResult: AttentionLessonEvaluationResult?
    public let isEvaluatingAttentionLesson: Bool
    public let attentionLessonError: AttentionLessonEvaluationError?
    /// Optional completed stack result supplied by the host; this view never computes or stores it.
    public let transformerEncoderStackResult: TransformerEncoderStackResult?
    public let isEvaluatingTransformerEncoderStack: Bool
    public let transformerEncoderStackDiagnostic: String?
    public let transformerEncoderDecoderStudy: TransformerEncoderDecoderStudy?
    public let transformerEncoderDecoderResult: TransformerEncoderDecoderResult?
    public let isEvaluatingTransformerEncoderDecoder: Bool
    public let transformerEncoderDecoderDiagnostic: String?
    public let materializationProvenance: DataMaterializationProvenance?
    public let analysisBasisRevision: UInt64?
    public let documentName: String
    public let documentSessionID: UUID
    public let isSaved: Bool
    public let isSaving: Bool
    public let canUndo: Bool
    public let canRedo: Bool
    public let onEdit: (RowID, ColumnID, String) -> String?
    public let onPaste: (RowID, ColumnID, String) -> String?
    public let onCreateTable: () -> Void
    public let onCreateClassificationPracticeTable: () -> Void
    public let onLoadAttentionPracticeTable: () -> Void
    public let onMaterialize: () -> String?
    public let onAddRow: () -> String?
    public let onAddColumn: (String, ColumnKind) -> String?
    public let onRenameColumn: (ColumnID, String) -> String?
    public let onDeleteRow: (RowID) -> String?
    public let onDeleteColumn: (ColumnID) -> String?
    public let onImport: (DataTable) -> String?
    public let onChooseCSV: (@escaping (DataCSVFileSelection) -> Void) -> Void
    public let onOpenDocument: () -> Void
    public let onSaveDocument: () -> Void
    public let onExportCSV: (CSVExportArtifact, String, @escaping (DataCSVExportOutcome) -> Void) -> Void
    public let onUndo: () -> String?
    public let onRedo: () -> String?
    public let onBernoulliStudyChange: (BernoulliStudy) -> String?
    public let onContinuousUniformStudyChange: (ContinuousUniformStudy) -> String?
    public let onNormalStudyChange: (NormalStudy) -> String?
    public let onExponentialStudyChange: (ExponentialStudy) -> String?
    public let onBinomialStudyChange: (BinomialDistribution) -> String?
    public let onPoissonStudyChange: (PoissonDistributionStudy) -> String?
    public let onBinomialSamplingStudyChange: (BinomialSamplingStudy) -> String?
    public let onPoissonSamplingStudyChange: (PoissonSamplingStudy) -> String?
    public let onRunSampling: (DataSamplingExecutionRequest) -> Void
    public let onCancelSampling: () -> Void
    public let onInvalidateSampling: (String?) -> Void
    public let onLinearRegressionConfigurationChange: (SimpleLinearRegressionConfiguration) -> String?
    public let onKeepLinearSVMModel: (LinearSVMModel) -> String?
    public let onRunLinearSVM: (LinearSVMExecutionRequest) -> Void
    public let onCancelLinearSVM: () -> Void
    public let onInvalidateLinearSVM: (String?) -> Void
    public let onKeepLinearSVMExperiment: (LinearSVMExperimentRecord) -> String?
    public let onKeepNeuralNetworkExperiment: (NeuralBinaryNetworkExperimentRecord) -> String?
    public let onStartNeuralNetworkTraining: (NeuralBinaryNetworkSplit, NeuralBinaryNetworkConfiguration) -> Void
    /// Optional profile-aware extension; the original start callback remains available for existing hosts.
    public let onStartNeuralNetworkTrainingWithProfile: ((NeuralBinaryNetworkSplit, NeuralBinaryNetworkConfiguration, NeuralBinaryNetworkTrainingProfile) -> Void)?
    public let onKeepNeuralNetworkFloat32Experiment: (NeuralBinaryNetworkFloat32ExperimentRecord) -> String?
    public let onPauseNeuralNetworkTraining: () -> Void
    public let onCancelNeuralNetworkTraining: () -> Void
    public let onInvalidateNeuralNetworkTraining: () -> Void
    public let onProjectedAttentionStudyChange: (ProjectedAttentionStudy) -> String?
    public let onCrossAttentionStudyChange: (CrossAttentionStudy) -> String?
    public let onEvaluateAttentionLesson: (AttentionLessonRequest) -> Void
    public let onCancelAttentionLessonEvaluation: () -> Void
    /// Reports a requested zero-based query row so the host can update the supplied stack result.
    public let onSelectTransformerEncoderStackQueryRow: ((Int) -> Void)?
    public let onEvaluateTransformerEncoderStack: () -> Void
    public let onCancelTransformerEncoderStackEvaluation: () -> Void
    public let onSaveTransformerEncoderDecoderStudy: (TransformerEncoderDecoderStudy) -> String?
    public let onEvaluateTransformerEncoderDecoder: () -> Void
    public let onCancelTransformerEncoderDecoder: () -> Void
    public let onAddCategoryFilter: (ColumnID, String) -> String?
    public let onAddTextFilter: (ColumnID, String) -> String?
    public let onAddNumericRangeFilter: (ColumnID, Double, Double) -> String?
    public let onAddValidValueFilter: (ColumnID) -> String?
    public let onAddMissingNumberReplacement: (ColumnID, Double) -> String?
    public let onAddMissingCategoryReplacement: (ColumnID, String) -> String?
    public let onAddMissingTextReplacement: (ColumnID, String) -> String?
    public let onAddTextNormalization: (ColumnID, TextNormalizationMode) -> String?
    public let onAddColumnProjection: ([ColumnID]) -> String?
    public let onAddComputedNumericColumn: (String, DataExpression) -> String?
    public let onUpdateComputedNumericColumn: (Int, String, DataExpression) -> String?
    public let onAddGroupedNumericSummary: (ColumnID, ColumnID, MissingValuePolicy, VarianceConvention) -> String?
    public let onRemoveTransformStep: (Int) -> String?
    public let onMoveTransformStep: (Int, Int) -> String?
    public let onClearTransformPipeline: () -> String?

    @State private var selectedStatisticsColumn: ColumnID?
    @State private var selectedCategoryColumn: ColumnID?
    @State private var filterColumn: ColumnID?
    @State private var filterValue = ""
    @State private var textFilterColumn: ColumnID?
    @State private var textFilterValue = ""
    @State private var numericFilterColumn: ColumnID?
    @State private var numericFilterMinimum = ""
    @State private var numericFilterMaximum = ""
    @State private var validValueFilterColumn: ColumnID?
    @State private var missingReplacementColumn: ColumnID?
    @State private var missingReplacementValue = "0"
    @State private var calculatedColumnName = "计算列"
    @State private var calculatedExpression: DataExpression = .number("0")
    @State private var editingComputedColumnStepIndex: Int?
    @State private var missingCategoryReplacementColumn: ColumnID?
    @State private var missingCategoryReplacementValue = ""
    @State private var missingTextReplacementColumn: ColumnID?
    @State private var missingTextReplacementValue = ""
    @State private var textNormalizationColumn: ColumnID?
    @State private var textNormalizationMode: TextNormalizationMode = .trimWhitespace
    @State private var projectedColumnIDs: Set<ColumnID> = []
    @State private var groupedCategoryColumnID: ColumnID?
    @State private var groupedNumericColumnID: ColumnID?
    @State private var viewSortColumnRawValue = ""
    @State private var viewSortDirection: DataViewSortDirection = .ascending
    @State private var tablePageIndex = 0
    @State private var missingPolicy: MissingValuePolicy = .excludeRows
    @State private var histogramBinCount = 12
    @State private var varianceConvention: VarianceConvention = .population
    @State private var statisticsConfidenceLevel: NormalMeanConfidenceLevel = .ninetyFive
    @State private var pearsonConfidenceLevel: MeanConfidenceLevel = .ninetyFive
    @State private var xColumn: ColumnID?
    @State private var yColumn: ColumnID?
    @State private var csvImportSession: CSVImportSession?
    @State private var csvColumnKinds: [String: CSVImportColumnKind] = [:]
    @State private var csvImportStatus: String?
    @State private var addColumnPresented = false
    @State private var newColumnName = "Column 1"
    @State private var newColumnKind: ColumnKind = .number
    @State private var editingColumnID: ColumnID?
    @State private var addColumnDiagnostic: String?
    @State private var pendingDeletion: PendingTableDeletion?
    @State private var deleteConfirmationPresented = false
    @State private var diagnostic: String?
    @State private var isMaterializeConfirmationPresented = false
    @State private var pendingCSVExport: PendingDataCSVExport?
    @State private var isCSVExportConfirmationPresented = false
    @State private var csvExportStatus: String?
    @State private var bernoulliProbability: String
    @State private var bernoulliSampleCount: String
    @State private var bernoulliSeed: String
    @State private var bernoulliConfidenceLevel: WilsonConfidenceLevel
    @State private var bernoulliResult: BernoulliSampleResult?
    @State private var bernoulliDiagnostic: String?
    @State private var binomialPMFFirstSuccess: Int?
    @State private var binomialTrialCount: String
    @State private var binomialProbability: String
    @State private var binomialSelectedSuccesses: String
    @State private var standaloneBinomialPMFFirstSuccess: Int?
    @State private var binomialDiagnostic: String?
    @State private var binomialSampleCount: String
    @State private var binomialSeed: String
    @State private var binomialSamplingResult: BinomialSampleResult?
    @State private var binomialSamplingDiagnostic: String?
    @State private var binomialSamplingProgress: BinomialSamplingProgress?
    @State private var uniformLowerBound: String
    @State private var uniformUpperBound: String
    @State private var uniformSampleCount: String
    @State private var uniformSeed: String
    @State private var uniformResult: ContinuousUniformSampleResult?
    @State private var uniformIntervalLower: String
    @State private var uniformIntervalUpper: String
    @State private var uniformDiagnostic: String?
    @State private var normalMean: String
    @State private var normalStandardDeviation: String
    @State private var normalSampleCount: String
    @State private var normalSeed: String
    @State private var normalMeanConfidenceLevel: NormalMeanConfidenceLevel
    @State private var normalIntervalLower: String
    @State private var normalIntervalUpper: String
    @State private var normalResult: NormalSampleResult?
    @State private var normalDiagnostic: String?
    @State private var exponentialRate: String
    @State private var exponentialSampleCount: String
    @State private var exponentialSeed: String
    @State private var exponentialRateConfidenceLevel: MeanConfidenceLevel
    @State private var exponentialIntervalLower: String
    @State private var exponentialIntervalUpper: String
    @State private var exponentialDiagnostic: String?
    @State private var exponentialResult: ExponentialSampleResult?

    public init(
        table: DataTable,
        documentName: String,
        documentSessionID: UUID,
        isSaved: Bool,
        isSaving: Bool = false,
        canUndo: Bool = false,
        canRedo: Bool = false,
        bernoulliStudy: BernoulliStudy? = nil,
        continuousUniformStudy: ContinuousUniformStudy? = nil,
        normalStudy: NormalStudy? = nil,
        exponentialStudy: ExponentialStudy? = nil,
        binomialStudy: BinomialDistribution? = nil,
        poissonStudy: PoissonDistributionStudy? = nil,
        binomialSamplingStudy: BinomialSamplingStudy? = nil,
        poissonSamplingStudy: PoissonSamplingStudy? = nil,
        linearRegressionConfiguration: SimpleLinearRegressionConfiguration? = nil,
        savedLinearSVMModel: LinearSVMModel? = nil,
        savedLinearSVMExperiment: LinearSVMExperimentRecord? = nil,
        savedNeuralNetworkExperiment: NeuralBinaryNetworkExperimentRecord? = nil,
        savedNeuralNetworkFloat32Experiment: NeuralBinaryNetworkFloat32ExperimentRecord? = nil,
        linearSVMExecutionState: LinearSVMExecutionState = LinearSVMExecutionState(),
        neuralNetworkTrainingState: NeuralBinaryNetworkTrainingViewState = NeuralBinaryNetworkTrainingViewState(),
        samplingExecutionState: DataSamplingExecutionState = DataSamplingExecutionState(),
        projectedAttentionStudy: ProjectedAttentionStudy? = nil,
        crossAttentionStudy: CrossAttentionStudy? = nil,
        crossAttentionResult: CrossAttentionResult? = nil,
        isEvaluatingCrossAttention: Bool = false,
        crossAttentionError: AttentionLessonEvaluationError? = nil,
        attentionLessonResult: AttentionLessonEvaluationResult? = nil,
        isEvaluatingAttentionLesson: Bool = false,
        attentionLessonError: AttentionLessonEvaluationError? = nil,
        transformerEncoderStackResult: TransformerEncoderStackResult? = nil,
        isEvaluatingTransformerEncoderStack: Bool = false,
        transformerEncoderStackDiagnostic: String? = nil,
        transformerEncoderDecoderStudy: TransformerEncoderDecoderStudy? = nil,
        transformerEncoderDecoderResult: TransformerEncoderDecoderResult? = nil,
        isEvaluatingTransformerEncoderDecoder: Bool = false,
        transformerEncoderDecoderDiagnostic: String? = nil,
        materializationProvenance: DataMaterializationProvenance? = nil,
        analysisBasisRevision: UInt64? = nil,
        analysisTable: DataTable? = nil,
        transformPipeline: DataTransformPipeline = DataTransformPipeline(),
        transformReceipts: [DataTransformStepReceipt] = [],
        groupedNumericSummary: GroupedNumericSummary? = nil,
        onEdit: @escaping (RowID, ColumnID, String) -> String?,
        onPaste: @escaping (RowID, ColumnID, String) -> String? = { _, _, _ in nil },
        onCreateTable: @escaping () -> Void,
        onCreateClassificationPracticeTable: @escaping () -> Void = {},
        onLoadAttentionPracticeTable: @escaping () -> Void = {},
        onMaterialize: @escaping () -> String? = { nil },
        onAddRow: @escaping () -> String?,
        onAddColumn: @escaping (String, ColumnKind) -> String?,
        onRenameColumn: @escaping (ColumnID, String) -> String?,
        onDeleteRow: @escaping (RowID) -> String?,
        onDeleteColumn: @escaping (ColumnID) -> String?,
        onImport: @escaping (DataTable) -> String?,
        onChooseCSV: @escaping (@escaping (DataCSVFileSelection) -> Void) -> Void = { completion in completion(.cancelled) },
        onOpenDocument: @escaping () -> Void,
        onSaveDocument: @escaping () -> Void,
        onExportCSV: @escaping (CSVExportArtifact, String, @escaping (DataCSVExportOutcome) -> Void) -> Void = { _, _, completion in completion(.cancelled) },
        onUndo: @escaping () -> String? = { nil },
        onRedo: @escaping () -> String? = { nil },
        onBernoulliStudyChange: @escaping (BernoulliStudy) -> String? = { _ in nil },
        onContinuousUniformStudyChange: @escaping (ContinuousUniformStudy) -> String? = { _ in nil },
        onNormalStudyChange: @escaping (NormalStudy) -> String? = { _ in nil },
        onExponentialStudyChange: @escaping (ExponentialStudy) -> String? = { _ in nil },
        onBinomialStudyChange: @escaping (BinomialDistribution) -> String? = { _ in nil },
        onPoissonStudyChange: @escaping (PoissonDistributionStudy) -> String? = { _ in nil },
        onBinomialSamplingStudyChange: @escaping (BinomialSamplingStudy) -> String? = { _ in nil },
        onPoissonSamplingStudyChange: @escaping (PoissonSamplingStudy) -> String? = { _ in nil },
        onRunSampling: @escaping (DataSamplingExecutionRequest) -> Void = { _ in },
        onCancelSampling: @escaping () -> Void = {},
        onInvalidateSampling: @escaping (String?) -> Void = { _ in },
        onLinearRegressionConfigurationChange: @escaping (SimpleLinearRegressionConfiguration) -> String? = { _ in nil },
        onKeepLinearSVMModel: @escaping (LinearSVMModel) -> String? = { _ in nil },
        onRunLinearSVM: @escaping (LinearSVMExecutionRequest) -> Void = { _ in },
        onCancelLinearSVM: @escaping () -> Void = {},
        onInvalidateLinearSVM: @escaping (String?) -> Void = { _ in },
        onKeepLinearSVMExperiment: @escaping (LinearSVMExperimentRecord) -> String? = { _ in nil },
        onKeepNeuralNetworkExperiment: @escaping (NeuralBinaryNetworkExperimentRecord) -> String? = { _ in nil },
        onStartNeuralNetworkTraining: @escaping (NeuralBinaryNetworkSplit, NeuralBinaryNetworkConfiguration) -> Void = { _, _ in },
        onStartNeuralNetworkTrainingWithProfile: ((NeuralBinaryNetworkSplit, NeuralBinaryNetworkConfiguration, NeuralBinaryNetworkTrainingProfile) -> Void)? = nil,
        onKeepNeuralNetworkFloat32Experiment: @escaping (NeuralBinaryNetworkFloat32ExperimentRecord) -> String? = { _ in nil },
        onPauseNeuralNetworkTraining: @escaping () -> Void = {},
        onCancelNeuralNetworkTraining: @escaping () -> Void = {},
        onInvalidateNeuralNetworkTraining: @escaping () -> Void = {},
        onProjectedAttentionStudyChange: @escaping (ProjectedAttentionStudy) -> String? = { _ in nil },
        onCrossAttentionStudyChange: @escaping (CrossAttentionStudy) -> String? = { _ in nil },
        onEvaluateAttentionLesson: @escaping (AttentionLessonRequest) -> Void = { _ in },
        onCancelAttentionLessonEvaluation: @escaping () -> Void = {},
        onSelectTransformerEncoderStackQueryRow: ((Int) -> Void)? = nil,
        onEvaluateTransformerEncoderStack: @escaping () -> Void = {},
        onCancelTransformerEncoderStackEvaluation: @escaping () -> Void = {},
        onSaveTransformerEncoderDecoderStudy: @escaping (TransformerEncoderDecoderStudy) -> String? = { _ in nil },
        onEvaluateTransformerEncoderDecoder: @escaping () -> Void = {},
        onCancelTransformerEncoderDecoder: @escaping () -> Void = {},
        onAddCategoryFilter: @escaping (ColumnID, String) -> String? = { _, _ in nil },
        onAddTextFilter: @escaping (ColumnID, String) -> String? = { _, _ in nil },
        onAddNumericRangeFilter: @escaping (ColumnID, Double, Double) -> String? = { _, _, _ in nil },
        onAddValidValueFilter: @escaping (ColumnID) -> String? = { _ in nil },
        onAddMissingNumberReplacement: @escaping (ColumnID, Double) -> String? = { _, _ in nil },
        onAddMissingCategoryReplacement: @escaping (ColumnID, String) -> String? = { _, _ in nil },
        onAddMissingTextReplacement: @escaping (ColumnID, String) -> String? = { _, _ in nil },
        onAddTextNormalization: @escaping (ColumnID, TextNormalizationMode) -> String? = { _, _ in nil },
        onAddColumnProjection: @escaping ([ColumnID]) -> String? = { _ in nil },
        onAddComputedNumericColumn: @escaping (String, DataExpression) -> String? = { _, _ in nil },
        onUpdateComputedNumericColumn: @escaping (Int, String, DataExpression) -> String? = { _, _, _ in nil },
        onAddGroupedNumericSummary: @escaping (ColumnID, ColumnID, MissingValuePolicy, VarianceConvention) -> String? = { _, _, _, _ in nil },
        onRemoveTransformStep: @escaping (Int) -> String? = { _ in nil },
        onMoveTransformStep: @escaping (Int, Int) -> String? = { _, _ in nil },
        onClearTransformPipeline: @escaping () -> String? = { nil }
    ) {
        self.table = table
        self.analysisTable = analysisTable ?? table
        self.transformPipeline = transformPipeline
        self.transformReceipts = transformReceipts
        self.groupedNumericSummary = groupedNumericSummary
        self.bernoulliStudy = bernoulliStudy
        self.continuousUniformStudy = continuousUniformStudy
        self.normalStudy = normalStudy
        self.exponentialStudy = exponentialStudy
        self.binomialStudy = binomialStudy
        self.poissonStudy = poissonStudy
        self.binomialSamplingStudy = binomialSamplingStudy
        self.poissonSamplingStudy = poissonSamplingStudy
        self.linearRegressionConfiguration = linearRegressionConfiguration
        self.savedLinearSVMModel = savedLinearSVMModel
        self.savedLinearSVMExperiment = savedLinearSVMExperiment
        self.savedNeuralNetworkExperiment = savedNeuralNetworkExperiment
        self.savedNeuralNetworkFloat32Experiment = savedNeuralNetworkFloat32Experiment
        self.linearSVMExecutionState = linearSVMExecutionState
        self.neuralNetworkTrainingState = neuralNetworkTrainingState
        self.samplingExecutionState = samplingExecutionState
        self.projectedAttentionStudy = projectedAttentionStudy
        self.crossAttentionStudy = crossAttentionStudy
        self.crossAttentionResult = crossAttentionResult
        self.isEvaluatingCrossAttention = isEvaluatingCrossAttention
        self.crossAttentionError = crossAttentionError
        self.attentionLessonResult = attentionLessonResult
        self.isEvaluatingAttentionLesson = isEvaluatingAttentionLesson
        self.attentionLessonError = attentionLessonError
        self.transformerEncoderStackResult = transformerEncoderStackResult
        self.isEvaluatingTransformerEncoderStack = isEvaluatingTransformerEncoderStack
        self.transformerEncoderStackDiagnostic = transformerEncoderStackDiagnostic
        self.transformerEncoderDecoderStudy = transformerEncoderDecoderStudy
        self.transformerEncoderDecoderResult = transformerEncoderDecoderResult
        self.isEvaluatingTransformerEncoderDecoder = isEvaluatingTransformerEncoderDecoder
        self.transformerEncoderDecoderDiagnostic = transformerEncoderDecoderDiagnostic
        self.materializationProvenance = materializationProvenance
        self.analysisBasisRevision = analysisBasisRevision
        self.documentName = documentName
        self.documentSessionID = documentSessionID
        self.isSaved = isSaved
        self.isSaving = isSaving
        self.canUndo = canUndo
        self.canRedo = canRedo
        self.onEdit = onEdit
        self.onPaste = onPaste
        self.onCreateTable = onCreateTable
        self.onCreateClassificationPracticeTable = onCreateClassificationPracticeTable
        self.onLoadAttentionPracticeTable = onLoadAttentionPracticeTable
        self.onMaterialize = onMaterialize
        self.onAddRow = onAddRow
        self.onAddColumn = onAddColumn
        self.onRenameColumn = onRenameColumn
        self.onDeleteRow = onDeleteRow
        self.onDeleteColumn = onDeleteColumn
        self.onImport = onImport
        self.onChooseCSV = onChooseCSV
        self.onOpenDocument = onOpenDocument
        self.onSaveDocument = onSaveDocument
        self.onExportCSV = onExportCSV
        self.onUndo = onUndo
        self.onRedo = onRedo
        self.onBernoulliStudyChange = onBernoulliStudyChange
        self.onContinuousUniformStudyChange = onContinuousUniformStudyChange
        self.onNormalStudyChange = onNormalStudyChange
        self.onExponentialStudyChange = onExponentialStudyChange
        self.onBinomialStudyChange = onBinomialStudyChange
        self.onPoissonStudyChange = onPoissonStudyChange
        self.onBinomialSamplingStudyChange = onBinomialSamplingStudyChange
        self.onPoissonSamplingStudyChange = onPoissonSamplingStudyChange
        self.onRunSampling = onRunSampling
        self.onCancelSampling = onCancelSampling
        self.onInvalidateSampling = onInvalidateSampling
        self.onLinearRegressionConfigurationChange = onLinearRegressionConfigurationChange
        self.onKeepLinearSVMModel = onKeepLinearSVMModel
        self.onRunLinearSVM = onRunLinearSVM
        self.onCancelLinearSVM = onCancelLinearSVM
        self.onInvalidateLinearSVM = onInvalidateLinearSVM
        self.onKeepLinearSVMExperiment = onKeepLinearSVMExperiment
        self.onKeepNeuralNetworkExperiment = onKeepNeuralNetworkExperiment
        self.onStartNeuralNetworkTraining = onStartNeuralNetworkTraining
        self.onStartNeuralNetworkTrainingWithProfile = onStartNeuralNetworkTrainingWithProfile
        self.onKeepNeuralNetworkFloat32Experiment = onKeepNeuralNetworkFloat32Experiment
        self.onPauseNeuralNetworkTraining = onPauseNeuralNetworkTraining
        self.onCancelNeuralNetworkTraining = onCancelNeuralNetworkTraining
        self.onInvalidateNeuralNetworkTraining = onInvalidateNeuralNetworkTraining
        self.onProjectedAttentionStudyChange = onProjectedAttentionStudyChange
        self.onCrossAttentionStudyChange = onCrossAttentionStudyChange
        self.onEvaluateAttentionLesson = onEvaluateAttentionLesson
        self.onCancelAttentionLessonEvaluation = onCancelAttentionLessonEvaluation
        self.onSelectTransformerEncoderStackQueryRow = onSelectTransformerEncoderStackQueryRow
        self.onEvaluateTransformerEncoderStack = onEvaluateTransformerEncoderStack
        self.onCancelTransformerEncoderStackEvaluation = onCancelTransformerEncoderStackEvaluation
        self.onSaveTransformerEncoderDecoderStudy = onSaveTransformerEncoderDecoderStudy
        self.onEvaluateTransformerEncoderDecoder = onEvaluateTransformerEncoderDecoder
        self.onCancelTransformerEncoderDecoder = onCancelTransformerEncoderDecoder
        self.onAddCategoryFilter = onAddCategoryFilter
        self.onAddTextFilter = onAddTextFilter
        self.onAddNumericRangeFilter = onAddNumericRangeFilter
        self.onAddValidValueFilter = onAddValidValueFilter
        self.onAddMissingNumberReplacement = onAddMissingNumberReplacement
        self.onAddMissingCategoryReplacement = onAddMissingCategoryReplacement
        self.onAddMissingTextReplacement = onAddMissingTextReplacement
        self.onAddTextNormalization = onAddTextNormalization
        self.onAddColumnProjection = onAddColumnProjection
        self.onAddComputedNumericColumn = onAddComputedNumericColumn
        self.onUpdateComputedNumericColumn = onUpdateComputedNumericColumn
        self.onAddGroupedNumericSummary = onAddGroupedNumericSummary
        self.onRemoveTransformStep = onRemoveTransformStep
        self.onMoveTransformStep = onMoveTransformStep
        self.onClearTransformPipeline = onClearTransformPipeline
        _bernoulliProbability = State(initialValue: bernoulliStudy.map { String($0.distribution.probabilityOfSuccess) } ?? "0.5")
        _bernoulliSampleCount = State(initialValue: bernoulliStudy.map { String($0.sampleCount) } ?? "1000")
        _bernoulliSeed = State(initialValue: bernoulliStudy.map { String($0.seed) } ?? "1")
        _bernoulliConfidenceLevel = State(initialValue: bernoulliStudy?.confidenceLevel ?? .ninetyFive)
        _bernoulliResult = State(initialValue: bernoulliStudy?.result)
        _uniformLowerBound = State(initialValue: continuousUniformStudy.map { String($0.distribution.lowerBound) } ?? "0")
        _uniformUpperBound = State(initialValue: continuousUniformStudy.map { String($0.distribution.upperBound) } ?? "1")
        _uniformSampleCount = State(initialValue: continuousUniformStudy.map { String($0.sampleCount) } ?? "1000")
        _uniformSeed = State(initialValue: continuousUniformStudy.map { String($0.seed) } ?? "1")
        _uniformResult = State(initialValue: continuousUniformStudy?.result)
        _uniformIntervalLower = State(initialValue: continuousUniformStudy.map { String($0.distribution.lowerBound + $0.distribution.width / 4) } ?? "0.25")
        _uniformIntervalUpper = State(initialValue: continuousUniformStudy.map { String($0.distribution.lowerBound + $0.distribution.width * 3 / 4) } ?? "0.75")
        _normalMean = State(initialValue: String(normalStudy?.distribution.mean ?? 0))
        _normalStandardDeviation = State(initialValue: String(normalStudy?.distribution.standardDeviation ?? 1))
        _normalSampleCount = State(initialValue: String(normalStudy?.sampleCount ?? 1_000))
        _normalSeed = State(initialValue: String(normalStudy?.seed ?? 1))
        _normalMeanConfidenceLevel = State(initialValue: normalStudy?.meanConfidenceLevel ?? .ninetyFive)
        _normalIntervalLower = State(initialValue: String((normalStudy?.distribution.mean ?? 0) - (normalStudy?.distribution.standardDeviation ?? 1)))
        _normalIntervalUpper = State(initialValue: String((normalStudy?.distribution.mean ?? 0) + (normalStudy?.distribution.standardDeviation ?? 1)))
        _normalResult = State(initialValue: normalStudy?.result)
        _exponentialRate = State(initialValue: String(exponentialStudy?.distribution.rate ?? 1))
        _exponentialSampleCount = State(initialValue: String(exponentialStudy?.sampleCount ?? 1_000))
        _exponentialSeed = State(initialValue: String(exponentialStudy?.seed ?? 1))
        _exponentialRateConfidenceLevel = State(initialValue: exponentialStudy?.rateConfidenceLevel ?? .ninetyFive)
        _exponentialIntervalLower = State(initialValue: "0")
        _exponentialIntervalUpper = State(initialValue: "1")
        _exponentialResult = State(initialValue: exponentialStudy?.result)
        _binomialTrialCount = State(initialValue: String(binomialStudy?.trialCount ?? 10))
        _binomialProbability = State(initialValue: String(binomialStudy?.probabilityOfSuccess ?? 0.5))
        _binomialSelectedSuccesses = State(initialValue: "0")
        _standaloneBinomialPMFFirstSuccess = State(initialValue: nil)
        _binomialSampleCount = State(initialValue: String(binomialSamplingStudy?.sampleCount ?? 1_000))
        _binomialSeed = State(initialValue: String(binomialSamplingStudy?.seed ?? 1))
        _binomialSamplingResult = State(initialValue: binomialSamplingStudy?.result)
    }

    private var numericColumns: [DataColumn] { table.columns.filter { $0.kind == .number } }
    private var categoryColumns: [DataColumn] { table.columns.filter { $0.kind == .category } }
    private var textColumns: [DataColumn] { table.columns.filter { $0.kind == .text } }
    private var analysisNumericColumns: [DataColumn] { analysisTable.columns.filter { $0.kind == .number } }
    private var analysisCategoryColumns: [DataColumn] { analysisTable.columns.filter { $0.kind == .category } }
    private var hasBinaryClassificationTarget: Bool {
        analysisCategoryColumns.contains { column in
            let labels = Set(column.cells.compactMap { cell -> String? in
                guard case let .category(value) = cell else { return nil }
                return value
            })
            return labels.count == 2 && labels.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }
    private var analysisTextColumns: [DataColumn] { analysisTable.columns.filter { $0.kind == .text } }
    private var hasGroupedSummary: Bool {
        transformPipeline.steps.contains { if case .groupedNumericSummary = $0 { true } else { false } }
    }
    private var hasTerminalTransform: Bool { hasGroupedSummary || hasComputedColumn }
    private var hasComputedColumn: Bool {
        transformPipeline.steps.contains { if case .computedNumericColumn = $0 { true } else { false } }
    }

    private var viewSortColumn: DataColumn? {
        guard !viewSortColumnRawValue.isEmpty else { return nil }
        return table.columns.first { $0.id.rawValue == viewSortColumnRawValue }
    }

    private var displayRows: [DataViewRow] {
        DataViewSorting.rows(in: table, by: viewSortColumn?.id, direction: viewSortDirection)
    }

    public var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if let diagnostic {
                Label(diagnostic, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("data-diagnostic")
            }
            if let csvImportStatus {
                Label(
                    csvImportStatus,
                    systemImage: csvImportStatus.contains("无效") ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
                )
                    .foregroundStyle(csvImportStatus.contains("无效") ? .orange : .green)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("data-import-status")
            }
            if let csvExportStatus {
                Label(csvExportStatus, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("data-export-status")
            }
            HStack(spacing: 0) {
                tablePanel
                Divider()
                analysisPanel.frame(width: 340)
            }
        }
        .navigationTitle("Data · \(documentName)")
        .onChange(of: samplingExecutionState) { _, state in
            applySamplingExecutionState(state)
        }
        .confirmationDialog(
            "导出 CSV？",
            isPresented: $isCSVExportConfirmationPresented,
            titleVisibility: .visible,
            presenting: pendingCSVExport
        ) { pending in
            Button("导出 CSV") { finishCSVExport(pending) }
            Button("取消", role: .cancel) { pendingCSVExport = nil }
        } message: { pending in
            Text(csvLossDisclosure(for: pending))
        }
        .confirmationDialog("将分析样本生成新文档？", isPresented: $isMaterializeConfirmationPresented) {
            Button("新建文档") { diagnostic = onMaterialize() }
            Button("取消", role: .cancel) { }
        } message: {
            Text("当前工作区将切换到一张独立的新表。来源表和分析步骤会作为来源记录保存；已有来源文件保持不变。新文档尚未保存。")
        }
        .sheet(item: $csvImportSession, onDismiss: {
            csvColumnKinds = [:]
        }) { session in
            CSVImportSchemaSheet(
                fileName: session.fileName,
                preview: session.preview,
                columnKinds: $csvColumnKinds,
                onImport: importSelectedCSV,
                onCancel: cancelCSVImport
            )
        }
        .sheet(isPresented: $addColumnPresented) {
            columnEditorSheet
        }
        .confirmationDialog("删除数据？", isPresented: $deleteConfirmationPresented) {
            if let pendingDeletion {
                Button(pendingDeletion.actionTitle, role: .destructive) {
                    switch pendingDeletion {
                    case let .row(id): diagnostic = onDeleteRow(id)
                    case let .column(id): diagnostic = onDeleteColumn(id)
                    }
                    self.pendingDeletion = nil
                }
            }
            Button("取消", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text(pendingDeletion?.message ?? "")
        }
        .onChange(of: documentSessionID) { _, _ in
            tablePageIndex = 0
        }
        .onChange(of: table.rowIDs.count) { _, _ in
            tablePageIndex = 0
        }
        .onChange(of: viewSortColumnRawValue) { _, _ in
            tablePageIndex = 0
        }
        .onChange(of: viewSortDirection) { _, _ in
            tablePageIndex = 0
        }
        .onChange(of: table.columns.map { "\($0.id.rawValue):\($0.kind.rawValue)" }) { _, _ in
            normalizeSelections(resetProjectionSelection: true)
        }
        .onChange(of: analysisTable.columns.map { "\($0.id.rawValue):\($0.kind.rawValue)" }) { _, _ in
            normalizeSelections()
        }
        .onChange(of: documentName) { _, _ in
            viewSortColumnRawValue = ""
            restoreBernoulliStudy(bernoulliStudy)
            cancelContinuousUniformSampling()
            cancelNormalSampling()
            cancelExponentialSampling()
            restoreContinuousUniformStudy(continuousUniformStudy)
            restoreNormalStudy(normalStudy)
            restoreExponentialStudy(exponentialStudy)
            restoreBinomialStudy(binomialStudy)
            cancelBinomialSampling()
            restoreBinomialSamplingStudy(binomialSamplingStudy)
        }
        .onChange(of: bernoulliStudy) { _, newValue in restoreBernoulliStudy(newValue) }
        .onChange(of: continuousUniformStudy) { oldValue, newValue in
            restoreContinuousUniformStudy(newValue, resetInterval: oldValue?.distribution != newValue?.distribution)
        }
        .onChange(of: normalStudy) { oldValue, newValue in
            restoreNormalStudy(newValue, resetInterval: oldValue?.distribution != newValue?.distribution)
        }
        .onChange(of: exponentialStudy) { _, newValue in restoreExponentialStudy(newValue) }
        .onChange(of: binomialStudy) { _, newValue in restoreBinomialStudy(newValue) }
        .onChange(of: binomialSamplingStudy) { _, newValue in restoreBinomialSamplingStudy(newValue) }
        .onChange(of: exponentialRateConfidenceLevel) { oldValue, newValue in
            guard oldValue != newValue, let study = exponentialStudy,
                  study.rateConfidenceLevel != newValue, !isExponentialSampling else { return }
            do {
                if let error = onExponentialStudyChange(try study.settingRateConfidenceLevel(newValue)) {
                    exponentialDiagnostic = "Could not save confidence level: \(error)"
                }
            } catch {
                exponentialDiagnostic = "Could not update confidence level: \(error)"
            }
        }
        .onChange(of: normalMeanConfidenceLevel) { oldValue, newValue in
            guard oldValue != newValue, let study = normalStudy,
                  study.meanConfidenceLevel != newValue, !isNormalSampling else { return }
            do {
                if let error = onNormalStudyChange(try study.settingMeanConfidenceLevel(newValue)) {
                    normalDiagnostic = "Could not save confidence level: \(error)"
                }
            } catch {
                normalDiagnostic = "Could not update confidence level: \(error)"
            }
        }
        .onAppear {
            normalizeSelections(resetProjectionSelection: true)
            restoreBernoulliStudy(bernoulliStudy)
            restoreContinuousUniformStudy(continuousUniformStudy, resetInterval: true)
            restoreNormalStudy(normalStudy, resetInterval: true)
            restoreExponentialStudy(exponentialStudy)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Button("新建表格", systemImage: "tablecells") { onCreateTable() }
                .accessibilityIdentifier("data-new-table")
            Button("导入 CSV", systemImage: "square.and.arrow.down", action: requestCSVSelection)
                .accessibilityIdentifier("data-import-csv")
            Button("打开…", systemImage: "folder") { onOpenDocument() }
                .accessibilityIdentifier("data-open-document")
            Button("撤销", systemImage: "arrow.uturn.backward") {
                diagnostic = onUndo()
            }
            .disabled(!canUndo || isSaving)
            .accessibilityIdentifier("data-undo")
            Button("重做", systemImage: "arrow.uturn.forward") {
                diagnostic = onRedo()
            }
            .disabled(!canRedo || isSaving)
            .accessibilityIdentifier("data-redo")
            Button(isSaving ? "正在保存…" : "保存…", systemImage: "square.and.arrow.down.fill") { onSaveDocument() }
                .disabled(table.columns.isEmpty || isSaving)
                .accessibilityIdentifier("data-save-document")
            Menu("导出 CSV…", systemImage: "square.and.arrow.up") {
                Button("作者表…") {
                    prepareCSVExport(table, scopeName: "作者表", suffix: "data")
                }
                Button("当前分析样本…") {
                    prepareCSVExport(analysisTable, scopeName: "当前分析样本", suffix: "analysis")
                }
            }
            .disabled(table.columns.isEmpty)
            .accessibilityIdentifier("data-export-csv")
            Spacer()
            Text(isSaving ? "正在保存…" : (isSaved ? "已保存" : "有未保存的更改"))
                .font(.caption)
                .foregroundStyle(isSaved || isSaving ? Color.secondary : Color.orange)
                .accessibilityIdentifier("data-save-state")
        }
        .padding(12)
    }

    private func prepareCSVExport(_ source: DataTable, scopeName: String, suffix: String) {
        pendingCSVExport = PendingDataCSVExport(
            artifact: CSVExporter.export(source),
            scopeName: scopeName,
            defaultFilename: "\(documentName)-\(suffix).csv"
        )
        csvExportStatus = nil
        diagnostic = nil
        isCSVExportConfirmationPresented = true
    }

    private func finishCSVExport(_ pending: PendingDataCSVExport) {
        pendingCSVExport = nil
        isCSVExportConfirmationPresented = false
        Task { @MainActor in
            await Task.yield()
            onExportCSV(pending.artifact, pending.defaultFilename) { outcome in
                Task { @MainActor in
                    switch outcome {
                    case .cancelled:
                        break
                    case .completed:
                        csvExportStatus = "已将\(pending.scopeName)导出为 CSV。"
                    case .failed(let message):
                        diagnostic = message
                    }
                }
            }
        }
    }

    private func csvLossDisclosure(for pending: PendingDataCSVExport) -> String {
        var losses = [
            "\(pending.scopeName)将仅导出单元格内容，不包含行列身份和列类型。",
            "缺失单元格将导出为空字段；无效单元格保留原始文本，但不保留无效状态。",
            "空文本与缺失值无法区分；Study 设置和分析步骤不会包含在导出文件中。"
        ]
        if pending.artifact.losses.contains(.columnKindsNotEncoded) {
            losses.append("CSV 无法作为无损 eMathica 文档重新打开。")
        }
        return losses.joined(separator: " ")
    }

    private var tablePanel: some View {
        let rowsPerPage = 100
        let sortedRows = displayRows
        let pageCount = max(1, (sortedRows.count + rowsPerPage - 1) / rowsPerPage)
        let currentPage = min(tablePageIndex, pageCount - 1)
        let pageStart = min(currentPage * rowsPerPage, max(sortedRows.count - 1, 0))
        let pageEnd = min(pageStart + rowsPerPage, sortedRows.count)
        let visibleRows = Array(sortedRows[pageStart ..< pageEnd].enumerated())

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button("添加行", systemImage: "plus") {
                    diagnostic = onAddRow()
                }
                .accessibilityIdentifier("data-add-row")
                Button("添加列", systemImage: "plus") {
                    newColumnName = "列 \(table.columns.count + 1)"
                    newColumnKind = .number
                    editingColumnID = nil
                    addColumnDiagnostic = nil
                    addColumnPresented = true
                }
                .accessibilityIdentifier("data-add-column")
                Spacer()
                Text("数据表").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)

            HStack(spacing: 8) {
                Picker("排序依据", selection: $viewSortColumnRawValue) {
                    Text("原始行顺序").tag("")
                    ForEach(table.columns, id: \.id) { column in
                        Text(column.name).tag(column.id.rawValue)
                    }
                }
                .accessibilityIdentifier("data-view-sort-column")
                Picker("排序方向", selection: $viewSortDirection) {
                    Text("升序").tag(DataViewSortDirection.ascending)
                    Text("降序").tag(DataViewSortDirection.descending)
                }
                .disabled(viewSortColumn == nil)
                .accessibilityIdentifier("data-view-sort-direction")
            }
            .padding(.horizontal, 12)

            ScrollView([.horizontal, .vertical]) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        Text("行").font(.caption.bold()).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                        ForEach(table.columns, id: \.id) { column in
                            HStack(alignment: .top, spacing: 6) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(column.name).font(.caption.bold())
                                    Text(column.kind.displayName).font(.system(size: 10)).foregroundStyle(.secondary)
                                }
                                Menu {
                                    Button("重命名列…") {
                                        editingColumnID = column.id
                                        newColumnName = column.name
                                        newColumnKind = column.kind
                                        addColumnDiagnostic = nil
                                        addColumnPresented = true
                                    }
                                    Button("删除列", role: .destructive) {
                                        pendingDeletion = .column(column.id)
                                        deleteConfirmationPresented = true
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                        .accessibilityLabel("\(column.name)列操作")
                                }
                                .menuStyle(.borderlessButton)
                                .help("列操作")
                                .accessibilityLabel("\(column.name)列操作")
                                .accessibilityIdentifier("data-column-actions-\(column.id.rawValue)")
                            }
                            .frame(width: 180, alignment: .leading)
                            .accessibilityIdentifier("data-column-header-\(column.id.rawValue)")
                        }
                        Text("操作").font(.caption.bold()).foregroundStyle(.secondary).frame(width: 36)
                    }
                    .padding(.bottom, 8)
                    Divider()
                    LazyVStack(alignment: .leading, spacing: 7) {
                        ForEach(visibleRows, id: \.element.id) { pageOffset, row in
                            let displayIndex = pageStart + pageOffset
                            HStack(spacing: 10) {
                                Text("\(displayIndex + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                                ForEach(table.columns, id: \.id) { column in
                                    cellEditor(rowID: row.id, rowNumber: displayIndex + 1, column: column, cell: column.cells[row.sourceIndex])
                                        .frame(width: 180, alignment: .leading)
                                }
                                Button(role: .destructive) {
                                    pendingDeletion = .row(row.id)
                                    deleteConfirmationPresented = true
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .help("删除行")
                                .accessibilityLabel("删除第 \(displayIndex + 1) 行")
                                .accessibilityIdentifier("data-delete-row-\(row.id.rawValue)")
                                .frame(width: 36)
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(16)
            }
            .id("\(documentSessionID.uuidString)-\(currentPage)")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("data-table")

            HStack(spacing: 10) {
                let firstRow = sortedRows.isEmpty ? 0 : pageStart + 1
                Text("第 \(firstRow.formatted())–\(pageEnd.formatted()) 行，共 \(sortedRows.count.formatted()) 行")
                    .font(.caption.monospacedDigit())
                    .accessibilityIdentifier("data-table-page-range")
                Spacer()
                Button("上一页") { tablePageIndex = max(0, currentPage - 1) }
                    .disabled(currentPage == 0)
                    .accessibilityIdentifier("data-table-previous-page")
                Text("第 \((currentPage + 1).formatted()) 页，共 \(pageCount.formatted()) 页")
                    .font(.caption.monospacedDigit())
                    .accessibilityIdentifier("data-table-page-position")
                Button("下一页") { tablePageIndex = min(pageCount - 1, currentPage + 1) }
                    .disabled(currentPage >= pageCount - 1)
                    .accessibilityIdentifier("data-table-next-page")
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    private var columnEditorSheet: some View {
        NavigationStack {
            Form {
                TextField("列名称", text: $newColumnName)
                    .accessibilityIdentifier("data-new-column-name")
                if editingColumnID == nil {
                    Picker("类型", selection: $newColumnKind) {
                        Text("数值").tag(ColumnKind.number)
                        Text("文本").tag(ColumnKind.text)
                        Text("类别").tag(ColumnKind.category)
                        Text("布尔值").tag(ColumnKind.boolean)
                    }
                    .accessibilityIdentifier("data-new-column-kind")
                }
                if let addColumnDiagnostic {
                    Text(addColumnDiagnostic).foregroundStyle(.orange)
                }
            }
            .navigationTitle(editingColumnID == nil ? "Add column" : "Rename column")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { addColumnPresented = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editingColumnID == nil ? "Add" : "Save") {
                        let name = newColumnName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else {
                            addColumnDiagnostic = "Enter a column name."
                            return
                        }
                        let error: String?
                        if let editingColumnID {
                            error = onRenameColumn(editingColumnID, name)
                        } else {
                            error = onAddColumn(name, newColumnKind)
                        }
                        if let error {
                            addColumnDiagnostic = error
                        } else {
                            addColumnPresented = false
                            editingColumnID = nil
                        }
                    }
                    .accessibilityIdentifier(editingColumnID == nil ? "data-confirm-add-column" : "data-confirm-rename-column")
                }
            }
            .frame(minWidth: 360, minHeight: 220)
        }
    }

    private func cellEditor(rowID: RowID, rowNumber: Int, column: DataColumn, cell: TableCell) -> some View {
        TextField("", text: Binding(
            get: { displayText(cell) },
            set: { value in
                if let pastedTSV = pastedTSV(from: value, replacing: displayText(cell)) {
                    diagnostic = onPaste(rowID, column.id, pastedTSV)
                } else {
                    diagnostic = onEdit(rowID, column.id, value)
                }
            }
        ))
        .textFieldStyle(.roundedBorder)
        .frame(minWidth: 112)
        .background(cellBackground(cell))
        .accessibilityLabel("\(column.name)，第 \(rowNumber) 行，\(cellAccessibilityDescription(cell))")
        .accessibilityIdentifier("data-cell-\(rowID.rawValue)-\(column.id.rawValue)")
        .help(cellHelp(cell))
    }

    private func pastedTSV(from editedValue: String, replacing originalValue: String) -> String? {
        let edited = Array(editedValue)
        guard edited.contains(where: isTSVSeparator) else { return nil }
        let original = Array(originalValue)

        var prefixCount = 0
        while prefixCount < original.count,
              prefixCount < edited.count,
              original[prefixCount] == edited[prefixCount] {
            prefixCount += 1
        }

        var suffixCount = 0
        while suffixCount < original.count - prefixCount,
              suffixCount < edited.count - prefixCount,
              original[original.count - suffixCount - 1] == edited[edited.count - suffixCount - 1] {
            suffixCount += 1
        }

        let pasted = String(edited[prefixCount ..< edited.count - suffixCount])
        return pasted.contains(where: isTSVSeparator) ? pasted : nil
    }

    private func isTSVSeparator(_ character: Character) -> Bool {
        character == "\t" || character == "\r" || character == "\n" || character == "\r\n"
    }

    private var analysisPanel: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ModernAILearningGuideView(
                        hasBinaryClassificationTarget: hasBinaryClassificationTarget,
                        onSelectClassification: {
                            let destination = hasBinaryClassificationTarget
                                ? "data-ai-classification-model-route"
                                : "data-ai-classification-practice-route"
                            withAnimation { scrollProxy.scrollTo(destination, anchor: .top) }
                        },
                        onSelectAttention: {
                            withAnimation { scrollProxy.scrollTo("data-ai-attention-route", anchor: .top) }
                        },
                        onSelectEncoderDecoder: {
                            withAnimation { scrollProxy.scrollTo("data-ai-encoder-decoder-route", anchor: .top) }
                        },
                        onLoadAttentionPracticeTable: {
                            onLoadAttentionPracticeTable()
                            withAnimation { scrollProxy.scrollTo("data-ai-attention-route", anchor: .top) }
                        }
                    )
                    Divider()
                    Text("描述统计").font(.headline)
                    Picker("数值列", selection: Binding(
                        get: { dataColumnPickerSelection(selectedStatisticsColumn, among: analysisNumericColumns) },
                        set: { selectedStatisticsColumn = $0 }
                    )) {
                        ForEach(analysisNumericColumns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                    }
                    .accessibilityIdentifier("statistics-column")
                    Picker("缺失值与无效值", selection: $missingPolicy) {
                        Text("发现问题时停止").tag(MissingValuePolicy.reject)
                        Text("排除不完整行").tag(MissingValuePolicy.excludeRows)
                    }
                    .accessibilityIdentifier("statistics-missing-policy")
                    Picker("方差定义", selection: $varianceConvention) {
                        Text("总体").tag(VarianceConvention.population)
                        Text("样本").tag(VarianceConvention.sample)
                    }
                    .accessibilityIdentifier("statistics-variance")
                    Picker("均值置信水平", selection: $statisticsConfidenceLevel) {
                        ForEach(NormalMeanConfidenceLevel.allCases) { level in
                            Text(level.label).tag(level)
                        }
                    }
                    .accessibilityIdentifier("statistics-mean-confidence")
                    statisticsResult
                    Divider()
                    Text("数值直方图").font(.headline)
                    Stepper("分箱数：\(histogramBinCount)", value: $histogramBinCount, in: 1 ... NumericHistogram.maximumBinCount)
                        .accessibilityIdentifier("numeric-histogram-bin-count")
                    numericHistogramResult
                    Divider()
                    Text("类别频数").font(.headline)
                    Picker("类别列", selection: Binding(
                        get: { dataColumnPickerSelection(selectedCategoryColumn, among: analysisCategoryColumns) },
                        set: { selectedCategoryColumn = $0 }
                    )) {
                        ForEach(analysisCategoryColumns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                    }
                    .accessibilityIdentifier("category-statistics-column")
                    categoryStatisticsResult
                    Divider()
                    transformPanel
                    computedColumnPreview
                    Divider()
                    Text("散点图").font(.headline)
                    Picker("横轴 X", selection: axisSelection($xColumn)) {
                        ForEach(analysisNumericColumns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                    }
                    Picker("纵轴 Y", selection: axisSelection($yColumn)) {
                        ForEach(analysisNumericColumns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                    }
                    chart.frame(height: 190).accessibilityIdentifier("data-scatter-chart")
                    Text("每个点对应表格的一行。含缺失值或无效值的数据对仅从图中省略，不影响其他统计样本。")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(analysisTable.rowIDs.count > DataChartSampling.maximumPlottedRows
                         ? "图中最多均匀显示 \(DataChartSampling.maximumPlottedRows) 个行位置；统计摘要仍使用完整分析样本。"
                         : "显示全部行位置；统计摘要使用完整分析样本。")
                        .font(.caption2).foregroundStyle(.secondary)
                        .accessibilityIdentifier("data-scatter-sample-description")
                    pearsonCorrelationResultView
                    SimpleLinearRegressionPanel(
                        table: analysisTable,
                        configuration: linearRegressionConfiguration,
                        basisRevision: analysisBasisRevision,
                        onConfigurationChange: onLinearRegressionConfigurationChange
                    )
                        .id(documentSessionID)
                    Divider()
                    if !hasBinaryClassificationTarget {
                        classificationPracticeEntry
                            .id("data-ai-classification-practice-route")
                        Divider()
                    }
                    linearSVMPanel
                        .id("data-ai-classification-model-route")
                    Divider()
                    neuralBinaryNetworkPanel
                    Divider()
                    VStack(alignment: .leading, spacing: 16) {
                        ScaledDotProductAttentionPanel(
                            analysisTable: analysisTable,
                            study: projectedAttentionStudy,
                            evaluation: attentionLessonResult,
                            isEvaluating: isEvaluatingAttentionLesson,
                            evaluationError: attentionLessonError,
                            onSave: onProjectedAttentionStudyChange,
                            onEvaluate: onEvaluateAttentionLesson,
                            onCancelEvaluation: onCancelAttentionLessonEvaluation
                        )
                            .id(documentSessionID)
                        CrossAttentionPanel(
                            study: crossAttentionStudy,
                            result: crossAttentionResult,
                            error: crossAttentionError,
                            isEvaluating: isEvaluatingCrossAttention,
                            onSave: onCrossAttentionStudyChange,
                            onEvaluate: { study in onEvaluateAttentionLesson(.crossAttentionStudy(study)) }
                        )
                            .id(documentSessionID)
                        if projectedAttentionStudy?.encoderStackConfiguration != nil {
                            TransformerEncoderStackExecutionControls(
                                isEvaluating: isEvaluatingTransformerEncoderStack,
                                diagnostic: transformerEncoderStackDiagnostic,
                                onEvaluate: onEvaluateTransformerEncoderStack,
                                onCancel: onCancelTransformerEncoderStackEvaluation
                            )
                        }
                        if let transformerEncoderStackResult {
                            Divider()
                            TransformerEncoderStackResultsView(
                                result: transformerEncoderStackResult,
                                feedForwardActivations: projectedAttentionStudy?.encoderStackConfiguration?.map {
                                    $0.block.feedForwardActivation
                                },
                                onSelectQueryRow: onSelectTransformerEncoderStackQueryRow
                            )
                        }
                        VStack(alignment: .leading) {
                            TransformerEncoderDecoderPanel(
                                study: transformerEncoderDecoderStudy,
                                result: transformerEncoderDecoderResult,
                                isEvaluating: isEvaluatingTransformerEncoderDecoder,
                                diagnostic: transformerEncoderDecoderDiagnostic,
                                onSave: onSaveTransformerEncoderDecoderStudy,
                                onEvaluate: onEvaluateTransformerEncoderDecoder,
                                onCancel: onCancelTransformerEncoderDecoder
                            )
                                .id(documentSessionID)
                        }
                        .id("data-ai-encoder-decoder-route")
                    }
                    .id("data-ai-attention-route")
                    Divider()
                    exponentialPanel
                    Divider()
                    normalPanel
                    Divider()
                    continuousUniformPanel
                    Divider()
                    bernoulliPanel
                    Divider()
                    binomialPanel
                    Divider()
                    PoissonDistributionPanel(savedStudy: poissonStudy, onSave: onPoissonStudyChange)
                    PoissonSamplingPanel(
                        distribution: poissonStudy?.distribution,
                        savedStudy: poissonSamplingStudy,
                        isDocumentSaved: isSaved,
                        documentSessionID: documentSessionID,
                        onSave: onPoissonSamplingStudyChange,
                        executionState: samplingExecutionState,
                        onRun: onRunSampling,
                        onCancel: onCancelSampling,
                        onInvalidate: onInvalidateSampling
                    )
                    Spacer(minLength: 8)
                }
                .padding(16)
            }
            .background(.quaternary.opacity(0.25))
        }
    }

    private var classificationPracticeEntry: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("分类练习入口").font(.headline)
            Text("当前表没有恰好两个类别的目标列。载入 8 行完整的合成练习数据后，可直接配置 SVM 或神经网络；示例用于学习操作，不代表真实人群结论。")
                .font(.caption).foregroundStyle(.secondary)
            Button("载入二分类练习表", action: onCreateClassificationPracticeTable)
                .accessibilityIdentifier("classification-practice-load")
            Text("载入后会切换到新的未保存 Data 文档，不会把示例数据追加到当前表。当前有未保存修改时可在确认窗口取消。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(9)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityIdentifier("classification-practice-entry")
    }

    private var binomialPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("二项分布").font(.headline)
            Text("在 n 次成功概率均为 p 的独立试验中，K 表示成功次数。此处查看解析分布，与模拟一串伯努利试验分开。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField("试验次数 n", text: $binomialTrialCount)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("binomial-study-trials")
                TextField("成功概率 p", text: $binomialProbability)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("binomial-study-probability")
                Button("应用并保存") { applyBinomialStudy() }
                    .accessibilityIdentifier("binomial-study-apply")
            }
            if let binomialDiagnostic {
                Text(binomialDiagnostic).font(.caption).foregroundStyle(.orange)
                    .accessibilityIdentifier("binomial-study-diagnostic")
            }
            if let binomialStudy {
                metric("理论均值 E[K]", binomialStudy.expectedValue.formatted())
                metric("理论方差 Var(K)", binomialStudy.variance.formatted())
                HStack {
                    Text("成功次数 k")
                TextField("成功次数 k", text: $binomialSelectedSuccesses)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("binomial-study-success-count")
                }
                if let successes = Int(binomialSelectedSuccesses), (0 ... binomialStudy.trialCount).contains(successes) {
                    let mass = binomialStudy.probabilityMass(at: successes)
                    let logMass = binomialStudy.logProbabilityMass(at: successes)
                    metric("概率 P(K = \(successes))", binomialProbabilityLabel(mass, logMass: logMass))
                    if let logCumulative = try? binomialStudy.logCumulativeProbability(atOrBelow: successes) {
                        let cumulative = exp(logCumulative)
                        Text("累积概率 P(K ≤ \(successes)) = \(binomialProbabilityLabel(cumulative, logMass: logCumulative))")
                            .font(.caption.monospacedDigit())
                            .lineLimit(2)
                            .accessibilityIdentifier("binomial-study-cumulative-probability")
                    } else {
                        Text("无法计算该分布在此次数处的累积概率。")
                            .font(.caption).foregroundStyle(.orange)
                            .accessibilityIdentifier("binomial-study-cumulative-probability-diagnostic")
                    }
                } else {
                    Text("请输入 0 到 n 之间的整数 k。").font(.caption2).foregroundStyle(.secondary)
                }
                binomialPMFWindow(
                    binomialStudy,
                    firstSuccessSelection: $standaloneBinomialPMFFirstSuccess,
                    idPrefix: "standalone-binomial-pmf"
                )
                HStack {
                    TextField("重复次数", text: $binomialSampleCount)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("binomial-sample-count")
                        .disabled(isBinomialSampling)
                    TextField("随机种子", text: $binomialSeed)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("binomial-seed")
                        .disabled(isBinomialSampling)
                    Button(isBinomialSampling ? "取消" : "运行模拟") {
                        if isBinomialSampling { cancelBinomialSampling() }
                        else { startBinomialSampling() }
                    }
                    .accessibilityIdentifier(isBinomialSampling ? "binomial-sample-cancel" : "binomial-sample-run")
                }
                if let progress = binomialSamplingProgress {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: progress.fractionCompleted)
                        Text("已抽样 \(progress.completedSamples.formatted()) / \(progress.totalSamples.formatted()) 次二项试验 · 当前内部试验 \(progress.currentTrial.formatted()) / \(progress.trialsPerSample.formatted())")
                            .font(.caption)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("binomial-sampling-progress")
                }
                if let binomialSamplingDiagnostic {
                    Text(binomialSamplingDiagnostic).font(.caption).foregroundStyle(.orange)
                        .accessibilityIdentifier("binomial-sampling-diagnostic")
                }
                if let result = binomialSamplingResult {
                    binomialSamplingResultView(result)
                    Text(isSaved ? "此二项分布模拟已保存在文档中。" : "保存文档时会一并保存此二项分布模拟。")
                        .font(.caption2).foregroundStyle(.secondary)
                        .accessibilityIdentifier("binomial-sampling-save-state")
                }
                Text(isSaved ? "此二项分布已保存在文档中。" : "保存文档时会一并保存此二项分布。")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("binomial-study-save-state")
            } else {
                Text("请输入非负整数 n 和 [0, 1] 内的有限 p，再应用以查看解析概率质量。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("binomial-distribution-panel")
    }

    private func applyBinomialStudy() {
        guard let trialCount = Int(binomialTrialCount), trialCount >= 0,
              let probability = Double(binomialProbability), probability.isFinite,
              (0 ... 1).contains(probability) else {
            binomialDiagnostic = "请输入非负整数试验次数 n 和 [0, 1] 内的有限成功概率 p。"
            return
        }
        do {
            let study = try BinomialDistribution(trialCount: trialCount, probabilityOfSuccess: probability)
            if let error = onBinomialStudyChange(study) { binomialDiagnostic = error }
            else { binomialDiagnostic = nil }
        } catch {
            binomialDiagnostic = "请输入非负整数试验次数 n 和 [0, 1] 内的有限成功概率 p。"
        }
    }

    private func restoreBinomialStudy(_ study: BinomialDistribution?) {
        binomialTrialCount = String(study?.trialCount ?? 10)
        binomialProbability = String(study?.probabilityOfSuccess ?? 0.5)
        binomialDiagnostic = nil
    }

    private var isBinomialSampling: Bool { isSampling(.binomial) }

    private func startBinomialSampling() {
        guard let distribution = binomialStudy else {
            binomialSamplingDiagnostic = "请先应用二项分布设置，再开始抽样。"
            return
        }
        guard let count = Int(binomialSampleCount), count >= 0,
              let seed = UInt64(binomialSeed) else {
            binomialSamplingDiagnostic = "请输入非负重复次数和无符号整数随机种子。"
            return
        }

        let study: BinomialSamplingStudy
        do {
            study = try BinomialSamplingStudy(distribution: distribution, sampleCount: count, seed: seed)
        } catch {
            binomialSamplingDiagnostic = "无法创建抽样设置：\(error)"
            return
        }
        if let error = onBinomialSamplingStudyChange(study) {
            binomialSamplingDiagnostic = error
            return
        }

        binomialSamplingResult = nil
        binomialSamplingDiagnostic = nil
        binomialSamplingProgress = nil
        onRunSampling(.binomial(study))
    }

    private func cancelBinomialSampling() {
        guard isBinomialSampling else { return }
        onCancelSampling()
    }

    private func restoreBinomialSamplingStudy(_ study: BinomialSamplingStudy?) {
        binomialSampleCount = String(study?.sampleCount ?? 1_000)
        binomialSeed = String(study?.seed ?? 1)
        binomialSamplingResult = study?.result
        binomialSamplingProgress = nil
        binomialSamplingDiagnostic = nil
    }

    @ViewBuilder
    private func binomialSamplingResultView(_ result: BinomialSampleResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("二项分布模拟结果").font(.subheadline.bold())
            metric("抽样次数", "\(result.sampleCount)")
            metric("模拟参数 n、p", "\(result.distribution.trialCount), \(result.distribution.probabilityOfSuccess.formatted())")
            if let summary = result.summary {
                metric("理论均值 E[K]", result.distribution.expectedValue.formatted())
                metric("样本均值", summary.mean.formatted())
                metric("均值差", (summary.mean - result.distribution.expectedValue).formatted())
                metric("理论方差 Var(K)", result.distribution.variance.formatted())
                metric("样本总体方差", summary.populationVariance.formatted())
                metric("样本范围", "[\(summary.minimum), \(summary.maximum)]")
                if let histogram = summary.histogram {
                    binomialSamplePMFView(
                        histogram,
                        sampleCount: summary.sampleCount,
                        distribution: result.distribution
                    )
                } else {
                    Text("此保存结果不含样本频数摘要。请重新运行，以比较观测与理论概率质量。")
                        .font(.caption2).foregroundStyle(.secondary)
                        .accessibilityIdentifier("binomial-sample-pmf-unavailable")
                }
                if !summary.meanTrace.isEmpty {
                    Chart {
                        RuleMark(y: .value("理论均值", result.distribution.expectedValue))
                            .foregroundStyle(.orange)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        ForEach(summary.meanTrace, id: \.sampleCount) { point in
                            LineMark(
                                x: .value("log₂（抽样次数）", log2(Double(point.sampleCount))),
                                y: .value("样本均值", point.mean)
                            )
                            .foregroundStyle(.blue)
                            PointMark(
                                x: .value("log₂（抽样次数）", log2(Double(point.sampleCount))),
                                y: .value("样本均值", point.mean)
                            )
                            .foregroundStyle(.blue)
                        }
                    }
                    .chartXAxisLabel("log₂（二项分布抽样次数）")
                    .chartYAxisLabel("平均成功次数")
                    .frame(height: 160)
                    .accessibilityIdentifier("binomial-sample-mean-trace")
                }
                Text("观测方差是有限次模拟的总体方差。固定种子模拟不能证明抽样独立或长期收敛；中间单次结果不保留。")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("模拟抽样次数为零时不定义样本矩。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Text("随机种子 \(result.seed) · 伪随机算法版本 \(result.generatorVersion)。这是确定性模拟，不是密码学随机数。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("binomial-sampling-result")
    }

    @ViewBuilder
    private func binomialSamplePMFView(
        _ histogram: BinomialSampleHistogram,
        sampleCount: Int,
        distribution: BinomialDistribution
    ) -> some View {
        let first = histogram.firstSuccessCount
        let last = first + histogram.counts.count - 1
        VStack(alignment: .leading, spacing: 6) {
            Text("二项分布样本与理论概率质量").font(.caption.bold())
            Text("显示 k=\(first)…\(last)，总范围为 0…\(distribution.trialCount)；柱表示样本相对频率，折线表示理论概率 P(K=k)。")
                .font(.caption2).foregroundStyle(.secondary)
            if histogram.samplesBelowWindow > 0 || histogram.samplesAboveWindow > 0 {
                Text("此区间之外：低于区间 \(histogram.samplesBelowWindow.formatted()) 次，高于区间 \(histogram.samplesAboveWindow.formatted()) 次。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(Array(histogram.counts.enumerated()), id: \.offset) { item in
                    let successCount = first + item.offset
                    let observedFrequency = Double(item.element) / Double(sampleCount)
                    let theoreticalMass = distribution.probabilityMass(at: successCount)
                    BarMark(
                        x: .value("成功次数 k", successCount),
                        y: .value("观测频率", observedFrequency)
                    )
                    .foregroundStyle(.blue.opacity(0.65))
                    LineMark(
                        x: .value("成功次数 k", successCount),
                        y: .value("理论概率质量", theoreticalMass)
                    )
                    .foregroundStyle(.orange)
                    PointMark(
                        x: .value("成功次数 k", successCount),
                        y: .value("理论概率质量", theoreticalMass)
                    )
                    .foregroundStyle(.orange)
                }
            }
            .chartXAxisLabel("成功次数 k")
            .chartYAxisLabel("概率 / 相对频率")
            .frame(height: 170)
            .accessibilityIdentifier("binomial-sample-pmf-comparison")
            Text("蓝色柱表示本次有限模拟的观测频率，橙色点和折线表示解析 PMF。显示区间外的计数仍计入汇总，但不绘制在图中。")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var exponentialPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("指数分布").font(.headline)
            Text("X 表示非负等待时间，速率为 λ，平均等待时间为 1/λ。分别显示概率密度和累积分布函数。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("速率 λ")
                TextField("1", text: $exponentialRate)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("exponential-rate")
                Button("应用并保存") { applyExponentialStudy() }
                    .accessibilityIdentifier("exponential-apply")
            }
            HStack {
                TextField("抽样次数", text: $exponentialSampleCount)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("exponential-sample-count")
                TextField("随机种子", text: $exponentialSeed)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("exponential-seed")
                Button("运行模拟") { startExponentialSampling() }
                    .disabled(isExponentialSampling)
                    .accessibilityIdentifier("exponential-sample-run")
                if isExponentialSampling {
                    Button("取消", role: .cancel) { cancelExponentialSampling() }
                        .accessibilityIdentifier("exponential-sample-cancel")
                }
            }
            Picker("速率置信水平", selection: $exponentialRateConfidenceLevel) {
                ForEach(MeanConfidenceLevel.allCases) { level in Text(level.label).tag(level) }
            }
            .disabled(isExponentialSampling)
            .accessibilityIdentifier("exponential-rate-confidence-level")
            if let completed = exponentialCompletedSampleCount, let total = Int(exponentialSampleCount) {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: Double(completed), total: Double(max(total, 1)))
                    Label("正在抽样：\(completed.formatted()) / \(total.formatted())", systemImage: "hourglass")
                        .font(.caption)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("指数分布抽样进度")
                .accessibilityValue("已完成 \(completed) / \(total) 次抽样")
                .accessibilityIdentifier("exponential-sampling-state")
            }
            if let exponentialDiagnostic {
                Text(exponentialDiagnostic).font(.caption).foregroundStyle(.orange)
                    .accessibilityIdentifier("exponential-diagnostic")
            }
            if let study = exponentialStudy {
                let distribution = study.distribution
                metric("速率 λ", distribution.rate.formatted())
                metric("理论均值 E[X]", distribution.expectedValue?.formatted() ?? "超出 Binary64 可表示范围")
                metric("理论方差 Var(X)", distribution.variance?.formatted() ?? "超出 Binary64 可表示范围")
                metric("峰值概率密度", distribution.probabilityDensity(at: 0).formatted())
                HStack {
                    Text("A")
                    TextField("下界", text: $exponentialIntervalLower)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("exponential-interval-lower")
                    Text("B")
                    TextField("上界", text: $exponentialIntervalUpper)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("exponential-interval-upper")
                }
                if let probability = exponentialIntervalProbability(for: distribution) {
                    metric("区间概率 P(A ≤ X ≤ B)", probability.formatted(.number.precision(.fractionLength(0 ... 8))))
                } else {
                    Text("请输入有限区间端点，并满足 A ≤ B。").font(.caption2).foregroundStyle(.secondary)
                }
                let densityPoints = exponentialPlotPoints(for: distribution, cdf: false)
                let cdfPoints = exponentialPlotPoints(for: distribution, cdf: true)
                if densityPoints.isEmpty {
                    Text("当前速率无法在 Binary64 范围内生成有限绘图区间。")
                        .font(.caption2).foregroundStyle(.orange)
                } else {
                    Chart(densityPoints) { point in
                        LineMark(x: .value("x", point.x), y: .value("概率密度", point.y)).foregroundStyle(.blue)
                    }
                    .chartXAxisLabel("x")
                    .chartYAxisLabel("概率密度")
                    .frame(height: 145)
                    .accessibilityIdentifier("exponential-density-plot")
                    Chart(cdfPoints) { point in
                        LineMark(x: .value("x", point.x), y: .value("累积分布函数", point.y)).foregroundStyle(.purple)
                    }
                    .chartYScale(domain: 0 ... 1)
                    .chartXAxisLabel("x")
                    .chartYAxisLabel("累积分布函数 F(x)")
                    .frame(height: 145)
                    .accessibilityIdentifier("exponential-cdf-plot")
                }
                Text("曲线表示解析分布。下方样本是独立的有限次数模拟，不会替代解析分布。")
                    .font(.caption2).foregroundStyle(.secondary)
                if let exponentialResult { exponentialSampleResultView(exponentialResult) }
                Text(isSaved ? "此指数分布设置已保存在文档中。" : "保存文档时会一并保存此指数分布设置。")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("exponential-save-state")
            } else {
                Text("应用正的有限速率后，可查看解析概率密度、累积分布、矩和区间概率。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("exponential-distribution-panel")
    }

    private func applyExponentialStudy() {
        guard let rate = Double(exponentialRate), rate.isFinite else {
            exponentialDiagnostic = "速率 λ 必须是有限正数。"
            return
        }
        do {
            guard let count = Int(exponentialSampleCount), count >= 0, let seed = UInt64(exponentialSeed) else {
                exponentialDiagnostic = "请输入非负抽样次数和无符号整数随机种子。"
                return
            }
            let study = try ExponentialStudy(
                distribution: ExponentialDistribution(rate: rate),
                sampleCount: count,
                seed: seed,
                rateConfidenceLevel: exponentialRateConfidenceLevel
            )
            if let error = onExponentialStudyChange(study) { exponentialDiagnostic = error }
            else { exponentialDiagnostic = nil }
        } catch {
            exponentialDiagnostic = "速率 λ 必须是有限正数。"
        }
    }

    private func startExponentialSampling() {
        guard let rate = Double(exponentialRate), rate.isFinite,
              let count = Int(exponentialSampleCount), count >= 0,
              let seed = UInt64(exponentialSeed) else {
            exponentialDiagnostic = "请输入有限正速率、非负抽样次数和无符号整数随机种子。"
            return
        }
        let distribution: ExponentialDistribution
        do { distribution = try ExponentialDistribution(rate: rate) }
        catch {
            exponentialDiagnostic = "速率 λ 必须是有限正数。"
            return
        }
        let study: ExponentialStudy
        do {
            study = try ExponentialStudy(
                distribution: distribution,
                sampleCount: count,
                seed: seed,
                rateConfidenceLevel: exponentialRateConfidenceLevel
            )
        }
        catch {
            exponentialDiagnostic = "无法创建模拟设置：\(error)"
            return
        }
        if let error = onExponentialStudyChange(study) {
            exponentialDiagnostic = error
            return
        }

        exponentialResult = nil
        exponentialDiagnostic = nil
        onRunSampling(.exponential(study))
    }

    private func cancelExponentialSampling() {
        guard isExponentialSampling else { return }
        onCancelSampling()
    }

    private func exponentialIntervalProbability(for distribution: ExponentialDistribution) -> Double? {
        guard let lower = Double(exponentialIntervalLower), let upper = Double(exponentialIntervalUpper),
              lower.isFinite, upper.isFinite, lower <= upper else { return nil }
        return try? distribution.probability(in: lower ... upper)
    }

    private func exponentialPlotPoints(for distribution: ExponentialDistribution, cdf: Bool) -> [NormalPlotPoint] {
        let upper = 8 / distribution.rate
        guard upper.isFinite, upper > 0 else { return [] }
        return (0 ... 80).map { index in
            let x = upper * Double(index) / 80
            return NormalPlotPoint(
                id: index,
                x: x,
                y: cdf ? distribution.cumulativeProbability(at: x) : distribution.probabilityDensity(at: x)
            )
        }
    }

    private func restoreExponentialStudy(_ study: ExponentialStudy?) {
        exponentialRate = String(study?.distribution.rate ?? 1)
        exponentialSampleCount = String(study?.sampleCount ?? 1_000)
        exponentialSeed = String(study?.seed ?? 1)
        exponentialRateConfidenceLevel = study?.rateConfidenceLevel ?? .ninetyFive
        exponentialResult = study?.result
        exponentialDiagnostic = nil
    }

    @ViewBuilder
    private func exponentialSampleResultView(_ result: ExponentialSampleResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("模拟样本结果").font(.subheadline.bold())
            metric("抽样次数", "\(result.sampleCount)")
            metric("理论均值 E[X]", result.distribution.expectedValue?.formatted() ?? "不可用")
            if let mean = result.mean {
                metric("样本均值", mean.formatted())
                if let expected = result.distribution.expectedValue {
                    metric("均值差", (mean - expected).formatted())
                }
            } else {
                metric("样本均值", "抽样次数为零，未定义")
            }
            if let variance = result.populationVariance {
                metric("样本总体方差", variance.formatted())
            } else if result.sampleCount > 0 {
                metric("样本总体方差", "超出 Binary64 可表示范围")
            }
            if let minimum = result.minimum, let maximum = result.maximum {
                metric("样本范围", "[\(minimum.formatted()), \(maximum.formatted())]")
            }
            if let interval = result.rateConfidenceInterval(at: exponentialRateConfidenceLevel) {
                let lower = interval.lowerBound.formatted(.number.precision(.fractionLength(6)))
                let upper = interval.upperBound.formatted(.number.precision(.fractionLength(6)))
                metric("速率估计值 λ̂", interval.pointEstimate.formatted(.number.precision(.fractionLength(6))))
                metric("λ 的 \(exponentialRateConfidenceLevel.label) 置信区间", "[\(lower), \(upper)]")
                if interval.isApproximate {
                    Text("样本量很大时，使用 Wilson–Hilferty 近似计算卡方分位数。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Text("此区间假设观测相互独立、未删失，且来自同一指数速率模型。它描述当前有限样本，不检验该假设，也不估计长期覆盖率。")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("exponential-rate-interval-assumption")
            } else if result.sampleCount == 0 {
                Text("速率区间至少需要一个大于零的样本观测值。")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("样本均值或区间端点无法表示，因此不能计算速率区间。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if result.sampleCount > 0, let counts = result.histogramCounts {
                let scale = Double(result.sampleCount)
                let maxObserved = Double(counts.max() ?? 0) / scale
                let maxExpected = 1.0 - exp(-8.0 / Double(ExponentialSampleResult.histogramBinCount))
                let chartMaximum = max(maxObserved, maxExpected) * 1.15
                Chart {
                    ForEach(counts.indices, id: \.self) { index in
                        let lower = Double(index) * 8 / 20
                        let upper = Double(index + 1) * 8 / 20
                        let expected = index == 20 ? exp(-8) : exp(-lower) - exp(-upper)
                        let label = index == 20 ? "尾部" : "\(index + 1)"
                        BarMark(x: .value("区间", label), y: .value("概率", Double(counts[index]) / scale))
                            .position(by: .value("Series", "观测值"))
                            .foregroundStyle(.blue)
                        BarMark(x: .value("区间", label), y: .value("概率", expected))
                        .position(by: .value("Series", "理论值"))
                            .foregroundStyle(.orange)
                    }
                }
                .chartYScale(domain: 0 ... chartMaximum)
                .chartXAxisLabel("等宽区间：0 至 8/λ 及尾部")
                .chartYAxisLabel("每个区间的概率")
                .frame(height: 190)
                .accessibilityIdentifier("exponential-empirical-histogram")
                Text("蓝色柱表示观测比例，橙色柱表示解析区间概率。20 个内部区间覆盖 0 至 8/λ；最后一个区间统计 X ≥ 8/λ。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if !result.trace.isEmpty {
                Chart {
                    if let expected = result.distribution.expectedValue {
                        RuleMark(y: .value("理论均值", expected))
                            .foregroundStyle(.orange)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                    ForEach(result.trace, id: \.sampleCount) { point in
                        LineMark(x: .value("log₂（抽样次数）", log2(Double(point.sampleCount))), y: .value("样本均值", point.mean))
                            .foregroundStyle(.blue)
                        PointMark(x: .value("log₂（抽样次数）", log2(Double(point.sampleCount))), y: .value("样本均值", point.mean))
                            .foregroundStyle(.blue)
                    }
                }
                .chartXAxisLabel("log₂（抽样次数）")
                .chartYAxisLabel("样本均值")
                .frame(height: 170)
                .accessibilityIdentifier("exponential-sample-mean-trace")
                Text("蓝线表示抽样前缀均值，虚线表示理论期望。有限次模拟不保证收敛。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Text("随机种子 \(result.seed) · 伪随机算法版本 \(result.generatorVersion)。这是确定性抽样，不是密码学随机数。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("exponential-sample-result")
    }

    private var isExponentialSampling: Bool { isSampling(.exponential) }

    private var normalPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("正态分布").font(.headline)
            Text("X 的均值为 μ、标准差为 σ。密度曲线表示单位长度上的概率，区间概率等于曲线下的面积。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("μ")
                TextField("0", text: $normalMean)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("normal-mean")
                    .disabled(isNormalSampling)
                Text("σ")
                TextField("1", text: $normalStandardDeviation)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("normal-standard-deviation")
                    .disabled(isNormalSampling)
            }
            Button("应用并保存分布") { applyNormalStudy() }
                .accessibilityIdentifier("normal-apply")
                .disabled(isNormalSampling)

            HStack {
                Text("抽样次数")
                TextField("1000", text: $normalSampleCount)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("normal-sample-count")
                    .disabled(isNormalSampling)
                Text("随机种子")
                TextField("1", text: $normalSeed)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("normal-seed")
                    .disabled(isNormalSampling)
            }
            Picker("均值置信水平", selection: $normalMeanConfidenceLevel) {
                ForEach(NormalMeanConfidenceLevel.allCases) { level in
                    Text(level.label).tag(level)
                }
            }
            .accessibilityIdentifier("normal-mean-confidence-level")
            .disabled(isNormalSampling)
            Button(isNormalSampling ? "取消模拟" : "保存并运行模拟") {
                if isNormalSampling { cancelNormalSampling() }
                else { startNormalSampling() }
            }
            .accessibilityIdentifier(isNormalSampling ? "normal-cancel" : "normal-run")
            if isNormalSampling {
                let completed = normalCompletedSampleCount ?? 0
                let total = Int(normalSampleCount) ?? 0
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: Double(completed), total: Double(max(total, 1)))
                    Label("正在抽样：\(completed.formatted()) / \(total.formatted())", systemImage: "hourglass")
                        .font(.caption)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("抽样进度")
                .accessibilityValue("已完成 \(completed) / \(total) 次抽样")
                .accessibilityIdentifier("normal-sampling-state")
            }
            if let normalDiagnostic {
                Text(normalDiagnostic).font(.caption).foregroundStyle(.orange)
                    .accessibilityIdentifier("normal-diagnostic")
            }

            if let study = normalStudy {
                let distribution = study.distribution
                metric("理论均值 E[X]", distribution.expectedValue.formatted())
                if let variance = distribution.variance {
                    metric("理论方差 Var(X)", variance.formatted())
                } else {
                    metric("理论方差 Var(X)", "超出 Binary64 可表示范围")
                }
                metric("峰值概率密度", distribution.peakDensity.formatted())

                HStack {
                    Text("A")
                    TextField("下界", text: $normalIntervalLower)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("normal-interval-lower")
                    Text("B")
                    TextField("上界", text: $normalIntervalUpper)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("normal-interval-upper")
                }
                if let probability = normalIntervalProbability(for: distribution) {
                    metric("区间概率 P(A ≤ X ≤ B)", probability.formatted(.number.precision(.fractionLength(6))))
                } else {
                    Text("请输入有限区间端点，并满足 A ≤ B。")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                let densityPoints = normalDensityPoints(for: distribution)
                let cdfPoints = normalCDFPoints(for: distribution)
                if densityPoints.isEmpty || cdfPoints.isEmpty {
                    Text("当前均值和标准差无法在 Binary64 范围内生成有限绘图区间。")
                        .font(.caption2).foregroundStyle(.orange)
                } else {
                    Chart(densityPoints) { point in
                        LineMark(x: .value("x", point.x), y: .value("概率密度", point.y))
                            .foregroundStyle(.blue)
                    }
                    .chartXAxisLabel("x")
                    .chartYAxisLabel("概率密度")
                    .frame(height: 150)
                    .accessibilityIdentifier("normal-density-plot")

                    Chart(cdfPoints) { point in
                        LineMark(x: .value("x", point.x), y: .value("累积分布函数", point.y))
                            .foregroundStyle(.purple)
                    }
                    .chartYScale(domain: 0 ... 1)
                    .chartXAxisLabel("x")
                    .chartYAxisLabel("累积分布函数 F(x)")
                    .frame(height: 150)
                    .accessibilityIdentifier("normal-cdf-plot")
                }
                Text("曲线表示解析分布；固定种子的样本单独汇总。直方图按 μ±4σ 分箱，并分别统计两端尾部。")
                    .font(.caption2).foregroundStyle(.secondary)
                if let normalResult { normalSampleResultView(normalResult) }
                Text(isSaved ? "此研究已保存在文档中。" : "保存文档时会一并保存此研究。")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("normal-save-state")
            } else {
                Text("应用均值和正标准差后，可查看解析概率密度与累积分布函数。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("normal-distribution-panel")
    }

    private var continuousUniformPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("连续均匀分布").font(.headline)
            Text("X 在 [a,b] 上服从均匀分布。支持集上的概率密度为常数，累积分布函数线性增长。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("a")
                TextField("0", text: $uniformLowerBound)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("uniform-lower-bound")
                    .disabled(isContinuousUniformSampling)
                Text("b")
                TextField("1", text: $uniformUpperBound)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("uniform-upper-bound")
                    .disabled(isContinuousUniformSampling)
            }
            Button("应用并保存分布") { applyContinuousUniformStudy() }
                .accessibilityIdentifier("uniform-apply")
                .disabled(isContinuousUniformSampling)
            HStack {
                Text("抽样次数")
                TextField("1000", text: $uniformSampleCount)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("uniform-sample-count")
                    .disabled(isContinuousUniformSampling)
                Text("随机种子")
                TextField("1", text: $uniformSeed)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("uniform-seed")
                    .disabled(isContinuousUniformSampling)
            }
            Button(isContinuousUniformSampling ? "取消模拟" : "保存并运行模拟") {
                if isContinuousUniformSampling { cancelContinuousUniformSampling() }
                else { startContinuousUniformSampling() }
            }
            .accessibilityIdentifier(isContinuousUniformSampling ? "uniform-cancel" : "uniform-run")
            if isContinuousUniformSampling {
                let completed = uniformCompletedSampleCount ?? 0
                let total = Int(uniformSampleCount) ?? 0
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: Double(completed), total: Double(max(total, 1)))
                    Label("正在抽样：\(completed.formatted()) / \(total.formatted())", systemImage: "hourglass")
                        .font(.caption)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("抽样进度")
                .accessibilityValue("已完成 \(completed) / \(total) 次抽样")
                .accessibilityIdentifier("uniform-sampling-state")
            }
            if let uniformDiagnostic {
                Text(uniformDiagnostic).font(.caption).foregroundStyle(.orange)
                    .accessibilityIdentifier("uniform-diagnostic")
            }
            if let study = continuousUniformStudy {
                let distribution = study.distribution
                metric("E[X]", distribution.expectedValue.formatted())
                if let variance = distribution.variance { metric("Var(X)", variance.formatted()) }
                else { metric("Var(X)", "无法表示为有限 Binary64 数值") }
                Chart(uniformDensityPoints(for: distribution)) { point in
                    LineMark(x: .value("x", point.x), y: .value("概率密度", point.y))
                        .interpolationMethod(.linear)
                }
                .chartXAxisLabel("x")
                .chartYAxisLabel("概率密度")
                .frame(height: 130)
                .accessibilityIdentifier("uniform-density-chart")
                Chart(uniformCDFPoints(for: distribution)) { point in
                    LineMark(x: .value("x", point.x), y: .value("累积分布函数", point.y))
                        .interpolationMethod(.linear)
                }
                .chartYScale(domain: 0 ... 1)
                .chartXAxisLabel("x")
                .chartYAxisLabel("累积分布函数 F(x)")
                .frame(height: 130)
                .accessibilityIdentifier("uniform-cdf-chart")
                HStack {
                    Text("区间概率 P(A ≤ X ≤ B)")
                    TextField("A", text: $uniformIntervalLower)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("uniform-interval-lower")
                    TextField("B", text: $uniformIntervalUpper)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("uniform-interval-upper")
                }
                if let probability = uniformIntervalProbability(for: distribution) {
                    metric("区间概率", probability.formatted(.number.precision(.fractionLength(0 ... 6))))
                } else {
                    Text("请输入有限区间端点，并满足 A ≤ B。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Text("连续分布中区间端点是否包含不影响概率。密度和累积分布曲线为解析结果；随机样本是使用独立种子的单独实验。")
                    .font(.caption2).foregroundStyle(.secondary)
                Text(isSaved ? "此分布设置已保存在文档中。" : "保存文档时会一并保存此分布设置。")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("uniform-save-state")
                if let uniformResult {
                    continuousUniformResultView(uniformResult)
                }
            } else {
                Text("应用有效区间后可计算并保存概率密度与累积分布。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("continuous-uniform-panel")
    }

    private var bernoulliPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("伯努利分布").font(.headline)
            Text("每次试验以概率 p 返回 1，否则返回 0。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("p")
                TextField("0.5", text: $bernoulliProbability)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("bernoulli-probability")
                    .disabled(isBernoulliSampling)
            }
            HStack {
                Text("试验次数")
                TextField("1000", text: $bernoulliSampleCount)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("bernoulli-sample-count")
                    .disabled(isBernoulliSampling)
            }
            HStack {
                Text("随机种子")
                TextField("1", text: $bernoulliSeed)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("bernoulli-seed")
                    .disabled(isBernoulliSampling)
            }
            Picker("Wilson 置信水平", selection: Binding(
                get: { bernoulliConfidenceLevel },
                set: { updateBernoulliConfidenceLevel($0) }
            )) {
                ForEach(WilsonConfidenceLevel.allCases) { level in
                    Text(level.label).tag(level)
                }
            }
            .accessibilityIdentifier("bernoulli-confidence-level")
            .disabled(isBernoulliSampling)
            Button(isBernoulliSampling ? "取消模拟" : "运行模拟") {
                if isBernoulliSampling { cancelBernoulliSampling() }
                else { startBernoulliSampling() }
            }
            .accessibilityIdentifier(isBernoulliSampling ? "bernoulli-cancel" : "bernoulli-run")

            if isBernoulliSampling {
                let completed = bernoulliCompletedSampleCount ?? 0
                let total = Int(bernoulliSampleCount) ?? 0
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: Double(completed), total: Double(max(total, 1)))
                    Label("正在抽样：\(completed.formatted()) / \(total.formatted())", systemImage: "hourglass")
                        .font(.caption)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("抽样进度")
                .accessibilityValue("已完成 \(completed) / \(total) 次试验")
                .accessibilityIdentifier("bernoulli-sampling-state")
            }
            if bernoulliStudy != nil {
                Text(isSaved ? "此研究已保存在文档中。" : "保存文档时会一并保存此研究。")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("bernoulli-save-state")
            }
            if let bernoulliDiagnostic {
                Text(bernoulliDiagnostic).font(.caption).foregroundStyle(.orange)
                    .accessibilityIdentifier("bernoulli-diagnostic")
            }
            if let bernoulliResult {
                VStack(alignment: .leading, spacing: 8) {
                    metric("成功次数", "\(bernoulliResult.successCount) / \(bernoulliResult.sampleCount)")
                    metric("理论概率 P(X=1)", bernoulliResult.distribution.probabilityOfSuccess.formatted())
                    metric("理论均值 E[X]", bernoulliResult.distribution.expectedValue.formatted())
                    metric("理论方差 Var(X)", bernoulliResult.distribution.variance.formatted())
                    metric(
                        "机器实际抽样概率",
                        String(format: "%.17g", bernoulliResult.distribution.machineSamplingProbability)
                    )
                    if let frequency = bernoulliResult.observedSuccessFrequency {
                        metric("观测频率", frequency.formatted())
                    } else {
                        metric("观测频率", "试验次数为零，未定义")
                    }
                    if !bernoulliResult.frequencyTrace.isEmpty {
                        Chart {
                            RuleMark(y: .value("理论概率 p", bernoulliResult.distribution.probabilityOfSuccess))
                                .foregroundStyle(.orange)
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            ForEach(bernoulliResult.frequencyTrace, id: \.sampleCount) { point in
                                if let frequency = point.frequency {
                                    LineMark(
                                        x: .value("log₂（试验次数）", log2(Double(point.sampleCount))),
                                        y: .value("观测频率", frequency)
                                    )
                                    .foregroundStyle(.blue)
                                    PointMark(
                                        x: .value("log₂（试验次数）", log2(Double(point.sampleCount))),
                                        y: .value("观测频率", frequency)
                                    )
                                    .foregroundStyle(.blue)
                                }
                            }
                        }
                        .chartYScale(domain: 0 ... 1)
                        .chartXAxisLabel("log₂（试验次数）")
                        .chartYAxisLabel("成功频率")
                        .frame(height: 170)
                        .accessibilityIdentifier("bernoulli-frequency-trace")
                        Text("蓝点表示对数刻度试验次数检查点上的观测频率，虚线表示理论概率 p。中间抽样结果不保留。")
                            .font(.caption2).foregroundStyle(.secondary)
                    } else if bernoulliResult.sampleCount == 0 {
                        Text("试验次数为零时不定义频率轨迹。")
                            .font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Text("此已保存研究没有频率轨迹；重新运行以记录学习曲线。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    if let countDistribution = try? BinomialDistribution(
                        trialCount: bernoulliResult.sampleCount,
                        probabilityOfSuccess: bernoulliResult.distribution.probabilityOfSuccess
                    ) {
                        let successes = bernoulliResult.successCount
                        let logMass = countDistribution.logProbabilityMass(at: successes)
                        let mass = countDistribution.probabilityMass(at: successes)
                        Text("成功次数 K 服从二项分布 Binomial(n, p)")
                            .font(.caption).foregroundStyle(.secondary)
                        metric("二项分布均值 E[K]", countDistribution.expectedValue.formatted())
                        metric("二项分布方差 Var(K)", countDistribution.variance.formatted())
                        metric("概率 P(K = \(successes))", binomialProbabilityLabel(mass, logMass: logMass))
                        binomialPMFWindow(
                            countDistribution,
                            firstSuccessSelection: $binomialPMFFirstSuccess,
                            highlightedSuccessCount: successes
                        )
                    }
                    if let interval = bernoulliResult.observedSuccessWilsonInterval(at: bernoulliConfidenceLevel) {
                        metric(
                            "Wilson 得分区间（\(bernoulliConfidenceLevel.label)）",
                            "[\(interval.lowerBound.formatted(.number.precision(.fractionLength(4)))), \(interval.upperBound.formatted(.number.precision(.fractionLength(4))))]"
                        )
                    }
                    Chart {
                        BarMark(
                            x: .value("指标", "理论值"),
                            y: .value("概率", bernoulliResult.distribution.probabilityOfSuccess)
                        )
                        if let frequency = bernoulliResult.observedSuccessFrequency {
                            BarMark(x: .value("指标", "观测值"), y: .value("概率", frequency))
                        }
                        if let interval = bernoulliResult.observedSuccessWilsonInterval(at: bernoulliConfidenceLevel) {
                            RuleMark(
                                x: .value("指标", "观测值"),
                                yStart: .value("Wilson 区间下界", interval.lowerBound),
                                yEnd: .value("Wilson 区间上界", interval.upperBound)
                            )
                            .lineStyle(StrokeStyle(lineWidth: 2))
                        }
                    }
                    .chartYScale(domain: 0 ... 1)
                    .chartYAxisLabel("概率 P(X = 1)")
                    .frame(height: 130)
                    Text("该区间在独立同分布的伯努利模型下概括观测比例的不确定性；模拟本身不能证明抽样独立，也不能验证随机数生成器。")
                        .font(.caption2).foregroundStyle(.secondary)
            Text("随机种子 \(bernoulliResult.seed) · 伪随机算法版本 \(bernoulliResult.generatorVersion)。这是确定性模拟，不是密码学随机数。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(12)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("bernoulli-result")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bernoulli-panel")
    }

    private var isBernoulliSampling: Bool { isSampling(.bernoulli) }
    private var isContinuousUniformSampling: Bool { isSampling(.continuousUniform) }
    private var isNormalSampling: Bool { isSampling(.normal) }
    private var bernoulliCompletedSampleCount: Int? { sampleCountProgress(for: .bernoulli) }
    private var uniformCompletedSampleCount: Int? { sampleCountProgress(for: .continuousUniform) }
    private var normalCompletedSampleCount: Int? { sampleCountProgress(for: .normal) }
    private var exponentialCompletedSampleCount: Int? { sampleCountProgress(for: .exponential) }

    private func isSampling(_ kind: DataSamplingKind) -> Bool {
        samplingExecutionState.kind == kind && samplingExecutionState.phase == .running
    }

    private func sampleCountProgress(for kind: DataSamplingKind) -> Int? {
        guard samplingExecutionState.kind == kind,
              case let .sampleCount(completed)? = samplingExecutionState.progress else { return nil }
        return completed
    }

    private func applySamplingExecutionState(_ state: DataSamplingExecutionState) {
        guard let kind = state.kind else { return }
        switch kind {
        case .bernoulli:
            if case let .bernoulli(result)? = state.result { bernoulliResult = result }
            if state.phase != .running { bernoulliDiagnostic = state.diagnostic }
        case .binomial:
            if case let .binomial(progress)? = state.progress { binomialSamplingProgress = progress }
            else if state.phase != .running { binomialSamplingProgress = nil }
            if case let .binomial(result)? = state.result { binomialSamplingResult = result }
            if state.phase != .running { binomialSamplingDiagnostic = state.diagnostic }
        case .continuousUniform:
            if case let .continuousUniform(result)? = state.result { uniformResult = result }
            if state.phase != .running { uniformDiagnostic = state.diagnostic }
        case .normal:
            if case let .normal(result)? = state.result { normalResult = result }
            if state.phase != .running { normalDiagnostic = state.diagnostic }
        case .exponential:
            if case let .exponential(result)? = state.result { exponentialResult = result }
            if state.phase != .running { exponentialDiagnostic = state.diagnostic }
        case .poisson:
            break // The Poisson panel consumes the same injected state directly.
        }
    }

    @ViewBuilder
    private func continuousUniformResultView(_ result: ContinuousUniformSampleResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("模拟样本结果").font(.subheadline.bold())
            metric("抽样次数", "\(result.sampleCount)")
            metric("理论均值 E[X]", result.distribution.expectedValue.formatted())
            if let mean = result.mean {
                metric("样本均值", mean.formatted())
                metric("均值差", (mean - result.distribution.expectedValue).formatted())
            } else {
                metric("样本均值", "抽样次数为零，未定义")
            }
            if let variance = result.populationVariance {
                metric("样本总体方差", variance.formatted())
            } else if result.sampleCount > 0 {
                metric("样本总体方差", "超出 Binary64 可表示范围")
            }
            if let minimum = result.minimum, let maximum = result.maximum {
                metric("样本范围", "[\(minimum.formatted()), \(maximum.formatted())]")
            }
            if result.sampleCount > 0, let histogramCounts = result.empiricalHistogramCounts {
                let theoreticalProbability = 1.0 / Double(ContinuousUniformSampleResult.empiricalHistogramBinCount)
                let largestObservedShare = Double(histogramCounts.max() ?? 0) / Double(result.sampleCount)
                let yMaximum = max(theoreticalProbability, largestObservedShare) * 1.2
                Chart {
                    RuleMark(y: .value("每区间理论概率", theoreticalProbability))
                        .foregroundStyle(.orange)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    ForEach(histogramCounts.indices, id: \.self) { index in
                        BarMark(
                            x: .value("支持区间", String(index + 1)),
                            y: .value("观测概率", Double(histogramCounts[index]) / Double(result.sampleCount))
                        )
                        .foregroundStyle(.blue)
                    }
                }
                .chartYScale(domain: 0 ... yMaximum)
                .chartXAxisLabel("等宽支持区间")
                .chartYAxisLabel("观测概率")
                .frame(height: 170)
                .accessibilityIdentifier("uniform-empirical-histogram")
                Text("柱表示 20 个等宽支持区间中的观测比例，虚线表示每个区间的解析概率 1/20。区间左端包含、右端不包含，最后一个区间包含上端点。")
                    .font(.caption2).foregroundStyle(.secondary)
            } else if result.sampleCount > 0 {
                Text("此保存结果不含样本直方图；重新运行以记录各区间计数。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if !result.trace.isEmpty {
                Chart {
                    RuleMark(y: .value("理论均值", result.distribution.expectedValue))
                        .foregroundStyle(.orange)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    ForEach(result.trace, id: \.sampleCount) { point in
                        LineMark(
                            x: .value("log₂（抽样次数）", log2(Double(point.sampleCount))),
                            y: .value("样本均值", point.mean)
                        )
                        .foregroundStyle(.blue)
                        PointMark(
                            x: .value("log₂（抽样次数）", log2(Double(point.sampleCount))),
                            y: .value("样本均值", point.mean)
                        )
                        .foregroundStyle(.blue)
                    }
                }
                .chartXAxisLabel("log₂（抽样次数）")
                .chartYAxisLabel("样本均值")
                .frame(height: 170)
                .accessibilityIdentifier("uniform-sample-mean-trace")
                Text("蓝点表示观测到的前缀均值，虚线表示解析期望。有限次模拟不保证收敛。")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("抽样次数为零时不定义样本均值。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Text("随机种子 \(result.seed) · 伪随机算法版本 \(result.generatorVersion)。这是确定性抽样，不是密码学随机数。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("uniform-sample-result")
    }

    @ViewBuilder
    private func normalSampleResultView(_ result: NormalSampleResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("模拟样本结果").font(.subheadline.bold())
            metric("抽样次数", "\(result.sampleCount)")
            metric("理论均值 E[X]", result.distribution.expectedValue.formatted())
            metric("理论方差 Var(X)", result.distribution.variance?.formatted() ?? "不可用")
            if let mean = result.mean {
                metric("样本均值", mean.formatted())
                metric("均值差", (mean - result.distribution.expectedValue).formatted())
            } else {
                metric("样本均值", "抽样次数为零，未定义")
            }
            if let variance = result.populationVariance {
                metric("样本总体方差", variance.formatted())
            } else if result.sampleCount > 0 {
                metric("样本总体方差", "超出 Binary64 可表示范围")
            }
            if let minimum = result.minimum, let maximum = result.maximum {
                metric("样本范围", "[\(minimum.formatted()), \(maximum.formatted())]")
            }
            if let interval = result.meanConfidenceInterval(at: normalMeanConfidenceLevel) {
                let lower = interval.lowerBound.formatted(.number.precision(.fractionLength(6)))
                let upper = interval.upperBound.formatted(.number.precision(.fractionLength(6)))
                metric("均值 μ 的 \(normalMeanConfidenceLevel.label) t 置信区间", "[\(lower), \(upper)]")
                metric("模型均值 μ 是否在此区间内", interval.contains(result.distribution.mean) ? "是" : "否")
                Text("这是未知方差、独立同分布正态抽样模型下的一个区间；单次运行不能估计长期覆盖率。")
                    .font(.caption2).foregroundStyle(.secondary)
            } else if result.sampleCount < 2 {
                Text("均值区间至少需要两个有效样本观测值。")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("样本方差为零或无法表示，因此不能计算均值区间。")
                    .font(.caption2).foregroundStyle(.secondary)
            }

            if result.sampleCount > 0, let counts = result.histogramCounts {
                let points = normalHistogramPlotPoints(result, counts: counts)
                Chart(points) { point in
                    BarMark(
                        x: .value("计数", point.count),
                        y: .value("Standardized bin", point.label)
                    )
                    .position(by: .value("序列", point.series))
                    .foregroundStyle(by: .value("序列", point.series))
                }
                .chartXAxisLabel("每个标准化区间的样本数")
                .chartYAxisLabel("z 区间")
                .frame(height: 220)
                .accessibilityIdentifier("normal-empirical-histogram")
                metric("低于 / 高于 μ±4σ 的样本数", "\(counts[0]) / \(counts[21])")
                Text("柱形比较观测计数与正态解析概率。20 个内部区间覆盖 μ−4σ 至 μ+4σ；两侧尾部单独计数。")
                    .font(.caption2).foregroundStyle(.secondary)
            } else if result.sampleCount > 0 {
                Text("此保存结果没有直方图摘要；重新运行以记录摘要。")
                    .font(.caption2).foregroundStyle(.secondary)
            }

            if !result.trace.isEmpty {
                Chart {
                    RuleMark(y: .value("理论均值", result.distribution.mean))
                        .foregroundStyle(.orange)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    ForEach(result.trace, id: \.sampleCount) { point in
                        LineMark(
                            x: .value("log₂（抽样次数）", log2(Double(point.sampleCount))),
                            y: .value("样本均值", point.mean)
                        ).foregroundStyle(.blue)
                        PointMark(
                            x: .value("log₂（抽样次数）", log2(Double(point.sampleCount))),
                            y: .value("样本均值", point.mean)
                        ).foregroundStyle(.blue)
                    }
                }
                .chartXAxisLabel("log₂（抽样次数）")
                .chartYAxisLabel("观测前缀均值")
                .frame(height: 170)
                .accessibilityIdentifier("normal-sample-mean-trace")
            } else if result.sampleCount == 0 {
                Text("抽样次数为零时不定义样本均值或直方图。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Text("随机种子 \(result.seed) · 伪随机算法版本 \(result.generatorVersion)。这是确定性抽样，不是密码学随机数。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("normal-sample-result")
    }

    private func normalHistogramPlotPoints(
        _ result: NormalSampleResult,
        counts: [Int]
    ) -> [NormalHistogramPlotPoint] {
        let standardNormalScale = 1 / sqrt(2.0)
        let tailProbability = 0.5 * erfc(4 * standardNormalScale)
        var points = [
            NormalHistogramPlotPoint(id: 0, label: "<−4σ", series: "观测值", count: Double(counts[0])),
            NormalHistogramPlotPoint(id: 0, label: "<−4σ", series: "理论值", count: Double(result.sampleCount) * tailProbability)
        ]
        for index in 0 ..< NormalSampleResult.histogramBinCount {
            let lowerZ = -4 + 8 * Double(index) / Double(NormalSampleResult.histogramBinCount)
            let upperZ = -4 + 8 * Double(index + 1) / Double(NormalSampleResult.histogramBinCount)
            let probability = 0.5 * (erf(upperZ * standardNormalScale) - erf(lowerZ * standardNormalScale))
            let label = "[\(lowerZ.formatted(.number.precision(.fractionLength(1)))), \(upperZ.formatted(.number.precision(.fractionLength(1)))))"
            points.append(NormalHistogramPlotPoint(id: index + 1, label: label, series: "观测值", count: Double(counts[index + 1])))
            points.append(NormalHistogramPlotPoint(id: index + 1, label: label, series: "理论值", count: Double(result.sampleCount) * probability))
        }
        points.append(
            NormalHistogramPlotPoint(
                id: NormalSampleResult.histogramBinCount + 1,
                label: ">4σ",
                series: "观测值",
                count: Double(counts[NormalSampleResult.histogramBinCount + 1])
            )
        )
        points.append(
            NormalHistogramPlotPoint(
                id: NormalSampleResult.histogramBinCount + 1,
                label: ">4σ",
                series: "理论值",
                count: Double(result.sampleCount) * tailProbability
            )
        )
        return points
    }

    private func startContinuousUniformSampling() {
        guard let lower = Double(uniformLowerBound), let upper = Double(uniformUpperBound),
              let count = Int(uniformSampleCount), let seed = UInt64(uniformSeed) else {
            uniformDiagnostic = "请输入有限区间端点、非负抽样次数和无符号整数随机种子。"
            return
        }
        let distribution: ContinuousUniformDistribution
        do { distribution = try ContinuousUniformDistribution(lowerBound: lower, upperBound: upper) }
        catch {
            uniformDiagnostic = "区间端点必须有限、顺序正确且可表示：\(error)。"
            return
        }
        guard count >= 0 else {
            uniformDiagnostic = "抽样次数不能为负数。"
            return
        }
        let study: ContinuousUniformStudy
        do { study = try ContinuousUniformStudy(distribution: distribution, sampleCount: count, seed: seed) }
        catch {
            uniformDiagnostic = "无法创建模拟设置：\(error)"
            return
        }
        if let error = onContinuousUniformStudyChange(study) {
            uniformDiagnostic = error
            return
        }

        uniformResult = nil
        uniformDiagnostic = nil
        onRunSampling(.continuousUniform(study))
    }

    private func cancelContinuousUniformSampling() {
        guard isContinuousUniformSampling else { return }
        onCancelSampling()
    }

    private func startBernoulliSampling() {
        guard let probability = Double(bernoulliProbability),
              let count = Int(bernoulliSampleCount),
              let seed = UInt64(bernoulliSeed) else {
            bernoulliDiagnostic = "请输入 [0, 1] 内的有限成功概率、非负试验次数和无符号整数随机种子。"
            return
        }
        let distribution: BernoulliDistribution
        do { distribution = try BernoulliDistribution(probabilityOfSuccess: probability) }
        catch {
            bernoulliDiagnostic = "成功概率 p 必须是 [0, 1] 内的有限数值。"
            return
        }
        guard count >= 0 else {
            bernoulliDiagnostic = "试验次数不能为负数。"
            return
        }

        let study: BernoulliStudy
        do {
            study = try BernoulliStudy(
                distribution: distribution,
                sampleCount: count,
                seed: seed,
                confidenceLevel: bernoulliConfidenceLevel
            )
        }
        catch {
            bernoulliDiagnostic = "无法创建模拟设置：\(error)"
            return
        }
        if let error = onBernoulliStudyChange(study) {
            bernoulliDiagnostic = error
            return
        }

        bernoulliDiagnostic = nil
        bernoulliResult = nil
        onRunSampling(.bernoulli(study))
    }

    private func cancelBernoulliSampling() {
        guard isBernoulliSampling else { return }
        onCancelSampling()
    }

    private func restoreBernoulliStudy(_ study: BernoulliStudy?) {
        bernoulliProbability = study.map { String($0.distribution.probabilityOfSuccess) } ?? "0.5"
        bernoulliSampleCount = study.map { String($0.sampleCount) } ?? "1000"
        bernoulliSeed = study.map { String($0.seed) } ?? "1"
        bernoulliConfidenceLevel = study?.confidenceLevel ?? .ninetyFive
        bernoulliResult = study?.result
        bernoulliDiagnostic = nil
    }

    private func updateBernoulliConfidenceLevel(_ confidenceLevel: WilsonConfidenceLevel) {
        bernoulliConfidenceLevel = confidenceLevel
        guard let bernoulliStudy else { return }
        do {
            let updatedStudy = try bernoulliStudy.settingConfidenceLevel(confidenceLevel)
            bernoulliDiagnostic = onBernoulliStudyChange(updatedStudy)
        } catch {
            bernoulliDiagnostic = "无法更新置信水平：\(error)"
        }
    }

    @ViewBuilder
    private var statisticsResult: some View {
        if let columnID = selectedStatisticsColumn ?? analysisNumericColumns.first?.id {
            switch summary(for: columnID) {
            case .success(let result):
                VStack(alignment: .leading, spacing: 8) {
                    metric("有效样本数 n", "\(result.validRows) / \(result.totalRows)")
                    metric("缺失", "\(result.missingRows)")
                    metric("无效", "\(result.invalidRows)")
                    metric("最小值", result.minimum.formatted())
                    metric("最大值", result.maximum.formatted())
                    metric("均值", result.mean.formatted())
                    metric("\(result.varianceConvention == .population ? "总体" : "样本")方差", result.variance.formatted())
                    sampleMeanInferenceResult(result)
                    Text("使用 Binary64（64 位二进制浮点数）近似计算。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(12)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("statistics-result")
            case .failure(let error):
                Label(statisticsErrorDescription(error), systemImage: "exclamationmark.circle")
                    .foregroundStyle(.orange).accessibilityIdentifier("statistics-error")
            }
        } else {
            ContentUnavailableView("没有数值列", systemImage: "number", description: Text("请添加数值列，或导入包含数值列的 CSV。"))
        }
    }

    private var chart: some View {
        let xs = xColumn ?? analysisNumericColumns.first?.id
        let ys = yColumn ?? analysisNumericColumns.dropFirst().first?.id ?? analysisNumericColumns.first?.id
        let plottedRowIndices = DataChartSampling.rowIndices(
            count: analysisTable.rowIDs.count,
            limit: DataChartSampling.maximumPlottedRows
        )
        return Chart {
            if let xs, let ys, let x = analysisTable.column(id: xs), let y = analysisTable.column(id: ys) {
                ForEach(plottedRowIndices, id: \.self) { index in
                    if case let .number(xValue) = x.cells[index], case let .number(yValue) = y.cells[index] {
                        PointMark(x: .value(x.name, xValue), y: .value(y.name, yValue))
                                .accessibilityLabel("分析样本第 \(index + 1) 行：\(x.name) \(xValue)，\(y.name) \(yValue)")
                    }
                }
            }
        }
        .chartXAxisLabel(xs.flatMap { analysisTable.column(id: $0)?.name } ?? "横轴 X")
        .chartYAxisLabel(ys.flatMap { analysisTable.column(id: $0)?.name } ?? "纵轴 Y")
    }

    @ViewBuilder
    private var pearsonCorrelationResultView: some View {
        if let xID = xColumn ?? analysisNumericColumns.first?.id,
           let yID = yColumn ?? analysisNumericColumns.dropFirst().first?.id ?? analysisNumericColumns.first?.id {
            VStack(alignment: .leading, spacing: 8) {
                Text("皮尔逊相关系数（Pearson）").font(.subheadline.weight(.semibold))
                switch pearsonCorrelationSummary(xColumnID: xID, yColumnID: yID) {
                case .success(let summary):
                    if let coefficient = summary.coefficient {
                        metric("皮尔逊相关系数 r", coefficient.formatted(.number.precision(.fractionLength(0 ... 6))))
                        Picker("相关系数置信水平", selection: $pearsonConfidenceLevel) {
                            ForEach(MeanConfidenceLevel.allCases) { level in
                                Text(level.label).tag(level)
                            }
                        }
                        .accessibilityIdentifier("pearson-correlation-confidence-level")
                        switch pearsonCorrelationInterval(for: summary) {
                        case .success(let interval):
                            metric(
                            "总体相关系数的 \(pearsonConfidenceLevel.label) Fisher z 近似置信区间",
                                "[\(interval.lowerBound.formatted(.number.precision(.fractionLength(4)))), \(interval.upperBound.formatted(.number.precision(.fractionLength(4))))]"
                            )
                            Text("完整数据对 n = \(interval.validRows) · Fisher z 标准误 = \(interval.fisherZStandardError.formatted())")
                                .font(.caption2).foregroundStyle(.secondary)
                        case .failure(let error):
                            Text(pearsonCorrelationInferenceErrorDescription(error))
                                .font(.caption2).foregroundStyle(.secondary)
                                .accessibilityIdentifier("pearson-correlation-interval-status")
                        }
                    } else {
                        metric("皮尔逊相关系数 r", "所选列为常数，无法定义")
                    }
                    metric("完整数据对", "\(summary.validRows) / \(summary.totalRows)")
                    metric("含缺失值的数据对", "\(summary.missingRows)")
                    metric("含无效值的数据对", "\(summary.invalidRows)")
                case .failure(let error):
                    Label(statisticsErrorDescription(error), systemImage: "exclamationmark.circle")
                        .font(.caption).foregroundStyle(.orange)
                        .accessibilityIdentifier("pearson-correlation-error")
                }
                Text("皮尔逊相关系数 r 描述线性关联。Fisher z 区间是近似区间，假设数据对相互独立且服从二元正态分布；它不是显著性检验，也不能说明因果关系。数据对按上方缺失值策略处理；同一行可能同时计入缺失和无效。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding(12)
            .background(.background, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityIdentifier("pearson-correlation-result")
        }
    }

    private func pearsonCorrelationSummary(
        xColumnID: ColumnID,
        yColumnID: ColumnID
    ) -> Result<PearsonCorrelationSummary, any Error> {
        do {
            return .success(try PearsonCorrelation.summarize(
                analysisTable,
                xColumnID: xColumnID,
                yColumnID: yColumnID,
                missingPolicy: missingPolicy
            ))
        } catch {
            return .failure(error)
        }
    }

    private func pearsonCorrelationInterval(
        for summary: PearsonCorrelationSummary
    ) -> Result<PearsonCorrelationConfidenceInterval, PearsonCorrelationInferenceError> {
        do {
            return .success(try PearsonCorrelationInference.confidenceInterval(
                for: summary,
                at: pearsonConfidenceLevel
            ))
        } catch let error as PearsonCorrelationInferenceError {
            return .failure(error)
        } catch {
            return .failure(.unrepresentableInterval)
        }
    }

    private func pearsonCorrelationInferenceErrorDescription(_ error: PearsonCorrelationInferenceError) -> String {
        switch error {
        case let .insufficientObservations(required, actual):
            "Fisher z 区间至少需要 \(required) 个完整数据对；当前 n = \(actual)。"
        case .undefinedCorrelation:
            "所选列为常数，无法定义相关系数区间。"
        case .perfectSampleCorrelation:
            "样本相关系数恰为 −1 或 1 时，无法计算 Fisher z 区间。"
        case .unrepresentableInterval:
            "相关系数区间端点无法表示为有限 Binary64 数值。"
        }
    }

    @ViewBuilder
    private var numericHistogramResult: some View {
        if let columnID = selectedStatisticsColumn ?? analysisNumericColumns.first?.id,
           let column = analysisTable.column(id: columnID) {
            switch numericHistogramSummary(for: columnID) {
            case .success(let summary):
                VStack(alignment: .leading, spacing: 8) {
                    Chart {
                        ForEach(summary.bins.filter { $0.count > 0 }, id: \.index) { bin in
                            if bin.lowerBound == bin.upperBound {
                                BarMark(x: .value(column.name, bin.lowerBound), y: .value("行数", bin.count), width: .fixed(18))
                                    .accessibilityLabel("\(column.name) = \(bin.lowerBound)，\(bin.count) 行")
                            } else {
                                BarMark(
                                    xStart: .value("区间下界", bin.lowerBound),
                                    xEnd: .value("区间上界", bin.upperBound),
                                    y: .value("行数", bin.count)
                                )
                                .accessibilityLabel("\(bin.lowerBound) 至 \(bin.upperBound)\(bin.includesUpperBound ? "]" : ")")，\(bin.count) 行")
                            }
                        }
                    }
                    .chartXAxisLabel(column.name)
                    .chartYAxisLabel("行数")
                    .frame(height: 150)
                    .accessibilityIdentifier("data-numeric-histogram")
                    metric("有效样本数 n", "\(summary.validRows) / \(summary.totalRows)")
                    metric("缺失", "\(summary.missingRows)")
                    metric("无效", "\(summary.invalidRows)")
                    Text("区间等宽；最后一个区间包含上端点。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(12)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("numeric-histogram-result")
            case .failure(let error):
                Label(numericHistogramErrorDescription(error), systemImage: "exclamationmark.circle")
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("numeric-histogram-error")
            }
        } else {
            ContentUnavailableView("没有数值列", systemImage: "number", description: Text("请添加数值列以查看分布。"))
        }
    }

    private var transformPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("分析样本").font(.headline)
            Text("处理步骤按顺序执行；所有更改仅作用于分析副本。")
                .font(.caption).foregroundStyle(.secondary)
            if materializationProvenance != nil {
                Label("由已保存的源数据快照和分析步骤生成。", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("analysis-materialization-provenance")
            }
            Text("分析样本：\(analysisTable.rowIDs.count) / \(table.rowIDs.count) 行")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("analysis-sample-count")
            ForEach(Array(transformPipeline.steps.enumerated()), id: \.offset) { index, step in
                HStack {
                    Text("\(index + 1). \(transformDescription(step))")
                        .font(.caption)
                        .accessibilityIdentifier("analysis-transform-\(index)")
                    Spacer(minLength: 4)
                    if transformReceipts.indices.contains(index) {
                        Text(transformReceiptDescription(transformReceipts[index]))
                            .font(.caption2).foregroundStyle(.secondary)
                            .accessibilityIdentifier("analysis-transform-receipt-\(index)")
                    }
                    if case let .computedNumericColumn(_, name, expression) = step {
                        Button("编辑计算列 \(name)", systemImage: "pencil") {
                            editingComputedColumnStepIndex = index
                            calculatedColumnName = name
                            calculatedExpression = expression
                        }
                        .labelStyle(.iconOnly)
                        .accessibilityIdentifier("analysis-edit-calculated-column-\(index)")
                    }
                    Spacer(minLength: 4)
                    Button("上移第 \(index + 1) 个步骤", systemImage: "arrow.up") {
                        diagnostic = onMoveTransformStep(index, index - 1)
                    }
                    .labelStyle(.iconOnly)
                    .disabled(!canMoveTransformStep(at: index, by: -1))
                    .accessibilityIdentifier("analysis-move-step-up-\(index)")
                    Button("下移第 \(index + 1) 个步骤", systemImage: "arrow.down") {
                        diagnostic = onMoveTransformStep(index, index + 1)
                    }
                    .labelStyle(.iconOnly)
                    .disabled(!canMoveTransformStep(at: index, by: 1))
                    .accessibilityIdentifier("analysis-move-step-down-\(index)")
                    Button("移除第 \(index + 1) 个步骤", systemImage: "minus.circle") {
                        diagnostic = onRemoveTransformStep(index)
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("analysis-remove-step-\(index)")
                }
            }
            if !transformPipeline.isEmpty {
                HStack {
                    Button("将分析样本生成新文档", systemImage: "doc.on.doc") {
                        isMaterializeConfirmationPresented = true
                    }
                    .disabled(isSaving)
                    .accessibilityIdentifier("analysis-materialize")
                    Button("清空分析步骤", systemImage: "xmark.circle") {
                        diagnostic = onClearTransformPipeline()
                    }
                    .accessibilityIdentifier("analysis-clear-filters")
                }
            }
            if !analysisNumericColumns.isEmpty {
                Text(editingComputedColumnStepIndex == nil ? "创建计算数值列" : "编辑计算数值列")
                    .font(.subheadline.weight(.semibold))
                TextField("列名", text: $calculatedColumnName)
                    .accessibilityIdentifier("analysis-calculated-column-name")
                DataCalculatedExpressionEditor(
                    expression: $calculatedExpression,
                    columns: analysisNumericColumns,
                    path: "root"
                )
                if calculatedExpression.isWithinEvaluationBudget,
                   !calculatedExpression.referencedColumnIDs.isEmpty {
                    Button(editingComputedColumnStepIndex == nil ? "添加计算列" : "保存计算列", systemImage: "function") {
                        if let editingComputedColumnStepIndex {
                            diagnostic = onUpdateComputedNumericColumn(editingComputedColumnStepIndex, calculatedColumnName, calculatedExpression)
                            if diagnostic == nil { self.editingComputedColumnStepIndex = nil }
                        } else {
                            diagnostic = onAddComputedNumericColumn(calculatedColumnName, calculatedExpression)
                        }
                    }
                    .disabled(hasGroupedSummary || calculatedColumnName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier(editingComputedColumnStepIndex == nil ? "analysis-add-calculated-column" : "analysis-save-calculated-column")
                    if editingComputedColumnStepIndex != nil {
                        Button("取消计算列编辑") {
                            editingComputedColumnStepIndex = nil
                        }
                        .accessibilityIdentifier("analysis-cancel-calculated-column-edit")
                    }
                } else {
                    Text("请构造有限值表达式，并至少引用一个数值列。支持嵌套四则运算、乘方、平方根、正弦和余弦；三角函数的输入单位为弧度。")
                        .font(.caption2).foregroundStyle(.secondary)
                        .accessibilityIdentifier("analysis-calculated-expression-help")
                }
                Text("列引用始终绑定到稳定列身份。缺失、无效和未定义的行结果会保留各自状态。")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("analysis-calculated-column-help")
            } else {
                Text("请先添加数值列，再创建计算值。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !analysisCategoryColumns.isEmpty {
                Picker("类别筛选列", selection: Binding(
                    get: { dataColumnPickerSelection(filterColumn, among: analysisCategoryColumns) },
                    set: { filterColumn = $0; filterValue = "" }
                )) {
                    ForEach(analysisCategoryColumns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                }
                .accessibilityIdentifier("analysis-filter-column")
                if let columnID = filterColumn ?? analysisCategoryColumns.first?.id,
                   analysisTable.column(id: columnID) != nil {
                    TextField("类别精确值", text: $filterValue)
                        .accessibilityIdentifier("analysis-filter-value")
                    Button("添加类别筛选", systemImage: "line.3.horizontal.decrease.circle") {
                        diagnostic = onAddCategoryFilter(columnID, filterValue)
                    }
                    .disabled(filterValue.isEmpty || hasTerminalTransform)
                    .accessibilityIdentifier("analysis-add-filter")
                }
            }
            if !analysisTextColumns.isEmpty {
                Picker("文本筛选列", selection: Binding(
                    get: { dataColumnPickerSelection(textFilterColumn, among: analysisTextColumns) },
                    set: { textFilterColumn = $0; textFilterValue = "" }
                )) {
                    ForEach(analysisTextColumns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                }
                .accessibilityIdentifier("analysis-text-filter-column")
                if let columnID = textFilterColumn ?? analysisTextColumns.first?.id,
                   analysisTable.column(id: columnID) != nil {
                    TextField("文本精确值", text: $textFilterValue)
                        .accessibilityIdentifier("analysis-text-filter-value")
                    Button("添加文本筛选", systemImage: "line.3.horizontal.decrease.circle") {
                        diagnostic = onAddTextFilter(columnID, textFilterValue)
                    }
                    .disabled(textFilterValue.isEmpty || hasTerminalTransform)
                    .accessibilityIdentifier("analysis-add-text-filter")
                }
            }
            if !analysisNumericColumns.isEmpty {
                Picker("数值区间筛选列", selection: Binding(
                    get: { dataColumnPickerSelection(numericFilterColumn, among: analysisNumericColumns) },
                    set: {
                        numericFilterColumn = $0
                        numericFilterMinimum = ""
                        numericFilterMaximum = ""
                    }
                )) {
                    ForEach(analysisNumericColumns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                }
                .accessibilityIdentifier("analysis-range-column")
                HStack {
                    TextField("最小值（含端点）", text: $numericFilterMinimum)
                        .accessibilityIdentifier("analysis-range-minimum")
                    TextField("最大值（含端点）", text: $numericFilterMaximum)
                        .accessibilityIdentifier("analysis-range-maximum")
                }
                if let columnID = numericFilterColumn ?? analysisNumericColumns.first?.id,
                   let bounds = numericRangeBounds {
                    Button("添加数值区间筛选", systemImage: "line.3.horizontal.decrease.circle") {
                        diagnostic = onAddNumericRangeFilter(columnID, bounds.minimum, bounds.maximum)
                    }
                    .disabled(hasTerminalTransform)
                    .accessibilityIdentifier("analysis-add-numeric-range")
                } else {
                    Text("请输入有限端点，且最小值不得大于最大值。")
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("analysis-range-diagnostic")
                }
            }
            if !categoryColumns.isEmpty {
                Picker("替换缺失类别的列", selection: Binding(
                    get: { dataColumnPickerSelection(missingCategoryReplacementColumn, among: categoryColumns) },
                    set: { missingCategoryReplacementColumn = $0 }
                )) {
                    ForEach(categoryColumns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                }
                .accessibilityIdentifier("analysis-missing-category-replacement-column")
                TextField("替换类别", text: $missingCategoryReplacementValue)
                    .accessibilityIdentifier("analysis-missing-category-replacement-value")
                if let columnID = missingCategoryReplacementColumn ?? categoryColumns.first?.id,
                   !missingCategoryReplacementValue.isEmpty {
                    Button("在分析副本中替换缺失类别", systemImage: "tag") {
                        diagnostic = onAddMissingCategoryReplacement(columnID, missingCategoryReplacementValue)
                    }
                    .disabled(hasTerminalTransform)
                    .accessibilityIdentifier("analysis-fill-missing-categories")
                } else {
                    Text("请输入非空类别。无效值保持不变。")
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("analysis-missing-category-replacement-diagnostic")
                }
            }
            if !textColumns.isEmpty {
                Picker("替换缺失文本的列", selection: Binding(
                    get: { dataColumnPickerSelection(missingTextReplacementColumn, among: textColumns) },
                    set: { missingTextReplacementColumn = $0 }
                )) {
                    ForEach(textColumns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                }
                .accessibilityIdentifier("analysis-missing-text-replacement-column")
                TextField("替换文本", text: $missingTextReplacementValue)
                    .accessibilityIdentifier("analysis-missing-text-replacement-value")
                if let columnID = missingTextReplacementColumn ?? textColumns.first?.id {
                    Button("在分析副本中替换缺失文本", systemImage: "text.badge.plus") {
                        diagnostic = onAddMissingTextReplacement(columnID, missingTextReplacementValue)
                    }
                    .disabled(hasTerminalTransform)
                    .accessibilityIdentifier("analysis-fill-missing-text")
                    Text("只替换缺失单元格；无效值和源表保持不变。")
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("analysis-missing-text-replacement-help")
                }
                Picker("规范化文本列", selection: Binding(
                    get: { dataColumnPickerSelection(textNormalizationColumn, among: analysisTextColumns) },
                    set: { textNormalizationColumn = $0 }
                )) {
                    ForEach(analysisTextColumns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                }
                .accessibilityIdentifier("analysis-text-normalization-column")
                Picker("文本处理方式", selection: $textNormalizationMode) {
                    Text("去除首尾空白").tag(TextNormalizationMode.trimWhitespace)
                    Text("转换为小写").tag(TextNormalizationMode.lowercase)
                    Text("转换为大写").tag(TextNormalizationMode.uppercase)
                }
                .accessibilityIdentifier("analysis-text-normalization-mode")
                if let columnID = textNormalizationColumn ?? analysisTextColumns.first?.id {
                    Button("规范化分析副本中的文本", systemImage: "textformat") {
                        diagnostic = onAddTextNormalization(columnID, textNormalizationMode)
                    }
                    .disabled(hasTerminalTransform)
                    .accessibilityIdentifier("analysis-normalize-text")
                    Text("只更改有效文本单元格；缺失值、无效值、行标识和源表保持不变。")
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("analysis-normalize-text-help")
                }
            }
            if !table.columns.isEmpty {
                Picker("要求此列为有效值", selection: Binding(
                    get: { dataColumnPickerSelection(validValueFilterColumn, among: table.columns) },
                    set: { validValueFilterColumn = $0 }
                )) {
                    ForEach(table.columns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                }
                .accessibilityIdentifier("analysis-valid-value-column")
                if let columnID = validValueFilterColumn ?? table.columns.first?.id {
                    Button("仅保留有效行", systemImage: "line.3.horizontal.decrease.circle") {
                        diagnostic = onAddValidValueFilter(columnID)
                    }
                    .disabled(hasTerminalTransform)
                    .accessibilityIdentifier("analysis-add-valid-value-filter")
                }
            }
            if table.columns.count > 1 {
                Menu("保留列（\(projectedColumnIDs.count) 列）", systemImage: "rectangle.split.3x1") {
                    ForEach(table.columns, id: \.id) { column in
                        Toggle(column.name, isOn: Binding(
                            get: { projectedColumnIDs.contains(column.id) },
                            set: { isSelected in
                                if isSelected {
                                    projectedColumnIDs.insert(column.id)
                                } else if projectedColumnIDs.count > 1 {
                                    projectedColumnIDs.remove(column.id)
                                }
                            }
                        ))
                        .accessibilityIdentifier("analysis-project-column-\(column.id.rawValue)")
                    }
                }
                .accessibilityIdentifier("analysis-project-columns-menu")
                Button("在分析副本中仅保留所选列", systemImage: "rectangle.compress.vertical") {
                    diagnostic = onAddColumnProjection(table.columns.map(\.id).filter(projectedColumnIDs.contains))
                }
                .disabled(hasTerminalTransform || projectedColumnIDs.isEmpty || projectedColumnIDs.count == table.columns.count)
                .accessibilityIdentifier("analysis-project-columns")
            }
            if !analysisCategoryColumns.isEmpty, !analysisNumericColumns.isEmpty {
                Picker("分组类别列", selection: Binding(
                    get: { dataColumnPickerSelection(groupedCategoryColumnID, among: analysisCategoryColumns) },
                    set: { groupedCategoryColumnID = $0 }
                )) {
                    ForEach(analysisCategoryColumns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                }
                .accessibilityIdentifier("analysis-group-category-column")
                Picker("汇总数值列", selection: Binding(
                    get: { dataColumnPickerSelection(groupedNumericColumnID, among: analysisNumericColumns) },
                    set: { groupedNumericColumnID = $0 }
                )) {
                    ForEach(analysisNumericColumns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                }
                .accessibilityIdentifier("analysis-group-numeric-column")
                Text("使用上方设置的缺失值策略和方差定义。")
                    .font(.caption2).foregroundStyle(.secondary)
                if let groupColumnID = groupedCategoryColumnID ?? analysisCategoryColumns.first?.id,
                   let valueColumnID = groupedNumericColumnID ?? analysisNumericColumns.first?.id {
                    Button("按类别汇总数值", systemImage: "chart.bar.xaxis") {
                        diagnostic = onAddGroupedNumericSummary(
                            groupColumnID, valueColumnID, missingPolicy, varianceConvention
                        )
                    }
                    .disabled(hasTerminalTransform)
                    .accessibilityIdentifier("analysis-add-grouped-summary")
                }
            } else if analysisCategoryColumns.isEmpty || analysisNumericColumns.isEmpty {
                Text("请添加类别列和数值列，再按组汇总。")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("analysis-group-summary-requirements")
            }
            if hasGroupedSummary, let groupedNumericSummary {
                groupedNumericSummaryResult(groupedNumericSummary)
            }
            if !numericColumns.isEmpty {
                Picker("替换数值缺失的列", selection: Binding(
                    get: { dataColumnPickerSelection(missingReplacementColumn, among: numericColumns) },
                    set: { missingReplacementColumn = $0 }
                )) {
                    ForEach(numericColumns, id: \.id) { column in Text(column.name).tag(Optional(column.id)) }
                }
                .accessibilityIdentifier("analysis-missing-replacement-column")
                TextField("替换数值", text: $missingReplacementValue)
                    .accessibilityIdentifier("analysis-missing-replacement-value")
                if let columnID = missingReplacementColumn ?? numericColumns.first?.id,
                   let value = numericMissingReplacementNumber {
                    Button("在分析副本中替换缺失数值", systemImage: "wand.and.stars") {
                        diagnostic = onAddMissingNumberReplacement(columnID, value)
                    }
                    .disabled(hasTerminalTransform)
                    .accessibilityIdentifier("analysis-fill-missing-numbers")
                } else {
                    Text("请输入有限数值。无效值保持不变。")
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("analysis-missing-replacement-diagnostic")
                }
            }
            if table.columns.isEmpty {
                Text("请添加列，再筛选分析样本。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("analysis-transform-panel")
    }

    @ViewBuilder
    private var computedColumnPreview: some View {
        let calculatedColumns = transformPipeline.steps.compactMap { step -> (ColumnID, String)? in
            guard case let .computedNumericColumn(id, name, _) = step else { return nil }
            return (id, name)
        }
        if !calculatedColumns.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(calculatedColumns.indices, id: \.self) { index in
                    let (id, name) = calculatedColumns[index]
                    if let column = analysisTable.column(id: id) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(name) 的计算值").font(.headline)
                            ScrollView {
                                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                                    ForEach(Array(analysisTable.rowIDs.enumerated()), id: \.element) { index, rowID in
                                        if column.cells.indices.contains(index) {
                                            GridRow {
                                                Text("分析样本第 \(index + 1) 行").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                                                    .accessibilityIdentifier("analysis-calculated-column-row-\(rowID.rawValue)")
                                                Text(computedCellText(column.cells[index])).font(.caption.monospacedDigit())
                                                    .accessibilityLabel("分析样本第 \(index + 1) 行的计算值：\(cellAccessibilityDescription(column.cells[index]))")
                                            }
                                        }
                                    }
                                }
                            }
                            .frame(maxHeight: 150)
                            .accessibilityIdentifier("analysis-calculated-column-preview-\(id.rawValue)")
                        }
                    }
                }
            }
        }
    }

    private func transformDescription(_ step: DataTransformStep) -> String {
        switch step {
        case let .categoryEquals(columnID, value):
            "\(table.column(id: columnID)?.name ?? columnID.rawValue) 等于 \(value)"
        case let .textEquals(columnID, value):
            "\(table.column(id: columnID)?.name ?? columnID.rawValue) 的文本值等于 \(value)"
        case let .numberBetween(columnID, minimum, maximum):
            "\(table.column(id: columnID)?.name ?? columnID.rawValue) 在区间 [\(minimum), \(maximum)] 内"
        case let .requireValidValue(columnID):
            "\(table.column(id: columnID)?.name ?? columnID.rawValue) 为有效值"
        case let .replaceMissingNumber(columnID, value):
            "将 \(table.column(id: columnID)?.name ?? columnID.rawValue) 的缺失值替换为 \(value)"
        case let .replaceMissingCategory(columnID, value):
            "将 \(table.column(id: columnID)?.name ?? columnID.rawValue) 的缺失类别替换为 \(value)"
        case let .replaceMissingText(columnID, value):
            "将 \(table.column(id: columnID)?.name ?? columnID.rawValue) 的缺失文本替换为 \(value)"
        case let .normalizeText(columnID, mode):
            "规范化 \(table.column(id: columnID)?.name ?? columnID.rawValue)：\(textNormalizationTitle(mode))"
        case let .projectColumns(columnIDs):
            "仅保留列：\(columnIDs.compactMap { table.column(id: $0)?.name }.joined(separator: "、"))"
        case let .groupedNumericSummary(groupColumnID, valueColumnID, _, _):
            "按 \(table.column(id: groupColumnID)?.name ?? groupColumnID.rawValue) 汇总 \(table.column(id: valueColumnID)?.name ?? valueColumnID.rawValue)"
        case let .computedNumericColumn(_, name, expression):
            "\(name) = \(expressionDescription(expression))"
        }
    }

    private func textNormalizationTitle(_ mode: TextNormalizationMode) -> String {
        switch mode {
        case .trimWhitespace: "去除首尾空白"
        case .lowercase: "转换为小写"
        case .uppercase: "转换为大写"
        }
    }

    private func expressionDescription(_ expression: DataExpression) -> String {
        switch expression {
        case let .number(value): value
        case .pi: "π"
        case let .column(id): analysisTable.column(id: id)?.name ?? id.rawValue
        case let .negate(operand): "−(\(expressionDescription(operand)))"
        case let .squareRoot(operand): "√(\(expressionDescription(operand)))"
        case let .sine(operand): "sin(\(expressionDescription(operand)))"
        case let .cosine(operand): "cos(\(expressionDescription(operand)))"
        case let .add(lhs, rhs): "(\(expressionDescription(lhs)) + \(expressionDescription(rhs)))"
        case let .subtract(lhs, rhs): "(\(expressionDescription(lhs)) − \(expressionDescription(rhs)))"
        case let .multiply(lhs, rhs): "(\(expressionDescription(lhs)) × \(expressionDescription(rhs)))"
        case let .divide(lhs, rhs): "(\(expressionDescription(lhs)) ÷ \(expressionDescription(rhs)))"
        case let .power(lhs, rhs): "(\(expressionDescription(lhs)) ^ \(expressionDescription(rhs)))"
        }
    }

    private func computedCellText(_ cell: TableCell) -> String {
        if case .missing = cell { return "缺失" }
        return displayText(cell)
    }

    private func canMoveTransformStep(at index: Int, by offset: Int) -> Bool {
        let destination = index + offset
        guard transformPipeline.steps.indices.contains(index),
              transformPipeline.steps.indices.contains(destination) else { return false }
        if case .groupedNumericSummary = transformPipeline.steps[index] { return false }
        if case .groupedNumericSummary = transformPipeline.steps[destination], offset > 0 { return false }
        if case .computedNumericColumn = transformPipeline.steps[index] { return false }
        if case .computedNumericColumn = transformPipeline.steps[destination], offset > 0 { return false }
        return true
    }

    private func transformReceiptDescription(_ receipt: DataTransformStepReceipt) -> String {
        if case .computedNumericColumn = receipt.step {
            return "\(receipt.outputColumns) 列；计算了 \(receipt.changedCells) 行"
        }
        if case .normalizeText = receipt.step {
            return "已规范化 \(receipt.changedCells) 个文本单元格"
        }
        if receipt.changedCells > 0 {
            return "已替换 \(receipt.changedCells) 个缺失单元格"
        }
        if case .replaceMissingNumber = receipt.step {
            return "没有缺失单元格需要替换"
        }
        if case .replaceMissingCategory = receipt.step {
            return "没有缺失单元格需要替换"
        }
        if case .replaceMissingText = receipt.step {
            return "没有缺失单元格需要替换"
        }
        if case .projectColumns = receipt.step {
            return "保留 \(receipt.outputColumns) / \(receipt.inputColumns) 列"
        }
        if case .groupedNumericSummary = receipt.step {
            return "\(receipt.outputRows) 组；排除 \(receipt.excludedRows) 行"
        }
        return "排除 \(receipt.excludedRows) 行"
    }

    private var numericRangeBounds: (minimum: Double, maximum: Double)? {
        guard let minimum = Double(numericFilterMinimum.trimmingCharacters(in: .whitespacesAndNewlines)),
              let maximum = Double(numericFilterMaximum.trimmingCharacters(in: .whitespacesAndNewlines)),
              minimum.isFinite, maximum.isFinite, minimum <= maximum else { return nil }
        return (minimum, maximum)
    }

    private var numericMissingReplacementNumber: Double? {
        guard let value = Double(missingReplacementValue.trimmingCharacters(in: .whitespacesAndNewlines)),
              value.isFinite else { return nil }
        return value
    }

    @ViewBuilder
    private func groupedNumericSummaryResult(_ summary: GroupedNumericSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("分组数值汇总").font(.subheadline.weight(.semibold))
            metric("缺失值策略", summary.missingPolicy == .reject ? "发现问题时停止" : "排除不完整行")
            metric("方差口径", varianceConventionTitle(summary.varianceConvention))
            metric("有效数据对", "\(summary.validRows) / \(summary.totalRows)")
            metric("含缺失值的行", "\(summary.missingRows)")
            metric("含无效值的行", "\(summary.invalidRows)")
            Chart {
                ForEach(summary.groups, id: \.category) { group in
                    BarMark(
                        x: .value("均值", group.mean),
                        y: .value("类别", group.category.isEmpty ? "（空文本）" : group.category)
                    )
                    .accessibilityLabel(
                        "\(group.category.isEmpty ? "（空文本）" : group.category)，样本数 n=\(group.count)，均值=\(group.mean.formatted())，\(varianceConventionTitle(summary.varianceConvention))方差 \(group.variance?.formatted() ?? "未定义")"
                    )
                }
            }
            .chartXAxisLabel("均值 \(table.column(id: summary.valueColumnID)?.name ?? "数值")")
            .chartYAxisLabel(table.column(id: summary.groupColumnID)?.name ?? "类别")
            .frame(height: max(150, CGFloat(summary.groups.count) * 32))
            ForEach(summary.groups, id: \.category) { group in
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.category.isEmpty ? "（空文本）" : group.category)
                        .font(.caption.weight(.semibold))
                    Text("样本数 n=\(group.count) · 均值 \(group.mean.formatted()) · \(varianceConventionTitle(summary.varianceConvention))方差 \(group.variance?.formatted() ?? "未定义（n < 2）") · 范围 [\(group.minimum.formatted()), \(group.maximum.formatted())]")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("grouped-summary-\(summary.groups.firstIndex(of: group) ?? 0)")
            }
        }
        .padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityIdentifier("grouped-numeric-summary-result")
    }

    @ViewBuilder
    private var categoryStatisticsResult: some View {
        if let columnID = selectedCategoryColumn ?? analysisCategoryColumns.first?.id {
            switch categorySummary(for: columnID) {
            case .success(let result):
                let chartFrequencies = CategoryFrequencyPresentation.topFrequencies(from: result.frequencies)
                let omittedCategoryCount = result.frequencies.count - chartFrequencies.count
                VStack(alignment: .leading, spacing: 8) {
                    metric("有效样本数 n", "\(result.validRows) / \(result.totalRows)")
                    metric("缺失", "\(result.missingRows)")
                    metric("无效", "\(result.invalidRows)")
                    Chart {
                        ForEach(chartFrequencies, id: \.category) { entry in
                            BarMark(
                                x: .value("频数", entry.count),
                                y: .value("类别", entry.category)
                            )
                        }
                    }
                    .chartXAxisLabel("频数")
                    .chartYAxisLabel("类别")
                    .frame(height: max(130, CGFloat(chartFrequencies.count) * 30))
                    .accessibilityIdentifier("category-statistics-chart")
                    Text(omittedCategoryCount == 0
                         ? "已显示全部 \(result.frequencies.count) 个类别。"
                         : "图表显示频数最高的 \(chartFrequencies.count) 类，共 \(result.frequencies.count) 类；其余 \(omittedCategoryCount) 类未绘制，但仍参与完整统计。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(12)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("category-statistics-result")
            case .failure(let error):
                Label(categoricalStatisticsErrorDescription(error), systemImage: "exclamationmark.circle")
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("category-statistics-error")
            }
        } else {
            ContentUnavailableView(
                "没有类别列",
                systemImage: "tag",
                description: Text("添加类别列并填写数据，即可统计各类别的出现次数。")
            )
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .accessibilityIdentifier("metric-\(title.lowercased().replacingOccurrences(of: " ", with: "-"))")
        }
        .font(.callout)
    }

    private func varianceConventionTitle(_ convention: VarianceConvention) -> String {
        switch convention {
        case .population: "总体"
        case .sample: "样本"
        }
    }

    private func binomialProbabilityLabel(_ probability: Double, logMass: Double) -> String {
        BinomialProbabilityValueFormatting.string(from: probability, logMass: logMass)
    }

    private func binomialPMFWindow(
        _ distribution: BinomialDistribution,
        firstSuccessSelection: Binding<Int?>,
        highlightedSuccessCount: Int? = nil,
        idPrefix: String = "binomial-pmf"
    ) -> some View {
        let maximumStart = max(0, distribution.trialCount - 60)
        let roundedExpected = distribution.expectedValue.rounded()
        let defaultStart: Int
        if roundedExpected <= 30 {
            defaultStart = 0
        } else if roundedExpected >= Double(maximumStart) - 30 {
            defaultStart = maximumStart
        } else {
            defaultStart = Int(roundedExpected) - 30
        }
        let firstSuccess = min(max(0, firstSuccessSelection.wrappedValue ?? defaultStart), maximumStart)
        let lastSuccess = firstSuccess + min(60, distribution.trialCount - firstSuccess)
        let points = (firstSuccess ... lastSuccess).map { successes in
            (successes, distribution.probabilityMass(at: successes))
        }

        return VStack(alignment: .leading, spacing: 6) {
            Text("二项分布概率质量函数（PMF）").font(.caption).foregroundStyle(.secondary)
            if maximumStart > 0 {
                Stepper(
                    "显示的起始成功次数 k：\(firstSuccess)",
                    value: Binding(
                        get: { firstSuccess },
                        set: { firstSuccessSelection.wrappedValue = $0 }
                    ),
                    in: 0 ... maximumStart
                )
                .accessibilityIdentifier("\(idPrefix)-window-start")
            }
            if points.contains(where: { $0.1 > 0 }) {
                Chart {
                    ForEach(points, id: \.0) { point in
                        BarMark(
                            x: .value("成功次数", point.0),
                            y: .value("概率", point.1)
                        )
                        .accessibilityLabel("P(K = \(point.0)) = \(point.1)")
                    }
                    if let highlightedSuccessCount,
                       (firstSuccess ... lastSuccess).contains(highlightedSuccessCount) {
                        RuleMark(x: .value("观测到的成功次数 K", highlightedSuccessCount))
                            .foregroundStyle(.red)
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    }
                }
                .chartXAxisLabel("成功次数（当前显示范围）")
                .chartYAxisLabel("概率")
                .frame(height: 130)
                .accessibilityIdentifier("\(idPrefix)-chart")
            } else {
                Text("当前显示的计数范围内没有可显示的概率质量。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Text("当前显示 k = \(firstSuccess)…\(lastSuccess)，完整范围为 0…\(distribution.trialCount)；显示区间内的概率质量不会重新归一化。")
                .font(.caption2).foregroundStyle(.secondary)
            if let highlightedSuccessCount {
                Text((firstSuccess ... lastSuccess).contains(highlightedSuccessCount)
                     ? "虚线标记本次观测到的 K = \(highlightedSuccessCount)；对应柱形表示该值的理论概率。"
                     : "本次观测到 K = \(highlightedSuccessCount)，超出当前显示范围。移动显示窗口可查看其理论概率。")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("\(idPrefix)-observed-count")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(idPrefix)-window")
    }

    private func axisSelection(_ binding: Binding<ColumnID?>) -> Binding<ColumnID?> {
        Binding(
            get: { dataColumnPickerSelection(binding.wrappedValue, among: analysisNumericColumns) },
            set: { binding.wrappedValue = $0 }
        )
    }

    private enum PendingTableDeletion {
        case row(RowID)
        case column(ColumnID)

        var actionTitle: String {
            switch self {
            case .row: "删除行"
            case .column: "删除列"
            }
        }

        var message: String {
            switch self {
            case .row: "确定删除此行及其单元格内容？"
            case .column: "确定删除此列及其中所有数据？"
            }
        }
    }

    private func summary(for columnID: ColumnID) -> Result<NumericSummary, Error> {
        do {
            return .success(try DescriptiveStatistics.summarize(
                analysisTable,
                columnID: columnID,
                missingPolicy: missingPolicy,
                varianceConvention: varianceConvention
            ))
        } catch { return .failure(error) }
    }

    @ViewBuilder
    private func sampleMeanInferenceResult(_ summary: NumericSummary) -> some View {
        switch sampleMeanInterval(for: summary) {
        case .success(let interval):
            VStack(alignment: .leading, spacing: 4) {
                metric(
                    "均值的 \(statisticsConfidenceLevel.label) Student t 置信区间",
                    "[\(interval.lowerBound.formatted(.number.precision(.fractionLength(4)))), \(interval.upperBound.formatted(.number.precision(.fractionLength(4))))]"
                )
                Text("自由度 = \(interval.degreesOfFreedom) · 标准误 = \(interval.standardError.formatted())")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("模型区间假设观测相互独立、来自方差未知的正态总体。缺失值和无效值按上方选择的策略处理。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("statistics-mean-interval")
        case .failure(let error):
            Text(sampleMeanInferenceErrorDescription(error))
                .font(.caption2).foregroundStyle(.secondary)
                .accessibilityIdentifier("statistics-mean-interval-status")
        }
    }

    private func sampleMeanInterval(for summary: NumericSummary) -> Result<SampleMeanConfidenceInterval, SampleMeanInferenceError> {
        do {
            return .success(try SampleMeanInference.confidenceInterval(for: summary, at: statisticsConfidenceLevel))
        } catch let error as SampleMeanInferenceError {
            return .failure(error)
        } catch {
            return .failure(.unrepresentableInterval)
        }
    }

    private func sampleMeanInferenceErrorDescription(_ error: SampleMeanInferenceError) -> String {
        switch error {
        case let .insufficientObservations(required, actual):
            "均值区间至少需要 \(required) 个有效观测值；当前 n = \(actual)。"
        case .zeroVariance:
            "样本方差为零，无法定义均值区间。"
        case .unrepresentableInterval:
            "此均值区间无法用当前数值精度表示。"
        }
    }

    private func numericHistogramSummary(for columnID: ColumnID) -> Result<NumericHistogramSummary, Error> {
        do {
            return .success(try NumericHistogram.summarize(
                analysisTable,
                columnID: columnID,
                missingPolicy: missingPolicy,
                binCount: histogramBinCount
            ))
        } catch { return .failure(error) }
    }

    private func numericHistogramErrorDescription(_ error: Error) -> String {
        switch error {
        case StatisticsError.valuesRequireExclusion(let missing, let invalid):
            "当前策略要求数值完整（缺失 \(missing) 项，无效 \(invalid) 项）。"
        case StatisticsError.emptySample:
            "当前分析样本中没有有效数值。"
        case NumericHistogramError.invalidBinCount(let count):
            "区间数 \(count) 超出支持范围 1–\(NumericHistogram.maximumBinCount)。"
        case NumericHistogramError.unrepresentableBinEdges:
            "当前取值范围无法按所选区间数划分为互不重合的等宽区间。"
        default:
            statisticsErrorDescription(error)
        }
    }

    private func categorySummary(for columnID: ColumnID) -> Result<CategorySummary, Error> {
        do {
            return .success(try CategoricalStatistics.summarize(
                analysisTable,
                columnID: columnID,
                missingPolicy: missingPolicy
            ))
        } catch { return .failure(error) }
    }

    private func normalizeSelections(resetProjectionSelection: Bool = false) {
        let ids = numericColumns.map(\.id)
        let analysisIDs = analysisNumericColumns.map(\.id)
        let categoryIDs = analysisCategoryColumns.map(\.id)
        let textIDs = analysisTextColumns.map(\.id)
        let analysisCategoryIDs = analysisCategoryColumns.map(\.id)
        let availableExpressionColumns = Set(analysisIDs)
        if calculatedExpression.referencedColumnIDs.isEmpty, let firstID = analysisIDs.first {
            calculatedExpression = .column(firstID)
        } else {
            calculatedExpression = calculatedExpression.replacingColumnIDs(
                outside: availableExpressionColumns, fallback: analysisIDs.first
            )
        }
        if resetProjectionSelection { projectedColumnIDs = Set(table.columns.map(\.id)) }
        if selectedStatisticsColumn.map(analysisIDs.contains) != true { selectedStatisticsColumn = analysisIDs.first }
        if numericFilterColumn.map(analysisIDs.contains) != true {
            numericFilterColumn = analysisIDs.first
            numericFilterMinimum = ""
            numericFilterMaximum = ""
        }
        if validValueFilterColumn.map({ table.columns.map(\.id).contains($0) }) != true {
            validValueFilterColumn = table.columns.first?.id
        }
        if missingReplacementColumn.map({ ids.contains($0) }) != true {
            missingReplacementColumn = ids.first
            missingReplacementValue = "0"
        }
        if selectedCategoryColumn.map(analysisCategoryIDs.contains) != true { selectedCategoryColumn = analysisCategoryIDs.first }
        if groupedCategoryColumnID.map(analysisCategoryIDs.contains) != true { groupedCategoryColumnID = analysisCategoryIDs.first }
        if groupedNumericColumnID.map(analysisIDs.contains) != true { groupedNumericColumnID = analysisIDs.first }
        if filterColumn.map(categoryIDs.contains) != true {
            filterColumn = categoryIDs.first
            filterValue = ""
        }
        if textFilterColumn.map(textIDs.contains) != true {
            textFilterColumn = textIDs.first
            textFilterValue = ""
        }
        if xColumn.map(analysisIDs.contains) != true { xColumn = analysisIDs.first }
        if yColumn.map(analysisIDs.contains) != true { yColumn = analysisIDs.dropFirst().first ?? analysisIDs.first }
        if !viewSortColumnRawValue.isEmpty && !table.columns.contains(where: { $0.id.rawValue == viewSortColumnRawValue }) {
            viewSortColumnRawValue = ""
        }
    }

    private func requestCSVSelection() {
        onChooseCSV { selection in
            Task { @MainActor in receiveCSVSelection(selection) }
        }
    }

    private func receiveCSVSelection(_ selection: DataCSVFileSelection) {
        switch selection {
        case .cancelled:
            return
        case let .failed(message):
            diagnostic = message
        case let .selected(data, fileName):
            do {
                let preview = try CSVImporter.preview(data)
                diagnostic = nil
                csvImportStatus = nil
                csvColumnKinds = Dictionary(uniqueKeysWithValues: preview.headers.map { ($0, .text) })
                csvImportSession = CSVImportSession(data: data, fileName: fileName, preview: preview)
            } catch { diagnostic = "无法读取 CSV（\(fileName)）：\(csvImportErrorDescription(error))" }
        }
    }

    private func csvImportErrorDescription(_ error: Error) -> String {
        guard let error = error as? CSVImportError else { return String(describing: error) }
        return switch error {
        case .invalidUTF8: "文件不是有效的 UTF-8 文本。"
        case .emptyInput: "文件内容为空。"
        case let .malformedQuoting(offset): "引号格式错误，位置：\(offset)。"
        case let .emptyHeader(index): "第 \(index + 1) 列的列名为空。"
        case let .duplicateHeader(name): "列名重复：\(name)"
        case let .unknownNumericColumn(name): "找不到指定的数值列：\(name)"
        case let .unknownCategoryColumn(name): "找不到指定的类别列：\(name)"
        case let .conflictingColumnTypes(name): "列类型设置冲突：\(name)"
        case let .inconsistentFieldCount(record, expected, actual):
            "第 \(record) 条记录包含 \(actual) 个字段，预期 \(expected) 个。"
        }
    }

    private func importSelectedCSV() {
        guard let session = csvImportSession else { return }
        let numbers = Set(session.preview.headers.filter { csvColumnKinds[$0] == .number })
        let categories = Set(session.preview.headers.filter { csvColumnKinds[$0] == .category })
        do {
            let imported = try CSVImporter.importTable(
                session.data,
                options: CSVImportOptions(numericColumns: numbers, categoryColumns: categories)
            )
            if let error = onImport(imported) {
                diagnostic = error
            } else {
                let invalidCount = imported.columns.reduce(into: 0) { count, column in
                    count += column.cells.filter { if case .invalid = $0 { true } else { false } }.count
                }
                var status = "已导入 \(imported.rowIDs.count) 行、\(imported.columns.count) 列。"
                if invalidCount > 0 { status += " 其中 \(invalidCount) 个无效数值已保留标记。" }
                csvImportStatus = status
            }
            viewSortColumnRawValue = ""
        } catch { diagnostic = "导入失败（\(session.fileName)）：\(csvImportErrorDescription(error))" }
        csvImportSession = nil
    }

    private func cancelCSVImport() {
        csvImportSession = nil
    }

    private func displayText(_ cell: TableCell) -> String {
        switch cell {
        case let .number(value): value.formatted()
        case let .text(value), let .category(value): value
        case let .boolean(value): value ? "true" : "false"
        case .missing: ""
        case let .invalid(rawValue, _): rawValue
        }
    }

    private func cellBackground(_ cell: TableCell) -> Color {
        switch cell {
        case .missing: .yellow.opacity(0.13)
        case .invalid: .red.opacity(0.17)
        default: .clear
        }
    }

    private func cellAccessibilityDescription(_ cell: TableCell) -> String {
        switch cell {
        case .missing: "缺失值"
        case let .invalid(_, issue): "无效值：\(cellIssueDescription(issue))"
        default: "值 \(displayText(cell))"
        }
    }

    private func cellHelp(_ cell: TableCell) -> String {
        switch cell {
        case .missing: "缺失值"
        case let .invalid(raw, issue): "无效值‘\(raw)’：\(cellIssueDescription(issue))"
        default: ""
        }
    }

    private func cellIssueDescription(_ issue: CellIssue) -> String {
        switch issue {
        case .notNumeric: "不是有效数值"
        case .nonFiniteNumber: "数值不是有限值"
        case .undefinedExpression: "表达式结果未定义"
        case .expressionEvaluationFailed: "表达式计算失败"
        }
    }

    private func statisticsErrorDescription(_ error: Error) -> String {
        switch error {
        case StatisticsError.valuesRequireExclusion(let missing, let invalid):
            "选择“排除不完整行”以排除缺失 \(missing) 项和无效 \(invalid) 项。"
        case StatisticsError.emptySample: "此策略下没有有效观测值。"
        case StatisticsError.insufficientObservations(let required, let actual):
            "样本方差至少需要 \(required) 个数值；当前为 \(actual) 个。"
        default: "无法计算统计结果：\(error)"
        }
    }

    private func categoricalStatisticsErrorDescription(_ error: Error) -> String {
        switch error {
        case StatisticsError.valuesRequireExclusion(let missing, let invalid):
            "选择“排除不完整行”以排除缺失 \(missing) 项和无效 \(invalid) 项。"
        case StatisticsError.emptySample:
            "此策略下没有有效类别观测值。"
        default:
            "无法计算类别频数：\(error)"
        }
    }

    private func applyContinuousUniformStudy() {
        guard let lower = Double(uniformLowerBound), let upper = Double(uniformUpperBound) else {
            uniformDiagnostic = "请输入有限的数值区间端点 a 和 b。"
            return
        }
        guard let sampleCount = Int(uniformSampleCount), sampleCount >= 0, let seed = UInt64(uniformSeed) else {
            uniformDiagnostic = "请输入非负抽样次数和无符号整数随机种子。"
            return
        }
        do {
            let distribution = try ContinuousUniformDistribution(lowerBound: lower, upperBound: upper)
            let study = try ContinuousUniformStudy(distribution: distribution, sampleCount: sampleCount, seed: seed)
            uniformDiagnostic = onContinuousUniformStudyChange(study)
        } catch {
            uniformDiagnostic = "区间端点必须有限、顺序正确且可表示：\(error)。"
        }
    }

    private func applyNormalStudy() {
        guard let mean = Double(normalMean), let standardDeviation = Double(normalStandardDeviation) else {
            normalDiagnostic = "请输入有限均值和有限正标准差。"
            return
        }
        guard let sampleCount = Int(normalSampleCount), sampleCount >= 0,
              let seed = UInt64(normalSeed) else {
            normalDiagnostic = "请输入非负抽样次数和无符号整数随机种子。"
            return
        }
        do {
            let distribution = try NormalDistribution(mean: mean, standardDeviation: standardDeviation)
            normalDiagnostic = onNormalStudyChange(
                try NormalStudy(
                    distribution: distribution,
                    sampleCount: sampleCount,
                    seed: seed,
                    meanConfidenceLevel: normalMeanConfidenceLevel
                )
            )
        } catch NormalDistributionError.nonPositiveStandardDeviation {
            normalDiagnostic = "标准差必须大于零。"
        } catch NormalDistributionError.unrepresentablePeakDensity {
            normalDiagnostic = "此标准差对应的峰值概率密度超出 Binary64（64 位二进制浮点数）的可表示范围。"
        } catch {
            normalDiagnostic = "请输入有限的分布参数。"
        }
    }

    private func startNormalSampling() {
        guard let mean = Double(normalMean), let standardDeviation = Double(normalStandardDeviation),
              let count = Int(normalSampleCount), let seed = UInt64(normalSeed) else {
            normalDiagnostic = "请输入有限分布参数、非负抽样次数和无符号整数随机种子。"
            return
        }
        guard count >= 0 else {
            normalDiagnostic = "抽样次数不能为负数。"
            return
        }
        let distribution: NormalDistribution
        do { distribution = try NormalDistribution(mean: mean, standardDeviation: standardDeviation) }
        catch {
            normalDiagnostic = "分布参数无效或超出可表示范围：\(error)。"
            return
        }
        let study: NormalStudy
        do {
            study = try NormalStudy(
                distribution: distribution,
                sampleCount: count,
                seed: seed,
                meanConfidenceLevel: normalMeanConfidenceLevel
            )
        }
        catch {
            normalDiagnostic = "无法创建模拟设置：\(error)"
            return
        }
        if let error = onNormalStudyChange(study) {
            normalDiagnostic = error
            return
        }

        normalResult = nil
        normalDiagnostic = nil
        onRunSampling(.normal(study))
    }

    private func cancelNormalSampling() {
        guard isNormalSampling else { return }
        onCancelSampling()
    }

    private func restoreNormalStudy(_ study: NormalStudy?, resetInterval: Bool = true) {
        guard let distribution = study?.distribution else {
            normalMean = "0"
            normalStandardDeviation = "1"
            normalSampleCount = "1000"
            normalSeed = "1"
            normalMeanConfidenceLevel = .ninetyFive
            normalIntervalLower = "-1"
            normalIntervalUpper = "1"
            normalResult = nil
            normalDiagnostic = nil
            return
        }
        normalMean = String(distribution.mean)
        normalStandardDeviation = String(distribution.standardDeviation)
        normalSampleCount = String(study?.sampleCount ?? 1_000)
        normalSeed = String(study?.seed ?? 1)
        normalMeanConfidenceLevel = study?.meanConfidenceLevel ?? .ninetyFive
        normalResult = study?.result
        if resetInterval {
            let lower = distribution.mean - distribution.standardDeviation
            let upper = distribution.mean + distribution.standardDeviation
            normalIntervalLower = String(lower.isFinite ? lower : -Double.greatestFiniteMagnitude)
            normalIntervalUpper = String(upper.isFinite ? upper : Double.greatestFiniteMagnitude)
        }
        normalDiagnostic = nil
    }

    private func normalIntervalProbability(for distribution: NormalDistribution) -> Double? {
        guard let lower = Double(normalIntervalLower), let upper = Double(normalIntervalUpper),
              lower.isFinite, upper.isFinite, lower <= upper else { return nil }
        return try? distribution.probability(in: lower ... upper)
    }

    private func normalDensityPoints(for distribution: NormalDistribution) -> [NormalPlotPoint] {
        normalPlotPoints(for: distribution, value: { distribution.probabilityDensity(at: $0) })
    }

    private func normalCDFPoints(for distribution: NormalDistribution) -> [NormalPlotPoint] {
        normalPlotPoints(for: distribution, value: { distribution.cumulativeProbability(at: $0) })
    }

    private func normalPlotPoints(
        for distribution: NormalDistribution,
        value: (Double) -> Double
    ) -> [NormalPlotPoint] {
        let points = (0 ... 80).map { index -> NormalPlotPoint in
            let z = Double(index) / 10 - 4
            let x = distribution.mean + distribution.standardDeviation * z
            return NormalPlotPoint(id: index, x: x, y: value(x))
        }
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              zip(points, points.dropFirst()).allSatisfy({ $0.0.x < $0.1.x }) else { return [] }
        return points
    }

    private func restoreContinuousUniformStudy(_ study: ContinuousUniformStudy?, resetInterval: Bool = true) {
        guard let distribution = study?.distribution else {
            uniformLowerBound = "0"
            uniformUpperBound = "1"
            uniformSampleCount = "1000"
            uniformSeed = "1"
            uniformResult = nil
            uniformIntervalLower = "0.25"
            uniformIntervalUpper = "0.75"
            uniformDiagnostic = nil
            return
        }
        uniformLowerBound = String(distribution.lowerBound)
        uniformUpperBound = String(distribution.upperBound)
        uniformSampleCount = String(study?.sampleCount ?? 1_000)
        uniformSeed = String(study?.seed ?? 1)
        uniformResult = study?.result
        if resetInterval {
            uniformIntervalLower = String(distribution.lowerBound + distribution.width / 4)
            uniformIntervalUpper = String(distribution.lowerBound + distribution.width * 3 / 4)
        }
        uniformDiagnostic = nil
    }

    private func uniformIntervalProbability(for distribution: ContinuousUniformDistribution) -> Double? {
        guard let lower = Double(uniformIntervalLower), let upper = Double(uniformIntervalUpper),
              lower.isFinite, upper.isFinite, lower <= upper else { return nil }
        return try? distribution.probability(in: lower ... upper)
    }

    private func uniformDensityPoints(for distribution: ContinuousUniformDistribution) -> [UniformPlotPoint] {
        [
            UniformPlotPoint(id: 0, x: distribution.lowerBound, y: 0),
            UniformPlotPoint(id: 1, x: distribution.lowerBound, y: distribution.density),
            UniformPlotPoint(id: 2, x: distribution.upperBound, y: distribution.density),
            UniformPlotPoint(id: 3, x: distribution.upperBound, y: 0),
        ]
    }

    private func uniformCDFPoints(for distribution: ContinuousUniformDistribution) -> [UniformPlotPoint] {
        [
            UniformPlotPoint(id: 0, x: distribution.lowerBound, y: 0),
            UniformPlotPoint(id: 1, x: distribution.upperBound, y: 1),
        ]
    }
}

private struct UniformPlotPoint: Identifiable {
    let id: Int
    let x: Double
    let y: Double
}

private struct NormalPlotPoint: Identifiable {
    let id: Int
    let x: Double
    let y: Double
}

private struct NormalHistogramPlotPoint: Identifiable {
    let id: String
    let label: String
    let series: String
    let count: Double

    init(id: Int, label: String, series: String, count: Double) {
        self.id = "\(id)-\(series)"
        self.label = label
        self.series = series
        self.count = count
    }
}

private extension ColumnKind {
    var displayName: String {
        switch self {
        case .number: "数值"
        case .text: "文本"
        case .category: "类别"
        case .boolean: "布尔值"
        }
    }
}

private enum CSVImportColumnKind: String, CaseIterable, Identifiable {
    case text
    case number
    case category

    var id: Self { self }

    var title: String {
        switch self {
        case .text: "文本"
        case .number: "数值"
        case .category: "类别"
        }
    }
}

private struct CSVImportSchemaSheet: View {
    let fileName: String
    let preview: CSVImportPreview
    @Binding var columnKinds: [String: CSVImportColumnKind]
    let onImport: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("文件") {
                    LabeledContent("名称", value: fileName)
                    LabeledContent("行数", value: preview.totalRowCount.formatted())
                    Text("请为每列选择类型。默认使用文本；系统不会根据样例值推断类型。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Section {
                    ForEach(Array(preview.headers.enumerated()), id: \.offset) { entry in
                        let (index, header) = entry
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(header)
                                    .fontWeight(.medium)
                                    .lineLimit(1)
                                Spacer(minLength: 12)
                                Picker("\(header) 的类型", selection: selection(for: header)) {
                                    ForEach(CSVImportColumnKind.allCases) { kind in
                                        Text(kind.title).tag(kind)
                                    }
                                }
                                .labelsHidden()
                                .accessibilityIdentifier("csv-column-kind-\(index)")
                            }
                            Text(sampleValues(forColumnAt: index))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .accessibilityIdentifier("csv-column-sample-\(index)")
                        }
                        .padding(.vertical, 3)
                    }
                } header: {
                    Text("数据列与样例值")
                } footer: {
                    Text("空字段将作为缺失值导入。数值列中无法解析的内容会保留并标记为无效值。类别值保持原文。")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("导入 CSV")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入", action: onImport)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("csv-schema-import")
                }
            }
        }
        .frame(minWidth: 520, minHeight: 420)
        .accessibilityIdentifier("csv-schema-import-sheet")
    }

    private func selection(for header: String) -> Binding<CSVImportColumnKind> {
        Binding(
            get: { columnKinds[header] ?? .text },
            set: { columnKinds[header] = $0 }
        )
    }

    private func sampleValues(forColumnAt index: Int) -> String {
        let values = preview.sampleRows.compactMap { row in
            row.indices.contains(index) ? row[index] : nil
        }
        guard !values.isEmpty else { return "(no data rows)" }
        return "样例：" + values.map { $0.isEmpty ? "（空）" : $0 }.joined(separator: " · ")
    }
}

func dataColumnPickerSelection(_ selection: ColumnID?, among columns: [DataColumn]) -> ColumnID? {
    guard let selection, columns.contains(where: { $0.id == selection }) else {
        return columns.first?.id
    }
    return selection
}
