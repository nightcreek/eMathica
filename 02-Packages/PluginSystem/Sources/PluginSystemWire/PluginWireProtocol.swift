import Foundation

/// A major/minor version for the serialized plugin host protocol.
public struct PluginWireProtocolVersion: Codable, Hashable, Sendable {
    /// The protocol major version.
    public let major: Int

    /// The protocol minor version.
    public let minor: Int

    /// The protocol version implemented by this package revision.
    public static let current = Self(major: 1, minor: 1)

    /// Creates a protocol version from its major and minor components.
    public init(major: Int, minor: Int) {
        self.major = major
        self.minor = minor
    }
}

/// Declares a request/response operation exposed by a plugin or host capability.
public struct PluginWireOperationDescriptor: Codable, Hashable, Sendable {
    /// The stable identifier of the operation.
    public let identifier: String

    /// The version of the operation contract.
    public let contractVersion: String

    /// The format identifier required for request payloads.
    public let requestFormatIdentifier: String

    /// The format identifier used for successful response payloads.
    public let responseFormatIdentifier: String

    /// Creates an operation descriptor with explicit wire formats.
    public init(
        identifier: String,
        contractVersion: String,
        requestFormatIdentifier: String,
        responseFormatIdentifier: String
    ) {
        self.identifier = identifier
        self.contractVersion = contractVersion
        self.requestFormatIdentifier = requestFormatIdentifier
        self.responseFormatIdentifier = responseFormatIdentifier
    }
}

/// Recognizes the JSON payload formats supported by the built-in Codable adapters.
public enum PluginWirePayloadFormat {
    /// Returns whether a media-type identifier names JSON or a JSON-based format.
    public static func isJSON(_ identifier: String) -> Bool {
        let normalized = identifier.lowercased()
        return normalized == "application/json" || normalized.hasSuffix("+json")
    }
}

/// States whether a plugin can start without a host capability.
public enum PluginWireCapabilityRequirement: String, Codable, Hashable, Sendable {
    /// The plugin cannot start unless the host binds this capability.
    case required

    /// The plugin may start without this capability.
    case optional
}

/// Declares a versioned host capability required by a plugin.
public struct PluginWireCapabilityRequirementDescriptor: Codable, Hashable, Sendable {
    /// The capability contract the host must provide.
    public let capability: PluginWireOperationDescriptor

    /// Whether the plugin can start when the host does not provide the capability.
    public let requirement: PluginWireCapabilityRequirement

    /// Creates a capability requirement from an operation and requirement kind.
    public init(
        capability: PluginWireOperationDescriptor,
        requirement: PluginWireCapabilityRequirement
    ) {
        self.capability = capability
        self.requirement = requirement
    }
}

/// Describes a plugin before the host grants it a session.
public struct PluginWireManifest: Codable, Hashable, Sendable {
    /// The stable identifier of the plugin.
    public let pluginIdentifier: String

    /// The plugin's release version.
    public let pluginVersion: String

    /// A name suitable for display in host interfaces.
    public let displayName: String

    /// The wire protocol version implemented by the plugin.
    public let protocolVersion: PluginWireProtocolVersion

    /// The operations that the host may invoke on the plugin.
    public let operations: [PluginWireOperationDescriptor]

    /// The host capabilities the plugin requests.
    public let capabilityRequirements: [PluginWireCapabilityRequirementDescriptor]

    /// Creates a plugin manifest containing operations and host capability requirements.
    public init(
        pluginIdentifier: String,
        pluginVersion: String,
        displayName: String,
        protocolVersion: PluginWireProtocolVersion = .current,
        operations: [PluginWireOperationDescriptor],
        capabilityRequirements: [PluginWireCapabilityRequirementDescriptor] = []
    ) {
        self.pluginIdentifier = pluginIdentifier
        self.pluginVersion = pluginVersion
        self.displayName = displayName
        self.protocolVersion = protocolVersion
        self.operations = operations
        self.capabilityRequirements = capabilityRequirements
    }
}

/// Identifies the kind of a message exchanged by the plugin host protocol.
public enum PluginWireMessageKind: String, Codable, Hashable, Sendable {
    /// Requests a plugin manifest before the host grants a session.
    case handshakeRequest

    /// Announces a plugin manifest before activating a session.
    case handshake

    /// Confirms that the host accepted a handshake and created a session.
    case handshakeAccepted

    /// Rejects a handshake with a reason the host can display or log.
    case handshakeRejected

    /// Asks a plugin to run one of its declared operations.
    case invoke

    /// Asks the host to run one of its declared capabilities.
    case capabilityRequest

    /// Returns a capability result or failure to a plugin.
    case capabilityResult

    /// Returns an invocation result or failure to the host.
    case invocationResult

    /// Cancels one invocation in an active session.
    case cancelCall

    /// Ends an active plugin session.
    case endSession
}

/// Gives a stable, transport-neutral classification to a plugin failure.
public enum PluginWireFailureCode: String, Codable, Hashable, Sendable {
    /// The requested operation is not declared by the receiver.
    case unsupportedOperation

    /// The requested capability was not granted for this session.
    case capabilityDenied

    /// The receiver does not support the requested contract version.
    case incompatibleContract

    /// The receiver could not decode or validate the request payload.
    case invalidPayload

    /// The receiver failed while running the requested work.
    case executionFailed

    /// The request was cancelled before it completed.
    case cancelled

    /// The receiver rejected the plugin manifest or protocol version.
    case rejected
}

/// Carries a stable failure code and a human-readable diagnostic.
public struct PluginWireFailure: Codable, Hashable, Sendable {
    /// A stable failure category suitable for programmatic handling.
    public let code: PluginWireFailureCode

    /// A diagnostic message suitable for logs and developer tools.
    public let message: String

    /// Creates a classified failure with a diagnostic message.
    public init(code: PluginWireFailureCode, message: String) {
        self.code = code
        self.message = message
    }
}

/// One versioned message exchanged across a plugin process boundary.
public struct PluginWireMessage: Codable, Hashable, Sendable {
    /// The major/minor protocol version used to encode this message.
    public let protocolVersion: PluginWireProtocolVersion

    /// A unique identifier for this message.
    public let messageID: UUID

    /// The message this message answers, when it is a response.
    public let replyToMessageID: UUID?

    /// The active plugin session, when the message belongs to one.
    public let sessionID: UUID?

    /// The invocation whose work this message belongs to.
    public let callID: UUID?

    /// The message's protocol role.
    public let kind: PluginWireMessageKind

    /// The plugin's manifest, present only during handshake.
    public let manifest: PluginWireManifest?

    /// The invoked operation or capability contract, when applicable.
    public let operation: PluginWireOperationDescriptor?

    /// The format identifier for `payload`, when a payload is present.
    public let payloadFormatIdentifier: String?

    /// Opaque request or response bytes owned by the declared operation contract.
    public let payload: Data?

    /// A classified failure for rejected handshakes or failed operations.
    public let failure: PluginWireFailure?

    private init(
        protocolVersion: PluginWireProtocolVersion,
        messageID: UUID = UUID(),
        replyToMessageID: UUID? = nil,
        sessionID: UUID? = nil,
        callID: UUID? = nil,
        kind: PluginWireMessageKind,
        manifest: PluginWireManifest? = nil,
        operation: PluginWireOperationDescriptor? = nil,
        payloadFormatIdentifier: String? = nil,
        payload: Data? = nil,
        failure: PluginWireFailure? = nil
    ) {
        self.protocolVersion = protocolVersion
        self.messageID = messageID
        self.replyToMessageID = replyToMessageID
        self.sessionID = sessionID
        self.callID = callID
        self.kind = kind
        self.manifest = manifest
        self.operation = operation
        self.payloadFormatIdentifier = payloadFormatIdentifier
        self.payload = payload
        self.failure = failure
    }

    /// Creates a handshake message containing the plugin's manifest.
    public static func handshake(
        _ manifest: PluginWireManifest,
        replyingTo requestID: UUID? = nil
    ) -> Self {
        Self(
            protocolVersion: manifest.protocolVersion,
            replyToMessageID: requestID,
            kind: .handshake,
            manifest: manifest
        )
    }

    /// Requests the plugin's manifest before the host activates a session.
    public static func handshakeRequest(
        protocolVersion: PluginWireProtocolVersion = .current
    ) -> Self {
        Self(protocolVersion: protocolVersion, kind: .handshakeRequest)
    }

    /// Creates a handshake acceptance tied to the request message.
    public static func handshakeAccepted(
        replyingTo requestID: UUID,
        sessionID: UUID,
        protocolVersion: PluginWireProtocolVersion = .current
    ) -> Self {
        Self(
            protocolVersion: protocolVersion,
            replyToMessageID: requestID,
            sessionID: sessionID,
            kind: .handshakeAccepted
        )
    }

    /// Creates a handshake rejection tied to the request message.
    public static func handshakeRejected(
        replyingTo requestID: UUID,
        failure: PluginWireFailure,
        protocolVersion: PluginWireProtocolVersion = .current
    ) -> Self {
        Self(
            protocolVersion: protocolVersion,
            replyToMessageID: requestID,
            kind: .handshakeRejected,
            failure: failure
        )
    }

    /// Creates a host request for one plugin operation.
    public static func invocation(
        sessionID: UUID,
        callID: UUID,
        operation: PluginWireOperationDescriptor,
        payload: Data,
        protocolVersion: PluginWireProtocolVersion = .current
    ) -> Self {
        Self(
            protocolVersion: protocolVersion,
            sessionID: sessionID,
            callID: callID,
            kind: .invoke,
            operation: operation,
            payloadFormatIdentifier: operation.requestFormatIdentifier,
            payload: payload
        )
    }

    /// Creates a plugin request for one host capability.
    public static func capabilityRequest(
        sessionID: UUID,
        callID: UUID,
        capability: PluginWireOperationDescriptor,
        payload: Data,
        protocolVersion: PluginWireProtocolVersion = .current
    ) -> Self {
        Self(
            protocolVersion: protocolVersion,
            sessionID: sessionID,
            callID: callID,
            kind: .capabilityRequest,
            operation: capability,
            payloadFormatIdentifier: capability.requestFormatIdentifier,
            payload: payload
        )
    }

    /// Creates a host capability result or failure for a plugin request.
    public static func capabilityResult(
        replyingTo request: PluginWireMessage,
        capability: PluginWireOperationDescriptor,
        payload: Data? = nil,
        failure: PluginWireFailure? = nil
    ) -> Self {
        Self(
            protocolVersion: request.protocolVersion,
            replyToMessageID: request.messageID,
            sessionID: request.sessionID,
            callID: request.callID,
            kind: .capabilityResult,
            operation: capability,
            payloadFormatIdentifier: payload == nil ? nil : capability.responseFormatIdentifier,
            payload: payload,
            failure: failure
        )
    }

    /// Creates a plugin invocation result or failure for a host request.
    public static func invocationResult(
        replyingTo request: PluginWireMessage,
        operation: PluginWireOperationDescriptor,
        payload: Data? = nil,
        failure: PluginWireFailure? = nil
    ) -> Self {
        Self(
            protocolVersion: request.protocolVersion,
            replyToMessageID: request.messageID,
            sessionID: request.sessionID,
            callID: request.callID,
            kind: .invocationResult,
            operation: operation,
            payloadFormatIdentifier: payload == nil ? nil : operation.responseFormatIdentifier,
            payload: payload,
            failure: failure
        )
    }

    /// Creates a request to cancel one invocation in a session.
    public static func cancelCall(
        sessionID: UUID,
        callID: UUID,
        protocolVersion: PluginWireProtocolVersion = .current
    ) -> Self {
        Self(protocolVersion: protocolVersion, sessionID: sessionID, callID: callID, kind: .cancelCall)
    }

    /// Creates a request to end a plugin session.
    public static func endSession(
        sessionID: UUID,
        protocolVersion: PluginWireProtocolVersion = .current
    ) -> Self {
        Self(protocolVersion: protocolVersion, sessionID: sessionID, kind: .endSession)
    }

    fileprivate func validate() throws {
        guard protocolVersion.major > 0, protocolVersion.minor >= 0 else {
            throw PluginWireCodecError.invalidMessage("protocol version must have a positive major and nonnegative minor")
        }

        switch kind {
        case .handshakeRequest:
            guard sessionID == nil, callID == nil, replyToMessageID == nil,
                  manifest == nil, operation == nil, payloadFormatIdentifier == nil,
                  payload == nil, failure == nil else {
                throw PluginWireCodecError.invalidMessage("handshake request fields do not match the message kind")
            }

        case .handshake:
            guard let manifest, sessionID == nil, callID == nil,
                  manifest.protocolVersion == protocolVersion,
                  operation == nil, payloadFormatIdentifier == nil, payload == nil, failure == nil else {
                throw PluginWireCodecError.invalidMessage("handshake fields do not match the message kind")
            }
            try manifest.validate()

        case .handshakeAccepted:
            guard replyToMessageID != nil, sessionID != nil, callID == nil,
                  manifest == nil, operation == nil, payloadFormatIdentifier == nil, payload == nil, failure == nil else {
                throw PluginWireCodecError.invalidMessage("handshake acceptance fields do not match the message kind")
            }

        case .handshakeRejected:
            guard replyToMessageID != nil, sessionID == nil, callID == nil,
                  manifest == nil, operation == nil, payloadFormatIdentifier == nil, payload == nil, failure != nil else {
                throw PluginWireCodecError.invalidMessage("handshake rejection fields do not match the message kind")
            }
            try failure?.validate()

        case .invoke, .capabilityRequest:
            guard sessionID != nil, callID != nil, replyToMessageID == nil,
                  let operation, let payloadFormatIdentifier, payload != nil,
                  manifest == nil, failure == nil else {
                throw PluginWireCodecError.invalidMessage("request fields do not match the message kind")
            }
            try operation.validate()
            guard payloadFormatIdentifier == operation.requestFormatIdentifier else {
                throw PluginWireCodecError.invalidMessage("request payload format does not match its operation")
            }

        case .capabilityResult, .invocationResult:
            guard replyToMessageID != nil, sessionID != nil, callID != nil,
                  let operation, manifest == nil,
                  (payload != nil) != (failure != nil) else {
                throw PluginWireCodecError.invalidMessage("result fields do not match the message kind")
            }
            try operation.validate()
            if payload != nil {
                guard payloadFormatIdentifier == operation.responseFormatIdentifier else {
                    throw PluginWireCodecError.invalidMessage("result payload format does not match its operation")
                }
            } else {
                guard payloadFormatIdentifier == nil else {
                    throw PluginWireCodecError.invalidMessage("failed result must not declare a payload format")
                }
            }
            try failure?.validate()

        case .cancelCall:
            guard sessionID != nil, callID != nil, replyToMessageID == nil,
                  manifest == nil, operation == nil, payloadFormatIdentifier == nil, payload == nil, failure == nil else {
                throw PluginWireCodecError.invalidMessage("cancellation fields do not match the message kind")
            }

        case .endSession:
            guard sessionID != nil, callID == nil, replyToMessageID == nil,
                  manifest == nil, operation == nil, payloadFormatIdentifier == nil, payload == nil, failure == nil else {
                throw PluginWireCodecError.invalidMessage("session-end fields do not match the message kind")
            }
        }

        if let manifest { try manifest.validate() }
        if let failure { try failure.validate() }
    }
}

private extension PluginWireManifest {
    func validate() throws {
        guard isValidIdentifier(pluginIdentifier), isValidIdentifier(pluginVersion),
              isValidText(displayName), protocolVersion.major > 0, protocolVersion.minor >= 0,
              !operations.isEmpty, operations.count <= 128 else {
            throw PluginWireCodecError.invalidMessage("manifest metadata is invalid")
        }
        guard Set(operations.map(\.identifier)).count == operations.count else {
            throw PluginWireCodecError.invalidMessage("manifest contains duplicate operation identifiers")
        }
        guard Set(capabilityRequirements.map { $0.capability.identifier }).count == capabilityRequirements.count else {
            throw PluginWireCodecError.invalidMessage("manifest contains duplicate capability identifiers")
        }
        for operation in operations { try operation.validate() }
        for capability in capabilityRequirements { try capability.capability.validate() }
    }
}

private extension PluginWireOperationDescriptor {
    func validate() throws {
        guard isValidIdentifier(identifier), isValidIdentifier(contractVersion),
              isValidIdentifier(requestFormatIdentifier), isValidIdentifier(responseFormatIdentifier) else {
            throw PluginWireCodecError.invalidMessage("operation metadata is invalid")
        }
    }
}

private extension PluginWireFailure {
    func validate() throws {
        guard isValidText(message) else {
            throw PluginWireCodecError.invalidMessage("failure message is empty or exceeds the limit")
        }
    }
}

private func isValidIdentifier(_ value: String) -> Bool {
    !value.isEmpty && value.utf8.count <= 256 && !value.contains("\0")
}

private func isValidText(_ value: String) -> Bool {
    !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value.utf8.count <= 2_048
}

/// Encodes and decodes bounded JSON frames for a plugin process transport.
public struct PluginWireCodec: Sendable {
    /// The default maximum encoded frame size, in bytes.
    public static let defaultMaximumFrameSize = 8 * 1_024 * 1_024

    /// The protocol version this codec accepts.
    public let supportedVersion: PluginWireProtocolVersion

    /// The largest encoded or decoded frame this codec accepts, in bytes.
    public let maximumFrameSize: Int

    /// Creates a codec with an explicit protocol version and frame-size limit.
    public init(
        supportedVersion: PluginWireProtocolVersion = .current,
        maximumFrameSize: Int = PluginWireCodec.defaultMaximumFrameSize
    ) {
        self.supportedVersion = supportedVersion
        self.maximumFrameSize = maximumFrameSize
    }

    /// Encodes a validated message as deterministic JSON bytes.
    public func encode(_ message: PluginWireMessage) throws -> Data {
        guard maximumFrameSize > 0 else { throw PluginWireCodecError.invalidConfiguration }
        try validateProtocolVersion(message.protocolVersion)
        try message.validate()

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let frame = try encoder.encode(message)
        guard frame.count <= maximumFrameSize else {
            throw PluginWireCodecError.frameTooLarge(received: frame.count, maximum: maximumFrameSize)
        }
        return frame
    }

    /// Decodes one bounded JSON frame and validates its protocol and message shape.
    public func decode(_ frame: Data) throws -> PluginWireMessage {
        guard maximumFrameSize > 0 else { throw PluginWireCodecError.invalidConfiguration }
        guard frame.count <= maximumFrameSize else {
            throw PluginWireCodecError.frameTooLarge(received: frame.count, maximum: maximumFrameSize)
        }

        let message: PluginWireMessage
        do {
            message = try JSONDecoder().decode(PluginWireMessage.self, from: frame)
        } catch {
            throw PluginWireCodecError.malformedFrame
        }
        try validateProtocolVersion(message.protocolVersion)
        try message.validate()
        return message
    }

    private func validateProtocolVersion(_ version: PluginWireProtocolVersion) throws {
        guard version.major == supportedVersion.major else {
            throw PluginWireCodecError.unsupportedMajorVersion(
                received: version.major,
                supported: supportedVersion.major
            )
        }
    }
}

/// Describes why a wire frame could not be accepted by a codec.
public enum PluginWireCodecError: Error, Equatable, Sendable {
    /// The input or encoded frame exceeds the configured size limit.
    case frameTooLarge(received: Int, maximum: Int)

    /// The frame uses a different protocol major version.
    case unsupportedMajorVersion(received: Int, supported: Int)

    /// The bytes do not contain a decodable plugin wire message.
    case malformedFrame

    /// A decodable message contains fields that are invalid for its message kind.
    case invalidMessage(String)

    /// The codec was configured with a nonpositive maximum frame size.
    case invalidConfiguration
}
