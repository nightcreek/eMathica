import SwiftUI

/// Host-controlled actions and status for evaluating a saved encoder-stack study.
public struct TransformerEncoderStackExecutionControls: View {
    public let isEvaluating: Bool
    public let diagnostic: String?
    public let onEvaluate: () -> Void
    public let onCancel: () -> Void

    public init(
        isEvaluating: Bool,
        diagnostic: String? = nil,
        onEvaluate: @escaping () -> Void,
        onCancel: @escaping () -> Void = {}
    ) {
        self.isEvaluating = isEvaluating
        self.diagnostic = diagnostic
        self.onEvaluate = onEvaluate
        self.onCancel = onCancel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(isEvaluating ? "正在计算编码器栈…" : "计算完整编码器栈", action: onEvaluate)
                    .disabled(isEvaluating)
                    .accessibilityIdentifier("data-transformer-stack-evaluate")
                if isEvaluating {
                    Button("取消计算", action: onCancel)
                        .accessibilityIdentifier("data-transformer-stack-cancel")
                }
            }
            if isEvaluating {
                Text("计算会处理序列中的全部位置和已配置层；你可以取消尚未完成的计算。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("data-transformer-stack-evaluating")
            }
            if let diagnostic {
                Text(diagnostic)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("data-transformer-stack-execution-diagnostic")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
