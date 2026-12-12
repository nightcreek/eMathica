import Foundation

public enum NormalDistributionError: Error, Equatable, Sendable {
    case nonFiniteParameters
    case nonPositiveStandardDeviation
    case unrepresentablePeakDensity
    case nonFiniteInterval
    case invalidInterval
}

/// A normal random variable parameterized by its mean and standard deviation.
public struct NormalDistribution: Equatable, Sendable, Codable {
    public let mean: Double
    public let standardDeviation: Double

    public var expectedValue: Double { mean }

    /// Returns nil when the mathematical variance is outside the finite positive Binary64 range.
    public var variance: Double? {
        let result = standardDeviation * standardDeviation
        return result.isFinite && result > 0 ? result : nil
    }

    public var peakDensity: Double { Self.standardNormalPeakDensity / standardDeviation }

    public init(mean: Double, standardDeviation: Double) throws {
        guard mean.isFinite, standardDeviation.isFinite else {
            throw NormalDistributionError.nonFiniteParameters
        }
        guard standardDeviation > 0 else {
            throw NormalDistributionError.nonPositiveStandardDeviation
        }
        guard (Self.standardNormalPeakDensity / standardDeviation).isFinite else {
            throw NormalDistributionError.unrepresentablePeakDensity
        }
        self.mean = mean
        self.standardDeviation = standardDeviation
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            mean: container.decode(Double.self, forKey: .mean),
            standardDeviation: container.decode(Double.self, forKey: .standardDeviation)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(mean, forKey: .mean)
        try container.encode(standardDeviation, forKey: .standardDeviation)
    }

    /// Probability density with respect to the numeric value of X.
    public func probabilityDensity(at value: Double) -> Double {
        guard !value.isNaN else { return .nan }
        let z = standardized(value)
        guard z.isFinite else { return 0 }
        return peakDensity * exp(-0.5 * z * z)
    }

    /// Cumulative probability P(X ≤ value), evaluated with the platform error function.
    public func cumulativeProbability(at value: Double) -> Double {
        guard !value.isNaN else { return .nan }
        if value == -.infinity { return 0 }
        if value == .infinity { return 1 }
        let z = standardized(value)
        return 0.5 * erfc(-z * Self.inverseSquareRootOfTwo)
    }

    /// Probability of a closed interval. End-point inclusion is immaterial for a continuous law.
    public func probability(in interval: ClosedRange<Double>) throws -> Double {
        guard interval.lowerBound.isFinite, interval.upperBound.isFinite else {
            throw NormalDistributionError.nonFiniteInterval
        }
        guard interval.lowerBound <= interval.upperBound else {
            throw NormalDistributionError.invalidInterval
        }

        let lowerZ = standardized(interval.lowerBound)
        let upperZ = standardized(interval.upperBound)
        if lowerZ >= 0 {
            // Subtract survival probabilities to avoid cancellation near one.
            return 0.5 * (erfc(lowerZ * Self.inverseSquareRootOfTwo) - erfc(upperZ * Self.inverseSquareRootOfTwo))
        }
        if upperZ <= 0 {
            return 0.5 * (erfc(-upperZ * Self.inverseSquareRootOfTwo) - erfc(-lowerZ * Self.inverseSquareRootOfTwo))
        }
        return cumulativeProbability(at: interval.upperBound) - cumulativeProbability(at: interval.lowerBound)
    }

    private func standardized(_ value: Double) -> Double {
        (value - mean) / standardDeviation
    }

    private static let standardNormalPeakDensity = 0.398_942_280_401_432_7
    private static let inverseSquareRootOfTwo = 0.707_106_781_186_547_6

    private enum CodingKeys: String, CodingKey {
        case mean
        case standardDeviation
    }
}

/// Persisted normal-distribution definition and its optional bounded sampling summary.
public struct NormalStudy: Equatable, Sendable, Codable {
    public let distribution: NormalDistribution
    public let sampleCount: Int
    public let seed: UInt64
    public let meanConfidenceLevel: NormalMeanConfidenceLevel
    public let result: NormalSampleResult?

    public init(distribution: NormalDistribution) {
        self.distribution = distribution
        self.sampleCount = 1_000
        self.seed = 1
        self.meanConfidenceLevel = .ninetyFive
        self.result = nil
    }

    public init(
        distribution: NormalDistribution,
        sampleCount: Int,
        seed: UInt64,
        meanConfidenceLevel: NormalMeanConfidenceLevel = .ninetyFive
    ) throws {
        try self.init(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            meanConfidenceLevel: meanConfidenceLevel,
            result: nil
        )
    }

    public func completed(with result: NormalSampleResult) throws -> NormalStudy {
        try Self(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            meanConfidenceLevel: meanConfidenceLevel,
            result: result
        )
    }

    public func settingMeanConfidenceLevel(_ confidenceLevel: NormalMeanConfidenceLevel) throws -> NormalStudy {
        try Self(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            meanConfidenceLevel: confidenceLevel,
            result: result
        )
    }

    private init(
        distribution: NormalDistribution,
        sampleCount: Int,
        seed: UInt64,
        meanConfidenceLevel: NormalMeanConfidenceLevel,
        result: NormalSampleResult?
    ) throws {
        guard sampleCount >= 0 else { throw NormalSamplingError.negativeSampleCount }
        if let result {
            guard result.distribution == distribution,
                  result.sampleCount == sampleCount,
                  result.seed == seed,
                  !result.generatorVersion.isEmpty else {
                throw NormalSamplingError.resultDoesNotMatchStudy
            }
            if sampleCount == 0 {
                guard result.mean == nil, result.minimum == nil, result.maximum == nil,
                      result.populationVariance == nil, result.trace.isEmpty,
                      result.histogramCounts == nil else {
                    throw NormalSamplingError.invalidCompletedResult
                }
            } else {
                guard let mean = result.mean, let minimum = result.minimum, let maximum = result.maximum,
                      mean.isFinite, minimum.isFinite, maximum.isFinite,
                      minimum <= mean, mean <= maximum,
                      (result.populationVariance.map { $0.isFinite && $0 >= 0 } ?? true),
                      result.trace.allSatisfy({
                          $0.sampleCount > 0 && $0.sampleCount <= sampleCount &&
                              $0.mean.isFinite && $0.minimum.isFinite && $0.maximum.isFinite &&
                              $0.minimum <= $0.mean && $0.mean <= $0.maximum
                      }),
                      zip(result.trace, result.trace.dropFirst()).allSatisfy({ $0.0.sampleCount < $0.1.sampleCount }),
                      let last = result.trace.last,
                      last.sampleCount == sampleCount,
                      last.mean == mean, last.minimum == minimum, last.maximum == maximum,
                      Self.isValidHistogram(result.histogramCounts, sampleCount: sampleCount) else {
                    throw NormalSamplingError.invalidCompletedResult
                }
            }
        }
        self.distribution = distribution
        self.sampleCount = sampleCount
        self.seed = seed
        self.meanConfidenceLevel = meanConfidenceLevel
        self.result = result
    }

    private static func isValidHistogram(_ counts: [Int]?, sampleCount: Int) -> Bool {
        guard let counts else { return true }
        guard counts.count == NormalSampleResult.histogramBinCount + 2 else { return false }
        var total = 0
        for count in counts {
            guard count >= 0, count <= sampleCount - total else { return false }
            total += count
        }
        return total == sampleCount
    }

    private enum CodingKeys: String, CodingKey {
        case distribution
        case sampleCount
        case seed
        case meanConfidenceLevel
        case result
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            distribution: container.decode(NormalDistribution.self, forKey: .distribution),
            sampleCount: container.decodeIfPresent(Int.self, forKey: .sampleCount) ?? 1_000,
            seed: container.decodeIfPresent(UInt64.self, forKey: .seed) ?? 1,
            meanConfidenceLevel: container.decodeIfPresent(NormalMeanConfidenceLevel.self, forKey: .meanConfidenceLevel) ?? .ninetyFive,
            result: container.decodeIfPresent(NormalSampleResult.self, forKey: .result)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(distribution, forKey: .distribution)
        try container.encode(sampleCount, forKey: .sampleCount)
        try container.encode(seed, forKey: .seed)
        try container.encode(meanConfidenceLevel, forKey: .meanConfidenceLevel)
        try container.encodeIfPresent(result, forKey: .result)
    }
}
