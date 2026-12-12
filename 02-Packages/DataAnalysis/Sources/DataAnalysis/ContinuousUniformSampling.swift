import Foundation

public enum ContinuousUniformSamplingError: Error, Equatable, Sendable {
    case negativeSampleCount
    case resultDoesNotMatchStudy
    case invalidCompletedResult
}

/// Running summary after a fixed prefix of one continuous-uniform simulation.
public struct ContinuousUniformSamplePoint: Equatable, Sendable, Codable {
    public let sampleCount: Int
    public let mean: Double
    public let minimum: Double
    public let maximum: Double

    public init(sampleCount: Int, mean: Double, minimum: Double, maximum: Double) {
        self.sampleCount = sampleCount
        self.mean = mean
        self.minimum = minimum
        self.maximum = maximum
    }
}

/// A bounded-memory summary of a seeded continuous-uniform sampling run.
public struct ContinuousUniformSampleResult: Equatable, Sendable, Codable {
    public static let empiricalHistogramBinCount = 20

    public let distribution: ContinuousUniformDistribution
    public let sampleCount: Int
    public let seed: UInt64
    public let generatorVersion: String
    public let mean: Double?
    public let minimum: Double?
    public let maximum: Double?
    public let populationVariance: Double?
    public let trace: [ContinuousUniformSamplePoint]
    /// Per-bin observed counts; nil only for legacy saved results without this summary.
    public let empiricalHistogramCounts: [Int]?
}

/// Deterministic, non-cryptographic sampling for reproducible distribution learning.
public enum ContinuousUniformSampler {
    public static let generatorVersion = "SplitMix64-v1 / 53-bit-uniform-[0,1)-v1"

    /// Samples on the generator's 53-bit unit grid and keeps only logarithmic prefix summaries.
    public static func sample(
        _ distribution: ContinuousUniformDistribution,
        sampleCount: Int,
        seed: UInt64,
        progress: (@Sendable (Int) -> Void)? = nil
    ) async throws -> ContinuousUniformSampleResult {
        guard sampleCount >= 0 else { throw ContinuousUniformSamplingError.negativeSampleCount }

        let unitScale = 1.0 / 9_007_199_254_740_992.0
        var generator = SplitMix64(seed: seed)
        var mean = 0.0
        var sumSquaredDeviation = 0.0
        var minimum = 0.0
        var maximum = 0.0
        var empiricalHistogramCounts = Array(repeating: 0, count: ContinuousUniformSampleResult.empiricalHistogramBinCount)
        var trace: [ContinuousUniformSamplePoint] = []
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

            let unitValue = Double(generator.next() >> 11) * unitScale
            let value = distribution.lowerBound + distribution.width * unitValue
            empiricalHistogramCounts[empiricalBinIndex(for: value, in: distribution)] += 1
            if index == 0 {
                mean = value
                minimum = value
                maximum = value
            } else {
                let nextCount = Double(index + 1)
                let delta = value - mean
                mean += delta / nextCount
                sumSquaredDeviation += delta * (value - mean)
                minimum = min(minimum, value)
                maximum = max(maximum, value)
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
                trace.append(ContinuousUniformSamplePoint(
                    sampleCount: completedCount,
                    mean: mean,
                    minimum: minimum,
                    maximum: maximum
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
        if sampleCount > 0, trace.last?.sampleCount != sampleCount {
            trace.append(ContinuousUniformSamplePoint(
                sampleCount: sampleCount,
                mean: mean,
                minimum: minimum,
                maximum: maximum
            ))
        }
        try Task.checkCancellation()

        let populationVariance: Double?
        if sampleCount == 0 || !sumSquaredDeviation.isFinite {
            populationVariance = nil
        } else {
            let value = sumSquaredDeviation / Double(sampleCount)
            populationVariance = value.isFinite && value >= 0 ? value : nil
        }

        return ContinuousUniformSampleResult(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            generatorVersion: generatorVersion,
            mean: sampleCount == 0 ? nil : mean,
            minimum: sampleCount == 0 ? nil : minimum,
            maximum: sampleCount == 0 ? nil : maximum,
            populationVariance: populationVariance,
            trace: trace,
            empiricalHistogramCounts: sampleCount == 0 ? nil : empiricalHistogramCounts
        )
    }

    static func empiricalBinIndex(for value: Double, in distribution: ContinuousUniformDistribution) -> Int {
        let relativePosition = (value - distribution.lowerBound) / distribution.width
        let scaledPosition = relativePosition * Double(ContinuousUniformSampleResult.empiricalHistogramBinCount)
        return min(
            ContinuousUniformSampleResult.empiricalHistogramBinCount - 1,
            max(0, Int(scaledPosition.rounded(.down)))
        )
    }
}
