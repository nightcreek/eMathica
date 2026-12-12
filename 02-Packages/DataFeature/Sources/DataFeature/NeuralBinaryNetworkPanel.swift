import Charts
import DataAnalysis
import SwiftUI

private struct NeuralNetworkRunConfigurationKey: Equatable {
    let executionProfile: NeuralBinaryNetworkTrainingProfile
    let featureColumnIDs: [ColumnID]
    let targetID: String
    let negativeLabel: String
    let positiveLabel: String
    let hiddenUnits: String
    let epochs: String
    let batchSize: String
    let learningRate: String
    let testFraction: String
    let seed: String
}

/// A small, inspectable neural classification exercise over the selected table snapshot.
private struct NeuralBinaryNetworkPanel: View {
    let table: DataTable
    let basisRevision: UInt64?
    let savedExperiment: NeuralBinaryNetworkExperimentRecord?
    let savedFloat32Experiment: NeuralBinaryNetworkFloat32ExperimentRecord?
    let trainingState: NeuralBinaryNetworkTrainingViewState
    let canRequestExplicitProfile: Bool
    let onKeepExperiment: (NeuralBinaryNetworkExperimentRecord) -> String?
    let onKeepFloat32Experiment: (NeuralBinaryNetworkFloat32ExperimentRecord) -> String?
    let onStartTraining: (NeuralBinaryNetworkSplit, NeuralBinaryNetworkConfiguration, NeuralBinaryNetworkTrainingProfile) -> Void
    let onPauseTraining: () -> Void
    let onCancelTraining: () -> Void
    let onInvalidateTraining: () -> Void

    @State private var featureIDs: Set<String>
    @State private var targetID: String
    @State private var negativeLabel = ""
    @State private var positiveLabel = ""
    @State private var hiddenUnits = "8"
    @State private var epochs = "100"
    @State private var batchSize = "16"
    @State private var learningRate = "0.01"
    @State private var testFraction = "0.25"
    @State private var seed = "1"
    @State private var executionProfile = NeuralBinaryNetworkTrainingProfile.highPrecisionCPUFloat64
    @State private var message: String?
    @State private var isApplyingResumeConfiguration = false
    @State private var restoredRunConfigurationKey: NeuralNetworkRunConfigurationKey?

    init(
        table: DataTable,
        basisRevision: UInt64?,
        savedExperiment: NeuralBinaryNetworkExperimentRecord?,
        savedFloat32Experiment: NeuralBinaryNetworkFloat32ExperimentRecord?,
        trainingState: NeuralBinaryNetworkTrainingViewState,
        canRequestExplicitProfile: Bool,
        onKeepExperiment: @escaping (NeuralBinaryNetworkExperimentRecord) -> String?,
        onKeepFloat32Experiment: @escaping (NeuralBinaryNetworkFloat32ExperimentRecord) -> String?,
        onStartTraining: @escaping (NeuralBinaryNetworkSplit, NeuralBinaryNetworkConfiguration, NeuralBinaryNetworkTrainingProfile) -> Void,
        onPauseTraining: @escaping () -> Void,
        onCancelTraining: @escaping () -> Void,
        onInvalidateTraining: @escaping () -> Void
    ) {
        self.table = table
        self.basisRevision = basisRevision
        self.savedExperiment = savedExperiment
        self.savedFloat32Experiment = savedFloat32Experiment
        self.trainingState = trainingState
        self.canRequestExplicitProfile = canRequestExplicitProfile
        self.onKeepExperiment = onKeepExperiment
        self.onKeepFloat32Experiment = onKeepFloat32Experiment
        self.onStartTraining = onStartTraining
        self.onPauseTraining = onPauseTraining
        self.onCancelTraining = onCancelTraining
        self.onInvalidateTraining = onInvalidateTraining
        _featureIDs = State(initialValue: Set(table.columns.first(where: { $0.kind == .number }).map { [$0.id.rawValue] } ?? []))
        _targetID = State(initialValue: table.columns.first(where: { $0.kind == .category })?.id.rawValue ?? "")
    }

    private var numericColumns: [DataColumn] { table.columns.filter { $0.kind == .number } }
    private var categoryColumns: [DataColumn] { table.columns.filter { $0.kind == .category } }
    private var selectedFeatures: [ColumnID] { numericColumns.filter { featureIDs.contains($0.id.rawValue) }.map(\.id) }
    private var selectedTarget: ColumnID? { categoryColumns.first { $0.id.rawValue == targetID }?.id }
    private var canEstimateWorkspace: Bool {
        !selectedFeatures.isEmpty && !table.rowIDs.isEmpty
            && Int(hiddenUnits).map { $0 > 0 } == true
            && Int(batchSize).map { $0 > 0 } == true
    }
    private var projectedWorkspaceEstimate: NeuralBinaryNetworkMemoryEstimate? {
        guard canEstimateWorkspace,
              let hidden = Int(hiddenUnits), let batch = Int(batchSize) else { return nil }
        return try? NeuralBinaryNetworkMemoryEstimate.estimate(
            featureCount: selectedFeatures.count, rowCount: table.rowIDs.count,
            hiddenUnitCount: hidden, batchSize: min(batch, table.rowIDs.count)
        )
    }
    private var runConfigurationKey: NeuralNetworkRunConfigurationKey {
        NeuralNetworkRunConfigurationKey(
            executionProfile: executionProfile,
            featureColumnIDs: selectedFeatures, targetID: targetID,
            negativeLabel: negativeLabel, positiveLabel: positiveLabel,
            hiddenUnits: hiddenUnits, epochs: epochs, batchSize: batchSize,
            learningRate: learningRate, testFraction: testFraction, seed: seed
        )
    }
    private var labels: [String] {
        guard let id = selectedTarget, let column = table.columns.first(where: { $0.id == id }) else { return [] }
        return Array(Set(column.cells.compactMap { if case let .category(value) = $0 { value } else { nil } })).sorted()
    }
    private var canTrain: Bool {
        !selectedFeatures.isEmpty && selectedTarget != nil && labels.count == 2 && labels.contains(negativeLabel)
            && labels.contains(positiveLabel) && negativeLabel != positiveLabel
            && Int(hiddenUnits).map { $0 > 0 } == true && Int(epochs).map { $0 > 0 } == true
            && Int(batchSize).map { $0 > 0 } == true && (UInt64(seed) != nil)
            && Double(learningRate).map { $0.isFinite && $0 > 0 } == true
            && Double(testFraction).map { $0.isFinite && $0 > 0 && $0 < 1 } == true
            && projectedWorkspaceEstimate != nil
            && (executionProfile == .highPrecisionCPUFloat64 || canRequestExplicitProfile)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("神经网络 · 二分类").font(.headline)
            Text("体验一个 tanh（双曲正切）隐藏层和 sigmoid（逻辑函数）输出层组成的网络，并用小批量随机梯度下降（SGD）训练。留出数据只用于最后评价，不参与训练。")
                .font(.caption).foregroundStyle(.secondary)
            if numericColumns.isEmpty || categoryColumns.isEmpty {
                Text("请在数据表中选择数值特征列和类别目标列。特征是模型的输入；目标列中的类别是模型要区分的结果。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Menu {
                    ForEach(numericColumns, id: \.id) { column in
                        Toggle(column.name, isOn: Binding(
                            get: { featureIDs.contains(column.id.rawValue) },
                            set: { enabled in if enabled { featureIDs.insert(column.id.rawValue) } else { featureIDs.remove(column.id.rawValue) } }
                        ))
                    }
                } label: { Label("输入特征（\(selectedFeatures.count) 列）", systemImage: "slider.horizontal.3") }
                Picker("目标类别列", selection: $targetID) {
                    ForEach(categoryColumns, id: \.id) { Text($0.name).tag($0.id.rawValue) }
                }
                Picker("训练精度与设备", selection: $executionProfile) {
                    Text("高精度 CPU（Float64）").tag(NeuralBinaryNetworkTrainingProfile.highPrecisionCPUFloat64)
                    if canRequestExplicitProfile || trainingState.executionProfile == .singlePrecisionGPUFloat32 {
                        Text("单精度 GPU（Float32）").tag(NeuralBinaryNetworkTrainingProfile.singlePrecisionGPUFloat32)
                    }
                }
                .disabled(trainingState.isRunning || trainingState.phase == .paused || trainingState.isCancelling || !canRequestExplicitProfile)
                .accessibilityIdentifier("nn-training-profile")
                Text(executionProfile == .highPrecisionCPUFloat64
                     ? "CPU Float64 路径作为数值参考。"
                     : "GPU Float32 是单精度模式，结果可与 CPU Float64 存在浮点差异；设备不可用时会显示限制，不会自动降级。")
                    .font(.caption2).foregroundStyle(.secondary)
                if executionProfile == .singlePrecisionGPUFloat32 && !canRequestExplicitProfile {
                    Text("当前宿主没有提供 GPU Float32 训练接口，不能启动或恢复此模式。")
                        .font(.caption2).foregroundStyle(.orange)
                }
                if let observation = trainingState.gpuResourceObservation {
                    let allocated = ByteCountFormatter.string(fromByteCount: Int64(clamping: observation.currentAllocatedSize), countStyle: .memory)
                    let recommended = observation.recommendedMaxWorkingSetSize > 0
                        ? ByteCountFormatter.string(fromByteCount: Int64(clamping: observation.recommendedMaxWorkingSetSize), countStyle: .memory)
                        : "不可用"
                    Text("Metal 当前进程分配量：\(allocated) · 设备建议工作集：\(recommended)。这是资源观察值，不代表剩余显存。")
                        .font(.caption2).foregroundStyle(.secondary)
                        .accessibilityIdentifier("nn-gpu-resource-observation")
                }
                if labels.count == 2 {
                    Picker("负类（编码为 0）", selection: $negativeLabel) { ForEach(labels, id: \.self) { Text($0).tag($0) } }
                    Picker("正类（编码为 1）", selection: $positiveLabel) { ForEach(labels, id: \.self) { Text($0).tag($0) } }
                } else {
                    Text("二分类目标列必须恰有两个有效类别（当前为 \(labels.count) 个）。")
                        .font(.caption).foregroundStyle(.orange)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("隐藏单元数").font(.caption)
                        TextField("", text: $hiddenUnits).accessibilityIdentifier("nn-hidden-units")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("训练轮数").font(.caption)
                        TextField("", text: $epochs).accessibilityIdentifier("nn-epochs")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("批量大小").font(.caption)
                        TextField("", text: $batchSize).accessibilityIdentifier("nn-batch-size")
                    }
                }.textFieldStyle(.roundedBorder)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("学习率").font(.caption)
                        TextField("", text: $learningRate).accessibilityIdentifier("nn-learning-rate")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("测试数据比例").font(.caption)
                        TextField("", text: $testFraction).accessibilityIdentifier("nn-test-fraction")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("随机种子").font(.caption)
                        TextField("", text: $seed).accessibilityIdentifier("nn-seed")
                    }
                }.textFieldStyle(.roundedBorder)
                if let estimate = projectedWorkspaceEstimate {
                    Text("预计训练工作区上界：\(ByteCountFormatter.string(fromByteCount: Int64(estimate.estimatedBytes), countStyle: .memory))。按当前分析数据的 \(table.rowIDs.count) 行、\(selectedFeatures.count) 个特征、\(Int(hiddenUnits) ?? 0) 个隐藏单元和每批最多 \(min(Int(batchSize) ?? 0, table.rowIDs.count)) 行估算；分层划分后的训练数据会更少。此估算不含数据快照和运行时开销，也不代表设备可用内存或训练时长。")
                        .font(.caption2).foregroundStyle(.secondary)
                        .accessibilityIdentifier("nn-memory-estimate")
                } else if canEstimateWorkspace {
                    Text("无法表示当前配置的工作区估算值。请调整隐藏单元数或批量大小后重试。")
                        .font(.caption2).foregroundStyle(.orange)
                        .accessibilityIdentifier("nn-memory-estimate-diagnostic")
                } else {
                    Text("至少选择一个数值特征，并输入正整数的隐藏单元数和批量大小，以估算训练工作区。")
                        .font(.caption2).foregroundStyle(.secondary)
                        .accessibilityIdentifier("nn-memory-estimate")
                }
                DisclosureGroup("模型如何学习") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("隐藏层的 tanh 单元把输入组合成中间特征。增加单元可以提高模型的表示能力，但不保证测试表现更好。")
                        Text("一个训练轮次（epoch）是将训练行打乱后完整遍历一遍。每轮显示的训练损失，是该轮训练数据上的平均二元交叉熵。")
                        Text("批量大小是一次 SGD 权重更新所平均的训练行数；最后一批可以较小。学习率控制每次更新的步幅，也会影响训练稳定性和进展。")
                        Text("分层留出会让正、负类别都出现在训练集和测试集中。测试数据不参与权重更新，只用于最后评价。随机种子控制可复现的数据划分、初始权重和训练行打乱顺序。")
                        Text("每个特征只用训练行计算中心和尺度，再用相同数值变换测试行。若训练数据中的某个特征为常数，则使用尺度 1。")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("nn-learning-guide")
                Text("标准化参数只由训练行计算。若所选特征或目标中含缺失、无效值，会显示诊断；系统不会静默丢弃这些行。")
                    .font(.caption2).foregroundStyle(.secondary)
                Button(trainingState.canResume ? "继续训练" : "开始训练并评价") { startTraining() }
                    .disabled(trainingState.isRunning || trainingState.isCancelling || !canTrain)
                    .accessibilityIdentifier(trainingState.canResume ? "nn-resume" : "nn-run")
                if trainingState.isRunning {
                    HStack {
                        Button("在安全批次边界暂停") { onPauseTraining() }
                            .accessibilityIdentifier("nn-pause")
                        Button("取消训练") { onCancelTraining() }
                            .accessibilityIdentifier("nn-cancel")
                    }
                } else if trainingState.canResume {
                    Button("取消已暂停的训练") { onCancelTraining() }
                        .accessibilityIdentifier("nn-cancel-paused")
                } else if trainingState.canDiscardUnpublishedCheckpoint {
                    Button("放弃未保存的检查点") { onCancelTraining() }
                        .accessibilityIdentifier("nn-discard-unpublished-checkpoint")
                }
                if trainingState.isCancelling {
                    ProgressView("正在取消训练并清除检查点…")
                        .accessibilityIdentifier("nn-cancel-status")
                }
                if trainingState.phase == .paused && !trainingState.isCancelling {
                    Text("训练已暂停。保留的检查点绑定当前特征、目标、标签和配置；恢复前请保持这些设置一致。")
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("nn-paused-status")
                }
                if trainingState.canDiscardUnpublishedCheckpoint {
                    Text("此暂停检查点尚未写入 Data 文档，不能继续训练。可以放弃内存中的检查点；原文档内容不会被覆盖。")
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("nn-unpublished-checkpoint-status")
                }
                if let progress = trainingState.progress {
                    ProgressView(value: Double(progress.completedEpochs), total: Double(progress.epochCount))
                    Text("训练轮次 \(progress.completedEpochs)/\(progress.epochCount) · 训练损失 \(progress.meanTrainingLoss.formatted(.number.precision(.fractionLength(0 ... 5))))")
                        .font(.caption.monospacedDigit()).accessibilityIdentifier("nn-training-progress")
                }
                if !trainingState.lossTrace.isEmpty {
                    Chart {
                        ForEach(trainingState.lossTrace, id: \.completedEpochs) { point in
                            LineMark(
                        x: .value("训练轮次", point.completedEpochs),
                        y: .value("平均训练损失", point.meanTrainingLoss)
                            )
                        }
                    }
                    .chartXAxisLabel("训练轮次（epoch）")
                    .chartYAxisLabel("平均训练损失")
                    .chartYScale(domain: 0 ... max(0.01, trainingState.lossTrace.map(\.meanTrainingLoss).max() ?? 0))
                    .frame(height: 120)
                    .accessibilityIdentifier("nn-training-loss-chart")
                    Text("曲线只展示训练行上的损失；训练轮数较多时会抽样显示曲线，当前轮次的精确值见上方。训练损失下降不代表测试表现一定改善。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            if let message = message ?? trainingState.diagnostic { Text(message).font(.caption).foregroundStyle(.orange).accessibilityIdentifier("nn-diagnostic") }
            if let result = trainingState.result, let memory = trainingState.memoryEstimate { resultView(result, memory: memory) }
            else if let result = trainingState.float32Result, let memory = trainingState.memoryEstimate { float32ResultView(result, memory: memory) }
            else {
                if let savedExperiment { savedResultView(savedExperiment) }
                if let savedFloat32Experiment { savedFloat32ResultView(savedFloat32Experiment) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("neural-network-panel")
        .disabled(trainingState.isCancelling)
        .onChange(of: labels) { _, newLabels in
            guard !isApplyingResumeConfiguration else { return }
            negativeLabel = newLabels.first ?? ""
            positiveLabel = newLabels.dropFirst().first ?? ""
        }
        .onChange(of: targetID) { _, _ in
            guard !isApplyingResumeConfiguration else { return }
            negativeLabel = labels.first ?? ""
            positiveLabel = labels.dropFirst().first ?? ""
        }
        .onChange(of: table.columns.map { "\($0.id.rawValue):\($0.kind.rawValue)" }) { _, _ in
            guard !isApplyingResumeConfiguration else { return }
            let validFeatureIDs = Set(numericColumns.map { $0.id.rawValue })
            featureIDs.formIntersection(validFeatureIDs)
            if featureIDs.isEmpty, let firstNumeric = numericColumns.first {
                featureIDs.insert(firstNumeric.id.rawValue)
            }
            if !categoryColumns.contains(where: { $0.id.rawValue == targetID }) {
                targetID = categoryColumns.first?.id.rawValue ?? ""
            }
        }
        .onChange(of: runConfigurationKey) { _, newValue in
            guard !isApplyingResumeConfiguration else { return }
            guard trainingState.resumeConfiguration == nil || restoredRunConfigurationKey != nil else { return }
            guard restoredRunConfigurationKey != newValue else { return }
            restoredRunConfigurationKey = nil
            invalidateRun("网络配置已更改。请重新训练，再评价当前设置。")
        }
        .onChange(of: table) { _, _ in
            guard !hasRestorableTrainingCheckpoint else { return }
            invalidateRun("分析数据已更改。请重新训练，以评价当前数据。")
        }
        .onChange(of: basisRevision) { _, _ in
            guard !hasRestorableTrainingCheckpoint else { return }
            invalidateRun("Data 文档已更改。请重新训练，以评价当前数据。")
        }
        .onChange(of: trainingState.executionProfile) { _, profile in
            guard let profile, executionProfile != profile else { return }
            isApplyingResumeConfiguration = true
            executionProfile = profile
            Task { @MainActor in
                await Task.yield()
                isApplyingResumeConfiguration = false
            }
        }
        .onChange(of: trainingState.resumeConfiguration) { _, configuration in
            guard configuration != nil else { return }
            applyResumeConfiguration(configuration)
        }
        .onAppear {
            if let savedProfile = trainingState.executionProfile { executionProfile = savedProfile }
            if trainingState.resumeConfiguration != nil {
                applyResumeConfiguration(trainingState.resumeConfiguration)
            } else {
                negativeLabel = labels.first ?? ""
                positiveLabel = labels.dropFirst().first ?? ""
            }
        }
    }

    @ViewBuilder private func resultView(_ record: NeuralBinaryNetworkExperimentRecord, memory: NeuralBinaryNetworkMemoryEstimate) -> some View {
        Divider()
        Text("测试集评价").font(.subheadline.weight(.semibold))
        Text("训练行 \(record.split.trainingData.rowIDs.count) · 测试行 \(record.split.testData.rowIDs.count) · 隐藏单元 \(record.model.hiddenUnitCount)")
            .font(.caption).accessibilityIdentifier("nn-run-provenance")
        Text("准确率 \(record.report.accuracy.formatted(.percent.precision(.fractionLength(1)))) · 测试集对数损失 \(record.report.meanTestLoss.formatted(.number.precision(.fractionLength(0 ... 5))))")
            .font(.caption.monospacedDigit())
        Text("训练工作区估算：\(ByteCountFormatter.string(fromByteCount: Int64(memory.estimatedBytes), countStyle: .memory))；不含表格快照和运行时开销。")
            .font(.caption2).foregroundStyle(.secondary)
        Button("将实验保存到 Data 文档") {
            message = onKeepExperiment(record) ?? "实验及其训练/测试数据快照和报告已加入文档。请保存 Data 文档以写入磁盘。"
        }.accessibilityIdentifier("nn-save-experiment")
        Text("混淆矩阵（行：实际负类、正类；列：预测负类、正类）：\(record.report.confusionCounts.map { $0.map(String.init).joined(separator: ", ") }.joined(separator: " / "))")
            .font(.caption2)
        rowPredictionView(record)
    }

    @ViewBuilder private func savedResultView(_ record: NeuralBinaryNetworkExperimentRecord) -> some View {
        Divider()
        Text("已保存的神经网络实验 · \(record.model.hiddenUnitCount) 个隐藏单元 · \(record.model.completedEpochs) 轮")
            .font(.caption).accessibilityIdentifier("nn-saved-experiment")
        Text("测试集准确率 \(record.report.accuracy.formatted(.percent.precision(.fractionLength(1)))) · 对数损失 \(record.report.meanTestLoss.formatted(.number.precision(.fractionLength(0 ... 5))))")
            .font(.caption2)
        rowPredictionView(record)
    }

    @ViewBuilder private func float32ResultView(_ record: NeuralBinaryNetworkFloat32ExperimentRecord, memory: NeuralBinaryNetworkMemoryEstimate) -> some View {
        Divider()
        Text("测试集评价 · GPU 单精度 Float32").font(.subheadline.weight(.semibold))
        Text("训练行 \(record.split.trainingData.rowIDs.count) · 测试行 \(record.split.testData.rowIDs.count) · 隐藏单元 \(record.model.hiddenUnitCount)")
            .font(.caption).accessibilityIdentifier("nn-run-provenance")
        Text("准确率 \(record.report.accuracy.formatted(.percent.precision(.fractionLength(1)))) · 测试集对数损失 \(record.report.meanTestLoss.formatted(.number.precision(.fractionLength(0 ... 5))))")
            .font(.caption.monospacedDigit())
        Text("训练工作区估算：\(ByteCountFormatter.string(fromByteCount: Int64(memory.estimatedBytes), countStyle: .memory))；不含表格快照和运行时开销。")
            .font(.caption2).foregroundStyle(.secondary)
        Button("将 Float32 实验保存到 Data 文档") {
            message = onKeepFloat32Experiment(record) ?? "Float32 实验及训练/测试快照和报告已加入文档。请保存 Data 文档以写入磁盘。"
        }.accessibilityIdentifier("nn-save-float32-experiment")
        Text("混淆矩阵（行：实际负类、正类；列：预测负类、正类）：\(record.report.confusionCounts.map { $0.map(String.init).joined(separator: ", ") }.joined(separator: " / "))")
            .font(.caption2)
        float32RowPredictionView(record)
    }

    @ViewBuilder private func savedFloat32ResultView(_ record: NeuralBinaryNetworkFloat32ExperimentRecord) -> some View {
        Divider()
        Text("已保存的 GPU 单精度 Float32 神经网络实验 · \(record.model.hiddenUnitCount) 个隐藏单元 · \(record.model.completedEpochs) 轮")
            .font(.caption).accessibilityIdentifier("nn-saved-float32-experiment")
        Text("测试集准确率 \(record.report.accuracy.formatted(.percent.precision(.fractionLength(1)))) · 对数损失 \(record.report.meanTestLoss.formatted(.number.precision(.fractionLength(0 ... 5))))")
            .font(.caption2)
        float32RowPredictionView(record)
    }

    @ViewBuilder private func float32RowPredictionView(_ record: NeuralBinaryNetworkFloat32ExperimentRecord) -> some View {
        DisclosureGroup("测试集逐行预测（\(record.report.evaluatedCount) 行）") {
            ForEach(Array(record.report.rowEvaluations.enumerated()), id: \.element.rowID) { index, evaluation in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("测试行 \(index + 1)").font(.caption.weight(.semibold))
                        Spacer()
                        Text(evaluation.actualLabel == evaluation.predictedLabel ? "预测正确" : "预测不符")
                            .font(.caption2)
                            .foregroundStyle(evaluation.actualLabel == evaluation.predictedLabel ? .green : .orange)
                    }
                    Text("实际类别：\(evaluation.actualLabel) · 预测类别：\(evaluation.predictedLabel)")
                        .font(.caption2)
                    Text("属于正类“\(record.model.positiveLabel)”的概率分数：\(evaluation.positiveProbability.formatted(.number.precision(.fractionLength(0 ... 6))))")
                        .font(.caption2.monospacedDigit())
                }
                .accessibilityElement(children: .combine)
                if index < record.report.rowEvaluations.count - 1 { Divider() }
            }
        }
    }

    @ViewBuilder private func rowPredictionView(_ record: NeuralBinaryNetworkExperimentRecord) -> some View {
        DisclosureGroup("测试集逐行预测（\(record.report.evaluatedCount) 行）") {
            ForEach(Array(record.report.rowEvaluations.enumerated()), id: \.element.rowID) { index, evaluation in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("测试行 \(index + 1)").font(.caption.weight(.semibold))
                        Spacer()
                        Text(evaluation.actualLabel == evaluation.predictedLabel ? "预测正确" : "预测不符")
                            .font(.caption2)
                            .foregroundStyle(evaluation.actualLabel == evaluation.predictedLabel ? .green : .orange)
                    }
                    Text("实际类别：\(evaluation.actualLabel) · 预测类别：\(evaluation.predictedLabel)")
                        .font(.caption2)
                    Text("属于正类“\(record.model.positiveLabel)”的概率：\(evaluation.positiveProbability.formatted(.number.precision(.fractionLength(0 ... 6))))")
                        .font(.caption2.monospacedDigit())
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("nn-row-prediction-\(evaluation.rowID.rawValue)")
                if index < record.report.rowEvaluations.count - 1 { Divider() }
            }
        }
        .accessibilityIdentifier("nn-row-predictions")
    }

    private func startTraining() {
        guard canTrain, let target = selectedTarget,
              let hidden = Int(hiddenUnits), let epochCount = Int(epochs), let batch = Int(batchSize),
              let rate = Double(learningRate), let fraction = Double(testFraction), let seed = UInt64(seed) else { return }
        do {
            let configuration = try NeuralBinaryNetworkConfiguration(
                hiddenUnitCount: hidden, epochCount: epochCount, batchSize: batch,
                learningRate: rate, testFraction: fraction, seed: seed
            )
            let split = try NeuralBinaryNetworkSplit.make(
                table: table, featureColumnIDs: selectedFeatures, targetColumnID: target,
                negativeLabel: negativeLabel, positiveLabel: positiveLabel, testFraction: fraction, seed: seed
            )
            message = nil
            onStartTraining(split, configuration, executionProfile)
        } catch {
            message = "无法准备训练数据：\(error)"
        }
    }

    private func invalidateRun(_ message: String) {
        guard trainingState.phase != .idle else { return }
        onInvalidateTraining()
        self.message = message
    }

    private var hasRestorableTrainingCheckpoint: Bool {
        trainingState.phase == .paused && trainingState.resumeConfiguration != nil
    }

    private func applyResumeConfiguration(_ configuration: NeuralBinaryNetworkConfiguration?) {
        guard let configuration else { return }
        isApplyingResumeConfiguration = true
        featureIDs = Set(trainingState.resumeFeatureColumnIDs.map(\.rawValue))
        targetID = trainingState.resumeTargetColumnID?.rawValue ?? targetID
        negativeLabel = trainingState.resumeNegativeLabel ?? labels.first ?? ""
        positiveLabel = trainingState.resumePositiveLabel ?? labels.dropFirst().first ?? ""
        hiddenUnits = String(configuration.hiddenUnitCount)
        epochs = String(configuration.epochCount)
        batchSize = String(configuration.batchSize)
        learningRate = String(configuration.learningRate)
        testFraction = String(configuration.testFraction)
        seed = String(configuration.seed)
        executionProfile = trainingState.executionProfile ?? executionProfile
        Task { @MainActor in
            await Task.yield()
            restoredRunConfigurationKey = runConfigurationKey
            isApplyingResumeConfiguration = false
        }
    }
}

extension DataWorkbenchView {
    var neuralBinaryNetworkPanel: some View {
        NeuralBinaryNetworkPanel(
            table: analysisTable, basisRevision: analysisBasisRevision,
            savedExperiment: savedNeuralNetworkExperiment,
            savedFloat32Experiment: savedNeuralNetworkFloat32Experiment,
            trainingState: neuralNetworkTrainingState,
            canRequestExplicitProfile: onStartNeuralNetworkTrainingWithProfile != nil,
            onKeepExperiment: onKeepNeuralNetworkExperiment,
            onKeepFloat32Experiment: onKeepNeuralNetworkFloat32Experiment,
            onStartTraining: { split, configuration, profile in
                if let profileAwareStart = onStartNeuralNetworkTrainingWithProfile {
                    profileAwareStart(split, configuration, profile)
                } else {
                    onStartNeuralNetworkTraining(split, configuration)
                }
            },
            onPauseTraining: onPauseNeuralNetworkTraining,
            onCancelTraining: onCancelNeuralNetworkTraining,
            onInvalidateTraining: onInvalidateNeuralNetworkTraining
        )
    }
}
