import Foundation

public struct AudioTimbreID: Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

public struct AudioTrackID: Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

public struct AudioNoteID: Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

public struct AudioSongID: Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

/// Musical position in integer ticks. This is independent of PCM frames.
public struct MusicalTime: Hashable, Codable, Comparable, Sendable {
    public static let ticksPerQuarterNote: Int64 = 960
    public let ticks: Int64

    public init(ticks: Int64) throws {
        guard ticks >= 0 else { throw MusicModelError.negativeMusicalTime }
        self.ticks = ticks
    }

    private enum CodingKeys: String, CodingKey { case ticks }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(ticks: values.decode(Int64.self, forKey: .ticks))
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.ticks < rhs.ticks }
}

public struct TimeSignature: Hashable, Codable, Sendable {
    public let numerator: Int
    public let denominator: Int

    public init(numerator: Int, denominator: Int) throws {
        guard numerator > 0, denominator > 0, denominator.nonzeroBitCount == 1 else {
            throw MusicModelError.invalidTimeSignature
        }
        self.numerator = numerator
        self.denominator = denominator
    }

    private enum CodingKeys: String, CodingKey { case numerator, denominator }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(numerator: values.decode(Int.self, forKey: .numerator),
                      denominator: values.decode(Int.self, forKey: .denominator))
    }
}

/// Equal-tempered pitch conversion with an explicit reference note and frequency.
public struct PitchTuning: Hashable, Codable, Sendable {
    public let referenceMIDINote: Int
    public let referenceFrequencyHz: Double

    public init(referenceMIDINote: Int = 69, referenceFrequencyHz: Double = 440) throws {
        guard (0...127).contains(referenceMIDINote), referenceFrequencyHz.isFinite,
              referenceFrequencyHz > 0 else { throw MusicModelError.invalidTuning }
        self.referenceMIDINote = referenceMIDINote
        self.referenceFrequencyHz = referenceFrequencyHz
    }

    public func frequency(for midiNote: Int) throws -> Double {
        guard (0...127).contains(midiNote) else { throw MusicModelError.invalidPitch(midiNote) }
        let frequency = referenceFrequencyHz * pow(2, Double(midiNote - referenceMIDINote) / 12)
        guard frequency.isFinite, frequency > 0 else { throw MusicModelError.invalidTuning }
        return frequency
    }

    private enum CodingKeys: String, CodingKey { case referenceMIDINote, referenceFrequencyHz }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(referenceMIDINote: values.decode(Int.self, forKey: .referenceMIDINote),
                      referenceFrequencyHz: values.decode(Double.self, forKey: .referenceFrequencyHz))
    }
}

/// Amplitude envelope times are seconds; they are not score beats or PCM frames.
public struct ADSREnvelope: Hashable, Codable, Sendable {
    public let attackSeconds: Double
    public let decaySeconds: Double
    public let sustainLevel: Double
    public let releaseSeconds: Double

    public init(attackSeconds: Double, decaySeconds: Double, sustainLevel: Double, releaseSeconds: Double) throws {
        guard attackSeconds.isFinite, attackSeconds >= 0,
              decaySeconds.isFinite, decaySeconds >= 0,
              sustainLevel.isFinite, (0...1).contains(sustainLevel),
              releaseSeconds.isFinite, releaseSeconds >= 0 else { throw MusicModelError.invalidEnvelope }
        self.attackSeconds = attackSeconds
        self.decaySeconds = decaySeconds
        self.sustainLevel = sustainLevel
        self.releaseSeconds = releaseSeconds
    }

    public static let flat: Self = try! Self(attackSeconds: 0, decaySeconds: 0, sustainLevel: 1, releaseSeconds: 0)

    func level(at time: Double, gateDuration: Double) -> Double {
        let heldTime = min(time, gateDuration)
        let gateLevel: Double
        if attackSeconds > 0, heldTime < attackSeconds {
            gateLevel = heldTime / attackSeconds
        } else if decaySeconds > 0, heldTime < attackSeconds + decaySeconds {
            let progress = (heldTime - attackSeconds) / decaySeconds
            gateLevel = 1 + (sustainLevel - 1) * progress
        } else {
            gateLevel = sustainLevel
        }

        guard time > gateDuration else { return gateLevel }
        guard releaseSeconds > 0 else { return 0 }
        return gateLevel * max(0, 1 - (time - gateDuration) / releaseSeconds)
    }

    private enum CodingKeys: String, CodingKey { case attackSeconds, decaySeconds, sustainLevel, releaseSeconds }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(attackSeconds: values.decode(Double.self, forKey: .attackSeconds),
                      decaySeconds: values.decode(Double.self, forKey: .decaySeconds),
                      sustainLevel: values.decode(Double.self, forKey: .sustainLevel),
                      releaseSeconds: values.decode(Double.self, forKey: .releaseSeconds))
    }
}

public enum AudioTimbreOrigin: String, Hashable, Codable, Sendable {
    case builtInPreset
    case userDefined
}

public struct AudioTimbre: Hashable, Codable, Sendable {
    public let id: AudioTimbreID
    public let name: String
    public let series: FourierSeries
    public let tuning: PitchTuning
    public let envelope: ADSREnvelope
    public let origin: AudioTimbreOrigin

    public init(
        id: AudioTimbreID = AudioTimbreID(),
        name: String,
        series: FourierSeries,
        tuning: PitchTuning = try! PitchTuning(),
        envelope: ADSREnvelope = .flat,
        origin: AudioTimbreOrigin = .userDefined
    ) throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MusicModelError.emptyTimbreName
        }
        self.id = id
        self.name = name
        self.series = series
        self.tuning = tuning
        self.envelope = envelope
        self.origin = origin
    }

    private enum CodingKeys: String, CodingKey { case id, name, series, tuning, envelope, origin }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: values.decode(AudioTimbreID.self, forKey: .id),
                      name: values.decode(String.self, forKey: .name),
                      series: values.decode(FourierSeries.self, forKey: .series),
                      tuning: values.decode(PitchTuning.self, forKey: .tuning),
                      envelope: values.decode(ADSREnvelope.self, forKey: .envelope),
                      origin: values.decode(AudioTimbreOrigin.self, forKey: .origin))
    }

    public func renaming(to name: String) throws -> Self {
        try Self(id: id, name: name, series: series, tuning: tuning, envelope: envelope, origin: origin)
    }

    public func replacing(series: FourierSeries) throws -> Self {
        try Self(id: id, name: name, series: series, tuning: tuning, envelope: envelope, origin: origin)
    }

    public func replacing(tuning: PitchTuning) throws -> Self {
        try Self(id: id, name: name, series: series, tuning: tuning, envelope: envelope, origin: origin)
    }

    public func replacing(envelope: ADSREnvelope) throws -> Self {
        try Self(id: id, name: name, series: series, tuning: tuning, envelope: envelope, origin: origin)
    }

    public func copy(as newID: AudioTimbreID = AudioTimbreID(), named name: String? = nil) throws -> Self {
        try Self(id: newID, name: name ?? self.name, series: series, tuning: tuning,
                 envelope: envelope, origin: .userDefined)
    }
}

public struct AudioNote: Hashable, Codable, Sendable {
    public let id: AudioNoteID
    public let midiPitch: Int
    public let start: MusicalTime
    public let durationTicks: Int64
    public let velocity: Int
    /// Additional linear level applied after the MIDI-style velocity scale.
    public let gain: Double
    /// A note-local envelope. `nil` uses the track's referenced timbre envelope.
    public let envelopeOverride: ADSREnvelope?

    public init(
        id: AudioNoteID = AudioNoteID(),
        midiPitch: Int,
        start: MusicalTime,
        durationTicks: Int64,
        velocity: Int = 100,
        gain: Double = 1,
        envelopeOverride: ADSREnvelope? = nil
    ) throws {
        guard (0...127).contains(midiPitch) else { throw MusicModelError.invalidPitch(midiPitch) }
        guard durationTicks > 0, start.ticks <= Int64.max - durationTicks else {
            throw MusicModelError.invalidNoteDuration
        }
        guard (0...127).contains(velocity) else { throw MusicModelError.invalidVelocity(velocity) }
        guard gain.isFinite, gain >= 0 else { throw MusicModelError.invalidNoteGain }
        self.id = id
        self.midiPitch = midiPitch
        self.start = start
        self.durationTicks = durationTicks
        self.velocity = velocity
        self.gain = gain
        self.envelopeOverride = envelopeOverride
    }

    public var end: MusicalTime { try! MusicalTime(ticks: start.ticks + durationTicks) }

    private enum CodingKeys: String, CodingKey {
        case id, midiPitch, start, durationTicks, velocity, gain, envelopeOverride
    }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: values.decode(AudioNoteID.self, forKey: .id),
                      midiPitch: values.decode(Int.self, forKey: .midiPitch),
                      start: values.decode(MusicalTime.self, forKey: .start),
                      durationTicks: values.decode(Int64.self, forKey: .durationTicks),
                      velocity: values.decode(Int.self, forKey: .velocity),
                      gain: values.decodeIfPresent(Double.self, forKey: .gain) ?? 1,
                      envelopeOverride: values.decodeIfPresent(ADSREnvelope.self, forKey: .envelopeOverride))
    }

    public func moving(to start: MusicalTime) throws -> Self {
        try Self(
            id: id, midiPitch: midiPitch, start: start, durationTicks: durationTicks,
            velocity: velocity, gain: gain, envelopeOverride: envelopeOverride
        )
    }

    public func changingPitch(to midiPitch: Int) throws -> Self {
        try Self(
            id: id, midiPitch: midiPitch, start: start, durationTicks: durationTicks,
            velocity: velocity, gain: gain, envelopeOverride: envelopeOverride
        )
    }

    public func changingDuration(to durationTicks: Int64) throws -> Self {
        try Self(
            id: id, midiPitch: midiPitch, start: start, durationTicks: durationTicks,
            velocity: velocity, gain: gain, envelopeOverride: envelopeOverride
        )
    }

    public func changingVelocity(to velocity: Int) throws -> Self {
        try Self(
            id: id, midiPitch: midiPitch, start: start, durationTicks: durationTicks,
            velocity: velocity, gain: gain, envelopeOverride: envelopeOverride
        )
    }

    /// Returns this note with the same identity and an updated linear gain.
    public func changingGain(to gain: Double) throws -> Self {
        try Self(
            id: id, midiPitch: midiPitch, start: start, durationTicks: durationTicks,
            velocity: velocity, gain: gain, envelopeOverride: envelopeOverride
        )
    }

    /// Returns this note with the same identity and envelope override.
    /// Pass `nil` to inherit the referenced timbre's envelope again.
    public func changingEnvelopeOverride(to envelope: ADSREnvelope?) throws -> Self {
        try Self(
            id: id, midiPitch: midiPitch, start: start, durationTicks: durationTicks,
            velocity: velocity, gain: gain, envelopeOverride: envelope
        )
    }

    public func copy(as newID: AudioNoteID = AudioNoteID()) throws -> Self {
        try Self(
            id: newID, midiPitch: midiPitch, start: start, durationTicks: durationTicks,
            velocity: velocity, gain: gain, envelopeOverride: envelopeOverride
        )
    }
}

public struct AudioTrack: Hashable, Codable, Sendable {
    public let id: AudioTrackID
    public let name: String
    public let timbreID: AudioTimbreID
    public let notes: [AudioNote]

    public init(id: AudioTrackID = AudioTrackID(), name: String, timbreID: AudioTimbreID, notes: [AudioNote]) throws {
        guard Set(notes.map(\.id)).count == notes.count else { throw MusicModelError.duplicateNoteIdentity }
        self.id = id
        self.name = name
        self.timbreID = timbreID
        self.notes = notes
    }

    private enum CodingKeys: String, CodingKey { case id, name, timbreID, notes }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: values.decode(AudioTrackID.self, forKey: .id),
                      name: values.decode(String.self, forKey: .name),
                      timbreID: values.decode(AudioTimbreID.self, forKey: .timbreID),
                      notes: values.decode([AudioNote].self, forKey: .notes))
    }

    public func inserting(_ note: AudioNote) throws -> Self {
        try Self(id: id, name: name, timbreID: timbreID, notes: notes + [note])
    }

    public func renaming(to name: String) throws -> Self {
        try Self(id: id, name: name, timbreID: timbreID, notes: notes)
    }

    /// Copies this track with fresh track and note identities while retaining its timbre reference.
    public func copy(as newID: AudioTrackID = AudioTrackID()) throws -> Self {
        try Self(
            id: newID,
            name: name,
            timbreID: timbreID,
            notes: try notes.map { try $0.copy() }
        )
    }

    public func changingTimbre(to timbreID: AudioTimbreID) throws -> Self {
        try Self(id: id, name: name, timbreID: timbreID, notes: notes)
    }

    public func replacingNote(id noteID: AudioNoteID, with note: AudioNote) throws -> Self {
        guard note.id == noteID, let index = notes.firstIndex(where: { $0.id == noteID }) else {
            throw MusicModelError.noteNotFound(noteID)
        }
        var updated = notes
        updated[index] = note
        return try Self(id: id, name: name, timbreID: timbreID, notes: updated)
    }

    public func removingNote(id noteID: AudioNoteID) throws -> Self {
        guard notes.contains(where: { $0.id == noteID }) else { throw MusicModelError.noteNotFound(noteID) }
        return try Self(id: id, name: name, timbreID: timbreID, notes: notes.filter { $0.id != noteID })
    }

    public func copyingNote(id noteID: AudioNoteID, as newID: AudioNoteID = AudioNoteID()) throws -> Self {
        guard let note = notes.first(where: { $0.id == noteID }) else { throw MusicModelError.noteNotFound(noteID) }
        return try inserting(note.copy(as: newID))
    }
}

public struct LoopRegion: Hashable, Codable, Sendable {
    public let start: MusicalTime
    public let end: MusicalTime

    public init(start: MusicalTime, end: MusicalTime) throws {
        guard end > start else { throw MusicModelError.invalidLoopRegion }
        self.start = start
        self.end = end
    }

    private enum CodingKeys: String, CodingKey { case start, end }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(start: values.decode(MusicalTime.self, forKey: .start),
                      end: values.decode(MusicalTime.self, forKey: .end))
    }
}

public struct AudioSong: Hashable, Codable, Sendable {
    public let id: AudioSongID
    public let title: String
    public let beatsPerMinute: Double
    public let timeSignature: TimeSignature
    public let tracks: [AudioTrack]
    public let loopRegion: LoopRegion?

    public init(
        id: AudioSongID = AudioSongID(),
        title: String,
        beatsPerMinute: Double,
        timeSignature: TimeSignature = try! TimeSignature(numerator: 4, denominator: 4),
        tracks: [AudioTrack],
        loopRegion: LoopRegion? = nil
    ) throws {
        guard beatsPerMinute.isFinite, beatsPerMinute > 0 else { throw MusicModelError.invalidTempo }
        guard Set(tracks.map(\.id)).count == tracks.count else { throw MusicModelError.duplicateTrackIdentity }
        self.id = id
        self.title = title
        self.beatsPerMinute = beatsPerMinute
        self.timeSignature = timeSignature
        self.tracks = tracks
        self.loopRegion = loopRegion
    }

    private enum CodingKeys: String, CodingKey { case id, title, beatsPerMinute, timeSignature, tracks, loopRegion }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: values.decode(AudioSongID.self, forKey: .id),
                      title: values.decode(String.self, forKey: .title),
                      beatsPerMinute: values.decode(Double.self, forKey: .beatsPerMinute),
                      timeSignature: values.decode(TimeSignature.self, forKey: .timeSignature),
                      tracks: values.decode([AudioTrack].self, forKey: .tracks),
                      loopRegion: values.decodeIfPresent(LoopRegion.self, forKey: .loopRegion))
    }

    public func insertingTrack(_ track: AudioTrack) throws -> Self {
        try Self(id: id, title: title, beatsPerMinute: beatsPerMinute,
                 timeSignature: timeSignature, tracks: tracks + [track], loopRegion: loopRegion)
    }

    public func replacingTrack(id trackID: AudioTrackID, with track: AudioTrack) throws -> Self {
        guard track.id == trackID, let index = tracks.firstIndex(where: { $0.id == trackID }) else {
            throw MusicModelError.trackNotFound(trackID)
        }
        var updated = tracks
        updated[index] = track
        return try Self(id: id, title: title, beatsPerMinute: beatsPerMinute,
                        timeSignature: timeSignature, tracks: updated, loopRegion: loopRegion)
    }

    public func removingTrack(id trackID: AudioTrackID) throws -> Self {
        guard tracks.contains(where: { $0.id == trackID }) else { throw MusicModelError.trackNotFound(trackID) }
        return try Self(id: id, title: title, beatsPerMinute: beatsPerMinute,
                        timeSignature: timeSignature, tracks: tracks.filter { $0.id != trackID },
                        loopRegion: loopRegion)
    }

    /// Moves a track to its final zero-based position while preserving every track identity.
    public func movingTrack(id trackID: AudioTrackID, to index: Int) throws -> Self {
        guard let currentIndex = tracks.firstIndex(where: { $0.id == trackID }) else {
            throw MusicModelError.trackNotFound(trackID)
        }
        guard tracks.indices.contains(index) else { throw MusicModelError.invalidTrackIndex(index) }
        var updated = tracks
        let track = updated.remove(at: currentIndex)
        updated.insert(track, at: index)
        return try Self(
            id: id, title: title, beatsPerMinute: beatsPerMinute,
            timeSignature: timeSignature, tracks: updated, loopRegion: loopRegion
        )
    }

    /// Reorders all tracks using an exact permutation of their stable IDs.
    public func reorderingTracks(as trackIDs: [AudioTrackID]) throws -> Self {
        guard trackIDs.count == tracks.count,
              Set(trackIDs) == Set(tracks.map(\.id)) else {
            throw MusicModelError.trackOrderMismatch
        }
        let byID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        let reordered = trackIDs.compactMap { byID[$0] }
        return try Self(
            id: id, title: title, beatsPerMinute: beatsPerMinute,
            timeSignature: timeSignature, tracks: reordered, loopRegion: loopRegion
        )
    }

    public func renaming(to title: String) throws -> Self {
        try Self(id: id, title: title, beatsPerMinute: beatsPerMinute,
                 timeSignature: timeSignature, tracks: tracks, loopRegion: loopRegion)
    }

    /// Copies a composition with fresh song, track, and note identities while retaining timbre references.
    public func copy(as newID: AudioSongID = AudioSongID(), title newTitle: String? = nil) throws -> Self {
        try Self(
            id: newID,
            title: newTitle ?? title,
            beatsPerMinute: beatsPerMinute,
            timeSignature: timeSignature,
            tracks: try tracks.map { try $0.copy() },
            loopRegion: loopRegion
        )
    }

    public func changingTempo(to beatsPerMinute: Double) throws -> Self {
        try Self(id: id, title: title, beatsPerMinute: beatsPerMinute,
                 timeSignature: timeSignature, tracks: tracks, loopRegion: loopRegion)
    }

    public func changingTimeSignature(to timeSignature: TimeSignature) throws -> Self {
        try Self(id: id, title: title, beatsPerMinute: beatsPerMinute,
                 timeSignature: timeSignature, tracks: tracks, loopRegion: loopRegion)
    }

    public func changingLoopRegion(to loopRegion: LoopRegion?) throws -> Self {
        try Self(id: id, title: title, beatsPerMinute: beatsPerMinute,
                 timeSignature: timeSignature, tracks: tracks, loopRegion: loopRegion)
    }
}

public enum MusicModelError: Error, Equatable, Sendable {
    case negativeMusicalTime
    case invalidTimeSignature
    case invalidTuning
    case invalidPitch(Int)
    case invalidEnvelope
    case emptyTimbreName
    case invalidNoteDuration
    case invalidVelocity(Int)
    case invalidNoteGain
    case duplicateNoteIdentity
    case duplicateTrackIdentity
    case invalidTrackIndex(Int)
    case trackOrderMismatch
    case invalidLoopRegion
    case invalidTempo
    case missingTimbre(AudioTimbreID)
    case noteNotFound(AudioNoteID)
    case trackNotFound(AudioTrackID)
    case invalidRenderConfiguration
    case renderBudgetExceeded
    case timeResolutionTooCoarse(AudioNoteID)
}
