import Foundation

public enum BernoulliStudyError: Error, Equatable, Sendable {
    case negativeSampleCount
    case resultDoesNotMatchStudy
    case incompleteResultRecord
    case invalidSuccessCount
}

/// A saved Bernoulli learning run definition and, when available, its completed summary.
public struct BernoulliStudy: Equatable, Sendable, Codable {
    public let distribution: BernoulliDistribution
    public let sampleCount: Int
    public let seed: UInt64
    public let confidenceLevel: WilsonConfidenceLevel
    private let completedSuccessCount: Int?
    private let completedGeneratorVersion: String?
    private let completedFrequencyTrace: [BernoulliFrequencyPoint]?

    public var result: BernoulliSampleResult? {
        guard let completedSuccessCount, let completedGeneratorVersion else { return nil }
        return BernoulliSampleResult(
            distribution: distribution,
            sampleCount: sampleCount,
            successCount: completedSuccessCount,
            seed: seed,
            generatorVersion: completedGeneratorVersion,
            frequencyTrace: completedFrequencyTrace ?? []
        )
    }

    public init(
        distribution: BernoulliDistribution,
        sampleCount: Int,
        seed: UInt64,
        confidenceLevel: WilsonConfidenceLevel = .ninetyFive
    ) throws {
        try self.init(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            confidenceLevel: confidenceLevel,
            completedSuccessCount: nil,
            completedGeneratorVersion: nil,
            completedFrequencyTrace: nil
        )
    }

    public func completed(with result: BernoulliSampleResult) throws -> BernoulliStudy {
        guard result.distribution == distribution,
              result.sampleCount == sampleCount,
              result.seed == seed else {
            throw BernoulliStudyError.resultDoesNotMatchStudy
        }
        return try BernoulliStudy(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            confidenceLevel: confidenceLevel,
            completedSuccessCount: result.successCount,
            completedGeneratorVersion: result.generatorVersion,
            completedFrequencyTrace: result.frequencyTrace
        )
    }

    public func settingConfidenceLevel(_ confidenceLevel: WilsonConfidenceLevel) throws -> BernoulliStudy {
        try BernoulliStudy(
            distribution: distribution,
            sampleCount: sampleCount,
            seed: seed,
            confidenceLevel: confidenceLevel,
            completedSuccessCount: completedSuccessCount,
            completedGeneratorVersion: completedGeneratorVersion,
            completedFrequencyTrace: completedFrequencyTrace
        )
    }

    private init(
        distribution: BernoulliDistribution,
        sampleCount: Int,
        seed: UInt64,
        confidenceLevel: WilsonConfidenceLevel,
        completedSuccessCount: Int?,
        completedGeneratorVersion: String?,
        completedFrequencyTrace: [BernoulliFrequencyPoint]?
    ) throws {
        guard sampleCount >= 0 else { throw BernoulliStudyError.negativeSampleCount }
        guard (completedSuccessCount == nil) == (completedGeneratorVersion == nil) else {
            throw BernoulliStudyError.incompleteResultRecord
        }
        if let completedSuccessCount {
            guard (0 ... sampleCount).contains(completedSuccessCount) else {
                throw BernoulliStudyError.invalidSuccessCount
            }
            guard let completedGeneratorVersion, !completedGeneratorVersion.isEmpty else {
                throw BernoulliStudyError.incompleteResultRecord
            }
            if let completedFrequencyTrace {
                guard completedFrequencyTrace.allSatisfy({
                    $0.sampleCount > 0 && $0.sampleCount <= sampleCount &&
                        $0.successCount >= 0 && $0.successCount <= $0.sampleCount
                }),
                zip(completedFrequencyTrace, completedFrequencyTrace.dropFirst()).allSatisfy({
                    $0.0.sampleCount < $0.1.sampleCount
                }),
                completedFrequencyTrace.last.map({ $0.sampleCount == sampleCount }) ?? (sampleCount == 0) else {
                    throw BernoulliStudyError.incompleteResultRecord
                }
            }
        } else if completedFrequencyTrace != nil {
            throw BernoulliStudyError.incompleteResultRecord
        }
        self.distribution = distribution
        self.sampleCount = sampleCount
        self.seed = seed
        self.confidenceLevel = confidenceLevel
        self.completedSuccessCount = completedSuccessCount
        self.completedGeneratorVersion = completedGeneratorVersion
        self.completedFrequencyTrace = completedFrequencyTrace
    }

    private enum CodingKeys: String, CodingKey {
        case distribution
        case sampleCount
        case seed
        case confidenceLevel
        case completedSuccessCount
        case completedGeneratorVersion
        case completedFrequencyTrace
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            distribution: container.decode(BernoulliDistribution.self, forKey: .distribution),
            sampleCount: container.decode(Int.self, forKey: .sampleCount),
            seed: container.decode(UInt64.self, forKey: .seed),
            confidenceLevel: container.decodeIfPresent(WilsonConfidenceLevel.self, forKey: .confidenceLevel) ?? .ninetyFive,
            completedSuccessCount: container.decodeIfPresent(Int.self, forKey: .completedSuccessCount),
            completedGeneratorVersion: container.decodeIfPresent(String.self, forKey: .completedGeneratorVersion),
            completedFrequencyTrace: container.decodeIfPresent([BernoulliFrequencyPoint].self, forKey: .completedFrequencyTrace)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(distribution, forKey: .distribution)
        try container.encode(sampleCount, forKey: .sampleCount)
        try container.encode(seed, forKey: .seed)
        try container.encode(confidenceLevel, forKey: .confidenceLevel)
        try container.encodeIfPresent(completedSuccessCount, forKey: .completedSuccessCount)
        try container.encodeIfPresent(completedGeneratorVersion, forKey: .completedGeneratorVersion)
        try container.encodeIfPresent(completedFrequencyTrace, forKey: .completedFrequencyTrace)
    }
}
