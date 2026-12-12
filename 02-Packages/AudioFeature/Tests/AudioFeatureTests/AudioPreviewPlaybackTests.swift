import AudioCreation
import AudioPlayback
import DocumentRuntime
import Foundation
import Testing
@testable import AudioFeature

@Suite("Serialized preview playback lifecycle")
@MainActor
struct AudioPreviewPlaybackTests {
    @Test func hostOwnedPlaybackControllerIsSharedWithPreviewLifecycle() async throws {
        let engine = PreviewPlaybackEngineProbe()
        let controller = AudioPlaybackController(engine: engine)
        let asset = try PlaybackAsset(data: Data("RIFFtestWAVE".utf8))
        _ = try controller.prepare(asset)
        let cache = AudioRenderCache(
            capacity: try AudioRenderCacheCapacity(maximumEntryCount: 1, maximumCachedFrameCount: 8_000)
        )
        let coordinator = AudioPreviewPlaybackCoordinator(
            library: try AudioLibrarySnapshot(timbres: [], songs: []),
            renderService: AudioRenderService(cache: cache),
            playbackController: controller
        )

        #expect(coordinator.playbackSnapshot().assetID == asset.id)
        #expect(coordinator.playbackSnapshot().status == .prepared)
        await coordinator.close()
        #expect(controller.snapshot().status == .stopped)
    }

    @Test func acceptedTrackPreviewRendersAndPlaysWithCandidateRevocation() async throws {
        let timbre = try AudioTimbre(
            name: "Preview sine",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 0.5, sine: 0.25)]),
            envelope: ADSREnvelope(attackSeconds: 0, decaySeconds: 0, sustainLevel: 1, releaseSeconds: 0)
        )
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 480), durationTicks: 480)
        let track = try AudioTrack(name: "Draft lead", timbreID: timbre.id, notes: [note])
        let song = try AudioSong(title: "Draft song", beatsPerMinute: 120, tracks: [track])
        let library = try AudioLibrarySnapshot(timbres: [timbre], songs: [song])
        let engine = PreviewPlaybackEngineProbe()
        let cache = AudioRenderCache(capacity: try AudioRenderCacheCapacity(
            maximumEntryCount: 2, maximumCachedFrameCount: 8_000
        ))
        let coordinator = AudioPreviewPlaybackCoordinator(
            library: library,
            renderService: AudioRenderService(cache: cache),
            engine: engine
        )
        let edit = try await coordinator.beginEdit()
        guard case .accepted = try await coordinator.preview(library, session: edit, validate: { _, _ in }) else {
            Issue.record("Expected the library preview to be accepted.")
            return
        }

        let job = try await coordinator.startPreviewTrackRender(
            songID: song.id,
            trackID: track.id,
            sampleRate: 8_000,
            maximumFrameCount: 8_000,
            maximumSynthesisOperations: 8_000,
            progressIntervalFrames: 64
        )
        let render = try await job.value()
        try await coordinator.validateCurrentness(of: render)
        #expect(render.capture.track.id == track.id)
        #expect(render.pcm.frameCount == 4_000)
        #expect(render.pcm.samples.prefix(2_000).allSatisfy { $0 == 0 })
        #expect(await cache.statistics().entryCount == 1)

        let candidate = try await AudioPreviewPlaybackCandidate.encode(render)
        guard case .track(let playbackCapture) = candidate.capture else {
            Issue.record("Expected the playback candidate to retain its track source capture.")
            return
        }
        #expect(playbackCapture.track.id == track.id)
        let receipt = try await coordinator.prepareAndStart(candidate)
        #expect(receipt.stateAfterStartCommand.status == .playing)
        #expect(engine.playCount == 1)

        let replacementSong = try song.renaming(to: "Revised draft song")
        let replacementLibrary = try library.replacingSong(id: song.id, with: replacementSong)
        guard case .accepted = try await coordinator.preview(
            replacementLibrary, session: edit, validate: { _, _ in }
        ) else {
            Issue.record("Expected a replacement library candidate to be accepted.")
            return
        }
        #expect(coordinator.playbackSnapshot().status == .stopped)
        await coordinator.close()
    }

    @Test func replacementStopsPreviewBeforeAsyncValidationAndRevokesOldControls() async throws {
        let timbre = try AudioTimbre(
            name: "Sine",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        )
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960)
        let track = try AudioTrack(name: "Lead", timbreID: timbre.id, notes: [note])
        let song = try AudioSong(title: "Committed", beatsPerMinute: 120, tracks: [track])
        let library = try AudioLibrarySnapshot(timbres: [timbre], songs: [song])
        let cache = AudioRenderCache(
            capacity: try AudioRenderCacheCapacity(maximumEntryCount: 4, maximumCachedFrameCount: 32_000)
        )
        let engine = PreviewPlaybackEngineProbe()
        let coordinator = AudioPreviewPlaybackCoordinator(
            library: library,
            renderService: AudioRenderService(cache: cache),
            engine: engine
        )
        let author = try await coordinator.beginEdit()
        let firstSong = try song.renaming(to: "Preview one")
        let firstLibrary = try library.replacingSong(id: song.id, with: firstSong)
        let firstPublication = try await coordinator.preview(firstLibrary, session: author) { _, _ in }
        guard case .accepted = firstPublication else {
            Issue.record("Expected the first candidate to be accepted.")
            return
        }
        let rendered = try await coordinator.renderPreviewSong(
            songID: song.id,
            sampleRate: 8_000,
            maximumFrameCount: 8_000,
            maximumScheduledNotes: 2,
            maximumSynthesisOperations: 8_000
        )
        let playbackCandidate = try await AudioPreviewPlaybackCandidate.encode(rendered)
        let receipt = try await coordinator.prepareAndStart(playbackCandidate)
        #expect(receipt.preparedState.status == .prepared)
        #expect(receipt.stateAfterStartCommand.status == .playing)
        #expect(engine.playCount == 1)
        var playbackEvents = coordinator.observe(receipt.session).makeAsyncIterator()
        guard case .state(_, let initialPlayback)? = await playbackEvents.next() else {
            Issue.record("Expected a source-bound playing state event.")
            return
        }
        #expect(initialPlayback.status == .playing)

        let gate = PreviewValidationGate()
        let replacementSong = try firstSong.renaming(to: "Preview two")
        let replacementLibrary = try firstLibrary.replacingSong(id: song.id, with: replacementSong)
        let replacement = Task { @MainActor in
            try await coordinator.preview(replacementLibrary, session: author) { _, _ in
                await gate.block()
            }
        }
        await gate.waitUntilEntered()
        #expect(coordinator.playbackSnapshot().status == .stopped)
        guard case .revoked(_, _, .previewPermitRevoked)? = await playbackEvents.next() else {
            Issue.record("Expected the observer to be notified when the preview permit is revoked.")
            return
        }
        do {
            _ = try coordinator.play(receipt.session)
            Issue.record("The replaced preview's playback handle should already be revoked.")
        } catch AudioPreviewPlaybackError.stalePlaybackSession {
            // Replacement stops the transport before awaiting candidate validation.
        }
        do {
            _ = try await coordinator.prepareAndStart(playbackCandidate)
            Issue.record("A previous preview cannot restart while replacement validation is pending.")
        } catch AudioPreviewPlaybackError.previewValidationPending {
            // A fresh accepted candidate is required before playback can resume.
        }

        await gate.release()
        guard case .accepted = try await replacement.value else {
            Issue.record("Expected the replacement candidate to be accepted.")
            return
        }
        #expect(coordinator.playbackSnapshot().status == .stopped)
        _ = try await coordinator.cancel(session: author)
        #expect(coordinator.playbackSnapshot().status == .stopped)

        let nextAuthor = try await coordinator.beginEdit()
        let commitCandidate = try await coordinator.preview(firstLibrary, session: nextAuthor) { _, _ in }
        guard case .accepted = commitCandidate else {
            Issue.record("Expected a fresh candidate for explicit commit.")
            return
        }
        let committed = try await coordinator.commit(session: nextAuthor)
        #expect(committed.content == firstLibrary)
        let undone = try await coordinator.undo()
        #expect(undone.content == library)
        let redone = try await coordinator.redo()
        #expect(redone.content == firstLibrary)
        #expect(engine.playCount == 1)
    }
}

@MainActor
private final class PreviewPlaybackEngineProbe: AudioPlaybackEngine {
    private(set) var isPlaying = false
    private(set) var currentTime = 0.0
    private(set) var duration = 1.0
    private(set) var playCount = 0

    func prepare(data: Data) throws {
        guard data.prefix(4) == Data("RIFF".utf8) else { throw AudioPlaybackError.invalidAudioAsset }
        currentTime = 0
        isPlaying = false
    }

    func play(repeatCount: Int) -> Bool {
        playCount += 1
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }
    func stop() { isPlaying = false; currentTime = 0 }
    func seek(to time: TimeInterval) { currentTime = time }
}

private actor PreviewValidationGate {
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
