import Foundation

public enum NormalSamplingError: Error, Equatable, Sendable {
    case negativeSampleCount
    case unrepresentableSample
    case resultDoesNotMatchStudy
    case invalidCompletedResult
}
public struct NormalSamplePoint: Equatable, Sendable, Codable {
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

/// A bounded-memory summary of one reproducible normal-distribution simulation.
public struct NormalSampleResult: Equatable, Sendable, Codable {
    public static let histogramBinCount = 20

    public let distribution: NormalDistribution
    public let sampleCount: Int
    public let seed: UInt64
    public let generatorVersion: String
    public let mean: Double?
    public let minimum: Double?
    public let maximum: Double?
    public let populationVariance: Double?
    public let trace: [NormalSamplePoint]
    /// 20 bins over μ±4σ, followed by underflow and overflow tail counts.
    public let histogramCounts: [Int]?
}

public enum NormalSampler {
    public static let generatorVersion = "SplitMix64-v1 / Box-Muller-53bit-v1"
    private static let gridSize = 9_007_199_254_740_992.0

    public static func sample(
        _ distribution: NormalDistribution,
        sampleCount: Int,
        seed: UInt64,
        progress: (@Sendable (Int) -> Void)? = nil
    ) async throws -> NormalSampleResult {
        guard sampleCount >= 0 else { throw NormalSamplingError.negativeSampleCount }

        var generator = SplitMix64(seed: seed)
        var spareStandardNormal: Double?
        var mean = 0.0
        var sumSquaredDeviation = 0.0
        var minimum = 0.0
        var maximum = 0.0
        var histogram = Array(repeating: 0, count: NormalSampleResult.histogramBinCount + 2)
        var trace: [NormalSamplePoint] = []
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

            let standardNormal: Double
            if let spare = spareStandardNormal {
                standardNormal = spare
                spareStandardNormal = nil
            } else {
                // Half-grid offset keeps u1 strictly inside (0, 1), avoiding log(0).
                let u1 = (Double(generator.next() >> 11) + 0.5) / Self.gridSize
                let u2 = Double(generator.next() >> 11) / Self.gridSize
                let radius = sqrt(-2 * log(u1))
                let angle = 2 * Double.pi * u2
                standardNormal = radius * cos(angle)
                spareStandardNormal = radius * sin(angle)
            }
            let value = distribution.mean + distribution.standardDeviation * standardNormal
            guard value.isFinite else { throw NormalSamplingError.unrepresentableSample }
            histogram[histogramBinIndex(for: value, distribution: distribution)] += 1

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
                trace.append(NormalSamplePoint(sampleCount: completedCount, mean: mean, minimum: minimum, maximum: maximum))
                nextCheckpoint = nextCheckpoint <= sampleCount / 2 ? nextCheckpoint * 2 : 0
            }
        }
        if sampleCount > lastProgressCount { progress?(sampleCount) }
        if sampleCount > 0, trace.last?.sampleCount != sampleCount {
            trace.append(NormalSamplePoint(sampleCount: sampleCount, mean: mean, minimum: minimum, maximum: maximum))
        }
        try Task.checkCancellation()

        let variance: Double?
        if sampleCount == 0 || !sumSquaredDeviation.isFinite {
            variance = nil
        } else {
            let candidate = sumSquaredDeviation / Double(sampleCount)
            variance = candidate.isFinite && candidate >= 0 ? candidate : nil
        }
        return NormalSampleResult(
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

    /// Index 0 is below μ−4σ, 1…20 are equal-width interior bins, 21 is above μ+4σ.
    static func histogramBinIndex(for value: Double, distribution: NormalDistribution) -> Int {
        let z = (value - distribution.mean) / distribution.standardDeviation
        if z < -4 { return 0 }
        if z > 4 { return NormalSampleResult.histogramBinCount + 1 }
        let inner = Int(((z + 4) / 8 * Double(NormalSampleResult.histogramBinCount)).rounded(.down))
        return min(NormalSampleResult.histogramBinCount, max(1, inner + 1))
    }
}
