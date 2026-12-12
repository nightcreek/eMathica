import AppKit
import Combine
import Foundation
import PlaneFeature
import PlaneFeatureApple
import PluginSystem
import PluginSystemGitHub
import PluginSystemMacOS
import PluginSystemPackage
import PluginSystemPackageTrust
import PluginSystemPackageStore
import PluginSystemPackageRuntime
import PluginSystemTransport
import PluginSystemWire
import PluginSystemWorkflow
import Sampling
import SwiftUI
import UniformTypeIdentifiers

struct PlaneSamplingInspectionRequest: Sendable {
    let maximumEvents: Int
}

struct PlaneSamplingInspectionFinding: Identifiable, Sendable {
    let id: Int
    let title: String
    let detail: String
    let location: PlaneSamplingInspectionMarkerLocation
}

struct PlaneSamplingInspectionReport: Sendable {
    let sessionID: UUID
    let callID: UUID
    let samplingGenerationIdentity: UUID?
    let samplingStatus: String
    let evaluationCount: Int
    let refinementCount: Int
    let observationCount: Int
    let omittedObservationCount: Int
    let findings: [PlaneSamplingInspectionFinding]
    let markerSet: PlaneSamplingInspectionMarkerSet?
    let logPath: String
    let truncatedLogByteCount: Int
    let logError: String?
}

nonisolated struct PlaneWorkflowSamplingRequest: Codable, Sendable {
    let maximumEvents: Int
}

nonisolated struct PlaneWorkflowSamplingFinding: Codable, Sendable {
    let title: String
    let detail: String
    let location: Location

    enum Location: Codable, Sendable {
        case point(parameter: Double)
        case interval(lower: Double, upper: Double)
    }
}

nonisolated struct PlaneWorkflowSamplingSummary: Codable, Sendable {
    let sessionID: UUID
    let callID: UUID
    let samplingStatus: String
    let evaluationCount: Int
    let refinementCount: Int
    let observationCount: Int
    let omittedObservationCount: Int
    let findings: [PlaneWorkflowSamplingFinding]
    let logPath: String
    let logError: String?

    init(report: PlaneSamplingInspectionReport) {
        sessionID = report.sessionID
        callID = report.callID
        samplingStatus = report.samplingStatus
        evaluationCount = report.evaluationCount
        refinementCount = report.refinementCount
        observationCount = report.observationCount
        omittedObservationCount = report.omittedObservationCount
        findings = report.findings.map { finding in
            let location: PlaneWorkflowSamplingFinding.Location
            switch finding.location {
            case let .point(parameter): location = .point(parameter: parameter)
            case let .interval(lower, upper): location = .interval(lower: lower, upper: upper)
            }
            return PlaneWorkflowSamplingFinding(title: finding.title, detail: finding.detail, location: location)
        }
        logPath = report.logPath
        logError = report.logError
    }
}

struct PlaneInstalledWorkflowChoice: Identifiable, Hashable, Sendable {
    let packageIdentifier: String
    let displayName: String
    let version: String

    var id: String { packageIdentifier }
}

enum PlaneWorkflowSamplingCapability {
    static let operation = PluginWireOperationDescriptor(
        identifier: "org.emathica.plane.sampling.workflow.inspect",
        contractVersion: "1",
        requestFormatIdentifier: "application/json",
        responseFormatIdentifier: "application/json"
    )
}

nonisolated struct SamplingInspectionLogRecord: Encodable, Sendable {
    let timestamp: String
    let sessionID: String
    let callID: String
    let kind: String
    let generationID: String?
    let parameter: Double?
    let sampleX: Double?
    let sampleY: Double?
    let outcome: String?
    let lower: Double?
    let midpoint: Double?
    let upper: Double?
    let deviation: Double?
    let tolerance: Double?
    let decision: String?
    let status: String?
    let evaluationCount: Int?
    let refinementCount: Int?
    let observationCount: Int?
    let omittedObservationCount: Int?
    let samplingPlan: SamplingInspectionLogPlan?
}

nonisolated struct SamplingInspectionLogPlan: Encodable, Sendable {
    let algorithmIdentifier: String
    let algorithmVersion: UInt
    let evaluatorRevision: UInt64
    let evaluatorMethod: String
    let quality: String
    let connectionEvidence: String
    let domainLowerBound: Double
    let domainUpperBound: Double
    let maximumInitialSamples: Int
    let maximumSubdivisions: Int
    let maximumEvaluations: Int
    let maximumSubdivisionDepth: Int
}

nonisolated struct SamplingInspectionLogAppendReceipt: Sendable {
    let url: URL
    let appendedByteCount: Int
    let truncatedExistingByteCount: Int
}

private struct SamplingInspectionLogAppendRequest: Sendable {
    let records: [SamplingInspectionLogRecord]
}

actor SamplingInspectionLogWriter {
    let url: URL
    let maximumFileSize: Int

    init(url: URL? = nil, maximumFileSize: Int = 5 * 1_024 * 1_024) {
        self.url = url ?? Self.defaultURL
        self.maximumFileSize = max(256 * 1_024, maximumFileSize)
    }

    func append(_ records: [SamplingInspectionLogRecord]) throws -> SamplingInspectionLogAppendReceipt {
        guard !records.isEmpty else {
            return SamplingInspectionLogAppendReceipt(
                url: url,
                appendedByteCount: 0,
                truncatedExistingByteCount: 0
            )
        }
        let manager = FileManager.default
        try manager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var additions = Data()
        for record in records {
            additions.append(try encoder.encode(record))
            additions.append(0x0A)
        }
        guard additions.count <= maximumFileSize else {
            throw CocoaError(.fileWriteOutOfSpace)
        }

        let existing: Data
        if manager.fileExists(atPath: url.path) {
            // Preserve existing history when the process cannot read it; never replace
            // an unreadable log as if it were empty.
            existing = try Data(contentsOf: url)
        } else {
            existing = Data()
        }
        var retained = existing
        let retainedCapacity = maximumFileSize - additions.count
        if existing.count > retainedCapacity {
            retained = Data(existing.suffix(retainedCapacity))
            if let firstLineBreak = retained.firstIndex(of: 0x0A) {
                retained = Data(retained.suffix(from: retained.index(after: firstLineBreak)))
            } else {
                retained.removeAll(keepingCapacity: true)
            }
        }
        let truncatedExistingByteCount = existing.count - retained.count
        retained.append(additions)
        try retained.write(to: url, options: .atomic)
        return SamplingInspectionLogAppendReceipt(
            url: url,
            appendedByteCount: additions.count,
            truncatedExistingByteCount: truncatedExistingByteCount
        )
    }

    func contentsForExport() throws -> Data {
        try Data(contentsOf: url)
    }

    static var defaultURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support
            .appendingPathComponent("eMathica", isDirectory: true)
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("PlaneSamplingInspection.log")
    }
}

private struct PlaneSamplingInspectionEndpoint: PluginEndpoint {
    static let pluginDescriptor = PluginDescriptor(
        identifier: "emathica.plane.sampling-inspection",
        version: "1.0.0",
        displayName: "Plane 采样检查"
    )
    static let capabilityDescriptor = PluginCapabilityDescriptor(
        identifier: "emathica.plane.inspect-current-sampling",
        contractVersion: "1",
        requirement: .required
    )
    static let logCapabilityDescriptor = PluginCapabilityDescriptor(
        identifier: "emathica.app.append-sampling-inspection-log",
        contractVersion: "1",
        requirement: .required
    )

    let inspection: PluginCapability<PlaneSamplingInspectionRequest, PlaneSamplingInspectionSnapshot>
    let appendLog: PluginCapability<
        SamplingInspectionLogAppendRequest,
        SamplingInspectionLogAppendReceipt
    >

    var descriptor: PluginDescriptor { Self.pluginDescriptor }

    func handle(
        _ request: PlaneSamplingInspectionRequest,
        context: PluginCallContext
    ) async throws -> PlaneSamplingInspectionReport {
        var logPath = ""
        var truncatedLogByteCount = 0
        do {
            let initialLogReceipt = try await appendLog.call(
                SamplingInspectionLogAppendRequest(records: [
                    Self.record(
                        context: context,
                        kind: "inspectionRequested",
                        outcome: "accepted",
                        status: "sampling"
                    )
                ]),
                context: context
            )
            logPath = initialLogReceipt.url.path
            truncatedLogByteCount += initialLogReceipt.truncatedExistingByteCount
            try Task.checkCancellation()
            let snapshot = try await inspection.call(request, context: context)
            try Task.checkCancellation()
            let details: (ticket: PlaneFunctionSamplingTicket?, result: CurveSamplingContractResult?, status: String)
            switch snapshot.start {
            case .sampled(let ticket):
                let accepted = Self.resultDetails(in: snapshot.samplingState)
                if accepted.ticket?.generationIdentity == ticket.generationIdentity {
                    details = accepted
                } else {
                    details = (ticket, nil, "sampling")
                }
            case .notStarted(let reason):
                details = (nil, nil, "notStarted.\(String(describing: reason))")
            }
            let findings = details.result.map { Self.findings(from: $0) } ?? []
            let generation = details.ticket?.generationIdentity
            let markerSet: PlaneSamplingInspectionMarkerSet?
            if let ticket = details.ticket,
               details.result != nil,
               let viewBasis = ticket.viewConfigurationBasis {
                markerSet = PlaneSamplingInspectionMarkerSet(
                    functionDefinitionBasis: ticket.functionDefinitionBasis,
                    samplingGenerationIdentity: ticket.generationIdentity,
                    viewConfigurationBasis: viewBasis,
                    markers: findings.prefix(256).map {
                        PlaneSamplingInspectionMarker(label: $0.title, location: $0.location)
                    }
                )
            } else {
                markerSet = nil
            }

            let observationRecords = details.result.map {
                Self.records(for: $0, context: context, generationID: generation)
            } ?? []
            let logError: String?
            do {
                let appendReceipt = try await appendLog.call(
                    SamplingInspectionLogAppendRequest(records: observationRecords + [
                        Self.record(
                            context: context,
                            kind: "inspectionCompleted",
                            generationID: generation,
                            outcome: snapshot.start.summary,
                            status: details.status,
                            evaluationCount: details.result?.evaluationCount,
                            refinementCount: details.result?.refinementCount,
                            observationCount: details.result.map(Self.factCount),
                            omittedObservationCount: 0,
                            samplingPlan: details.ticket.flatMap { ticket in
                                details.result.map { Self.samplingPlan(ticket: ticket, result: $0) }
                            }
                        )
                    ]),
                    context: context
                )
                if logPath.isEmpty { logPath = appendReceipt.url.path }
                truncatedLogByteCount += appendReceipt.truncatedExistingByteCount
                logError = nil
            } catch {
                logError = String(describing: error)
            }

            return PlaneSamplingInspectionReport(
                sessionID: context.sessionID,
                callID: context.callID,
                samplingGenerationIdentity: generation,
                samplingStatus: details.status,
                evaluationCount: details.result?.evaluationCount ?? 0,
                refinementCount: details.result?.refinementCount ?? 0,
                observationCount: details.result.map(Self.factCount) ?? 0,
                omittedObservationCount: 0,
                findings: findings,
                markerSet: markerSet,
                logPath: logPath,
                truncatedLogByteCount: truncatedLogByteCount,
                logError: logError
            )
        } catch {
            _ = try? await appendLog.call(
                SamplingInspectionLogAppendRequest(records: [
                    Self.record(
                        context: context,
                        kind: error is CancellationError || Task.isCancelled
                            ? "inspectionCancelled"
                            : "inspectionFailed",
                        outcome: Self.bounded(String(describing: error)),
                        status: error is CancellationError || Task.isCancelled
                            ? "cancelled"
                            : "failed"
                    )
                ]),
                context: context
            )
            throw error
        }
    }

    private static func resultDetails(
        in state: PlaneFunctionSamplingState
    ) -> (ticket: PlaneFunctionSamplingTicket?, result: CurveSamplingContractResult?, status: String) {
        switch state {
        case .noDefinition:
            return (nil, nil, "noDefinition")
        case .samplingCurrentDefinition(let ticket, _):
            return (ticket, nil, "sampling")
        case .acceptedCurrentResult(let ticket, let result):
            return (ticket, result, statusName(result.status))
        case .acceptedCurrentPartialResult(let ticket, let result):
            return (ticket, result, statusName(result.status))
        case .currentDefinitionSamplingFailure(_, let ticket, let status, let result, _):
            return (ticket, result, statusName(status))
        }
    }

    private static func statusName(_ status: CurveSamplingContractExecutionStatus) -> String {
        switch status {
        case .completed: "completed"
        case .partial(let reason): "partial.\(bounded(reason))"
        case .budgetExceeded(let limit): "budgetExceeded.\(bounded(limit))"
        case .cancelled: "cancelled"
        case .unsupported(let reason): "unsupported.\(bounded(reason))"
        case .evaluationFailure(let reason): "evaluationFailure.\(bounded(reason))"
        }
    }

    private static func factCount(_ result: CurveSamplingContractResult) -> Int {
        result.coverage.branches.reduce(0) { $0 + $1.dispositions.count }
            + result.evidence.count + result.diagnostics.count + result.assessments.count
    }

    private static func findings(from result: CurveSamplingContractResult) -> [PlaneSamplingInspectionFinding] {
        var rawFindings: [PlaneSamplingInspectionFinding] = result.diagnostics.compactMap { diagnostic in
            guard let parameter = diagnostic.parameter else { return nil }
            let title: String
            switch diagnostic.kind {
            case .undefined, .conditionUndefined: title = "未定义"
            case .pointEvaluationIndeterminate: title = "点态数值不确定"
            case .unsupported: title = "不支持"
            case .evaluationFailure, .nonFiniteValue: title = "评价失败"
            case .conditionNotSatisfied: return nil
            case .conditionUnknown: title = "条件未知"
            case .connectionOmittedAtMaximumDepth: title = "连接未确认"
            }
            return PlaneSamplingInspectionFinding(id: 0, title: title,
                detail: "参数 = \(parameter)：\(String(describing: diagnostic.kind))",
                location: .point(parameter: parameter))
        }
        for branch in result.coverage.branches {
            for (index, disposition) in branch.dispositions.enumerated() {
                guard let atom = try? branch.partition.atom(at: index) else { continue }
                let title: String?
                switch disposition {
                case .covered, .excluded: title = nil
                case .knownUndefined: title = "已知未定义区域"
                case .unknown: title = "覆盖状态未知"
                case .unexecuted: title = "尚未执行区域"
                }
                guard let title else { continue }
                switch atom {
                case .point(let parameter):
                    rawFindings.append(.init(id: 0, title: title, detail: "参数 = \(parameter)", location: .point(parameter: parameter)))
                case .openSpan(let lower, let upper):
                    rawFindings.append(.init(id: 0, title: title, detail: "区间 (\(lower), \(upper))", location: .interval(lower: lower, upper: upper)))
                }
            }
        }
        return rawFindings.enumerated().map { indexedFinding in
            PlaneSamplingInspectionFinding(
                id: indexedFinding.offset,
                title: indexedFinding.element.title,
                detail: indexedFinding.element.detail,
                location: indexedFinding.element.location
            )
        }
    }

    private static func records(
        for result: CurveSamplingContractResult,
        context: PluginCallContext,
        generationID: UUID?
    ) -> [SamplingInspectionLogRecord] {
        var output: [SamplingInspectionLogRecord] = []
        for branch in result.coverage.branches {
            for (index, disposition) in branch.dispositions.enumerated() {
                guard let atom = try? branch.partition.atom(at: index) else { continue }
                let state = String(describing: disposition)
                switch atom {
                case .point(let parameter):
                    output.append(record(context: context, kind: "coveragePoint", generationID: generationID,
                                         parameter: parameter, outcome: state))
                case .openSpan(let lower, let upper):
                    output.append(record(context: context, kind: "coverageSpan", generationID: generationID,
                                         outcome: state, lower: lower, upper: upper))
                }
            }
        }
        output += result.evidence.map {
            record(context: context, kind: "qualityEvidence", generationID: generationID,
                   outcome: "\(String(describing: $0.strength)): \($0.method)", deviation: $0.observedValue,
                   decision: String(describing: $0.metric))
        }
        output += result.diagnostics.map {
            record(context: context, kind: "samplingDiagnostic", generationID: generationID,
                   parameter: $0.parameter, outcome: String(describing: $0.kind))
        }
        output += result.assessments.map {
            record(context: context, kind: "qualityAssessment", generationID: generationID,
                   outcome: "\(String(describing: $0.state)): \($0.reasons.map(String.init(describing:)).sorted().joined(separator: ","))")
        }
        return output
    }

    private static func samplingPlan(
        ticket: PlaneFunctionSamplingTicket,
        result: CurveSamplingContractResult
    ) -> SamplingInspectionLogPlan {
        let request = ticket.request
        let provenance = result.provenance
        return SamplingInspectionLogPlan(
            algorithmIdentifier: provenance.algorithmIdentifier,
            algorithmVersion: provenance.algorithmVersion,
            evaluatorRevision: provenance.evaluator.revision,
            evaluatorMethod: provenance.evaluator.method,
            quality: provenance.quality.rawValue,
            connectionEvidence: provenance.connectionMethod,
            domainLowerBound: request.domain.lowerBound,
            domainUpperBound: request.domain.upperBound,
            maximumInitialSamples: request.budget.maximumInitialSamples,
            maximumSubdivisions: request.budget.maximumSubdivisions,
            maximumEvaluations: request.budget.maximumEvaluations,
            maximumSubdivisionDepth: request.budget.maximumSubdivisionDepth
        )
    }

    private static func bounded(_ value: String, maximumCharacters: Int = 128) -> String {
        guard value.count > maximumCharacters else { return value }
        return String(value.prefix(maximumCharacters)) + "…[truncated]"
    }

    private static func record(
        context: PluginCallContext,
        kind: String,
        generationID: UUID? = nil,
        parameter: Double? = nil,
        sampleX: Double? = nil,
        sampleY: Double? = nil,
        outcome: String? = nil,
        lower: Double? = nil,
        midpoint: Double? = nil,
        upper: Double? = nil,
        deviation: Double? = nil,
        tolerance: Double? = nil,
        decision: String? = nil,
        status: String? = nil,
        evaluationCount: Int? = nil,
        refinementCount: Int? = nil,
        observationCount: Int? = nil,
        omittedObservationCount: Int? = nil,
        samplingPlan: SamplingInspectionLogPlan? = nil
    ) -> SamplingInspectionLogRecord {
        SamplingInspectionLogRecord(
            timestamp: ISO8601DateFormatter().string(from: Date()),
            sessionID: context.sessionID.uuidString,
            callID: context.callID.uuidString,
            kind: kind,
            generationID: generationID?.uuidString,
            parameter: parameter,
            sampleX: sampleX,
            sampleY: sampleY,
            outcome: outcome,
            lower: lower,
            midpoint: midpoint,
            upper: upper,
            deviation: deviation,
            tolerance: tolerance,
            decision: decision,
            status: status,
            evaluationCount: evaluationCount,
            refinementCount: refinementCount,
            observationCount: observationCount,
            omittedObservationCount: omittedObservationCount,
            samplingPlan: samplingPlan
        )
    }
}

@MainActor
final class PlaneSamplingInspectionPluginController: ObservableObject {
    typealias SamplingInspectionProvider = @MainActor @Sendable (Int) async -> PlaneSamplingInspectionSnapshot

    @Published private(set) var isEnabled = false
    @Published private(set) var isRunning = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var report: PlaneSamplingInspectionReport?
    @Published private(set) var externalPluginChoices: [PlaneSamplingExternalPluginChoice] = []
    @Published var selectedExternalPluginBundleIdentifier: String?
    @Published private(set) var isExternalInspectionRunning = false
    @Published private(set) var externalStatusMessage: String?
    @Published private(set) var installedWorkflowChoices: [PlaneInstalledWorkflowChoice] = []
    @Published var selectedWorkflowPackageIdentifier: String?
    @Published private(set) var isWorkflowRunning = false
    @Published private(set) var workflowStatusMessage: String?

    private let workspace: PlaneWorkspaceModel
    private let host = PluginHost()
    private let logWriter: SamplingInspectionLogWriter
    private let samplingInspectionProvider: SamplingInspectionProvider?
    private let packageLibrary: PluginPackageLibrary
    private let packageWorkflowSessions: PluginPackageWorkflowSessionRegistry
    private let installedWorkflowRuntime: PluginInstalledWorkflowRuntime
    private var activation: PluginActivation<PlaneSamplingInspectionEndpoint>?
    private var externalInspectionTask: Task<PlaneSamplingInspectionMarkerSet, any Error>?
    private var externalInspectionToken: UUID?

    init(
        workspace: PlaneWorkspaceModel,
        logURL: URL? = nil,
        samplingInspectionProvider: SamplingInspectionProvider? = nil,
        packageLibrary: PluginPackageLibrary? = nil,
        packageWorkflowSessions: PluginPackageWorkflowSessionRegistry? = nil,
        installedWorkflowRuntime: PluginInstalledWorkflowRuntime? = nil
    ) {
        self.workspace = workspace
        self.logWriter = SamplingInspectionLogWriter(url: logURL)
        self.samplingInspectionProvider = samplingInspectionProvider
        let runtimeServices = PluginRuntimeServices.shared
        self.packageLibrary = packageLibrary ?? runtimeServices.packageLibrary
        self.installedWorkflowRuntime = installedWorkflowRuntime ?? runtimeServices.installedWorkflowRuntime
        self.packageWorkflowSessions = packageWorkflowSessions
            ?? self.installedWorkflowRuntime.sessions
    }

    func enable() async {
        guard activation == nil, !isRunning else { return }
        let descriptor = PlaneSamplingInspectionEndpoint.pluginDescriptor
        let capabilityDescriptor = PlaneSamplingInspectionEndpoint.capabilityDescriptor
        let logCapabilityDescriptor = PlaneSamplingInspectionEndpoint.logCapabilityDescriptor
        let workspace = self.workspace
        let logWriter = self.logWriter
        let samplingInspectionProvider = self.samplingInspectionProvider
        do {
            let activation = try await host.activate(
                descriptor: descriptor,
                requiredCapabilities: [capabilityDescriptor, logCapabilityDescriptor],
                availableCapabilities: [capabilityDescriptor, logCapabilityDescriptor]
            ) { authority in
                let rawCapability = PluginCapability<PlaneSamplingInspectionRequest, PlaneSamplingInspectionSnapshot>(
                    descriptor: capabilityDescriptor
                ) { request, _ in
                    try Task.checkCancellation()
                    if let samplingInspectionProvider {
                        return await samplingInspectionProvider(request.maximumEvents)
                    }
                    return await workspace.inspectSelectedSampling(maximumEvents: request.maximumEvents)
                }
                let capability = await authority.bind(rawCapability)
                let rawLogCapability = PluginCapability<
                    SamplingInspectionLogAppendRequest,
                    SamplingInspectionLogAppendReceipt
                >(descriptor: logCapabilityDescriptor) { request, _ in
                    try await logWriter.append(request.records)
                }
                let logCapability = await authority.bind(rawLogCapability)
                return PlaneSamplingInspectionEndpoint(inspection: capability, appendLog: logCapability)
            }
            self.activation = activation
            isEnabled = true
            statusMessage = "插件已启用；采样记录写入应用日志。"
        } catch {
            statusMessage = "插件启用失败：\(error)"
        }
    }

    func disable() async {
        await cancelExternalInspection()
        let current = activation
        activation = nil
        isEnabled = false
        report = nil
        workspace.clearSamplingInspectionMarkers()
        if let current {
            await host.deactivate(sessionID: current.sessionID)
        }
        statusMessage = "插件已停用。"
    }

    func inspect() async {
        _ = await runSamplingInspection(maximumEvents: 4_096)
    }

    func logContentsForExport() async throws -> Data {
        try await logWriter.contentsForExport()
    }

    private func runSamplingInspection(maximumEvents: Int) async -> PlaneSamplingInspectionReport? {
        guard let activation, !isRunning else { return nil }
        isRunning = true
        report = nil
        statusMessage = "正在检查当前曲线…"
        let receipt = await activation.invoke(PlaneSamplingInspectionRequest(maximumEvents: maximumEvents))
        isRunning = false
        guard self.activation?.sessionID == receipt.sessionID else { return nil }
        switch receipt.outcome {
        case .completed(let report):
            self.report = report
            if let markerSet = report.markerSet {
                if !workspace.acceptSamplingInspectionMarkers(markerSet) {
                    statusMessage = "检查完成，但图表已变化，旧标记已丢弃。\(Self.logStatus(report))"
                } else {
                    statusMessage = "检查完成；\(report.findings.count) 个问题。\(Self.logStatus(report))"
                }
            } else {
                statusMessage = "检查完成；没有可关联到当前采样代的标记。\(Self.logStatus(report))"
            }
            return report
        case .rejected:
            statusMessage = "插件会话已结束，请重新启用。"
            return nil
        case .cancelled:
            statusMessage = "采样检查已取消。"
            return nil
        case .failed(let message):
            statusMessage = "采样检查失败：\(message)"
            return nil
        }
    }

    func refreshWorkflowPackages() async {
        do {
            let packages = try await packageLibrary.installedPackages()
            installedWorkflowChoices = packages.map {
                PlaneInstalledWorkflowChoice(
                    packageIdentifier: $0.manifest.plugin.identifier,
                    displayName: $0.manifest.plugin.displayName,
                    version: $0.manifest.plugin.version
                )
            }
            if !installedWorkflowChoices.contains(where: { $0.id == selectedWorkflowPackageIdentifier }) {
                selectedWorkflowPackageIdentifier = installedWorkflowChoices.first?.id
            }
        } catch {
            installedWorkflowChoices = []
            workflowStatusMessage = "读取已安装工作流失败：\(error.localizedDescription)"
        }
    }

    func runInstalledWorkflow() async {
        guard !isWorkflowRunning else { return }
        guard isEnabled else {
            workflowStatusMessage = "请先启用 Plane 采样能力。"
            return
        }
        guard let packageIdentifier = selectedWorkflowPackageIdentifier else {
            workflowStatusMessage = "没有可运行的已安装工作流。"
            return
        }

        isWorkflowRunning = true
        workflowStatusMessage = "正在校验信任并运行受限工作流…"
        defer { isWorkflowRunning = false }

        do {
            guard let preview = try await installedWorkflowRuntime.inspectInstalledPackage(
                identifier: packageIdentifier
            ) else {
                workflowStatusMessage = "插件包已从插件库移除，请刷新列表。"
                await refreshWorkflowPackages()
                return
            }
            guard case .trusted? = preview.trustResolution else {
                workflowStatusMessage = "此插件包尚未信任或身份已变化。请从 Plugins 页面打开该文件并确认身份。"
                return
            }
            guard let capabilityRequirement = preview.package.manifest.capabilityRequirements.first(where: {
                $0.capability == PlaneWorkflowSamplingCapability.operation
            }) else {
                workflowStatusMessage = "该工作流没有声明 Plane 采样检查能力。"
                return
            }

            let capabilityRequirementMode: PluginCapabilityDescriptor.Requirement
            switch capabilityRequirement.requirement {
            case .required:
                capabilityRequirementMode = .required
            case .optional:
                capabilityRequirementMode = .optional
            }

            let capabilityDescriptor = PluginCapabilityDescriptor(
                identifier: PlaneWorkflowSamplingCapability.operation.identifier,
                contractVersion: PlaneWorkflowSamplingCapability.operation.contractVersion,
                requirement: capabilityRequirementMode
            )
            let capability = PluginCapability<PlaneWorkflowSamplingRequest, PlaneWorkflowSamplingSummary>(
                descriptor: capabilityDescriptor
            ) { [weak self] request, _ in
                guard (1...4_096).contains(request.maximumEvents) else {
                    throw PlaneSamplingWorkflowRuntimeError.invalidRequest
                }
                guard let self,
                      let report = await self.runSamplingInspection(maximumEvents: request.maximumEvents) else {
                    throw PlaneSamplingWorkflowRuntimeError.samplingInspectionUnavailable
                }
                return PlaneWorkflowSamplingSummary(report: report)
            }
            let binding = try PluginWireCapabilityBinding(
                operation: PlaneWorkflowSamplingCapability.operation,
                capability: capability
            )
            let invocationID = UUID()
            let execution = try await installedWorkflowRuntime.executeInstalledPackage(
                identifier: packageIdentifier,
                expectedContentDigest: preview.candidate.workflowContentDigest,
                authorizedOperationIdentifiers: [PlaneWorkflowSamplingCapability.operation.identifier],
                capabilityBindings: [binding],
                invocationID: invocationID
            )
            if execution.status == .cancelled {
                _ = try? await logWriter.append([
                    Self.workflowLogRecord(
                        sessionID: execution.sessionID,
                        callID: execution.invocationID,
                        kind: "workflowCancelled",
                        outcome: packageIdentifier,
                        status: "cancelled"
                    )
                ])
            }
            switch execution.status {
            case .completed:
                let findings = installedSummaryFindingCount(execution.result)
                workflowStatusMessage = "工作流完成：\(execution.stepReceipts.count) 步，\(findings) 个问题；采样日志由 Plane 检查端点写入。"
            case .failed:
                workflowStatusMessage = "工作流失败：\(execution.failure?.message ?? "未知错误")"
            case .cancelled:
                workflowStatusMessage = "工作流已取消。"
            }
        } catch {
            workflowStatusMessage = "工作流失败：\(error.localizedDescription)"
        }
    }

    func refreshExternalPlugins() async {
        guard #available(macOS 26.0, *) else {
            externalPluginChoices = []
            selectedExternalPluginBundleIdentifier = nil
            externalStatusMessage = "第三方采样插件需要 macOS 26 或更新版本。"
            return
        }

        let host = PluginRuntimeServices.shared.extensionHost
        let identifiers = await host.activeExtensionBundleIdentifiers().sorted()
        var choices: [PlaneSamplingExternalPluginChoice] = []
        for identifier in identifiers {
            guard let session = await host.session(forExtensionBundleIdentifier: identifier) else { continue }
            let manifest = await session.pluginManifest
            guard manifest.operations.contains(PlaneSamplingExternalPluginContract.operation) else { continue }
            choices.append(PlaneSamplingExternalPluginChoice(
                bundleIdentifier: identifier,
                displayName: manifest.displayName
            ))
        }
        externalPluginChoices = choices
        if !choices.contains(where: { $0.bundleIdentifier == selectedExternalPluginBundleIdentifier }) {
            selectedExternalPluginBundleIdentifier = choices.first?.bundleIdentifier
        }
        externalStatusMessage = choices.isEmpty
            ? "没有已连接且声明 Plane 采样检查操作的插件。"
            : "已发现 \(choices.count) 个可用于 Plane 采样检查的连接插件。"
    }

    func inspectWithExternalPlugin() async {
        guard #available(macOS 26.0, *) else {
            externalStatusMessage = "第三方采样插件需要 macOS 26 或更新版本。"
            return
        }
        guard !isExternalInspectionRunning,
              let bundleIdentifier = selectedExternalPluginBundleIdentifier else {
            externalStatusMessage = "请选择一个已连接的 Plane 采样检查插件。"
            return
        }

        let token = UUID()
        externalInspectionToken = token
        isExternalInspectionRunning = true
        externalStatusMessage = "正在生成有界采样证据并调用外部插件…"
        defer {
            if externalInspectionToken == token {
                externalInspectionTask = nil
                externalInspectionToken = nil
                isExternalInspectionRunning = false
            }
        }

        do {
            let snapshot = await workspace.inspectSelectedSampling(
                maximumEvents: PlaneSamplingInspectionWireRequest.maximumObservationCount
            )
            guard externalInspectionToken == token else { return }

            let host = PluginRuntimeServices.shared.extensionHost
            guard let session = await host.session(forExtensionBundleIdentifier: bundleIdentifier) else {
                externalStatusMessage = "插件会话已断开，请刷新连接列表。"
                return
            }
            let adapter = try await PlaneSamplingExternalPluginAdapter(session: session)
            let task = Task { try await adapter.inspect(snapshot: snapshot) }
            externalInspectionTask = task
            let markerSet = try await task.value
            guard externalInspectionToken == token else { return }
            if workspace.acceptSamplingInspectionMarkers(markerSet) {
                externalStatusMessage = "外部插件返回 \(markerSet.markers.count) 个标记，Plane 已按当前曲线与视口依据接纳。"
            } else {
                externalStatusMessage = "外部插件已返回，但曲线或视口已变化；Plane 拒绝接纳旧标记。"
            }
        } catch {
            guard externalInspectionToken == token else { return }
            externalStatusMessage = "外部采样插件失败：\(String(describing: error))"
        }
    }

    private func cancelExternalInspection() async {
        let task = externalInspectionTask
        externalInspectionTask = nil
        externalInspectionToken = nil
        isExternalInspectionRunning = false
        task?.cancel()
        if let task { _ = try? await task.value }
    }

    private static func logStatus(_ report: PlaneSamplingInspectionReport) -> String {
        if let error = report.logError { return "日志写入失败：\(error)" }
        if report.truncatedLogByteCount > 0 {
            return "日志已写入，已轮转 \(report.truncatedLogByteCount) 字节旧内容。"
        }
        return "日志已写入。"
    }

    private func installedSummaryFindingCount(_ value: PluginJSONValue?) -> Int {
        guard case let .object(summary)? = value,
              case let .array(findings)? = summary["findings"] else { return 0 }
        return findings.count
    }

    private static func workflowLogRecord(
        sessionID: UUID,
        callID: UUID,
        kind: String,
        outcome: String,
        status: String
    ) -> SamplingInspectionLogRecord {
        SamplingInspectionLogRecord(
            timestamp: ISO8601DateFormatter().string(from: Date()),
            sessionID: sessionID.uuidString,
            callID: callID.uuidString,
            kind: kind,
            generationID: nil,
            parameter: nil,
            sampleX: nil,
            sampleY: nil,
            outcome: outcome,
            lower: nil,
            midpoint: nil,
            upper: nil,
            deviation: nil,
            tolerance: nil,
            decision: nil,
            status: status,
            evaluationCount: nil,
            refinementCount: nil,
            observationCount: nil,
            omittedObservationCount: nil,
            samplingPlan: nil
        )
    }
}

private enum PlaneSamplingWorkflowRuntimeError: Error {
    case invalidRequest
    case samplingInspectionUnavailable
}

struct PlaneSamplingInspectionPluginControl: View {
    @ObservedObject var controller: PlaneSamplingInspectionPluginController
    @State private var isPresented = false
    @State private var isPreparingLogExport = false
    @State private var logExportMessage: String?

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "waveform.path.ecg.rectangle")
        }
        .buttonStyle(.borderedProminent)
        .tint(controller.isEnabled ? .red : .accentColor)
        .help("采样检查插件")
        .accessibilityLabel("采样检查插件")
        .accessibilityIdentifier("plane-sampling-inspection-plugin")
        .popover(isPresented: $isPresented, arrowEdge: .top) {
            panel
                .frame(width: 340)
                .padding(16)
                .task {
                    await controller.refreshExternalPlugins()
                    await controller.refreshWorkflowPackages()
                }
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Plane 采样检查").font(.headline)
                    Text("通过 Plane 的采样能力检查当前已提交曲线。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if controller.isEnabled {
                    Button("停用") { Task { await controller.disable() } }
                        .accessibilityIdentifier("plane-sampling-inspection-disable")
                } else {
                    Button("启用") { Task { await controller.enable() } }
                        .accessibilityIdentifier("plane-sampling-inspection-enable")
                }
            }

            if controller.isEnabled {
                Button {
                    Task { await controller.inspect() }
                } label: {
                    if controller.isRunning {
                        Label("正在检查…", systemImage: "hourglass")
                    } else {
                        Label("检查当前曲线", systemImage: "magnifyingglass")
                    }
                }
                .disabled(controller.isRunning)
                .accessibilityIdentifier("plane-sampling-inspection-run")

                Divider()
                Text("已安装的 .emplugin 工作流")
                    .font(.subheadline.weight(.semibold))
                if controller.installedWorkflowChoices.isEmpty {
                    Text("还没有已安装工作流。请先在 Plugins 页面打开并安装 .emplugin 文件包。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Picker("工作流插件", selection: $controller.selectedWorkflowPackageIdentifier) {
                        ForEach(controller.installedWorkflowChoices) { plugin in
                            Text("\(plugin.displayName) · \(plugin.version)")
                                .tag(Optional(plugin.packageIdentifier))
                        }
                    }
                    .labelsHidden()
                    Button {
                        Task { await controller.runInstalledWorkflow() }
                    } label: {
                        if controller.isWorkflowRunning {
                            Label("正在运行工作流…", systemImage: "hourglass")
                        } else {
                            Label("运行已安装工作流", systemImage: "play.fill")
                        }
                    }
                    .disabled(controller.isWorkflowRunning || controller.isRunning)
                    .accessibilityIdentifier("plane-sampling-installed-workflow-run")
                    Text("点按运行会仅在本次运行中允许此工作流调用 Plane 采样检查能力。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("刷新已安装工作流") {
                    Task { await controller.refreshWorkflowPackages() }
                }
                .font(.caption)
            }

            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("已连接的第三方检查插件").font(.subheadline.weight(.semibold))
                if controller.externalPluginChoices.isEmpty {
                    Text(controller.externalStatusMessage ?? "没有可用插件。先在 Plugins 页面连接插件。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Picker("检查插件", selection: $controller.selectedExternalPluginBundleIdentifier) {
                        ForEach(controller.externalPluginChoices) { plugin in
                            Text(plugin.displayName).tag(Optional(plugin.bundleIdentifier))
                        }
                    }
                    .labelsHidden()
                    Button {
                        Task { await controller.inspectWithExternalPlugin() }
                    } label: {
                        if controller.isExternalInspectionRunning {
                            Label("正在调用外部插件…", systemImage: "hourglass")
                        } else {
                            Label("运行外部采样检查", systemImage: "arrow.up.forward.app")
                        }
                    }
                    .disabled(controller.isExternalInspectionRunning)
                    .accessibilityIdentifier("plane-sampling-external-plugin-run")
                }
                Button("刷新已连接插件") {
                    Task { await controller.refreshExternalPlugins() }
                }
                .font(.caption)
            }

            if let externalStatusMessage = controller.externalStatusMessage,
               !controller.externalPluginChoices.isEmpty {
                Text(externalStatusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Divider()
            Button {
                prepareLogExport()
            } label: {
                if isPreparingLogExport {
                    Label("正在准备日志…", systemImage: "hourglass")
                } else {
                    Label("导出诊断日志…", systemImage: "square.and.arrow.up")
                }
            }
            .disabled(isPreparingLogExport)
            .accessibilityIdentifier("plane-sampling-inspection-export-log")
            Text("选择日志副本的文件名和保存位置；eMathica 不会覆盖已有日志。")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let logExportMessage {
                Text(logExportMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            if let statusMessage = controller.statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            if let workflowStatusMessage = controller.workflowStatusMessage {
                Text(workflowStatusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            if let report = controller.report {
                Divider()
                HStack(spacing: 12) {
                    Label(report.samplingStatus, systemImage: "waveform.path")
                    Text("\(report.evaluationCount) 次评价")
                }
                .font(.caption)
                Text("记录 \(report.observationCount) 项；遗漏 \(report.omittedObservationCount) 项；细分 \(report.refinementCount) 次")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if report.findings.isEmpty {
                    Text("没有观察到采样失败点或受限区间。")
                        .font(.caption)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(report.findings.prefix(64)) { finding in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(finding.title).font(.caption.weight(.semibold))
                                    Text(finding.detail).font(.caption2).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if report.findings.count > 64 {
                                Text("另有 \(report.findings.count - 64) 项，请查看日志。")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxHeight: 180)
                }
                Text(report.logPath)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                if report.truncatedLogByteCount > 0 {
                    Text("日志容量达到上限，已轮转 \(report.truncatedLogByteCount) 字节旧内容。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("采样检查插件面板")
    }

    @MainActor
    private func prepareLogExport() {
        guard !isPreparingLogExport else { return }
        isPreparingLogExport = true
        logExportMessage = nil
        Task {
            do {
                let data = try await controller.logContentsForExport()
                presentLogExportSavePanel(for: data)
            } catch {
                logExportMessage = "读取诊断日志失败：\(error.localizedDescription)"
                isPreparingLogExport = false
            }
        }
    }

    @MainActor
    private func presentLogExportSavePanel(for data: Data) {
        let panel = NSSavePanel()
        panel.title = "导出采样检查日志"
        panel.message = "选择 .log 副本的文件名和保存位置。"
        panel.prompt = "导出"
        panel.allowedContentTypes = [.plainText]
        panel.allowsOtherFileTypes = true
        panel.canCreateDirectories = true
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let suffix = UUID().uuidString.prefix(8)
        panel.nameFieldStringValue = "PlaneSamplingInspection-\(formatter.string(from: Date()))-\(suffix).log"

        panel.begin { response in
            defer { isPreparingLogExport = false }
            guard response == .OK, let destinationURL = panel.url else { return }
            guard destinationURL.startAccessingSecurityScopedResource() else {
                logExportMessage = "无法访问所选位置，请重新选择一个可写入的位置。"
                return
            }
            defer { destinationURL.stopAccessingSecurityScopedResource() }
            do {
                try data.write(to: destinationURL, options: .atomic)
                logExportMessage = "已导出日志：\(destinationURL.path)"
            } catch {
                logExportMessage = "导出日志失败：\(error.localizedDescription)"
            }
        }
    }
}

private extension PlaneSamplingInspectionStart {
    var summary: String {
        switch self {
        case .sampled: "sampled"
        case .notStarted(let reason): "notStarted.\(String(describing: reason))"
        }
    }
}
