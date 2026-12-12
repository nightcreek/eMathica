import Foundation

public enum NotebookDependencyEventHubError: Error, Equatable, Sendable {
    case invalidBufferCapacity
    case workspaceIdentityChanged
}

public enum NotebookDependencyHubEvent: Hashable, Sendable {
    case sourceChanged(sequence: UInt64, refresh: NotebookDependencyRefresh)
    case workspaceChanged(sequence: UInt64)
    case resyncRequired(sequence: UInt64)
}

public struct NotebookDependencySubscription: Sendable {
    public let id: UUID
    public let consumerInstanceID: NotebookModuleInstanceID
    public let updates: AsyncStream<NotebookDependencyHubEvent>

    fileprivate init(
        id: UUID,
        consumerInstanceID: NotebookModuleInstanceID,
        updates: AsyncStream<NotebookDependencyHubEvent>
    ) {
        self.id = id
        self.consumerInstanceID = consumerInstanceID
        self.updates = updates
    }
}

/// Session-owned bounded delivery for host-reported source changes.
/// A subscriber that falls behind receives `resyncRequired` and must reload before acknowledging it.
public actor NotebookDependencyEventHub {
    private struct Subscriber {
        let consumerInstanceID: NotebookModuleInstanceID
        let continuation: AsyncStream<NotebookDependencyHubEvent>.Continuation
        var nextSequence: UInt64 = 1
        var needsResync = false
    }

    private var workspace: NotebookWorkspace
    private let maximumBufferedEvents: Int
    private var subscribers: [UUID: Subscriber] = [:]

    public init(workspace: NotebookWorkspace, maximumBufferedEvents: Int = 32) throws {
        guard maximumBufferedEvents > 0 else {
            throw NotebookDependencyEventHubError.invalidBufferCapacity
        }
        try workspace.validating()
        self.workspace = workspace
        self.maximumBufferedEvents = maximumBufferedEvents
    }

    /// Subscribe before reading source state if the caller needs gap-free observation from that point.
    public func subscribe(to consumerInstanceID: NotebookModuleInstanceID) -> NotebookDependencySubscription {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: NotebookDependencyHubEvent.self,
            bufferingPolicy: .bufferingNewest(maximumBufferedEvents)
        )
        subscribers[id] = Subscriber(consumerInstanceID: consumerInstanceID, continuation: continuation)
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeSubscriber(id) }
        }
        return NotebookDependencySubscription(id: id, consumerInstanceID: consumerInstanceID, updates: stream)
    }

    /// Routes and publishes one host-observed source revision. Returns matching follow-source edges.
    @discardableResult
    public func publish(_ change: NotebookDependencySourceChange) throws -> Int {
        let refreshes = try NotebookDependencyRouter.route(change, in: workspace)
        for refresh in refreshes {
            for (id, var subscriber) in subscribers where subscriber.consumerInstanceID == refresh.consumerInstanceID {
                guard !subscriber.needsResync else { continue }
                let sequence = subscriber.nextSequence
                subscriber.nextSequence &+= 1
                let result = subscriber.continuation.yield(.sourceChanged(sequence: sequence, refresh: refresh))
                if case .dropped = result {
                    subscriber.needsResync = true
                    _ = subscriber.continuation.yield(.resyncRequired(sequence: sequence))
                }
                subscribers[id] = subscriber
            }
        }
        return refreshes.count
    }

    /// Replaces the graph after a committed workspace edit and forces subscribers to reload their dependencies.
    public func replaceWorkspace(_ workspace: NotebookWorkspace) throws {
        guard workspace.id == self.workspace.id else {
            throw NotebookDependencyEventHubError.workspaceIdentityChanged
        }
        try workspace.validating()
        self.workspace = workspace
        for (id, var subscriber) in subscribers where !subscriber.needsResync {
            emit(.workspaceChanged(sequence: subscriber.nextSequence), to: &subscriber)
            subscribers[id] = subscriber
        }
    }

    public func currentWorkspace() -> NotebookWorkspace { workspace }

    /// Acknowledge only after the consumer has reloaded its current workspace/source dependencies.
    public func acknowledgeResync(for subscription: NotebookDependencySubscription) {
        guard var subscriber = subscribers[subscription.id],
              subscriber.consumerInstanceID == subscription.consumerInstanceID else { return }
        subscriber.needsResync = false
        subscribers[subscription.id] = subscriber
    }

    public func close() {
        for subscriber in subscribers.values { subscriber.continuation.finish() }
        subscribers.removeAll()
    }

    private func emit(_ event: NotebookDependencyHubEvent, to subscriber: inout Subscriber) {
        guard !subscriber.needsResync else { return }
        let sequence = subscriber.nextSequence
        subscriber.nextSequence &+= 1
        let result = subscriber.continuation.yield(event)
        if case .dropped = result {
            subscriber.needsResync = true
            _ = subscriber.continuation.yield(.resyncRequired(sequence: sequence))
        }
    }

    private func removeSubscriber(_ id: UUID) {
        subscribers.removeValue(forKey: id)
    }
}
