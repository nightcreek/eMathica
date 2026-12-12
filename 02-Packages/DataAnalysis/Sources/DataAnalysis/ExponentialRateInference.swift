import Foundation

public struct ExponentialRateConfidenceInterval: Equatable, Sendable, Codable {
    public let lowerBound: Double
    public let upperBound: Double
    public let confidenceLevel: MeanConfidenceLevel
    public let sampleCount: Int
    public let pointEstimate: Double
    /// True when the Wilson–Hilferty large-degree approximation supplied the chi-square quantile.
    public let isApproximate: Bool

    public var contains: ClosedRange<Double> { lowerBound ... upperBound }

    public func contains(_ value: Double) -> Bool { contains.contains(value) }
}

public extension ExponentialSampleResult {
    /// Rate interval for an iid, uncensored exponential sample under the specified model.
    /// It is undefined when the sample mean or either endpoint is not representable.
    func rateConfidenceInterval(at confidenceLevel: MeanConfidenceLevel) -> ExponentialRateConfidenceInterval? {
        guard sampleCount > 0,
              let mean,
              mean.isFinite, mean > 0 else { return nil }

        let degreesOfFreedom = 2 * Double(sampleCount)
        guard degreesOfFreedom.isFinite, degreesOfFreedom > 0,
              let quantiles = ChiSquareQuantiles.central(
                  degreesOfFreedom: degreesOfFreedom,
                  confidenceLevel: confidenceLevel
              ) else { return nil }

        let pointEstimate = 1 / mean
        let lowerBound = quantiles.lower / degreesOfFreedom / mean
        let upperBound = quantiles.upper / degreesOfFreedom / mean
        guard pointEstimate.isFinite, pointEstimate > 0,
              lowerBound.isFinite, lowerBound > 0,
              upperBound.isFinite, upperBound >= lowerBound else { return nil }
        return ExponentialRateConfidenceInterval(
            lowerBound: lowerBound,
            upperBound: upperBound,
            confidenceLevel: confidenceLevel,
            sampleCount: sampleCount,
            pointEstimate: pointEstimate,
            isApproximate: quantiles.isApproximate
        )
    }
}

struct ChiSquareQuantiles {
    struct Pair {
        let lower: Double
        let upper: Double
        let isApproximate: Bool
    }

    static let wilsonHilfertyShapeThreshold = 10_000_000.0

    static func central(
        degreesOfFreedom: Double,
        confidenceLevel: MeanConfidenceLevel
    ) -> Pair? {
        guard degreesOfFreedom.isFinite, degreesOfFreedom >= 2 else { return nil }
        let tail = (1 - confidenceLevel.probability) / 2
        guard let lower = quantile(tail, degreesOfFreedom: degreesOfFreedom),
              let upper = quantile(1 - tail, degreesOfFreedom: degreesOfFreedom),
              lower.isFinite, upper.isFinite, lower > 0, upper > lower else { return nil }
        return Pair(
            lower: lower,
            upper: upper,
            isApproximate: degreesOfFreedom / 2 > wilsonHilfertyShapeThreshold
        )
    }

    static func quantile(_ probability: Double, degreesOfFreedom: Double) -> Double? {
        guard probability.isFinite, 0 < probability, probability < 1,
              degreesOfFreedom.isFinite, degreesOfFreedom >= 2 else { return nil }

        if degreesOfFreedom / 2 > wilsonHilfertyShapeThreshold {
            let z = probability < 0.5
                ? -normalCriticalValue(forLowerTailProbability: probability)
                : normalCriticalValue(forLowerTailProbability: 1 - probability)
            let base = 1 - 2 / (9 * degreesOfFreedom)
                + z * sqrt(2 / (9 * degreesOfFreedom))
            let result = degreesOfFreedom * base * base * base
            return result.isFinite && result > 0 ? result : nil
        }

        var lower = 0.0
        var upper = degreesOfFreedom + 12 * sqrt(2 * degreesOfFreedom) + 64
        guard upper.isFinite else { return nil }
        while cumulativeProbability(upper, degreesOfFreedom: degreesOfFreedom) < probability {
            upper *= 2
            guard upper.isFinite else { return nil }
        }
        for _ in 0 ..< 96 {
            let midpoint = lower + (upper - lower) / 2
            if cumulativeProbability(midpoint, degreesOfFreedom: degreesOfFreedom) < probability {
                lower = midpoint
            } else {
                upper = midpoint
            }
        }
        let result = lower + (upper - lower) / 2
        return result.isFinite && result > 0 ? result : nil
    }

    static func cumulativeProbability(_ value: Double, degreesOfFreedom: Double) -> Double {
        guard value > 0 else { return 0 }
        let shape = degreesOfFreedom / 2
        let x = value / 2
        return RegularizedGamma.tails(shape: shape, value: x)?.lowerProbability ?? .nan
    }

    private static func normalCriticalValue(forLowerTailProbability probability: Double) -> Double {
        switch probability {
        case ...0.005: 2.575_829_303_548_900_4
        case ...0.025: 1.959_963_984_540_054
        default: 1.644_853_626_951_472_2
        }
    }

}
