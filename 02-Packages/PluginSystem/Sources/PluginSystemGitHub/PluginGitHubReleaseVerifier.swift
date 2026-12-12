import CryptoKit
import Foundation
import PluginSystemPackage

/// GitHub facts returned after a public Release asset's exact bytes match its API digest.
public struct PluginGitHubReleaseProvenance: Codable, Hashable, Sendable {
    public struct PublisherIdentity: Codable, Hashable, Sendable {
        public let repositoryID: Int64
        public let repositoryOwnerAccountID: Int64
        public let assetUploaderAccountID: Int64

        public init(repositoryID: Int64, repositoryOwnerAccountID: Int64, assetUploaderAccountID: Int64) {
            self.repositoryID = repositoryID
            self.repositoryOwnerAccountID = repositoryOwnerAccountID
            self.assetUploaderAccountID = assetUploaderAccountID
        }
    }

    public let repositoryFullName: String
    public let repositoryID: Int64
    public let repositoryOwnerLogin: String
    public let repositoryOwnerAccountID: Int64
    public let releaseID: Int64
    public let releaseTagName: String
    public let releaseAuthorLogin: String
    public let releaseAuthorAccountID: Int64
    public let assetID: Int64
    public let assetName: String
    public let assetUploaderLogin: String
    public let assetUploaderAccountID: Int64
    public let sha256: String
    public let verifiedAt: Date

    public var publisherIdentity: PublisherIdentity {
        PublisherIdentity(
            repositoryID: repositoryID,
            repositoryOwnerAccountID: repositoryOwnerAccountID,
            assetUploaderAccountID: assetUploaderAccountID
        )
    }

    /// Compares the artifact identity while allowing a fresh verification timestamp.
    public func confirmsSameReleaseAsset(as other: Self) -> Bool {
        repositoryID == other.repositoryID
            && repositoryOwnerAccountID == other.repositoryOwnerAccountID
            && repositoryOwnerLogin == other.repositoryOwnerLogin
            && releaseID == other.releaseID
            && releaseTagName == other.releaseTagName
            && releaseAuthorAccountID == other.releaseAuthorAccountID
            && releaseAuthorLogin == other.releaseAuthorLogin
            && assetID == other.assetID
            && assetName == other.assetName
            && assetUploaderLogin == other.assetUploaderLogin
            && sha256 == other.sha256
            && assetUploaderAccountID == other.assetUploaderAccountID
    }

    /// Confirms that an installed file still matches both the trusted Release hint
    /// and the exact SHA-256 recorded when the user approved this publisher.
    public func matches(
        reference: PluginGitHubReleaseReference,
        packageContentDigest: String
    ) -> Bool {
        repositoryFullName.caseInsensitiveCompare("\(reference.owner)/\(reference.repository)") == .orderedSame
            && releaseTagName == reference.tagName
            && assetName == reference.assetName
            && sha256 == "sha256:\(packageContentDigest)"
    }
}

public enum PluginGitHubReleaseVerificationError: LocalizedError, Equatable, Sendable {
    case packageHasNoGitHubReleaseReference
    case packageIsNotSingleFile
    case requestFailed(String)
    case unexpectedHTTPStatus(Int)
    case invalidGitHubResponse(String)
    case repositoryMismatch
    case releaseMismatch
    case releaseAssetNotFound(String)
    case releaseAssetDigestUnavailable
    case packageBytesDoNotMatchInspection
    case releaseAssetDigestMismatch(expected: String, actual: String)

    public var errorDescription: String? {
        switch self {
        case .packageHasNoGitHubReleaseReference:
            "插件没有声明 GitHub Release 来源。"
        case .packageIsNotSingleFile:
            "GitHub Release 摘要只能核对单文件 .emugin 或旧版单文件 .emplugin；目录包仍沿用本机内容信任。"
        case let .requestFailed(reason):
            "无法连接 GitHub 公共 Release API：\(reason)"
        case let .unexpectedHTTPStatus(status):
            "GitHub Release API 返回 HTTP \(status)。"
        case let .invalidGitHubResponse(reason):
            "GitHub Release API 响应无法验证：\(reason)"
        case .repositoryMismatch:
            "GitHub 仓库名称或所有者与插件包声明不一致。"
        case .releaseMismatch:
            "GitHub Release 标签与插件包声明不一致。"
        case let .releaseAssetNotFound(name):
            "GitHub Release 中找不到附件 \(name)。"
        case .releaseAssetDigestUnavailable:
            "此 GitHub Release 附件没有可用的 SHA-256 摘要，不能标记为已验证来源。"
        case .packageBytesDoNotMatchInspection:
            "插件文件在静态检查后发生变化；请重新打开并检查。"
        case let .releaseAssetDigestMismatch(expected, actual):
            "导入文件与 GitHub Release 附件摘要不匹配（GitHub：\(expected)，本地：\(actual)）。"
        }
    }
}

/// Resolves package-supplied coordinates only against api.github.com and binds the
/// returned Release asset digest to the exact bytes selected by the user.
public struct PluginGitHubReleaseVerifier: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func verify(
        package: PluginPackage,
        packageFileData: Data,
        verifiedAt: Date = Date()
    ) async throws -> PluginGitHubReleaseProvenance {
        guard package.representation == .singleFile else {
            throw PluginGitHubReleaseVerificationError.packageIsNotSingleFile
        }
        guard let reference = package.manifest.githubRelease else {
            throw PluginGitHubReleaseVerificationError.packageHasNoGitHubReleaseReference
        }
        let inspectedDigest = SHA256.hash(data: packageFileData).map { String(format: "%02x", $0) }.joined()
        guard inspectedDigest == package.workflowContentDigest else {
            throw PluginGitHubReleaseVerificationError.packageBytesDoNotMatchInspection
        }

        let repository: RepositoryResponse = try await get(
            path: "/repos/\(reference.owner)/\(reference.repository)"
        )
        guard repository.id > 0,
              repository.owner.id > 0,
              repository.fullName.caseInsensitiveCompare("\(reference.owner)/\(reference.repository)") == .orderedSame,
              repository.owner.login.caseInsensitiveCompare(reference.owner) == .orderedSame else {
            throw PluginGitHubReleaseVerificationError.repositoryMismatch
        }

        let encodedTag = reference.tagName.addingPercentEncoding(
            withAllowedCharacters: CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/%?#"))
        ) ?? ""
        guard !encodedTag.isEmpty else {
            throw PluginGitHubReleaseVerificationError.invalidGitHubResponse("invalid release tag")
        }
        let release: ReleaseResponse = try await get(
            path: "/repos/\(reference.owner)/\(reference.repository)/releases/tags/\(encodedTag)"
        )
        guard release.id > 0,
              release.tagName == reference.tagName,
              release.author.id > 0,
              !release.author.login.isEmpty else {
            throw PluginGitHubReleaseVerificationError.releaseMismatch
        }
        guard let asset = release.assets.first(where: { $0.name == reference.assetName }) else {
            throw PluginGitHubReleaseVerificationError.releaseAssetNotFound(reference.assetName)
        }
        guard asset.id > 0,
              let uploader = asset.uploader,
              uploader.id > 0,
              !uploader.login.isEmpty else {
            throw PluginGitHubReleaseVerificationError.invalidGitHubResponse("Release asset has no uploader account")
        }
        guard let apiDigest = asset.digest?.lowercased(), apiDigest.hasPrefix("sha256:") else {
            throw PluginGitHubReleaseVerificationError.releaseAssetDigestUnavailable
        }
        let localDigest = "sha256:" + inspectedDigest
        guard apiDigest == localDigest else {
            throw PluginGitHubReleaseVerificationError.releaseAssetDigestMismatch(
                expected: apiDigest,
                actual: localDigest
            )
        }

        return PluginGitHubReleaseProvenance(
            repositoryFullName: repository.fullName,
            repositoryID: repository.id,
            repositoryOwnerLogin: repository.owner.login,
            repositoryOwnerAccountID: repository.owner.id,
            releaseID: release.id,
            releaseTagName: release.tagName,
            releaseAuthorLogin: release.author.login,
            releaseAuthorAccountID: release.author.id,
            assetID: asset.id,
            assetName: asset.name,
            assetUploaderLogin: uploader.login,
            assetUploaderAccountID: uploader.id,
            sha256: localDigest,
            verifiedAt: verifiedAt
        )
    }

    private func get<Response: Decodable>(path: String) async throws -> Response {
        guard let url = URL(string: "https://api.github.com\(path)") else {
            throw PluginGitHubReleaseVerificationError.invalidGitHubResponse("invalid API URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2026-03-10", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("eMathica PluginSystem", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw PluginGitHubReleaseVerificationError.requestFailed(String(describing: error))
        }
        guard let http = response as? HTTPURLResponse else {
            throw PluginGitHubReleaseVerificationError.invalidGitHubResponse("missing HTTP status")
        }
        guard http.statusCode == 200 else {
            throw PluginGitHubReleaseVerificationError.unexpectedHTTPStatus(http.statusCode)
        }
        guard data.count <= 2 * 1_024 * 1_024 else {
            throw PluginGitHubReleaseVerificationError.invalidGitHubResponse("response exceeds 2 MiB")
        }
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw PluginGitHubReleaseVerificationError.invalidGitHubResponse(String(describing: error))
        }
    }
}

private struct RepositoryResponse: Decodable {
    let id: Int64
    let fullName: String
    let owner: AccountResponse

    enum CodingKeys: String, CodingKey {
        case id
        case fullName = "full_name"
        case owner
    }
}

private struct ReleaseResponse: Decodable {
    let id: Int64
    let tagName: String
    let author: AccountResponse
    let assets: [ReleaseAssetResponse]

    enum CodingKeys: String, CodingKey {
        case id
        case tagName = "tag_name"
        case author
        case assets
    }
}

private struct ReleaseAssetResponse: Decodable {
    let id: Int64
    let name: String
    let digest: String?
    let uploader: AccountResponse?
}

private struct AccountResponse: Decodable {
    let id: Int64
    let login: String
}
