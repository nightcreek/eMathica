import AudioCreation
import AudioPlayback
import DocumentModel
import DocumentRuntime
import Foundation

public enum AudioPreviewPlaybackError: Error, Equatable, Sendable {
    case noActiveEdit
    case wrongEditSession
    case noAcceptedCandidate
    case operationSuperseded
    case previewValidationPending
    case sessionEnding
    case editSessionActive
    case didNotEnterPreparedState
    case stalePlaybackSession
}

/// WAVE-encoded candidate produced away from the playback control actor.
public enum AudioPreviewPlaybackSourceCapture: Sendable {
    case song(AudioPreviewSongCapture)
    case track(AudioPreviewTrackCapture)

    public var preview: DocumentPreviewCapture<AudioLibrarySnapshot> {
        switch self {
        case .song(let capture): capture.preview
        case .track(let capture): capture.preview
        }
    }
}

public struct AudioPreviewPlaybackCandidate: Sendable {
    public let capture: AudioPreviewPlaybackSourceCapture
    public let asset: PlaybackAsset

    private init(capture: AudioPreviewPlaybackSourceCapture, asset: PlaybackAsset) {
        self.capture = capture
        self.asset = asset
    }

    /// Encodes the complete rendered PCM on a detached task so RIFF allocation does not occupy MainActor.
    public static func encode(_ render: AudioPreviewSongRenderResult) async throws -> Self {
        try await Task.detached(priority: nil) {
            let artifact = try WaveFileEncoder.encode(render.pcm)
            return Self(capture: .song(render.capture), asset: try PlaybackAsset(data: artifact.data))
        }.value
    }

    public static func encode(_ render: AudioPreviewTrackRenderResult) async throws -> Self {
        try await Task.detached(priority: nil) {
            let artifact = try WaveFileEncoder.encode(render.pcm)
            return Self(capture: .track(render.capture), asset: try PlaybackAsset(data: artifact.data))
        }.value
    }
}

public struct AudioPreviewPlaybackSessionHandle: Hashable, Sendable {
    public let id: UUID
    public let candidateBasis: DocumentAcceptedCandidateBasis
    fileprivate let assetID: PlaybackAssetID

    fileprivate init(candidateBasis: DocumentAcceptedCandidateBasis, assetID: PlaybackAssetID) {
        id = UUID()
        self.candidateBasis = candidateBasis
        self.assetID = assetID
    }
}

public struct AudioPreviewPlaybackReceipt: Sendable {
    public let preparedState: PlaybackSnapshot
    public let stateAfterStartCommand: PlaybackSnapshot
    public let session: AudioPreviewPlaybackSessionHandle
}

public enum AudioPreviewPlaybackEvent: Equatable, Sendable {
    case state(candidate: DocumentAcceptedCandidateBasis, snapshot: PlaybackSnapshot)
    case revoked(
        candidate: DocumentAcceptedCandidateBasis,
        expectedAsset: PlaybackAssetID,
        reason: AudioPreviewPlaybackRevocationReason
    )
}

public enum AudioPreviewPlaybackRevocationReason: Equatable, Sendable {
    case previewPermitRevoked
    case controllerAssetChanged(actualAsset: PlaybackAssetID?)
}

/// Owns the preview Document runtime and playback controller so candidate revocation and
/// transport commands pass through one MainActor command boundary. Rendering remains asynchronous.
@MainActor
public final class AudioPreviewPlaybackCoordinator {
    private let runtime: DocumentAuthoringRuntime<AudioLibrarySnapshot>
    private let renderService: AudioRenderService
    private let controller: AudioPlaybackController
    private var authorSession: DocumentEditSession?
    private var acceptedCandidate: DocumentAcceptedCandidateBasis?
    private var generation: UInt64 = 0
    private var pendingValidationRequests = 0
    private var sessionEnding = false
    private var activePlaybackSession: AudioPreviewPlaybackSessionHandle?
    private var activePreviewRenderJob: AudioPreviewSongRenderJob?
    private var activePreviewTrackRenderJob: AudioPreviewTrackRenderJob?

    public init(library: AudioLibrarySnapshot, renderService: AudioRenderService) {
        runtime = DocumentAuthoringRuntime(content: library)
        self.renderService = renderService
        controller = AudioPlaybackController()
    }

    /// Creates a preview coordinator that shares a host-owned playback transport.
    /// Use this when preview and committed playback must obey one App-level transport owner.
    public init(
        library: AudioLibrarySnapshot,
        renderService: AudioRenderService,
        playbackController: AudioPlaybackController
    ) {
        runtime = DocumentAuthoringRuntime(content: library)
        self.renderService = renderService
        controller = playbackController
    }

    public init(
        library: AudioLibrarySnapshot,
        renderService: AudioRenderService,
        engine: any AudioPlaybackEngine
    ) {
        runtime = DocumentAuthoringRuntime(content: library)
        self.renderService = renderService
        controller = AudioPlaybackController(engine: engine)
    }

    public func beginEdit() async throws -> DocumentEditSession {
        guard !sessionEnding else { throw AudioPreviewPlaybackError.sessionEnding }
        invalidateCurrentPlayback()
        let session = try await runtime.beginEdit()
        authorSession = session
        acceptedCandidate = nil
        return session
    }

    public func preview(
        _ candidate: AudioLibrarySnapshot,
        session: DocumentEditSession,
        validate: @escaping DocumentAuthoringRuntime<AudioLibrarySnapshot>.CandidateValidator
    ) async throws -> DocumentPreviewPublication {
        guard !sessionEnding else { throw AudioPreviewPlaybackError.sessionEnding }
        guard authorSession == session else { throw AudioPreviewPlaybackError.wrongEditSession }
        invalidateCurrentPlayback()
        let operation = generation
        pendingValidationRequests += 1
        defer { pendingValidationRequests -= 1 }
        do {
            let publication = try await runtime.preview(candidate, session: session, validate: validate)
            guard generation == operation else { return .superseded }
            switch publication {
            case .accepted(let basis), .unchanged(let basis): acceptedCandidate = basis
            case .superseded, .cancelled: break
            }
            return publication
        } catch {
            guard generation == operation else { return .superseded }
            throw error
        }
    }

    public func startPreviewSongRender(
        songID: AudioSongID,
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumScheduledNotes: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) async throws -> AudioPreviewSongRenderJob {
        guard !sessionEnding else { throw AudioPreviewPlaybackError.sessionEnding }
        guard pendingValidationRequests == 0 else { throw AudioPreviewPlaybackError.previewValidationPending }
        guard let session = authorSession else { throw AudioPreviewPlaybackError.noActiveEdit }
        guard let basis = acceptedCandidate else { throw AudioPreviewPlaybackError.noAcceptedCandidate }
        activePreviewRenderJob?.cancel()
        activePreviewRenderJob = nil
        activePreviewTrackRenderJob?.cancel()
        activePreviewTrackRenderJob = nil
        generation &+= 1
        let operation = generation
        let documentCapture = try await runtime.capturePreview(session: session, candidate: basis)
        guard generation == operation else { throw AudioPreviewPlaybackError.operationSuperseded }
        let capture = try AudioPreviewSongCapture(preview: documentCapture, songID: songID)
        let job = try await renderService.startPreviewSongRender(
            capture, using: runtime,
            sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumScheduledNotes: maximumScheduledNotes,
            maximumSynthesisOperations: maximumSynthesisOperations,
            region: region,
            masterGain: masterGain,
            removeDC: removeDC,
            progressIntervalFrames: progressIntervalFrames
        )
        guard generation == operation else {
            job.cancel()
            throw AudioPreviewPlaybackError.operationSuperseded
        }
        activePreviewRenderJob = job
        return job
    }

    public func renderPreviewSong(
        songID: AudioSongID,
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumScheduledNotes: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) async throws -> AudioPreviewSongRenderResult {
        let job = try await startPreviewSongRender(
            songID: songID,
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

    public func startPreviewTrackRender(
        songID: AudioSongID,
        trackID: AudioTrackID,
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) async throws -> AudioPreviewTrackRenderJob {
        guard !sessionEnding else { throw AudioPreviewPlaybackError.sessionEnding }
        guard pendingValidationRequests == 0 else { throw AudioPreviewPlaybackError.previewValidationPending }
        guard let session = authorSession else { throw AudioPreviewPlaybackError.noActiveEdit }
        guard let basis = acceptedCandidate else { throw AudioPreviewPlaybackError.noAcceptedCandidate }
        activePreviewRenderJob?.cancel()
        activePreviewRenderJob = nil
        activePreviewTrackRenderJob?.cancel()
        activePreviewTrackRenderJob = nil
        generation &+= 1
        let operation = generation
        let documentCapture = try await runtime.capturePreview(session: session, candidate: basis)
        guard generation == operation else { throw AudioPreviewPlaybackError.operationSuperseded }
        let capture = try AudioPreviewTrackCapture(
            preview: documentCapture,
            songID: songID,
            trackID: trackID
        )
        let job = try await renderService.startPreviewTrackRender(
            capture,
            using: runtime,
            sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumSynthesisOperations: maximumSynthesisOperations,
            region: region,
            masterGain: masterGain,
            removeDC: removeDC,
            progressIntervalFrames: progressIntervalFrames
        )
        guard generation == operation else {
            job.cancel()
            throw AudioPreviewPlaybackError.operationSuperseded
        }
        activePreviewTrackRenderJob = job
        return job
    }

    public func renderPreviewTrack(
        songID: AudioSongID,
        trackID: AudioTrackID,
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) async throws -> AudioPreviewTrackRenderResult {
        let job = try await startPreviewTrackRender(
            songID: songID,
            trackID: trackID,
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

    /// Revalidates a completed preview render before a consumer accepts it for another use.
    /// This does not make the result durable or satisfy an external target-quality policy.
    public func validateCurrentness(of result: AudioPreviewSongRenderResult) async throws {
        guard !sessionEnding,
              pendingValidationRequests == 0,
              authorSession?.id == result.capture.preview.sessionID,
              acceptedCandidate == result.capture.preview.candidateBasis else {
            throw AudioPreviewPlaybackError.operationSuperseded
        }
        try await runtime.validatePreviewCapture(result.capture.preview)
        guard !sessionEnding,
              authorSession?.id == result.capture.preview.sessionID,
              acceptedCandidate == result.capture.preview.candidateBasis else {
            throw AudioPreviewPlaybackError.operationSuperseded
        }
    }

    public func validateCurrentness(of result: AudioPreviewTrackRenderResult) async throws {
        guard !sessionEnding,
              pendingValidationRequests == 0,
              authorSession?.id == result.capture.preview.sessionID,
              acceptedCandidate == result.capture.preview.candidateBasis else {
            throw AudioPreviewPlaybackError.operationSuperseded
        }
        try await runtime.validatePreviewCapture(result.capture.preview)
        guard !sessionEnding,
              authorSession?.id == result.capture.preview.sessionID,
              acceptedCandidate == result.capture.preview.candidateBasis else {
            throw AudioPreviewPlaybackError.operationSuperseded
        }
    }

    /// Accepts and starts a fixed preview result. No suspension occurs between the final
    /// revocable-permit check and the prepare/start commands.
    public func prepareAndStart(
        _ candidate: AudioPreviewPlaybackCandidate,
        loop: PlaybackLoopPolicy = .once
    ) async throws -> AudioPreviewPlaybackReceipt {
        guard !sessionEnding else { throw AudioPreviewPlaybackError.sessionEnding }
        guard pendingValidationRequests == 0 else { throw AudioPreviewPlaybackError.previewValidationPending }
        guard let session = authorSession,
              session.id == candidate.capture.preview.sessionID,
              acceptedCandidate == candidate.capture.preview.candidateBasis else {
            throw AudioPreviewPlaybackError.noAcceptedCandidate
        }
        invalidateCurrentPlayback()
        let operation = generation
        try await runtime.validatePreviewCapture(candidate.capture.preview)
        guard generation == operation,
              authorSession?.id == session.id,
              acceptedCandidate == candidate.capture.preview.candidateBasis else {
            throw AudioPreviewPlaybackError.operationSuperseded
        }

        let prepared = try controller.prepare(candidate.asset)
        guard prepared.status == .prepared else {
            throw AudioPreviewPlaybackError.didNotEnterPreparedState
        }
        let started = try controller.play(loop: loop)
        let handle = AudioPreviewPlaybackSessionHandle(
            candidateBasis: candidate.capture.preview.candidateBasis,
            assetID: candidate.asset.id
        )
        activePlaybackSession = handle
        return AudioPreviewPlaybackReceipt(
            preparedState: prepared,
            stateAfterStartCommand: started,
            session: handle
        )
    }

    public func play(
        _ session: AudioPreviewPlaybackSessionHandle,
        loop: PlaybackLoopPolicy = .once
    ) throws -> PlaybackSnapshot {
        try validatePlaybackSession(session)
        return try controller.play(loop: loop)
    }

    public func pause(_ session: AudioPreviewPlaybackSessionHandle) throws -> PlaybackSnapshot {
        try validatePlaybackSession(session)
        return try controller.pause()
    }

    public func seek(_ session: AudioPreviewPlaybackSessionHandle, to time: TimeInterval) throws -> PlaybackSnapshot {
        try validatePlaybackSession(session)
        return try controller.seek(to: time)
    }

    @discardableResult
    public func stop(_ session: AudioPreviewPlaybackSessionHandle) throws -> PlaybackSnapshot {
        try validatePlaybackSession(session)
        activePlaybackSession = nil
        return controller.stop()
    }

    public func observe(_ session: AudioPreviewPlaybackSessionHandle) -> AsyncStream<AudioPreviewPlaybackEvent> {
        let upstream = controller.observe()
        let basis = session.candidateBasis
        let expectedAsset = session.assetID
        let (stream, continuation) = AsyncStream.makeStream(
            of: AudioPreviewPlaybackEvent.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let task = Task { @MainActor [weak self] in
            for await snapshot in upstream {
                guard let self else { break }
                guard self.activePlaybackSession?.id == session.id else {
                    continuation.yield(.revoked(
                        candidate: basis,
                        expectedAsset: expectedAsset,
                        reason: .previewPermitRevoked
                    ))
                    break
                }
                if snapshot.assetID == expectedAsset {
                    continuation.yield(.state(candidate: basis, snapshot: snapshot))
                } else {
                    continuation.yield(.revoked(
                        candidate: basis,
                        expectedAsset: expectedAsset,
                        reason: .controllerAssetChanged(actualAsset: snapshot.assetID)
                    ))
                    break
                }
                if Task.isCancelled { break }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    @discardableResult
    public func commit(session: DocumentEditSession) async throws -> DocumentSnapshot<AudioLibrarySnapshot> {
        guard !sessionEnding else { throw AudioPreviewPlaybackError.sessionEnding }
        guard pendingValidationRequests == 0 else { throw AudioPreviewPlaybackError.previewValidationPending }
        guard authorSession == session else { throw AudioPreviewPlaybackError.wrongEditSession }
        guard let basis = acceptedCandidate else { throw AudioPreviewPlaybackError.noAcceptedCandidate }
        invalidateCurrentPlayback()
        sessionEnding = true
        do {
            let snapshot = try await runtime.commit(session: session, candidate: basis)
            authorSession = nil
            acceptedCandidate = nil
            sessionEnding = false
            return snapshot
        } catch {
            sessionEnding = false
            throw error
        }
    }

    @discardableResult
    public func cancel(session: DocumentEditSession) async throws -> DocumentSnapshot<AudioLibrarySnapshot> {
        guard !sessionEnding else { throw AudioPreviewPlaybackError.sessionEnding }
        guard pendingValidationRequests == 0 else { throw AudioPreviewPlaybackError.previewValidationPending }
        guard authorSession == session else { throw AudioPreviewPlaybackError.wrongEditSession }
        invalidateCurrentPlayback()
        sessionEnding = true
        do {
            let snapshot = try await runtime.cancel(session: session)
            authorSession = nil
            acceptedCandidate = nil
            sessionEnding = false
            return snapshot
        } catch {
            sessionEnding = false
            throw error
        }
    }

    public func close() async {
        sessionEnding = true
        invalidateCurrentPlayback()
        authorSession = nil
        acceptedCandidate = nil
        await runtime.close()
    }

    public func currentSnapshot() async throws -> DocumentSnapshot<AudioLibrarySnapshot> {
        try await runtime.currentSnapshot()
    }

    @discardableResult
    public func undo() async throws -> DocumentSnapshot<AudioLibrarySnapshot> {
        guard !sessionEnding else { throw AudioPreviewPlaybackError.sessionEnding }
        guard authorSession == nil else { throw AudioPreviewPlaybackError.editSessionActive }
        invalidateCurrentPlayback()
        return try await runtime.undo()
    }

    @discardableResult
    public func redo() async throws -> DocumentSnapshot<AudioLibrarySnapshot> {
        guard !sessionEnding else { throw AudioPreviewPlaybackError.sessionEnding }
        guard authorSession == nil else { throw AudioPreviewPlaybackError.editSessionActive }
        invalidateCurrentPlayback()
        return try await runtime.redo()
    }

    public func playbackSnapshot() -> PlaybackSnapshot { controller.snapshot() }

    private func invalidateCurrentPlayback() {
        generation &+= 1
        activePreviewRenderJob?.cancel()
        activePreviewRenderJob = nil
        activePreviewTrackRenderJob?.cancel()
        activePreviewTrackRenderJob = nil
        activePlaybackSession = nil
        _ = controller.stop()
    }

    private func validatePlaybackSession(_ session: AudioPreviewPlaybackSessionHandle) throws {
        guard activePlaybackSession == session,
              controller.snapshot().assetID == session.assetID else {
            throw AudioPreviewPlaybackError.stalePlaybackSession
        }
    }
}
