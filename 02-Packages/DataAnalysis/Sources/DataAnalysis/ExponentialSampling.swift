import Foundation

public enum ExponentialSamplingError: Error, Equatable, Sendable {
    case negativeSampleCount
    case unrepresentableSample
    case resultDoesNotMatchStudy
    case invalidCompletedResult
}

public struct ExponentialSamplePoint: Equatable, Sendable, Codable {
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

/// Bounded-memory summary of one reproducible exponential sampling run.
public struct ExponentialSampleResult: Equatable, Sendable, Codable {
    public static let histogramBinCount = 20

    public let distribution: ExponentialDistribution
    public let sampleCount: Int
    public let seed: UInt64
    public let generatorVersion: String
    public let mean: Double?
    public let minimum: Double?
    public let maximum: Double?
    public let populationVariance: Double?
    public let trace: [ExponentialSamplePoint]
    /// Twenty bins over 0...8/λ and a final right-tail count.
    public let histogramCounts: [Int]?
}

/// Deterministic non-cryptographic inverse-transform sampler.
public enum ExponentialSampler {
    public static let generatorVersion = "SplitMix64-v1 / inverse-CDF-53bit-v1"
    private static let gridSize = 9_007_199_254_740_992.0

    public static func sample(
        _ distribution: ExponentialDistribution,
        sampleCount: Int,
        seed: UInt64,
        progress: (@Sendable (Int) -> Void)? = nil
    ) async throws -> ExponentialSampleResult {
        guard sampleCount >= 0 else { throw ExponentialSamplingError.negativeSampleCount }

        var generator = SplitMix64(seed: seed)
        var mean = 0.0
        var sumSquaredDeviation = 0.0
        var minimum = 0.0
        var maximum = 0.0
        var histogram = Array(repeating: 0, count: ExponentialSampleResult.histogramBinCount + 1)
        var trace: [ExponentialSamplePoint] = []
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

            // Half-grid offset keeps U strictly between zero and one, so -log1p(-U) is finite.
            let unit = (Double(generator.next() >> 11) + 0.5) / Self.gridSize
            let value = -log1p(-unit) / distribution.rate
            guard value.isFinite, value >= 0 else { throw ExponentialSamplingError.unrepresentableSample }
            histogram[histogramBinIndex(for: value, rate: distribution.rate)] += 1

            if index == 0 {
                mean = value
                minimum = value
                maximum = value
            } else {
                let count = Double(index + 1)
                let delta = value - mean
                mean += delta / count
                sumSquaredDeviation += delta * (value - mean)
                minimum = min(minimum, value)
                maximum = max(maximum, value)
            }

            let completedCount = index + 1
            if completedCount >= nextProgressCount {
                progress?(completedCount)
                lastProgressCount = completedCount
                nextProgressCount = nextProgressCount <= sampleCount - progressInterval
                    ? nextProgressCount + progressInterval
                    : sampleCount
            }
            if completedCount == nextCheckpoint {
                trace.append(ExponentialSamplePoint(sampleCount: completedCount, mean: mean, minimum: minimum, maximum: maximum))
                nextCheckpoint = nextCheckpoint <= sampleCount / 2 ? nextCheckpoint * 2 : 0
            }
        }
        if sampleCount > lastProgressCount { progress?(sampleCount) }
        if sampleCount > 0, trace.last?.sampleCount != sampleCount {
            trace.append(ExponentialSamplePoint(sampleCount: sampleCount, mean: mean, minimum: minimum, maximum: maximum))
        }
        try Task.checkCancellation()

        let variance: Double?
        if sampleCount == 0 || !sumSquaredDeviation.isFinite {
            variance = nil
        } else {
            let candidate = sumSquaredDeviation / Double(sampleCount)
            variance = candidate.isFinite && candidate >= 0 ? candidate : nil
        }
        return ExponentialSampleResult(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            generatorVersion: generatorVersion,
            mean: sampleCount == 0 ? nil : mean,
            minimum: sampleCount == 0 ? nil : minimum,
            maximum: sampleCount == 0 ? nil : maximum,
            populationVariance: variance,
            trace: trace,
            histogramCounts: sampleCount == 0 ? nil : histogram
        )
    }

    /// Index 0...19 cover equal-width intervals over 0...8/λ; index 20 is the right tail.
    static func histogramBinIndex(for value: Double, rate: Double) -> Int {
        let scaled = value * rate
        guard scaled < 8 else { return ExponentialSampleResult.histogramBinCount }
        let index = Int((scaled / 8 * Double(ExponentialSampleResult.histogramBinCount)).rounded(.down))
        return min(ExponentialSampleResult.histogramBinCount - 1, max(0, index))
    }
}
