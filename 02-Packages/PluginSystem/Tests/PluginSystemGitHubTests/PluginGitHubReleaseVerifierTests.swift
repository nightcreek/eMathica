import Foundation
import CryptoKit
import PluginSystemGitHub
import PluginSystemPackage
import PluginSystemWorkflow
import PluginSystemWire
import Testing

@Suite("GitHub Release provenance verification")
struct PluginGitHubReleaseVerifierTests {
    @Test func recordsReleaseAndPublisherFactsOnlyWhenAssetDigestMatchesExactFileBytes() async throws {
        let fixture = try GitHubPackageFixture()
        defer { fixture.remove() }
        let verifiedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let session = StubURLProtocol.makeSession(responses: try fixture.responses())
        defer { session.invalidateAndCancel() }

        let provenance = try await PluginGitHubReleaseVerifier(session: session).verify(
            package: fixture.package,
            packageFileData: fixture.data,
            verifiedAt: verifiedAt
        )
        let requestTrace = StubURLProtocol.requestTrace(for: session)

        #expect(requestTrace.map(\.method) == ["GET", "GET"])
        #expect(requestTrace.map(\.path) == [
            "/repos/NightCreek/PlaneSampling",
            "/repos/NightCreek/PlaneSampling/releases/tags/v1.2.0"
        ])
        #expect(requestTrace.map(\.apiVersionHeader) == ["2026-03-10", "2026-03-10"])
        #expect(provenance.repositoryFullName == "NightCreek/PlaneSampling")
        #expect(provenance.repositoryID == 101)
        #expect(provenance.repositoryOwnerLogin == "NightCreek")
        #expect(provenance.repositoryOwnerAccountID == 202)
        #expect(provenance.releaseID == 303)
        #expect(provenance.releaseTagName == "v1.2.0")
        #expect(provenance.releaseAuthorLogin == "release-author")
        #expect(provenance.releaseAuthorAccountID == 404)
        #expect(provenance.assetID == 505)
        #expect(provenance.assetName == "PlaneSampling.emugin")
        #expect(provenance.assetUploaderLogin == "asset-uploader")
        #expect(provenance.assetUploaderAccountID == 606)
        #expect(provenance.sha256 == "sha256:\(fixture.digest)")
        #expect(provenance.verifiedAt == verifiedAt)
        #expect(provenance.publisherIdentity.repositoryID == 101)
        #expect(provenance.publisherIdentity.repositoryOwnerAccountID == 202)
        #expect(provenance.publisherIdentity.assetUploaderAccountID == 606)
        #expect(provenance.matches(
            reference: try #require(fixture.package.manifest.githubRelease),
            packageContentDigest: fixture.digest
        ))
    }

    @Test func rejectsWhenGitHubAssetDigestDoesNotMatchSelectedPackageBytes() async throws {
        let fixture = try GitHubPackageFixture()
        defer { fixture.remove() }
        let wrongDigest = "sha256:" + String(repeating: "0", count: 64)
        let session = StubURLProtocol.makeSession(responses: try fixture.responses(digest: .value(wrongDigest)))
        defer { session.invalidateAndCancel() }

        await #expect(throws: PluginGitHubReleaseVerificationError.releaseAssetDigestMismatch(
            expected: wrongDigest,
            actual: "sha256:\(fixture.digest)"
        )) {
            try await PluginGitHubReleaseVerifier(session: session).verify(
                package: fixture.package,
                packageFileData: fixture.data
            )
        }
    }

    @Test func refusesToMarkReleaseVerifiedWhenGitHubOmitsAssetDigest() async throws {
        let fixture = try GitHubPackageFixture()
        defer { fixture.remove() }
        let session = StubURLProtocol.makeSession(responses: try fixture.responses(digest: .missing))
        defer { session.invalidateAndCancel() }

        await #expect(throws: PluginGitHubReleaseVerificationError.releaseAssetDigestUnavailable) {
            try await PluginGitHubReleaseVerifier(session: session).verify(
                package: fixture.package,
                packageFileData: fixture.data
            )
        }
    }

    @Test func rejectsRepositoryWhoseIdentityDoesNotMatchPackageCoordinates() async throws {
        let fixture = try GitHubPackageFixture()
        defer { fixture.remove() }
        let session = StubURLProtocol.makeSession(responses: try fixture.responses(repositoryFullName: "another/repository"))
        defer { session.invalidateAndCancel() }

        await #expect(throws: PluginGitHubReleaseVerificationError.repositoryMismatch) {
            try await PluginGitHubReleaseVerifier(session: session).verify(
                package: fixture.package,
                packageFileData: fixture.data
            )
        }
    }

    @Test func rejectsReleaseWhenReturnedTagDiffersFromDeclaredTag() async throws {
        let fixture = try GitHubPackageFixture()
        defer { fixture.remove() }
        let session = StubURLProtocol.makeSession(responses: try fixture.responses(tagName: "v9.9.9"))
        defer { session.invalidateAndCancel() }

        await #expect(throws: PluginGitHubReleaseVerificationError.releaseMismatch) {
            try await PluginGitHubReleaseVerifier(session: session).verify(
                package: fixture.package,
                packageFileData: fixture.data
            )
        }
    }

    @Test func rejectsReleaseWhenRequestedPackageAssetIsMissing() async throws {
        let fixture = try GitHubPackageFixture()
        defer { fixture.remove() }
        let session = StubURLProtocol.makeSession(responses: try fixture.responses(assetName: "other.emugin"))
        defer { session.invalidateAndCancel() }

        await #expect(throws: PluginGitHubReleaseVerificationError.releaseAssetNotFound("PlaneSampling.emugin")) {
            try await PluginGitHubReleaseVerifier(session: session).verify(
                package: fixture.package,
                packageFileData: fixture.data
            )
        }
    }

    @Test func rejectsReleaseAssetWithoutQueryableUploaderIdentity() async throws {
        let fixture = try GitHubPackageFixture()
        defer { fixture.remove() }
        let session = StubURLProtocol.makeSession(responses: try fixture.responses(includeUploader: false))
        defer { session.invalidateAndCancel() }

        await #expect(throws: PluginGitHubReleaseVerificationError.invalidGitHubResponse(
            "Release asset has no uploader account"
        )) {
            try await PluginGitHubReleaseVerifier(session: session).verify(
                package: fixture.package,
                packageFileData: fixture.data
            )
        }
    }

    @Test func reportsGitHubHTTPFailureWithoutTreatingPackageAsVerified() async throws {
        let fixture = try GitHubPackageFixture()
        defer { fixture.remove() }
        let session = StubURLProtocol.makeSession(
            responses: try fixture.responses(),
            statusCode: 503
        )
        defer { session.invalidateAndCancel() }

        await #expect(throws: PluginGitHubReleaseVerificationError.unexpectedHTTPStatus(503)) {
            try await PluginGitHubReleaseVerifier(session: session).verify(
                package: fixture.package,
                packageFileData: fixture.data
            )
        }
    }

    @Test func rejectsPackageBytesChangedAfterStaticInspectionBeforeMakingRequests() async throws {
        let fixture = try GitHubPackageFixture()
        defer { fixture.remove() }
        let session = StubURLProtocol.makeSession(responses: try fixture.responses())
        defer { session.invalidateAndCancel() }
        var changedData = fixture.data
        changedData.append(0)

        await #expect(throws: PluginGitHubReleaseVerificationError.packageBytesDoNotMatchInspection) {
            try await PluginGitHubReleaseVerifier(session: session).verify(
                package: fixture.package,
                packageFileData: changedData
            )
        }
        #expect(StubURLProtocol.requestCount(for: session) == 0)
    }
}

private struct GitHubPackageFixture {
    let root: URL
    let url: URL
    let data: Data
    let digest: String
    let package: PluginPackage

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PluginGitHubReleaseFixture-\(UUID().uuidString)", isDirectory: true)
        url = root.appendingPathComponent("PlaneSampling.emugin")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let operation = PluginWireOperationDescriptor(
            identifier: "example.plane.sampling.inspect",
            contractVersion: "1",
            requestFormatIdentifier: "application/json",
            responseFormatIdentifier: "application/json"
        )
        let manifest = PluginPackageManifest(
            plugin: PluginPackageDescriptor(
                identifier: "example.plugin.plane-sampling",
                version: "1.2.0",
                displayName: "Plane Sampling",
                summary: "Checks Plane sampling output."
            ),
            capabilityRequirements: [
                PluginWireCapabilityRequirementDescriptor(capability: operation, requirement: .required)
            ],
            githubRelease: PluginGitHubReleaseReference(
                owner: "NightCreek",
                repository: "PlaneSampling",
                tagName: "v1.2.0",
                assetName: "PlaneSampling.emugin"
            )
        )
        let workflow = PluginWorkflowDefinition(
            steps: [PluginWorkflowStep(
                identifier: "inspect",
                operation: operation,
                request: .literal(.object(["sampleCount": .number(8)]))
            )],
            result: .output(.init(stepIdentifier: "inspect"))
        )
        let envelope = PluginPackageFileEnvelope(
            bundleIdentifier: "example.plugin.plane-sampling",
            bundleVersion: "1.2.0",
            manifest: manifest,
            workflow: workflow
        )
        data = try JSONEncoder().encode(envelope)
        digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        try data.write(to: url)
        package = try PluginPackageInspector.inspect(at: url)
    }

    func responses(
        repositoryFullName: String = "NightCreek/PlaneSampling",
        tagName: String = "v1.2.0",
        assetName: String = "PlaneSampling.emugin",
        includeUploader: Bool = true,
        digest: AssetDigest = .matching
    ) throws -> [String: StubHTTPResponse] {
        let resolvedDigest: Any
        switch digest {
        case .matching:
            resolvedDigest = "sha256:\(self.digest)"
        case .missing:
            resolvedDigest = NSNull()
        case let .value(value):
            resolvedDigest = value
        }
        let uploader: Any = includeUploader ? ["id": 606, "login": "asset-uploader"] : NSNull()
        let repository = [
            "id": 101,
            "full_name": repositoryFullName,
            "owner": ["id": 202, "login": "NightCreek"]
        ] as [String: Any]
        let release = [
            "id": 303,
            "tag_name": tagName,
            "author": ["id": 404, "login": "release-author"],
            "assets": [[
                "id": 505,
                "name": assetName,
                "digest": resolvedDigest,
                "uploader": uploader
            ]]
        ] as [String: Any]
        return [
            "/repos/NightCreek/PlaneSampling": StubHTTPResponse(statusCode: 200, body: try JSONSerialization.data(withJSONObject: repository)),
            "/repos/NightCreek/PlaneSampling/releases/tags/v1.2.0": StubHTTPResponse(statusCode: 200, body: try JSONSerialization.data(withJSONObject: release))
        ]
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

private enum AssetDigest {
    case matching
    case missing
    case value(String)
}

private struct StubHTTPResponse: Sendable {
    let statusCode: Int
    let body: Data
}

private struct StubRequestTrace: Equatable, Sendable {
    let method: String
    let path: String
    let apiVersionHeader: String
}

private final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    private static let registry = StubRegistry()
    private static let header = "X-eMathica-Test-Route"

    static func makeSession(
        responses: [String: StubHTTPResponse],
        statusCode: Int? = nil
    ) -> URLSession {
        let identifier = UUID().uuidString
        registry.register(identifier: identifier, responses: responses, statusCode: statusCode)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        configuration.httpAdditionalHeaders = [header: identifier]
        return URLSession(configuration: configuration)
    }

    static func requestCount(for session: URLSession) -> Int {
        guard let identifier = session.configuration.httpAdditionalHeaders?[header] as? String else { return -1 }
        return registry.requestCount(identifier: identifier)
    }

    static func requestTrace(for session: URLSession) -> [StubRequestTrace] {
        guard let identifier = session.configuration.httpAdditionalHeaders?[header] as? String else { return [] }
        return registry.requestTrace(identifier: identifier)
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "api.github.com"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let identifier = request.value(forHTTPHeaderField: Self.header) ?? ""
        let path = request.url?.path ?? ""
        Self.registry.record(
            identifier: identifier,
            trace: StubRequestTrace(
                method: request.httpMethod ?? "",
                path: path,
                apiVersionHeader: request.value(forHTTPHeaderField: "X-GitHub-Api-Version") ?? ""
            )
        )
        guard let stub = Self.registry.response(identifier: identifier, path: path) else {
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: stub.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class StubRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var routes: [String: [String: StubHTTPResponse]] = [:]
    private var overrides: [String: Int] = [:]
    private var counts: [String: Int] = [:]
    private var traces: [String: [StubRequestTrace]] = [:]

    func register(identifier: String, responses: [String: StubHTTPResponse], statusCode: Int?) {
        lock.lock()
        defer { lock.unlock() }
        routes[identifier] = responses
        if let statusCode { overrides[identifier] = statusCode }
        counts[identifier] = 0
        traces[identifier] = []
    }

    func record(identifier: String, trace: StubRequestTrace) {
        lock.lock()
        defer { lock.unlock() }
        traces[identifier, default: []].append(trace)
    }

    func requestTrace(identifier: String) -> [StubRequestTrace] {
        lock.lock()
        defer { lock.unlock() }
        return traces[identifier, default: []]
    }

    func response(identifier: String, path: String) -> StubHTTPResponse? {
        lock.lock()
        defer { lock.unlock() }
        counts[identifier, default: 0] += 1
        guard let response = routes[identifier]?[path] else { return nil }
        guard let status = overrides[identifier] else { return response }
        return StubHTTPResponse(statusCode: status, body: response.body)
    }

    func requestCount(identifier: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return counts[identifier, default: 0]
    }
}
