import Foundation
import PluginSystemPackage
import PluginSystemPackageTrust
import PluginSystemPackageStore
import PluginSystemWire
import PluginSystemWorkflow
import Testing

@Suite("Plugin package library")
struct PluginPackageLibraryTests {
    @Test func installsSingleFileEmuginForCrossPlatformHost() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        let sourceURL = fixture.root.appendingPathComponent("PlaneSamplingInspection.emugin")
        let bundledFixture = try #require(
            Bundle.module.url(forResource: "PlaneSamplingInspection", withExtension: "emugin")
        )
        try FileManager.default.copyItem(at: bundledFixture, to: sourceURL)
        let package = try PluginPackageInspector.inspect(at: sourceURL)
        let candidate = PluginPackageTrustCandidate(
            package: package,
            signature: PluginPackageSignatureFacts(hasValidCodeSignature: false, publisherIdentity: nil)
        )
        let library = fixture.library()

        let installedURL = try await library.install(from: sourceURL, expectedCandidate: candidate)

        #expect(try PluginPackageInspector.inspect(at: installedURL).representation == .singleFile)
        #expect(try await library.installedPackages().map(\.manifest.plugin.identifier) == [candidate.packageIdentifier])
    }

    @Test func installsValidatedPackageIntoLibrary() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        let library = fixture.library()
        let candidate = try fixture.trustCandidate()

        let installedURL = try await library.install(from: fixture.sourceURL, expectedCandidate: candidate)

        #expect(installedURL.standardizedFileURL.path == fixture.libraryDirectory
            .appendingPathComponent("example.plugin.sampling.emplugin", isDirectory: true)
            .standardizedFileURL.path)
        #expect(try PluginPackageInspector.inspect(at: installedURL).manifest.plugin.version == "1.0.0")
        #expect(try await library.installedPackages().map(\.manifest.plugin.identifier) == ["example.plugin.sampling"])
    }

    @Test func replacesSameIdentityWithValidatedNewVersionAndRemovesBackup() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        let library = fixture.library()
        let versionOne = try fixture.trustCandidate(version: "1.0.0")
        _ = try await library.install(from: fixture.sourceURL, expectedCandidate: versionOne)

        try fixture.writePackage(version: "2.0.0")
        let versionTwo = try fixture.trustCandidate(version: "2.0.0")
        let installedURL = try await library.install(from: fixture.sourceURL, expectedCandidate: versionTwo)

        #expect(try PluginPackageInspector.inspect(at: installedURL).manifest.plugin.version == "2.0.0")
        let entries = try FileManager.default.contentsOfDirectory(
            at: fixture.libraryDirectory,
            includingPropertiesForKeys: nil
        )
        #expect(entries.map(\.lastPathComponent) == ["example.plugin.sampling.emplugin"])
    }

    @Test func failedReplacementRestoresThePreviouslyInstalledPackage() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        let initialCandidate = try fixture.trustCandidate(version: "1.0.0")
        let initialLibrary = fixture.library()
        let installedURL = try await initialLibrary.install(
            from: fixture.sourceURL,
            expectedCandidate: initialCandidate
        )

        try fixture.writePackage(version: "2.0.0")
        let replacementCandidate = try fixture.trustCandidate(version: "2.0.0")
        let failingLibrary = PluginPackageLibrary(
            directoryURL: fixture.libraryDirectory,
            signatureInspector: UnsignedPluginPackageSignatureInspector(),
            resourceAccess: GrantedPluginPackageResourceAccess(),
            moveItem: { source, destination in
                if source.lastPathComponent.hasPrefix(".staging-") {
                    throw CocoaError(.fileWriteUnknown)
                }
                try FileManager.default.moveItem(at: source, to: destination)
            }
        )

        do {
            _ = try await failingLibrary.install(
                from: fixture.sourceURL,
                expectedCandidate: replacementCandidate
            )
            Issue.record("Expected the staged replacement move to fail")
        } catch let error as CocoaError {
            // The original package must be restored after the staged install fails.
            #expect(error.code == .fileWriteUnknown)
        }

        #expect(try PluginPackageInspector.inspect(at: installedURL).manifest.plugin.version == "1.0.0")
        let entries = try FileManager.default.contentsOfDirectory(
            at: fixture.libraryDirectory,
            includingPropertiesForKeys: nil
        )
        #expect(entries.map(\.lastPathComponent) == ["example.plugin.sampling.emplugin"])
    }

    @Test func restoresBackupWhenProcessStoppedBeforeNewPackageWasMovedIntoPlace() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        try FileManager.default.createDirectory(at: fixture.libraryDirectory, withIntermediateDirectories: true)
        let backupURL = fixture.libraryDirectory
            .appendingPathComponent(".backup-\(UUID().uuidString).emplugin", isDirectory: true)
        try FileManager.default.copyItem(at: fixture.sourceURL, to: backupURL)
        let library = fixture.library()

        let recoveredURL = try await library.installedPackageURL(for: "example.plugin.sampling")

        #expect(recoveredURL == fixture.libraryDirectory
            .appendingPathComponent("example.plugin.sampling.emplugin", isDirectory: true))
        #expect(try PluginPackageInspector.inspect(at: try #require(recoveredURL)).manifest.plugin.version == "1.0.0")
        #expect(!FileManager.default.fileExists(atPath: backupURL.path))
    }

    @Test func removesStaleBackupWhenNewPackageWasAlreadyInstalled() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        try FileManager.default.createDirectory(at: fixture.libraryDirectory, withIntermediateDirectories: true)
        let backupURL = fixture.libraryDirectory
            .appendingPathComponent(".backup-\(UUID().uuidString).emplugin", isDirectory: true)
        try FileManager.default.copyItem(at: fixture.sourceURL, to: backupURL)
        try fixture.writePackage(version: "2.0.0")
        let destinationURL = fixture.libraryDirectory
            .appendingPathComponent("example.plugin.sampling.emplugin", isDirectory: true)
        try FileManager.default.copyItem(at: fixture.sourceURL, to: destinationURL)
        let library = fixture.library()

        let installed = try await library.installedPackages()

        #expect(installed.map(\.manifest.plugin.version) == ["2.0.0"])
        #expect(!FileManager.default.fileExists(atPath: backupURL.path))
    }

    @Test func removesIncompleteStagingDirectoryWithoutListingItAsInstalled() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        try FileManager.default.createDirectory(at: fixture.libraryDirectory, withIntermediateDirectories: true)
        let stagingURL = fixture.libraryDirectory
            .appendingPathComponent(".staging-\(UUID().uuidString).emplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingURL, withIntermediateDirectories: true)
        try Data("partial copy".utf8).write(to: stagingURL.appendingPathComponent("partial"))
        let library = fixture.library()

        let installed = try await library.installedPackages()

        #expect(installed.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: stagingURL.path))
    }

    @Test func preservesUnrecoverableBackupAndReportsRecoveryFailure() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        try FileManager.default.createDirectory(at: fixture.libraryDirectory, withIntermediateDirectories: true)
        let backupURL = fixture.libraryDirectory
            .appendingPathComponent(".backup-\(UUID().uuidString).emplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: backupURL, withIntermediateDirectories: true)
        let library = fixture.library()

        do {
            _ = try await library.installedPackages()
            Issue.record("Expected an invalid recovery backup to be reported")
        } catch PluginPackageLibraryError.interruptedTransactionRecoveryFailed(let path, _) {
            #expect(URL(fileURLWithPath: path).standardizedFileURL.path == backupURL.standardizedFileURL.path)
            #expect(FileManager.default.fileExists(atPath: backupURL.path))
        }
    }

    @Test func refusesPackageChangedAfterPreviewWithoutReplacingInstalledVersion() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        let library = fixture.library()
        let versionOne = try fixture.trustCandidate(version: "1.0.0")
        let installedURL = try await library.install(from: fixture.sourceURL, expectedCandidate: versionOne)

        try fixture.writePackage(version: "2.0.0")
        var refusedChangedPackage = false
        do {
            _ = try await library.install(from: fixture.sourceURL, expectedCandidate: versionOne)
        } catch PluginPackageLibraryError.packageChangedDuringInstall {
            refusedChangedPackage = true
        }

        #expect(refusedChangedPackage)
        #expect(try PluginPackageInspector.inspect(at: installedURL).manifest.plugin.version == "1.0.0")
    }

    @Test func preservesCorruptExistingEntryWhenReplacementIsAttempted() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        let library = fixture.library()
        try FileManager.default.createDirectory(at: fixture.libraryDirectory, withIntermediateDirectories: true)
        let existingURL = fixture.libraryDirectory.appendingPathComponent("example.plugin.sampling.emplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: existingURL, withIntermediateDirectories: true)
        let sentinelURL = existingURL.appendingPathComponent("keep.txt")
        try Data("preserve".utf8).write(to: sentinelURL)

        var refusedCorruptEntry = false
        do {
            _ = try await library.install(from: fixture.sourceURL, expectedCandidate: fixture.trustCandidate())
        } catch PluginPackageLibraryError.invalidExistingInstall {
            refusedCorruptEntry = true
        }

        #expect(refusedCorruptEntry)
        #expect(try String(contentsOf: sentinelURL, encoding: .utf8) == "preserve")
    }

    @Test func refusesInstallWhenSourceAccessWasNotGranted() async throws {
        let fixture = try PluginPackageLibraryFixture()
        defer { fixture.remove() }
        let library = PluginPackageLibrary(
            directoryURL: fixture.libraryDirectory,
            signatureInspector: UnsignedPluginPackageSignatureInspector(),
            resourceAccess: DeniedPluginPackageResourceAccess()
        )

        var refusedWithoutAccess = false
        do {
            _ = try await library.install(from: fixture.sourceURL, expectedCandidate: fixture.trustCandidate())
        } catch PluginPackageLibraryError.securityScopeUnavailable {
            refusedWithoutAccess = true
        }

        #expect(refusedWithoutAccess)
        #expect(!FileManager.default.fileExists(atPath: fixture.libraryDirectory.path))
    }
}

struct PluginPackageLibraryFixture {
    let root: URL
    let sourceURL: URL
    let libraryDirectory: URL
    private let resourcesURL: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PluginPackageLibraryTests-\(UUID().uuidString)", isDirectory: true)
        sourceURL = root.appendingPathComponent("SamplingCheck.emplugin", isDirectory: true)
        libraryDirectory = root.appendingPathComponent("Installed", isDirectory: true)
        resourcesURL = sourceURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: resourcesURL, withIntermediateDirectories: true)
        try writePackage(version: "1.0.0")
    }

    func trustCandidate(version: String) throws -> PluginPackageTrustCandidate {
        let package = try PluginPackageInspector.inspect(at: sourceURL)
        guard package.manifest.plugin.version == version else {
            throw FixtureError.unexpectedVersion(package.manifest.plugin.version)
        }
        return PluginPackageTrustCandidate(
            package: package,
            signature: try UnsignedPluginPackageSignatureInspector().inspect(package)
        )
    }

    func trustCandidate() throws -> PluginPackageTrustCandidate {
        try trustCandidate(version: "1.0.0")
    }

    func library() -> PluginPackageLibrary {
        PluginPackageLibrary(
            directoryURL: libraryDirectory,
            signatureInspector: UnsignedPluginPackageSignatureInspector(),
            resourceAccess: GrantedPluginPackageResourceAccess()
        )
    }

    func writePackage(version: String) throws {
        let info: [String: String] = [
            "CFBundlePackageType": "BNDL",
            "CFBundleIdentifier": "example.plugin.sampling",
            "CFBundleShortVersionString": version,
        ]
        let infoURL = sourceURL.appendingPathComponent("Contents/Info.plist")
        let infoData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try infoData.write(to: infoURL)

        let operation = PluginWireOperationDescriptor(
            identifier: "example.plane.inspect",
            contractVersion: "1",
            requestFormatIdentifier: "application/json",
            responseFormatIdentifier: "application/json"
        )
        let manifest = PluginPackageManifest(
            plugin: PluginPackageDescriptor(
                identifier: "example.plugin.sampling",
                version: version,
                displayName: "Sampling Check",
                summary: "Install a bounded sampling workflow."
            ),
            capabilityRequirements: [
                PluginWireCapabilityRequirementDescriptor(capability: operation, requirement: .required)
            ]
        )
        try JSONEncoder().encode(manifest)
            .write(to: resourcesURL.appendingPathComponent("manifest.json"))
        let workflow = PluginWorkflowDefinition(
            steps: [PluginWorkflowStep(
                identifier: "inspect",
                operation: operation,
                request: .literal(.object(["limit": .number(16)]))
            )],
            result: .output(.init(stepIdentifier: "inspect"))
        )
        try JSONEncoder().encode(workflow)
            .write(to: resourcesURL.appendingPathComponent("workflow.json"))
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    private enum FixtureError: Error {
        case unexpectedVersion(String)
    }
}

private nonisolated struct GrantedPluginPackageResourceAccess: PluginPackageResourceAccessing {
    func startAccessing(_ url: URL) -> Bool { true }
    func stopAccessing(_ url: URL) {}
}

private nonisolated struct DeniedPluginPackageResourceAccess: PluginPackageResourceAccessing {
    func startAccessing(_ url: URL) -> Bool { false }
    func stopAccessing(_ url: URL) {}
}
