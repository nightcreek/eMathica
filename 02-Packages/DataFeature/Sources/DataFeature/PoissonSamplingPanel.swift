import Charts
import DataAnalysis
import SwiftUI

private struct PoissonComparisonPoint: Identifiable {
    let count: Int
    let empiricalFrequency: Double
    let theoreticalMass: Double
    var id: Int { count }
}

/// Runs a reproducible Poisson simulation and compares its bounded summary with the analytic PMF.
struct PoissonSamplingPanel: View {
    let distribution: PoissonDistribution?
    let savedStudy: PoissonSamplingStudy?
    let isDocumentSaved: Bool
    let documentSessionID: UUID
    let onSave: (PoissonSamplingStudy) -> String?
    let executionState: DataSamplingExecutionState
    let onRun: (DataSamplingExecutionRequest) -> Void
    let onCancel: () -> Void
    let onInvalidate: (String?) -> Void

    @State private var sampleCountText: String
    @State private var seedText: String
    @State private var result: PoissonSampleResult?
    @State private var diagnostic: String?
    @State private var progress: PoissonSamplingProgress?
    init(
        distribution: PoissonDistribution?,
        savedStudy: PoissonSamplingStudy?,
        isDocumentSaved: Bool,
        documentSessionID: UUID,
        onSave: @escaping (PoissonSamplingStudy) -> String?,
        executionState: DataSamplingExecutionState,
        onRun: @escaping (DataSamplingExecutionRequest) -> Void,
        onCancel: @escaping () -> Void,
        onInvalidate: @escaping (String?) -> Void
    ) {
        self.distribution = distribution
        self.savedStudy = savedStudy
        self.isDocumentSaved = isDocumentSaved
        self.documentSessionID = documentSessionID
        self.onSave = onSave
        self.executionState = executionState
        self.onRun = onRun
        self.onCancel = onCancel
        self.onInvalidate = onInvalidate
        _sampleCountText = State(initialValue: String(savedStudy?.sampleCount ?? 1_000))
        _seedText = State(initialValue: String(savedStudy?.seed ?? 1))
        _result = State(initialValue: savedStudy?.result)
    }

    private var comparisonPoints: [PoissonComparisonPoint] {
        guard let result, let summary = result.summary, summary.sampleCount > 0 else { return [] }
        return summary.histogram.counts.enumerated().compactMap { offset, count in
            let observedCount = summary.histogram.firstCount + offset
            guard let theoreticalMass = try? result.distribution.probabilityMass(at: observedCount) else {
                return nil
            }
            return PoissonComparisonPoint(
                count: observedCount,
                empiricalFrequency: Double(count) / Double(summary.sampleCount),
                theoreticalMass: theoreticalMass
            )
        }
    }

    private var isSampling: Bool { executionState.kind == .poisson && executionState.phase == .running }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("泊松分布抽样").font(.headline)
            Text("比较重复抽样得到的计数与解析概率质量函数（PMF）。固定种子可复现结果，但不能证明抽样相互独立。")
                .font(.caption).foregroundStyle(.secondary)

            HStack {
                TextField("抽样次数", text: $sampleCountText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("poisson-sample-count")
                    .disabled(isSampling)
                TextField("随机种子", text: $seedText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("poisson-seed")
                    .disabled(isSampling)
                Button(isSampling ? "取消" : "开始抽样") {
                    if isSampling { cancelSampling() }
                    else { startSampling() }
                }
                .disabled(!isSampling && distribution == nil)
                .accessibilityIdentifier(isSampling ? "poisson-sample-cancel" : "poisson-sample-run")
            }

            if distribution == nil {
                Text("请先应用泊松速率，再运行模拟。")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("poisson-sampling-needs-rate")
            }

            if let progress {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: progress.fractionCompleted)
                    Text("已抽样 \(progress.completedSamples.formatted()) / \(progress.totalSamples.formatted()) 次")
                        .font(.caption)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("poisson-sampling-progress")
            }

            if let diagnostic {
                Text(diagnostic).font(.caption).foregroundStyle(.orange)
                    .accessibilityIdentifier("poisson-sampling-diagnostic")
            }

            if let result, let summary = result.summary {
                Text("模拟参数 λ = \(result.distribution.rate.formatted(.number.precision(.fractionLength(0 ... 6)))) · 随机种子 \(result.seed) · \(result.generatorVersion)")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("poisson-simulation-definition")
                Text("样本均值 \(summary.mean.formatted(.number.precision(.fractionLength(0 ... 6)))) · 理论均值 \(result.distribution.expectedValue.formatted(.number.precision(.fractionLength(0 ... 6))))")
                    .font(.caption.monospacedDigit())
                    .accessibilityIdentifier("poisson-simulation-mean")
                Text("样本总体方差 \(summary.populationVariance.formatted(.number.precision(.fractionLength(0 ... 6)))) · 理论方差 \(result.distribution.variance.formatted(.number.precision(.fractionLength(0 ... 6)))) · 最小值 \(summary.minimum) · 最大值 \(summary.maximum)")
                    .font(.caption.monospacedDigit())
                    .accessibilityIdentifier("poisson-simulation-summary")

                Chart(comparisonPoints) { point in
                    BarMark(
                    x: .value("计数", point.count),
                        y: .value("样本频率", point.empiricalFrequency)
                    )
                    .foregroundStyle(.blue.opacity(0.55))
                    .position(by: .value("序列", "样本"))
                    LineMark(
                    x: .value("计数", point.count),
                        y: .value("理论概率", point.theoreticalMass)
                    )
                    .foregroundStyle(.orange)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .position(by: .value("序列", "理论值"))
                }
                .chartXAxisLabel("事件计数 k")
                .chartYAxisLabel("概率")
                .chartLegend(position: .bottom)
                .frame(height: 150)
                .accessibilityIdentifier("poisson-sampling-comparison-chart")

                let histogram = summary.histogram
                let visibleMass = comparisonPoints.reduce(0) { $0 + $1.theoreticalMass }
                Text("样本与理论值显示计数 \(histogram.firstCount)…\(histogram.firstCount + histogram.counts.count - 1)。区间外样本：低于区间 \(histogram.samplesBelowWindow)，高于区间 \(histogram.samplesAboveWindow)。当前显示的理论概率质量之和为 \(visibleMass.formatted(.number.precision(.fractionLength(0 ... 6))))；未显示的尾部未重新归一化。")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("poisson-sampling-window-summary")
                Text(isDocumentSaved ? "此模拟已保存在文档中。" : "保存文档时会一并保存此模拟。")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("poisson-sampling-save-state")
            } else if let result {
                Text("抽样次数为零，因此没有样本矩或直方图。")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("poisson-sampling-empty-result")
                Text("已完成。生成器 \(result.generatorVersion)，随机种子 \(result.seed)。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("poisson-sampling-panel")
        .onChange(of: savedStudy) { _, study in
            if isSampling { onInvalidate(nil) }
            restore(study)
        }
        .onChange(of: documentSessionID) { _, _ in
            if isSampling { onInvalidate(nil) }
            restore(savedStudy)
        }
        .onChange(of: executionState) { _, state in
            guard state.kind == .poisson else { return }
            switch state.progress {
            case let .poisson(value): progress = value
            default: progress = nil
            }
            switch state.result {
            case let .poisson(value): result = value
            default: break
            }
            if state.phase == .failed || state.phase == .cancelled || state.phase == .completed {
                diagnostic = state.diagnostic
            }
        }
    }

    private func startSampling() {
        guard let distribution,
              let sampleCount = Int(sampleCountText), sampleCount >= 0,
              let seed = UInt64(seedText) else {
            diagnostic = "请输入非负抽样次数和无符号整数随机种子。"
            return
        }
        let study: PoissonSamplingStudy
        do {
            study = try PoissonSamplingStudy(distribution: distribution, sampleCount: sampleCount, seed: seed)
        } catch {
            diagnostic = "无法创建泊松抽样记录：\(error)"
            return
        }
        result = nil
        diagnostic = nil
        progress = nil
        onRun(.poisson(study))
    }

    private func cancelSampling(showDiagnostic: Bool = true) {
        guard isSampling else { return }
        if showDiagnostic { onCancel() } else { onInvalidate(nil) }
    }

    private func restore(_ study: PoissonSamplingStudy?) {
        sampleCountText = String(study?.sampleCount ?? 1_000)
        seedText = String(study?.seed ?? 1)
        result = study?.result
        progress = nil
        diagnostic = nil
    }
}
