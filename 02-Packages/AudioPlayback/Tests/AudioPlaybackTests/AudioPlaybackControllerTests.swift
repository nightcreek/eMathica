import AudioPlayback
import Foundation
import Testing

@Suite("Audio playback control contract")
@MainActor
struct AudioPlaybackControllerTests {
    @Test func preparePlayPauseSeekStopAndLoopAreObservable() async throws {
        let engine = FakePlaybackEngine()
        let controller = AudioPlaybackController(engine: engine)
        let events = controller.observe()
        var iterator = events.makeAsyncIterator()
        #expect(await iterator.next()?.status == .idle)

        let asset = try PlaybackAsset(data: Data("RIFF1234WAVE".utf8))
        let prepared = try controller.prepare(asset)
        #expect(prepared.status == .prepared)
        #expect(prepared.assetID == asset.id)
        #expect(await iterator.next()?.status == .prepared)

        let playing = try controller.play(loop: .forever)
        #expect(playing.status == .playing)
        #expect(playing.loopPolicy == .forever)
        #expect(engine.repeatCount == -1)
        #expect(await iterator.next()?.status == .playing)

        #expect(throws: AudioPlaybackError.transportBusy) {
            try controller.prepare(PlaybackAsset(data: Data("RIFFnextWAVE".utf8)))
        }
        #expect(controller.snapshot().assetID == asset.id)
        #expect(controller.snapshot().status == .playing)

        let paused = try controller.pause()
        #expect(paused.status == .paused)
        #expect(!engine.isPlaying)
        #expect(await iterator.next()?.status == .paused)

        let sought = try controller.seek(to: 2.5)
        #expect(sought.currentTime == 2.5)
        let seekEvent = await iterator.next()
        #expect(seekEvent?.status == .paused)
        #expect(seekEvent?.currentTime == 2.5)

        let stopped = controller.stop()
        #expect(stopped.status == .stopped)
        #expect(stopped.currentTime == 0)
        #expect(await iterator.next()?.status == .stopped)
    }

    @Test func platformPlayerAcceptsSilentWavePrepareAndStart() throws {
        let controller = AudioPlaybackController()
        let asset = try PlaybackAsset(data: makeSilentPCM16Wave(sampleRate: 8_000, frameCount: 800))

        let prepared = try controller.prepare(asset)
        #expect(prepared.status == .prepared)
        #expect(prepared.assetID == asset.id)
        #expect(abs(prepared.duration - 0.1) < 0.002)

        let started = try controller.play()
        #expect(started.status == .playing)
        #expect(started.assetID == asset.id)
        #expect(controller.snapshot().status == .playing)

        #expect(try controller.pause().status == .paused)
        #expect(controller.stop().status == .stopped)
    }

    @Test func invalidSeekAndLoopCountsDoNotChangeTransport() async throws {
        let engine = FakePlaybackEngine()
        let controller = AudioPlaybackController(engine: engine)
        _ = try controller.prepare(PlaybackAsset(data: Data("RIFF1234WAVE".utf8)))

        #expect(throws: AudioPlaybackError.invalidLoopCount(0)) {
            try controller.play(loop: .repeatCount(0))
        }
        #expect(throws: AudioPlaybackError.invalidSeekTime) {
            try controller.seek(to: 10)
        }
        #expect(controller.snapshot().status == .prepared)
    }

    @Test func failedPreparePreservesExistingTransport() throws {
        let engine = FakePlaybackEngine()
        let controller = AudioPlaybackController(engine: engine)
        let existingAsset = try PlaybackAsset(data: Data("RIFF1234WAVE".utf8))
        _ = try controller.prepare(existingAsset)
        _ = controller.stop()
        engine.shouldFailPrepare = true

        #expect(throws: AudioPlaybackError.enginePreparationFailed("test failure")) {
            try controller.prepare(PlaybackAsset(data: Data("RIFFnew!WAVE".utf8)))
        }
        #expect(controller.snapshot().assetID == existingAsset.id)
        #expect(controller.snapshot().status == .stopped)
    }

    @Test func invalidLoopRequestAfterCompletionPreservesPlaybackPosition() async throws {
        let engine = FakePlaybackEngine()
        let controller = AudioPlaybackController(engine: engine)
        _ = try controller.prepare(PlaybackAsset(data: Data("RIFF1234WAVE".utf8)))
        _ = try controller.play()
        engine.currentTime = 4.25
        engine.isPlaying = false
        await waitForCompletion(of: controller)

        #expect(throws: AudioPlaybackError.invalidLoopCount(-2)) {
            try controller.play(loop: .repeatCount(-2))
        }
        #expect(controller.snapshot().status == .completed)
        #expect(controller.snapshot().currentTime == 4.25)
    }

    @Test func rejectedRestartAfterCompletionRestoresPlaybackPosition() async throws {
        let engine = FakePlaybackEngine()
        let controller = AudioPlaybackController(engine: engine)
        _ = try controller.prepare(PlaybackAsset(data: Data("RIFF1234WAVE".utf8)))
        _ = try controller.play()
        engine.currentTime = 6.5
        engine.isPlaying = false
        await waitForCompletion(of: controller)
        engine.shouldRejectStart = true

        #expect(throws: AudioPlaybackError.engineRejectedStart) {
            try controller.play()
        }
        #expect(controller.snapshot().status == .completed)
        #expect(controller.snapshot().currentTime == 6.5)
    }

    private func waitForCompletion(of controller: AudioPlaybackController) async {
        for _ in 0..<20 {
            if controller.snapshot().status == .completed { return }
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    private func makeSilentPCM16Wave(sampleRate: UInt32, frameCount: UInt32) -> Data {
        let dataByteCount = frameCount * 2
        var data = Data("RIFF".utf8)
        data.appendLittleEndian(36 + dataByteCount)
        data.append(Data("WAVEfmt " .utf8))
        data.appendLittleEndian(UInt32(16))
        data.appendLittleEndian(UInt16(1))
        data.appendLittleEndian(UInt16(1))
        data.appendLittleEndian(sampleRate)
        data.appendLittleEndian(sampleRate * 2)
        data.appendLittleEndian(UInt16(2))
        data.appendLittleEndian(UInt16(16))
        data.append(Data("data".utf8))
        data.appendLittleEndian(dataByteCount)
        data.append(Data(repeating: 0, count: Int(dataByteCount)))
        return data
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }
}

@MainActor
private final class FakePlaybackEngine: AudioPlaybackEngine {
    var isPlaying = false
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 8
    var repeatCount = 0
    var shouldFailPrepare = false
    var shouldRejectStart = false

    func prepare(data: Data) throws {
        if shouldFailPrepare { throw AudioPlaybackError.enginePreparationFailed("test failure") }
        currentTime = 0
    }

    func play(repeatCount: Int) -> Bool {
        self.repeatCount = repeatCount
        if shouldRejectStart { return false }
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }
    func stop() {
        isPlaying = false
        currentTime = 0
    }
    func seek(to time: TimeInterval) { currentTime = time }
}
