import Foundation

public enum PearsonCorrelationInferenceError: Error, Equatable, Sendable {
    case insufficientObservations(required: Int, actual: Int)
    case undefinedCorrelation
    case perfectSampleCorrelation
    case unrepresentableInterval
}

public struct PearsonCorrelationConfidenceInterval: Equatable, Sendable {
    public let lowerBound: Double
    public let upperBound: Double
    public let confidenceLevel: MeanConfidenceLevel
    public let validRows: Int
    public let fisherZStandardError: Double
}

public enum PearsonCorrelationInference {
    /// Fisher's z interval under independent sampling from a bivariate normal population.
    /// This approximation requires at least four complete pairs and a non-perfect sample r.
    public static func confidenceInterval(
        for summary: PearsonCorrelationSummary,
        at confidenceLevel: MeanConfidenceLevel
    ) throws -> PearsonCorrelationConfidenceInterval {
        guard summary.validRows >= 4 else {
            throw PearsonCorrelationInferenceError.insufficientObservations(
                required: 4,
                actual: summary.validRows
            )
        }
        guard let coefficient = summary.coefficient else {
            throw PearsonCorrelationInferenceError.undefinedCorrelation
        }
        guard abs(coefficient) < 1 else {
            throw PearsonCorrelationInferenceError.perfectSampleCorrelation
        }

        let fisherZ = 0.5 * (log1p(coefficient) - log1p(-coefficient))
        let standardError = 1 / sqrt(Double(summary.validRows - 3))
        let halfWidth = confidenceLevel.normalCriticalValue * standardError
        let lowerBound = tanh(fisherZ - halfWidth)
        let upperBound = tanh(fisherZ + halfWidth)
        guard fisherZ.isFinite,
              standardError.isFinite, standardError > 0,
              halfWidth.isFinite,
              lowerBound.isFinite, upperBound.isFinite,
              lowerBound >= -1, upperBound <= 1,
              lowerBound <= upperBound else {
            throw PearsonCorrelationInferenceError.unrepresentableInterval
        }

        return PearsonCorrelationConfidenceInterval(
            lowerBound: lowerBound,
            upperBound: upperBound,
            confidenceLevel: confidenceLevel,
            validRows: summary.validRows,
            fisherZStandardError: standardError
        )
    }
}
