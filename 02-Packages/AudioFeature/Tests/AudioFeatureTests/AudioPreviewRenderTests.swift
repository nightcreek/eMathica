import AudioCreation
import AudioPlayback
import DocumentRuntime
import Foundation
import Testing
@testable import AudioFeature

@Suite("Audio preview capture and render")
struct AudioPreviewRenderTests {
    @Test func previewRenderUsesFixedCandidateAndRejectsItAfterReplacement() async throws {
        let timbre = try #require(AudioTimbrePresets.builtIn.first)
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960)
        let track = try AudioTrack(name: "Lead", timbreID: timbre.id, notes: [note])
        let song = try AudioSong(title: "Committed", beatsPerMinute: 120, tracks: [track])
        let library = try AudioLibrarySnapshot(timbres: [timbre], songs: [song])
        let runtime = DocumentAuthoringRuntime(content: library)
        let session = try await runtime.beginEdit()

        let previewSong = try song.renaming(to: "Preview one")
        let previewLibrary = try library.replacingSong(id: song.id, with: previewSong)
        let publication = try await runtime.preview(previewLibrary, session: session) { _, candidate in
            #expect(candidate.song(id: song.id)?.title == "Preview one")
        }
        guard case .accepted(let acceptedBasis) = publication else {
            Issue.record("Expected the preview candidate to be accepted, got \(publication).")
            return
        }
        let documentCapture = try await runtime.capturePreview(session: session, candidate: acceptedBasis)
        let capture = try AudioPreviewSongCapture(preview: documentCapture, songID: song.id)
        let cache = AudioRenderCache(
            capacity: try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 48_000)
        )
        let rendered = try await AudioRenderService(cache: cache).renderPreviewSong(
            capture,
            sampleRate: 48_000,
            maximumFrameCount: 48_000,
            maximumScheduledNotes: 1,
            maximumSynthesisOperations: 48_000
        )
        #expect(rendered.capture.song.title == "Preview one")
        #expect(rendered.pcm.frameCount > 0)
        try await rendered.validateCurrentness(using: runtime)

        let replacementSong = try previewSong.renaming(to: "Preview two")
        let replacementLibrary = try previewLibrary.replacingSong(id: song.id, with: replacementSong)
        let replacement = try await runtime.preview(replacementLibrary, session: session) { _, _ in }
        guard case .accepted = replacement else {
            Issue.record("Expected the replacement preview candidate to be accepted, got \(replacement).")
            return
        }
        do {
            try await rendered.validateCurrentness(using: runtime)
            Issue.record("Expected the superseded preview render to lose its consumption permit.")
        } catch DocumentAuthoringRuntimeError.previewCaptureRevoked {
            // The old immutable PCM remains readable but is no longer eligible for preview consumption.
        }
        #expect(rendered.capture.song.title == "Preview one")
    }

    @Test func previewCaptureRejectsMissingSongAndCancelRevokesCapture() async throws {
        let timbre = try #require(AudioTimbrePresets.builtIn.first)
        let library = try AudioLibrarySnapshot(timbres: [timbre], songs: [])
        let runtime = DocumentAuthoringRuntime(content: library)
        let session = try await runtime.beginEdit()
        let song = try AudioSong(title: "Preview", beatsPerMinute: 120, tracks: [])
        let candidateLibrary = try library.addingSong(song)
        let publication = try await runtime.preview(candidateLibrary, session: session) { _, _ in }
        guard case .accepted(let basis) = publication else {
            Issue.record("Expected a preview candidate to be accepted, got \(publication).")
            return
        }
        let documentCapture = try await runtime.capturePreview(session: session, candidate: basis)

        let missingSongID = AudioSongID()
        #expect(throws: AudioPreviewSongCaptureError.songNotFound(missingSongID)) {
            try AudioPreviewSongCapture(preview: documentCapture, songID: missingSongID)
        }
        let capture = try AudioPreviewSongCapture(preview: documentCapture, songID: song.id)
        try await runtime.cancel(session: session)
        do {
            try await capture.validateCurrentness(using: runtime)
            Issue.record("Expected cancellation to revoke the preview capture.")
        } catch DocumentAuthoringRuntimeError.previewCaptureRevoked {
            // Expected after edit cancellation.
        }
    }
}

@Suite("Cancellable preview song rendering")
@MainActor
struct AudioPreviewSongRenderJobTests {
    @Test func streamsCompletionAndReusesOnlyCompletedPreviewPCM() async throws {
        let timbre = try #require(AudioTimbrePresets.builtIn.first)
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960)
        let track = try AudioTrack(name: "Lead", timbreID: timbre.id, notes: [note])
        let song = try AudioSong(title: "Committed", beatsPerMinute: 120, tracks: [track])
        let library = try AudioLibrarySnapshot(timbres: [timbre], songs: [song])
        let cache = AudioRenderCache(
            capacity: try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 32_000)
        )
        let service = AudioRenderService(cache: cache)
        let coordinator = AudioPreviewPlaybackCoordinator(library: library, renderService: service)
        let session = try await coordinator.beginEdit()
        let previewSong = try song.renaming(to: "Draft")
        let previewLibrary = try library.replacingSong(id: song.id, with: previewSong)
        guard case .accepted = try await coordinator.preview(
            previewLibrary, session: session, validate: { _, _ in }
        ) else {
            Issue.record("Expected a preview candidate to be accepted.")
            return
        }

        let job = try await coordinator.startPreviewSongRender(
            songID: song.id,
            sampleRate: 8_000,
            maximumFrameCount: 16_000,
            maximumScheduledNotes: 1,
            maximumSynthesisOperations: 16_000,
            progressIntervalFrames: 64
        )
        var progress = job.updates.makeAsyncIterator()
        let rendered = try await job.value()
        try await coordinator.validateCurrentness(of: rendered)
        #expect(rendered.capture.song.title == "Draft")
        #expect(rendered.pcm.frameCount > 0)
        let completed = await progress.next()
        #expect(completed?.state == .completed)
        #expect(completed?.completedFrameCount == rendered.pcm.frameCount)
        #expect(await cache.statistics().entryCount == 1)

        let cachedJob = try await coordinator.startPreviewSongRender(
            songID: song.id,
            sampleRate: 8_000,
            maximumFrameCount: 16_000,
            maximumScheduledNotes: 1,
            maximumSynthesisOperations: 16_000
        )
        var cachedProgress = cachedJob.updates.makeAsyncIterator()
        let cachedResult = try await cachedJob.value()
        #expect(cachedResult.pcm.samples == rendered.pcm.samples)
        #expect((await cachedProgress.next())?.state == .completed)
        #expect(await cache.statistics().entryCount == 1)

        let replacementSong = try previewSong.renaming(to: "Next draft")
        let replacementLibrary = try library.replacingSong(id: song.id, with: replacementSong)
        guard case .accepted = try await coordinator.preview(
            replacementLibrary, session: session, validate: { _, _ in }
        ) else {
            Issue.record("Expected a replacement preview candidate to be accepted.")
            return
        }
        do {
            try await coordinator.validateCurrentness(of: rendered)
            Issue.record("A result from a replaced candidate must fail the coordinator's currentness check.")
        } catch AudioPreviewPlaybackError.operationSuperseded {
            // The coordinator exposes no stale preview result as current after replacement.
        }
    }

    @Test func cancellationStopsPreviewRenderAndDoesNotCacheAPartialBuffer() async throws {
        let timbre = try #require(AudioTimbrePresets.builtIn.first)
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 120_000)
        let track = try AudioTrack(name: "Long", timbreID: timbre.id, notes: [note])
        let song = try AudioSong(title: "Long render", beatsPerMinute: 60, tracks: [track])
        let library = try AudioLibrarySnapshot(timbres: [timbre], songs: [song])
        let cache = AudioRenderCache(
            capacity: try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 2_000_000)
        )
        let coordinator = AudioPreviewPlaybackCoordinator(
            library: library,
            renderService: AudioRenderService(cache: cache)
        )
        let session = try await coordinator.beginEdit()
        guard case .accepted = try await coordinator.preview(
            library, session: session, validate: { _, _ in }
        ) else {
            Issue.record("Expected a preview candidate to be accepted.")
            return
        }
        let job = try await coordinator.startPreviewSongRender(
            songID: song.id,
            sampleRate: 8_000,
            maximumFrameCount: 1_100_000,
            maximumScheduledNotes: 1,
            maximumSynthesisOperations: 1_100_000,
            progressIntervalFrames: 64
        )
        job.cancel()
        do {
            _ = try await job.value()
            Issue.record("A cancelled preview job must not return a complete result.")
        } catch AudioRenderTaskError.cancelled {
            // Explicit cancellation reaches the bounded AudioCreation renderer.
        }
        #expect(await cache.statistics().entryCount == 0)
    }

    @Test func replacingCandidateCancelsTheCoordinatorsActiveRenderJob() async throws {
        let timbre = try #require(AudioTimbrePresets.builtIn.first)
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960_000)
        let track = try AudioTrack(name: "Long", timbreID: timbre.id, notes: [note])
        let song = try AudioSong(title: "Long render", beatsPerMinute: 60, tracks: [track])
        let library = try AudioLibrarySnapshot(timbres: [timbre], songs: [song])
        let cache = AudioRenderCache(
            capacity: try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 8_100_000)
        )
        let coordinator = AudioPreviewPlaybackCoordinator(
            library: library,
            renderService: AudioRenderService(cache: cache)
        )
        let session = try await coordinator.beginEdit()
        guard case .accepted = try await coordinator.preview(
            library, session: session, validate: { _, _ in }
        ) else {
            Issue.record("Expected a preview candidate to be accepted.")
            return
        }
        let job = try await coordinator.startPreviewSongRender(
            songID: song.id,
            sampleRate: 8_000,
            maximumFrameCount: 8_100_000,
            maximumScheduledNotes: 1,
            maximumSynthesisOperations: 8_100_000,
            progressIntervalFrames: 64
        )

        let validationGate = PreviewRenderValidationGate()
        let replacementSong = try song.renaming(to: "Replacement")
        let replacementLibrary = try library.replacingSong(id: song.id, with: replacementSong)
        let replacement = Task { @MainActor in
            try await coordinator.preview(replacementLibrary, session: session) { _, _ in
                await validationGate.block()
            }
        }
        await validationGate.waitUntilEntered()
        do {
            _ = try await job.value()
            Issue.record("Replacing an accepted candidate must cancel its in-flight render.")
        } catch AudioRenderTaskError.cancelled {
            // The coordinator cancels its active job before candidate validation suspends.
        }
        #expect(await cache.statistics().entryCount == 0)
        await validationGate.release()
        guard case .accepted = try await replacement.value else {
            Issue.record("Expected the replacement candidate to be accepted.")
            return
        }

        let trackJob = try await coordinator.startPreviewTrackRender(
            songID: song.id,
            trackID: track.id,
            sampleRate: 8_000,
            maximumFrameCount: 8_100_000,
            maximumSynthesisOperations: 8_100_000,
            progressIntervalFrames: 64
        )
        let trackValidationGate = PreviewRenderValidationGate()
        let latestSong = try replacementSong.renaming(to: "Latest replacement")
        let latestLibrary = try replacementLibrary.replacingSong(id: song.id, with: latestSong)
        let latestReplacement = Task { @MainActor in
            try await coordinator.preview(latestLibrary, session: session) { _, _ in
                await trackValidationGate.block()
            }
        }
        await trackValidationGate.waitUntilEntered()
        do {
            _ = try await trackJob.value()
            Issue.record("Replacing an accepted candidate must cancel its in-flight track render.")
        } catch AudioRenderTaskError.cancelled {
            // The coordinator cancels the track render before replacement validation suspends.
        }
        #expect(await cache.statistics().entryCount == 0)
        await trackValidationGate.release()
        guard case .accepted = try await latestReplacement.value else {
            Issue.record("Expected the latest library candidate to be accepted.")
            return
        }
    }
}

private actor PreviewRenderValidationGate {
    private var entered = false
    private var entryWaiter: CheckedContinuation<Void, Never>?
    private var releaseWaiter: CheckedContinuation<Void, Never>?

    func block() async {
        entered = true
        entryWaiter?.resume()
        entryWaiter = nil
        await withCheckedContinuation { releaseWaiter = $0 }
    }

    func waitUntilEntered() async {
        if entered { return }
        await withCheckedContinuation { entryWaiter = $0 }
    }

    func release() {
        releaseWaiter?.resume()
        releaseWaiter = nil
    }
}
