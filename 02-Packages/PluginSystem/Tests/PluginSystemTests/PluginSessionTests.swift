import Foundation
import Testing
@testable import PluginSystem

private struct EchoPlugin: PluginEndpoint {
    let descriptor = PluginDescriptor(identifier: "test.echo", version: "1", displayName: "Echo")
    func handle(_ request: Int, context: PluginCallContext) async throws -> Int { request }
}

private struct BlockingPlugin: PluginEndpoint {
    let descriptor = PluginDescriptor(identifier: "test.blocking", version: "1", displayName: "Blocking")
    let gate: InvocationGate

    func handle(_ request: Int, context: PluginCallContext) async throws -> Int {
        await gate.enterAndWait()
        return request
    }
}

private struct CancellablePlugin: PluginEndpoint {
    let descriptor = PluginDescriptor(identifier: "test.cancellable", version: "1", displayName: "Cancellable")
    let signal: InvocationStartSignal

    func handle(_ request: Int, context: PluginCallContext) async throws -> Int {
        await signal.markStarted()
        try await Task.sleep(for: .seconds(60))
        return request
    }
}

private struct CapabilityPlugin: PluginEndpoint {
    let descriptor: PluginDescriptor
    let add: PluginCapability<Int, Int>

    func handle(_ request: Int, context: PluginCallContext) async throws -> Int {
        try await add.call(request, context: context)
    }
}

@Test func endedSessionRejectsNewPluginCalls() async {
    let authority = PluginSessionAuthority()
    let session = PluginSession(endpoint: EchoPlugin(), authority: authority)
    await session.end()

    let receipt = await session.invoke(42)

    #expect(receipt.sessionID == authority.sessionID)
    if case .rejected(.ended) = receipt.outcome {} else { Issue.record("Expected ended-session rejection") }
}

@Test func lateEndpointResultIsRejectedAfterSessionEnds() async {
    let gate = InvocationGate()
    let authority = PluginSessionAuthority()
    let session = PluginSession(endpoint: BlockingPlugin(gate: gate), authority: authority)

    let invocation = Task { await session.invoke(42) }
    await gate.waitForEntry()
    await session.end()
    await gate.release()
    let receipt = await invocation.value

    if case .rejected(.ended) = receipt.outcome {} else { Issue.record("Expected late result rejection") }
}

@Test(.timeLimit(.minutes(1)))
func cancellingTheCallerCancelsItsInFlightEndpointTask() async {
    let signal = InvocationStartSignal()
    let authority = PluginSessionAuthority()
    let session = PluginSession(endpoint: CancellablePlugin(signal: signal), authority: authority)
    let invocation = Task { await session.invoke(42) }
    await signal.waitUntilStarted()

    invocation.cancel()
    let receipt = await invocation.value

    if case .cancelled = receipt.outcome {} else {
        Issue.record("Expected caller cancellation to reach the endpoint task")
    }
}

@Test func boundCapabilityRejectsCallsFromAnEndedSession() async {
    let authority = PluginSessionAuthority()
    let raw = PluginCapability<Int, Int>(
        descriptor: .init(identifier: "test.value", contractVersion: "1", requirement: .required)
    ) { value, _ in value }
    let bound = await authority.bind(raw)
    let context = PluginCallContext(sessionID: authority.sessionID)
    await authority.end()

    await #expect(throws: PluginCapabilityError.sessionEnded) {
        _ = try await bound.call(42, context: context)
    }
}

@Test func hostActivatesInvokesAndDeactivatesTypedPluginSession() async throws {
    let host = PluginHost()
    let pluginDescriptor = PluginDescriptor(identifier: "test.add", version: "1", displayName: "Add")
    let capabilityDescriptor = PluginCapabilityDescriptor(
        identifier: "math.increment", contractVersion: "1", requirement: .required
    )

    let activation = try await host.activate(
        descriptor: pluginDescriptor,
        requiredCapabilities: [capabilityDescriptor],
        availableCapabilities: [capabilityDescriptor]
    ) { authority in
        let increment = PluginCapability<Int, Int>(descriptor: capabilityDescriptor) { value, _ in value + 1 }
        return CapabilityPlugin(descriptor: pluginDescriptor, add: await authority.bind(increment))
    }

    let firstReceipt = await activation.invoke(41)
    if case .completed(let value) = firstReceipt.outcome {
        #expect(value == 42)
    } else {
        Issue.record("Expected a completed plugin call")
    }
    #expect(await host.activePlugins == [pluginDescriptor])
    #expect(await host.deactivate(sessionID: activation.sessionID))
    #expect(await host.activePlugins.isEmpty)

    let lateReceipt = await activation.invoke(41)
    if case .rejected(.ended) = lateReceipt.outcome {} else {
        Issue.record("Expected an ended-session rejection")
    }
}

private actor InvocationGate {
    private var entered = false
    private var entryContinuation: CheckedContinuation<Void, Never>?
    private var releaseContinuation: CheckedContinuation<Void, Never>?

    func enterAndWait() async {
        entered = true
        entryContinuation?.resume()
        entryContinuation = nil
        await withCheckedContinuation { continuation in
            releaseContinuation = continuation
        }
    }

    func waitForEntry() async {
        guard !entered else { return }
        await withCheckedContinuation { continuation in
            entryContinuation = continuation
        }
    }

    func release() {
        releaseContinuation?.resume()
        releaseContinuation = nil
    }
}

private actor InvocationStartSignal {
    private var hasStarted = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func markStarted() {
        hasStarted = true
        let currentWaiters = waiters
        waiters.removeAll()
        currentWaiters.forEach { $0.resume() }
    }

    func waitUntilStarted() async {
        guard !hasStarted else { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }
}
