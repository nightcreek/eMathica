import DataAnalysis
import SwiftUI

/// Displays every completed layer in a Transformer encoder stack.
/// The host owns the result, recalculation, persistence, placement, and navigation.
public struct TransformerEncoderStackResultsView: View {
    public let result: TransformerEncoderStackResult
    public let title: String
    /// Activation names aligned with result layers. The host supplies saved author configuration.
    public let feedForwardActivations: [TransformerFeedForwardActivation]?
    /// Receives a zero-based query row; the host supplies an updated result afterward.
    public let onSelectQueryRow: ((Int) -> Void)?

    public init(
        result: TransformerEncoderStackResult,
        title: String = "多层编码器：逐层前向结果",
        feedForwardActivations: [TransformerFeedForwardActivation]? = nil,
        onSelectQueryRow: ((Int) -> Void)? = nil
    ) {
        self.result = result
        self.title = title
        self.feedForwardActivations = feedForwardActivations
        self.onSelectQueryRow = onSelectQueryRow
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            Text("共计算 \(result.layers.count) 层；逐层查看中间结果和所选位置的 Attention 追踪。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(result.layers.indices, id: \.self) { layerIndex in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("第 \(layerIndex + 1) 层编码器")
                            .font(.subheadline.weight(.semibold))
                        TransformerEncoderSequenceResultsContentView(
                            result: result.layers[layerIndex],
                            inputVectorLabel: layerIndex == 0 ? nil : "上一层编码结果",
                            feedForwardActivation: feedForwardActivations.flatMap {
                                $0.indices.contains(layerIndex) ? $0[layerIndex] : nil
                            },
                            onSelectQueryRow: onSelectQueryRow,
                            accessibilityPrefix: "data-transformer-stack-layer-\(layerIndex)"
                        )
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("data-transformer-stack-layer-\(layerIndex)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("data-transformer-stack-results")
    }
}
