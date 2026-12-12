import Foundation
import PluginSystem
import PluginSystemTransport
import PluginSystemWire
import Testing

private struct RemoteRequest: Codable, Equatable, Sendable {
    let value: Int
}

private struct RemoteResponse: Codable, Equatable, Sendable {
    let value: Int
}

private let remoteOperation = PluginWireOperationDescriptor(
    identifier: "test.remote-operation",
    contractVersion: "1",
    requestFormatIdentifier: "application/vnd.emathica.remote-request+json",
    responseFormatIdentifier: "application/vnd.emathica.remote-response+json"
)

private let hostTransformOperation = PluginWireOperationDescriptor(
    identifier: "test.host-transform",
    contractVersion: "1",
    requestFormatIdentifier: "application/vnd.emathica.remote-request+json",
    responseFormatIdentifier: "application/vnd.emathica.remote-response+json"
)

@Test func remoteInvocationUsesDeclaredOperationAndCorrelatedSessionCall() async throws {
    let sessionID = UUID()
    let recorder = RemoteMessageRecorder()
    let channel = PluginWireMessageChannel { request in
        await recorder.recordRequest(request)
        return .invocationResult(
            replyingTo: request,
            operation: remoteOperation,
            payload: try JSONEncoder().encode(RemoteResponse(value: 42))
        )
    } send: { message in
        await recorder.recordControl(message)
    }
    let endpoint = try makeRemoteEndpoint(sessionID: sessionID, channel: channel)
    let callID = UUID()

    let response = try await endpoint.handle(
        RemoteRequest(value: 41),
        context: PluginCallContext(sessionID: sessionID, callID: callID)
    )

    #expect(response == RemoteResponse(value: 42))
    let request = try #require(await recorder.request)
    #expect(request.kind == .invoke)
    #expect(request.sessionID == sessionID)
    #expect(request.callID == callID)
    #expect(request.operation == remoteOperation)
    #expect(request.payloadFormatIdentifier == remoteOperation.requestFormatIdentifier)
    #expect(try JSONDecoder().decode(RemoteRequest.self, from: #require(request.payload)) == RemoteRequest(value: 41))
}

@Test func remotePluginCanCallBackIntoAGrantedHostCapabilityDuringInvocation() async throws {
    let transform = PluginCapability<RemoteRequest, RemoteResponse>(
        descriptor: PluginCapabilityDescriptor(
            identifier: hostTransformOperation.identifier,
            contractVersion: hostTransformOperation.contractVersion,
            requirement: .required
        )
    ) { request, _ in
        RemoteResponse(value: request.value + 1)
    }
    let binding = try PluginWireCapabilityBinding(operation: hostTransformOperation, capability: transform)
    let capabilityHost = try PluginWireCapabilityHost(capabilities: [binding])
    let manifest = remoteManifest(
        operations: [remoteOperation],
        capabilities: [
            PluginWireCapabilityRequirementDescriptor(capability: hostTransformOperation, requirement: .required)
        ]
    )
    let activation = try await capabilityHost.activate(.handshake(manifest))
    let channel = PluginWireMessageChannel { invocation in
        let argument = try JSONDecoder().decode(RemoteRequest.self, from: #require(invocation.payload))
        let callID = try #require(invocation.callID)
        let capabilityRequest = PluginWireMessage.capabilityRequest(
            sessionID: activation.sessionID,
            callID: callID,
            capability: hostTransformOperation,
            payload: try JSONEncoder().encode(argument),
            protocolVersion: invocation.protocolVersion
        )
        let capabilityResult = try #require(try await capabilityHost.handle(capabilityRequest))
        let transformed = try JSONDecoder().decode(RemoteResponse.self, from: #require(capabilityResult.payload))
        return .invocationResult(
            replyingTo: invocation,
            operation: remoteOperation,
            payload: try JSONEncoder().encode(transformed)
        )
    } send: { message in
        if let sessionID = message.sessionID, let callID = message.callID {
            _ = await capabilityHost.cancelCall(sessionID: sessionID, callID: callID)
        }
    }
    let endpoint = try PluginWireRemoteEndpoint<RemoteRequest, RemoteResponse>(
        manifest: manifest,
        sessionID: activation.sessionID,
        operation: remoteOperation,
        channel: channel
    )

    let response = try await endpoint.handle(
        RemoteRequest(value: 41),
        context: PluginCallContext(sessionID: activation.sessionID)
    )

    #expect(response == RemoteResponse(value: 42))
    #expect(await capabilityHost.activeSessionCount == 1)
    #expect(await capabilityHost.endSession(sessionID: activation.sessionID))
}

@Test func remoteInvocationRejectsWrongSessionAndUncorrelatedResponse() async throws {
    let sessionID = UUID()
    let channel = PluginWireMessageChannel { request in
        .invocationResult(
            replyingTo: .invocation(
                sessionID: sessionID,
                callID: request.callID ?? UUID(),
                operation: remoteOperation,
                payload: Data("{}".utf8)
            ),
            operation: remoteOperation,
            payload: try JSONEncoder().encode(RemoteResponse(value: 1))
        )
    } send: { _ in }
    let endpoint = try makeRemoteEndpoint(sessionID: sessionID, channel: channel)

    await #expect(throws: PluginWireRemoteInvocationError.sessionMismatch) {
        try await endpoint.handle(
            RemoteRequest(value: 1),
            context: PluginCallContext(sessionID: UUID())
        )
    }

    await #expect(throws: PluginWireRemoteInvocationError.unmatchedResponse) {
        try await endpoint.handle(
            RemoteRequest(value: 1),
            context: PluginCallContext(sessionID: sessionID)
        )
    }
}

@Test func remoteInvocationMapsPluginFailure() async throws {
    let sessionID = UUID()
    let failure = PluginWireFailure(code: .executionFailed, message: "remote operation failed")
    let channel = PluginWireMessageChannel { request in
        .invocationResult(replyingTo: request, operation: remoteOperation, failure: failure)
    } send: { _ in }
    let endpoint = try makeRemoteEndpoint(sessionID: sessionID, channel: channel)

    await #expect(throws: PluginWireRemoteInvocationError.remoteFailure(failure)) {
        try await endpoint.handle(
            RemoteRequest(value: 1),
            context: PluginCallContext(sessionID: sessionID)
        )
    }
}

@Test func remoteInvocationSendsCancellationAndDiscardsLateResponse() async throws {
    let sessionID = UUID()
    let state = PendingRemoteRequest()
    let channel = PluginWireMessageChannel { _ in
        await state.waitForResponse()
    } send: { message in
        await state.recordControl(message)
    }
    let endpoint = try makeRemoteEndpoint(sessionID: sessionID, channel: channel)
    let context = PluginCallContext(sessionID: sessionID)
    let task = Task {
        try await endpoint.handle(RemoteRequest(value: 1), context: context)
    }
    await state.waitUntilRequested()
    task.cancel()

    let cancellation = await state.waitForCancellation()
    #expect(cancellation.kind == .cancelCall)
    #expect(cancellation.sessionID == sessionID)
    #expect(cancellation.callID == context.callID)

    await state.releaseResponse(.invocationResult(
        replyingTo: .invocation(
            sessionID: sessionID,
            callID: context.callID,
            operation: remoteOperation,
            payload: try JSONEncoder().encode(RemoteRequest(value: 1))
        ),
        operation: remoteOperation,
        payload: try JSONEncoder().encode(RemoteResponse(value: 1))
    ))

    await #expect(throws: CancellationError.self) { try await task.value }
}

@Test func remoteEndpointMustDeclareSelectedOperation() async throws {
    let manifest = remoteManifest(operations: [])
    let channel = PluginWireMessageChannel { request in request } send: { _ in }

    #expect(throws: PluginWireRemoteInvocationError.operationNotDeclared(remoteOperation.identifier)) {
        try PluginWireRemoteEndpoint<RemoteRequest, RemoteResponse>(
            manifest: manifest,
            sessionID: UUID(),
            operation: remoteOperation,
            channel: channel
        )
    }
}

@Test func jsonRemoteAdapterRejectsAnOperationWithNonJSONPayloadFormats() async throws {
    let nonJSONOperation = PluginWireOperationDescriptor(
        identifier: remoteOperation.identifier,
        contractVersion: remoteOperation.contractVersion,
        requestFormatIdentifier: "application/cbor",
        responseFormatIdentifier: "application/cbor"
    )
    let channel = PluginWireMessageChannel { request in request } send: { _ in }

    #expect(throws: PluginWireRemoteInvocationError.unsupportedPayloadFormat(nonJSONOperation.identifier)) {
        try PluginWireRemoteEndpoint<RemoteRequest, RemoteResponse>(
            manifest: remoteManifest(operations: [nonJSONOperation]),
            sessionID: UUID(),
            operation: nonJSONOperation,
            channel: channel
        )
    }
}

private func makeRemoteEndpoint(
    sessionID: UUID,
    channel: PluginWireMessageChannel
) throws -> PluginWireRemoteEndpoint<RemoteRequest, RemoteResponse> {
    try PluginWireRemoteEndpoint(
        manifest: remoteManifest(),
        sessionID: sessionID,
        operation: remoteOperation,
        channel: channel
    )
}

private func remoteManifest(
    operations: [PluginWireOperationDescriptor] = [remoteOperation],
    capabilities: [PluginWireCapabilityRequirementDescriptor] = []
) -> PluginWireManifest {
    PluginWireManifest(
        pluginIdentifier: "cc.nightcreek.plugins.remote-test",
        pluginVersion: "1.0.0",
        displayName: "Remote Test Plugin",
        operations: operations,
        capabilityRequirements: capabilities
    )
}

private actor RemoteMessageRecorder {
    private(set) var request: PluginWireMessage?
    private(set) var controls: [PluginWireMessage] = []

    func recordRequest(_ message: PluginWireMessage) { request = message }
    func recordControl(_ message: PluginWireMessage) { controls.append(message) }
}

private actor PendingRemoteRequest {
    private var requested = false
    private var requestWaiter: CheckedContinuation<Void, Never>?
    private var responseContinuation: CheckedContinuation<PluginWireMessage, Never>?
    private var cancellation: PluginWireMessage?
    private var cancellationWaiter: CheckedContinuation<PluginWireMessage, Never>?

    func waitForResponse() async -> PluginWireMessage {
        requested = true
        requestWaiter?.resume()
        requestWaiter = nil
        return await withCheckedContinuation { responseContinuation = $0 }
    }

    func waitUntilRequested() async {
        if requested { return }
        await withCheckedContinuation { requestWaiter = $0 }
    }

    func recordControl(_ message: PluginWireMessage) {
        cancellation = message
        cancellationWaiter?.resume(returning: message)
        cancellationWaiter = nil
    }

    func waitForCancellation() async -> PluginWireMessage {
        if let cancellation { return cancellation }
        return await withCheckedContinuation { cancellationWaiter = $0 }
    }

    func releaseResponse(_ response: PluginWireMessage) {
        responseContinuation?.resume(returning: response)
        responseContinuation = nil
    }
}
