import Foundation

public enum SimpleLinearRegressionError: Error, Equatable, Sendable {
    case samePredictorAndResponse
    case columnNotFound(ColumnID)
    case nonNumericColumn(ColumnID, kind: ColumnKind)
    case invalidCell(row: RowID, column: ColumnID)
    case valuesRequireExclusion(missingRows: Int, invalidRows: Int)
    case insufficientObservations(required: Int, actual: Int)
    case constantPredictor
    case nonFinitePredictor
    case nonFiniteIntermediate
}

/// Author settings for a one-predictor least-squares fit. The selected columns
/// and missing-value policy are persisted; fitted statistics remain derived.
public struct SimpleLinearRegressionConfiguration: Equatable, Codable, Sendable {
    public let predictorColumnID: ColumnID
    public let responseColumnID: ColumnID
    public let missingValuePolicy: MissingValuePolicy
    public let confidenceLevel: NormalMeanConfidenceLevel

    public init(
        predictorColumnID: ColumnID,
        responseColumnID: ColumnID,
        missingValuePolicy: MissingValuePolicy,
        confidenceLevel: NormalMeanConfidenceLevel = .ninetyFive
    ) throws {
        guard predictorColumnID != responseColumnID else {
            throw SimpleLinearRegressionError.samePredictorAndResponse
        }
        self.predictorColumnID = predictorColumnID
        self.responseColumnID = responseColumnID
        self.missingValuePolicy = missingValuePolicy
        self.confidenceLevel = confidenceLevel
    }

    private enum CodingKeys: String, CodingKey {
        case predictorColumnID, responseColumnID, missingValuePolicy, confidenceLevel
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                predictorColumnID: container.decode(ColumnID.self, forKey: .predictorColumnID),
                responseColumnID: container.decode(ColumnID.self, forKey: .responseColumnID),
                missingValuePolicy: container.decode(MissingValuePolicy.self, forKey: .missingValuePolicy),
                confidenceLevel: container.decodeIfPresent(
                    NormalMeanConfidenceLevel.self,
                    forKey: .confidenceLevel
                ) ?? .ninetyFive
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .responseColumnID,
                in: container,
                debugDescription: "Invalid simple linear regression configuration."
            )
        }
    }
}

public struct SimpleLinearRegressionResult: Equatable, Sendable {
    public let predictorColumnID: ColumnID
    public let responseColumnID: ColumnID
    public let totalRows: Int
    public let includedRowIDs: [RowID]
    public let missingRows: Int
    public let invalidRows: Int
    public let slope: Double
    public let intercept: Double
    public let residualSumOfSquares: Double
    public let totalSumOfSquares: Double
    public let meanPredictor: Double
    public let predictorSumOfSquares: Double
    /// Undefined when all included response values are equal.
    public let coefficientOfDetermination: Double?
    public let predictorRange: ClosedRange<Double>

    public var includedRows: Int { includedRowIDs.count }
    public var excludedRows: Int { totalRows - includedRows }

    public func predict(responseFor predictor: Double) throws -> Double {
        guard predictor.isFinite else { throw SimpleLinearRegressionError.nonFinitePredictor }
        let prediction = intercept + slope * predictor
        guard prediction.isFinite else { throw SimpleLinearRegressionError.nonFiniteIntermediate }
        return prediction
    }
}

public enum SimpleLinearRegression {
    /// Fits y = intercept + slope * x using ordinary least squares with an intercept.
    /// Each row contributes only when both selected numeric cells are valid.
    public static func fit(
        _ table: DataTable,
        configuration: SimpleLinearRegressionConfiguration
    ) throws -> SimpleLinearRegressionResult {
        guard let predictor = table.column(id: configuration.predictorColumnID) else {
            throw SimpleLinearRegressionError.columnNotFound(configuration.predictorColumnID)
        }
        guard let response = table.column(id: configuration.responseColumnID) else {
            throw SimpleLinearRegressionError.columnNotFound(configuration.responseColumnID)
        }
        guard predictor.kind == .number else {
            throw SimpleLinearRegressionError.nonNumericColumn(predictor.id, kind: predictor.kind)
        }
        guard response.kind == .number else {
            throw SimpleLinearRegressionError.nonNumericColumn(response.id, kind: response.kind)
        }

        var observations: [(rowID: RowID, x: Double, y: Double)] = []
        var missingRows = 0
        var invalidRows = 0
        for index in table.rowIDs.indices {
            let xCell = predictor.cells[index]
            let yCell = response.cells[index]
            let x: Double?
            switch xCell {
            case let .number(value): x = value
            case .missing, .invalid: x = nil
            default: throw SimpleLinearRegressionError.invalidCell(row: table.rowIDs[index], column: predictor.id)
            }
            let y: Double?
            switch yCell {
            case let .number(value): y = value
            case .missing, .invalid: y = nil
            default: throw SimpleLinearRegressionError.invalidCell(row: table.rowIDs[index], column: response.id)
            }
            if xCell == .missing || yCell == .missing { missingRows += 1 }
            if isInvalid(xCell) || isInvalid(yCell) { invalidRows += 1 }
            guard let x, let y else {
                continue
            }
            observations.append((table.rowIDs[index], x, y))
        }

        if configuration.missingValuePolicy == .reject && (missingRows > 0 || invalidRows > 0) {
            throw SimpleLinearRegressionError.valuesRequireExclusion(
                missingRows: missingRows,
                invalidRows: invalidRows
            )
        }
        guard observations.count >= 2 else {
            throw SimpleLinearRegressionError.insufficientObservations(required: 2, actual: observations.count)
        }

        var meanX = 0.0
        var meanY = 0.0
        var sumXX = 0.0
        var sumYY = 0.0
        var sumXY = 0.0
        var minimumX = observations[0].x
        var maximumX = observations[0].x
        for (index, observation) in observations.enumerated() {
            let count = Double(index + 1)
            let deltaX = observation.x - meanX
            let deltaY = observation.y - meanY
            meanX += deltaX / count
            meanY += deltaY / count
            sumXX += deltaX * (observation.x - meanX)
            sumYY += deltaY * (observation.y - meanY)
            sumXY += deltaX * (observation.y - meanY)
            minimumX = min(minimumX, observation.x)
            maximumX = max(maximumX, observation.x)
            guard meanX.isFinite, meanY.isFinite, sumXX.isFinite, sumYY.isFinite, sumXY.isFinite else {
                throw SimpleLinearRegressionError.nonFiniteIntermediate
            }
        }
        guard sumXX > 0 else { throw SimpleLinearRegressionError.constantPredictor }

        let slope = sumXY / sumXX
        let intercept = meanY - slope * meanX
        guard slope.isFinite, intercept.isFinite else {
            throw SimpleLinearRegressionError.nonFiniteIntermediate
        }

        var residualSumOfSquares = 0.0
        for observation in observations {
            let fitted = intercept + slope * observation.x
            let residual = observation.y - fitted
            residualSumOfSquares += residual * residual
            guard fitted.isFinite, residual.isFinite, residualSumOfSquares.isFinite else {
                throw SimpleLinearRegressionError.nonFiniteIntermediate
            }
        }

        let rSquared = sumYY > 0 ? 1 - residualSumOfSquares / sumYY : nil
        return SimpleLinearRegressionResult(
            predictorColumnID: predictor.id,
            responseColumnID: response.id,
            totalRows: table.rowIDs.count,
            includedRowIDs: observations.map(\.rowID),
            missingRows: missingRows,
            invalidRows: invalidRows,
            slope: slope,
            intercept: intercept,
            residualSumOfSquares: residualSumOfSquares,
            totalSumOfSquares: sumYY,
            meanPredictor: meanX,
            predictorSumOfSquares: sumXX,
            coefficientOfDetermination: rSquared,
            predictorRange: minimumX ... maximumX
        )
    }

    private static func isInvalid(_ cell: TableCell) -> Bool {
        if case .invalid = cell { true } else { false }
    }
}
