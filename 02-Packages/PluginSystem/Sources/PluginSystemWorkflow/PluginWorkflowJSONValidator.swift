import Foundation

/// Applies explicit recursion bounds to JSON documents and workflow payloads.
public enum PluginWorkflowJSONValidator {
    /// Maximum structural depth for package JSON documents, including their package envelope.
    public static let maximumPackageDocumentNestingDepth = 128

    /// Maximum structural depth for a capability request or response JSON value.
    public static let maximumPayloadNestingDepth = 64

    /// Checks package JSON nesting without decoding the document or validating its full syntax.
    public static func validatePackageDocumentNesting(in jsonData: Data) throws {
        try validateNesting(in: jsonData, maximumDepth: maximumPackageDocumentNestingDepth)
    }

    /// Checks capability payload JSON nesting without decoding the payload or validating its full syntax.
    public static func validatePayloadNesting(in jsonData: Data) throws {
        try validateNesting(in: jsonData, maximumDepth: maximumPayloadNestingDepth)
    }

    /// Checks an already-decoded capability payload before it is encoded or returned to a caller.
    public static func validatePayloadNesting(in value: PluginJSONValue) throws {
        try validate(value, nestingDepth: 0)
    }

    private static func validateNesting(in jsonData: Data, maximumDepth: Int) throws {
        var nestingDepth = 0
        var isInsideString = false
        var isEscaped = false

        for byte in jsonData {
            if isInsideString {
                if isEscaped {
                    isEscaped = false
                } else if byte == 0x5C {
                    isEscaped = true
                } else if byte == 0x22 {
                    isInsideString = false
                }
                continue
            }

            switch byte {
            case 0x22:
                isInsideString = true
            case 0x7B, 0x5B:
                nestingDepth += 1
                guard nestingDepth <= maximumDepth else {
                    throw PluginWorkflowJSONValidationError.nestingDepthExceeded(limit: maximumDepth)
                }
            case 0x7D, 0x5D:
                if nestingDepth > 0 {
                    nestingDepth -= 1
                }
            default:
                continue
            }
        }
    }

    private static func validate(_ value: PluginJSONValue, nestingDepth: Int) throws {
        switch value {
        case .null, .boolean, .number, .string:
            return
        case let .array(values):
            guard nestingDepth < maximumPayloadNestingDepth else {
                throw PluginWorkflowJSONValidationError.nestingDepthExceeded(
                    limit: maximumPayloadNestingDepth
                )
            }
            for child in values {
                try validate(child, nestingDepth: nestingDepth + 1)
            }
        case let .object(fields):
            guard nestingDepth < maximumPayloadNestingDepth else {
                throw PluginWorkflowJSONValidationError.nestingDepthExceeded(
                    limit: maximumPayloadNestingDepth
                )
            }
            for child in fields.values {
                try validate(child, nestingDepth: nestingDepth + 1)
            }
        }
    }
}

/// Describes a JSON value that exceeds the fixed recursion bounds of the workflow format.
public enum PluginWorkflowJSONValidationError: Error, Equatable, Sendable, LocalizedError {
    case nestingDepthExceeded(limit: Int)

    public var errorDescription: String? {
        switch self {
        case let .nestingDepthExceeded(limit):
            "JSON 嵌套深度超过插件工作流上限（\(limit) 层）。"
        }
    }
}
