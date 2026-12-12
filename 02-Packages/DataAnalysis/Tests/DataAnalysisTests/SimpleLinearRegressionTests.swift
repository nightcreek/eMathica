import DataAnalysis
import Foundation
import Testing

@Test func simpleLinearRegressionMatchesAnalyticalLeastSquaresReference() throws {
    let (table, predictorID, responseID) = try makeRegressionTable(
        x: [.number(1), .number(2), .number(3), .number(4)],
        y: [.number(3), .number(5), .number(7), .number(9)]
    )
    let configuration = try SimpleLinearRegressionConfiguration(
        predictorColumnID: predictorID,
        responseColumnID: responseID,
        missingValuePolicy: .reject
    )

    let result = try SimpleLinearRegression.fit(table, configuration: configuration)

    #expect(abs(result.slope - 2) < 1e-14)
    #expect(abs(result.intercept - 1) < 1e-14)
    #expect(result.residualSumOfSquares < 1e-25)
    #expect(result.totalSumOfSquares == 20)
    #expect(result.coefficientOfDetermination == 1)
    #expect(result.includedRows == 4)
    #expect(result.excludedRows == 0)
    #expect(try result.predict(responseFor: 2.5) == 6)
    #expect(result.predictorRange == 1 ... 4)
}

@Test func simpleLinearRegressionUsesOnlyCompletePairsAndReportsPairRows() throws {
    let rowIDs = (0..<5).map { RowID(rawValue: "regression-row-\($0)") }
    let predictorID = ColumnID(rawValue: "predictor")
    let responseID = ColumnID(rawValue: "response")
    let table = try DataTable(rowIDs: rowIDs, columns: [
        DataColumn(id: predictorID, name: "x", kind: .number, cells: [
            .number(1), .number(2), .missing, .number(4), .number(5)
        ]),
        DataColumn(id: responseID, name: "y", kind: .number, cells: [
            .number(2), .invalid(rawValue: "bad", issue: .notNumeric), .number(6), .number(8), .number(10)
        ])
    ])
    let exclude = try SimpleLinearRegressionConfiguration(
        predictorColumnID: predictorID,
        responseColumnID: responseID,
        missingValuePolicy: .excludeRows
    )

    let result = try SimpleLinearRegression.fit(table, configuration: exclude)

    #expect(result.includedRowIDs == [rowIDs[0], rowIDs[3], rowIDs[4]])
    #expect(result.missingRows == 1)
    #expect(result.invalidRows == 1)
    #expect(result.excludedRows == 2)
    #expect(result.slope == 2)
    #expect(result.intercept == 0)

    let reject = try SimpleLinearRegressionConfiguration(
        predictorColumnID: predictorID,
        responseColumnID: responseID,
        missingValuePolicy: .reject
    )
    #expect(throws: SimpleLinearRegressionError.valuesRequireExclusion(missingRows: 1, invalidRows: 1)) {
        try SimpleLinearRegression.fit(table, configuration: reject)
    }
}

@Test func simpleLinearRegressionLeavesR2UndefinedForConstantResponse() throws {
    let (table, predictorID, responseID) = try makeRegressionTable(
        x: [.number(1), .number(2), .number(3)],
        y: [.number(4), .number(4), .number(4)]
    )
    let configuration = try SimpleLinearRegressionConfiguration(
        predictorColumnID: predictorID,
        responseColumnID: responseID,
        missingValuePolicy: .reject
    )

    let result = try SimpleLinearRegression.fit(table, configuration: configuration)

    #expect(result.slope == 0)
    #expect(result.intercept == 4)
    #expect(result.residualSumOfSquares == 0)
    #expect(result.coefficientOfDetermination == nil)
}

@Test func simpleLinearRegressionRejectsInsufficientAndConstantPredictorSamples() throws {
    let (oneRow, predictorID, responseID) = try makeRegressionTable(x: [.number(1)], y: [.number(2)])
    let configuration = try SimpleLinearRegressionConfiguration(
        predictorColumnID: predictorID,
        responseColumnID: responseID,
        missingValuePolicy: .reject
    )
    #expect(throws: SimpleLinearRegressionError.insufficientObservations(required: 2, actual: 1)) {
        try SimpleLinearRegression.fit(oneRow, configuration: configuration)
    }

    let (constantX, constantPredictorID, constantResponseID) = try makeRegressionTable(
        x: [.number(2), .number(2), .number(2)],
        y: [.number(1), .number(2), .number(3)]
    )
    let constantConfiguration = try SimpleLinearRegressionConfiguration(
        predictorColumnID: constantPredictorID,
        responseColumnID: constantResponseID,
        missingValuePolicy: .reject
    )
    #expect(throws: SimpleLinearRegressionError.constantPredictor) {
        try SimpleLinearRegression.fit(constantX, configuration: constantConfiguration)
    }
}

@Test func simpleLinearRegressionConfigurationRejectsSameColumnAndRoundTrips() throws {
    let predictorID = ColumnID(rawValue: "x")
    let responseID = ColumnID(rawValue: "y")
    let configuration = try SimpleLinearRegressionConfiguration(
        predictorColumnID: predictorID,
        responseColumnID: responseID,
        missingValuePolicy: .excludeRows
    )
    let decoded = try JSONDecoder().decode(
        SimpleLinearRegressionConfiguration.self,
        from: JSONEncoder().encode(configuration)
    )
    #expect(decoded == configuration)
    var legacyObject = try #require(
        JSONSerialization.jsonObject(with: JSONEncoder().encode(configuration)) as? [String: Any]
    )
    legacyObject.removeValue(forKey: "confidenceLevel")
    let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
    let legacyDecoded = try JSONDecoder().decode(SimpleLinearRegressionConfiguration.self, from: legacyData)
    #expect(legacyDecoded.confidenceLevel == .ninetyFive)
    #expect(throws: SimpleLinearRegressionError.samePredictorAndResponse) {
        try SimpleLinearRegressionConfiguration(
            predictorColumnID: predictorID,
            responseColumnID: predictorID,
            missingValuePolicy: .reject
        )
    }
}

@Test func simpleLinearRegressionConfidenceIntervalsMatchStudentTReferenceAndSeparateTargets() throws {
    let (table, predictorID, responseID) = try makeRegressionTable(
        x: (1...5).map { .number(Double($0)) },
        y: [.number(2), .number(3), .number(5), .number(4), .number(6)]
    )
    let configuration = try SimpleLinearRegressionConfiguration(
        predictorColumnID: predictorID,
        responseColumnID: responseID,
        missingValuePolicy: .reject
    )
    let fit = try SimpleLinearRegression.fit(table, configuration: configuration)
    let intervals = try SimpleLinearRegressionInference.confidenceIntervals(
        for: fit,
        predictor: 3,
        at: .ninetyFive
    )

    #expect(fit.slope == 0.9)
    #expect(abs(fit.intercept - 1.3) < 1e-14)
    #expect(abs(fit.residualSumOfSquares - 1.9) < 1e-14)
    #expect(intervals.degreesOfFreedom == 3)
    #expect(abs(intervals.slope.standardError - sqrt((1.9 / 3) / 10)) < 1e-14)
    #expect(abs(intervals.meanResponse.standardError - sqrt((1.9 / 3) / 5)) < 1e-14)
    #expect(abs(intervals.newObservation.standardError - sqrt((1.9 / 3) * 1.2)) < 1e-14)
    #expect(intervals.newObservation.standardError > intervals.meanResponse.standardError)
    #expect(intervals.confidenceLevel == .ninetyFive)
}

@Test func simpleLinearRegressionInferenceRequiresResidualDegreesOfFreedomAndVariance() throws {
    let (twoRows, predictorID, responseID) = try makeRegressionTable(
        x: [.number(1), .number(2)],
        y: [.number(2), .number(4)]
    )
    let configuration = try SimpleLinearRegressionConfiguration(
        predictorColumnID: predictorID,
        responseColumnID: responseID,
        missingValuePolicy: .reject
    )
    let fit = try SimpleLinearRegression.fit(twoRows, configuration: configuration)
    #expect(throws: SimpleLinearRegressionInferenceError.insufficientObservations(required: 3, actual: 2)) {
        try SimpleLinearRegressionInference.confidenceIntervals(
            for: fit,
            predictor: 1.5,
            at: .ninetyFive
        )
    }

    let (exactTable, exactPredictorID, exactResponseID) = try makeRegressionTable(
        x: [.number(1), .number(2), .number(3)],
        y: [.number(3), .number(5), .number(7)]
    )
    let exactConfiguration = try SimpleLinearRegressionConfiguration(
        predictorColumnID: exactPredictorID,
        responseColumnID: exactResponseID,
        missingValuePolicy: .reject
    )
    let exactFit = try SimpleLinearRegression.fit(exactTable, configuration: exactConfiguration)
    #expect(throws: SimpleLinearRegressionInferenceError.zeroResidualVariance) {
        try SimpleLinearRegressionInference.confidenceIntervals(
            for: exactFit,
            predictor: 2,
            at: .ninetyFive
        )
    }
}

private func makeRegressionTable(
    x: [TableCell],
    y: [TableCell]
) throws -> (DataTable, ColumnID, ColumnID) {
    let predictorID = ColumnID(rawValue: "x")
    let responseID = ColumnID(rawValue: "y")
    let rowIDs = x.indices.map { RowID(rawValue: "row-\($0)") }
    let table = try DataTable(rowIDs: rowIDs, columns: [
        DataColumn(id: predictorID, name: "x", kind: .number, cells: x),
        DataColumn(id: responseID, name: "y", kind: .number, cells: y)
    ])
    return (table, predictorID, responseID)
}
