import Foundation
import Testing
@testable import PluginSystem

private struct FirstRequest: Sendable { let value: Int }
private struct FirstResponse: Sendable { let value: Int }
private struct SecondRequest: Sendable { let value: Int }
private struct SecondResponse: Sendable { let value: Int }
private struct CombinedResponse: Sendable { let value: Int }
private enum PartialOutcome: Equatable, Sendable {
    case completed(Int)
    case partial(value: Int, failedCapability: String)
}

private enum FixtureError: Error, Equatable {
    case secondCapabilityUnavailable
}

private struct CompositionPlugin: PluginEndpoint {
    let descriptor = PluginDescriptor(identifier: "test.composition", version: "1", displayName: "Composition")
    let first: PluginCapability<FirstRequest, FirstResponse>
    let second: PluginCapability<SecondRequest, SecondResponse>

    func handle(_ request: Int, context: PluginCallContext) async throws -> CombinedResponse {
        let firstResponse = try await first.call(FirstRequest(value: request), context: context)
        let secondResponse = try await second.call(SecondRequest(value: firstResponse.value), context: context)
        return CombinedResponse(value: secondResponse.value)
    }
}

private struct PartialCompositionPlugin: PluginEndpoint {
    let descriptor = PluginDescriptor(identifier: "test.partial", version: "1", displayName: "Partial")
    let first: PluginCapability<FirstRequest, FirstResponse>
    let second: PluginCapability<SecondRequest, SecondResponse>

    func handle(_ request: Int, context: PluginCallContext) async throws -> PartialOutcome {
        let firstResponse = try await first.call(FirstRequest(value: request), context: context)
        do {
            let secondResponse = try await second.call(
                SecondRequest(value: firstResponse.value), context: context
            )
            return .completed(secondResponse.value)
        } catch {
            return .partial(value: firstResponse.value, failedCapability: second.descriptor.identifier)
        }
    }
}

@Test func pluginComposesTypedCapabilitiesAndSharesInvocationContext() async throws {
    let sessionID = UUID()
    let context = PluginCallContext(sessionID: sessionID)
    let contexts = ContextRecorder()
    let first = PluginCapability<FirstRequest, FirstResponse>(
        descriptor: .init(identifier: "math.double", contractVersion: "1", requirement: .required)
    ) { request, context in
        await contexts.record(context)
        return FirstResponse(value: request.value * 2)
    }
    let second = PluginCapability<SecondRequest, SecondResponse>(
        descriptor: .init(identifier: "math.increment", contractVersion: "1", requirement: .required)
    ) { request, context in
        await contexts.record(context)
        return SecondResponse(value: request.value + 1)
    }
    let plugin = CompositionPlugin(first: first, second: second)

    let result = try await plugin.handle(20, context: context)

    #expect(result.value == 41)
    let calls = await contexts.calls
    #expect(calls.count == 2)
    #expect(calls[0].sessionID == calls[1].sessionID)
    #expect(calls[0].callID == calls[1].callID)
    #expect(sessionID == calls[0].sessionID)
}

@Test func secondCapabilityFailurePropagatesAfterFirstCapabilityCompletes() async throws {
    let firstCallCount = CallCounter()
    let first = PluginCapability<FirstRequest, FirstResponse>(
        descriptor: .init(identifier: "math.double", contractVersion: "1", requirement: .required)
    ) { request, _ in
        await firstCallCount.increment()
        return FirstResponse(value: request.value * 2)
    }
    let second = PluginCapability<SecondRequest, SecondResponse>(
        descriptor: .init(identifier: "math.unavailable", contractVersion: "2", requirement: .required)
    ) { _, _ in
        throw FixtureError.secondCapabilityUnavailable
    }
    let plugin = CompositionPlugin(first: first, second: second)

    await #expect(throws: FixtureError.secondCapabilityUnavailable) {
        _ = try await plugin.handle(20, context: PluginCallContext(sessionID: UUID()))
    }
    #expect(await firstCallCount.value == 1)
}

@Test func pluginCanReturnSourceBearingPartialResultWhenLaterCapabilityFails() async throws {
    let first = PluginCapability<FirstRequest, FirstResponse>(
        descriptor: .init(identifier: "math.double", contractVersion: "1", requirement: .required)
    ) { request, _ in FirstResponse(value: request.value * 2) }
    let second = PluginCapability<SecondRequest, SecondResponse>(
        descriptor: .init(identifier: "math.unavailable", contractVersion: "2", requirement: .required)
    ) { _, _ in throw FixtureError.secondCapabilityUnavailable }
    let plugin = PartialCompositionPlugin(first: first, second: second)

    let result = try await plugin.handle(20, context: PluginCallContext(sessionID: UUID()))

    #expect(result == .partial(value: 40, failedCapability: "math.unavailable"))
}

@Test func capabilityBindingReportsMissingOptionalAndBlocksMissingRequiredOrVersionMismatch() {
    let required = PluginCapabilityDescriptor(identifier: "compute.value", contractVersion: "2", requirement: .required)
    let optional = PluginCapabilityDescriptor(identifier: "export.report", contractVersion: "1", requirement: .optional)
    let matching = PluginCapabilityDescriptor(identifier: "compute.value", contractVersion: "2", requirement: .required)
    let mismatched = PluginCapabilityDescriptor(identifier: "compute.value", contractVersion: "1", requirement: .required)

    let missing = PluginCapabilityBinding.validate(required: [required, optional], available: [matching])
    #expect(missing.canStart)
    #expect(missing.availableIdentifiers == ["compute.value"])
    #expect(missing.issues == [.missingOptional("export.report")])

    let unavailable = PluginCapabilityBinding.validate(required: [required], available: [])
    #expect(!unavailable.canStart)
    #expect(unavailable.issues == [.missingRequired("compute.value")])

    let incompatible = PluginCapabilityBinding.validate(required: [required], available: [mismatched])
    #expect(!incompatible.canStart)
    #expect(incompatible.issues == [.incompatibleVersion(
        identifier: "compute.value", expected: "2", available: "1", required: true
    )])
}

private actor ContextRecorder {
    private(set) var calls: [PluginCallContext] = []
    func record(_ context: PluginCallContext) { calls.append(context) }
}

private actor CallCounter {
    private(set) var value = 0
    func increment() { value += 1 }
}
