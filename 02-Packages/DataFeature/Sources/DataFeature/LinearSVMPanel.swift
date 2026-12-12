import DataAnalysis
import SwiftUI

/// A first product-facing binary classification workflow over the current analysis sample.
private struct LinearSVMPanel: View {
    let table: DataTable
    let basisRevision: UInt64?
    let savedModel: LinearSVMModel?
    let savedExperiment: LinearSVMExperimentRecord?
    let executionState: LinearSVMExecutionState
    let onRun: (LinearSVMExecutionRequest) -> Void
    let onCancel: () -> Void
    let onInvalidate: (String?) -> Void
    let onKeepExperiment: (LinearSVMExperimentRecord) -> String?

    @State private var selectedFeatureColumnIDRawValues: Set<String>
    @State private var targetColumnIDRawValue: String
    @State private var negativeLabel = ""
    @State private var positiveLabel = ""
    @State private var localDiagnostic: String?
    @State private var cValue = "1"
    @State private var maximumIterationsValue = "20000"
    @State private var gradientToleranceValue = "1e-6"
    @State private var testFraction = "0.25"
    @State private var seedValue = "1"
    @State private var didRetrainSavedSnapshot = false
    @State private var predictionInputs: [String: String] = [:]
    @State private var manualPrediction: LinearSVMPrediction?
    @State private var predictionDiagnostic: String?
    init(
        table: DataTable,
        basisRevision: UInt64?,
        savedModel: LinearSVMModel?,
        savedExperiment: LinearSVMExperimentRecord?,
        executionState: LinearSVMExecutionState,
        onRun: @escaping (LinearSVMExecutionRequest) -> Void,
        onCancel: @escaping () -> Void,
        onInvalidate: @escaping (String?) -> Void,
        onKeepExperiment: @escaping (LinearSVMExperimentRecord) -> String?
    ) {
        self.table = table
        self.basisRevision = basisRevision
        self.savedModel = savedModel
        self.savedExperiment = savedExperiment
        self.executionState = executionState
        self.onRun = onRun
        self.onCancel = onCancel
        self.onInvalidate = onInvalidate
        self.onKeepExperiment = onKeepExperiment
        _selectedFeatureColumnIDRawValues = State(initialValue: Set(table.columns.first(where: { $0.kind == .number }).map { [$0.id.rawValue] } ?? []))
        _targetColumnIDRawValue = State(initialValue: table.columns.first(where: { $0.kind == .category })?.id.rawValue ?? "")
    }

    private var numericColumns: [DataColumn] { table.columns.filter { $0.kind == .number } }
    private var isRunning: Bool { executionState.phase == .running }
    private var trainingProgress: LinearSVMTrainingProgress? { executionState.progress }
    private var diagnostic: String? { executionState.diagnostic ?? localDiagnostic }
    private var runResult: LinearSVMExperimentRecord? { executionState.experiment }
    private var categoryColumns: [DataColumn] { table.columns.filter { $0.kind == .category } }
    private var selectedFeatureColumnIDs: [ColumnID] {
        numericColumns.filter { selectedFeatureColumnIDRawValues.contains($0.id.rawValue) }.map(\.id)
    }
    private var targetColumnID: ColumnID? { categoryColumns.first { $0.id.rawValue == targetColumnIDRawValue }?.id }
    private var labels: [String] {
        guard let targetColumnID, let column = table.column(id: targetColumnID) else { return [] }
        return Array(Set(column.cells.compactMap { cell -> String? in
            guard case let .category(label) = cell else { return nil }
            return label
        })).sorted()
    }
    private var canRun: Bool {
        !isRunning && !selectedFeatureColumnIDs.isEmpty && targetColumnID != nil && labels.count == 2
            && !negativeLabel.isEmpty && !positiveLabel.isEmpty && negativeLabel != positiveLabel
            && Double(cValue).map { $0.isFinite && $0 > 0 } == true
            && Int(maximumIterationsValue).map { $0 > 0 } == true
            && Double(gradientToleranceValue).map { $0.isFinite && $0 > 0 } == true
            && Double(testFraction).map { $0.isFinite && $0 > 0 && $0 < 1 } == true
            && UInt64(seedValue) != nil
    }
    private var runConfigurationKey: String {
        [selectedFeatureColumnIDs.map(\.rawValue).joined(separator: ","), targetColumnIDRawValue,
         negativeLabel, positiveLabel, cValue, maximumIterationsValue, gradientToleranceValue,
         testFraction, seedValue].joined(separator: "|")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("线性支持向量机（SVM）· 二分类").font(.headline)
            Text("用当前分析数据训练线性分类器。特征或目标列中含缺失、无效值的行会显示诊断并停止训练；特征不会自动缩放。")
                .font(.caption).foregroundStyle(.secondary)

            if numericColumns.isEmpty || categoryColumns.isEmpty {
                Text("请选择至少一个数值特征列和一个类别目标列。特征是模型输入，目标列中的两个类别是模型要区分的结果。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Menu {
                    ForEach(numericColumns, id: \.id) { column in
                        Toggle(column.name, isOn: featureSelectionBinding(for: column.id.rawValue))
                    }
                } label: {
                    Label("输入特征（\(selectedFeatureColumnIDs.count) 列）", systemImage: "slider.horizontal.3")
                }
                .accessibilityIdentifier("svm-feature-columns")

                Picker("目标类别列", selection: $targetColumnIDRawValue) {
                    ForEach(categoryColumns, id: \.id) { column in Text(column.name).tag(column.id.rawValue) }
                }
                .accessibilityIdentifier("svm-target-column")

                if labels.count == 2 {
                    Picker("负类（判别分数 < 0）", selection: $negativeLabel) {
                        ForEach(labels, id: \.self) { Text($0).tag($0) }
                    }
                    .accessibilityIdentifier("svm-negative-label")
                    Picker("正类（判别分数 ≥ 0）", selection: $positiveLabel) {
                        ForEach(labels, id: \.self) { Text($0).tag($0) }
                    }
                    .accessibilityIdentifier("svm-positive-label")
                } else {
                    Text(labels.isEmpty
                         ? "所选目标列中没有有效类别值。"
                         : "线性 SVM 二分类要求目标列恰有两个有效类别；当前有 \(labels.count) 个。")
                        .font(.caption).foregroundStyle(.orange)
                }

                HStack {
                    Text("C（损失权重）")
                    TextField("1", text: $cValue)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("svm-c")
                    Text("测试数据比例")
                    TextField("0.25", text: $testFraction)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("svm-test-fraction")
                }
                HStack {
                    Text("最大迭代次数")
                    TextField("20000", text: $maximumIterationsValue)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("svm-maximum-iterations")
                    Text("梯度范数容差")
                    TextField("1e-6", text: $gradientToleranceValue)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("svm-gradient-tolerance")
                }
                Text("C 控制合页损失（hinge loss）平方项在目标函数中的权重；增大 C 会让优化更重视训练样本分类误差，但不保证测试表现更好。梯度范数达到容差时才算收敛；达到迭代上限不代表收敛。")
                    .font(.caption2).foregroundStyle(.secondary)
                if Int(maximumIterationsValue).map({ $0 > 0 }) != true
                    || Double(gradientToleranceValue).map({ $0.isFinite && $0 > 0 }) != true {
                    Text("请输入正整数的最大迭代次数，以及大于 0 的有限梯度范数容差。")
                        .font(.caption2).foregroundStyle(.orange)
                        .accessibilityIdentifier("svm-optimizer-configuration-diagnostic")
                }
                HStack {
                    Text("划分随机种子")
                    TextField("1", text: $seedValue)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("svm-split-seed")
                }
                Text("按类别分层留出测试数据，使正、负类都出现在训练集和测试集中。行身份用于记录划分；测试集只用于本次报告，不参与训练。单次留出结果不能代表模型对其他数据的泛化表现。")
                    .font(.caption2).foregroundStyle(.secondary)

                Button(isRunning ? "取消训练" : "开始训练并评价") {
                    if isRunning { onCancel() }
                    else { startRun() }
                }
                .disabled(!isRunning && !canRun)
                .accessibilityIdentifier(isRunning ? "svm-cancel" : "svm-run")

                if isRunning {
                    if let trainingProgress {
                        VStack(alignment: .leading, spacing: 4) {
                            ProgressView(
                                value: Double(trainingProgress.acceptedIterations),
                                total: Double(trainingProgress.maximumIterations)
                            )
                            Text("优化迭代 \(trainingProgress.acceptedIterations)/\(trainingProgress.maximumIterations)")
                                .font(.caption.monospacedDigit())
                            Text("目标函数值 \(trainingProgress.objectiveValue.formatted(.number.precision(.fractionLength(0 ... 6)))) · 梯度范数 \(trainingProgress.gradientNorm.formatted(.number.precision(.fractionLength(0 ... 6))))")
                                .font(.caption2.monospacedDigit())
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("svm-training-progress")
                    } else {
                        ProgressView("正在准备训练数据…")
                            .accessibilityIdentifier("svm-running")
                    }
                }
            }

            if let diagnostic {
                Text(diagnostic)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("svm-diagnostic")
            }
            if let runResult { resultView(runResult) }
            else if let savedModel { savedModelView(savedModel) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("linear-svm-panel")
        .onChange(of: table.columns.map { "\($0.id.rawValue):\($0.kind.rawValue)" }) { _, _ in
            normalizeSelections()
        }
        .onChange(of: labels) { _, _ in
            normalizeLabels()
        }
        .onChange(of: targetColumnIDRawValue) { _, _ in normalizeLabels() }
        .onChange(of: runConfigurationKey) { _, _ in
            invalidateRun("SVM 配置已更改。请重新训练，再评价当前设置。")
        }
        .onChange(of: basisRevision) { _, _ in
            invalidateRun("Data 文档已更改。请重新训练，以评价当前数据。")
        }
        .onChange(of: predictionInputs) { _, _ in
            manualPrediction = nil
            predictionDiagnostic = nil
        }
        .onDisappear {
            // The host owns this computation; scrolling the controlled panel away does not cancel it.
        }
        .onAppear {
            normalizeSelections()
        }
    }

    @ViewBuilder
    private func resultView(_ result: LinearSVMExperimentRecord) -> some View {
        Divider()
        Text("留出测试评价").font(.subheadline.weight(.semibold))
        Text("训练行 \(result.split.trainingRowIDs.count) · 测试行 \(result.split.testRowIDs.count) · 随机种子 \(result.split.seed) · 迭代 \(result.model.iterations) 次")
            .font(.caption)
            .accessibilityIdentifier("svm-run-provenance")
        Text("C = \(result.model.configuration.c.formatted(.number.precision(.fractionLength(0 ... 6)))) · 最大迭代次数 = \(result.model.configuration.maximumIterations) · 梯度范数容差 = \(result.model.configuration.gradientTolerance.formatted(.number.precision(.significantDigits(4))))")
            .font(.caption2.monospacedDigit())
            .accessibilityIdentifier("svm-run-optimizer-configuration")
        Text("已收敛 · 平方合页损失目标函数值 \(result.model.objectiveValue.formatted(.number.precision(.fractionLength(0 ... 6)))) · 准确率 \(result.report.accuracy.formatted(.percent.precision(.fractionLength(0 ... 1))) )")
            .font(.caption)
            .accessibilityIdentifier("svm-run-summary")
        if didRetrainSavedSnapshot {
            Text("已使用保存的训练数据快照重新训练，并在保存的测试行上重新评价。")
                .font(.caption2).foregroundStyle(.secondary)
                .accessibilityIdentifier("svm-retrained-snapshot-confirmation")
        }

        DisclosureGroup("学到的线性模型") {
            Text("判别分数 = Σ（权重 × 特征）+ 截距。分数 ≥ 0 时预测为“\(result.model.positiveLabel)”，否则预测为“\(result.model.negativeLabel)”。判别分数不是概率。")
                .font(.caption2).foregroundStyle(.secondary)
            ForEach(result.model.weights.indices, id: \.self) { index in
                Text("特征“\(result.model.featureNames[index])”权重：\(result.model.weights[index].formatted(.number.precision(.fractionLength(0 ... 6))))")
                    .font(.caption.monospacedDigit())
            }
            Text("截距：\(result.model.intercept.formatted(.number.precision(.fractionLength(0 ... 6))))")
                .font(.caption.monospacedDigit())
                .accessibilityIdentifier("svm-intercept")
        }
        .accessibilityIdentifier("svm-learned-model")

        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
            GridRow {
                Text("实际类 ↓ / 预测类 →").font(.caption2)
                Text(result.model.negativeLabel).font(.caption2)
                Text(result.model.positiveLabel).font(.caption2)
            }
            GridRow {
                Text(result.model.negativeLabel).font(.caption)
                Text("\(result.report.confusionCounts[0][0])").font(.caption)
                Text("\(result.report.confusionCounts[0][1])").font(.caption)
            }
            GridRow {
                Text(result.model.positiveLabel).font(.caption)
                Text("\(result.report.confusionCounts[1][0])").font(.caption)
                Text("\(result.report.confusionCounts[1][1])").font(.caption)
            }
        }
        .accessibilityIdentifier("svm-confusion-matrix")

        ForEach(Array(result.report.rowEvaluations.enumerated()), id: \.element.rowID) { index, row in
            Text("测试行 \(index + 1)：实际“\(row.actualLabel)”，预测“\(row.predictedLabel)”，判别分数 \(row.decisionValue.formatted(.number.precision(.fractionLength(0 ... 4))))")
                .font(.caption2)
                .accessibilityIdentifier("svm-row-result-\(index + 1)")
        }
        Text("判别分数是分类依据，不是概率。该报告用于学习模型在这次留出数据上的表现，不能据此估计对其他数据的泛化能力。保存实验会保留训练和测试特征快照，因此可重训并重新评价。")
            .font(.caption2).foregroundStyle(.secondary)

        Button(savedExperiment == result ? "实验结果已保存" : "将实验结果保存到 Data 文档") {
            localDiagnostic = nil
            guard result.canRetrain else { localDiagnostic = "此实验缺少训练快照，无法保存为可重训记录。"; return }
            if let error = onKeepExperiment(result) { localDiagnostic = error }
        }
        .disabled(!result.canRetrain || savedExperiment == result)
        .accessibilityIdentifier("svm-save-experiment")

        independentPredictionView(result.model)
    }

    @ViewBuilder
    private func savedModelView(_ model: LinearSVMModel) -> some View {
        Divider()
        Text(savedExperiment?.model == model ? "已保存的 SVM 实验" : "已保存的预测模型")
            .font(.subheadline.weight(.semibold))
        Text("\(LinearSVMModel.methodVersion) · 特征：\(model.featureNames.joined(separator: "、")) · 类别：\(model.negativeLabel) / \(model.positiveLabel)")
            .font(.caption)
        Text("C = \(model.configuration.c.formatted(.number.precision(.fractionLength(0 ... 6)))) · 训练行 \(model.trainingRowIDs.count) · \(model.iterations) 次迭代后收敛")
            .font(.caption2.monospacedDigit())
        Text("最大迭代次数 = \(model.configuration.maximumIterations) · 梯度范数容差 = \(model.configuration.gradientTolerance.formatted(.number.precision(.significantDigits(4))))")
            .font(.caption2.monospacedDigit())
            .accessibilityIdentifier("svm-saved-optimizer-configuration")
        if let savedExperiment, savedExperiment.model == model {
            savedEvaluationView(savedExperiment)
        } else {
            Text("文档保存了拟合模型和特征结构，可用于预测。训练行只按行身份引用；评价报告和完整训练数据快照未保存，因此不能从此模型恢复训练或评价过程。")
            .font(.caption2).foregroundStyle(.secondary)
            .accessibilityIdentifier("svm-saved-model-limit")
        }
        DisclosureGroup("已保存的模型参数") {
            ForEach(model.weights.indices, id: \.self) { index in
                Text("特征“\(model.featureNames[index])”权重：\(model.weights[index].formatted(.number.precision(.fractionLength(0 ... 6))))")
                    .font(.caption.monospacedDigit())
            }
            Text("截距：\(model.intercept.formatted(.number.precision(.fractionLength(0 ... 6))))")
                .font(.caption.monospacedDigit())
        }
        .accessibilityIdentifier("svm-saved-model-parameters")
        independentPredictionView(model)
    }

    @ViewBuilder
    private func savedEvaluationView(_ record: LinearSVMExperimentRecord) -> some View {
        Text("已保存的留出测试评价 · 训练行 \(record.split.trainingRowIDs.count) / 测试行 \(record.split.testRowIDs.count) · 随机种子 \(record.split.seed) · 准确率 \(record.report.accuracy.formatted(.percent.precision(.fractionLength(0 ... 1))) )")
            .font(.caption)
            .accessibilityIdentifier("svm-restored-experiment-summary")
        Text(record.canRetrain
             ? "此记录包含训练和测试所用的有限特征与标签快照。重训会使用已保存的输入和原配置。"
             : "这是旧版本实验留下的评价记录，没有保存特征输入，因此无法重训。")
            .font(.caption2).foregroundStyle(.secondary)
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
            GridRow {
                Text("实际类 ↓ / 预测类 →").font(.caption2)
                Text(record.model.negativeLabel).font(.caption2)
                Text(record.model.positiveLabel).font(.caption2)
            }
            GridRow {
                Text(record.model.negativeLabel).font(.caption)
                Text("\(record.report.confusionCounts[0][0])").font(.caption)
                Text("\(record.report.confusionCounts[0][1])").font(.caption)
            }
            GridRow {
                Text(record.model.positiveLabel).font(.caption)
                Text("\(record.report.confusionCounts[1][0])").font(.caption)
                Text("\(record.report.confusionCounts[1][1])").font(.caption)
            }
        }
        .accessibilityIdentifier("svm-restored-confusion-matrix")
        ForEach(Array(record.report.rowEvaluations.enumerated()), id: \.element.rowID) { index, row in
            Text("测试行 \(index + 1)：实际“\(row.actualLabel)”，预测“\(row.predictedLabel)”，判别分数 \(row.decisionValue.formatted(.number.precision(.fractionLength(0 ... 4))))")
                .font(.caption2)
                .accessibilityIdentifier("svm-restored-row-result-\(index + 1)")
        }
        if record.canRetrain {
            Button("从保存的数据快照重新训练") {
                retrainSavedSnapshot(record)
            }
            .disabled(isRunning)
            .accessibilityIdentifier("svm-retrain-saved-snapshot")
        }
    }

    @ViewBuilder
    private func independentPredictionView(_ model: LinearSVMModel) -> some View {
        Divider()
        Text("试试其他输入").font(.subheadline.weight(.semibold))
        Text("请按所选特征的相同单位输入数值。此处预测不会更改留出测试报告。")
            .font(.caption2).foregroundStyle(.secondary)
        ForEach(model.featureColumnIDs.indices, id: \.self) { index in
            HStack {
                Text(model.featureNames[index])
                TextField("数值", text: predictionInputBinding(for: model.featureColumnIDs[index]))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("svm-prediction-input-\(model.featureColumnIDs[index].rawValue)")
            }
        }
        Button("预测类别") { predictManualInput(using: model) }
            .disabled(manualPredictionValues(for: model) == nil)
            .accessibilityIdentifier("svm-predict-manual")
        if let predictionDiagnostic {
            Text(predictionDiagnostic).font(.caption).foregroundStyle(.orange)
                .accessibilityIdentifier("svm-prediction-diagnostic")
        }
        if let manualPrediction {
            Text("预测类别：\(manualPrediction.label) · 判别分数：\(manualPrediction.decisionValue.formatted(.number.precision(.fractionLength(0 ... 6))))（不是概率）")
                .font(.caption)
                .accessibilityIdentifier("svm-manual-prediction-result")
        }
    }

    private func startRun() {
        guard canRun, !selectedFeatureColumnIDs.isEmpty, let targetColumnID,
              let c = Double(cValue),
              let maximumIterations = Int(maximumIterationsValue),
              let gradientTolerance = Double(gradientToleranceValue),
              let fraction = Double(testFraction), let seed = UInt64(seedValue),
              let configuration = try? LinearSVMConfiguration(
                  c: c,
                  maximumIterations: maximumIterations,
                  gradientTolerance: gradientTolerance
              ) else { return }
        localDiagnostic = nil
        didRetrainSavedSnapshot = false
        predictionInputs = [:]
        manualPrediction = nil
        predictionDiagnostic = nil
        onRun(.fit(
            featureColumnIDs: selectedFeatureColumnIDs,
            targetColumnID: targetColumnID,
            negativeLabel: negativeLabel,
            positiveLabel: positiveLabel,
            testFraction: fraction,
            seed: seed,
            configuration: configuration,
            analysisBasisRevision: basisRevision
        ))
    }

    private func retrainSavedSnapshot(_ record: LinearSVMExperimentRecord) {
        guard record.canRetrain else { return }
        localDiagnostic = nil
        didRetrainSavedSnapshot = true
        predictionInputs = [:]
        manualPrediction = nil
        predictionDiagnostic = nil
        onRun(.retrain(record))
    }

    private func invalidateRun(_ message: String) {
        guard runResult != nil || isRunning else { return }
        onInvalidate(message)
        predictionInputs = [:]
        manualPrediction = nil
        predictionDiagnostic = nil
        localDiagnostic = nil
    }

    private func normalizeSelections() {
        selectedFeatureColumnIDRawValues.formIntersection(Set(numericColumns.map { $0.id.rawValue }))
        if selectedFeatureColumnIDRawValues.isEmpty, let first = numericColumns.first {
            selectedFeatureColumnIDRawValues.insert(first.id.rawValue)
        }
        if !categoryColumns.contains(where: { $0.id.rawValue == targetColumnIDRawValue }) {
            targetColumnIDRawValue = categoryColumns.first?.id.rawValue ?? ""
        }
        normalizeLabels()
    }

    private func normalizeLabels() {
        guard labels.count == 2 else {
            negativeLabel = ""
            positiveLabel = ""
            invalidateRun("目标类别已更改，原实验结果已失效。")
            return
        }
        if !labels.contains(negativeLabel) { negativeLabel = labels[0] }
        if !labels.contains(positiveLabel) || positiveLabel == negativeLabel {
            positiveLabel = labels.first(where: { $0 != negativeLabel }) ?? ""
        }
    }

    private func featureSelectionBinding(for rawValue: String) -> Binding<Bool> {
        Binding(
            get: { selectedFeatureColumnIDRawValues.contains(rawValue) },
            set: { isSelected in
                if isSelected { selectedFeatureColumnIDRawValues.insert(rawValue) }
                else { selectedFeatureColumnIDRawValues.remove(rawValue) }
            }
        )
    }

    private func predictionInputBinding(for columnID: ColumnID) -> Binding<String> {
        Binding(
            get: { predictionInputs[columnID.rawValue] ?? "" },
            set: { predictionInputs[columnID.rawValue] = $0 }
        )
    }

    private func manualPredictionValues(for model: LinearSVMModel) -> [Double]? {
        let values = model.featureColumnIDs.compactMap { columnID -> Double? in
            guard let rawValue = predictionInputs[columnID.rawValue], let value = Double(rawValue), value.isFinite else {
                return nil
            }
            return value
        }
        return values.count == model.featureColumnIDs.count ? values : nil
    }

    private func predictManualInput(using model: LinearSVMModel) {
        guard let values = manualPredictionValues(for: model) else {
            predictionDiagnostic = "请为每个特征输入一个有限数值。"
            manualPrediction = nil
            return
        }
        do {
            manualPrediction = try model.predict(features: values)
            predictionDiagnostic = nil
        } catch {
            manualPrediction = nil
            predictionDiagnostic = "无法对这组输入进行预测：\(error)"
        }
    }
}

extension DataWorkbenchView {
    /// Places the SVM learning flow in the analysis sample panel without changing its source table.
    var linearSVMPanel: some View {
        LinearSVMPanel(
            table: analysisTable,
            basisRevision: analysisBasisRevision,
            savedModel: savedLinearSVMModel,
            savedExperiment: savedLinearSVMExperiment,
            executionState: linearSVMExecutionState,
            onRun: onRunLinearSVM,
            onCancel: onCancelLinearSVM,
            onInvalidate: onInvalidateLinearSVM,
            onKeepExperiment: onKeepLinearSVMExperiment
        )
    }
}
