import Foundation

public enum SampleMeanInferenceError: Error, Equatable, Sendable {
    case insufficientObservations(required: Int, actual: Int)
    case zeroVariance
    case unrepresentableInterval
}

public struct SampleMeanConfidenceInterval: Equatable, Sendable {
    public let lowerBound: Double
    public let upperBound: Double
    public let confidenceLevel: NormalMeanConfidenceLevel
    public let degreesOfFreedom: Int
    public let standardError: Double

    public var contains: ClosedRange<Double> { lowerBound ... upperBound }

    public func contains(_ value: Double) -> Bool {
        contains.contains(value)
    }
}

public enum SampleMeanInference {
    /// Constructs a two-sided Student t interval for the mean of iid normal observations
    /// with unknown variance, using the valid-row summary produced for the selected sample.
    public static func confidenceInterval(
        for summary: NumericSummary,
        at confidenceLevel: NormalMeanConfidenceLevel
    ) throws -> SampleMeanConfidenceInterval {
        guard summary.validRows >= 2 else {
            throw SampleMeanInferenceError.insufficientObservations(required: 2, actual: summary.validRows)
        }
        guard summary.variance > 0 else { throw SampleMeanInferenceError.zeroVariance }

        let count = Double(summary.validRows)
        let standardDeviation = sqrt(summary.variance)
        let populationToSampleCorrection = summary.varianceConvention == .population
            ? sqrt(count / (count - 1))
            : 1
        let standardError = (standardDeviation / sqrt(count)) * populationToSampleCorrection
        guard standardError.isFinite, standardError > 0 else {
            throw SampleMeanInferenceError.unrepresentableInterval
        }

        let tDistribution = try StudentTDistribution(degreesOfFreedom: summary.validRows - 1)
        let halfWidth = tDistribution.criticalValue(for: confidenceLevel) * standardError
        let lowerBound = summary.mean - halfWidth
        let upperBound = summary.mean + halfWidth
        guard halfWidth.isFinite, lowerBound.isFinite, upperBound.isFinite else {
            throw SampleMeanInferenceError.unrepresentableInterval
        }
        return SampleMeanConfidenceInterval(
            lowerBound: lowerBound,
            upperBound: upperBound,
            confidenceLevel: confidenceLevel,
            degreesOfFreedom: summary.validRows - 1,
            standardError: standardError
        )
    }
}
