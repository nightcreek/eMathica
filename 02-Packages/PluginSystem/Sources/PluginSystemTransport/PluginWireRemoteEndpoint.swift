import Foundation
import PluginSystem
import PluginSystemWire

/// A request/reply channel supplied by a concrete process transport.
///
/// The channel owns byte framing, peer authentication, and concurrent reply
/// correlation. This adapter validates the PluginSystem wire messages passed
/// through it and does not depend on XPC or ExtensionFoundation.
public struct PluginWireMessageChannel: Sendable {
    private let requestOperation: @Sendable (PluginWireMessage) async throws -> PluginWireMessage
    private let sendOperation: @Sendable (PluginWireMessage) async throws -> Void

    /// Creates a channel that can exchange request/reply messages and send
    /// one-way control messages such as cancellation.
    public init(
        request: @escaping @Sendable (PluginWireMessage) async throws -> PluginWireMessage,
        send: @escaping @Sendable (PluginWireMessage) async throws -> Void
    ) {
        requestOperation = request
        sendOperation = send
    }

    /// Sends a request and waits for its correlated reply.
    public func request(_ message: PluginWireMessage) async throws -> PluginWireMessage {
        try await requestOperation(message)
    }

    /// Sends a one-way control message.
    public func send(_ message: PluginWireMessage) async throws {
        try await sendOperation(message)
    }
}

/// Adapts one declared remote plugin operation to the host's typed endpoint API.
public struct PluginWireRemoteEndpoint<Request: Codable & Sendable, Response: Codable & Sendable>: PluginEndpoint {
    public let descriptor: PluginDescriptor

    /// The operation that the remote plugin declared in its manifest.
    public let operation: PluginWireOperationDescriptor

    /// The session granted by the host during handshake.
    public let sessionID: UUID

    private let channel: PluginWireMessageChannel
    private let codec: PluginWireCodec

    /// Creates an endpoint adapter for one operation declared by the plugin.
    public init(
        manifest: PluginWireManifest,
        sessionID: UUID,
        operation: PluginWireOperationDescriptor,
        channel: PluginWireMessageChannel,
        maximumFrameSize: Int = PluginWireCodec.defaultMaximumFrameSize
    ) throws {
        guard manifest.operations.contains(operation) else {
            throw PluginWireRemoteInvocationError.operationNotDeclared(operation.identifier)
        }
        guard PluginWirePayloadFormat.isJSON(operation.requestFormatIdentifier),
              PluginWirePayloadFormat.isJSON(operation.responseFormatIdentifier) else {
            throw PluginWireRemoteInvocationError.unsupportedPayloadFormat(operation.identifier)
        }
        guard maximumFrameSize > 0 else {
            throw PluginWireRemoteInvocationError.invalidConfiguration
        }

        descriptor = PluginDescriptor(
            identifier: manifest.pluginIdentifier,
            version: manifest.pluginVersion,
            displayName: manifest.displayName
        )
        self.operation = operation
        self.sessionID = sessionID
        self.channel = channel
        codec = PluginWireCodec(
            supportedVersion: manifest.protocolVersion,
            maximumFrameSize: maximumFrameSize
        )
    }

    /// Encodes a typed host request, invokes the remote plugin, and validates
    /// the response's session, call, operation, and payload format.
    public func handle(_ request: Request, context: PluginCallContext) async throws -> Response {
        guard context.sessionID == sessionID else {
            throw PluginWireRemoteInvocationError.sessionMismatch
        }

        let payload: Data
        do {
            payload = try JSONEncoder().encode(request)
        } catch {
            throw PluginWireRemoteInvocationError.invalidRequestPayload(String(describing: error))
        }

        let message = PluginWireMessage.invocation(
            sessionID: sessionID,
            callID: context.callID,
            operation: operation,
            payload: payload,
            protocolVersion: codec.supportedVersion
        )
        do {
            _ = try codec.encode(message)
        } catch let error as PluginWireCodecError {
            throw PluginWireRemoteInvocationError.invalidWireMessage(error)
        }

        let response = try await withTaskCancellationHandler {
            let response = try await channel.request(message)
            try Task.checkCancellation()
            return response
        } onCancel: {
            let cancellation = PluginWireMessage.cancelCall(
                sessionID: sessionID,
                callID: context.callID,
                protocolVersion: codec.supportedVersion
            )
            Task { try? await channel.send(cancellation) }
        }

        do {
            _ = try codec.encode(response)
        } catch let error as PluginWireCodecError {
            throw PluginWireRemoteInvocationError.invalidWireMessage(error)
        }

        guard response.kind == .invocationResult,
              response.replyToMessageID == message.messageID,
              response.sessionID == sessionID,
              response.callID == context.callID,
              response.operation == operation else {
            throw PluginWireRemoteInvocationError.unmatchedResponse
        }

        if let failure = response.failure {
            throw PluginWireRemoteInvocationError.remoteFailure(failure)
        }
        guard let payload = response.payload,
              response.payloadFormatIdentifier == operation.responseFormatIdentifier else {
            throw PluginWireRemoteInvocationError.missingResponsePayload
        }

        do {
            return try JSONDecoder().decode(Response.self, from: payload)
        } catch {
            throw PluginWireRemoteInvocationError.invalidResponsePayload(String(describing: error))
        }
    }
}

/// A classified failure while adapting a remote operation to a typed endpoint.
public enum PluginWireRemoteInvocationError: Error, Equatable, Sendable {
    /// The selected operation is absent from the plugin's handshake manifest.
    case operationNotDeclared(String)

    /// The built-in Codable adapter only supports JSON payload formats.
    case unsupportedPayloadFormat(String)

    /// The transport configuration has an invalid frame-size limit.
    case invalidConfiguration

    /// The endpoint received a call from a different plugin session.
    case sessionMismatch

    /// The host could not encode its typed request.
    case invalidRequestPayload(String)

    /// The request or response violates the configured wire codec constraints.
    case invalidWireMessage(PluginWireCodecError)

    /// The response does not correlate to the request and declared operation.
    case unmatchedResponse

    /// The remote plugin reported a classified failure.
    case remoteFailure(PluginWireFailure)

    /// The remote plugin returned neither a payload nor a failure.
    case missingResponsePayload

    /// The host could not decode the remote response into its typed value.
    case invalidResponsePayload(String)
}
