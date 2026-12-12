import Foundation
import PluginSystem
import PluginSystemPackage
import PluginSystemPackageStore
import PluginSystemPackageTrust
import PluginSystemTransport
import PluginSystemWorkflow
import PluginSystemWire

/// A host-side runner for an already installed, currently trusted workflow package.
/// The host passes only the typed capability bindings the user approved for this run.
@MainActor
public final class PluginInstalledWorkflowRuntime {
    private let importCoordinator: PluginPackageImportCoordinator
    private let executor: PluginWorkflowExecutor

    public let sessions: PluginPackageWorkflowSessionRegistry

    public init(
        importCoordinator: PluginPackageImportCoordinator,
        sessions: PluginPackageWorkflowSessionRegistry = PluginPackageWorkflowSessionRegistry(),
        executor: PluginWorkflowExecutor = PluginWorkflowExecutor()
    ) {
        self.importCoordinator = importCoordinator
        self.sessions = sessions
        self.executor = executor
    }

    /// Reads the current installed package and trust state for a host's review UI.
    public func inspectInstalledPackage(
        identifier packageIdentifier: String
    ) async throws -> PluginPackageImportPreview? {
        try await importCoordinator.inspectInstalled(packageIdentifier: packageIdentifier)
    }

    /// Revalidates the installed bytes and trust immediately before execution.
    /// `authorizedOperationIdentifiers` must come from this invocation's explicit user decision;
    /// `capabilityBindings` must contain only the corresponding host-approved Package adapters.
    public func executeInstalledPackage(
        identifier packageIdentifier: String,
        expectedContentDigest: String,
        authorizedOperationIdentifiers: Set<String>,
        capabilityBindings: [PluginWireCapabilityBinding],
        invocationID: UUID = UUID()
    ) async throws -> PluginWorkflowExecutionReport {
        let startIdentifier = try sessions.beginSessionStart(packageIdentifier: packageIdentifier)
        defer { sessions.finishSessionStart(startIdentifier) }

        try Task.checkCancellation()
        guard let preview = try await importCoordinator.inspectInstalled(
            packageIdentifier: packageIdentifier
        ) else {
            throw PluginInstalledWorkflowRuntimeError.packageNotInstalled(packageIdentifier)
        }
        try Task.checkCancellation()
        guard preview.candidate.packageIdentifier == packageIdentifier,
              preview.candidate.workflowContentDigest == expectedContentDigest else {
            throw PluginInstalledWorkflowRuntimeError.packageContentChanged(packageIdentifier)
        }
        guard case .trusted = preview.trustResolution else {
            throw PluginInstalledWorkflowRuntimeError.packageNotTrusted(packageIdentifier)
        }

        let declaredOperations = Set(preview.package.manifest.capabilityRequirements.map {
            $0.capability.identifier
        })
        guard authorizedOperationIdentifiers.isSubset(of: declaredOperations) else {
            throw PluginInstalledWorkflowRuntimeError.authorizationContainsUndeclaredOperation
        }
        let requiredOperations = Set(preview.package.manifest.capabilityRequirements.compactMap {
            requirement -> String? in
            guard requirement.requirement == .required else { return nil }
            return requirement.capability.identifier
        })
        guard requiredOperations.isSubset(of: authorizedOperationIdentifiers) else {
            throw PluginInstalledWorkflowRuntimeError.requiredCapabilitiesNotAuthorized(
                Array(requiredOperations.subtracting(authorizedOperationIdentifiers)).sorted()
            )
        }

        let boundOperations = capabilityBindings.map(\.operation.identifier)
        guard Set(boundOperations) == authorizedOperationIdentifiers,
              boundOperations.count == Set(boundOperations).count else {
            throw PluginInstalledWorkflowRuntimeError.bindingsDoNotMatchAuthorization
        }

        try Task.checkCancellation()
        let capabilityHost = try PluginWireCapabilityHost(capabilities: capabilityBindings)
        let client = try await capabilityHost.activateWorkflow(preview.package.wireManifest)
        let sessionIdentifier = client.sessionID
        let workflowTask = Task {
            await executor.execute(
                preview.package.workflow,
                using: client,
                invocationID: invocationID
            )
        }

        do {
            try await sessions.register(
                packageIdentifier: packageIdentifier,
                sessionIdentifier: sessionIdentifier,
                cancelAndClose: {
                    workflowTask.cancel()
                    _ = await capabilityHost.endSession(sessionID: sessionIdentifier)
                    _ = await workflowTask.value
                }
            )
        } catch {
            throw error
        }

        let report = await withTaskCancellationHandler {
            await workflowTask.value
        } onCancel: {
            workflowTask.cancel()
        }
        await sessions.remove(sessionIdentifier: sessionIdentifier)
        return report
    }
}

public enum PluginInstalledWorkflowRuntimeError: LocalizedError, Equatable, Sendable {
    case packageNotInstalled(String)
    case packageContentChanged(String)
    case packageNotTrusted(String)
    case authorizationContainsUndeclaredOperation
    case requiredCapabilitiesNotAuthorized([String])
    case bindingsDoNotMatchAuthorization

    public var errorDescription: String? {
        switch self {
        case let .packageNotInstalled(identifier):
            "插件 \(identifier) 尚未安装。"
        case let .packageContentChanged(identifier):
            "插件 \(identifier) 的已安装内容与本次授权时不同，请重新检查并确认。"
        case let .packageNotTrusted(identifier):
            "插件 \(identifier) 当前未受信任，不能运行。"
        case .authorizationContainsUndeclaredOperation:
            "本次授权包含插件未声明的 Package 能力。"
        case let .requiredCapabilitiesNotAuthorized(identifiers):
            "运行必需的 Package 能力尚未获准：\(identifiers.joined(separator: ", "))。"
        case .bindingsDoNotMatchAuthorization:
            "宿主提供的 Package 能力与本次明确授权范围不一致。"
        }
    }
}
