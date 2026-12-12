import AudioCreation
import DocumentRuntime
import Foundation

/// A cancellable, progress-reporting render of one fixed accepted preview song.
/// Its basis remains revocable and must be validated at each consumption boundary.
public struct AudioPreviewSongRenderUpdate: Equatable, Sendable {
    public let state: AudioRenderJobState
    public let completedFrameCount: Int
    public let totalFrameCount: Int

    public var completedFraction: Double {
        guard totalFrameCount > 0 else { return state == .completed ? 1 : 0 }
        return Double(completedFrameCount) / Double(totalFrameCount)
    }

    fileprivate init(_ update: AudioRenderUpdate) {
        state = update.state
        completedFrameCount = update.completedFrameCount
        totalFrameCount = update.totalFrameCount
    }

    fileprivate init(state: AudioRenderJobState, frameCount: Int) {
        self.state = state
        completedFrameCount = frameCount
        totalFrameCount = frameCount
    }
}

public struct AudioPreviewSongRenderJob: Sendable {
    public let id: UUID
    public let capture: AudioPreviewSongCapture
    public let updates: AsyncStream<AudioPreviewSongRenderUpdate>
    private let task: Task<AudioPreviewSongRenderResult, Error>

    fileprivate init(
        id: UUID,
        capture: AudioPreviewSongCapture,
        updates: AsyncStream<AudioPreviewSongRenderUpdate>,
        task: Task<AudioPreviewSongRenderResult, Error>
    ) {
        self.id = id
        self.capture = capture
        self.updates = updates
        self.task = task
    }

    public func value() async throws -> AudioPreviewSongRenderResult {
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    public func cancel() {
        task.cancel()
    }
}

public enum AudioPreviewSongCaptureError: Error, Equatable, Sendable {
    case songNotFound(AudioSongID)
}

/// A selected song and its complete timbre map from one accepted, revocable Document preview.
public struct AudioPreviewSongCapture: Sendable {
    public let preview: DocumentPreviewCapture<AudioLibrarySnapshot>
    public let callbackBasis: DocumentCallbackBasis
    public let song: AudioSong
    public let timbres: [AudioTimbreID: AudioTimbre]

    public init(
        preview: DocumentPreviewCapture<AudioLibrarySnapshot>,
        songID: AudioSongID
    ) throws {
        let library = preview.content
        guard let song = library.song(id: songID) else {
            throw AudioPreviewSongCaptureError.songNotFound(songID)
        }
        self.preview = preview
        callbackBasis = preview.candidateBasis.source
        self.song = song
        timbres = Dictionary(uniqueKeysWithValues: library.timbres.map { ($0.id, $0) })
    }

    /// Checks the temporary capture permit before a consumer accepts or starts using its result.
    public func validateCurrentness(
        using runtime: DocumentAuthoringRuntime<AudioLibrarySnapshot>
    ) async throws {
        try await runtime.validatePreviewCapture(preview)
    }
}

/// Complete PCM tied to one accepted preview candidate. The capture remains revocable after render.
public struct AudioPreviewSongRenderResult: Sendable {
    public let capture: AudioPreviewSongCapture
    public let pcm: PCMBuffer

    public func validateCurrentness(
        using runtime: DocumentAuthoringRuntime<AudioLibrarySnapshot>
    ) async throws {
        try await capture.validateCurrentness(using: runtime)
    }
}

public enum AudioPreviewTrackCaptureError: Error, Equatable, Sendable {
    case songNotFound(AudioSongID)
    case trackNotFound(songID: AudioSongID, trackID: AudioTrackID)
    case timbreNotFound(AudioTimbreID)
}

/// One track, its referenced timbre, and song timing from a revocable accepted library preview.
public struct AudioPreviewTrackCapture: Sendable {
    public let preview: DocumentPreviewCapture<AudioLibrarySnapshot>
    public let callbackBasis: DocumentCallbackBasis
    public let song: AudioSong
    public let track: AudioTrack
    public let timbre: AudioTimbre

    public init(
        preview: DocumentPreviewCapture<AudioLibrarySnapshot>,
        songID: AudioSongID,
        trackID: AudioTrackID
    ) throws {
        guard let song = preview.content.song(id: songID) else {
            throw AudioPreviewTrackCaptureError.songNotFound(songID)
        }
        guard let track = song.tracks.first(where: { $0.id == trackID }) else {
            throw AudioPreviewTrackCaptureError.trackNotFound(songID: songID, trackID: trackID)
        }
        guard let timbre = preview.content.timbre(id: track.timbreID) else {
            throw AudioPreviewTrackCaptureError.timbreNotFound(track.timbreID)
        }
        self.preview = preview
        callbackBasis = preview.candidateBasis.source
        self.song = song
        self.track = track
        self.timbre = timbre
    }

    public func validateCurrentness(
        using runtime: DocumentAuthoringRuntime<AudioLibrarySnapshot>
    ) async throws {
        try await runtime.validatePreviewCapture(preview)
    }
}

public struct AudioPreviewTrackRenderUpdate: Equatable, Sendable {
    public let state: AudioRenderJobState
    public let completedFrameCount: Int
    public let totalFrameCount: Int

    public var completedFraction: Double {
        guard totalFrameCount > 0 else { return state == .completed ? 1 : 0 }
        return Double(completedFrameCount) / Double(totalFrameCount)
    }

    fileprivate init(_ update: AudioRenderUpdate) {
        state = update.state
        completedFrameCount = update.completedFrameCount
        totalFrameCount = update.totalFrameCount
    }

    fileprivate init(state: AudioRenderJobState, frameCount: Int) {
        self.state = state
        completedFrameCount = frameCount
        totalFrameCount = frameCount
    }
}

public struct AudioPreviewTrackRenderResult: Sendable {
    public let capture: AudioPreviewTrackCapture
    public let pcm: PCMBuffer

    public func validateCurrentness(
        using runtime: DocumentAuthoringRuntime<AudioLibrarySnapshot>
    ) async throws {
        try await capture.validateCurrentness(using: runtime)
    }
}

public struct AudioPreviewTrackRenderJob: Sendable {
    public let id: UUID
    public let capture: AudioPreviewTrackCapture
    public let updates: AsyncStream<AudioPreviewTrackRenderUpdate>
    private let task: Task<AudioPreviewTrackRenderResult, Error>

    fileprivate init(
        id: UUID,
        capture: AudioPreviewTrackCapture,
        updates: AsyncStream<AudioPreviewTrackRenderUpdate>,
        task: Task<AudioPreviewTrackRenderResult, Error>
    ) {
        self.id = id
        self.capture = capture
        self.updates = updates
        self.task = task
    }

    public func value() async throws -> AudioPreviewTrackRenderResult {
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    public func cancel() { task.cancel() }
}

public extension AudioRenderService {
    /// Renders the complete song and timbres from a fixed accepted preview value.
    ///
    /// The result is not a playback permit. Revalidate its preview capture at each host-owned
    /// acceptance/start boundary; a later accepted candidate, commit, cancel, or runtime close revokes it.
    func renderPreviewSong(
        _ capture: AudioPreviewSongCapture,
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumScheduledNotes: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) async throws -> AudioPreviewSongRenderResult {
        let pcm = try await renderSong(
            capture.song,
            timbres: capture.timbres,
            sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumScheduledNotes: maximumScheduledNotes,
            maximumSynthesisOperations: maximumSynthesisOperations,
            region: region,
            masterGain: masterGain,
            removeDC: removeDC,
            progressIntervalFrames: progressIntervalFrames
        )
        return AudioPreviewSongRenderResult(capture: capture, pcm: pcm)
    }

    /// Starts a preview render with bounded progress observation and exact-key cache reuse.
    ///
    /// The fixed capture is checked before lookup and again before returning a completed result.
    /// Cancelling the returned job cancels the underlying AudioCreation render. Only complete,
    /// current PCM is admitted to the cache.
    func startPreviewSongRender(
        _ capture: AudioPreviewSongCapture,
        using runtime: DocumentAuthoringRuntime<AudioLibrarySnapshot>,
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumScheduledNotes: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) async throws -> AudioPreviewSongRenderJob {
        try await capture.validateCurrentness(using: runtime)
        let key = AudioRenderCacheKey(
            song: capture.song,
            timbres: capture.timbres,
            sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumScheduledNotes: maximumScheduledNotes,
            maximumSynthesisOperations: maximumSynthesisOperations,
            region: region,
            masterGain: masterGain,
            removeDC: removeDC
        )
        let jobID = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: AudioPreviewSongRenderUpdate.self,
            bufferingPolicy: .bufferingNewest(1)
        )

        if let cached = await cache.value(for: key) {
            try Task.checkCancellation()
            try await capture.validateCurrentness(using: runtime)
            let task = Task {
                do {
                    try Task.checkCancellation()
                    try await capture.validateCurrentness(using: runtime)
                    continuation.yield(AudioPreviewSongRenderUpdate(state: .completed, frameCount: cached.frameCount))
                    continuation.finish()
                    return AudioPreviewSongRenderResult(capture: capture, pcm: cached)
                } catch {
                    continuation.finish()
                    throw error
                }
            }
            return AudioPreviewSongRenderJob(
                id: jobID, capture: capture, updates: stream, task: task
            )
        }

        try Task.checkCancellation()
        try await capture.validateCurrentness(using: runtime)

        let renderJob = try AudioRenderJob.start(
            song: capture.song,
            timbres: capture.timbres,
            sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumScheduledNotes: maximumScheduledNotes,
            maximumSynthesisOperations: maximumSynthesisOperations,
            region: region,
            masterGain: masterGain,
            removeDC: removeDC,
            progressIntervalFrames: progressIntervalFrames
        )
        let task = Task {
            let forwardingTask = Task {
                for await update in renderJob.updates {
                    continuation.yield(AudioPreviewSongRenderUpdate(update))
                }
            }
            do {
                let pcm = try await renderJob.value()
                await forwardingTask.value
                try Task.checkCancellation()
                try await capture.validateCurrentness(using: runtime)
                _ = try await cache.store(pcm, for: key)
                continuation.finish()
                return AudioPreviewSongRenderResult(capture: capture, pcm: pcm)
            } catch {
                renderJob.cancel()
                await forwardingTask.value
                continuation.finish()
                throw error
            }
        }
        return AudioPreviewSongRenderJob(
            id: jobID, capture: capture, updates: stream, task: task
        )
    }

    /// Starts a revocable single-track preview render with exact-key reuse and bounded progress.
    func startPreviewTrackRender(
        _ capture: AudioPreviewTrackCapture,
        using runtime: DocumentAuthoringRuntime<AudioLibrarySnapshot>,
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) async throws -> AudioPreviewTrackRenderJob {
        try await capture.validateCurrentness(using: runtime)
        let key = AudioRenderCacheKey(
            track: capture.track,
            timbre: capture.timbre,
            beatsPerMinute: capture.song.beatsPerMinute,
            timeSignature: capture.song.timeSignature,
            sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumSynthesisOperations: maximumSynthesisOperations,
            region: region,
            masterGain: masterGain,
            removeDC: removeDC
        )
        let jobID = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: AudioPreviewTrackRenderUpdate.self,
            bufferingPolicy: .bufferingNewest(1)
        )

        if let cached = await cache.value(for: key) {
            try Task.checkCancellation()
            try await capture.validateCurrentness(using: runtime)
            let task = Task {
                do {
                    try Task.checkCancellation()
                    try await capture.validateCurrentness(using: runtime)
                    continuation.yield(AudioPreviewTrackRenderUpdate(state: .completed, frameCount: cached.frameCount))
                    continuation.finish()
                    return AudioPreviewTrackRenderResult(capture: capture, pcm: cached)
                } catch {
                    continuation.finish()
                    throw error
                }
            }
            return AudioPreviewTrackRenderJob(id: jobID, capture: capture, updates: stream, task: task)
        }

        try Task.checkCancellation()
        try await capture.validateCurrentness(using: runtime)
        let renderJob = try AudioRenderJob.start(
            track: capture.track,
            timbre: capture.timbre,
            beatsPerMinute: capture.song.beatsPerMinute,
            timeSignature: capture.song.timeSignature,
            sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumSynthesisOperations: maximumSynthesisOperations,
            region: region,
            masterGain: masterGain,
            removeDC: removeDC,
            progressIntervalFrames: progressIntervalFrames
        )
        let task = Task {
            let forwardingTask = Task {
                for await update in renderJob.updates {
                    continuation.yield(AudioPreviewTrackRenderUpdate(update))
                }
            }
            do {
                let pcm = try await renderJob.value()
                await forwardingTask.value
                try Task.checkCancellation()
                try await capture.validateCurrentness(using: runtime)
                _ = try await cache.store(pcm, for: key)
                continuation.finish()
                return AudioPreviewTrackRenderResult(capture: capture, pcm: pcm)
            } catch {
                renderJob.cancel()
                await forwardingTask.value
                continuation.finish()
                throw error
            }
        }
        return AudioPreviewTrackRenderJob(id: jobID, capture: capture, updates: stream, task: task)
    }
}
