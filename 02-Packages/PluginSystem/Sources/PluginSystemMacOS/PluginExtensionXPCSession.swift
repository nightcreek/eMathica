import ExtensionFoundation
import Foundation
import LightweightCodeRequirements
import PluginSystem
import PluginSystemTransport
import PluginSystemWire
import XPC

/// Failure states for the macOS external-extension session boundary.
public enum PluginExtensionXPCSessionError: Error, Equatable, Sendable {
    case noTrustRecord(String)
    case trustIdentityMismatch
    case invalidHandshakeTimeout
    case handshakeTimedOut
    case invalidHandshakeResponse
    case handshakeRejected(String)
    case alreadyAccepted
    case sessionNotAccepted
    case activationDoesNotMatchManifest
    case invalidXPCPayload
    case invalidWireFrame(PluginWireCodecError)
    case transportCancelled
}

/// A verified ExtensionKit process and its negotiated, permission-scoped wire session.
///
/// The host supplies a verified trust record before process launch. This type applies the
/// corresponding Team ID and signing identifier to the native XPC peer requirement, negotiates
/// a manifest, and only accepts the plugin after the caller has activated a
/// `PluginWireCapabilityHost` for that manifest.
@available(macOS 26.0, *)
public actor PluginExtensionXPCSession {
    private let processLifetime: PluginExtensionProcessLifetime
    private let xpcSession: XPCSession
    private let transport: PluginExtensionWireTransport
    private let handshakeRequest: PluginWireMessage
    private let manifest: PluginWireManifest
    private var activation: PluginWireActivation?
    private var capabilityHost: PluginWireCapabilityHost?
    private var didClose = false

    /// The remote plugin's signed manifest, received before a host session is granted.
    public var pluginManifest: PluginWireManifest { manifest }

    /// Whether the wire session and extension process have already ended.
    public var isClosed: Bool { didClose }

    /// Starts a system-discovered extension only when its identity matches the selected trust record.
    public static func connect(
        identity: AppExtensionIdentity,
        trustStore: PluginProviderTrustStore,
        maximumFrameSize: Int = PluginWireCodec.defaultMaximumFrameSize,
        handshakeTimeout: Duration = .seconds(15)
    ) async throws -> PluginExtensionXPCSession {
        guard handshakeTimeout > .zero else {
            throw PluginExtensionXPCSessionError.invalidHandshakeTimeout
        }
        guard let trustRecord = try await trustStore.record(
            forExtensionBundleIdentifier: identity.bundleIdentifier
        ) else {
            throw PluginExtensionXPCSessionError.noTrustRecord(identity.bundleIdentifier)
        }
        guard identity.bundleIdentifier == trustRecord.plugin.bundleIdentifier,
              identity.extensionPointIdentifier == trustRecord.extensionPointIdentifier,
              !trustRecord.plugin.teamIdentifier.isEmpty,
              !trustRecord.plugin.signingIdentifier.isEmpty else {
            throw PluginExtensionXPCSessionError.trustIdentityMismatch
        }

        let processCodeRequirement = try ProcessCodeRequirement.allOf {
            TeamIdentifier(trustRecord.plugin.teamIdentifier)
            SigningIdentifier(trustRecord.plugin.signingIdentifier)
        }
        let process = try await AppExtensionProcess(
            configuration: .init(appExtensionIdentity: identity)
        )
        let xpcSession = try process.makeXPCSession()
        xpcSession.setPeerRequirement(.codeRequirement(processCodeRequirement))

        let codec = PluginWireCodec(maximumFrameSize: maximumFrameSize)
        let transport = PluginExtensionWireTransport(session: xpcSession, codec: codec)
        await transport.installHandlers()

        do {
            try xpcSession.activate()
            let handshakeRequest = PluginWireMessage.handshakeRequest()
            let handshakeResponse = try await Self.requestHandshake(
                handshakeRequest,
                through: transport,
                timeout: handshakeTimeout
            )
            guard handshakeResponse.kind == .handshake,
                  handshakeResponse.replyToMessageID == handshakeRequest.messageID,
                  let manifest = handshakeResponse.manifest else {
                if handshakeResponse.kind == .handshakeRejected {
                    throw PluginExtensionXPCSessionError.handshakeRejected(
                        handshakeResponse.failure?.message ?? "The extension rejected the handshake."
                    )
                }
                throw PluginExtensionXPCSessionError.invalidHandshakeResponse
            }
            let pluginSession = PluginExtensionXPCSession(
                process: process,
                xpcSession: xpcSession,
                transport: transport,
                handshakeRequest: handshakeRequest,
                manifest: manifest
            )
            await transport.setTerminationHandler { [weak pluginSession] reason in
                await pluginSession?.close(reason: reason)
            }
            return pluginSession
        } catch {
            await transport.cancelPendingRequests()
            xpcSession.cancel(reason: "Plugin handshake failed")
            process.invalidate()
            throw error
        }
    }

    private static func requestHandshake(
        _ request: PluginWireMessage,
        through transport: PluginExtensionWireTransport,
        timeout: Duration
    ) async throws -> PluginWireMessage {
        try await withThrowingTaskGroup(of: PluginWireMessage.self) { group in
            group.addTask { try await transport.request(request) }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw PluginExtensionXPCSessionError.handshakeTimedOut
            }
            defer { group.cancelAll() }
            guard let response = try await group.next() else {
                throw PluginExtensionXPCSessionError.handshakeTimedOut
            }
            return response
        }
    }

    private init(
        process: AppExtensionProcess,
        xpcSession: XPCSession,
        transport: PluginExtensionWireTransport,
        handshakeRequest: PluginWireMessage,
        manifest: PluginWireManifest
    ) {
        processLifetime = PluginExtensionProcessLifetime(process)
        self.xpcSession = xpcSession
        self.transport = transport
        self.handshakeRequest = handshakeRequest
        self.manifest = manifest
    }

    /// Accepts the manifest and starts a session with only the capabilities bound by the caller.
    public func accept(
        activation: PluginWireActivation,
        capabilityHost: PluginWireCapabilityHost
    ) async throws {
        guard !didClose else { throw PluginExtensionXPCSessionError.transportCancelled }
        guard self.activation == nil else { throw PluginExtensionXPCSessionError.alreadyAccepted }
        guard activation.manifest == manifest else {
            throw PluginExtensionXPCSessionError.activationDoesNotMatchManifest
        }

        let accepted = PluginWireMessage.handshakeAccepted(
            replyingTo: handshakeRequest.messageID,
            sessionID: activation.sessionID,
            protocolVersion: manifest.protocolVersion
        )
        do {
            try await transport.acceptHandshake(accepted, capabilityHost: capabilityHost)
            guard !didClose else {
                await transport.removeCapabilityHost()
                _ = await capabilityHost.endSession(sessionID: activation.sessionID)
                throw PluginExtensionXPCSessionError.transportCancelled
            }
            self.activation = activation
            self.capabilityHost = capabilityHost
        } catch {
            await transport.removeCapabilityHost()
            _ = await capabilityHost.endSession(sessionID: activation.sessionID)
            throw error
        }
    }

    /// Rejects a manifest without granting a session or any host capability.
    public func rejectHandshake(message: String) async {
        guard activation == nil, !didClose else { return }
        let rejection = PluginWireMessage.handshakeRejected(
            replyingTo: handshakeRequest.messageID,
            failure: PluginWireFailure(code: .rejected, message: String(message.prefix(2_000))),
            protocolVersion: manifest.protocolVersion
        )
        try? await transport.send(rejection)
        await close(reason: "Plugin handshake rejected by host")
    }

    /// Adapts a manifest-declared operation to the host's typed PluginSystem endpoint contract.
    public func remoteEndpoint<Request: Codable & Sendable, Response: Codable & Sendable>(
        operationIdentifier: String,
        as requestType: Request.Type = Request.self,
        returning responseType: Response.Type = Response.self
    ) throws -> PluginWireRemoteEndpoint<Request, Response> {
        guard let activation else { throw PluginExtensionXPCSessionError.sessionNotAccepted }
        guard !didClose else { throw PluginExtensionXPCSessionError.transportCancelled }
        guard let operation = manifest.operations.first(where: { $0.identifier == operationIdentifier }) else {
            throw PluginWireRemoteInvocationError.operationNotDeclared(operationIdentifier)
        }
        return try PluginWireRemoteEndpoint(
            manifest: manifest,
            sessionID: activation.sessionID,
            operation: operation,
            channel: transport.messageChannel()
        )
    }

    /// Ends the wire session, revokes host capabilities, and invalidates the extension process.
    public func close(reason: String = "Plugin session ended by host") async {
        guard !didClose else { return }
        didClose = true

        let acceptedActivation = activation
        let acceptedCapabilityHost = capabilityHost
        activation = nil
        capabilityHost = nil
        await transport.removeCapabilityHost()

        if let acceptedActivation {
            if let acceptedCapabilityHost {
                _ = await acceptedCapabilityHost.endSession(sessionID: acceptedActivation.sessionID)
            }
            let endSession = PluginWireMessage.endSession(
                sessionID: acceptedActivation.sessionID,
                protocolVersion: manifest.protocolVersion
            )
            try? await transport.send(endSession)
        }

        await transport.cancelPendingRequests()
        xpcSession.cancel(reason: String(reason.prefix(1_000)))
        processLifetime.invalidate()
    }
}

@available(macOS 26.0, *)
private actor PluginExtensionWireTransport {
    private let session: XPCSession
    private let codec: PluginWireCodec
    private var pending: [UUID: CheckedContinuation<PluginWireMessage, any Error>] = [:]
    private var capabilityHost: PluginWireCapabilityHost?
    private var acceptsCapabilityRequests = false
    private var activeSessionID: UUID?
    private var terminationHandler: (@Sendable (String) async -> Void)?
    private var didNotifyTermination = false
    private var cancellationDescription: String?

    init(session: XPCSession, codec: PluginWireCodec) {
        self.session = session
        self.codec = codec
    }

    func installHandlers() {
        session.setIncomingMessageHandler { (receivedMessage: XPCReceivedMessage) -> Data? in
            let frame: Data
            do {
                frame = try receivedMessage.decode(as: Data.self)
            } catch {
                Task {
                    await self.transportWasCancelled(
                        "The extension sent a non-Data XPC payload.",
                        terminalError: PluginExtensionXPCSessionError.invalidXPCPayload
                    )
                }
                return nil
            }
            let deferredReply = PluginExtensionDeferredXPCReply(message: receivedMessage)
            return receivedMessage.handoffReply(to: .global(qos: .userInitiated)) {
                Task { await self.receive(frame, deferredReply: deferredReply) }
            } as? Data
        }
        session.setCancellationHandler { error in
            Task {
                await self.transportWasCancelled(
                    error.debugDescription,
                    terminalError: error
                )
            }
        }
    }

    func setTerminationHandler(_ handler: @escaping @Sendable (String) async -> Void) {
        terminationHandler = handler
        if let cancellationDescription {
            Task { await self.notifyTermination(cancellationDescription) }
        }
    }

    func acceptHandshake(
        _ message: PluginWireMessage,
        capabilityHost: PluginWireCapabilityHost
    ) throws {
        self.capabilityHost = capabilityHost
        do {
            try send(message)
            activeSessionID = message.sessionID
            acceptsCapabilityRequests = true
        } catch {
            self.capabilityHost = nil
            throw error
        }
    }

    func removeCapabilityHost() {
        capabilityHost = nil
        acceptsCapabilityRequests = false
        activeSessionID = nil
    }

    func request(_ message: PluginWireMessage) async throws -> PluginWireMessage {
        let frame = try codec.encode(message)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard cancellationDescription == nil else {
                    continuation.resume(throwing: PluginExtensionXPCSessionError.transportCancelled)
                    return
                }
                guard pending[message.messageID] == nil else {
                    continuation.resume(throwing: PluginWireCodecError.invalidMessage("duplicate pending message identifier"))
                    return
                }
                pending[message.messageID] = continuation
                do {
                    try session.send(frame) { (result: Result<Data, any Error>) in
                        switch result {
                        case let .success(responseFrame):
                            Task { await self.receive(responseFrame) }
                        case let .failure(error):
                            Task {
                                await self.transportRequestFailed(
                                    messageID: message.messageID,
                                    error: error
                                )
                            }
                        }
                    }
                } catch {
                    pending.removeValue(forKey: message.messageID)?.resume(throwing: error)
                    Task {
                        await self.transportRequestFailed(
                            messageID: nil,
                            error: error
                        )
                    }
                }
            }
        } onCancel: {
            Task { await self.cancelPendingRequest(messageID: message.messageID) }
        }
    }

    func send(_ message: PluginWireMessage) throws {
        guard cancellationDescription == nil else {
            throw PluginExtensionXPCSessionError.transportCancelled
        }
        try session.send(codec.encode(message))
    }

    nonisolated func messageChannel() -> PluginWireMessageChannel {
        let transport = self
        return PluginWireMessageChannel(
            request: { message in try await transport.request(message) },
            send: { message in try await transport.send(message) }
        )
    }

    func cancelPendingRequests() {
        failPendingRequests("The plugin XPC session was cancelled.")
    }

    private func cancelPendingRequest(messageID: UUID) {
        pending.removeValue(forKey: messageID)?.resume(throwing: CancellationError())
    }

    private func failPendingRequests(_ explanation: String) {
        guard cancellationDescription == nil else { return }
        cancellationDescription = String(explanation.prefix(1_000))
        let pendingRequests = Array(pending.values)
        pending.removeAll()
        for continuation in pendingRequests {
            continuation.resume(throwing: PluginExtensionXPCSessionError.transportCancelled)
        }
    }

    private func transportRequestFailed(messageID: UUID?, error: any Error) async {
        await transportWasCancelled(
            String(describing: error),
            failingMessageID: messageID,
            terminalError: error
        )
    }

    private func transportWasCancelled(
        _ explanation: String,
        failingMessageID: UUID? = nil,
        terminalError: (any Error)? = nil
    ) async {
        guard cancellationDescription == nil else { return }
        let boundedExplanation = String(explanation.prefix(1_000))
        cancellationDescription = boundedExplanation
        acceptsCapabilityRequests = false
        let sessionID = activeSessionID
        activeSessionID = nil
        let failure = terminalError ?? PluginExtensionXPCSessionError.transportCancelled
        let pendingRequests: [CheckedContinuation<PluginWireMessage, any Error>]
        if let failingMessageID, let failingRequest = pending.removeValue(forKey: failingMessageID) {
            pendingRequests = [failingRequest] + Array(pending.values)
        } else {
            pendingRequests = Array(pending.values)
        }
        pending.removeAll()
        if let sessionID, let capabilityHost {
            _ = await capabilityHost.endSession(sessionID: sessionID)
        }
        for continuation in pendingRequests {
            continuation.resume(throwing: failure)
        }
        await notifyTermination(boundedExplanation)
    }

    private func notifyTermination(_ explanation: String) async {
        guard !didNotifyTermination, let terminationHandler else { return }
        didNotifyTermination = true
        await terminationHandler(String(explanation.prefix(1_000)))
    }

    private func receive(
        _ frame: Data,
        deferredReply: PluginExtensionDeferredXPCReply? = nil
    ) async {
        let message: PluginWireMessage
        do {
            message = try codec.decode(frame)
        } catch let error as PluginWireCodecError {
            await transportWasCancelled(
                "The extension sent an invalid wire frame: \(error).",
                terminalError: PluginExtensionXPCSessionError.invalidWireFrame(error)
            )
            return
        } catch {
            await transportWasCancelled(
                "The extension sent an unreadable wire frame.",
                terminalError: PluginExtensionXPCSessionError.invalidWireFrame(.malformedFrame)
            )
            return
        }
        if let replyTo = message.replyToMessageID,
           let continuation = pending.removeValue(forKey: replyTo) {
            continuation.resume(returning: message)
            return
        }

        guard message.kind == .capabilityRequest || message.kind == .cancelCall || message.kind == .endSession else {
            return
        }
        if message.kind == .endSession {
            guard acceptsCapabilityRequests,
                  message.sessionID == activeSessionID,
                  let capabilityHost else { return }
            do {
                _ = try await capabilityHost.handle(message)
                acceptsCapabilityRequests = false
                await notifyTermination("The plugin ended its session.")
            } catch {
                return
            }
            return
        }
        guard acceptsCapabilityRequests, let capabilityHost else {
            await sendDeniedCapabilityResult(
                for: message,
                explanation: "No active host capability session accepts this request.",
                deferredReply: deferredReply
            )
            return
        }
        do {
            if let response = try await capabilityHost.handle(message) {
                try send(response, replyingTo: deferredReply)
            }
        } catch {
            await sendDeniedCapabilityResult(
                for: message,
                explanation: String(describing: error),
                deferredReply: deferredReply
            )
        }
    }

    private func sendDeniedCapabilityResult(
        for message: PluginWireMessage,
        explanation: String,
        deferredReply: PluginExtensionDeferredXPCReply?
    ) async {
        guard message.kind == .capabilityRequest, let operation = message.operation else { return }
        let failure = PluginWireFailure(code: .capabilityDenied, message: String(explanation.prefix(2_000)))
        let result = PluginWireMessage.capabilityResult(
            replyingTo: message,
            capability: operation,
            failure: failure
        )
        try? send(result, replyingTo: deferredReply)
    }

    private func send(
        _ message: PluginWireMessage,
        replyingTo deferredReply: PluginExtensionDeferredXPCReply?
    ) throws {
        let frame = try codec.encode(message)
        guard let deferredReply, deferredReply.expectsReply else {
            try session.send(frame)
            return
        }
        deferredReply.send(frame)
    }
}

@available(macOS 26.0, *)
private final class PluginExtensionDeferredXPCReply: @unchecked Sendable {
    private let message: XPCReceivedMessage

    init(message: XPCReceivedMessage) {
        self.message = message
    }

    var expectsReply: Bool { message.expectsReply }

    func send(_ frame: Data) {
        guard message.expectsReply else { return }
        message.reply(frame)
    }
}

@available(macOS 26.0, *)
private final class PluginExtensionProcessLifetime: @unchecked Sendable {
    private let lock = NSLock()
    private let process: AppExtensionProcess
    private var isInvalidated = false

    init(_ process: AppExtensionProcess) {
        self.process = process
    }

    func invalidate() {
        lock.lock()
        let shouldInvalidate = !isInvalidated
        isInvalidated = true
        lock.unlock()
        if shouldInvalidate { process.invalidate() }
    }

    deinit {
        invalidate()
    }
}
