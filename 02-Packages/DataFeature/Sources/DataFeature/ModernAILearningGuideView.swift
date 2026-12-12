import SwiftUI

/// A host-controlled guide to the independent classification and Transformer lessons.
/// The component reports the selected route and does not navigate, compute, train, or save.
public struct ModernAILearningGuideView: View {
    static let attentionRouteTitle = "Attention 与 Transformer：缩放点积 → 输入投影与多头 → 单位置编码器块 → 全序列多层编码器栈"
    static let attentionRouteDetail = "在同一学习区域切换并查看固定参数的前向计算；编辑参数后可保存并重新计算。"
    static let encoderDecoderRouteTitle = "第 5 步：编码器—解码器"
    static let encoderDecoderRouteDetail = "查看目标前缀的因果自注意力，以及它如何通过交叉注意力读取编码器输出。使用可编辑数值表示，不进行文字分词、模型训练或文本生成。"
    static let attentionPracticeDetail = "创建 4 行、2 个数值列的向量样例；它们不是自然语言词元或训练得到的嵌入。默认单查询 Q/K/V 使用独立手工输入，不会自动读取这张表。要用表格数据计算，请切换到“由输入投影（自注意力）”，选择数值列并载入为输入矩阵 X。"

    public let hasBinaryClassificationTarget: Bool
    public let onSelectClassification: () -> Void
    public let onSelectAttention: () -> Void
    public let onSelectEncoderDecoder: (() -> Void)?
    public let onLoadAttentionPracticeTable: () -> Void

    public init(
        hasBinaryClassificationTarget: Bool,
        onSelectClassification: @escaping () -> Void,
        onSelectAttention: @escaping () -> Void,
        onSelectEncoderDecoder: (() -> Void)? = nil,
        onLoadAttentionPracticeTable: @escaping () -> Void = {}
    ) {
        self.hasBinaryClassificationTarget = hasBinaryClassificationTarget
        self.onSelectClassification = onSelectClassification
        self.onSelectAttention = onSelectAttention
        self.onSelectEncoderDecoder = onSelectEncoderDecoder
        self.onLoadAttentionPracticeTable = onLoadAttentionPracticeTable
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("现代 AI 学习路线")
                .font(.headline)
                .accessibilityIdentifier("data-ai-learning-guide-heading")
            Text("分类模型与 Attention 是两条独立路线；本工作台不会把 Attention 自动接成分类器。")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button(action: onSelectClassification) {
                routeLabel(
                    title: "分类模型：准备数据 → 选择 SVM 或神经网络 → 训练并查看留出结果",
                    detail: hasBinaryClassificationTarget
                        ? "当前分析表有二分类目标，可从特征和标签配置开始。"
                        : "当前分析表没有二分类目标，可先载入合成练习表。"
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("data-ai-learning-classification")

            Button(action: onSelectAttention) {
                routeLabel(
                    title: Self.attentionRouteTitle,
                    detail: Self.attentionRouteDetail
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("data-ai-learning-attention")

            if let onSelectEncoderDecoder {
                Button(action: onSelectEncoderDecoder) {
                    routeLabel(
                        title: Self.encoderDecoderRouteTitle,
                        detail: Self.encoderDecoderRouteDetail
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("data-ai-learning-encoder-decoder")
            }

            Button(action: onLoadAttentionPracticeTable) {
                routeLabel(
                    title: "载入 Attention 练习数据",
                    detail: Self.attentionPracticeDetail
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("data-ai-load-attention-practice")
        }
        .padding(10)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
    }

    private func routeLabel(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
