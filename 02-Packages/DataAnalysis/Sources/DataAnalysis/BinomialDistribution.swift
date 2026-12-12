import Foundation

public enum BinomialDistributionError: Error, Equatable, Sendable {
    case negativeTrialCount
    case probabilityOutsideUnitInterval
    case numericalFailure
}

/// The success count from `trialCount` iid Bernoulli trials with a shared success probability.
public struct BinomialDistribution: Equatable, Sendable, Codable {
    public let trialCount: Int
    public let probabilityOfSuccess: Double

    public var expectedValue: Double {
        Double(trialCount) * probabilityOfSuccess
    }

    public var variance: Double {
        expectedValue * (1 - probabilityOfSuccess)
    }

    public init(trialCount: Int, probabilityOfSuccess: Double) throws {
        guard trialCount >= 0 else { throw BinomialDistributionError.negativeTrialCount }
        guard probabilityOfSuccess.isFinite, (0 ... 1).contains(probabilityOfSuccess) else {
            throw BinomialDistributionError.probabilityOutsideUnitInterval
        }
        self.trialCount = trialCount
        self.probabilityOfSuccess = probabilityOfSuccess
    }

    private enum CodingKeys: String, CodingKey { case trialCount, probabilityOfSuccess }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            trialCount: container.decode(Int.self, forKey: .trialCount),
            probabilityOfSuccess: container.decode(Double.self, forKey: .probabilityOfSuccess)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(trialCount, forKey: .trialCount)
        try container.encode(probabilityOfSuccess, forKey: .probabilityOfSuccess)
    }

    /// Log probability mass for an exact success count; `-infinity` represents zero mass.
    public func logProbabilityMass(at successes: Int) -> Double {
        guard (0 ... trialCount).contains(successes) else { return -.infinity }

        let probability = probabilityOfSuccess
        if probability == 0 { return successes == 0 ? 0 : -.infinity }
        if probability == 1 { return successes == trialCount ? 0 : -.infinity }

        let failures = trialCount - successes
        let logCombination = Self.logFactorial(trialCount)
            - Self.logFactorial(successes)
            - Self.logFactorial(failures)
        return logCombination
            + Double(successes) * log(probability)
            + Double(failures) * log1p(-probability)
    }

    /// Probability mass for an exact success count. Very small values may underflow to zero;
    /// `logProbabilityMass(at:)` retains their finite log probability when available.
    public func probabilityMass(at successes: Int) -> Double {
        guard (0 ... trialCount).contains(successes) else { return 0 }
        if probabilityOfSuccess == 0 { return successes == 0 ? 1 : 0 }
        if probabilityOfSuccess == 1 { return successes == trialCount ? 1 : 0 }
        if trialCount <= 256 {
            let failures = trialCount - successes
            return Self.binomialCoefficient(trialCount, choose: successes)
                * pow(probabilityOfSuccess, Double(successes))
                * pow(1 - probabilityOfSuccess, Double(failures))
        }
        return exp(logProbabilityMass(at: successes))
    }

    /// Returns P(K ≤ successes); values below or above the support map to zero or one.
    public func cumulativeProbability(atOrBelow successes: Int) throws -> Double {
        exp(try logCumulativeProbability(atOrBelow: successes))
    }

    /// Returns log(P(K ≤ successes)), retaining finite lower-tail values when the CDF underflows.
    public func logCumulativeProbability(atOrBelow successes: Int) throws -> Double {
        guard successes >= 0 else { return -.infinity }
        guard successes < trialCount else { return 0 }
        if probabilityOfSuccess == 0 { return 0 }
        if probabilityOfSuccess == 1 { return -.infinity }

        let upperTailThreshold = (Double(successes) + 2) / (Double(trialCount) + 3)
        let result: RegularizedBetaResult?
        if probabilityOfSuccess > upperTailThreshold {
            result = RegularizedBeta.logLowerTail(
                shapeA: Double(trialCount - successes),
                shapeB: Double(successes) + 1,
                value: 1 - probabilityOfSuccess
            )
        } else {
            guard let upperTail = RegularizedBeta.logLowerTail(
                shapeA: Double(successes) + 1,
                shapeB: Double(trialCount - successes),
                value: probabilityOfSuccess
            ), upperTail.converged, upperTail.logLowerProbability < 0 else {
                throw BinomialDistributionError.numericalFailure
            }
            return log1p(-exp(upperTail.logLowerProbability))
        }
        guard let result, result.converged,
              !result.logLowerProbability.isNaN, result.logLowerProbability <= 1e-12 else {
            throw BinomialDistributionError.numericalFailure
        }
        return min(0, result.logLowerProbability)
    }

    private static func binomialCoefficient(_ trialCount: Int, choose successes: Int) -> Double {
        let factorCount = min(successes, trialCount - successes)
        guard factorCount > 0 else { return 1 }
        return (1 ... factorCount).reduce(1) { partial, index in
            partial * Double(trialCount - factorCount + index) / Double(index)
        }
    }

    private static func logFactorial(_ value: Int) -> Double {
        if value < 2 { return 0 }
        if value <= 256 {
            return (2 ... value).reduce(0) { $0 + log(Double($1)) }
        }
        return logGamma(Double(value) + 1)
    }

    // Lanczos approximation, g = 7. It keeps evaluation constant-time as the support grows.
    private static func logGamma(_ value: Double) -> Double {
        let coefficients = [
            0.999_999_999_999_809_93,
            676.520_368_121_885_1,
            -1_259.139_216_722_402_8,
            771.323_428_777_653_13,
            -176.615_029_162_140_59,
            12.507_343_278_686_905,
            -0.138_571_095_265_720_12,
            9.984_369_578_019_571_6e-6,
            1.505_632_735_149_311_6e-7,
        ]
        let shifted = value - 1
        var sum = coefficients[0]
        for index in 1 ..< coefficients.count {
            sum += coefficients[index] / (shifted + Double(index))
        }
        let t = shifted + 7.5
        return 0.918_938_533_204_672_7
            + (shifted + 0.5) * log(t)
            - t
            + log(sum)
    }
}
