import Foundation

/// Platform-independent mono Float32 PCM produced by offline harmonic synthesis.
public struct PCMBuffer: Sendable {
    public let sampleRate: Int
    public let samples: [Float]

    public init(sampleRate: Int, samples: [Float]) throws {
        guard sampleRate > 0, samples.allSatisfy(\.isFinite) else { throw FourierError.invalidAudioFormat }
        self.sampleRate = sampleRate
        self.samples = samples
    }

    public var frameCount: Int { samples.count }
    public var duration: Double { Double(samples.count) / Double(sampleRate) }
    public var peak: Float { samples.map(abs).max() ?? 0 }
}

public enum OfflineHarmonicSynthesizer {
    static func validate(
        _ series: FourierSeries,
        fundamentalFrequency: Double,
        sampleRate: Int,
        frameCount: Int,
        maximumFrameCount: Int,
        initialPhase: Double,
        gain: Double
    ) throws {
        guard fundamentalFrequency.isFinite, fundamentalFrequency > 0,
              sampleRate > 0, frameCount >= 0, maximumFrameCount >= 0,
              initialPhase.isFinite, gain.isFinite, gain >= 0 else {
            throw FourierError.invalidAudioFormat
        }
        guard frameCount <= maximumFrameCount else { throw FourierError.renderBudgetExceeded }
        let nyquist = Double(sampleRate) / 2
        for harmonic in series.harmonics where Double(harmonic.order) * fundamentalFrequency >= nyquist {
            throw FourierError.harmonicAtOrAboveNyquist(order: harmonic.order)
        }
    }

    static func sample(
        _ series: FourierSeries,
        frame: Int,
        fundamentalFrequency: Double,
        sampleRate: Int,
        initialPhase: Double,
        gain: Double,
        dc: Double
    ) -> Float {
        let phase = 2 * Double.pi * fundamentalFrequency * Double(frame) / Double(sampleRate) + initialPhase
        return Float((dc + series.harmonics.reduce(0) { partial, harmonic in
            let angle = Double(harmonic.order) * phase
            return partial + harmonic.cosine * cos(angle) + harmonic.sine * sin(angle)
        }) * gain)
    }

    /// Renders a periodic Fourier series as mono PCM. Harmonics at or above
    /// Nyquist are rejected rather than silently aliased or dropped.
    public static func render(
        _ series: FourierSeries,
        fundamentalFrequency: Double,
        sampleRate: Int,
        frameCount: Int,
        maximumFrameCount: Int,
        initialPhase: Double = 0,
        gain: Double = 1,
        removeDC: Bool = true
    ) throws -> PCMBuffer {
        try validate(
            series, fundamentalFrequency: fundamentalFrequency, sampleRate: sampleRate,
            frameCount: frameCount, maximumFrameCount: maximumFrameCount,
            initialPhase: initialPhase, gain: gain
        )
        let dc = removeDC ? 0 : series.dc
        let samples = (0..<frameCount).map { frame in
            sample(
                series, frame: frame, fundamentalFrequency: fundamentalFrequency,
                sampleRate: sampleRate, initialPhase: initialPhase, gain: gain, dc: dc
            )
        }
        return try PCMBuffer(sampleRate: sampleRate, samples: samples)
    }

    @concurrent
    static func renderCancellable(
        _ series: FourierSeries,
        fundamentalFrequency: Double,
        sampleRate: Int,
        frameCount: Int,
        maximumFrameCount: Int,
        initialPhase: Double,
        gain: Double,
        removeDC: Bool,
        progressIntervalFrames: Int,
        reportProgress: @Sendable (Int) -> Void
    ) async throws -> PCMBuffer {
        try validate(
            series, fundamentalFrequency: fundamentalFrequency, sampleRate: sampleRate,
            frameCount: frameCount, maximumFrameCount: maximumFrameCount,
            initialPhase: initialPhase, gain: gain
        )
        guard progressIntervalFrames > 0 else { throw FourierError.invalidAudioFormat }
        let dc = removeDC ? 0 : series.dc
        var samples: [Float] = []
        var completedFrames = 0
        var lastReportedFrame = 0
        do {
            try Task.checkCancellation()
            samples.reserveCapacity(frameCount)
            while completedFrames < frameCount {
                let chunkLength = min(min(1_024, progressIntervalFrames), frameCount - completedFrames)
                let chunkEnd = completedFrames + chunkLength
                for frame in completedFrames..<chunkEnd {
                    samples.append(sample(
                        series, frame: frame, fundamentalFrequency: fundamentalFrequency,
                        sampleRate: sampleRate, initialPhase: initialPhase, gain: gain, dc: dc
                    ))
                }
                completedFrames = chunkEnd
                if completedFrames - lastReportedFrame >= progressIntervalFrames || completedFrames == frameCount {
                    reportProgress(completedFrames)
                    lastReportedFrame = completedFrames
                }
                await Task.yield()
                try Task.checkCancellation()
            }
        } catch is CancellationError {
            throw AudioRenderTaskError.cancelled(
                completedFrameCount: completedFrames,
                totalFrameCount: frameCount
            )
        }
        return try PCMBuffer(sampleRate: sampleRate, samples: samples)
    }
}
