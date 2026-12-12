import Foundation
import Security

/// The code-signing identity read from a signed app or app-extension bundle.
public struct PluginCodeIdentity: Codable, Equatable, Hashable, Sendable {
    public let bundleIdentifier: String
    public let teamIdentifier: String
    public let signingIdentifier: String

    public init(bundleIdentifier: String, teamIdentifier: String, signingIdentifier: String) {
        self.bundleIdentifier = bundleIdentifier
        self.teamIdentifier = teamIdentifier
        self.signingIdentifier = signingIdentifier
    }
}

/// One extension point implementation discovered inside a user-selected Provider App.
public struct PluginProviderExtensionCandidate: Equatable, Hashable, Identifiable, Sendable {
    public let provider: PluginCodeIdentity
    public let plugin: PluginCodeIdentity
    public let extensionPointIdentifier: String
    public let displayName: String
    public let shortVersion: String?
    public let buildVersion: String?

    public var id: String { plugin.bundleIdentifier }

    init(
        provider: PluginCodeIdentity,
        plugin: PluginCodeIdentity,
        extensionPointIdentifier: String,
        displayName: String,
        shortVersion: String?,
        buildVersion: String?
    ) {
        self.provider = provider
        self.plugin = plugin
        self.extensionPointIdentifier = extensionPointIdentifier
        self.displayName = displayName
        self.shortVersion = shortVersion
        self.buildVersion = buildVersion
    }
}

public enum PluginProviderAppInspectionError: LocalizedError, Equatable, Sendable {
    case notApplicationBundle
    case missingBundleIdentifier
    case codeCannotBeRead(status: Int32)
    case invalidCodeSignature(status: Int32)
    case unsignedCode
    case missingTeamIdentifier
    case missingSigningIdentifier
    case extensionPublisherMismatch(bundleIdentifier: String)

    public var errorDescription: String? {
        switch self {
        case .notApplicationBundle:
            "所选项目不是 .app 应用包。"
        case .missingBundleIdentifier:
            "应用包缺少有效的 bundle identifier。"
        case let .codeCannotBeRead(status):
            "无法读取应用包的签名信息（Security 状态码：\(status)）。"
        case let .invalidCodeSignature(status):
            "应用包的代码签名无效（Security 状态码：\(status)）。"
        case .unsignedCode:
            "应用包没有代码签名。"
        case .missingTeamIdentifier:
            "应用签名未提供 Team ID，无法验证插件发布者身份。"
        case .missingSigningIdentifier:
            "应用签名缺少 signing identifier，无法验证插件身份。"
        case let .extensionPublisherMismatch(bundleIdentifier):
            "扩展 \(bundleIdentifier) 的发布者与 Provider App 的 Team ID 不一致。"
        }
    }
}

/// Inspects only app-extension bundles nested in the Provider App chosen by the user.
/// A candidate is returned only after both the Provider App and extension signatures pass validation.
public struct PluginProviderAppInspector: Sendable {
    public init() {}

    public func inspect(
        providerAppURL: URL,
        extensionPointIdentifier: String
    ) throws -> [PluginProviderExtensionCandidate] {
        guard providerAppURL.isFileURL, providerAppURL.pathExtension.lowercased() == "app" else {
            throw PluginProviderAppInspectionError.notApplicationBundle
        }

        let providerInfo = try infoDictionary(for: providerAppURL)
        guard let providerBundleIdentifier = providerInfo["CFBundleIdentifier"] as? String,
              !providerBundleIdentifier.isEmpty else {
            throw PluginProviderAppInspectionError.missingBundleIdentifier
        }
        let providerSigning = try signingIdentity(at: providerAppURL, bundleIdentifier: providerBundleIdentifier)

        var candidates: [PluginProviderExtensionCandidate] = []
        for directoryName in ["PlugIns", "Extensions"] {
            let extensionDirectory = providerAppURL
                .appendingPathComponent("Contents", isDirectory: true)
                .appendingPathComponent(directoryName, isDirectory: true)
            guard FileManager.default.fileExists(atPath: extensionDirectory.path) else { continue }

            let entries = try FileManager.default.contentsOfDirectory(
                at: extensionDirectory,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
            for extensionURL in entries where extensionURL.pathExtension.lowercased() == "appex" {
                let extensionInfo = try infoDictionary(for: extensionURL)
                let attributes = extensionInfo["EXAppExtensionAttributes"] as? [String: Any]
                guard attributes?["EXExtensionPointIdentifier"] as? String == extensionPointIdentifier else {
                    continue
                }
                guard let extensionBundleIdentifier = extensionInfo["CFBundleIdentifier"] as? String,
                      !extensionBundleIdentifier.isEmpty else {
                    throw PluginProviderAppInspectionError.missingBundleIdentifier
                }

                let pluginSigning = try signingIdentity(
                    at: extensionURL,
                    bundleIdentifier: extensionBundleIdentifier
                )
                guard pluginSigning.teamIdentifier == providerSigning.teamIdentifier else {
                    throw PluginProviderAppInspectionError.extensionPublisherMismatch(
                        bundleIdentifier: extensionBundleIdentifier
                    )
                }

                candidates.append(PluginProviderExtensionCandidate(
                    provider: providerSigning,
                    plugin: pluginSigning,
                    extensionPointIdentifier: extensionPointIdentifier,
                    displayName: extensionInfo["CFBundleDisplayName"] as? String
                        ?? extensionInfo["CFBundleName"] as? String
                        ?? extensionBundleIdentifier,
                    shortVersion: extensionInfo["CFBundleShortVersionString"] as? String,
                    buildVersion: extensionInfo["CFBundleVersion"] as? String
                ))
            }
        }

        return candidates.sorted { $0.plugin.bundleIdentifier < $1.plugin.bundleIdentifier }
    }

    private func infoDictionary(for bundleURL: URL) throws -> [String: Any] {
        guard let bundle = Bundle(url: bundleURL), let info = bundle.infoDictionary else {
            throw PluginProviderAppInspectionError.missingBundleIdentifier
        }
        return info
    }

    private func signingIdentity(at codeURL: URL, bundleIdentifier: String) throws -> PluginCodeIdentity {
        var staticCode: SecStaticCode?
        let createStatus = SecStaticCodeCreateWithPath(codeURL as CFURL, SecCSFlags(), &staticCode)
        guard createStatus == errSecSuccess, let staticCode else {
            throw PluginProviderAppInspectionError.codeCannotBeRead(status: createStatus)
        }

        let validityStatus = SecStaticCodeCheckValidity(staticCode, SecCSFlags(), nil)
        guard validityStatus == errSecSuccess else {
            if validityStatus == errSecCSUnsigned {
                throw PluginProviderAppInspectionError.unsignedCode
            }
            throw PluginProviderAppInspectionError.invalidCodeSignature(status: validityStatus)
        }

        var rawSigningInformation: CFDictionary?
        let informationStatus = SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &rawSigningInformation
        )
        guard informationStatus == errSecSuccess,
              let signingInformation = rawSigningInformation as? [CFString: Any] else {
            throw PluginProviderAppInspectionError.invalidCodeSignature(status: informationStatus)
        }
        guard let teamIdentifier = signingInformation[kSecCodeInfoTeamIdentifier] as? String,
              !teamIdentifier.isEmpty else {
            throw PluginProviderAppInspectionError.missingTeamIdentifier
        }
        guard let signingIdentifier = signingInformation[kSecCodeInfoIdentifier] as? String,
              !signingIdentifier.isEmpty else {
            throw PluginProviderAppInspectionError.missingSigningIdentifier
        }

        return PluginCodeIdentity(
            bundleIdentifier: bundleIdentifier,
            teamIdentifier: teamIdentifier,
            signingIdentifier: signingIdentifier
        )
    }
}
