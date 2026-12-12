import Foundation

public enum PluginCapabilityError: Error, Equatable, Sendable {
    case sessionEnded
}

/// Owns capability-call validity for one plugin activation.
public actor PluginSessionAuthority {
    public nonisolated let sessionID: UUID
    private var isActive = true

    public init(sessionID: UUID = UUID()) {
        self.sessionID = sessionID
    }

    public func bind<Request: Sendable, Response: Sendable>(
        _ capability: PluginCapability<Request, Response>
    ) -> PluginCapability<Request, Response> {
        let sessionID = self.sessionID
        return PluginCapability(descriptor: capability.descriptor) { request, context in
            guard context.sessionID == sessionID, await self.isActive else {
                throw PluginCapabilityError.sessionEnded
            }
            let response = try await capability.call(request, context: context)
            guard await self.isActive else { throw PluginCapabilityError.sessionEnded }
            return response
        }
    }

    public func end() {
        isActive = false
    }

    fileprivate func permits(_ context: PluginCallContext) -> Bool {
        isActive && context.sessionID == sessionID
    }
}

public enum PluginSessionRejection: Equatable, Sendable {
    case ended
}

public enum PluginSessionOutcome<Response: Sendable>: Sendable {
    case completed(Response)
    case rejected(PluginSessionRejection)
    case cancelled
    case failed(String)
}

/// Receipt from one host-to-plugin invocation.
public struct PluginSessionReceipt<Response: Sendable>: Sendable {
    public let sessionID: UUID
    public let callID: UUID
    public let outcome: PluginSessionOutcome<Response>

    public init(sessionID: UUID, callID: UUID, outcome: PluginSessionOutcome<Response>) {
        self.sessionID = sessionID
        self.callID = callID
        self.outcome = outcome
    }
}

/// Host-owned activation session for one plugin endpoint.
public actor PluginSession<Endpoint: PluginEndpoint> {
    public let id: UUID
    private let endpoint: Endpoint
    private let authority: PluginSessionAuthority
    private var isActive = true
    private var inFlight: [UUID: Task<Endpoint.Response, any Error>] = [:]

    public init(endpoint: Endpoint, authority: PluginSessionAuthority) {
        self.endpoint = endpoint
        self.authority = authority
        id = authority.sessionID
    }

    public func invoke(_ request: Endpoint.Request) async -> PluginSessionReceipt<Endpoint.Response> {
        let callID = UUID()
        guard isActive else {
            return receipt(callID, .rejected(.ended))
        }

        let context = PluginCallContext(sessionID: id, callID: callID)
        guard isActive, await authority.permits(context), isActive else {
            return receipt(callID, .rejected(.ended))
        }

        let endpoint = self.endpoint
        let task = Task { try await endpoint.handle(request, context: context) }
        inFlight[callID] = task

        do {
            let response = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            inFlight.removeValue(forKey: callID)
            guard isActive, await authority.permits(context) else {
                return receipt(callID, .rejected(.ended))
            }
            return receipt(callID, .completed(response))
        } catch {
            inFlight.removeValue(forKey: callID)
            guard isActive, await authority.permits(context) else {
                return receipt(callID, .rejected(.ended))
            }
            if error is CancellationError {
                return receipt(callID, .cancelled)
            }
            return receipt(callID, .failed(String(describing: error)))
        }
    }

    public func end() async {
        guard isActive else { return }
        isActive = false
        await authority.end()
        for task in inFlight.values {
            task.cancel()
        }
    }

    private func receipt(
        _ callID: UUID,
        _ outcome: PluginSessionOutcome<Endpoint.Response>
    ) -> PluginSessionReceipt<Endpoint.Response> {
        PluginSessionReceipt(sessionID: id, callID: callID, outcome: outcome)
    }
}
