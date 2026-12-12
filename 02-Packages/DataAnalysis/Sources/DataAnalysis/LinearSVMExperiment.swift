import Foundation

/// A deterministic stratified holdout with membership retained by stable row identity.
public struct LinearSVMDataSplit: Equatable, Codable, Sendable {
    public let trainingRowIDs: [RowID]
    public let testRowIDs: [RowID]
    public let testFraction: Double
    public let seed: UInt64
    public let negativeLabel: String
    public let positiveLabel: String

    public static func stratifiedHoldout(
        table: DataTable,
        targetColumnID: ColumnID,
        negativeLabel: String,
        positiveLabel: String,
        testFraction: Double,
        seed: UInt64
    ) throws -> LinearSVMDataSplit {
        guard testFraction.isFinite, testFraction > 0, testFraction < 1,
              !negativeLabel.isEmpty, !positiveLabel.isEmpty, negativeLabel != positiveLabel else {
            throw LinearSVMError.invalidTestFraction
        }
        guard let target = table.columns.first(where: { $0.id == targetColumnID }) else {
            throw LinearSVMError.targetColumnNotFound(targetColumnID)
        }
        guard target.kind == .category else {
            throw LinearSVMError.targetColumnNotCategory(targetColumnID, kind: target.kind)
        }

        var negativeRows: [RowID] = []
        var positiveRows: [RowID] = []
        for (index, rowID) in table.rowIDs.enumerated() {
            switch target.cells[index] {
            case let .category(label) where label == negativeLabel:
                negativeRows.append(rowID)
            case let .category(label) where label == positiveLabel:
                positiveRows.append(rowID)
            case let .category(label):
                throw LinearSVMError.unknownLabel(row: rowID, label: label)
            case .missing:
                throw LinearSVMError.missingTarget(row: rowID, column: targetColumnID)
            case .invalid:
                throw LinearSVMError.invalidTarget(row: rowID, column: targetColumnID)
            default:
                throw LinearSVMError.targetColumnNotCategory(targetColumnID, kind: target.kind)
            }
        }

        func testCount(for rows: [RowID], label: String) throws -> Int {
            guard rows.count >= 2 else {
                throw LinearSVMError.insufficientClassRows(label: label, count: rows.count)
            }
            let rounded = Int((Double(rows.count) * testFraction).rounded(.toNearestOrAwayFromZero))
            return min(max(rounded, 1), rows.count - 1)
        }

        var generator = LinearSVMSplitMix64(seed: seed)
        let negativeTestCount = try testCount(for: negativeRows, label: negativeLabel)
        let positiveTestCount = try testCount(for: positiveRows, label: positiveLabel)
        negativeRows.shuffle(using: &generator)
        positiveRows.shuffle(using: &generator)
        let testIDs = Set(negativeRows.prefix(negativeTestCount) + positiveRows.prefix(positiveTestCount))
        let trainingIDs = Set(negativeRows.dropFirst(negativeTestCount) + positiveRows.dropFirst(positiveTestCount))

        return LinearSVMDataSplit(
            trainingRowIDs: table.rowIDs.filter(trainingIDs.contains),
            testRowIDs: table.rowIDs.filter(testIDs.contains),
            testFraction: testFraction,
            seed: seed,
            negativeLabel: negativeLabel,
            positiveLabel: positiveLabel
        )
    }

    private init(
        trainingRowIDs: [RowID],
        testRowIDs: [RowID],
        testFraction: Double,
        seed: UInt64,
        negativeLabel: String,
        positiveLabel: String
    ) {
        self.trainingRowIDs = trainingRowIDs
        self.testRowIDs = testRowIDs
        self.testFraction = testFraction
        self.seed = seed
        self.negativeLabel = negativeLabel
        self.positiveLabel = positiveLabel
    }
}

public struct LinearSVMRowEvaluation: Equatable, Codable, Sendable {
    public let rowID: RowID
    public let actualLabel: String
    public let predictedLabel: String
    public let decisionValue: Double
}

/// Confusion matrix rows are actual [negative, positive], columns are predicted [negative, positive].
public struct LinearSVMClassificationReport: Equatable, Codable, Sendable {
    public let rowEvaluations: [LinearSVMRowEvaluation]
    public let confusionCounts: [[Int]]
    public let accuracy: Double

    public var evaluatedRowIDs: [RowID] { rowEvaluations.map(\.rowID) }
    public var evaluatedCount: Int { rowEvaluations.count }

    fileprivate init(rowEvaluations: [LinearSVMRowEvaluation], confusionCounts: [[Int]], accuracy: Double) {
        self.rowEvaluations = rowEvaluations
        self.confusionCounts = confusionCounts
        self.accuracy = accuracy
    }
}

/// A validated historical holdout result kept with its fitted predictor.
/// This restores the report, but does not include the feature matrix needed to retrain.
public struct LinearSVMExperimentRecord: Equatable, Codable, Sendable {
    public let split: LinearSVMDataSplit
    public let model: LinearSVMModel
    public let report: LinearSVMClassificationReport
    public let trainingData: LinearSVMTrainingData?
    public let testData: LinearSVMTrainingData?

    public var canRetrain: Bool { trainingData != nil && testData != nil }

    public init(
        split: LinearSVMDataSplit,
        model: LinearSVMModel,
        report: LinearSVMClassificationReport,
        trainingData: LinearSVMTrainingData? = nil,
        testData: LinearSVMTrainingData? = nil
    ) throws {
        try Self.validate(
            split: split, model: model, report: report,
            trainingData: trainingData, testData: testData
        )
        self.split = split
        self.model = model
        self.report = report
        self.trainingData = trainingData
        self.testData = testData
    }

    private enum CodingKeys: String, CodingKey { case split, model, report, trainingData, testData }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let split = try container.decode(LinearSVMDataSplit.self, forKey: .split)
        let model = try container.decode(LinearSVMModel.self, forKey: .model)
        let report = try container.decode(LinearSVMClassificationReport.self, forKey: .report)
        let trainingData = try container.decodeIfPresent(LinearSVMTrainingData.self, forKey: .trainingData)
        let testData = try container.decodeIfPresent(LinearSVMTrainingData.self, forKey: .testData)
        do {
            try Self.validate(
                split: split, model: model, report: report,
                trainingData: trainingData, testData: testData
            )
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .report, in: container, debugDescription: "Invalid SVM experiment record.")
        }
        self.split = split
        self.model = model
        self.report = report
        self.trainingData = trainingData
        self.testData = testData
    }

    private static func validate(
        split: LinearSVMDataSplit,
        model: LinearSVMModel,
        report: LinearSVMClassificationReport,
        trainingData: LinearSVMTrainingData?,
        testData: LinearSVMTrainingData?
    ) throws {
        guard model.convergence == .converged,
              split.testFraction.isFinite, split.testFraction > 0, split.testFraction < 1,
              !split.testRowIDs.isEmpty,
              !split.negativeLabel.isEmpty, !split.positiveLabel.isEmpty,
              split.negativeLabel == model.negativeLabel,
              split.positiveLabel == model.positiveLabel,
              split.trainingRowIDs == model.trainingRowIDs,
              Set(split.trainingRowIDs).count == split.trainingRowIDs.count,
              Set(split.testRowIDs).count == split.testRowIDs.count,
              Set(split.trainingRowIDs).isDisjoint(with: Set(split.testRowIDs)),
              report.evaluatedRowIDs == split.testRowIDs,
              report.rowEvaluations.count == split.testRowIDs.count,
              report.confusionCounts.count == 2,
              report.confusionCounts.allSatisfy({ $0.count == 2 && $0.allSatisfy { $0 >= 0 } }),
              report.confusionCounts.flatMap({ $0 }).reduce(0, +) == report.evaluatedCount,
              report.accuracy.isFinite,
              (0 ... 1).contains(report.accuracy) else {
            throw LinearSVMError.invalidExperimentRecord
        }

        guard (trainingData == nil) == (testData == nil) else {
            throw LinearSVMError.invalidExperimentRecord
        }
        if let trainingData, let testData {
            let recomputedReport = try LinearSVMEvaluator.evaluate(model, testData: testData)
            guard trainingData.rowIDs == split.trainingRowIDs,
                  testData.rowIDs == split.testRowIDs,
                  trainingData.featureColumnIDs == model.featureColumnIDs,
                  testData.featureColumnIDs == model.featureColumnIDs,
                  trainingData.featureNames == model.featureNames,
                  testData.featureNames == model.featureNames,
                  trainingData.targetColumnID == model.targetColumnID,
                  testData.targetColumnID == model.targetColumnID,
                  trainingData.negativeLabel == model.negativeLabel,
                  testData.negativeLabel == model.negativeLabel,
                  trainingData.positiveLabel == model.positiveLabel,
                  testData.positiveLabel == model.positiveLabel,
                  trainingData.rowIDs == model.trainingRowIDs,
                  recomputedReport == report else {
                throw LinearSVMError.invalidExperimentRecord
            }
        }

        var confusion = Array(repeating: Array(repeating: 0, count: 2), count: 2)
        for row in report.rowEvaluations {
            guard row.actualLabel == model.negativeLabel || row.actualLabel == model.positiveLabel,
                  row.predictedLabel == model.negativeLabel || row.predictedLabel == model.positiveLabel,
                  row.decisionValue.isFinite,
                  row.predictedLabel == (row.decisionValue >= 0 ? model.positiveLabel : model.negativeLabel) else {
                throw LinearSVMError.invalidExperimentRecord
            }
            let actual = row.actualLabel == model.negativeLabel ? 0 : 1
            let predicted = row.predictedLabel == model.negativeLabel ? 0 : 1
            confusion[actual][predicted] += 1
        }
        let correct = confusion[0][0] + confusion[1][1]
        guard confusion == report.confusionCounts,
              abs(report.accuracy - Double(correct) / Double(report.evaluatedCount)) <= 1e-12 else {
            throw LinearSVMError.invalidExperimentRecord
        }
    }
}

public enum LinearSVMEvaluator {
    public static func evaluate(
        _ model: LinearSVMModel,
        testData: LinearSVMTrainingData
    ) throws -> LinearSVMClassificationReport {
        guard model.convergence == .converged else {
            throw LinearSVMError.modelNotConverged(model.convergence)
        }
        guard model.featureColumnIDs == testData.featureColumnIDs,
              model.featureNames == testData.featureNames,
              model.targetColumnID == testData.targetColumnID,
              model.negativeLabel == testData.negativeLabel,
              model.positiveLabel == testData.positiveLabel else {
            throw LinearSVMError.invalidExperimentRecord
        }

        var confusion = Array(repeating: Array(repeating: 0, count: 2), count: 2)
        var results: [LinearSVMRowEvaluation] = []
        results.reserveCapacity(testData.rowIDs.count)
        for index in testData.rowIDs.indices {
            let actualLabel = testData.labels[index]
            let prediction = try model.predict(features: testData.featureRows[index])
            let actualIndex = actualLabel == model.negativeLabel ? 0 : 1
            let predictedIndex = prediction.label == model.negativeLabel ? 0 : 1
            confusion[actualIndex][predictedIndex] += 1
            results.append(LinearSVMRowEvaluation(
                rowID: testData.rowIDs[index],
                actualLabel: actualLabel,
                predictedLabel: prediction.label,
                decisionValue: prediction.decisionValue
            ))
        }
        guard !results.isEmpty else { throw LinearSVMError.rowCountMismatch(expected: 1, actual: 0) }
        let correct = confusion[0][0] + confusion[1][1]
        return LinearSVMClassificationReport(
            rowEvaluations: results,
            confusionCounts: confusion,
            accuracy: Double(correct) / Double(results.count)
        )
    }

    public static func evaluate(
        _ model: LinearSVMModel,
        table: DataTable,
        rowIDs: [RowID]
    ) throws -> LinearSVMClassificationReport {
        guard model.convergence == .converged else {
            throw LinearSVMError.modelNotConverged(model.convergence)
        }
        guard let target = table.columns.first(where: { $0.id == model.targetColumnID }) else {
            throw LinearSVMError.targetColumnNotFound(model.targetColumnID)
        }
        guard target.kind == .category else {
            throw LinearSVMError.targetColumnNotCategory(model.targetColumnID, kind: target.kind)
        }
        let featureColumns = try model.featureColumnIDs.map { columnID -> DataColumn in
            guard let column = table.columns.first(where: { $0.id == columnID }) else {
                throw LinearSVMError.featureColumnNotFound(columnID)
            }
            guard column.kind == .number else {
                throw LinearSVMError.nonNumericFeatureColumn(columnID, kind: column.kind)
            }
            return column
        }

        var confusion = Array(repeating: Array(repeating: 0, count: 2), count: 2)
        var results: [LinearSVMRowEvaluation] = []
        results.reserveCapacity(rowIDs.count)
        for rowID in rowIDs {
            guard let rowIndex = table.rowIDs.firstIndex(of: rowID) else {
                throw LinearSVMError.selectedRowNotFound(rowID)
            }
            let features = try featureColumns.map { column -> Double in
                switch column.cells[rowIndex] {
                case let .number(value): value
                case .missing: throw LinearSVMError.missingFeature(row: rowID, column: column.id)
                case .invalid: throw LinearSVMError.invalidFeature(row: rowID, column: column.id)
                default: throw LinearSVMError.nonNumericFeatureColumn(column.id, kind: column.kind)
                }
            }
            let actualLabel: String
            switch target.cells[rowIndex] {
            case let .category(label): actualLabel = label
            case .missing: throw LinearSVMError.missingTarget(row: rowID, column: target.id)
            case .invalid: throw LinearSVMError.invalidTarget(row: rowID, column: target.id)
            default: throw LinearSVMError.targetColumnNotCategory(target.id, kind: target.kind)
            }
            guard actualLabel == model.negativeLabel || actualLabel == model.positiveLabel else {
                throw LinearSVMError.unknownEvaluationLabel(row: rowID, label: actualLabel)
            }
            let prediction = try model.predict(features: features)
            let actualIndex = actualLabel == model.negativeLabel ? 0 : 1
            let predictedIndex = prediction.label == model.negativeLabel ? 0 : 1
            confusion[actualIndex][predictedIndex] += 1
            results.append(LinearSVMRowEvaluation(
                rowID: rowID,
                actualLabel: actualLabel,
                predictedLabel: prediction.label,
                decisionValue: prediction.decisionValue
            ))
        }
        guard !results.isEmpty else { throw LinearSVMError.rowCountMismatch(expected: 1, actual: 0) }
        let correct = confusion[0][0] + confusion[1][1]
        return LinearSVMClassificationReport(
            rowEvaluations: results,
            confusionCounts: confusion,
            accuracy: Double(correct) / Double(results.count)
        )
    }
}

private struct LinearSVMSplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return value ^ (value >> 31)
    }
}
