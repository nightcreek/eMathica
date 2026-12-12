import Foundation

public enum ExponentialDistributionError: Error, Equatable, Sendable {
    case nonFiniteRate
    case nonPositiveRate
    case nonFiniteInterval
    case invalidInterval
}

/// Exponential random variable parameterized by its positive rate λ.
public struct ExponentialDistribution: Equatable, Sendable, Codable {
    public let rate: Double

    /// Returns nil when 1/λ is not representable as a finite Binary64 value.
    public var expectedValue: Double? {
        let value = 1 / rate
        return value.isFinite && value > 0 ? value : nil
    }

    /// Returns nil when 1/λ² is not representable as a finite Binary64 value.
    public var variance: Double? {
        let reciprocal = 1 / rate
        guard reciprocal.isFinite, reciprocal > 0 else { return nil }
        let value = reciprocal * reciprocal
        return value.isFinite && value > 0 ? value : nil
    }

    public init(rate: Double) throws {
        guard rate.isFinite else { throw ExponentialDistributionError.nonFiniteRate }
        guard rate > 0 else { throw ExponentialDistributionError.nonPositiveRate }
        self.rate = rate
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(rate: container.decode(Double.self, forKey: .rate))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rate, forKey: .rate)
    }

    /// Density with respect to the numeric value of X; the density is zero below support.
    public func probabilityDensity(at value: Double) -> Double {
        guard !value.isNaN else { return .nan }
        guard value >= 0 else { return 0 }
        return rate * exp(-rate * value)
    }

    /// Cumulative probability P(X ≤ x), evaluated stably near zero.
    public func cumulativeProbability(at value: Double) -> Double {
        guard !value.isNaN else { return .nan }
        guard value > 0 else { return 0 }
        return -expm1(-rate * value)
    }

    /// Probability of a closed interval. The law is continuous, so endpoint inclusion has no effect.
    public func probability(in interval: ClosedRange<Double>) throws -> Double {
        guard interval.lowerBound.isFinite, interval.upperBound.isFinite else {
            throw ExponentialDistributionError.nonFiniteInterval
        }
        guard interval.lowerBound <= interval.upperBound else {
            throw ExponentialDistributionError.invalidInterval
        }
        let lower = max(0, interval.lowerBound)
        let upper = max(0, interval.upperBound)
        guard lower < upper else { return 0 }
        let lowerSurvival = exp(-rate * lower)
        return lowerSurvival * -expm1(-rate * (upper - lower))
    }

    private enum CodingKeys: String, CodingKey { case rate }
}

/// Saved author definition for an exponential-distribution exploration.
public struct ExponentialStudy: Equatable, Sendable, Codable {
    public let distribution: ExponentialDistribution
    public let sampleCount: Int
    public let seed: UInt64
    public let rateConfidenceLevel: MeanConfidenceLevel
    public let result: ExponentialSampleResult?

    public init(
        distribution: ExponentialDistribution,
        sampleCount: Int = 1_000,
        seed: UInt64 = 1,
        rateConfidenceLevel: MeanConfidenceLevel = .ninetyFive
    ) throws {
        try self.init(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            rateConfidenceLevel: rateConfidenceLevel,
            result: nil
        )
    }

    public func completed(with result: ExponentialSampleResult) throws -> ExponentialStudy {
        try Self(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            rateConfidenceLevel: rateConfidenceLevel,
            result: result
        )
    }

    public func settingRateConfidenceLevel(_ level: MeanConfidenceLevel) throws -> ExponentialStudy {
        try Self(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            rateConfidenceLevel: level,
            result: result
        )
    }

    private init(
        distribution: ExponentialDistribution,
        sampleCount: Int,
        seed: UInt64,
        rateConfidenceLevel: MeanConfidenceLevel,
        result: ExponentialSampleResult?
    ) throws {
        guard sampleCount >= 0 else { throw ExponentialSamplingError.negativeSampleCount }
        if let result {
            guard result.distribution == distribution,
                  result.sampleCount == sampleCount,
                  result.seed == seed,
                  !result.generatorVersion.isEmpty else {
                throw ExponentialSamplingError.resultDoesNotMatchStudy
            }
            if sampleCount == 0 {
                guard result.mean == nil, result.minimum == nil, result.maximum == nil,
                      result.populationVariance == nil, result.trace.isEmpty, result.histogramCounts == nil else {
                    throw ExponentialSamplingError.invalidCompletedResult
                }
            } else {
                guard let mean = result.mean, let minimum = result.minimum, let maximum = result.maximum,
                      mean.isFinite, minimum.isFinite, maximum.isFinite,
                      minimum >= 0, minimum <= mean, mean <= maximum,
                      result.populationVariance.map({ $0.isFinite && $0 >= 0 }) ?? true,
                      result.trace.allSatisfy({
                          $0.sampleCount > 0 && $0.sampleCount <= sampleCount &&
                              $0.mean.isFinite && $0.minimum.isFinite && $0.maximum.isFinite &&
                              $0.minimum >= 0 && $0.minimum <= $0.mean && $0.mean <= $0.maximum
                      }),
                      zip(result.trace, result.trace.dropFirst()).allSatisfy({ $0.0.sampleCount < $0.1.sampleCount }),
                      let last = result.trace.last,
                      last.sampleCount == sampleCount,
                      last.mean == mean, last.minimum == minimum, last.maximum == maximum,
                      Self.isValidHistogram(result.histogramCounts, sampleCount: sampleCount) else {
                    throw ExponentialSamplingError.invalidCompletedResult
                }
            }
        }
        self.distribution = distribution
        self.sampleCount = sampleCount
        self.seed = seed
        self.rateConfidenceLevel = rateConfidenceLevel
        self.result = result
    }

    private static func isValidHistogram(_ counts: [Int]?, sampleCount: Int) -> Bool {
        guard let counts else { return true }
        guard counts.count == ExponentialSampleResult.histogramBinCount + 1 else { return false }
        var total = 0
        for count in counts {
            guard count >= 0, count <= sampleCount - total else { return false }
            total += count
        }
        return total == sampleCount
    }

    private enum CodingKeys: String, CodingKey { case distribution, sampleCount, seed, rateConfidenceLevel, result }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            distribution: container.decode(ExponentialDistribution.self, forKey: .distribution),
            sampleCount: container.decodeIfPresent(Int.self, forKey: .sampleCount) ?? 1_000,
            seed: container.decodeIfPresent(UInt64.self, forKey: .seed) ?? 1,
            rateConfidenceLevel: container.decodeIfPresent(MeanConfidenceLevel.self, forKey: .rateConfidenceLevel) ?? .ninetyFive,
            result: container.decodeIfPresent(ExponentialSampleResult.self, forKey: .result)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(distribution, forKey: .distribution)
        try container.encode(sampleCount, forKey: .sampleCount)
        try container.encode(seed, forKey: .seed)
        try container.encode(rateConfidenceLevel, forKey: .rateConfidenceLevel)
        try container.encodeIfPresent(result, forKey: .result)
    }
}
