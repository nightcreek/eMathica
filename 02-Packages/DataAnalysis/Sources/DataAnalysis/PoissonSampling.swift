import Foundation

public enum PoissonSamplingError: Error, Equatable, Sendable {
    case negativeSampleCount
    case sampledCountOutsideIntegerSupport
    case numericalFailure
    case resultDoesNotMatchStudy
    case invalidStudy
}

public struct PoissonSampleHistogram: Equatable, Sendable, Codable {
    public let firstCount: Int
    public let counts: [Int]
    public let samplesBelowWindow: Int
    public let samplesAboveWindow: Int

    public init(firstCount: Int, counts: [Int], samplesBelowWindow: Int, samplesAboveWindow: Int) {
        self.firstCount = firstCount
        self.counts = counts
        self.samplesBelowWindow = samplesBelowWindow
        self.samplesAboveWindow = samplesAboveWindow
    }
}

public struct PoissonMeanPoint: Equatable, Sendable, Codable {
    public let sampleCount: Int
    public let mean: Double

    public init(sampleCount: Int, mean: Double) {
        self.sampleCount = sampleCount
        self.mean = mean
    }
}

public struct PoissonSampleSummary: Equatable, Sendable, Codable {
    public let sampleCount: Int
    public let mean: Double
    public let populationVariance: Double
    public let minimum: Int
    public let maximum: Int
    public let histogram: PoissonSampleHistogram
    public let meanTrace: [PoissonMeanPoint]
}

public struct PoissonSampleResult: Equatable, Sendable {
    public let distribution: PoissonDistribution
    public let sampleCount: Int
    public let seed: UInt64
    public let generatorVersion: String
    public let summary: PoissonSampleSummary?
}

public struct PoissonSamplingProgress: Equatable, Sendable {
    public let fractionCompleted: Double
    public let completedSamples: Int
    public let totalSamples: Int
}

/// Deterministic, non-cryptographic Poisson simulation with bounded summary storage.
public enum PoissonSampler {
    public static let generatorVersion = "SplitMix64-v1 / Knuth-PTRS-Poisson-v1"
    private static let histogramPointCount = 61
    private static let unitScale = 1.0 / 9_007_199_254_740_992.0

    @concurrent
    public static func sample(
        _ distribution: PoissonDistribution,
        sampleCount: Int,
        seed: UInt64,
        progress: (@Sendable (PoissonSamplingProgress) -> Void)? = nil
    ) async throws -> PoissonSampleResult {
        guard sampleCount >= 0 else { throw PoissonSamplingError.negativeSampleCount }

        var generator = SplitMix64(seed: seed)
        let windowStart = histogramStart(for: distribution.rate)
        var histogram = Array(repeating: 0, count: histogramPointCount)
        var samplesBelowWindow = 0
        var samplesAboveWindow = 0
        var mean = 0.0
        var sumSquaredDeviations = 0.0
        var minimum = Int.max
        var maximum = 0
        var meanTrace: [PoissonMeanPoint] = []
        var nextCheckpoint = 1
        let progressInterval = max(1, sampleCount / 100 + (sampleCount % 100 == 0 ? 0 : 1))

        progress?(PoissonSamplingProgress(fractionCompleted: 0, completedSamples: 0, totalSamples: sampleCount))
        for sampleIndex in 0 ..< sampleCount {
            if sampleIndex.isMultiple(of: 4096) {
                try Task.checkCancellation()
                await Task.yield()
            }

            let observation = try draw(distribution, using: &generator)
            let completedCount = sampleIndex + 1
            let value = Double(observation)
            let delta = value - mean
            mean += delta / Double(completedCount)
            sumSquaredDeviations += delta * (value - mean)
            guard mean.isFinite, sumSquaredDeviations.isFinite else {
                throw PoissonSamplingError.numericalFailure
            }
            minimum = min(minimum, observation)
            maximum = max(maximum, observation)

            if observation < windowStart {
                samplesBelowWindow += 1
            } else {
                let offset = observation - windowStart
                if offset < histogramPointCount { histogram[offset] += 1 }
                else { samplesAboveWindow += 1 }
            }

            if completedCount == nextCheckpoint {
                meanTrace.append(PoissonMeanPoint(sampleCount: completedCount, mean: mean))
                if nextCheckpoint <= sampleCount / 2 { nextCheckpoint *= 2 }
                else { nextCheckpoint = 0 }
            }
            if completedCount.isMultiple(of: progressInterval) || completedCount == sampleCount {
                progress?(PoissonSamplingProgress(
                    fractionCompleted: Double(completedCount) / Double(sampleCount),
                    completedSamples: completedCount,
                    totalSamples: sampleCount
                ))
            }
        }
        if sampleCount > 0, meanTrace.last?.sampleCount != sampleCount {
            meanTrace.append(PoissonMeanPoint(sampleCount: sampleCount, mean: mean))
        }
        try Task.checkCancellation()

        let summary: PoissonSampleSummary? = sampleCount == 0 ? nil : PoissonSampleSummary(
            sampleCount: sampleCount,
            mean: mean,
            populationVariance: sumSquaredDeviations / Double(sampleCount),
            minimum: minimum,
            maximum: maximum,
            histogram: PoissonSampleHistogram(
                firstCount: windowStart,
                counts: histogram,
                samplesBelowWindow: samplesBelowWindow,
                samplesAboveWindow: samplesAboveWindow
            ),
            meanTrace: meanTrace
        )
        return PoissonSampleResult(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            generatorVersion: generatorVersion,
            summary: summary
        )
    }

    private static func draw(_ distribution: PoissonDistribution, using generator: inout SplitMix64) throws -> Int {
        let rate = distribution.rate
        if rate == 0 { return 0 }
        guard rate < Double(Int.max) else { throw PoissonSamplingError.sampledCountOutsideIntegerSupport }
        return rate < 30
            ? try drawByProduct(rate, using: &generator)
            : try drawByPTRS(distribution, using: &generator)
    }

    private static func drawByProduct(_ rate: Double, using generator: inout SplitMix64) throws -> Int {
        let threshold = exp(-rate)
        var product = 1.0
        var count = 0
        while product > threshold {
            try Task.checkCancellation()
            guard count < Int.max else { throw PoissonSamplingError.sampledCountOutsideIntegerSupport }
            product *= uniform(using: &generator)
            count += 1
        }
        return count - 1
    }

    /// PTRS transformed rejection sampling (Hörmann), used where Knuth's product method slows down.
    private static func drawByPTRS(
        _ distribution: PoissonDistribution,
        using generator: inout SplitMix64
    ) throws -> Int {
        let rate = distribution.rate
        let squareRootRate = sqrt(rate)
        let b = 0.931 + 2.53 * squareRootRate
        let a = -0.059 + 0.02483 * b
        let inverseAlpha = 1.1239 + 1.1328 / (b - 3.4)
        let quickAccept = 0.9277 - 3.6224 / (b - 2.0)

        while true {
            try Task.checkCancellation()
            let u = uniform(using: &generator) - 0.5
            let v = uniform(using: &generator)
            let distance = 0.5 - abs(u)
            guard distance > 0 else { continue }
            let candidate = floor((2 * a / distance + b) * u + rate + 0.43)
            guard candidate.isFinite else { throw PoissonSamplingError.numericalFailure }
            guard candidate >= 0 else { continue }
            guard candidate < Double(Int.max) else {
                throw PoissonSamplingError.sampledCountOutsideIntegerSupport
            }
            let count = Int(candidate)
            if distance >= 0.07, v <= quickAccept { return count }
            if distance < 0.013, v > distance { continue }

            let logAcceptance = log(v * inverseAlpha / (a / (distance * distance) + b))
            if logAcceptance <= (try distribution.logProbabilityMass(at: count)) { return count }
        }
    }

    private static func uniform(using generator: inout SplitMix64) -> Double {
        Double(generator.next() >> 11) * unitScale
    }

    private static func histogramStart(for rate: Double) -> Int {
        guard rate >= 30, rate < Double(Int.max) else { return 0 }
        let mode = Int(rate.rounded(.down))
        let start = mode > 30 ? mode - 30 : 0
        return min(start, Int.max - (histogramPointCount - 1))
    }
}

/// Saved Poisson simulation definition and its completed bounded summary.
public struct PoissonSamplingStudy: Equatable, Sendable, Codable {
    public let distribution: PoissonDistribution
    public let sampleCount: Int
    public let seed: UInt64
    private let completedSummary: PoissonSampleSummary?
    private let completedGeneratorVersion: String?

    public var result: PoissonSampleResult? {
        guard let completedGeneratorVersion else { return nil }
        return PoissonSampleResult(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            generatorVersion: completedGeneratorVersion,
            summary: completedSummary
        )
    }

    public init(distribution: PoissonDistribution, sampleCount: Int, seed: UInt64) throws {
        try self.init(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            completedSummary: nil,
            completedGeneratorVersion: nil
        )
    }

    public func completed(with result: PoissonSampleResult) throws -> PoissonSamplingStudy {
        guard result.distribution == distribution, result.sampleCount == sampleCount, result.seed == seed else {
            throw PoissonSamplingError.resultDoesNotMatchStudy
        }
        return try PoissonSamplingStudy(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            completedSummary: result.summary,
            completedGeneratorVersion: result.generatorVersion
        )
    }

    private init(
        distribution: PoissonDistribution,
        sampleCount: Int,
        seed: UInt64,
        completedSummary: PoissonSampleSummary?,
        completedGeneratorVersion: String?
    ) throws {
        guard sampleCount >= 0 else { throw PoissonSamplingError.negativeSampleCount }
        if completedGeneratorVersion == nil {
            guard completedSummary == nil else { throw PoissonSamplingError.invalidStudy }
        } else {
            guard let completedGeneratorVersion, !completedGeneratorVersion.isEmpty else {
                throw PoissonSamplingError.invalidStudy
            }
            if sampleCount == 0 {
                guard completedSummary == nil else { throw PoissonSamplingError.invalidStudy }
            } else {
                guard let completedSummary, Self.isValid(completedSummary, sampleCount: sampleCount) else {
                    throw PoissonSamplingError.invalidStudy
                }
            }
        }
        self.distribution = distribution
        self.sampleCount = sampleCount
        self.seed = seed
        self.completedSummary = completedSummary
        self.completedGeneratorVersion = completedGeneratorVersion
    }

    private static func isValid(_ summary: PoissonSampleSummary, sampleCount: Int) -> Bool {
        guard summary.sampleCount == sampleCount,
              summary.mean.isFinite, summary.mean >= 0,
              summary.populationVariance.isFinite, summary.populationVariance >= 0,
              summary.minimum >= 0, summary.maximum >= summary.minimum,
              (1 ... 61).contains(summary.histogram.counts.count),
              summary.histogram.firstCount >= 0,
              !summary.histogram.firstCount.addingReportingOverflow(summary.histogram.counts.count - 1).overflow,
              summary.histogram.samplesBelowWindow >= 0,
              summary.histogram.samplesAboveWindow >= 0,
              summary.histogram.counts.allSatisfy({ $0 >= 0 }),
              summary.meanTrace.allSatisfy({
                  $0.sampleCount > 0 && $0.sampleCount <= sampleCount && $0.mean.isFinite && $0.mean >= 0
              }),
              zip(summary.meanTrace, summary.meanTrace.dropFirst()).allSatisfy({
                  $0.sampleCount < $1.sampleCount
              }) else { return false }
        var retainedCount = 0
        for count in summary.histogram.counts {
            let (sum, overflow) = retainedCount.addingReportingOverflow(count)
            guard !overflow else { return false }
            retainedCount = sum
        }
        let (withBelow, belowOverflow) = retainedCount.addingReportingOverflow(summary.histogram.samplesBelowWindow)
        let (total, aboveOverflow) = withBelow.addingReportingOverflow(summary.histogram.samplesAboveWindow)
        return !belowOverflow && !aboveOverflow && total == sampleCount
    }

    private enum CodingKeys: String, CodingKey {
        case distribution, sampleCount, seed, completedSummary, completedGeneratorVersion
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                distribution: container.decode(PoissonDistribution.self, forKey: .distribution),
                sampleCount: container.decode(Int.self, forKey: .sampleCount),
                seed: container.decode(UInt64.self, forKey: .seed),
                completedSummary: container.decodeIfPresent(PoissonSampleSummary.self, forKey: .completedSummary),
                completedGeneratorVersion: container.decodeIfPresent(String.self, forKey: .completedGeneratorVersion)
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .sampleCount, in: container, debugDescription: "Invalid Poisson sampling study."
            )
        }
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
