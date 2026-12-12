import Foundation
import PluginSystemWire
@testable import PluginProviderWireSession
import Testing

private let manifest = PluginWireManifest(
    pluginIdentifier: "test.provider",
    pluginVersion: "1.0.0",
    displayName: "Test Provider",
    operations: []
)

@Test func manifestResponseUsesTheHandshakeRequestIdentifier() throws {
    let session = PluginProviderWireSession()
    let request = PluginWireMessage.handshakeRequest()

    let response = try #require(session.response(to: request, manifest: manifest))

    #expect(response.kind == .handshake)
    #expect(response.replyToMessageID == request.messageID)
    #expect(response.manifest == manifest)
}

@Test func acceptanceRequiresTheOriginalRequestAndMatchingProtocolVersion() throws {
    let session = PluginProviderWireSession()
    let request = PluginWireMessage.handshakeRequest()
    _ = session.response(to: request, manifest: manifest)
    let sessionID = UUID()
    let wrongRequestAcceptance = PluginWireMessage.handshakeAccepted(
        replyingTo: UUID(),
        sessionID: sessionID,
        protocolVersion: manifest.protocolVersion
    )

    #expect(!session.accept(wrongRequestAcceptance))
    #expect(!session.isActive(sessionID: sessionID))

    let wrongVersionAcceptance = PluginWireMessage.handshakeAccepted(
        replyingTo: request.messageID,
        sessionID: sessionID,
        protocolVersion: .init(
            major: manifest.protocolVersion.major,
            minor: manifest.protocolVersion.minor + 1
        )
    )
    #expect(!session.accept(wrongVersionAcceptance))
    #expect(!session.isActive(sessionID: sessionID))

    let accepted = PluginWireMessage.handshakeAccepted(
        replyingTo: request.messageID,
        sessionID: sessionID,
        protocolVersion: manifest.protocolVersion
    )
    #expect(session.accept(accepted))
    #expect(session.isActive(sessionID: sessionID))
}

@Test func unsupportedProtocolMajorIsRejectedAndCannotActivate() throws {
    let session = PluginProviderWireSession()
    let request = PluginWireMessage.handshakeRequest(protocolVersion: .init(major: 2, minor: 0))

    let response = try #require(session.response(to: request, manifest: manifest))

    #expect(response.kind == .handshakeRejected)
    #expect(response.replyToMessageID == request.messageID)
    let acceptance = PluginWireMessage.handshakeAccepted(
        replyingTo: request.messageID,
        sessionID: UUID(),
        protocolVersion: manifest.protocolVersion
    )
    #expect(!session.accept(acceptance))
}

@Test func onlyMatchingEndSessionAndCloseClearTheSession() throws {
    let session = PluginProviderWireSession()
    let request = PluginWireMessage.handshakeRequest()
    _ = session.response(to: request, manifest: manifest)
    let sessionID = UUID()
    let accepted = PluginWireMessage.handshakeAccepted(
        replyingTo: request.messageID,
        sessionID: sessionID,
        protocolVersion: manifest.protocolVersion
    )
    #expect(session.accept(accepted))

    #expect(!session.end(.endSession(sessionID: UUID())))
    #expect(session.isActive(sessionID: sessionID))
    #expect(session.end(.endSession(sessionID: sessionID)))
    #expect(!session.isActive(sessionID: sessionID))

    let nextRequest = PluginWireMessage.handshakeRequest()
    _ = session.response(to: nextRequest, manifest: manifest)
    let nextSessionID = UUID()
    #expect(session.accept(.handshakeAccepted(
        replyingTo: nextRequest.messageID,
        sessionID: nextSessionID,
        protocolVersion: manifest.protocolVersion
    )))
    session.close()
    #expect(!session.isActive(sessionID: nextSessionID))
}
