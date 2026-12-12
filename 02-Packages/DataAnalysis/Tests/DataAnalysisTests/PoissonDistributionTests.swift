import Foundation
import Testing
@testable import DataAnalysis

@Test func poissonDistributionMatchesReferenceMassesAndMoments() throws {
    let distribution = try PoissonDistribution(rate: 4)

    #expect(distribution.expectedValue == 4)
    #expect(distribution.variance == 4)
    #expect(try distribution.probabilityMass(at: 0) == #require(Double("0.01831563888873418")))
    #expect(abs(try distribution.probabilityMass(at: 4) - 0.19536681481316454) < 1e-15)
    #expect(try distribution.probabilityMass(at: -1) == 0)
}

@Test func poissonDistributionUsesStableLogFactorialForLargeSupport() throws {
    let distribution = try PoissonDistribution(rate: 100)

    #expect(abs(try distribution.probabilityMass(at: 100) - 0.03986099680914883) < 1e-14)
}

@Test func poissonLogProbabilityRemainsAvailableWhenMassUnderflows() throws {
    let ordinary = try PoissonDistribution(rate: 4)
    #expect(abs(try ordinary.logProbabilityMass(at: 4) - log(0.19536681481316454)) < 1e-14)

    let extreme = try PoissonDistribution(rate: 1e30)
    #expect(try extreme.probabilityMass(at: 0) == 0)
    #expect(try extreme.logProbabilityMass(at: 0) == -1e30)
    #expect(try extreme.logProbabilityMass(at: -1) == -.infinity)

    let zeroRate = try PoissonDistribution(rate: 0)
    #expect(try zeroRate.logProbabilityMass(at: 0) == 0)
    #expect(try zeroRate.logProbabilityMass(at: 1) == -.infinity)
}

@Test func poissonCumulativeProbabilityMatchesReferenceAndBoundaryCases() throws {
    let distribution = try PoissonDistribution(rate: 4)
    #expect(abs(try distribution.cumulativeProbability(atOrBelow: 4) - 0.6288369351798734) < 1e-14)
    #expect(abs(try distribution.cumulativeProbability(atOrBelow: 0) - exp(-4)) < 1e-15)
    #expect(try distribution.cumulativeProbability(atOrBelow: -1) == 0)
    #expect(try distribution.logCumulativeProbability(atOrBelow: -1) == -.infinity)

    let zeroRate = try PoissonDistribution(rate: 0)
    #expect(try zeroRate.cumulativeProbability(atOrBelow: 0) == 1)
    #expect(try zeroRate.cumulativeProbability(atOrBelow: 100) == 1)
}

@Test func poissonCumulativeLogProbabilitySurvivesOrdinaryProbabilityUnderflow() throws {
    let distribution = try PoissonDistribution(rate: 1e30)
    #expect(try distribution.cumulativeProbability(atOrBelow: 0) == 0)
    #expect(try distribution.logCumulativeProbability(atOrBelow: 0) == -1e30)
}

@Test func poissonDistributionHandlesZeroRateAndRejectsInvalidRates() throws {
    let zero = try PoissonDistribution(rate: 0)
    #expect(try zero.probabilityMass(at: 0) == 1)
    #expect(try zero.probabilityMass(at: 1) == 0)

    #expect(throws: PoissonDistributionError.invalidRate) { try PoissonDistribution(rate: -1) }
    #expect(throws: PoissonDistributionError.invalidRate) { try PoissonDistribution(rate: .infinity) }
    #expect(throws: PoissonDistributionError.invalidRate) { try PoissonDistribution(rate: .nan) }
}

@Test func poissonDistributionCodableRoundTripAndInvalidDecode() throws {
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    let encoded = try encoder.encode(PoissonDistribution(rate: 2.75))
    #expect(try decoder.decode(PoissonDistribution.self, from: encoded) == PoissonDistribution(rate: 2.75))
    #expect(throws: DecodingError.self) {
        try decoder.decode(PoissonDistribution.self, from: Data(#"{"rate":-1}"#.utf8))
    }
}

@Test func poissonDistributionStudyRoundTripsSelectedPointAndWindow() throws {
    let study = try PoissonDistributionStudy(
        distribution: PoissonDistribution(rate: 50), selectedCount: 50, windowStart: 20
    )
    let encoded = try JSONEncoder().encode(study)
    #expect(try JSONDecoder().decode(PoissonDistributionStudy.self, from: encoded) == study)
}

@Test func poissonDistributionStudyRejectsInvalidSelections() throws {
    let distribution = try PoissonDistribution(rate: 2)
    #expect(throws: PoissonDistributionError.invalidStudyConfiguration) {
        try PoissonDistributionStudy(distribution: distribution, selectedCount: -1, windowStart: 0)
    }
    #expect(throws: PoissonDistributionError.invalidStudyConfiguration) {
        try PoissonDistributionStudy(distribution: distribution, selectedCount: 0, windowStart: Int.max)
    }
}
