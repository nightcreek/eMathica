import Foundation
import PluginSystemPackage

public nonisolated enum PluginPackageImportFileStagerError: LocalizedError, Equatable, Sendable {
    case unsupportedFileType
    case securityScopeUnavailable
    case notRegularFile
    case sizeUnavailable
    case fileTooLarge(limit: Int)
    case invalidMaximumFileSize

    public var errorDescription: String? {
        switch self {
        case .unsupportedFileType:
            "请选择 .emugin 格式的插件包。"
        case .securityScopeUnavailable:
            "eMathica 未取得所选插件包的文件访问权。请从文件导入界面重新选择后重试。"
        case .notRegularFile:
            "所选插件包不是普通文件。"
        case .sizeUnavailable:
            "无法读取插件包大小，请下载到本机后重新选择。"
        case let .fileTooLarge(limit):
            "插件包超过允许大小（\(limit) 字节）。"
        case .invalidMaximumFileSize:
            "插件包暂存大小上限无效。"
        }
    }
}

public nonisolated protocol PluginPackageImportFileCopying: Sendable {
    func copyValidatedSingleFile(
        at sourceURL: URL,
        to destinationURL: URL,
        maximumFileSize: Int
    ) throws
}

/// Portable fallback for hosts whose selected-file source does not need coordinated access.
public nonisolated struct DirectPluginPackageImportFileCopier: PluginPackageImportFileCopying {
    public init() {}

    public func copyValidatedSingleFile(
        at sourceURL: URL,
        to destinationURL: URL,
        maximumFileSize: Int
    ) throws {
        try PluginPackageImportFileStager.copyValidatedSingleFile(
            at: sourceURL,
            to: destinationURL,
            maximumFileSize: maximumFileSize
        )
    }
}

/// Copies a user-selected `.emugin` file into app-owned storage while the source URL's
/// security scope and coordinated read are active. The returned URL no longer depends
/// on the external document provider remaining available.
public nonisolated struct PluginPackageImportFileStager: Sendable {
    private let resourceAccess: any PluginPackageResourceAccessing
    private let fileCopier: any PluginPackageImportFileCopying

    public init(
        resourceAccess: any PluginPackageResourceAccessing = SecurityScopedPluginPackageResourceAccess(),
        fileCopier: any PluginPackageImportFileCopying = DirectPluginPackageImportFileCopier()
    ) {
        self.resourceAccess = resourceAccess
        self.fileCopier = fileCopier
    }

    public func stage(
        _ sourceURL: URL,
        in stagingDirectory: URL,
        allowingUnscopedAccessWithin appOwnedSourceDirectory: URL? = nil,
        maximumFileSize: Int = PluginPackageInspector.maximumSingleFilePackageBytes
    ) throws -> URL {
        guard sourceURL.isFileURL,
              sourceURL.pathExtension.lowercased() == PluginPackageInspector.singleFileExtension else {
            throw PluginPackageImportFileStagerError.unsupportedFileType
        }
        guard maximumFileSize >= 0 else {
            throw PluginPackageImportFileStagerError.invalidMaximumFileSize
        }

        let startedSecurityScope = resourceAccess.startAccessing(sourceURL)
        let isAppOwnedFile = appOwnedSourceDirectory.map {
            Self.isContained(sourceURL, within: $0)
        } ?? false
        guard startedSecurityScope || isAppOwnedFile else {
            throw PluginPackageImportFileStagerError.securityScopeUnavailable
        }
        defer {
            if startedSecurityScope {
                resourceAccess.stopAccessing(sourceURL)
            }
        }

        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: stagingDirectory,
            withIntermediateDirectories: true
        )
        let destinationURL = stagingDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(PluginPackageInspector.singleFileExtension)

        do {
            try fileCopier.copyValidatedSingleFile(
                at: sourceURL,
                to: destinationURL,
                maximumFileSize: maximumFileSize
            )
        } catch {
            try? fileManager.removeItem(at: destinationURL)
            throw error
        }
        guard fileManager.fileExists(atPath: destinationURL.path) else {
            throw PluginPackageImportFileStagerError.notRegularFile
        }
        return destinationURL
    }

    /// Call from a host file coordinator's read accessor so size and link checks cover
    /// the same coordinated bytes that are copied into the app-owned staging directory.
    public static func copyValidatedSingleFile(
        at sourceURL: URL,
        to destinationURL: URL,
        maximumFileSize: Int
    ) throws {
        guard maximumFileSize >= 0 else {
            throw PluginPackageImportFileStagerError.invalidMaximumFileSize
        }
        let values = try sourceURL.resourceValues(forKeys: [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .fileSizeKey
        ])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw PluginPackageImportFileStagerError.notRegularFile
        }
        guard let fileSize = values.fileSize, fileSize >= 0 else {
            throw PluginPackageImportFileStagerError.sizeUnavailable
        }
        guard fileSize <= maximumFileSize else {
            throw PluginPackageImportFileStagerError.fileTooLarge(limit: maximumFileSize)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
    }

    private static func isContained(_ sourceURL: URL, within directoryURL: URL) -> Bool {
        let sourcePath = sourceURL.standardizedFileURL.resolvingSymlinksInPath().path
        let directoryPath = directoryURL.standardizedFileURL.resolvingSymlinksInPath().path
        guard directoryPath != "/", sourcePath != directoryPath else { return false }
        return sourcePath.hasPrefix(directoryPath.hasSuffix("/") ? directoryPath : directoryPath + "/")
    }
}
