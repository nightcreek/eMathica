import AVFoundation
import Foundation

public struct PlaybackAssetID: Hashable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

/// Immutable encoded audio supplied by the host. Playback owns decoding and
/// device output, not synthesis or durable file publication.
public struct PlaybackAsset: Sendable {
    public let id: PlaybackAssetID
    public let data: Data

    public init(id: PlaybackAssetID = PlaybackAssetID(), data: Data) throws {
        guard data.count >= 12, data.prefix(4) == Data("RIFF".utf8),
              data[8..<12] == Data("WAVE".utf8) else {
            throw AudioPlaybackError.invalidAudioAsset
        }
        self.id = id
        self.data = data
    }
}

public enum PlaybackLoopPolicy: Hashable, Sendable {
    case once
    case repeatCount(Int)
    case forever
}

public enum PlaybackStatus: Hashable, Sendable {
    case idle
    case prepared
    case playing
    case paused
    case stopped
    case completed
}

public struct PlaybackSnapshot: Hashable, Sendable {
    public let assetID: PlaybackAssetID?
    public let status: PlaybackStatus
    public let currentTime: TimeInterval
    public let duration: TimeInterval
    public let loopPolicy: PlaybackLoopPolicy
}

public enum AudioPlaybackError: Error, Equatable, Sendable {
    case invalidAudioAsset
    case noPreparedAsset
    case transportBusy
    case invalidLoopCount(Int)
    case invalidSeekTime
    case engineRejectedStart
    case enginePreparationFailed(String)
}

/// Platform adapter contract. All operations are isolated to the main actor;
/// implementations must not expose SDK audio objects to callers.
/// A failed `prepare` must leave the currently prepared transport unchanged.
@MainActor
public protocol AudioPlaybackEngine: AnyObject {
    var isPlaying: Bool { get }
    var currentTime: TimeInterval { get }
    var duration: TimeInterval { get }
    func prepare(data: Data) throws
    func play(repeatCount: Int) -> Bool
    func pause()
    func stop()
    func seek(to time: TimeInterval)
}

@MainActor
public final class AudioPlaybackController {
    private let engine: any AudioPlaybackEngine
    private var assetID: PlaybackAssetID?
    private var status: PlaybackStatus = .idle
    private var loopPolicy: PlaybackLoopPolicy = .once
    private var progressTask: Task<Void, Never>?
    private var observers: [UUID: AsyncStream<PlaybackSnapshot>.Continuation] = [:]

    public init() {
        engine = AVAudioPlayerEngine()
    }

    public init(engine: any AudioPlaybackEngine) {
        self.engine = engine
    }

    public func prepare(_ asset: PlaybackAsset) throws -> PlaybackSnapshot {
        if assetID != nil, status != .stopped, assetID != asset.id {
            throw AudioPlaybackError.transportBusy
        }
        if assetID == asset.id, status != .stopped {
            return snapshot()
        }
        do {
            try engine.prepare(data: asset.data)
        } catch let error as AudioPlaybackError {
            throw error
        } catch {
            // The engine contract preserves its previous transport on failure.
            throw AudioPlaybackError.enginePreparationFailed(String(describing: error))
        }
        stopProgressUpdates()
        assetID = asset.id
        loopPolicy = .once
        status = .prepared
        let state = snapshot()
        publish(state)
        return state
    }

    @discardableResult
    public func play(loop: PlaybackLoopPolicy = .once) throws -> PlaybackSnapshot {
        guard assetID != nil else { throw AudioPlaybackError.noPreparedAsset }
        let repeats: Int
        switch loop {
        case .once:
            repeats = 0
        case .repeatCount(let count):
            guard count > 0 else { throw AudioPlaybackError.invalidLoopCount(count) }
            repeats = count
        case .forever:
            repeats = -1
        }
        let completedPosition = status == .completed ? engine.currentTime : nil
        if completedPosition != nil { engine.seek(to: 0) }
        guard engine.play(repeatCount: repeats) else {
            if let completedPosition { engine.seek(to: completedPosition) }
            throw AudioPlaybackError.engineRejectedStart
        }
        loopPolicy = loop
        status = .playing
        startProgressUpdates()
        let state = snapshot()
        publish(state)
        return state
    }

    @discardableResult
    public func pause() throws -> PlaybackSnapshot {
        guard assetID != nil else { throw AudioPlaybackError.noPreparedAsset }
        guard status == .playing else { return snapshot() }
        engine.pause()
        status = .paused
        stopProgressUpdates()
        let state = snapshot()
        publish(state)
        return state
    }

    @discardableResult
    public func stop() -> PlaybackSnapshot {
        engine.stop()
        stopProgressUpdates()
        status = assetID == nil ? .idle : .stopped
        let state = snapshot()
        publish(state)
        return state
    }

    @discardableResult
    public func seek(to time: TimeInterval) throws -> PlaybackSnapshot {
        guard assetID != nil else { throw AudioPlaybackError.noPreparedAsset }
        guard time.isFinite, time >= 0, time <= engine.duration else {
            throw AudioPlaybackError.invalidSeekTime
        }
        engine.seek(to: time)
        let state = snapshot()
        publish(state)
        return state
    }

    public func snapshot() -> PlaybackSnapshot {
        let duration = engine.duration.isFinite ? max(0, engine.duration) : 0
        let position = engine.currentTime.isFinite ? min(duration, max(0, engine.currentTime)) : 0
        return PlaybackSnapshot(
            assetID: assetID, status: status, currentTime: position,
            duration: duration, loopPolicy: loopPolicy
        )
    }

    /// Progress updates are coalesced; state transitions remain the final value
    /// in the bounded stream. The initial snapshot is yielded synchronously.
    public func observe() -> AsyncStream<PlaybackSnapshot> {
        let observerID = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: PlaybackSnapshot.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        observers[observerID] = continuation
        continuation.yield(snapshot())
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.observers.removeValue(forKey: observerID)
            }
        }
        return stream
    }

    private func startProgressUpdates() {
        stopProgressUpdates()
        progressTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 100_000_000)
                } catch is CancellationError {
                    break
                } catch {
                    break
                }
                guard let self, !Task.isCancelled else { break }
                if self.status == .playing, !self.engine.isPlaying {
                    self.status = .completed
                    self.stopProgressUpdates()
                }
                self.publish()
            }
        }
    }

    private func stopProgressUpdates() {
        progressTask?.cancel()
        progressTask = nil
    }

    private func publish(_ state: PlaybackSnapshot? = nil) {
        let update = state ?? snapshot()
        for continuation in observers.values {
            continuation.yield(update)
        }
    }
}

@MainActor
private final class AVAudioPlayerEngine: AudioPlaybackEngine {
    private var player: AVAudioPlayer?

    var isPlaying: Bool { player?.isPlaying ?? false }
    var currentTime: TimeInterval { player?.currentTime ?? 0 }
    var duration: TimeInterval { player?.duration ?? 0 }

    func prepare(data: Data) throws {
        let next = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
        guard next.prepareToPlay() else { throw AudioPlaybackError.invalidAudioAsset }
        player = next
    }

    func play(repeatCount: Int) -> Bool {
        guard let player else { return false }
        player.numberOfLoops = repeatCount
        return player.play()
    }

    func pause() { player?.pause() }
    func stop() { player?.stop() }
    func seek(to time: TimeInterval) { player?.currentTime = time }
}
