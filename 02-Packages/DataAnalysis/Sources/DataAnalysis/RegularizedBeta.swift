import Foundation

struct RegularizedBetaResult {
    let logLowerProbability: Double
    let converged: Bool
}

/// Regularized incomplete beta evaluation using the continued fraction from the stable tail.
enum RegularizedBeta {
    private static let convergenceTolerance = 3e-14
    private static let iterationLimit = 100_000
    private static let tiny = 1e-300

    static func logLowerTail(shapeA: Double, shapeB: Double, value: Double) -> RegularizedBetaResult? {
        guard shapeA.isFinite, shapeA > 0, shapeB.isFinite, shapeB > 0,
              value.isFinite, (0 ... 1).contains(value) else { return nil }
        guard value > 0 else { return RegularizedBetaResult(logLowerProbability: -.infinity, converged: true) }
        guard value < 1 else { return RegularizedBetaResult(logLowerProbability: 0, converged: true) }

        let logFront = RegularizedGamma.logGamma(shapeA + shapeB)
            - RegularizedGamma.logGamma(shapeA)
            - RegularizedGamma.logGamma(shapeB)
            + shapeA * log(value)
            + shapeB * log1p(-value)
        guard logFront.isFinite else { return nil }

        let threshold = (shapeA + 1) / (shapeA + shapeB + 2)
        if value < threshold {
            guard let fraction = continuedFraction(shapeA: shapeA, shapeB: shapeB, value: value),
                  fraction.converged, fraction.value > 0 else { return nil }
            let logProbability = min(0, logFront + log(fraction.value) - log(shapeA))
            return RegularizedBetaResult(logLowerProbability: logProbability, converged: true)
        }

        guard let fraction = continuedFraction(shapeA: shapeB, shapeB: shapeA, value: 1 - value),
              fraction.converged, fraction.value > 0 else { return nil }
        let logUpperProbability = min(0, logFront + log(fraction.value) - log(shapeB))
        let upperProbability = exp(logUpperProbability)
        guard upperProbability < 1 else { return nil }
        return RegularizedBetaResult(
            logLowerProbability: min(0, log1p(-upperProbability)),
            converged: true
        )
    }

    private static func continuedFraction(
        shapeA: Double,
        shapeB: Double,
        value: Double
    ) -> (value: Double, converged: Bool)? {
        let sum = shapeA + shapeB
        let aPlusOne = shapeA + 1
        let aMinusOne = shapeA - 1
        var c = 1.0
        var denominator = 1 - sum * value / aPlusOne
        if abs(denominator) < tiny { denominator = tiny }
        denominator = 1 / denominator
        var fraction = denominator
        var converged = false

        for iteration in 1 ... iterationLimit {
            let m = Double(iteration)
            let twiceM = 2 * m
            var coefficient = m * (shapeB - m) * value
                / ((aMinusOne + twiceM) * (shapeA + twiceM))
            denominator = 1 + coefficient * denominator
            if abs(denominator) < tiny { denominator = tiny }
            c = 1 + coefficient / c
            if abs(c) < tiny { c = tiny }
            denominator = 1 / denominator
            fraction *= denominator * c

            coefficient = -(shapeA + m) * (sum + m) * value
                / ((shapeA + twiceM) * (aPlusOne + twiceM))
            denominator = 1 + coefficient * denominator
            if abs(denominator) < tiny { denominator = tiny }
            c = 1 + coefficient / c
            if abs(c) < tiny { c = tiny }
            denominator = 1 / denominator
            let delta = denominator * c
            fraction *= delta
            guard fraction.isFinite else { return nil }
            if abs(delta - 1) < convergenceTolerance {
                converged = true
                break
            }
        }

        guard fraction > 0 else { return nil }
        return (fraction, converged)
    }
}
