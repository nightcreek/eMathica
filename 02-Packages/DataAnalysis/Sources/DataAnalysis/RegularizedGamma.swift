import Foundation

struct RegularizedGammaTails {
    let lowerProbability: Double
    let upperProbability: Double
    let logLowerProbability: Double
    let logUpperProbability: Double
    let converged: Bool
}

/// Shared regularized incomplete-gamma tails used by Poisson CDFs and chi-square inference.
enum RegularizedGamma {
    private static let convergenceTolerance = 3e-14
    private static let iterationLimit = 100_000
    private static let tiny = 1e-300

    static func tails(shape: Double, value: Double) -> RegularizedGammaTails? {
        guard shape.isFinite, shape > 0, value.isFinite, value >= 0 else { return nil }
        guard value > 0 else {
            return RegularizedGammaTails(
                lowerProbability: 0,
                upperProbability: 1,
                logLowerProbability: -.infinity,
                logUpperProbability: 0,
                converged: true
            )
        }

        let logScale = -value + shape * log(value) - logGamma(shape)
        guard logScale.isFinite else { return nil }

        if value < shape + 1 {
            var term = 1 / shape
            var sum = term
            var shiftedShape = shape
            var converged = false
            for _ in 0 ..< iterationLimit {
                shiftedShape += 1
                term *= value / shiftedShape
                sum += term
                if abs(term) <= abs(sum) * convergenceTolerance {
                    converged = true
                    break
                }
            }
            guard sum.isFinite, sum > 0 else { return nil }
            let logLower = min(0, logScale + log(sum))
            let lower = min(1, max(0, exp(logLower)))
            let upper = max(0, 1 - lower)
            let logUpper = upper == 0 ? -.infinity : log1p(-lower)
            return RegularizedGammaTails(
                lowerProbability: lower,
                upperProbability: upper,
                logLowerProbability: logLower,
                logUpperProbability: logUpper,
                converged: converged
            )
        }

        var b = value + 1 - shape
        var c = 1 / tiny
        var d = 1 / max(abs(b), tiny) * (b < 0 ? -1 : 1)
        var fraction = d
        var converged = false
        for iteration in 1 ... iterationLimit {
            let index = Double(iteration)
            let coefficient = -index * (index - shape)
            b += 2
            d = coefficient * d + b
            if abs(d) < tiny { d = tiny }
            c = b + coefficient / c
            if abs(c) < tiny { c = tiny }
            d = 1 / d
            let delta = d * c
            fraction *= delta
            if abs(delta - 1) < convergenceTolerance {
                converged = true
                break
            }
        }
        guard fraction.isFinite, fraction > 0 else { return nil }
        let logUpper = min(0, logScale + log(fraction))
        let upper = min(1, max(0, exp(logUpper)))
        let lower = max(0, 1 - upper)
        let logLower = lower == 0 ? -.infinity : log1p(-upper)
        return RegularizedGammaTails(
            lowerProbability: lower,
            upperProbability: upper,
            logLowerProbability: logLower,
            logUpperProbability: logUpper,
            converged: converged
        )
    }

    static func logGamma(_ value: Double) -> Double {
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
