import Foundation
import PluginSystemPackage
import PluginSystemGitHub
import PluginSystemPackageTrust

public enum PluginPackageLibraryError: LocalizedError, Sendable {
    case securityScopeUnavailable
    case packageIdentityMismatch(expected: String, actual: String)
    case packageChangedDuringInstall
    case invalidExistingInstall
    case interruptedTransactionRecoveryFailed(path: String, reason: String)
    case replacementRollbackFailed(backupPath: String, installFailure: String, rollbackFailure: String)

    public var errorDescription: String? {
        switch self {
        case .securityScopeUnavailable:
            "eMathica 未取得所选插件包的文件访问权，未安装。请从插件导入界面重新选择该文件后重试。"
        case let .packageIdentityMismatch(expected, actual):
            "安装包标识发生变化（期望：\(expected)，实际：\(actual)）。"
        case .packageChangedDuringInstall:
            "插件包在预览后发生变化。为避免安装未经确认的内容，请重新打开该文件并检查身份。"
        case .invalidExistingInstall:
            "插件库中已有无法校验的同 ID 包。为保留现有文件，eMathica 没有替换它。"
        case let .interruptedTransactionRecoveryFailed(path, reason):
            "上次插件安装中断，eMathica 无法恢复或清理 \(path)。备份文件已保留。详情：\(reason)"
        case let .replacementRollbackFailed(backupPath, installFailure, rollbackFailure):
            "插件替换失败，且无法恢复旧版本。旧包备份仍保留在 \(backupPath)。安装错误：\(installFailure)；恢复错误：\(rollbackFailure)"
        }
    }
}

public nonisolated protocol PluginPackageResourceAccessing: Sendable {
    func startAccessing(_ url: URL) -> Bool
    func stopAccessing(_ url: URL)
}

public nonisolated struct SecurityScopedPluginPackageResourceAccess: PluginPackageResourceAccessing {
    public init() {}

    public func startAccessing(_ url: URL) -> Bool {
        url.startAccessingSecurityScopedResource()
    }

    public func stopAccessing(_ url: URL) {
        url.stopAccessingSecurityScopedResource()
    }
}

/// Allows each host to provide only the static signature facts available on its platform.
public protocol PluginPackageSignatureInspecting: Sendable {
    func inspect(_ package: PluginPackage) throws -> PluginPackageSignatureFacts
}

/// iOS and other hosts without bundle code-signature inspection use exact-content trust.
public struct UnsignedPluginPackageSignatureInspector: PluginPackageSignatureInspecting {
    public init() {}

    public func inspect(_ package: PluginPackage) throws -> PluginPackageSignatureFacts {
        PluginPackageSignatureFacts(hasValidCodeSignature: false, publisherIdentity: nil)
    }
}

/// Host-owned installation location and rollback-safe workflow-package replacement.
public actor PluginPackageLibrary {
    private enum TransactionDirectoryKind: Equatable {
        case staging
        case backup
    }

    private let directoryURL: URL
    private let resourceAccess: any PluginPackageResourceAccessing
    private let signatureInspector: any PluginPackageSignatureInspecting
    private let releaseVerifier: PluginGitHubReleaseVerifier
    private let moveItem: @Sendable (URL, URL) throws -> Void

    public init(
        directoryURL: URL,
        signatureInspector: any PluginPackageSignatureInspecting,
        resourceAccess: any PluginPackageResourceAccessing = SecurityScopedPluginPackageResourceAccess(),
        releaseVerifier: PluginGitHubReleaseVerifier = PluginGitHubReleaseVerifier(),
        moveItem: @escaping @Sendable (URL, URL) throws -> Void = { source, destination in
            try FileManager.default.moveItem(at: source, to: destination)
        }
    ) {
        self.directoryURL = directoryURL
        self.resourceAccess = resourceAccess
        self.signatureInspector = signatureInspector
        self.releaseVerifier = releaseVerifier
        self.moveItem = moveItem
    }

    public func installedPackageURL(for packageIdentifier: String) throws -> URL? {
        guard FileManager.default.fileExists(atPath: directoryURL.path) else { return nil }
        try recoverInterruptedTransactions()
        let url = destinationURL(for: packageIdentifier)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    public func installedPackages() throws -> [PluginPackage] {
        guard FileManager.default.fileExists(atPath: directoryURL.path) else { return [] }
        try recoverInterruptedTransactions()
        let entries = try FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )
        return try entries
            .filter { $0.pathExtension.lowercased() == PluginPackageInspector.fileExtension }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { try PluginPackageInspector.inspect(at: $0) }
    }

    public func install(from sourceURL: URL, expectedCandidate: PluginPackageTrustCandidate) async throws -> URL {
        let didStartAccess = resourceAccess.startAccessing(sourceURL)
        guard didStartAccess else { throw PluginPackageLibraryError.securityScopeUnavailable }
        defer { resourceAccess.stopAccessing(sourceURL) }

        let source = try PluginPackageInspector.inspect(at: sourceURL)
        let sourceSignature = try signatureInspector.inspect(source)
        if let expectedProvenance = expectedCandidate.githubProvenance {
            guard source.representation == .singleFile else {
                throw PluginPackageLibraryError.packageChangedDuringInstall
            }
            let packageFileData = try Data(contentsOf: sourceURL, options: [.mappedIfSafe])
            let verification = try await releaseVerifier.verify(
                package: source,
                packageFileData: packageFileData
            )
            guard verification.confirmsSameReleaseAsset(as: expectedProvenance) else {
                throw PluginPackageLibraryError.packageChangedDuringInstall
            }
        }
        let sourceCandidate = PluginPackageTrustCandidate(
            package: source,
            signature: sourceSignature,
            githubProvenance: expectedCandidate.githubProvenance
        )
        guard sourceCandidate == expectedCandidate else {
            throw PluginPackageLibraryError.packageChangedDuringInstall
        }
        guard source.manifest.plugin.identifier == expectedCandidate.packageIdentifier else {
            throw PluginPackageLibraryError.packageIdentityMismatch(
                expected: expectedCandidate.packageIdentifier,
                actual: source.manifest.plugin.identifier
            )
        }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try recoverInterruptedTransactions()

        let stagingURL = directoryURL.appendingPathComponent(".staging-\(UUID().uuidString).emplugin")
        let destinationURL = destinationURL(for: expectedCandidate.packageIdentifier)
        let backupURL = directoryURL.appendingPathComponent(".backup-\(UUID().uuidString).emplugin")
        defer { try? fileManager.removeItem(at: stagingURL) }

        try fileManager.copyItem(at: sourceURL, to: stagingURL)
        let staged = try PluginPackageInspector.inspect(at: stagingURL)
        let stagedSignature = try signatureInspector.inspect(staged)
        let stagedCandidate = PluginPackageTrustCandidate(
            package: staged,
            signature: stagedSignature,
            githubProvenance: expectedCandidate.githubProvenance
        )
        guard stagedCandidate == expectedCandidate else {
            throw PluginPackageLibraryError.packageIdentityMismatch(
                expected: expectedCandidate.packageIdentifier,
                actual: staged.manifest.plugin.identifier
            )
        }

        let existing = fileManager.fileExists(atPath: destinationURL.path)
        if existing {
            do {
                let installed = try PluginPackageInspector.inspect(at: destinationURL)
                guard installed.manifest.plugin.identifier == expectedCandidate.packageIdentifier else {
                    throw PluginPackageLibraryError.invalidExistingInstall
                }
            } catch {
                throw PluginPackageLibraryError.invalidExistingInstall
            }
            try moveItem(destinationURL, backupURL)
        }

        do {
            try moveItem(stagingURL, destinationURL)
        } catch {
            if existing, fileManager.fileExists(atPath: backupURL.path) {
                do {
                    try moveItem(backupURL, destinationURL)
                } catch let rollbackError {
                    throw PluginPackageLibraryError.replacementRollbackFailed(
                        backupPath: backupURL.path,
                        installFailure: String(describing: error),
                        rollbackFailure: String(describing: rollbackError)
                    )
                }
            }
            throw error
        }
        if existing {
            // A failed cleanup must not report a failed install after the new package
            // has already become current. The next library access retries cleanup.
            try? fileManager.removeItem(at: backupURL)
        }
        return destinationURL
    }

    private func recoverInterruptedTransactions() throws {
        let fileManager = FileManager.default
        let entries = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: []
        )

        for backupURL in entries
            .filter({ transactionKind(for: $0) == .backup })
            .sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            do {
                let backup = try PluginPackageInspector.inspect(at: backupURL)
                let destination = destinationURL(for: backup.manifest.plugin.identifier)
                if fileManager.fileExists(atPath: destination.path) {
                    let current = try PluginPackageInspector.inspect(at: destination)
                    guard current.manifest.plugin.identifier == backup.manifest.plugin.identifier else {
                        throw PluginPackageLibraryError.invalidExistingInstall
                    }
                    try? fileManager.removeItem(at: backupURL)
                } else {
                    try fileManager.moveItem(at: backupURL, to: destination)
                }
            } catch {
                throw PluginPackageLibraryError.interruptedTransactionRecoveryFailed(
                    path: backupURL.path,
                    reason: String(describing: error)
                )
            }
        }

        let remainingEntries = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: []
        )
        for stagingURL in remainingEntries where transactionKind(for: stagingURL) == .staging {
            try? fileManager.removeItem(at: stagingURL)
        }
    }

    private func transactionKind(for url: URL) -> TransactionDirectoryKind? {
        guard url.pathExtension.lowercased() == PluginPackageInspector.fileExtension else { return nil }
        let name = url.deletingPathExtension().lastPathComponent
        for (prefix, kind) in [(".staging-", TransactionDirectoryKind.staging), (".backup-", .backup)] {
            guard name.hasPrefix(prefix) else { continue }
            let identifier = String(name.dropFirst(prefix.count))
            guard UUID(uuidString: identifier) != nil else { return nil }
            return kind
        }
        return nil
    }

    private func destinationURL(for packageIdentifier: String) -> URL {
        directoryURL.appendingPathComponent("\(packageIdentifier).emplugin")
    }
}
