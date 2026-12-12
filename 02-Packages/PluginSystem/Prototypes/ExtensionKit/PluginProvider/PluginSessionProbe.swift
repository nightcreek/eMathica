import ExtensionFoundation
import Darwin
import Foundation
import PluginProviderWireSession
import PluginSystem
import PluginSystemTransport
import PluginSystemWire
import XPC

private struct SessionManifestRequest: Codable, Sendable {
    let kind: String
}

private struct SessionProbeRequest: Codable, Sendable {
    let text: String
}

private struct SessionProbeResponse: Codable, Sendable {
    let text: String
}

private final class PluginSessionProbeXPCPeer: @unchecked Sendable {
    private let session: XPCSession

    init(session: XPCSession) {
        self.session = session
    }

    func request(_ frame: Data) async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, any Error>) in
            do {
                try session.send(frame) { (result: Result<Data, any Error>) in
                    continuation.resume(with: result)
                }
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    func send(_ frame: Data) throws {
        try session.send(frame)
    }

    func cancelSession(reason: String) {
        session.cancel(reason: reason)
    }
}

private final class PluginSessionProbeDeferredReply: @unchecked Sendable {
    private let message: XPCReceivedMessage

    init(message: XPCReceivedMessage) {
        self.message = message
    }

    func send(_ frame: Data) {
        guard message.expectsReply else { return }
        message.reply(frame)
    }
}

private final class PluginSessionProbeInvocation: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    private var isCancelled = false

    func install(_ task: Task<Void, Never>) {
        lock.lock()
        self.task = task
        let shouldCancel = isCancelled
        lock.unlock()
        if shouldCancel { task.cancel() }
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let task = task
        lock.unlock()
        task?.cancel()
    }

    func finish() {
        lock.lock()
        task = nil
        lock.unlock()
    }
}

private final class PluginSessionProbeService: @unchecked Sendable {
    private static let echoOperation = PluginWireOperationDescriptor(
        identifier: "probe.echo",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )

    private static let hostDecoratedEchoOperation = PluginWireOperationDescriptor(
        identifier: "probe.echo-with-host-capability",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )

    private static let cancelSessionOperation = PluginWireOperationDescriptor(
        identifier: "probe.cancel-session",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )

    private static let terminateProcessOperation = PluginWireOperationDescriptor(
        identifier: "probe.terminate-process",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )

    private static let processIdentifierOperation = PluginWireOperationDescriptor(
        identifier: "probe.process-identifier",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )

    private static let malformedFrameOperation = PluginWireOperationDescriptor(
        identifier: "probe.send-malformed-frame",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )

    private static let hostDecorationCapability = PluginWireOperationDescriptor(
        identifier: "host.decorate",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )

    private static let manifest = PluginWireManifest(
        pluginIdentifier: "cc.nightcreek.pluginprobe.xpc-session",
        pluginVersion: "1.0.0",
        displayName: "PluginProbe XPC Session",
        operations: [
            echoOperation,
            hostDecoratedEchoOperation,
            cancelSessionOperation,
            terminateProcessOperation,
            processIdentifierOperation,
            malformedFrameOperation,
        ],
        capabilityRequirements: [
            PluginWireCapabilityRequirementDescriptor(
                capability: hostDecorationCapability,
                requirement: .optional
            )
        ]
    )

    private let codec = PluginWireCodec()
    private let providerWireSession = PluginProviderWireSession()
    private let lock = NSLock()
    private let handshake: PluginWireMessage
    private var peer: PluginSessionProbeXPCPeer?
    private var activeSessionID: UUID?
    private var invocations: [UUID: PluginSessionProbeInvocation] = [:]

    init() {
        handshake = .handshake(Self.manifest)
    }

    func attach(session: XPCSession) {
        lock.lock()
        peer = PluginSessionProbeXPCPeer(session: session)
        lock.unlock()
    }

    func close() {
        lock.lock()
        activeSessionID = nil
        let invocations = Array(self.invocations.values)
        self.invocations.removeAll()
        lock.unlock()
        invocations.forEach { $0.cancel() }
        providerWireSession.close()
    }

    func handle(_ receivedMessage: XPCReceivedMessage) -> Data? {
        guard let frame = try? receivedMessage.decode(as: Data.self) else { return nil }
        if let request = try? JSONDecoder().decode(SessionManifestRequest.self, from: frame),
           request.kind == "manifestRequest" {
            return try? codec.encode(handshake)
        }

        guard let message = try? codec.decode(frame) else { return nil }
        switch message.kind {
        case .handshakeRequest:
            guard let response = providerWireSession.response(to: message, manifest: Self.manifest) else {
                return nil
            }
            return try? codec.encode(response)

        case .handshakeAccepted:
            if !providerWireSession.accept(message) {
                guard message.replyToMessageID == handshake.messageID,
                      message.protocolVersion == handshake.protocolVersion,
                      let sessionID = message.sessionID else { return nil }
                lock.lock()
                activeSessionID = sessionID
                lock.unlock()
            }
            return nil

        case .invoke:
            guard receivedMessage.expectsReply,
                  let operation = message.operation,
                  let callID = message.callID,
                  isActive(sessionID: message.sessionID) else { return nil }
            if operation == Self.cancelSessionOperation {
                currentPeer?.cancelSession(reason: "The XPCSession probe simulated a peer transport interruption.")
                return nil
            }
            if operation == Self.terminateProcessOperation {
                guard Darwin.kill(Darwin.getpid(), SIGKILL) == 0 else {
                    fatalError("The XPCSession process-crash probe could not terminate its extension process.")
                }
                fatalError("The XPCSession process-crash probe was not terminated by SIGKILL.")
            }
            if operation == Self.processIdentifierOperation {
                guard let payload = message.payload,
                      let request = try? JSONDecoder().decode(SessionProbeRequest.self, from: payload),
                      let responsePayload = try? JSONEncoder().encode(
                        SessionProbeResponse(text: "pid:\(Darwin.getpid()):\(request.text)")
                      ) else { return nil }
                return try? codec.encode(
                    .invocationResult(replyingTo: message, operation: Self.processIdentifierOperation, payload: responsePayload)
                )
            }
            if operation == Self.malformedFrameOperation {
                guard let peer = currentPeer else { return nil }
                try? peer.send(Data("not-a-wire-frame".utf8))
                return nil
            }
            if operation == Self.echoOperation {
                return immediateEchoResponse(for: message)
            }
            guard operation == Self.hostDecoratedEchoOperation else { return nil }

            let deferredReply = PluginSessionProbeDeferredReply(message: receivedMessage)
            let invocation = PluginSessionProbeInvocation()
            lock.lock()
            guard invocations[callID] == nil else {
                lock.unlock()
                return nil
            }
            invocations[callID] = invocation
            lock.unlock()
            return receivedMessage.handoffReply(to: .global(qos: .userInitiated)) {
                let task = Task {
                    guard !Task.isCancelled else {
                        self.finishInvocation(callID: callID, invocation: invocation)
                        return
                    }
                    let response = await self.hostDecoratedEchoResponse(for: message)
                    if let responseFrame = try? self.codec.encode(response) {
                        deferredReply.send(responseFrame)
                    }
                    self.finishInvocation(callID: callID, invocation: invocation)
                }
                invocation.install(task)
            } as? Data

        case .cancelCall:
            guard isActive(sessionID: message.sessionID),
                  let callID = message.callID else { return nil }
            lock.lock()
            let invocation = invocations[callID]
            lock.unlock()
            invocation?.cancel()
            return nil

        case .endSession:
            guard let sessionID = message.sessionID,
                  isActive(sessionID: sessionID) else { return nil }
            _ = providerWireSession.end(message)
            lock.lock()
            if activeSessionID == sessionID { activeSessionID = nil }
            let invocations = Array(self.invocations.values)
            self.invocations.removeAll()
            lock.unlock()
            invocations.forEach { $0.cancel() }
            return nil

        default:
            return nil
        }
    }

    private func immediateEchoResponse(for message: PluginWireMessage) -> Data? {
        guard isActive(sessionID: message.sessionID),
              message.operation == Self.echoOperation,
              let payload = message.payload,
              let request = try? JSONDecoder().decode(SessionProbeRequest.self, from: payload),
              let responsePayload = try? JSONEncoder().encode(
                SessionProbeResponse(text: "xpc-session:\(request.text)")
              ) else {
            return nil
        }
        return try? codec.encode(
            .invocationResult(replyingTo: message, operation: Self.echoOperation, payload: responsePayload)
        )
    }

    private func hostDecoratedEchoResponse(for message: PluginWireMessage) async -> PluginWireMessage {
        guard isActive(sessionID: message.sessionID),
              message.operation == Self.hostDecoratedEchoOperation,
              let sessionID = message.sessionID,
              let callID = message.callID,
              let payload = message.payload,
              let request = try? JSONDecoder().decode(SessionProbeRequest.self, from: payload) else {
            return .invocationResult(
                replyingTo: message,
                operation: Self.hostDecoratedEchoOperation,
                failure: PluginWireFailure(code: .invalidPayload, message: "The invocation was not valid for this session.")
            )
        }

        do {
            guard let peer = currentPeer else {
                throw PluginWireCapabilityClientError.hostDidNotReturnResponse
            }
            let channel = PluginWireMessageChannel(
                request: { [peer, codec] wireMessage in
                    let requestFrame = try codec.encode(wireMessage)
                    let responseFrame = try await peer.request(requestFrame)
                    return try codec.decode(responseFrame)
                },
                send: { [peer, codec] wireMessage in
                    try peer.send(codec.encode(wireMessage))
                }
            )
            let capabilityClient = PluginWireCapabilityClient(
                sessionID: sessionID,
                manifest: Self.manifest,
                channel: channel
            )
            let capabilityPayload = try JSONEncoder().encode(request)
            let decoratedPayload = try await capabilityClient.invoke(
                Self.hostDecorationCapability,
                payload: capabilityPayload,
                context: PluginCallContext(sessionID: sessionID, callID: callID)
            )
            let decorated = try JSONDecoder().decode(SessionProbeResponse.self, from: decoratedPayload)
            let responsePayload = try JSONEncoder().encode(
                SessionProbeResponse(text: "xpc-session:\(request.text)|\(decorated.text)")
            )
            return .invocationResult(
                replyingTo: message,
                operation: Self.hostDecoratedEchoOperation,
                payload: responsePayload
            )
        } catch {
            return .invocationResult(
                replyingTo: message,
                operation: Self.hostDecoratedEchoOperation,
                failure: PluginWireFailure(code: .executionFailed, message: String(describing: error))
            )
        }
    }

    private func isActive(sessionID: UUID?) -> Bool {
        guard let sessionID else { return false }
        return providerWireSession.isActive(sessionID: sessionID) || sessionID == currentSessionID
    }

    private var currentSessionID: UUID? {
        lock.lock()
        defer { lock.unlock() }
        return activeSessionID
    }

    private var currentPeer: PluginSessionProbeXPCPeer? {
        lock.lock()
        defer { lock.unlock() }
        return peer
    }

    private func finishInvocation(callID: UUID, invocation: PluginSessionProbeInvocation) {
        lock.lock()
        if invocations[callID] === invocation {
            invocations[callID] = nil
        }
        lock.unlock()
        invocation.finish()
    }
}

@main
final class PluginSessionProbe: AppExtension {
    required init() {}

    @MainActor
    var configuration: ConnectionHandler {
        ConnectionHandler(onSessionRequest: { request in
            let service = PluginSessionProbeService()
            let (decision, session) = request.accept(
                incomingMessageHandler: { (receivedMessage: XPCReceivedMessage) -> Data? in
                    service.handle(receivedMessage)
                },
                cancellationHandler: { _ in service.close() }
            )
            service.attach(session: session)
            session.setPeerRequirement(
                .isFromSameTeam(andMatchesSigningIdentifier: "cc.nightcreek.pluginprobe.host")
            )
            return decision
        })
    }

    @AppExtensionPoint.Bind
    var boundExtensionPoint: AppExtensionPoint {
        AppExtensionPoint.Identifier(host: "cc.nightcreek.pluginprobe.host", name: "PluginProbe")
    }
}
