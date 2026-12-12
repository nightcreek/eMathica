import Foundation

public enum SimpleLinearRegressionInferenceError: Error, Equatable, Sendable {
    case insufficientObservations(required: Int, actual: Int)
    case zeroResidualVariance
    case nonFinitePredictor
    case unrepresentableInterval
}

public struct SimpleLinearRegressionInterval: Equatable, Sendable {
    public let estimate: Double
    public let standardError: Double
    public let lowerBound: Double
    public let upperBound: Double

    public var contains: ClosedRange<Double> { lowerBound ... upperBound }

    public func contains(_ value: Double) -> Bool {
        contains.contains(value)
    }
}

/// Pointwise Student t intervals for a simple linear regression under iid,
/// normally distributed errors with constant variance.
public struct SimpleLinearRegressionConfidenceIntervals: Equatable, Sendable {
    public let confidenceLevel: NormalMeanConfidenceLevel
    public let degreesOfFreedom: Int
    public let slope: SimpleLinearRegressionInterval
    public let meanResponse: SimpleLinearRegressionInterval
    public let newObservation: SimpleLinearRegressionInterval
    public let predictorValue: Double
}

public enum SimpleLinearRegressionInference {
    /// Computes separate pointwise intervals for the slope, mean response at x,
    /// and one new response at x. These are not simultaneous bands.
    public static func confidenceIntervals(
        for fit: SimpleLinearRegressionResult,
        predictor: Double,
        at confidenceLevel: NormalMeanConfidenceLevel
    ) throws -> SimpleLinearRegressionConfidenceIntervals {
        let sampleCount = fit.includedRows
        guard sampleCount >= 3 else {
            throw SimpleLinearRegressionInferenceError.insufficientObservations(
                required: 3,
                actual: sampleCount
            )
        }
        guard predictor.isFinite else {
            throw SimpleLinearRegressionInferenceError.nonFinitePredictor
        }
        guard fit.residualSumOfSquares > 0 else {
            throw SimpleLinearRegressionInferenceError.zeroResidualVariance
        }

        let degreesOfFreedom = sampleCount - 2
        let residualVariance = fit.residualSumOfSquares / Double(degreesOfFreedom)
        let residualStandardDeviation = sqrt(residualVariance)
        let predictorOffset = predictor - fit.meanPredictor
        let normalizedOffsetSquared = predictorOffset * predictorOffset / fit.predictorSumOfSquares
        let meanResponseFactor = 1 / Double(sampleCount) + normalizedOffsetSquared
        let predictionFactor = 1 + meanResponseFactor
        let slopeStandardError = residualStandardDeviation / sqrt(fit.predictorSumOfSquares)
        let meanResponseStandardError = residualStandardDeviation * sqrt(meanResponseFactor)
        let predictionStandardError = residualStandardDeviation * sqrt(predictionFactor)
        let predictedResponse = try fit.predict(responseFor: predictor)
        let criticalValue = try StudentTDistribution(degreesOfFreedom: degreesOfFreedom)
            .criticalValue(for: confidenceLevel)

        let intervals = (
            slope: interval(estimate: fit.slope, standardError: slopeStandardError, criticalValue: criticalValue),
            mean: interval(
                estimate: predictedResponse,
                standardError: meanResponseStandardError,
                criticalValue: criticalValue
            ),
            prediction: interval(
                estimate: predictedResponse,
                standardError: predictionStandardError,
                criticalValue: criticalValue
            )
        )
        guard let slopeInterval = intervals.slope,
              let meanResponseInterval = intervals.mean,
              let newObservationInterval = intervals.prediction else {
            throw SimpleLinearRegressionInferenceError.unrepresentableInterval
        }

        return SimpleLinearRegressionConfidenceIntervals(
            confidenceLevel: confidenceLevel,
            degreesOfFreedom: degreesOfFreedom,
            slope: slopeInterval,
            meanResponse: meanResponseInterval,
            newObservation: newObservationInterval,
            predictorValue: predictor
        )
    }

    private static func interval(
        estimate: Double,
        standardError: Double,
        criticalValue: Double
    ) -> SimpleLinearRegressionInterval? {
        let halfWidth = standardError * criticalValue
        let lowerBound = estimate - halfWidth
        let upperBound = estimate + halfWidth
        guard estimate.isFinite, standardError.isFinite, standardError > 0,
              halfWidth.isFinite, lowerBound.isFinite, upperBound.isFinite else {
            return nil
        }
        return SimpleLinearRegressionInterval(
            estimate: estimate,
            standardError: standardError,
            lowerBound: lowerBound,
            upperBound: upperBound
        )
    }
}
