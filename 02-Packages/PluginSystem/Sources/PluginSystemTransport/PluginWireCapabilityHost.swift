import Foundation
import PluginSystem
import PluginSystemWire

/// A version mismatch between a plugin's capability request and host offerings.
public enum PluginWireCapabilityBindingIssue: Hashable, Sendable {
    /// The host does not offer a required capability.
    case missingRequired(String)

    /// The host does not offer an optional capability.
    case missingOptional(String)

    /// The host operation differs from a required plugin contract.
    case incompatibleRequired(String)

    /// The host operation differs from an optional plugin contract.
    case incompatibleOptional(String)
}

/// Describes why a wire capability host could not activate a plugin handshake.
public enum PluginWireCapabilityHostError: Error, Equatable, Sendable {
    /// The handshake message was not a valid plugin handshake.
    case invalidHandshake

    /// Two host bindings use the same capability identifier.
    case duplicateCapability(String)

    /// A wire descriptor does not match its typed host capability identifier or version.
    case capabilityDescriptorMismatch(String)

    /// The built-in Codable adapter only supports JSON payload formats.
    case unsupportedPayloadFormat(String)

    /// A wire message failed structural or protocol validation.
    case invalidWireMessage(PluginWireCodecError)

    /// One or more required plugin capabilities are missing or incompatible.
    case requiredCapabilitiesUnavailable([PluginWireCapabilityBindingIssue])

    /// The message kind cannot be handled by the capability host.
    case unsupportedMessageKind(PluginWireMessageKind)
}

/// A validated activation returned after the host accepts a plugin handshake.
public struct PluginWireActivation: Hashable, Sendable {
    /// The session identifier granted to this plugin instance.
    public let sessionID: UUID

    /// The manifest accepted by the host.
    public let manifest: PluginWireManifest

    /// Optional capability requirements the host could not bind.
    public let capabilityIssues: [PluginWireCapabilityBindingIssue]

    fileprivate init(
        sessionID: UUID,
        manifest: PluginWireManifest,
        capabilityIssues: [PluginWireCapabilityBindingIssue]
    ) {
        self.sessionID = sessionID
        self.manifest = manifest
        self.capabilityIssues = capabilityIssues
    }
}

/// Adapts a typed host capability to the declared wire request and response formats.
public struct PluginWireCapabilityBinding: Sendable {
    /// The wire operation exposed to an external plugin.
    public let operation: PluginWireOperationDescriptor

    private let invokeOperation: @Sendable (Data, PluginCallContext, PluginSessionAuthority) async throws -> Data

    /// Creates a wire adapter for a Codable capability owned by another Package.
    public init<Request: Codable & Sendable, Response: Codable & Sendable>(
        operation: PluginWireOperationDescriptor,
        capability: PluginCapability<Request, Response>
    ) throws {
        guard capability.descriptor.identifier == operation.identifier,
              capability.descriptor.contractVersion == operation.contractVersion else {
            throw PluginWireCapabilityHostError.capabilityDescriptorMismatch(operation.identifier)
        }
        guard PluginWirePayloadFormat.isJSON(operation.requestFormatIdentifier),
              PluginWirePayloadFormat.isJSON(operation.responseFormatIdentifier) else {
            throw PluginWireCapabilityHostError.unsupportedPayloadFormat(operation.identifier)
        }
        self.operation = operation
        invokeOperation = { payload, context, authority in
            let request = try JSONDecoder().decode(Request.self, from: payload)
            let sessionCapability = await authority.bind(capability)
            let response = try await sessionCapability.call(request, context: context)
            return try JSONEncoder().encode(response)
        }
    }

    fileprivate func invoke(
        _ payload: Data,
        context: PluginCallContext,
        authority: PluginSessionAuthority
    ) async throws -> Data {
        try await invokeOperation(payload, context, authority)
    }
}

/// Routes validated wire capability requests through host-owned typed package APIs.
public actor PluginWireCapabilityHost {
    private struct ActiveSession: Sendable {
        let authority: PluginSessionAuthority
        let capabilities: [String: PluginWireCapabilityBinding]
    }

    private struct InFlightCall: Sendable {
        let sessionID: UUID
        let callID: UUID
        let task: Task<Data, any Error>
    }

    private let codec: PluginWireCodec
    private let capabilities: [String: PluginWireCapabilityBinding]
    private var sessions: [UUID: ActiveSession] = [:]
    private var inFlight: [UUID: InFlightCall] = [:]

    /// Creates a host that offers a fixed set of explicitly bound capabilities.
    public init(
        capabilities: [PluginWireCapabilityBinding],
        supportedVersion: PluginWireProtocolVersion = .current,
        maximumFrameSize: Int = PluginWireCodec.defaultMaximumFrameSize
    ) throws {
        guard maximumFrameSize > 0 else {
            throw PluginWireCapabilityHostError.invalidWireMessage(.invalidConfiguration)
        }
        var indexed: [String: PluginWireCapabilityBinding] = [:]
        for capability in capabilities {
            guard indexed[capability.operation.identifier] == nil else {
                throw PluginWireCapabilityHostError.duplicateCapability(capability.operation.identifier)
            }
            indexed[capability.operation.identifier] = capability
        }
        self.codec = PluginWireCodec(
            supportedVersion: supportedVersion,
            maximumFrameSize: maximumFrameSize
        )
        self.capabilities = indexed
    }

    /// Accepts a validated handshake and creates a permission-scoped plugin session.
    public func activate(_ handshake: PluginWireMessage) throws -> PluginWireActivation {
        do {
            _ = try codec.encode(handshake)
        } catch let error as PluginWireCodecError {
            throw PluginWireCapabilityHostError.invalidWireMessage(error)
        } catch {
            throw PluginWireCapabilityHostError.invalidHandshake
        }
        guard handshake.kind == .handshake, let manifest = handshake.manifest else {
            throw PluginWireCapabilityHostError.invalidHandshake
        }

        var sessionCapabilities: [String: PluginWireCapabilityBinding] = [:]
        var issues: [PluginWireCapabilityBindingIssue] = []
        var requiredIssues: [PluginWireCapabilityBindingIssue] = []
        for requirement in manifest.capabilityRequirements {
            let required = requirement.requirement == .required
            let issue: PluginWireCapabilityBindingIssue?
            if let available = capabilities[requirement.capability.identifier] {
                if available.operation == requirement.capability {
                    sessionCapabilities[available.operation.identifier] = available
                    issue = nil
                } else {
                    issue = required
                        ? .incompatibleRequired(requirement.capability.identifier)
                        : .incompatibleOptional(requirement.capability.identifier)
                }
            } else {
                issue = required
                    ? .missingRequired(requirement.capability.identifier)
                    : .missingOptional(requirement.capability.identifier)
            }
            if let issue {
                issues.append(issue)
                if required { requiredIssues.append(issue) }
            }
        }

        guard requiredIssues.isEmpty else {
            throw PluginWireCapabilityHostError.requiredCapabilitiesUnavailable(requiredIssues)
        }

        let authority = PluginSessionAuthority()
        sessions[authority.sessionID] = ActiveSession(
            authority: authority,
            capabilities: sessionCapabilities
        )
        return PluginWireActivation(
            sessionID: authority.sessionID,
            manifest: manifest,
            capabilityIssues: issues
        )
    }

    /// Activates a local workflow manifest and returns a session-scoped caller for its
    /// declared host capabilities. The workflow still reaches Package APIs only through
    /// the bindings supplied to this host.
    public func activateWorkflow(
        _ manifest: PluginWireManifest
    ) throws -> PluginWireCapabilityClient {
        let activation = try activate(.handshake(manifest))
        let host = self
        let channel = PluginWireMessageChannel(
            request: { message in
                guard let response = try await host.handle(message) else {
                    throw PluginWireCapabilityClientError.hostDidNotReturnResponse
                }
                return response
            },
            send: { message in
                _ = try await host.handle(message)
            }
        )
        return PluginWireCapabilityClient(
            sessionID: activation.sessionID,
            manifest: activation.manifest,
            channel: channel
        )
    }

    /// Handles a capability request, cancellation, or session-end message.
    public func handle(_ message: PluginWireMessage) async throws -> PluginWireMessage? {
        do {
            _ = try codec.encode(message)
        } catch let error as PluginWireCodecError {
            throw PluginWireCapabilityHostError.invalidWireMessage(error)
        } catch {
            throw PluginWireCapabilityHostError.invalidHandshake
        }

        switch message.kind {
        case .capabilityRequest:
            return await handleCapabilityRequest(message)
        case .cancelCall:
            if let sessionID = message.sessionID, let callID = message.callID {
                cancelCall(sessionID: sessionID, callID: callID)
            }
            return nil
        case .endSession:
            if let sessionID = message.sessionID {
                await endSession(sessionID: sessionID)
            }
            return nil
        default:
            throw PluginWireCapabilityHostError.unsupportedMessageKind(message.kind)
        }
    }

    /// Ends one session, revokes its capabilities, and cancels its in-flight calls.
    @discardableResult
    public func endSession(sessionID: UUID) async -> Bool {
        guard let session = sessions.removeValue(forKey: sessionID) else { return false }
        await session.authority.end()
        for call in inFlight.values where call.sessionID == sessionID {
            call.task.cancel()
        }
        return true
    }

    /// Cancels every in-flight capability request for one plugin invocation.
    @discardableResult
    public func cancelCall(sessionID: UUID, callID: UUID) -> Bool {
        guard sessions[sessionID] != nil else { return false }
        let calls = inFlight.values.filter { $0.sessionID == sessionID && $0.callID == callID }
        for call in calls { call.task.cancel() }
        return !calls.isEmpty
    }

    /// Returns the number of active plugin sessions.
    public var activeSessionCount: Int { sessions.count }

    private func handleCapabilityRequest(_ message: PluginWireMessage) async -> PluginWireMessage? {
        guard let sessionID = message.sessionID,
              let callID = message.callID,
              let operation = message.operation,
              let payload = message.payload,
              let session = sessions[sessionID] else {
            return deniedResult(for: message, code: .capabilityDenied, explanation: "No active session grants this capability.")
        }
        guard let capability = session.capabilities[operation.identifier] else {
            return deniedResult(for: message, code: .capabilityDenied, explanation: "This session does not grant the requested capability.")
        }
        guard capability.operation == operation else {
            return deniedResult(for: message, code: .incompatibleContract, explanation: "The requested capability contract does not match the host binding.")
        }

        let requestContext = PluginCallContext(sessionID: sessionID, callID: callID)
        let task = Task {
            try await capability.invoke(payload, context: requestContext, authority: session.authority)
        }
        inFlight[message.messageID] = InFlightCall(sessionID: sessionID, callID: callID, task: task)

        do {
            let responsePayload = try await task.value
            inFlight[message.messageID] = nil
            guard !task.isCancelled, sessions[sessionID] != nil else {
                return deniedResult(for: message, code: .cancelled, explanation: "The capability request was cancelled or its session ended.")
            }
            return boundedResult(for: message, operation: operation, payload: responsePayload)
        } catch {
            inFlight[message.messageID] = nil
            let code: PluginWireFailureCode
            if task.isCancelled || error is CancellationError {
                code = .cancelled
            } else if error is DecodingError || error is EncodingError {
                code = .invalidPayload
            } else if (error as? PluginCapabilityError) == .sessionEnded {
                code = .capabilityDenied
            } else {
                code = .executionFailed
            }
            return deniedResult(
                for: message,
                code: code,
                explanation: String(describing: error)
            )
        }
    }

    private func deniedResult(
        for message: PluginWireMessage,
        code: PluginWireFailureCode,
        explanation: String
    ) -> PluginWireMessage? {
        guard let operation = message.operation else { return nil }
        let boundedMessage = String(explanation.prefix(2_000))
        return boundedResult(
            for: message,
            operation: operation,
            failure: PluginWireFailure(
                code: code,
                message: boundedMessage.isEmpty ? "The capability request failed." : boundedMessage
            )
        )
    }

    private func boundedResult(
        for request: PluginWireMessage,
        operation: PluginWireOperationDescriptor,
        payload: Data? = nil,
        failure: PluginWireFailure? = nil
    ) -> PluginWireMessage? {
        let response = PluginWireMessage.capabilityResult(
            replyingTo: request,
            capability: operation,
            payload: payload,
            failure: failure
        )
        guard (try? codec.encode(response)) == nil else { return response }

        let sizeFailure = PluginWireMessage.capabilityResult(
            replyingTo: request,
            capability: operation,
            failure: PluginWireFailure(
                code: .invalidPayload,
                message: "The capability response exceeds the configured frame limit."
            )
        )
        return (try? codec.encode(sizeFailure)) == nil ? nil : sizeFailure
    }
}
