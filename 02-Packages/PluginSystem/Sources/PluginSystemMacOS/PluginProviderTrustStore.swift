import Foundation

/// The locally approved publisher and exact extension identity for one plugin.
public struct PluginProviderTrustRecord: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let provider: PluginCodeIdentity
    public let plugin: PluginCodeIdentity
    public let extensionPointIdentifier: String
    public let displayName: String
    public let trustedAt: Date
    public let lastVerifiedAt: Date
    public let shortVersion: String?
    public let buildVersion: String?

    public var id: String { plugin.bundleIdentifier }

    fileprivate init(candidate: PluginProviderExtensionCandidate, trustedAt: Date, lastVerifiedAt: Date) {
        provider = candidate.provider
        plugin = candidate.plugin
        extensionPointIdentifier = candidate.extensionPointIdentifier
        displayName = candidate.displayName
        self.trustedAt = trustedAt
        self.lastVerifiedAt = lastVerifiedAt
        shortVersion = candidate.shortVersion
        buildVersion = candidate.buildVersion
    }

    fileprivate func hasSameTrustedIdentity(as candidate: PluginProviderExtensionCandidate) -> Bool {
        provider == candidate.provider
            && plugin == candidate.plugin
            && extensionPointIdentifier == candidate.extensionPointIdentifier
    }
}

/// Describes how a selected, verified extension relates to the host's saved trust records.
public enum PluginProviderTrustResolution: Equatable, Sendable {
    /// No saved record uses this extension bundle identifier, so the user must decide whether to trust it.
    case untrusted

    /// The verified provider, extension, and extension point match a saved record.
    case trusted(PluginProviderTrustRecord)

    /// The extension bundle identifier is known, but one or more trusted identity fields changed.
    case identityChanged(previousRecord: PluginProviderTrustRecord)

    /// Classifies a verified extension without making a trust decision on the user's behalf.
    ///
    /// - Parameters:
    ///   - candidate: The Provider App and extension identity verified by `PluginProviderAppInspector`.
    ///   - records: The trust records currently stored by the host.
    public init(
        candidate: PluginProviderExtensionCandidate,
        records: [PluginProviderTrustRecord]
    ) {
        if let matchingRecord = records.first(where: { $0.hasSameTrustedIdentity(as: candidate) }) {
            self = .trusted(matchingRecord)
        } else if let previousRecord = records.first(where: {
            $0.plugin.bundleIdentifier == candidate.plugin.bundleIdentifier
        }) {
            self = .identityChanged(previousRecord: previousRecord)
        } else {
            self = .untrusted
        }
    }
}

public enum PluginProviderTrustStoreError: Error, Equatable, Sendable {
    case identityChangeRequiresConfirmation(bundleIdentifier: String)
    case unsupportedSchemaVersion(Int)
}

/// A small, app-owned local trust list. It records identity; it does not install,
/// enable, launch, or grant Package capabilities to an extension.
public actor PluginProviderTrustStore {
    private struct Archive: Codable {
        let schemaVersion: Int
        let records: [PluginProviderTrustRecord]
    }

    private let fileURL: URL
    private var recordsByBundleIdentifier: [String: PluginProviderTrustRecord] = [:]
    private var didLoad = false

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func records() throws -> [PluginProviderTrustRecord] {
        try loadIfNeeded()
        return recordsByBundleIdentifier.values.sorted { $0.plugin.bundleIdentifier < $1.plugin.bundleIdentifier }
    }

    /// Returns the current local trust record for one extension identity.
    public func record(forExtensionBundleIdentifier bundleIdentifier: String) throws -> PluginProviderTrustRecord? {
        try loadIfNeeded()
        return recordsByBundleIdentifier[bundleIdentifier]
    }

    /// Adds first trust or carries trust across a version update with the same
    /// Provider and extension signing identities, bundle identifiers, and extension point.
    public func approve(
        _ candidate: PluginProviderExtensionCandidate,
        at date: Date = Date()
    ) throws -> PluginProviderTrustRecord {
        try loadIfNeeded()
        let existing = recordsByBundleIdentifier[candidate.plugin.bundleIdentifier]
        if let existing, !existing.hasSameTrustedIdentity(as: candidate) {
            throw PluginProviderTrustStoreError.identityChangeRequiresConfirmation(
                bundleIdentifier: candidate.plugin.bundleIdentifier
            )
        }

        let record = PluginProviderTrustRecord(
            candidate: candidate,
            trustedAt: existing?.trustedAt ?? date,
            lastVerifiedAt: date
        )
        var updatedRecords = recordsByBundleIdentifier
        updatedRecords[record.plugin.bundleIdentifier] = record
        try persist(updatedRecords)
        recordsByBundleIdentifier = updatedRecords
        return record
    }

    /// Replaces an existing record after the user explicitly confirms a changed identity.
    public func reapprove(
        _ candidate: PluginProviderExtensionCandidate,
        at date: Date = Date()
    ) throws -> PluginProviderTrustRecord {
        try loadIfNeeded()
        let record = PluginProviderTrustRecord(candidate: candidate, trustedAt: date, lastVerifiedAt: date)
        var updatedRecords = recordsByBundleIdentifier
        updatedRecords[record.plugin.bundleIdentifier] = record
        try persist(updatedRecords)
        recordsByBundleIdentifier = updatedRecords
        return record
    }

    @discardableResult
    public func revoke(extensionBundleIdentifier: String) throws -> Bool {
        try loadIfNeeded()
        guard recordsByBundleIdentifier[extensionBundleIdentifier] != nil else {
            return false
        }
        var updatedRecords = recordsByBundleIdentifier
        updatedRecords[extensionBundleIdentifier] = nil
        try persist(updatedRecords)
        recordsByBundleIdentifier = updatedRecords
        return true
    }

    private func loadIfNeeded() throws {
        guard !didLoad else { return }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            didLoad = true
            return
        }

        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(Archive.self, from: data)
        guard archive.schemaVersion == 1 else {
            throw PluginProviderTrustStoreError.unsupportedSchemaVersion(archive.schemaVersion)
        }
        recordsByBundleIdentifier = Dictionary(
            archive.records.map { ($0.plugin.bundleIdentifier, $0) },
            uniquingKeysWith: { _, newest in newest }
        )
        didLoad = true
    }

    private func persist(_ records: [String: PluginProviderTrustRecord]) throws {
        let archive = Archive(schemaVersion: 1, records: records.values.sorted {
            $0.plugin.bundleIdentifier < $1.plugin.bundleIdentifier
        })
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
