import DataAnalysis
import SwiftUI

/// Displays a completed sequence encoder calculation supplied by the host.
/// This view does not calculate, persist, or navigate. An optional callback lets the host
/// decide whether to recompute the detailed Attention trace for another query row.
public struct TransformerEncoderSequenceResultsView: View {
    public let result: TransformerEncoderSequenceResult
    /// A host-provided heading, useful when composing one view per encoder layer.
    public let title: String
    /// A host-provided name for each row input, when the result is part of a larger sequence of layers.
    public let inputVectorLabel: String?
    /// Receives a zero-based query row. The host supplies the newly computed result afterward.
    public let onSelectQueryRow: ((Int) -> Void)?

    /// Creates a read-only view of a completed encoder sequence calculation.
    /// - Parameters:
    ///   - result: The DataAnalysis result to display.
    ///   - title: The heading shown above the sequence values.
    ///   - inputVectorLabel: An optional label override for each row's input vector.
    ///   - onSelectQueryRow: An optional callback for requesting a trace at another zero-based row.
    public init(
        result: TransformerEncoderSequenceResult,
        title: String = "编码器块：全序列前向结果",
        inputVectorLabel: String? = nil,
        onSelectQueryRow: ((Int) -> Void)? = nil
    ) {
        self.result = result
        self.title = title
        self.inputVectorLabel = inputVectorLabel
        self.onSelectQueryRow = onSelectQueryRow
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            Text("每个位置都已计算；Attention 详细权重追踪对应第 \(result.attention.selectedQueryRow + 1) 个位置。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                TransformerEncoderSequenceResultsContentView(
                    result: result,
                    inputVectorLabel: inputVectorLabel,
                    onSelectQueryRow: onSelectQueryRow
                )
            }
            .frame(minHeight: 100, maxHeight: 360)
        }
        .padding(10)
        .accessibilityIdentifier("data-transformer-sequence-results")
    }
}
