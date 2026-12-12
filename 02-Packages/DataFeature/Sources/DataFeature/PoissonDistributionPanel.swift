import Charts
import DataAnalysis
import SwiftUI

private struct PoissonMassPoint: Identifiable {
    let count: Int
    let mass: Double
    var id: Int { count }
}

enum PoissonDistributionViewDefaults {
    static let visiblePointCount = 61

    private static let maximumCenteredRate = Double(Int.max - visiblePointCount - 2_048)

    static func canCenterWindow(near rate: Double) -> Bool {
        rate.isFinite && rate >= 0 && rate < maximumCenteredRate
    }

    static func defaultCount(for rate: Double) -> Int {
        guard canCenterWindow(near: rate) else { return 0 }
        return max(0, Int(rate.rounded()))
    }

    static func centeredWindowStart(for rate: Double) -> Int {
        guard canCenterWindow(near: rate) else { return 0 }
        return max(0, Int(rate.rounded(.down)) - visiblePointCount / 2)
    }
}

enum PoissonDistributionValueFormatting {
    static func string(from value: Double) -> String {
        if abs(value) >= 1_000_000 || (value != 0 && abs(value) < 0.000_001) {
            return value.formatted(.number.notation(.scientific).precision(.significantDigits(4)))
        }
        return value.formatted(.number.precision(.fractionLength(0 ... 6)))
    }

    static func probabilityString(from value: Double, logProbability: Double) -> String {
        if value == 0, logProbability.isFinite {
            return "概率数值下溢 · log P = \(string(from: logProbability))"
        }
        return value.formatted(.number.precision(.significantDigits(1 ... 7)))
    }
}

/// Interactive view of a Poisson count distribution over an explicit finite display window.
struct PoissonDistributionPanel: View {
    let savedStudy: PoissonDistributionStudy?
    let onSave: (PoissonDistributionStudy) -> String?

    @State private var rateText: String
    @State private var countText: String
    @State private var windowStartText: String
    @State private var diagnostic: String?
    @State private var activeStudy: PoissonDistributionStudy?

    private static let visiblePointCount = PoissonDistributionViewDefaults.visiblePointCount

    init(savedStudy: PoissonDistributionStudy?, onSave: @escaping (PoissonDistributionStudy) -> String?) {
        self.savedStudy = savedStudy
        self.onSave = onSave
        let initialRate = savedStudy?.distribution.rate ?? 4
        _rateText = State(initialValue: String(initialRate))
        _countText = State(initialValue: String(savedStudy?.selectedCount ?? PoissonDistributionViewDefaults.defaultCount(for: initialRate)))
        _windowStartText = State(initialValue: String(savedStudy?.windowStart ?? PoissonDistributionViewDefaults.centeredWindowStart(for: initialRate)))
        _activeStudy = State(initialValue: savedStudy)
    }

    private var windowStart: Int? {
        guard let value = Int(windowStartText), value >= 0,
              !value.addingReportingOverflow(Self.visiblePointCount - 1).overflow else { return nil }
        return value
    }

    private var points: [PoissonMassPoint] {
        guard let activeStudy, let windowStart else { return [] }
        return (0 ..< Self.visiblePointCount).compactMap { offset in
            let count = windowStart + offset
            guard let mass = try? activeStudy.distribution.probabilityMass(at: count) else { return nil }
            return PoissonMassPoint(count: count, mass: mass)
        }
    }

    private var displayedMass: Double { points.reduce(0) { $0 + $1.mass } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("泊松计数分布").font(.headline)
            Text("描述固定时间区间内事件数；λ 表示该区间内事件数的平均值。")
                .font(.caption).foregroundStyle(.secondary)

            HStack {
                Text("速率 λ")
                TextField("4", text: $rateText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("poisson-rate")
                Button("应用速率") { applyRate() }
                    .accessibilityIdentifier("poisson-apply-rate")
            }
            if let activeStudy,
               Double(rateText) != activeStudy.distribution.rate {
                Text("当前概率结果仍使用上次应用的速率 λ = \(PoissonDistributionValueFormatting.string(from: activeStudy.distribution.rate))；应用新速率后更新。")
                    .font(.caption).foregroundStyle(.orange)
                    .accessibilityIdentifier("poisson-pending-rate-change")
            }

            HStack {
                Text("计数 k")
                TextField("4", text: $countText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("poisson-count")
                if let probability = pointProbability {
                    Text("P(X = k) = \(PoissonDistributionValueFormatting.probabilityString(from: probability.mass, logProbability: probability.logMass))")
                        .font(.caption.monospacedDigit())
                        .lineLimit(2)
                        .accessibilityIdentifier("poisson-point-probability")
                }
            }
            if let activeStudy {
                if let count = Int(countText), count >= 0 {
                    if let cumulative = pointCumulativeProbability {
                        Text("P(X ≤ k) = \(PoissonDistributionValueFormatting.probabilityString(from: cumulative.probability, logProbability: cumulative.logProbability))")
                            .font(.caption.monospacedDigit())
                            .lineLimit(2)
                            .accessibilityIdentifier("poisson-cumulative-probability")
                    } else {
                        Text("无法计算当前速率 λ = \(PoissonDistributionValueFormatting.string(from: activeStudy.distribution.rate)) 与此计数对应的累积概率。")
                            .font(.caption).foregroundStyle(.orange)
                            .accessibilityIdentifier("poisson-cumulative-probability-diagnostic")
                    }
                } else {
                    Text("请输入非负整数计数 k，以查看点概率和累积概率。")
                        .font(.caption).foregroundStyle(.orange)
                        .accessibilityIdentifier("poisson-count-diagnostic")
                }
            } else {
                Text("应用速率 λ 后可计算点概率和累积概率。")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("poisson-needs-applied-rate")
            }

            if let activeStudy, let first = points.first, let last = points.last {
                HStack {
                    Text("E[X] = \(PoissonDistributionValueFormatting.string(from: activeStudy.distribution.expectedValue))")
                    Text("Var(X) = \(PoissonDistributionValueFormatting.string(from: activeStudy.distribution.variance))")
                }
                .font(.caption.monospacedDigit())
                .accessibilityIdentifier("poisson-moments")
                HStack {
                    Text("显示计数区间")
                    TextField("0", text: $windowStartText)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 90)
                        .accessibilityIdentifier("poisson-window-start")
                    Text("至 \(last.count)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Button("居中到 λ 附近") {
                        windowStartText = String(PoissonDistributionViewDefaults.centeredWindowStart(
                            for: activeStudy.distribution.rate
                        ))
                    }
                    .accessibilityIdentifier("poisson-center-window")
                    .disabled(!PoissonDistributionViewDefaults.canCenterWindow(near: activeStudy.distribution.rate))
                }
                if !PoissonDistributionViewDefaults.canCenterWindow(near: activeStudy.distribution.rate) {
                    Text("当前速率虽为有限值，但过大，无法在此设备上将整数窗口居中到 λ 附近。速率和矩仍可查看；请手动选择可表示的显示区间。")
                        .font(.caption).foregroundStyle(.orange)
                        .accessibilityIdentifier("poisson-rate-outside-count-window")
                }
                Button("保存探索设置") { saveStudySettings() }
                    .accessibilityIdentifier("poisson-save-study-settings")
                Chart(points) { point in
                    BarMark(
                        x: .value("计数", point.count),
                        y: .value("概率", point.mass)
                    )
                }
                .chartXAxisLabel("事件计数 k")
                .chartYAxisLabel("P(X = k)")
                .frame(height: 150)
                .accessibilityIdentifier("poisson-pmf-chart")

                Text("显示非负计数范围中的 \(first.count)…\(last.count)。当前区间概率质量之和：\(displayedMass.formatted(.number.precision(.fractionLength(0 ... 6))))；区间外概率未显示。")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("poisson-window-summary")
            } else if activeStudy != nil {
                Text("请输入非负整数作为区间起点，并确保后续可容纳 61 个计数。")
                    .font(.caption).foregroundStyle(.orange)
                    .accessibilityIdentifier("poisson-window-diagnostic")
            }

            if let diagnostic {
                Text(diagnostic).font(.caption).foregroundStyle(.orange)
                    .accessibilityIdentifier("poisson-diagnostic")
            }
        }
        .padding(.vertical, 6)
        .onChange(of: savedStudy) { _, study in
            activeStudy = study
            if let study {
                rateText = String(study.distribution.rate)
                countText = String(study.selectedCount)
                windowStartText = String(study.windowStart)
            } else {
                rateText = "4"
                countText = "4"
                windowStartText = "0"
            }
            diagnostic = nil
        }
    }

    private var pointProbability: (mass: Double, logMass: Double)? {
        guard let activeStudy, let count = Int(countText), count >= 0 else { return nil }
        guard let mass = try? activeStudy.distribution.probabilityMass(at: count),
              let logMass = try? activeStudy.distribution.logProbabilityMass(at: count) else { return nil }
        return (mass, logMass)
    }

    private var pointCumulativeProbability: (probability: Double, logProbability: Double)? {
        guard let activeStudy, let count = Int(countText), count >= 0,
              let logProbability = try? activeStudy.distribution.logCumulativeProbability(atOrBelow: count) else {
            return nil
        }
        return (exp(logProbability), logProbability)
    }

    private func applyRate() {
        guard let rate = Double(rateText), rate.isFinite, rate >= 0,
              let distribution = try? PoissonDistribution(rate: rate),
              let study = try? PoissonDistributionStudy(
                  distribution: distribution,
                  selectedCount: PoissonDistributionViewDefaults.defaultCount(for: rate),
                  windowStart: PoissonDistributionViewDefaults.centeredWindowStart(for: rate)
              ) else {
            diagnostic = "请输入大于或等于零的有限速率 λ。"
            return
        }
        if let message = onSave(study) {
            diagnostic = message
            return
        }
        activeStudy = study
        countText = String(study.selectedCount)
        windowStartText = String(PoissonDistributionViewDefaults.centeredWindowStart(for: rate))
        diagnostic = nil
    }

    private func saveStudySettings() {
        guard let activeStudy,
              let selectedCount = Int(countText), selectedCount >= 0,
              let windowStart,
              let study = try? PoissonDistributionStudy(
                  distribution: activeStudy.distribution,
                  selectedCount: selectedCount,
                  windowStart: windowStart
              ) else {
            diagnostic = "请输入非负整数计数及可容纳 61 个计数的区间起点。"
            return
        }
        if let message = onSave(study) {
            diagnostic = message
            return
        }
        self.activeStudy = study
        diagnostic = nil
    }

}
