import Foundation
import CryptoKit
import PluginSystemWorkflow
import PluginSystemWire

/// User-visible metadata carried by an eMathica plugin package.
public struct PluginPackageDescriptor: Codable, Hashable, Sendable {
    public let identifier: String
    public let version: String
    public let displayName: String
    public let summary: String
    /// Self-asserted display text. Publisher provenance must come from external verification.
    public let publisherDisplayName: String?

    public init(
        identifier: String,
        version: String,
        displayName: String,
        summary: String,
        publisherDisplayName: String? = nil
    ) {
        self.identifier = identifier
        self.version = version
        self.displayName = displayName
        self.summary = summary
        self.publisherDisplayName = publisherDisplayName
    }
}

/// Untrusted lookup coordinates used only to request public GitHub Release metadata.
public struct PluginGitHubReleaseReference: Codable, Hashable, Sendable {
    public let owner: String
    public let repository: String
    public let tagName: String
    public let assetName: String

    public init(owner: String, repository: String, tagName: String, assetName: String) {
        self.owner = owner
        self.repository = repository
        self.tagName = tagName
        self.assetName = assetName
    }
}

/// Static package metadata; decoding this value never executes the workflow.
public struct PluginPackageManifest: Codable, Hashable, Sendable {
    public static let currentFormatVersion = 1

    public let formatVersion: Int
    public let plugin: PluginPackageDescriptor
    public let protocolVersion: PluginWireProtocolVersion
    public let capabilityRequirements: [PluginWireCapabilityRequirementDescriptor]
    public let githubRelease: PluginGitHubReleaseReference?

    public init(
        formatVersion: Int = currentFormatVersion,
        plugin: PluginPackageDescriptor,
        protocolVersion: PluginWireProtocolVersion = .current,
        capabilityRequirements: [PluginWireCapabilityRequirementDescriptor],
        githubRelease: PluginGitHubReleaseReference? = nil
    ) {
        self.formatVersion = formatVersion
        self.plugin = plugin
        self.protocolVersion = protocolVersion
        self.capabilityRequirements = capabilityRequirements
        self.githubRelease = githubRelease
    }

    /// Adapts package metadata to the existing versioned wire capability handshake.
    public var wireManifest: PluginWireManifest {
        PluginWireManifest(
            pluginIdentifier: plugin.identifier,
            pluginVersion: plugin.version,
            displayName: plugin.displayName,
            protocolVersion: protocolVersion,
            operations: [PluginWorkflowProtocol.executeOperation],
            capabilityRequirements: capabilityRequirements
        )
    }
}

/// Versioned JSON envelope for a portable, single-file `.emugin` package.
public struct PluginPackageFileEnvelope: Codable, Hashable, Sendable {
    public static let currentFormatVersion = 2
    public static let currentFormatIdentifier = "org.emathica.plugin-package"

    public let formatIdentifier: String
    public let formatVersion: Int
    public let bundleIdentifier: String
    public let bundleVersion: String
    public let manifest: PluginPackageManifest
    public let workflow: PluginWorkflowDefinition

    public init(
        formatIdentifier: String = currentFormatIdentifier,
        formatVersion: Int = currentFormatVersion,
        bundleIdentifier: String,
        bundleVersion: String,
        manifest: PluginPackageManifest,
        workflow: PluginWorkflowDefinition
    ) {
        self.formatIdentifier = formatIdentifier
        self.formatVersion = formatVersion
        self.bundleIdentifier = bundleIdentifier
        self.bundleVersion = bundleVersion
        self.manifest = manifest
        self.workflow = workflow
    }
}

public enum PluginPackageRepresentation: Equatable, Sendable {
    case directoryBundle
    case singleFile
}

/// A validated static package snapshot ready for trust review or workflow execution.
public struct PluginPackage: Sendable {
    public let bundleURL: URL
    public let bundleIdentifier: String
    public let bundleVersion: String
    public let manifest: PluginPackageManifest
    public let workflow: PluginWorkflowDefinition
    public let representation: PluginPackageRepresentation
    /// SHA-256 over the exact static files that define this package's identity and behavior.
    /// Used only when a package has no stable publisher signing identity.
    public let workflowContentDigest: String

    public var wireManifest: PluginWireManifest { manifest.wireManifest }

    fileprivate init(
        bundleURL: URL,
        bundleIdentifier: String,
        bundleVersion: String,
        manifest: PluginPackageManifest,
        workflow: PluginWorkflowDefinition,
        workflowContentDigest: String,
        representation: PluginPackageRepresentation
    ) {
        self.bundleURL = bundleURL
        self.bundleIdentifier = bundleIdentifier
        self.bundleVersion = bundleVersion
        self.manifest = manifest
        self.workflow = workflow
        self.workflowContentDigest = workflowContentDigest
        self.representation = representation
    }
}

/// Reads and validates the fixed, non-executable contents of a plugin package.
public enum PluginPackageInspector {
    /// Legacy directory bundles remain `.emplugin` packages.
    public static let fileExtension = "emplugin"
    /// Canonical extension for newly generated, single-file workflow packages.
    public static let singleFileExtension = "emugin"
    public static let maximumInfoPlistBytes = 64 * 1_024
    public static let maximumManifestBytes = 256 * 1_024
    public static let maximumWorkflowBytes = PluginWireCodec.defaultMaximumFrameSize
    public static let maximumSingleFilePackageBytes = maximumInfoPlistBytes + maximumManifestBytes + maximumWorkflowBytes
    public static let maximumWorkflowStepCount = PluginWorkflowExecutor.defaultMaximumStepCount

    public static func inspect(at packageURL: URL) throws -> PluginPackage {
        let root = packageURL.standardizedFileURL
        let pathExtension = root.pathExtension.lowercased()
        guard pathExtension == fileExtension || pathExtension == singleFileExtension else {
            throw PluginPackageInspectionError.wrongFileExtension
        }
        let rootValues: URLResourceValues
        do {
            rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        } catch {
            throw PluginPackageInspectionError.missingPath(.package)
        }
        guard rootValues.isSymbolicLink != true else {
            throw PluginPackageInspectionError.invalidPathType(.package)
        }
        if rootValues.isDirectory == true {
            guard pathExtension == fileExtension else {
                throw PluginPackageInspectionError.wrongFileExtension
            }
        } else {
            guard pathExtension == singleFileExtension || pathExtension == fileExtension else {
                throw PluginPackageInspectionError.wrongFileExtension
            }
            return try inspectSingleFile(root, values: rootValues)
        }
        try requireDirectory(root, role: .package)
        try requireOnlyEntries(at: root, allowing: ["Contents"], role: .package)

        let contentsURL = root.appendingPathComponent("Contents", isDirectory: true)
        let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)
        try requireDirectory(contentsURL, role: .contents)
        try requireDirectory(resourcesURL, role: .resources)
        let contentsEntries = try requireOnlyEntries(
            at: contentsURL,
            allowing: ["Info.plist", "Resources", "_CodeSignature"],
            role: .contents
        )
        try requireOnlyEntries(at: resourcesURL, allowing: ["manifest.json", "workflow.json"], role: .resources)

        if contentsEntries.contains("_CodeSignature") {
            let signatureURL = contentsURL.appendingPathComponent("_CodeSignature", isDirectory: true)
            try requireDirectory(signatureURL, role: .signatureResources)
            try requireOnlyEntries(at: signatureURL, allowing: ["CodeResources"], role: .signatureResources)
            _ = try readRegularFile(
                signatureURL.appendingPathComponent("CodeResources"),
                role: .signatureResources,
                maximumBytes: maximumManifestBytes
            )
        }

        let infoData = try readRegularFile(
            contentsURL.appendingPathComponent("Info.plist"),
            role: .infoPlist,
            maximumBytes: maximumInfoPlistBytes
        )
        let info: PluginPackageBundleInfo
        do {
            info = try PropertyListDecoder().decode(PluginPackageBundleInfo.self, from: infoData)
        } catch {
            throw PluginPackageInspectionError.invalidInfoPlist(String(describing: error))
        }
        guard info.packageType == "BNDL" else {
            throw PluginPackageInspectionError.invalidBundlePackageType(info.packageType)
        }

        let manifestData = try readRegularFile(
            resourcesURL.appendingPathComponent("manifest.json"),
            role: .manifest,
            maximumBytes: maximumManifestBytes
        )
        let workflowData = try readRegularFile(
            resourcesURL.appendingPathComponent("workflow.json"),
            role: .workflow,
            maximumBytes: maximumWorkflowBytes
        )

        let manifest: PluginPackageManifest
        do {
            try PluginWorkflowJSONValidator.validatePackageDocumentNesting(in: manifestData)
            manifest = try JSONDecoder().decode(PluginPackageManifest.self, from: manifestData)
        } catch {
            throw PluginPackageInspectionError.invalidManifest(String(describing: error))
        }
        try validate(manifest: manifest, bundleInfo: info)
        guard manifest.githubRelease == nil else {
            throw PluginPackageInspectionError.invalidGitHubReleaseReference
        }

        let workflow: PluginWorkflowDefinition
        do {
            try PluginWorkflowJSONValidator.validatePackageDocumentNesting(in: workflowData)
            workflow = try JSONDecoder().decode(PluginWorkflowDefinition.self, from: workflowData)
        } catch {
            throw PluginPackageInspectionError.invalidWorkflow(String(describing: error))
        }
        do {
            try workflow.validate(
                capabilityRequirements: manifest.capabilityRequirements,
                maximumStepCount: maximumWorkflowStepCount
            )
        } catch {
            throw PluginPackageInspectionError.invalidWorkflow(String(describing: error))
        }

        return PluginPackage(
            bundleURL: root,
            bundleIdentifier: info.bundleIdentifier,
            bundleVersion: info.shortVersion,
            manifest: manifest,
            workflow: workflow,
            workflowContentDigest: digest(infoData: infoData, manifestData: manifestData, workflowData: workflowData),
            representation: .directoryBundle
        )
    }

    private static func inspectSingleFile(_ url: URL, values: URLResourceValues) throws -> PluginPackage {
        guard values.isRegularFile == true else {
            throw PluginPackageInspectionError.invalidPathType(.package)
        }
        guard let fileSize = values.fileSize, fileSize >= 0, fileSize <= maximumSingleFilePackageBytes else {
            throw PluginPackageInspectionError.fileTooLarge(.package, limit: maximumSingleFilePackageBytes)
        }
        let data: Data
        do {
            data = try Data(contentsOf: url, options: [.mappedIfSafe])
        } catch {
            throw PluginPackageInspectionError.unreadablePath(.package, String(describing: error))
        }
        guard data.count <= maximumSingleFilePackageBytes else {
            throw PluginPackageInspectionError.fileTooLarge(.package, limit: maximumSingleFilePackageBytes)
        }

        let envelope: PluginPackageFileEnvelope
        do {
            try PluginWorkflowJSONValidator.validatePackageDocumentNesting(in: data)
            envelope = try JSONDecoder().decode(PluginPackageFileEnvelope.self, from: data)
        } catch {
            throw PluginPackageInspectionError.invalidPackageFile(String(describing: error))
        }
        guard envelope.formatIdentifier == PluginPackageFileEnvelope.currentFormatIdentifier else {
            throw PluginPackageInspectionError.invalidPackageFile("unsupported format identifier")
        }
        guard envelope.formatVersion == PluginPackageFileEnvelope.currentFormatVersion else {
            throw PluginPackageInspectionError.unsupportedPackageFileVersion(envelope.formatVersion)
        }
        let bundleInfo = PluginPackageBundleInfo(
            packageType: "BNDL",
            bundleIdentifier: envelope.bundleIdentifier,
            shortVersion: envelope.bundleVersion
        )
        try validate(manifest: envelope.manifest, bundleInfo: bundleInfo)
        try validate(githubRelease: envelope.manifest.githubRelease)
        do {
            try envelope.workflow.validate(
                capabilityRequirements: envelope.manifest.capabilityRequirements,
                maximumStepCount: maximumWorkflowStepCount
            )
        } catch {
            throw PluginPackageInspectionError.invalidWorkflow(String(describing: error))
        }

        return PluginPackage(
            bundleURL: url,
            bundleIdentifier: envelope.bundleIdentifier,
            bundleVersion: envelope.bundleVersion,
            manifest: envelope.manifest,
            workflow: envelope.workflow,
            workflowContentDigest: sha256(data),
            representation: .singleFile
        )
    }

    private static func validate(githubRelease reference: PluginGitHubReleaseReference?) throws {
        guard let reference else { return }
        let safeRepositoryComponent = { (value: String) in
            !value.isEmpty && value.utf8.count <= 100 && value.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil
        }
        let safeTag = !reference.tagName.isEmpty && reference.tagName != "." && reference.tagName != ".."
            && reference.tagName.utf8.count <= 255
            && reference.tagName.range(of: #"^[A-Za-z0-9._/-]+$"#, options: .regularExpression) != nil
        let safeAssetName = !reference.assetName.isEmpty && reference.assetName.utf8.count <= 255
            && !reference.assetName.contains("/") && !reference.assetName.contains("\\")
            && !reference.assetName.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        guard safeRepositoryComponent(reference.owner), safeRepositoryComponent(reference.repository), safeTag,
              safeAssetName, !reference.owner.hasPrefix("."), !reference.repository.hasPrefix(".") else {
            throw PluginPackageInspectionError.invalidGitHubReleaseReference
        }
    }

    private static func digest(infoData: Data, manifestData: Data, workflowData: Data) -> String {
        var bytes = Data()
        for (name, data) in [("Info.plist", infoData), ("manifest.json", manifestData), ("workflow.json", workflowData)] {
            bytes.append(contentsOf: name.utf8)
            bytes.append(0)
            var length = UInt64(data.count).bigEndian
            withUnsafeBytes(of: &length) { bytes.append(contentsOf: $0) }
            bytes.append(data)
        }
        return sha256(bytes)
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func validate(
        manifest: PluginPackageManifest,
        bundleInfo: PluginPackageBundleInfo
    ) throws {
        guard manifest.formatVersion == PluginPackageManifest.currentFormatVersion else {
            throw PluginPackageInspectionError.unsupportedManifestVersion(manifest.formatVersion)
        }
        guard isValidBundleIdentifier(manifest.plugin.identifier),
              manifest.plugin.identifier == bundleInfo.bundleIdentifier else {
            throw PluginPackageInspectionError.bundleIdentifierMismatch(
                manifestIdentifier: manifest.plugin.identifier,
                bundleIdentifier: bundleInfo.bundleIdentifier
            )
        }
        guard !manifest.plugin.version.isEmpty,
              manifest.plugin.version.utf8.count <= 64,
              manifest.plugin.version == bundleInfo.shortVersion else {
            throw PluginPackageInspectionError.bundleVersionMismatch(
                manifestVersion: manifest.plugin.version,
                bundleVersion: bundleInfo.shortVersion
            )
        }
        guard !manifest.plugin.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              manifest.plugin.displayName.utf8.count <= 256,
              manifest.plugin.summary.utf8.count <= 8_192,
              manifest.plugin.publisherDisplayName?.utf8.count ?? 0 <= 256 else {
            throw PluginPackageInspectionError.invalidDisplayMetadata
        }

        var capabilityIdentifiers = Set<String>()
        for requirement in manifest.capabilityRequirements {
            guard capabilityIdentifiers.insert(requirement.capability.identifier).inserted else {
                throw PluginPackageInspectionError.duplicateCapability(requirement.capability.identifier)
            }
            guard PluginWirePayloadFormat.isJSON(requirement.capability.requestFormatIdentifier),
                  PluginWirePayloadFormat.isJSON(requirement.capability.responseFormatIdentifier) else {
                throw PluginPackageInspectionError.unsupportedCapabilityPayloadFormat(requirement.capability.identifier)
            }
        }
    }

    private static func isValidBundleIdentifier(_ identifier: String) -> Bool {
        let components = identifier.split(separator: ".", omittingEmptySubsequences: false)
        guard components.count >= 2, identifier.utf8.count <= 255 else { return false }
        return components.allSatisfy { component in
            guard let first = component.utf8.first,
                  (first >= 65 && first <= 90) || (first >= 97 && first <= 122) else { return false }
            return component.utf8.allSatisfy { byte in
                (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122) ||
                    (byte >= 48 && byte <= 57) || byte == 45
            }
        }
    }

    private static func requireDirectory(_ url: URL, role: PackagePathRole) throws {
        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        } catch {
            throw PluginPackageInspectionError.missingPath(role)
        }
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw PluginPackageInspectionError.invalidPathType(role)
        }
    }

    @discardableResult
    private static func requireOnlyEntries(
        at directoryURL: URL,
        allowing allowedNames: Set<String>,
        role: PackagePathRole
    ) throws -> Set<String> {
        let entries: [String]
        do {
            entries = try FileManager.default.contentsOfDirectory(atPath: directoryURL.path)
        } catch {
            throw PluginPackageInspectionError.missingPath(role)
        }
        let names = Set(entries)
        if let unexpected = names.subtracting(allowedNames).sorted().first {
            throw PluginPackageInspectionError.unexpectedEntry(role, unexpected)
        }
        return names
    }

    private static func readRegularFile(
        _ url: URL,
        role: PackagePathRole,
        maximumBytes: Int
    ) throws -> Data {
        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        } catch {
            throw PluginPackageInspectionError.missingPath(role)
        }
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw PluginPackageInspectionError.invalidPathType(role)
        }
        guard let fileSize = values.fileSize, fileSize >= 0, fileSize <= maximumBytes else {
            throw PluginPackageInspectionError.fileTooLarge(role, limit: maximumBytes)
        }
        do {
            let data = try Data(contentsOf: url)
            guard data.count <= maximumBytes else {
                throw PluginPackageInspectionError.fileTooLarge(role, limit: maximumBytes)
            }
            return data
        } catch let error as PluginPackageInspectionError {
            throw error
        } catch {
            throw PluginPackageInspectionError.unreadablePath(role, String(describing: error))
        }
    }
}

public enum PluginPackageInspectionError: Error, Equatable, Sendable {
    case wrongFileExtension
    case missingPath(PackagePathRole)
    case invalidPathType(PackagePathRole)
    case unexpectedEntry(PackagePathRole, String)
    case fileTooLarge(PackagePathRole, limit: Int)
    case unreadablePath(PackagePathRole, String)
    case invalidInfoPlist(String)
    case invalidBundlePackageType(String)
    case invalidManifest(String)
    case invalidWorkflow(String)
    case invalidPackageFile(String)
    case unsupportedPackageFileVersion(Int)
    case invalidGitHubReleaseReference
    case unsupportedManifestVersion(Int)
    case bundleIdentifierMismatch(manifestIdentifier: String, bundleIdentifier: String)
    case bundleVersionMismatch(manifestVersion: String, bundleVersion: String)
    case invalidDisplayMetadata
    case duplicateCapability(String)
    case unsupportedCapabilityPayloadFormat(String)
}

public enum PackagePathRole: String, Sendable {
    case package
    case contents
    case resources
    case signatureResources
    case infoPlist
    case manifest
    case workflow
}

private struct PluginPackageBundleInfo: Decodable {
    let packageType: String
    let bundleIdentifier: String
    let shortVersion: String

    enum CodingKeys: String, CodingKey {
        case packageType = "CFBundlePackageType"
        case bundleIdentifier = "CFBundleIdentifier"
        case shortVersion = "CFBundleShortVersionString"
    }
}
