import DataAnalysis
import SwiftUI

/// Edits encoder-stack parameters through a host-owned layer binding.
/// The editor does not evaluate a model or persist a document.
public struct TransformerEncoderStackConfigurationEditor: View {
    @Binding private var layers: [TransformerEncoderLayerConfiguration]
    private let inputWidth: Int
    private let onCreateInitialLayer: (() -> TransformerEncoderLayerConfiguration)?

    @State private var selectedLayerIndex = 0
    @State private var draft: LayerDraft
    @State private var diagnostic: String?

    /// Creates a controlled editor for independently configured encoder layers.
    /// - Parameters:
    ///   - layers: Host-owned valid layer configurations. Valid edits replace only the selected layer.
    ///   - inputWidth: The feature width shared by every layer's residual path.
    ///   - onCreateInitialLayer: Optional host factory used when `layers` is empty.
    public init(
        layers: Binding<[TransformerEncoderLayerConfiguration]>,
        inputWidth: Int,
        onCreateInitialLayer: (() -> TransformerEncoderLayerConfiguration)? = nil
    ) {
        self._layers = layers
        self.inputWidth = inputWidth
        self.onCreateInitialLayer = onCreateInitialLayer
        _draft = State(initialValue: layers.wrappedValue.first.map(LayerDraft.init) ?? .empty)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("编码器栈参数")
                .font(.headline)
            Text("每层的参数彼此独立。编辑内容先作为草稿保留；只有通过尺寸与有限数值校验后，才会写回宿主提供的配置。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            layerControls

            if hasUnappliedDraft {
                Text("本层有未应用的编辑。先应用参数，或重载本层后再切换层或调整层/头结构。")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("data-transformer-stack-editor-unapplied-draft")
            }

            if layers.indices.contains(selectedLayerIndex) {
                layerParameters
            } else {
                emptyStackMessage
            }

            if let diagnostic {
                Text(diagnostic)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("data-transformer-stack-editor-diagnostic")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: selectedLayerIndex) { _, newIndex in
            guard layers.indices.contains(newIndex) else { return }
            draft = LayerDraft(layers[newIndex])
            diagnostic = nil
        }
        .onChange(of: layers) { _, updatedLayers in
            guard !updatedLayers.isEmpty else {
                selectedLayerIndex = 0
                draft = .empty
                diagnostic = nil
                return
            }
            selectedLayerIndex = min(selectedLayerIndex, updatedLayers.count - 1)
            draft = LayerDraft(updatedLayers[selectedLayerIndex])
            diagnostic = nil
        }
    }

    private var layerControls: some View {
        HStack(alignment: .center, spacing: 8) {
            if layers.isEmpty {
                Text("尚未配置编码器层")
                    .font(.subheadline)
                if onCreateInitialLayer != nil {
                    Button("创建第一层", action: createInitialLayer)
                        .accessibilityIdentifier("data-transformer-stack-create-first-layer")
                }
            } else {
                Picker("正在编辑的层", selection: Binding(
                    get: { selectedLayerIndex },
                    set: selectLayer
                )) {
                    ForEach(layers.indices, id: \.self) { index in
                        Text("第 \(index + 1) 层").tag(index)
                    }
                }
                .accessibilityIdentifier("data-transformer-stack-layer-picker")

                Button("复制本层", action: duplicateSelectedLayer)
                    .disabled(hasUnappliedDraft)
                    .accessibilityIdentifier("data-transformer-stack-duplicate-layer")
                Button(layers.count == 1 ? "清空栈配置" : "删除本层", role: .destructive, action: removeSelectedLayer)
                    .disabled(hasUnappliedDraft)
                    .accessibilityIdentifier("data-transformer-stack-remove-layer")
            }
        }
    }

    private var layerParameters: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(draft.heads.indices, id: \.self) { headIndex in
                GroupBox("第 \(headIndex + 1) 个注意力头") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Button("复制为新头") {
                                appendHead(copying: headIndex)
                            }
                            .disabled(hasUnappliedDraft)
                            .accessibilityIdentifier("data-transformer-stack-add-head-\(headIndex)")

                            Button("删除此头", role: .destructive) {
                                removeHead(at: headIndex)
                            }
                            .disabled(draft.heads.count <= 2 || hasUnappliedDraft)
                            .accessibilityIdentifier("data-transformer-stack-remove-head-\(headIndex)")
                        }

                        MatrixParameterTextEditor(
                            title: "查询投影 W_Q",
                            explanation: "每行对应一个输入特征；矩阵与 X 相乘后得到查询向量 Q。",
                            accessibilityIdentifier: "data-transformer-stack-head-\(headIndex)-query",
                            text: $draft.heads[headIndex].query
                        )
                        MatrixParameterTextEditor(
                            title: "键投影 W_K",
                            explanation: "矩阵与 X 相乘后得到键向量 K；每个头的 Q、K 输出宽度需一致。",
                            accessibilityIdentifier: "data-transformer-stack-head-\(headIndex)-key",
                            text: $draft.heads[headIndex].key
                        )
                        MatrixParameterTextEditor(
                            title: "值投影 W_V",
                            explanation: "矩阵与 X 相乘后得到值向量 V；所有头的值宽度需一致。",
                            accessibilityIdentifier: "data-transformer-stack-head-\(headIndex)-value",
                            text: $draft.heads[headIndex].value
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            MatrixParameterTextEditor(
                title: "多头输出投影 W_O",
                explanation: "按头顺序拼接各头输出，再映射回输入宽度，以便与残差相加。",
                accessibilityIdentifier: "data-transformer-stack-output-projection",
                text: $draft.attentionOutputWeights
            )

            GroupBox("编码器块：归一化与前馈网络") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("前馈激活函数", selection: $draft.feedForwardActivation) {
                        Text("ReLU").tag(TransformerFeedForwardActivation.relu)
                        Text("GELU（高斯误差线性单元）").tag(TransformerFeedForwardActivation.gelu)
                    }
                    .accessibilityIdentifier("data-transformer-stack-feed-forward-activation")
                    Text("ReLU 将负值置为 0；GELU 根据标准正态分布的累积概率平滑缩放输入。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    MatrixParameterTextEditor(
                        title: "第一层归一化 γ",
                        explanation: "按输入特征逐项缩放归一化值。",
                        accessibilityIdentifier: "data-transformer-stack-first-norm-scale",
                        text: $draft.firstNormalizationScale
                    )
                    MatrixParameterTextEditor(
                        title: "第一层归一化 β",
                        explanation: "按输入特征逐项平移归一化值。",
                        accessibilityIdentifier: "data-transformer-stack-first-norm-bias",
                        text: $draft.firstNormalizationBias
                    )
                    MatrixParameterTextEditor(
                        title: "前馈输入矩阵 W₁",
                        explanation: "每行对应输入特征，列数决定前馈隐藏宽度。",
                        accessibilityIdentifier: "data-transformer-stack-feed-forward-input",
                        text: $draft.feedForwardInputWeights
                    )
                    MatrixParameterTextEditor(
                        title: "前馈隐藏偏置 b₁",
                        explanation: "每个隐藏单元对应一个偏置；随后应用上方选定的激活函数。",
                        accessibilityIdentifier: "data-transformer-stack-feed-forward-hidden-bias",
                        text: $draft.feedForwardHiddenBias
                    )
                    MatrixParameterTextEditor(
                        title: "前馈输出矩阵 W₂",
                        explanation: "将隐藏表示映射回输入宽度，以满足第二条残差连接。",
                        accessibilityIdentifier: "data-transformer-stack-feed-forward-output",
                        text: $draft.feedForwardOutputWeights
                    )
                    MatrixParameterTextEditor(
                        title: "前馈输出偏置 b₂",
                        explanation: "输出向量每个特征对应一个偏置。",
                        accessibilityIdentifier: "data-transformer-stack-feed-forward-output-bias",
                        text: $draft.feedForwardOutputBias
                    )
                    MatrixParameterTextEditor(
                        title: "第二层归一化 γ",
                        explanation: "按输入特征逐项缩放第二次残差后的归一化值。",
                        accessibilityIdentifier: "data-transformer-stack-second-norm-scale",
                        text: $draft.secondNormalizationScale
                    )
                    MatrixParameterTextEditor(
                        title: "第二层归一化 β",
                        explanation: "按输入特征逐项平移第二次归一化值。",
                        accessibilityIdentifier: "data-transformer-stack-second-norm-bias",
                        text: $draft.secondNormalizationBias
                    )
                    MatrixParameterTextEditor(
                        title: "归一化稳定项 ε",
                        explanation: "输入一个正有限数；它加入方差后再开平方。",
                        accessibilityIdentifier: "data-transformer-stack-normalization-epsilon",
                        text: $draft.normalizationEpsilon
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Button("应用本层参数", action: applyDraft)
                    .accessibilityIdentifier("data-transformer-stack-apply-layer")
                Button("重载本层", action: reloadSelectedLayer)
                    .disabled(!hasUnappliedDraft)
                    .accessibilityIdentifier("data-transformer-stack-reload-layer")
            }
        }
    }

    private var emptyStackMessage: some View {
        Text("编码器栈至少需要一层。由宿主提供初始层配置后，可在此编辑或复制层。")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func applyDraft() {
        let heads = draft.heads.compactMap(parseHead)
        guard heads.count == draft.heads.count,
              let attentionOutputWeights = parseMatrix(draft.attentionOutputWeights),
              let firstNormalizationScale = parseVector(draft.firstNormalizationScale),
              let firstNormalizationBias = parseVector(draft.firstNormalizationBias),
              let feedForwardInputWeights = parseMatrix(draft.feedForwardInputWeights),
              let feedForwardHiddenBias = parseVector(draft.feedForwardHiddenBias),
              let feedForwardOutputWeights = parseMatrix(draft.feedForwardOutputWeights),
              let feedForwardOutputBias = parseVector(draft.feedForwardOutputBias),
              let secondNormalizationScale = parseVector(draft.secondNormalizationScale),
              let secondNormalizationBias = parseVector(draft.secondNormalizationBias),
              let normalizationEpsilon = parseScalar(draft.normalizationEpsilon) else {
            diagnostic = "参数格式无效。矩阵每行用换行分隔，数值用逗号或空格分隔；所有数值必须有限。"
            return
        }

        let block = TransformerEncoderBlockConfiguration(
            firstNormalizationScale: firstNormalizationScale,
            firstNormalizationBias: firstNormalizationBias,
            feedForwardInputWeights: feedForwardInputWeights,
            feedForwardHiddenBias: feedForwardHiddenBias,
            feedForwardOutputWeights: feedForwardOutputWeights,
            feedForwardOutputBias: feedForwardOutputBias,
            secondNormalizationScale: secondNormalizationScale,
            secondNormalizationBias: secondNormalizationBias,
            normalizationEpsilon: normalizationEpsilon,
            feedForwardActivation: draft.feedForwardActivation
        )
        let candidate = TransformerEncoderLayerConfiguration(
            heads: heads,
            attentionOutputWeights: attentionOutputWeights,
            block: block
        )
        guard candidate.isValid(inputWidth: inputWidth) else {
            diagnostic = "参数尺寸与输入宽度不匹配，或不满足残差连接条件；宿主配置未改变。"
            return
        }

        replaceSelectedLayer(with: candidate)
        diagnostic = nil
    }

    private var hasUnappliedDraft: Bool {
        guard let selectedLayer else { return !draft.isEmpty }
        return draft != LayerDraft(selectedLayer)
    }

    private func selectLayer(_ newIndex: Int) {
        guard layers.indices.contains(newIndex), newIndex != selectedLayerIndex else { return }
        guard !hasUnappliedDraft else {
            diagnostic = "本层有未应用的编辑；请先应用参数，或重载本层后切换。"
            return
        }
        selectedLayerIndex = newIndex
    }

    private func reloadSelectedLayer() {
        guard let selectedLayer else { return }
        draft = LayerDraft(selectedLayer)
        diagnostic = "已丢弃未应用的编辑并重载本层配置。"
    }

    private func appendHead(copying index: Int) {
        guard let current = selectedLayer,
              current.isValid(inputWidth: inputWidth),
              current.heads.indices.contains(index),
              let valueWidth = current.heads[index].value.first?.count else {
            diagnostic = "请先应用有效的本层参数，再增加注意力头。"
            return
        }
        var heads = current.heads
        heads.append(current.heads[index])
        var outputWeights = current.attentionOutputWeights
        outputWeights.append(contentsOf: Array(repeating: Array(repeating: 0, count: inputWidth), count: valueWidth))
        let candidate = TransformerEncoderLayerConfiguration(
            heads: heads,
            attentionOutputWeights: outputWeights,
            block: current.block
        )
        replaceSelectedLayer(with: candidate)
        diagnostic = "新头复制了所选头的 Q/K/V；其 W_O 行初始化为 0，因此原有输出保持不变，后续可编辑。"
    }

    private func removeHead(at index: Int) {
        guard let current = selectedLayer,
              current.isValid(inputWidth: inputWidth),
              current.heads.count > 2,
              current.heads.indices.contains(index),
              let valueWidth = current.heads.first?.value.first?.count else { return }
        var heads = current.heads
        heads.remove(at: index)
        var outputWeights = current.attentionOutputWeights
        let rowStart = index * valueWidth
        outputWeights.removeSubrange(rowStart ..< rowStart + valueWidth)
        let candidate = TransformerEncoderLayerConfiguration(
            heads: heads,
            attentionOutputWeights: outputWeights,
            block: current.block
        )
        replaceSelectedLayer(with: candidate)
        diagnostic = "已删除该头及其对应的 W_O 行；请应用本层参数以提交草稿。"
    }

    private func duplicateSelectedLayer() {
        guard let current = selectedLayer else { return }
        layers.append(current)
        selectedLayerIndex = layers.count - 1
        draft = LayerDraft(current)
        diagnostic = "已复制本层参数。新层是独立配置，可继续修改。"
    }

    private func removeSelectedLayer() {
        guard layers.indices.contains(selectedLayerIndex), !hasUnappliedDraft else { return }
        guard layers.count > 1 else {
            layers = []
            selectedLayerIndex = 0
            draft = .empty
            diagnostic = "已清空编码器栈定义。"
            return
        }
        layers.remove(at: selectedLayerIndex)
        selectedLayerIndex = min(selectedLayerIndex, layers.count - 1)
        draft = LayerDraft(layers[selectedLayerIndex])
        diagnostic = nil
    }

    private func createInitialLayer() {
        guard let onCreateInitialLayer else { return }
        let candidate = onCreateInitialLayer()
        guard candidate.isValid(inputWidth: inputWidth) else {
            diagnostic = "宿主提供的初始层参数与当前输入宽度不匹配。"
            return
        }
        layers = [candidate]
        selectedLayerIndex = 0
        draft = LayerDraft(candidate)
        diagnostic = nil
    }

    private func replaceSelectedLayer(with configuration: TransformerEncoderLayerConfiguration) {
        guard layers.indices.contains(selectedLayerIndex) else { return }
        var updatedLayers = layers
        updatedLayers[selectedLayerIndex] = configuration
        layers = updatedLayers
        draft = LayerDraft(configuration)
    }

    private var selectedLayer: TransformerEncoderLayerConfiguration? {
        guard layers.indices.contains(selectedLayerIndex) else { return nil }
        return layers[selectedLayerIndex]
    }

    private func parseHead(_ draft: HeadDraft) -> AttentionHeadWeights? {
        guard let query = parseMatrix(draft.query),
              let key = parseMatrix(draft.key),
              let value = parseMatrix(draft.value) else { return nil }
        return AttentionHeadWeights(query: query, key: key, value: value)
    }

    private func parseMatrix(_ text: String) -> [[Double]]? {
        MatrixParameterTextParser.matrix(text)
    }

    private func parseVector(_ text: String) -> [Double]? {
        MatrixParameterTextParser.vector(text)
    }

    private func parseScalar(_ text: String) -> Double? {
        MatrixParameterTextParser.scalar(text)
    }

    private struct HeadDraft: Equatable {
        var query: String
        var key: String
        var value: String

        init(_ head: AttentionHeadWeights) {
            query = Self.format(head.query)
            key = Self.format(head.key)
            value = Self.format(head.value)
        }

        private static func format(_ matrix: [[Double]]) -> String {
            matrix.map { row in row.map { String($0) }.joined(separator: ", ") }.joined(separator: "\n")
        }
    }

    private struct LayerDraft: Equatable {
        var heads: [HeadDraft]
        var attentionOutputWeights: String
        var firstNormalizationScale: String
        var firstNormalizationBias: String
        var feedForwardInputWeights: String
        var feedForwardHiddenBias: String
        var feedForwardOutputWeights: String
        var feedForwardOutputBias: String
        var secondNormalizationScale: String
        var secondNormalizationBias: String
        var normalizationEpsilon: String
        var feedForwardActivation: TransformerFeedForwardActivation

        static let empty = LayerDraft(
            heads: [], attentionOutputWeights: "", firstNormalizationScale: "", firstNormalizationBias: "",
            feedForwardInputWeights: "", feedForwardHiddenBias: "", feedForwardOutputWeights: "",
            feedForwardOutputBias: "", secondNormalizationScale: "", secondNormalizationBias: "",
            normalizationEpsilon: "",
            feedForwardActivation: .relu
        )

        var isEmpty: Bool {
            heads.isEmpty
                && attentionOutputWeights.isEmpty
                && firstNormalizationScale.isEmpty
                && firstNormalizationBias.isEmpty
                && feedForwardInputWeights.isEmpty
                && feedForwardHiddenBias.isEmpty
                && feedForwardOutputWeights.isEmpty
                && feedForwardOutputBias.isEmpty
                && secondNormalizationScale.isEmpty
                && secondNormalizationBias.isEmpty
                && normalizationEpsilon.isEmpty
        }

        init(_ configuration: TransformerEncoderLayerConfiguration) {
            heads = configuration.heads.map(HeadDraft.init)
            attentionOutputWeights = Self.format(configuration.attentionOutputWeights)
            firstNormalizationScale = Self.format(configuration.block.firstNormalizationScale)
            firstNormalizationBias = Self.format(configuration.block.firstNormalizationBias)
            feedForwardInputWeights = Self.format(configuration.block.feedForwardInputWeights)
            feedForwardHiddenBias = Self.format(configuration.block.feedForwardHiddenBias)
            feedForwardOutputWeights = Self.format(configuration.block.feedForwardOutputWeights)
            feedForwardOutputBias = Self.format(configuration.block.feedForwardOutputBias)
            secondNormalizationScale = Self.format(configuration.block.secondNormalizationScale)
            secondNormalizationBias = Self.format(configuration.block.secondNormalizationBias)
            normalizationEpsilon = String(configuration.block.normalizationEpsilon)
            feedForwardActivation = configuration.block.feedForwardActivation
        }

        private init(
            heads: [HeadDraft], attentionOutputWeights: String,
            firstNormalizationScale: String, firstNormalizationBias: String,
            feedForwardInputWeights: String, feedForwardHiddenBias: String,
            feedForwardOutputWeights: String, feedForwardOutputBias: String,
            secondNormalizationScale: String, secondNormalizationBias: String,
            normalizationEpsilon: String,
            feedForwardActivation: TransformerFeedForwardActivation
        ) {
            self.heads = heads
            self.attentionOutputWeights = attentionOutputWeights
            self.firstNormalizationScale = firstNormalizationScale
            self.firstNormalizationBias = firstNormalizationBias
            self.feedForwardInputWeights = feedForwardInputWeights
            self.feedForwardHiddenBias = feedForwardHiddenBias
            self.feedForwardOutputWeights = feedForwardOutputWeights
            self.feedForwardOutputBias = feedForwardOutputBias
            self.secondNormalizationScale = secondNormalizationScale
            self.secondNormalizationBias = secondNormalizationBias
            self.normalizationEpsilon = normalizationEpsilon
            self.feedForwardActivation = feedForwardActivation
        }

        private static func format(_ matrix: [[Double]]) -> String {
            matrix.map { row in row.map { String($0) }.joined(separator: ", ") }.joined(separator: "\n")
        }

        private static func format(_ vector: [Double]) -> String {
            vector.map { String($0) }.joined(separator: ", ")
        }
    }
}
