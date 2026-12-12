import Foundation
import PluginSystem
import PluginSystemWire

/// A session-scoped client for invoking explicitly declared host capabilities over a wire channel.
public struct PluginWireCapabilityClient: Sendable {
    public let sessionID: UUID
    public let manifest: PluginWireManifest

    private let channel: PluginWireMessageChannel

    /// Creates a client for the exact manifest and session accepted by the remote host.
    ///
    /// The client only formats and validates requests. The host remains responsible for
    /// authenticating the peer and enforcing which capabilities are bound to this session.
    public init(
        sessionID: UUID,
        manifest: PluginWireManifest,
        channel: PluginWireMessageChannel
    ) {
        self.sessionID = sessionID
        self.manifest = manifest
        self.channel = channel
    }

    /// Invokes one exact capability declared and bound for this session.
    public func invoke(
        _ operation: PluginWireOperationDescriptor,
        payload: Data,
        context: PluginCallContext
    ) async throws -> Data {
        guard context.sessionID == sessionID else {
            throw PluginWireCapabilityClientError.sessionMismatch
        }
        guard manifest.capabilityRequirements.contains(where: {
            $0.capability == operation
        }) else {
            throw PluginWireCapabilityClientError.capabilityNotDeclared(operation.identifier)
        }
        guard PluginWirePayloadFormat.isJSON(operation.requestFormatIdentifier),
              PluginWirePayloadFormat.isJSON(operation.responseFormatIdentifier) else {
            throw PluginWireCapabilityClientError.unsupportedPayloadFormat(operation.identifier)
        }

        let request = PluginWireMessage.capabilityRequest(
            sessionID: sessionID,
            callID: context.callID,
            capability: operation,
            payload: payload,
            protocolVersion: manifest.protocolVersion
        )
        let response = try await withTaskCancellationHandler {
            let response = try await channel.request(request)
            try Task.checkCancellation()
            return response
        } onCancel: {
            let cancellation = PluginWireMessage.cancelCall(
                sessionID: sessionID,
                callID: context.callID,
                protocolVersion: manifest.protocolVersion
            )
            Task { try? await channel.send(cancellation) }
        }

        guard response.kind == .capabilityResult,
              response.replyToMessageID == request.messageID,
              response.sessionID == sessionID,
              response.callID == context.callID,
              response.operation == operation else {
            throw PluginWireCapabilityClientError.unmatchedResponse
        }
        if let failure = response.failure {
            if failure.code == .cancelled { throw CancellationError() }
            throw PluginWireCapabilityClientError.remoteFailure(failure)
        }
        guard let payload = response.payload,
              response.payloadFormatIdentifier == operation.responseFormatIdentifier else {
            throw PluginWireCapabilityClientError.missingResponsePayload
        }
        return payload
    }

    /// Cancels every capability request associated with one workflow invocation.
    public func cancel(callID: UUID) async {
        let message = PluginWireMessage.cancelCall(
            sessionID: sessionID,
            callID: callID,
            protocolVersion: manifest.protocolVersion
        )
        try? await channel.send(message)
    }

    /// Ends the capability session and revokes its bound operations.
    public func close() async {
        let message = PluginWireMessage.endSession(
            sessionID: sessionID,
            protocolVersion: manifest.protocolVersion
        )
        try? await channel.send(message)
    }
}

/// A classified failure while invoking an in-process workflow capability.
public enum PluginWireCapabilityClientError: Error, Equatable, Sendable {
    case sessionMismatch
    case capabilityNotDeclared(String)
    case unsupportedPayloadFormat(String)
    case unmatchedResponse
    case remoteFailure(PluginWireFailure)
    case missingResponsePayload
    case hostDidNotReturnResponse
}
