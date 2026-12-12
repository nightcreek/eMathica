import Foundation
import Formula

public struct NotebookStrokePoint: Hashable, Codable, Sendable {
    public let x: Double
    public let y: Double
    public let timestamp: TimeInterval
    public let pressure: Double?

    public init(x: Double, y: Double, timestamp: TimeInterval, pressure: Double? = nil) throws {
        guard x.isFinite, y.isFinite, timestamp.isFinite, timestamp >= 0,
              pressure.map({ $0.isFinite && (0...1).contains($0) }) ?? true else {
            throw NotebookHandwritingError.invalidPoint
        }
        self.x = x
        self.y = y
        self.timestamp = timestamp
        self.pressure = pressure
    }

    fileprivate func validate() throws {
        guard x.isFinite, y.isFinite, timestamp.isFinite, timestamp >= 0,
              pressure.map({ $0.isFinite && (0...1).contains($0) }) ?? true else {
            throw NotebookHandwritingError.invalidPoint
        }
    }

    private enum CodingKeys: String, CodingKey { case x, y, timestamp, pressure }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            x: values.decode(Double.self, forKey: .x),
            y: values.decode(Double.self, forKey: .y),
            timestamp: values.decode(TimeInterval.self, forKey: .timestamp),
            pressure: values.decodeIfPresent(Double.self, forKey: .pressure)
        )
    }
}

public struct NotebookStroke: Hashable, Codable, Sendable {
    public let id: UUID
    public let points: [NotebookStrokePoint]

    public init(id: UUID = UUID(), points: [NotebookStrokePoint]) throws {
        guard !points.isEmpty,
              zip(points, points.dropFirst()).allSatisfy({ $0.timestamp <= $1.timestamp }) else {
            throw NotebookHandwritingError.invalidStroke
        }
        self.id = id
        self.points = points
    }

    fileprivate func validate() throws {
        guard !points.isEmpty,
              zip(points, points.dropFirst()).allSatisfy({ $0.timestamp <= $1.timestamp }) else {
            throw NotebookHandwritingError.invalidStroke
        }
        for point in points { try point.validate() }
    }

    private enum CodingKeys: String, CodingKey { case id, points }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: values.decode(UUID.self, forKey: .id),
            points: values.decode([NotebookStrokePoint].self, forKey: .points)
        )
    }
}

/// Raw handwriting remains independently serializable and is not replaced by recognition output.
public struct NotebookHandwritingSample: Hashable, Codable, Sendable {
    public static let maximumStrokes = 100_000
    public let id: UUID
    public let strokes: [NotebookStroke]
    public let coordinateSpace: String

    public init(id: UUID = UUID(), strokes: [NotebookStroke], coordinateSpace: String) throws {
        guard !coordinateSpace.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              strokes.count <= Self.maximumStrokes,
              Set(strokes.map(\.id)).count == strokes.count else {
            throw NotebookHandwritingError.invalidSample
        }
        self.id = id
        self.strokes = strokes
        self.coordinateSpace = coordinateSpace
    }

    fileprivate func validate() throws {
        guard !coordinateSpace.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              strokes.count <= Self.maximumStrokes,
              Set(strokes.map(\.id)).count == strokes.count else {
            throw NotebookHandwritingError.invalidSample
        }
        for stroke in strokes { try stroke.validate() }
    }

    private enum CodingKeys: String, CodingKey { case id, strokes, coordinateSpace }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: values.decode(UUID.self, forKey: .id),
            strokes: values.decode([NotebookStroke].self, forKey: .strokes),
            coordinateSpace: values.decode(String.self, forKey: .coordinateSpace)
        )
    }
}

public enum NotebookHandwritingError: Error, Equatable, Sendable {
    case invalidPoint
    case invalidStroke
    case invalidSample
    case invalidRequest
    case confirmationCandidateMismatch
    case invalidConfirmation
}

public enum NotebookRecognitionCapability: Hashable, Codable, Sendable {
    case available(providerID: String, modelVersion: String, supportedLanguages: Set<String>)
    case unavailable(reason: String)
}

public struct NotebookRecognitionRequest: Hashable, Codable, Sendable {
    public let id: UUID
    public let sample: NotebookHandwritingSample
    public let languageHint: String?

    public init(id: UUID = UUID(), sample: NotebookHandwritingSample, languageHint: String? = nil) {
        self.id = id
        self.sample = sample
        self.languageHint = languageHint
    }
}

public struct NotebookRecognitionCandidate: Hashable, Codable, Sendable {
    public let id: UUID
    /// Candidate source text only. Expr parsing and Document commits remain downstream.
    public let expressionSource: String
    /// Optional Formula-owned structure from a provider that can emit the existing notation model.
    /// It is still only a candidate and must be explicitly confirmed before downstream use.
    public let formula: Formula?
    public let confidence: Double?
    public let metadata: [String: String]

    public init(
        id: UUID = UUID(),
        expressionSource: String,
        confidence: Double? = nil,
        metadata: [String: String] = [:],
        formula: Formula? = nil
    ) throws {
        guard !expressionSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              confidence.map({ $0.isFinite && (0...1).contains($0) }) ?? true else {
            throw NotebookHandwritingError.invalidRequest
        }
        self.id = id
        self.expressionSource = expressionSource
        self.formula = formula
        self.confidence = confidence
        self.metadata = metadata
    }

    fileprivate func validate() throws {
        guard !expressionSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              confidence.map({ $0.isFinite && (0...1).contains($0) }) ?? true else {
            throw NotebookHandwritingError.invalidRequest
        }
    }

    private enum CodingKeys: String, CodingKey { case id, expressionSource, formula, confidence, metadata }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: values.decode(UUID.self, forKey: .id),
            expressionSource: values.decode(String.self, forKey: .expressionSource),
            confidence: values.decodeIfPresent(Double.self, forKey: .confidence),
            metadata: values.decode([String: String].self, forKey: .metadata),
            formula: values.decodeIfPresent(Formula.self, forKey: .formula)
        )
    }
}

/// A separate user-action record. The frontend should create this only after explicit candidate acceptance.
public struct NotebookRecognitionConfirmation: Hashable, Sendable {
    public let candidateID: UUID
    public let confirmedAt: Date

    public init(candidateID: UUID, confirmedAt: Date = Date()) {
        self.candidateID = candidateID
        self.confirmedAt = confirmedAt
    }
}

/// Typed source suitable for handing to a host's existing Formula/Expr input route after confirmation.
public struct NotebookConfirmedExpressionSource: Hashable, Sendable {
    public let candidateID: UUID
    public let expressionSource: String
    public let formula: Formula?
    public let confirmedAt: Date

    public init(candidate: NotebookRecognitionCandidate, confirmation: NotebookRecognitionConfirmation) throws {
        guard candidate.id == confirmation.candidateID else {
            throw NotebookHandwritingError.confirmationCandidateMismatch
        }
        guard confirmation.confirmedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw NotebookHandwritingError.invalidConfirmation
        }
        try candidate.validate()
        self.candidateID = candidate.id
        self.expressionSource = candidate.expressionSource
        formula = candidate.formula
        self.confirmedAt = confirmation.confirmedAt
    }
}

public enum NotebookRecognitionTaskState: Hashable, Codable, Sendable {
    case queued
    case running(progress: Double?)
    case completed([NotebookRecognitionCandidate])
    case unavailable(String)
    case failed(code: String, message: String)
    case cancelled
}

public struct NotebookRecognitionEvent: Hashable, Sendable {
    public let requestID: UUID
    public let state: NotebookRecognitionTaskState

    public init(requestID: UUID, state: NotebookRecognitionTaskState) {
        self.requestID = requestID
        self.state = state
    }
}

/// Provider boundary only. A missing model must return `.unavailable`; no fallback recognizer is implied.
public protocol NotebookHandwritingRecognitionProvider: Sendable {
    var capability: NotebookRecognitionCapability { get }
    func recognize(_ request: NotebookRecognitionRequest) async -> NotebookRecognitionTaskState
    func events(for requestID: UUID) -> AsyncStream<NotebookRecognitionEvent>
    func cancel(requestID: UUID) async
}

public struct NotebookUnavailableRecognitionProvider: NotebookHandwritingRecognitionProvider {
    public let capability: NotebookRecognitionCapability

    public init(reason: String = "No recognition model is installed.") {
        capability = .unavailable(reason: reason)
    }

    public func recognize(_ request: NotebookRecognitionRequest) async -> NotebookRecognitionTaskState {
        if case .unavailable(let reason) = capability { return .unavailable(reason) }
        return .unavailable("No recognition model is installed.")
    }

    public func events(for requestID: UUID) -> AsyncStream<NotebookRecognitionEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: NotebookRecognitionEvent.self)
        if case .unavailable(let reason) = capability {
            continuation.yield(NotebookRecognitionEvent(requestID: requestID, state: .unavailable(reason)))
        }
        continuation.finish()
        return stream
    }

    public func cancel(requestID: UUID) async {}
}

public enum NotebookHandwritingArchiveError: Error, Equatable, Sendable {
    case resourceLimitExceeded
    case unsupportedVersion(Int)
    case malformedArchive
}

/// Versioned codec for raw strokes. It is independent of recognition output and workspace saves.
public enum NotebookHandwritingArchive {
    public static let currentVersion = 1
    public static let maximumArchiveBytes = 32 * 1024 * 1024

    private struct Envelope: Codable {
        let version: Int
        let sample: NotebookHandwritingSample
    }

    public static func encode(_ sample: NotebookHandwritingSample) throws -> Data {
        try sample.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(Envelope(version: currentVersion, sample: sample))
        guard data.count <= maximumArchiveBytes else { throw NotebookHandwritingArchiveError.resourceLimitExceeded }
        return data
    }

    public static func decode(_ data: Data) throws -> NotebookHandwritingSample {
        guard data.count <= maximumArchiveBytes else { throw NotebookHandwritingArchiveError.resourceLimitExceeded }
        let envelope: Envelope
        do {
            envelope = try JSONDecoder().decode(Envelope.self, from: data)
        } catch {
            throw NotebookHandwritingArchiveError.malformedArchive
        }
        guard envelope.version == currentVersion else {
            throw NotebookHandwritingArchiveError.unsupportedVersion(envelope.version)
        }
        do {
            try envelope.sample.validate()
            return envelope.sample
        } catch {
            throw NotebookHandwritingArchiveError.malformedArchive
        }
    }
}
