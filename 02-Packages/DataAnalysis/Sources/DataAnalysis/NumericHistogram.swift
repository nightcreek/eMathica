import Foundation

public enum NumericHistogramError: Error, Equatable, Sendable {
    case invalidBinCount(Int)
    case unrepresentableBinEdges
}

public struct NumericHistogramBin: Equatable, Sendable {
    public let index: Int
    public let lowerBound: Double
    public let upperBound: Double
    public let count: Int
    public let includesUpperBound: Bool
}

public struct NumericHistogramSummary: Equatable, Sendable {
    public let totalRows: Int
    public let validRows: Int
    public let missingRows: Int
    public let invalidRows: Int
    public let minimum: Double
    public let maximum: Double
    public let bins: [NumericHistogramBin]

    public var excludedRows: Int { missingRows + invalidRows }
}

/// An equal-width histogram for finite numeric observations.
public enum NumericHistogram {
    public static let maximumBinCount = 64

    public static func summarize(
        _ table: DataTable,
        columnID: ColumnID,
        missingPolicy: MissingValuePolicy,
        binCount requestedBinCount: Int
    ) throws -> NumericHistogramSummary {
        guard let column = table.column(id: columnID) else {
            throw StatisticsError.columnNotFound(columnID)
        }
        guard column.kind == .number else {
            throw StatisticsError.nonNumericColumn(columnID)
        }

        var values: [Double] = []
        var missing = 0
        var invalid = 0
        for (index, cell) in column.cells.enumerated() {
            switch cell {
            case let .number(value):
                values.append(value)
            case .missing:
                missing += 1
            case .invalid:
                invalid += 1
            default:
                throw DataTableError.cellKindMismatch(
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
        guard (1 ... maximumBinCount).contains(requestedBinCount) else {
            throw NumericHistogramError.invalidBinCount(requestedBinCount)
        }
        let minimum = values.min()!
        let maximum = values.max()!
        if minimum == maximum {
            return NumericHistogramSummary(
                totalRows: table.rowIDs.count,
                validRows: values.count,
                missingRows: missing,
                invalidRows: invalid,
                minimum: minimum,
                maximum: maximum,
                bins: [NumericHistogramBin(
                    index: 0,
                    lowerBound: minimum,
                    upperBound: maximum,
                    count: values.count,
                    includesUpperBound: true
                )]
            )
        }

        var edges = [minimum]
        edges.reserveCapacity(requestedBinCount + 1)
        for index in 1 ..< requestedBinCount {
            let fraction = Double(index) / Double(requestedBinCount)
            let edge = interpolate(minimum, maximum, fraction: fraction)
            guard edge > edges[edges.count - 1], edge < maximum else {
                throw NumericHistogramError.unrepresentableBinEdges
            }
            edges.append(edge)
        }
        edges.append(maximum)

        var counts = Array(repeating: 0, count: requestedBinCount)
        for value in values {
            let index = value == maximum ? requestedBinCount - 1 : binIndex(for: value, edges: edges)
            counts[index] += 1
        }

        let bins = counts.indices.map { index in
            NumericHistogramBin(
                index: index,
                lowerBound: edges[index],
                upperBound: edges[index + 1],
                count: counts[index],
                includesUpperBound: index == counts.count - 1
            )
        }
        return NumericHistogramSummary(
            totalRows: table.rowIDs.count,
            validRows: values.count,
            missingRows: missing,
            invalidRows: invalid,
            minimum: minimum,
            maximum: maximum,
            bins: bins
        )
    }

    private static func interpolate(_ lower: Double, _ upper: Double, fraction: Double) -> Double {
        if lower < 0, upper > 0 {
            return lower * (1 - fraction) + upper * fraction
        }
        return lower + (upper - lower) * fraction
    }

    private static func binIndex(for value: Double, edges: [Double]) -> Int {
        var lower = 0
        var upper = edges.count - 1
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if value < edges[middle + 1] {
                upper = middle
            } else {
                lower = middle + 1
            }
        }
        return min(lower, edges.count - 2)
    }
}
