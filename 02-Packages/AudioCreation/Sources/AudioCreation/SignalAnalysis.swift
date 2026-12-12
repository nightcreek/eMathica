import Foundation

/// One min/max summary for a half-open PCM frame interval.
public struct WaveformBucket: Equatable, Sendable {
    public let frameRange: Range<Int>
    public let minimum: Float
    public let maximum: Float
}

public enum WaveformError: Error, Equatable, Sendable {
    case invalidBucketCount
    case nonFiniteSample(Int)
}

/// Peak-preserving envelope reduction for waveform previews. This is display
/// data, not a resampled audio signal.
public enum WaveformDownsampler {
    public static func envelope(samples: [Float], bucketCount: Int) throws -> [WaveformBucket] {
        guard bucketCount > 0, bucketCount <= samples.count else {
            throw WaveformError.invalidBucketCount
        }
        for (index, sample) in samples.enumerated() where !sample.isFinite {
            throw WaveformError.nonFiniteSample(index)
        }
        return (0..<bucketCount).map { bucket in
            let lower = bucket * samples.count / bucketCount
            let upper = (bucket + 1) * samples.count / bucketCount
            let range = lower..<upper
            let values = samples[range]
            return WaveformBucket(
                frameRange: range,
                minimum: values.min()!,
                maximum: values.max()!
            )
        }
    }
}

public enum SpectrumWindow: String, Codable, Sendable {
    case rectangular
    case hann
}

/// A one-sided DFT bin. `amplitude` is coherent sinusoid amplitude, not power
/// or an RMS/PSD measurement.
public struct SpectrumBin: Equatable, Sendable {
    public let index: Int
    public let frequencyHz: Double
    public let amplitude: Double
    public let phaseRadians: Double
}

public struct AudioSpectrum: Sendable {
    public let sampleRate: Int
    public let frameCount: Int
    public let window: SpectrumWindow
    public let bins: [SpectrumBin]
}

public enum SpectrumError: Error, Equatable, Sendable {
    case invalidSampleRate
    case invalidFrameCount
    case invalidBinCount
    case invalidBudget
    case budgetExceeded
    case nonFiniteSample(Int)
}

/// Direct, bounded one-sided DFT for an arbitrary finite audio window.
/// Unlike `FourierAnalyzer`, this does not assert that the input is one period
/// of a periodic waveform and does not return Fourier-series coefficients.
public enum AudioSpectrumAnalyzer {
    public static func analyze(
        samples: [Float],
        sampleRate: Int,
        throughBin lastBin: Int? = nil,
        window: SpectrumWindow = .hann,
        maximumComplexMultiplyAccumulates: Int
    ) throws -> AudioSpectrum {
        guard sampleRate > 0 else { throw SpectrumError.invalidSampleRate }
        guard samples.count >= 2 else { throw SpectrumError.invalidFrameCount }
        guard window != .hann || samples.count >= 3 else { throw SpectrumError.invalidFrameCount }
        guard maximumComplexMultiplyAccumulates >= 0 else { throw SpectrumError.invalidBudget }
        for (index, sample) in samples.enumerated() where !sample.isFinite {
            throw SpectrumError.nonFiniteSample(index)
        }

        let maximumBin = samples.count / 2
        let finalBin = lastBin ?? maximumBin
        guard finalBin >= 0, finalBin <= maximumBin else { throw SpectrumError.invalidBinCount }
        let binCount = finalBin + 1
        guard samples.count <= maximumComplexMultiplyAccumulates / binCount else {
            throw SpectrumError.budgetExceeded
        }

        let count = samples.count
        let weighted: [Double] = samples.indices.map { index in
            let weight: Double
            switch window {
            case .rectangular:
                weight = 1
            case .hann:
                weight = 0.5 - 0.5 * cos(2 * .pi * Double(index) / Double(count))
            }
            return Double(samples[index]) * weight
        }
        let coherentGain = window == .hann
            ? weightedWindowSum(count: count, window: window)
            : Double(count)
        var bins: [SpectrumBin] = []
        bins.reserveCapacity(binCount)
        for binIndex in 0...finalBin {
            var real = 0.0
            var imaginary = 0.0
            for frame in 0..<count {
                let angle = 2 * .pi * Double(binIndex) * Double(frame) / Double(count)
                real += weighted[frame] * cos(angle)
                imaginary -= weighted[frame] * sin(angle)
            }
            let isNyquist = count.isMultiple(of: 2) && binIndex == count / 2
            let oneSidedScale = (binIndex == 0 || isNyquist) ? 1.0 : 2.0
            bins.append(SpectrumBin(
                index: binIndex,
                frequencyHz: Double(binIndex) * Double(sampleRate) / Double(count),
                amplitude: hypot(real, imaginary) * oneSidedScale / coherentGain,
                phaseRadians: atan2(imaginary, real)
            ))
        }
        return AudioSpectrum(sampleRate: sampleRate, frameCount: count, window: window, bins: bins)
    }

    private static func weightedWindowSum(count: Int, window: SpectrumWindow) -> Double {
        switch window {
        case .rectangular:
            return Double(count)
        case .hann:
            return (0..<count).reduce(0) { sum, index in
                sum + 0.5 - 0.5 * cos(2 * .pi * Double(index) / Double(count))
            }
        }
    }
}
