import Foundation
import Testing
@testable import PluginSystemMacOS

@Test func replacementClosesPreviousSessionAndTokenCannotCloseNewerSession() async throws {
    let registry = PluginExtensionSessionRegistry<RecordingSession>()
    let first = RecordingSession()
    let second = RecordingSession()
    let bundleIdentifier = "org.example.plugin.audit"

    let firstToken = try await registry.register(first, forExtensionBundleIdentifier: bundleIdentifier)
    let secondToken = try await registry.register(second, forExtensionBundleIdentifier: bundleIdentifier)

    #expect(firstToken != secondToken)
    #expect(await first.closeReasons == ["A replacement plugin session was registered."])
    #expect(await registry.session(forExtensionBundleIdentifier: bundleIdentifier) != nil)
    #expect(await registry.closeSession(
        forExtensionBundleIdentifier: bundleIdentifier,
        matchingRegistrationToken: firstToken
    ) == false)
    #expect(await registry.activeExtensionBundleIdentifiers == [bundleIdentifier])

    #expect(await registry.closeSession(
        forExtensionBundleIdentifier: bundleIdentifier,
        matchingRegistrationToken: secondToken,
        reason: "test disconnect"
    ))
    #expect(await second.closeReasons == ["test disconnect"])
    #expect(await registry.activeExtensionBundleIdentifiers.isEmpty)
}

@Test func closedExtensionIsRemovedFromRegistryQueries() async throws {
    let registry = PluginExtensionSessionRegistry<RecordingSession>()
    let session = RecordingSession()
    let bundleIdentifier = "org.example.plugin.disconnected"

    _ = try await registry.register(session, forExtensionBundleIdentifier: bundleIdentifier)
    await session.close(reason: "simulated extension process exit")

    #expect(await registry.activeExtensionBundleIdentifiers.isEmpty)
    #expect(await registry.session(forExtensionBundleIdentifier: bundleIdentifier) == nil)
}

@Test func shutdownClosesSessionsAndRejectsLaterRegistrations() async throws {
    let registry = PluginExtensionSessionRegistry<RecordingSession>()
    let active = RecordingSession()
    let rejected = RecordingSession()

    _ = try await registry.register(active, forExtensionBundleIdentifier: "org.example.plugin.active")
    await registry.shutdown()

    #expect(await active.closeReasons == ["The host app is shutting down."])
    #expect(await registry.activeExtensionBundleIdentifiers.isEmpty)
    do {
        _ = try await registry.register(rejected, forExtensionBundleIdentifier: "org.example.plugin.late")
        Issue.record("Expected registration to fail after shutdown")
    } catch PluginExtensionSessionRegistryError.shuttingDown {
        #expect(await rejected.closeReasons == ["The host app is shutting down."])
    } catch {
        Issue.record("Unexpected registration failure: \(error)")
    }
}

@Test func runtimeHostShutdownRejectsTrustChangesAndKeepsExistingRecords() async throws {
    guard #available(macOS 26.0, *) else {
        Issue.record("The ExtensionKit runtime host requires macOS 26 or later")
        return
    }

    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("PluginRuntimeShutdown-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let trustStore = PluginProviderTrustStore(fileURL: directory.appendingPathComponent("trusted-plugins.json"))
    let existing = providerCandidate(bundleIdentifier: "org.example.plugin.existing")
    let afterShutdown = providerCandidate(bundleIdentifier: "org.example.plugin.late")
    _ = try await trustStore.approve(existing)

    let host = PluginExtensionRuntimeHost(trustStore: trustStore)
    await host.shutdown()

    do {
        _ = try await host.approve(afterShutdown)
        Issue.record("Expected a stopped runtime host to reject new trust records")
    } catch PluginExtensionRuntimeHostError.shuttingDown {
        // Expected: shutdown must close session admission and trust mutation.
    }

    do {
        _ = try await host.revokeTrust(
            forExtensionBundleIdentifier: existing.plugin.bundleIdentifier
        )
        Issue.record("Expected shutdown to leave trust management unavailable")
    } catch PluginExtensionRuntimeHostError.shuttingDown {
        // Expected: application shutdown does not silently change user trust choices.
    }

    #expect(try await trustStore.records().map(\.plugin.bundleIdentifier) == [existing.plugin.bundleIdentifier])
}

private func providerCandidate(bundleIdentifier: String) -> PluginProviderExtensionCandidate {
    let providerIdentifier = "org.example.provider.host"
    let teamIdentifier = "PLUGINTEST1"
    let provider = PluginCodeIdentity(
        bundleIdentifier: providerIdentifier,
        teamIdentifier: teamIdentifier,
        signingIdentifier: providerIdentifier
    )
    let plugin = PluginCodeIdentity(
        bundleIdentifier: bundleIdentifier,
        teamIdentifier: teamIdentifier,
        signingIdentifier: bundleIdentifier
    )
    return PluginProviderExtensionCandidate(
        provider: provider,
        plugin: plugin,
        extensionPointIdentifier: "org.emathica.eMathica.Plugin",
        displayName: bundleIdentifier,
        shortVersion: "1.0",
        buildVersion: "1"
    )
}

private actor RecordingSession: PluginExtensionSessionClosing {
    private(set) var closeReasons: [String] = []
    private var closed = false

    var isClosed: Bool { closed }

    func close(reason: String) async {
        guard !closed else { return }
        closed = true
        closeReasons.append(reason)
    }
}
