import Foundation

public enum PoissonDistributionError: Error, Equatable, Sendable {
    case invalidRate
    case invalidStudyConfiguration
    case numericalFailure
}

/// A Poisson count model with finite rate λ ≥ 0.
public struct PoissonDistribution: Equatable, Codable, Sendable {
    public let rate: Double

    public var expectedValue: Double { rate }
    public var variance: Double { rate }

    public init(rate: Double) throws {
        guard rate.isFinite, rate >= 0 else { throw PoissonDistributionError.invalidRate }
        self.rate = rate
    }

    private enum CodingKeys: String, CodingKey { case rate }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(rate: container.decode(Double.self, forKey: .rate))
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .rate, in: container, debugDescription: "Invalid Poisson rate."
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rate, forKey: .rate)
    }

    /// Returns P(X = count); counts outside the nonnegative support have zero mass.
    public func probabilityMass(at count: Int) throws -> Double {
        exp(try logProbabilityMass(at: count))
    }

    /// Returns log(P(X = count)); zero-probability outcomes return negative infinity.
    /// Use this when `probabilityMass(at:)` underflows to zero for a positive but very small mass.
    public func logProbabilityMass(at count: Int) throws -> Double {
        guard count >= 0 else { return -.infinity }
        if rate == 0 { return count == 0 ? 0 : -.infinity }

        let logMass = -rate + Double(count) * log(rate) - Self.logFactorial(count)
        guard !logMass.isNaN, logMass <= 1e-12 else {
            throw PoissonDistributionError.numericalFailure
        }
        return min(0, logMass)
    }

    /// Returns P(X ≤ count), using the regularized upper incomplete-gamma relation.
    /// Negative counts have zero cumulative probability; nonconvergent evaluations throw `numericalFailure`.
    public func cumulativeProbability(atOrBelow count: Int) throws -> Double {
        exp(try logCumulativeProbability(atOrBelow: count))
    }

    /// Returns log(P(X ≤ count)) so a positive cumulative probability remains observable if it underflows.
    public func logCumulativeProbability(atOrBelow count: Int) throws -> Double {
        guard count >= 0 else { return -.infinity }
        if rate == 0 { return 0 }

        let tails = RegularizedGamma.tails(shape: Double(count) + 1, value: rate)
        guard let tails, tails.converged,
              !tails.logUpperProbability.isNaN, tails.logUpperProbability <= 1e-12 else {
            throw PoissonDistributionError.numericalFailure
        }
        return min(0, tails.logUpperProbability)
    }

    static func logFactorial(_ value: Int) -> Double {
        if value < 2 { return 0 }
        if value <= 256 {
            return (2 ... value).reduce(0) { $0 + log(Double($1)) }
        }
        return logGamma(Double(value) + 1)
    }

    // Lanczos approximation (g = 7), matching the existing Binomial implementation.
    private static func logGamma(_ value: Double) -> Double {
        let coefficients = [
            0.999_999_999_999_809_93,
            676.520_368_121_885_1,
            -1_259.139_216_722_402_8,
            771.323_428_777_653_13,
            -176.615_029_162_140_59,
            12.507_343_278_686_905,
            -0.138_571_095_265_720_12,
            9.984_369_578_019_571_6e-6,
            1.505_632_735_149_311_6e-7,
        ]
        let shifted = value - 1
        var sum = coefficients[0]
        for index in 1 ..< coefficients.count {
            sum += coefficients[index] / (shifted + Double(index))
        }
        let t = shifted + 7.5
        return 0.918_938_533_204_672_7
            + (shifted + 0.5) * log(t)
            - t
            + log(sum)
    }
}

/// A saved Poisson learning study, including the point and finite PMF window being explored.
public struct PoissonDistributionStudy: Equatable, Codable, Sendable {
    public let distribution: PoissonDistribution
    public let selectedCount: Int
    public let windowStart: Int

    public init(distribution: PoissonDistribution, selectedCount: Int, windowStart: Int) throws {
        guard selectedCount >= 0, windowStart >= 0,
              !windowStart.addingReportingOverflow(60).overflow else {
            throw PoissonDistributionError.invalidStudyConfiguration
        }
        self.distribution = distribution
        self.selectedCount = selectedCount
        self.windowStart = windowStart
    }

    private enum CodingKeys: String, CodingKey { case distribution, selectedCount, windowStart }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                distribution: container.decode(PoissonDistribution.self, forKey: .distribution),
                selectedCount: container.decode(Int.self, forKey: .selectedCount),
                windowStart: container.decode(Int.self, forKey: .windowStart)
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .selectedCount, in: container, debugDescription: "Invalid Poisson study configuration."
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(distribution, forKey: .distribution)
        try container.encode(selectedCount, forKey: .selectedCount)
        try container.encode(windowStart, forKey: .windowStart)
    }
}
