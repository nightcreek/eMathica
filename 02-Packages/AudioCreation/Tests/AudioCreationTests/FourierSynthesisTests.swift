import AudioCreation
import AVFoundation
import Foundation
import Testing

@Suite("AudioCreation Fourier and offline synthesis")
struct FourierSynthesisTests {
    @Test func amplitudePhaseAndCartesianCoefficientsRoundTrip() throws {
        let harmonic = try FourierHarmonic.fromAmplitudePhase(order: 3, amplitude: 2.5, phase: 0.7)
        let polar = harmonic.amplitudePhase
        #expect(abs(polar.amplitude - 2.5) < 1e-12)
        #expect(abs(polar.phase - 0.7) < 1e-12)
        #expect(abs(harmonic.cosine - 2.5 * cos(0.7)) < 1e-12)
        #expect(abs(harmonic.sine - 2.5 * sin(0.7)) < 1e-12)
    }

    @Test func sampledNormalizationScalesACPeakAndPreservesDC() throws {
        let series = try FourierSeries(dc: 3, harmonics: [
            FourierHarmonic(order: 1, cosine: 2, sine: 0),
        ])

        let normalized = try series.normalized(acPeak: 0.5, evaluationCount: 8)
        let sampledACPeak = (0..<8)
            .map { normalized.value(at: 2 * .pi * Double($0) / 8) - normalized.dc }
            .map(abs)
            .max()

        #expect(normalized.dc == 3)
        #expect(abs(normalized.harmonics[0].cosine - 0.5) < 1e-12)
        #expect(abs(sampledACPeak! - 0.5) < 1e-12)
    }

    @Test func analyzesAndReconstructsKnownPeriodicWave() throws {
        let expected = try FourierSeries(dc: 0.25, harmonics: [
            FourierHarmonic(order: 1, cosine: 1.2, sine: -0.4),
            FourierHarmonic(order: 3, cosine: 0.3, sine: 0.8),
        ])
        let samples = (0..<256).map { expected.value(at: 2 * Double.pi * Double($0) / 256) }
        let result = try FourierAnalyzer.analyze(
            onePeriod: samples, through: 3, maximumMultiplyAccumulates: 256 * 12
        )
        #expect(abs(result.series.dc - 0.25) < 1e-12)
        #expect(result.rmsError < 1e-12)
        #expect(result.maximumAbsoluteError < 1e-12)
        #expect(abs(result.series.harmonics[0].cosine - 1.2) < 1e-12)
        #expect(abs(result.series.harmonics[0].sine + 0.4) < 1e-12)
        #expect(abs(result.series.harmonics[2].cosine - 0.3) < 1e-12)
        #expect(abs(result.series.harmonics[2].sine - 0.8) < 1e-12)
    }

    @Test func offlineSynthesisKeepsAbsolutePhaseAndRejectsAliasing() throws {
        let series = try FourierSeries(harmonics: [
            FourierHarmonic(order: 1, cosine: 1, sine: 0),
            FourierHarmonic(order: 2, cosine: 0, sine: 0.5),
        ])
        let pcm = try OfflineHarmonicSynthesizer.render(
            series, fundamentalFrequency: 440, sampleRate: 48_000,
            frameCount: 480, maximumFrameCount: 480, initialPhase: 0.2, gain: 0.5
        )
        #expect(pcm.sampleRate == 48_000)
        #expect(pcm.frameCount == 480)
        #expect(abs(Double(pcm.samples[0]) - 0.5 * (cos(0.2) + 0.5 * sin(0.4))) < 1e-6)

        #expect(throws: FourierError.harmonicAtOrAboveNyquist(order: 2)) {
            try OfflineHarmonicSynthesizer.render(
                series, fundamentalFrequency: 12_000, sampleRate: 48_000,
                frameCount: 32, maximumFrameCount: 32
            )
        }
    }

    @Test func invalidAndUnresolvableInputsAreRejected() throws {
        #expect(throws: FourierError.invalidHarmonicOrder(0)) {
            try FourierHarmonic(order: 0, cosine: 1, sine: 0)
        }
        #expect(throws: FourierError.nonFiniteSample(1)) {
            try FourierAnalyzer.analyze(
                onePeriod: [0, .infinity, 1, 0], through: 1, maximumMultiplyAccumulates: 8
            )
        }
        #expect(throws: FourierError.orderExceedsResolvableRange) {
            try FourierAnalyzer.analyze(
                onePeriod: [0, 1, 0, -1], through: 2, maximumMultiplyAccumulates: 8
            )
        }
    }

    @Test func explicitBudgetsBoundAnalysisAndRendering() throws {
        let samples = [0.0, 1, 0, -1, 0, 1, 0, -1]
        #expect(throws: FourierError.analysisBudgetExceeded) {
            try FourierAnalyzer.analyze(onePeriod: samples, through: 3, maximumMultiplyAccumulates: 40)
        }
        let series = try FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        #expect(throws: FourierError.renderBudgetExceeded) {
            try OfflineHarmonicSynthesizer.render(
                series, fundamentalFrequency: 440, sampleRate: 48_000,
                frameCount: 10, maximumFrameCount: 9
            )
        }
    }

    @Test func musicalTicksConvertAtRenderBoundaryAndPolyphonyMixesWithoutClipping() throws {
        let timbreID = AudioTimbreID()
        let series = try FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        let timbre = try AudioTimbre(id: timbreID, name: "Sine", series: series)
        let quarter = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960, velocity: 127)
        let overlapping = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960, velocity: 127)
        let track = try AudioTrack(name: "Lead", timbreID: timbreID, notes: [quarter, overlapping])
        let song = try AudioSong(title: "Two notes", beatsPerMinute: 120, tracks: [track])
        let pcm = try AudioSongRenderer.render(
            song: song, timbres: [timbreID: timbre], sampleRate: 48_000,
            maximumFrameCount: 24_000, maximumScheduledNotes: 2,
            maximumSynthesisOperations: 48_000
        )
        #expect(pcm.frameCount == 24_000)
        #expect(abs(pcm.samples[0] - 2) < 1e-6)
        #expect(pcm.peak > 1) // Mixing reports its level; it does not silently clip or normalize.
        #expect(throws: MusicModelError.renderBudgetExceeded) {
            try AudioSongRenderer.render(
                song: song, timbres: [timbreID: timbre], sampleRate: 48_000,
                maximumFrameCount: 24_000, maximumScheduledNotes: 2,
                maximumSynthesisOperations: 10
            )
        }
    }

    @Test func copyingSongCreatesFreshCompositionIdentityButRetainsTimbreReferences() throws {
        let timbreID = AudioTimbreID()
        let firstNote = try AudioNote(midiPitch: 60, start: MusicalTime(ticks: 0), durationTicks: 240)
        let secondNote = try AudioNote(midiPitch: 64, start: MusicalTime(ticks: 480), durationTicks: 240)
        let firstTrack = try AudioTrack(name: "Low", timbreID: timbreID, notes: [firstNote])
        let secondTrack = try AudioTrack(name: "High", timbreID: timbreID, notes: [secondNote])
        let loop = try LoopRegion(start: MusicalTime(ticks: 0), end: MusicalTime(ticks: 960))
        let source = try AudioSong(
            title: "Source", beatsPerMinute: 110,
            timeSignature: TimeSignature(numerator: 3, denominator: 4),
            tracks: [firstTrack, secondTrack], loopRegion: loop
        )

        let copy = try source.copy(title: "Independent arrangement")
        #expect(copy.id != source.id)
        #expect(copy.title == "Independent arrangement")
        #expect(copy.beatsPerMinute == source.beatsPerMinute)
        #expect(copy.timeSignature == source.timeSignature)
        #expect(copy.loopRegion == source.loopRegion)
        #expect(Set(copy.tracks.map(\.id)).isDisjoint(with: Set(source.tracks.map(\.id))))
        #expect(copy.tracks.map(\.timbreID) == source.tracks.map(\.timbreID))
        let sourceNoteIDs = Set(source.tracks.flatMap(\.notes).map(\.id))
        let copyNoteIDs = Set(copy.tracks.flatMap(\.notes).map(\.id))
        #expect(sourceNoteIDs.isDisjoint(with: copyNoteIDs))

        let timbre = try AudioTimbre(id: timbreID, name: "Shared", series: FourierSeries(harmonics: []))
        let library = try AudioLibrarySnapshot(timbres: [timbre], songs: [source, copy])
        #expect(library.song(id: source.id) == source)
        #expect(library.song(id: copy.id) == copy)
    }

    @Test func independentLibraryCopyRemapsAllIdentitiesAndPreservesRenderValues() throws {
        let timbre = try AudioTimbre(
            name: "Source timbre",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 0.75, sine: -0.2)]),
            envelope: ADSREnvelope(attackSeconds: 0.01, decaySeconds: 0.02, sustainLevel: 0.6, releaseSeconds: 0.03)
        )
        let firstNote = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 120), durationTicks: 600)
        let secondNote = try AudioNote(midiPitch: 72, start: MusicalTime(ticks: 840), durationTicks: 360)
        let firstTrack = try AudioTrack(name: "Lead", timbreID: timbre.id, notes: [firstNote])
        let secondTrack = try AudioTrack(name: "Harmony", timbreID: timbre.id, notes: [secondNote])
        let loop = try LoopRegion(start: MusicalTime(ticks: 0), end: MusicalTime(ticks: 1_920))
        let song = try AudioSong(
            title: "Source composition", beatsPerMinute: 100,
            timeSignature: TimeSignature(numerator: 5, denominator: 8),
            tracks: [firstTrack, secondTrack], loopRegion: loop
        )
        let source = try AudioLibrarySnapshot(timbres: [timbre], songs: [song])

        let copy = try source.independentCopy()
        let copiedTimbre = try #require(copy.timbres.first)
        let copiedSong = try #require(copy.songs.first)
        #expect(copiedTimbre.id != timbre.id)
        #expect(copiedTimbre.origin == .userDefined)
        #expect(copiedSong.id != song.id)
        #expect(Set(copiedSong.tracks.map(\.id)).isDisjoint(with: Set(song.tracks.map(\.id))))
        #expect(Set(copiedSong.tracks.flatMap(\.notes).map(\.id)).isDisjoint(
            with: Set(song.tracks.flatMap(\.notes).map(\.id))
        ))
        #expect(copiedSong.tracks.allSatisfy { $0.timbreID == copiedTimbre.id })
        #expect(copiedSong.beatsPerMinute == song.beatsPerMinute)
        #expect(copiedSong.timeSignature == song.timeSignature)
        #expect(copiedSong.loopRegion == song.loopRegion)
        let sourceNotes = song.tracks.flatMap(\.notes)
        let copiedNotes = copiedSong.tracks.flatMap(\.notes)
        #expect(copiedNotes.count == sourceNotes.count)
        for (sourceNote, copiedNote) in zip(sourceNotes, copiedNotes) {
            #expect(copiedNote.id != sourceNote.id)
            #expect(copiedNote.midiPitch == sourceNote.midiPitch)
            #expect(copiedNote.start == sourceNote.start)
            #expect(copiedNote.durationTicks == sourceNote.durationTicks)
            #expect(copiedNote.velocity == sourceNote.velocity)
            #expect(copiedNote.gain == sourceNote.gain)
            #expect(copiedNote.envelopeOverride == sourceNote.envelopeOverride)
        }

        let combined = try AudioLibrarySnapshot(
            timbres: source.timbres + copy.timbres,
            songs: source.songs + copy.songs
        )
        #expect(combined.timbres.count == 2)
        #expect(combined.songs.count == 2)
        let sourcePCM = try AudioSongRenderer.render(
            song: song, timbres: [timbre.id: timbre], sampleRate: 8_000,
            maximumFrameCount: 16_000, maximumScheduledNotes: 2,
            maximumSynthesisOperations: 32_000
        )
        let copiedPCM = try AudioSongRenderer.render(
            song: copiedSong, timbres: [copiedTimbre.id: copiedTimbre], sampleRate: 8_000,
            maximumFrameCount: 16_000, maximumScheduledNotes: 2,
            maximumSynthesisOperations: 32_000
        )
        #expect(copiedPCM.samples == sourcePCM.samples)
    }

    @Test func singleNoteRendererAndCancellableJobMatchOneNoteSong() async throws {
        let timbre = try AudioTimbre(
            name: "Pluck",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 0.75, sine: 0.25)]),
            envelope: ADSREnvelope(attackSeconds: 0.01, decaySeconds: 0.02, sustainLevel: 0.6, releaseSeconds: 0.03)
        )
        let note = try AudioNote(
            midiPitch: 69,
            start: MusicalTime(ticks: 480),
            durationTicks: 960,
            velocity: 96,
            gain: 0.8
        )

        let direct = try AudioNoteRenderer.render(
            note: note,
            timbre: timbre,
            beatsPerMinute: 120,
            sampleRate: 8_000,
            maximumFrameCount: 8_000,
            maximumSynthesisOperations: 16_000,
            masterGain: 0.5
        )
        let equivalentTrack = try AudioTrack(name: "Note", timbreID: timbre.id, notes: [note])
        let equivalentSong = try AudioSong(title: "Note audition", beatsPerMinute: 120, tracks: [equivalentTrack])
        let expected = try AudioSongRenderer.render(
            song: equivalentSong,
            timbres: [timbre.id: timbre],
            sampleRate: 8_000,
            maximumFrameCount: 8_000,
            maximumScheduledNotes: 1,
            maximumSynthesisOperations: 16_000,
            masterGain: 0.5
        )
        let job = try AudioRenderJob.start(
            note: note,
            timbre: timbre,
            beatsPerMinute: 120,
            sampleRate: 8_000,
            maximumFrameCount: 8_000,
            maximumSynthesisOperations: 16_000,
            masterGain: 0.5
        )
        let renderedJob = try await job.value()

        #expect(direct.sampleRate == expected.sampleRate)
        #expect(direct.samples == expected.samples)
        #expect(renderedJob.sampleRate == expected.sampleRate)
        #expect(renderedJob.samples == expected.samples)
        #expect(direct.frameCount == 6_240)
        #expect(direct.samples.prefix(2_000).allSatisfy { $0 == 0 })
        #expect(direct.samples.dropFirst(2_000).contains { $0 != 0 })
        #expect(throws: MusicModelError.renderBudgetExceeded) {
            try AudioNoteRenderer.render(
                note: note,
                timbre: timbre,
                beatsPerMinute: 120,
                sampleRate: 8_000,
                maximumFrameCount: 4_000,
                maximumSynthesisOperations: 16_000
            )
        }
    }

    @Test func trackRendererAndCancellableJobMatchOneTrackSong() async throws {
        let timbre = try AudioTimbre(
            name: "Track test",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 0.5, sine: 0.25)]),
            envelope: ADSREnvelope(attackSeconds: 0.01, decaySeconds: 0.02, sustainLevel: 0.7, releaseSeconds: 0.03)
        )
        let notes = [
            try AudioNote(midiPitch: 60, start: MusicalTime(ticks: 0), durationTicks: 480, velocity: 100),
            try AudioNote(midiPitch: 64, start: MusicalTime(ticks: 960), durationTicks: 480, velocity: 90)
        ]
        let track = try AudioTrack(name: "Lead", timbreID: timbre.id, notes: notes)
        let song = try AudioSong(title: "Lead only", beatsPerMinute: 120, tracks: [track])
        let expected = try AudioSongRenderer.render(
            song: song, timbres: [timbre.id: timbre], sampleRate: 8_000,
            maximumFrameCount: 12_000, maximumScheduledNotes: 2,
            maximumSynthesisOperations: 24_000
        )
        let direct = try AudioTrackRenderer.render(
            track: track, timbre: timbre, beatsPerMinute: 120,
            sampleRate: 8_000, maximumFrameCount: 12_000,
            maximumSynthesisOperations: 24_000
        )
        let job = try AudioRenderJob.start(
            track: track, timbre: timbre, beatsPerMinute: 120,
            sampleRate: 8_000, maximumFrameCount: 12_000,
            maximumSynthesisOperations: 24_000
        )
        let asynchronous = try await job.value()

        #expect(direct.samples == expected.samples)
        #expect(asynchronous.samples == expected.samples)
        #expect(direct.frameCount == 6_240)
        #expect(direct.samples.prefix(10).contains { $0 != 0 })
        #expect(direct.samples.dropFirst(2_300).prefix(1_600).allSatisfy { $0 == 0 })
        #expect(throws: MusicModelError.missingTimbre(timbre.id)) {
            try AudioTrackRenderer.render(
                track: track,
                timbre: try AudioTimbre(name: "Different ID", series: timbre.series),
                beatsPerMinute: 120,
                sampleRate: 8_000, maximumFrameCount: 12_000,
                maximumSynthesisOperations: 24_000
            )
        }
    }

    @Test func singleNoteJobReportsCancellationPrefixAndValidatesBeforeStarting() async throws {
        let timbre = try AudioTimbre(
            name: "Sine",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        )
        let longNote = try AudioNote(
            midiPitch: 69,
            start: MusicalTime(ticks: 0),
            durationTicks: 120_000
        )

        let job = try AudioRenderJob.start(
            note: longNote,
            timbre: timbre,
            beatsPerMinute: 120,
            sampleRate: 8_000,
            maximumFrameCount: 500_000,
            maximumSynthesisOperations: 500_000
        )
        job.cancel()
        do {
            _ = try await job.value()
            Issue.record("A cancelled single-note job must not return a PCM result.")
        } catch AudioRenderTaskError.cancelled(let completed, let total) {
            #expect(completed <= total)
            #expect(total == 500_000)
        }
        var terminal: AudioRenderUpdate?
        for await update in job.updates { terminal = update }
        #expect(terminal?.state == .cancelled)
        #expect(terminal?.completedFrameCount == 0)

        #expect(throws: MusicModelError.invalidTempo) {
            try AudioRenderJob.start(
                note: longNote,
                timbre: timbre,
                beatsPerMinute: 0,
                sampleRate: 8_000,
                maximumFrameCount: 500_000,
                maximumSynthesisOperations: 500_000
            )
        }

        let briefNote = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 1)
        #expect(throws: MusicModelError.timeResolutionTooCoarse(briefNote.id)) {
            try AudioNoteRenderer.render(
                note: briefNote,
                timbre: timbre,
                beatsPerMinute: 120,
                sampleRate: 1,
                maximumFrameCount: 1,
                maximumSynthesisOperations: 1
            )
        }
    }

    @Test func songRenderExposesAnExplicitTimbreDCPresencePolicy() async throws {
        let timbreID = AudioTimbreID()
        let series = try FourierSeries(dc: 0.25, harmonics: [])
        let timbre = try AudioTimbre(id: timbreID, name: "DC", series: series)
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960, velocity: 127)
        let track = try AudioTrack(name: "DC", timbreID: timbreID, notes: [note])
        let song = try AudioSong(title: "DC policy", beatsPerMinute: 60, tracks: [track])

        let removed = try AudioSongRenderer.render(
            song: song, timbres: [timbreID: timbre], sampleRate: 8_000,
            maximumFrameCount: 8_000, maximumScheduledNotes: 1,
            maximumSynthesisOperations: 0
        )
        let preserved = try AudioSongRenderer.render(
            song: song, timbres: [timbreID: timbre], sampleRate: 8_000,
            maximumFrameCount: 8_000, maximumScheduledNotes: 1,
            maximumSynthesisOperations: 0, removeDC: false
        )
        let job = try AudioRenderJob.start(
            song: song, timbres: [timbreID: timbre], sampleRate: 8_000,
            maximumFrameCount: 8_000, maximumScheduledNotes: 1,
            maximumSynthesisOperations: 0, removeDC: false
        )
        let cancellable = try await job.value()
        let noteEnvelope = try ADSREnvelope(
            attackSeconds: 0.25, decaySeconds: 0, sustainLevel: 1, releaseSeconds: 0
        )
        let scaledNote = try note.changingGain(to: 0.5)
            .changingEnvelopeOverride(to: noteEnvelope)
        let scaledTrack = try track.replacingNote(id: note.id, with: scaledNote)
        let scaledSong = try AudioSong(title: "Scaled DC", beatsPerMinute: 60, tracks: [scaledTrack])
        let scaled = try AudioSongRenderer.render(
            song: scaledSong, timbres: [timbreID: timbre], sampleRate: 8_000,
            maximumFrameCount: 8_000, maximumScheduledNotes: 1,
            maximumSynthesisOperations: 0, masterGain: 0.4, removeDC: false
        )

        #expect(removed.samples.allSatisfy { $0 == 0 })
        #expect(preserved.samples.allSatisfy { abs($0 - 0.25) < 1e-6 })
        #expect(cancellable.samples == preserved.samples)
        #expect(abs(scaled.samples[4_000] - 0.05) < 1e-6)
    }

    @Test func adsrEnvelopeControlsNoteAndReleaseDuration() throws {
        let timbreID = AudioTimbreID()
        let series = try FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        let envelope = try ADSREnvelope(
            attackSeconds: 0.1, decaySeconds: 0.1, sustainLevel: 0.5, releaseSeconds: 0.2
        )
        let timbre = try AudioTimbre(id: timbreID, name: "Envelope", series: series, envelope: envelope)
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960)
        let track = try AudioTrack(name: "Lead", timbreID: timbreID, notes: [note])
        let song = try AudioSong(title: "Envelope", beatsPerMinute: 60, tracks: [track])
        let pcm = try AudioSongRenderer.render(
            song: song, timbres: [timbreID: timbre], sampleRate: 8_000,
            maximumFrameCount: 10_000, maximumScheduledNotes: 1,
            maximumSynthesisOperations: 9_600
        )
        #expect(pcm.frameCount == 9_600)
        #expect(pcm.samples[0] == 0)
        #expect(abs(pcm.samples[9_599]) < 1e-3)
    }

    @Test func noteLocalGainAndEnvelopeOverrideComposeWithReusableTimbre() throws {
        let timbreID = AudioTimbreID()
        let series = try FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        let timbre = try AudioTimbre(id: timbreID, name: "Shared", series: series)
        let start = try MusicalTime(ticks: 0)
        let primary = try AudioNote(midiPitch: 69, start: start, durationTicks: 960)
        let baselineTrack = try AudioTrack(name: "Baseline", timbreID: timbreID, notes: [primary])
        let baselineSong = try AudioSong(title: "Baseline", beatsPerMinute: 60, tracks: [baselineTrack])

        let attackOverride = try ADSREnvelope(
            attackSeconds: 0.2, decaySeconds: 0, sustainLevel: 1, releaseSeconds: 0
        )
        let layeredNote = try AudioNote(
            midiPitch: 69,
            start: start,
            durationTicks: 960,
            gain: 0.5,
            envelopeOverride: attackOverride
        )
        let layeredTrack = try baselineTrack.inserting(layeredNote)
        let layeredSong = try AudioSong(title: "Layered", beatsPerMinute: 60, tracks: [layeredTrack])
        let requirements = (
            sampleRate: 8_000,
            maximumFrameCount: 8_000,
            maximumScheduledNotes: 2,
            maximumSynthesisOperations: 16_000
        )
        let baseline = try AudioSongRenderer.render(
            song: baselineSong, timbres: [timbreID: timbre],
            sampleRate: requirements.sampleRate,
            maximumFrameCount: requirements.maximumFrameCount,
            maximumScheduledNotes: requirements.maximumScheduledNotes,
            maximumSynthesisOperations: requirements.maximumSynthesisOperations
        )
        let layered = try AudioSongRenderer.render(
            song: layeredSong, timbres: [timbreID: timbre],
            sampleRate: requirements.sampleRate,
            maximumFrameCount: requirements.maximumFrameCount,
            maximumScheduledNotes: requirements.maximumScheduledNotes,
            maximumSynthesisOperations: requirements.maximumSynthesisOperations
        )

        #expect(abs(layered.samples[0] - baseline.samples[0]) < 1e-6) // override attack begins at zero
        #expect(abs(layered.samples[800] - baseline.samples[800] * 1.25) < 1e-5)
        #expect(layeredTrack.notes[1].gain == 0.5)
        #expect(layeredTrack.notes[1].envelopeOverride == attackOverride)
    }

    @Test func songTrackMoveAndReorderUseAnExactStableIDPermutation() throws {
        let timbre = AudioTimbrePresets.builtIn[0]
        let note = try AudioNote(midiPitch: 60, start: MusicalTime(ticks: 0), durationTicks: 960)
        let first = try AudioTrack(name: "First", timbreID: timbre.id, notes: [note])
        let second = try AudioTrack(name: "Second", timbreID: timbre.id, notes: [note.copy()])
        let third = try AudioTrack(name: "Third", timbreID: timbre.id, notes: [])
        let song = try AudioSong(title: "Arrange", beatsPerMinute: 120, tracks: [first, second, third])

        let moved = try song.movingTrack(id: first.id, to: 2)
        #expect(moved.tracks.map(\.id) == [second.id, third.id, first.id])
        #expect(moved.id == song.id)
        #expect(moved.tracks.allSatisfy { song.tracks.contains($0) })

        let reordered = try song.reorderingTracks(as: [third.id, first.id, second.id])
        #expect(reordered.tracks.map(\.id) == [third.id, first.id, second.id])
        #expect(throws: MusicModelError.trackOrderMismatch) {
            try song.reorderingTracks(as: [first.id, first.id, third.id])
        }
        #expect(throws: MusicModelError.invalidTrackIndex(3)) {
            try song.movingTrack(id: first.id, to: 3)
        }
    }

    @Test func songAndTimbreEditingPreserveIdentityAndArchiveRoundTrips() throws {
        let timbreID = AudioTimbreID()
        let timbre = try AudioTimbre(
            id: timbreID, name: "Tone",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 0.8, sine: 0.2)])
        )
        let note = try AudioNote(midiPitch: 60, start: MusicalTime(ticks: 0), durationTicks: 480)
        let moved = try note.moving(to: MusicalTime(ticks: 960))
        #expect(moved.id == note.id)
        #expect(moved.start.ticks == 960)
        let overridden = try moved.changingGain(to: 0.4)
            .changingEnvelopeOverride(to: .flat)
        let copiedOverride = try overridden.copy()
        #expect(overridden.id == note.id)
        #expect(overridden.gain == 0.4)
        #expect(overridden.envelopeOverride == .flat)
        #expect(copiedOverride.id != overridden.id)
        #expect(copiedOverride.gain == overridden.gain)
        #expect(copiedOverride.envelopeOverride == overridden.envelopeOverride)

        let track = try AudioTrack(name: "Track", timbreID: timbreID, notes: [note])
        let trackWithCopy = try track.copyingNote(id: note.id)
        #expect(trackWithCopy.notes.count == 2)
        #expect(trackWithCopy.notes[0].id != trackWithCopy.notes[1].id)

        let song = try AudioSong(title: "Study", beatsPerMinute: 96, tracks: [trackWithCopy])
        let loop = try LoopRegion(start: MusicalTime(ticks: 0), end: MusicalTime(ticks: 3_840))
        let loopedSong = try song.changingLoopRegion(to: loop)
        #expect(loopedSong.id == song.id)
        #expect(loopedSong.tracks == song.tracks)

        let archive = try AudioLibrarySnapshot(timbres: [timbre], songs: [loopedSong])
        let restored = try AudioLibrarySnapshot.decode(archive.encodedData())
        #expect(restored == archive)
        #expect(restored.timbre(id: timbreID) == timbre)
        #expect(restored.song(id: song.id)?.loopRegion == loop)
    }

    @Test func trackSupportsCompleteStableIDNoteLifecycle() throws {
        let timbre = AudioTimbrePresets.builtIn[0]
        let original = try AudioNote(
            midiPitch: 60,
            start: MusicalTime(ticks: 0),
            durationTicks: 960
        )
        let track = try AudioTrack(name: "Notes", timbreID: timbre.id, notes: [])

        let inserted = try track.inserting(original)
        let moved = try original.moving(to: MusicalTime(ticks: 960))
        let edited = try moved.changingPitch(to: 64).changingDuration(to: 480)
        let replaced = try inserted.replacingNote(id: original.id, with: edited)
        let copied = try replaced.copyingNote(id: original.id)

        #expect(inserted.notes.map(\.id) == [original.id])
        #expect(replaced.notes == [edited])
        #expect(edited.id == original.id)
        #expect(edited.start.ticks == 960)
        #expect(edited.midiPitch == 64)
        #expect(edited.durationTicks == 480)
        #expect(copied.notes.count == 2)
        #expect(copied.notes[0].id == original.id)
        #expect(copied.notes[1].id != original.id)

        let removed = try copied.removingNote(id: original.id)
        #expect(removed.notes == [copied.notes[1]])
        #expect(removed.id == track.id)
        #expect(throws: MusicModelError.noteNotFound(original.id)) {
            try removed.removingNote(id: original.id)
        }
    }

    @Test func decodingRunsTheSameValidationAsPublicInitializers() throws {
        let invalidHarmonic = Data(#"{"order":0,"cosine":1,"sine":0}"#.utf8)
        #expect(throws: FourierError.invalidHarmonicOrder(0)) {
            try JSONDecoder().decode(FourierHarmonic.self, from: invalidHarmonic)
        }
        let unknownArchiveVersion = Data(#"{"schemaVersion":2,"timbres":[],"songs":[]}"#.utf8)
        #expect(throws: AudioLibraryError.unsupportedSchemaVersion(2)) {
            try AudioLibrarySnapshot.decode(unknownArchiveVersion)
        }
        let legacyNote = Data(#"{"id":{"rawValue":"00000000-0000-0000-0000-000000000001"},"midiPitch":60,"start":{"ticks":0},"durationTicks":960,"velocity":100}"#.utf8)
        let decodedLegacyNote = try JSONDecoder().decode(AudioNote.self, from: legacyNote)
        #expect(decodedLegacyNote.gain == 1)
        #expect(decodedLegacyNote.envelopeOverride == nil)

        let invalidNoteGain = Data(#"{"id":{"rawValue":"00000000-0000-0000-0000-000000000001"},"midiPitch":60,"start":{"ticks":0},"durationTicks":960,"velocity":100,"gain":-1}"#.utf8)
        #expect(throws: MusicModelError.invalidNoteGain) {
            try JSONDecoder().decode(AudioNote.self, from: invalidNoteGain)
        }
    }

    @Test func presetListingAndLibraryMutationsKeepReferencesValid() throws {
        #expect(AudioTimbrePresets.builtIn.count == 3)
        #expect(AudioTimbrePresets.builtIn.allSatisfy { $0.origin == .builtInPreset })
        let timbre = AudioTimbrePresets.builtIn[0]
        let note = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960)
        let track = try AudioTrack(name: "Lead", timbreID: timbre.id, notes: [note])
        let song = try AudioSong(title: "Preset use", beatsPerMinute: 120, tracks: [track])
        let archive = try AudioLibrarySnapshot(timbres: [timbre], songs: [song])
        #expect(throws: AudioLibraryError.timbreInUse(timbre.id)) {
            try archive.removingTimbre(id: timbre.id)
        }

        let custom = try timbre.copy(named: "My Sine")
        let withCustom = try archive.addingTimbre(custom)
        #expect(withCustom.timbre(id: custom.id)?.origin == .userDefined)
        let renamed = try custom.renaming(to: "Renamed")
        let replaced = try withCustom.replacingTimbre(id: custom.id, with: renamed)
        #expect(replaced.timbre(id: custom.id)?.name == "Renamed")
        #expect(try replaced.removingTimbre(id: custom.id).timbres.count == 1)
    }

    @Test func waveEncoderProducesFloat32RIFFWithExactSampleBytes() throws {
        let pcm = try PCMBuffer(sampleRate: 48_000, samples: [0.25, -0.5])
        let wave = try WaveFileEncoder.encode(pcm)
        #expect(wave.encoding == .ieeeFloat32Mono)
        #expect(wave.frameCount == 2)
        #expect(wave.data.count == 64)
        #expect(Array(wave.data[0..<4]) == Array("RIFF".utf8))
        #expect(Array(wave.data[8..<12]) == Array("WAVE".utf8))
        #expect(Array(wave.data[20..<22]) == [3, 0]) // IEEE Float
        #expect(Array(wave.data[56..<60]) == [0, 0, 128, 62])
        #expect(Array(wave.data[60..<64]) == [0, 0, 0, 191])
    }

    @Test func waveEncoderArtifactCanBeReadByAVAudioFile() throws {
        let expectedSamples: [Float] = [0.25, -0.5, 0.75, -0.125]
        let pcm = try PCMBuffer(sampleRate: 48_000, samples: expectedSamples)
        let artifact = try WaveFileEncoder.encode(pcm)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-creation-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try artifact.data.write(to: url)

        let file = try AVAudioFile(forReading: url)
        #expect(file.processingFormat.sampleRate == 48_000)
        #expect(file.processingFormat.channelCount == 1)
        let buffer = try #require(AVAudioPCMBuffer(
            pcmFormat: file.processingFormat,
            frameCapacity: AVAudioFrameCount(expectedSamples.count)
        ))
        try file.read(into: buffer)
        #expect(buffer.frameLength == AVAudioFrameCount(expectedSamples.count))
        let decoded = try #require(buffer.floatChannelData?[0])
        for index in expectedSamples.indices {
            #expect(decoded[index] == expectedSamples[index])
        }
    }

    @Test func songCanRenderAnExactMusicalLoopRegionForWholeAssetPlayback() throws {
        let timbreID = AudioTimbreID()
        let timbre = try AudioTimbre(
            id: timbreID, name: "Sine",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        )
        let first = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960, velocity: 127)
        let second = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 960), durationTicks: 960, velocity: 127)
        let track = try AudioTrack(name: "Lead", timbreID: timbreID, notes: [first, second])
        let song = try AudioSong(title: "Loop", beatsPerMinute: 60, tracks: [track])
        let region = try LoopRegion(start: MusicalTime(ticks: 480), end: MusicalTime(ticks: 1_440))
        let pcm = try AudioSongRenderer.render(
            song: song, timbres: [timbreID: timbre], sampleRate: 8_000,
            maximumFrameCount: 8_000, maximumScheduledNotes: 2,
            maximumSynthesisOperations: 8_000, region: region
        )
        #expect(pcm.frameCount == 8_000)
        #expect(abs(pcm.samples[0] - 1) < 1e-6)
        #expect(abs(pcm.samples[4_000] - 1) < 1e-6)
    }

    @Test func waveformEnvelopePreservesNarrowPeaksAndFrameRanges() throws {
        let samples: [Float] = [0, 0.1, 0.9, 0, -0.8, 0.1, 0, 0]
        let buckets = try WaveformDownsampler.envelope(samples: samples, bucketCount: 2)
        #expect(buckets.map(\.frameRange) == [0..<4, 4..<8])
        #expect(buckets[0].maximum == 0.9)
        #expect(buckets[1].minimum == -0.8)
    }

    @Test func generalWindowSpectrumFindsToneWithoutCallingItSeriesAnalysis() throws {
        let sampleRate = 8_000
        let frameCount = 64
        let targetBin = 5
        let samples = (0..<frameCount).map { frame in
            Float(cos(2 * Double.pi * Double(targetBin * frame) / Double(frameCount)))
        }
        let spectrum = try AudioSpectrumAnalyzer.analyze(
            samples: samples, sampleRate: sampleRate, throughBin: 8,
            window: .hann, maximumComplexMultiplyAccumulates: frameCount * 9
        )
        #expect(spectrum.frameCount == frameCount)
        #expect(spectrum.bins.count == 9)
        #expect(spectrum.bins[targetBin].frequencyHz == Double(targetBin * sampleRate) / Double(frameCount))
        #expect(abs(spectrum.bins[targetBin].amplitude - 1) < 1e-6)
        #expect(abs(spectrum.bins[targetBin].phaseRadians) < 1e-6)
    }

    @Test func signalAnalysisRejectsInvalidBudgetsAndNonFiniteInput() throws {
        #expect(throws: SpectrumError.budgetExceeded) {
            try AudioSpectrumAnalyzer.analyze(
                samples: [0, 1, 0, -1], sampleRate: 8_000,
                maximumComplexMultiplyAccumulates: 1
            )
        }
        #expect(throws: WaveformError.nonFiniteSample(1)) {
            try WaveformDownsampler.envelope(samples: [0, .infinity], bucketCount: 1)
        }
    }

    @Test func cancellableRenderReportsCompletionAndMatchesSynchronousOutput() async throws {
        let series = try FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 0.5, sine: 0.25)])
        let job = try AudioRenderJob.start(
            series: series, fundamentalFrequency: 440, sampleRate: 8_000,
            frameCount: 256, maximumFrameCount: 256, progressIntervalFrames: 64
        )
        let result = try await job.value()
        let synchronous = try OfflineHarmonicSynthesizer.render(
            series, fundamentalFrequency: 440, sampleRate: 8_000,
            frameCount: 256, maximumFrameCount: 256
        )
        #expect(result.samples == synchronous.samples)
        var lastUpdate: AudioRenderUpdate?
        for await update in job.updates { lastUpdate = update }
        #expect(lastUpdate?.state == .completed)
        #expect(lastUpdate?.completedFrameCount == 256)
        #expect(lastUpdate?.completedFraction == 1)
    }

    @Test func cancellingRenderReportsExactCompletedPrefixAndNoPCMResult() async throws {
        let series = try FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        let job = try AudioRenderJob.start(
            series: series, fundamentalFrequency: 440, sampleRate: 8_000,
            frameCount: 2_000_000, maximumFrameCount: 2_000_000,
            progressIntervalFrames: 512
        )
        var finalUpdate: AudioRenderUpdate?
        for await update in job.updates {
            if update.completedFrameCount >= 512 { job.cancel() }
            if update.state != .rendering { finalUpdate = update }
        }
        do {
            _ = try await job.value()
            Issue.record("A cancelled render must not return PCM as a completed artifact")
        } catch let error as AudioRenderTaskError {
            guard case .cancelled(let completed, let total) = error else {
                Issue.record("Expected cancellation error, received \(error)")
                return
            }
            #expect(completed >= 512)
            #expect(completed < total)
            #expect(total == 2_000_000)
        }
        #expect(finalUpdate?.state == .cancelled)
        #expect(finalUpdate?.completedFrameCount ?? 0 < 2_000_000)
    }

    @Test func cancellingTheAwaitingTaskCancelsItsRenderJob() async throws {
        let series = try FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        let job = try AudioRenderJob.start(
            series: series, fundamentalFrequency: 440, sampleRate: 8_000,
            frameCount: 2_000_000, maximumFrameCount: 2_000_000,
            progressIntervalFrames: 512
        )
        let waiter = Task { try await job.value() }
        var sawCancellation = false
        for await update in job.updates {
            if update.completedFrameCount >= 512 { waiter.cancel() }
            if update.state == .cancelled { sawCancellation = true }
        }
        do {
            _ = try await waiter.value
            Issue.record("Cancelling the waiter should cancel the owned render")
        } catch let error as AudioRenderTaskError {
            guard case .cancelled = error else {
                Issue.record("Expected render cancellation, received \(error)")
                return
            }
        }
        #expect(sawCancellation)
    }

    @Test func cancellableSongRenderMatchesSynchronousLoopRegionRender() async throws {
        let timbreID = AudioTimbreID()
        let timbre = try AudioTimbre(
            id: timbreID, name: "Sine",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        )
        let first = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960, velocity: 127)
        let second = try AudioNote(midiPitch: 69, start: MusicalTime(ticks: 960), durationTicks: 960, velocity: 127)
        let track = try AudioTrack(name: "Lead", timbreID: timbreID, notes: [first, second])
        let song = try AudioSong(title: "Loop", beatsPerMinute: 60, tracks: [track])
        let region = try LoopRegion(start: MusicalTime(ticks: 480), end: MusicalTime(ticks: 1_440))
        let args = (
            song: song, timbres: [timbreID: timbre], sampleRate: 8_000,
            maximumFrameCount: 8_000, maximumScheduledNotes: 2,
            maximumSynthesisOperations: 8_000, region: region
        )
        let expected = try AudioSongRenderer.render(
            song: args.song, timbres: args.timbres, sampleRate: args.sampleRate,
            maximumFrameCount: args.maximumFrameCount, maximumScheduledNotes: args.maximumScheduledNotes,
            maximumSynthesisOperations: args.maximumSynthesisOperations, region: args.region
        )
        let job = try AudioRenderJob.start(
            song: args.song, timbres: args.timbres, sampleRate: args.sampleRate,
            maximumFrameCount: args.maximumFrameCount, maximumScheduledNotes: args.maximumScheduledNotes,
            maximumSynthesisOperations: args.maximumSynthesisOperations, region: args.region,
            progressIntervalFrames: 2_048
        )
        let actual = try await job.value()
        #expect(actual.samples == expected.samples)
        var finalUpdate: AudioRenderUpdate?
        for await update in job.updates { finalUpdate = update }
        #expect(finalUpdate?.state == .completed)
        #expect(finalUpdate?.completedFrameCount == expected.frameCount)
    }

    @Test func cancellingSongRenderReportsMixedFramePrefix() async throws {
        let timbreID = AudioTimbreID()
        let timbre = try AudioTimbre(
            id: timbreID, name: "Sine",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)])
        )
        let note = try AudioNote(
            midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 240_000, velocity: 127
        )
        let track = try AudioTrack(name: "Long", timbreID: timbreID, notes: [note])
        let song = try AudioSong(title: "Long", beatsPerMinute: 60, tracks: [track])
        let job = try AudioRenderJob.start(
            song: song, timbres: [timbreID: timbre], sampleRate: 8_000,
            maximumFrameCount: 2_000_000, maximumScheduledNotes: 1,
            maximumSynthesisOperations: 2_000_000, progressIntervalFrames: 512
        )
        var finalUpdate: AudioRenderUpdate?
        for await update in job.updates {
            if update.completedFrameCount >= 512 { job.cancel() }
            if update.state != .rendering { finalUpdate = update }
        }
        do {
            _ = try await job.value()
            Issue.record("A cancelled song render must not return a PCM artifact")
        } catch let error as AudioRenderTaskError {
            guard case .cancelled(let completed, let total) = error else {
                Issue.record("Expected song-render cancellation, received \(error)")
                return
            }
            #expect(completed >= 512)
            #expect(completed < total)
            #expect(total == 2_000_000)
        }
        #expect(finalUpdate?.state == .cancelled)
        #expect(finalUpdate?.completedFrameCount ?? 0 < 2_000_000)
    }

    @Test func cancellableFourierAnalysisMatchesSynchronousResult() async throws {
        let samples = (0..<128).map { index in
            0.3 + 0.7 * cos(2 * Double.pi * Double(index) / 128)
                - 0.2 * sin(6 * Double.pi * Double(index) / 128)
        }
        let expected = try FourierAnalyzer.analyze(
            onePeriod: samples, through: 4, maximumMultiplyAccumulates: 10_000
        )
        let job = try FourierAnalysisJob.start(
            onePeriod: samples, through: 4, maximumMultiplyAccumulates: 10_000,
            progressIntervalWork: 32
        )
        let actual = try await job.value()
        #expect(actual.series == expected.series)
        #expect(actual.reconstructedSamples == expected.reconstructedSamples)
        #expect(actual.rmsError == expected.rmsError)
        #expect(actual.maximumAbsoluteError == expected.maximumAbsoluteError)
        var terminal: FourierAnalysisUpdate?
        for await update in job.updates where update.state != .running { terminal = update }
        #expect(terminal?.state == .completed)
        #expect(terminal?.completedFraction == 1)
    }

    @Test func cancellingFourierReconstructionReportsItsCompletedPrefix() async throws {
        let sampleCount = 1_000_000
        let samples = (0..<sampleCount).map { Double($0 % 17) / 17 }
        let job = try FourierAnalysisJob.start(
            onePeriod: samples, through: 1,
            maximumMultiplyAccumulates: sampleCount * 2,
            progressIntervalWork: 1_024
        )
        var terminal: FourierAnalysisUpdate?
        for await update in job.updates {
            if update.phase == .reconstructing && update.completedWorkUnits >= 1_024 {
                job.cancel()
            }
            if update.state != .running { terminal = update }
        }
        do {
            _ = try await job.value()
            Issue.record("A cancelled Fourier analysis must not return a partial analysis")
        } catch let error as FourierAnalysisTaskError {
            guard case .cancelled(let phase, let completed, let total) = error else {
                Issue.record("Expected Fourier cancellation, received \(error)")
                return
            }
            #expect(phase == .reconstructing)
            #expect(completed >= 1_024)
            #expect(completed < total)
            #expect(total == sampleCount)
        }
        #expect(terminal?.state == .cancelled)
        #expect(terminal?.phase == .reconstructing)
    }

    @Test func cancellableFourierAnalysisReportsInvalidSampleAndPrefix() async throws {
        let job = try FourierAnalysisJob.start(
            onePeriod: [0, 1, .nan, 0], through: 0,
            maximumMultiplyAccumulates: 0, progressIntervalWork: 1
        )
        do {
            _ = try await job.value()
            Issue.record("Non-finite input must fail Fourier analysis")
        } catch let error as FourierAnalysisTaskError {
            #expect(error == .failed(
                .nonFiniteSample(2), phase: .validatingSamples,
                completedWorkUnits: 2, totalWorkUnits: 4
            ))
        }
        var terminal: FourierAnalysisUpdate?
        for await update in job.updates where update.state != .running { terminal = update }
        #expect(terminal?.state == .failed)
        #expect(terminal?.completedWorkUnits == 2)
    }
}
