import Foundation

public enum AudioRenderJobState: String, Sendable {
    case rendering
    case completed
    case cancelled
    case failed
}

public struct AudioRenderUpdate: Equatable, Sendable {
    public let state: AudioRenderJobState
    public let completedFrameCount: Int
    public let totalFrameCount: Int

    public var completedFraction: Double {
        guard totalFrameCount > 0 else { return state == .completed ? 1 : 0 }
        return Double(completedFrameCount) / Double(totalFrameCount)
    }
}

public enum AudioRenderTaskError: Error, Equatable, Sendable {
    case cancelled(completedFrameCount: Int, totalFrameCount: Int)
}

/// A cancellable offline render with bounded, coalesced progress observation.
/// The result task throws on cancellation; a partial PCM buffer is never
/// returned as a successful artifact.
public struct AudioRenderJob: Sendable {
    public let id: UUID
    public let updates: AsyncStream<AudioRenderUpdate>
    private let task: Task<PCMBuffer, Error>

    private init(id: UUID, updates: AsyncStream<AudioRenderUpdate>, task: Task<PCMBuffer, Error>) {
        self.id = id
        self.updates = updates
        self.task = task
    }

    public func value() async throws -> PCMBuffer {
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    public func cancel() {
        task.cancel()
    }

    public static func start(
        series: FourierSeries,
        fundamentalFrequency: Double,
        sampleRate: Int,
        frameCount: Int,
        maximumFrameCount: Int,
        initialPhase: Double = 0,
        gain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) throws -> AudioRenderJob {
        guard progressIntervalFrames > 0 else { throw FourierError.invalidAudioFormat }
        try OfflineHarmonicSynthesizer.validate(
            series, fundamentalFrequency: fundamentalFrequency, sampleRate: sampleRate,
            frameCount: frameCount, maximumFrameCount: maximumFrameCount,
            initialPhase: initialPhase, gain: gain
        )
        return makeJob(totalFrameCount: frameCount) { reportProgress in
            try await OfflineHarmonicSynthesizer.renderCancellable(
                series,
                fundamentalFrequency: fundamentalFrequency,
                sampleRate: sampleRate,
                frameCount: frameCount,
                maximumFrameCount: maximumFrameCount,
                initialPhase: initialPhase,
                gain: gain,
                removeDC: removeDC,
                progressIntervalFrames: progressIntervalFrames,
                reportProgress: reportProgress
            )
        }
    }

    /// Starts a cancellable render of one note using the standard song scheduler and budgets.
    public static func start(
        note: AudioNote,
        timbre: AudioTimbre,
        beatsPerMinute: Double,
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumSynthesisOperations: Int,
        masterGain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) throws -> AudioRenderJob {
        let song = try AudioNoteRenderer.auditionSong(
            note: note,
            timbre: timbre,
            beatsPerMinute: beatsPerMinute
        )
        return try start(
            song: song,
            timbres: [timbre.id: timbre],
            sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumScheduledNotes: 1,
            maximumSynthesisOperations: maximumSynthesisOperations,
            masterGain: masterGain,
            removeDC: removeDC,
            progressIntervalFrames: progressIntervalFrames
        )
    }

    /// Starts a cancellable render of one track while retaining its musical
    /// offsets, using the same scheduler and validation as a song render.
    public static func start(
        track: AudioTrack,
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
    ) throws -> AudioRenderJob {
        guard track.timbreID == timbre.id else {
            throw MusicModelError.missingTimbre(track.timbreID)
        }
        let song = try AudioSong(
            title: track.name,
            beatsPerMinute: beatsPerMinute,
            timeSignature: timeSignature,
            tracks: [track]
        )
        return try start(
            song: song,
            timbres: [timbre.id: timbre],
            sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumScheduledNotes: track.notes.count,
            maximumSynthesisOperations: maximumSynthesisOperations,
            region: region,
            masterGain: masterGain,
            removeDC: removeDC,
            progressIntervalFrames: progressIntervalFrames
        )
    }

    public static func start(
        song: AudioSong,
        timbres: [AudioTimbreID: AudioTimbre],
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumScheduledNotes: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) throws -> AudioRenderJob {
        guard progressIntervalFrames > 0 else { throw MusicModelError.invalidRenderConfiguration }
        let plan = try AudioSongRenderer.prepare(
            song: song, timbres: timbres, sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumScheduledNotes: maximumScheduledNotes,
            maximumSynthesisOperations: maximumSynthesisOperations,
            region: region, masterGain: masterGain, removeDC: removeDC
        )
        return makeJob(totalFrameCount: plan.outputFrameCount) { reportProgress in
            try await AudioSongRenderer.renderPreparedCancellable(
                plan, progressIntervalFrames: progressIntervalFrames,
                reportProgress: reportProgress
            )
        }
    }

    private static func makeJob(
        totalFrameCount: Int,
        operation: @escaping @Sendable (@Sendable (Int) -> Void) async throws -> PCMBuffer
    ) -> AudioRenderJob {
        let jobID = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: AudioRenderUpdate.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let task = Task {
            continuation.yield(AudioRenderUpdate(
                state: .rendering, completedFrameCount: 0, totalFrameCount: totalFrameCount
            ))
            do {
                let pcm = try await operation { completed in
                    continuation.yield(AudioRenderUpdate(
                        state: .rendering, completedFrameCount: completed, totalFrameCount: totalFrameCount
                    ))
                }
                continuation.yield(AudioRenderUpdate(
                    state: .completed, completedFrameCount: totalFrameCount, totalFrameCount: totalFrameCount
                ))
                continuation.finish()
                return pcm
            } catch let error as AudioRenderTaskError {
                if case .cancelled(let completed, let total) = error {
                    continuation.yield(AudioRenderUpdate(
                        state: .cancelled, completedFrameCount: completed, totalFrameCount: total
                    ))
                }
                continuation.finish()
                throw error
            } catch {
                continuation.yield(AudioRenderUpdate(
                    state: .failed, completedFrameCount: totalFrameCount, totalFrameCount: totalFrameCount
                ))
                continuation.finish()
                throw error
            }
        }
        return AudioRenderJob(id: jobID, updates: stream, task: task)
    }
}
