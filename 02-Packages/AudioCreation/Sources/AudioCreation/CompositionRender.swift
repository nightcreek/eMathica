import Foundation

struct ScheduledAudioNote: Sendable {
    let note: AudioNote
    let timbre: AudioTimbre
    let envelope: ADSREnvelope
    let startFrame: Int
    let gateEndFrame: Int
    let endFrame: Int
    let frequency: Double
    let sourceOrder: Int
}

struct PreparedAudioSongRender: Sendable {
    let sampleRate: Int
    let outputStartFrame: Int
    let outputFrameCount: Int
    let masterGain: Double
    let removeDC: Bool
    let scheduledByStart: [ScheduledAudioNote]
}

private struct AudioSongRenderCursor {
    private let sortedNotes: [ScheduledAudioNote]
    private var nextNoteIndex = 0
    private var activeNotes: [ScheduledAudioNote] = []
    private var activeNotesNeedSort = false

    init(notes: [ScheduledAudioNote]) {
        sortedNotes = notes
    }

    mutating func notes(overlapping frameRange: Range<Int>) -> [ScheduledAudioNote] {
        activeNotes.removeAll { $0.endFrame <= frameRange.lowerBound }
        while nextNoteIndex < sortedNotes.count,
              sortedNotes[nextNoteIndex].startFrame < frameRange.upperBound {
            let note = sortedNotes[nextNoteIndex]
            nextNoteIndex += 1
            if note.endFrame > frameRange.lowerBound {
                activeNotes.append(note)
                activeNotesNeedSort = true
            }
        }
        if activeNotesNeedSort {
            activeNotes.sort { $0.sourceOrder < $1.sourceOrder }
            activeNotesNeedSort = false
        }
        return activeNotes
    }
}

public enum AudioSongRenderer {
    /// Offline mono render. Musical ticks are converted to frames only at this
    /// boundary; each note's envelope time is measured in seconds.
    public static func render(
        song: AudioSong,
        timbres: [AudioTimbreID: AudioTimbre],
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumScheduledNotes: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true
    ) throws -> PCMBuffer {
        let plan = try prepare(
            song: song, timbres: timbres, sampleRate: sampleRate,
            maximumFrameCount: maximumFrameCount,
            maximumScheduledNotes: maximumScheduledNotes,
            maximumSynthesisOperations: maximumSynthesisOperations,
            region: region, masterGain: masterGain, removeDC: removeDC
        )
        return try renderPrepared(plan)
    }

    static func prepare(
        song: AudioSong,
        timbres: [AudioTimbreID: AudioTimbre],
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumScheduledNotes: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion?,
        masterGain: Double,
        removeDC: Bool
    ) throws -> PreparedAudioSongRender {
        guard sampleRate > 0, maximumFrameCount >= 0, maximumScheduledNotes >= 0,
              maximumSynthesisOperations >= 0, masterGain.isFinite, masterGain >= 0 else {
            throw MusicModelError.invalidRenderConfiguration
        }
        let framesPerTick = Double(sampleRate) * 60
            / (song.beatsPerMinute * Double(MusicalTime.ticksPerQuarterNote))
        guard framesPerTick.isFinite, framesPerTick > 0 else { throw MusicModelError.invalidRenderConfiguration }
        func frame(for tick: Int64) throws -> Int {
            let frames = Double(tick) * framesPerTick
            guard frames.isFinite, frames < Double(Int.max) else {
                throw MusicModelError.renderBudgetExceeded
            }
            return Int(frames.rounded(.toNearestOrAwayFromZero))
        }
        func frameCount(forSeconds seconds: Double) throws -> Int {
            let frames = seconds * Double(sampleRate)
            guard frames.isFinite, frames >= 0, frames < Double(Int.max) else {
                throw MusicModelError.renderBudgetExceeded
            }
            return Int(frames.rounded(.toNearestOrAwayFromZero))
        }

        var noteCount = 0
        var scheduled: [ScheduledAudioNote] = []
        var sourceOrder = 0
        for track in song.tracks {
            let (nextCount, countOverflow) = noteCount.addingReportingOverflow(track.notes.count)
            guard !countOverflow, nextCount <= maximumScheduledNotes else {
                throw MusicModelError.renderBudgetExceeded
            }
            noteCount = nextCount
            guard let timbre = timbres[track.timbreID] else {
                throw MusicModelError.missingTimbre(track.timbreID)
            }
            for note in track.notes {
                let startFrame = try frame(for: note.start.ticks)
                let gateEndFrame = try frame(for: note.end.ticks)
                guard gateEndFrame > startFrame else { throw MusicModelError.timeResolutionTooCoarse(note.id) }
                let envelope = note.envelopeOverride ?? timbre.envelope
                let releaseFrames = try frameCount(forSeconds: envelope.releaseSeconds)
                let (endFrame, overflow) = gateEndFrame.addingReportingOverflow(releaseFrames)
                guard !overflow else { throw MusicModelError.renderBudgetExceeded }
                let frequency = try timbre.tuning.frequency(for: note.midiPitch)
                for harmonic in timbre.series.harmonics where Double(harmonic.order) * frequency >= Double(sampleRate) / 2 {
                    throw FourierError.harmonicAtOrAboveNyquist(order: harmonic.order)
                }
                scheduled.append(ScheduledAudioNote(
                    note: note, timbre: timbre, envelope: envelope, startFrame: startFrame,
                    gateEndFrame: gateEndFrame, endFrame: endFrame,
                    frequency: frequency, sourceOrder: sourceOrder
                ))
                sourceOrder += 1
            }
        }

        let outputStartFrame = try region.map { try frame(for: $0.start.ticks) } ?? 0
        let outputEndFrame = try region.map { try frame(for: $0.end.ticks) }
            ?? scheduled.map(\.endFrame).max() ?? 0
        guard outputEndFrame >= outputStartFrame else { throw MusicModelError.invalidRenderConfiguration }
        let outputFrameCount = outputEndFrame - outputStartFrame
        guard outputFrameCount <= maximumFrameCount else { throw MusicModelError.renderBudgetExceeded }

        var synthesisOperations = 0
        for item in scheduled {
            let segmentStart = max(item.startFrame, outputStartFrame)
            let segmentEnd = min(item.endFrame, outputEndFrame)
            let frameCount = max(0, segmentEnd - segmentStart)
            let (itemOperations, itemOverflow) = frameCount.multipliedReportingOverflow(
                by: item.timbre.series.harmonics.count
            )
            let (total, totalOverflow) = synthesisOperations.addingReportingOverflow(itemOperations)
            guard !itemOverflow, !totalOverflow, total <= maximumSynthesisOperations else {
                throw MusicModelError.renderBudgetExceeded
            }
            synthesisOperations = total
        }

        return PreparedAudioSongRender(
            sampleRate: sampleRate, outputStartFrame: outputStartFrame,
            outputFrameCount: outputFrameCount, masterGain: masterGain,
            removeDC: removeDC,
            scheduledByStart: scheduled.sorted {
                $0.startFrame == $1.startFrame ? $0.sourceOrder < $1.sourceOrder : $0.startFrame < $1.startFrame
            }
        )
    }

    @concurrent
    static func renderPreparedCancellable(
        _ plan: PreparedAudioSongRender,
        progressIntervalFrames: Int,
        reportProgress: @Sendable (Int) -> Void
    ) async throws -> PCMBuffer {
        guard progressIntervalFrames > 0 else { throw MusicModelError.invalidRenderConfiguration }
        var mix = [Double](repeating: 0, count: plan.outputFrameCount)
        var cursor = AudioSongRenderCursor(notes: plan.scheduledByStart)
        var completedFrames = 0
        var lastReportedFrame = 0
        do {
            try Task.checkCancellation()
            while completedFrames < plan.outputFrameCount {
                let chunkLength = min(min(1_024, progressIntervalFrames), plan.outputFrameCount - completedFrames)
                let localRange = completedFrames..<(completedFrames + chunkLength)
                let absoluteStart = plan.outputStartFrame + localRange.lowerBound
                let absoluteEnd = plan.outputStartFrame + localRange.upperBound
                let absoluteRange = absoluteStart..<absoluteEnd
                let active = cursor.notes(overlapping: absoluteRange)
                mixSongChunk(plan: plan, absoluteFrameRange: absoluteRange, activeNotes: active, mix: &mix)
                completedFrames = localRange.upperBound
                if completedFrames - lastReportedFrame >= progressIntervalFrames
                    || completedFrames == plan.outputFrameCount {
                    reportProgress(completedFrames)
                    lastReportedFrame = completedFrames
                }
                await Task.yield()
                try Task.checkCancellation()
            }
        } catch is CancellationError {
            throw AudioRenderTaskError.cancelled(
                completedFrameCount: completedFrames,
                totalFrameCount: plan.outputFrameCount
            )
        }
        return try PCMBuffer(sampleRate: plan.sampleRate, samples: mix.map(Float.init))
    }

    private static func renderPrepared(_ plan: PreparedAudioSongRender) throws -> PCMBuffer {
        var mix = [Double](repeating: 0, count: plan.outputFrameCount)
        var cursor = AudioSongRenderCursor(notes: plan.scheduledByStart)
        var completedFrames = 0
        while completedFrames < plan.outputFrameCount {
            let chunkLength = min(1_024, plan.outputFrameCount - completedFrames)
            let localRange = completedFrames..<(completedFrames + chunkLength)
            let absoluteStart = plan.outputStartFrame + localRange.lowerBound
            let absoluteEnd = plan.outputStartFrame + localRange.upperBound
            let absoluteRange = absoluteStart..<absoluteEnd
            let active = cursor.notes(overlapping: absoluteRange)
            mixSongChunk(plan: plan, absoluteFrameRange: absoluteRange, activeNotes: active, mix: &mix)
            completedFrames = localRange.upperBound
        }
        return try PCMBuffer(sampleRate: plan.sampleRate, samples: mix.map(Float.init))
    }

    private static func mixSongChunk(
        plan: PreparedAudioSongRender,
        absoluteFrameRange: Range<Int>,
        activeNotes: [ScheduledAudioNote],
        mix: inout [Double]
    ) {
        for item in activeNotes {
            let segmentStart = max(item.startFrame, absoluteFrameRange.lowerBound)
            let segmentEnd = min(item.endFrame, absoluteFrameRange.upperBound)
            guard segmentEnd > segmentStart else { continue }
            let gateDuration = Double(item.gateEndFrame - item.startFrame) / Double(plan.sampleRate)
            let velocity = Double(item.note.velocity) / 127
            for frame in segmentStart..<segmentEnd {
                let localFrame = frame - item.startFrame
                let time = Double(localFrame) / Double(plan.sampleRate)
                let envelope = item.envelope.level(at: time, gateDuration: gateDuration)
                let phase = 2 * Double.pi * item.frequency * time
                let dc = plan.removeDC ? 0 : item.timbre.series.dc
                let wave = item.timbre.series.harmonics.reduce(dc) { partial, harmonic in
                    let angle = Double(harmonic.order) * phase
                    return partial + harmonic.cosine * cos(angle) + harmonic.sine * sin(angle)
                }
                mix[frame - plan.outputStartFrame] += wave * envelope * velocity * item.note.gain * plan.masterGain
            }
        }
    }
}
