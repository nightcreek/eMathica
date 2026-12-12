import DataAnalysis
import Foundation
import SwiftUI

/// Controlled editor and result view for the simplified encoder-decoder forward lesson.
/// The host owns the saved study, asynchronous evaluation, and document lifecycle.
public struct TransformerEncoderDecoderPanel: View {
    private let study: TransformerEncoderDecoderStudy?
    private let result: TransformerEncoderDecoderResult?
    private let isEvaluating: Bool
    private let diagnostic: String?
    private let onSave: (TransformerEncoderDecoderStudy) -> String?
    private let onEvaluate: () -> Void
    private let onCancel: () -> Void

    @State private var encoderVectorsText = ""
    @State private var encoderLayers: [TransformerEncoderLayerConfiguration] = []
    @State private var decoderVectorsText = ""
    @State private var encoderUsesPositionEncoding = false
    @State private var encoderUsesCausalVisibility = false
    @State private var decoderUsesPositionEncoding = false
    @State private var selectedDecoderRow = 0
    @State private var layerDrafts: [DecoderLayerDraft] = []
    @State private var outputProjectionEnabled = false
    @State private var outputProjectionSectionExpanded = true
    @State private var outputProjectionDraft = TransformerOutputProjectionDraft()
    @State private var localDiagnostic: String?

    public init(
        study: TransformerEncoderDecoderStudy?,
        result: TransformerEncoderDecoderResult?,
        isEvaluating: Bool,
        diagnostic: String?,
        onSave: @escaping (TransformerEncoderDecoderStudy) -> String?,
        onEvaluate: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.study = study
        self.result = result
        self.isEvaluating = isEvaluating
        self.diagnostic = diagnostic
        self.onSave = onSave
        self.onEvaluate = onEvaluate
        self.onCancel = onCancel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("编码器到解码器：逐步查看信息如何传递")
                .font(.headline)
                .accessibilityIdentifier("data-encoder-decoder-heading")
            Text("编码器把源序列变成上下文表示；解码器只读取已给出的目标前缀，并从编码器输出中读取信息。这里使用可编辑数值向量，不做文字分词、模型训练或文本生成。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if study == nil {
                Button("载入编码器—解码器数值示例", action: loadExample)
                    .accessibilityIdentifier("data-encoder-decoder-load-example")
            } else {
                MatrixParameterTextEditor(
                    title: "编码器源序列 X",
                    explanation: "每行是一个源位置的数值表示。修改后标签与表格来源标记会重新按手工数值输入处理。",
                    accessibilityIdentifier: "data-encoder-decoder-encoder-input",
                    text: $encoderVectorsText
                )
                Toggle("编码器输入加入正弦位置编码", isOn: $encoderUsesPositionEncoding)
                    .accessibilityIdentifier("data-encoder-decoder-encoder-position-toggle")
                Toggle("编码器各层使用因果可见范围", isOn: $encoderUsesCausalVisibility)
                    .accessibilityIdentifier("data-encoder-decoder-encoder-causal-toggle")
                if let width = MatrixParameterTextParser.matrix(encoderVectorsText)?.first?.count {
                    DisclosureGroup("编码器层参数（\(encoderLayers.count) 层）") {
                        TransformerEncoderStackConfigurationEditor(layers: $encoderLayers, inputWidth: width)
                    }
                }

                MatrixParameterTextEditor(
                    title: "解码器已知前缀",
                    explanation: "每行是一个目标前缀位置的手工数值表示；因果注意力保证该位置不读取后续行。",
                    accessibilityIdentifier: "data-encoder-decoder-decoder-input",
                    text: $decoderVectorsText
                )
                Toggle("解码器输入加入正弦位置编码", isOn: $decoderUsesPositionEncoding)
                    .accessibilityIdentifier("data-encoder-decoder-decoder-position-toggle")
                if let rows = MatrixParameterTextParser.matrix(decoderVectorsText), !rows.isEmpty {
                    Stepper(
                        "查看目标前缀位置 \(selectedDecoderRow + 1)",
                        value: $selectedDecoderRow,
                        in: 0 ... max(0, rows.count - 1)
                    )
                    .accessibilityIdentifier("data-encoder-decoder-selected-row")
                }

                decoderLayerEditors
                outputProjectionEditor

                HStack {
                    Button("保存配置") { _ = save() }
                        .accessibilityIdentifier("data-encoder-decoder-save")
                    Button(isEvaluating ? "正在计算…" : "保存并计算解码器") {
                        guard save() else { return }
                        onEvaluate()
                    }
                    .disabled(isEvaluating)
                    .accessibilityIdentifier("data-encoder-decoder-evaluate")
                    if isEvaluating {
                        Button("取消计算", action: onCancel)
                            .accessibilityIdentifier("data-encoder-decoder-cancel")
                    }
                }
                if !draftMatchesSavedStudy {
                    Text("参数草稿已更改；当前计算结果已隐藏。请保存并重新计算后查看对应结果。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("data-encoder-decoder-draft-notice")
                }
                if let message = localDiagnostic ?? diagnostic {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("data-encoder-decoder-diagnostic")
                }
                if draftMatchesSavedStudy, let result { resultView(result) }
            }
        }
        .padding(.vertical, 8)
        .onAppear { synchronize(study) }
        .onChange(of: study) { _, next in synchronize(next) }
    }

    private var outputProjectionEditor: some View {
        DisclosureGroup(isExpanded: $outputProjectionSectionExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("计算候选输出映射", isOn: $outputProjectionEnabled)
                    .accessibilityIdentifier("data-encoder-decoder-output-projection-enabled")
                if outputProjectionEnabled {
                    Text("将所选位置的最终隐藏表示线性映射为候选 logits，再用 softmax 归一化。参数由你手工设定，不是训练结果；候选标签只是抽象名称，不代表词语或 token。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    TextField("候选标签，以逗号分隔", text: $outputProjectionDraft.candidateLabelsText)
                        .accessibilityIdentifier("data-encoder-decoder-output-candidate-labels")
                    MatrixParameterTextEditor(
                        title: "输出映射矩阵 W_out",
                        explanation: "形状为模型宽度 × 候选数；每列对应一个候选。",
                        accessibilityIdentifier: "data-encoder-decoder-output-weights",
                        text: $outputProjectionDraft.weightsText
                    )
                    MatrixParameterTextEditor(
                        title: "输出偏置 b_out",
                        explanation: "每个候选对应一个偏置。",
                        accessibilityIdentifier: "data-encoder-decoder-output-bias",
                        text: $outputProjectionDraft.biasText
                    )
                    Button("填入可手算的两候选示例") {
                        guard let width = MatrixParameterTextParser.matrix(encoderVectorsText)?.first?.count,
                              let example = TransformerOutputProjectionDraft.example(inputWidth: width) else {
                            localDiagnostic = "请先输入至少一个模型特征，再载入示例输出映射。"
                            return
                        }
                        outputProjectionDraft = example
                        localDiagnostic = nil
                    }
                    .accessibilityIdentifier("data-encoder-decoder-output-projection-example")
                }
            }
        } label: {
            Text("输出映射与候选分布")
                .font(.headline)
        }
        .accessibilityIdentifier("data-encoder-decoder-output-projection-editor")
    }

    private var decoderLayerEditors: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("解码器层参数").font(.headline)
                Button("复制一层") { duplicateLayer() }
                    .accessibilityIdentifier("data-encoder-decoder-add-layer")
                Button("删除当前层", role: .destructive) { removeLayer() }
                    .disabled(layerDrafts.count <= 1)
                    .accessibilityIdentifier("data-encoder-decoder-remove-layer")
            }
            ForEach(layerDrafts.indices, id: \.self) { index in
                GroupBox("第 \(index + 1) 层") {
                    layerEditor(at: index)
                }
            }
        }
    }

    @ViewBuilder
    private func layerEditor(at layerIndex: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("前馈激活函数", selection: $layerDrafts[layerIndex].activation) {
                Text("ReLU").tag(TransformerFeedForwardActivation.relu)
                Text("GELU（高斯误差线性单元）").tag(TransformerFeedForwardActivation.gelu)
            }
            .accessibilityIdentifier("data-encoder-decoder-layer-\(layerIndex)-activation")

            GroupBox("因果多头自注意力：只看当前位置及之前") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(layerDrafts[layerIndex].selfHeads.indices, id: \.self) { headIndex in
                        headEditor(layerIndex: layerIndex, headIndex: headIndex, isCross: false)
                    }
                    HStack {
                        Button("增加自注意力头") { addHead(layerIndex: layerIndex, isCross: false) }
                        Button("删除末尾自注意力头", role: .destructive) {
                            removeHead(layerIndex: layerIndex, isCross: false)
                        }
                        .disabled(layerDrafts[layerIndex].selfHeads.count <= 2)
                    }
                    MatrixParameterTextEditor(
                        title: "自注意力输出投影 W_O",
                        explanation: "按头顺序拼接后映射回模型宽度。",
                        accessibilityIdentifier: "data-encoder-decoder-layer-\(layerIndex)-self-output",
                        text: $layerDrafts[layerIndex].selfOutput
                    )
                    vectorEditors(layerIndex: layerIndex, titles: ["自注意力残差后归一化 γ", "自注意力残差后归一化 β"], keys: [0, 1])
                }
            }

            GroupBox("交叉注意力：查询解码状态，键和值来自编码器输出") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(layerDrafts[layerIndex].crossHeads.indices, id: \.self) { headIndex in
                        headEditor(layerIndex: layerIndex, headIndex: headIndex, isCross: true)
                    }
                    HStack {
                        Button("增加交叉注意力头") { addHead(layerIndex: layerIndex, isCross: true) }
                        Button("删除末尾交叉注意力头", role: .destructive) {
                            removeHead(layerIndex: layerIndex, isCross: true)
                        }
                        .disabled(layerDrafts[layerIndex].crossHeads.count <= 2)
                    }
                    MatrixParameterTextEditor(
                        title: "交叉注意力输出投影 W_O",
                        explanation: "拼接各头从编码器上下文读取的结果，再映射回模型宽度。",
                        accessibilityIdentifier: "data-encoder-decoder-layer-\(layerIndex)-cross-output",
                        text: $layerDrafts[layerIndex].crossOutput
                    )
                    vectorEditors(layerIndex: layerIndex, titles: ["交叉注意力残差后归一化 γ", "交叉注意力残差后归一化 β"], keys: [2, 3])
                }
            }

            GroupBox("逐位置前馈网络与最后一次归一化") {
                VStack(alignment: .leading, spacing: 8) {
                    MatrixParameterTextEditor(title: "前馈输入矩阵 W₁", explanation: "列数决定隐藏宽度。", accessibilityIdentifier: "data-encoder-decoder-layer-\(layerIndex)-ffn-input", text: $layerDrafts[layerIndex].feedForwardInput)
                    MatrixParameterTextEditor(title: "前馈隐藏偏置 b₁", explanation: "每个隐藏单元对应一个偏置。", accessibilityIdentifier: "data-encoder-decoder-layer-\(layerIndex)-ffn-hidden-bias", text: $layerDrafts[layerIndex].feedForwardHiddenBias)
                    MatrixParameterTextEditor(title: "前馈输出矩阵 W₂", explanation: "映射回模型宽度以满足残差连接。", accessibilityIdentifier: "data-encoder-decoder-layer-\(layerIndex)-ffn-output", text: $layerDrafts[layerIndex].feedForwardOutput)
                    MatrixParameterTextEditor(title: "前馈输出偏置 b₂", explanation: "输出向量每个特征对应一个偏置。", accessibilityIdentifier: "data-encoder-decoder-layer-\(layerIndex)-ffn-output-bias", text: $layerDrafts[layerIndex].feedForwardOutputBias)
                    vectorEditors(layerIndex: layerIndex, titles: ["前馈残差后归一化 γ", "前馈残差后归一化 β"], keys: [4, 5])
                    MatrixParameterTextEditor(title: "归一化稳定项 ε", explanation: "一个正的有限数，加入方差后再开平方。", accessibilityIdentifier: "data-encoder-decoder-layer-\(layerIndex)-epsilon", text: $layerDrafts[layerIndex].epsilon)
                }
            }
        }
    }

    private func headEditor(layerIndex: Int, headIndex: Int, isCross: Bool) -> some View {
        let title = isCross ? "交叉注意力头" : "因果自注意力头"
        let prefix = "data-encoder-decoder-layer-\(layerIndex)-\(isCross ? "cross" : "self")-head-\(headIndex)"
        return GroupBox("\(title) \(headIndex + 1)") {
            VStack(alignment: .leading, spacing: 6) {
                MatrixParameterTextEditor(title: "查询投影 WQ", explanation: "输入特征 × 查询宽度。", accessibilityIdentifier: "\(prefix)-query", text: headBinding(layerIndex: layerIndex, headIndex: headIndex, isCross: isCross, field: 0))
                MatrixParameterTextEditor(title: "键投影 WK", explanation: "查询与键投影的输出宽度必须相同。", accessibilityIdentifier: "\(prefix)-key", text: headBinding(layerIndex: layerIndex, headIndex: headIndex, isCross: isCross, field: 1))
                MatrixParameterTextEditor(title: "值投影 WV", explanation: "每个头的值向量宽度相同。", accessibilityIdentifier: "\(prefix)-value", text: headBinding(layerIndex: layerIndex, headIndex: headIndex, isCross: isCross, field: 2))
            }
        }
    }

    private func vectorEditors(layerIndex: Int, titles: [String], keys: [Int]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(keys.indices, id: \.self) { index in
                MatrixParameterTextEditor(
                    title: titles[index], explanation: "按模型特征顺序输入数值。",
                    accessibilityIdentifier: "data-encoder-decoder-layer-\(layerIndex)-norm-\(keys[index])",
                    text: vectorBinding(layerIndex: layerIndex, key: keys[index])
                )
            }
        }
    }

    private func headBinding(layerIndex: Int, headIndex: Int, isCross: Bool, field: Int) -> Binding<String> {
        Binding(
            get: {
                let heads = isCross ? layerDrafts[layerIndex].crossHeads : layerDrafts[layerIndex].selfHeads
                guard heads.indices.contains(headIndex) else { return "" }
                switch field { case 0: return heads[headIndex].query; case 1: return heads[headIndex].key; default: return heads[headIndex].value }
            },
            set: { value in
                guard layerDrafts.indices.contains(layerIndex) else { return }
                if isCross {
                    guard layerDrafts[layerIndex].crossHeads.indices.contains(headIndex) else { return }
                    switch field {
                    case 0: layerDrafts[layerIndex].crossHeads[headIndex].query = value
                    case 1: layerDrafts[layerIndex].crossHeads[headIndex].key = value
                    default: layerDrafts[layerIndex].crossHeads[headIndex].value = value
                    }
                } else {
                    guard layerDrafts[layerIndex].selfHeads.indices.contains(headIndex) else { return }
                    switch field {
                    case 0: layerDrafts[layerIndex].selfHeads[headIndex].query = value
                    case 1: layerDrafts[layerIndex].selfHeads[headIndex].key = value
                    default: layerDrafts[layerIndex].selfHeads[headIndex].value = value
                    }
                }
            }
        )
    }

    private func vectorBinding(layerIndex: Int, key: Int) -> Binding<String> {
        Binding(
            get: { layerDrafts.indices.contains(layerIndex) ? layerDrafts[layerIndex].normalizationVectors[key] : "" },
            set: { value in
                guard layerDrafts.indices.contains(layerIndex) else { return }
                layerDrafts[layerIndex].normalizationVectors[key] = value
            }
        )
    }

    private func loadExample() {
        do {
            let example = try TransformerEncoderDecoderStudy.makeTeachingExample()
            guard let error = onSave(example) else {
                synchronize(example)
                localDiagnostic = nil
                return
            }
            localDiagnostic = error
        } catch {
            localDiagnostic = "示例配置无效：\(error.localizedDescription)"
        }
    }

    @discardableResult
    private func save() -> Bool {
        guard let draft = makeDraft() else {
            localDiagnostic = "矩阵内容或维度无效。请检查每行数字、候选标签、输出矩阵与偏置宽度及残差宽度。"
            return false
        }
        guard let error = onSave(draft) else {
            localDiagnostic = nil
            synchronize(draft)
            return true
        }
        localDiagnostic = error
        return false
    }

    private func makeDraft() -> TransformerEncoderDecoderStudy? {
        let configurations = layerDrafts.compactMap(\.configuration)
        guard let study,
              let encoderVectors = MatrixParameterTextParser.matrix(encoderVectorsText),
              let decoderVectors = MatrixParameterTextParser.matrix(decoderVectorsText),
              !encoderLayers.isEmpty, !layerDrafts.isEmpty,
              configurations.count == layerDrafts.count else { return nil }
        let encoderWasEdited = encoderVectors != study.encoderStudy.tokenVectors
        let outputProjection: TransformerOutputProjectionConfiguration?
        if outputProjectionEnabled {
            guard let inputWidth = encoderVectors.first?.count,
                  let configuration = outputProjectionDraft.configuration(inputWidth: inputWidth) else { return nil }
            outputProjection = configuration
        } else {
            outputProjection = nil
        }
        guard let encoderStudy = try? ProjectedAttentionStudy(
            tokenVectors: encoderVectors,
            queryWeights: study.encoderStudy.queryWeights,
            keyWeights: study.encoderStudy.keyWeights,
            valueWeights: study.encoderStudy.valueWeights,
            tokenLabels: encoderWasEdited ? encoderVectors.indices.map { "源位置 \($0 + 1)" } : study.encoderStudy.tokenLabels,
            selectedQueryRow: min(study.encoderStudy.selectedQueryRow, encoderVectors.count - 1),
            usesSinusoidalPositionEncoding: encoderUsesPositionEncoding,
            usesCausalVisibility: encoderUsesCausalVisibility,
            inputSource: encoderWasEdited ? nil : study.encoderStudy.inputSource,
            multiHeadConfiguration: study.encoderStudy.multiHeadConfiguration,
            encoderBlockConfiguration: study.encoderStudy.encoderBlockConfiguration,
            encoderStackConfiguration: encoderLayers
        ) else { return nil }
        return try? TransformerEncoderDecoderStudy(
            encoderStudy: encoderStudy,
            decoderInputVectors: decoderVectors,
            decoderLabels: decoderVectors.indices.map { "目标前缀位置 \($0 + 1)" },
            usesDecoderSinusoidalPositionEncoding: decoderUsesPositionEncoding,
            selectedDecoderRow: selectedDecoderRow,
            decoderLayers: configurations,
            outputProjection: outputProjection
        )
    }

    private var draftMatchesSavedStudy: Bool {
        guard let study else { return false }
        return makeDraft() == study
    }

    private func synchronize(_ study: TransformerEncoderDecoderStudy?) {
        guard let study else { return }
        encoderVectorsText = format(study.encoderStudy.tokenVectors)
        encoderLayers = study.encoderStudy.encoderStackConfiguration ?? []
        encoderUsesPositionEncoding = study.encoderStudy.usesSinusoidalPositionEncoding
        encoderUsesCausalVisibility = study.encoderStudy.usesCausalVisibility
        decoderVectorsText = format(study.decoderInputVectors)
        decoderUsesPositionEncoding = study.usesDecoderSinusoidalPositionEncoding
        selectedDecoderRow = study.selectedDecoderRow
        layerDrafts = study.decoderLayers.map(DecoderLayerDraft.init)
        outputProjectionEnabled = study.outputProjection != nil
        outputProjectionSectionExpanded = true
        outputProjectionDraft = study.outputProjection.map(TransformerOutputProjectionDraft.init) ?? TransformerOutputProjectionDraft()
        localDiagnostic = nil
    }

    private func duplicateLayer() {
        guard let last = layerDrafts.last else { return }
        layerDrafts.append(last.copying())
    }

    private func removeLayer() {
        guard layerDrafts.count > 1 else { return }
        layerDrafts.removeLast()
    }

    private func addHead(layerIndex: Int, isCross: Bool) {
        guard layerDrafts.indices.contains(layerIndex) else { return }
        if isCross {
            guard let last = layerDrafts[layerIndex].crossHeads.last,
                  let weights = MatrixParameterTextParser.matrix(layerDrafts[layerIndex].crossOutput),
                  let valueWidth = MatrixParameterTextParser.matrix(last.value)?.first?.count,
                  let modelWidth = MatrixParameterTextParser.matrix(encoderVectorsText)?.first?.count else {
                localDiagnostic = "请先修正交叉注意力输出矩阵，再增加注意力头。"; return
            }
            layerDrafts[layerIndex].crossHeads.append(last.copying())
            layerDrafts[layerIndex].crossOutput = format(weights + Array(repeating: Array(repeating: 0, count: modelWidth), count: valueWidth))
        } else {
            guard let last = layerDrafts[layerIndex].selfHeads.last,
                  let weights = MatrixParameterTextParser.matrix(layerDrafts[layerIndex].selfOutput),
                  let valueWidth = MatrixParameterTextParser.matrix(last.value)?.first?.count,
                  let modelWidth = MatrixParameterTextParser.matrix(decoderVectorsText)?.first?.count else {
                localDiagnostic = "请先修正自注意力输出矩阵，再增加注意力头。"; return
            }
            layerDrafts[layerIndex].selfHeads.append(last.copying())
            layerDrafts[layerIndex].selfOutput = format(weights + Array(repeating: Array(repeating: 0, count: modelWidth), count: valueWidth))
        }
        localDiagnostic = nil
    }

    private func removeHead(layerIndex: Int, isCross: Bool) {
        guard layerDrafts.indices.contains(layerIndex) else { return }
        let heads = isCross ? layerDrafts[layerIndex].crossHeads : layerDrafts[layerIndex].selfHeads
        guard heads.count > 2,
              let valueWidth = MatrixParameterTextParser.matrix(heads.last?.value ?? "")?.first?.count,
              let output = MatrixParameterTextParser.matrix(isCross ? layerDrafts[layerIndex].crossOutput : layerDrafts[layerIndex].selfOutput),
              output.count >= valueWidth else { localDiagnostic = "请先修正输出矩阵，且每个注意力层至少保留两个头。"; return }
        if isCross {
            layerDrafts[layerIndex].crossHeads.removeLast()
            layerDrafts[layerIndex].crossOutput = format(Array(output.dropLast(valueWidth)))
        } else {
            layerDrafts[layerIndex].selfHeads.removeLast()
            layerDrafts[layerIndex].selfOutput = format(Array(output.dropLast(valueWidth)))
        }
        localDiagnostic = nil
    }

    private func resultView(_ result: TransformerEncoderDecoderResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("编码器最终上下文表示").font(.headline)
            matrixText(result.encoder.output)
            ForEach(Array(result.decoderLayers.enumerated()), id: \.offset) { index, layer in
                GroupBox("第 \(index + 1) 个解码器层：所选位置 \(selectedDecoderRow + 1)") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("因果自注意力输出（各头拼接后经 W_O）").font(.subheadline.weight(.medium))
                        vectorTextView(layer.selfAttention.selectedQuery.output)
                        Text("自注意力残差输入").font(.subheadline.weight(.medium))
                        vectorTextView(layer.selfResiduals[selectedDecoderRow])
                        normalizationView("自注意力后 LayerNorm", layer.postSelfAttentionNormalization[selectedDecoderRow])
                        Text("因果自注意力权重（逐头）").font(.subheadline.weight(.medium))
                        ForEach(Array(layer.selfAttention.selectedQuery.heads.enumerated()), id: \.offset) { head, value in
                            Text("自注意力头 \(head + 1)：\(vectorText(value.attention.weights))")
                                .font(.system(.caption, design: .monospaced))
                        }
                        Text("交叉注意力输出（读取编码器上下文）").font(.subheadline.weight(.medium))
                        vectorTextView(layer.crossAttention.selectedQuery.output)
                        Text("交叉注意力残差输入").font(.subheadline.weight(.medium))
                        vectorTextView(layer.crossResiduals[selectedDecoderRow])
                        normalizationView("交叉注意力后 LayerNorm", layer.postCrossAttentionNormalization[selectedDecoderRow])
                        Text("编码器上下文交叉注意力权重（逐头）").font(.subheadline.weight(.medium))
                        ForEach(Array(layer.crossAttention.selectedQuery.heads.enumerated()), id: \.offset) { head, value in
                            Text("交叉注意力头 \(head + 1)：\(vectorText(value.attention.weights))")
                                .font(.system(.caption, design: .monospaced))
                        }
                        Text("逐位置前馈网络：预激活 → 激活 → 输出").font(.subheadline.weight(.medium))
                        vectorTextView(layer.feedForwardPreActivations[selectedDecoderRow])
                        vectorTextView(layer.feedForwardActivations[selectedDecoderRow])
                        vectorTextView(layer.feedForwardOutputs[selectedDecoderRow])
                        Text("前馈残差输入").font(.subheadline.weight(.medium))
                        vectorTextView(layer.feedForwardResiduals[selectedDecoderRow])
                        normalizationView("前馈后 LayerNorm（最终该位置表示）", layer.postFeedForwardNormalization[selectedDecoderRow])
                        Text("本层完整序列输出").font(.subheadline.weight(.medium))
                        matrixText(layer.output)
                    }
                }
            }
            Text("最终解码序列").font(.headline)
            matrixText(result.output)
            if let outputProjection = result.outputProjection {
                GroupBox("所选位置的候选输出（位置 \(selectedDecoderRow + 1)）") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("logit 是线性映射值；softmax 分数总和为 1。它们来自手工参数，不是训练得到的概率，也不会生成文字。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(outputProjection.candidateLabels.indices, id: \.self) { index in
                            HStack {
                                Text(outputProjection.candidateLabels[index])
                                    .accessibilityIdentifier("data-encoder-decoder-output-label-\(index)")
                                Spacer()
                                Text("logit \(String(format: "%.5g", outputProjection.logits[index])) · softmax \(String(format: "%.5g", outputProjection.probabilities[index]))")
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityIdentifier("data-encoder-decoder-output-projection-result")
            }
        }
        .accessibilityIdentifier("data-encoder-decoder-results")
    }

    private func matrixText(_ matrix: [[Double]]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(format(Array(matrix.prefix(20))))
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if matrix.count > 20 {
                Text("当前只展示前 20 行；全部 \(matrix.count) 行仍已参与计算。可选择其他目标位置查看对应轨迹。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func format(_ matrix: [[Double]]) -> String {
        matrix.map { $0.map { String(format: "%.5g", $0) }.joined(separator: ", ") }.joined(separator: "\n")
    }

    private func vectorText(_ values: [Double]) -> String {
        values.map { String(format: "%.5g", $0) }.joined(separator: ", ")
    }

    private func vectorTextView(_ values: [Double]) -> some View {
        Text(vectorText(values))
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
    }

    private func normalizationView(_ title: String, _ value: LayerNormalizationResult) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.subheadline.weight(.medium))
            Text("μ = \(String(format: "%.5g", value.mean))，总体方差 = \(String(format: "%.5g", value.variance))")
                .font(.caption)
            vectorTextView(value.output)
        }
    }
}

private struct DecoderHeadDraft: Identifiable, Equatable {
    var id = UUID()
    var query: String
    var key: String
    var value: String

    init(_ weights: AttentionHeadWeights) {
        query = Self.format(weights.query); key = Self.format(weights.key); value = Self.format(weights.value)
    }

    init(_ weights: TransformerCrossAttentionHeadWeights) {
        query = Self.format(weights.query); key = Self.format(weights.key); value = Self.format(weights.value)
    }

    func copying() -> Self { Self(id: UUID(), query: query, key: key, value: value) }
    private init(id: UUID, query: String, key: String, value: String) { self.id = id; self.query = query; self.key = key; self.value = value }
    private static func format(_ matrix: [[Double]]) -> String { matrix.map { row in row.map { String($0) }.joined(separator: ", ") }.joined(separator: "\n") }
}

private struct DecoderLayerDraft: Identifiable, Equatable {
    var id = UUID()
    var selfHeads: [DecoderHeadDraft]
    var selfOutput: String
    var crossHeads: [DecoderHeadDraft]
    var crossOutput: String
    var normalizationVectors: [String]
    var feedForwardInput: String
    var feedForwardHiddenBias: String
    var feedForwardOutput: String
    var feedForwardOutputBias: String
    var epsilon: String
    var activation: TransformerFeedForwardActivation

    init(_ value: TransformerDecoderLayerConfiguration) {
        selfHeads = value.selfAttentionHeads.map(DecoderHeadDraft.init)
        selfOutput = Self.format(value.selfAttentionOutputWeights)
        crossHeads = value.crossAttentionHeads.map(DecoderHeadDraft.init)
        crossOutput = Self.format(value.crossAttentionOutputWeights)
        normalizationVectors = [
            Self.format(value.postSelfAttentionScale), Self.format(value.postSelfAttentionBias),
            Self.format(value.postCrossAttentionScale), Self.format(value.postCrossAttentionBias),
            Self.format(value.postFeedForwardScale), Self.format(value.postFeedForwardBias)
        ]
        feedForwardInput = Self.format(value.feedForwardInputWeights)
        feedForwardHiddenBias = Self.format(value.feedForwardHiddenBias)
        feedForwardOutput = Self.format(value.feedForwardOutputWeights)
        feedForwardOutputBias = Self.format(value.feedForwardOutputBias)
        epsilon = String(value.normalizationEpsilon)
        activation = value.feedForwardActivation
    }

    func copying() -> Self {
        var copy = self
        copy.id = UUID()
        copy.selfHeads = selfHeads.map { $0.copying() }
        copy.crossHeads = crossHeads.map { $0.copying() }
        return copy
    }

    var configuration: TransformerDecoderLayerConfiguration? {
        guard let selfOutput = MatrixParameterTextParser.matrix(selfOutput),
              let crossOutput = MatrixParameterTextParser.matrix(crossOutput),
              normalizationVectors.count == 6,
              let scaleSelf = MatrixParameterTextParser.vector(normalizationVectors[0]),
              let biasSelf = MatrixParameterTextParser.vector(normalizationVectors[1]),
              let scaleCross = MatrixParameterTextParser.vector(normalizationVectors[2]),
              let biasCross = MatrixParameterTextParser.vector(normalizationVectors[3]),
              let scaleFF = MatrixParameterTextParser.vector(normalizationVectors[4]),
              let biasFF = MatrixParameterTextParser.vector(normalizationVectors[5]),
              let ffInput = MatrixParameterTextParser.matrix(feedForwardInput),
              let ffHiddenBias = MatrixParameterTextParser.vector(feedForwardHiddenBias),
              let ffOutput = MatrixParameterTextParser.matrix(feedForwardOutput),
              let ffOutputBias = MatrixParameterTextParser.vector(feedForwardOutputBias),
              let epsilon = MatrixParameterTextParser.scalar(epsilon) else { return nil }
        let selfWeights = selfHeads.compactMap { head -> AttentionHeadWeights? in
            guard let query = MatrixParameterTextParser.matrix(head.query),
                  let key = MatrixParameterTextParser.matrix(head.key),
                  let value = MatrixParameterTextParser.matrix(head.value) else { return nil }
            return AttentionHeadWeights(query: query, key: key, value: value)
        }
        let crossWeights = crossHeads.compactMap { head -> TransformerCrossAttentionHeadWeights? in
            guard let query = MatrixParameterTextParser.matrix(head.query),
                  let key = MatrixParameterTextParser.matrix(head.key),
                  let value = MatrixParameterTextParser.matrix(head.value) else { return nil }
            return TransformerCrossAttentionHeadWeights(query: query, key: key, value: value)
        }
        guard selfWeights.count == selfHeads.count, crossWeights.count == crossHeads.count else { return nil }
        let config = TransformerDecoderLayerConfiguration(
            selfAttentionHeads: selfWeights, selfAttentionOutputWeights: selfOutput,
            crossAttentionHeads: crossWeights, crossAttentionOutputWeights: crossOutput,
            postSelfAttentionScale: scaleSelf, postSelfAttentionBias: biasSelf,
            postCrossAttentionScale: scaleCross, postCrossAttentionBias: biasCross,
            feedForwardInputWeights: ffInput, feedForwardHiddenBias: ffHiddenBias,
            feedForwardOutputWeights: ffOutput, feedForwardOutputBias: ffOutputBias,
            postFeedForwardScale: scaleFF, postFeedForwardBias: biasFF,
            normalizationEpsilon: epsilon, feedForwardActivation: activation
        )
        return config
    }

    private static func format(_ matrix: [[Double]]) -> String { matrix.map { row in row.map { String($0) }.joined(separator: ", ") }.joined(separator: "\n") }
    private static func format(_ vector: [Double]) -> String { vector.map { String($0) }.joined(separator: ", ") }
}
