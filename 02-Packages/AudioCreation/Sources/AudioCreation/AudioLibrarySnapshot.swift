import Foundation

/// Codable, versioned value snapshot suitable for the host's persistence layer.
/// This type performs no file I/O; Document/Persistence remains the storage owner.
public struct AudioLibrarySnapshot: Hashable, Codable, Sendable {
    public static let currentSchemaVersion = 1
    public let timbres: [AudioTimbre]
    public let songs: [AudioSong]

    public init(timbres: [AudioTimbre], songs: [AudioSong]) throws {
        guard Set(timbres.map(\.id)).count == timbres.count else { throw AudioLibraryError.duplicateTimbreIdentity }
        guard Set(songs.map(\.id)).count == songs.count else { throw AudioLibraryError.duplicateSongIdentity }
        let timbreIDs = Set(timbres.map(\.id))
        for song in songs {
            for track in song.tracks where !timbreIDs.contains(track.timbreID) {
                throw AudioLibraryError.missingTimbre(track.timbreID)
            }
        }
        self.timbres = timbres
        self.songs = songs
    }

    public func timbre(id: AudioTimbreID) -> AudioTimbre? { timbres.first { $0.id == id } }
    public func song(id: AudioSongID) -> AudioSong? { songs.first { $0.id == id } }

    /// Creates an independent value copy with fresh timbre/song/track/note identities.
    /// Tracks are remapped to the copied timbres, so edits to the copy do not alter source identity links.
    public func independentCopy() throws -> Self {
        let timbreCopies = try timbres.map { ($0.id, try $0.copy()) }
        let copiedTimbreIDs = Dictionary(uniqueKeysWithValues: timbreCopies.map { ($0.0, $0.1.id) })
        let copiedSongs = try songs.map { song -> AudioSong in
            let songCopy = try song.copy()
            let copiedTracks = try songCopy.tracks.map { track -> AudioTrack in
                guard let copiedTimbreID = copiedTimbreIDs[track.timbreID] else {
                    throw AudioLibraryError.missingTimbre(track.timbreID)
                }
                return try track.changingTimbre(to: copiedTimbreID)
            }
            return try AudioSong(
                id: songCopy.id,
                title: songCopy.title,
                beatsPerMinute: songCopy.beatsPerMinute,
                timeSignature: songCopy.timeSignature,
                tracks: copiedTracks,
                loopRegion: songCopy.loopRegion
            )
        }
        return try Self(timbres: timbreCopies.map { $0.1 }, songs: copiedSongs)
    }

    public func addingTimbre(_ timbre: AudioTimbre) throws -> Self {
        try Self(timbres: timbres + [timbre], songs: songs)
    }

    public func replacingTimbre(id: AudioTimbreID, with timbre: AudioTimbre) throws -> Self {
        guard timbre.id == id, let index = timbres.firstIndex(where: { $0.id == id }) else {
            throw AudioLibraryError.timbreNotFound(id)
        }
        var updated = timbres
        updated[index] = timbre
        return try Self(timbres: updated, songs: songs)
    }

    public func removingTimbre(id: AudioTimbreID) throws -> Self {
        guard timbres.contains(where: { $0.id == id }) else { throw AudioLibraryError.timbreNotFound(id) }
        guard !songs.contains(where: { song in song.tracks.contains(where: { $0.timbreID == id }) }) else {
            throw AudioLibraryError.timbreInUse(id)
        }
        return try Self(timbres: timbres.filter { $0.id != id }, songs: songs)
    }

    public func addingSong(_ song: AudioSong) throws -> Self {
        try Self(timbres: timbres, songs: songs + [song])
    }

    public func replacingSong(id: AudioSongID, with song: AudioSong) throws -> Self {
        guard song.id == id, let index = songs.firstIndex(where: { $0.id == id }) else {
            throw AudioLibraryError.songNotFound(id)
        }
        var updated = songs
        updated[index] = song
        return try Self(timbres: timbres, songs: updated)
    }

    public func removingSong(id: AudioSongID) throws -> Self {
        guard songs.contains(where: { $0.id == id }) else { throw AudioLibraryError.songNotFound(id) }
        return try Self(timbres: timbres, songs: songs.filter { $0.id != id })
    }

    public func encodedData() throws -> Data {
        try JSONEncoder().encode(self)
    }

    public static func decode(_ data: Data) throws -> Self {
        try JSONDecoder().decode(Self.self, from: data)
    }

    private enum CodingKeys: String, CodingKey { case schemaVersion, timbres, songs }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let version = try values.decode(Int.self, forKey: .schemaVersion)
        guard version == Self.currentSchemaVersion else { throw AudioLibraryError.unsupportedSchemaVersion(version) }
        try self.init(timbres: values.decode([AudioTimbre].self, forKey: .timbres),
                      songs: values.decode([AudioSong].self, forKey: .songs))
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(Self.currentSchemaVersion, forKey: .schemaVersion)
        try values.encode(timbres, forKey: .timbres)
        try values.encode(songs, forKey: .songs)
    }
}

public enum AudioLibraryError: Error, Equatable, Sendable {
    case duplicateTimbreIdentity
    case duplicateSongIdentity
    case missingTimbre(AudioTimbreID)
    case unsupportedSchemaVersion(Int)
    case timbreNotFound(AudioTimbreID)
    case songNotFound(AudioSongID)
    case timbreInUse(AudioTimbreID)
}
