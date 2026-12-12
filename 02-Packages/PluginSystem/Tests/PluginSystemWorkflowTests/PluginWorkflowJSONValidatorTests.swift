import Foundation
import PluginSystemWorkflow
import Testing

@Suite("Plugin workflow JSON bounds")
struct PluginWorkflowJSONValidatorTests {
    @Test func packageDocumentAcceptsItsDepthLimitAndRejectsTheNextLevel() throws {
        let atLimit = nestedArrayJSON(depth: PluginWorkflowJSONValidator.maximumPackageDocumentNestingDepth)
        try PluginWorkflowJSONValidator.validatePackageDocumentNesting(in: atLimit)

        let beyondLimit = nestedArrayJSON(
            depth: PluginWorkflowJSONValidator.maximumPackageDocumentNestingDepth + 1
        )
        #expect(throws: PluginWorkflowJSONValidationError.self) {
            try PluginWorkflowJSONValidator.validatePackageDocumentNesting(in: beyondLimit)
        }
    }

    @Test func payloadValuesAcceptTheirDepthLimitAndRejectTheNextLevel() throws {
        let atLimit = nestedPayload(
            depth: PluginWorkflowJSONValidator.maximumPayloadNestingDepth
        )
        try PluginWorkflowJSONValidator.validatePayloadNesting(in: atLimit)

        let beyondLimit = nestedPayload(
            depth: PluginWorkflowJSONValidator.maximumPayloadNestingDepth + 1
        )
        #expect(throws: PluginWorkflowJSONValidationError.self) {
            try PluginWorkflowJSONValidator.validatePayloadNesting(in: beyondLimit)
        }
    }

    @Test func documentScannerIgnoresDelimitersInsideEscapedStrings() throws {
        let string = String(repeating: "[{\\\"quoted\\\":\\\"}\\\\\"]", count: 40)
        let data = try JSONEncoder().encode(PluginJSONValue.string(string))

        try PluginWorkflowJSONValidator.validatePackageDocumentNesting(in: data)
        try PluginWorkflowJSONValidator.validatePayloadNesting(in: data)
    }

    private func nestedArrayJSON(depth: Int) -> Data {
        Data((String(repeating: "[", count: depth) + "null" + String(repeating: "]", count: depth)).utf8)
    }

    private func nestedPayload(depth: Int) -> PluginJSONValue {
        (0..<depth).reduce(PluginJSONValue.null) { value, _ in
            .array([value])
        }
    }
}
