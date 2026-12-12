import AudioCreation
import Testing
@testable import AudioFeature

@Suite("Audio render cache")
struct AudioRenderCacheTests {
    @Test func exactRequestKeyHitsAndChangedInputsMiss() async throws {
        let series = try makeSeries(amplitude: 0.5)
        let key = toneKey(series: series, frameCount: 4)
        let changedKey = toneKey(series: try makeSeries(amplitude: 0.75), frameCount: 4)
        let cache = AudioRenderCache(capacity: try AudioRenderCacheCapacity(maximumEntryCount: 4, maximumCachedFrameCount: 32))
        let pcm = try buffer([0.1, 0.2, 0.3, 0.4])

        #expect(try await cache.store(pcm, for: key) == .stored)
        #expect(await cache.value(for: key)?.samples == pcm.samples)
        #expect(await cache.value(for: changedKey) == nil)
        #expect(await cache.statistics() == AudioRenderCacheStatistics(entryCount: 1, cachedFrameCount: 4, hitCount: 1, missCount: 1))
    }

    @Test func singleToneKeyCoversSampleAffectingAndBudgetInputs() throws {
        let series = try makeSeries(amplitude: 0.5)
        let baseline = toneKey(series: series, frameCount: 4, maximumFrameCount: 8)
        let changedPhase = AudioRenderCacheKey(
            series: series, fundamentalFrequency: 440, sampleRate: 48_000,
            frameCount: 4, maximumFrameCount: 8, initialPhase: 0.1
        )
        let changedGain = AudioRenderCacheKey(
            series: series, fundamentalFrequency: 440, sampleRate: 48_000,
            frameCount: 4, maximumFrameCount: 8, gain: 0.5
        )
        let changedDCPPolicy = AudioRenderCacheKey(
            series: series, fundamentalFrequency: 440, sampleRate: 48_000,
            frameCount: 4, maximumFrameCount: 8, removeDC: false
        )
        let changedSampleRate = AudioRenderCacheKey(
            series: series, fundamentalFrequency: 440, sampleRate: 44_100,
            frameCount: 4, maximumFrameCount: 8
        )
        let changedBudget = toneKey(series: series, frameCount: 4, maximumFrameCount: 9)
        let changedDuration = toneKey(series: series, frameCount: 5, maximumFrameCount: 8)

        #expect(baseline != changedPhase)
        #expect(baseline != changedGain)
        #expect(baseline != changedDCPPolicy)
        #expect(baseline != changedSampleRate)
        #expect(baseline != changedBudget)
        #expect(baseline != changedDuration)
    }

    @Test func lruAndFrameCapacityEvictOldestEntries() async throws {
        let capacity = try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 8)
        let cache = AudioRenderCache(capacity: capacity)
        let first = toneKey(series: try makeSeries(amplitude: 0.1), frameCount: 4)
        let second = toneKey(series: try makeSeries(amplitude: 0.2), frameCount: 4)
        let third = toneKey(series: try makeSeries(amplitude: 0.3), frameCount: 4)
        let pcm = try buffer([0, 1, 0, -1])

        _ = try await cache.store(pcm, for: first)
        _ = try await cache.store(pcm, for: second)
        #expect(await cache.value(for: first) != nil) // first is now most recently used
        _ = try await cache.store(pcm, for: third)

        #expect(await cache.value(for: first) != nil)
        #expect(await cache.value(for: second) == nil)
        #expect(await cache.value(for: third) != nil)
        #expect(await cache.statistics().cachedFrameCount == 8)
    }

    @Test func explicitInvalidationAndOversizedResultsDoNotPersist() async throws {
        let cache = AudioRenderCache(capacity: try AudioRenderCacheCapacity(maximumEntryCount: 3, maximumCachedFrameCount: 8))
        let key = toneKey(series: try makeSeries(amplitude: 0.4), frameCount: 4)
        let oversizedKey = toneKey(series: try makeSeries(amplitude: 0.8), frameCount: 9, maximumFrameCount: 9)

        #expect(try await cache.store(buffer([0, 1, 0, -1]), for: key) == .stored)
        #expect(try await cache.store(buffer(Array(repeating: 0, count: 9)), for: oversizedKey) == .notStoredOverCapacity)
        #expect(await cache.invalidate(key))
        #expect(await cache.value(for: key) == nil)
        await cache.invalidateAll()
        #expect(await cache.statistics().entryCount == 0)
    }

    @Test func songKeyCanonicalizesTimbreMapAndTracksCompositionChanges() async throws {
        let first = AudioTimbrePresets.builtIn[0]
        let second = AudioTimbrePresets.builtIn[1]
        let noteA = try AudioNote(midiPitch: 60, start: MusicalTime(ticks: 0), durationTicks: 960)
        let noteB = try AudioNote(midiPitch: 62, start: MusicalTime(ticks: 0), durationTicks: 960)
        let trackA = try AudioTrack(name: "A", timbreID: first.id, notes: [noteA])
        let trackB = try AudioTrack(name: "B", timbreID: second.id, notes: [noteB])
        let song = try AudioSong(title: "Song", beatsPerMinute: 120, tracks: [trackA, trackB])
        let changedNote = try noteA.changingPitch(to: 64)
        let changedTrack = try trackA.replacingNote(id: noteA.id, with: changedNote)
        let changedSong = try song.replacingTrack(id: trackA.id, with: changedTrack)

        let left = AudioRenderCacheKey(
            song: song, timbres: [first.id: first, second.id: second], sampleRate: 48_000,
            maximumFrameCount: 100_000, maximumScheduledNotes: 10,
            maximumSynthesisOperations: 1_000_000
        )
        let right = AudioRenderCacheKey(
            song: song, timbres: [second.id: second, first.id: first], sampleRate: 48_000,
            maximumFrameCount: 100_000, maximumScheduledNotes: 10,
            maximumSynthesisOperations: 1_000_000
        )
        let edited = AudioRenderCacheKey(
            song: changedSong, timbres: [first.id: first, second.id: second], sampleRate: 48_000,
            maximumFrameCount: 100_000, maximumScheduledNotes: 10,
            maximumSynthesisOperations: 1_000_000
        )
        let changedDCPolicy = AudioRenderCacheKey(
            song: song, timbres: [first.id: first, second.id: second], sampleRate: 48_000,
            maximumFrameCount: 100_000, maximumScheduledNotes: 10,
            maximumSynthesisOperations: 1_000_000, removeDC: false
        )

        #expect(left == right)
        #expect(left != edited)
        #expect(left != changedDCPolicy)
    }

    @Test func songKeyCoversRegionGainAndWorkBudgets() throws {
        let timbre = AudioTimbrePresets.builtIn[0]
        let note = try AudioNote(midiPitch: 60, start: MusicalTime(ticks: 0), durationTicks: 960)
        let track = try AudioTrack(name: "Lead", timbreID: timbre.id, notes: [note])
        let song = try AudioSong(title: "Song", beatsPerMinute: 120, tracks: [track])
        let base = AudioRenderCacheKey(
            song: song, timbres: [timbre.id: timbre], sampleRate: 48_000,
            maximumFrameCount: 100_000, maximumScheduledNotes: 10,
            maximumSynthesisOperations: 1_000_000
        )
        let loop = try LoopRegion(start: MusicalTime(ticks: 0), end: MusicalTime(ticks: 480))
        let cropped = AudioRenderCacheKey(
            song: song, timbres: [timbre.id: timbre], sampleRate: 48_000,
            maximumFrameCount: 100_000, maximumScheduledNotes: 10,
            maximumSynthesisOperations: 1_000_000, region: loop
        )
        let changedGain = AudioRenderCacheKey(
            song: song, timbres: [timbre.id: timbre], sampleRate: 48_000,
            maximumFrameCount: 100_000, maximumScheduledNotes: 10,
            maximumSynthesisOperations: 1_000_000, masterGain: 0.5
        )
        let preservedDC = AudioRenderCacheKey(
            song: song, timbres: [timbre.id: timbre], sampleRate: 48_000,
            maximumFrameCount: 100_000, maximumScheduledNotes: 10,
            maximumSynthesisOperations: 1_000_000, removeDC: false
        )
        let changedNoteBudget = AudioRenderCacheKey(
            song: song, timbres: [timbre.id: timbre], sampleRate: 48_000,
            maximumFrameCount: 100_000, maximumScheduledNotes: 11,
            maximumSynthesisOperations: 1_000_000
        )
        let changedWorkBudget = AudioRenderCacheKey(
            song: song, timbres: [timbre.id: timbre], sampleRate: 48_000,
            maximumFrameCount: 100_000, maximumScheduledNotes: 10,
            maximumSynthesisOperations: 1_000_001
        )

        #expect(base != cropped)
        #expect(base != changedGain)
        #expect(base != preservedDC)
        #expect(base != changedNoteBudget)
        #expect(base != changedWorkBudget)
    }

    @Test func invalidResultMetadataIsRejected() async throws {
        let cache = AudioRenderCache(capacity: try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 16))
        let key = toneKey(series: try makeSeries(amplitude: 0.6), frameCount: 4)

        await #expect(throws: AudioRenderCacheError.resultDoesNotMatchRequest) {
            try await cache.store(PCMBuffer(sampleRate: 44_100, samples: [0, 0, 0, 0]), for: key)
        }
        await #expect(throws: AudioRenderCacheError.resultDoesNotMatchRequest) {
            try await cache.store(buffer([0, 0, 0]), for: key)
        }
        #expect(await cache.statistics().entryCount == 0)
    }

    @Test func renderOrReuseSkipsRendererOnHitAndStoresSuccessfulMiss() async throws {
        let cache = AudioRenderCache(capacity: try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 16))
        let key = toneKey(series: try makeSeries(amplitude: 0.55), frameCount: 4)
        let expected = try buffer([0, 0.5, 0, -0.5])
        let counter = InvocationCounter()

        let first = try await cache.renderOrReuse(for: key) {
            await counter.increment()
            return expected
        }
        let second = try await cache.renderOrReuse(for: key) {
            await counter.increment()
            return try buffer([1, 1, 1, 1])
        }

        #expect(first.samples == expected.samples)
        #expect(second.samples == expected.samples)
        #expect(await counter.value() == 1)
        #expect(await cache.statistics().hitCount == 1)
    }

    @Test func renderOrReuseReturnsPCMWhenCacheCapacityDeclinesAdmission() async throws {
        let cache = AudioRenderCache(capacity: try AudioRenderCacheCapacity(maximumEntryCount: 1, maximumCachedFrameCount: 2))
        let key = toneKey(series: try makeSeries(amplitude: 0.56), frameCount: 4)
        let expected = try buffer([0, 0.5, 0, -0.5])

        let rendered = try await cache.renderOrReuse(for: key) { expected }

        #expect(rendered.samples == expected.samples)
        #expect(await cache.statistics().entryCount == 0)
    }

    @Test func failedRenderOrReuseDoesNotPopulateCache() async throws {
        enum RenderFailure: Error { case expected }

        let cache = AudioRenderCache(capacity: try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 16))
        let key = toneKey(series: try makeSeries(amplitude: 0.65), frameCount: 4)

        await #expect(throws: RenderFailure.expected) {
            try await cache.renderOrReuse(for: key) { throw RenderFailure.expected }
        }

        #expect(await cache.statistics().entryCount == 0)
        #expect(await cache.value(for: key) == nil)
    }

    @Test func cancelledRenderOrReuseDoesNotPopulateCache() async throws {
        let cache = AudioRenderCache(capacity: try AudioRenderCacheCapacity(maximumEntryCount: 2, maximumCachedFrameCount: 16))
        let key = toneKey(series: try makeSeries(amplitude: 0.7), frameCount: 4)
        let expected = try buffer([0, 0.5, 0, -0.5])
        let task = Task {
            try await cache.renderOrReuse(for: key) {
                try? await Task.sleep(for: .milliseconds(30))
                return expected
            }
        }
        task.cancel()

        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await cache.statistics().entryCount == 0)
    }

    @Test func renderServiceConnectsHarmonicAndSongJobsToExactKeyCache() async throws {
        let cache = AudioRenderCache(capacity: try AudioRenderCacheCapacity(
            maximumEntryCount: 4,
            maximumCachedFrameCount: 48_064
        ))
        let service = AudioRenderService(cache: cache)
        let series = try makeSeries(amplitude: 0.25)
        let harmonicFirst = try await service.renderHarmonicSeries(
            series,
            fundamentalFrequency: 440,
            sampleRate: 48_000,
            frameCount: 64,
            maximumFrameCount: 64
        )
        let harmonicSecond = try await service.renderHarmonicSeries(
            series,
            fundamentalFrequency: 440,
            sampleRate: 48_000,
            frameCount: 64,
            maximumFrameCount: 64
        )

        let timbre = AudioTimbrePresets.builtIn[0]
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960)
        let track = try AudioTrack(name: "Lead", timbreID: timbre.id, notes: [note])
        let song = try AudioSong(title: "Preview", beatsPerMinute: 120, tracks: [track])
        let songFirst = try await service.renderSong(
            song,
            timbres: [timbre.id: timbre],
            sampleRate: 48_000,
            maximumFrameCount: 48_000,
            maximumScheduledNotes: 1,
            maximumSynthesisOperations: 48_000
        )
        let songSecond = try await service.renderSong(
            song,
            timbres: [timbre.id: timbre],
            sampleRate: 48_000,
            maximumFrameCount: 48_000,
            maximumScheduledNotes: 1,
            maximumSynthesisOperations: 48_000
        )

        #expect(harmonicFirst.samples == harmonicSecond.samples)
        #expect(songFirst.samples == songSecond.samples)
        #expect(songFirst.frameCount == 24_000)
        #expect(await cache.statistics() == AudioRenderCacheStatistics(
            entryCount: 2,
            cachedFrameCount: 24_064,
            hitCount: 2,
            missCount: 2
        ))
    }

    @Test func renderServiceCachesSingleTrackByAllTrackInputs() async throws {
        let cache = AudioRenderCache(capacity: try AudioRenderCacheCapacity(
            maximumEntryCount: 2, maximumCachedFrameCount: 8_000
        ))
        let service = AudioRenderService(cache: cache)
        let timbre = try AudioTimbre(
            name: "Track cache",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)]),
            envelope: ADSREnvelope(attackSeconds: 0, decaySeconds: 0, sustainLevel: 1, releaseSeconds: 0)
        )
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960)
        let track = try AudioTrack(name: "Cached", timbreID: timbre.id, notes: [note])
        let first = try await service.renderTrack(
            track, timbre: timbre, beatsPerMinute: 120,
            sampleRate: 8_000, maximumFrameCount: 8_000,
            maximumSynthesisOperations: 8_000
        )
        let second = try await service.renderTrack(
            track, timbre: timbre, beatsPerMinute: 120,
            sampleRate: 8_000, maximumFrameCount: 8_000,
            maximumSynthesisOperations: 8_000
        )

        #expect(first.samples == second.samples)
        #expect(first.frameCount == 4_000)
        #expect(await cache.statistics() == AudioRenderCacheStatistics(
            entryCount: 1, cachedFrameCount: 4_000, hitCount: 1, missCount: 1
        ))
    }

    @Test func songRenderServiceKeepsDCPolicyInOutputAndCacheIdentity() async throws {
        let timbreID = AudioTimbreID()
        let series = try FourierSeries(dc: 0.25, harmonics: [])
        let timbre = try AudioTimbre(id: timbreID, name: "DC", series: series)
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960, velocity: 127)
        let track = try AudioTrack(name: "DC", timbreID: timbreID, notes: [note])
        let song = try AudioSong(title: "DC policy cache", beatsPerMinute: 60, tracks: [track])
        let cache = AudioRenderCache(capacity: try AudioRenderCacheCapacity(maximumEntryCount: 4, maximumCachedFrameCount: 32_000))
        let service = AudioRenderService(cache: cache)

        let removed = try await service.renderSong(
            song, timbres: [timbreID: timbre], sampleRate: 8_000,
            maximumFrameCount: 8_000, maximumScheduledNotes: 1,
            maximumSynthesisOperations: 0
        )
        let preserved = try await service.renderSong(
            song, timbres: [timbreID: timbre], sampleRate: 8_000,
            maximumFrameCount: 8_000, maximumScheduledNotes: 1,
            maximumSynthesisOperations: 0, removeDC: false
        )

        #expect(removed.samples.allSatisfy { $0 == 0 })
        #expect(preserved.samples.allSatisfy { abs($0 - 0.25) < 1e-6 })
        #expect(await cache.statistics().entryCount == 2)
    }

    private func makeSeries(amplitude: Double) throws -> FourierSeries {
        try FourierSeries(dc: 0, harmonics: [FourierHarmonic(order: 1, cosine: amplitude, sine: 0)])
    }

    private func toneKey(
        series: FourierSeries,
        frameCount: Int,
        maximumFrameCount: Int? = nil
    ) -> AudioRenderCacheKey {
        AudioRenderCacheKey(
            series: series,
            fundamentalFrequency: 440,
            sampleRate: 48_000,
            frameCount: frameCount,
            maximumFrameCount: maximumFrameCount ?? frameCount
        )
    }

    private func buffer(_ samples: [Float]) throws -> PCMBuffer {
        try PCMBuffer(sampleRate: 48_000, samples: samples)
    }
}

private actor InvocationCounter {
    private var calls = 0

    func increment() { calls += 1 }
    func value() -> Int { calls }
}
