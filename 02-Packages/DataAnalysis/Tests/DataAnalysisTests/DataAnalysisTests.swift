@testable import DataAnalysis
import Foundation
import Testing

@Test func exponentialDistributionProvidesStableAnalyticValues() throws {
    let distribution = try ExponentialDistribution(rate: 2)
    #expect(distribution.expectedValue == 0.5)
    #expect(distribution.variance == 0.25)
    #expect(distribution.probabilityDensity(at: -1) == 0)
    #expect(distribution.probabilityDensity(at: 0) == 2)
    #expect(abs(distribution.cumulativeProbability(at: 0.5) - (1 - exp(-1))) < 1e-15)
    #expect(abs(try distribution.probability(in: 0.0 ... 0.5) - (1 - exp(-1))) < 1e-15)
    #expect(abs(try distribution.probability(in: -2.0 ... 0.5) - (1 - exp(-1))) < 1e-15)
    #expect(try distribution.probability(in: -2.0 ... 0.0) == 0)
    #expect(try distribution.probability(in: 5.0 ... 5.0) == 0)
}

@Test func exponentialDistributionUsesStableSmallIntervalProbability() throws {
    let distribution = try ExponentialDistribution(rate: 1)
    #expect(abs(distribution.cumulativeProbability(at: 1e-12) - 1e-12) < 1e-24)
    let upper = 1.0 + 1e-12
    #expect(abs(try distribution.probability(in: 1.0 ... upper) - exp(-1) * (upper - 1)) < 1e-24)
    #expect(throws: (any Error).self) { try ExponentialDistribution(rate: 0) }
    #expect(throws: (any Error).self) { try ExponentialDistribution(rate: .infinity) }
    #expect(throws: (any Error).self) { try distribution.probability(in: 0.0 ... .infinity) }
}

@Test func exponentialStudyCodableRoundTrip() throws {
    let study = try ExponentialStudy(distribution: ExponentialDistribution(rate: 0.25), sampleCount: 10, seed: 42)
    #expect(try JSONDecoder().decode(ExponentialStudy.self, from: JSONEncoder().encode(study)) == study)

    let legacy = Data(#"{"distribution":{"rate":0.25}}"#.utf8)
    let restoredLegacy = try JSONDecoder().decode(ExponentialStudy.self, from: legacy)
    #expect(restoredLegacy.sampleCount == 1_000)
    #expect(restoredLegacy.seed == 1)
    #expect(restoredLegacy.rateConfidenceLevel == .ninetyFive)
    #expect(restoredLegacy.result == nil)
}

@Test func exponentialSamplerIsReproducibleAndMatchesItsAnalyticLaw() async throws {
    let distribution = try ExponentialDistribution(rate: 2)
    let progress = SamplingProgressRecorder()
    let result = try await ExponentialSampler.sample(distribution, sampleCount: 100_000, seed: 9182) {
        progress.append($0)
    }
    let repeated = try await ExponentialSampler.sample(distribution, sampleCount: 100_000, seed: 9182)

    #expect(result == repeated)
    #expect(result.generatorVersion == ExponentialSampler.generatorVersion)
    #expect(abs(try #require(result.mean) - 0.5) < 0.02)
    #expect(abs(try #require(result.populationVariance) - 0.25) < 0.03)
    let minimum = try #require(result.minimum)
    let maximum = try #require(result.maximum)
    #expect(minimum >= 0)
    #expect(maximum > minimum)
    #expect(result.trace.first?.sampleCount == 1)
    #expect(result.trace.last?.sampleCount == 100_000)
    #expect(result.trace.count < 30)
    #expect(result.histogramCounts?.reduce(0, +) == 100_000)
    let histogram = try #require(result.histogramCounts)
    #expect(ExponentialSampler.histogramBinIndex(for: 0.2, rate: 2) == 1)
    #expect(ExponentialSampler.histogramBinIndex(for: 4, rate: 2) == 20)
    #expect(abs(Double(histogram[0]) / 100_000 - (1 - exp(-0.4))) < 0.01)
    #expect(abs(Double(histogram[20]) / 100_000 - exp(-8)) < 0.0002)
    #expect(progress.snapshot().first == 0)
    #expect(progress.snapshot().last == 100_000)

    let study = try ExponentialStudy(distribution: distribution, sampleCount: 100_000, seed: 9182)
    let completed = try study.completed(with: result)
    #expect(try JSONDecoder().decode(ExponentialStudy.self, from: JSONEncoder().encode(completed)) == completed)
    let changedConfidence = try completed.settingRateConfidenceLevel(.ninety)
    #expect(changedConfidence.result == result)
    #expect(changedConfidence.rateConfidenceLevel == .ninety)
}

@Test func exponentialRateIntervalInvertsTheChiSquarePivot() async throws {
    let distribution = try ExponentialDistribution(rate: 2)
    let sample = try await ExponentialSampler.sample(distribution, sampleCount: 1, seed: 712)
    let mean = try #require(sample.mean)
    let interval = try #require(sample.rateConfidenceInterval(at: .ninetyFive))

    #expect(abs(interval.pointEstimate - 1 / mean) < 1e-14)
    #expect(abs(interval.lowerBound - (-log(0.975) / mean)) < 1e-12)
    #expect(abs(interval.upperBound - (-log(0.025) / mean)) < 1e-12)
    #expect(interval.sampleCount == 1)
    #expect(!interval.isApproximate)

    let ninety = try #require(sample.rateConfidenceInterval(at: .ninety))
    let ninetyNine = try #require(sample.rateConfidenceInterval(at: .ninetyNine))
    #expect(ninety.lowerBound > interval.lowerBound)
    #expect(ninety.upperBound < interval.upperBound)
    #expect(ninetyNine.lowerBound < interval.lowerBound)
    #expect(ninetyNine.upperBound > interval.upperBound)
}

@Test func chiSquareQuantileInversionAndLargeSampleApproximationAreExplicit() throws {
    for probability in [0.005, 0.025, 0.05, 0.95, 0.975, 0.995] {
        let quantile = try #require(ChiSquareQuantiles.quantile(probability, degreesOfFreedom: 12))
        #expect(abs(ChiSquareQuantiles.cumulativeProbability(quantile, degreesOfFreedom: 12) - probability) < 2e-12)
    }
    let approximate = try #require(ChiSquareQuantiles.central(degreesOfFreedom: 20_000_002, confidenceLevel: .ninetyFive))
    #expect(approximate.isApproximate)
    #expect(approximate.lower.isFinite && approximate.lower > 0)
    #expect(approximate.upper.isFinite && approximate.upper > approximate.lower)
}

@Test func exponentialRateIntervalIsUndefinedWithoutPositiveSampleMean() async throws {
    let distribution = try ExponentialDistribution(rate: 1)
    let empty = try await ExponentialSampler.sample(distribution, sampleCount: 0, seed: 4)
    #expect(empty.rateConfidenceInterval(at: .ninetyFive) == nil)
}

@Test func exponentialSamplerHandlesZeroSamplesAndCancellation() async throws {
    let distribution = try ExponentialDistribution(rate: 1)
    let empty = try await ExponentialSampler.sample(distribution, sampleCount: 0, seed: 0)
    #expect(empty.mean == nil)
    #expect(empty.trace.isEmpty)
    #expect(empty.histogramCounts == nil)
    #expect(try ExponentialStudy(distribution: distribution, sampleCount: 0, seed: 0).completed(with: empty).result == empty)

    let task = Task { try await ExponentialSampler.sample(distribution, sampleCount: 10_000_000, seed: 5) }
    task.cancel()
    do {
        _ = try await task.value
        Issue.record("A cancelled exponential sampling task must not return a complete result.")
    } catch is CancellationError {
        // Expected: partial draws are not returned as a complete result.
    }
}

private final class SamplingProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Int] = []

    func append(_ value: Int) {
        lock.lock()
        values.append(value)
        lock.unlock()
    }

    func snapshot() -> [Int] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

@Test func normalDistributionProvidesDensityCDFMomentsAndIntervalProbability() throws {
    let distribution = try NormalDistribution(mean: 0, standardDeviation: 1)

    #expect(distribution.expectedValue == 0)
    #expect(distribution.variance == 1)
    #expect(abs(distribution.probabilityDensity(at: 0) - 0.398_942_280_401_432_7) < 1e-15)
    #expect(abs(distribution.probabilityDensity(at: 1) - 0.241_970_724_519_143_37) < 1e-15)
    #expect(distribution.probabilityDensity(at: .infinity) == 0)
    #expect(abs(distribution.cumulativeProbability(at: -1) - 0.158_655_253_931_457_07) < 1e-15)
    #expect(distribution.cumulativeProbability(at: 0) == 0.5)
    #expect(abs(distribution.cumulativeProbability(at: 1) - 0.841_344_746_068_542_9) < 1e-15)
    #expect(distribution.cumulativeProbability(at: -.infinity) == 0)
    #expect(distribution.cumulativeProbability(at: .infinity) == 1)
    #expect(abs(try distribution.probability(in: -1.0 ... 1.0) - 0.682_689_492_137_085_9) < 1e-15)
}

@Test func normalIntervalProbabilityAvoidsPositiveTailCancellation() throws {
    let distribution = try NormalDistribution(mean: 0, standardDeviation: 1)
    let tailInterval = try distribution.probability(in: 8.0 ... 9.0)
    #expect(tailInterval > 0)
    #expect(abs(tailInterval / 6.219_831_985_865_83e-16 - 1) < 1e-6)
    #expect(try distribution.probability(in: -9.0 ... -8.0) == tailInterval)
    #expect(try distribution.probability(in: 2.0 ... 2.0) == 0)
}

@Test func studentTCriticalValuesMatchReferenceQuantiles() throws {
    let df1 = try StudentTDistribution(degreesOfFreedom: 1)
    #expect(abs(df1.criticalValue(for: .ninety) - 6.313_751_514_800_932) < 1e-9)
    #expect(abs(df1.criticalValue(for: .ninetyFive) - 12.706_204_736_432_095) < 1e-9)
    #expect(abs(df1.criticalValue(for: .ninetyNine) - 63.656_741_162_873_99) < 1e-8)

    let df2 = try StudentTDistribution(degreesOfFreedom: 2)
    #expect(abs(df2.criticalValue(for: .ninetyFive) - 4.302_652_729_749_46) < 1e-10)
    let df29 = try StudentTDistribution(degreesOfFreedom: 29)
    #expect(abs(df29.criticalValue(for: .ninetyFive) - 2.045_229_642_132_703) < 1e-10)
    let largeDF = try StudentTDistribution(degreesOfFreedom: 1_000_000_000)
    #expect(abs(largeDF.criticalValue(for: .ninetyFive) - 1.959_963_985_930_045) < 1e-9)
}

@Test func studentTRejectsNonPositiveDegreesOfFreedom() {
    #expect(throws: NormalMeanInferenceError.invalidDegreesOfFreedom) {
        try StudentTDistribution(degreesOfFreedom: 0)
    }
    #expect(throws: NormalMeanInferenceError.invalidDegreesOfFreedom) {
        try StudentTDistribution(degreesOfFreedom: -1)
    }
}

@Test func normalSampleMeanIntervalsUseSampleVarianceAndAreNestedByConfidenceLevel() async throws {
    let distribution = try NormalDistribution(mean: 2.5, standardDeviation: 1.5)
    let result = try await NormalSampler.sample(distribution, sampleCount: 100_000, seed: 42)
    let ninety = try #require(result.meanConfidenceInterval(at: .ninety))
    let ninetyFive = try #require(result.meanConfidenceInterval(at: .ninetyFive))
    let ninetyNine = try #require(result.meanConfidenceInterval(at: .ninetyNine))

    #expect(ninety.degreesOfFreedom == 99_999)
    #expect(ninetyNine.lowerBound <= ninetyFive.lowerBound)
    #expect(ninetyFive.lowerBound <= ninety.lowerBound)
    #expect(ninety.upperBound <= ninetyFive.upperBound)
    #expect(ninetyFive.upperBound <= ninetyNine.upperBound)
    #expect(ninetyFive.contains(distribution.mean))
    #expect(abs(ninetyFive.standardError - sqrt(2.260_528) / sqrt(100_000)) < 1e-7)
}

@Test func normalSampleMeanIntervalIsUndefinedBelowTwoOrWithZeroVariance() async throws {
    let distribution = try NormalDistribution(mean: 0, standardDeviation: 1)
    let one = try await NormalSampler.sample(distribution, sampleCount: 1, seed: 1)
    let empty = try await NormalSampler.sample(distribution, sampleCount: 0, seed: 1)
    #expect(one.meanConfidenceInterval(at: .ninetyFive) == nil)
    #expect(empty.meanConfidenceInterval(at: .ninetyFive) == nil)

    let constant = NormalSampleResult(
        distribution: distribution,
        sampleCount: 2,
        seed: 1,
        generatorVersion: NormalSampler.generatorVersion,
        mean: 0,
        minimum: 0,
        maximum: 0,
        populationVariance: 0,
        trace: [NormalSamplePoint(sampleCount: 2, mean: 0, minimum: 0, maximum: 0)],
        histogramCounts: Array(repeating: 0, count: NormalSampleResult.histogramBinCount + 2)
    )
    #expect(constant.meanConfidenceInterval(at: .ninetyFive) == nil)
}

@Test func normalDistributionRejectsInvalidOrUnrepresentableParameters() throws {
    #expect(throws: NormalDistributionError.nonFiniteParameters) {
        try NormalDistribution(mean: .infinity, standardDeviation: 1)
    }
    #expect(throws: NormalDistributionError.nonFiniteParameters) {
        try NormalDistribution(mean: 0, standardDeviation: .nan)
    }
    #expect(throws: NormalDistributionError.nonPositiveStandardDeviation) {
        try NormalDistribution(mean: 0, standardDeviation: 0)
    }
    #expect(throws: NormalDistributionError.nonPositiveStandardDeviation) {
        try NormalDistribution(mean: 0, standardDeviation: -1)
    }
    #expect(throws: NormalDistributionError.unrepresentablePeakDensity) {
        try NormalDistribution(mean: 0, standardDeviation: Double.leastNonzeroMagnitude)
    }
}

@Test func normalDistributionAndStudyRoundTripCodable() throws {
    let distribution = try NormalDistribution(mean: 2.5, standardDeviation: 3)
    let study = NormalStudy(distribution: distribution)
    let restored = try JSONDecoder().decode(NormalStudy.self, from: JSONEncoder().encode(study))
    #expect(restored == study)
    #expect(restored.meanConfidenceLevel == .ninetyFive)
    let legacy = try JSONDecoder().decode(
        NormalStudy.self,
        from: Data(#"{"distribution":{"mean":2.5,"standardDeviation":3}}"#.utf8)
    )
    #expect(legacy.sampleCount == 1_000)
    #expect(legacy.seed == 1)
    #expect(legacy.meanConfidenceLevel == .ninetyFive)
    #expect(legacy.result == nil)

    let invalid = Data(#"{"mean":0,"standardDeviation":0}"#.utf8)
    #expect(throws: (any Error).self) {
        try JSONDecoder().decode(NormalDistribution.self, from: invalid)
    }
}

@Test func completedNormalStudyValidatesAndRoundTripsItsSamplingSummary() async throws {
    let distribution = try NormalDistribution(mean: -1, standardDeviation: 2)
    let definition = try NormalStudy(
        distribution: distribution,
        sampleCount: 8_192,
        seed: 99,
        meanConfidenceLevel: .ninety
    )
    let result = try await NormalSampler.sample(distribution, sampleCount: 8_192, seed: 99)
    let completed = try definition.completed(with: result)
    let restored = try JSONDecoder().decode(NormalStudy.self, from: JSONEncoder().encode(completed))
    #expect(restored == completed)
    #expect(restored.meanConfidenceLevel == .ninety)
    #expect(restored.result?.histogramCounts?.reduce(0, +) == 8_192)
    let updatedLevel = try restored.settingMeanConfidenceLevel(.ninetyNine)
    #expect(updatedLevel.result == restored.result)
    #expect(updatedLevel.meanConfidenceLevel == .ninetyNine)
    #expect(throws: NormalSamplingError.resultDoesNotMatchStudy) {
        try definition.completed(with: NormalSampleResult(
            distribution: distribution,
            sampleCount: 1,
            seed: 99,
            generatorVersion: NormalSampler.generatorVersion,
            mean: 0,
            minimum: 0,
            maximum: 0,
            populationVariance: 0,
            trace: [NormalSamplePoint(sampleCount: 1, mean: 0, minimum: 0, maximum: 0)],
            histogramCounts: Array(repeating: 0, count: NormalSampleResult.histogramBinCount + 2)
        ))
    }
}

@Test func normalSamplerIsDeterministicAndProducesCalibratedSummary() async throws {
    let distribution = try NormalDistribution(mean: 2.5, standardDeviation: 1.5)
    let first = try await NormalSampler.sample(distribution, sampleCount: 100_000, seed: 42)
    let repeated = try await NormalSampler.sample(distribution, sampleCount: 100_000, seed: 42)

    #expect(first == repeated)
    #expect(first.generatorVersion == NormalSampler.generatorVersion)
    #expect(abs(try #require(first.mean) - distribution.mean) < 0.02)
    #expect(abs(try #require(first.populationVariance) - 2.25) < 0.08)
    #expect(first.trace.first?.sampleCount == 1)
    #expect(first.trace.last?.sampleCount == 100_000)
    let counts = try #require(first.histogramCounts)
    #expect(counts.count == NormalSampleResult.histogramBinCount + 2)
    #expect(counts.reduce(0, +) == first.sampleCount)
    #expect(counts[0] > 0)
    #expect(counts[21] > 0)
}

@Test func normalSamplerHandlesZeroSamplesAndRejectsNegativeCounts() async throws {
    let distribution = try NormalDistribution(mean: 0, standardDeviation: 1)
    let empty = try await NormalSampler.sample(distribution, sampleCount: 0, seed: 1)
    #expect(empty.mean == nil)
    #expect(empty.populationVariance == nil)
    #expect(empty.histogramCounts == nil)
    #expect(empty.trace.isEmpty)
    await #expect(throws: NormalSamplingError.negativeSampleCount) {
        try await NormalSampler.sample(distribution, sampleCount: -1, seed: 1)
    }
}

@Test func normalHistogramIncludesFourSigmaEndpointsAndSeparatesOpenTails() throws {
    let distribution = try NormalDistribution(mean: 0, standardDeviation: 1)
    #expect(NormalSampler.histogramBinIndex(for: -4, distribution: distribution) == 1)
    #expect(NormalSampler.histogramBinIndex(for: 4, distribution: distribution) == NormalSampleResult.histogramBinCount)
    #expect(NormalSampler.histogramBinIndex(for: -4.000_001, distribution: distribution) == 0)
    #expect(NormalSampler.histogramBinIndex(for: 4.000_001, distribution: distribution) == NormalSampleResult.histogramBinCount + 1)
}

@Test func normalSamplerCanBeCancelledWithoutReturningPartialSummary() async throws {
    let distribution = try NormalDistribution(mean: 0, standardDeviation: 1)
    let task = Task { try await NormalSampler.sample(distribution, sampleCount: 100_000_000, seed: 1) }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
}

@Test func numericHistogramUsesEqualWidthHalfOpenBinsAndExcludesMissingValues() throws {
    let table = try studentsTable()
    let columnID = try #require(table.columns.first(where: { $0.name == "score" })?.id)
    let summary = try NumericHistogram.summarize(
        table, columnID: columnID, missingPolicy: .excludeRows, binCount: 2
    )

    #expect(summary.totalRows == 5)
    #expect(summary.validRows == 3)
    #expect(summary.missingRows == 1)
    #expect(summary.invalidRows == 1)
    #expect(summary.bins.map(\.count) == [1, 2])
    #expect(summary.bins.map(\.includesUpperBound) == [false, true])
    #expect(summary.bins[0].lowerBound == 80)
    #expect(summary.bins[0].upperBound == 90)
}

@Test func numericHistogramRejectsMissingValuesWhenPolicyRequiresIt() throws {
    let table = try studentsTable()
    let columnID = try #require(table.columns.first(where: { $0.name == "score" })?.id)
    #expect(throws: StatisticsError.valuesRequireExclusion(missing: 1, invalid: 1)) {
        try NumericHistogram.summarize(table, columnID: columnID, missingPolicy: .reject, binCount: 2)
    }
}

@Test func numericHistogramSupportsConstantDataAndMoreBinsThanRows() throws {
    let table = try CSVImporter.importTable(
        Data("score\n7\n7\n".utf8), options: CSVImportOptions(numericColumns: ["score"])
    )
    let columnID = try #require(table.columns.first?.id)
    let summary = try NumericHistogram.summarize(
        table, columnID: columnID, missingPolicy: .excludeRows, binCount: 12
    )
    #expect(summary.bins.count == 1)
    #expect(summary.bins[0].count == 2)
    #expect(summary.bins[0].lowerBound == summary.bins[0].upperBound)
}

@Test func numericHistogramReportsUnrepresentableEdgesAndInvalidBinCounts() throws {
    let table = try CSVImporter.importTable(
        Data("score\n10000000000000000\n10000000000000002\n".utf8),
        options: CSVImportOptions(numericColumns: ["score"])
    )
    let columnID = try #require(table.columns.first?.id)
    #expect(throws: NumericHistogramError.unrepresentableBinEdges) {
        try NumericHistogram.summarize(table, columnID: columnID, missingPolicy: .excludeRows, binCount: 4)
    }
    #expect(throws: NumericHistogramError.invalidBinCount(0)) {
        try NumericHistogram.summarize(table, columnID: columnID, missingPolicy: .excludeRows, binCount: 0)
    }
}

@Test func binomialDistributionMatchesExactSmallSupportAndMoments() throws {
    let distribution = try BinomialDistribution(trialCount: 4, probabilityOfSuccess: 0.5)
    #expect(try JSONDecoder().decode(BinomialDistribution.self, from: JSONEncoder().encode(distribution)) == distribution)

    #expect(distribution.expectedValue == 2)
    #expect(distribution.variance == 1)
    #expect((0 ... 4).map(distribution.probabilityMass(at:)) == [1, 4, 6, 4, 1].map { Double($0) / 16 })
    #expect(abs((0 ... 4).reduce(0) { $0 + distribution.probabilityMass(at: $1) } - 1) < 1e-15)
}

@Test func binomialDistributionHandlesSkewedProbabilityAndLargeLogMass() throws {
    let ordinary = try BinomialDistribution(trialCount: 10, probabilityOfSuccess: 0.3)
    #expect(abs(ordinary.probabilityMass(at: 2) - 0.233_474_440_5) < 1e-12)

    let large = try BinomialDistribution(trialCount: 1_000, probabilityOfSuccess: 0.3)
    #expect(abs(large.probabilityMass(at: 298) - 0.027_312_103_790_492_266) < 1e-12)

    let tiny = try BinomialDistribution(trialCount: 1_000_000, probabilityOfSuccess: 0.5)
    #expect(tiny.probabilityMass(at: 0) == 0)
    #expect(abs(tiny.logProbabilityMass(at: 0) - -693_147.180_559_945_3) < 1e-7)
}

@Test func binomialCumulativeProbabilityMatchesReferenceAndPreservesLogTail() throws {
    let symmetric = try BinomialDistribution(trialCount: 4, probabilityOfSuccess: 0.5)
    let expected = [0.0, 0.0625, 0.3125, 0.6875, 0.9375, 1.0]
    for (offset, count) in (-1 ... 4).enumerated() {
        #expect(abs(try symmetric.cumulativeProbability(atOrBelow: count) - expected[offset]) < 1e-14)
    }

    let skewed = try BinomialDistribution(trialCount: 1_000, probabilityOfSuccess: 0.3)
    let directSum = (0 ... 298).reduce(0.0) { $0 + skewed.probabilityMass(at: $1) }
    #expect(abs(try skewed.cumulativeProbability(atOrBelow: 298) - directSum) < 1e-12)

    let tiny = try BinomialDistribution(trialCount: 1_000_000, probabilityOfSuccess: 0.5)
    #expect(try tiny.cumulativeProbability(atOrBelow: 0) == 0)
    #expect(abs(try tiny.logCumulativeProbability(atOrBelow: 0) - -693_147.180_559_945_3) < 1e-6)

    let smallSuccessChance = try BinomialDistribution(trialCount: 10, probabilityOfSuccess: 1e-20)
    #expect(abs(try smallSuccessChance.logCumulativeProbability(atOrBelow: 0) + 1e-19) < 1e-30)
}

@Test func binomialCumulativeProbabilityHandlesSupportAndDeterministicBoundaries() throws {
    let distribution = try BinomialDistribution(trialCount: 5, probabilityOfSuccess: 0.4)
    #expect(try distribution.cumulativeProbability(atOrBelow: -1) == 0)
    #expect(try distribution.logCumulativeProbability(atOrBelow: -1) == -.infinity)
    #expect(try distribution.cumulativeProbability(atOrBelow: 5) == 1)

    let never = try BinomialDistribution(trialCount: 5, probabilityOfSuccess: 0)
    let always = try BinomialDistribution(trialCount: 5, probabilityOfSuccess: 1)
    #expect(try never.cumulativeProbability(atOrBelow: 0) == 1)
    #expect(try always.cumulativeProbability(atOrBelow: 4) == 0)
    #expect(try always.logCumulativeProbability(atOrBelow: 4) == -.infinity)
}

@Test func continuousUniformDistributionProvidesDensityCDFMomentsAndIntervalProbability() throws {
    let distribution = try ContinuousUniformDistribution(lowerBound: 2, upperBound: 6)
    #expect(distribution.width == 4)
    #expect(distribution.density == 0.25)
    #expect(distribution.expectedValue == 4)
    #expect(distribution.variance == 4.0 / 3.0)
    #expect(distribution.probabilityDensity(at: 1) == 0)
    #expect(distribution.probabilityDensity(at: 2) == 0.25)
    #expect(distribution.probabilityDensity(at: 4) == 0.25)
    #expect(distribution.probabilityDensity(at: 6) == 0.25)
    #expect(distribution.probabilityDensity(at: 7) == 0)
    #expect(distribution.cumulativeProbability(at: 1) == 0)
    #expect(distribution.cumulativeProbability(at: 2) == 0)
    #expect(distribution.cumulativeProbability(at: 4) == 0.5)
    #expect(distribution.cumulativeProbability(at: 6) == 1)
    #expect(distribution.cumulativeProbability(at: 7) == 1)
    #expect(try distribution.probability(in: 3 ... 5) == 0.5)
    #expect(try distribution.probability(in: 0 ... 3) == 0.25)
    #expect(try distribution.probability(in: 5 ... 9) == 0.25)
    #expect(try distribution.probability(in: 8 ... 9) == 0)
    #expect(try distribution.probability(in: 4 ... 4) == 0)
}

@Test func continuousUniformDistributionRejectsUnorderedNonFiniteAndUnrepresentableSupports() throws {
    #expect(throws: ContinuousUniformDistributionError.nonFiniteBounds) {
        try ContinuousUniformDistribution(lowerBound: -.infinity, upperBound: 1)
    }
    #expect(throws: ContinuousUniformDistributionError.invalidBounds) {
        try ContinuousUniformDistribution(lowerBound: 1, upperBound: 1)
    }
    #expect(throws: ContinuousUniformDistributionError.invalidBounds) {
        try ContinuousUniformDistribution(lowerBound: 2, upperBound: 1)
    }
    #expect(throws: ContinuousUniformDistributionError.unrepresentableWidth) {
        try ContinuousUniformDistribution(lowerBound: -Double.greatestFiniteMagnitude, upperBound: Double.greatestFiniteMagnitude)
    }
    #expect(throws: ContinuousUniformDistributionError.unrepresentableWidth) {
        try ContinuousUniformDistribution(lowerBound: 0, upperBound: Double.leastNonzeroMagnitude)
    }
}

@Test func continuousUniformStudyDefinitionRoundTripsCodable() throws {
    let distribution = try ContinuousUniformDistribution(lowerBound: -2, upperBound: 5)
    let study = try ContinuousUniformStudy(distribution: distribution)
    let restored = try JSONDecoder().decode(ContinuousUniformStudy.self, from: JSONEncoder().encode(study))
    #expect(restored == study)
}

@Test func continuousUniformStudyDecodesLegacyDefinitionAndPersistsCompletedRun() async throws {
    let legacy = Data(#"{"distribution":{"lowerBound":-2,"upperBound":5}}"#.utf8)
    let decodedLegacy = try JSONDecoder().decode(ContinuousUniformStudy.self, from: legacy)
    #expect(decodedLegacy.sampleCount == 1_000)
    #expect(decodedLegacy.seed == 1)
    #expect(decodedLegacy.result == nil)

    let legacyCompleted = Data(#"{"distribution":{"lowerBound":0,"upperBound":1},"sampleCount":2,"seed":7,"result":{"distribution":{"lowerBound":0,"upperBound":1},"sampleCount":2,"seed":7,"generatorVersion":"legacy","mean":0.5,"minimum":0.25,"maximum":0.75,"populationVariance":0.0625,"trace":[{"sampleCount":2,"mean":0.5,"minimum":0.25,"maximum":0.75}]}}"#.utf8)
    let restoredLegacyCompleted = try JSONDecoder().decode(ContinuousUniformStudy.self, from: legacyCompleted)
    #expect(restoredLegacyCompleted.result?.empiricalHistogramCounts == nil)

    let study = try ContinuousUniformStudy(distribution: decodedLegacy.distribution, sampleCount: 4, seed: 42)
    let result = try await ContinuousUniformSampler.sample(study.distribution, sampleCount: study.sampleCount, seed: study.seed)
    let completed = try study.completed(with: result)
    let restored = try JSONDecoder().decode(ContinuousUniformStudy.self, from: JSONEncoder().encode(completed))
    #expect(restored == completed)
    #expect(restored.result == result)
    #expect(restored.result?.empiricalHistogramCounts?.reduce(0, +) == 4)
}

@Test func continuousUniformStudyRejectsMismatchedOrMalformedCompletedRun() async throws {
    let distribution = try ContinuousUniformDistribution(lowerBound: 0, upperBound: 1)
    let study = try ContinuousUniformStudy(distribution: distribution, sampleCount: 2, seed: 7)
    let otherSeedResult = try await ContinuousUniformSampler.sample(distribution, sampleCount: 2, seed: 8)
    #expect(throws: ContinuousUniformSamplingError.resultDoesNotMatchStudy) {
        try study.completed(with: otherSeedResult)
    }

    let malformed = Data(#"{"distribution":{"lowerBound":0,"upperBound":1},"sampleCount":2,"seed":7,"result":{"distribution":{"lowerBound":0,"upperBound":1},"sampleCount":2,"seed":7,"generatorVersion":"x","mean":0.5,"minimum":0.4,"maximum":0.6,"populationVariance":-1,"trace":[{"sampleCount":2,"mean":0.5,"minimum":0.4,"maximum":0.6}]}}"#.utf8)
    #expect(throws: ContinuousUniformSamplingError.invalidCompletedResult) {
        try JSONDecoder().decode(ContinuousUniformStudy.self, from: malformed)
    }

    let outOfSupport = Data(#"{"distribution":{"lowerBound":0,"upperBound":1},"sampleCount":2,"seed":7,"result":{"distribution":{"lowerBound":0,"upperBound":1},"sampleCount":2,"seed":7,"generatorVersion":"x","mean":0.5,"minimum":-0.1,"maximum":0.6,"populationVariance":0.01,"trace":[{"sampleCount":2,"mean":0.5,"minimum":-0.1,"maximum":0.6}]}}"#.utf8)
    #expect(throws: ContinuousUniformSamplingError.invalidCompletedResult) {
        try JSONDecoder().decode(ContinuousUniformStudy.self, from: outOfSupport)
    }
}

@Test func continuousUniformSamplerIsReproducibleAndTracksBoundedPrefixSummaries() async throws {
    let distribution = try ContinuousUniformDistribution(lowerBound: -2, upperBound: 2)
    let first = try await ContinuousUniformSampler.sample(distribution, sampleCount: 10_000, seed: 42)
    let second = try await ContinuousUniformSampler.sample(distribution, sampleCount: 10_000, seed: 42)

    #expect(first == second)
    #expect(first.generatorVersion == "SplitMix64-v1 / 53-bit-uniform-[0,1)-v1")
    #expect(first.trace.map(\.sampleCount) == [1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1_024, 2_048, 4_096, 8_192, 10_000])
    #expect(first.minimum != nil && first.minimum! >= -2)
    #expect(first.maximum != nil && first.maximum! <= 2)
    #expect(first.mean != nil && abs(first.mean!) < 0.1)
    #expect(first.populationVariance != nil && abs(first.populationVariance! - 4.0 / 3.0) < 0.1)
    #expect(first.trace.count == 15)
    #expect(abs(first.trace.last!.mean - first.mean!) < 1e-12)
    #expect(first.empiricalHistogramCounts == second.empiricalHistogramCounts)
    #expect(first.empiricalHistogramCounts?.count == ContinuousUniformSampleResult.empiricalHistogramBinCount)
    #expect(first.empiricalHistogramCounts?.reduce(0, +) == first.sampleCount)
}

@Test func continuousUniformEmpiricalHistogramUsesLeftClosedBinsAndIncludesFinalEndpoint() throws {
    let distribution = try ContinuousUniformDistribution(lowerBound: 0, upperBound: 1)
    #expect(ContinuousUniformSampler.empiricalBinIndex(for: 0, in: distribution) == 0)
    #expect(ContinuousUniformSampler.empiricalBinIndex(for: 0.049, in: distribution) == 0)
    #expect(ContinuousUniformSampler.empiricalBinIndex(for: 0.05, in: distribution) == 1)
    #expect(ContinuousUniformSampler.empiricalBinIndex(for: 0.5, in: distribution) == 10)
    #expect(ContinuousUniformSampler.empiricalBinIndex(for: 1, in: distribution) == 19)
}

@Test func continuousUniformStudyRejectsHistogramCountsThatDoNotMatchSampleCount() throws {
    let counts = [1] + Array(repeating: 0, count: ContinuousUniformSampleResult.empiricalHistogramBinCount - 1)
    let result: [String: Any] = [
        "distribution": ["lowerBound": 0, "upperBound": 1],
        "sampleCount": 2,
        "seed": 7,
        "generatorVersion": "test",
        "mean": 0.5,
        "minimum": 0.25,
        "maximum": 0.75,
        "populationVariance": 0.0625,
        "trace": [["sampleCount": 2, "mean": 0.5, "minimum": 0.25, "maximum": 0.75]],
        "empiricalHistogramCounts": counts,
    ]
    let study: [String: Any] = [
        "distribution": ["lowerBound": 0, "upperBound": 1],
        "sampleCount": 2,
        "seed": 7,
        "result": result,
    ]
    let data = try JSONSerialization.data(withJSONObject: study)

    #expect(throws: ContinuousUniformSamplingError.invalidCompletedResult) {
        try JSONDecoder().decode(ContinuousUniformStudy.self, from: data)
    }
}

@Test func continuousUniformSamplerDefinesZeroSamplesAndRejectsNegativeCount() async throws {
    let distribution = try ContinuousUniformDistribution(lowerBound: 0, upperBound: 1)
    let empty = try await ContinuousUniformSampler.sample(distribution, sampleCount: 0, seed: 1)
    #expect(empty.mean == nil)
    #expect(empty.minimum == nil)
    #expect(empty.maximum == nil)
    #expect(empty.populationVariance == nil)
    #expect(empty.trace.isEmpty)
    await #expect(throws: ContinuousUniformSamplingError.negativeSampleCount) {
        try await ContinuousUniformSampler.sample(distribution, sampleCount: -1, seed: 1)
    }
}

@Test func continuousUniformSamplerMatchesFixedGeneratorAndMappingVector() async throws {
    let distribution = try ContinuousUniformDistribution(lowerBound: -2, upperBound: 2)
    let result = try await ContinuousUniformSampler.sample(distribution, sampleCount: 4, seed: 42)

    #expect(result.trace.count == 3)
    #expect(result.trace.map(\.sampleCount) == [1, 2, 4])
    #expect(result.trace[0].mean == 0.966_259_515_087_293_2)
    #expect(result.trace[1].mean == -0.197_049_456_702_513_17)
    #expect(result.trace[2].mean == -0.475_732_881_572_480_4)
    #expect(result.minimum == -1.360_358_428_492_319_6)
    #expect(result.maximum == 0.966_259_515_087_293_2)
    #expect(result.populationVariance == 0.762_912_320_874_328_6)
}

@Test func continuousUniformSamplerReportsSparseMonotonicProgressAndFinalCount() async throws {
    let distribution = try ContinuousUniformDistribution(lowerBound: 0, upperBound: 1)
    let progress = SamplingProgressRecorder()
    let result = try await ContinuousUniformSampler.sample(
        distribution,
        sampleCount: 10_001,
        seed: 1,
        progress: { progress.append($0) }
    )
    let values = progress.snapshot()

    #expect(values.first == 0)
    #expect(values.last == result.sampleCount)
    #expect(values == values.sorted())
    #expect(values.count <= 102)
    #expect(result.sampleCount == 10_001)
}

@Test func continuousUniformSamplerHonorsCancellationWithoutReturningPartialResult() async throws {
    let distribution = try ContinuousUniformDistribution(lowerBound: 0, upperBound: 1)
    let task = Task {
        try await ContinuousUniformSampler.sample(distribution, sampleCount: 100_000, seed: 1)
    }
    task.cancel()
    await #expect(throws: CancellationError.self) {
        try await task.value
    }
}

@Test func continuousUniformVarianceReportsWhenBinary64CannotRepresentIt() throws {
    let narrow = try ContinuousUniformDistribution(lowerBound: 0, upperBound: 1e-162)
    let wide = try ContinuousUniformDistribution(lowerBound: 0, upperBound: 1e200)
    #expect(narrow.variance == nil)
    #expect(wide.variance == nil)
    #expect(narrow.density.isFinite)
    #expect(wide.density.isFinite)
}

@Test func binomialDistributionDefinesSupportAndDeterministicBoundaries() throws {
    let empty = try BinomialDistribution(trialCount: 0, probabilityOfSuccess: 0.4)
    #expect(empty.expectedValue == 0)
    #expect(empty.variance == 0)
    #expect(empty.probabilityMass(at: 0) == 1)
    #expect(empty.probabilityMass(at: -1) == 0)
    #expect(empty.probabilityMass(at: 1) == 0)

    let noSuccess = try BinomialDistribution(trialCount: 5, probabilityOfSuccess: 0)
    let allSuccess = try BinomialDistribution(trialCount: 5, probabilityOfSuccess: 1)
    #expect(noSuccess.probabilityMass(at: 0) == 1)
    #expect(noSuccess.probabilityMass(at: 1) == 0)
    #expect(allSuccess.probabilityMass(at: 5) == 1)
    #expect(allSuccess.probabilityMass(at: 4) == 0)
    #expect(noSuccess.probabilityMass(at: -1) == 0)
    #expect(allSuccess.probabilityMass(at: 6) == 0)
}

@Test func binomialDistributionRejectsInvalidParameters() {
    #expect(throws: BinomialDistributionError.negativeTrialCount) {
        try BinomialDistribution(trialCount: -1, probabilityOfSuccess: 0.5)
    }
    #expect(throws: BinomialDistributionError.probabilityOutsideUnitInterval) {
        try BinomialDistribution(trialCount: 1, probabilityOfSuccess: .nan)
    }
    #expect(throws: BinomialDistributionError.probabilityOutsideUnitInterval) {
        try BinomialDistribution(trialCount: 1, probabilityOfSuccess: 1.1)
    }
}

@Test func binomialDistributionDecodingRejectsInvalidParameters() throws {
    let decoder = JSONDecoder()
    #expect(throws: BinomialDistributionError.negativeTrialCount) {
        try decoder.decode(BinomialDistribution.self, from: Data(#"{"trialCount":-1,"probabilityOfSuccess":0.5}"#.utf8))
    }
    #expect(throws: BinomialDistributionError.probabilityOutsideUnitInterval) {
        try decoder.decode(BinomialDistribution.self, from: Data(#"{"trialCount":1,"probabilityOfSuccess":1.1}"#.utf8))
    }
}

@Test func csvImportPreservesMissingAndInvalidNumericCells() throws {
    let csv = Data("name,score\r\n\"Ada, Lovelace\",80\r\nLin,\r\nGrace,not-recorded\r\n\"Alan\nTuring\",100\r\n".utf8)
    let table = try CSVImporter.importTable(csv, options: CSVImportOptions(numericColumns: ["score"]))

    #expect(table.rowIDs.count == 4)
    #expect(table.columns[0].cells[0] == .text("Ada, Lovelace"))
    #expect(table.columns[0].cells[3] == .text("Alan\nTuring"))
    #expect(table.columns[1].cells[1] == .missing)
    #expect(table.columns[1].cells[2] == .invalid(rawValue: "not-recorded", issue: .notNumeric))
}

@Test func csvTabDelimiterUsesSameQuotingMissingValuesAndValidation() throws {
    let bytes = Data("\u{FEFF}id\tnote\tflag\r\n001\t\"a,b\t\u{597d}\"\t\r\n002\t\"line 1\nline 2\"\t=1+2".utf8)
    let info = try CSVImporter.preview(bytes, delimiter: .tab)
    #expect(info.headers == ["id", "note", "flag"])
    #expect(info.sampleRows == [["001", "a,b\t好", ""], ["002", "line 1\nline 2", "=1+2"]])
    let table = try CSVImporter.importTable(bytes, options: .init(numericColumns: []), delimiter: .tab)
    #expect(table.columns[0].cells == [.text("001"), .text("002")])
    #expect(table.columns[2].cells == [.missing, .text("=1+2")])
    let ragged = Data("a\tb\n1,2\n".utf8)
    #expect(throws: CSVImportError.inconsistentFieldCount(record: 2, expected: 2, actual: 1)) {
        try CSVImporter.preview(ragged, delimiter: .tab)
    }
    #expect(throws: CSVImportError.malformedQuoting(atByte: 7)) {
        try CSVImporter.preview(Data("a\tb\n\"x\",y".utf8), delimiter: .tab)
    }
}

@Test func csvPreviewUsesParsedHeadersAndShowsAtMostFiveSampleRows() throws {
    let csv = Data("\u{FEFF}\"student,name\",score,note\r\n\"Ada, Lovelace\",80,\"line 1\nline 2\"\r\nLin,,\r\nGrace,not-recorded,ready\r\nA,1,a\r\nB,2,b\r\nC,3,c\r\n".utf8)

    let preview = try CSVImporter.preview(csv)

    #expect(preview.headers == ["student,name", "score", "note"])
    #expect(preview.sampleRows == [
        ["Ada, Lovelace", "80", "line 1\nline 2"],
        ["Lin", "", ""],
        ["Grace", "not-recorded", "ready"],
        ["A", "1", "a"],
        ["B", "2", "b"],
    ])
    #expect(preview.totalRowCount == 6)
}

@Test func csvPreviewRejectsInvalidSchemaAndRaggedRows() {
    #expect(throws: CSVImportError.emptyHeader(index: 1)) {
        try CSVImporter.preview(Data("name,,score\nAda,Grace,80\n".utf8))
    }
    #expect(throws: CSVImportError.duplicateHeader("score")) {
        try CSVImporter.preview(Data("score,score\n1,2\n".utf8))
    }
    #expect(throws: CSVImportError.inconsistentFieldCount(record: 2, expected: 2, actual: 1)) {
        try CSVImporter.preview(Data("name,score\nAda\n".utf8))
    }
}

@Test func csvPreviewValidatesAllRowsButRetainsOnlyTheFirstFiveSamples() throws {
    var csv = Data("record,value\n".utf8)
    for index in 0 ..< 10_000 {
        csv.append(contentsOf: "row-\(index),\(index)\n".utf8)
    }

    let preview = try CSVImporter.preview(csv)

    #expect(preview.totalRowCount == 10_000)
    #expect(preview.sampleRows == [
        ["row-0", "0"], ["row-1", "1"], ["row-2", "2"], ["row-3", "3"], ["row-4", "4"],
    ])
}

@Test func csvPreviewAndImportRejectInvalidUTF8() {
    let csv = Data([0x78, 0x0A, 0xFF])

    #expect(throws: CSVImportError.invalidUTF8) { try CSVImporter.preview(csv) }
    #expect(throws: CSVImportError.invalidUTF8) {
        try CSVImporter.importTable(csv, options: CSVImportOptions(numericColumns: []))
    }

    let invalidSecondField = Data([0x78, 0x2C, 0x79, 0x0A, 0x61, 0x2C, 0xFF])
    #expect(throws: CSVImportError.invalidUTF8) { try CSVImporter.preview(invalidSecondField) }
    #expect(throws: CSVImportError.invalidUTF8) {
        try CSVImporter.importTable(invalidSecondField, options: CSVImportOptions(numericColumns: []))
    }

    let malformedSyntaxBeforeInvalidUTF8 = Data([0x78, 0x0A, 0x22, 0x75, 0x6E, 0x74, 0x65, 0x72, 0x6D, 0x69, 0x6E, 0x61, 0x74, 0x65, 0x64, 0xFF])
    #expect(throws: CSVImportError.invalidUTF8) { try CSVImporter.preview(malformedSyntaxBeforeInvalidUTF8) }
}

@Test func csvUTF8ViewPreservesUnicodeAndBOMErrorOffsets() throws {
    let unicodeCSV = Data("\u{FEFF}name,note\nZoë,雪🙂\n".utf8)
    let preview = try CSVImporter.preview(unicodeCSV)
    let table = try CSVImporter.importTable(unicodeCSV, options: CSVImportOptions(numericColumns: []))

    #expect(preview.headers == ["name", "note"])
    #expect(preview.sampleRows == [["Zoë", "雪🙂"]])
    #expect(table.columns[0].cells == [.text("Zoë")])
    #expect(table.columns[1].cells == [.text("雪🙂")])

    let malformedAfterBOM = Data("\u{FEFF}x,y\n1,2\n\"bad\"x\n".utf8)
    let expectedOffset = Data("x,y\n1,2\n\"bad\"".utf8).count
    #expect(throws: CSVImportError.malformedQuoting(atByte: expectedOffset)) {
        try CSVImporter.preview(malformedAfterBOM)
    }
}

@Test func csvSyntaxErrorsKeepPrecedenceOverDeferredSchemaErrors() {
    let malformedAfterRaggedRow = Data("x,y\n1\n\"unterminated".utf8)
    let malformedOffset = malformedAfterRaggedRow.count

    #expect(throws: CSVImportError.malformedQuoting(atByte: malformedOffset)) {
        try CSVImporter.preview(malformedAfterRaggedRow)
    }
    #expect(throws: CSVImportError.malformedQuoting(atByte: malformedOffset)) {
        try CSVImporter.importTable(malformedAfterRaggedRow, options: CSVImportOptions(numericColumns: []))
    }
    #expect(throws: CSVImportError.unknownNumericColumn("missing")) {
        try CSVImporter.importTable(Data("x,y\n1\n".utf8), options: CSVImportOptions(numericColumns: ["missing"]))
    }
}

@Test func csvExportQuotesFieldsAndReportsTypedTableInformationLoss() throws {
    let rows = [RowID(rawValue: "export-1"), RowID(rawValue: "export-2"), RowID(rawValue: "export-3")]
    let table = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: ColumnID(rawValue: "name"), name: "name", kind: .text, cells: [
            .text("Ada, Lovelace"), .text("Grace"), .text("Alan"),
        ]),
        DataColumn(id: ColumnID(rawValue: "note"), name: "note", kind: .text, cells: [
            .text("said \"hi\""), .text("line1\nline2"), .text("plain"),
        ]),
        DataColumn(id: ColumnID(rawValue: "count"), name: "count", kind: .number, cells: [
            .number(1.25), .missing, .invalid(rawValue: "not,recorded", issue: .notNumeric),
        ]),
        DataColumn(id: ColumnID(rawValue: "active"), name: "active", kind: .boolean, cells: [
            .boolean(true), .boolean(false), .boolean(true),
        ]),
        DataColumn(id: ColumnID(rawValue: "empty"), name: "empty", kind: .text, cells: [
            .text(""), .missing, .text(""),
        ]),
    ])

    let artifact = CSVExporter.export(table)
    let csv = try #require(String(data: artifact.data, encoding: .utf8))

    #expect(csv == "name,note,count,active,empty\r\n\"Ada, Lovelace\",\"said \"\"hi\"\"\",1.25,true,\r\nGrace,\"line1\nline2\",,false,\r\nAlan,plain,\"not,recorded\",true,\r\n")
    #expect(artifact.losses == [
        .stableRowAndColumnIdentityNotEncoded,
        .columnKindsNotEncoded,
        .missingCellsUseEmptyFields,
        .invalidStateNotEncoded,
        .emptyTextSharesMissingEncoding,
    ])
}

@Test func csvImportAppliesExplicitNumericCategoryAndTextColumnKinds() throws {
    let csv = Data("group,score,note\nA,1,first\n,2,\nB,not-recorded,last\n".utf8)
    let table = try CSVImporter.importTable(csv, options: CSVImportOptions(
        numericColumns: ["score"], additionalMissingTokens: ["not-recorded"], categoryColumns: ["group"]
    ))

    #expect(table.columns.map(\.kind) == [.category, .number, .text])
    #expect(table.columns[0].cells == [.category("A"), .missing, .category("B")])
    #expect(table.columns[1].cells == [.number(1), .number(2), .missing])
    #expect(table.columns[2].cells == [.text("first"), .missing, .text("last")])
}

@Test func csvImportRejectsUnknownCategoryAndConflictingColumnKinds() {
    #expect(throws: CSVImportError.unknownCategoryColumn("group")) {
        try CSVImporter.importTable(Data("score\n1\n".utf8), options: CSVImportOptions(
            numericColumns: [], categoryColumns: ["group"]
        ))
    }
    #expect(throws: CSVImportError.conflictingColumnTypes("group")) {
        try CSVImporter.importTable(Data("group\nA\n".utf8), options: CSVImportOptions(
            numericColumns: ["group"], categoryColumns: ["group"]
        ))
    }
}

@Test func csvImportRejectsAmbiguousSchemaAndMalformedRows() {
    #expect(throws: CSVImportError.duplicateHeader("x")) {
        try CSVImporter.importTable(Data("x,x\n1,2\n".utf8), options: CSVImportOptions(numericColumns: []))
    }
    #expect(throws: CSVImportError.inconsistentFieldCount(record: 2, expected: 2, actual: 1)) {
        try CSVImporter.importTable(Data("x,y\n1\n".utf8), options: CSVImportOptions(numericColumns: []))
    }
    #expect(throws: CSVImportError.malformedQuoting(atByte: 15)) {
        try CSVImporter.importTable(Data("x\n\"unterminated".utf8), options: CSVImportOptions(numericColumns: []))
    }
}

@Test func descriptiveStatisticsUseExplicitMissingAndVariancePolicies() throws {
    let table = try studentsTable()
    let column = try #require(table.columns.first(where: { $0.name == "score" }))
    let population = try DescriptiveStatistics.summarize(
        table, columnID: column.id, missingPolicy: .excludeRows, varianceConvention: .population
    )
    let sample = try DescriptiveStatistics.summarize(
        table, columnID: column.id, missingPolicy: .excludeRows, varianceConvention: .sample
    )

    #expect(population.totalRows == 5)
    #expect(population.validRows == 3)
    #expect(population.missingRows == 1)
    #expect(population.invalidRows == 1)
    #expect(population.excludedRows == 2)
    #expect(population.minimum == 80)
    #expect(population.maximum == 100)
    #expect(population.mean == 90)
    #expect(abs(population.variance - (200.0 / 3.0)) < 1e-12)
    #expect(sample.variance == 100)
    #expect(population.representation == .binary64Approximate)
}

@Test func sampleMeanInferenceUsesStudentTAndNormalizesVarianceConvention() throws {
    let table = try studentsTable()
    let score = try #require(table.columns.first(where: { $0.name == "score" }))
    let populationSummary = try DescriptiveStatistics.summarize(
        table, columnID: score.id, missingPolicy: .excludeRows, varianceConvention: .population
    )
    let sampleSummary = try DescriptiveStatistics.summarize(
        table, columnID: score.id, missingPolicy: .excludeRows, varianceConvention: .sample
    )

    let interval = try SampleMeanInference.confidenceInterval(for: populationSummary, at: .ninetyFive)
    let sampleVarianceInterval = try SampleMeanInference.confidenceInterval(for: sampleSummary, at: .ninetyFive)

    #expect(interval.degreesOfFreedom == 2)
    #expect(abs(interval.standardError - (10 / sqrt(3))) < 1e-12)
    #expect(abs(interval.lowerBound - 65.158_622_882_496_7) < 1e-9)
    #expect(abs(interval.upperBound - 114.841_377_117_503_3) < 1e-9)
    #expect(abs(sampleVarianceInterval.lowerBound - interval.lowerBound) < 1e-12)
    #expect(abs(sampleVarianceInterval.upperBound - interval.upperBound) < 1e-12)
}

@Test func sampleMeanInferenceReportsInsufficientAndDegenerateSamples() throws {
    let one = try CSVImporter.importTable(Data("x\n5\n".utf8), options: CSVImportOptions(numericColumns: ["x"]))
    let oneSummary = try DescriptiveStatistics.summarize(
        one, columnID: one.columns[0].id, missingPolicy: .reject, varianceConvention: .population
    )
    #expect(throws: SampleMeanInferenceError.insufficientObservations(required: 2, actual: 1)) {
        try SampleMeanInference.confidenceInterval(for: oneSummary, at: .ninetyFive)
    }

    let constant = try CSVImporter.importTable(Data("x\n5\n5\n5\n".utf8), options: CSVImportOptions(numericColumns: ["x"]))
    let constantSummary = try DescriptiveStatistics.summarize(
        constant, columnID: constant.columns[0].id, missingPolicy: .reject, varianceConvention: .population
    )
    #expect(throws: SampleMeanInferenceError.zeroVariance) {
        try SampleMeanInference.confidenceInterval(for: constantSummary, at: .ninetyFive)
    }
}

@Test func categoricalStatisticsCountInStableOrderAndApplyMissingPolicy() throws {
    let rows = (1...5).map { RowID(rawValue: "category-row-\($0)") }
    let categoryID = ColumnID(rawValue: "category-col")
    let table = try DataTable(rowIDs: rows, columns: [
        DataColumn(
            id: categoryID,
            name: "Group",
            kind: .category,
            cells: [.category("Red"), .category("Blue"), .category("Red"), .missing,
                    .invalid(rawValue: "?", issue: .notNumeric)]
        )
    ])

    let summary = try CategoricalStatistics.summarize(
        table, columnID: categoryID, missingPolicy: .excludeRows
    )
    #expect(summary.totalRows == 5)
    #expect(summary.validRows == 3)
    #expect(summary.missingRows == 1)
    #expect(summary.invalidRows == 1)
    #expect(summary.excludedRows == 2)
    #expect(summary.frequencies == [
        CategoryFrequency(category: "Blue", count: 1),
        CategoryFrequency(category: "Red", count: 2),
    ])
    #expect(throws: StatisticsError.valuesRequireExclusion(missing: 1, invalid: 1)) {
        try CategoricalStatistics.summarize(table, columnID: categoryID, missingPolicy: .reject)
    }
}

@Test func categoricalStatisticsRejectWrongColumnAndEmptyValidSample() throws {
    let table = try CSVImporter.importTable(
        Data("score,group\n1,A\n2,B\n".utf8),
        options: CSVImportOptions(numericColumns: ["score"])
    )
    #expect(throws: StatisticsError.nonCategoricalColumn(table.columns[0].id)) {
        try CategoricalStatistics.summarize(table, columnID: table.columns[0].id, missingPolicy: .excludeRows)
    }
    #expect(throws: StatisticsError.columnNotFound(ColumnID(rawValue: "missing"))) {
        try CategoricalStatistics.summarize(
            table, columnID: ColumnID(rawValue: "missing"), missingPolicy: .excludeRows
        )
    }

    let category = try DataTable(rowIDs: [RowID(rawValue: "only-missing")], columns: [
        DataColumn(id: ColumnID(rawValue: "group"), name: "Group", kind: .category, cells: [.missing])
    ])
    #expect(throws: StatisticsError.emptySample) {
        try CategoricalStatistics.summarize(
            category, columnID: category.columns[0].id, missingPolicy: .excludeRows
        )
    }
}

@Test func categoryTransformPipelineReplaysInOrderAndPreservesSourceIdentity() throws {
    let groupID = ColumnID(rawValue: "group")
    let scoreID = ColumnID(rawValue: "score")
    let rowIDs = (1...5).map { RowID(rawValue: "transform-row-\($0)") }
    let source = try DataTable(rowIDs: rowIDs, columns: [
        DataColumn(id: groupID, name: "Group", kind: .category, cells: [
            .category("A"), .category("B"), .category("A"), .missing, .category("B"),
        ]),
        DataColumn(id: scoreID, name: "Score", kind: .number, cells: [
            .number(10), .number(20), .number(30), .number(40), .number(50),
        ]),
    ])
    let pipeline = DataTransformPipeline(steps: [
        .categoryEquals(columnID: groupID, value: "B"),
        .categoryEquals(columnID: groupID, value: "B"),
    ])

    let result = try pipeline.execute(on: source)
    #expect(result.table.rowIDs == [rowIDs[1], rowIDs[4]])
    #expect(result.table.column(id: scoreID)?.cells == [.number(20), .number(50)])
    #expect(result.receipts.map(\.excludedRows) == [3, 0])
    #expect(result.receipts.map(\.outputRows) == [2, 2])
    #expect(source.rowIDs == rowIDs)
    #expect(source.columns[0].cells[3] == .missing)
}

@Test func emptyTransformPipelineReturnsTheSourceTableWithoutReceipts() throws {
    let source = try DataTable(rowIDs: [RowID(rawValue: "source-row")], columns: [
        DataColumn(
            id: ColumnID(rawValue: "source-value"),
            name: "Value",
            kind: .number,
            cells: [.number(12)]
        ),
    ])

    let result = try DataTransformPipeline().execute(on: source)

    #expect(result.table == source)
    #expect(result.receipts.isEmpty)
    #expect(result.groupedNumericSummary == nil)
}

@Test func categoryTransformPipelineRejectsMissingOrWrongColumnAndEmptyValue() throws {
    let numericID = ColumnID(rawValue: "numeric")
    let categoryID = ColumnID(rawValue: "category")
    let table = try DataTable(rowIDs: [RowID(rawValue: "row")], columns: [
        DataColumn(id: numericID, name: "Score", kind: .number, cells: [.number(1)]),
        DataColumn(id: categoryID, name: "Group", kind: .category, cells: [.category("A")]),
    ])
    #expect(throws: DataTransformError.columnNotFound(ColumnID(rawValue: "absent"))) {
        try DataTransformPipeline(steps: [.categoryEquals(columnID: ColumnID(rawValue: "absent"), value: "A")])
            .execute(on: table)
    }
    #expect(throws: DataTransformError.columnIsNotCategorical(table.columns[0].id)) {
        try DataTransformPipeline(steps: [.categoryEquals(columnID: table.columns[0].id, value: "1")])
            .execute(on: table)
    }
    #expect(throws: DataTransformError.emptyCategoryValue) {
        try DataTransformPipeline(steps: [.categoryEquals(columnID: categoryID, value: "")])
            .execute(on: table)
    }
}

@Test func categoryTransformPipelineCanRemoveOneOrderedStep() throws {
    let groupID = ColumnID(rawValue: "group")
    let rowIDs = [RowID(rawValue: "row-a"), RowID(rawValue: "row-b"), RowID(rawValue: "row-c")]
    let source = try DataTable(rowIDs: rowIDs, columns: [
        DataColumn(id: groupID, name: "Group", kind: .category, cells: [
            .category("A"), .category("B"), .category("A"),
        ]),
    ])
    let pipeline = DataTransformPipeline(steps: [
        .categoryEquals(columnID: groupID, value: "A"),
        .categoryEquals(columnID: groupID, value: "B"),
    ])

    let edited = try pipeline.removingStep(at: 1)
    #expect(edited.steps == [.categoryEquals(columnID: groupID, value: "A")])
    #expect(try edited.execute(on: source).table.rowIDs == [rowIDs[0], rowIDs[2]])
    #expect(pipeline.steps.count == 2)
    #expect(throws: DataTransformError.stepIndexOutOfRange(2)) {
        try pipeline.removingStep(at: 2)
    }
}

@Test func replacingComputedColumnPreservesIdentityAndRejectsOtherSteps() throws {
    let sourceID = ColumnID(rawValue: "replace-computed-source")
    let outputID = ColumnID(rawValue: "replace-computed-output")
    let downstreamID = ColumnID(rawValue: "replace-computed-downstream")
    let original = DataTransformPipeline(steps: [
        .computedNumericColumn(id: outputID, name: "Double", expression: .multiply(.column(sourceID), .number("2"))),
        .computedNumericColumn(id: downstreamID, name: "Quadruple", expression: .multiply(.column(outputID), .number("2"))),
    ])

    let edited = try original.replacingComputedNumericColumn(
        at: 0,
        name: "Triple",
        expression: .multiply(.column(sourceID), .number("3"))
    )

    #expect(edited.steps == [
        .computedNumericColumn(id: outputID, name: "Triple", expression: .multiply(.column(sourceID), .number("3"))),
        .computedNumericColumn(id: downstreamID, name: "Quadruple", expression: .multiply(.column(outputID), .number("2"))),
    ])
    #expect(original.steps.first == .computedNumericColumn(
        id: outputID,
        name: "Double",
        expression: .multiply(.column(sourceID), .number("2"))
    ))
    #expect(throws: DataTransformError.stepIsNotComputedNumericColumn(0)) {
        try DataTransformPipeline(steps: [.requireValidValue(columnID: sourceID)])
            .replacingComputedNumericColumn(at: 0, name: "x", expression: .column(sourceID))
    }
}

@Test func movingTransformStepReplaysTheNewOrderWithoutMutatingTheOriginalPipeline() throws {
    let valueID = ColumnID(rawValue: "ordered-value")
    let rows = [RowID(rawValue: "ordered-missing"), RowID(rawValue: "ordered-two")]
    let source = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: valueID, name: "Value", kind: .number, cells: [.missing, .number(2)]),
    ])
    let pipeline = DataTransformPipeline(steps: [
        .replaceMissingNumber(columnID: valueID, value: 1),
        .numberBetween(columnID: valueID, minimum: 0, maximum: 1),
    ])

    let replacementBeforeFilter = try pipeline.execute(on: source)
    let filterBeforeReplacement = try pipeline.movingStep(from: 0, to: 1)
    let reorderedResult = try filterBeforeReplacement.execute(on: source)

    #expect(replacementBeforeFilter.table.rowIDs == [rows[0]])
    #expect(reorderedResult.table.rowIDs.isEmpty)
    #expect(filterBeforeReplacement.steps == [
        .numberBetween(columnID: valueID, minimum: 0, maximum: 1),
        .replaceMissingNumber(columnID: valueID, value: 1),
    ])
    #expect(pipeline.steps.first == .replaceMissingNumber(columnID: valueID, value: 1))
    #expect(source.column(id: valueID)?.cells == [.missing, .number(2)])
    #expect(throws: DataTransformError.stepIndexOutOfRange(2)) {
        try pipeline.movingStep(from: 0, to: 2)
    }
}

@Test func projectionTransformPreservesColumnIdentityAndSourceWhileFollowingStepUsesProjectedSchema() throws {
    let groupID = ColumnID(rawValue: "projection-group")
    let scoreID = ColumnID(rawValue: "projection-score")
    let noteID = ColumnID(rawValue: "projection-note")
    let rows = (1...3).map { RowID(rawValue: "projection-row-\($0)") }
    let source = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: groupID, name: "Group", kind: .category, cells: [
            .category("A"), .category("B"), .category("A"),
        ]),
        DataColumn(id: scoreID, name: "Score", kind: .number, cells: [
            .number(10), .number(20), .number(30),
        ]),
        DataColumn(id: noteID, name: "Note", kind: .text, cells: [
            .text("x"), .text("y"), .text("z"),
        ]),
    ])
    let pipeline = DataTransformPipeline(steps: [
        .projectColumns(columnIDs: [scoreID, groupID]),
        .categoryEquals(columnID: groupID, value: "A"),
    ])

    let result = try pipeline.execute(on: source)
    #expect(result.table.columns.map(\.id) == [scoreID, groupID])
    #expect(result.table.rowIDs == [rows[0], rows[2]])
    #expect(result.table.column(id: scoreID)?.cells == [.number(10), .number(30)])
    #expect(result.receipts.map(\.inputColumns) == [3, 2])
    #expect(result.receipts.map(\.outputColumns) == [2, 2])
    #expect(pipeline.referencedColumnIDs == [scoreID, groupID])
    #expect(source.columns.map(\.id) == [groupID, scoreID, noteID])
    #expect(source.rowIDs == rows)
}

@Test func projectionTransformRejectsEmptyDuplicateUnknownAndLaterRemovedColumnUse() throws {
    let firstID = ColumnID(rawValue: "projection-first")
    let secondID = ColumnID(rawValue: "projection-second")
    let source = try DataTable(rowIDs: [RowID(rawValue: "projection-row")], columns: [
        DataColumn(id: firstID, name: "First", kind: .number, cells: [.number(1)]),
        DataColumn(id: secondID, name: "Second", kind: .number, cells: [.number(2)]),
    ])
    #expect(throws: DataTransformError.emptyProjection) {
        try DataTransformPipeline(steps: [.projectColumns(columnIDs: [])]).execute(on: source)
    }
    #expect(throws: DataTransformError.duplicateProjectedColumn) {
        try DataTransformPipeline(steps: [.projectColumns(columnIDs: [firstID, firstID])]).execute(on: source)
    }
    let missingID = ColumnID(rawValue: "projection-unknown")
    #expect(throws: DataTransformError.columnNotFound(missingID)) {
        try DataTransformPipeline(steps: [.projectColumns(columnIDs: [missingID])]).execute(on: source)
    }
    #expect(throws: DataTransformError.columnNotFound(secondID)) {
        try DataTransformPipeline(steps: [
            .projectColumns(columnIDs: [firstID]),
            .numberBetween(columnID: secondID, minimum: 0, maximum: 3),
        ]).execute(on: source)
    }
}

@Test func projectionTransformDefinitionRoundTripsCodable() throws {
    let pipeline = DataTransformPipeline(steps: [
        .projectColumns(columnIDs: [ColumnID(rawValue: "a"), ColumnID(rawValue: "b")]),
    ])
    let restored = try JSONDecoder().decode(DataTransformPipeline.self, from: JSONEncoder().encode(pipeline))
    #expect(restored == pipeline)
}

@Test func groupedNumericStatisticsSummarizeJointRowsAndApplyMissingPolicy() throws {
    let groupID = ColumnID(rawValue: "grouped-class")
    let valueID = ColumnID(rawValue: "grouped-score")
    let rows = (0..<6).map { RowID(rawValue: "grouped-row-\($0)") }
    let table = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: groupID, name: "Class", kind: .category, cells: [
            .category("A"), .category("B"), .category("A"), .missing, .category("C"), .category("D"),
        ]),
        DataColumn(id: valueID, name: "Score", kind: .number, cells: [
            .number(1), .number(10), .number(3), .number(2), .missing,
            .invalid(rawValue: "bad", issue: .notNumeric),
        ]),
    ])

    let population = try GroupedNumericStatistics.summarize(
        table, groupColumnID: groupID, valueColumnID: valueID,
        missingPolicy: .excludeRows, varianceConvention: .population
    )
    #expect(population.totalRows == 6)
    #expect(population.validRows == 3)
    #expect(population.missingRows == 2)
    #expect(population.invalidRows == 1)
    #expect(population.groups.map(\.category) == ["A", "B"])
    #expect(population.groups[0].count == 2)
    #expect(population.groups[0].mean == 2)
    #expect(population.groups[0].variance == 1)
    #expect(population.groups[1].mean == 10)
    #expect(population.groups[1].variance == 0)

    let sample = try GroupedNumericStatistics.summarize(
        table, groupColumnID: groupID, valueColumnID: valueID,
        missingPolicy: .excludeRows, varianceConvention: .sample
    )
    #expect(sample.groups[0].variance == 2)
    #expect(sample.groups[1].variance == nil)
    #expect(sample.groups[1].count == 1)

    #expect(throws: StatisticsError.valuesRequireExclusion(missing: 2, invalid: 1)) {
        try GroupedNumericStatistics.summarize(
            table, groupColumnID: groupID, valueColumnID: valueID,
            missingPolicy: .reject, varianceConvention: .population
        )
    }
}

@Test func groupedNumericStatisticsRejectWrongColumnsAndEmptyJointSample() throws {
    let groupID = ColumnID(rawValue: "grouped-group")
    let numberID = ColumnID(rawValue: "grouped-number")
    let textID = ColumnID(rawValue: "grouped-text")
    let table = try DataTable(rowIDs: [RowID(rawValue: "grouped-row")], columns: [
        DataColumn(id: groupID, name: "Group", kind: .category, cells: [.category("A")]),
        DataColumn(id: numberID, name: "Value", kind: .number, cells: [.missing]),
        DataColumn(id: textID, name: "Text", kind: .text, cells: [.text("x")]),
    ])
    #expect(throws: StatisticsError.nonCategoricalColumn(numberID)) {
        try GroupedNumericStatistics.summarize(
            table, groupColumnID: numberID, valueColumnID: numberID,
            missingPolicy: .excludeRows, varianceConvention: .population
        )
    }
    #expect(throws: StatisticsError.nonNumericColumn(textID)) {
        try GroupedNumericStatistics.summarize(
            table, groupColumnID: groupID, valueColumnID: textID,
            missingPolicy: .excludeRows, varianceConvention: .population
        )
    }
    #expect(throws: StatisticsError.emptySample) {
        try GroupedNumericStatistics.summarize(
            table, groupColumnID: groupID, valueColumnID: numberID,
            missingPolicy: .excludeRows, varianceConvention: .population
        )
    }
}

@Test func groupedSummaryTransformUsesFilteredProjectedRowsAndMustBeTerminal() throws {
    let groupID = ColumnID(rawValue: "summary-group")
    let valueID = ColumnID(rawValue: "summary-value")
    let noteID = ColumnID(rawValue: "summary-note")
    let rows = (0..<3).map { RowID(rawValue: "summary-row-\($0)") }
    let table = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: groupID, name: "Group", kind: .category, cells: [
            .category("A"), .category("B"), .category("A"),
        ]),
        DataColumn(id: valueID, name: "Value", kind: .number, cells: [
            .number(2), .number(100), .number(4),
        ]),
        DataColumn(id: noteID, name: "Note", kind: .text, cells: [.text("x"), .text("y"), .text("z")]),
    ])
    let summaryStep = DataTransformStep.groupedNumericSummary(
        groupColumnID: groupID, valueColumnID: valueID,
        missingPolicy: .excludeRows, varianceConvention: .population
    )
    let result = try DataTransformPipeline(steps: [
        .projectColumns(columnIDs: [valueID, groupID]),
        .categoryEquals(columnID: groupID, value: "A"),
        summaryStep,
    ]).execute(on: table)
    #expect(result.table.columns.map(\.id) == [valueID, groupID])
    #expect(result.table.rowIDs == [rows[0], rows[2]])
    #expect(result.groupedNumericSummary?.groups.map(\.category) == ["A"])
    #expect(result.groupedNumericSummary?.groups.first?.mean == 3)
    #expect(result.receipts.last?.outputRows == 1)
    #expect(result.receipts.last?.outputColumns == 2)
    #expect(DataTransformPipeline(steps: [summaryStep]).referencedColumnIDs == [groupID, valueID])
    #expect(throws: DataTransformError.groupedSummaryMustBeFinalStep) {
        try DataTransformPipeline(steps: [
            summaryStep,
            .requireValidValue(columnID: groupID),
        ]).execute(on: table)
    }
    #expect(throws: DataTransformError.columnNotFound(noteID)) {
        try DataTransformPipeline(steps: [
            .projectColumns(columnIDs: [valueID, groupID]),
            .groupedNumericSummary(
                groupColumnID: groupID, valueColumnID: noteID,
                missingPolicy: .excludeRows, varianceConvention: .population
            ),
        ]).execute(on: table)
    }
}

@Test func groupedSummaryDefinitionRoundTripsCodable() throws {
    let pipeline = DataTransformPipeline(steps: [
        .groupedNumericSummary(
            groupColumnID: ColumnID(rawValue: "group"),
            valueColumnID: ColumnID(rawValue: "value"),
            missingPolicy: .excludeRows,
            varianceConvention: .sample
        ),
    ])
    let restored = try JSONDecoder().decode(DataTransformPipeline.self, from: JSONEncoder().encode(pipeline))
    #expect(restored == pipeline)
}

@Test func rowMaterializationCreatesIndependentIdentitiesAndRetainsSourceClosure() throws {
    let groupID = ColumnID(rawValue: "materialize-group")
    let valueID = ColumnID(rawValue: "materialize-value")
    let rows = (0 ..< 3).map { RowID(rawValue: "materialize-row-\($0)") }
    let source = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: groupID, name: "Group", kind: .category, cells: [
            .category("keep"), .category("drop"), .category("keep"),
        ]),
        DataColumn(id: valueID, name: "Value", kind: .number, cells: [
            .number(2), .number(100), .number(4),
        ]),
    ])
    let pipeline = DataTransformPipeline(steps: [
        .categoryEquals(columnID: groupID, value: "keep"),
        .projectColumns(columnIDs: [valueID]),
    ])

    let materialization = try DataTableMaterialization.make(from: source, applying: pipeline)
    #expect(materialization.table.rowIDs.count == 2)
    #expect(materialization.table.rowIDs.allSatisfy { !rows.contains($0) })
    #expect(materialization.table.columns.map(\.name) == ["Value"])
    #expect(materialization.table.columns[0].cells == [.number(2), .number(4)])
    #expect(materialization.provenance.rowOrigins[materialization.table.rowIDs[0]] == .sourceRow(rows[0]))
    #expect(materialization.provenance.rowOrigins[materialization.table.rowIDs[1]] == .sourceRow(rows[2]))
    #expect(materialization.provenance.sourceTable == source)
    #expect(materialization.provenance.sourcePipeline == pipeline)
    #expect(materialization.provenance.columnOrigins[materialization.table.columns[0].id] == .analysisColumn(valueID))
    try materialization.provenance.validate(against: pipeline.execute(on: source))

    let restored = try JSONDecoder().decode(
        DataMaterializationProvenance.self,
        from: JSONEncoder().encode(materialization.provenance)
    )
    #expect(restored == materialization.provenance)
}

@Test func groupedMaterializationRetainsValidSourceRowsAndStatisticPolicy() throws {
    let groupID = ColumnID(rawValue: "materialize-summary-group")
    let valueID = ColumnID(rawValue: "materialize-summary-value")
    let rows = (0 ..< 4).map { RowID(rawValue: "materialize-summary-row-\($0)") }
    let source = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: groupID, name: "Group", kind: .category, cells: [
            .category("A"), .category("A"), .category("B"), .category("B"),
        ]),
        DataColumn(id: valueID, name: "Value", kind: .number, cells: [
            .number(2), .number(4), .invalid(rawValue: "bad", issue: .notNumeric), .missing,
        ]),
    ])
    let pipeline = DataTransformPipeline(steps: [
        .groupedNumericSummary(
            groupColumnID: groupID,
            valueColumnID: valueID,
            missingPolicy: .excludeRows,
            varianceConvention: .population
        ),
    ])

    let materialization = try DataTableMaterialization.make(from: source, applying: pipeline)
    #expect(materialization.table.rowIDs.count == 1)
    #expect(materialization.table.columns.map(\.name) == ["Group", "Count", "Minimum Value", "Maximum Value", "Mean Value", "Population variance Value"])
    #expect(materialization.table.columns.map(\.cells[0]) == [
        .category("A"), .number(2), .number(2), .number(4), .number(3), .number(1),
    ])
    #expect(materialization.provenance.rowOrigins[materialization.table.rowIDs[0]] == .group(category: "A", sourceRowIDs: [rows[0], rows[1]]))
    #expect(materialization.provenance.columnOrigins[materialization.table.columns[0].id] == .groupCategory(groupID))
    #expect(materialization.provenance.columnOrigins[materialization.table.columns[1].id] == .groupCount(categoryColumnID: groupID, valueColumnID: valueID))
    #expect(materialization.table.rowIDs.allSatisfy { !rows.contains($0) })
    try materialization.provenance.validate(against: pipeline.execute(on: source))
}

@Test func computedNumericColumnKeepsRowIdentityAndPropagatesMissingInvalidAndUndefinedStates() throws {
    let xID = ColumnID(rawValue: "computed-source-x")
    let yID = ColumnID(rawValue: "computed-source-y")
    let resultID = ColumnID(rawValue: "computed-result")
    let rows = (0..<4).map { RowID(rawValue: "computed-row-\($0)") }
    let source = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: xID, name: "x", kind: .number, cells: [
            .number(1), .missing, .invalid(rawValue: "bad", issue: .notNumeric), .number(0),
        ]),
        DataColumn(id: yID, name: "y", kind: .number, cells: [
            .number(2), .number(3), .number(4), .number(5),
        ]),
    ])
    let expression = DataExpression.add(
        .column(xID),
        .multiply(.number("2"), .column(yID))
    )
    let step = DataTransformStep.computedNumericColumn(id: resultID, name: "twice_y_plus_x", expression: expression)
    let evaluator: DataExpressionEvaluator = { _, bindings in
        if bindings[xID] == 0 { return .undefined("divisionByZero") }
        guard let x = bindings[xID], let y = bindings[yID] else { return .failed("missingBinding") }
        return .value(x + 2 * y)
    }

    let result = try DataTransformPipeline(steps: [step]).execute(on: source, evaluateExpression: evaluator)

    #expect(result.table.rowIDs == rows)
    #expect(result.table.columns.map(\.id) == [xID, yID, resultID])
    #expect(result.table.columns[2].cells == [
        .number(5), .missing, .invalid(rawValue: "bad", issue: .notNumeric),
        .invalid(rawValue: "divisionByZero", issue: .undefinedExpression),
    ])
    #expect(source.columns.count == 2)
    #expect(result.receipts.first?.outputColumns == 3)
}

@Test func computedNumericColumnRequiresValidSourcesEvaluatorAndTerminalPosition() throws {
    let numericID = ColumnID(rawValue: "computed-validation-x")
    let textID = ColumnID(rawValue: "computed-validation-text")
    let outputID = ColumnID(rawValue: "computed-validation-output")
    let source = try DataTable(rowIDs: [RowID(rawValue: "computed-validation-row")], columns: [
        DataColumn(id: numericID, name: "x", kind: .number, cells: [.number(2)]),
        DataColumn(id: textID, name: "note", kind: .text, cells: [.text("a")]),
    ])
    let validStep = DataTransformStep.computedNumericColumn(
        id: outputID, name: "twice_x", expression: .multiply(.number("2"), .column(numericID))
    )
    let evaluator: DataExpressionEvaluator = { _, bindings in .value(bindings[numericID, default: 0] * 2) }

    #expect(throws: DataTransformError.expressionEvaluatorUnavailable) {
        try DataTransformPipeline(steps: [validStep]).execute(on: source)
    }
    #expect(throws: DataTransformError.columnIsNotNumeric(textID)) {
        try DataTransformPipeline(steps: [
            .computedNumericColumn(id: outputID, name: "bad", expression: .column(textID)),
        ]).execute(on: source, evaluateExpression: evaluator)
    }
    #expect(throws: DataTransformError.computedColumnsMustBeFinalSteps) {
        try DataTransformPipeline(steps: [validStep, .requireValidValue(columnID: numericID)])
            .execute(on: source, evaluateExpression: evaluator)
    }
    #expect(throws: DataTransformError.duplicateComputedColumnName("x")) {
        try DataTransformPipeline(steps: [
            .computedNumericColumn(id: outputID, name: "x", expression: .column(numericID)),
        ]).execute(on: source, evaluateExpression: evaluator)
    }
}

@Test func computedNumericColumnsCanReferenceEarlierResultsByStableIdentity() throws {
    let sourceID = ColumnID(rawValue: "chain-source")
    let firstID = ColumnID(rawValue: "chain-first")
    let secondID = ColumnID(rawValue: "chain-second")
    let rows = [RowID(rawValue: "chain-a"), RowID(rawValue: "chain-b")]
    let source = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: sourceID, name: "x", kind: .number, cells: [.number(3), .missing]),
    ])
    let pipeline = DataTransformPipeline(steps: [
        .computedNumericColumn(id: firstID, name: "double_x", expression: .multiply(.column(sourceID), .number("2"))),
        .computedNumericColumn(id: secondID, name: "quadruple_x", expression: .multiply(.column(firstID), .number("2"))),
    ])
    let evaluator: DataExpressionEvaluator = { expression, bindings in
        switch expression {
        case .multiply(let lhs, let rhs):
            func value(_ expression: DataExpression) -> Double? {
                switch expression {
                case .column(let id): bindings[id]
                case .number(let literal): Double(literal)
                default: nil
                }
            }
            guard let left = value(lhs), let right = value(rhs) else { return .failed("missingBinding") }
            return .value(left * right)
        default: return .failed("unexpectedExpression")
        }
    }

    let result = try pipeline.execute(on: source, evaluateExpression: evaluator)

    #expect(result.table.rowIDs == rows)
    #expect(result.table.columns.map(\.id) == [sourceID, firstID, secondID])
    #expect(result.table.column(id: firstID)?.cells == [.number(6), .missing])
    #expect(result.table.column(id: secondID)?.cells == [.number(12), .missing])
    #expect(result.receipts.map(\.inputColumns) == [1, 2])
    #expect(result.receipts.map(\.outputColumns) == [2, 3])
    #expect(source.columns.map(\.id) == [sourceID])
}

@Test func computedNumericColumnDefinitionRoundTripsAndRejectsNonFiniteConstants() throws {
    let xID = ColumnID(rawValue: "computed-codable-x")
    let pipeline = DataTransformPipeline(steps: [
        .computedNumericColumn(
            id: ColumnID(rawValue: "computed-codable-output"),
            name: "x_plus_one",
            expression: .add(.column(xID), .number("1"))
        ),
    ])
    #expect(try JSONDecoder().decode(DataTransformPipeline.self, from: JSONEncoder().encode(pipeline)) == pipeline)
    #expect(!(DataExpression.number("1e999").isWithinEvaluationBudget))
}

@Test func numericRangeTransformIncludesBoundsAndExcludesMissingInvalidAndOutOfRange() throws {
    let scoreID = ColumnID(rawValue: "score")
    let rowIDs = (0..<7).map { RowID(rawValue: "range-row-\($0)") }
    let source = try DataTable(rowIDs: rowIDs, columns: [
        DataColumn(id: scoreID, name: "Score", kind: .number, cells: [
            .number(-1), .number(0), .number(1), .number(2), .number(3),
            .missing, .invalid(rawValue: "unknown", issue: .notNumeric),
        ]),
    ])

    let result = try DataTransformPipeline(steps: [
        .numberBetween(columnID: scoreID, minimum: 0, maximum: 2),
    ]).execute(on: source)
    #expect(result.table.rowIDs == [rowIDs[1], rowIDs[2], rowIDs[3]])
    #expect(result.receipts.map(\.excludedRows) == [4])
    #expect(source.rowIDs == rowIDs)
}

@Test func numericRangeTransformRejectsWrongColumnAndInvalidBounds() throws {
    let textID = ColumnID(rawValue: "text")
    let numericID = ColumnID(rawValue: "numeric")
    let source = try DataTable(rowIDs: [RowID(rawValue: "row")], columns: [
        DataColumn(id: textID, name: "Label", kind: .text, cells: [.text("1")]),
        DataColumn(id: numericID, name: "Score", kind: .number, cells: [.number(1)]),
    ])
    #expect(throws: DataTransformError.columnIsNotNumeric(textID)) {
        try DataTransformPipeline(steps: [.numberBetween(columnID: textID, minimum: 0, maximum: 1)])
            .execute(on: source)
    }
    #expect(throws: DataTransformError.invalidNumericRange) {
        try DataTransformPipeline(steps: [.numberBetween(columnID: numericID, minimum: 2, maximum: 1)])
            .execute(on: source)
    }
    #expect(throws: DataTransformError.invalidNumericRange) {
        try DataTransformPipeline(steps: [.numberBetween(columnID: numericID, minimum: .infinity, maximum: 1)])
            .execute(on: source)
    }
}

@Test func validValueTransformExcludesMissingAndInvalidRowsAcrossColumnKinds() throws {
    let columnID = ColumnID(rawValue: "group")
    let rows = (1...5).map { RowID(rawValue: "validity-row-\($0)") }
    let source = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: columnID, name: "Group", kind: .category, cells: [
            .category("A"), .missing, .invalid(rawValue: "bad", issue: .notNumeric), .category("C"), .category("B"),
        ]),
    ])

    let result = try DataTransformPipeline(steps: [.requireValidValue(columnID: columnID)]).execute(on: source)
    #expect(result.table.rowIDs == [rows[0], rows[3], rows[4]])
    #expect(result.table.column(id: columnID)?.cells == [.category("A"), .category("C"), .category("B")])
    #expect(result.receipts.map(\.excludedRows) == [2])
    #expect(result.receipts.map(\.outputRows) == [3])
    #expect(source.rowIDs == rows)
    #expect(source.columns[0].cells[1] == .missing)
    #expect(source.columns[0].cells[2] == .invalid(rawValue: "bad", issue: .notNumeric))
}

@Test func validValueTransformRejectsUnknownColumn() throws {
    let source = try studentsTable()
    let missingID = ColumnID(rawValue: "missing")
    #expect(throws: DataTransformError.columnNotFound(missingID)) {
        try DataTransformPipeline(steps: [.requireValidValue(columnID: missingID)]).execute(on: source)
    }
}

@Test func missingNumberReplacementIsOrderedNonDestructiveAndPreservesInvalidCells() throws {
    let source = try studentsTable()
    let scoreID = try #require(source.columns.first(where: { $0.name == "score" })?.id)
    let original = source
    let pipeline = DataTransformPipeline(steps: [
        .replaceMissingNumber(columnID: scoreID, value: 0),
        .numberBetween(columnID: scoreID, minimum: 0, maximum: 0),
    ])

    let result = try pipeline.execute(on: source)
    #expect(result.table.rowIDs == [source.rowIDs[2]])
    #expect(result.table.column(id: scoreID)?.cells == [.number(0)])
    #expect(result.receipts.map(\.changedCells) == [1, 0])
    #expect(result.receipts.map(\.excludedRows) == [0, 4])
    #expect(source == original)
    #expect(source.column(id: scoreID)?.cells[2] == .missing)
    #expect(source.column(id: scoreID)?.cells[3] == .invalid(rawValue: "not-recorded", issue: .notNumeric))

    let reversed = DataTransformPipeline(steps: [
        .numberBetween(columnID: scoreID, minimum: 0, maximum: 0),
        .replaceMissingNumber(columnID: scoreID, value: 0),
    ])
    let reversedResult = try reversed.execute(on: source)
    #expect(reversedResult.table.rowIDs.isEmpty)
    #expect(reversedResult.receipts.map(\.changedCells) == [0, 0])
}

@Test func missingNumberReplacementRequiresFiniteValueAndNumericColumn() throws {
    let source = try studentsTable()
    let numberID = try #require(source.columns.first(where: { $0.name == "score" })?.id)
    let textID = try #require(source.columns.first(where: { $0.name == "student" })?.id)
    #expect(throws: DataTransformError.nonFiniteReplacement) {
        try DataTransformPipeline(steps: [.replaceMissingNumber(columnID: numberID, value: .infinity)])
            .execute(on: source)
    }
    #expect(throws: DataTransformError.columnIsNotNumeric(textID)) {
        try DataTransformPipeline(steps: [.replaceMissingNumber(columnID: textID, value: 0)])
            .execute(on: source)
    }
}

@Test func missingNumberReplacementPipelineRoundTripsCodableDefinition() throws {
    let pipeline = DataTransformPipeline(steps: [
        .replaceMissingNumber(columnID: ColumnID(rawValue: "score"), value: 12.5),
    ])
    let restored = try JSONDecoder().decode(DataTransformPipeline.self, from: JSONEncoder().encode(pipeline))
    #expect(restored == pipeline)
}

@Test func missingCategoryReplacementIsOrderedNonDestructiveAndPreservesInvalidCells() throws {
    let rows = (0..<4).map { RowID(rawValue: "category-\($0)") }
    let columnID = ColumnID(rawValue: "group")
    let source = try DataTable(rowIDs: rows, columns: [DataColumn(
        id: columnID, name: "Group", kind: .category,
        cells: [.category("A"), .missing, .invalid(rawValue: "?", issue: .notNumeric), .category("B")]
    )])
    let original = source
    let pipeline = DataTransformPipeline(steps: [
        .replaceMissingCategory(columnID: columnID, value: "Unknown"),
        .categoryEquals(columnID: columnID, value: "Unknown"),
    ])

    let result = try pipeline.execute(on: source)
    #expect(result.table.rowIDs == [rows[1]])
    #expect(result.table.column(id: columnID)?.cells == [.category("Unknown")])
    #expect(result.receipts.map(\.changedCells) == [1, 0])
    #expect(source == original)

    let validRowsAfterReplacement = try DataTransformPipeline(steps: [
        .replaceMissingCategory(columnID: columnID, value: "Unknown"),
        .requireValidValue(columnID: columnID),
    ]).execute(on: source)
    #expect(validRowsAfterReplacement.table.rowIDs == [rows[0], rows[1], rows[3]])
    #expect(validRowsAfterReplacement.table.column(id: columnID)?.cells == [
        .category("A"), .category("Unknown"), .category("B"),
    ])

    let reversed = DataTransformPipeline(steps: [
        .categoryEquals(columnID: columnID, value: "Unknown"),
        .replaceMissingCategory(columnID: columnID, value: "Unknown"),
    ])
    #expect(try reversed.execute(on: source).table.rowIDs.isEmpty)
}

@Test func missingCategoryReplacementRejectsEmptyValueAndNonCategoryColumn() throws {
    let rows = [RowID(rawValue: "r")]
    let numericID = ColumnID(rawValue: "number")
    let categoryID = ColumnID(rawValue: "category")
    let source = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: numericID, name: "Number", kind: .number, cells: [.missing]),
        DataColumn(id: categoryID, name: "Category", kind: .category, cells: [.missing]),
    ])
    #expect(throws: DataTransformError.emptyCategoryValue) {
        try DataTransformPipeline(steps: [.replaceMissingCategory(columnID: categoryID, value: "")])
            .execute(on: source)
    }
    #expect(throws: DataTransformError.columnIsNotCategorical(numericID)) {
        try DataTransformPipeline(steps: [.replaceMissingCategory(columnID: numericID, value: "Unknown")])
            .execute(on: source)
    }
}

@Test func missingCategoryReplacementPipelineRoundTripsCodableDefinition() throws {
    let pipeline = DataTransformPipeline(steps: [
        .replaceMissingCategory(columnID: ColumnID(rawValue: "group"), value: "Unknown"),
    ])
    let restored = try JSONDecoder().decode(DataTransformPipeline.self, from: JSONEncoder().encode(pipeline))
    #expect(restored == pipeline)
}

@Test func missingTextReplacementIsOrderedNonDestructiveAndPreservesInvalidCells() throws {
    let rows = (0..<4).map { RowID(rawValue: "text-\($0)") }
    let columnID = ColumnID(rawValue: "note")
    let source = try DataTable(rowIDs: rows, columns: [DataColumn(
        id: columnID, name: "Note", kind: .text,
        cells: [.text("first"), .missing, .invalid(rawValue: "bad", issue: .notNumeric), .text("last")]
    )])
    let original = source
    let result = try DataTransformPipeline(steps: [
        .replaceMissingText(columnID: columnID, value: "unknown"),
        .requireValidValue(columnID: columnID),
    ]).execute(on: source)

    #expect(result.table.rowIDs == [rows[0], rows[1], rows[3]])
    #expect(result.table.column(id: columnID)?.cells == [.text("first"), .text("unknown"), .text("last")])
    #expect(result.receipts.map(\.changedCells) == [1, 0])
    #expect(source == original)
    #expect(source.column(id: columnID)?.cells[1] == .missing)
    #expect(source.column(id: columnID)?.cells[2] == .invalid(rawValue: "bad", issue: .notNumeric))

    let reversed = try DataTransformPipeline(steps: [
        .requireValidValue(columnID: columnID),
        .replaceMissingText(columnID: columnID, value: "unknown"),
    ]).execute(on: source)
    #expect(reversed.table.rowIDs == [rows[0], rows[3]])
    #expect(reversed.receipts.map(\.changedCells) == [0, 0])
}

@Test func missingTextReplacementRequiresTextColumnAndRoundTripsCodableDefinition() throws {
    let rows = [RowID(rawValue: "r")]
    let textID = ColumnID(rawValue: "text")
    let categoryID = ColumnID(rawValue: "category")
    let source = try DataTable(rowIDs: rows, columns: [
        DataColumn(id: textID, name: "Text", kind: .text, cells: [.missing]),
        DataColumn(id: categoryID, name: "Category", kind: .category, cells: [.missing]),
    ])
    #expect(throws: DataTransformError.columnIsNotText(categoryID)) {
        try DataTransformPipeline(steps: [.replaceMissingText(columnID: categoryID, value: "x")])
            .execute(on: source)
    }
    let pipeline = DataTransformPipeline(steps: [.replaceMissingText(columnID: textID, value: "")])
    let restored = try JSONDecoder().decode(DataTransformPipeline.self, from: JSONEncoder().encode(pipeline))
    #expect(restored == pipeline)
}

@Test func textNormalizationIsOrderedNonDestructiveAndPreservesMissingAndInvalidCells() throws {
    let rowIDs = (0 ..< 5).map { RowID(rawValue: "normalize-\($0)") }
    let textID = ColumnID(rawValue: "normalize-text")
    let source = try DataTable(rowIDs: rowIDs, columns: [DataColumn(
        id: textID,
        name: "Label",
        kind: .text,
        cells: [
            .text("  Ada  "), .text("BOB"), .text("   "), .missing,
            .invalid(rawValue: "bad", issue: .notNumeric),
        ]
    )])
    let pipeline = DataTransformPipeline(steps: [
        .normalizeText(columnID: textID, mode: .trimWhitespace),
        .normalizeText(columnID: textID, mode: .lowercase),
    ])
    let result = try pipeline.execute(on: source)

    #expect(result.table.rowIDs == rowIDs)
    #expect(result.table.column(id: textID)?.cells == [
        .text("ada"), .text("bob"), .text(""), .missing,
        .invalid(rawValue: "bad", issue: .notNumeric),
    ])
    #expect(result.receipts.map(\.changedCells) == [2, 2])
    #expect(source.column(id: textID)?.cells[0] == .text("  Ada  "))
    #expect(source.column(id: textID)?.cells[3] == .missing)
    let restored = try JSONDecoder().decode(DataTransformPipeline.self, from: JSONEncoder().encode(pipeline))
    #expect(restored == pipeline)
}

@Test func textNormalizationRejectsNonTextColumns() throws {
    let numberID = ColumnID(rawValue: "not-text")
    let source = try DataTable(rowIDs: [RowID(rawValue: "r")], columns: [DataColumn(
        id: numberID, name: "Number", kind: .number, cells: [.number(1)]
    )])
    #expect(throws: DataTransformError.columnIsNotText(numberID)) {
        try DataTransformPipeline(steps: [.normalizeText(columnID: numberID, mode: .lowercase)]).execute(on: source)
    }
}

@Test func textEqualsFilterUsesExactValuesAfterReplacementAndPreservesSourceIdentity() throws {
    let rows = (0..<4).map { RowID(rawValue: "text-filter-\($0)") }
    let columnID = ColumnID(rawValue: "note")
    let source = try DataTable(rowIDs: rows, columns: [DataColumn(
        id: columnID, name: "Note", kind: .text,
        cells: [.text("first"), .missing, .text("last"), .text("first")]
    )])
    let result = try DataTransformPipeline(steps: [
        .replaceMissingText(columnID: columnID, value: "first"),
        .textEquals(columnID: columnID, value: "first"),
    ]).execute(on: source)

    #expect(result.table.rowIDs == [rows[0], rows[1], rows[3]])
    #expect(result.table.column(id: columnID)?.cells == [.text("first"), .text("first"), .text("first")])
    #expect(result.receipts.map(\.excludedRows) == [0, 1])
    #expect(result.receipts.map(\.changedCells) == [1, 0])
    #expect(source.column(id: columnID)?.cells[1] == .missing)

    let reversed = try DataTransformPipeline(steps: [
        .textEquals(columnID: columnID, value: "first"),
        .replaceMissingText(columnID: columnID, value: "first"),
    ]).execute(on: source)
    #expect(reversed.table.rowIDs == [rows[0], rows[3]])
    #expect(reversed.receipts.map(\.changedCells) == [0, 0])
}

@Test func textEqualsFilterRejectsEmptyValueAndWrongColumnKind() throws {
    let textID = ColumnID(rawValue: "text")
    let categoryID = ColumnID(rawValue: "category")
    let source = try DataTable(rowIDs: [RowID(rawValue: "r")], columns: [
        DataColumn(id: textID, name: "Text", kind: .text, cells: [.text("x")]),
        DataColumn(id: categoryID, name: "Category", kind: .category, cells: [.category("x")]),
    ])
    #expect(throws: DataTransformError.emptyTextValue) {
        try DataTransformPipeline(steps: [.textEquals(columnID: textID, value: "")]).execute(on: source)
    }
    #expect(throws: DataTransformError.columnIsNotText(categoryID)) {
        try DataTransformPipeline(steps: [.textEquals(columnID: categoryID, value: "x")]).execute(on: source)
    }
}

@Test func strictMissingPolicyAndInsufficientSampleReturnDiagnostics() throws {
    let table = try studentsTable()
    let score = table.columns[1]
    #expect(throws: StatisticsError.valuesRequireExclusion(missing: 1, invalid: 1)) {
        try DescriptiveStatistics.summarize(
            table, columnID: score.id, missingPolicy: .reject, varianceConvention: .population
        )
    }

    let one = try CSVImporter.importTable(Data("x\n5\n".utf8), options: CSVImportOptions(numericColumns: ["x"]))
    #expect(throws: StatisticsError.insufficientObservations(required: 2, actual: 1)) {
        try DescriptiveStatistics.summarize(
            one, columnID: one.columns[0].id, missingPolicy: .reject, varianceConvention: .sample
        )
    }

    let empty = try CSVImporter.importTable(Data("x\n".utf8), options: CSVImportOptions(numericColumns: ["x"]))
    #expect(throws: StatisticsError.emptySample) {
        try DescriptiveStatistics.summarize(
            empty, columnID: empty.columns[0].id, missingPolicy: .excludeRows, varianceConvention: .population
        )
    }
}

@Test func tableEditCreatesValidatedImmutableCandidate() throws {
    let table = try studentsTable()
    let score = table.columns[1]
    let edited = try table.replacingCell(at: table.rowIDs[2], columnID: score.id, with: .number(95))
    #expect(table.columns[1].cells[2] == .missing)
    #expect(edited.columns[1].cells[2] == .number(95))

    #expect(throws: DataTableError.cellKindMismatch(row: table.rowIDs[0], column: score.id, expected: .number)) {
        try table.replacingCell(at: table.rowIDs[0], columnID: score.id, with: .text("wrong type"))
    }
    #expect(throws: DataTableError.nonFiniteNumber(row: table.rowIDs[0], column: score.id)) {
        try table.replacingCell(at: table.rowIDs[0], columnID: score.id, with: .number(.infinity))
    }
}

@Test func tablePasteParsesQuotedRectanglesAndIgnoresOnlyFinalLineEnding() throws {
    let matrix = try DataTablePaste.parse("\"Ada\tLovelace\"\t80\r\nLin\t90\r\n")

    #expect(matrix.columnCount == 2)
    #expect(matrix.rows == [["Ada\tLovelace", "80"], ["Lin", "90"]])
    #expect(throws: DataTablePasteError.nonRectangularRow(row: 2, expected: 2, actual: 1)) {
        try DataTablePaste.parse("Ada\t80\nLin\n")
    }
    #expect(throws: DataTablePasteError.unterminatedQuotedField(row: 1, column: 1)) {
        try DataTablePaste.parse("\"Ada\t80")
    }
}

@Test func tablePasteIsTypedAtomicAndAddsRowsWithoutChangingExistingIdentity() throws {
    let table = try studentsTable()
    let matrix = try DataTablePaste.parse("Turing\t101\r\nHopper\t102\r\n")
    let addedRowID = RowID(rawValue: "paste-row-6")
    let candidate = try DataTablePaste.applying(
        matrix,
        to: table,
        startingAt: table.rowIDs[4],
        columnID: table.columns[0].id,
        newRowIDs: [addedRowID]
    )

    #expect(Array(candidate.rowIDs.prefix(5)) == table.rowIDs)
    #expect(candidate.rowIDs.last == addedRowID)
    #expect(candidate.columns[0].cells[4] == .text("Turing"))
    #expect(candidate.columns[1].cells[4] == .number(101))
    #expect(candidate.columns[0].cells[5] == .text("Hopper"))
    #expect(candidate.columns[1].cells[5] == .number(102))
    #expect(table.rowIDs.count == 5)
    #expect(table.columns[0].cells[3] == .text("Edsger"))

    let invalid = try DataTablePaste.parse("Good\t103\nBad\tnot-a-number")
    #expect(throws: DataTablePasteError.invalidValue(row: 2, column: "score", value: "not-a-number", expected: .number)) {
        try DataTablePaste.applying(
            invalid,
            to: table,
            startingAt: table.rowIDs[4],
            columnID: table.columns[0].id,
            newRowIDs: [RowID(rawValue: "unused-paste-row")]
        )
    }
}

@Test func tablePasteRejectsColumnOverflowAndWrongRowIdentityCounts() throws {
    let table = try studentsTable()
    let matrix = try DataTablePaste.parse("80\tExtra")
    #expect(throws: DataTablePasteError.pasteExceedsColumns(
        startColumn: "score", pastedColumnCount: 2, availableColumnCount: 1
    )) {
        try DataTablePaste.applying(
            matrix,
            to: table,
            startingAt: table.rowIDs[0],
            columnID: table.columns[1].id,
            newRowIDs: []
        )
    }

    let extending = try DataTablePaste.parse("Turing\t101\nHopper\t102")
    #expect(throws: DataTablePasteError.newRowCountMismatch(expected: 1, actual: 0)) {
        try DataTablePaste.applying(
            extending,
            to: table,
            startingAt: table.rowIDs[4],
            columnID: table.columns[0].id,
            newRowIDs: []
        )
    }
}

@Test func emptyTableCanAddTypedColumnsAndRowsWithoutChangingExistingIdentity() throws {
    let empty = DataTable()
    let firstRow = RowID(rawValue: "manual-row-1")
    let scoreID = ColumnID(rawValue: "manual-column-score")
    let nameID = ColumnID(rawValue: "manual-column-name")

    let withFirstRow = try empty.addingRow(id: firstRow)
    let withScore = try withFirstRow.addingColumn(id: scoreID, name: "Score", kind: .number)
    let populated = try withScore.addingColumn(id: nameID, name: "Name", kind: .text)

    #expect(empty.rowIDs.isEmpty)
    #expect(empty.columns.isEmpty)
    #expect(populated.rowIDs == [firstRow])
    #expect(populated.columns.map(\.id) == [scoreID, nameID])
    #expect(populated.columns.map(\.cells) == [[.missing], [.missing]])

    let secondRow = RowID(rawValue: "manual-row-2")
    let extended = try populated.addingRow(id: secondRow)
    #expect(extended.rowIDs == [firstRow, secondRow])
    #expect(extended.columns.map(\.id) == [scoreID, nameID])
    #expect(extended.columns.map(\.cells) == [[.missing, .missing], [.missing, .missing]])
}

@Test func addingColumnRejectsEmptyOrDuplicateNamesAndDuplicateIDs() throws {
    let table = try DataTable().addingColumn(
        id: ColumnID(rawValue: "score-1"), name: "Score", kind: .number
    )

    #expect(throws: DataTableError.emptyColumnName) {
        try table.addingColumn(id: ColumnID(rawValue: "score-2"), name: "  ", kind: .number)
    }
    #expect(throws: DataTableError.duplicateColumnName("Score")) {
        try table.addingColumn(id: ColumnID(rawValue: "score-2"), name: "Score", kind: .text)
    }
    #expect(throws: DataTableError.duplicateColumnID(ColumnID(rawValue: "score-1"))) {
        try table.addingColumn(id: ColumnID(rawValue: "score-1"), name: "Other", kind: .text)
    }
    #expect(throws: DataTableError.duplicateRowID(RowID(rawValue: "row-1"))) {
        try table.addingRow(id: RowID(rawValue: "row-1")).addingRow(id: RowID(rawValue: "row-1"))
    }
}

@Test func rowAndColumnEditsPreserveSurvivingIdentityAndRejectInvalidRenames() throws {
    let firstRow = RowID(rawValue: "row-a")
    let removedRow = RowID(rawValue: "row-b")
    let scoreID = ColumnID(rawValue: "column-score")
    let labelID = ColumnID(rawValue: "column-label")
    let table = try DataTable(rowIDs: [firstRow, removedRow], columns: [
        DataColumn(id: scoreID, name: "Score", kind: .number, cells: [.number(90), .number(70)]),
        DataColumn(id: labelID, name: "Label", kind: .text, cells: [.text("A"), .text("B")]),
    ])

    let renamed = try table.renamingColumn(id: labelID, to: "Student")
    #expect(renamed.columns[1].id == labelID)
    #expect(renamed.columns[1].cells == [.text("A"), .text("B")])
    #expect(throws: DataTableError.duplicateColumnName("Score")) {
        try table.renamingColumn(id: labelID, to: "Score")
    }
    #expect(throws: DataTableError.emptyColumnName) {
        try table.renamingColumn(id: labelID, to: "  ")
    }

    let withoutRow = try renamed.removingRow(id: removedRow)
    #expect(withoutRow.rowIDs == [firstRow])
    #expect(withoutRow.columns.map(\.id) == [scoreID, labelID])
    #expect(withoutRow.columns.map(\.cells) == [[.number(90)], [.text("A")]])

    let withoutScore = try withoutRow.removingColumn(id: scoreID)
    #expect(withoutScore.rowIDs == [firstRow])
    #expect(withoutScore.columns.map(\.id) == [labelID])
    #expect(withoutScore.columns[0].name == "Student")
    #expect(throws: DataTableError.rowNotFound(removedRow)) { try withoutRow.removingRow(id: removedRow) }
    #expect(throws: DataTableError.columnNotFound(scoreID)) { try withoutScore.removingColumn(id: scoreID) }
}

@Test func bernoulliSamplingIsSeededAndUsesTheDocumentedGeneratorVersion() async throws {
    let distribution = try BernoulliDistribution(probabilityOfSuccess: 0.3)
    let first = try await BernoulliSampler.sample(distribution, sampleCount: 1_000, seed: 12_345)
    let second = try await BernoulliSampler.sample(distribution, sampleCount: 1_000, seed: 12_345)

    #expect(first == second)
    #expect(first.successCount == 298)
    #expect(first.observedSuccessFrequency == 0.298)
    #expect(first.frequencyTrace.map(\.sampleCount) == [1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1_000])
    #expect(first.frequencyTrace.last?.successCount == first.successCount)
    let interval = try #require(first.observedSuccessWilson95Interval)
    #expect(interval.confidenceLevel == 0.95)
    #expect(abs(interval.lowerBound - 0.270_469) < 0.000_001)
    #expect(abs(interval.upperBound - 0.327_077) < 0.000_001)
    #expect(first.generatorVersion == "SplitMix64-v1 / 53-bit-threshold-v1")

    let interval90 = try #require(first.observedSuccessWilsonInterval(at: .ninety))
    let interval99 = try #require(first.observedSuccessWilsonInterval(at: .ninetyNine))
    #expect(interval90.confidenceLevel == 0.90)
    #expect(interval99.confidenceLevel == 0.99)
    #expect(interval90.lowerBound > interval.lowerBound)
    #expect(interval99.lowerBound < interval.lowerBound)
    #expect(interval90.upperBound < interval.upperBound)
    #expect(interval99.upperBound > interval.upperBound)
}

@Test func bernoulliSamplerReportsSparseMonotonicProgressAndFinalCount() async throws {
    let distribution = try BernoulliDistribution(probabilityOfSuccess: 0.3)
    let progress = SamplingProgressRecorder()
    let result = try await BernoulliSampler.sample(
        distribution,
        sampleCount: 10_001,
        seed: 1,
        progress: { progress.append($0) }
    )
    let values = progress.snapshot()

    #expect(values.first == 0)
    #expect(values.last == result.sampleCount)
    #expect(values == values.sorted())
    #expect(values.count <= 102)
    #expect(result.sampleCount == 10_001)
}

@Test func bernoulliFrequencyTraceUsesRealPrefixCountsAndLogarithmicCheckpoints() async throws {
    let distribution = try BernoulliDistribution(probabilityOfSuccess: 0.3)
    let result = try await BernoulliSampler.sample(distribution, sampleCount: 10, seed: 12_345)
    #expect(result.frequencyTrace.map(\.sampleCount) == [1, 2, 4, 8, 10])
    #expect(result.frequencyTrace.last?.successCount == result.successCount)
    #expect(result.frequencyTrace.allSatisfy { $0.successCount <= $0.sampleCount })

    for point in result.frequencyTrace {
        let prefix = try await BernoulliSampler.sample(distribution, sampleCount: point.sampleCount, seed: 12_345)
        #expect(point.successCount == prefix.successCount)
    }
}

@Test func bernoulliFrequencyTraceRemainsBoundedAndHandlesZeroTrials() async throws {
    let distribution = try BernoulliDistribution(probabilityOfSuccess: 0.5)
    let empty = try await BernoulliSampler.sample(distribution, sampleCount: 0, seed: 1)
    let large = try await BernoulliSampler.sample(distribution, sampleCount: 1_000_000, seed: 1)

    #expect(empty.frequencyTrace.isEmpty)
    #expect(large.frequencyTrace.count <= 22)
    #expect(large.frequencyTrace.last?.sampleCount == 1_000_000)
    #expect(large.frequencyTrace.last?.successCount == large.successCount)
}

@Test func bernoulliSamplingHandlesProbabilityAndSampleCountBoundaries() async throws {
    let never = try BernoulliDistribution(probabilityOfSuccess: 0)
    let always = try BernoulliDistribution(probabilityOfSuccess: 1)
    let noSuccesses = try await BernoulliSampler.sample(never, sampleCount: 64, seed: 8)
    let allSuccesses = try await BernoulliSampler.sample(always, sampleCount: 64, seed: 8)
    let empty = try await BernoulliSampler.sample(always, sampleCount: 0, seed: 8)

    #expect(noSuccesses.successCount == 0)
    #expect(noSuccesses.observedSuccessFrequency == 0)
    #expect(allSuccesses.successCount == 64)
    #expect(allSuccesses.observedSuccessFrequency == 1)
    #expect(noSuccesses.observedSuccessWilson95Interval?.lowerBound == 0)
    #expect(abs(try #require(noSuccesses.observedSuccessWilson95Interval).upperBound - 0.056_624) < 0.000_001)
    #expect(allSuccesses.observedSuccessWilson95Interval?.upperBound == 1)
    #expect(abs(try #require(allSuccesses.observedSuccessWilson95Interval).lowerBound - 0.943_376) < 0.000_001)
    #expect(empty.successCount == 0)
    #expect(empty.observedSuccessFrequency == nil)
    #expect(empty.observedSuccessWilson95Interval == nil)
}

@Test func bernoulliDistributionRejectsInvalidProbabilityAndSamplingRejectsNegativeCount() async throws {
    #expect(throws: BernoulliDistributionError.probabilityOutsideUnitInterval) {
        try BernoulliDistribution(probabilityOfSuccess: -.infinity)
    }
    #expect(throws: BernoulliDistributionError.probabilityOutsideUnitInterval) {
        try BernoulliDistribution(probabilityOfSuccess: .nan)
    }
    #expect(throws: BernoulliDistributionError.probabilityOutsideUnitInterval) {
        try BernoulliDistribution(probabilityOfSuccess: 1.01)
    }

    let distribution = try BernoulliDistribution(probabilityOfSuccess: 0.5)
    do {
        _ = try await BernoulliSampler.sample(distribution, sampleCount: -1, seed: 0)
        Issue.record("A negative sample count must be rejected.")
    } catch let error as BernoulliDistributionError {
        #expect(error == .negativeSampleCount)
    }
}

@Test func bernoulliMachineSamplingProbabilityRoundsDownByLessThanOneGridStep() throws {
    let probability = try BernoulliDistribution(probabilityOfSuccess: 0.3)
    let gridStep = 1 / 9_007_199_254_740_992.0

    #expect(probability.machineSamplingProbability <= probability.probabilityOfSuccess)
    #expect(probability.probabilityOfSuccess - probability.machineSamplingProbability < gridStep)
}

@Test func bernoulliDistributionExposesTheoreticalExpectationAndVariance() throws {
    let distribution = try BernoulliDistribution(probabilityOfSuccess: 0.3)

    #expect(distribution.expectedValue == 0.3)
    #expect(distribution.variance == 0.21)
}

@Test func bernoulliDistributionMomentsAreZeroAtDeterministicBoundaries() throws {
    let never = try BernoulliDistribution(probabilityOfSuccess: 0)
    let always = try BernoulliDistribution(probabilityOfSuccess: 1)

    #expect(never.expectedValue == 0)
    #expect(always.expectedValue == 1)
    #expect(never.variance == 0)
    #expect(always.variance == 0)
}

@Test func bernoulliStudyRoundTripsDefinitionAndCompletedSummary() async throws {
    let distribution = try BernoulliDistribution(probabilityOfSuccess: 0.3)
    let definition = try BernoulliStudy(distribution: distribution, sampleCount: 1_000, seed: 12_345)
    #expect(definition.result == nil)

    let result = try await BernoulliSampler.sample(distribution, sampleCount: 1_000, seed: 12_345)
    let completed = try definition.completed(with: result)
    let encoded = try JSONEncoder().encode(completed)
    let restored = try JSONDecoder().decode(BernoulliStudy.self, from: encoded)

    #expect(restored == completed)
    #expect(restored.result == result)

    var legacyObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    legacyObject.removeValue(forKey: "completedFrequencyTrace")
    legacyObject.removeValue(forKey: "confidenceLevel")
    let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
    let legacyRestored = try JSONDecoder().decode(BernoulliStudy.self, from: legacyData)
    #expect(legacyRestored.result?.successCount == result.successCount)
    #expect(legacyRestored.result?.frequencyTrace.isEmpty == true)
    #expect(legacyRestored.confidenceLevel == .ninetyFive)
    let changedLevel = try restored.settingConfidenceLevel(.ninety)
    #expect(changedLevel.result == result)
    #expect(changedLevel.confidenceLevel == .ninety)
}

@Test func bernoulliStudyRejectsInvalidDefinitionAndMismatchedResult() async throws {
    let distribution = try BernoulliDistribution(probabilityOfSuccess: 0.5)
    #expect(throws: BernoulliStudyError.negativeSampleCount) {
        try BernoulliStudy(distribution: distribution, sampleCount: -1, seed: 0)
    }

    let definition = try BernoulliStudy(distribution: distribution, sampleCount: 4, seed: 7)
    let mismatched = try await BernoulliSampler.sample(distribution, sampleCount: 5, seed: 7)
    #expect(throws: BernoulliStudyError.resultDoesNotMatchStudy) {
        try definition.completed(with: mismatched)
    }

    let invalidProbability = Data(#"{"distribution":1.2,"sampleCount":10,"seed":2}"#.utf8)
    #expect(throws: BernoulliDistributionError.probabilityOutsideUnitInterval) {
        try JSONDecoder().decode(BernoulliStudy.self, from: invalidProbability)
    }
}

@Test func bernoulliSamplingCanBeCancelledBeforeItReturnsACompleteResult() async throws {
    let distribution = try BernoulliDistribution(probabilityOfSuccess: 0.5)
    let task = Task { try await BernoulliSampler.sample(distribution, sampleCount: 10_000_000, seed: 5) }
    task.cancel()

    do {
        _ = try await task.value
        Issue.record("A cancelled sampling task must not return a complete result.")
    } catch is CancellationError {
        // Expected: no partial sample is promoted to a complete result.
    }
}

private func studentsTable() throws -> DataTable {
    try CSVImporter.importTable(
        Data("student,score\nAda,80\nLin,90\nGrace,\nEdsger,not-recorded\nAlan,100\n".utf8),
        options: CSVImportOptions(numericColumns: ["score"])
    )
}
