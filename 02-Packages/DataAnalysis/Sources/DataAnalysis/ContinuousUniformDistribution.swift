import Foundation

public enum ContinuousUniformDistributionError: Error, Equatable, Sendable {
    case nonFiniteBounds
    case invalidBounds
    case unrepresentableWidth
    case nonFiniteInterval
}

/// A continuous uniform random variable on the closed support [lowerBound, upperBound].
/// Endpoint inclusion does not change interval probabilities for a continuous law.
public struct ContinuousUniformDistribution: Equatable, Sendable, Codable {
    public let lowerBound: Double
    public let upperBound: Double

    public var width: Double { upperBound - lowerBound }
    public var expectedValue: Double { lowerBound / 2 + upperBound / 2 }
    public var variance: Double? {
        let squaredWidth = width * width
        guard squaredWidth.isFinite, squaredWidth > 0 else { return nil }
        let result = squaredWidth / 12
        guard result.isFinite, result > 0 else { return nil }
        return result
    }
    public var density: Double { 1 / width }

    public init(lowerBound: Double, upperBound: Double) throws {
        guard lowerBound.isFinite, upperBound.isFinite else {
            throw ContinuousUniformDistributionError.nonFiniteBounds
        }
        guard lowerBound < upperBound else {
            throw ContinuousUniformDistributionError.invalidBounds
        }
        let width = upperBound - lowerBound
        guard width.isFinite, width > 0, (1 / width).isFinite else {
            throw ContinuousUniformDistributionError.unrepresentableWidth
        }
        self.lowerBound = lowerBound
        self.upperBound = upperBound
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            lowerBound: container.decode(Double.self, forKey: .lowerBound),
            upperBound: container.decode(Double.self, forKey: .upperBound)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(lowerBound, forKey: .lowerBound)
        try container.encode(upperBound, forKey: .upperBound)
    }

    /// Conventional density on the support; values outside it have density zero.
    public func probabilityDensity(at value: Double) -> Double {
        guard value.isFinite, lowerBound <= value, value <= upperBound else { return 0 }
        return density
    }

    public func cumulativeProbability(at value: Double) -> Double {
        guard !value.isNaN else { return .nan }
        if value <= lowerBound { return 0 }
        if value >= upperBound { return 1 }
        return (value - lowerBound) / width
    }

    /// Probability of an interval, intersected with the distribution support.
    public func probability(in interval: ClosedRange<Double>) throws -> Double {
        guard interval.lowerBound.isFinite, interval.upperBound.isFinite else {
            throw ContinuousUniformDistributionError.nonFiniteInterval
        }
        guard interval.lowerBound <= interval.upperBound else {
            throw ContinuousUniformDistributionError.invalidBounds
        }
        let intersectionLower = max(lowerBound, interval.lowerBound)
        let intersectionUpper = min(upperBound, interval.upperBound)
        guard intersectionLower < intersectionUpper else { return 0 }
        return (intersectionUpper - intersectionLower) / width
    }

    private enum CodingKeys: String, CodingKey {
        case lowerBound
        case upperBound
    }
}

/// Persisted author definition for a continuous-uniform distribution exploration.
public struct ContinuousUniformStudy: Equatable, Sendable, Codable {
    public let distribution: ContinuousUniformDistribution
    public let sampleCount: Int
    public let seed: UInt64
    public let result: ContinuousUniformSampleResult?

    public init(distribution: ContinuousUniformDistribution, sampleCount: Int = 1_000, seed: UInt64 = 1) throws {
        try self.init(distribution: distribution, sampleCount: sampleCount, seed: seed, result: nil)
    }

    public func completed(with result: ContinuousUniformSampleResult) throws -> ContinuousUniformStudy {
        try Self(distribution: distribution, sampleCount: sampleCount, seed: seed, result: result)
    }

    private init(
        distribution: ContinuousUniformDistribution,
        sampleCount: Int,
        seed: UInt64,
        result: ContinuousUniformSampleResult?
    ) throws {
        guard sampleCount >= 0 else { throw ContinuousUniformSamplingError.negativeSampleCount }
        if let result {
            guard result.distribution == distribution,
                  result.sampleCount == sampleCount,
                  result.seed == seed,
                  !result.generatorVersion.isEmpty else {
                throw ContinuousUniformSamplingError.resultDoesNotMatchStudy
            }
            if sampleCount == 0 {
                guard result.mean == nil, result.minimum == nil, result.maximum == nil,
                      result.populationVariance == nil, result.trace.isEmpty,
                      result.empiricalHistogramCounts == nil else {
                    throw ContinuousUniformSamplingError.invalidCompletedResult
                }
            } else {
                guard let mean = result.mean, let minimum = result.minimum, let maximum = result.maximum,
                      mean.isFinite, minimum.isFinite, maximum.isFinite,
                      distribution.lowerBound <= minimum, minimum <= mean, mean <= maximum,
                      maximum <= distribution.upperBound,
                      (result.populationVariance.map { $0.isFinite && $0 >= 0 } ?? true),
                      result.trace.allSatisfy({
                          $0.sampleCount > 0 && $0.sampleCount <= sampleCount &&
                              $0.mean.isFinite && $0.minimum.isFinite && $0.maximum.isFinite &&
                              distribution.lowerBound <= $0.minimum && $0.minimum <= $0.mean &&
                              $0.mean <= $0.maximum && $0.maximum <= distribution.upperBound
                      }),
                      zip(result.trace, result.trace.dropFirst()).allSatisfy({
                          $0.0.sampleCount < $0.1.sampleCount
                      }),
                      let last = result.trace.last,
                      last.sampleCount == sampleCount,
                      last.mean == mean, last.minimum == minimum, last.maximum == maximum,
                      Self.isValidHistogram(result.empiricalHistogramCounts, sampleCount: sampleCount) else {
                    throw ContinuousUniformSamplingError.invalidCompletedResult
                }
            }
        }
        self.distribution = distribution
        self.sampleCount = sampleCount
        self.seed = seed
        self.result = result
    }

    private static func isValidHistogram(_ counts: [Int]?, sampleCount: Int) -> Bool {
        guard let counts else { return true }
        guard counts.count == ContinuousUniformSampleResult.empiricalHistogramBinCount else { return false }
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
        case result
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            distribution: container.decode(ContinuousUniformDistribution.self, forKey: .distribution),
            sampleCount: container.decodeIfPresent(Int.self, forKey: .sampleCount) ?? 1_000,
            seed: container.decodeIfPresent(UInt64.self, forKey: .seed) ?? 1,
            result: container.decodeIfPresent(ContinuousUniformSampleResult.self, forKey: .result)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(distribution, forKey: .distribution)
        try container.encode(sampleCount, forKey: .sampleCount)
        try container.encode(seed, forKey: .seed)
        try container.encodeIfPresent(result, forKey: .result)
    }
}
