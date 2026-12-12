import Foundation

/// Owns active in-process workflow sessions for the lifetime of the App.
@MainActor
public final class PluginPackageWorkflowSessionRegistry {
    private struct ActiveSession {
        let packageIdentifier: String
        let sessionIdentifier: UUID
        let cancelAndClose: () async -> Void
    }

    private struct SessionStartWaiter {
        let packageIdentifier: String?
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct PackageEndingState {
        let closeTask: Task<Void, Never>
        var leaseIdentifiers: Set<UUID>
    }

    private var sessions: [UUID: ActiveSession] = [:]
    private var closingTasks: [UUID: Task<Void, Never>] = [:]
    private var sessionStarts: [UUID: String] = [:]
    private var sessionStartWaiters: [SessionStartWaiter] = []
    private var endingPackages: Set<String> = []
    private var packageEndingStates: [String: PackageEndingState] = [:]
    private var packageEndingWaiters: [CheckedContinuation<Void, Never>] = []
    private var isShuttingDown = false
    private var shutdownTask: Task<Void, Never>?

    public init() {}

    public var activeSessionCount: Int { sessions.count }
    public var isAcceptingSessions: Bool { !isShuttingDown }

    public func isAcceptingSessions(for packageIdentifier: String) -> Bool {
        !isShuttingDown && !endingPackages.contains(packageIdentifier)
    }

    public func beginSessionStart(packageIdentifier: String) throws -> UUID {
        guard !isShuttingDown else {
            throw PluginPackageWorkflowSessionRegistryError.shuttingDown
        }
        guard !endingPackages.contains(packageIdentifier) else {
            throw PluginPackageWorkflowSessionRegistryError.packageEnding(packageIdentifier)
        }
        let identifier = UUID()
        sessionStarts[identifier] = packageIdentifier
        return identifier
    }

    public func finishSessionStart(_ identifier: UUID) {
        guard sessionStarts.removeValue(forKey: identifier) != nil else { return }
        resumeSatisfiedSessionStartWaiters()
    }

    public func register(
        packageIdentifier: String,
        sessionIdentifier: UUID,
        didRegister: @MainActor () -> Void = {},
        cancelAndClose: @escaping () async -> Void
    ) async throws {
        let rejection: PluginPackageWorkflowSessionRegistryError?
        if isShuttingDown {
            rejection = .shuttingDown
        } else if endingPackages.contains(packageIdentifier) {
            rejection = .packageEnding(packageIdentifier)
        } else if sessions[sessionIdentifier] != nil || closingTasks[sessionIdentifier] != nil {
            rejection = .duplicateSession(sessionIdentifier)
        } else {
            rejection = nil
        }

        guard let rejection else {
            sessions[sessionIdentifier] = ActiveSession(
                packageIdentifier: packageIdentifier,
                sessionIdentifier: sessionIdentifier,
                cancelAndClose: cancelAndClose
            )
            didRegister()
            return
        }

        // The host created the session before registration. Close rejected sessions so they
        // cannot outlive a shutdown or package revocation race.
        await cancelAndClose()
        throw rejection
    }

    public func remove(sessionIdentifier: UUID) async {
        guard let session = sessions.removeValue(forKey: sessionIdentifier) else {
            await closingTasks[sessionIdentifier]?.value
            return
        }
        let task = closeTask(for: session)
        await task.value
        closingTasks.removeValue(forKey: sessionIdentifier)
    }

    public func endSessions(for packageIdentifier: String) async {
        do {
            _ = try await withPackageSessionsEnded(for: packageIdentifier) {}
        } catch {
            // App shutdown already closes every registered session and rejects new starts.
        }
    }

    /// Holds the package admission gate through a trust or install change that follows session
    /// shutdown, so the previous package identity cannot start again in the transition window.
    public func withPackageSessionsEnded<Value>(
        for packageIdentifier: String,
        perform operation: @MainActor () async throws -> Value
    ) async throws -> Value {
        let leaseIdentifier = try await beginEndingSessions(for: packageIdentifier)
        defer { finishEndingSessions(for: packageIdentifier, leaseIdentifier: leaseIdentifier) }
        return try await operation()
    }

    /// Stops admitting sessions and waits for both active and already-closing sessions.
    public func shutdown() async {
        if let shutdownTask {
            await shutdownTask.value
            return
        }

        isShuttingDown = true
        let activeSessions = Array(sessions.values)
        sessions.removeAll()
        let existingClosingTasks = Array(closingTasks.values)
        let tasks = activeSessions.map(closeTask(for:)) + existingClosingTasks
        let task = Task {
            for closeTask in tasks {
                await closeTask.value
            }
            await self.waitForSessionStarts(packageIdentifier: nil)
            await self.waitForPackageEndingLeases()
        }
        shutdownTask = task
        await task.value
        closingTasks.removeAll()
        packageEndingStates.removeAll()
        endingPackages.removeAll()
    }

    private func beginEndingSessions(for packageIdentifier: String) async throws -> UUID {
        guard !isShuttingDown else {
            throw PluginPackageWorkflowSessionRegistryError.shuttingDown
        }
        let leaseIdentifier = UUID()
        if var existingState = packageEndingStates[packageIdentifier] {
            existingState.leaseIdentifiers.insert(leaseIdentifier)
            packageEndingStates[packageIdentifier] = existingState
            await existingState.closeTask.value
            return leaseIdentifier
        }

        endingPackages.insert(packageIdentifier)
        let packageSessions = sessions.values.filter { $0.packageIdentifier == packageIdentifier }
        for session in packageSessions {
            sessions.removeValue(forKey: session.sessionIdentifier)
        }
        let tasks = packageSessions.map(closeTask(for:))
        let closeTask = Task {
            for task in tasks {
                await task.value
            }
            await self.waitForSessionStarts(packageIdentifier: packageIdentifier)
        }
        packageEndingStates[packageIdentifier] = PackageEndingState(
            closeTask: closeTask,
            leaseIdentifiers: [leaseIdentifier]
        )
        await closeTask.value
        for session in packageSessions {
            closingTasks.removeValue(forKey: session.sessionIdentifier)
        }
        return leaseIdentifier
    }

    private func finishEndingSessions(for packageIdentifier: String, leaseIdentifier: UUID) {
        guard var state = packageEndingStates[packageIdentifier] else { return }
        state.leaseIdentifiers.remove(leaseIdentifier)
        guard state.leaseIdentifiers.isEmpty else {
            packageEndingStates[packageIdentifier] = state
            return
        }
        packageEndingStates.removeValue(forKey: packageIdentifier)
        endingPackages.remove(packageIdentifier)
        guard packageEndingStates.isEmpty else { return }
        let waiters = packageEndingWaiters
        packageEndingWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }

    private func closeTask(for session: ActiveSession) -> Task<Void, Never> {
        if let existingTask = closingTasks[session.sessionIdentifier] {
            return existingTask
        }
        let task = Task {
            await session.cancelAndClose()
        }
        closingTasks[session.sessionIdentifier] = task
        return task
    }

    private func waitForSessionStarts(packageIdentifier: String?) async {
        guard sessionStarts.values.contains(where: { packageIdentifier == nil || $0 == packageIdentifier }) else {
            return
        }
        await withCheckedContinuation { continuation in
            sessionStartWaiters.append(SessionStartWaiter(
                packageIdentifier: packageIdentifier,
                continuation: continuation
            ))
        }
    }

    private func resumeSatisfiedSessionStartWaiters() {
        var remainingWaiters: [SessionStartWaiter] = []
        for waiter in sessionStartWaiters {
            let hasMatchingStarts = sessionStarts.values.contains {
                waiter.packageIdentifier == nil || $0 == waiter.packageIdentifier
            }
            if hasMatchingStarts {
                remainingWaiters.append(waiter)
            } else {
                waiter.continuation.resume()
            }
        }
        sessionStartWaiters = remainingWaiters
    }

    private func waitForPackageEndingLeases() async {
        guard !packageEndingStates.isEmpty else { return }
        await withCheckedContinuation { continuation in
            packageEndingWaiters.append(continuation)
        }
    }
}

public enum PluginPackageWorkflowSessionRegistryError: LocalizedError, Equatable {
    case shuttingDown
    case packageEnding(String)
    case duplicateSession(UUID)

    public var errorDescription: String? {
        switch self {
        case .shuttingDown:
            "eMathica 正在退出，无法启动新的插件工作流。"
        case let .packageEnding(identifier):
            "插件包 \(identifier) 正在结束现有会话。"
        case let .duplicateSession(identifier):
            "插件工作流会话 \(identifier) 已注册或正在关闭。"
        }
    }
}
