import Foundation

public struct GroupedNumericSummaryEntry: Equatable, Sendable {
    public let category: String
    /// Source rows in this category that contributed a valid category/value pair.
    public let sourceRowIDs: [RowID]
    public let count: Int
    public let minimum: Double
    public let maximum: Double
    public let mean: Double
    /// A sample variance is undefined for groups with fewer than two observations.
    public let variance: Double?
}

public struct GroupedNumericSummary: Equatable, Sendable {
    public let groupColumnID: ColumnID
    public let valueColumnID: ColumnID
    public let totalRows: Int
    public let validRows: Int
    public let missingRows: Int
    public let invalidRows: Int
    public let missingPolicy: MissingValuePolicy
    public let varianceConvention: VarianceConvention
    public let groups: [GroupedNumericSummaryEntry]

    public var excludedRows: Int { missingRows + invalidRows }
}

/// Category-keyed numeric summaries over one joint row sample.
public enum GroupedNumericStatistics {
    public static func summarize(
        _ table: DataTable,
        groupColumnID: ColumnID,
        valueColumnID: ColumnID,
        missingPolicy: MissingValuePolicy,
        varianceConvention: VarianceConvention
    ) throws -> GroupedNumericSummary {
        guard let groupColumn = table.column(id: groupColumnID) else {
            throw StatisticsError.columnNotFound(groupColumnID)
        }
        guard groupColumn.kind == .category else {
            throw StatisticsError.nonCategoricalColumn(groupColumnID)
        }
        guard let valueColumn = table.column(id: valueColumnID) else {
            throw StatisticsError.columnNotFound(valueColumnID)
        }
        guard valueColumn.kind == .number else {
            throw StatisticsError.nonNumericColumn(valueColumnID)
        }
        guard groupColumnID != valueColumnID else {
            throw StatisticsError.nonNumericColumn(valueColumnID)
        }

        var rowIDsByCategory: [String: [RowID]] = [:]
        var valuesByCategory: [String: [Double]] = [:]
        var missingRows = 0
        var invalidRows = 0

        for index in table.rowIDs.indices {
            let groupCell = groupColumn.cells[index]
            let valueCell = valueColumn.cells[index]
            if case .missing = groupCell {
                missingRows += 1
                continue
            }
            if case .missing = valueCell {
                missingRows += 1
                continue
            }
            if case .invalid = groupCell {
                invalidRows += 1
                continue
            }
            if case .invalid = valueCell {
                invalidRows += 1
                continue
            }
            guard case let .category(category) = groupCell,
                  case let .number(value) = valueCell else {
                throw DataTableError.cellKindMismatch(
                    row: table.rowIDs[index], column: valueColumnID, expected: .number
                )
            }
            rowIDsByCategory[category, default: []].append(table.rowIDs[index])
            valuesByCategory[category, default: []].append(value)
        }

        if missingPolicy == .reject && (missingRows > 0 || invalidRows > 0) {
            throw StatisticsError.valuesRequireExclusion(missing: missingRows, invalid: invalidRows)
        }
        guard !rowIDsByCategory.isEmpty else { throw StatisticsError.emptySample }

        let groups = try rowIDsByCategory.keys.sorted().map { category in
            let rowIDs = rowIDsByCategory[category] ?? []
            let values = valuesByCategory[category] ?? []
            let valueTable = try DataTable(rowIDs: rowIDs, columns: [
                DataColumn(id: valueColumnID, name: valueColumn.name, kind: .number,
                           cells: values.map(TableCell.number)),
            ])
            let population = try DescriptiveStatistics.summarize(
                valueTable,
                columnID: valueColumnID,
                missingPolicy: .reject,
                varianceConvention: .population
            )
            let variance: Double?
            switch varianceConvention {
            case .population:
                variance = population.variance
            case .sample where population.validRows < 2:
                variance = nil
            case .sample:
                variance = population.variance * (Double(population.validRows) / Double(population.validRows - 1))
                guard variance?.isFinite == true else { throw StatisticsError.nonFiniteIntermediate }
            }
            return GroupedNumericSummaryEntry(
                category: category,
                sourceRowIDs: rowIDs,
                count: population.validRows,
                minimum: population.minimum,
                maximum: population.maximum,
                mean: population.mean,
                variance: variance
            )
        }

        let validRows = groups.reduce(0) { $0 + $1.count }
        return GroupedNumericSummary(
            groupColumnID: groupColumnID,
            valueColumnID: valueColumnID,
            totalRows: table.rowIDs.count,
            validRows: validRows,
            missingRows: missingRows,
            invalidRows: invalidRows,
            missingPolicy: missingPolicy,
            varianceConvention: varianceConvention,
            groups: groups
        )
    }
}
