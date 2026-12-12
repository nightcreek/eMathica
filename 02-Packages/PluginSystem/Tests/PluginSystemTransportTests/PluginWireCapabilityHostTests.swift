import Foundation
import PluginSystem
import PluginSystemTransport
import PluginSystemWire
import Testing

private struct IntegerRequest: Codable, Equatable, Sendable {
    let value: Int
}

private struct IntegerResponse: Codable, Equatable, Sendable {
    let value: Int
}

private struct TextRequest: Codable, Sendable {
    let value: String
}

private struct TextResponse: Codable, Sendable {
    let value: String
}

private let incrementOperation = PluginWireOperationDescriptor(
    identifier: "math.increment",
    contractVersion: "1",
    requestFormatIdentifier: "application/vnd.emathica.integer-request+json",
    responseFormatIdentifier: "application/vnd.emathica.integer-response+json"
)

private let largeResponseOperation = PluginWireOperationDescriptor(
    identifier: "test.large-response",
    contractVersion: "1",
    requestFormatIdentifier: "application/vnd.emathica.text-request+json",
    responseFormatIdentifier: "application/vnd.emathica.text-response+json"
)

@Test func externalCapabilityRoundTripsThroughTheHostOwnedTypedPort() async throws {
    let recorder = WireCallRecorder()
    let host = try makeHost { request, context in
        await recorder.record(context)
        return IntegerResponse(value: request.value + 1)
    }
    let handshake = PluginWireMessage.handshake(manifest())
    let activation = try await host.activate(handshake)
    let callID = UUID()
    let request = PluginWireMessage.capabilityRequest(
        sessionID: activation.sessionID,
        callID: callID,
        capability: incrementOperation,
        payload: try JSONEncoder().encode(IntegerRequest(value: 41))
    )

    let response = try #require(try await host.handle(request))

    #expect(response.kind == .capabilityResult)
    #expect(response.replyToMessageID == request.messageID)
    #expect(response.sessionID == activation.sessionID)
    #expect(response.callID == callID)
    #expect(try JSONDecoder().decode(IntegerResponse.self, from: #require(response.payload)) == IntegerResponse(value: 42))
    #expect(await recorder.contexts == [PluginCallContext(sessionID: activation.sessionID, callID: callID)])
}

@Test func missingOptionalCapabilityIsReportedAndDeniedAtCallTime() async throws {
    let host = try PluginWireCapabilityHost(capabilities: [])
    let manifest = manifest(requirement: .optional)
    let activation = try await host.activate(.handshake(manifest))

    #expect(activation.capabilityIssues == [.missingOptional(incrementOperation.identifier)])

    let request = PluginWireMessage.capabilityRequest(
        sessionID: activation.sessionID,
        callID: UUID(),
        capability: incrementOperation,
        payload: try JSONEncoder().encode(IntegerRequest(value: 1))
    )
    let response = try #require(try await host.handle(request))
    #expect(response.failure?.code == .capabilityDenied)
}

@Test func missingOrIncompatibleRequiredCapabilityPreventsActivation() async throws {
    let emptyHost = try PluginWireCapabilityHost(capabilities: [])
    let missing = PluginWireCapabilityBindingIssue.missingRequired(incrementOperation.identifier)
    await #expect(throws: PluginWireCapabilityHostError.requiredCapabilitiesUnavailable([missing])) {
        _ = try await emptyHost.activate(.handshake(manifest()))
    }

    let anotherOperation = PluginWireOperationDescriptor(
        identifier: incrementOperation.identifier,
        contractVersion: "2",
        requestFormatIdentifier: incrementOperation.requestFormatIdentifier,
        responseFormatIdentifier: incrementOperation.responseFormatIdentifier
    )
    let incompatibleHost = try makeHost(operation: anotherOperation) { request, _ in
        IntegerResponse(value: request.value + 1)
    }
    let incompatible = PluginWireCapabilityBindingIssue.incompatibleRequired(incrementOperation.identifier)
    await #expect(throws: PluginWireCapabilityHostError.requiredCapabilitiesUnavailable([incompatible])) {
        _ = try await incompatibleHost.activate(.handshake(manifest()))
    }
}

@Test func jsonCapabilityAdapterRejectsNonJSONPayloadFormats() throws {
    let operation = PluginWireOperationDescriptor(
        identifier: "math.increment",
        contractVersion: "1",
        requestFormatIdentifier: "application/cbor",
        responseFormatIdentifier: "application/cbor"
    )
    let capability = PluginCapability<IntegerRequest, IntegerResponse>(
        descriptor: PluginCapabilityDescriptor(
            identifier: operation.identifier,
            contractVersion: operation.contractVersion,
            requirement: .required
        )
    ) { request, _ in
        IntegerResponse(value: request.value + 1)
    }

    #expect(throws: PluginWireCapabilityHostError.unsupportedPayloadFormat(operation.identifier)) {
        try PluginWireCapabilityBinding(operation: operation, capability: capability)
    }
}

@Test func invalidCapabilityPayloadReturnsFailureWithoutCallingProvider() async throws {
    let counter = WireCallCounter()
    let host = try makeHost { request, _ in
        await counter.increment()
        return IntegerResponse(value: request.value + 1)
    }
    let activation = try await host.activate(.handshake(manifest()))
    let request = PluginWireMessage.capabilityRequest(
        sessionID: activation.sessionID,
        callID: UUID(),
        capability: incrementOperation,
        payload: Data("not-json".utf8)
    )

    let response = try #require(try await host.handle(request))
    #expect(response.failure?.code == .invalidPayload)
    #expect(await counter.value == 0)
}

@Test func oversizedProviderResponseBecomesBoundedFailure() async throws {
    let capability = PluginCapability<TextRequest, TextResponse>(
        descriptor: PluginCapabilityDescriptor(
            identifier: largeResponseOperation.identifier,
            contractVersion: largeResponseOperation.contractVersion,
            requirement: .required
        )
    ) { request, _ in
        TextResponse(value: String(repeating: request.value, count: 2_000))
    }
    let binding = try PluginWireCapabilityBinding(operation: largeResponseOperation, capability: capability)
    let handshake = PluginWireMessage.handshake(manifest(capability: largeResponseOperation))
    let sampleRequest = PluginWireMessage.capabilityRequest(
        sessionID: UUID(),
        callID: UUID(),
        capability: largeResponseOperation,
        payload: try JSONEncoder().encode(TextRequest(value: "a"))
    )
    let defaultCodec = PluginWireCodec()
    let frameLimit = max(
        try defaultCodec.encode(handshake).count,
        try defaultCodec.encode(sampleRequest).count
    )
    let host = try PluginWireCapabilityHost(capabilities: [binding], maximumFrameSize: frameLimit)
    let activation = try await host.activate(handshake)
    let request = PluginWireMessage.capabilityRequest(
        sessionID: activation.sessionID,
        callID: UUID(),
        capability: largeResponseOperation,
        payload: try JSONEncoder().encode(TextRequest(value: "a"))
    )

    let response = try #require(try await host.handle(request))

    #expect(response.failure?.code == .invalidPayload)
    #expect(try PluginWireCodec(maximumFrameSize: frameLimit).encode(response).count <= frameLimit)
}

@Test func endedSessionRejectsCallsAndDoesNotReviveLateResults() async throws {
    let gate = WireResultGate()
    let host = try makeHost { request, _ in
        await gate.waitForRelease()
        return IntegerResponse(value: request.value + 1)
    }
    let activation = try await host.activate(.handshake(manifest()))
    let request = PluginWireMessage.capabilityRequest(
        sessionID: activation.sessionID,
        callID: UUID(),
        capability: incrementOperation,
        payload: try JSONEncoder().encode(IntegerRequest(value: 4))
    )
    let responseTask = Task { try await host.handle(request) }
    await gate.waitUntilEntered()

    #expect(await host.endSession(sessionID: activation.sessionID))
    await gate.release()
    let response = try #require(try await responseTask.value)

    #expect(response.failure?.code == .cancelled)
    #expect(response.payload == nil)
    #expect(await host.activeSessionCount == 0)
}

@Test func cancelCallCancelsEveryCapabilityRequestForThatInvocation() async throws {
    let started = WireStartSignal()
    let host = try makeHost { _, _ in
        await started.markStarted()
        try await Task.sleep(for: .seconds(60))
        return IntegerResponse(value: 0)
    }
    let activation = try await host.activate(.handshake(manifest()))
    let callID = UUID()
    let request = PluginWireMessage.capabilityRequest(
        sessionID: activation.sessionID,
        callID: callID,
        capability: incrementOperation,
        payload: try JSONEncoder().encode(IntegerRequest(value: 1))
    )
    let responseTask = Task { try await host.handle(request) }
    await started.waitUntilStarted()

    #expect(await host.cancelCall(sessionID: activation.sessionID, callID: callID))
    let response = try #require(try await responseTask.value)

    #expect(response.failure?.code == .cancelled)
    #expect(response.callID == callID)
}

@Test func capabilityClientPreservesRemoteCancellationAsCancellationError() async throws {
    let sessionID = UUID()
    let capabilityManifest = manifest()
    let channel = PluginWireMessageChannel { request in
        .capabilityResult(
            replyingTo: request,
            capability: incrementOperation,
            failure: PluginWireFailure(code: .cancelled, message: "closed during shutdown")
        )
    } send: { _ in }
    let client = PluginWireCapabilityClient(
        sessionID: sessionID,
        manifest: capabilityManifest,
        channel: channel
    )

    await #expect(throws: CancellationError.self) {
        _ = try await client.invoke(
            incrementOperation,
            payload: try JSONEncoder().encode(IntegerRequest(value: 1)),
            context: PluginCallContext(sessionID: sessionID, callID: UUID())
        )
    }
}

private func manifest(
    requirement: PluginWireCapabilityRequirement = .required,
    capability: PluginWireOperationDescriptor = incrementOperation
) -> PluginWireManifest {
    PluginWireManifest(
        pluginIdentifier: "cc.nightcreek.plugins.test-wire-client",
        pluginVersion: "1.0.0",
        displayName: "Test Wire Client",
        operations: [
            PluginWireOperationDescriptor(
                identifier: "plugin.inspect",
                contractVersion: "1",
                requestFormatIdentifier: "application/vnd.emathica.plugin-request+json",
                responseFormatIdentifier: "application/vnd.emathica.plugin-response+json"
            )
        ],
        capabilityRequirements: [
            PluginWireCapabilityRequirementDescriptor(capability: capability, requirement: requirement)
        ]
    )
}

private func makeHost(
    operation: PluginWireOperationDescriptor = incrementOperation,
    perform: @escaping @Sendable (IntegerRequest, PluginCallContext) async throws -> IntegerResponse
) throws -> PluginWireCapabilityHost {
    let capability = PluginCapability<IntegerRequest, IntegerResponse>(
        descriptor: PluginCapabilityDescriptor(
            identifier: operation.identifier,
            contractVersion: operation.contractVersion,
            requirement: .required
        ),
        operation: perform
    )
    let binding = try PluginWireCapabilityBinding(operation: operation, capability: capability)
    return try PluginWireCapabilityHost(capabilities: [binding])
}

private actor WireCallRecorder {
    private(set) var contexts: [PluginCallContext] = []
    func record(_ context: PluginCallContext) { contexts.append(context) }
}

private actor WireCallCounter {
    private(set) var value = 0
    func increment() { value += 1 }
}

private actor WireResultGate {
    private var entered = false
    private var entryWaiter: CheckedContinuation<Void, Never>?
    private var releaseWaiter: CheckedContinuation<Void, Never>?
    private var released = false

    func waitForRelease() async {
        entered = true
        entryWaiter?.resume()
        entryWaiter = nil
        if released { return }
        await withCheckedContinuation { releaseWaiter = $0 }
    }

    func waitUntilEntered() async {
        if entered { return }
        await withCheckedContinuation { entryWaiter = $0 }
    }

    func release() {
        released = true
        releaseWaiter?.resume()
        releaseWaiter = nil
    }
}

private actor WireStartSignal {
    private var started = false
    private var waiter: CheckedContinuation<Void, Never>?

    func markStarted() {
        started = true
        waiter?.resume()
        waiter = nil
    }

    func waitUntilStarted() async {
        if started { return }
        await withCheckedContinuation { waiter = $0 }
    }
}
