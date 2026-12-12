import DataAnalysis
import Foundation
import Testing

@Test func binomialSamplingIsSeededAndMatchesFixedVector() async throws {
    let distribution = try BinomialDistribution(trialCount: 3, probabilityOfSuccess: 0.5)
    let first = try await BinomialSampler.sample(distribution, sampleCount: 8, seed: 12_345)
    let repeated = try await BinomialSampler.sample(distribution, sampleCount: 8, seed: 12_345)

    #expect(first == repeated)
    #expect(first.generatorVersion == BinomialSampler.generatorVersion)
    #expect(abs(try #require(first.summary?.mean) - 2) < 1e-14)
    #expect(first.summary?.populationVariance == 1)
    #expect(first.summary?.minimum == 0)
    #expect(first.summary?.maximum == 3)
    #expect(first.summary?.meanTrace.map(\.sampleCount) == [1, 2, 4, 8])
    #expect(abs(try #require(first.summary?.meanTrace.last?.mean) - 2) < 1e-14)
    let histogram = try #require(first.summary?.histogram)
    #expect(histogram.firstSuccessCount == 0)
    #expect(histogram.counts.count == 4)
    #expect(histogram.counts.reduce(0, +) + histogram.samplesBelowWindow + histogram.samplesAboveWindow == 8)
}

@Test func binomialSamplingDefinesBoundariesAndZeroRepetitions() async throws {
    let never = try BinomialDistribution(trialCount: 7, probabilityOfSuccess: 0)
    let always = try BinomialDistribution(trialCount: 7, probabilityOfSuccess: 1)
    let emptyTrials = try BinomialDistribution(trialCount: 0, probabilityOfSuccess: 0.3)
    let noSuccesses = try await BinomialSampler.sample(never, sampleCount: 9, seed: 1)
    let allSuccesses = try await BinomialSampler.sample(always, sampleCount: 9, seed: 1)
    let zeroPerDraw = try await BinomialSampler.sample(emptyTrials, sampleCount: 9, seed: 1)
    let empty = try await BinomialSampler.sample(always, sampleCount: 0, seed: 1)

    #expect(noSuccesses.summary?.mean == 0)
    #expect(noSuccesses.summary?.populationVariance == 0)
    #expect(noSuccesses.summary?.minimum == 0)
    #expect(allSuccesses.summary?.mean == 7)
    #expect(allSuccesses.summary?.populationVariance == 0)
    #expect(allSuccesses.summary?.minimum == 7)
    #expect(zeroPerDraw.summary?.mean == 0)
    #expect(empty.summary == nil)

    let lowTail = try await BinomialSampler.sample(
        BinomialDistribution(trialCount: 100, probabilityOfSuccess: 0),
        sampleCount: 16,
        seed: 1
    )
    let highTail = try await BinomialSampler.sample(
        BinomialDistribution(trialCount: 100, probabilityOfSuccess: 1),
        sampleCount: 16,
        seed: 1
    )
    let lowHistogram = try #require(lowTail.summary?.histogram)
    let highHistogram = try #require(highTail.summary?.histogram)
    #expect(lowHistogram.firstSuccessCount == 0)
    #expect(lowHistogram.counts.count == 61)
    #expect(lowHistogram.counts.first == 16)
    #expect(lowHistogram.samplesBelowWindow == 0 && lowHistogram.samplesAboveWindow == 0)
    #expect(highHistogram.firstSuccessCount == 40)
    #expect(highHistogram.counts.count == 61)
    #expect(highHistogram.counts.last == 16)
    #expect(highHistogram.samplesBelowWindow == 0 && highHistogram.samplesAboveWindow == 0)
}

@Test func binomialSamplerKeepsEmpiricalHistogramBoundedAndCountsOutsideWindow() async throws {
    let distribution = try BinomialDistribution(trialCount: 1_000, probabilityOfSuccess: 0.4)
    let result = try await BinomialSampler.sample(distribution, sampleCount: 512, seed: 123)
    let histogram = try #require(result.summary?.histogram)

    #expect(histogram.firstSuccessCount == 370)
    #expect(histogram.counts.count == 61)
    #expect(histogram.counts.reduce(0, +) + histogram.samplesBelowWindow + histogram.samplesAboveWindow == 512)
}

@Test func binomialSamplingProgressIsMonotonicAndReachesCompletion() async throws {
    let distribution = try BinomialDistribution(trialCount: 100, probabilityOfSuccess: 0.4)
    let recorder = BinomialProgressRecorder()
    _ = try await BinomialSampler.sample(distribution, sampleCount: 200, seed: 4) {
        recorder.append($0)
    }

    let progress = recorder.snapshot()
    #expect(!progress.isEmpty)
    #expect(progress.first?.fractionCompleted == 0)
    #expect(progress.last?.fractionCompleted == 1)
    #expect(zip(progress, progress.dropFirst()).allSatisfy {
        $0.fractionCompleted <= $1.fractionCompleted
    })
}

@Test func binomialSamplerRejectsNegativeCountAndHonorsCancellation() async throws {
    let distribution = try BinomialDistribution(trialCount: 10, probabilityOfSuccess: 0.5)
    await #expect(throws: BinomialSamplingError.negativeSampleCount) {
        try await BinomialSampler.sample(distribution, sampleCount: -1, seed: 0)
    }

    let task = Task {
        try await BinomialSampler.sample(
            BinomialDistribution(trialCount: 100_000_000, probabilityOfSuccess: 0.5),
            sampleCount: 10,
            seed: 0
        )
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
}

@Test func binomialSamplingStudyValidatesAndRoundTripsCompletedSummary() async throws {
    let distribution = try BinomialDistribution(trialCount: 10, probabilityOfSuccess: 0.25)
    let definition = try BinomialSamplingStudy(distribution: distribution, sampleCount: 16, seed: 42)
    #expect(definition.result == nil)

    let result = try await BinomialSampler.sample(distribution, sampleCount: 16, seed: 42)
    let completed = try definition.completed(with: result)
    #expect(try JSONDecoder().decode(BinomialSamplingStudy.self, from: JSONEncoder().encode(completed)) == completed)
    #expect(completed.result == result)

    var legacyObject = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(completed)) as? [String: Any])
    var legacySummary = try #require(legacyObject["completedSummary"] as? [String: Any])
    legacySummary.removeValue(forKey: "histogram")
    legacyObject["completedSummary"] = legacySummary
    let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
    let legacyStudy = try JSONDecoder().decode(BinomialSamplingStudy.self, from: legacyData)
    #expect(legacyStudy.result?.summary?.histogram == nil)

    var malformedObject = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(completed)) as? [String: Any])
    var malformedSummary = try #require(malformedObject["completedSummary"] as? [String: Any])
    var malformedHistogram = try #require(malformedSummary["histogram"] as? [String: Any])
    var malformedCounts = try #require(malformedHistogram["counts"] as? [Int])
    malformedCounts[0] += 1
    malformedHistogram["counts"] = malformedCounts
    malformedSummary["histogram"] = malformedHistogram
    malformedObject["completedSummary"] = malformedSummary
    let malformedData = try JSONSerialization.data(withJSONObject: malformedObject)
    #expect(throws: BinomialSamplingError.invalidSummary) {
        try JSONDecoder().decode(BinomialSamplingStudy.self, from: malformedData)
    }
    #expect(throws: BinomialSamplingError.negativeSampleCount) {
        try BinomialSamplingStudy(distribution: distribution, sampleCount: -1, seed: 42)
    }
    let mismatched = try await BinomialSampler.sample(distribution, sampleCount: 15, seed: 42)
    #expect(throws: BinomialSamplingError.resultDoesNotMatchStudy) {
        try definition.completed(with: mismatched)
    }
}

private final class BinomialProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [BinomialSamplingProgress] = []

    func append(_ value: BinomialSamplingProgress) {
        lock.lock()
        values.append(value)
        lock.unlock()
    }

    func snapshot() -> [BinomialSamplingProgress] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}
