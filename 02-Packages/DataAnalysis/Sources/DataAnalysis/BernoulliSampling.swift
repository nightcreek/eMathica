import Foundation

public enum BernoulliDistributionError: Error, Equatable, Sendable {
    case probabilityOutsideUnitInterval
    case negativeSampleCount
}

/// A Bernoulli random variable whose success value is 1 and failure value is 0.
public struct BernoulliDistribution: Equatable, Sendable, Codable {
    public let probabilityOfSuccess: Double

    /// The theoretical mean E[X] for this Bernoulli random variable.
    public var expectedValue: Double { probabilityOfSuccess }

    /// The theoretical variance Var(X) for this Bernoulli random variable.
    public var variance: Double { probabilityOfSuccess * (1 - probabilityOfSuccess) }

    public init(probabilityOfSuccess: Double) throws {
        guard probabilityOfSuccess.isFinite, (0 ... 1).contains(probabilityOfSuccess) else {
            throw BernoulliDistributionError.probabilityOutsideUnitInterval
        }
        self.probabilityOfSuccess = probabilityOfSuccess
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(probabilityOfSuccess: container.decode(Double.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(probabilityOfSuccess)
    }

    fileprivate var threshold53: UInt64 {
        UInt64((probabilityOfSuccess * 9_007_199_254_740_992).rounded(.down))
    }

    public var machineSamplingProbability: Double {
        Double(threshold53) / 9_007_199_254_740_992
    }
}

/// A complete, fixed summary of one seeded Bernoulli sampling run.
public struct ProportionInterval: Equatable, Sendable {
    public let lowerBound: Double
    public let upperBound: Double
    public let confidenceLevel: Double
}

/// Supported two-sided Wilson score confidence levels for Bernoulli proportions.
public enum WilsonConfidenceLevel: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case ninety = "90%"
    case ninetyFive = "95%"
    case ninetyNine = "99%"

    public var id: Self { self }
    public var label: String { rawValue }

    fileprivate var probability: Double {
        switch self {
        case .ninety: 0.90
        case .ninetyFive: 0.95
        case .ninetyNine: 0.99
        }
    }

    fileprivate var zScore: Double {
        switch self {
        case .ninety: 1.644_853_626_951_472_2
        case .ninetyFive: 1.959_963_984_540_054
        case .ninetyNine: 2.575_829_303_548_900_4
        }
    }
}

/// The cumulative success frequency after a fixed prefix of one sampling run.
public struct BernoulliFrequencyPoint: Equatable, Sendable, Codable {
    public let sampleCount: Int
    public let successCount: Int

    public var frequency: Double? {
        guard sampleCount > 0 else { return nil }
        return Double(successCount) / Double(sampleCount)
    }

    public init(sampleCount: Int, successCount: Int) {
        self.sampleCount = sampleCount
        self.successCount = successCount
    }
}

public struct BernoulliSampleResult: Equatable, Sendable {
    public let distribution: BernoulliDistribution
    public let sampleCount: Int
    public let successCount: Int
    public let seed: UInt64
    public let generatorVersion: String
    public let frequencyTrace: [BernoulliFrequencyPoint]

    public var observedSuccessFrequency: Double? {
        guard sampleCount > 0 else { return nil }
        return Double(successCount) / Double(sampleCount)
    }

    /// A Wilson score interval under the iid Bernoulli model; undefined for zero trials.
    public func observedSuccessWilsonInterval(at confidenceLevel: WilsonConfidenceLevel) -> ProportionInterval? {
        guard sampleCount > 0, let frequency = observedSuccessFrequency else { return nil }
        let sampleSize = Double(sampleCount)
        let z = confidenceLevel.zScore
        let zSquared = z * z
        let denominator = 1 + zSquared / sampleSize
        let center = (frequency + zSquared / (2 * sampleSize)) / denominator
        let halfWidth = z * sqrt(
            frequency * (1 - frequency) / sampleSize + zSquared / (4 * sampleSize * sampleSize)
        ) / denominator
        return ProportionInterval(
            lowerBound: max(0, center - halfWidth),
            upperBound: min(1, center + halfWidth),
            confidenceLevel: confidenceLevel.probability
        )
    }

    /// A 95% Wilson score interval retained for source compatibility.
    public var observedSuccessWilson95Interval: ProportionInterval? {
        observedSuccessWilsonInterval(at: .ninetyFive)
    }
}

/// Deterministic, non-cryptographic Bernoulli simulation for reproducible learning experiments.
public enum BernoulliSampler {
    public static let generatorVersion = "SplitMix64-v1 / 53-bit-threshold-v1"

    /// Streams outcomes without retaining the sample array. Cancellation is checked every 4096 draws.
    public static func sample(
        _ distribution: BernoulliDistribution,
        sampleCount: Int,
        seed: UInt64,
        progress: (@Sendable (Int) -> Void)? = nil
    ) async throws -> BernoulliSampleResult {
        guard sampleCount >= 0 else { throw BernoulliDistributionError.negativeSampleCount }

        var generator = SplitMix64(seed: seed)
        var successes = 0
        let threshold = distribution.threshold53
        var frequencyTrace: [BernoulliFrequencyPoint] = []
        var nextCheckpoint = 1
        let progressInterval = max(4096, sampleCount / 100 + (sampleCount % 100 == 0 ? 0 : 1))
        var nextProgressCount = progressInterval
        var lastProgressCount = 0
        progress?(0)

        for index in 0 ..< sampleCount {
            if index.isMultiple(of: 4096) {
                try Task.checkCancellation()
                await Task.yield()
            }
            if (generator.next() >> 11) < threshold {
                successes += 1
            }
            let completedCount = index + 1
            if completedCount >= nextProgressCount {
                progress?(completedCount)
                lastProgressCount = completedCount
                if nextProgressCount <= sampleCount - progressInterval {
                    nextProgressCount += progressInterval
                } else {
                    nextProgressCount = sampleCount
                }
            }
            if completedCount == nextCheckpoint {
                frequencyTrace.append(BernoulliFrequencyPoint(
                    sampleCount: completedCount,
                    successCount: successes
                ))
                if nextCheckpoint <= sampleCount / 2 {
                    nextCheckpoint *= 2
                } else {
                    nextCheckpoint = 0
                }
            }
        }
        if sampleCount > lastProgressCount {
            progress?(sampleCount)
        }
        if sampleCount > 0, frequencyTrace.last?.sampleCount != sampleCount {
            frequencyTrace.append(BernoulliFrequencyPoint(sampleCount: sampleCount, successCount: successes))
        }
        try Task.checkCancellation()

        return BernoulliSampleResult(
            distribution: distribution,
            sampleCount: sampleCount,
            successCount: successes,
            seed: seed,
            generatorVersion: generatorVersion,
            frequencyTrace: frequencyTrace
        )
    }
}

struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) { state = seed }
    init(state: UInt64) { self.state = state }
    var stateValue: UInt64 { state }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return value ^ (value >> 31)
    }
}
