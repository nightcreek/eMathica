import Foundation
import PlaneFeature
import PlaneFeatureApple
import PluginSystemMacOS
import PluginSystemPackage
import PluginSystemPackageTrust
import PluginSystemPackageStore
import PluginSystemPackageRuntime
import PluginSystemWire
import PluginSystemWorkflow
import Sampling
import Testing
@testable import eMathica

@MainActor
struct PlaneSamplingInspectionPluginControllerTests {
    @available(macOS 26.0, *)
    @Test func pluginManagementPollingObservesAnUnexpectedRuntimeSessionEnd() async throws {
        let bundleIdentifier = "org.emathica.tests.unexpected-session-end"
        let snapshots = RuntimeSessionSnapshotSource([bundleIdentifier])
        let model = PluginManagementModel(
            runtimeSessionSnapshotProvider: { await snapshots.read() },
            runtimeSessionPollingInterval: .milliseconds(10)
        )

        await model.applyRuntimeSessionSnapshot([bundleIdentifier])
        #expect(model.isSessionActive(bundleIdentifier))

        let observer = Task { await model.observeRuntimeSessionChanges() }
        await snapshots.update([])
        for _ in 0..<100 {
            if !model.isSessionActive(bundleIdentifier) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        observer.cancel()
        await observer.value

        #expect(!model.isSessionActive(bundleIdentifier))
        #expect(model.hasError)
        #expect(model.statusMessage?.contains("会话已中断") == true)
    }

    @Test func completedInspectionWritesLogEventsForTheSameCallAndGeneration() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaneSamplingInspectionControllerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let workspace = try PlaneWorkspaceModel()
        let controller = PlaneSamplingInspectionPluginController(
            workspace: workspace,
            logURL: directory.appendingPathComponent("inspection.log")
        )
        await controller.enable()
        #expect(controller.isEnabled)

        await controller.inspect()

        guard let report = controller.report else {
            Issue.record("The enabled inspection plugin should publish a report")
            return
        }
        #expect(report.logError == nil)
        #expect(report.logPath == directory.appendingPathComponent("inspection.log").path)
        let data = try Data(contentsOf: directory.appendingPathComponent("inspection.log"))
        let lines = try String(decoding: data, as: UTF8.self)
            .split(separator: "\n")
            .map { line -> [String: Any] in
                let object = try JSONSerialization.jsonObject(with: Data(line.utf8))
                guard let record = object as? [String: Any] else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                return record
            }
        let callID = report.callID.uuidString
        let observationLines = lines.filter {
            ["coveragePoint", "coverageSpan", "samplingDiagnostic", "qualityEvidence", "qualityAssessment"]
                .contains($0["kind"] as? String ?? "")
        }
        #expect(!observationLines.isEmpty)
        #expect(lines.allSatisfy { $0["callID"] as? String == callID })
        #expect(observationLines.allSatisfy {
            $0["generationID"] as? String == report.samplingGenerationIdentity?.uuidString
        })
        #expect(lines.contains {
            $0["kind"] as? String == "inspectionCompleted"
                && $0["status"] as? String == report.samplingStatus
        })
        let completion = try #require(lines.first { $0["kind"] as? String == "inspectionCompleted" })
        let plan = try #require(completion["samplingPlan"] as? [String: Any])
        #expect(plan["algorithmIdentifier"] as? String == "adaptive-curve")
        #expect(plan["quality"] as? String == "interactivePreview")
        #expect(plan["maximumEvaluations"] as? Int == 1_024)
        await controller.disable()
        #expect(!controller.isEnabled)
    }

    @Test func samplingFailureAndPlanAreWrittenToTheSameInspectionLog() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaneSamplingPartialInspectionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let workspace = try PlaneWorkspaceModel()
        let original = await workspace.inspectSelectedSampling(maximumEvents: 64)
        guard case .sampled(let ticket) = original.start,
              case .acceptedCurrentResult(ticket: let acceptedTicket, result: _) = original.samplingState,
              acceptedTicket.generationIdentity == ticket.generationIdentity else {
            Issue.record("The default Plane curve should provide a current result to decorate with a partial failure")
            await workspace.cancelSamplingForHostDeparture()
            return
        }
        let failureParameter = ticket.request.domain.lowerBound
        let capability = SamplingEvaluationCapability(
            revision: ticket.request.evaluator.revision,
            method: ticket.request.evaluator.method,
            evaluate: { _, _, parameter in
                parameter == failureParameter ? .failure("fixtureFailure") : .value(parameter * parameter)
            }
        )
        let partialResult = try SamplingEngine().sample(ticket.request, using: capability)
        #expect(partialResult.status != .completed)
        #expect(partialResult.diagnostics.contains {
            $0.parameter == failureParameter && $0.kind == .evaluationFailure("fixtureFailure")
        })
        let partialSnapshot = PlaneSamplingInspectionSnapshot(
            start: .sampled(ticket),
            samplingState: .currentDefinitionSamplingFailure(
                functionDefinitionBasis: ticket.functionDefinitionBasis,
                ticket: ticket,
                status: partialResult.status,
                result: partialResult,
                presentationFallback: nil
            ),
            displayedSourceBasis: original.displayedSourceBasis,
            displayedStatus: original.displayedStatus,
            viewConfigurationBasis: original.viewConfigurationBasis
        )
        let logURL = directory.appendingPathComponent("partial.log")
        let controller = PlaneSamplingInspectionPluginController(
            workspace: workspace,
            logURL: logURL,
            samplingInspectionProvider: { _ in partialSnapshot }
        )

        await controller.enable()
        await controller.inspect()

        let report = try #require(controller.report)
        #expect(report.samplingStatus.hasPrefix("evaluationFailure."))
        #expect(report.omittedObservationCount == 0)
        #expect(report.findings.contains {
            $0.title == "评价失败" && $0.detail.contains("参数 = \(failureParameter)")
        })
        let data = try Data(contentsOf: logURL)
        let lines = try String(decoding: data, as: UTF8.self)
            .split(separator: "\n")
            .map { line -> [String: Any] in
                try #require(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            }
        let failedPoint = try #require(lines.first {
            $0["kind"] as? String == "samplingDiagnostic"
                && $0["parameter"] as? Double == failureParameter
        })
        #expect(failedPoint["outcome"] as? String == "evaluationFailure(\"fixtureFailure\")")
        #expect(lines.contains { $0["kind"] as? String == "coverageSpan" })
        let completion = try #require(lines.first { $0["kind"] as? String == "inspectionCompleted" })
        #expect(completion["status"] as? String == report.samplingStatus)
        #expect(completion["omittedObservationCount"] as? Int == 0)
        let plan = try #require(completion["samplingPlan"] as? [String: Any])
        #expect(plan["algorithmIdentifier"] as? String == partialResult.provenance.algorithmIdentifier)
        #expect(plan["quality"] as? String == partialResult.provenance.quality.rawValue)
        #expect(plan["domainLowerBound"] as? Double == ticket.request.domain.lowerBound)
        #expect(plan["domainUpperBound"] as? Double == ticket.request.domain.upperBound)

        await controller.disable()
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test(.timeLimit(.minutes(1)))
    func disablingDuringInspectionRejectsLateReportAndAllowsReenable() async throws {
        let workspace = try PlaneWorkspaceModel()
        let snapshot = await workspace.inspectSelectedSampling(maximumEvents: 64)
        let gate = SamplingInspectionReplyGate()
        let controller = PlaneSamplingInspectionPluginController(
            workspace: workspace,
            samplingInspectionProvider: { _ in
                await gate.holdReplyUntilReleased()
                return snapshot
            }
        )
        await controller.enable()
        #expect(controller.isEnabled)

        let inspection = Task { await controller.inspect() }
        await gate.waitUntilReplyIsHeld()
        #expect(controller.isRunning)

        await controller.disable()
        #expect(!controller.isEnabled)
        #expect(controller.report == nil)
        #expect(workspace.currentSamplingInspectionMarkerSet == nil)

        await gate.releaseReply()
        await inspection.value

        #expect(!controller.isRunning)
        #expect(controller.report == nil)
        #expect(controller.statusMessage == "插件已停用。")
        #expect(workspace.currentSamplingInspectionMarkerSet == nil)

        await controller.enable()
        #expect(controller.isEnabled)
        await controller.disable()
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test(.timeLimit(.minutes(1)))
    func installedTrustedWorkflowCallsPlaneCapabilityAndWritesSamplingLog() async throws {
        let fixture = try PlaneSamplingWorkflowPackageFixture()
        defer { fixture.remove() }

        let packageLibrary = PluginPackageLibrary(
            directoryURL: fixture.libraryDirectory,
            signatureInspector: UnsignedPluginPackageSignatureInspector(),
            resourceAccess: GrantedWorkflowPackageResourceAccess()
        )
        let packageTrustStore = PluginPackageTrustStore(
            fileURL: fixture.root.appendingPathComponent("test-trust.json")
        )
        let package = try PluginPackageInspector.inspect(at: fixture.packageURL)
        let candidate = PluginPackageTrustCandidate(
            package: package,
            signature: try PluginPackageSignatureInspector().inspect(package)
        )
        _ = try await packageLibrary.install(from: fixture.packageURL, expectedCandidate: candidate)
        _ = try await packageTrustStore.approve(candidate)

        let logURL = fixture.root.appendingPathComponent("sampling-inspection.log")
        let workspace = try PlaneWorkspaceModel()
        let sessionRegistry = PluginPackageWorkflowSessionRegistry()
        let packageImporter = PluginPackageImportCoordinator(
            trustStore: packageTrustStore,
            packageLibrary: packageLibrary,
            signatureInspector: PluginPackageSignatureInspector(),
            resourceAccess: GrantedWorkflowPackageResourceAccess()
        )
        let installedWorkflowRuntime = PluginInstalledWorkflowRuntime(
            importCoordinator: packageImporter,
            sessions: sessionRegistry
        )
        let controller = PlaneSamplingInspectionPluginController(
            workspace: workspace,
            logURL: logURL,
            packageLibrary: packageLibrary,
            packageWorkflowSessions: sessionRegistry,
            installedWorkflowRuntime: installedWorkflowRuntime
        )

        await controller.enable()
        await controller.refreshWorkflowPackages()
        #expect(controller.installedWorkflowChoices.map(\.id) == ["org.emathica.plugins.plane-sampling-inspection"])
        #expect(controller.selectedWorkflowPackageIdentifier == "org.emathica.plugins.plane-sampling-inspection")

        await controller.runInstalledWorkflow()

        #expect(controller.workflowStatusMessage?.hasPrefix("工作流完成：") == true)
        let report = try #require(controller.report)
        #expect(report.logPath == logURL.path)
        #expect(report.samplingGenerationIdentity != nil)
        #expect(workspace.currentSamplingInspectionMarkerSet?.samplingGenerationIdentity == report.samplingGenerationIdentity)
        #expect(FileManager.default.fileExists(atPath: logURL.path))
        #expect(sessionRegistry.activeSessionCount == 0)

        let logLines = try String(contentsOf: logURL, encoding: .utf8)
            .split(separator: "\n")
            .map { line in
                try #require(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            }
        #expect(logLines.contains { $0["kind"] as? String == "inspectionCompleted" })
        let contractRecords = logLines.filter {
            ["coveragePoint", "coverageSpan", "samplingDiagnostic", "qualityEvidence", "qualityAssessment"]
                .contains($0["kind"] as? String ?? "")
        }
        #expect(!contractRecords.isEmpty)
        #expect(contractRecords.allSatisfy {
            $0["generationID"] as? String == report.samplingGenerationIdentity?.uuidString
        })

        await controller.disable()
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test(.timeLimit(.minutes(1)))
    func appShutdownCancelsActiveWorkflowAndWritesTerminalLogEvent() async throws {
        let fixture = try PlaneSamplingWorkflowPackageFixture()
        defer { fixture.remove() }

        let packageLibrary = PluginPackageLibrary(
            directoryURL: fixture.libraryDirectory,
            signatureInspector: UnsignedPluginPackageSignatureInspector(),
            resourceAccess: GrantedWorkflowPackageResourceAccess()
        )
        let packageTrustStore = PluginPackageTrustStore(
            fileURL: fixture.root.appendingPathComponent("test-trust.json")
        )
        let package = try PluginPackageInspector.inspect(at: fixture.packageURL)
        let candidate = PluginPackageTrustCandidate(
            package: package,
            signature: try PluginPackageSignatureInspector().inspect(package)
        )
        _ = try await packageLibrary.install(from: fixture.packageURL, expectedCandidate: candidate)
        _ = try await packageTrustStore.approve(candidate)

        let logURL = fixture.root.appendingPathComponent("sampling-inspection-shutdown.log")
        let workspace = try PlaneWorkspaceModel()
        let snapshot = await workspace.inspectSelectedSampling(maximumEvents: 64)
        let providerStarted = WorkflowSamplingProviderStartSignal()
        let sessionRegistry = PluginPackageWorkflowSessionRegistry()
        let packageImporter = PluginPackageImportCoordinator(
            trustStore: packageTrustStore,
            packageLibrary: packageLibrary,
            signatureInspector: PluginPackageSignatureInspector(),
            resourceAccess: GrantedWorkflowPackageResourceAccess()
        )
        let installedWorkflowRuntime = PluginInstalledWorkflowRuntime(
            importCoordinator: packageImporter,
            sessions: sessionRegistry
        )
        let controller = PlaneSamplingInspectionPluginController(
            workspace: workspace,
            logURL: logURL,
            samplingInspectionProvider: { _ in
                await providerStarted.markStarted()
                try? await Task.sleep(for: .seconds(60))
                return snapshot
            },
            packageLibrary: packageLibrary,
            packageWorkflowSessions: sessionRegistry,
            installedWorkflowRuntime: installedWorkflowRuntime
        )

        await controller.enable()
        await controller.refreshWorkflowPackages()
        let workflowRun = Task { await controller.runInstalledWorkflow() }
        await providerStarted.waitUntilStarted()

        await sessionRegistry.shutdown()
        await workflowRun.value

        #expect(sessionRegistry.activeSessionCount == 0)
        #expect(controller.isWorkflowRunning == false)
        let logLines = try String(contentsOf: logURL, encoding: .utf8)
            .split(separator: "\n")
            .map { line in
                try #require(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            }
        #expect(logLines.contains {
            $0["kind"] as? String == "workflowCancelled" && $0["status"] as? String == "cancelled"
        })
        #expect(logLines.contains {
            $0["kind"] as? String == "inspectionCancelled" && $0["status"] as? String == "cancelled"
        })

        await controller.disable()
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test
    func shuttingDownClosesSessionsAndRejectsLateRegistration() async throws {
        let registry = PluginPackageWorkflowSessionRegistry()
        let closeCounter = WorkflowSessionCloseCounter()
        try await registry.register(
            packageIdentifier: "org.emathica.tests.workflow",
            sessionIdentifier: UUID()
        ) {
            await closeCounter.increment()
        }
        try await registry.register(
            packageIdentifier: "org.emathica.tests.workflow",
            sessionIdentifier: UUID()
        ) {
            await closeCounter.increment()
        }

        #expect(registry.activeSessionCount == 2)
        await registry.shutdown()
        #expect(registry.activeSessionCount == 0)
        #expect(await closeCounter.value == 2)

        await registry.shutdown()
        #expect(await closeCounter.value == 2)

        var rejectedLateRegistration = false
        do {
            try await registry.register(
                packageIdentifier: "org.emathica.tests.workflow",
                sessionIdentifier: UUID()
            ) {
                await closeCounter.increment()
            }
        } catch let error as PluginPackageWorkflowSessionRegistryError {
            rejectedLateRegistration = error == .shuttingDown
        }
        #expect(rejectedLateRegistration)
        #expect(await closeCounter.value == 3)
    }

    @Test(.timeLimit(.minutes(1)))
    func shutdownWaitsForReservedSessionStartToCloseRejectedSession() async throws {
        let registry = PluginPackageWorkflowSessionRegistry()
        let closeCounter = WorkflowSessionCloseCounter()
        let shutdownCounter = WorkflowSessionCloseCounter()
        let startIdentifier = try registry.beginSessionStart(
            packageIdentifier: "org.emathica.tests.workflow"
        )
        let shutdown = Task {
            await registry.shutdown()
            await shutdownCounter.increment()
        }

        while registry.isAcceptingSessions {
            await Task.yield()
        }

        var rejectedLateRegistration = false
        do {
            try await registry.register(
                packageIdentifier: "org.emathica.tests.workflow",
                sessionIdentifier: UUID()
            ) {
                await closeCounter.increment()
            }
        } catch let error as PluginPackageWorkflowSessionRegistryError {
            rejectedLateRegistration = error == .shuttingDown
        }
        #expect(rejectedLateRegistration)
        #expect(await closeCounter.value == 1)
        #expect(await shutdownCounter.value == 0)

        registry.finishSessionStart(startIdentifier)
        await shutdown.value
        #expect(await shutdownCounter.value == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func endingPackageSessionsRejectsRegistrationUntilExistingCloseFinishes() async throws {
        let registry = PluginPackageWorkflowSessionRegistry()
        let closeGate = WorkflowSessionCloseGate()
        let closeCounter = WorkflowSessionCloseCounter()
        let packageIdentifier = "org.emathica.tests.workflow"
        try await registry.register(
            packageIdentifier: packageIdentifier,
            sessionIdentifier: UUID()
        ) {
            await closeGate.holdCloseUntilReleased()
        }

        let ending = Task { await registry.endSessions(for: packageIdentifier) }
        await closeGate.waitUntilCloseStarts()

        var rejectedDuringEnding = false
        do {
            try await registry.register(
                packageIdentifier: packageIdentifier,
                sessionIdentifier: UUID()
            ) {
                await closeCounter.increment()
            }
        } catch let error as PluginPackageWorkflowSessionRegistryError {
            rejectedDuringEnding = error == .packageEnding(packageIdentifier)
        }
        #expect(rejectedDuringEnding)
        #expect(await closeCounter.value == 1)

        await closeGate.releaseClose()
        await ending.value
        #expect(registry.activeSessionCount == 0)
    }

    @Test(.timeLimit(.minutes(1)))
    func packageEndingLeaseBlocksStartsThroughMutationAndShutdownWaitsForIt() async throws {
        let registry = PluginPackageWorkflowSessionRegistry()
        let mutationGate = WorkflowSessionCloseGate()
        let shutdownCounter = WorkflowSessionCloseCounter()
        let packageIdentifier = "org.emathica.tests.workflow"

        let mutation = Task {
            try await registry.withPackageSessionsEnded(for: packageIdentifier) {
                await mutationGate.holdCloseUntilReleased()
            }
        }
        await mutationGate.waitUntilCloseStarts()

        var rejectedDuringMutation = false
        do {
            _ = try registry.beginSessionStart(packageIdentifier: packageIdentifier)
        } catch let error as PluginPackageWorkflowSessionRegistryError {
            rejectedDuringMutation = error == .packageEnding(packageIdentifier)
        }
        #expect(rejectedDuringMutation)

        let shutdown = Task {
            await registry.shutdown()
            await shutdownCounter.increment()
        }
        while registry.isAcceptingSessions {
            await Task.yield()
        }
        #expect(await shutdownCounter.currentValue() == 0)

        await mutationGate.releaseClose()
        try await mutation.value
        await shutdown.value
        #expect(await shutdownCounter.currentValue() == 1)
    }

}

private struct PlaneSamplingWorkflowPackageFixture {
    let root: URL
    let packageURL: URL
    let libraryDirectory: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaneSamplingWorkflowPackageTests-\(UUID().uuidString)", isDirectory: true)
        packageURL = root.appendingPathComponent("PlaneSamplingInspection.emplugin", isDirectory: true)
        libraryDirectory = root.appendingPathComponent("Installed", isDirectory: true)
        let contentsURL = packageURL.appendingPathComponent("Contents", isDirectory: true)
        let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

        let info: [String: String] = [
            "CFBundlePackageType": "BNDL",
            "CFBundleIdentifier": "org.emathica.plugins.plane-sampling-inspection",
            "CFBundleShortVersionString": "1.0.0",
        ]
        let infoData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try infoData.write(to: contentsURL.appendingPathComponent("Info.plist"))

        let operation = PlaneWorkflowSamplingCapability.operation
        let manifest = PluginPackageManifest(
            plugin: PluginPackageDescriptor(
                identifier: "org.emathica.plugins.plane-sampling-inspection",
                version: "1.0.0",
                displayName: "Plane Sampling Inspection Test",
                summary: "Calls the host Plane sampling inspection capability."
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

private nonisolated struct GrantedWorkflowPackageResourceAccess: PluginPackageResourceAccessing {
    func startAccessing(_ url: URL) -> Bool { true }
    func stopAccessing(_ url: URL) {}
}

private actor SamplingInspectionReplyGate {
    private var replyIsHeld = false
    private var isReleased = false
    private var holdWaiters: [CheckedContinuation<Void, Never>] = []
    private var entryWaiters: [CheckedContinuation<Void, Never>] = []

    func holdReplyUntilReleased() async {
        replyIsHeld = true
        let waiters = entryWaiters
        entryWaiters.removeAll()
        waiters.forEach { $0.resume() }

        guard !isReleased else { return }
        await withCheckedContinuation { continuation in
            holdWaiters.append(continuation)
        }
    }

    func waitUntilReplyIsHeld() async {
        guard !replyIsHeld else { return }
        await withCheckedContinuation { continuation in
            entryWaiters.append(continuation)
        }
    }

    func releaseReply() {
        isReleased = true
        let waiters = holdWaiters
        holdWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }
}

private actor WorkflowSessionCloseCounter {
    private(set) var value = 0

    func increment() {
        value += 1
    }

    func currentValue() -> Int { value }
}

private actor WorkflowSamplingProviderStartSignal {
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

private actor WorkflowSessionCloseGate {
    private var hasStarted = false
    private var isReleased = false
    private var closeWaiters: [CheckedContinuation<Void, Never>] = []
    private var startWaiters: [CheckedContinuation<Void, Never>] = []

    func holdCloseUntilReleased() async {
        hasStarted = true
        let waiters = startWaiters
        startWaiters.removeAll()
        waiters.forEach { $0.resume() }
        guard !isReleased else { return }
        await withCheckedContinuation { continuation in
            closeWaiters.append(continuation)
        }
    }

    func waitUntilCloseStarts() async {
        guard !hasStarted else { return }
        await withCheckedContinuation { continuation in
            startWaiters.append(continuation)
        }
    }

    func releaseClose() {
        isReleased = true
        let waiters = closeWaiters
        closeWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }
}

private actor RuntimeSessionSnapshotSource {
    private var activeBundleIdentifiers: Set<String>

    init(_ activeBundleIdentifiers: Set<String>) {
        self.activeBundleIdentifiers = activeBundleIdentifiers
    }

    func read() -> Set<String> {
        activeBundleIdentifiers
    }

    func update(_ activeBundleIdentifiers: Set<String>) {
        self.activeBundleIdentifiers = activeBundleIdentifiers
    }
}
