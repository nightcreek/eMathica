import Foundation
import PluginSystemPackage
import PluginSystemWorkflow
import PluginSystemWire
import Testing

@Suite("Plugin package inspection")
struct PluginPackageInspectorTests {
    @Test func inspectsBoundedStaticWorkflowBundle() throws {
        let fixture = try PluginPackageFixture()
        defer { fixture.remove() }

        let package = try PluginPackageInspector.inspect(at: fixture.url)

        #expect(package.bundleIdentifier == "example.plugin.sampling")
        #expect(package.manifest.plugin.displayName == "Sampling Check")
        #expect(package.workflow.steps.count == 1)
        #expect(package.wireManifest.capabilityRequirements.count == 1)
    }

    @Test func rejectsMismatchBetweenBundleAndManifestIdentity() throws {
        let fixture = try PluginPackageFixture(bundleIdentifier: "example.plugin.other")
        defer { fixture.remove() }

        #expect(throws: PluginPackageInspectionError.self) {
            try PluginPackageInspector.inspect(at: fixture.url)
        }
    }

    @Test func rejectsUnknownManifestVersionAndWrongExtension() throws {
        let unknownVersion = try PluginPackageFixture(manifestVersion: 99)
        defer { unknownVersion.remove() }
        #expect(throws: PluginPackageInspectionError.self) {
            try PluginPackageInspector.inspect(at: unknownVersion.url)
        }

        let wrongExtension = try PluginPackageFixture(fileExtension: "appbundle")
        defer { wrongExtension.remove() }
        #expect(throws: PluginPackageInspectionError.self) {
            try PluginPackageInspector.inspect(at: wrongExtension.url)
        }

        let fileExtensionDirectory = try PluginPackageFixture(fileExtension: "emugin")
        defer { fileExtensionDirectory.remove() }
        #expect(throws: PluginPackageInspectionError.self) {
            try PluginPackageInspector.inspect(at: fileExtensionDirectory.url)
        }
    }

    @Test func inspectsCanonicalAndLegacySingleFileExtensions() throws {
        let canonical = try SingleFilePluginPackageFixture(fileExtension: "emugin")
        defer { canonical.remove() }
        let legacy = try SingleFilePluginPackageFixture(fileExtension: "emplugin")
        defer { legacy.remove() }

        let canonicalPackage = try PluginPackageInspector.inspect(at: canonical.url)
        let legacyPackage = try PluginPackageInspector.inspect(at: legacy.url)

        #expect(canonicalPackage.representation == .singleFile)
        #expect(canonicalPackage.manifest.plugin.identifier == "example.plugin.sampling")
        #expect(legacyPackage.representation == .singleFile)
        #expect(legacyPackage.manifest.plugin.identifier == "example.plugin.sampling")
    }

    @Test func rejectsExcessivelyNestedWorkflowInDirectoryPackage() throws {
        let fixture = try PluginPackageFixture()
        defer { fixture.remove() }

        let operation = PluginWireOperationDescriptor(
            identifier: "example.plane.inspect",
            contractVersion: "1",
            requestFormatIdentifier: "application/json",
            responseFormatIdentifier: "application/json"
        )
        let workflowJSON = deeplyNestedWorkflowJSON(operation: operation, nestingDepth: 180)
        try Data(workflowJSON.utf8).write(
            to: fixture.resourcesURL.appendingPathComponent("workflow.json")
        )

        #expect(throws: PluginPackageInspectionError.self) {
            try PluginPackageInspector.inspect(at: fixture.url)
        }
    }

    @Test func rejectsExcessivelyNestedSingleFilePackageBeforeDecoding() throws {
        let fixture = try SingleFilePluginPackageFixture(fileExtension: "emugin")
        defer { fixture.remove() }

        let original = try JSONDecoder().decode(
            PluginPackageFileEnvelope.self,
            from: Data(contentsOf: fixture.url)
        )
        let operation = try #require(original.manifest.capabilityRequirements.first?.capability)
        let workflowJSON = deeplyNestedWorkflowJSON(operation: operation, nestingDepth: 180)
        let manifestData = try JSONEncoder().encode(original.manifest)
        let manifestJSON = try #require(String(data: manifestData, encoding: .utf8))
        let envelopeJSON = """
        {"formatIdentifier":"org.emathica.plugin-package","formatVersion":2,"bundleIdentifier":"example.plugin.sampling","bundleVersion":"1.0.0","manifest":\(manifestJSON),"workflow":\(workflowJSON)}
        """
        try Data(envelopeJSON.utf8).write(to: fixture.url)

        #expect(throws: PluginPackageInspectionError.self) {
            try PluginPackageInspector.inspect(at: fixture.url)
        }
    }

    @Test func rejectsSymlinkedWorkflowResource() throws {
        let fixture = try PluginPackageFixture()
        defer { fixture.remove() }
        let workflowURL = fixture.resourcesURL.appendingPathComponent("workflow.json")
        let originalURL = fixture.root.appendingPathComponent("workflow-original.json")
        try FileManager.default.moveItem(at: workflowURL, to: originalURL)
        try FileManager.default.createSymbolicLink(at: workflowURL, withDestinationURL: originalURL)

        #expect(throws: PluginPackageInspectionError.self) {
            try PluginPackageInspector.inspect(at: fixture.url)
        }
    }

    @Test func rejectsUndeclaredPackageResources() throws {
        let fixture = try PluginPackageFixture()
        defer { fixture.remove() }
        let hiddenPayload = fixture.resourcesURL.appendingPathComponent("extra-data.bin")
        try Data([0x45, 0x4d, 0x50]).write(to: hiddenPayload)

        #expect(throws: PluginPackageInspectionError.self) {
            try PluginPackageInspector.inspect(at: fixture.url)
        }
    }

    @Test func inspectsShippedPlaneSamplingWorkflowPackage() throws {
        let packageURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Examples/PlaneSamplingInspection.emplugin", isDirectory: true)

        let package = try PluginPackageInspector.inspect(at: packageURL)

        #expect(package.manifest.plugin.identifier == "org.emathica.plugins.plane-sampling-inspection")
        #expect(package.workflow.steps.count == 1)
        #expect(package.workflow.steps[0].operation.identifier == "org.emathica.plane.sampling.workflow.inspect")
    }

    @Test func inspectsShippedCanonicalPlaneSamplingWorkflowFile() throws {
        let packageURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Examples/PlaneSamplingInspection.emugin")

        let package = try PluginPackageInspector.inspect(at: packageURL)

        #expect(package.representation == .singleFile)
        #expect(package.manifest.plugin.identifier == "org.emathica.plugins.plane-sampling-inspection")
        #expect(package.workflow.steps.count == 1)
        #expect(package.workflow.steps[0].operation.identifier == "org.emathica.plane.sampling.workflow.inspect")
    }
}

private struct SingleFilePluginPackageFixture {
    let root: URL
    let url: URL

    init(fileExtension: String) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SingleFilePluginPackageFixture-\(UUID().uuidString)", isDirectory: true)
        url = root.appendingPathComponent("SamplingCheck.\(fileExtension)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let operation = PluginWireOperationDescriptor(
            identifier: "example.plane.inspect",
            contractVersion: "1",
            requestFormatIdentifier: "application/json",
            responseFormatIdentifier: "application/json"
        )
        let manifest = PluginPackageManifest(
            plugin: PluginPackageDescriptor(
                identifier: "example.plugin.sampling",
                version: "1.0.0",
                displayName: "Sampling Check",
                summary: "Inspect a sampling result."
            ),
            capabilityRequirements: [
                PluginWireCapabilityRequirementDescriptor(capability: operation, requirement: .required)
            ]
        )
        let workflow = PluginWorkflowDefinition(
            steps: [PluginWorkflowStep(
                identifier: "inspect",
                operation: operation,
                request: .literal(.object(["maximumEvents": .number(64)]))
            )],
            result: .output(.init(stepIdentifier: "inspect"))
        )
        let envelope = PluginPackageFileEnvelope(
            bundleIdentifier: manifest.plugin.identifier,
            bundleVersion: manifest.plugin.version,
            manifest: manifest,
            workflow: workflow
        )
        try JSONEncoder().encode(envelope).write(to: url)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

private struct PluginPackageFixture {
    let root: URL
    let url: URL
    let resourcesURL: URL

    init(
        fileExtension: String = "emplugin",
        bundleIdentifier: String = "example.plugin.sampling",
        manifestVersion: Int = PluginPackageManifest.currentFormatVersion
    ) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PluginPackageFixture-\(UUID().uuidString)", isDirectory: true)
        url = root.appendingPathComponent("SamplingCheck.\(fileExtension)", isDirectory: true)
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        resourcesURL = contents.appendingPathComponent("Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

        let info = BundleInfo(
            packageType: "BNDL",
            bundleIdentifier: bundleIdentifier,
            shortVersion: "1.0.0"
        )
        try PropertyListEncoder().encode(info).write(to: contents.appendingPathComponent("Info.plist"))

        let operation = PluginWireOperationDescriptor(
            identifier: "example.plane.inspect",
            contractVersion: "1",
            requestFormatIdentifier: "application/json",
            responseFormatIdentifier: "application/json"
        )
        let manifest = PluginPackageManifest(
            formatVersion: manifestVersion,
            plugin: PluginPackageDescriptor(
                identifier: "example.plugin.sampling",
                version: "1.0.0",
                displayName: "Sampling Check",
                summary: "Inspect a sampling result.",
                publisherDisplayName: "Example"
            ),
            capabilityRequirements: [
                PluginWireCapabilityRequirementDescriptor(capability: operation, requirement: .required)
            ]
        )
        try JSONEncoder().encode(manifest).write(to: resourcesURL.appendingPathComponent("manifest.json"))
        let workflow = PluginWorkflowDefinition(
            steps: [PluginWorkflowStep(
                identifier: "inspect",
                operation: operation,
                request: .literal(.object(["maximumEvents": .number(64)]))
            )],
            result: .output(.init(stepIdentifier: "inspect"))
        )
        try JSONEncoder().encode(workflow).write(to: resourcesURL.appendingPathComponent("workflow.json"))
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

private struct BundleInfo: Encodable {
    let packageType: String
    let bundleIdentifier: String
    let shortVersion: String
    enum CodingKeys: String, CodingKey {
        case packageType = "CFBundlePackageType"
        case bundleIdentifier = "CFBundleIdentifier"
        case shortVersion = "CFBundleShortVersionString"
    }
}

private func deeplyNestedWorkflowJSON(
    operation: PluginWireOperationDescriptor,
    nestingDepth: Int
) -> String {
    let nestedValue = String(repeating: "{\"nested\":", count: nestingDepth) + "null" +
        String(repeating: "}", count: nestingDepth)
    return """
    {"formatVersion":1,"steps":[{"identifier":"inspect","operation":{"identifier":"\(operation.identifier)","contractVersion":"\(operation.contractVersion)","requestFormatIdentifier":"\(operation.requestFormatIdentifier)","responseFormatIdentifier":"\(operation.responseFormatIdentifier)"},"request":{"kind":"literal","value":\(nestedValue)}}],"result":{"kind":"output","stepIdentifier":"inspect","jsonPointer":""}}
    """
}
