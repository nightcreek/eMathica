import Foundation

public enum MissingValuePolicy: String, Codable, Sendable {
    case reject
    case excludeRows
}

public enum VarianceConvention: String, Codable, Sendable {
    case population
    case sample
}

public enum StatisticsError: Error, Equatable, Sendable {
    case columnNotFound(ColumnID)
    case nonNumericColumn(ColumnID)
    case nonCategoricalColumn(ColumnID)
    case valuesRequireExclusion(missing: Int, invalid: Int)
    case emptySample
    case insufficientObservations(required: Int, actual: Int)
    case nonFiniteIntermediate
}

public struct NumericSummary: Equatable, Codable, Sendable {
    public let totalRows: Int
    public let validRows: Int
    public let missingRows: Int
    public let invalidRows: Int
    public let minimum: Double
    public let maximum: Double
    public let mean: Double
    public let variance: Double
    public let varianceConvention: VarianceConvention
    public let representation: NumericRepresentation

    public var excludedRows: Int { missingRows + invalidRows }
}

public enum NumericRepresentation: String, Codable, Sendable {
    case binary64Approximate
}

public enum DescriptiveStatistics {
    public static func summarize(
        _ table: DataTable,
        columnID: ColumnID,
        missingPolicy: MissingValuePolicy,
        varianceConvention: VarianceConvention
    ) throws -> NumericSummary {
        guard let column = table.column(id: columnID) else {
            throw StatisticsError.columnNotFound(columnID)
        }
        guard column.kind == .number else { throw StatisticsError.nonNumericColumn(columnID) }

        var values: [Double] = []
        var missing = 0
        var invalid = 0
        for (index, cell) in column.cells.enumerated() {
            switch cell {
            case let .number(value): values.append(value)
            case .missing: missing += 1
            case .invalid: invalid += 1
            default: throw DataTableError.cellKindMismatch(
                row: table.rowIDs[index],
                column: columnID,
                expected: .number
            )
            }
        }

        if missingPolicy == .reject && (missing > 0 || invalid > 0) {
            throw StatisticsError.valuesRequireExclusion(missing: missing, invalid: invalid)
        }
        guard !values.isEmpty else { throw StatisticsError.emptySample }
        if varianceConvention == .sample && values.count < 2 {
            throw StatisticsError.insufficientObservations(required: 2, actual: values.count)
        }

        var mean = 0.0
        var sumSquaredDeviation = 0.0
        var minimum = values[0]
        var maximum = values[0]
        for (offset, value) in values.enumerated() {
            minimum = min(minimum, value)
            maximum = max(maximum, value)
            let count = Double(offset + 1)
            let nextMean = mean + (value / count - mean / count)
            let delta = value - mean
            let deltaAfterMean = value - nextMean
            sumSquaredDeviation += delta * deltaAfterMean
            guard nextMean.isFinite, sumSquaredDeviation.isFinite else {
                throw StatisticsError.nonFiniteIntermediate
            }
            mean = nextMean
        }
        let denominator = Double(values.count - (varianceConvention == .sample ? 1 : 0))
        let variance = sumSquaredDeviation / denominator
        guard variance.isFinite else { throw StatisticsError.nonFiniteIntermediate }

        return NumericSummary(
            totalRows: table.rowIDs.count,
            validRows: values.count,
            missingRows: missing,
            invalidRows: invalid,
            minimum: minimum,
            maximum: maximum,
            mean: mean,
            variance: variance,
            varianceConvention: varianceConvention,
            representation: .binary64Approximate
        )
    }
}

public struct CategoryFrequency: Equatable, Sendable {
    public let category: String
    public let count: Int

    public init(category: String, count: Int) {
        self.category = category
        self.count = count
    }
}

public struct CategorySummary: Equatable, Sendable {
    public let totalRows: Int
    public let validRows: Int
    public let missingRows: Int
    public let invalidRows: Int
    public let frequencies: [CategoryFrequency]

    public var excludedRows: Int { missingRows + invalidRows }
}

public enum CategoricalStatistics {
    public static func summarize(
        _ table: DataTable,
        columnID: ColumnID,
        missingPolicy: MissingValuePolicy
    ) throws -> CategorySummary {
        guard let column = table.column(id: columnID) else {
            throw StatisticsError.columnNotFound(columnID)
        }
        guard column.kind == .category else {
            throw StatisticsError.nonCategoricalColumn(columnID)
        }

        var counts: [String: Int] = [:]
        var missing = 0
        var invalid = 0
        for (index, cell) in column.cells.enumerated() {
            switch cell {
            case let .category(value): counts[value, default: 0] += 1
            case .missing: missing += 1
            case .invalid: invalid += 1
            default: throw DataTableError.cellKindMismatch(
                row: table.rowIDs[index],
                column: columnID,
                expected: .category
            )
            }
        }

        if missingPolicy == .reject && (missing > 0 || invalid > 0) {
            throw StatisticsError.valuesRequireExclusion(missing: missing, invalid: invalid)
        }
        guard !counts.isEmpty else { throw StatisticsError.emptySample }

        return CategorySummary(
            totalRows: table.rowIDs.count,
            validRows: counts.values.reduce(0, +),
            missingRows: missing,
            invalidRows: invalid,
            frequencies: counts.map { CategoryFrequency(category: $0.key, count: $0.value) }
                .sorted { $0.category < $1.category }
        )
    }
}
