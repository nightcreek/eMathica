import ExtensionFoundation
import Foundation
import LightweightCodeRequirements
import PlaneSamplingProviderOperation
import PluginProviderWireSession
import PluginSystemWire
import XPC

private struct ProbeRequest: Codable, Sendable {
    let text: String
}

private struct ProbeResponse: Codable, Sendable {
    let text: String
}

private final class ExternalProbeSessionService: @unchecked Sendable {
    private static let echoOperation = PluginWireOperationDescriptor(
        identifier: "probe.echo",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )
    private static let planeSamplingInspectionOperation = PlaneSamplingProviderOperation.descriptor

    private let codec = PluginWireCodec()
    private let wireSession = PluginProviderWireSession()
    private let manifest: PluginWireManifest

    init() {
        let manifest = PluginWireManifest(
            pluginIdentifier: "cc.nightcreek.pluginprobe.external-session",
            pluginVersion: "1.0.0",
            displayName: "eMathica 外部采样检查 Provider",
            operations: [Self.echoOperation, Self.planeSamplingInspectionOperation]
        )
        self.manifest = manifest
    }

    func handle(_ frame: Data) -> Data? {
        guard let message = try? codec.decode(frame) else { return nil }
        switch message.kind {
        case .handshakeRequest:
            guard let response = wireSession.response(to: message, manifest: manifest) else { return nil }
            return try? codec.encode(response)

        case .handshakeAccepted:
            wireSession.accept(message)
            return nil

        case .invoke:
            guard wireSession.isActive(sessionID: message.sessionID),
                  let operation = message.operation,
                  message.callID != nil else { return nil }
            guard let payload = message.payload else {
                return try? codec.encode(
                    .invocationResult(
                        replyingTo: message,
                        operation: operation,
                        failure: PluginWireFailure(code: .invalidPayload, message: "The operation payload is missing.")
                    )
                )
            }

            let responsePayload: Data
            if operation == Self.echoOperation,
               let request = try? JSONDecoder().decode(ProbeRequest.self, from: payload),
               let response = try? JSONEncoder().encode(ProbeResponse(text: "external-provider:\(request.text)")) {
                responsePayload = response
            } else if operation == Self.planeSamplingInspectionOperation,
                      let response = try? PlaneSamplingProviderOperation.handle(payload) {
                responsePayload = response
            } else {
                let isDeclaredOperation = operation == Self.echoOperation || operation == Self.planeSamplingInspectionOperation
                let failure = PluginWireFailure(
                    code: isDeclaredOperation ? .invalidPayload : .unsupportedOperation,
                    message: "The external provider could not handle the declared operation request."
                )
                return try? codec.encode(
                    .invocationResult(replyingTo: message, operation: operation, failure: failure)
                )
            }

            return try? codec.encode(
                .invocationResult(replyingTo: message, operation: operation, payload: responsePayload)
            )

        case .endSession:
            wireSession.end(message)
            return nil

        case .cancelCall, .capabilityRequest, .capabilityResult, .handshake, .handshakeRejected,
             .invocationResult:
            return nil
        }
    }

    func close() {
        wireSession.close()
    }
}

@main
final class PluginProbe: AppExtension {
    required init() {}

    @MainActor
    var configuration: ConnectionHandler {
        ConnectionHandler(onSessionRequest: { request in
            let service = ExternalProbeSessionService()
            let (decision, session) = request.accept(
                incomingMessageHandler: { (frame: Data) -> Data? in
                    service.handle(frame)
                },
                cancellationHandler: { _ in
                    service.close()
                }
            )
            guard let hostTeamIdentifier = Bundle.main.object(forInfoDictionaryKey: "PluginHostTeamIdentifier") as? String,
                  let hostSigningIdentifier = Bundle.main.object(forInfoDictionaryKey: "PluginHostSigningIdentifier") as? String,
                  let peerRequirement = try? ProcessCodeRequirement.allOf(requirement: {
                      TeamIdentifier(hostTeamIdentifier)
                      SigningIdentifier(hostSigningIdentifier)
                  }) else {
                service.close()
                session.cancel(reason: "The provider could not create the eMathica peer requirement.")
                return decision
            }
            session.setPeerRequirement(.codeRequirement(peerRequirement))
            return decision
        })
    }

    @AppExtensionPoint.Bind
    var boundExtensionPoint: AppExtensionPoint {
        #if PLUGIN_HOST_ISOLATED_ACCEPTANCE
        AppExtensionPoint.Identifier(
            host: "cc.nightcreek.eMathica.pluginworkflowacceptance",
            name: "Plugin"
        )
        #else
        AppExtensionPoint.Identifier(host: "eMathica.eMathica", name: "Plugin")
        #endif
    }
}
