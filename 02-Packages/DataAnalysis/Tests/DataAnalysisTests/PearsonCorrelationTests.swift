import DataAnalysis
import Testing

@Test func pearsonCorrelationMatchesKnownPositiveAndNegativeReferences() throws {
    let table = try makeTable(x: [1, 2, 3, 4], y: [2, 4, 6, 8])
    let positive = try PearsonCorrelation.summarize(
        table, xColumnID: ColumnID(rawValue: "x"), yColumnID: ColumnID(rawValue: "y"), missingPolicy: .reject
    )
    #expect(positive.coefficient == 1)
    #expect(positive.validRows == 4)

    let inverse = try makeTable(x: [1, 2, 3, 4], y: [8, 6, 4, 2])
    let negative = try PearsonCorrelation.summarize(
        inverse, xColumnID: ColumnID(rawValue: "x"), yColumnID: ColumnID(rawValue: "y"), missingPolicy: .reject
    )
    #expect(negative.coefficient == -1)
}

@Test func pearsonCorrelationComputesNonPerfectReferenceAndKeepsPairedMissingCounts() throws {
    let table = try DataTable(
        rowIDs: (0..<5).map { RowID(rawValue: "pair-\($0)") },
        columns: [
            DataColumn(id: ColumnID(rawValue: "x"), name: "x", kind: .number, cells: [
                .number(1), .number(2), .number(3), .missing, .invalid(rawValue: "bad", issue: .notNumeric)
            ]),
            DataColumn(id: ColumnID(rawValue: "y"), name: "y", kind: .number, cells: [
                .number(1), .number(3), .number(2), .invalid(rawValue: "bad", issue: .notNumeric), .number(5)
            ])
        ]
    )
    let result = try PearsonCorrelation.summarize(
        table, xColumnID: ColumnID(rawValue: "x"), yColumnID: ColumnID(rawValue: "y"), missingPolicy: .excludeRows
    )
    #expect(abs(try #require(result.coefficient) - 0.5) < 1e-14)
    #expect(result.validRows == 3)
    #expect(result.missingRows == 1)
    #expect(result.invalidRows == 2)
    #expect(result.totalRows == 5)

    #expect(throws: StatisticsError.valuesRequireExclusion(missing: 1, invalid: 2)) {
        try PearsonCorrelation.summarize(
            table, xColumnID: ColumnID(rawValue: "x"), yColumnID: ColumnID(rawValue: "y"), missingPolicy: .reject
        )
    }
}

@Test func pearsonCorrelationReportsUndefinedForConstantColumnsAndAvoidsScaleOverflow() throws {
    let constant = try makeTable(x: [2, 2, 2], y: [1, 2, 3])
    let undefined = try PearsonCorrelation.summarize(
        constant, xColumnID: ColumnID(rawValue: "x"), yColumnID: ColumnID(rawValue: "y"), missingPolicy: .reject
    )
    #expect(undefined.coefficient == nil)
    #expect(undefined.undefinedReason == .constantColumn)

    let large = try makeTable(
        x: [-Double.greatestFiniteMagnitude, 0, Double.greatestFiniteMagnitude],
        y: [-Double.greatestFiniteMagnitude, 0, Double.greatestFiniteMagnitude]
    )
    let stable = try PearsonCorrelation.summarize(
        large, xColumnID: ColumnID(rawValue: "x"), yColumnID: ColumnID(rawValue: "y"), missingPolicy: .reject
    )
    #expect(abs(try #require(stable.coefficient) - 1) < 1e-14)
}

@Test func pearsonCorrelationRequiresTwoCompletePairs() throws {
    let table = try makeTable(x: [1, 2], y: [3, nil])
    #expect(throws: StatisticsError.insufficientObservations(required: 2, actual: 1)) {
        try PearsonCorrelation.summarize(
            table, xColumnID: ColumnID(rawValue: "x"), yColumnID: ColumnID(rawValue: "y"), missingPolicy: .excludeRows
        )
    }
}

private func makeTable(x: [Double], y: [Double?]) throws -> DataTable {
    try DataTable(
        rowIDs: x.indices.map { RowID(rawValue: "row-\($0)") },
        columns: [
            DataColumn(id: ColumnID(rawValue: "x"), name: "x", kind: .number, cells: x.map(TableCell.number)),
            DataColumn(id: ColumnID(rawValue: "y"), name: "y", kind: .number, cells: y.map { value in
                value.map(TableCell.number) ?? .missing
            })
        ]
    )
}
