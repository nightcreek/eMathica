import Foundation

/// A platform session that can release its process and host capabilities.
public protocol PluginExtensionSessionClosing: Sendable {
    /// Whether the underlying extension process and wire session have already ended.
    var isClosed: Bool { get async }

    /// Ends the session and invalidates its extension process.
    func close(reason: String) async
}

/// Errors raised while registering or shutting down extension sessions.
public enum PluginExtensionSessionRegistryError: Error, Equatable, Sendable {
    /// The app has begun shutdown and no new sessions may be registered.
    case shuttingDown

    /// A newer session registration replaced this registration before it completed.
    case registrationSuperseded
}

/// Owns one active extension session per extension bundle identifier.
public actor PluginExtensionSessionRegistry<Session: PluginExtensionSessionClosing> {
    private var sessions: [String: Session] = [:]
    private var registrationTokens: [String: UUID] = [:]
    private var isShuttingDown = false
    private var shutdownTask: Task<Void, Never>?

    public init() {}

    /// Registers a session, closing the prior session for the same extension if present.
    @discardableResult
    public func register(_ session: Session, forExtensionBundleIdentifier bundleIdentifier: String) async throws -> UUID {
        guard !isShuttingDown else {
            await session.close(reason: "The host app is shutting down.")
            throw PluginExtensionSessionRegistryError.shuttingDown
        }

        let token = UUID()
        registrationTokens[bundleIdentifier] = token
        let previous = sessions.updateValue(session, forKey: bundleIdentifier)
        if let previous {
            await previous.close(reason: "A replacement plugin session was registered.")
        }

        guard !isShuttingDown else {
            throw PluginExtensionSessionRegistryError.shuttingDown
        }
        guard registrationTokens[bundleIdentifier] == token,
              sessions[bundleIdentifier] != nil else {
            throw PluginExtensionSessionRegistryError.registrationSuperseded
        }
        return token
    }

    /// Returns the currently registered session for an extension, if one exists.
    public func session(forExtensionBundleIdentifier bundleIdentifier: String) async -> Session? {
        guard let session = sessions[bundleIdentifier] else { return nil }
        let token = registrationTokens[bundleIdentifier]
        guard !(await session.isClosed) else {
            if registrationTokens[bundleIdentifier] == token {
                sessions[bundleIdentifier] = nil
                registrationTokens[bundleIdentifier] = nil
            }
            return nil
        }
        return session
    }

    /// Returns the identifiers of all currently registered extension sessions.
    public var activeExtensionBundleIdentifiers: Set<String> {
        get async {
            var active: Set<String> = []
            for (bundleIdentifier, session) in Array(sessions) {
                let token = registrationTokens[bundleIdentifier]
                if await session.isClosed {
                    if registrationTokens[bundleIdentifier] == token {
                        sessions[bundleIdentifier] = nil
                        registrationTokens[bundleIdentifier] = nil
                    }
                } else {
                    active.insert(bundleIdentifier)
                }
            }
            return active
        }
    }

    /// Closes and removes the registered session for one extension.
    @discardableResult
    public func closeSession(
        forExtensionBundleIdentifier bundleIdentifier: String,
        matchingRegistrationToken expectedToken: UUID? = nil,
        reason: String = "The plugin session was disconnected by the host."
    ) async -> Bool {
        if let expectedToken, registrationTokens[bundleIdentifier] != expectedToken {
            return false
        }
        registrationTokens[bundleIdentifier] = nil
        guard let session = sessions.removeValue(forKey: bundleIdentifier) else { return false }
        await session.close(reason: reason)
        return true
    }

    /// Closes every registered session and permanently rejects further registrations.
    public func shutdown() async {
        if let shutdownTask {
            await shutdownTask.value
            return
        }
        isShuttingDown = true
        registrationTokens.removeAll()
        let sessionsToClose = Array(sessions.values)
        sessions.removeAll()
        let task = Task {
            for session in sessionsToClose {
                await session.close(reason: "The host app is shutting down.")
            }
        }
        shutdownTask = task
        await task.value
    }
}

@available(macOS 26.0, *)
extension PluginExtensionXPCSession: PluginExtensionSessionClosing {}
