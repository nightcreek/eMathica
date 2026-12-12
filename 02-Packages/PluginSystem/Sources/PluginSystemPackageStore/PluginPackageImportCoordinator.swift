import Foundation
import PluginSystemGitHub
import PluginSystemPackage
import PluginSystemPackageTrust

public struct PluginPackageImportPreview: Sendable {
    public let package: PluginPackage
    public let candidate: PluginPackageTrustCandidate
    public let githubVerificationMessage: String?
    public let trustResolution: PluginPackageTrustResolution?
    public let trustStoreErrorMessage: String?
    public let installedVersion: String?
    public let packageLibraryMessage: String?
    public let trustHistoryMessage: String?

    fileprivate init(
        package: PluginPackage,
        candidate: PluginPackageTrustCandidate,
        githubVerificationMessage: String?,
        trustResolution: PluginPackageTrustResolution?,
        trustStoreErrorMessage: String?,
        installedVersion: String?,
        packageLibraryMessage: String?,
        trustHistoryMessage: String?
    ) {
        self.package = package
        self.candidate = candidate
        self.githubVerificationMessage = githubVerificationMessage
        self.trustResolution = trustResolution
        self.trustStoreErrorMessage = trustStoreErrorMessage
        self.installedVersion = installedVersion
        self.packageLibraryMessage = packageLibraryMessage
        self.trustHistoryMessage = trustHistoryMessage
    }
}

public enum PluginPackageImportError: LocalizedError, Equatable, Sendable {
    case securityScopeUnavailable
    case identityChangeRequiresConfirmation(packageIdentifier: String)
    case packageNotTrusted(packageIdentifier: String)
    case invalidTrustConfirmationState

    public var errorDescription: String? {
        switch self {
        case .securityScopeUnavailable:
            "eMathica 未取得所选插件包的文件访问权。请从插件导入界面重新选择该文件后重试。"
        case let .identityChangeRequiresConfirmation(packageIdentifier):
            "插件 \(packageIdentifier) 的身份或内容已变化，需要用户明确确认后才能替换信任记录。"
        case let .packageNotTrusted(packageIdentifier):
            "插件 \(packageIdentifier) 尚未信任或其信任状态已变化，不能安装。"
        case .invalidTrustConfirmationState:
            "当前确认操作与插件信任状态不一致，请重新检查插件包。"
        }
    }
}

/// Coordinates static preview, source lookup, user trust and installation without UI dependencies.
public actor PluginPackageImportCoordinator {
    private let trustStore: PluginPackageTrustStore
    private let packageLibrary: PluginPackageLibrary
    private let signatureInspector: any PluginPackageSignatureInspecting
    private let resourceAccess: any PluginPackageResourceAccessing
    private let releaseVerifier: PluginGitHubReleaseVerifier

    public init(
        trustStore: PluginPackageTrustStore,
        packageLibrary: PluginPackageLibrary,
        signatureInspector: any PluginPackageSignatureInspecting,
        resourceAccess: any PluginPackageResourceAccessing = SecurityScopedPluginPackageResourceAccess(),
        releaseVerifier: PluginGitHubReleaseVerifier = PluginGitHubReleaseVerifier()
    ) {
        self.trustStore = trustStore
        self.packageLibrary = packageLibrary
        self.signatureInspector = signatureInspector
        self.resourceAccess = resourceAccess
        self.releaseVerifier = releaseVerifier
    }

    /// Inspects static package data. A GitHub lookup failure remains visible but does not
    /// prevent the user from choosing exact-content trust for the selected package.
    public func inspect(_ packageURL: URL) async throws -> PluginPackageImportPreview {
        guard resourceAccess.startAccessing(packageURL) else {
            throw PluginPackageImportError.securityScopeUnavailable
        }

        let package: PluginPackage
        let signatureFacts: PluginPackageSignatureFacts
        let packageFileData: Data?
        do {
            package = try PluginPackageInspector.inspect(at: packageURL)
            signatureFacts = try signatureInspector.inspect(package)
            packageFileData = package.representation == .singleFile
                ? try Data(contentsOf: packageURL, options: [.mappedIfSafe])
                : nil
            resourceAccess.stopAccessing(packageURL)
        } catch {
            resourceAccess.stopAccessing(packageURL)
            throw error
        }

        var provenance: PluginGitHubReleaseProvenance?
        var githubVerificationMessage: String?
        if package.manifest.githubRelease != nil {
            do {
                guard let packageFileData else {
                    throw PluginGitHubReleaseVerificationError.packageIsNotSingleFile
                }
                provenance = try await releaseVerifier.verify(
                    package: package,
                    packageFileData: packageFileData
                )
            } catch {
                githubVerificationMessage = error.localizedDescription
            }
        }

        let candidate = PluginPackageTrustCandidate(
            package: package,
            signature: signatureFacts,
            githubProvenance: provenance
        )

        var trustResolution: PluginPackageTrustResolution?
        var trustStoreErrorMessage: String?
        var trustHistoryMessage: String?
        do {
            var records = try await trustStore.records()
            if provenance != nil {
                do {
                    if try await trustStore.recordVerifiedUpdate(candidate) != nil {
                        records = try await trustStore.records()
                    }
                } catch {
                    trustHistoryMessage = "GitHub 来源已核验，但更新本地来源历史失败：\(error.localizedDescription)"
                }
            }
            trustResolution = PluginPackageTrustResolution(candidate: candidate, records: records)
        } catch {
            trustStoreErrorMessage = error.localizedDescription
        }

        var installedVersion: String?
        var packageLibraryMessage: String?
        do {
            if let installedURL = try await packageLibrary.installedPackageURL(
                for: candidate.packageIdentifier
            ) {
                do {
                    installedVersion = try PluginPackageInspector.inspect(at: installedURL)
                        .manifest.plugin.version
                } catch {
                    packageLibraryMessage = "插件库中已有同 ID 文件无法校验；更新会保留它并失败。\(error.localizedDescription)"
                }
            }
        } catch {
            packageLibraryMessage = "插件库事务尚未恢复，信息预览仍可继续；安装前需修复插件库。\(error.localizedDescription)"
        }

        return PluginPackageImportPreview(
            package: package,
            candidate: candidate,
            githubVerificationMessage: githubVerificationMessage,
            trustResolution: trustResolution,
            trustStoreErrorMessage: trustStoreErrorMessage,
            installedVersion: installedVersion,
            packageLibraryMessage: packageLibraryMessage,
            trustHistoryMessage: trustHistoryMessage
        )
    }

    /// Rechecks bytes and trust for a package already inside the host-managed library.
    /// Installed packages do not need an external security-scoped bookmark or a fresh network
    /// lookup; previously verified GitHub provenance is reused only when it still matches the
    /// installed package's declared release and exact content digest.
    public func inspectInstalled(packageIdentifier: String) async throws -> PluginPackageImportPreview? {
        guard let installedURL = try await packageLibrary.installedPackageURL(
            for: packageIdentifier
        ) else {
            return nil
        }

        let package = try PluginPackageInspector.inspect(at: installedURL)
        guard package.manifest.plugin.identifier == packageIdentifier else {
            throw PluginPackageLibraryError.packageIdentityMismatch(
                expected: packageIdentifier,
                actual: package.manifest.plugin.identifier
            )
        }
        let signatureFacts = try signatureInspector.inspect(package)
        let records = try await trustStore.records()
        let storedProvenance = records.first {
            $0.packageIdentifier == packageIdentifier
        }?.githubProvenance
        let githubProvenance: PluginGitHubReleaseProvenance?
        if let reference = package.manifest.githubRelease,
           let storedProvenance,
           storedProvenance.matches(
               reference: reference,
               packageContentDigest: package.workflowContentDigest
           ) {
            githubProvenance = storedProvenance
        } else {
            githubProvenance = nil
        }

        let candidate = PluginPackageTrustCandidate(
            package: package,
            signature: signatureFacts,
            githubProvenance: githubProvenance
        )
        let resolution = PluginPackageTrustResolution(candidate: candidate, records: records)
        return PluginPackageImportPreview(
            package: package,
            candidate: candidate,
            githubVerificationMessage: nil,
            trustResolution: resolution,
            trustStoreErrorMessage: nil,
            installedVersion: package.manifest.plugin.version,
            packageLibraryMessage: nil,
            trustHistoryMessage: nil
        )
    }

    /// Records trust only after the caller has obtained an explicit user decision.
    public func trust(
        _ preview: PluginPackageImportPreview,
        replacingIdentity: Bool = false
    ) async throws -> PluginPackageTrustRecord {
        let records = try await trustStore.records()
        let resolution = PluginPackageTrustResolution(candidate: preview.candidate, records: records)
        switch resolution {
        case let .trusted(record):
            guard !replacingIdentity else { throw PluginPackageImportError.invalidTrustConfirmationState }
            return record
        case .untrusted:
            guard !replacingIdentity else { throw PluginPackageImportError.invalidTrustConfirmationState }
            return try await trustStore.approve(preview.candidate)
        case let .identityChanged(previousRecord):
            guard replacingIdentity else {
                throw PluginPackageImportError.identityChangeRequiresConfirmation(
                    packageIdentifier: previousRecord.packageIdentifier
                )
            }
            return try await trustStore.reapprove(preview.candidate)
        }
    }

    /// Rechecks current trust before installing, then the package store revalidates bytes and provenance.
    public func install(_ preview: PluginPackageImportPreview) async throws -> URL {
        let records = try await trustStore.records()
        guard case .trusted = PluginPackageTrustResolution(candidate: preview.candidate, records: records) else {
            throw PluginPackageImportError.packageNotTrusted(
                packageIdentifier: preview.candidate.packageIdentifier
            )
        }
        return try await packageLibrary.install(
            from: preview.package.bundleURL,
            expectedCandidate: preview.candidate
        )
    }

    @discardableResult
    public func revoke(packageIdentifier: String) async throws -> Bool {
        try await trustStore.revoke(packageIdentifier: packageIdentifier)
    }
}
