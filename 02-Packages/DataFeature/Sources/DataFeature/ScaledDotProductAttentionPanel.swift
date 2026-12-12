import Charts
import DataAnalysis
import SwiftUI
#if os(macOS)
import AppKit
#endif

#if os(macOS)
@MainActor
private struct AccessibleColumnCheckbox: NSViewRepresentable {
    let title: String
    @Binding var isOn: Bool

    func makeNSView(context: Context) -> NSButton {
        NSButton(checkboxWithTitle: title, target: context.coordinator, action: #selector(Coordinator.toggle(_:)))
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.parent = self
        button.title = title
        button.state = isOn ? .on : .off
        button.setAccessibilityLabel(title)
        button.setAccessibilityHelp("\(title)：切换是否将此数值列载入输入矩阵 X")
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject {
        var parent: AccessibleColumnCheckbox

        init(parent: AccessibleColumnCheckbox) {
            self.parent = parent
        }

        @MainActor @objc func toggle(_ sender: NSButton) {
            parent.isOn = sender.state == .on
        }
    }
}
#endif

private struct AttentionTokenWeight: Identifiable {
    let id: Int
    let label: String
    let weight: Double
}

enum AttentionQueryMode: String, CaseIterable, Identifiable {
    case single
    case multiple
    case projected
    case multiHead

    var id: Self { self }
}

enum AttentionLearningPathStep: Equatable {
    static let heading = "Attention 面板当前步骤"

    case scaledDotProduct
    case inputProjectionAndMultiHead
    case encoderBlock
    case encoderStack

    init(mode: AttentionQueryMode, showsEncoderBlock: Bool, hasEncoderStackConfiguration: Bool = false) {
        switch mode {
        case .single, .multiple:
            self = .scaledDotProduct
        case .projected:
            self = .inputProjectionAndMultiHead
        case .multiHead:
            if showsEncoderBlock {
                self = .encoderBlock
            } else {
                self = hasEncoderStackConfiguration ? .encoderStack : .inputProjectionAndMultiHead
            }
        }
    }

    var description: String {
        switch self {
        case .scaledDotProduct:
            "缩放点积注意力 · 查看点积、softmax 权重与加权输出。"
        case .inputProjectionAndMultiHead:
            "输入投影与多头组合 · 查看 Q/K/V 投影及各头如何合并。"
        case .encoderBlock:
            "简化编码器块 · 查看残差、层归一化与前馈层的逐步计算。"
        case .encoderStack:
            "全序列多层编码器栈 · 每层处理全部输入行；可显式计算并查看各层表示与所选行追踪。"
        }
    }
}

private struct AttentionHeadEditor: Identifiable {
    let id: Int
    var query: String
    var key: String
    var value: String
}

private enum AttentionPositionEncodingMode: String, CaseIterable, Identifiable {
    case none
    case sinusoidal

    var id: Self { self }
}

private enum AttentionVisibilityMode: String, CaseIterable, Identifiable {
    case all
    case causal

    var id: Self { self }
}

/// Interactive single- and selected-row multi-query attention views for learning the core mechanism.
struct ScaledDotProductAttentionPanel: View {
    private let analysisTable: DataTable
    @State private var queryText = "1, 0"
    @State private var queriesText = "1, 0\n0, 1\n1, 1"
    @State private var queryMode: AttentionQueryMode = .single
    @State private var positionEncodingMode: AttentionPositionEncodingMode = .none
    @State private var visibilityMode: AttentionVisibilityMode = .all
    @State private var selectedQueryRowText = "1"
    @State private var keysText = "1, 0\n0, 1\n1, 1"
    @State private var valuesText = "2, 0\n0, 4\n1, 2"
    @State private var labelsText = "词元 1, 词元 2, 词元 3"
    @State private var tokenVectorsText = "1, 0\n0, 1\n1, 1"
    @State private var queryWeightsText = "1, 0\n0, 1"
    @State private var keyWeightsText = "1, 0.5\n0.5, 1"
    @State private var valueWeightsText = "2, 0\n0, 1"
    @State private var headCountText = "2"
    @State private var headEditors: [AttentionHeadEditor] = []
    @State private var selectedHeadIndex = 0
    @State private var outputWeightsText = "0.5, 0\n0, 0.5\n0.5, 0\n0, 0.5"
    @State private var hasEncoderBlockConfiguration = false
    @State private var showsEncoderBlock = false
    @State private var showsEncoderStackEditor = false
    @State private var encoderStackConfiguration: [TransformerEncoderLayerConfiguration]?
    @State private var encoderFirstScaleText = "1, 1"
    @State private var encoderFirstBiasText = "0, 0"
    @State private var encoderFeedForwardInputWeightsText = "1, 0\n0, 1"
    @State private var encoderFeedForwardHiddenBiasText = "0, 0"
    @State private var encoderFeedForwardOutputWeightsText = "1, 0\n0, 1"
    @State private var encoderFeedForwardOutputBiasText = "0, 0"
    @State private var encoderSecondScaleText = "1, 1"
    @State private var encoderSecondBiasText = "0, 0"
    @State private var encoderNormalizationEpsilonText = "0.00001"
    @State private var diagnostic: String?
    @State private var lastComputedStudy: ProjectedAttentionStudy?
    @State private var selectedSourceColumnIDs: Set<String>
    @State private var inputSource: ProjectedAttentionInputSource?
    @FocusState private var focusedEditorID: String?
    private let committedStudy: ProjectedAttentionStudy?
    private let evaluation: AttentionLessonEvaluationResult?
    private let evaluationError: AttentionLessonEvaluationError?
    private let isEvaluating: Bool
    private let onSave: (ProjectedAttentionStudy) -> String?
    private let onEvaluate: (AttentionLessonRequest) -> Void
    private let onCancelEvaluation: () -> Void
    private var result: ScaledDotProductAttentionResult? { evaluation?.attention }
    private var projectionResult: AttentionProjectionResult? { evaluation?.projection }
    private var multiHeadResult: MultiHeadAttentionResult? { evaluation?.multiHead }
    private var encoderBlockResult: TransformerEncoderBlockResult? { evaluation?.encoderBlock }
    private var positionEncodingResult: SinusoidalPositionEncodingResult? { evaluation?.positionEncoding }

    init(
        analysisTable: DataTable,
        study: ProjectedAttentionStudy?,
        evaluation: AttentionLessonEvaluationResult?,
        isEvaluating: Bool,
        evaluationError: AttentionLessonEvaluationError?,
        onSave: @escaping (ProjectedAttentionStudy) -> String?,
        onEvaluate: @escaping (AttentionLessonRequest) -> Void,
        onCancelEvaluation: @escaping () -> Void
    ) {
        self.analysisTable = analysisTable
        committedStudy = study
        self.evaluation = evaluation
        self.isEvaluating = isEvaluating
        self.evaluationError = evaluationError
        self.onSave = onSave
        self.onEvaluate = onEvaluate
        self.onCancelEvaluation = onCancelEvaluation
        let sourceColumns = study?.inputSource?.columnIDs.map(\.rawValue)
            ?? analysisTable.columns.first(where: { $0.kind == .number }).map { [$0.id.rawValue] }
            ?? []
        _selectedSourceColumnIDs = State(initialValue: Set(sourceColumns))
        _inputSource = State(initialValue: study?.inputSource)
        let encoderConfiguration = study?.encoderBlockConfiguration
            ?? (try? TransformerEncoderBlockConfiguration.identity(inputWidth: study?.tokenVectors.first?.count ?? 2))
        _hasEncoderBlockConfiguration = State(initialValue: study?.encoderBlockConfiguration != nil)
        _showsEncoderBlock = State(initialValue: study?.encoderBlockConfiguration != nil)
        _encoderStackConfiguration = State(initialValue: study?.encoderStackConfiguration)
        _encoderFirstScaleText = State(initialValue: encoderConfiguration.map { Self.formatVectorForEditor($0.firstNormalizationScale) } ?? "1, 1")
        _encoderFirstBiasText = State(initialValue: encoderConfiguration.map { Self.formatVectorForEditor($0.firstNormalizationBias) } ?? "0, 0")
        _encoderFeedForwardInputWeightsText = State(initialValue: encoderConfiguration.map { Self.formatMatrixForEditor($0.feedForwardInputWeights) } ?? "1, 0\n0, 1")
        _encoderFeedForwardHiddenBiasText = State(initialValue: encoderConfiguration.map { Self.formatVectorForEditor($0.feedForwardHiddenBias) } ?? "0, 0")
        _encoderFeedForwardOutputWeightsText = State(initialValue: encoderConfiguration.map { Self.formatMatrixForEditor($0.feedForwardOutputWeights) } ?? "1, 0\n0, 1")
        _encoderFeedForwardOutputBiasText = State(initialValue: encoderConfiguration.map { Self.formatVectorForEditor($0.feedForwardOutputBias) } ?? "0, 0")
        _encoderSecondScaleText = State(initialValue: encoderConfiguration.map { Self.formatVectorForEditor($0.secondNormalizationScale) } ?? "1, 1")
        _encoderSecondBiasText = State(initialValue: encoderConfiguration.map { Self.formatVectorForEditor($0.secondNormalizationBias) } ?? "0, 0")
        _encoderNormalizationEpsilonText = State(initialValue: encoderConfiguration.map { Self.formatScalar($0.normalizationEpsilon) } ?? "0.00001")
        if let study {
            _queryMode = State(initialValue: study.multiHeadConfiguration == nil ? .projected : .multiHead)
            _positionEncodingMode = State(initialValue: study.usesSinusoidalPositionEncoding ? .sinusoidal : .none)
            _visibilityMode = State(initialValue: study.usesCausalVisibility ? .causal : .all)
            _selectedQueryRowText = State(initialValue: String(study.selectedQueryRow + 1))
            _labelsText = State(initialValue: study.tokenLabels.joined(separator: ", "))
            _tokenVectorsText = State(initialValue: Self.formatMatrixForEditor(study.tokenVectors))
            _queryWeightsText = State(initialValue: Self.formatMatrixForEditor(study.queryWeights))
            _keyWeightsText = State(initialValue: Self.formatMatrixForEditor(study.keyWeights))
            _valueWeightsText = State(initialValue: Self.formatMatrixForEditor(study.valueWeights))
            if let configuration = study.multiHeadConfiguration {
                _headCountText = State(initialValue: String(configuration.heads.count))
                _headEditors = State(initialValue: configuration.heads.enumerated().map { index, head in
                    AttentionHeadEditor(id: index, query: Self.formatMatrixForEditor(head.query), key: Self.formatMatrixForEditor(head.key), value: Self.formatMatrixForEditor(head.value))
                })
                _selectedHeadIndex = State(initialValue: configuration.selectedHeadIndex)
                _outputWeightsText = State(initialValue: Self.formatMatrixForEditor(configuration.outputWeights))
            } else {
                _headEditors = State(initialValue: Self.defaultHeadEditors(width: study.tokenVectors.first?.count ?? 2))
            }
        } else {
            _headEditors = State(initialValue: Self.defaultHeadEditors(width: 2))
        }
    }

    private var numericSourceColumns: [DataColumn] {
        analysisTable.columns.filter { $0.kind == .number }
    }

    private var currentInputWidth: Int? {
        guard let matrix = try? parseMatrix(tokenVectorsText) else { return nil }
        return matrix.first?.count
    }

    private var orderedSelectedSourceColumnIDs: [ColumnID] {
        numericSourceColumns
            .filter { selectedSourceColumnIDs.contains($0.id.rawValue) }
            .map(\.id)
    }

    private static func formatMatrixForEditor(_ matrix: [[Double]]) -> String {
        matrix.map { row in row.map { String($0) }.joined(separator: ", ") }.joined(separator: "\n")
    }

    private static func formatVectorForEditor(_ vector: [Double]) -> String {
        vector.map { String($0) }.joined(separator: ", ")
    }

    private static func formatScalar(_ value: Double) -> String {
        String(value)
    }

    private static func defaultHeadEditors(width: Int) -> [AttentionHeadEditor] {
        let dimension = max(1, width)
        let identity = identityMatrix(dimension)
        var alternate = identity
        if dimension > 1 {
            for row in alternate.indices { alternate[row].swapAt(0, 1) }
        } else {
            alternate[0][0] = -1
        }
        return [
            AttentionHeadEditor(id: 0, query: formatMatrixForEditor(identity), key: formatMatrixForEditor(identity), value: formatMatrixForEditor(identity)),
            AttentionHeadEditor(id: 1, query: formatMatrixForEditor(identity), key: formatMatrixForEditor(alternate), value: formatMatrixForEditor(identity))
        ]
    }

    private var multiHeadEditors: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("注意力头数", text: $headCountText)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 110)
                    .accessibilityIdentifier("attention-head-count")
                Button("应用头数") { resizeHeads() }
                    .accessibilityIdentifier("attention-apply-head-count")
            }
            if !headEditors.isEmpty {
                Picker("当前编辑的头", selection: $selectedHeadIndex) {
                    ForEach(headEditors.indices, id: \.self) { index in
                        Text("第 \(index + 1) 个头").tag(index)
                    }
                }
                .accessibilityIdentifier("attention-head-selector")
                let index = min(max(0, selectedHeadIndex), headEditors.count - 1)
                vectorEditor("第 \(index + 1) 个头的查询投影 WQ", text: headBinding(index: index, keyPath: \.query), id: "attention-head-query-weights")
                vectorEditor("第 \(index + 1) 个头的键投影 WK", text: headBinding(index: index, keyPath: \.key), id: "attention-head-key-weights")
                vectorEditor("第 \(index + 1) 个头的值投影 WV", text: headBinding(index: index, keyPath: \.value), id: "attention-head-value-weights")
            }
            vectorEditor("输出投影矩阵 W_O", text: $outputWeightsText, id: "attention-output-weights")
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private func headBinding(index: Int, keyPath: WritableKeyPath<AttentionHeadEditor, String>) -> Binding<String> {
        Binding(
            get: { headEditors.indices.contains(index) ? headEditors[index][keyPath: keyPath] : "" },
            set: { value in
                guard headEditors.indices.contains(index) else { return }
                headEditors[index][keyPath: keyPath] = value
                invalidateResults()
            }
        )
    }

    private func resizeHeads() {
        guard let requested = Int(headCountText), requested >= 2 else {
            diagnostic = "多头模式至少需要 2 个头，请输入不小于 2 的整数。"
            return
        }
        guard requested != headEditors.count else { return }
        let width = (try? parseMatrix(tokenVectorsText).first?.count) ?? 2
        let defaults = Self.defaultHeadEditors(width: width)
        var resized = Array(headEditors.prefix(requested))
        while resized.count < requested {
            let index = resized.count
            let template = defaults[index % defaults.count]
            resized.append(AttentionHeadEditor(id: index, query: template.query, key: template.key, value: template.value))
        }
        headEditors = resized.enumerated().map { index, head in
            AttentionHeadEditor(id: index, query: head.query, key: head.key, value: head.value)
        }
        if headEditors.count > 0 { selectedHeadIndex = min(selectedHeadIndex, headEditors.count - 1) }
        resetOutputProjection(width: width, headCount: requested)
        invalidateResults()
        headCountText = String(requested)
        persistProjectedDraftIfValid()
    }

    private func beginEncoderBlockLesson() {
        if !hasEncoderBlockConfiguration { resetEncoderBlockParameters() }
        hasEncoderBlockConfiguration = true
        showsEncoderBlock = true
        invalidateResults()
        persistProjectedDraftIfValid()
    }

    private func resetEncoderBlockParameters() {
        let width = (try? parseMatrix(tokenVectorsText).first?.count) ?? 2
        guard let configuration = try? TransformerEncoderBlockConfiguration.identity(inputWidth: width) else {
            diagnostic = "当前输入宽度无法创建编码器块默认参数。"
            return
        }
        encoderFirstScaleText = Self.formatVectorForEditor(configuration.firstNormalizationScale)
        encoderFirstBiasText = Self.formatVectorForEditor(configuration.firstNormalizationBias)
        encoderFeedForwardInputWeightsText = Self.formatMatrixForEditor(configuration.feedForwardInputWeights)
        encoderFeedForwardHiddenBiasText = Self.formatVectorForEditor(configuration.feedForwardHiddenBias)
        encoderFeedForwardOutputWeightsText = Self.formatMatrixForEditor(configuration.feedForwardOutputWeights)
        encoderFeedForwardOutputBiasText = Self.formatVectorForEditor(configuration.feedForwardOutputBias)
        encoderSecondScaleText = Self.formatVectorForEditor(configuration.secondNormalizationScale)
        encoderSecondBiasText = Self.formatVectorForEditor(configuration.secondNormalizationBias)
        encoderNormalizationEpsilonText = Self.formatScalar(configuration.normalizationEpsilon)
        hasEncoderBlockConfiguration = true
        showsEncoderBlock = true
        invalidateResults()
    }

    private func resetOutputProjection(width: Int, headCount: Int) {
        let dimension = max(1, width)
        outputWeightsText = Self.formatMatrixForEditor((0..<(headCount * dimension)).map { row in
            (0..<dimension).map { column in row % dimension == column ? 1.0 / Double(headCount) : 0 }
        })
    }

    private var chartValues: [AttentionTokenWeight] {
        guard let result else { return [] }
        let labels = tokenLabels
        return result.weights.indices.map { index in
            AttentionTokenWeight(id: index, label: labels.indices.contains(index) ? labels[index] : "\(attentionItemName) \(index + 1)", weight: result.weights[index])
        }
    }

    private var tokenLabels: [String] {
        labelsText.split(whereSeparator: { $0 == "," || $0 == "，" || $0.isNewline }).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private var resultQueryDescription: String {
        switch queryMode {
        case .single: "当前查询"
        case .multiple: "查询第 \(Int(selectedQueryRowText) ?? 1) 行"
        case .projected:
            "\(attentionItemName)第 \(Int(selectedQueryRowText) ?? 1) 行"
        case .multiHead:
            "\(attentionItemName)第 \(Int(selectedQueryRowText) ?? 1) 行"
        }
    }

    private var attentionItemName: String { inputSource == nil ? "词元" : "样本位置" }
    private var attentionLabelName: String { inputSource == nil ? "词元标签" : "样本标签" }

    private var panelTitle: String {
        switch queryMode {
        case .single: "注意力 · 单个查询"
        case .multiple: "注意力 · 多个查询"
        case .projected: "注意力 · 输入投影"
        case .multiHead: "注意力 · 多头对照"
        }
    }

    private var positionEncodingDescription: String {
        if positionEncodingMode == .sinusoidal {
            return "正弦位置编码按输入行序号加入 X 后再计算 Q/K/V；第一行位置为 0。此处只演示位置向量相加，不含文字嵌入或嵌入缩放。"
        }
        return inputSource == nil
            ? "每行是手工输入的数值表示；当前不加入位置编码，因此注意力只由数值内容决定。标签只用于标注，不进行分词或文字编码。"
            : "每行对应当前分析样本中的一个数值数据行；当前不加入位置编码，因此注意力只由数值内容决定。标签只用于标注，不进行分词或文字编码。"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            learningPathGuide
            Text(panelTitle)
                .font(.headline)
            Text(queryMode == .projected || queryMode == .multiHead
                 ? (inputSource == nil
                    ? "从一组输入表示和三种投影矩阵生成 Q、K、V，再观察所选词元如何关注这组输入。"
                    : "从当前分析样本的数值行生成 Q、K、V，再观察所选样本位置如何按权重汇总其他输入行。")
                 : "调整查询向量，以及每个词元对应的键和值，观察匹配分数如何转化为权重，并合成为输出。")
                .font(.caption).foregroundStyle(.secondary)
            Picker("计算方式", selection: queryModeSelection) {
                Text("单个查询").tag(AttentionQueryMode.single)
                Text("多个查询（逐行查看）").tag(AttentionQueryMode.multiple)
                Text("由输入投影（自注意力）").tag(AttentionQueryMode.projected)
                Text("多头 Attention（逐头对照）").tag(AttentionQueryMode.multiHead)
            }
            .accessibilityIdentifier("attention-query-mode")
            if queryMode == .single {
                vectorEditor("查询向量 Q", text: $queryText, id: "attention-query")
            } else if queryMode == .multiple {
                vectorEditor("查询矩阵 Q · 每行代表一个查询", text: $queriesText, id: "attention-queries")
                Text("每次计算所选的一行 Q，并与同一组 K/V 比较。逐行切换可观察不同查询的权重和输出；这还不是完整的 Transformer。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                projectedEditors
            }
            if queryMode != .projected && queryMode != .multiHead {
                vectorEditor("键向量 K · 每行对应一个词元", text: $keysText, id: "attention-keys")
                vectorEditor("值向量 V · 行顺序与键向量一致", text: $valuesText, id: "attention-values")
            }
            TextField("\(attentionLabelName)（可用逗号分隔）", text: $labelsText)
                .textFieldStyle(.roundedBorder)
                .focused($focusedEditorID, equals: "attention-token-labels")
                .accessibilityIdentifier("attention-token-labels")
            if queryMode != .projected && queryMode != .multiHead {
                Text("Q 是查询向量，K 是用于计算匹配分数的键向量，V 是按权重加权求和的值向量。这里的标签只用于标注各行，不会被转换成文字向量。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if queryMode != .single {
                TextField(
                    queryMode == .projected || queryMode == .multiHead
                        ? (inputSource == nil ? "当前查看的词元行（从 1 开始）" : "当前查看的样本位置（从 1 开始）")
                        : "当前查看的查询行（从 1 开始）",
                    text: $selectedQueryRowText
                )
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedEditorID, equals: "attention-selected-query")
                    .accessibilityIdentifier("attention-selected-query")
            }
            HStack(spacing: 10) {
                Button("计算注意力", action: calculate)
                    .disabled(isEvaluating)
                    .accessibilityIdentifier("attention-calculate")
                if isEvaluating {
                    ProgressView("正在计算…")
                    Button("取消", action: onCancelEvaluation)
                }
            }
            Text("分数ᵢ = Q · Kᵢ / √d；权重ᵢ = softmax(分数)ᵢ；输出 = Σ 权重ᵢ Vᵢ。d 是 Q、K 向量的维数。")
                .font(.caption.monospaced()).textSelection(.enabled)
            if let result {
                if let rawDotProducts = result.rawDotProducts, let scoreDivisor = result.scoreDivisor {
                    DisclosureGroup("查看注意力计算过程") {
                        Text("未缩放点积 Q · K：[\(rawDotProducts.map(format).joined(separator: ", "))]")
                        Text("缩放分母 √d：\(format(scoreDivisor))")
                        Text("缩放后分数 Q · K / √d：[\(result.scores.map(format).joined(separator: ", "))]")
                        if let visibleKeys = result.visibleKeys {
                            let visibleLabels = visibleKeys.indices.compactMap { index in
                                visibleKeys[index] && tokenLabels.indices.contains(index) ? tokenLabels[index] : nil
                            }
                            Text("参与 softmax 的\(attentionItemName)：\(visibleLabels.joined(separator: "、"))")
                        }
                    }
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .accessibilityIdentifier("attention-calculation-trace")
                }
            }
            Text(queryMode == .projected || queryMode == .multiHead
                 ? "本次只计算所选\(attentionItemName)对应的一行注意力权重，不生成完整的 N×N 注意力矩阵。点击计算会将有效配置保存到当前 Data 文档；重开后从配置重算结果。"
                 : "这是单个注意力头的一次计算。当前示例没有学习投影、位置编码、掩码、Transformer 模块或训练；结果仅显示在本次界面中，不会保存到文档。")
                .font(.caption2).foregroundStyle(.secondary)

            if (queryMode == .projected || queryMode == .multiHead) && (projectionResult != nil || positionEncodingResult != nil) {
                DisclosureGroup("查看位置编码与投影中间矩阵") {
                    if let positionEncodingResult {
                        Text("位置编码 PE = \(formatMatrix(positionEncodingResult.encodings))")
                        Text("加入位置编码后的 X + PE = \(formatMatrix(positionEncodingResult.positionedTokenVectors))")
                    }
                    if let projectionResult {
                        Text("Q = \(formatMatrix(projectionResult.queries))")
                        Text("K = \(formatMatrix(projectionResult.keys))")
                        Text("V = \(formatMatrix(projectionResult.values))")
                    }
                }
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .accessibilityIdentifier("attention-intermediate-results")
            }

            if let diagnostic {
                Text(diagnostic).font(.caption).foregroundStyle(.red).accessibilityIdentifier("attention-diagnostic")
            }
            if let result {
                Group {
                    Text("\(resultQueryDescription)的注意力分数：[\(result.scores.map(format).joined(separator: ", "))]")
                    Text("\(resultQueryDescription)的注意力权重：[\(result.weights.map(format).joined(separator: ", "))]")
                    Text("\(resultQueryDescription)的加权输出：[\(result.output.map(format).joined(separator: ", "))]")
                }
                .font(.caption.monospaced()).textSelection(.enabled)
                    .accessibilityIdentifier("attention-numeric-results")
                Chart(chartValues) { item in
                    BarMark(x: .value(attentionItemName, item.label), y: .value("注意力权重", item.weight))
                }
                .frame(height: 170)
                .accessibilityIdentifier("attention-weight-chart")
            }
            if let multiHeadResult {
                Group {
                    Text("各头拼接结果：\(formatVector(multiHeadResult.concatenatedOutput))")
                    Text("经 W_O 输出投影后的结果：\(formatVector(multiHeadResult.output))")
                }
                .font(.caption.monospaced()).textSelection(.enabled)
                .accessibilityIdentifier("attention-multi-head-output")
            }
            if let encoderBlockResult {
                encoderBlockResultView(encoderBlockResult)
            }
        }
        .onChange(of: queryText) { _, _ in invalidateResults() }
        .onChange(of: queriesText) { _, _ in invalidateResults() }
        .onChange(of: selectedQueryRowText) { _, _ in invalidateResults() }
        .onChange(of: keysText) { _, _ in invalidateResults() }
        .onChange(of: valuesText) { _, _ in invalidateResults() }
        .onChange(of: labelsText) { _, _ in invalidateResults() }
        .onChange(of: tokenVectorsText) { _, _ in
            if focusedEditorID == "attention-token-vectors" { inputSource = nil }
            invalidateResults()
        }
        .onChange(of: queryWeightsText) { _, _ in invalidateResults() }
        .onChange(of: keyWeightsText) { _, _ in invalidateResults() }
        .onChange(of: valueWeightsText) { _, _ in invalidateResults() }
        .onChange(of: outputWeightsText) { _, _ in invalidateResults() }
        .onChange(of: encoderFirstScaleText) { _, _ in invalidateResults() }
        .onChange(of: encoderFirstBiasText) { _, _ in invalidateResults() }
        .onChange(of: encoderFeedForwardInputWeightsText) { _, _ in invalidateResults() }
        .onChange(of: encoderFeedForwardHiddenBiasText) { _, _ in invalidateResults() }
        .onChange(of: encoderFeedForwardOutputWeightsText) { _, _ in invalidateResults() }
        .onChange(of: encoderFeedForwardOutputBiasText) { _, _ in invalidateResults() }
        .onChange(of: encoderSecondScaleText) { _, _ in invalidateResults() }
        .onChange(of: encoderSecondBiasText) { _, _ in invalidateResults() }
        .onChange(of: encoderNormalizationEpsilonText) { _, _ in invalidateResults() }
        .onChange(of: selectedHeadIndex) { _, _ in handleSelectedHeadChange() }
        .onChange(of: headCountText) { _, _ in invalidateResults() }
        .onChange(of: focusedEditorID) { oldEditorID, newEditorID in
            guard oldEditorID != nil, oldEditorID != newEditorID,
                  queryMode == .projected || queryMode == .multiHead else { return }
            persistProjectedDraftIfValid()
        }
        .onChange(of: committedStudy) { _, newStudy in synchronize(with: newStudy) }
        .onChange(of: evaluationError) { _, error in if let error { diagnostic = message(for: error) } }
    }

    private var projectedEditors: some View {
        VStack(alignment: .leading, spacing: 6) {
            analysisSampleCaptureControls
            vectorEditor(
                inputSource == nil ? "输入表示矩阵 X · 每行是一个词元的数值表示" : "输入表示矩阵 X · 每行是一个数据样本的数值表示",
                text: $tokenVectorsText,
                id: "attention-token-vectors"
            )
            if let inputSource {
                VStack(alignment: .leading, spacing: 2) {
                    Text("X 是当前分析样本的独立快照：\(inputSource.rowIDs.count) 行。")
                    Text("数值列按表格列顺序为：\(inputSource.columnNames.joined(separator: "、"))。")
                    Text("每个数据行仅作为数值位置输入，不代表文字词元；位置编码按载入行序计算。修改数据表不会自动改变此输入；可再次载入以刷新。")
                }
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("attention-input-source")
            } else {
                Text("X 当前为手工输入；可从上方当前分析样本载入数值快照。")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("attention-input-source")
            }
            vectorEditor("查询投影矩阵 WQ", text: $queryWeightsText, id: "attention-query-weights")
            vectorEditor("键投影矩阵 WK", text: $keyWeightsText, id: "attention-key-weights")
            vectorEditor("值投影矩阵 WV", text: $valueWeightsText, id: "attention-value-weights")
            Text("按行向量约定计算 Q = XWQ、K = XWK、V = XWV。Q 与 K 的输出维数必须相同，V 的维数可以不同。")
                .font(.caption).foregroundStyle(.secondary)
            Text("不会自动标准化 X 或投影结果；输入量纲和数值尺度会影响 Q/K 分数与注意力权重。")
                .font(.caption).foregroundStyle(.secondary)
            Text("有效配置在离开输入框时保存到当前 Data 文档；无效输入不会覆盖上次有效配置。")
                .font(.caption).foregroundStyle(.secondary)
            Picker("位置编码", selection: positionEncodingModeSelection) {
                Text("不添加位置编码").tag(AttentionPositionEncodingMode.none)
                Text("正弦位置编码").tag(AttentionPositionEncodingMode.sinusoidal)
            }
            .accessibilityIdentifier("attention-position-encoding-mode")
            Text(positionEncodingDescription).font(.caption).foregroundStyle(.secondary)
            if positionEncodingMode == .sinusoidal {
                Text("PE(pos, 2i) = sin(pos / 10000^(2i/d))；PE(pos, 2i+1) = cos(pos / 10000^(2i/d))。d 是输入向量维数，i 是维度对的序号。")
                    .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Picker("键的可见范围", selection: visibilityModeSelection) {
                Text("全部输入行").tag(AttentionVisibilityMode.all)
                Text("因果：当前行及之前").tag(AttentionVisibilityMode.causal)
            }
            .accessibilityIdentifier("attention-visibility-mode")
            Text(visibilityMode == .causal
                 ? "因果模式按输入行序屏蔽未来行；被屏蔽行不参与 softmax。"
                 : "默认让当前查询查看全部输入行；因果模式会按行序排除之后的输入。")
                .font(.caption).foregroundStyle(.secondary)
            if queryMode == .multiHead {
                multiHeadEditors
                Text("各头共享输入、查询行和键可见范围；结果拼接后应用 W_O。这里只计算所选行，不含训练。")
                    .font(.caption).foregroundStyle(.secondary)
                if showsEncoderBlock {
                    encoderBlockEditors
                } else {
                    Button("继续学习：简化编码器块") { beginEncoderBlockLesson() }
                        .accessibilityIdentifier("attention-begin-encoder-block")
                }
                if showsEncoderBlock || encoderStackConfiguration != nil {
                    encoderStackConfigurationEditor
                }
            } else {
                Text("先在“计算方式”中选择多头 Attention，计算后即可继续观察残差、层归一化（LayerNorm）与前馈层。当前不包含训练或完整 Transformer。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var encoderStackConfigurationEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsEncoderStackEditor {
                Text("多层编码器配置保存在当前 Data 文档；编辑器只修改参数，不在此处同步启动全序列计算。")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let inputWidth = encoderStackInputWidth {
                    TransformerEncoderStackConfigurationEditor(
                        layers: encoderStackLayersBinding,
                        inputWidth: inputWidth,
                        onCreateInitialLayer: initialEncoderStackLayerFactory
                    )
                } else {
                    Text("请先提供有效的输入矩阵 X，再创建编码器层。")
                        .font(.caption).foregroundStyle(.orange)
                }
                Button("收起多层编码器参数") { showsEncoderStackEditor = false }
                    .accessibilityIdentifier("attention-hide-encoder-stack-editor")
            } else {
                Button("继续学习：多层编码器栈") { showsEncoderStackEditor = true }
                    .accessibilityIdentifier("attention-show-encoder-stack-editor")
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var encoderStackInputWidth: Int? {
        guard let input = try? parseMatrix(tokenVectorsText), let firstRow = input.first else { return nil }
        return firstRow.count
    }

    private var encoderStackLayersBinding: Binding<[TransformerEncoderLayerConfiguration]> {
        Binding(
            get: { encoderStackConfiguration ?? [] },
            set: { layers in
                encoderStackConfiguration = layers.isEmpty ? nil : layers
                invalidateResults()
                persistProjectedDraftIfValid()
            }
        )
    }

    private var initialEncoderStackLayerFactory: (() -> TransformerEncoderLayerConfiguration)? {
        guard let layer = makeInitialEncoderStackLayer() else { return nil }
        return { layer }
    }

    private func makeInitialEncoderStackLayer() -> TransformerEncoderLayerConfiguration? {
        guard let inputWidth = encoderStackInputWidth,
              let heads = try? headEditors.map({ editor in
                  AttentionHeadWeights(
                      query: try parseMatrix(editor.query),
                      key: try parseMatrix(editor.key),
                      value: try parseMatrix(editor.value)
                  )
              }),
              let outputWeights = try? parseMatrix(outputWeightsText),
              let block = try? makeEncoderBlockConfiguration() else { return nil }
        let layer = TransformerEncoderLayerConfiguration(
            heads: heads,
            attentionOutputWeights: outputWeights,
            block: block
        )
        return layer.isValid(inputWidth: inputWidth) ? layer : nil
    }

    private var learningPathGuide: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(AttentionLearningPathStep.heading).font(.caption.weight(.semibold))
            Text(ModernAILearningGuideView.attentionRouteTitle)
            Text(AttentionLearningPathStep(
                mode: queryMode,
                showsEncoderBlock: showsEncoderBlock,
                hasEncoderStackConfiguration: encoderStackConfiguration != nil
            ).description)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .accessibilityIdentifier("attention-learning-path")
    }

    private var encoderBlockEditors: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("简化 Transformer 编码器块").font(.subheadline.weight(.semibold))
                Spacer()
                Button("返回多头步骤") { showsEncoderBlock = false; invalidateResults() }
                    .accessibilityIdentifier("attention-hide-encoder-block")
            }
            Text("后归一化（post-norm）前向计算：a = 多头注意力；r = LayerNorm₁(Xᵢ + a)；z = ReLU(rW₁ + b₁)；y = LayerNorm₂(r + zW₂ + b₂)。隐藏宽度由 W₁ 的列数决定。")
            Text("可编辑两组归一化参数与前馈矩阵。LayerNorm 使用总体方差和 ε；此步骤不训练权重，也不是完整 Transformer。")
            if currentInputWidth == 1 {
                Text("当前每行只有 1 个数值维度。两次 LayerNorm 的归一化值都会是 0，因此最终输出 y 只由第二层偏移 β₂ 决定；这是公式的结果，不是计算失败。选择至少两个数值特征可观察多维归一化效果。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("attention-single-dimension-layernorm-note")
            }
            vectorEditor("LayerNorm₁ 缩放 γ₁", text: $encoderFirstScaleText, id: "attention-encoder-norm1-scale")
            vectorEditor("LayerNorm₁ 偏移 β₁", text: $encoderFirstBiasText, id: "attention-encoder-norm1-bias")
            vectorEditor("前馈输入权重 W₁ · 输入宽度 × 隐藏宽度", text: $encoderFeedForwardInputWeightsText, id: "attention-encoder-ffn-input-weights")
            vectorEditor("前馈隐藏偏置 b₁", text: $encoderFeedForwardHiddenBiasText, id: "attention-encoder-ffn-hidden-bias")
            vectorEditor("前馈输出权重 W₂ · 隐藏宽度 × 输入宽度", text: $encoderFeedForwardOutputWeightsText, id: "attention-encoder-ffn-output-weights")
            vectorEditor("前馈输出偏置 b₂", text: $encoderFeedForwardOutputBiasText, id: "attention-encoder-ffn-output-bias")
            vectorEditor("LayerNorm₂ 缩放 γ₂", text: $encoderSecondScaleText, id: "attention-encoder-norm2-scale")
            vectorEditor("LayerNorm₂ 偏移 β₂", text: $encoderSecondBiasText, id: "attention-encoder-norm2-bias")
            TextField("归一化稳定项 ε", text: $encoderNormalizationEpsilonText)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("attention-encoder-epsilon")
            Button("重置本步骤参数") { resetEncoderBlockParameters() }
                .accessibilityIdentifier("attention-reset-encoder-block")
        }
        .font(.caption)
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityIdentifier("attention-encoder-block-editors")
    }

    private func encoderBlockResultView(_ block: TransformerEncoderBlockResult) -> some View {
        DisclosureGroup("简化编码器块的前向结果") {
            Group {
                Text("Attention 输出 a：\(formatVector(multiHeadResult?.output ?? []))")
                Text("注意力残差 Xᵢ + a：\(formatVector(block.attentionResidual))")
                Text("LayerNorm₁ 均值 μ：\(format(block.firstLayerNormalization.mean))；总体方差 σ²：\(format(block.firstLayerNormalization.variance))")
                Text("LayerNorm₁ 输出 r：\(formatVector(block.firstLayerNormalization.output))")
                Text("W₁ 仿射后：\(formatVector(block.feedForwardPreActivation))")
                Text("ReLU 后：\(formatVector(block.feedForwardActivation))")
                Text("前馈输出 f：\(formatVector(block.feedForwardOutput))")
                Text("前馈残差 r + f：\(formatVector(block.feedForwardResidual))")
                Text("LayerNorm₂ 均值 μ：\(format(block.secondLayerNormalization.mean))；总体方差 σ²：\(format(block.secondLayerNormalization.variance))")
                Text("编码器块输出 y：\(formatVector(block.secondLayerNormalization.output))")
            }
            .font(.caption.monospaced())
            .textSelection(.enabled)
        }
        .accessibilityIdentifier("attention-encoder-block-results")
    }

    private func vectorEditor(_ title: String, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.weight(.medium))
            TextEditor(text: text).font(.system(.caption, design: .monospaced))
                .frame(height: 54).overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
                .focused($focusedEditorID, equals: id)
                .accessibilityIdentifier(id)
        }
    }

    private func handleModeChange(from oldMode: AttentionQueryMode, to newMode: AttentionQueryMode) {
        invalidateResults()
        guard oldMode == .projected || oldMode == .multiHead || newMode == .projected || newMode == .multiHead else { return }
        if newMode == .multiHead && oldMode != .projected && oldMode != .multiHead {
            let width = (try? parseMatrix(tokenVectorsText).first?.count) ?? 2
            headEditors = Self.defaultHeadEditors(width: width)
            headCountText = "2"
            selectedHeadIndex = 0
            resetOutputProjection(width: width, headCount: 2)
        }
        persistProjectedDraftIfValid()
    }

    private var queryModeSelection: Binding<AttentionQueryMode> {
        Binding(
            get: { queryMode },
            set: { newMode in
                let oldMode = queryMode
                guard oldMode != newMode else { return }
                queryMode = newMode
                handleModeChange(from: oldMode, to: newMode)
            }
        )
    }

    private var positionEncodingModeSelection: Binding<AttentionPositionEncodingMode> {
        Binding(
            get: { positionEncodingMode },
            set: { newMode in
                guard positionEncodingMode != newMode else { return }
                positionEncodingMode = newMode
                invalidateResults()
                if queryMode == .projected || queryMode == .multiHead { persistProjectedDraftIfValid() }
            }
        )
    }

    private var visibilityModeSelection: Binding<AttentionVisibilityMode> {
        Binding(
            get: { visibilityMode },
            set: { newMode in
                guard visibilityMode != newMode else { return }
                visibilityMode = newMode
                invalidateResults()
                if queryMode == .projected || queryMode == .multiHead { persistProjectedDraftIfValid() }
            }
        )
    }

    private func handleSelectedHeadChange() {
        if queryMode == .multiHead {
            lastComputedStudy = nil
            onCancelEvaluation()
            persistProjectedDraftIfValid()
            if let study = currentProjectedStudy() { recompute(study) }
        }
    }

    private var analysisSampleCaptureControls: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("从当前分析样本载入")
                .font(.caption.weight(.medium))
            Text("每行作为一个样本位置，每个选中的数值列作为一个输入维度。按当前分析样本行序载入，不受表格视图排序影响；缺失或无效单元格会阻止载入，不自动删行或填值。")
                .font(.caption).foregroundStyle(.secondary)
            if numericSourceColumns.isEmpty {
                Text("当前分析样本没有数值列。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                DisclosureGroup("输入列（已选 \(selectedSourceColumnIDs.intersection(Set(numericSourceColumns.map { $0.id.rawValue })).count)）") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(numericSourceColumns, id: \.id) { column in
                                let selection = Binding(
                                    get: { selectedSourceColumnIDs.contains(column.id.rawValue) },
                                    set: { isOn in
                                        if isOn { selectedSourceColumnIDs.insert(column.id.rawValue) }
                                        else { selectedSourceColumnIDs.remove(column.id.rawValue) }
                                    }
                                )
                                Group {
                                    #if os(macOS)
                                    AccessibleColumnCheckbox(title: column.name, isOn: selection)
                                    #else
                                    Toggle(column.name, isOn: selection)
                                    #endif
                                }
                                .accessibilityIdentifier("attention-source-column-\(column.id.rawValue)")
                                .accessibilityHint("\(column.name)：切换是否将此数值列载入输入矩阵 X")
                            }
                        }
                    }
                    .frame(maxHeight: 120)
                }
                .accessibilityIdentifier("attention-source-columns")
                Button("载入所选数值列为 X 快照", action: captureAnalysisSample)
                    .disabled(analysisTable.rowIDs.isEmpty || orderedSelectedSourceColumnIDs.isEmpty)
                    .accessibilityIdentifier("attention-capture-analysis-sample")
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private func captureAnalysisSample() {
        let report = ProjectedAttentionStudy.inspectInputCapture(
            from: analysisTable,
            columnIDs: orderedSelectedSourceColumnIDs
        )
        guard let snapshot = report.snapshot else {
            diagnostic = message(for: report)
            return
        }
        let width = snapshot.source.columnIDs.count
        tokenVectorsText = Self.formatMatrixForEditor(snapshot.tokenVectors)
        labelsText = snapshot.tokenVectors.indices.map { "样本 \($0 + 1)" }.joined(separator: ", ")
        selectedQueryRowText = "1"
        queryWeightsText = Self.formatMatrixForEditor(Self.identityMatrix(width))
        keyWeightsText = Self.formatMatrixForEditor(Self.identityMatrix(width))
        valueWeightsText = Self.formatMatrixForEditor(Self.identityMatrix(width))
        headEditors = Self.defaultHeadEditors(width: width)
        headCountText = "2"
        selectedHeadIndex = 0
        resetOutputProjection(width: width, headCount: 2)
        inputSource = snapshot.source
        diagnostic = nil
        invalidateResults()
        persistProjectedDraftIfValid()
    }

    private func message(for report: ProjectedAttentionInputCaptureReport) -> String {
        guard report.totalCellIssueCount > 0 else {
            return report.rejection.map(message(for:)) ?? "无法从当前分析样本载入输入。"
        }

        var lines = [
            "发现 \(report.totalCellIssueCount) 个无效单元格（缺失 \(report.missingCellCount)，无效 \(report.invalidCellCount)）；未载入，现有输入保持不变。"
        ]
        for issue in report.cellIssues {
            let row = (analysisTable.rowIDs.firstIndex(of: issue.rowID) ?? 0) + 1
            let columnName = analysisTable.column(id: issue.columnID)?.name ?? issue.columnID.rawValue
            let status: String
            switch issue.kind {
            case .missing:
                status = "缺失"
            case let .invalid(reason):
                switch reason {
                case .notNumeric: status = "无效：不是数值"
                case .nonFiniteNumber: status = "无效：不是有限数值"
                case .undefinedExpression: status = "无效：表达式结果未定义"
                case .expressionEvaluationFailed: status = "无效：表达式计算失败"
                }
            }
            lines.append("第 \(row) 行“\(columnName)”：\(status)")
        }
        if report.omittedCellIssueCount > 0 {
            lines.append("另有 \(report.omittedCellIssueCount) 项未列出。")
        }
        return lines.joined(separator: "\n")
    }

    private static func identityMatrix(_ width: Int) -> [[Double]] {
        (0..<width).map { row in (0..<width).map { $0 == row ? 1 : 0 } }
    }

    private func message(for error: ProjectedAttentionInputCaptureError) -> String {
        switch error {
        case .emptySample:
            return "当前分析样本没有数据行，无法载入。"
        case .emptySelection:
            return "请至少选择一个数值列。"
        case .duplicateColumnSelection:
            return "数值列选择重复，请调整后重试。"
        case .columnNotFound:
            return "所选数值列已不在当前分析样本中，请重新选择。"
        case let .nonNumericColumn(columnID):
            let name = analysisTable.column(id: columnID)?.name ?? columnID.rawValue
            return "“\(name)”不是数值列，无法载入 Attention 输入。"
        case let .missingValue(rowID, columnID):
            let row = (analysisTable.rowIDs.firstIndex(of: rowID) ?? 0) + 1
            let name = analysisTable.column(id: columnID)?.name ?? columnID.rawValue
            return "第 \(row) 行“\(name)”是缺失值；未载入。请先筛选该行或处理缺失值。"
        case let .invalidValue(rowID, columnID, issue):
            let row = (analysisTable.rowIDs.firstIndex(of: rowID) ?? 0) + 1
            let name = analysisTable.column(id: columnID)?.name ?? columnID.rawValue
            let reason: String
            switch issue {
            case .notNumeric: reason = "不是数值"
            case .nonFiniteNumber: reason = "不是有限数值"
            case .undefinedExpression: reason = "表达式结果未定义"
            case .expressionEvaluationFailed: reason = "表达式计算失败"
            }
            return "第 \(row) 行“\(name)”无效（\(reason)）；未载入。请先筛选该行或处理无效值。"
        }
    }

    private func calculate() {
        do {
            let request: AttentionLessonRequest
            switch queryMode {
            case .single:
                request = .singleQuery(
                    query: try parseVector(queryText),
                    keys: try parseMatrix(keysText),
                    values: try parseMatrix(valuesText),
                    tokenLabels: tokenLabels
                )
            case .multiple:
                let queries = try parseMatrix(queriesText)
                request = .selectedQuery(
                    queries: queries,
                    selectedQueryRow: try selectedQueryRowIndex(),
                    keys: try parseMatrix(keysText),
                    values: try parseMatrix(valuesText),
                    tokenLabels: tokenLabels
                )
            case .projected, .multiHead:
                let study = try makeProjectedStudy()
                if let error = onSave(study) {
                    diagnostic = error
                    return
                }
                lastComputedStudy = study
                request = queryMode == .multiHead ? .multiHeadStudy(study) : .projectedStudy(study)
            }
            diagnostic = nil
            onEvaluate(request)
        } catch let error as AttentionProjectionError {
            diagnostic = message(for: error)
        } catch let error as SinusoidalPositionEncodingError {
            diagnostic = message(for: error)
        } catch let error as ScaledDotProductAttentionError {
            diagnostic = message(for: error)
        } catch let error as MultiHeadAttentionError {
            diagnostic = message(for: error)
        } catch let error as TransformerEncoderBlockError {
            diagnostic = message(for: error)
        } catch {
            diagnostic = error.localizedDescription
        }
    }

    private func makeProjectedStudy() throws -> ProjectedAttentionStudy {
        let multiHeadConfiguration: MultiHeadAttentionConfiguration?
        if queryMode == .multiHead {
            guard let count = Int(headCountText), count == headEditors.count, count >= 2 else {
                throw InputError.invalidHeadCount
            }
            multiHeadConfiguration = MultiHeadAttentionConfiguration(
                heads: try headEditors.map { editor in
                    AttentionHeadWeights(
                        query: try parseMatrix(editor.query),
                        key: try parseMatrix(editor.key),
                        value: try parseMatrix(editor.value)
                    )
                },
                outputWeights: try parseMatrix(outputWeightsText),
                selectedHeadIndex: selectedHeadIndex
            )
        } else { multiHeadConfiguration = nil }
        let encoderBlockConfiguration: TransformerEncoderBlockConfiguration?
        if queryMode == .multiHead && hasEncoderBlockConfiguration {
            encoderBlockConfiguration = try makeEncoderBlockConfiguration()
        } else {
            encoderBlockConfiguration = nil
        }
        return try ProjectedAttentionStudy(
            tokenVectors: parseMatrix(tokenVectorsText),
            queryWeights: parseMatrix(queryWeightsText),
            keyWeights: parseMatrix(keyWeightsText),
            valueWeights: parseMatrix(valueWeightsText),
            tokenLabels: tokenLabels,
            selectedQueryRow: try selectedQueryRowIndex(),
            usesSinusoidalPositionEncoding: positionEncodingMode == .sinusoidal,
            usesCausalVisibility: visibilityMode == .causal,
            inputSource: inputSource,
            multiHeadConfiguration: multiHeadConfiguration,
            encoderBlockConfiguration: encoderBlockConfiguration,
            encoderStackConfiguration: encoderStackConfiguration
        )
    }

    private func makeEncoderBlockConfiguration() throws -> TransformerEncoderBlockConfiguration {
        let epsilon = try parseVector(encoderNormalizationEpsilonText)
        guard epsilon.count == 1 else { throw InputError.invalidNumber(encoderNormalizationEpsilonText) }
        return TransformerEncoderBlockConfiguration(
            firstNormalizationScale: try parseVector(encoderFirstScaleText),
            firstNormalizationBias: try parseVector(encoderFirstBiasText),
            feedForwardInputWeights: try parseMatrix(encoderFeedForwardInputWeightsText),
            feedForwardHiddenBias: try parseVector(encoderFeedForwardHiddenBiasText),
            feedForwardOutputWeights: try parseMatrix(encoderFeedForwardOutputWeightsText),
            feedForwardOutputBias: try parseVector(encoderFeedForwardOutputBiasText),
            secondNormalizationScale: try parseVector(encoderSecondScaleText),
            secondNormalizationBias: try parseVector(encoderSecondBiasText),
            normalizationEpsilon: epsilon[0]
        )
    }

    private func persistProjectedDraftIfValid() {
        do {
            let study = try makeProjectedStudy()
            if let error = onSave(study) {
                diagnostic = "Attention 配置未能保存：\(error)"
            } else {
                diagnostic = nil
            }
        } catch let error as InputError {
            diagnostic = "输入尚未保存：\(error.localizedDescription) 文档仍保留上次有效配置。"
        } catch let error as ScaledDotProductAttentionError {
            diagnostic = "输入尚未保存：\(message(for: error)) 文档仍保留上次有效配置。"
        } catch {
            diagnostic = "输入尚未保存：\(error.localizedDescription) 文档仍保留上次有效配置。"
        }
    }

    private func selectedQueryRowIndex() throws -> Int {
        guard let selectedRow = Int(selectedQueryRowText), selectedRow > 0 else {
            throw InputError.invalidQuerySelection
        }
        return selectedRow - 1
    }

    private func parseVector(_ text: String) throws -> [Double] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw InputError.emptyVector }
        guard let rows = MatrixParameterTextParser.matrix(trimmed) else {
            throw InputError.invalidParameterFormat
        }
        let values = rows.flatMap { $0 }
        guard !values.isEmpty else { throw InputError.emptyVector }
        return values
    }

    private func parseMatrix(_ text: String) throws -> [[Double]] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw InputError.emptyVector }
        let rows = trimmed.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        for (index, row) in rows.enumerated() {
            guard !String(row).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw InputError.emptyMatrixRow(index)
            }
        }
        guard let matrix = MatrixParameterTextParser.matrix(trimmed) else {
            throw InputError.invalidParameterFormat
        }
        return matrix
    }

    private func format(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0 ... 5))) }

    private func formatVector(_ values: [Double]) -> String { "[\(values.map(format).joined(separator: ", "))]" }

    private func formatMatrix(_ matrix: [[Double]]) -> String {
        "[" + matrix.map { "[\($0.map(format).joined(separator: ", "))]" }.joined(separator: ", ") + "]"
    }

    private func invalidateResults() {
        if (queryMode == .projected || queryMode == .multiHead),
           let lastComputedStudy,
           currentProjectedStudy() == lastComputedStudy {
            return
        }
        lastComputedStudy = nil
        diagnostic = nil
        onCancelEvaluation()
    }

    private func synchronize(with study: ProjectedAttentionStudy?) {
        if let study {
            // A locally edited valid draft is already represented by the incoming document value.
            // Keep the editor text untouched so a save echo does not move the insertion point.
            if currentProjectedStudy() == study {
                // The document can be opened into an already-mounted default editor whose
                // values happen to match the saved study. In that case the editor state is
                // already synchronized, but its derived result still needs to be evaluated.
                if evaluation == nil, evaluationError == nil, !isEvaluating {
                    recompute(study)
                }
                return
            }
            queryMode = study.multiHeadConfiguration == nil ? .projected : .multiHead
            if let configuration = study.multiHeadConfiguration {
                headCountText = String(configuration.heads.count)
                headEditors = configuration.heads.enumerated().map { index, head in
                    AttentionHeadEditor(id: index, query: Self.formatMatrixForEditor(head.query), key: Self.formatMatrixForEditor(head.key), value: Self.formatMatrixForEditor(head.value))
                }
                selectedHeadIndex = configuration.selectedHeadIndex
                outputWeightsText = Self.formatMatrixForEditor(configuration.outputWeights)
            } else {
                headEditors = Self.defaultHeadEditors(width: study.tokenVectors.first?.count ?? 2)
                headCountText = "2"
                selectedHeadIndex = 0
                resetOutputProjection(width: study.tokenVectors.first?.count ?? 2, headCount: 2)
            }
            inputSource = study.inputSource
            encoderStackConfiguration = study.encoderStackConfiguration
            positionEncodingMode = study.usesSinusoidalPositionEncoding ? .sinusoidal : .none
            visibilityMode = study.usesCausalVisibility ? .causal : .all
            selectedQueryRowText = String(study.selectedQueryRow + 1)
            labelsText = study.tokenLabels.joined(separator: ", ")
            tokenVectorsText = Self.formatMatrixForEditor(study.tokenVectors)
            queryWeightsText = Self.formatMatrixForEditor(study.queryWeights)
            keyWeightsText = Self.formatMatrixForEditor(study.keyWeights)
            valueWeightsText = Self.formatMatrixForEditor(study.valueWeights)
            hasEncoderBlockConfiguration = study.encoderBlockConfiguration != nil
            showsEncoderBlock = study.encoderBlockConfiguration != nil
            if let configuration = study.encoderBlockConfiguration {
                encoderFirstScaleText = Self.formatVectorForEditor(configuration.firstNormalizationScale)
                encoderFirstBiasText = Self.formatVectorForEditor(configuration.firstNormalizationBias)
                encoderFeedForwardInputWeightsText = Self.formatMatrixForEditor(configuration.feedForwardInputWeights)
                encoderFeedForwardHiddenBiasText = Self.formatVectorForEditor(configuration.feedForwardHiddenBias)
                encoderFeedForwardOutputWeightsText = Self.formatMatrixForEditor(configuration.feedForwardOutputWeights)
                encoderFeedForwardOutputBiasText = Self.formatVectorForEditor(configuration.feedForwardOutputBias)
                encoderSecondScaleText = Self.formatVectorForEditor(configuration.secondNormalizationScale)
                encoderSecondBiasText = Self.formatVectorForEditor(configuration.secondNormalizationBias)
                encoderNormalizationEpsilonText = Self.formatScalar(configuration.normalizationEpsilon)
            } else if let configuration = try? TransformerEncoderBlockConfiguration.identity(inputWidth: study.tokenVectors.first?.count ?? 2) {
                encoderFirstScaleText = Self.formatVectorForEditor(configuration.firstNormalizationScale)
                encoderFirstBiasText = Self.formatVectorForEditor(configuration.firstNormalizationBias)
                encoderFeedForwardInputWeightsText = Self.formatMatrixForEditor(configuration.feedForwardInputWeights)
                encoderFeedForwardHiddenBiasText = Self.formatVectorForEditor(configuration.feedForwardHiddenBias)
                encoderFeedForwardOutputWeightsText = Self.formatMatrixForEditor(configuration.feedForwardOutputWeights)
                encoderFeedForwardOutputBiasText = Self.formatVectorForEditor(configuration.feedForwardOutputBias)
                encoderSecondScaleText = Self.formatVectorForEditor(configuration.secondNormalizationScale)
                encoderSecondBiasText = Self.formatVectorForEditor(configuration.secondNormalizationBias)
                encoderNormalizationEpsilonText = Self.formatScalar(configuration.normalizationEpsilon)
            }
            recompute(study)
            return
        }

        guard queryMode == .projected || queryMode == .multiHead || result != nil else { return }
        queryMode = .single
        headEditors = Self.defaultHeadEditors(width: 2)
        headCountText = "2"
        selectedHeadIndex = 0
        resetOutputProjection(width: 2, headCount: 2)
        positionEncodingMode = .none
        visibilityMode = .all
        selectedQueryRowText = "1"
        labelsText = "词元 1, 词元 2, 词元 3"
        tokenVectorsText = "1, 0\n0, 1\n1, 1"
        queryWeightsText = "1, 0\n0, 1"
        keyWeightsText = "1, 0.5\n0.5, 1"
        valueWeightsText = "2, 0\n0, 1"
        hasEncoderBlockConfiguration = false
        showsEncoderBlock = false
        if let configuration = try? TransformerEncoderBlockConfiguration.identity(inputWidth: 2) {
            encoderFirstScaleText = Self.formatVectorForEditor(configuration.firstNormalizationScale)
            encoderFirstBiasText = Self.formatVectorForEditor(configuration.firstNormalizationBias)
            encoderFeedForwardInputWeightsText = Self.formatMatrixForEditor(configuration.feedForwardInputWeights)
            encoderFeedForwardHiddenBiasText = Self.formatVectorForEditor(configuration.feedForwardHiddenBias)
            encoderFeedForwardOutputWeightsText = Self.formatMatrixForEditor(configuration.feedForwardOutputWeights)
            encoderFeedForwardOutputBiasText = Self.formatVectorForEditor(configuration.feedForwardOutputBias)
            encoderSecondScaleText = Self.formatVectorForEditor(configuration.secondNormalizationScale)
            encoderSecondBiasText = Self.formatVectorForEditor(configuration.secondNormalizationBias)
            encoderNormalizationEpsilonText = Self.formatScalar(configuration.normalizationEpsilon)
        }
        invalidateResults()
    }

    private func currentProjectedStudy() -> ProjectedAttentionStudy? {
        try? makeProjectedStudy()
    }

    private func recompute(_ study: ProjectedAttentionStudy) {
        onEvaluate(study.multiHeadConfiguration == nil ? .projectedStudy(study) : .multiHeadStudy(study))
    }

    private func message(for error: AttentionLessonEvaluationError) -> String {
        switch error {
        case .invalidSelectedQueryRow: "所选查询行超出输入范围。"
        case .missingMultiHeadConfiguration: "请先配置多头 Attention。"
        case let .positionEncoding(error): message(for: error)
        case let .projection(error): message(for: error)
        case let .attention(error): message(for: error)
        case let .multiHead(error): message(for: error)
        case let .encoderBlock(error): message(for: error)
        case let .crossAttention(error): "交叉注意力配置或计算无效：\(error)"
        case .cancelled: "计算已取消。"
        case let .unexpected(message): "Attention 计算失败：\(message)"
        }
    }

    private func message(for error: MultiHeadAttentionError) -> String {
        switch error {
        case .tooFewHeads: "多头注意力至少需要两个头。"
        case .invalidQueryIndex: "请选择当前输入中有效的行。"
        case let .labelCountMismatch(expected, actual): "请输入恰好 \(expected) 个\(attentionLabelName)；当前识别到 \(actual) 个。"
        case let .queryKeyWidthMismatch(head, expected, actual): "第 \(head + 1) 个头的查询/键维数为 \(actual)，应为 \(expected)。"
        case let .valueWidthMismatch(head, expected, actual): "第 \(head + 1) 个头的值向量维数与其他头不一致（应为 \(expected)，实际为 \(actual)）。"
        case .invalidOutputProjection: "输出投影 W_O 必须是非空、形状整齐且有限的矩阵。"
        case let .outputProjectionRowCountMismatch(expected, actual): "输出投影 W_O 有 \(actual) 行；拼接结果需要 \(expected) 行。"
        case .outputProjectionDimensionOverflow: "头数与每头输出宽度的乘积超出可表示范围。"
        case let .headProjectionFailed(head, underlying): "第 \(head + 1) 个头的投影失败：\(message(for: underlying))"
        case let .headAttentionFailed(head, underlying): "第 \(head + 1) 个头的注意力计算失败：\(message(for: underlying))"
        case let .outputProjectionOverflow(_, column): "输出投影第 \(column + 1) 个分量超出数值范围。"
        }
    }

    private func message(for error: TransformerEncoderBlockError) -> String {
        switch error {
        case .emptyInput: "编码器块输入不能为空。"
        case let .inputWidthMismatch(expected, actual): "编码器块输入宽度为 \(actual)，应为 \(expected)。"
        case let .attentionOutputWidthMismatch(expected, actual): "多头 Attention 输出宽度为 \(actual)，残差连接需要与输入宽度 \(expected) 一致。"
        case .invalidConfiguration: "编码器块参数形状、数值或归一化 ε 无效。"
        case .invalidNormalizationEpsilon: "LayerNorm 的 ε 必须是正的有限数值。"
        case let .nonFiniteIntermediate(stage): "编码器块阶段 \(stage.rawValue) 出现非有限数值；请检查参数或减小数值幅度。"
        }
    }

    private func message(for error: AttentionProjectionError) -> String {
        switch error {
        case .emptyTokenSequence: "请输入至少一行输入表示。"
        case let .emptyTokenVector(token): "第 \(token + 1) 行输入表示不能为空。"
        case let .tokenDimensionMismatch(token, expected, actual): "第 \(token + 1) 行输入表示有 \(actual) 个数值，应为 \(expected) 个。"
        case .nonFiniteInput: "输入表示必须全部是有限数值。"
        case let .emptyWeightMatrix(kind): "\(projectionName(kind))投影矩阵不能为空。"
        case let .raggedWeightMatrix(kind, row, expected, actual): "\(projectionName(kind))投影矩阵第 \(row + 1) 行有 \(actual) 个数值，应为 \(expected) 个。"
        case let .weightInputDimensionMismatch(kind, expected, actual): "\(projectionName(kind))投影矩阵有 \(actual) 行；输入表示每行有 \(expected) 个数值。"
        case let .queryKeyDimensionMismatch(query, key): "查询投影宽度为 \(query)，键投影宽度为 \(key)；两者必须相同。"
        case let .nonFiniteWeight(kind): "\(projectionName(kind))投影矩阵必须全部是有限数值。"
        case let .nonFiniteOutput(kind, token, dimension): "\(projectionName(kind))投影在第 \(token + 1) 行、第 \(dimension + 1) 个分量超出数值范围。"
        }
    }

    private func projectionName(_ kind: AttentionProjectionKind) -> String {
        switch kind {
        case .query: "查询"
        case .key: "键"
        case .value: "值"
        }
    }

    private func message(for error: SinusoidalPositionEncodingError) -> String {
        switch error {
        case .emptyTokenSequence: "请输入至少一行输入表示。"
        case let .emptyTokenVector(row): "第 \(row + 1) 行输入表示不能为空。"
        case let .raggedTokenVectors(row, expected, actual): "第 \(row + 1) 行输入表示有 \(actual) 个数值，应为 \(expected) 个。"
        case let .nonFiniteInput(row, dimension): "输入表示第 \(row + 1) 行、第 \(dimension + 1) 个分量必须是有限数值。"
        }
    }

    private func message(for error: ScaledDotProductAttentionError) -> String {
        switch error {
        case .emptyQuery: "请输入至少一个数值作为查询向量。"
        case .emptyTokens: "请至少输入一行键向量和值向量。"
        case let .keyDimensionMismatch(token, expected, actual): "第 \(token + 1) 行键向量有 \(actual) 个数值，应为 \(expected) 个。"
        case let .valueRowCountMismatch(expected, actual): "键向量有 \(expected) 行，值向量有 \(actual) 行；两者行数必须相同。"
        case let .visibleKeyCountMismatch(expected, actual): "可见范围配置有 \(actual) 项，应与 \(expected) 行键向量一致。"
        case .noVisibleKeys: "至少需要一个可见输入位置才能计算注意力。"
        case .invalidStudyConfiguration: "注意力配置无效，请检查输入矩阵、标签和所选行。"
        case .emptyValueVector: "值向量不能为空。"
        case let .valueDimensionMismatch(token, expected, actual): "第 \(token + 1) 行值向量有 \(actual) 个数值；所有值向量的维数必须相同（应为 \(expected)）。"
        case let .labelCountMismatch(expected, actual): "请输入恰好 \(expected) 个\(attentionLabelName)；当前识别到 \(actual) 个。"
        case .nonFiniteInput: "所有输入都必须是有限数值。"
        case .nonFiniteScore: "点积计算溢出，请减小输入数值的绝对值。"
        case .nonFiniteOutput: "加权输出超出数值表示范围。"
        }
    }

    private enum InputError: LocalizedError {
        case emptyVector
        case emptyMatrixRow(Int)
        case emptyLabel
        case invalidNumber(String)
        case invalidParameterFormat
        case invalidQuerySelection
        case invalidHeadCount
        var errorDescription: String? {
            switch self {
            case .emptyVector: "每个向量行至少需要一个数值。"
            case let .emptyMatrixRow(row): "矩阵第 \(row + 1) 行为空，请删除空行或输入数值。"
            case .emptyLabel: "词元标签不能为空。"
            case let .invalidNumber(value): "“\(value)”不是有效的有限数值。"
            case .invalidParameterFormat: "数值格式无效；请用逗号或空格分隔，并检查首尾或连续逗号。"
            case .invalidQuerySelection: "请选择一个有效的查询行。"
            case .invalidHeadCount: "多头数量与编辑列表不一致，请重新应用头数。"
            }
        }
    }
}
