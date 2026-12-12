import Foundation
import PluginSystem
import PluginSystemTransport
import PluginSystemWire

/// The single entry point represented by a local workflow plugin in the wire manifest.
public enum PluginWorkflowProtocol {
    public static let executeOperation = PluginWireOperationDescriptor(
        identifier: "org.emathica.plugin.workflow.execute",
        contractVersion: "1",
        requestFormatIdentifier: "application/vnd.emathica.plugin-workflow.request.v1+json",
        responseFormatIdentifier: "application/vnd.emathica.plugin-workflow.response.v1+json"
    )
}

/// A JSON value used by the workflow format without untyped `Any` payloads.
public indirect enum PluginJSONValue: Codable, Hashable, Sendable {
    case null
    case boolean(Bool)
    case number(Double)
    case string(String)
    case array([PluginJSONValue])
    case object([String: PluginJSONValue])

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let boolean = try? value.decode(Bool.self) {
            self = .boolean(boolean)
        } else if let number = try? value.decode(Double.self) {
            guard number.isFinite else {
                throw DecodingError.dataCorruptedError(in: value, debugDescription: "Workflow JSON numbers must be finite.")
            }
            self = .number(number)
        } else if let string = try? value.decode(String.self) {
            self = .string(string)
        } else if let array = try? value.decode([PluginJSONValue].self) {
            self = .array(array)
        } else if let object = try? value.decode([String: PluginJSONValue].self) {
            self = .object(object)
        } else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Unsupported workflow JSON value.")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null:
            try value.encodeNil()
        case let .boolean(boolean):
            try value.encode(boolean)
        case let .number(number):
            guard number.isFinite else {
                throw EncodingError.invalidValue(number, .init(codingPath: encoder.codingPath, debugDescription: "Workflow JSON numbers must be finite."))
            }
            try value.encode(number)
        case let .string(string):
            try value.encode(string)
        case let .array(array):
            try value.encode(array)
        case let .object(object):
            try value.encode(object)
        }
    }
}

/// Identifies a prior workflow step output and a JSON Pointer within that output.
public struct PluginWorkflowOutputReference: Codable, Hashable, Sendable {
    public let stepIdentifier: String
    /// The empty string selects the complete output; otherwise this must be a JSON Pointer.
    public let jsonPointer: String

    public init(stepIdentifier: String, jsonPointer: String = "") {
        self.stepIdentifier = stepIdentifier
        self.jsonPointer = jsonPointer
    }
}

/// A literal JSON value or a reference to an earlier step result.
public indirect enum PluginWorkflowValue: Codable, Hashable, Sendable {
    case literal(PluginJSONValue)
    case array([PluginWorkflowValue])
    case object([String: PluginWorkflowValue])
    case output(PluginWorkflowOutputReference)

    private enum CodingKeys: String, CodingKey {
        case kind
        case value
        case values
        case fields
        case stepIdentifier
        case jsonPointer
    }

    private enum Kind: String, Codable {
        case literal
        case array
        case object
        case output
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .literal:
            self = .literal(try container.decode(PluginJSONValue.self, forKey: .value))
        case .array:
            self = .array(try container.decode([PluginWorkflowValue].self, forKey: .values))
        case .object:
            self = .object(try container.decode([String: PluginWorkflowValue].self, forKey: .fields))
        case .output:
            self = .output(PluginWorkflowOutputReference(
                stepIdentifier: try container.decode(String.self, forKey: .stepIdentifier),
                jsonPointer: try container.decode(String.self, forKey: .jsonPointer)
            ))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .literal(value):
            try container.encode(Kind.literal, forKey: .kind)
            try container.encode(value, forKey: .value)
        case let .array(values):
            try container.encode(Kind.array, forKey: .kind)
            try container.encode(values, forKey: .values)
        case let .object(fields):
            try container.encode(Kind.object, forKey: .kind)
            try container.encode(fields, forKey: .fields)
        case let .output(reference):
            try container.encode(Kind.output, forKey: .kind)
            try container.encode(reference.stepIdentifier, forKey: .stepIdentifier)
            try container.encode(reference.jsonPointer, forKey: .jsonPointer)
        }
    }
}

/// One fixed capability invocation in a workflow.
public struct PluginWorkflowStep: Codable, Hashable, Sendable {
    public let identifier: String
    public let operation: PluginWireOperationDescriptor
    public let request: PluginWorkflowValue

    public init(
        identifier: String,
        operation: PluginWireOperationDescriptor,
        request: PluginWorkflowValue
    ) {
        self.identifier = identifier
        self.operation = operation
        self.request = request
    }
}

/// A versioned, finite workflow whose steps call only manifest-declared capabilities.
public struct PluginWorkflowDefinition: Codable, Hashable, Sendable {
    public static let currentFormatVersion = 1

    public let formatVersion: Int
    public let steps: [PluginWorkflowStep]
    public let result: PluginWorkflowValue

    public init(
        formatVersion: Int = currentFormatVersion,
        steps: [PluginWorkflowStep],
        result: PluginWorkflowValue
    ) {
        self.formatVersion = formatVersion
        self.steps = steps
        self.result = result
    }

    /// Validates the workflow before any host capability is invoked.
    public func validate(
        capabilityRequirements: [PluginWireCapabilityRequirementDescriptor],
        maximumStepCount: Int = 64
    ) throws {
        guard formatVersion == Self.currentFormatVersion else {
            throw PluginWorkflowValidationError.unsupportedFormatVersion(formatVersion)
        }
        guard !steps.isEmpty else { throw PluginWorkflowValidationError.emptyWorkflow }
        guard maximumStepCount > 0, steps.count <= maximumStepCount else {
            throw PluginWorkflowValidationError.stepLimitExceeded(limit: maximumStepCount, actual: steps.count)
        }

        var priorStepIdentifiers = Set<String>()
        let requirementsByIdentifier = Dictionary(
            capabilityRequirements.map { ($0.capability.identifier, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        for step in steps {
            guard Self.isValidIdentifier(step.identifier) else {
                throw PluginWorkflowValidationError.invalidStepIdentifier(step.identifier)
            }
            guard priorStepIdentifiers.insert(step.identifier).inserted else {
                throw PluginWorkflowValidationError.duplicateStepIdentifier(step.identifier)
            }
            guard let requirement = requirementsByIdentifier[step.operation.identifier],
                  requirement.capability == step.operation else {
                throw PluginWorkflowValidationError.operationNotDeclared(step.operation.identifier)
            }
            guard requirement.requirement == .required else {
                throw PluginWorkflowValidationError.optionalCapabilityUsedUnconditionally(step.operation.identifier)
            }
            guard PluginWirePayloadFormat.isJSON(step.operation.requestFormatIdentifier),
                  PluginWirePayloadFormat.isJSON(step.operation.responseFormatIdentifier) else {
                throw PluginWorkflowValidationError.unsupportedPayloadFormat(step.operation.identifier)
            }
            try Self.validateReferences(
                in: step.request,
                priorStepIdentifiers: priorStepIdentifiers.subtracting([step.identifier]),
                nestingDepth: 0
            )
        }
        try Self.validateReferences(in: result, priorStepIdentifiers: priorStepIdentifiers, nestingDepth: 0)
    }

    private static func validateReferences(
        in value: PluginWorkflowValue,
        priorStepIdentifiers: Set<String>,
        nestingDepth: Int
    ) throws {
        guard nestingDepth <= PluginWorkflowJSONValidator.maximumPayloadNestingDepth else {
            throw PluginWorkflowValidationError.valueNestingDepthExceeded(
                limit: PluginWorkflowJSONValidator.maximumPayloadNestingDepth
            )
        }
        switch value {
        case let .literal(jsonValue):
            do {
                try PluginWorkflowJSONValidator.validatePayloadNesting(in: jsonValue)
            } catch {
                throw PluginWorkflowValidationError.valueNestingDepthExceeded(
                    limit: PluginWorkflowJSONValidator.maximumPayloadNestingDepth
                )
            }
        case let .array(values):
            for value in values {
                try validateReferences(
                    in: value,
                    priorStepIdentifiers: priorStepIdentifiers,
                    nestingDepth: nestingDepth + 1
                )
            }
        case let .object(fields):
            for value in fields.values {
                try validateReferences(
                    in: value,
                    priorStepIdentifiers: priorStepIdentifiers,
                    nestingDepth: nestingDepth + 1
                )
            }
        case let .output(reference):
            guard priorStepIdentifiers.contains(reference.stepIdentifier) else {
                throw PluginWorkflowValidationError.outputReferenceMustTargetEarlierStep(reference.stepIdentifier)
            }
            guard isValidJSONPointer(reference.jsonPointer) else {
                throw PluginWorkflowValidationError.invalidJSONPointer(reference.jsonPointer)
            }
        }
    }

    private static func isValidJSONPointer(_ pointer: String) -> Bool {
        guard pointer.isEmpty || pointer.hasPrefix("/") else { return false }
        var isEscaped = false
        for character in pointer {
            if isEscaped {
                guard character == "0" || character == "1" else { return false }
                isEscaped = false
            } else if character == "~" {
                isEscaped = true
            }
        }
        return !isEscaped
    }

    private static func isValidIdentifier(_ identifier: String) -> Bool {
        !identifier.isEmpty && identifier.utf8.count <= 128 &&
            identifier.utf8.allSatisfy { byte in
                (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) ||
                    (byte >= 97 && byte <= 122) || byte == 45 || byte == 46 || byte == 95
            }
    }
}

public enum PluginWorkflowValidationError: Error, Equatable, Sendable {
    case unsupportedFormatVersion(Int)
    case emptyWorkflow
    case stepLimitExceeded(limit: Int, actual: Int)
    case invalidStepIdentifier(String)
    case duplicateStepIdentifier(String)
    case operationNotDeclared(String)
    case optionalCapabilityUsedUnconditionally(String)
    case unsupportedPayloadFormat(String)
    case valueNestingDepthExceeded(limit: Int)
    case outputReferenceMustTargetEarlierStep(String)
    case invalidJSONPointer(String)
}

public enum PluginWorkflowExecutionStatus: String, Codable, Hashable, Sendable {
    case completed
    case failed
    case cancelled
}

public enum PluginWorkflowStepStatus: String, Codable, Hashable, Sendable {
    case succeeded
    case failed
}

public struct PluginWorkflowStepReceipt: Codable, Hashable, Sendable {
    public let stepIdentifier: String
    public let operationIdentifier: String
    public let status: PluginWorkflowStepStatus
    public let requestByteCount: Int
    public let responseByteCount: Int
    /// The decoded response from a successful step. Keeping it on the receipt preserves
    /// source-attributed partial results when a later step fails.
    public let response: PluginJSONValue?
    public let failure: String?
}

public enum PluginWorkflowFailureCode: String, Codable, Hashable, Sendable {
    case invalidWorkflow
    case invalidReference
    case invalidPayload
    case resourceLimitExceeded
    case capabilityRejected
    case executionFailed
    case cancelled
}

public struct PluginWorkflowExecutionFailure: Codable, Hashable, Sendable {
    public let code: PluginWorkflowFailureCode
    public let stepIdentifier: String?
    public let message: String
}

public struct PluginWorkflowExecutionReport: Codable, Hashable, Sendable {
    public let sessionID: UUID
    public let invocationID: UUID
    public let status: PluginWorkflowExecutionStatus
    public let stepReceipts: [PluginWorkflowStepReceipt]
    public let result: PluginJSONValue?
    public let failure: PluginWorkflowExecutionFailure?
    public let totalPayloadByteCount: Int
}

/// Runs a restricted workflow through one already-authorized capability session.
public struct PluginWorkflowExecutor: Sendable {
    public static let defaultMaximumStepCount = 64
    public static let defaultMaximumMessageBytes = PluginWireCodec.defaultMaximumFrameSize
    public static let defaultMaximumTotalPayloadBytes = 4 * PluginWireCodec.defaultMaximumFrameSize

    public let maximumStepCount: Int
    public let maximumMessageBytes: Int
    public let maximumTotalPayloadBytes: Int

    public init(
        maximumStepCount: Int = defaultMaximumStepCount,
        maximumMessageBytes: Int = defaultMaximumMessageBytes,
        maximumTotalPayloadBytes: Int = defaultMaximumTotalPayloadBytes
    ) {
        self.maximumStepCount = max(1, maximumStepCount)
        self.maximumMessageBytes = max(1, maximumMessageBytes)
        self.maximumTotalPayloadBytes = max(1, maximumTotalPayloadBytes)
    }

    public func execute(
        _ workflow: PluginWorkflowDefinition,
        using session: PluginWireCapabilityClient,
        invocationID: UUID = UUID()
    ) async -> PluginWorkflowExecutionReport {
        let context = PluginCallContext(sessionID: session.sessionID, callID: invocationID)
        var receipts: [PluginWorkflowStepReceipt] = []
        var stepOutputs: [String: PluginJSONValue] = [:]
        var totalPayloadByteCount = 0
        var activeStepIdentifier: String?
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoder = JSONDecoder()

        do {
            try workflow.validate(
                capabilityRequirements: session.manifest.capabilityRequirements,
                maximumStepCount: maximumStepCount
            )

            for step in workflow.steps {
                try Task.checkCancellation()
                activeStepIdentifier = step.identifier
                let requestValue = try Self.resolve(step.request, outputs: stepOutputs)
                do {
                    try PluginWorkflowJSONValidator.validatePayloadNesting(in: requestValue)
                } catch {
                    throw PluginWorkflowRunError.resourceLimitExceeded(
                        "The request for step \(step.identifier) exceeds the JSON nesting limit."
                    )
                }
                let requestData = try encoder.encode(requestValue)
                try addPayloadBytes(requestData.count, to: &totalPayloadByteCount)
                guard requestData.count <= maximumMessageBytes else {
                    throw PluginWorkflowRunError.resourceLimitExceeded("The request for step \(step.identifier) exceeds the message limit.")
                }

                var receivedResponseByteCount = 0
                do {
                    let responseData = try await session.invoke(step.operation, payload: requestData, context: context)
                    receivedResponseByteCount = responseData.count
                    try Task.checkCancellation()
                    try addPayloadBytes(receivedResponseByteCount, to: &totalPayloadByteCount)
                    guard receivedResponseByteCount <= maximumMessageBytes else {
                        throw PluginWorkflowRunError.resourceLimitExceeded("The response for step \(step.identifier) exceeds the message limit.")
                    }
                    try PluginWorkflowJSONValidator.validatePayloadNesting(in: responseData)
                    let output = try decoder.decode(PluginJSONValue.self, from: responseData)
                    try PluginWorkflowJSONValidator.validatePayloadNesting(in: output)
                    stepOutputs[step.identifier] = output
                    receipts.append(PluginWorkflowStepReceipt(
                        stepIdentifier: step.identifier,
                        operationIdentifier: step.operation.identifier,
                        status: .succeeded,
                        requestByteCount: requestData.count,
                        responseByteCount: receivedResponseByteCount,
                        response: output,
                        failure: nil
                    ))
                } catch {
                    receipts.append(PluginWorkflowStepReceipt(
                        stepIdentifier: step.identifier,
                        operationIdentifier: step.operation.identifier,
                        status: .failed,
                        requestByteCount: requestData.count,
                        responseByteCount: receivedResponseByteCount,
                        response: nil,
                        failure: Self.boundedMessage(String(describing: error))
                    ))
                    throw error
                }
            }

            let result = try Self.resolve(workflow.result, outputs: stepOutputs)
            do {
                try PluginWorkflowJSONValidator.validatePayloadNesting(in: result)
            } catch {
                throw PluginWorkflowRunError.resourceLimitExceeded(
                    "The workflow result exceeds the JSON nesting limit."
                )
            }
            await session.close()
            return PluginWorkflowExecutionReport(
                sessionID: session.sessionID,
                invocationID: invocationID,
                status: .completed,
                stepReceipts: receipts,
                result: result,
                failure: nil,
                totalPayloadByteCount: totalPayloadByteCount
            )
        } catch {
            let cancelled = Task.isCancelled || error is CancellationError
            if cancelled { await session.cancel(callID: invocationID) }
            await session.close()
            return PluginWorkflowExecutionReport(
                sessionID: session.sessionID,
                invocationID: invocationID,
                status: cancelled ? .cancelled : .failed,
                stepReceipts: receipts,
                result: nil,
                failure: PluginWorkflowExecutionFailure(
                    code: Self.failureCode(for: error, cancelled: cancelled),
                    stepIdentifier: activeStepIdentifier,
                    message: Self.boundedMessage(String(describing: error))
                ),
                totalPayloadByteCount: totalPayloadByteCount
            )
        }
    }

    private func addPayloadBytes(_ count: Int, to total: inout Int) throws {
        let (next, overflow) = total.addingReportingOverflow(count)
        guard !overflow, next <= maximumTotalPayloadBytes else {
            throw PluginWorkflowRunError.resourceLimitExceeded("The workflow exceeded its total payload limit.")
        }
        total = next
    }

    private static func resolve(
        _ value: PluginWorkflowValue,
        outputs: [String: PluginJSONValue]
    ) throws -> PluginJSONValue {
        switch value {
        case let .literal(value):
            return value
        case let .array(values):
            return .array(try values.map { try resolve($0, outputs: outputs) })
        case let .object(fields):
            return .object(try fields.mapValues { try resolve($0, outputs: outputs) })
        case let .output(reference):
            guard let output = outputs[reference.stepIdentifier] else {
                throw PluginWorkflowRunError.invalidReference("Step output \(reference.stepIdentifier) is unavailable.")
            }
            return try resolveJSONPointer(reference.jsonPointer, in: output)
        }
    }

    private static func resolveJSONPointer(_ pointer: String, in root: PluginJSONValue) throws -> PluginJSONValue {
        guard !pointer.isEmpty else { return root }
        guard pointer.hasPrefix("/") else {
            throw PluginWorkflowRunError.invalidReference("The JSON Pointer is malformed.")
        }
        var current = root
        for rawToken in pointer.dropFirst().split(separator: "/", omittingEmptySubsequences: false) {
            let token = try unescapeJSONPointerToken(String(rawToken))
            switch current {
            case let .object(object):
                guard let next = object[token] else {
                    throw PluginWorkflowRunError.invalidReference("The JSON Pointer does not exist in the referenced output.")
                }
                current = next
            case let .array(array):
                guard let index = Int(token), String(index) == token, array.indices.contains(index) else {
                    throw PluginWorkflowRunError.invalidReference("The JSON Pointer array index is invalid.")
                }
                current = array[index]
            default:
                throw PluginWorkflowRunError.invalidReference("The JSON Pointer traverses a scalar JSON value.")
            }
        }
        return current
    }

    private static func unescapeJSONPointerToken(_ token: String) throws -> String {
        var result = ""
        var iterator = token.makeIterator()
        while let character = iterator.next() {
            guard character == "~" else {
                result.append(character)
                continue
            }
            guard let escape = iterator.next() else {
                throw PluginWorkflowRunError.invalidReference("The JSON Pointer contains an incomplete escape.")
            }
            switch escape {
            case "0": result.append("~")
            case "1": result.append("/")
            default: throw PluginWorkflowRunError.invalidReference("The JSON Pointer contains an invalid escape.")
            }
        }
        return result
    }

    private static func failureCode(for error: Error, cancelled: Bool) -> PluginWorkflowFailureCode {
        if cancelled { return .cancelled }
        if error is PluginWorkflowValidationError { return .invalidWorkflow }
        if case PluginWorkflowRunError.invalidReference = error { return .invalidReference }
        if case PluginWorkflowRunError.resourceLimitExceeded = error { return .resourceLimitExceeded }
        if error is PluginWorkflowJSONValidationError { return .resourceLimitExceeded }
        if case PluginWireCapabilityClientError.remoteFailure = error { return .capabilityRejected }
        if error is DecodingError || error is EncodingError { return .invalidPayload }
        return .executionFailed
    }

    private static func boundedMessage(_ message: String) -> String {
        let result = String(message.prefix(2_000))
        return result.isEmpty ? "The workflow failed." : result
    }
}

private enum PluginWorkflowRunError: Error, CustomStringConvertible {
    case invalidReference(String)
    case resourceLimitExceeded(String)

    var description: String {
        switch self {
        case let .invalidReference(message), let .resourceLimitExceeded(message): message
        }
    }
}
