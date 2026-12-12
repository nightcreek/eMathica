import Foundation
import PluginSystemGitHub
import PluginSystemPackage

/// A platform-neutral code-signing identity retained as evidence for a workflow package.
/// macOS obtains these values from Security; single-file packages on iPad use digest trust.
public struct PluginPackageCodeIdentity: Codable, Equatable, Hashable, Sendable {
    public let bundleIdentifier: String
    public let teamIdentifier: String
    public let signingIdentifier: String

    public init(bundleIdentifier: String, teamIdentifier: String, signingIdentifier: String) {
        self.bundleIdentifier = bundleIdentifier
        self.teamIdentifier = teamIdentifier
        self.signingIdentifier = signingIdentifier
    }
}

/// Facts supplied by a platform-specific static signature inspector.
public struct PluginPackageSignatureFacts: Equatable, Sendable {
    public let hasValidCodeSignature: Bool
    public let publisherIdentity: PluginPackageCodeIdentity?

    public init(hasValidCodeSignature: Bool, publisherIdentity: PluginPackageCodeIdentity?) {
        self.hasValidCodeSignature = hasValidCodeSignature
        self.publisherIdentity = publisherIdentity
    }
}

/// Facts used to ask the user whether one validated workflow package should be trusted.
public struct PluginPackageTrustCandidate: Equatable, Sendable {
    public let packageIdentifier: String
    public let bundleIdentifier: String
    public let displayName: String
    public let version: String
    public let publisherIdentity: PluginPackageCodeIdentity?
    public let hasValidCodeSignature: Bool
    public let workflowContentDigest: String
    public let githubProvenance: PluginGitHubReleaseProvenance?

    public init(
        package: PluginPackage,
        signature: PluginPackageSignatureFacts,
        githubProvenance: PluginGitHubReleaseProvenance? = nil
    ) {
        self.init(
            packageIdentifier: package.manifest.plugin.identifier,
            bundleIdentifier: package.bundleIdentifier,
            displayName: package.manifest.plugin.displayName,
            version: package.manifest.plugin.version,
            publisherIdentity: signature.publisherIdentity,
            hasValidCodeSignature: signature.hasValidCodeSignature,
            workflowContentDigest: package.workflowContentDigest,
            githubProvenance: githubProvenance
        )
    }

    public init(
        packageIdentifier: String,
        bundleIdentifier: String,
        displayName: String,
        version: String,
        publisherIdentity: PluginPackageCodeIdentity?,
        hasValidCodeSignature: Bool,
        workflowContentDigest: String,
        githubProvenance: PluginGitHubReleaseProvenance? = nil
    ) {
        self.packageIdentifier = packageIdentifier
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.version = version
        self.publisherIdentity = publisherIdentity
        self.hasValidCodeSignature = hasValidCodeSignature
        self.workflowContentDigest = workflowContentDigest
        self.githubProvenance = githubProvenance
    }
}

public struct PluginPackageTrustRecord: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let packageIdentifier: String
    public let bundleIdentifier: String
    public let displayName: String
    public let publisherIdentity: PluginPackageCodeIdentity?
    public let githubProvenance: PluginGitHubReleaseProvenance?
    public let workflowContentDigest: String
    public let trustedAt: Date
    public let lastVerifiedAt: Date
    public let lastObservedVersion: String

    public var id: String { packageIdentifier }

    fileprivate init(candidate: PluginPackageTrustCandidate, trustedAt: Date, lastVerifiedAt: Date) {
        packageIdentifier = candidate.packageIdentifier
        bundleIdentifier = candidate.bundleIdentifier
        displayName = candidate.displayName
        publisherIdentity = candidate.publisherIdentity
        githubProvenance = candidate.githubProvenance
        workflowContentDigest = candidate.workflowContentDigest
        self.trustedAt = trustedAt
        self.lastVerifiedAt = lastVerifiedAt
        lastObservedVersion = candidate.version
    }

    fileprivate func hasSameTrustedIdentity(as candidate: PluginPackageTrustCandidate) -> Bool {
        guard packageIdentifier == candidate.packageIdentifier,
              bundleIdentifier == candidate.bundleIdentifier else { return false }
        if let githubProvenance, let candidateProvenance = candidate.githubProvenance {
            return githubProvenance.publisherIdentity == candidateProvenance.publisherIdentity
        }
        guard githubProvenance == nil, candidate.githubProvenance == nil else { return false }
        if let publisherIdentity, let candidateIdentity = candidate.publisherIdentity {
            return publisherIdentity == candidateIdentity
        }
        // Packages without a stable publisher identity are trusted only for these exact
        // validated static bytes; changing the declared workflow requires a new decision.
        return publisherIdentity == nil
            && candidate.publisherIdentity == nil
            && workflowContentDigest == candidate.workflowContentDigest
    }
}

public enum PluginPackageTrustResolution: Equatable, Sendable {
    case untrusted
    case trusted(PluginPackageTrustRecord)
    case identityChanged(previousRecord: PluginPackageTrustRecord)

    public init(candidate: PluginPackageTrustCandidate, records: [PluginPackageTrustRecord]) {
        if let matching = records.first(where: { $0.hasSameTrustedIdentity(as: candidate) }) {
            self = .trusted(matching)
        } else if let previous = records.first(where: { $0.packageIdentifier == candidate.packageIdentifier }) {
            self = .identityChanged(previousRecord: previous)
        } else {
            self = .untrusted
        }
    }
}

public enum PluginPackageTrustStoreError: Error, Equatable, Sendable {
    case identityChangeRequiresConfirmation(packageIdentifier: String)
    case unsupportedSchemaVersion(Int)
}

/// App-owned package trust history. Trust never grants Package capabilities.
public actor PluginPackageTrustStore {
    private struct Archive: Codable {
        let schemaVersion: Int
        let records: [PluginPackageTrustRecord]
    }

    private let fileURL: URL
    private var recordsByPackageIdentifier: [String: PluginPackageTrustRecord] = [:]
    private var didLoad = false

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func records() throws -> [PluginPackageTrustRecord] {
        try loadIfNeeded()
        return recordsByPackageIdentifier.values.sorted { $0.packageIdentifier < $1.packageIdentifier }
    }

    public func approve(
        _ candidate: PluginPackageTrustCandidate,
        at date: Date = Date()
    ) throws -> PluginPackageTrustRecord {
        try loadIfNeeded()
        let existing = recordsByPackageIdentifier[candidate.packageIdentifier]
        if let existing, !existing.hasSameTrustedIdentity(as: candidate) {
            throw PluginPackageTrustStoreError.identityChangeRequiresConfirmation(
                packageIdentifier: candidate.packageIdentifier
            )
        }
        let record = PluginPackageTrustRecord(
            candidate: candidate,
            trustedAt: existing?.trustedAt ?? date,
            lastVerifiedAt: date
        )
        var updatedRecords = recordsByPackageIdentifier
        updatedRecords[record.packageIdentifier] = record
        try persist(updatedRecords)
        recordsByPackageIdentifier = updatedRecords
        return record
    }

    public func reapprove(
        _ candidate: PluginPackageTrustCandidate,
        at date: Date = Date()
    ) throws -> PluginPackageTrustRecord {
        try loadIfNeeded()
        let record = PluginPackageTrustRecord(candidate: candidate, trustedAt: date, lastVerifiedAt: date)
        var updatedRecords = recordsByPackageIdentifier
        updatedRecords[record.packageIdentifier] = record
        try persist(updatedRecords)
        recordsByPackageIdentifier = updatedRecords
        return record
    }

    /// Refreshes Release/account evidence for an already trusted GitHub publisher.
    /// It never creates trust and never accepts a changed publisher identity.
    @discardableResult
    public func recordVerifiedUpdate(
        _ candidate: PluginPackageTrustCandidate,
        at date: Date = Date()
    ) throws -> PluginPackageTrustRecord? {
        try loadIfNeeded()
        guard candidate.githubProvenance != nil,
              let existing = recordsByPackageIdentifier[candidate.packageIdentifier],
              existing.hasSameTrustedIdentity(as: candidate) else {
            return nil
        }
        let record = PluginPackageTrustRecord(
            candidate: candidate,
            trustedAt: existing.trustedAt,
            lastVerifiedAt: date
        )
        var updatedRecords = recordsByPackageIdentifier
        updatedRecords[record.packageIdentifier] = record
        try persist(updatedRecords)
        recordsByPackageIdentifier = updatedRecords
        return record
    }

    @discardableResult
    public func revoke(packageIdentifier: String) throws -> Bool {
        try loadIfNeeded()
        guard recordsByPackageIdentifier[packageIdentifier] != nil else { return false }
        var updatedRecords = recordsByPackageIdentifier
        updatedRecords[packageIdentifier] = nil
        try persist(updatedRecords)
        recordsByPackageIdentifier = updatedRecords
        return true
    }

    private func loadIfNeeded() throws {
        guard !didLoad else { return }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            didLoad = true
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(Archive.self, from: Data(contentsOf: fileURL))
        guard archive.schemaVersion == 1 else {
            throw PluginPackageTrustStoreError.unsupportedSchemaVersion(archive.schemaVersion)
        }
        recordsByPackageIdentifier = Dictionary(
            archive.records.map { ($0.packageIdentifier, $0) },
            uniquingKeysWith: { _, newest in newest }
        )
        didLoad = true
    }

    private func persist(_ records: [String: PluginPackageTrustRecord]) throws {
        let archive = Archive(
            schemaVersion: 1,
            records: records.values.sorted { $0.packageIdentifier < $1.packageIdentifier }
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(archive)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: nil
        )
        try data.write(to: fileURL, options: [.atomic])
    }
}
