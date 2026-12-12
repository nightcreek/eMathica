import Foundation

public enum PearsonCorrelationUndefinedReason: Equatable, Sendable {
    case constantColumn
}

/// A descriptive Pearson product-moment correlation over complete numeric pairs.
/// The coefficient is undefined when either selected column is constant.
public struct PearsonCorrelationSummary: Equatable, Sendable {
    public let xColumnID: ColumnID
    public let yColumnID: ColumnID
    public let totalRows: Int
    public let validRows: Int
    public let missingRows: Int
    public let invalidRows: Int
    public let coefficient: Double?
    public let undefinedReason: PearsonCorrelationUndefinedReason?
}

public enum PearsonCorrelation {
    /// Describes linear association for the selected table rows; this statistic does not
    /// measure causation or imply a population-level hypothesis test.
    public static func summarize(
        _ table: DataTable,
        xColumnID: ColumnID,
        yColumnID: ColumnID,
        missingPolicy: MissingValuePolicy
    ) throws -> PearsonCorrelationSummary {
        guard let xColumn = table.column(id: xColumnID) else {
            throw StatisticsError.columnNotFound(xColumnID)
        }
        guard let yColumn = table.column(id: yColumnID) else {
            throw StatisticsError.columnNotFound(yColumnID)
        }
        guard xColumn.kind == .number else { throw StatisticsError.nonNumericColumn(xColumnID) }
        guard yColumn.kind == .number else { throw StatisticsError.nonNumericColumn(yColumnID) }

        var missingRows = 0
        var invalidRows = 0
        var validRows = 0
        var scaleX = 0.0
        var scaleY = 0.0
        for index in table.rowIDs.indices {
            let x = xColumn.cells[index]
            let y = yColumn.cells[index]
            if x == .missing || y == .missing { missingRows += 1 }
            if isInvalid(x) || isInvalid(y) { invalidRows += 1 }
            guard case let .number(xValue) = x, case let .number(yValue) = y else { continue }
            validRows += 1
            scaleX = max(scaleX, abs(xValue))
            scaleY = max(scaleY, abs(yValue))
        }

        if missingPolicy == .reject && (missingRows > 0 || invalidRows > 0) {
            throw StatisticsError.valuesRequireExclusion(missing: missingRows, invalid: invalidRows)
        }
        guard validRows >= 2 else {
            throw StatisticsError.insufficientObservations(required: 2, actual: validRows)
        }
        guard scaleX > 0, scaleY > 0 else {
            return summary(
                table: table,
                xColumnID: xColumnID,
                yColumnID: yColumnID,
                validRows: validRows,
                missingRows: missingRows,
                invalidRows: invalidRows,
                coefficient: nil,
                undefinedReason: .constantColumn
            )
        }

        var meanX = 0.0
        var meanY = 0.0
        var sumXX = 0.0
        var sumYY = 0.0
        var sumXY = 0.0
        var count = 0
        for index in table.rowIDs.indices {
            guard case let .number(rawX) = xColumn.cells[index],
                  case let .number(rawY) = yColumn.cells[index] else { continue }
            let x = rawX / scaleX
            let y = rawY / scaleY
            count += 1
            let n = Double(count)
            let deltaX = x - meanX
            let deltaY = y - meanY
            meanX += deltaX / n
            meanY += deltaY / n
            sumXX += deltaX * (x - meanX)
            sumYY += deltaY * (y - meanY)
            sumXY += deltaX * (y - meanY)
            guard meanX.isFinite, meanY.isFinite, sumXX.isFinite, sumYY.isFinite, sumXY.isFinite else {
                throw StatisticsError.nonFiniteIntermediate
            }
        }

        guard sumXX > 0, sumYY > 0 else {
            return summary(
                table: table,
                xColumnID: xColumnID,
                yColumnID: yColumnID,
                validRows: validRows,
                missingRows: missingRows,
                invalidRows: invalidRows,
                coefficient: nil,
                undefinedReason: .constantColumn
            )
        }
        let coefficient = sumXY / sqrt(sumXX) / sqrt(sumYY)
        guard coefficient.isFinite else { throw StatisticsError.nonFiniteIntermediate }
        return summary(
            table: table,
            xColumnID: xColumnID,
            yColumnID: yColumnID,
            validRows: validRows,
            missingRows: missingRows,
            invalidRows: invalidRows,
            coefficient: max(-1, min(1, coefficient)),
            undefinedReason: nil
        )
    }

    private static func summary(
        table: DataTable,
        xColumnID: ColumnID,
        yColumnID: ColumnID,
        validRows: Int,
        missingRows: Int,
        invalidRows: Int,
        coefficient: Double?,
        undefinedReason: PearsonCorrelationUndefinedReason?
    ) -> PearsonCorrelationSummary {
        PearsonCorrelationSummary(
            xColumnID: xColumnID,
            yColumnID: yColumnID,
            totalRows: table.rowIDs.count,
            validRows: validRows,
            missingRows: missingRows,
            invalidRows: invalidRows,
            coefficient: coefficient,
            undefinedReason: undefinedReason
        )
    }

    private static func isInvalid(_ cell: TableCell) -> Bool {
        if case .invalid = cell { true } else { false }
    }
}
