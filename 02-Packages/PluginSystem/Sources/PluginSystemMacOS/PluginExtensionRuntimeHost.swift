import ExtensionFoundation
import Foundation
import PluginSystemTransport
import PluginSystemWire

/// Failures raised by the trusted ExtensionKit session host.
public enum PluginExtensionRuntimeHostError: Error, Equatable, Sendable {
    /// The app is shutting down and will not start another extension session.
    case shuttingDown

    /// A trust update, revocation, or connection is already changing this extension.
    case extensionBusy(String)

    /// A newer lifecycle action invalidated this connection before it was accepted.
    case connectionInvalidated(String)
}

/// Coordinates verified trust records with active ExtensionKit sessions.
///
/// Feature integrations supply their own typed host capabilities when connecting. This host
/// never derives capability grants from an extension manifest or publisher trust alone.
@available(macOS 26.0, *)
public actor PluginExtensionRuntimeHost {
    private let trustStore: PluginProviderTrustStore
    private let sessionRegistry = PluginExtensionSessionRegistry<PluginExtensionXPCSession>()
    private var connectingTasks: [String: Task<PluginWireManifest, any Error>] = [:]
    private var connectionGenerations: [String: UInt64] = [:]
    private var changingTrustFor: Set<String> = []
    private var disconnecting: Set<String> = []
    private var isShuttingDown = false
    private var shutdownTask: Task<Void, Never>?

    /// Creates a runtime host using the app's persistent publisher trust store.
    public init(trustStore: PluginProviderTrustStore) {
        self.trustStore = trustStore
    }

    /// Returns all publisher records currently trusted by the host app.
    public func trustedRecords() async throws -> [PluginProviderTrustRecord] {
        try await trustStore.records()
    }

    /// Returns one trust record by its extension bundle identifier.
    public func trustRecord(forExtensionBundleIdentifier bundleIdentifier: String) async throws -> PluginProviderTrustRecord? {
        try await trustStore.record(forExtensionBundleIdentifier: bundleIdentifier)
    }

    /// Saves first trust or refreshes version metadata when the signed identity is unchanged.
    public func approve(_ candidate: PluginProviderExtensionCandidate) async throws -> PluginProviderTrustRecord {
        try requireRunning()
        try beginTrustChange(for: candidate.plugin.bundleIdentifier)
        defer { changingTrustFor.remove(candidate.plugin.bundleIdentifier) }
        return try await trustStore.approve(candidate)
    }

    /// Replaces an extension's trust identity after the user explicitly confirmed the change.
    public func reapprove(_ candidate: PluginProviderExtensionCandidate) async throws -> PluginProviderTrustRecord {
        try requireRunning()
        let bundleIdentifier = candidate.plugin.bundleIdentifier
        try beginTrustChange(for: bundleIdentifier)
        defer { changingTrustFor.remove(bundleIdentifier) }

        let connectionTask = invalidateConnection(for: bundleIdentifier)
        if let connectionTask { _ = await connectionTask.result }
        await sessionRegistry.closeSession(
            forExtensionBundleIdentifier: bundleIdentifier,
            reason: "The trusted extension identity is being replaced."
        )
        try requireRunning()
        return try await trustStore.reapprove(candidate)
    }

    /// Revokes local trust after ending the matching extension session.
    @discardableResult
    public func revokeTrust(forExtensionBundleIdentifier bundleIdentifier: String) async throws -> Bool {
        try requireRunning()
        try beginTrustChange(for: bundleIdentifier)
        defer { changingTrustFor.remove(bundleIdentifier) }

        let connectionTask = invalidateConnection(for: bundleIdentifier)
        if let connectionTask { _ = await connectionTask.result }
        await sessionRegistry.closeSession(
            forExtensionBundleIdentifier: bundleIdentifier,
            reason: "The eMathica trust record was revoked."
        )
        return try await trustStore.revoke(extensionBundleIdentifier: bundleIdentifier)
    }

    /// Starts a trusted extension and accepts its manifest with only the supplied host capabilities.
    ///
    /// The caller is responsible for supplying capabilities owned by the selected feature
    /// integration. Missing required capabilities fail activation and close the extension process.
    public func connect(
        to identity: AppExtensionIdentity,
        hostCapabilities: [PluginWireCapabilityBinding]
    ) async throws -> PluginWireManifest {
        try requireCanConnect(identity.bundleIdentifier)
        let bundleIdentifier = identity.bundleIdentifier
        let generation = connectionGenerations[bundleIdentifier, default: 0]
        let connectionTask = Task { [weak self] in
            guard let self else { throw PluginExtensionRuntimeHostError.shuttingDown }
            return try await self.performConnection(
                to: identity,
                hostCapabilities: hostCapabilities,
                generation: generation
            )
        }
        connectingTasks[bundleIdentifier] = connectionTask

        do {
            let manifest = try await withTaskCancellationHandler {
                try await connectionTask.value
            } onCancel: {
                connectionTask.cancel()
            }
            connectingTasks[bundleIdentifier] = nil
            return manifest
        } catch {
            connectingTasks[bundleIdentifier] = nil
            throw error
        }
    }

    /// Disconnects an extension without removing its publisher trust record.
    @discardableResult
    public func disconnect(_ bundleIdentifier: String) async -> Bool {
        guard !isShuttingDown, !changingTrustFor.contains(bundleIdentifier),
              disconnecting.insert(bundleIdentifier).inserted else { return false }
        defer { disconnecting.remove(bundleIdentifier) }
        let connectionTask = invalidateConnection(for: bundleIdentifier)
        if let connectionTask { _ = await connectionTask.result }
        return await sessionRegistry.closeSession(forExtensionBundleIdentifier: bundleIdentifier)
    }

    /// Returns the active extension session for a feature integration to create typed endpoints.
    public func session(forExtensionBundleIdentifier bundleIdentifier: String) async -> PluginExtensionXPCSession? {
        await sessionRegistry.session(forExtensionBundleIdentifier: bundleIdentifier)
    }

    /// Returns extension bundle identifiers with active sessions.
    public func activeExtensionBundleIdentifiers() async -> Set<String> {
        await sessionRegistry.activeExtensionBundleIdentifiers
    }

    /// Cancels in-flight handshakes and closes accepted sessions before the app exits.
    public func shutdown() async {
        if let shutdownTask {
            await shutdownTask.value
            return
        }
        isShuttingDown = true
        for bundleIdentifier in connectingTasks.keys {
            advanceConnectionGeneration(for: bundleIdentifier)
        }
        let tasks = Array(connectingTasks.values)
        tasks.forEach { $0.cancel() }
        let registry = sessionRegistry
        let task = Task {
            for connectionTask in tasks {
                _ = await connectionTask.result
            }
            await registry.shutdown()
        }
        shutdownTask = task
        await task.value
    }

    private func performConnection(
        to identity: AppExtensionIdentity,
        hostCapabilities: [PluginWireCapabilityBinding],
        generation: UInt64
    ) async throws -> PluginWireManifest {
        let bundleIdentifier = identity.bundleIdentifier
        do {
            try Task.checkCancellation()
            try requireConnectionIsCurrent(bundleIdentifier, generation: generation)
            await sessionRegistry.closeSession(
                forExtensionBundleIdentifier: bundleIdentifier,
                reason: "A new host connection is starting."
            )
            try requireConnectionIsCurrent(bundleIdentifier, generation: generation)

            let session = try await PluginExtensionXPCSession.connect(
                identity: identity,
                trustStore: trustStore
            )
            let manifest = await session.pluginManifest
            do {
                try Task.checkCancellation()
                try requireConnectionIsCurrent(bundleIdentifier, generation: generation)

                let capabilityHost = try PluginWireCapabilityHost(capabilities: hostCapabilities)
                let activation = try await capabilityHost.activate(
                    .handshake(manifest)
                )
                try Task.checkCancellation()
                try requireConnectionIsCurrent(bundleIdentifier, generation: generation)

                try await session.accept(activation: activation, capabilityHost: capabilityHost)
                try Task.checkCancellation()
                try requireConnectionIsCurrent(bundleIdentifier, generation: generation)

                let registrationToken = try await sessionRegistry.register(
                    session,
                    forExtensionBundleIdentifier: bundleIdentifier
                )
                do {
                    try Task.checkCancellation()
                    try requireConnectionIsCurrent(bundleIdentifier, generation: generation)
                } catch {
                    _ = await sessionRegistry.closeSession(
                        forExtensionBundleIdentifier: bundleIdentifier,
                        matchingRegistrationToken: registrationToken,
                        reason: "The connection was invalidated before activation completed."
                    )
                    throw error
                }
                return manifest
            } catch {
                await session.close(reason: "The host could not complete plugin activation.")
                throw error
            }
        } catch is CancellationError {
            throw PluginExtensionRuntimeHostError.connectionInvalidated(bundleIdentifier)
        }
    }

    private func requireCanConnect(_ bundleIdentifier: String) throws {
        try requireRunning()
        guard !changingTrustFor.contains(bundleIdentifier), !disconnecting.contains(bundleIdentifier),
              connectingTasks[bundleIdentifier] == nil else {
            throw PluginExtensionRuntimeHostError.extensionBusy(bundleIdentifier)
        }
    }

    private func requireConnectionIsCurrent(_ bundleIdentifier: String, generation: UInt64) throws {
        try requireRunning()
        try Task.checkCancellation()
        guard connectionGenerations[bundleIdentifier, default: 0] == generation,
              !changingTrustFor.contains(bundleIdentifier), !disconnecting.contains(bundleIdentifier) else {
            throw PluginExtensionRuntimeHostError.connectionInvalidated(bundleIdentifier)
        }
    }

    private func requireRunning() throws {
        guard !isShuttingDown else { throw PluginExtensionRuntimeHostError.shuttingDown }
    }

    private func beginTrustChange(for bundleIdentifier: String) throws {
        guard !changingTrustFor.contains(bundleIdentifier), !disconnecting.contains(bundleIdentifier) else {
            throw PluginExtensionRuntimeHostError.extensionBusy(bundleIdentifier)
        }
        changingTrustFor.insert(bundleIdentifier)
    }

    private func advanceConnectionGeneration(for bundleIdentifier: String) {
        connectionGenerations[bundleIdentifier, default: 0] &+= 1
        connectingTasks[bundleIdentifier]?.cancel()
    }

    private func invalidateConnection(for bundleIdentifier: String) -> Task<PluginWireManifest, any Error>? {
        advanceConnectionGeneration(for: bundleIdentifier)
        return connectingTasks[bundleIdentifier]
    }
}
