import AudioCreation
import Foundation

public struct AudioRenderCacheKey: Hashable, Sendable {
    public struct TimbreBinding: Hashable, Sendable {
        public let id: AudioTimbreID
        public let timbre: AudioTimbre

        public init(id: AudioTimbreID, timbre: AudioTimbre) {
            self.id = id
            self.timbre = timbre
        }
    }

    public enum Operation: Hashable, Sendable {
        case harmonicSeries(
            series: FourierSeries,
            fundamentalFrequency: Double,
            initialPhase: Double,
            gain: Double,
            removeDC: Bool
        )
        case song(
            song: AudioSong,
            timbres: [TimbreBinding],
            region: LoopRegion?,
            masterGain: Double,
            removeDC: Bool
        )
        case track(
            track: AudioTrack,
            timbre: TimbreBinding,
            beatsPerMinute: Double,
            timeSignature: TimeSignature,
            region: LoopRegion?,
            masterGain: Double,
            removeDC: Bool
        )
    }

    public let operation: Operation
    public let sampleRate: Int
    public let maximumFrameCount: Int
    public let maximumScheduledNotes: Int
    public let maximumSynthesisOperations: Int

    public init(
        series: FourierSeries,
        fundamentalFrequency: Double,
        sampleRate: Int,
        frameCount: Int,
        maximumFrameCount: Int,
        initialPhase: Double = 0,
        gain: Double = 1,
        removeDC: Bool = true
    ) {
        operation = .harmonicSeries(
            series: series,
            fundamentalFrequency: fundamentalFrequency,
            initialPhase: initialPhase,
            gain: gain,
            removeDC: removeDC
        )
        self.sampleRate = sampleRate
        self.maximumFrameCount = maximumFrameCount
        maximumScheduledNotes = 0
        maximumSynthesisOperations = 0
        requestedFrameCount = frameCount
    }

    public init(
        song: AudioSong,
        timbres: [AudioTimbreID: AudioTimbre],
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumScheduledNotes: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true
    ) {
        operation = .song(
            song: song,
            timbres: timbres.map { TimbreBinding(id: $0.key, timbre: $0.value) }
                .sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString },
            region: region,
            masterGain: masterGain,
            removeDC: removeDC
        )
        self.sampleRate = sampleRate
        self.maximumFrameCount = maximumFrameCount
        self.maximumScheduledNotes = maximumScheduledNotes
        self.maximumSynthesisOperations = maximumSynthesisOperations
        requestedFrameCount = nil
    }

    public init(
        track: AudioTrack,
        timbre: AudioTimbre,
        beatsPerMinute: Double,
        timeSignature: TimeSignature = try! TimeSignature(numerator: 4, denominator: 4),
        sampleRate: Int,
        maximumFrameCount: Int,
        maximumSynthesisOperations: Int,
        region: LoopRegion? = nil,
        masterGain: Double = 1,
        removeDC: Bool = true
    ) {
        operation = .track(
            track: track,
            timbre: TimbreBinding(id: timbre.id, timbre: timbre),
            beatsPerMinute: beatsPerMinute,
            timeSignature: timeSignature,
            region: region,
            masterGain: masterGain,
            removeDC: removeDC
        )
        self.sampleRate = sampleRate
        self.maximumFrameCount = maximumFrameCount
        maximumScheduledNotes = track.notes.count
        self.maximumSynthesisOperations = maximumSynthesisOperations
        requestedFrameCount = nil
    }

    /// The exact frame count for a single-series request; song length is derived from its score.
    public let requestedFrameCount: Int?
}

public struct AudioRenderCacheCapacity: Equatable, Sendable {
    public let maximumEntryCount: Int
    public let maximumCachedFrameCount: Int

    public init(maximumEntryCount: Int, maximumCachedFrameCount: Int) throws {
        guard maximumEntryCount >= 0, maximumCachedFrameCount >= 0 else {
            throw AudioRenderCacheError.invalidCapacity
        }
        self.maximumEntryCount = maximumEntryCount
        self.maximumCachedFrameCount = maximumCachedFrameCount
    }
}

public enum AudioRenderCacheError: Error, Equatable, Sendable {
    case invalidCapacity
    case resultDoesNotMatchRequest
}

public enum AudioRenderCacheStoreResult: Equatable, Sendable {
    case stored
    case notStoredOverCapacity
}

public struct AudioRenderCacheStatistics: Equatable, Sendable {
    public let entryCount: Int
    public let cachedFrameCount: Int
    public let hitCount: UInt64
    public let missCount: UInt64
}

/// A bounded LRU cache of complete mono PCM results. It owns no capture, target, or playback permit.
public actor AudioRenderCache {
    private struct Entry: Sendable {
        let key: AudioRenderCacheKey
        let buffer: PCMBuffer
    }

    public let capacity: AudioRenderCacheCapacity
    private var entries: [Entry] = [] // most recently used first
    private var cachedFrameCount = 0
    private var hitCount: UInt64 = 0
    private var missCount: UInt64 = 0

    public init(capacity: AudioRenderCacheCapacity) {
        self.capacity = capacity
    }

    public func value(for key: AudioRenderCacheKey) -> PCMBuffer? {
        guard let index = entries.firstIndex(where: { $0.key == key }) else {
            missCount = incremented(missCount)
            return nil
        }
        let entry = entries.remove(at: index)
        entries.insert(entry, at: 0)
        hitCount = incremented(hitCount)
        return entry.buffer
    }

    /// Reuses an exact-key hit or renders and stores a complete result on a miss.
    /// The supplied operation must use the same immutable request represented by `key`.
    /// Cancellation and failures are forwarded from the operation and never insert a value.
    public func renderOrReuse(
        for key: AudioRenderCacheKey,
        render: @Sendable () async throws -> PCMBuffer
    ) async throws -> PCMBuffer {
        if let cached = value(for: key) { return cached }
        let rendered = try await render()
        try Task.checkCancellation()
        _ = try store(rendered, for: key)
        return rendered
    }

    /// Stores a complete render result. Failed/cancelled jobs have no PCM value to insert.
    @discardableResult
    public func store(_ buffer: PCMBuffer, for key: AudioRenderCacheKey) throws -> AudioRenderCacheStoreResult {
        guard buffer.sampleRate == key.sampleRate,
              buffer.frameCount <= key.maximumFrameCount,
              key.requestedFrameCount.map({ $0 == buffer.frameCount }) ?? true else {
            throw AudioRenderCacheError.resultDoesNotMatchRequest
        }
        guard capacity.maximumEntryCount > 0,
              buffer.frameCount <= capacity.maximumCachedFrameCount else {
            return .notStoredOverCapacity
        }

        _ = removeEntry(for: key)
        while entries.count >= capacity.maximumEntryCount
            || cachedFrameCount > capacity.maximumCachedFrameCount - buffer.frameCount {
            guard let removed = entries.popLast() else { break }
            cachedFrameCount -= removed.buffer.frameCount
        }
        entries.insert(Entry(key: key, buffer: buffer), at: 0)
        cachedFrameCount += buffer.frameCount
        return .stored
    }

    @discardableResult
    public func invalidate(_ key: AudioRenderCacheKey) -> Bool {
        removeEntry(for: key)
    }

    public func invalidateAll() {
        entries.removeAll(keepingCapacity: false)
        cachedFrameCount = 0
    }

    public func statistics() -> AudioRenderCacheStatistics {
        AudioRenderCacheStatistics(
            entryCount: entries.count,
            cachedFrameCount: cachedFrameCount,
            hitCount: hitCount,
            missCount: missCount
        )
    }

    private func removeEntry(for key: AudioRenderCacheKey) -> Bool {
        guard let index = entries.firstIndex(where: { $0.key == key }) else { return false }
        let removed = entries.remove(at: index)
        cachedFrameCount -= removed.buffer.frameCount
        return true
    }

    private func incremented(_ value: UInt64) -> UInt64 {
        value == .max ? value : value + 1
    }
}
