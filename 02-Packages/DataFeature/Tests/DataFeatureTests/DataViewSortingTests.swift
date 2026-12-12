import DataAnalysis
import Foundation
@testable import DataFeature
import Testing

@Test func scatterChartSamplingKeepsAllRowsBelowDisplayLimit() {
    #expect(DataChartSampling.rowIndices(count: 0, limit: 500).isEmpty)
    #expect(DataChartSampling.rowIndices(count: 3, limit: 500) == [0, 1, 2])
    #expect(DataChartSampling.rowIndices(count: 3, limit: 0).isEmpty)
}

@Test func scatterChartSamplingIsBoundedDeterministicAndIncludesEndpoints() {
    let first = DataChartSampling.rowIndices(count: 150_000, limit: 500)
    let second = DataChartSampling.rowIndices(count: 150_000, limit: 500)

    #expect(first == second)
    #expect(first.count == 500)
    #expect(first.first == 0)
    #expect(first.last == 149_999)
    #expect(first == first.sorted())
    #expect(Set(first).count == first.count)
}

@Test func poissonDistributionViewKeepsFiniteRatesInsideIntegerWindowRange() {
    #expect(PoissonDistributionViewDefaults.canCenterWindow(near: 4))
    #expect(PoissonDistributionViewDefaults.defaultCount(for: 4.7) == 5)
    #expect(PoissonDistributionViewDefaults.centeredWindowStart(for: 4) == 0)

    let nearIntegerLimit = Double(Int.max)
    #expect(!PoissonDistributionViewDefaults.canCenterWindow(near: nearIntegerLimit))
    #expect(PoissonDistributionViewDefaults.defaultCount(for: nearIntegerLimit) == 0)
    #expect(PoissonDistributionViewDefaults.centeredWindowStart(for: nearIntegerLimit) == 0)
}

@Test func poissonMomentsUseCompactScientificNotationAtExtremeScales() {
    let large = PoissonDistributionValueFormatting.string(from: 1e30)
    let small = PoissonDistributionValueFormatting.string(from: 1e-30)

    #expect(large.count < 12)
    #expect(large.contains("E") || large.contains("e"))
    #expect(small.count < 12)
    #expect(small.contains("E") || small.contains("e"))
    #expect(PoissonDistributionValueFormatting.string(from: 4) == "4")
    #expect(PoissonDistributionValueFormatting.string(from: 0) == "0")
}

@Test func poissonPointProbabilityLabelDistinguishesUnderflowFromTrueZeroMass() throws {
    let extreme = try PoissonDistribution(rate: 1e30)
    let underflowMass = try extreme.probabilityMass(at: 0)
    let underflowLogMass = try extreme.logProbabilityMass(at: 0)
    #expect(underflowMass == 0)
    #expect(PoissonDistributionValueFormatting.probabilityString(
        from: underflowMass,
        logProbability: underflowLogMass
    ) == "概率数值下溢 · log P = -1.000E30")

    let degenerate = try PoissonDistribution(rate: 0)
    #expect(PoissonDistributionValueFormatting.probabilityString(
        from: try degenerate.probabilityMass(at: 1),
        logProbability: try degenerate.logProbabilityMass(at: 1)
    ) == "0")
    #expect(PoissonDistributionValueFormatting.probabilityString(
        from: 0.19536681481316454,
        logProbability: -1.6328763858683835
    ) == "0.1953668")
}

@Test func binomialUnderflowLabelFormatsExtremeLogMassCompactly() {
    #expect(BinomialProbabilityValueFormatting.string(from: 0, logMass: -1e30) == "概率数值下溢（log P = -1.000E30）")
    #expect(BinomialProbabilityValueFormatting.string(from: 0, logMass: -123.456) == "概率数值下溢（log P = -123.46）")
    #expect(BinomialProbabilityValueFormatting.string(from: 0, logMass: -.infinity) == "0")
    #expect(BinomialProbabilityValueFormatting.string(from: 0.25, logMass: -1.3862943611198906) == "0.250000")
}

@Test func numericViewSortKeepsStableRowIdentityAndMovesMissingAndInvalidToEnd() throws {
    let rowIDs = (0 ..< 6).map { RowID(rawValue: "r\($0)") }
    let score = ColumnID(rawValue: "score")
    let table = try DataTable(
        rowIDs: rowIDs,
        columns: [DataColumn(
            id: score,
            name: "Score",
            kind: .number,
            cells: [
                .number(3), .number(1), .number(1), .missing,
                .invalid(rawValue: "unknown", issue: .notNumeric), .number(2),
            ]
        )]
    )

    let ascending = DataViewSorting.rows(in: table, by: score, direction: .ascending)
    let descending = DataViewSorting.rows(in: table, by: score, direction: .descending)

    #expect(ascending.map(\.id) == [rowIDs[1], rowIDs[2], rowIDs[5], rowIDs[0], rowIDs[3], rowIDs[4]])
    #expect(descending.map(\.id) == [rowIDs[0], rowIDs[5], rowIDs[1], rowIDs[2], rowIDs[3], rowIDs[4]])
    #expect(ascending.map(\.sourceIndex) == [1, 2, 5, 0, 3, 4])
    #expect(table.rowIDs == rowIDs)
}

@Test func viewSortSupportsTextAndBooleanAndNoColumnPreservesSourceOrder() throws {
    let rowIDs = [RowID(rawValue: "first"), RowID(rawValue: "second"), RowID(rawValue: "third")]
    let name = ColumnID(rawValue: "name")
    let enabled = ColumnID(rawValue: "enabled")
    let table = try DataTable(
        rowIDs: rowIDs,
        columns: [
            DataColumn(id: name, name: "Name", kind: .text, cells: [.text("z"), .text("a"), .text("m")]),
            DataColumn(id: enabled, name: "Enabled", kind: .boolean, cells: [.boolean(true), .boolean(false), .boolean(true)]),
        ]
    )

    #expect(DataViewSorting.rows(in: table, by: name, direction: .ascending).map(\.id) == [rowIDs[1], rowIDs[2], rowIDs[0]])
    #expect(DataViewSorting.rows(in: table, by: enabled, direction: .ascending).map(\.id) == [rowIDs[1], rowIDs[0], rowIDs[2]])
    #expect(DataViewSorting.rows(in: table, by: nil, direction: .descending).map(\.id) == rowIDs)
}

@Test func calculatedColumnUsesSharedRealEvaluatorAndPreservesRowFailures() throws {
    let xID = ColumnID(rawValue: "runtime-x")
    let yID = ColumnID(rawValue: "runtime-y")
    let outputID = ColumnID(rawValue: "runtime-sum")
    let rows = (0 ..< 3).map { RowID(rawValue: "runtime-row-\($0)") }
    let table = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: xID, name: "x", kind: .number, cells: [.number(1), .missing, .number(4)]),
        DataColumn(id: yID, name: "y", kind: .number, cells: [.number(2), .number(3), .invalid(rawValue: "bad", issue: .notNumeric)]),
    ])
    let pipeline = DataTransformPipeline(steps: [
        .computedNumericColumn(
            id: outputID,
            name: "total",
            expression: .add(.column(xID), .multiply(.number("2"), .column(yID)))
        ),
    ])

    let result = try DataExpressionRuntime.execute(on: table, pipeline: pipeline)

    #expect(result.table.rowIDs == rows)
    #expect(result.table.column(id: outputID)?.cells == [
        .number(5), .missing, .invalid(rawValue: "bad", issue: .notNumeric),
    ])
    #expect(table.columns.count == 2)
}

@Test func calculatedColumnMarksUndefinedRealArithmeticAsInvalidRatherThanZero() throws {
    let numeratorID = ColumnID(rawValue: "runtime-numerator")
    let denominatorID = ColumnID(rawValue: "runtime-denominator")
    let outputID = ColumnID(rawValue: "runtime-quotient")
    let table = try DataTable(rowIDs: [RowID(rawValue: "runtime-zero-row")], columns: [
        DataColumn(id: numeratorID, name: "n", kind: .number, cells: [.number(1)]),
        DataColumn(id: denominatorID, name: "d", kind: .number, cells: [.number(0)]),
    ])
    let pipeline = DataTransformPipeline(steps: [
        .computedNumericColumn(
            id: outputID,
            name: "quotient",
            expression: .divide(.column(numeratorID), .column(denominatorID))
        ),
    ])

    let result = try DataExpressionRuntime.execute(on: table, pipeline: pipeline)

    #expect(result.table.column(id: outputID)?.cells == [
        .invalid(rawValue: "divisionByZero", issue: .undefinedExpression),
    ])
}

@Test func calculatedColumnChainUsesSharedEvaluatorAndSavedColumnIdentity() throws {
    let sourceID = ColumnID(rawValue: "chain-runtime-source")
    let firstID = ColumnID(rawValue: "chain-runtime-first")
    let secondID = ColumnID(rawValue: "chain-runtime-second")
    let rows = [RowID(rawValue: "chain-runtime-row-1"), RowID(rawValue: "chain-runtime-row-2")]
    let table = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: sourceID, name: "score", kind: .number, cells: [.number(4), .invalid(rawValue: "x", issue: .notNumeric)]),
    ])
    let pipeline = DataTransformPipeline(steps: [
        .computedNumericColumn(id: firstID, name: "double", expression: .multiply(.column(sourceID), .number("2"))),
        .computedNumericColumn(id: secondID, name: "quadruple", expression: .multiply(.column(firstID), .number("2"))),
    ])

    let result = try DataExpressionRuntime.execute(on: table, pipeline: pipeline)

    #expect(result.table.column(id: firstID)?.cells == [.number(8), .invalid(rawValue: "x", issue: .notNumeric)])
    #expect(result.table.column(id: secondID)?.cells == [.number(16), .invalid(rawValue: "x", issue: .notNumeric)])
    #expect(result.table.columns.map(\.id) == [sourceID, firstID, secondID])
}

@Test func nestedCalculatedExpressionUsesPowerSquareRootPiAndTrigWithStableColumnBinding() throws {
    let sourceID = ColumnID(rawValue: "nested-expression-source")
    let outputID = ColumnID(rawValue: "nested-expression-output")
    let rowID = RowID(rawValue: "nested-expression-row")
    let table = try DataTable(rowIDs: [rowID], columns: [
        DataColumn(id: sourceID, name: "offset", kind: .number, cells: [.number(-3)]),
    ])
    let expression: DataExpression = .add(
        .squareRoot(.power(.column(sourceID), .number("2"))),
        .sine(.divide(.pi, .number("2")))
    )
    let pipeline = DataTransformPipeline(steps: [
        .computedNumericColumn(id: outputID, name: "magnitude + 1", expression: expression),
    ])

    let result = try DataExpressionRuntime.execute(on: table, pipeline: pipeline)
    let encoded = try JSONEncoder().encode(expression)
    let decoded = try JSONDecoder().decode(DataExpression.self, from: encoded)

    #expect(decoded == expression)
    #expect(expression.referencedColumnIDs == [sourceID])
    #expect(result.table.column(id: outputID)?.cells == [.number(4)])
}

@Test func nestedCalculatedExpressionKeepsDomainUndefinedState() throws {
    let sourceID = ColumnID(rawValue: "nested-expression-negative")
    let outputID = ColumnID(rawValue: "nested-expression-root")
    let table = try DataTable(rowIDs: [RowID(rawValue: "nested-expression-negative-row")], columns: [
        DataColumn(id: sourceID, name: "x", kind: .number, cells: [.number(-1)]),
    ])
    let pipeline = DataTransformPipeline(steps: [
        .computedNumericColumn(id: outputID, name: "sqrt(x)", expression: .squareRoot(.column(sourceID))),
    ])

    let result = try DataExpressionRuntime.execute(on: table, pipeline: pipeline)

    #expect(result.table.column(id: outputID)?.cells == [
        .invalid(rawValue: "negativeSquareRoot", issue: .undefinedExpression),
    ])
}
