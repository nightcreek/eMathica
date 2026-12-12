import Foundation

/// Convenience rendering for one track with the same scheduling and synthesis
/// semantics as a one-track song. Musical tick positions remain relative to the
/// song timeline and are converted using the supplied tempo.
public enum AudioTrackRenderer {
    public static func render(
        track: AudioTrack,
        timbre: AudioTimbre,
        beatsPerMinute: Double,
        timeSignature: TimeSignature = try! TimeSignature(numerator: 4, denominator: 4),
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true
    ) throws -> PCMBuffer {
        guard track.timbreID == timbre.id else {
            throw MusicModelError.missingTimbre(track.timbreID)
        }
        let song = try AudioSong(
            title: track.name,
            beatsPerMinute: beatsPerMinute,
            timeSignature: timeSignature,
            tracks: [track]
        )
        return try AudioSongRenderer.render(
            song: song,
            timbres: [timbre.id: timbre],
            sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumScheduledNotes: track.notes.count,
            maximumSynthesisOperations: maximumSynthesisOperations,
            region: region,
            masterGain: masterGain,
            removeDC: removeDC
        )
    }
}
