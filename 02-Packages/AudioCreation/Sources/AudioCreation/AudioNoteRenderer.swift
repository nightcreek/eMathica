/// Convenience rendering for one authored note using the same scheduling, tuning, ADSR,
/// velocity, Nyquist validation, and work budgets as a one-track song.
public enum AudioNoteRenderer {
    public static func render(
        note: AudioNote,
        timbre: AudioTimbre,
        beatsPerMinute: Double,
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumSynthesisOperations: Int,
        masterGain: Double = 1,
        removeDC: Bool = true
    ) throws -> PCMBuffer {
        let song = try auditionSong(note: note, timbre: timbre, beatsPerMinute: beatsPerMinute)
        return try AudioSongRenderer.render(
            song: song,
            timbres: [timbre.id: timbre],
            sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumScheduledNotes: 1,
            maximumSynthesisOperations: maximumSynthesisOperations,
            masterGain: masterGain,
            removeDC: removeDC
        )
    }

    /// Creates the equivalent one-track song used by the cancellable job overload.
    static func auditionSong(
        note: AudioNote,
        timbre: AudioTimbre,
        beatsPerMinute: Double
    ) throws -> AudioSong {
        let track = try AudioTrack(name: "Note", timbreID: timbre.id, notes: [note])
        return try AudioSong(title: "Note audition", beatsPerMinute: beatsPerMinute, tracks: [track])
    }
}
