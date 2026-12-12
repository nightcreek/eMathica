import AudioCreation
import DocumentRuntime
import Testing
@testable import AudioFeature

struct AudioLibraryAuthoringSessionTests {
    @Test func completeLibraryEditCommitsMultipleDomainsAsOneRevisionAndSupportsUndoRedo() async throws {
        let (initial, timbre, song) = try Self.fixture()
        let session = AudioLibraryAuthoringSession(content: initial)
        let edit = try await session.beginEdit()
        let editedLibrary = try initial
            .replacingTimbre(id: timbre.id, with: timbre.renaming(to: "Edited sine"))
            .replacingSong(id: song.id, with: song.changingTempo(to: 96))

        let publication = try await session.preview(editedLibrary, session: edit)
        guard case .accepted(let acceptedBasis) = publication else {
            Issue.record("Expected the complete Audio library candidate to be accepted.")
            return
        }
        let preview = try await session.capturePreview(session: edit, candidate: acceptedBasis)
        #expect(preview.content == editedLibrary)
        try await session.validatePreviewCapture(preview)

        let committed = try await session.commit(session: edit, candidate: acceptedBasis)
        #expect(committed.revision.rawValue == 1)
        #expect(committed.content == editedLibrary)

        let undone = try await session.undo()
        #expect(undone.content == initial)
        let redone = try await session.redo()
        #expect(redone.content == editedLibrary)
    }

    @Test func cancelDiscardsWholeLibraryPreviewAndSaveCaptureStaysCommittedOnly() async throws {
        let (initial, timbre, _) = try Self.fixture()
        let session = AudioLibraryAuthoringSession(content: initial)
        let edit = try await session.beginEdit()
        let candidate = try initial.replacingTimbre(
            id: timbre.id,
            with: timbre.renaming(to: "Uncommitted name")
        )
        let publication = try await session.preview(candidate, session: edit)
        guard case .accepted(let acceptedBasis) = publication else {
            Issue.record("Expected the candidate preview to be accepted before cancellation.")
            return
        }

        let previewCapture = try await session.capturePreview(session: edit, candidate: acceptedBasis)
        let destination = SaveDestinationIdentity(token: "audio-test-target")
        let saveCapture = try await session.captureCommittedForSave(to: destination)
        #expect(saveCapture.snapshot.content == initial)
        let cancelled = try await session.cancel(session: edit)
        #expect(cancelled.content == initial)
        do {
            try await session.validatePreviewCapture(previewCapture)
            Issue.record("Expected cancellation to revoke the preview capture.")
        } catch DocumentAuthoringRuntimeError.previewCaptureRevoked {
            // Cancellation revokes previously captured preview data.
        }
    }

    private static func fixture() throws -> (AudioLibrarySnapshot, AudioTimbre, AudioSong) {
        let timbre = try AudioTimbre(
            name: "Sine",
            series: FourierSeries(dc: 0, harmonics: [])
        )
        let track = try AudioTrack(name: "Lead", timbreID: timbre.id, notes: [])
        let song = try AudioSong(title: "Theme", beatsPerMinute: 120, tracks: [track])
        return (try AudioLibrarySnapshot(timbres: [timbre], songs: [song]), timbre, song)
    }
}
