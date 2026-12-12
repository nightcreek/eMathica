import Foundation
import PluginSystemGitHub
import PluginSystemPackage
import PluginSystemPackageStore
import PluginSystemPackageTrust
import PluginSystemWire
import PluginSystemWorkflow
import Testing

@Suite("Plugin package import coordinator")
struct PluginPackageImportCoordinatorTests {
    @Test func manualTrustAndInstallRequireAnExplicitDecision() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        let sourceURL = try fixture.copySingleFileFixture()
        let coordinator = fixture.importCoordinator()

        let preview = try await coordinator.inspect(sourceURL)

        #expect(preview.trustResolution == .untrusted)
        #expect(preview.githubVerificationMessage == nil)
        do {
            _ = try await coordinator.install(preview)
            Issue.record("An untrusted package must not be installed")
        } catch PluginPackageImportError.packageNotTrusted(let packageIdentifier) {
            #expect(packageIdentifier == preview.candidate.packageIdentifier)
        }

        let record = try await coordinator.trust(preview)
        #expect(record.workflowContentDigest == preview.candidate.workflowContentDigest)
        let installedURL = try await coordinator.install(preview)
        let installedPackage = try PluginPackageInspector.inspect(at: installedURL)

        #expect(installedPackage.representation == .singleFile)
        #expect(installedPackage.workflowContentDigest == preview.candidate.workflowContentDigest)
    }

    @Test func changedIdentityRequiresAnExplicitReplacementDecision() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        let coordinator = fixture.importCoordinator()
        let originalPreview = try await coordinator.inspect(fixture.sourceURL)
        _ = try await coordinator.trust(originalPreview)
        let originalInstallURL = try await coordinator.install(originalPreview)
        let originalInstalledPackage = try PluginPackageInspector.inspect(at: originalInstallURL)
        #expect(originalInstalledPackage.workflowContentDigest == originalPreview.candidate.workflowContentDigest)

        try fixture.writePackage(version: "2.0.0")
        let changedPreview = try await coordinator.inspect(fixture.sourceURL)
        guard case let .identityChanged(previousRecord) = changedPreview.trustResolution else {
            Issue.record("Expected the changed package identity to require confirmation")
            return
        }
        #expect(previousRecord.workflowContentDigest == originalPreview.candidate.workflowContentDigest)

        do {
            _ = try await coordinator.trust(changedPreview)
            Issue.record("A changed package identity must require confirmation")
        } catch PluginPackageImportError.identityChangeRequiresConfirmation(let packageIdentifier) {
            #expect(packageIdentifier == changedPreview.candidate.packageIdentifier)
        }

        do {
            _ = try await coordinator.install(changedPreview)
            Issue.record("A changed package must not replace the installed version before reapproval")
        } catch PluginPackageImportError.packageNotTrusted(let packageIdentifier) {
            #expect(packageIdentifier == changedPreview.candidate.packageIdentifier)
        }

        let replacement = try await coordinator.trust(changedPreview, replacingIdentity: true)
        #expect(replacement.workflowContentDigest == changedPreview.candidate.workflowContentDigest)
        let replacementURL = try await coordinator.install(changedPreview)
        let replacementPackage = try PluginPackageInspector.inspect(at: replacementURL)
        #expect(replacementPackage.manifest.plugin.version == "2.0.0")
        #expect(replacementPackage.workflowContentDigest == changedPreview.candidate.workflowContentDigest)
    }

    @Test func revocationAfterPreviewPreventsInstallation() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        let sourceURL = try fixture.copySingleFileFixture()
        let coordinator = fixture.importCoordinator()
        let preview = try await coordinator.inspect(sourceURL)
        _ = try await coordinator.trust(preview)
        _ = try await coordinator.revoke(packageIdentifier: preview.candidate.packageIdentifier)

        do {
            _ = try await coordinator.install(preview)
            Issue.record("A revoked package must not be installed")
        } catch PluginPackageImportError.packageNotTrusted(let packageIdentifier) {
            #expect(packageIdentifier == preview.candidate.packageIdentifier)
        }
    }

    @Test func githubReleaseUpdateContinuesSamePublisherAndRequiresReapprovalAfterUploaderChanges() async throws {
        let fixture = try GitHubReleaseImportFixture()
        defer { fixture.remove() }

        let versionOne = try fixture.writePackage(version: "1.0.0", tagName: "v1.0.0")
        let firstSession = ImportGitHubURLProtocol.makeSession(
            responses: try fixture.responses(for: versionOne, releaseID: 303, assetID: 505, uploaderID: 606)
        )
        defer { firstSession.invalidateAndCancel() }
        let firstCoordinator = fixture.coordinator(session: firstSession)
        let firstPreview = try await firstCoordinator.inspect(fixture.packageURL)

        #expect(firstPreview.githubVerificationMessage == nil)
        #expect(firstPreview.candidate.githubProvenance?.assetUploaderAccountID == 606)
        #expect(firstPreview.trustResolution == .untrusted)
        let firstTrust = try await firstCoordinator.trust(firstPreview)
        let firstInstalledURL = try await firstCoordinator.install(firstPreview)
        #expect(try PluginPackageInspector.inspect(at: firstInstalledURL).manifest.plugin.version == "1.0.0")

        let versionTwo = try fixture.writePackage(version: "2.0.0", tagName: "v2.0.0")
        let secondSession = ImportGitHubURLProtocol.makeSession(
            responses: try fixture.responses(for: versionTwo, releaseID: 304, assetID: 506, uploaderID: 606)
        )
        defer { secondSession.invalidateAndCancel() }
        let secondCoordinator = fixture.coordinator(session: secondSession)
        let secondPreview = try await secondCoordinator.inspect(fixture.packageURL)
        guard case let .trusted(secondTrust)? = secondPreview.trustResolution else {
            Issue.record("A new Release from the same GitHub repository and uploader should retain trust")
            return
        }

        #expect(secondPreview.githubVerificationMessage == nil)
        #expect(abs(secondTrust.trustedAt.timeIntervalSince(firstTrust.trustedAt)) < 1)
        #expect(secondTrust.lastObservedVersion == "2.0.0")
        #expect(secondTrust.workflowContentDigest == versionTwo.workflowContentDigest)
        #expect(secondTrust.githubProvenance?.releaseID == 304)
        #expect(secondTrust.githubProvenance?.assetUploaderAccountID == 606)
        let secondInstalledURL = try await secondCoordinator.install(secondPreview)
        #expect(try PluginPackageInspector.inspect(at: secondInstalledURL).manifest.plugin.version == "2.0.0")

        let versionThree = try fixture.writePackage(version: "3.0.0", tagName: "v3.0.0")
        let thirdSession = ImportGitHubURLProtocol.makeSession(
            responses: try fixture.responses(for: versionThree, releaseID: 305, assetID: 507, uploaderID: 607)
        )
        defer { thirdSession.invalidateAndCancel() }
        let thirdCoordinator = fixture.coordinator(session: thirdSession)
        let thirdPreview = try await thirdCoordinator.inspect(fixture.packageURL)
        guard case let .identityChanged(previousRecord)? = thirdPreview.trustResolution else {
            Issue.record("A changed GitHub asset uploader must require explicit reapproval")
            return
        }

        #expect(previousRecord.githubProvenance?.assetUploaderAccountID == 606)
        #expect(thirdPreview.installedVersion == "2.0.0")
        do {
            _ = try await thirdCoordinator.trust(thirdPreview)
            Issue.record("A changed GitHub publisher must not be trusted without explicit replacement")
        } catch PluginPackageImportError.identityChangeRequiresConfirmation(let packageIdentifier) {
            #expect(packageIdentifier == thirdPreview.candidate.packageIdentifier)
        }
        do {
            _ = try await thirdCoordinator.install(thirdPreview)
            Issue.record("An unconfirmed GitHub publisher change must not replace the installed version")
        } catch PluginPackageImportError.packageNotTrusted(let packageIdentifier) {
            #expect(packageIdentifier == thirdPreview.candidate.packageIdentifier)
        }
        #expect(try PluginPackageInspector.inspect(at: secondInstalledURL).manifest.plugin.version == "2.0.0")

        let thirdTrust = try await thirdCoordinator.trust(thirdPreview, replacingIdentity: true)
        #expect(thirdTrust.githubProvenance?.assetUploaderAccountID == 607)
        let thirdInstalledURL = try await thirdCoordinator.install(thirdPreview)
        #expect(try PluginPackageInspector.inspect(at: thirdInstalledURL).manifest.plugin.version == "3.0.0")
    }

    @Test func changedGitHubReleaseAssetAfterPreviewPreventsInstallationAndPreservesExistingVersion() async throws {
        let fixture = try GitHubReleaseImportFixture()
        defer { fixture.remove() }

        let versionOne = try fixture.writePackage(version: "1.0.0", tagName: "v1.0.0")
        let initialSession = ImportGitHubURLProtocol.makeSession(
            responses: try fixture.responses(for: versionOne, releaseID: 303, assetID: 505, uploaderID: 606)
        )
        defer { initialSession.invalidateAndCancel() }
        let initialCoordinator = fixture.coordinator(session: initialSession)
        let initialPreview = try await initialCoordinator.inspect(fixture.packageURL)
        _ = try await initialCoordinator.trust(initialPreview)
        let installedURL = try await initialCoordinator.install(initialPreview)

        let versionTwo = try fixture.writePackage(version: "2.0.0", tagName: "v2.0.0")
        let previewResponses = try fixture.responses(
            for: versionTwo,
            releaseID: 304,
            assetID: 506,
            uploaderID: 606
        )
        let changedAssetResponses = try fixture.responses(
            for: versionTwo,
            releaseID: 305,
            assetID: 507,
            uploaderID: 606
        )
        let session = ImportGitHubURLProtocol.makeSession(
            responseSequences: try fixture.responseSequences(first: previewResponses, then: changedAssetResponses)
        )
        defer { session.invalidateAndCancel() }
        let coordinator = fixture.coordinator(session: session)
        let preview = try await coordinator.inspect(fixture.packageURL)

        #expect(preview.githubVerificationMessage == nil)
        guard case .trusted = preview.trustResolution else {
            Issue.record("A new Release from the same publisher should keep the package trusted")
            return
        }
        #expect(preview.installedVersion == "1.0.0")

        do {
            _ = try await coordinator.install(preview)
            Issue.record("Installation must reject a Release asset that changed after preview")
        } catch PluginPackageLibraryError.packageChangedDuringInstall {
            // The second verification returned a different Release/asset identity.
        }

        #expect(try PluginPackageInspector.inspect(at: installedURL).manifest.plugin.version == "1.0.0")
    }
}

private extension PluginPackageLibraryFixture {
    func copySingleFileFixture() throws -> URL {
        guard let bundledFixture = Bundle.module.url(
            forResource: "PlaneSamplingInspection",
            withExtension: "emugin"
        ) else {
            throw ImportFixtureError.missingSingleFileFixture
        }
        let destination = root.appendingPathComponent("PlaneSamplingInspection.emugin")
        try FileManager.default.copyItem(at: bundledFixture, to: destination)
        return destination
    }

    func importCoordinator() -> PluginPackageImportCoordinator {
        let signatureInspector = UnsignedPluginPackageSignatureInspector()
        let resourceAccess = ImportCoordinatorGrantedResourceAccess()
        let library = PluginPackageLibrary(
            directoryURL: libraryDirectory,
            signatureInspector: signatureInspector,
            resourceAccess: resourceAccess
        )
        let trustStore = PluginPackageTrustStore(
            fileURL: root.appendingPathComponent("trusted-packages.json")
        )
        return PluginPackageImportCoordinator(
            trustStore: trustStore,
            packageLibrary: library,
            signatureInspector: signatureInspector,
            resourceAccess: resourceAccess
        )
    }
}

private struct ImportCoordinatorGrantedResourceAccess: PluginPackageResourceAccessing {
    func startAccessing(_ url: URL) -> Bool { true }
    func stopAccessing(_ url: URL) {}
}

private enum ImportFixtureError: Error {
    case missingSingleFileFixture
    case missingGitHubReleaseReference
    case mismatchedGitHubResponseRoutes
}

private struct GitHubReleaseImportFixture {
    let root: URL
    let packageURL: URL
    let libraryURL: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("GitHubReleaseImport-\(UUID().uuidString)", isDirectory: true)
        packageURL = root.appendingPathComponent("Sampling.emugin")
        libraryURL = root.appendingPathComponent("Installed", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func writePackage(version: String, tagName: String) throws -> PluginPackage {
        let operation = PluginWireOperationDescriptor(
            identifier: "example.plane.sampling.inspect",
            contractVersion: "1",
            requestFormatIdentifier: "application/json",
            responseFormatIdentifier: "application/json"
        )
        let manifest = PluginPackageManifest(
            plugin: PluginPackageDescriptor(
                identifier: "example.plugin.github-sampling",
                version: version,
                displayName: "GitHub Sampling",
                summary: "Verifies the package import trust path."
            ),
            capabilityRequirements: [
                PluginWireCapabilityRequirementDescriptor(capability: operation, requirement: .required)
            ],
            githubRelease: PluginGitHubReleaseReference(
                owner: "nightcreek",
                repository: "Sampling",
                tagName: tagName,
                assetName: "Sampling.emugin"
            )
        )
        let workflow = PluginWorkflowDefinition(
            steps: [PluginWorkflowStep(
                identifier: "inspect",
                operation: operation,
                request: .literal(.object(["limit": .number(16)]))
            )],
            result: .output(.init(stepIdentifier: "inspect"))
        )
        let envelope = PluginPackageFileEnvelope(
            bundleIdentifier: "example.plugin.github-sampling",
            bundleVersion: version,
            manifest: manifest,
            workflow: workflow
        )
        try JSONEncoder().encode(envelope).write(to: packageURL, options: .atomic)
        return try PluginPackageInspector.inspect(at: packageURL)
    }

    func responses(
        for package: PluginPackage,
        releaseID: Int,
        assetID: Int,
        uploaderID: Int
    ) throws -> [String: Data] {
        guard let release = package.manifest.githubRelease else {
            throw ImportFixtureError.missingGitHubReleaseReference
        }
        let repository = [
            "id": 101,
            "full_name": "nightcreek/Sampling",
            "owner": ["id": 202, "login": "nightcreek"]
        ] as [String: Any]
        let releaseResponse = [
            "id": releaseID,
            "tag_name": release.tagName,
            "author": ["id": 404, "login": "release-author"],
            "assets": [[
                "id": assetID,
                "name": release.assetName,
                "digest": "sha256:\(package.workflowContentDigest)",
                "uploader": ["id": uploaderID, "login": "asset-uploader-\(uploaderID)"]
            ]]
        ] as [String: Any]
        return [
            "/repos/nightcreek/Sampling": try JSONSerialization.data(withJSONObject: repository),
            "/repos/nightcreek/Sampling/releases/tags/\(release.tagName)": try JSONSerialization.data(withJSONObject: releaseResponse)
        ]
    }

    func responseSequences(first: [String: Data], then second: [String: Data]) throws -> [String: [Data]] {
        guard Set(first.keys) == Set(second.keys) else {
            throw ImportFixtureError.mismatchedGitHubResponseRoutes
        }
        var sequences: [String: [Data]] = [:]
        for (path, firstResponse) in first {
            guard let secondResponse = second[path] else {
                throw ImportFixtureError.mismatchedGitHubResponseRoutes
            }
            sequences[path] = [firstResponse, secondResponse]
        }
        return sequences
    }

    func coordinator(session: URLSession) -> PluginPackageImportCoordinator {
        let signatureInspector = UnsignedPluginPackageSignatureInspector()
        let resourceAccess = ImportCoordinatorGrantedResourceAccess()
        let releaseVerifier = PluginGitHubReleaseVerifier(session: session)
        let library = PluginPackageLibrary(
            directoryURL: libraryURL,
            signatureInspector: signatureInspector,
            resourceAccess: resourceAccess,
            releaseVerifier: releaseVerifier
        )
        let trustStore = PluginPackageTrustStore(fileURL: root.appendingPathComponent("trusted-packages.json"))
        return PluginPackageImportCoordinator(
            trustStore: trustStore,
            packageLibrary: library,
            signatureInspector: signatureInspector,
            resourceAccess: resourceAccess,
            releaseVerifier: releaseVerifier
        )
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

private struct ImportGitHubHTTPResponse: Sendable {
    let body: Data
}

private final class ImportGitHubURLProtocol: URLProtocol, @unchecked Sendable {
    private static let registry = ImportGitHubResponseRegistry()
    private static let sessionHeader = "X-eMathica-Import-Test-Session"

    static func makeSession(responses: [String: Data]) -> URLSession {
        makeSession(responseSequences: responses.mapValues { [$0] })
    }

    static func makeSession(responseSequences: [String: [Data]]) -> URLSession {
        let identifier = UUID().uuidString
        registry.register(
            identifier: identifier,
            responses: responseSequences.mapValues { $0.map(ImportGitHubHTTPResponse.init(body:)) }
        )
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ImportGitHubURLProtocol.self]
        configuration.httpAdditionalHeaders = [sessionHeader: identifier]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "api.github.com"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let identifier = request.value(forHTTPHeaderField: Self.sessionHeader) ?? ""
        let path = request.url?.path ?? ""
        guard let stub = Self.registry.response(identifier: identifier, path: path),
              let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class ImportGitHubResponseRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [String: [String: [ImportGitHubHTTPResponse]]] = [:]
    private var responseIndices: [String: [String: Int]] = [:]

    func register(identifier: String, responses: [String: [ImportGitHubHTTPResponse]]) {
        lock.lock()
        defer { lock.unlock() }
        self.responses[identifier] = responses
        responseIndices[identifier] = [:]
    }

    func response(identifier: String, path: String) -> ImportGitHubHTTPResponse? {
        lock.lock()
        defer { lock.unlock() }
        guard let sequence = responses[identifier]?[path], !sequence.isEmpty else { return nil }
        var indices = responseIndices[identifier] ?? [:]
        let index = indices[path, default: 0]
        indices[path] = index + 1
        responseIndices[identifier] = indices
        return sequence[min(index, sequence.count - 1)]
    }
}
