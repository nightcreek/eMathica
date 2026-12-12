@testable import DataAnalysis
import Testing

private func svmTable(
    values: [TableCell],
    labels: [TableCell],
    rowIDs: [RowID]? = nil
) throws -> (DataTable, [RowID], ColumnID, ColumnID) {
    let rows = rowIDs ?? values.indices.map { RowID(rawValue: "row-\($0)") }
    let featureID = ColumnID(rawValue: "feature-x")
    let targetID = ColumnID(rawValue: "target")
    let table = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: featureID, name: "x", kind: .number, cells: values),
        DataColumn(id: targetID, name: "class", kind: .category, cells: labels)
    ])
    return (table, rows, featureID, targetID)
}

private func svmTrainingData(values: [Double], labels: [String]) throws -> LinearSVMTrainingData {
    let (table, rows, featureID, targetID) = try svmTable(
        values: values.map(TableCell.number),
        labels: labels.map(TableCell.category)
    )
    return try LinearSVMTrainingData(
        table: table,
        selectedRowIDs: rows,
        featureColumnIDs: [featureID],
        targetColumnID: targetID,
        negativeLabel: labels[0],
        positiveLabel: labels[1]
    )
}

private actor LinearSVMProgressRecorder {
    private var snapshots: [LinearSVMTrainingProgress] = []

    func append(_ snapshot: LinearSVMTrainingProgress) {
        snapshots.append(snapshot)
    }

    func recorded() -> [LinearSVMTrainingProgress] { snapshots }
}

@Test func linearSVMMatchesSymmetricSquaredHingeReferenceAndPredictsBothClasses() async throws {
    let data = try svmTrainingData(values: [-2, 2], labels: ["negative", "positive"])
    let configuration = try LinearSVMConfiguration(c: 1, gradientTolerance: 1e-8)

    let model = try await LinearSVMTrainer.fit(data, configuration: configuration)

    #expect(model.convergence == .converged)
    #expect(model.weights.count == 1)
    #expect(abs(model.weights[0] - 8.0 / 17.0) <= 1e-7)
    #expect(abs(model.intercept) <= 1e-10)
    #expect(abs(model.objectiveValue - 2.0 / 17.0) <= 1e-8)
    #expect(model.gradientNorm <= configuration.gradientTolerance)
    #expect(model.trainingRowIDs == data.rowIDs)
    #expect(model.featureColumnIDs == data.featureColumnIDs)
    #expect(try model.predict(features: [-2]).label == "negative")
    #expect(try model.predict(features: [2]).label == "positive")
    #expect(abs(try model.predict(features: [2]).decisionValue - 16.0 / 17.0) <= 1e-7)
}

@Test func linearSVMReportsIterationLimitInsteadOfClaimingConvergence() async throws {
    let data = try svmTrainingData(values: [-2, 2], labels: ["no", "yes"])
    let configuration = try LinearSVMConfiguration(c: 1, maximumIterations: 1, gradientTolerance: 1e-12)

    let model = try await LinearSVMTrainer.fit(data, configuration: configuration)

    #expect(model.convergence == .iterationLimit)
    #expect(model.iterations == 1)
    #expect(model.gradientNorm > configuration.gradientTolerance)
    #expect(throws: LinearSVMError.modelNotConverged(.iterationLimit)) {
        try model.predict(features: [2])
    }
}

@Test func linearSVMReportsInitialAndFinalOptimizerProgress() async throws {
    let data = try svmTrainingData(values: [-2, 2], labels: ["no", "yes"])
    let configuration = try LinearSVMConfiguration(c: 1, maximumIterations: 1, gradientTolerance: 1e-12)
    let recorder = LinearSVMProgressRecorder()

    let model = try await LinearSVMTrainer.fit(data, configuration: configuration) { snapshot in
        await recorder.append(snapshot)
    }
    let snapshots = await recorder.recorded()

    #expect(snapshots.map(\.acceptedIterations) == [0, model.iterations])
    #expect(snapshots.allSatisfy { $0.maximumIterations == configuration.maximumIterations })
    #expect(snapshots.allSatisfy { $0.objectiveValue.isFinite && $0.gradientNorm.isFinite })
    #expect(snapshots.last?.objectiveValue == model.objectiveValue)
    #expect(snapshots.last?.gradientNorm == model.gradientNorm)
}

@Test func linearSVMRejectsMissingFeatureAndAmbiguousInputs() throws {
    let (table, rows, featureID, targetID) = try svmTable(
        values: [.missing, .number(2)],
        labels: [.category("no"), .category("yes")]
    )
    #expect(throws: LinearSVMError.missingFeature(row: rows[0], column: featureID)) {
        try LinearSVMTrainingData(
            table: table, selectedRowIDs: rows, featureColumnIDs: [featureID],
            targetColumnID: targetID, negativeLabel: "no", positiveLabel: "yes"
        )
    }
    #expect(throws: LinearSVMError.featureColumnIDsEmpty) {
        try LinearSVMTrainingData(
            table: table, selectedRowIDs: rows, featureColumnIDs: [],
            targetColumnID: targetID, negativeLabel: "no", positiveLabel: "yes"
        )
    }
    #expect(throws: LinearSVMError.invalidConfiguration) {
        try LinearSVMConfiguration(c: 0)
    }
}

@Test func linearSVMRejectsInvalidPredictionInputs() async throws {
    let data = try svmTrainingData(values: [-2, 2], labels: ["no", "yes"])
    let model = try await LinearSVMTrainer.fit(data, configuration: LinearSVMConfiguration(c: 1))
    #expect(throws: LinearSVMError.invalidPredictionFeatureCount(expected: 1, actual: 2)) {
        try model.predict(features: [1, 2])
    }
    #expect(throws: LinearSVMError.nonFinitePredictionFeature(index: 0)) {
        try model.predict(features: [.nan])
    }
}

@Test func linearSVMHonorsCancellationWithoutReturningPartialModel() async throws {
    let data = try svmTrainingData(values: [-2, 2], labels: ["no", "yes"])
    let configuration = try LinearSVMConfiguration(c: 1)
    let task = Task { try await LinearSVMTrainer.fit(data, configuration: configuration) }
    task.cancel()

    do {
        _ = try await task.value
        Issue.record("A cancelled SVM task must not return a model.")
    } catch is CancellationError {
        // Expected: a partial optimization state is not a trained artifact.
    }
}
