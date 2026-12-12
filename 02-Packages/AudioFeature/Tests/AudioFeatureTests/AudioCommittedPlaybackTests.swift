import AudioCreation
import AudioPlayback
import DocumentModel
import DocumentRuntime
import Foundation
import Testing
@testable import AudioFeature

@Suite("Committed Audio playback handoff")
@MainActor
struct AudioCommittedPlaybackTests {
    @Test func standaloneTimbreCanRenderEncodeAndReachPlaybackController() async throws {
        let (library, _, timbre) = try makeLibrary()
        let service = AudioRenderService(cache: AudioRenderCache(
            capacity: try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 48_000)
        ))
        let pcm = try await service.renderHarmonicSeries(
            timbre.series,
            fundamentalFrequency: 440,
            sampleRate: 8_000,
            frameCount: 4_000,
            maximumFrameCount: 8_000
        )
        let artifact = try WaveFileEncoder.encode(pcm)
        let asset = try PlaybackAsset(data: artifact.data)
        let engine = PlaybackEngineProbe()
        let controller = AudioPlaybackController(engine: engine)
        let prepared = try controller.prepare(asset)
        let started = try controller.play()

        #expect(library.timbre(id: timbre.id) == timbre)
        #expect(prepared.status == .prepared)
        #expect(started.status == .playing)
        #expect(engine.prepareCount == 1)
        #expect(engine.playCount == 1)
        #expect(engine.lastData?.prefix(4) == Data("RIFF".utf8))
    }

    @Test func committedRenderIsEncodedPreparedThenStarted() async throws {
        let (historySnapshot, song, timbre) = try makeLibrary()
        let history = DocumentHistory(content: historySnapshot)
        let capture = try AudioCommittedSongCapture(history: history, songID: song.id)
        let result = try await render(capture)
        let candidate = try AudioCommittedPlaybackCandidate(render: result)
        let engine = PlaybackEngineProbe()
        let controller = AudioPlaybackController(engine: engine)

        let receipt = try AudioCommittedPlayback.prepareAndStart(
            candidate,
            validateCurrentness: { basis in try history.validateCallback(basis) },
            controller: controller
        )

        #expect(receipt.preparedState.status == .prepared)
        #expect(receipt.stateAfterStartCommand.status == .playing)
        #expect(receipt.preparedState.assetID == receipt.stateAfterStartCommand.assetID)
        #expect(engine.prepareCount == 1)
        #expect(engine.playCount == 1)
        #expect(engine.lastData?.prefix(4) == Data("RIFF".utf8))
        #expect(history.current.content.timbre(id: timbre.id) == timbre)

        let paused = try receipt.session.pause()
        #expect(state(from: paused)?.status == .paused)
        let resumed = try receipt.session.play(loop: .forever)
        #expect(state(from: resumed)?.loopPolicy == .forever)
        let sought = try receipt.session.seek(to: 0.25)
        #expect(state(from: sought)?.currentTime == 0.25)
        var updates = receipt.session.observe().makeAsyncIterator()
        let firstEvent = await updates.next()
        #expect(firstEvent == .state(source: capture.callbackBasis, snapshot: controller.snapshot()))
        let stopped = try receipt.session.stop()
        #expect(state(from: stopped)?.status == .stopped)
    }

    @Test func committedTrackRenderUsesTheSamePlaybackHandoff() async throws {
        let (library, song, _) = try makeLibrary()
        let track = try #require(song.tracks.first)
        let history = DocumentHistory(content: library)
        let capture = try AudioCommittedTrackCapture(history: history, songID: song.id, trackID: track.id)
        let service = AudioRenderService(cache: AudioRenderCache(
            capacity: try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 48_000)
        ))
        let render = try await service.renderCommittedTrack(
            capture, sampleRate: 8_000, maximumFrameCount: 8_000,
            maximumSynthesisOperations: 48_000
        )
        let candidate = try AudioCommittedPlaybackCandidate(render: render)
        let engine = PlaybackEngineProbe()
        let controller = AudioPlaybackController(engine: engine)
        let receipt = try AudioCommittedPlayback.prepareAndStart(
            candidate,
            validateCurrentness: { basis in try history.validateCallback(basis) },
            controller: controller
        )

        #expect(receipt.stateAfterStartCommand.status == .playing)
        #expect(engine.prepareCount == 1)
        #expect(engine.playCount == 1)
        #expect(engine.lastData?.prefix(4) == Data("RIFF".utf8))
    }

    @Test func staleCommittedRenderIsRejectedBeforePlaybackPreparation() async throws {
        let (library, song, timbre) = try makeLibrary()
        var history = DocumentHistory(content: library)
        let capture = try AudioCommittedSongCapture(history: history, songID: song.id)
        let result = try await render(capture)
        let candidate = try AudioCommittedPlaybackCandidate(render: result)
        let edited = try timbre.renaming(to: "Updated after capture")
        let nextLibrary = try library.replacingTimbre(id: timbre.id, with: edited)
        _ = try history.commit(nextLibrary, basedOn: history.current.revision)
        let engine = PlaybackEngineProbe()
        let controller = AudioPlaybackController(engine: engine)

        #expect(throws: DocumentHistoryError.staleRevision(
            expected: capture.callbackBasis.revision,
            actual: history.current.revision
        )) {
            try AudioCommittedPlayback.prepareAndStart(
                candidate,
                validateCurrentness: { basis in try history.validateCallback(basis) },
                controller: controller
            )
        }
        #expect(engine.prepareCount == 0)
        #expect(engine.playCount == 0)
        #expect(controller.snapshot().status == .idle)
    }

    @Test func invalidatedAfterPrepareStopsBeforeIssuingStart() async throws {
        let (library, song, _) = try makeLibrary()
        let history = DocumentHistory(content: library)
        let capture = try AudioCommittedSongCapture(history: history, songID: song.id)
        let candidate = try AudioCommittedPlaybackCandidate(render: await render(capture))
        let engine = PlaybackEngineProbe()
        let controller = AudioPlaybackController(engine: engine)
        var validationCount = 0

        #expect(throws: DocumentHistoryError.staleRevision(
            expected: capture.callbackBasis.revision,
            actual: DocumentRevision(rawValue: capture.callbackBasis.revision.rawValue + 1)
        )) {
            try AudioCommittedPlayback.prepareAndStart(
                candidate,
                validateCurrentness: { _ in
                    validationCount += 1
                    if validationCount == 2 {
                        throw DocumentHistoryError.staleRevision(
                            expected: capture.callbackBasis.revision,
                            actual: DocumentRevision(rawValue: capture.callbackBasis.revision.rawValue + 1)
                        )
                    }
                },
                controller: controller
            )
        }

        #expect(validationCount == 2)
        #expect(engine.prepareCount == 1)
        #expect(engine.playCount == 0)
        #expect(engine.stopCount == 1)
        #expect(controller.snapshot().status == .stopped)
    }

    @Test func staleSessionCannotControlAReplacementAsset() async throws {
        let (library, song, _) = try makeLibrary()
        let history = DocumentHistory(content: library)
        let capture = try AudioCommittedSongCapture(history: history, songID: song.id)
        let candidate = try AudioCommittedPlaybackCandidate(render: await render(capture))
        let engine = PlaybackEngineProbe()
        let controller = AudioPlaybackController(engine: engine)
        let receipt = try AudioCommittedPlayback.prepareAndStart(
            candidate,
            validateCurrentness: { basis in try history.validateCallback(basis) },
            controller: controller
        )
        _ = try receipt.session.stop()
        let replacement = try PlaybackAsset(data: Data("RIFFnextWAVE".utf8))
        _ = try controller.prepare(replacement)
        _ = try controller.play()
        let stopCount = engine.stopCount

        #expect(throws: AudioCommittedPlaybackError.controllerAssetChanged(
            expected: candidate.asset.id,
            actual: replacement.id
        )) {
            try receipt.session.stop()
        }
        #expect(engine.stopCount == stopCount)
        #expect(controller.snapshot().assetID == replacement.id)
        #expect(controller.snapshot().status == .playing)
    }

    @Test func cancellingSessionObservationDoesNotStopPlayback() async throws {
        let (library, song, _) = try makeLibrary()
        let history = DocumentHistory(content: library)
        let capture = try AudioCommittedSongCapture(history: history, songID: song.id)
        let candidate = try AudioCommittedPlaybackCandidate(render: await render(capture))
        let engine = PlaybackEngineProbe()
        let controller = AudioPlaybackController(engine: engine)
        let receipt = try AudioCommittedPlayback.prepareAndStart(
            candidate,
            validateCurrentness: { basis in try history.validateCallback(basis) },
            controller: controller
        )

        let observation = receipt.session.observe()
        let consumer = Task { @MainActor in
            for await _ in observation {}
        }
        consumer.cancel()
        await consumer.value

        #expect(controller.snapshot().status == .playing)
        #expect(engine.stopCount == 0)
    }

    private func state(from event: AudioCommittedPlaybackEvent) -> PlaybackSnapshot? {
        guard case .state(_, let snapshot) = event else { return nil }
        return snapshot
    }

    private func makeLibrary() throws -> (AudioLibrarySnapshot, AudioSong, AudioTimbre) {
        let timbre = try #require(AudioTimbrePresets.builtIn.first)
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960)
        let track = try AudioTrack(name: "Lead", timbreID: timbre.id, notes: [note])
        let song = try AudioSong(title: "Audition", beatsPerMinute: 120, tracks: [track])
        return (try AudioLibrarySnapshot(timbres: [timbre], songs: [song]), song, timbre)
    }

    private func render(_ capture: AudioCommittedSongCapture) async throws -> AudioCommittedSongRenderResult {
        let cache = AudioRenderCache(
            capacity: try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 48_000)
        )
        return try await AudioRenderService(cache: cache).renderCommittedSong(
            capture,
            sampleRate: 48_000,
            maximumFrameCount: 48_000,
            maximumScheduledNotes: 1,
            maximumSynthesisOperations: 48_000
        )
    }
}

@MainActor
private final class PlaybackEngineProbe: AudioPlaybackEngine {
    var isPlaying = false
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0.5
    private(set) var prepareCount = 0
    private(set) var playCount = 0
    private(set) var stopCount = 0
    private(set) var lastData: Data?

    func prepare(data: Data) throws {
        prepareCount += 1
        lastData = data
        currentTime = 0
    }

    func play(repeatCount: Int) -> Bool {
        playCount += 1
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }
    func stop() {
        stopCount += 1
        isPlaying = false
        currentTime = 0
    }
    func seek(to time: TimeInterval) { currentTime = time }
}
