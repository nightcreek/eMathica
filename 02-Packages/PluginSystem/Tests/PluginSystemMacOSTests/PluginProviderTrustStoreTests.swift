import Foundation
import Testing
@testable import PluginSystemMacOS

@Test func sameSignedExtensionUpdateKeepsTrustAndRefreshesObservedVersion() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = PluginProviderTrustStore(fileURL: directory.appendingPathComponent("trusted-plugins.json"))
    let firstDate = Date(timeIntervalSince1970: 1_700_000_000)
    let updateDate = Date(timeIntervalSince1970: 1_700_000_500)

    let original = try await store.approve(candidate(version: "1.0", build: "1"), at: firstDate)
    let updated = try await store.approve(candidate(version: "1.1", build: "2"), at: updateDate)

    #expect(updated.trustedAt == firstDate)
    #expect(updated.lastVerifiedAt == updateDate)
    #expect(updated.shortVersion == "1.1")
    #expect(updated.buildVersion == "2")
    #expect(original.plugin == updated.plugin)
}

@Test func trustResolutionSeparatesFirstUseMatchingUpdateAndIdentityChange() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = PluginProviderTrustStore(fileURL: directory.appendingPathComponent("trusted-plugins.json"))
    let trusted = try await store.approve(candidate())

    #expect(PluginProviderTrustResolution(candidate: candidate(), records: []) == .untrusted)
    #expect(
        PluginProviderTrustResolution(
            candidate: candidate(version: "1.1", build: "2"),
            records: [trusted]
        ) == .trusted(trusted)
    )
    #expect(
        PluginProviderTrustResolution(
            candidate: candidate(signingIdentifier: "changed.signing.id"),
            records: [trusted]
        ) == .identityChanged(previousRecord: trusted)
    )
    #expect(
        PluginProviderTrustResolution(
            candidate: candidate(provider: PluginCodeIdentity(
                bundleIdentifier: "org.example.repackaged-provider",
                teamIdentifier: "PUBLISHER1",
                signingIdentifier: "org.example.repackaged-provider"
            )),
            records: [trusted]
        ) == .identityChanged(previousRecord: trusted)
    )
    #expect(
        PluginProviderTrustResolution(
            candidate: candidate(extensionPointIdentifier: "org.example.other-extension-point"),
            records: [trusted]
        ) == .identityChanged(previousRecord: trusted)
    )
    #expect(
        PluginProviderTrustResolution(
            candidate: candidate(bundleIdentifier: "org.example.plugin.other"),
            records: [trusted]
        ) == .untrusted
    )
}

@Test func changedSigningIdentityRequiresExplicitReapproval() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = PluginProviderTrustStore(fileURL: directory.appendingPathComponent("trusted-plugins.json"))
    let firstDate = Date(timeIntervalSince1970: 1_700_000_000)
    let reapprovalDate = Date(timeIntervalSince1970: 1_700_001_000)

    _ = try await store.approve(candidate(version: "1.0", build: "1"), at: firstDate)
    var didRequireReapproval = false
    do {
        _ = try await store.approve(candidate(signingIdentifier: "changed.signing.id"), at: reapprovalDate)
    } catch PluginProviderTrustStoreError.identityChangeRequiresConfirmation(let identifier) {
        didRequireReapproval = identifier == "org.example.plugin.curve-audit"
    }
    #expect(didRequireReapproval)

    let replacement = try await store.reapprove(
        candidate(signingIdentifier: "changed.signing.id"),
        at: reapprovalDate
    )
    #expect(replacement.trustedAt == reapprovalDate)
    #expect(replacement.plugin.signingIdentifier == "changed.signing.id")
}

@Test func changedProviderAppIdentityRequiresExplicitReapproval() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = PluginProviderTrustStore(fileURL: directory.appendingPathComponent("trusted-plugins.json"))
    let firstDate = Date(timeIntervalSince1970: 1_700_000_000)
    let reapprovalDate = Date(timeIntervalSince1970: 1_700_001_000)

    _ = try await store.approve(candidate(), at: firstDate)
    do {
        _ = try await store.approve(
            candidate(provider: PluginCodeIdentity(
                bundleIdentifier: "org.example.repackaged-provider",
                teamIdentifier: "PUBLISHER1",
                signingIdentifier: "org.example.repackaged-provider"
            )),
            at: reapprovalDate
        )
        Issue.record("Expected a changed Provider App identity to require confirmation")
    } catch PluginProviderTrustStoreError.identityChangeRequiresConfirmation(let identifier) {
        #expect(identifier == "org.example.plugin.curve-audit")
    } catch {
        Issue.record("Unexpected trust error: \(error)")
    }

    let replacement = try await store.reapprove(
        candidate(provider: PluginCodeIdentity(
            bundleIdentifier: "org.example.repackaged-provider",
            teamIdentifier: "PUBLISHER1",
            signingIdentifier: "org.example.repackaged-provider"
        )),
        at: reapprovalDate
    )
    #expect(replacement.trustedAt == reapprovalDate)
    #expect(replacement.provider.bundleIdentifier == "org.example.repackaged-provider")
}

@Test func trustRecordsSurviveReloadAndRevocationRemovesOnlyTheSelectedExtension() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let fileURL = directory.appendingPathComponent("trusted-plugins.json")
    let store = PluginProviderTrustStore(fileURL: fileURL)
    _ = try await store.approve(candidate(), at: Date(timeIntervalSince1970: 1_700_000_000))
    _ = try await store.approve(candidate(bundleIdentifier: "org.example.plugin.other"))

    let reloaded = PluginProviderTrustStore(fileURL: fileURL)
    #expect(try await reloaded.records().map(\.plugin.bundleIdentifier) == [
        "org.example.plugin.curve-audit",
        "org.example.plugin.other",
    ])
    #expect(try await reloaded.record(forExtensionBundleIdentifier: "org.example.plugin.curve-audit")?.plugin.teamIdentifier == "PUBLISHER1")
    #expect(try await reloaded.revoke(extensionBundleIdentifier: "org.example.plugin.curve-audit"))
    #expect(try await reloaded.records().map(\.plugin.bundleIdentifier) == ["org.example.plugin.other"])
    #expect(try await reloaded.record(forExtensionBundleIdentifier: "org.example.plugin.curve-audit") == nil)
}

@Test func corruptTrustArchiveContinuesToFailInsteadOfBeingSilentlyReplaced() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let fileURL = directory.appendingPathComponent("trusted-plugins.json")
    try Data("not-json".utf8).write(to: fileURL)
    let store = PluginProviderTrustStore(fileURL: fileURL)

    do {
        _ = try await store.records()
        Issue.record("Expected the malformed archive to be rejected")
    } catch {
        #expect(!(error is PluginProviderTrustStoreError))
    }
    do {
        _ = try await store.approve(candidate())
        Issue.record("Expected the malformed archive to remain rejected")
    } catch {
        #expect(!(error is PluginProviderTrustStoreError))
    }
    #expect(try Data(contentsOf: fileURL) == Data("not-json".utf8))
}

@Test func failedProviderTrustPersistenceDoesNotPublishRecordInMemory() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let blockerURL = directory.appendingPathComponent("not-a-directory")
    try Data("blocker".utf8).write(to: blockerURL)
    let store = PluginProviderTrustStore(
        fileURL: blockerURL.appendingPathComponent("trusted-plugins.json")
    )

    do {
        _ = try await store.approve(candidate())
        Issue.record("Expected the provider trust archive write to fail")
    } catch {
        #expect(try await store.records().isEmpty)
    }
}

@Test func failedProviderTrustRevocationKeepsExistingRecordInMemory() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let fileURL = directory.appendingPathComponent("trusted-plugins.json")
    let store = PluginProviderTrustStore(fileURL: fileURL)
    let trusted = try await store.approve(candidate())

    try FileManager.default.removeItem(at: fileURL)
    try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: true)
    do {
        _ = try await store.revoke(extensionBundleIdentifier: trusted.plugin.bundleIdentifier)
        Issue.record("Expected provider trust revocation persistence to fail")
    } catch {
        #expect(try await store.records() == [trusted])
    }
}

@Test func inspectorRejectsNonAppPathsBeforeReadingThem() async {
    let inspector = PluginProviderAppInspector()
    do {
        _ = try inspector.inspect(
            providerAppURL: URL(fileURLWithPath: "/tmp/not-an-app.txt"),
            extensionPointIdentifier: "org.example.emathica.plugin"
        )
        Issue.record("Expected a non-app URL to be rejected")
    } catch PluginProviderAppInspectionError.notApplicationBundle {
        #expect(Bool(true))
    } catch {
        Issue.record("Unexpected inspection error: \(error)")
    }
}

private func candidate(
    bundleIdentifier: String = "org.example.plugin.curve-audit",
    signingIdentifier: String = "org.example.plugin.curve-audit",
    extensionPointIdentifier: String = "org.example.emathica.plugin",
    provider: PluginCodeIdentity = PluginCodeIdentity(
        bundleIdentifier: "org.example.provider",
        teamIdentifier: "PUBLISHER1",
        signingIdentifier: "org.example.provider"
    ),
    version: String? = "1.0",
    build: String? = "1"
) -> PluginProviderExtensionCandidate {
    PluginProviderExtensionCandidate(
        provider: provider,
        plugin: PluginCodeIdentity(
            bundleIdentifier: bundleIdentifier,
            teamIdentifier: "PUBLISHER1",
            signingIdentifier: signingIdentifier
        ),
        extensionPointIdentifier: extensionPointIdentifier,
        displayName: "Curve Audit",
        shortVersion: version,
        buildVersion: build
    )
}
