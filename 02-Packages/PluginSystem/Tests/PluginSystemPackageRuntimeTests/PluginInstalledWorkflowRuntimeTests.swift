import Foundation
import PluginSystem
import PluginSystemGitHub
import PluginSystemPackage
import PluginSystemPackageRuntime
import PluginSystemPackageStore
import PluginSystemPackageTrust
import PluginSystemTransport
import PluginSystemWire
import PluginSystemWorkflow
import Testing

private struct RuntimeRequest: Codable, Sendable {
    let value: Int
}

private struct RuntimeResponse: Codable, Sendable {
    let value: Int
}

@MainActor
@Suite("Installed workflow runtime")
struct PluginInstalledWorkflowRuntimeTests {
    private let operation = PluginWireOperationDescriptor(
        identifier: "example.runtime.increment",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )

    @Test func manuallyTrustedInstalledPackageRunsOnlyWithAnApprovedBinding() async throws {
        let fixture = try await makeFixture()
        defer { fixture.remove() }
        try await trustAndInstall(fixture)
        let installedPreview = try #require(await fixture.runtime.inspectInstalledPackage(
            identifier: fixture.preview.candidate.packageIdentifier
        ))
        guard case .trusted? = installedPreview.trustResolution else {
            Issue.record("The installed package should preserve the user's digest trust decision.")
            return
        }
        let calls = RuntimeCallCounter()
        let binding = try makeBinding(calls: calls)

        let report = try await fixture.runtime.executeInstalledPackage(
            identifier: fixture.preview.candidate.packageIdentifier,
            expectedContentDigest: fixture.preview.candidate.workflowContentDigest,
            authorizedOperationIdentifiers: [operation.identifier],
            capabilityBindings: [binding]
        )

        #expect(report.status == .completed)
        #expect(report.result == .number(5))
        #expect(await calls.values == 1)
        #expect(fixture.runtime.sessions.activeSessionCount == 0)
    }

    @Test func legacyDirectoryPackageCanBeTrustedInstalledAndRun() async throws {
        let fixture = try await makeFixture(form: .legacyDirectory)
        defer { fixture.remove() }
        #expect(fixture.preview.package.representation == .directoryBundle)
        #expect(fixture.preview.trustResolution == .untrusted)
        try await trustAndInstall(fixture)

        let installedURL = try #require(await fixture.packageLibrary.installedPackageURL(
            for: fixture.preview.candidate.packageIdentifier
        ))
        #expect(installedURL.pathExtension == PluginPackageInspector.fileExtension)
        #expect(try PluginPackageInspector.inspect(at: installedURL).representation == .directoryBundle)

        let calls = RuntimeCallCounter()
        let report = try await fixture.runtime.executeInstalledPackage(
            identifier: fixture.preview.candidate.packageIdentifier,
            expectedContentDigest: fixture.preview.candidate.workflowContentDigest,
            authorizedOperationIdentifiers: [operation.identifier],
            capabilityBindings: [try makeBinding(calls: calls)]
        )

        #expect(report.status == .completed)
        #expect(report.result == .number(5))
        #expect(await calls.values == 1)
        #expect(fixture.runtime.sessions.activeSessionCount == 0)
    }

    @Test func changedLegacyDirectoryPackageRequiresRetrustBeforeReplacementAndRun() async throws {
        let fixture = try await makeFixture(form: .legacyDirectory)
        defer { fixture.remove() }
        try await trustAndInstall(fixture)
        let originalDigest = fixture.preview.candidate.workflowContentDigest
        let updatedPackageData = try makePackageData(
            packageIdentifier: fixture.preview.candidate.packageIdentifier,
            packageVersion: "1.0.1",
            summary: "Updated legacy directory workflow"
        )
        try writeLegacyDirectoryPackage(updatedPackageData, at: fixture.packageURL)

        let changedPreview = try await fixture.importCoordinator.inspect(fixture.packageURL)
        guard case let .identityChanged(previousRecord) = changedPreview.trustResolution else {
            Issue.record("Changed directory package contents must require a new trust decision")
            return
        }
        #expect(previousRecord.workflowContentDigest == originalDigest)
        do {
            _ = try await fixture.importCoordinator.trust(changedPreview)
            Issue.record("A changed directory package must not inherit its prior manual trust")
        } catch PluginPackageImportError.identityChangeRequiresConfirmation(
            let packageIdentifier
        ) {
            #expect(packageIdentifier == changedPreview.candidate.packageIdentifier)
        }

        let replacementRecord = try await fixture.importCoordinator.trust(
            changedPreview,
            replacingIdentity: true
        )
        #expect(replacementRecord.workflowContentDigest == changedPreview.candidate.workflowContentDigest)
        let installedURL = try await fixture.importCoordinator.install(changedPreview)
        let installedPackage = try PluginPackageInspector.inspect(at: installedURL)
        #expect(installedPackage.representation == .directoryBundle)
        #expect(installedPackage.manifest.plugin.version == "1.0.1")

        let calls = RuntimeCallCounter()
        let report = try await fixture.runtime.executeInstalledPackage(
            identifier: changedPreview.candidate.packageIdentifier,
            expectedContentDigest: changedPreview.candidate.workflowContentDigest,
            authorizedOperationIdentifiers: [operation.identifier],
            capabilityBindings: [try makeBinding(calls: calls)]
        )

        #expect(report.status == .completed)
        #expect(report.result == .number(5))
        #expect(await calls.values == 1)
        #expect(fixture.runtime.sessions.activeSessionCount == 0)
    }

    @Test func revokingTrustPreventsFurtherExecution() async throws {
        let fixture = try await makeFixture()
        defer { fixture.remove() }
        try await trustAndInstall(fixture)
        _ = try await fixture.importCoordinator.revoke(
            packageIdentifier: fixture.preview.candidate.packageIdentifier
        )
        let calls = RuntimeCallCounter()

        await #expect(throws: PluginInstalledWorkflowRuntimeError.packageNotTrusted(
            fixture.preview.candidate.packageIdentifier
        )) {
            try await fixture.runtime.executeInstalledPackage(
                identifier: fixture.preview.candidate.packageIdentifier,
                expectedContentDigest: fixture.preview.candidate.workflowContentDigest,
                authorizedOperationIdentifiers: [operation.identifier],
                capabilityBindings: [try makeBinding(calls: calls)]
            )
        }

        #expect(await calls.values == 0)
        #expect(fixture.runtime.sessions.activeSessionCount == 0)
    }

    @Test func changedInstalledBytesCannotUseThePreviousApproval() async throws {
        let fixture = try await makeFixture()
        defer { fixture.remove() }
        try await trustAndInstall(fixture)
        let installedURL = try #require(await fixture.packageLibrary.installedPackageURL(
            for: fixture.preview.candidate.packageIdentifier
        ))
        let changedData = try makePackageData(
            packageIdentifier: fixture.preview.candidate.packageIdentifier,
            packageVersion: "1.0.1",
            summary: "Changed workflow contents"
        )
        try changedData.write(to: installedURL, options: .atomic)
        let calls = RuntimeCallCounter()

        await #expect(throws: PluginInstalledWorkflowRuntimeError.packageContentChanged(
            fixture.preview.candidate.packageIdentifier
        )) {
            try await fixture.runtime.executeInstalledPackage(
                identifier: fixture.preview.candidate.packageIdentifier,
                expectedContentDigest: fixture.preview.candidate.workflowContentDigest,
                authorizedOperationIdentifiers: [operation.identifier],
                capabilityBindings: [try makeBinding(calls: calls)]
            )
        }

        #expect(await calls.values == 0)
        #expect(fixture.runtime.sessions.activeSessionCount == 0)
    }

    @Test func requiredCapabilitiesNeedAnExplicitPerRunGrant() async throws {
        let fixture = try await makeFixture()
        defer { fixture.remove() }
        try await trustAndInstall(fixture)
        let calls = RuntimeCallCounter()

        await #expect(throws: PluginInstalledWorkflowRuntimeError.requiredCapabilitiesNotAuthorized([
            operation.identifier
        ])) {
            try await fixture.runtime.executeInstalledPackage(
                identifier: fixture.preview.candidate.packageIdentifier,
                expectedContentDigest: fixture.preview.candidate.workflowContentDigest,
                authorizedOperationIdentifiers: [],
                capabilityBindings: []
            )
        }

        #expect(await calls.values == 0)
        #expect(fixture.runtime.sessions.activeSessionCount == 0)
    }

    @Test func packageTrustChangeWaitsForAndCancelsItsActiveWorkflow() async throws {
        let fixture = try await makeFixture()
        defer { fixture.remove() }
        try await trustAndInstall(fixture)
        let gate = RuntimeCancellationGate()
        let binding = try makeBlockingBinding(gate: gate)
        let packageIdentifier = fixture.preview.candidate.packageIdentifier
        let run = Task {
            try await fixture.runtime.executeInstalledPackage(
                identifier: packageIdentifier,
                expectedContentDigest: fixture.preview.candidate.workflowContentDigest,
                authorizedOperationIdentifiers: [operation.identifier],
                capabilityBindings: [binding]
            )
        }

        await gate.waitUntilStarted()
        let trustMutation = Task {
            try await fixture.runtime.sessions.withPackageSessionsEnded(for: packageIdentifier) {
                try await fixture.trustStore.revoke(packageIdentifier: packageIdentifier)
            }
        }
        let report = try await run.value
        #expect(report.status == .cancelled)
        #expect(try await trustMutation.value)
        #expect(fixture.runtime.sessions.activeSessionCount == 0)

        await #expect(throws: PluginInstalledWorkflowRuntimeError.packageNotTrusted(packageIdentifier)) {
            try await fixture.runtime.executeInstalledPackage(
                identifier: packageIdentifier,
                expectedContentDigest: fixture.preview.candidate.workflowContentDigest,
                authorizedOperationIdentifiers: [operation.identifier],
                capabilityBindings: [binding]
            )
        }
    }

    private func makeFixture(
        form: RuntimePackageForm = .singleFile,
        packageVersion: String = "1.0.0"
    ) async throws -> RuntimeFixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PluginInstalledWorkflowRuntimeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let packageURL = root.appendingPathComponent(
            "RuntimeFixture.\(form.fileExtension)",
            isDirectory: form == .legacyDirectory
        )
        let packageData = try makePackageData(
            packageIdentifier: "org.emathica.tests.runtime.fixture",
            packageVersion: packageVersion,
            summary: "Runtime integration fixture"
        )
        switch form {
        case .singleFile:
            try packageData.write(to: packageURL)
        case .legacyDirectory:
            try writeLegacyDirectoryPackage(packageData, at: packageURL)
        }

        let resourceAccess = AlwaysAvailableResourceAccess()
        let signatureInspector = UnsignedPluginPackageSignatureInspector()
        let trustStore = PluginPackageTrustStore(fileURL: root.appendingPathComponent("trusted-packages.json"))
        let packageLibrary = PluginPackageLibrary(
            directoryURL: root.appendingPathComponent("Installed", isDirectory: true),
            signatureInspector: signatureInspector,
            resourceAccess: resourceAccess
        )
        let importCoordinator = PluginPackageImportCoordinator(
            trustStore: trustStore,
            packageLibrary: packageLibrary,
            signatureInspector: signatureInspector,
            resourceAccess: resourceAccess
        )
        let preview = try await importCoordinator.inspect(packageURL)
        let runtimeImportCoordinator = PluginPackageImportCoordinator(
            trustStore: trustStore,
            packageLibrary: packageLibrary,
            signatureInspector: signatureInspector,
            resourceAccess: DeniedExternalResourceAccess()
        )
        let runtime = PluginInstalledWorkflowRuntime(
            importCoordinator: runtimeImportCoordinator
        )
        return RuntimeFixture(
            root: root,
            packageURL: packageURL,
            packageLibrary: packageLibrary,
            importCoordinator: importCoordinator,
            trustStore: trustStore,
            preview: preview,
            runtime: runtime
        )
    }

    private func trustAndInstall(_ fixture: RuntimeFixture) async throws {
        _ = try await fixture.importCoordinator.trust(fixture.preview)
        _ = try await fixture.importCoordinator.install(fixture.preview)
    }

    private func makeBinding(calls: RuntimeCallCounter) throws -> PluginWireCapabilityBinding {
        try PluginWireCapabilityBinding(
            operation: operation,
            capability: PluginCapability<RuntimeRequest, RuntimeResponse>(
                descriptor: PluginCapabilityDescriptor(
                    identifier: operation.identifier,
                    contractVersion: operation.contractVersion,
                    requirement: .required
                )
            ) { request, _ in
                await calls.increment()
                return RuntimeResponse(value: request.value + 1)
            }
        )
    }

    private func makeBlockingBinding(gate: RuntimeCancellationGate) throws -> PluginWireCapabilityBinding {
        try PluginWireCapabilityBinding(
            operation: operation,
            capability: PluginCapability<RuntimeRequest, RuntimeResponse>(
                descriptor: PluginCapabilityDescriptor(
                    identifier: operation.identifier,
                    contractVersion: operation.contractVersion,
                    requirement: .required
                )
            ) { request, _ in
                try await gate.blockUntilCancelled()
                return RuntimeResponse(value: request.value + 1)
            }
        )
    }

    private func makePackageData(
        packageIdentifier: String,
        packageVersion: String,
        summary: String
    ) throws -> Data {
        let manifest = PluginPackageManifest(
            plugin: PluginPackageDescriptor(
                identifier: packageIdentifier,
                version: packageVersion,
                displayName: "Runtime test fixture",
                summary: summary
            ),
            capabilityRequirements: [
                PluginWireCapabilityRequirementDescriptor(
                    capability: operation,
                    requirement: .required
                )
            ]
        )
        let workflow = PluginWorkflowDefinition(
            steps: [
                PluginWorkflowStep(
                    identifier: "increment",
                    operation: operation,
                    request: .literal(.object(["value": .number(4)]))
                )
            ],
            result: .output(PluginWorkflowOutputReference(stepIdentifier: "increment", jsonPointer: "/value"))
        )
        let envelope = PluginPackageFileEnvelope(
            bundleIdentifier: packageIdentifier,
            bundleVersion: packageVersion,
            manifest: manifest,
            workflow: workflow
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(envelope)
    }

    private func writeLegacyDirectoryPackage(_ envelopeData: Data, at packageURL: URL) throws {
        let envelope = try JSONDecoder().decode(PluginPackageFileEnvelope.self, from: envelopeData)
        let contentsURL = packageURL.appendingPathComponent("Contents", isDirectory: true)
        let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

        let info: [String: String] = [
            "CFBundlePackageType": "BNDL",
            "CFBundleIdentifier": envelope.bundleIdentifier,
            "CFBundleShortVersionString": envelope.bundleVersion,
        ]
        let infoData = try PropertyListSerialization.data(
            fromPropertyList: info,
            format: .xml,
            options: 0
        )
        try infoData.write(to: contentsURL.appendingPathComponent("Info.plist"))

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(envelope.manifest)
            .write(to: resourcesURL.appendingPathComponent("manifest.json"))
        try encoder.encode(envelope.workflow)
            .write(to: resourcesURL.appendingPathComponent("workflow.json"))
    }
}

private enum RuntimePackageForm: Equatable {
    case singleFile
    case legacyDirectory

    var fileExtension: String {
        switch self {
        case .singleFile: PluginPackageInspector.singleFileExtension
        case .legacyDirectory: PluginPackageInspector.fileExtension
        }
    }
}

@MainActor
private struct RuntimeFixture {
    let root: URL
    let packageURL: URL
    let packageLibrary: PluginPackageLibrary
    let importCoordinator: PluginPackageImportCoordinator
    let trustStore: PluginPackageTrustStore
    let preview: PluginPackageImportPreview
    let runtime: PluginInstalledWorkflowRuntime

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

private struct AlwaysAvailableResourceAccess: PluginPackageResourceAccessing {
    func startAccessing(_ url: URL) -> Bool { true }
    func stopAccessing(_ url: URL) {}
}

private struct DeniedExternalResourceAccess: PluginPackageResourceAccessing {
    func startAccessing(_ url: URL) -> Bool { false }
    func stopAccessing(_ url: URL) {}
}

private actor RuntimeCallCounter {
    private(set) var values = 0

    func increment() { values += 1 }
}

private actor RuntimeCancellationGate {
    private var started = false
    private var startWaiters: [CheckedContinuation<Void, Never>] = []

    func waitUntilStarted() async {
        if started { return }
        await withCheckedContinuation { continuation in
            startWaiters.append(continuation)
        }
    }

    func blockUntilCancelled() async throws {
        started = true
        let waiters = startWaiters
        startWaiters.removeAll()
        waiters.forEach { $0.resume() }
        try await Task.sleep(for: .seconds(30))
    }
}
