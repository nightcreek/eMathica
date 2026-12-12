import DataAnalysis
import SwiftUI

struct TransformerEncoderSequenceResultsContentView: View {
    let result: TransformerEncoderSequenceResult
    let inputVectorLabel: String?
    let feedForwardActivation: TransformerFeedForwardActivation?
    let onSelectQueryRow: ((Int) -> Void)?
    let accessibilityPrefix: String

    init(
        result: TransformerEncoderSequenceResult,
        inputVectorLabel: String?,
        feedForwardActivation: TransformerFeedForwardActivation? = nil,
        onSelectQueryRow: ((Int) -> Void)?,
        accessibilityPrefix: String = "data-transformer-sequence"
    ) {
        self.result = result
        self.inputVectorLabel = inputVectorLabel
        self.feedForwardActivation = feedForwardActivation
        self.onSelectQueryRow = onSelectQueryRow
        self.accessibilityPrefix = accessibilityPrefix
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(result.blockResults.indices, id: \.self) { row in
                rowResult(row)
            }
            selectedAttentionTrace
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var feedForwardActivationTitle: String {
        switch feedForwardActivation {
        case .relu: "ReLU 输出"
        case .gelu: "GELU 输出"
        case nil: "前馈激活输出"
        }
    }

    @ViewBuilder
    private func rowResult(_ row: Int) -> some View {
        let block = result.blockResults[row]
        VStack(alignment: .leading, spacing: 4) {
            Text("位置 \(row + 1)\(row == result.attention.selectedQueryRow ? " · Attention 追踪位置" : "")")
                .font(.subheadline.weight(.semibold))
            if let onSelectQueryRow {
                Button(row == result.attention.selectedQueryRow ? "当前追踪位置" : "查看此位置的 Attention 追踪") {
                    onSelectQueryRow(row)
                }
                .disabled(row == result.attention.selectedQueryRow)
                .accessibilityIdentifier("\(accessibilityPrefix)-select-query-\(row)")
            }
            if let encodings = result.positionEncodings {
                valueLine("位置编码 PE", values: encodings[row])
            }
            let inputTitle = inputVectorLabel ?? (result.positionEncodings == nil ? "输入表示 X" : "位置编码后输入 X′")
            valueLine(inputTitle, values: result.positionedTokenVectors[row])
            valueLine("多头 Attention 输出", values: result.attention.outputs[row])
            let residualInputTitle = inputVectorLabel ?? (result.positionEncodings == nil ? "X" : "X′")
            valueLine("Attention 残差 \(residualInputTitle) + Attention", values: block.attentionResidual)
            normalizationLines("第一层归一化", result: block.firstLayerNormalization)
            valueLine("前馈预激活", values: block.feedForwardPreActivation)
            valueLine(feedForwardActivationTitle, values: block.feedForwardActivation)
            valueLine("前馈输出", values: block.feedForwardOutput)
            valueLine("第二次残差", values: block.feedForwardResidual)
            normalizationLines("第二层归一化", result: block.secondLayerNormalization)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 7))
        .accessibilityIdentifier("\(accessibilityPrefix)-row-\(row)")
    }

    private var selectedAttentionTrace: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("所选位置的 Attention 追踪")
                .font(.subheadline.weight(.semibold))
            ForEach(result.attention.selectedQuery.heads.indices, id: \.self) { headIndex in
                let head = result.attention.selectedQuery.heads[headIndex]
                VStack(alignment: .leading, spacing: 3) {
                    Text("第 \(headIndex + 1) 个头")
                        .font(.caption.weight(.semibold))
                    valueLine("所选查询 Q", values: head.projection.queries[result.attention.selectedQueryRow])
                    if let divisor = head.attention.scoreDivisor {
                        Text("缩放分母 √dₖ = \(format(divisor))")
                            .font(.caption.monospaced())
                    }
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(head.projection.keys.indices, id: \.self) { keyRow in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("键/值位置 \(keyRow + 1)")
                                    .font(.caption.weight(.medium))
                                valueLine("K", values: head.projection.keys[keyRow])
                                valueLine("V", values: head.projection.values[keyRow])
                                if let raw = head.attention.rawDotProducts, raw.indices.contains(keyRow) {
                                    scalarLine("原始点积 q·k", value: raw[keyRow])
                                }
                                if head.attention.scores.indices.contains(keyRow) {
                                    scalarLine("缩放分数", value: head.attention.scores[keyRow])
                                }
                                if head.attention.weights.indices.contains(keyRow) {
                                    scalarLine("注意力权重", value: head.attention.weights[keyRow])
                                }
                            }
                        }
                    }
                    valueLine("头输出", values: head.attention.output)
                }
                .padding(.vertical, 3)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.blue.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
        .accessibilityIdentifier("\(accessibilityPrefix)-selected-attention-trace")
    }

    private func valueLine(_ title: String, values: [Double]) -> some View {
        Text("\(title)：[\(values.map(format).joined(separator: ", "))]")
            .font(.caption.monospaced())
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func scalarLine(_ title: String, value: Double) -> some View {
        Text("\(title)：\(format(value))")
            .font(.caption.monospaced())
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func normalizationLines(_ title: String, result: LayerNormalizationResult) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(title)：均值 μ = \(format(result.mean))，总体方差 σ² = \(format(result.variance))")
                .font(.caption.monospaced())
            valueLine("中心化", values: result.centered)
            valueLine("标准化值", values: result.normalized)
            valueLine("仿射输出", values: result.output)
        }
    }

    private func format(_ value: Double) -> String {
        value == 0 ? "0" : String(format: "%.5g", value)
    }
}
