import DataAnalysis
import Testing

@Test func fisherZCorrelationIntervalMatchesReferenceAndWidensWithConfidence() throws {
    let table = try makeCorrelationInferenceTable(
        x: [1, 2, 3, 4, 5, 6],
        y: [1, 2, 1, 2, 1, 3]
    )
    let summary = try PearsonCorrelation.summarize(
        table,
        xColumnID: ColumnID(rawValue: "correlation-x"),
        yColumnID: ColumnID(rawValue: "correlation-y"),
        missingPolicy: .reject
    )

    let interval95 = try PearsonCorrelationInference.confidenceInterval(for: summary, at: .ninetyFive)
    let interval90 = try PearsonCorrelationInference.confidenceInterval(for: summary, at: .ninety)
    let interval99 = try PearsonCorrelationInference.confidenceInterval(for: summary, at: .ninetyNine)

    #expect(abs(try #require(summary.coefficient) - 0.523_722_936_566_381_7) < 1e-14)
    #expect(abs(interval95.lowerBound - -0.500_617_374_724_331_2) < 1e-13)
    #expect(abs(interval95.upperBound - 0.937_019_686_711_241_6) < 1e-13)
    #expect(interval95.validRows == 6)
    #expect(interval95.confidenceLevel == .ninetyFive)
    #expect(interval90.lowerBound > interval95.lowerBound)
    #expect(interval90.upperBound < interval95.upperBound)
    #expect(interval99.lowerBound < interval95.lowerBound)
    #expect(interval99.upperBound > interval95.upperBound)
    #expect(interval99.lowerBound >= -1)
    #expect(interval99.upperBound <= 1)
}

@Test func fisherZCorrelationIntervalReportsItsUndefinedCases() throws {
    let shortTable = try makeCorrelationInferenceTable(x: [1, 2, 3], y: [1, 3, 2])
    let shortSummary = try summarizeCorrelationInferenceTable(shortTable)
    #expect(throws: PearsonCorrelationInferenceError.insufficientObservations(required: 4, actual: 3)) {
        try PearsonCorrelationInference.confidenceInterval(for: shortSummary, at: .ninetyFive)
    }

    let perfectTable = try makeCorrelationInferenceTable(x: [1, 2, 3, 4], y: [2, 4, 6, 8])
    let perfectSummary = try summarizeCorrelationInferenceTable(perfectTable)
    #expect(throws: PearsonCorrelationInferenceError.perfectSampleCorrelation) {
        try PearsonCorrelationInference.confidenceInterval(for: perfectSummary, at: .ninetyFive)
    }

    let constantTable = try makeCorrelationInferenceTable(x: [2, 2, 2, 2], y: [1, 2, 3, 4])
    let constantSummary = try summarizeCorrelationInferenceTable(constantTable)
    #expect(throws: PearsonCorrelationInferenceError.undefinedCorrelation) {
        try PearsonCorrelationInference.confidenceInterval(for: constantSummary, at: .ninetyFive)
    }
}

private func summarizeCorrelationInferenceTable(_ table: DataTable) throws -> PearsonCorrelationSummary {
    try PearsonCorrelation.summarize(
        table,
        xColumnID: ColumnID(rawValue: "correlation-x"),
        yColumnID: ColumnID(rawValue: "correlation-y"),
        missingPolicy: .reject
    )
}

private func makeCorrelationInferenceTable(x: [Double], y: [Double]) throws -> DataTable {
    try DataTable(
        rowIDs: x.indices.map { RowID(rawValue: "correlation-row-\($0)") },
        columns: [
            DataColumn(id: ColumnID(rawValue: "correlation-x"), name: "X", kind: .number, cells: x.map(TableCell.number)),
            DataColumn(id: ColumnID(rawValue: "correlation-y"), name: "Y", kind: .number, cells: y.map(TableCell.number)),
        ]
    )
}
