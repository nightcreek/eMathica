import Foundation

public enum PCMLevelMeasurementError: Error, Equatable, Sendable {
    case invalidMaximumSampleMagnitude
}

/// Finite-window level and transition measurements. These are discrete sample
/// observations, not continuous-peak, loudness, audibility, or quality guarantees.
public struct PCMLevelMeasurements: Equatable, Sendable {
    public let sampleRate: Int
    public let frameCount: Int
    public let maximumSampleMagnitude: Double
    public let samplePeak: Double?
    public let arithmeticMean: Double?
    public let rootMeanSquare: Double?
    public let maximumAdjacentSampleStep: Double?
    public let sampleCountAboveMagnitudeLimit: Int

    public var exceedsMagnitudeLimit: Bool { sampleCountAboveMagnitudeLimit > 0 }
}

public extension PCMBuffer {
    /// Measures a finite PCM window without changing or normalizing its samples.
/// The caller supplies its nominal full-scale/target limit explicitly; zero is
/// valid when checking for exact digital silence.
    func levelMeasurements(maximumSampleMagnitude: Double) throws -> PCMLevelMeasurements {
        guard maximumSampleMagnitude.isFinite, maximumSampleMagnitude >= 0 else {
            throw PCMLevelMeasurementError.invalidMaximumSampleMagnitude
        }

        var sum = 0.0
        var sumSquares = 0.0
        var peak = 0.0
        var maximumStep = 0.0
        var previous: Double?
        var countAboveLimit = 0

        for sample in samples {
            let value = Double(sample)
            let magnitude = abs(value)
            sum += value
            sumSquares += value * value
            peak = max(peak, magnitude)
            if magnitude > maximumSampleMagnitude { countAboveLimit += 1 }
            if let previous {
                maximumStep = max(maximumStep, abs(value - previous))
            }
            previous = value
        }

        let count = samples.count
        return PCMLevelMeasurements(
            sampleRate: sampleRate,
            frameCount: count,
            maximumSampleMagnitude: maximumSampleMagnitude,
            samplePeak: count == 0 ? nil : peak,
            arithmeticMean: count == 0 ? nil : sum / Double(count),
            rootMeanSquare: count == 0 ? nil : (sumSquares / Double(count)).squareRoot(),
            maximumAdjacentSampleStep: count < 2 ? nil : maximumStep,
            sampleCountAboveMagnitudeLimit: countAboveLimit
        )
    }
}
