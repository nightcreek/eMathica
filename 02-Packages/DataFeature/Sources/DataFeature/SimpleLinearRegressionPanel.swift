import Charts
import DataAnalysis
import SwiftUI

private struct RegressionChartPoint: Identifiable {
    let id: Int
    let x: Double
    let y: Double
}

private struct RegressionResidualPoint: Identifiable {
    let id: String
    let fitted: Double
    let residual: Double
}

/// A product-facing fit over the current immutable analysis-table snapshot.
struct SimpleLinearRegressionPanel: View {
    let table: DataTable
    let configuration: SimpleLinearRegressionConfiguration?
    let basisRevision: UInt64?
    let onConfigurationChange: (SimpleLinearRegressionConfiguration) -> String?

    @State private var predictorColumnIDRawValue: String
    @State private var responseColumnIDRawValue: String
    @State private var missingValuePolicy: MissingValuePolicy
    @State private var confidenceLevel: NormalMeanConfidenceLevel
    @State private var predictionInput = ""
    @State private var result: SimpleLinearRegressionResult?
    @State private var confidenceIntervals: SimpleLinearRegressionConfidenceIntervals?
    @State private var inferenceDiagnostic: String?
    @State private var diagnostic: String?

    init(
        table: DataTable,
        configuration: SimpleLinearRegressionConfiguration?,
        basisRevision: UInt64?,
        onConfigurationChange: @escaping (SimpleLinearRegressionConfiguration) -> String?
    ) {
        self.table = table
        self.configuration = configuration
        self.basisRevision = basisRevision
        self.onConfigurationChange = onConfigurationChange
        let numericColumns = table.columns.filter { $0.kind == .number }
        _predictorColumnIDRawValue = State(initialValue: configuration?.predictorColumnID.rawValue ?? numericColumns.first?.id.rawValue ?? "")
        _responseColumnIDRawValue = State(initialValue: configuration?.responseColumnID.rawValue ?? numericColumns.dropFirst().first?.id.rawValue ?? "")
        _missingValuePolicy = State(initialValue: configuration?.missingValuePolicy ?? .excludeRows)
        _confidenceLevel = State(initialValue: configuration?.confidenceLevel ?? .ninetyFive)
    }

    private var numericColumns: [DataColumn] { table.columns.filter { $0.kind == .number } }
    private var predictorColumnID: ColumnID? {
        numericColumns.first { $0.id.rawValue == predictorColumnIDRawValue }?.id
    }
    private var responseColumnID: ColumnID? {
        numericColumns.first { $0.id.rawValue == responseColumnIDRawValue }?.id
    }
    private var canFit: Bool {
        guard let predictorColumnID, let responseColumnID else { return false }
        return predictorColumnID != responseColumnID
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("简单线性回归").font(.headline)
            Text("使用所选分析行拟合 y = 截距 + 斜率 × x。")
                .font(.caption).foregroundStyle(.secondary)

            Picker("预测变量", selection: $predictorColumnIDRawValue) {
                ForEach(numericColumns, id: \.id) { column in
                    Text(column.name).tag(column.id.rawValue)
                }
            }
            .disabled(numericColumns.isEmpty)
            .accessibilityIdentifier("regression-predictor-column")
            .onChange(of: predictorColumnIDRawValue) { _, _ in configurationDidChange() }

            Picker("响应变量", selection: $responseColumnIDRawValue) {
                ForEach(numericColumns, id: \.id) { column in
                    Text(column.name).tag(column.id.rawValue)
                }
            }
            .disabled(numericColumns.isEmpty)
            .accessibilityIdentifier("regression-response-column")
            .onChange(of: responseColumnIDRawValue) { _, _ in configurationDidChange() }

            Picker("缺失或无效的数据对", selection: $missingValuePolicy) {
                Text("发现问题时停止").tag(MissingValuePolicy.reject)
                Text("排除不完整行").tag(MissingValuePolicy.excludeRows)
            }
            .accessibilityIdentifier("regression-missing-policy")
            .onChange(of: missingValuePolicy) { _, _ in configurationDidChange() }

            Picker("置信水平", selection: $confidenceLevel) {
                ForEach(NormalMeanConfidenceLevel.allCases) { level in
                    Text(level.label).tag(level)
                }
            }
            .accessibilityIdentifier("regression-confidence-level")
            .onChange(of: confidenceLevel) { _, _ in confidenceLevelDidChange() }

            Button("拟合最小二乘直线", systemImage: "function") {
                fit()
            }
            .disabled(!canFit)
            .accessibilityIdentifier("regression-fit")

            if let diagnostic {
                Label(diagnostic, systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.orange)
                    .accessibilityIdentifier("regression-diagnostic")
            }

            if let result {
                regressionResult(result)
                regressionChart(result)
                Text("残差（观测值 − 拟合值）")
                    .font(.caption).foregroundStyle(.secondary)
                residualChart(result)
                Text("每个点代表参与拟合的一行，虚线表示残差为零。本图不检验模型假设。")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("拟合结果和 R² 描述当前所选行。区间依赖所述正态误差模型，不能据此得出因果结论。")
                    .font(.caption2).foregroundStyle(.secondary)
            } else if numericColumns.count < 2 {
                Text("请选择或导入至少两个数值列以拟合回归直线。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("simple-linear-regression-panel")
        .onChange(of: configuration) { oldConfiguration, newConfiguration in
            if let newConfiguration {
                predictorColumnIDRawValue = newConfiguration.predictorColumnID.rawValue
                responseColumnIDRawValue = newConfiguration.responseColumnID.rawValue
                missingValuePolicy = newConfiguration.missingValuePolicy
                confidenceLevel = newConfiguration.confidenceLevel
            }
            if hasSameFitInputs(oldConfiguration, newConfiguration) {
                refreshConfidenceIntervals()
            } else {
                result = nil
                confidenceIntervals = nil
                inferenceDiagnostic = nil
            }
        }
        .onChange(of: basisRevision) { _, _ in
            result = nil
            confidenceIntervals = nil
            diagnostic = "分析数据已更改。请重新拟合以使用当前数据行。"
        }
        .onChange(of: predictionInput) { _, _ in refreshConfidenceIntervals() }
        .onChange(of: table.columns.map { "\($0.id.rawValue):\($0.kind.rawValue)" }) { _, _ in
            guard configuration == nil else { return }
            if !numericColumns.contains(where: { $0.id.rawValue == predictorColumnIDRawValue }) {
                predictorColumnIDRawValue = numericColumns.first?.id.rawValue ?? ""
            }
            if !numericColumns.contains(where: { $0.id.rawValue == responseColumnIDRawValue }) {
                responseColumnIDRawValue = numericColumns.dropFirst().first?.id.rawValue ?? numericColumns.first?.id.rawValue ?? ""
            }
            result = nil
        }
    }

    @ViewBuilder
    private func regressionResult(_ result: SimpleLinearRegressionResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            metric("拟合方程", "ŷ = \(result.intercept.formatted()) + \(result.slope.formatted()) × x")
            metric("纳入行数", "\(result.includedRows) / \(result.totalRows)")
            metric("含缺失值的行", "\(result.missingRows)")
            metric("含无效值的行", "\(result.invalidRows)")
            metric("残差平方和", result.residualSumOfSquares.formatted())
            if let confidenceIntervals {
                metric(
                    "斜率的 \(confidenceIntervals.confidenceLevel.label) 置信区间",
                    intervalText(confidenceIntervals.slope)
                )
            } else if let inferenceDiagnostic {
                Text(inferenceDiagnostic)
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("regression-inference-diagnostic")
            }
            if let rSquared = result.coefficientOfDetermination {
                metric("纳入行的 R²", rSquared.formatted())
            } else {
                metric("R²", "响应值恒定，无法定义")
            }
            HStack(alignment: .firstTextBaseline) {
                Text("预测 x 对应的值").foregroundStyle(.secondary)
                TextField("有限数值", text: $predictionInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 140)
                    .accessibilityIdentifier("regression-prediction-input")
            }
            if let prediction = predictedResponse(for: result) {
                metric("预测响应值 ŷ", prediction.y.formatted())
                if let confidenceIntervals {
                    VStack(alignment: .leading, spacing: 4) {
                        metric("平均响应值区间", intervalText(confidenceIntervals.meanResponse))
                        metric("新观测值预测区间", intervalText(confidenceIntervals.newObservation))
                    }
                    .accessibilityIdentifier("regression-prediction-intervals")
                }
                if prediction.x < result.predictorRange.lowerBound || prediction.x > result.predictorRange.upperBound {
                    Text("该预测点超出观测到的预测变量范围，属于外推。")
                        .font(.caption2).foregroundStyle(.orange)
                        .accessibilityIdentifier("regression-extrapolation-note")
                }
            } else {
                Text("请输入有限数值以计算预测值。")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityIdentifier("regression-prediction-diagnostic")
            }
            Text("使用 Binary64（64 位二进制浮点数）近似计算。区间假设误差相互独立、服从正态分布且方差恒定，并且是逐点区间。排除不完整数据对可能造成偏差。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("regression-result")
    }

    private func regressionChart(_ result: SimpleLinearRegressionResult) -> some View {
        let includedRows = Set(result.includedRowIDs)
        let predictor = table.column(id: result.predictorColumnID)
        let response = table.column(id: result.responseColumnID)
        let points = table.rowIDs.enumerated().compactMap { index, rowID -> RegressionChartPoint? in
            guard includedRows.contains(rowID),
                  let predictor,
                  let response,
                  case let .number(x) = predictor.cells[index],
                  case let .number(y) = response.cells[index] else { return nil }
            return RegressionChartPoint(id: index, x: x, y: y)
        }
        let endpoints = [result.predictorRange.lowerBound, result.predictorRange.upperBound].enumerated().compactMap {
            index, x -> RegressionChartPoint? in
            guard let y = try? result.predict(responseFor: x) else { return nil }
            return RegressionChartPoint(id: index, x: x, y: y)
        }

        return Chart {
            ForEach(points) { point in
                PointMark(x: .value("预测变量", point.x), y: .value("响应变量", point.y))
                    .foregroundStyle(.blue)
                    .accessibilityLabel("观测行，x \(point.x)，y \(point.y)")
            }
            ForEach(endpoints) { point in
                LineMark(x: .value("预测变量", point.x), y: .value("拟合响应值", point.y))
                    .foregroundStyle(.red)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            if let prediction = predictedResponse(for: result) {
                PointMark(
                    x: .value("预测变量", prediction.x),
                    y: .value("预测响应值", prediction.y)
                )
                .foregroundStyle(.purple)
                .symbolSize(90)
                .accessibilityLabel("x=\(prediction.x) 时的预测响应值：\(prediction.y)")
            }
        }
        .chartXAxisLabel(table.column(id: result.predictorColumnID)?.name ?? "预测变量")
        .chartYAxisLabel(table.column(id: result.responseColumnID)?.name ?? "响应变量")
        .frame(height: 180)
        .accessibilityIdentifier("simple-linear-regression-chart")
    }

    private func residualChart(_ result: SimpleLinearRegressionResult) -> some View {
        let includedRows = Set(result.includedRowIDs)
        let predictor = table.column(id: result.predictorColumnID)
        let response = table.column(id: result.responseColumnID)
        let points = table.rowIDs.enumerated().compactMap { index, rowID -> RegressionResidualPoint? in
            guard includedRows.contains(rowID),
                  let predictor,
                  let response,
                  case let .number(x) = predictor.cells[index],
                  case let .number(y) = response.cells[index],
                  let fitted = try? result.predict(responseFor: x) else { return nil }
            let residual = y - fitted
            guard residual.isFinite else { return nil }
            return RegressionResidualPoint(id: rowID.rawValue, fitted: fitted, residual: residual)
        }

        return Chart {
            RuleMark(y: .value("Zero residual", 0))
                .foregroundStyle(.secondary)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            ForEach(points) { point in
                PointMark(
                    x: .value("Fitted response", point.fitted),
                    y: .value("Residual", point.residual)
                )
                .foregroundStyle(.teal)
                .accessibilityLabel("第 \(point.id) 行，拟合值 \(point.fitted)，残差 \(point.residual)")
            }
        }
        .chartXAxisLabel("拟合响应值")
        .chartYAxisLabel("观测值 − 拟合值")
        .frame(height: 150)
        .accessibilityIdentifier("simple-linear-regression-residual-chart")
    }

    private func metric(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .font(.caption)
    }

    private func predictedResponse(for result: SimpleLinearRegressionResult) -> (x: Double, y: Double)? {
        guard let predictor = Double(predictionInput.trimmingCharacters(in: .whitespacesAndNewlines)), predictor.isFinite,
              let response = try? result.predict(responseFor: predictor) else {
            return nil
        }
        return (predictor, response)
    }

    private func configurationDidChange() {
        result = nil
        confidenceIntervals = nil
        inferenceDiagnostic = nil
        diagnostic = nil
        guard canFit,
              let predictorColumnID,
              let responseColumnID,
              let candidate = try? SimpleLinearRegressionConfiguration(
                predictorColumnID: predictorColumnID,
                responseColumnID: responseColumnID,
                missingValuePolicy: missingValuePolicy,
                confidenceLevel: confidenceLevel
              ) else {
            return
        }
        if candidate != configuration {
            diagnostic = onConfigurationChange(candidate)
        }
    }

    private func confidenceLevelDidChange() {
        guard canFit,
              let predictorColumnID,
              let responseColumnID,
              let candidate = try? SimpleLinearRegressionConfiguration(
                predictorColumnID: predictorColumnID,
                responseColumnID: responseColumnID,
                missingValuePolicy: missingValuePolicy,
                confidenceLevel: confidenceLevel
              ) else {
            return
        }
        if candidate != configuration, let error = onConfigurationChange(candidate) {
            diagnostic = error
            return
        }
        diagnostic = nil
        if result != nil {
            refreshConfidenceIntervals()
        }
    }

    private func hasSameFitInputs(
        _ lhs: SimpleLinearRegressionConfiguration?,
        _ rhs: SimpleLinearRegressionConfiguration?
    ) -> Bool {
        guard let lhs, let rhs else { return false }
        return lhs.predictorColumnID == rhs.predictorColumnID
            && lhs.responseColumnID == rhs.responseColumnID
            && lhs.missingValuePolicy == rhs.missingValuePolicy
    }

    private func fit() {
        guard let predictorColumnID, let responseColumnID,
              let candidate = try? SimpleLinearRegressionConfiguration(
                predictorColumnID: predictorColumnID,
                responseColumnID: responseColumnID,
                missingValuePolicy: missingValuePolicy,
                confidenceLevel: confidenceLevel
              ) else {
            result = nil
            diagnostic = "请选择两个不同的数值列。"
            return
        }
        if candidate != configuration {
            diagnostic = onConfigurationChange(candidate)
            if diagnostic != nil { result = nil; return }
        }
        do {
            let fittedResult = try SimpleLinearRegression.fit(table, configuration: candidate)
            result = fittedResult
            diagnostic = nil
            if predictionInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                predictionInput = String(
                    fittedResult.predictorRange.lowerBound / 2 + fittedResult.predictorRange.upperBound / 2
                )
            }
            refreshConfidenceIntervals(for: fittedResult)
        } catch {
            result = nil
            confidenceIntervals = nil
            diagnostic = errorDescription(error)
        }
    }

    private func refreshConfidenceIntervals() {
        refreshConfidenceIntervals(for: result)
    }

    private func refreshConfidenceIntervals(for result: SimpleLinearRegressionResult?) {
        guard let result,
              let predictor = Double(predictionInput.trimmingCharacters(in: .whitespacesAndNewlines)),
              predictor.isFinite else {
            confidenceIntervals = nil
            inferenceDiagnostic = "请输入有限的预测变量数值以计算回归区间。"
            return
        }
        do {
            confidenceIntervals = try SimpleLinearRegressionInference.confidenceIntervals(
                for: result,
                predictor: predictor,
                at: confidenceLevel
            )
            inferenceDiagnostic = nil
        } catch SimpleLinearRegressionInferenceError.insufficientObservations(let required, let actual) {
            confidenceIntervals = nil
            inferenceDiagnostic = "回归区间至少需要 \(required) 个完整数据对；当前为 \(actual) 个。"
        } catch SimpleLinearRegressionInferenceError.zeroResidualVariance {
            confidenceIntervals = nil
            inferenceDiagnostic = "残差方差为零，无法定义区间。"
        } catch {
            confidenceIntervals = nil
            inferenceDiagnostic = "这些数值无法表示对应的回归区间。"
        }
    }

    private func intervalText(_ interval: SimpleLinearRegressionInterval) -> String {
        "[\(interval.lowerBound.formatted()), \(interval.upperBound.formatted())]"
    }

    private func errorDescription(_ error: Error) -> String {
        switch error {
        case let SimpleLinearRegressionError.valuesRequireExclusion(missing, invalid):
            "当前策略要求数据对完整（\(missing) 行含缺失值，\(invalid) 行含无效值）。"
        case let SimpleLinearRegressionError.insufficientObservations(required, actual):
            "至少需要 \(required) 个完整行数据对；当前为 \(actual) 个。"
        case SimpleLinearRegressionError.constantPredictor:
            "预测变量为常数，无法估计唯一斜率。"
        case SimpleLinearRegressionError.nonFiniteIntermediate:
            "拟合结果超出 Binary64（64 位二进制浮点数）的有限表示范围。"
        case SimpleLinearRegressionError.nonFinitePredictor:
            "预测变量必须是有限数值。"
        case SimpleLinearRegressionError.samePredictorAndResponse:
            "请选择不同的预测变量列和响应变量列。"
        case SimpleLinearRegressionError.nonNumericColumn:
            "回归要求数值列；当前所选列不是数值类型。"
        case SimpleLinearRegressionError.columnNotFound:
            "当前分析表中已找不到已保存的回归列，请重新选择列。"
        case SimpleLinearRegressionError.invalidCell:
            "表格单元格内容与其数值列类型不匹配。"
        default:
            "无法拟合回归直线：\(error)"
        }
    }
}
