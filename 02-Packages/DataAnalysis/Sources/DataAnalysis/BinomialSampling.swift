import Foundation

public enum BinomialSamplingError: Error, Equatable, Sendable {
    case negativeSampleCount
    case resultDoesNotMatchStudy
    case incompleteResultRecord
    case invalidSummary
}

public struct BinomialMeanPoint: Equatable, Sendable, Codable {
    public let sampleCount: Int
    public let mean: Double

    public init(sampleCount: Int, mean: Double) {
        self.sampleCount = sampleCount
        self.mean = mean
    }
}

/// Observed frequencies for at most 61 consecutive success counts.
public struct BinomialSampleHistogram: Equatable, Sendable, Codable {
    public let firstSuccessCount: Int
    public let counts: [Int]
    public let samplesBelowWindow: Int
    public let samplesAboveWindow: Int

    public init(
        firstSuccessCount: Int,
        counts: [Int],
        samplesBelowWindow: Int,
        samplesAboveWindow: Int
    ) {
        self.firstSuccessCount = firstSuccessCount
        self.counts = counts
        self.samplesBelowWindow = samplesBelowWindow
        self.samplesAboveWindow = samplesAboveWindow
    }
}

/// Bounded-memory empirical moments from repeated Binomial observations.
public struct BinomialSampleSummary: Equatable, Sendable, Codable {
    public let sampleCount: Int
    public let mean: Double
    public let populationVariance: Double
    public let minimum: Int
    public let maximum: Int
    public let histogram: BinomialSampleHistogram?
    public let meanTrace: [BinomialMeanPoint]
}

public struct BinomialSampleResult: Equatable, Sendable {
    public let distribution: BinomialDistribution
    public let sampleCount: Int
    public let seed: UInt64
    public let generatorVersion: String
    public let summary: BinomialSampleSummary?
}

public struct BinomialSamplingProgress: Equatable, Sendable {
    public let fractionCompleted: Double
    public let completedSamples: Int
    public let totalSamples: Int
    public let currentTrial: Int
    public let trialsPerSample: Int
}

/// Deterministic, non-cryptographic simulation of repeated Binomial observations.
public enum BinomialSampler {
    public static let generatorVersion = "SplitMix64-v1 / 53-bit-threshold-v1"

    /// Simulates each Binomial observation as `trialCount` iid Bernoulli draws.
    /// Only online moments and O(log sampleCount) mean checkpoints are retained.
    public static func sample(
        _ distribution: BinomialDistribution,
        sampleCount: Int,
        seed: UInt64,
        progress: (@Sendable (BinomialSamplingProgress) -> Void)? = nil
    ) async throws -> BinomialSampleResult {
        guard sampleCount >= 0 else { throw BinomialSamplingError.negativeSampleCount }

        var generator = SplitMix64(seed: seed)
        let threshold = UInt64((distribution.probabilityOfSuccess * 9_007_199_254_740_992).rounded(.down))
        var mean = 0.0
        var sumSquaredDeviations = 0.0
        var minimum = Int.max
        var maximum = 0
        let histogramFirstSuccessCount = histogramStart(for: distribution)
        let histogramBinCount = min(distribution.trialCount, 60) + 1
        var histogramCounts = Array(repeating: 0, count: histogramBinCount)
        var samplesBelowHistogram = 0
        var samplesAboveHistogram = 0
        var meanTrace: [BinomialMeanPoint] = []
        var nextCheckpoint = 1
        var lastReportedPercent = -1
        progress?(BinomialSamplingProgress(
            fractionCompleted: 0,
            completedSamples: 0,
            totalSamples: sampleCount,
            currentTrial: 0,
            trialsPerSample: distribution.trialCount
        ))

        func makeProgress(completed: Int, currentTrial: Int) -> BinomialSamplingProgress {
            let sampleFraction = distribution.trialCount == 0
                ? 0
                : Double(currentTrial) / Double(distribution.trialCount)
            let fraction = sampleCount == 0
                ? 0
                : min(1, (Double(completed) + sampleFraction) / Double(sampleCount))
            return BinomialSamplingProgress(
                fractionCompleted: fraction,
                completedSamples: completed,
                totalSamples: sampleCount,
                currentTrial: currentTrial,
                trialsPerSample: distribution.trialCount
            )
        }

        for sampleIndex in 0 ..< sampleCount {
            if sampleIndex.isMultiple(of: 4096) {
                try Task.checkCancellation()
                await Task.yield()
            }

            var successes = 0
            if distribution.trialCount > 0 {
                for trialIndex in 0 ..< distribution.trialCount {
                    if trialIndex.isMultiple(of: 4096) {
                        try Task.checkCancellation()
                        await Task.yield()
                    }
                    if (generator.next() >> 11) < threshold { successes += 1 }

                    let currentTrial = trialIndex + 1
                    let snapshot = makeProgress(completed: sampleIndex, currentTrial: currentTrial)
                    let percent = Int(snapshot.fractionCompleted * 100)
                    if percent > lastReportedPercent {
                        lastReportedPercent = percent
                        progress?(snapshot)
                    }
                }
            }

            let completedSamples = sampleIndex + 1
            let observation = Double(successes)
            let delta = observation - mean
            mean += delta / Double(completedSamples)
            sumSquaredDeviations += delta * (observation - mean)
            minimum = min(minimum, successes)
            maximum = max(maximum, successes)
            if successes < histogramFirstSuccessCount {
                samplesBelowHistogram += 1
            } else {
                let binIndex = successes - histogramFirstSuccessCount
                if binIndex < histogramCounts.count {
                    histogramCounts[binIndex] += 1
                } else {
                    samplesAboveHistogram += 1
                }
            }

            if completedSamples == nextCheckpoint {
                meanTrace.append(BinomialMeanPoint(sampleCount: completedSamples, mean: mean))
                if nextCheckpoint <= sampleCount / 2 {
                    nextCheckpoint *= 2
                } else {
                    nextCheckpoint = 0
                }
            }

            let snapshot = makeProgress(completed: completedSamples, currentTrial: 0)
            let percent = Int(snapshot.fractionCompleted * 100)
            if percent > lastReportedPercent {
                lastReportedPercent = percent
                progress?(snapshot)
            }
        }

        if sampleCount > 0, meanTrace.last?.sampleCount != sampleCount {
            meanTrace.append(BinomialMeanPoint(sampleCount: sampleCount, mean: mean))
        }
        try Task.checkCancellation()

        let summary: BinomialSampleSummary? = sampleCount == 0 ? nil : BinomialSampleSummary(
            sampleCount: sampleCount,
            mean: mean,
            populationVariance: sumSquaredDeviations / Double(sampleCount),
            minimum: minimum,
            maximum: maximum,
            histogram: BinomialSampleHistogram(
                firstSuccessCount: histogramFirstSuccessCount,
                counts: histogramCounts,
                samplesBelowWindow: samplesBelowHistogram,
                samplesAboveWindow: samplesAboveHistogram
            ),
            meanTrace: meanTrace
        )
        return BinomialSampleResult(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            generatorVersion: generatorVersion,
            summary: summary
        )
    }

    private static func histogramStart(for distribution: BinomialDistribution) -> Int {
        guard distribution.trialCount > 60 else { return 0 }

        let trialCount = distribution.trialCount
        let scaledMode = (Double(trialCount) + 1) * distribution.probabilityOfSuccess
        let mode: Int
        if scaledMode <= 0 {
            mode = 0
        } else if scaledMode >= Double(trialCount) {
            mode = trialCount
        } else {
            mode = Int(scaledMode.rounded(.down))
        }

        let centeredStart = mode > 30 ? mode - 30 : 0
        return min(centeredStart, trialCount - 60)
    }
}

/// Saved Binomial simulation configuration and its completed, bounded summary.
public struct BinomialSamplingStudy: Equatable, Sendable, Codable {
    public let distribution: BinomialDistribution
    public let sampleCount: Int
    public let seed: UInt64
    private let completedSummary: BinomialSampleSummary?
    private let completedGeneratorVersion: String?

    public var result: BinomialSampleResult? {
        guard let completedGeneratorVersion else { return nil }
        return BinomialSampleResult(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            generatorVersion: completedGeneratorVersion,
            summary: completedSummary
        )
    }

    public init(distribution: BinomialDistribution, sampleCount: Int, seed: UInt64) throws {
        try self.init(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            completedSummary: nil,
            completedGeneratorVersion: nil
        )
    }

    public func completed(with result: BinomialSampleResult) throws -> BinomialSamplingStudy {
        guard result.distribution == distribution, result.sampleCount == sampleCount, result.seed == seed else {
            throw BinomialSamplingError.resultDoesNotMatchStudy
        }
        return try BinomialSamplingStudy(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            completedSummary: result.summary,
            completedGeneratorVersion: result.generatorVersion
        )
    }

    private init(
        distribution: BinomialDistribution,
        sampleCount: Int,
        seed: UInt64,
        completedSummary: BinomialSampleSummary?,
        completedGeneratorVersion: String?
    ) throws {
        guard sampleCount >= 0 else { throw BinomialSamplingError.negativeSampleCount }
        if completedGeneratorVersion == nil, completedSummary != nil {
            throw BinomialSamplingError.incompleteResultRecord
        }
        if let completedGeneratorVersion {
            guard !completedGeneratorVersion.isEmpty else {
                throw BinomialSamplingError.incompleteResultRecord
            }
            if sampleCount == 0 {
                guard completedSummary == nil else { throw BinomialSamplingError.invalidSummary }
            } else if let completedSummary {
                guard completedSummary.sampleCount == sampleCount,
                  completedSummary.mean.isFinite,
                  completedSummary.populationVariance.isFinite,
                  completedSummary.populationVariance >= 0,
                  (0 ... distribution.trialCount).contains(completedSummary.minimum),
                  (0 ... distribution.trialCount).contains(completedSummary.maximum),
                  completedSummary.minimum <= completedSummary.maximum,
                  completedSummary.histogram.map({
                      Self.isValid($0, trialCount: distribution.trialCount, sampleCount: sampleCount)
                  }) ?? true,
                  completedSummary.meanTrace.allSatisfy({
                      $0.sampleCount > 0 && $0.sampleCount <= sampleCount &&
                          $0.mean.isFinite && $0.mean >= 0 && $0.mean <= Double(distribution.trialCount)
                  }),
                  zip(completedSummary.meanTrace, completedSummary.meanTrace.dropFirst()).allSatisfy({
                      $0.0.sampleCount < $0.1.sampleCount
                  }),
                  completedSummary.meanTrace.last?.sampleCount == sampleCount else {
                throw BinomialSamplingError.invalidSummary
                }
                guard completedSummary.mean >= 0,
                      completedSummary.mean <= Double(distribution.trialCount) else {
                    throw BinomialSamplingError.invalidSummary
                }
            } else {
                throw BinomialSamplingError.incompleteResultRecord
            }
        }
        self.distribution = distribution
        self.sampleCount = sampleCount
        self.seed = seed
        self.completedSummary = completedSummary
        self.completedGeneratorVersion = completedGeneratorVersion
    }

    private static func isValid(
        _ histogram: BinomialSampleHistogram,
        trialCount: Int,
        sampleCount: Int
    ) -> Bool {
        guard (1 ... 61).contains(histogram.counts.count),
              histogram.firstSuccessCount >= 0,
              histogram.firstSuccessCount <= trialCount,
              histogram.counts.count - 1 <= trialCount - histogram.firstSuccessCount,
              histogram.samplesBelowWindow >= 0,
              histogram.samplesAboveWindow >= 0,
              histogram.counts.allSatisfy({ $0 >= 0 }) else {
            return false
        }
        var retainedCount = 0
        for count in histogram.counts {
            let (sum, overflow) = retainedCount.addingReportingOverflow(count)
            guard !overflow else { return false }
            retainedCount = sum
        }
        let (withBelow, belowOverflow) = retainedCount.addingReportingOverflow(histogram.samplesBelowWindow)
        let (total, aboveOverflow) = withBelow.addingReportingOverflow(histogram.samplesAboveWindow)
        return !belowOverflow && !aboveOverflow && total == sampleCount
    }

    private enum CodingKeys: String, CodingKey {
        case distribution, sampleCount, seed, completedSummary, completedGeneratorVersion
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            distribution: container.decode(BinomialDistribution.self, forKey: .distribution),
            sampleCount: container.decode(Int.self, forKey: .sampleCount),
            seed: container.decode(UInt64.self, forKey: .seed),
            completedSummary: container.decodeIfPresent(BinomialSampleSummary.self, forKey: .completedSummary),
            completedGeneratorVersion: container.decodeIfPresent(String.self, forKey: .completedGeneratorVersion)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(distribution, forKey: .distribution)
        try container.encode(sampleCount, forKey: .sampleCount)
        try container.encode(seed, forKey: .seed)
        try container.encodeIfPresent(completedSummary, forKey: .completedSummary)
        try container.encodeIfPresent(completedGeneratorVersion, forKey: .completedGeneratorVersion)
    }
}
