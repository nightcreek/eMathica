import AudioCreation
import DocumentModel
import DocumentRuntime
import Foundation

public enum AudioCommittedSongCaptureError: Error, Equatable, Sendable {
    case songNotFound(AudioSongID)
}

/// A song and its complete timbre set captured from one committed AudioLibrarySnapshot revision.
public struct AudioCommittedSongCapture: Sendable {
    public let snapshot: DocumentSnapshot<AudioLibrarySnapshot>
    public let callbackBasis: DocumentCallbackBasis
    public let song: AudioSong
    public let timbres: [AudioTimbreID: AudioTimbre]

    public init(
        history: DocumentHistory<AudioLibrarySnapshot>,
        songID: AudioSongID
    ) throws {
        let snapshot = history.current
        guard let song = snapshot.content.song(id: songID) else {
            throw AudioCommittedSongCaptureError.songNotFound(songID)
        }
        self.snapshot = snapshot
        callbackBasis = history.callbackBasis
        self.song = song
        timbres = Dictionary(uniqueKeysWithValues: snapshot.content.timbres.map { ($0.id, $0) })
    }
}

/// Complete PCM from one committed source capture; the basis can be revalidated after async work.
public struct AudioCommittedSongRenderResult: Sendable {
    public let capture: AudioCommittedSongCapture
    public let pcm: PCMBuffer

    public func validateCurrentness(
        in history: DocumentHistory<AudioLibrarySnapshot>
    ) throws {
        try history.validateCallback(capture.callbackBasis)
    }
}

public enum AudioCommittedTrackCaptureError: Error, Equatable, Sendable {
    case songNotFound(AudioSongID)
    case trackNotFound(songID: AudioSongID, trackID: AudioTrackID)
    case timbreNotFound(AudioTimbreID)
}

/// A track, its bound timbre, and the containing song timing captured from one committed revision.
public struct AudioCommittedTrackCapture: Sendable {
    public let snapshot: DocumentSnapshot<AudioLibrarySnapshot>
    public let callbackBasis: DocumentCallbackBasis
    public let song: AudioSong
    public let track: AudioTrack
    public let timbre: AudioTimbre

    public init(
        history: DocumentHistory<AudioLibrarySnapshot>,
        songID: AudioSongID,
        trackID: AudioTrackID
    ) throws {
        let snapshot = history.current
        guard let song = snapshot.content.song(id: songID) else {
            throw AudioCommittedTrackCaptureError.songNotFound(songID)
        }
        guard let track = song.tracks.first(where: { $0.id == trackID }) else {
            throw AudioCommittedTrackCaptureError.trackNotFound(songID: songID, trackID: trackID)
        }
        guard let timbre = snapshot.content.timbre(id: track.timbreID) else {
            throw AudioCommittedTrackCaptureError.timbreNotFound(track.timbreID)
        }
        self.snapshot = snapshot
        callbackBasis = history.callbackBasis
        self.song = song
        self.track = track
        self.timbre = timbre
    }
}

public struct AudioCommittedTrackRenderResult: Sendable {
    public let capture: AudioCommittedTrackCapture
    public let pcm: PCMBuffer

    public func validateCurrentness(in history: DocumentHistory<AudioLibrarySnapshot>) throws {
        try history.validateCallback(capture.callbackBasis)
    }
}

public extension AudioRenderService {
    /// Renders the song and timbres captured from one committed AudioLibrarySnapshot.
    ///
    /// The returned basis is not a playback permit. Call `validateCurrentness(in:)` after the
    /// asynchronous render and again at the host's serialized acceptance/start boundary.
    func renderCommittedSong(
        _ capture: AudioCommittedSongCapture,
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumScheduledNotes: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) async throws -> AudioCommittedSongRenderResult {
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
        return AudioCommittedSongRenderResult(capture: capture, pcm: pcm)
    }

    /// Renders one track from a fixed committed song/timbre capture, preserving its musical offsets.
    func renderCommittedTrack(
        _ capture: AudioCommittedTrackCapture,
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true,
        progressIntervalFrames: Int = 2_048
    ) async throws -> AudioCommittedTrackRenderResult {
        let pcm = try await renderTrack(
            capture.track,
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
        return AudioCommittedTrackRenderResult(capture: capture, pcm: pcm)
    }
}
