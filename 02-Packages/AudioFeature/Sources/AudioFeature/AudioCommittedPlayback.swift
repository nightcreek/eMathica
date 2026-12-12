import AudioCreation
import AudioPlayback
import DocumentRuntime
import Foundation

/// An immutable WAVE candidate encoded from a complete committed-song render.
/// Construct it off the main actor so encoding does not occupy the playback control actor.
public struct AudioCommittedPlaybackCandidate: Sendable {
    public let callbackBasis: DocumentCallbackBasis
    public let asset: PlaybackAsset

    public init(render: AudioCommittedSongRenderResult) throws {
        let artifact = try WaveFileEncoder.encode(render.pcm)
        callbackBasis = render.capture.callbackBasis
        asset = try PlaybackAsset(data: artifact.data)
    }

    public init(render: AudioCommittedTrackRenderResult) throws {
        let artifact = try WaveFileEncoder.encode(render.pcm)
        callbackBasis = render.capture.callbackBasis
        asset = try PlaybackAsset(data: artifact.data)
    }
}

/// Controller state snapshots for prepare and the accepted start command.
/// A `.playing` snapshot is not evidence that the user heard audible output.
public struct AudioCommittedPlaybackReceipt: Sendable {
    public let preparedState: PlaybackSnapshot
    public let stateAfterStartCommand: PlaybackSnapshot
    public let session: AudioCommittedPlaybackSession
}

public enum AudioCommittedPlaybackError: Error, Equatable, Sendable {
    case didNotEnterPreparedState
    case controllerAssetChanged(expected: PlaybackAssetID, actual: PlaybackAssetID?)
}

public enum AudioCommittedPlaybackEvent: Equatable, Sendable {
    case state(source: DocumentCallbackBasis, snapshot: PlaybackSnapshot)
    case controllerAssetChanged(source: DocumentCallbackBasis, expected: PlaybackAssetID, actual: PlaybackAssetID?)
}

/// Source-bound controls for one committed render on a shared host playback controller.
/// This handle never sends a command to an asset owned by a newer playback session.
@MainActor
public final class AudioCommittedPlaybackSession {
    public let id: UUID
    public let callbackBasis: DocumentCallbackBasis
    private let assetID: PlaybackAssetID
    private let controller: AudioPlaybackController

    fileprivate init(callbackBasis: DocumentCallbackBasis, assetID: PlaybackAssetID, controller: AudioPlaybackController) {
        id = UUID()
        self.callbackBasis = callbackBasis
        self.assetID = assetID
        self.controller = controller
    }

    public func snapshot() throws -> AudioCommittedPlaybackEvent {
        try event(for: controller.snapshot())
    }

    @discardableResult
    public func play(loop: PlaybackLoopPolicy = .once) throws -> AudioCommittedPlaybackEvent {
        try ensureAssetIsCurrent()
        return .state(source: callbackBasis, snapshot: try controller.play(loop: loop))
    }

    @discardableResult
    public func pause() throws -> AudioCommittedPlaybackEvent {
        try ensureAssetIsCurrent()
        return .state(source: callbackBasis, snapshot: try controller.pause())
    }

    @discardableResult
    public func seek(to time: TimeInterval) throws -> AudioCommittedPlaybackEvent {
        try ensureAssetIsCurrent()
        return .state(source: callbackBasis, snapshot: try controller.seek(to: time))
    }

    @discardableResult
    public func stop() throws -> AudioCommittedPlaybackEvent {
        try ensureAssetIsCurrent()
        return .state(source: callbackBasis, snapshot: controller.stop())
    }

    /// Progress is coalesced. Cancelling this observation does not stop the transport.
    public func observe() -> AsyncStream<AudioCommittedPlaybackEvent> {
        let upstream = controller.observe()
        let assetID = assetID
        let basis = callbackBasis
        let (stream, continuation) = AsyncStream.makeStream(
            of: AudioCommittedPlaybackEvent.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let forwardingTask = Task { @MainActor in
            for await state in upstream {
                if state.assetID == assetID {
                    continuation.yield(.state(source: basis, snapshot: state))
                } else {
                    continuation.yield(.controllerAssetChanged(
                        source: basis, expected: assetID, actual: state.assetID
                    ))
                    break
                }
                if Task.isCancelled { break }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in forwardingTask.cancel() }
        return stream
    }

    private func ensureAssetIsCurrent() throws {
        let actual = controller.snapshot().assetID
        guard actual == assetID else {
            throw AudioCommittedPlaybackError.controllerAssetChanged(expected: assetID, actual: actual)
        }
    }

    private func event(for state: PlaybackSnapshot) throws -> AudioCommittedPlaybackEvent {
        guard state.assetID == assetID else {
            throw AudioCommittedPlaybackError.controllerAssetChanged(expected: assetID, actual: state.assetID)
        }
        return .state(source: callbackBasis, snapshot: state)
    }
}

public typealias AudioPlaybackCurrentnessValidator = @MainActor (DocumentCallbackBasis) throws -> Void

@MainActor
public enum AudioCommittedPlayback {
    /// Revalidates, prepares and starts a committed render on the controller's main-actor boundary.
    ///
    /// The caller supplies the owner-scoped controller and must invoke this only for an explicit
    /// audition intent. No await occurs between currentness validation, preparation, and start.
    public static func prepareAndStart(
        _ candidate: AudioCommittedPlaybackCandidate,
        validateCurrentness: AudioPlaybackCurrentnessValidator,
        controller: AudioPlaybackController,
        loop: PlaybackLoopPolicy = .once
    ) throws -> AudioCommittedPlaybackReceipt {
        try validateCurrentness(candidate.callbackBasis)
        let prepared = try controller.prepare(candidate.asset)
        guard prepared.status == .prepared else {
            throw AudioCommittedPlaybackError.didNotEnterPreparedState
        }

        do {
            try validateCurrentness(candidate.callbackBasis)
        } catch {
            _ = controller.stop()
            throw error
        }

        let started = try controller.play(loop: loop)
        return AudioCommittedPlaybackReceipt(
            preparedState: prepared,
            stateAfterStartCommand: started,
            session: AudioCommittedPlaybackSession(
                callbackBasis: candidate.callbackBasis,
                assetID: candidate.asset.id,
                controller: controller
            )
        )
    }
}
