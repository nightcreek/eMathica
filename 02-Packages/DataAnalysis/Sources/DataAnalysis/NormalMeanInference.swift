import Foundation

/// Shared two-sided confidence choices for the supported model-specific intervals.
public enum MeanConfidenceLevel: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case ninety = "90%"
    case ninetyFive = "95%"
    case ninetyNine = "99%"

    public var id: Self { self }
    public var label: String { rawValue }

    var probability: Double {
        switch self {
        case .ninety: 0.90
        case .ninetyFive: 0.95
        case .ninetyNine: 0.99
        }
    }

    var normalCriticalValue: Double {
        switch self {
        case .ninety: 1.644_853_626_951_472_2
        case .ninetyFive: 1.959_963_984_540_054
        case .ninetyNine: 2.575_829_303_548_900_4
        }
    }
}

/// Source-compatible name retained for persisted normal-study settings and existing callers.
public typealias NormalMeanConfidenceLevel = MeanConfidenceLevel

public enum NormalMeanInferenceError: Error, Equatable, Sendable {
    case invalidDegreesOfFreedom
    case invalidSampleSummary
    case unrepresentableInterval
}

/// A two-sided Student t interval for an unknown mean under an iid normal model.
public struct NormalMeanConfidenceInterval: Equatable, Sendable, Codable {
    public let lowerBound: Double
    public let upperBound: Double
    public let confidenceLevel: NormalMeanConfidenceLevel
    public let degreesOfFreedom: Int
    public let standardError: Double

    public var contains: ClosedRange<Double> { lowerBound ... upperBound }

    public func contains(_ value: Double) -> Bool {
        contains.contains(value)
    }
}

public struct StudentTDistribution: Equatable, Sendable {
    public let degreesOfFreedom: Int

    public init(degreesOfFreedom: Int) throws {
        guard degreesOfFreedom > 0 else {
            throw NormalMeanInferenceError.invalidDegreesOfFreedom
        }
        self.degreesOfFreedom = degreesOfFreedom
    }

    /// Two-sided critical value. The inverse is found by monotone bisection of the t CDF;
    /// a large-df expansion avoids cancellation in the incomplete-beta expression.
    public func criticalValue(for confidenceLevel: NormalMeanConfidenceLevel) -> Double {
        let degrees = Double(degreesOfFreedom)
        let z = confidenceLevel.normalCriticalValue
        if degrees > 100_000 {
            let z2 = z * z
            let first = (z * z2 + z) / (4 * degrees)
            let second = (5 * z * z2 * z2 + 16 * z * z2 + 3 * z) / (96 * degrees * degrees)
            return z + first + second
        }

        let target = (1 + confidenceLevel.probability) / 2
        var lower = 0.0
        var upper = max(1, z)
        while cumulativeProbability(at: upper) < target {
            upper *= 2
        }
        for _ in 0 ..< 96 {
            let midpoint = lower + (upper - lower) / 2
            if cumulativeProbability(at: midpoint) < target {
                lower = midpoint
            } else {
                upper = midpoint
            }
        }
        return lower + (upper - lower) / 2
    }

    private func cumulativeProbability(at value: Double) -> Double {
        if value == 0 { return 0.5 }
        let degrees = Double(degreesOfFreedom)
        let x = degrees / (degrees + value * value)
        let beta = Self.regularizedIncompleteBeta(x, a: degrees / 2, b: 0.5)
        return value > 0 ? 1 - beta / 2 : beta / 2
    }

    private static func regularizedIncompleteBeta(_ x: Double, a: Double, b: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        let logFront = logGamma(a + b) - logGamma(a) - logGamma(b)
            + a * log(x) + b * log1p(-x)
        let front = exp(logFront)
        if x < (a + 1) / (a + b + 2) {
            return front * continuedFraction(x, a: a, b: b) / a
        }
        return 1 - front * continuedFraction(1 - x, a: b, b: a) / b
    }

    private static func continuedFraction(_ x: Double, a: Double, b: Double) -> Double {
        let maximumIterations = 256
        let epsilon = 3e-14
        let floor = 1e-300
        let sum = a + b
        let aPlusOne = a + 1
        let aMinusOne = a - 1
        var c = 1.0
        var d = 1 - sum * x / aPlusOne
        if abs(d) < floor { d = floor }
        d = 1 / d
        var result = d

        for iteration in 1 ... maximumIterations {
            let m = Double(iteration)
            let twiceM = 2 * m
            var coefficient = m * (b - m) * x / ((aMinusOne + twiceM) * (a + twiceM))
            d = 1 + coefficient * d
            if abs(d) < floor { d = floor }
            c = 1 + coefficient / c
            if abs(c) < floor { c = floor }
            d = 1 / d
            result *= d * c

            coefficient = -(a + m) * (sum + m) * x / ((a + twiceM) * (aPlusOne + twiceM))
            d = 1 + coefficient * d
            if abs(d) < floor { d = floor }
            c = 1 + coefficient / c
            if abs(c) < floor { c = floor }
            d = 1 / d
            let delta = d * c
            result *= delta
            if abs(delta - 1) < epsilon { break }
        }
        return result
    }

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

public extension NormalSampleResult {
    /// Exact Student t interval for an iid normal sample with unknown variance.
    /// Undefined for fewer than two observations, zero sample variance, or unavailable moments.
    func meanConfidenceInterval(
        at confidenceLevel: NormalMeanConfidenceLevel
    ) -> NormalMeanConfidenceInterval? {
        guard sampleCount >= 2,
              let sampleMean = mean,
              let populationVariance,
              sampleMean.isFinite,
              populationVariance.isFinite,
              populationVariance > 0 else { return nil }

        let count = Double(sampleCount)
        let sampleVariance = populationVariance * (count / (count - 1))
        guard sampleVariance.isFinite, sampleVariance > 0 else { return nil }
        let standardError = sqrt(sampleVariance) / sqrt(count)
        guard standardError.isFinite, standardError > 0 else { return nil }

        guard let tDistribution = try? StudentTDistribution(degreesOfFreedom: sampleCount - 1) else { return nil }
        let halfWidth = tDistribution.criticalValue(for: confidenceLevel) * standardError
        let lowerBound = sampleMean - halfWidth
        let upperBound = sampleMean + halfWidth
        guard halfWidth.isFinite, lowerBound.isFinite, upperBound.isFinite else { return nil }
        return NormalMeanConfidenceInterval(
            lowerBound: lowerBound,
            upperBound: upperBound,
            confidenceLevel: confidenceLevel,
            degreesOfFreedom: sampleCount - 1,
            standardError: standardError
        )
    }
}
