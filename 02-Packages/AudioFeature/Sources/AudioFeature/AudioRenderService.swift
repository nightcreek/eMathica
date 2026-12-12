import AudioCreation
import Foundation

/// Renders common AudioCreation requests through a bounded exact-key PCM cache.
///
/// The service caches only complete PCM values. It does not capture document state,
/// qualify whether a result is current, or authorize playback.
public struct AudioRenderService: Sendable {
    let cache: AudioRenderCache

    /// Creates a render service backed by `cache`.
    public init(cache: AudioRenderCache) {
        self.cache = cache
    }

    /// Renders a bounded single-frequency Fourier-series request, reusing an exact cache hit.
    ///
    /// Cancellation of the calling task propagates to the underlying cancellable render job.
    public func renderHarmonicSeries(
        _ series: FourierSeries,
        fundamentalFrequency: Double,
        sampleRate: Int,
        frameCount: Int,
        maximumFrameCount: Int,
        initialPhase: Double = 0,
        gain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) async throws -> PCMBuffer {
        let key = AudioRenderCacheKey(
            series: series,
            fundamentalFrequency: fundamentalFrequency,
            sampleRate: sampleRate,
            frameCount: frameCount,
            maximumFrameCount: maximumFrameCount,
            initialPhase: initialPhase,
            gain: gain,
            removeDC: removeDC
        )
        return try await cache.renderOrReuse(for: key) {
            let job = try AudioRenderJob.start(
                series: series,
                fundamentalFrequency: fundamentalFrequency,
                sampleRate: sampleRate,
                frameCount: frameCount,
                maximumFrameCount: maximumFrameCount,
                initialPhase: initialPhase,
                gain: gain,
                removeDC: removeDC,
                progressIntervalFrames: progressIntervalFrames
            )
            return try await job.value()
        }
    }

    /// Renders a bounded song request, reusing an exact cache hit.
    ///
    /// Cancellation of the calling task propagates to the underlying cancellable render job.
    public func renderSong(
        _ song: AudioSong,
        timbres: [AudioTimbreID: AudioTimbre],
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumScheduledNotes: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) async throws -> PCMBuffer {
        let key = AudioRenderCacheKey(
            song: song,
            timbres: timbres,
            sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumScheduledNotes: maximumScheduledNotes,
            maximumSynthesisOperations: maximumSynthesisOperations,
            region: region,
            masterGain: masterGain,
            removeDC: removeDC
        )
        return try await cache.renderOrReuse(for: key) {
            let job = try AudioRenderJob.start(
                song: song,
                timbres: timbres,
                sampleRate: sampleRate,
                maximumFrameCount: maximumFrameCount,
                maximumScheduledNotes: maximumScheduledNotes,
                maximumSynthesisOperations: maximumSynthesisOperations,
                region: region,
                masterGain: masterGain,
                removeDC: removeDC,
                progressIntervalFrames: progressIntervalFrames
            )
            return try await job.value()
        }
    }

    /// Renders one track at its committed musical offsets through the exact-key PCM cache.
    public func renderTrack(
        _ track: AudioTrack,
        timbre: AudioTimbre,
        beatsPerMinute: Double,
        timeSignature: TimeSignature = try! TimeSignature(numerator: 4, denominator: 4),
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) async throws -> PCMBuffer {
        let key = AudioRenderCacheKey(
            track: track,
            timbre: timbre,
            beatsPerMinute: beatsPerMinute,
            timeSignature: timeSignature,
            sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumSynthesisOperations: maximumSynthesisOperations,
            region: region,
            masterGain: masterGain,
            removeDC: removeDC
        )
        return try await cache.renderOrReuse(for: key) {
            let job = try AudioRenderJob.start(
                track: track,
                timbre: timbre,
                beatsPerMinute: beatsPerMinute,
                timeSignature: timeSignature,
                sampleRate: sampleRate,
                maximumFrameCount: maximumFrameCount,
                maximumSynthesisOperations: maximumSynthesisOperations,
                region: region,
                masterGain: masterGain,
                removeDC: removeDC,
                progressIntervalFrames: progressIntervalFrames
            )
            return try await job.value()
        }
    }
}
