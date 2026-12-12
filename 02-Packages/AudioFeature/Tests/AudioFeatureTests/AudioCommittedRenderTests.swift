import AudioCreation
import DocumentRuntime
import Testing
@testable import AudioFeature

@Suite("Committed Audio render capture")
struct AudioCommittedRenderTests {
    @Test func renderIsBoundToAndRevalidatesCommittedAudioLibraryRevision() async throws {
        let timbre = try #require(AudioTimbrePresets.builtIn.first)
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960)
        let track = try AudioTrack(name: "Lead", timbreID: timbre.id, notes: [note])
        let song = try AudioSong(title: "Committed", beatsPerMinute: 120, tracks: [track])
        let library = try AudioLibrarySnapshot(timbres: [timbre], songs: [song])
        var history = DocumentHistory(content: library)
        let capture = try AudioCommittedSongCapture(history: history, songID: song.id)
        let service = AudioRenderService(cache: AudioRenderCache(
            capacity: try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 48_000)
        ))

        let result = try await service.renderCommittedSong(
            capture,
            sampleRate: 48_000,
            maximumFrameCount: 48_000,
            maximumScheduledNotes: 1,
            maximumSynthesisOperations: 48_000
        )
        #expect(result.capture.snapshot.documentID == history.current.documentID)
        #expect(result.capture.snapshot.revision == history.current.revision)
        #expect(result.pcm.frameCount == 24_000)
        try result.validateCurrentness(in: history)

        let edited = try timbre.renaming(to: "Changed after render")
        let nextLibrary = try library.replacingTimbre(id: timbre.id, with: edited)
        let next = try history.commit(nextLibrary, basedOn: history.current.revision)
        #expect(throws: DocumentHistoryError.staleRevision(
            expected: capture.callbackBasis.revision,
            actual: next.revision
        )) {
            try result.validateCurrentness(in: history)
        }
    }

    @Test func captureRejectsUnknownSongIdentity() throws {
        let timbre = try #require(AudioTimbrePresets.builtIn.first)
        let history = DocumentHistory(content: try AudioLibrarySnapshot(timbres: [timbre], songs: []))
        let unknownSong = AudioSongID()
        #expect(throws: AudioCommittedSongCaptureError.songNotFound(unknownSong)) {
            try AudioCommittedSongCapture(history: history, songID: unknownSong)
        }
    }

    @Test func committedTrackCapturePreservesSongTimingAndRejectsStaleRender() async throws {
        let timbre = try #require(AudioTimbrePresets.builtIn.first)
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 480), durationTicks: 480)
        let track = try AudioTrack(name: "Lead", timbreID: timbre.id, notes: [note])
        let song = try AudioSong(title: "Track audition", beatsPerMinute: 120, tracks: [track])
        let library = try AudioLibrarySnapshot(timbres: [timbre], songs: [song])
        var history = DocumentHistory(content: library)
        let capture = try AudioCommittedTrackCapture(history: history, songID: song.id, trackID: track.id)
        let service = AudioRenderService(cache: AudioRenderCache(
            capacity: try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 48_000)
        ))
        let result = try await service.renderCommittedTrack(
            capture, sampleRate: 8_000, maximumFrameCount: 16_000,
            maximumSynthesisOperations: 48_000
        )

        #expect(result.pcm.frameCount > 2_000)
        #expect(result.pcm.samples.prefix(2_000).allSatisfy { $0 == 0 })
        #expect(result.pcm.samples.dropFirst(2_000).contains { $0 != 0 })
        try result.validateCurrentness(in: history)

        let edited = try timbre.renaming(to: "Changed after capture")
        let updated = try library.replacingTimbre(id: timbre.id, with: edited)
        let next = try history.commit(updated, basedOn: history.current.revision)
        #expect(throws: DocumentHistoryError.staleRevision(
            expected: capture.callbackBasis.revision,
            actual: next.revision
        )) {
            try result.validateCurrentness(in: history)
        }
    }
}
