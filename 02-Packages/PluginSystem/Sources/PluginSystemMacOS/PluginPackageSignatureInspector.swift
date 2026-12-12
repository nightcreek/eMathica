import Foundation
import PluginSystemPackage
import PluginSystemPackageStore
import PluginSystemPackageTrust
import Security

public enum PluginPackageSignatureInspectionError: LocalizedError, Equatable, Sendable {
    case wrongBundleIdentifier(expected: String, actual: String?)
    case codeCannotBeRead(status: Int32)
    case invalidSignature(status: Int32)
    case signingIdentifierMismatch(expected: String, actual: String)

    public var errorDescription: String? {
        switch self {
        case let .wrongBundleIdentifier(expected, actual):
            "插件包 bundle identifier 不匹配（期望：\(expected)，实际：\(actual ?? "缺失")）。"
        case let .codeCannotBeRead(status):
            "无法读取插件包签名信息（Security 状态码：\(status)）。"
        case let .invalidSignature(status):
            "插件包签名无效（Security 状态码：\(status)）。"
        case let .signingIdentifierMismatch(expected, actual):
            "插件包签名标识与清单不匹配（期望：\(expected)，实际：\(actual)）。"
        }
    }
}

/// Verifies static code identity only. It never loads or executes bundle contents.
public struct PluginPackageSignatureInspector: Sendable {
    public init() {}

    public func inspect(_ package: PluginPackage) throws -> PluginPackageSignatureFacts {
        guard package.representation == .directoryBundle else {
            return PluginPackageSignatureFacts(hasValidCodeSignature: false, publisherIdentity: nil)
        }
        let infoURL = package.bundleURL.appendingPathComponent("Contents/Info.plist")
        let info = NSDictionary(contentsOf: infoURL) as? [String: Any]
        guard info?["CFBundleIdentifier"] as? String == package.bundleIdentifier else {
            throw PluginPackageSignatureInspectionError.wrongBundleIdentifier(
                expected: package.bundleIdentifier,
                actual: info?["CFBundleIdentifier"] as? String
            )
        }

        var staticCode: SecStaticCode?
        let createStatus = SecStaticCodeCreateWithPath(package.bundleURL as CFURL, SecCSFlags(), &staticCode)
        guard createStatus == errSecSuccess, let staticCode else {
            throw PluginPackageSignatureInspectionError.codeCannotBeRead(status: createStatus)
        }

        let validityStatus = SecStaticCodeCheckValidity(staticCode, SecCSFlags(), nil)
        if validityStatus == errSecCSUnsigned {
            return PluginPackageSignatureFacts(hasValidCodeSignature: false, publisherIdentity: nil)
        }
        guard validityStatus == errSecSuccess else {
            throw PluginPackageSignatureInspectionError.invalidSignature(status: validityStatus)
        }

        var rawSigningInformation: CFDictionary?
        let informationStatus = SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &rawSigningInformation
        )
        guard informationStatus == errSecSuccess,
              let signingInformation = rawSigningInformation as? [CFString: Any],
              let signingIdentifier = signingInformation[kSecCodeInfoIdentifier] as? String,
              !signingIdentifier.isEmpty else {
            throw PluginPackageSignatureInspectionError.invalidSignature(status: informationStatus)
        }
        guard signingIdentifier == package.bundleIdentifier else {
            throw PluginPackageSignatureInspectionError.signingIdentifierMismatch(
                expected: package.bundleIdentifier,
                actual: signingIdentifier
            )
        }

        guard let teamIdentifier = signingInformation[kSecCodeInfoTeamIdentifier] as? String,
              !teamIdentifier.isEmpty else {
            return PluginPackageSignatureFacts(hasValidCodeSignature: true, publisherIdentity: nil)
        }

        return PluginPackageSignatureFacts(
            hasValidCodeSignature: true,
            publisherIdentity: PluginPackageCodeIdentity(
                bundleIdentifier: package.bundleIdentifier,
                teamIdentifier: teamIdentifier,
                signingIdentifier: signingIdentifier
            )
        )
    }
}

extension PluginPackageSignatureInspector: PluginPackageSignatureInspecting {}
