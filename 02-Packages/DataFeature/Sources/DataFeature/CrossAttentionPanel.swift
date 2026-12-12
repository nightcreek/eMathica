import DataAnalysis
import SwiftUI

/// Controlled authoring and result view for the introductory projected cross-attention study.
/// Math evaluation and document persistence remain host responsibilities.
public struct CrossAttentionPanel: View {
    private let study: CrossAttentionStudy?
    private let result: CrossAttentionResult?
    private let error: AttentionLessonEvaluationError?
    private let isEvaluating: Bool
    private let onSave: (CrossAttentionStudy) -> String?
    private let onEvaluate: (CrossAttentionStudy) -> Void
    @State private var queryText = ""
    @State private var contextText = ""
    @State private var queryWeightText = ""
    @State private var keyWeightText = ""
    @State private var valueWeightText = ""
    @State private var selectedRow = 0
    @State private var showsProjectionTrace = false
    @State private var diagnostic: String?

    public init(
        study: CrossAttentionStudy?, result: CrossAttentionResult?,
        error: AttentionLessonEvaluationError?, isEvaluating: Bool,
        onSave: @escaping (CrossAttentionStudy) -> String?,
        onEvaluate: @escaping (CrossAttentionStudy) -> Void
    ) {
        self.study = study
        self.result = result
        self.error = error
        self.isEvaluating = isEvaluating
        self.onSave = onSave
        self.onEvaluate = onEvaluate
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("交叉注意力：查询另一段上下文")
                .font(.headline)
                .accessibilityIdentifier("data-cross-attention-heading")
            Text("查询序列 Xq 与上下文 Xc 分开输入。系统分别投影 Q、K、V，再让每个查询从上下文中读取信息。")
                .font(.callout)
                .foregroundStyle(.secondary)
            if study == nil {
                Button("载入交叉注意力示例") { loadExample() }
                    .accessibilityIdentifier("data-cross-attention-load-example")
            } else {
                matrixEditor("查询序列 Xq", text: $queryText)
                matrixEditor("上下文序列 Xc", text: $contextText)
                matrixEditor("查询投影 WQ", text: $queryWeightText)
                matrixEditor("键投影 WK", text: $keyWeightText)
                matrixEditor("值投影 WV", text: $valueWeightText)
                HStack {
                    Text("显示查询行")
                    Stepper("\(selectedRow + 1)", value: $selectedRow, in: 0...max(0, (study?.queryVectors.count ?? 1) - 1))
                        .accessibilityIdentifier("data-cross-attention-query-row")
                }
                HStack {
                    Button("保存配置") { save() }
                        .accessibilityLabel("保存配置")
                        .accessibilityIdentifier("data-cross-attention-save")
                    Button(isEvaluating ? "正在计算…" : "计算交叉注意力") { evaluate() }
                        .disabled(isEvaluating)
                        .accessibilityIdentifier("data-cross-attention-evaluate")
                }
                if let diagnostic { Text(diagnostic).foregroundStyle(.red) }
                if let error { Text(message(for: error)).foregroundStyle(.red) }
                if !draftMatchesSavedStudy {
                    Text("参数草稿已更改或无效；当前计算结果已隐藏。请修正并保存配置，再重新计算。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("data-cross-attention-draft-notice")
                }
                if draftMatchesSavedStudy, let result { resultView(result) }
            }
        }
        .padding(.vertical, 8)
        .onAppear { synchronize(study) }
        .onChange(of: study) { _, next in synchronize(next) }
    }

    private func matrixEditor(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.medium))
            TextEditor(text: text)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 64, maxHeight: 100)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                .accessibilityLabel(title)
        }
    }

    private func loadExample() {
        do {
            let example = try CrossAttentionStudy.makeTeachingExample()
            guard onSave(example) == nil else { diagnostic = "保存示例失败。"; return }
            synchronize(example)
            diagnostic = nil
        } catch { diagnostic = "示例配置无效：\(error)" }
    }

    private func save() {
        guard let draft = makeDraft() else { diagnostic = "矩阵内容或维度无效，请检查每行数字和投影维度。"; return }
        diagnostic = onSave(draft)
    }

    private func evaluate() {
        guard let draft = makeDraft() else { diagnostic = "矩阵内容或维度无效，请检查每行数字和投影维度。"; return }
        if let diagnostic = onSave(draft) { self.diagnostic = diagnostic; return }
        diagnostic = nil
        onEvaluate(draft)
    }

    private func makeDraft() -> CrossAttentionStudy? {
        guard let study else { return nil }
        if draftMatchesSavedStudy { return study }
        guard
              let queries = MatrixParameterTextParser.matrix(queryText),
              let context = MatrixParameterTextParser.matrix(contextText),
              let queryWeights = MatrixParameterTextParser.matrix(queryWeightText),
              let keyWeights = MatrixParameterTextParser.matrix(keyWeightText),
              let valueWeights = MatrixParameterTextParser.matrix(valueWeightText) else { return nil }
        let queryLabels = study.queryLabels.count == queries.count
            ? study.queryLabels
            : queries.indices.map { "查询位置 \($0 + 1)" }
        let contextLabels = study.contextLabels.count == context.count
            ? study.contextLabels
            : context.indices.map { "上下文位置 \($0 + 1)" }
        return try? CrossAttentionStudy(
            queryVectors: queries, contextVectors: context,
            queryWeights: queryWeights, keyWeights: keyWeights, valueWeights: valueWeights,
            queryLabels: queryLabels,
            contextLabels: contextLabels,
            selectedQueryRow: selectedRow
        )
    }

    private var draftMatchesSavedStudy: Bool {
        guard let study else { return false }
        guard
            let queries = MatrixParameterTextParser.matrix(queryText),
            let context = MatrixParameterTextParser.matrix(contextText),
            let queryWeights = MatrixParameterTextParser.matrix(queryWeightText),
            let keyWeights = MatrixParameterTextParser.matrix(keyWeightText),
            let valueWeights = MatrixParameterTextParser.matrix(valueWeightText),
            let displayedQueries = MatrixParameterTextParser.matrix(format(study.queryVectors)),
            let displayedContext = MatrixParameterTextParser.matrix(format(study.contextVectors)),
            let displayedQueryWeights = MatrixParameterTextParser.matrix(format(study.queryWeights)),
            let displayedKeyWeights = MatrixParameterTextParser.matrix(format(study.keyWeights)),
            let displayedValueWeights = MatrixParameterTextParser.matrix(format(study.valueWeights))
        else { return false }
        return queries == displayedQueries
            && context == displayedContext
            && queryWeights == displayedQueryWeights
            && keyWeights == displayedKeyWeights
            && valueWeights == displayedValueWeights
            && selectedRow == study.selectedQueryRow
    }

    private func synchronize(_ study: CrossAttentionStudy?) {
        guard let study else { return }
        queryText = format(study.queryVectors)
        contextText = format(study.contextVectors)
        queryWeightText = format(study.queryWeights)
        keyWeightText = format(study.keyWeights)
        valueWeightText = format(study.valueWeights)
        selectedRow = min(study.selectedQueryRow, study.queryVectors.count - 1)
    }

    private func format(_ matrix: [[Double]]) -> String {
        matrix.map { $0.map { String(format: "%.5g", $0) }.joined(separator: ", ") }.joined(separator: "\n")
    }

    private func message(for error: AttentionLessonEvaluationError) -> String {
        guard case let .crossAttention(detail) = error else { return "交叉注意力计算失败，请检查配置后重试。" }
        return switch detail {
        case .emptyQuerySequence, .emptyContextSequence, .emptyQueryVector(_), .emptyContextVector(_):
            "查询与上下文都需要至少一个非空向量。"
        case .queryVectorWidthMismatch, .contextVectorWidthMismatch, .queryKeyWidthMismatch,
             .queryProjection(_), .keyProjection(_), .valueProjection(_):
            "输入或投影矩阵的维度不匹配，请检查各矩阵的行列数。"
        case .nonFiniteQuery(_, _), .nonFiniteContext(_, _):
            "输入中包含无效数值；请使用有限实数。"
        case .queryLabelCountMismatch(_, _), .contextLabelCountMismatch(_, _), .emptyQueryLabel, .emptyContextLabel:
            "标签数量或内容无效。"
        case .selectedQueryRowOutOfRange:
            "所选查询行已超出当前查询序列范围。"
        case .attention(_, _):
            "注意力权重计算失败，请检查数值范围。"
        case .cancelled:
            "计算已取消。"
        }
    }

    @ViewBuilder private func resultView(_ result: CrossAttentionResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("查询输出（每行对应一个查询）").font(.subheadline.weight(.medium))
            ForEach(Array(result.outputs.enumerated()), id: \.offset) { index, row in
                Text("查询 \(index + 1)：[\(row.map { String(format: "%.5g", $0) }.joined(separator: ", "))]")
                    .font(.system(.callout, design: .monospaced))
            }
            Text("查询 \(result.selectedQueryRow + 1) 对上下文的注意力权重")
                .font(.subheadline.weight(.medium))
            ForEach(Array(result.selectedQueryTrace.weights.enumerated()), id: \.offset) { index, weight in
                HStack(spacing: 8) {
                    Text(study?.contextLabels[index] ?? "上下文位置 \(index + 1)")
                        .frame(width: 110, alignment: .leading)
                    ProgressView(value: weight)
                    Text(String(format: "%.4f", weight))
                        .font(.system(.callout, design: .monospaced))
                        .frame(width: 64, alignment: .trailing)
                }
            }
            DisclosureGroup("查看投影与分数细节", isExpanded: $showsProjectionTrace) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Q = XqWQ、K = XcWK、V = XcWV")
                        .font(.system(.callout, design: .monospaced))
                    projectionRows(
                        title: "查询投影 Q",
                        values: result.queryProjections,
                        labels: study?.queryLabels ?? [],
                        fallback: "查询位置"
                    )
                    projectionRows(
                        title: "键投影 K",
                        values: result.keyProjections,
                        labels: study?.contextLabels ?? [],
                        fallback: "上下文位置"
                    )
                    projectionRows(
                        title: "值投影 V",
                        values: result.valueProjections,
                        labels: study?.contextLabels ?? [],
                        fallback: "上下文位置"
                    )
                    if let rawDotProducts = result.selectedQueryTrace.rawDotProducts {
                        Text("查询 \(result.selectedQueryRow + 1) 的未缩放点积：\(format(rawDotProducts))")
                    }
                    if let divisor = result.selectedQueryTrace.scoreDivisor {
                        Text("缩放分母 √dₖ = \(String(format: "%.5g", divisor))")
                    }
                    Text("缩放分数：\(format(result.selectedQueryTrace.scores))")
                        .font(.system(.callout, design: .monospaced))
                    Text("权重 = softmax(缩放分数)；输出 = Σ 权重 × V")
                        .font(.system(.callout, design: .monospaced))
                }
                .padding(.top, 6)
            }
            .accessibilityIdentifier("data-cross-attention-trace")
        }
        .accessibilityIdentifier("data-cross-attention-results")
    }

    private func projectionRows(
        title: String,
        values: [[Double]],
        labels: [String],
        fallback: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.subheadline.weight(.medium))
            ForEach(values.indices, id: \.self) { index in
                let label = labels.indices.contains(index) ? labels[index] : "\(fallback) \(index + 1)"
                Text("\(label)：\(format(values[index]))")
                    .font(.system(.callout, design: .monospaced))
            }
        }
    }

    private func format(_ values: [Double]) -> String {
        "[\(values.map { String(format: "%.5g", $0) }.joined(separator: ", "))]"
    }
}
