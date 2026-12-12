@testable import DataAnalysis
import Foundation
import Testing

private func linearlySeparableTable() throws -> (DataTable, ColumnID, ColumnID) {
    let rows = (0 ..< 8).map { RowID(rawValue: "svm-row-\($0)") }
    let featureID = ColumnID(rawValue: "svm-feature")
    let targetID = ColumnID(rawValue: "svm-target")
    let table = try DataTable(rowIDs: rows, columns: [
        DataColumn(
            id: featureID,
            name: "signal",
            kind: .number,
            cells: [-4, -3, -2, -1, 1, 2, 3, 4].map(TableCell.number)
        ),
        DataColumn(
            id: targetID,
            name: "class",
            kind: .category,
            cells: ["no", "no", "no", "no", "yes", "yes", "yes", "yes"].map(TableCell.category)
        )
    ])
    return (table, featureID, targetID)
}

@Test func linearSVMStratifiedSplitIsSeededDisjointAndPreservesBothClasses() throws {
    let (table, _, targetID) = try linearlySeparableTable()
    let first = try LinearSVMDataSplit.stratifiedHoldout(
        table: table, targetColumnID: targetID, negativeLabel: "no", positiveLabel: "yes",
        testFraction: 0.25, seed: 42
    )
    let repeated = try LinearSVMDataSplit.stratifiedHoldout(
        table: table, targetColumnID: targetID, negativeLabel: "no", positiveLabel: "yes",
        testFraction: 0.25, seed: 42
    )

    #expect(first == repeated)
    #expect(first.trainingRowIDs.count == 6)
    #expect(first.testRowIDs.count == 2)
    #expect(Set(first.trainingRowIDs).isDisjoint(with: Set(first.testRowIDs)))
    #expect(Set(first.trainingRowIDs + first.testRowIDs) == Set(table.rowIDs))
    let targetColumn = try #require(table.column(id: targetID))
    let testLabels: [String] = first.testRowIDs.compactMap { rowID in
        guard let index = table.rowIDs.firstIndex(of: rowID) else { return nil }
        guard case let .category(label) = targetColumn.cells[index] else { return nil }
        return label
    }
    #expect(testLabels.filter { $0 == "no" }.count == 1)
    #expect(testLabels.filter { $0 == "yes" }.count == 1)
}

@Test func linearSVMHoldoutTrainingProducesExplicitRowPredictionsAndConfusionCounts() async throws {
    let (table, featureID, targetID) = try linearlySeparableTable()
    let split = try LinearSVMDataSplit.stratifiedHoldout(
        table: table, targetColumnID: targetID, negativeLabel: "no", positiveLabel: "yes",
        testFraction: 0.25, seed: 7
    )
    let trainingData = try LinearSVMTrainingData(
        table: table,
        selectedRowIDs: split.trainingRowIDs,
        featureColumnIDs: [featureID],
        targetColumnID: targetID,
        negativeLabel: "no",
        positiveLabel: "yes"
    )
    let model = try await LinearSVMTrainer.fit(
        trainingData,
        configuration: LinearSVMConfiguration(c: 1)
    )
    let report = try LinearSVMEvaluator.evaluate(model, table: table, rowIDs: split.testRowIDs)

    #expect(model.convergence == .converged)
    #expect(model.trainingRowIDs == split.trainingRowIDs)
    #expect(report.evaluatedRowIDs == split.testRowIDs)
    #expect(report.confusionCounts == [[1, 0], [0, 1]])
    #expect(report.accuracy == 1)
    #expect(report.rowEvaluations.allSatisfy { $0.actualLabel == $0.predictedLabel })
}

@Test func linearSVMExperimentRecordRoundTripsAndRejectsInconsistentReport() async throws {
    let (table, featureID, targetID) = try linearlySeparableTable()
    let split = try LinearSVMDataSplit.stratifiedHoldout(
        table: table, targetColumnID: targetID, negativeLabel: "no", positiveLabel: "yes",
        testFraction: 0.25, seed: 7
    )
    let trainingData = try LinearSVMTrainingData(
        table: table, selectedRowIDs: split.trainingRowIDs, featureColumnIDs: [featureID],
        targetColumnID: targetID, negativeLabel: "no", positiveLabel: "yes"
    )
    let model = try await LinearSVMTrainer.fit(trainingData, configuration: LinearSVMConfiguration(c: 1))
    let report = try LinearSVMEvaluator.evaluate(model, table: table, rowIDs: split.testRowIDs)
    let record = try LinearSVMExperimentRecord(split: split, model: model, report: report)

    let encoded = try JSONEncoder().encode(record)
    #expect(try JSONDecoder().decode(LinearSVMExperimentRecord.self, from: encoded) == record)

    var legacyObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    legacyObject.removeValue(forKey: "trainingData")
    legacyObject.removeValue(forKey: "testData")
    let legacyRecord = try JSONDecoder().decode(
        LinearSVMExperimentRecord.self,
        from: JSONSerialization.data(withJSONObject: legacyObject)
    )
    #expect(!legacyRecord.canRetrain)
    #expect(legacyRecord.model == record.model)
    #expect(legacyRecord.report == record.report)

    var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    var encodedReport = try #require(object["report"] as? [String: Any])
    encodedReport["accuracy"] = 0.5
    object["report"] = encodedReport
    let corrupt = try JSONSerialization.data(withJSONObject: object)
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(LinearSVMExperimentRecord.self, from: corrupt)
    }
}

@Test func linearSVMExperimentRecordPersistsTrainingAndTestSnapshotsForRetraining() async throws {
    let (table, featureID, targetID) = try linearlySeparableTable()
    let split = try LinearSVMDataSplit.stratifiedHoldout(
        table: table, targetColumnID: targetID, negativeLabel: "no", positiveLabel: "yes",
        testFraction: 0.25, seed: 7
    )
    let trainingData = try LinearSVMTrainingData(
        table: table, selectedRowIDs: split.trainingRowIDs, featureColumnIDs: [featureID],
        targetColumnID: targetID, negativeLabel: "no", positiveLabel: "yes"
    )
    let testData = try LinearSVMTrainingData(
        table: table, selectedRowIDs: split.testRowIDs, featureColumnIDs: [featureID],
        targetColumnID: targetID, negativeLabel: "no", positiveLabel: "yes"
    )
    let configuration = try LinearSVMConfiguration(c: 1, maximumIterations: 30_000, gradientTolerance: 1e-5)
    let model = try await LinearSVMTrainer.fit(trainingData, configuration: configuration)
    let report = try LinearSVMEvaluator.evaluate(model, testData: testData)
    let record = try LinearSVMExperimentRecord(
        split: split, model: model, report: report,
        trainingData: trainingData, testData: testData
    )
    #expect(record.canRetrain)

    let encoded = try JSONEncoder().encode(record)
    let restored = try JSONDecoder().decode(LinearSVMExperimentRecord.self, from: encoded)
    #expect(restored == record)
    #expect(restored.model.configuration == configuration)
    let retrainedModel = try await LinearSVMTrainer.fit(
        try #require(restored.trainingData), configuration: model.configuration
    )
    let recalculated = try LinearSVMEvaluator.evaluate(retrainedModel, testData: try #require(restored.testData))
    #expect(retrainedModel == model)
    #expect(recalculated == report)

    var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    var alteredSnapshot = try #require(object["testData"] as? [String: Any])
    var alteredRows = try #require(alteredSnapshot["featureRows"] as? [[Double]])
    alteredRows[0][0] = 1_000
    alteredSnapshot["featureRows"] = alteredRows
    object["testData"] = alteredSnapshot
    let inconsistent = try JSONSerialization.data(withJSONObject: object)
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(LinearSVMExperimentRecord.self, from: inconsistent)
    }
}

@Test func linearSVMHoldoutRejectsInvalidSplitAndThirdCategory() throws {
    let (table, _, targetID) = try linearlySeparableTable()
    #expect(throws: LinearSVMError.invalidTestFraction) {
        try LinearSVMDataSplit.stratifiedHoldout(
            table: table, targetColumnID: targetID, negativeLabel: "no", positiveLabel: "yes",
            testFraction: 1, seed: 1
        )
    }

    let row = RowID(rawValue: "other-class")
    let expanded = try table.addingRow(id: row)
        .replacingCell(at: row, columnID: targetID, with: .category("other"))
    #expect(throws: LinearSVMError.unknownLabel(row: row, label: "other")) {
        try LinearSVMDataSplit.stratifiedHoldout(
            table: expanded, targetColumnID: targetID, negativeLabel: "no", positiveLabel: "yes",
            testFraction: 0.25, seed: 1
        )
    }
}

@Test func linearSVMTrainsAndEvaluatesWithOrderedMultipleFeatures() async throws {
    let rowIDs = (0 ..< 4).map { RowID(rawValue: "two-feature-\($0)") }
    let firstFeatureID = ColumnID(rawValue: "first-feature")
    let secondFeatureID = ColumnID(rawValue: "second-feature")
    let targetID = ColumnID(rawValue: "two-feature-class")
    let table = try DataTable(rowIDs: rowIDs, columns: [
        DataColumn(id: firstFeatureID, name: "x", kind: .number,
                   cells: [-2, -1, 1, 2].map(TableCell.number)),
        DataColumn(id: secondFeatureID, name: "y", kind: .number,
                   cells: [-2, -1, 1, 2].map(TableCell.number)),
        DataColumn(id: targetID, name: "class", kind: .category,
                   cells: ["no", "no", "yes", "yes"].map(TableCell.category))
    ])
    let trainingData = try LinearSVMTrainingData(
        table: table,
        selectedRowIDs: rowIDs,
        featureColumnIDs: [firstFeatureID, secondFeatureID],
        targetColumnID: targetID,
        negativeLabel: "no",
        positiveLabel: "yes"
    )
    let model = try await LinearSVMTrainer.fit(trainingData, configuration: LinearSVMConfiguration(c: 1))
    let report = try LinearSVMEvaluator.evaluate(model, table: table, rowIDs: rowIDs)

    #expect(model.featureColumnIDs == [firstFeatureID, secondFeatureID])
    #expect(model.featureNames == ["x", "y"])
    #expect(model.weights.count == 2)
    #expect(model.convergence == .converged)
    #expect(report.confusionCounts == [[2, 0], [0, 2]])
    let newInputPrediction = try model.predict(features: [2, 2])
    #expect(newInputPrediction.label == "yes")
    #expect(newInputPrediction.decisionValue == model.weights[0] * 2 + model.weights[1] * 2 + model.intercept)
    let negativeInputPrediction = try model.predict(features: [-2, -2])
    #expect(negativeInputPrediction.label == "no")

    let bytes = try JSONEncoder().encode(model)
    let restored = try JSONDecoder().decode(LinearSVMModel.self, from: bytes)
    #expect(restored == model)
    #expect(try restored.predict(features: [2, 2]) == newInputPrediction)

    var malformed = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    malformed["weights"] = [Double]()
    let malformedBytes = try JSONSerialization.data(withJSONObject: malformed)
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(LinearSVMModel.self, from: malformedBytes)
    }
}
