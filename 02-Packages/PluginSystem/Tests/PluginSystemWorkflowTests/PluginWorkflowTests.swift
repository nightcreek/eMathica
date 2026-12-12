import Foundation
import PluginSystem
import PluginSystemTransport
import PluginSystemWire
import PluginSystemWorkflow
import Testing

struct IncrementRequest: Codable, Sendable { let value: Int }
struct IncrementResponse: Codable, Sendable { let value: Int }
struct CombineRequest: Codable, Sendable { let first: Int; let second: Int }
struct CombineResponse: Codable, Sendable { let total: Int }

@Suite("Plugin workflow execution")
struct PluginWorkflowTests {
    private let incrementOperation = PluginWireOperationDescriptor(
        identifier: "example.math.increment",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )
    private let combineOperation = PluginWireOperationDescriptor(
        identifier: "example.math.combine",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )

    @Test func workflowPassesPriorPackageOutputIntoNextCapability() async throws {
        let bindings = try makeBindings()
        let host = try PluginWireCapabilityHost(capabilities: bindings)
        let manifest = makeManifest([incrementOperation, combineOperation])
        let client = try await host.activateWorkflow(manifest)
        let workflow = PluginWorkflowDefinition(steps: [
            PluginWorkflowStep(
                identifier: "increment",
                operation: incrementOperation,
                request: .literal(.object(["value": .number(4)]))
            ),
            PluginWorkflowStep(
                identifier: "combine",
                operation: combineOperation,
                request: .object([
                    "first": .output(.init(stepIdentifier: "increment", jsonPointer: "/value")),
                    "second": .literal(.number(3))
                ])
            )
        ], result: .output(.init(stepIdentifier: "combine", jsonPointer: "/total")))

        let report = await PluginWorkflowExecutor().execute(
            workflow,
            using: client,
            invocationID: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        )

        #expect(report.status == .completed)
        #expect(report.stepReceipts.map(\.status) == [.succeeded, .succeeded])
        #expect(report.stepReceipts.map(\.response) == [
            .object(["value": .number(5)]),
            .object(["total": .number(8)])
        ])
        #expect(report.result == .number(8))
        #expect(report.totalPayloadByteCount > 0)
        #expect(await host.activeSessionCount == 0)
    }

    @Test func validatorRejectsForwardReferencesBeforeCallingAnyCapability() async throws {
        let bindings = try makeBindings()
        let host = try PluginWireCapabilityHost(capabilities: bindings)
        let manifest = makeManifest([incrementOperation, combineOperation])
        let client = try await host.activateWorkflow(manifest)
        let workflow = PluginWorkflowDefinition(steps: [
            PluginWorkflowStep(
                identifier: "first",
                operation: incrementOperation,
                request: .literal(.object(["value": .number(1)]))
            ),
            PluginWorkflowStep(
                identifier: "second",
                operation: combineOperation,
                request: .object([
                    "first": .output(.init(stepIdentifier: "later", jsonPointer: "/value")),
                    "second": .literal(.number(2))
                ])
            )
        ], result: .output(.init(stepIdentifier: "second")))

        let report = await PluginWorkflowExecutor().execute(workflow, using: client)

        #expect(report.status == .failed)
        #expect(report.failure?.code == .invalidWorkflow)
        #expect(report.stepReceipts.isEmpty)
        #expect(await host.activeSessionCount == 0)
    }

    @Test func capabilityFailureReturnsCompletedStepEvidenceAndStopsWorkflow() async throws {
        let calledOperations = WorkflowCallRecorder()
        let incrementBinding = try PluginWireCapabilityBinding(
            operation: incrementOperation,
            capability: PluginCapability<IncrementRequest, IncrementResponse>(
                descriptor: .init(identifier: incrementOperation.identifier, contractVersion: "1", requirement: .required)
            ) { (request: IncrementRequest, _: PluginCallContext) async throws -> IncrementResponse in
                await calledOperations.record(incrementOperation.identifier)
                return IncrementResponse(value: request.value + 1)
            }
        )
        let failingBinding = try PluginWireCapabilityBinding(
            operation: combineOperation,
            capability: PluginCapability<CombineRequest, CombineResponse>(
                descriptor: .init(identifier: combineOperation.identifier, contractVersion: "1", requirement: .required)
            ) { (_: CombineRequest, _: PluginCallContext) async throws -> CombineResponse in
                await calledOperations.record(combineOperation.identifier)
                throw TestCapabilityFailure.expected
            }
        )
        let host = try PluginWireCapabilityHost(capabilities: [incrementBinding, failingBinding])
        let client = try await host.activateWorkflow(makeManifest([incrementOperation, combineOperation]))
        let workflow = PluginWorkflowDefinition(steps: [
            PluginWorkflowStep(
                identifier: "first",
                operation: incrementOperation,
                request: .literal(.object(["value": .number(1)]))
            ),
            PluginWorkflowStep(
                identifier: "fails",
                operation: combineOperation,
                request: .object([
                    "first": .output(.init(stepIdentifier: "first", jsonPointer: "/value")),
                    "second": .literal(.number(2))
                ])
            ),
            PluginWorkflowStep(
                identifier: "never-runs",
                operation: incrementOperation,
                request: .literal(.object(["value": .number(99)]))
            )
        ], result: .output(.init(stepIdentifier: "first")))

        let report = await PluginWorkflowExecutor().execute(workflow, using: client)

        #expect(report.status == .failed)
        #expect(report.stepReceipts.map(\.status) == [.succeeded, .failed])
        #expect(report.stepReceipts[0].response == .object(["value": .number(2)]))
        #expect(report.stepReceipts[1].response == nil)
        #expect(report.result == nil)
        #expect(await calledOperations.values == [incrementOperation.identifier, combineOperation.identifier])
        #expect(await host.activeSessionCount == 0)
    }

    @Test func workflowJSONRoundTripsTaggedReferencesAndLiteralObjects() throws {
        let workflow = PluginWorkflowDefinition(steps: [
            PluginWorkflowStep(
                identifier: "literal",
                operation: incrementOperation,
                request: .literal(.object(["kind": .string("output"), "nested": .boolean(true)]))
            )
        ], result: .output(.init(stepIdentifier: "literal", jsonPointer: "/value")))
        let data = try JSONEncoder().encode(workflow)
        let decoded = try JSONDecoder().decode(PluginWorkflowDefinition.self, from: data)

        #expect(decoded == workflow)
    }

    @Test func validatorRejectsOverlyDeepLiteralJSONBeforeInvokingCapabilities() throws {
        var nested: PluginJSONValue = .null
        for _ in 0..<65 {
            nested = .array([nested])
        }
        let workflow = PluginWorkflowDefinition(steps: [
            PluginWorkflowStep(
                identifier: "deep-input",
                operation: incrementOperation,
                request: .literal(nested)
            )
        ], result: .output(.init(stepIdentifier: "deep-input")))

        #expect(throws: PluginWorkflowValidationError.self) {
            try workflow.validate(capabilityRequirements: [
                PluginWireCapabilityRequirementDescriptor(capability: incrementOperation, requirement: .required)
            ])
        }
    }

    @Test func executorRejectsOverlyDeepCapabilityResponse() async throws {
        var nested: PluginJSONValue = .null
        for _ in 0..<65 {
            nested = .array([nested])
        }
        let nestedResponse = nested
        let binding = try PluginWireCapabilityBinding(
            operation: incrementOperation,
            capability: PluginCapability<PluginJSONValue, PluginJSONValue>(
                descriptor: .init(identifier: incrementOperation.identifier, contractVersion: "1", requirement: .required)
            ) { (_: PluginJSONValue, _: PluginCallContext) async throws -> PluginJSONValue in
                nestedResponse
            }
        )
        let host = try PluginWireCapabilityHost(capabilities: [binding])
        let client = try await host.activateWorkflow(makeManifest([incrementOperation]))
        let workflow = PluginWorkflowDefinition(steps: [
            PluginWorkflowStep(
                identifier: "deep-response",
                operation: incrementOperation,
                request: .literal(.boolean(true))
            )
        ], result: .output(.init(stepIdentifier: "deep-response")))

        let report = await PluginWorkflowExecutor().execute(workflow, using: client)

        #expect(report.status == .failed)
        #expect(report.failure?.code == .resourceLimitExceeded)
        #expect(report.stepReceipts.map(\.status) == [.failed])
        #expect(await host.activeSessionCount == 0)
    }

    @Test func executorRejectsDepthAddedWhenCombiningPriorOutput() async throws {
        var nestedResponse: PluginJSONValue = .null
        for _ in 0..<40 {
            nestedResponse = .array([nestedResponse])
        }
        let responseValue = nestedResponse
        let calls = WorkflowCallRecorder()
        let firstBinding = try PluginWireCapabilityBinding(
            operation: incrementOperation,
            capability: PluginCapability<PluginJSONValue, PluginJSONValue>(
                descriptor: .init(identifier: incrementOperation.identifier, contractVersion: "1", requirement: .required)
            ) { (_: PluginJSONValue, _: PluginCallContext) async throws -> PluginJSONValue in
                await calls.record(incrementOperation.identifier)
                return responseValue
            }
        )
        let secondBinding = try PluginWireCapabilityBinding(
            operation: combineOperation,
            capability: PluginCapability<PluginJSONValue, PluginJSONValue>(
                descriptor: .init(identifier: combineOperation.identifier, contractVersion: "1", requirement: .required)
            ) { (request: PluginJSONValue, _: PluginCallContext) async throws -> PluginJSONValue in
                await calls.record(combineOperation.identifier)
                return request
            }
        )
        let host = try PluginWireCapabilityHost(capabilities: [firstBinding, secondBinding])
        let client = try await host.activateWorkflow(makeManifest([incrementOperation, combineOperation]))

        var wrappedOutput: PluginWorkflowValue = .output(.init(stepIdentifier: "first"))
        for _ in 0..<30 {
            wrappedOutput = .object(["nested": wrappedOutput])
        }
        let workflow = PluginWorkflowDefinition(steps: [
            PluginWorkflowStep(
                identifier: "first",
                operation: incrementOperation,
                request: .literal(.boolean(true))
            ),
            PluginWorkflowStep(
                identifier: "compose",
                operation: combineOperation,
                request: wrappedOutput
            )
        ], result: .output(.init(stepIdentifier: "compose")))

        let report = await PluginWorkflowExecutor().execute(workflow, using: client)

        #expect(report.status == .failed)
        #expect(report.failure?.code == .resourceLimitExceeded)
        #expect(report.failure?.stepIdentifier == "compose")
        #expect(report.stepReceipts.map(\.status) == [.succeeded])
        #expect(await calls.values == [incrementOperation.identifier])
        #expect(await host.activeSessionCount == 0)
    }

    private func makeBindings() throws -> [PluginWireCapabilityBinding] {
        [
            try PluginWireCapabilityBinding(
                operation: incrementOperation,
                capability: PluginCapability<IncrementRequest, IncrementResponse>(
                    descriptor: .init(identifier: incrementOperation.identifier, contractVersion: "1", requirement: .required)
                ) { (request: IncrementRequest, _: PluginCallContext) async throws -> IncrementResponse in
                    IncrementResponse(value: request.value + 1)
                }
            ),
            try PluginWireCapabilityBinding(
                operation: combineOperation,
                capability: PluginCapability<CombineRequest, CombineResponse>(
                    descriptor: .init(identifier: combineOperation.identifier, contractVersion: "1", requirement: .required)
                ) { (request: CombineRequest, _: PluginCallContext) async throws -> CombineResponse in
                    CombineResponse(total: request.first + request.second)
                }
            )
        ]
    }

    private func makeManifest(_ operations: [PluginWireOperationDescriptor]) -> PluginWireManifest {
        PluginWireManifest(
            pluginIdentifier: "example.workflow.test",
            pluginVersion: "1.0.0",
            displayName: "Workflow Test",
            operations: [PluginWorkflowProtocol.executeOperation],
            capabilityRequirements: operations.map {
                PluginWireCapabilityRequirementDescriptor(capability: $0, requirement: .required)
            }
        )
    }
}

private enum TestCapabilityFailure: Error { case expected }

private actor WorkflowCallRecorder {
    private(set) var values: [String] = []
    func record(_ value: String) { values.append(value) }
}
