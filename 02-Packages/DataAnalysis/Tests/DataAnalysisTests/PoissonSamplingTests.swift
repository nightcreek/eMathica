import Foundation
import Testing
@testable import DataAnalysis

@Test func poissonSamplerIsSeededAndKeepsBoundedHistogramAndTrace() async throws {
    let distribution = try PoissonDistribution(rate: 4)
    let first = try await PoissonSampler.sample(distribution, sampleCount: 10_000, seed: 71)
    let second = try await PoissonSampler.sample(distribution, sampleCount: 10_000, seed: 71)

    #expect(first == second)
    #expect(first.generatorVersion == PoissonSampler.generatorVersion)
    let summary = try #require(first.summary)
    #expect(summary.histogram.counts.count == 61)
    #expect(summary.histogram.firstCount == 0)
    #expect(summary.histogram.counts.reduce(0, +)
        + summary.histogram.samplesBelowWindow + summary.histogram.samplesAboveWindow == 10_000)
    #expect(summary.meanTrace.first?.sampleCount == 1)
    #expect(summary.meanTrace.last?.sampleCount == 10_000)
    #expect(abs(summary.mean - 4) < 0.1)
    #expect(abs(summary.populationVariance - 4) < 0.4)
}

@Test func poissonSamplerPTRSBranchMatchesMomentsAndZeroRateIsDegenerate() async throws {
    let distribution = try PoissonDistribution(rate: 50)
    let result = try await PoissonSampler.sample(distribution, sampleCount: 20_000, seed: 9)
    let summary = try #require(result.summary)
    #expect(abs(summary.mean - 50) < 0.35)
    #expect(abs(summary.populationVariance - 50) < 2.5)

    let zero = try await PoissonSampler.sample(PoissonDistribution(rate: 0), sampleCount: 128, seed: 4)
    #expect(zero.summary?.mean == 0)
    #expect(zero.summary?.populationVariance == 0)
    #expect(zero.summary?.minimum == 0)
    #expect(zero.summary?.maximum == 0)
}

@Test func poissonSamplingStudyValidatesCompletionAndRoundTrips() async throws {
    let distribution = try PoissonDistribution(rate: 3)
    let study = try PoissonSamplingStudy(distribution: distribution, sampleCount: 256, seed: 84)
    let result = try await PoissonSampler.sample(distribution, sampleCount: 256, seed: 84)
    let completed = try study.completed(with: result)
    let encoded = try JSONEncoder().encode(completed)
    #expect(try JSONDecoder().decode(PoissonSamplingStudy.self, from: encoded) == completed)
    #expect(completed.result == result)
    #expect(throws: PoissonSamplingError.resultDoesNotMatchStudy) {
        try study.completed(with: PoissonSampleResult(
            distribution: distribution,
            sampleCount: 1,
            seed: 84,
            generatorVersion: PoissonSampler.generatorVersion,
            summary: nil
        ))
    }
}

@Test func poissonSamplerHandlesZeroCountRejectsNegativeAndHonorsCancellation() async throws {
    let distribution = try PoissonDistribution(rate: 3)
    let empty = try await PoissonSampler.sample(distribution, sampleCount: 0, seed: 1)
    #expect(empty.summary == nil)
    #expect(empty.sampleCount == 0)
    await #expect(throws: PoissonSamplingError.negativeSampleCount) {
        try await PoissonSampler.sample(distribution, sampleCount: -1, seed: 1)
    }

    let task = Task {
        try await PoissonSampler.sample(distribution, sampleCount: Int.max, seed: 1)
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
}
