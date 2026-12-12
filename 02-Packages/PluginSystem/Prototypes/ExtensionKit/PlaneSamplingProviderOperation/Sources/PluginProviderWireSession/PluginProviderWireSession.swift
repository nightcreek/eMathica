import Foundation
import PluginSystemWire

/// Tracks the handshake request and active session for an ExtensionKit wire provider.
///
/// The request identifier is the correlation authority for both the manifest response
/// and the host's acceptance message. A provider must not activate a session based on
/// the manifest response's own message identifier.
public final class PluginProviderWireSession: @unchecked Sendable {
    private let lock = NSLock()
    private var handshakeRequestID: UUID?
    private var protocolVersion: PluginWireProtocolVersion?
    private var activeSessionID: UUID?

    public init() {}

    /// Produces a correlated manifest response or a rejection for an unsupported major version.
    public func response(
        to request: PluginWireMessage,
        manifest: PluginWireManifest
    ) -> PluginWireMessage? {
        guard request.kind == .handshakeRequest else { return nil }

        guard request.protocolVersion.major == manifest.protocolVersion.major else {
            lock.lock()
            handshakeRequestID = nil
            protocolVersion = nil
            activeSessionID = nil
            lock.unlock()
            return .handshakeRejected(
                replyingTo: request.messageID,
                failure: PluginWireFailure(
                    code: .rejected,
                    message: "Unsupported wire protocol major version."
                ),
                protocolVersion: manifest.protocolVersion
            )
        }

        lock.lock()
        handshakeRequestID = request.messageID
        protocolVersion = manifest.protocolVersion
        activeSessionID = nil
        lock.unlock()
        return .handshake(manifest, replyingTo: request.messageID)
    }

    /// Activates a session only when the host's acceptance replies to our handshake request.
    @discardableResult
    public func accept(_ message: PluginWireMessage) -> Bool {
        guard message.kind == .handshakeAccepted,
              let replyToMessageID = message.replyToMessageID,
              let sessionID = message.sessionID else { return false }

        lock.lock()
        defer { lock.unlock() }
        guard handshakeRequestID == replyToMessageID,
              protocolVersion == message.protocolVersion else { return false }
        activeSessionID = sessionID
        return true
    }

    /// Reports whether an invocation belongs to the current accepted session.
    public func isActive(sessionID: UUID?) -> Bool {
        guard let sessionID else { return false }
        lock.lock()
        defer { lock.unlock() }
        return activeSessionID == sessionID
    }

    /// Ends only the session named by a matching end-session message.
    @discardableResult
    public func end(_ message: PluginWireMessage) -> Bool {
        guard message.kind == .endSession,
              let sessionID = message.sessionID else { return false }
        lock.lock()
        defer { lock.unlock() }
        guard activeSessionID == sessionID else { return false }
        activeSessionID = nil
        return true
    }

    /// Clears pending handshake and active-session state when the XPC session closes.
    public func close() {
        lock.lock()
        handshakeRequestID = nil
        protocolVersion = nil
        activeSessionID = nil
        lock.unlock()
    }
}
