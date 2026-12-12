import Combine
import Foundation
import PluginSystem
import PluginSystemGitHub
import PluginSystemPackage
import PluginSystemPackageStore
import PluginSystemPackageTrust
import PluginSystemPackageRuntime
import PluginSystemTransport
import PluginSystemWire
import PluginSystemWorkflow
import SwiftUI
import UniformTypeIdentifiers

private extension UTType {
    static let eMathicaPluginPackage = UTType(
        exportedAs: "org.emathica.plugin-package-file",
        conformingTo: .json
    )
}

/// Once the user chooses a file, the host copies it into its own container while the
/// document-provider permission is active. Later preview, trust and install operations
/// therefore read the same private snapshot without reopening an external URL.
private struct AppOwnedPluginPackageResourceAccess: PluginPackageResourceAccessing {
    func startAccessing(_ url: URL) -> Bool { true }
    func stopAccessing(_ url: URL) {}
}

/// File-provider coordination belongs to the Apple host; PackageStore stays platform-neutral.
private struct CoordinatedPluginPackageImportFileCopier: PluginPackageImportFileCopying {
    func copyValidatedSingleFile(
        at sourceURL: URL,
        to destinationURL: URL,
        maximumFileSize: Int
    ) throws {
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(
            readingItemAt: sourceURL,
            options: [],
            error: &coordinationError
        ) { coordinatedURL in
            do {
                try PluginPackageImportFileStager.copyValidatedSingleFile(
                    at: coordinatedURL,
                    to: destinationURL,
                    maximumFileSize: maximumFileSize
                )
            } catch {
                copyError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
    }
}

/// A Feature supplies its typed adapter and host-owned consent text. The package can
/// request only the exact wire operation already bound by that Feature.
struct PluginWorkflowCapabilityOffer {
    let binding: PluginWireCapabilityBinding
    let displayName: String
    let authorizationDescription: String

    var operation: PluginWireOperationDescriptor { binding.operation }
}

#if DEBUG
private nonisolated struct PluginImportUITestRequest: Codable, Sendable {}

private nonisolated struct PluginImportUITestResponse: Codable, Sendable {
    let result: String
}
#endif

@MainActor
private final class PluginPackageImportModel: ObservableObject {
    enum TrustState: Equatable {
        case unavailable
        case untrusted
        case identityChanged
        case trusted
    }

    @Published var isShowingFileImporter = false
    @Published var isShowingTrustPrompt = false
    @Published private(set) var preview: PluginPackageImportPreview?
    @Published private(set) var installedPackages: [PluginPackage] = []
    @Published private(set) var trustState: TrustState = .unavailable
    @Published private(set) var isBusy = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var installedWorkflowPreview: PluginPackageImportPreview?
    @Published var selectedInstalledWorkflowIdentifier: String? {
        didSet {
            guard oldValue != selectedInstalledWorkflowIdentifier else { return }
            selectedOptionalWorkflowCapabilityIdentifiers = []
            workflowStatusMessage = nil
            workflowResultText = nil
            guard let identifier = selectedInstalledWorkflowIdentifier else {
                installedWorkflowPreview = nil
                return
            }
            Task { await inspectInstalledWorkflow(identifier: identifier) }
        }
    }
    @Published private(set) var selectedOptionalWorkflowCapabilityIdentifiers: Set<String> = []
    @Published var isShowingWorkflowAuthorization = false
    @Published private(set) var isWorkflowRunning = false
    @Published private(set) var workflowAuthorizationSummary = ""
    @Published private(set) var workflowStatusMessage: String?
    @Published private(set) var workflowResultText: String?

    private let packageLibrary: PluginPackageLibrary
    private let importCoordinator: PluginPackageImportCoordinator
    private let workflowRuntime: PluginInstalledWorkflowRuntime
    private let capabilityOffers: [PluginWorkflowCapabilityOffer]
    private let importFileStager: PluginPackageImportFileStager
    private let importStagingDirectory: URL
    private var stagedPackageURL: URL?
    private var isReplacingIdentity = false
    private var activeWorkflowTask: Task<Void, Never>?

    init(capabilityOffers: [PluginWorkflowCapabilityOffer]? = nil) {
        let supportDirectory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        let pluginDirectory = supportDirectory
            .appendingPathComponent("eMathica", isDirectory: true)
            .appendingPathComponent("Plugins", isDirectory: true)
        let importStagingDirectory = supportDirectory
            .appendingPathComponent("eMathica", isDirectory: true)
            .appendingPathComponent("PluginImports", isDirectory: true)
        #if DEBUG
        // UI-test setup must not be compiled into a Release host that can mutate
        // its installed-plugin directory or seed a test package from launch input.
        if ProcessInfo.processInfo.arguments.contains("-reset-plugin-import-store") {
            try? FileManager.default.removeItem(at: pluginDirectory)
        }
        if ProcessInfo.processInfo.arguments.contains("-seed-plugin-import-fixture"),
           let fixtureBase64 = ProcessInfo.processInfo.environment["EMATHICA_PLUGIN_IMPORT_UI_TEST_FIXTURE"],
           let fixtureData = Data(base64Encoded: fixtureBase64),
           let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            let destinationURL = documentsURL.appendingPathComponent("PluginImportUITest.emugin")
            try? FileManager.default.removeItem(at: destinationURL)
            try? fixtureData.write(to: destinationURL, options: .atomic)
        }
        #endif
        self.importStagingDirectory = importStagingDirectory
        importFileStager = PluginPackageImportFileStager(
            fileCopier: CoordinatedPluginPackageImportFileCopier()
        )
        self.capabilityOffers = capabilityOffers ?? Self.defaultCapabilityOffers()
        try? FileManager.default.removeItem(at: importStagingDirectory)

        let packageTrustStore = PluginPackageTrustStore(
            fileURL: pluginDirectory.appendingPathComponent("trusted-packages.json")
        )
        let resourceAccess = AppOwnedPluginPackageResourceAccess()
        let packageLibrary = PluginPackageLibrary(
            directoryURL: pluginDirectory.appendingPathComponent("Installed", isDirectory: true),
            signatureInspector: UnsignedPluginPackageSignatureInspector(),
            resourceAccess: resourceAccess
        )
        self.packageLibrary = packageLibrary
        let importCoordinator = PluginPackageImportCoordinator(
            trustStore: packageTrustStore,
            packageLibrary: packageLibrary,
            signatureInspector: UnsignedPluginPackageSignatureInspector(),
            resourceAccess: resourceAccess
        )
        self.importCoordinator = importCoordinator
        workflowRuntime = PluginInstalledWorkflowRuntime(
            importCoordinator: importCoordinator
        )
    }

    private static func defaultCapabilityOffers() -> [PluginWorkflowCapabilityOffer] {
        var offers = PluginMathCapabilityOffers.make()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-enable-plugin-workflow-ui-test-capability") {
            let identifier = "org.emathica.test.import-only"
            let operation = PluginWireOperationDescriptor(
                identifier: identifier,
                contractVersion: "1",
                requestFormatIdentifier: "application/json",
                responseFormatIdentifier: "application/json"
            )
            let capability = PluginCapability<PluginImportUITestRequest, PluginImportUITestResponse>(
                descriptor: PluginCapabilityDescriptor(
                    identifier: identifier,
                    contractVersion: "1",
                    requirement: .required
                )
            ) { _, _ in
                PluginImportUITestResponse(result: "test capability completed")
            }
            if let binding = try? PluginWireCapabilityBinding(operation: operation, capability: capability) {
                offers.append(PluginWorkflowCapabilityOffer(
                    binding: binding,
                    displayName: "UI 测试专用空操作",
                    authorizationDescription: "只返回固定测试文本，不读取公式、工作区、文件或网络数据。"
                ))
            }
        }
        #endif
        return offers
    }

    var trustActionTitle: String {
        guard let preview else { return "信任插件" }
        if trustState == .identityChanged { return "确认新身份并信任" }
        if preview.candidate.githubProvenance != nil { return "信任此 GitHub 来源" }
        return "仅信任当前文件"
    }

    var trustPromptTitle: String {
        trustState == .identityChanged ? "插件身份已变化" : "是否信任此插件？"
    }

    var trustPromptMessage: String {
        guard let preview else { return "" }
        let candidate = preview.candidate
        if let provenance = candidate.githubProvenance {
            return "GitHub 仓库：\(provenance.repositoryFullName)（账号 ID \(provenance.assetUploaderAccountID)）。文件摘要：\(provenance.sha256)。来源信息用于追溯，不表示安全背书。"
        }
        let source = preview.githubVerificationMessage.map { "GitHub 来源未核验：\($0)" }
            ?? "此包没有可核验的 GitHub Release 来源。"
        return "\(source)\n\n仅按当前文件 SHA-256 信任：\(candidate.workflowContentDigest)。内容改变后需要重新确认。"
    }

    var canRunSelectedInstalledWorkflow: Bool {
        guard !isBusy,
              !isWorkflowRunning,
              let preview = installedWorkflowPreview,
              isTrusted(preview) else { return false }
        return missingRequiredWorkflowCapabilities(in: preview).isEmpty
    }

    var missingRequiredWorkflowCapabilityIdentifiers: [String] {
        guard let preview = installedWorkflowPreview else { return [] }
        return missingRequiredWorkflowCapabilities(in: preview).map {
            "\($0.capability.identifier) · 契约 \($0.capability.contractVersion)"
        }
    }

    var installedWorkflowTrustMessage: String? {
        guard let preview = installedWorkflowPreview else { return nil }
        if isTrusted(preview) { return nil }
        if case .identityChanged? = preview.trustResolution {
            return "已安装包的身份或内容与当前信任记录不同。请重新导入并确认后再运行。"
        }
        return "该包当前未受信任或信任状态不可用，不能运行。"
    }

    func capabilityOffer(
        for requirement: PluginWireCapabilityRequirementDescriptor
    ) -> PluginWorkflowCapabilityOffer? {
        let matches = capabilityOffers.filter { $0.operation == requirement.capability }
        guard matches.count == 1 else { return nil }
        return matches[0]
    }

    func isOptionalCapabilitySelected(_ identifier: String) -> Bool {
        selectedOptionalWorkflowCapabilityIdentifiers.contains(identifier)
    }

    func setOptionalCapabilitySelected(_ identifier: String, selected: Bool) {
        guard let preview = installedWorkflowPreview,
              let requirement = preview.package.manifest.capabilityRequirements.first(where: {
                  $0.capability.identifier == identifier && $0.requirement == .optional
              }),
              capabilityOffer(for: requirement) != nil else { return }
        if selected {
            selectedOptionalWorkflowCapabilityIdentifiers.insert(identifier)
        } else {
            selectedOptionalWorkflowCapabilityIdentifiers.remove(identifier)
        }
    }

    func refreshInstalledWorkflows() async {
        do {
            try await reloadInstalledPackages()
            if selectedInstalledWorkflowIdentifier == nil {
                selectedInstalledWorkflowIdentifier = installedPackages.first?.manifest.plugin.identifier
            } else if let identifier = selectedInstalledWorkflowIdentifier {
                await inspectInstalledWorkflow(identifier: identifier)
            }
        } catch {
            workflowStatusMessage = "读取已安装工作流失败：\(error.localizedDescription)"
        }
    }

    func requestWorkflowRun() {
        guard canRunSelectedInstalledWorkflow,
              let preview = installedWorkflowPreview else { return }
        let requirements = preview.package.manifest.capabilityRequirements.filter { requirement in
            requirement.requirement == .required
                || selectedOptionalWorkflowCapabilityIdentifiers.contains(requirement.capability.identifier)
        }
        let grantLines = requirements.compactMap { requirement -> String? in
            guard let offer = capabilityOffer(for: requirement) else { return nil }
            return "• \(offer.displayName)：\(offer.authorizationDescription)\n  \(requirement.capability.identifier) · 契约 \(requirement.capability.contractVersion)"
        }
        workflowAuthorizationSummary = ([
            "插件：\(preview.package.manifest.plugin.displayName) · \(preview.package.manifest.plugin.version)",
            "内容 SHA-256：\(preview.candidate.workflowContentDigest)",
            "本次允许运行访问以下宿主能力："
        ] + grantLines + ["授权仅用于这一次运行；之后仍需重新确认。"]).joined(separator: "\n")
        isShowingWorkflowAuthorization = true
    }

    func runInstalledWorkflowOnce() {
        guard canRunSelectedInstalledWorkflow,
              let preview = installedWorkflowPreview,
              let identifier = selectedInstalledWorkflowIdentifier else { return }
        let requirements = preview.package.manifest.capabilityRequirements.filter { requirement in
            requirement.requirement == .required
                || selectedOptionalWorkflowCapabilityIdentifiers.contains(requirement.capability.identifier)
        }
        let offers = requirements.compactMap(capabilityOffer(for:))
        let authorizedIdentifiers = Set(offers.map { $0.operation.identifier })
        let bindings = offers.map(\.binding)
        guard offers.count == requirements.count,
              authorizedIdentifiers.count == bindings.count else {
            workflowStatusMessage = "宿主能力配置发生变化，请重新检查后再运行。"
            return
        }

        isShowingWorkflowAuthorization = false
        workflowStatusMessage = nil
        workflowResultText = nil
        isWorkflowRunning = true
        let expectedDigest = preview.candidate.workflowContentDigest
        let runtime = workflowRuntime
        activeWorkflowTask = Task { [weak self] in
            do {
                let report = try await runtime.executeInstalledPackage(
                    identifier: identifier,
                    expectedContentDigest: expectedDigest,
                    authorizedOperationIdentifiers: authorizedIdentifiers,
                    capabilityBindings: bindings
                )
                guard let self else { return }
                self.workflowStatusMessage = Self.executionSummary(report)
                self.workflowResultText = report.result.map(Self.jsonText)
            } catch {
                guard let self else { return }
                self.workflowStatusMessage = "工作流运行失败：\(error.localizedDescription)"
            }
            guard let self else { return }
            self.isWorkflowRunning = false
            self.activeWorkflowTask = nil
            await self.inspectInstalledWorkflow(identifier: identifier)
        }
    }

    func cancelWorkflow() {
        activeWorkflowTask?.cancel()
    }

    private func inspectInstalledWorkflow(identifier: String) async {
        do {
            let result = try await workflowRuntime.inspectInstalledPackage(identifier: identifier)
            guard selectedInstalledWorkflowIdentifier == identifier else { return }
            installedWorkflowPreview = result
            if result == nil {
                workflowStatusMessage = "该插件已从宿主管理的插件库中移除。"
            }
        } catch {
            guard selectedInstalledWorkflowIdentifier == identifier else { return }
            installedWorkflowPreview = nil
            workflowStatusMessage = "重新检查已安装工作流失败：\(error.localizedDescription)"
        }
    }

    private func missingRequiredWorkflowCapabilities(
        in preview: PluginPackageImportPreview
    ) -> [PluginWireCapabilityRequirementDescriptor] {
        preview.package.manifest.capabilityRequirements.filter {
            $0.requirement == .required && capabilityOffer(for: $0) == nil
        }
    }

    private func isTrusted(_ preview: PluginPackageImportPreview) -> Bool {
        guard let resolution = preview.trustResolution,
              case .trusted = resolution else { return false }
        return true
    }

    private static func executionSummary(_ report: PluginWorkflowExecutionReport) -> String {
        let succeeded = report.stepReceipts.filter { $0.status == .succeeded }.count
        var lines = [
            "工作流\(report.status.rawValue)：完成 \(succeeded)/\(report.stepReceipts.count) 步，载荷 \(report.totalPayloadByteCount) 字节。",
            "会话 \(report.sessionID.uuidString) · 调用 \(report.invocationID.uuidString)"
        ]
        for receipt in report.stepReceipts {
            let detail = receipt.failure.map { " · \($0)" } ?? ""
            lines.append("\(receipt.stepIdentifier) / \(receipt.operationIdentifier)：\(receipt.status.rawValue)\(detail)")
        }
        if let failure = report.failure {
            lines.append("\(failure.code.rawValue)：\(failure.message)")
        }
        return lines.joined(separator: "\n")
    }

    private static func jsonText(_ value: PluginJSONValue) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value),
              let text = String(data: data, encoding: .utf8) else { return "无法显示工作流结果。" }
        return text
    }

    func inspect(_ url: URL) async {
        isBusy = true
        statusMessage = nil
        do {
            let documentsURL = FileManager.default.urls(
                for: .documentDirectory,
                in: .userDomainMask
            ).first
            let stagedURL = try importFileStager.stage(
                url,
                in: importStagingDirectory,
                allowingUnscopedAccessWithin: documentsURL
            )
            if let previousURL = stagedPackageURL {
                try? FileManager.default.removeItem(at: previousURL)
            }
            stagedPackageURL = stagedURL

            let result = try await importCoordinator.inspect(stagedURL)
            preview = result
            if let trustStoreErrorMessage = result.trustStoreErrorMessage {
                trustState = .unavailable
                statusMessage = "信任记录不可用：\(trustStoreErrorMessage)"
            } else {
                switch result.trustResolution {
                case .some(.trusted):
                    trustState = .trusted
                case .some(.untrusted):
                    trustState = .untrusted
                    isReplacingIdentity = false
                case .some(.identityChanged):
                    trustState = .identityChanged
                    isReplacingIdentity = true
                case .none:
                    trustState = .unavailable
                }
            }
            if let message = result.githubVerificationMessage {
                statusMessage = "GitHub 来源未核验：\(message)"
            }
            if let message = result.packageLibraryMessage {
                statusMessage = message
            }
            if let message = result.trustHistoryMessage {
                statusMessage = message
            }
            try await reloadInstalledPackages()
        } catch {
            if let stagedPackageURL {
                try? FileManager.default.removeItem(at: stagedPackageURL)
                self.stagedPackageURL = nil
            }
            preview = nil
            trustState = .unavailable
            statusMessage = "无法打开插件包：\(error.localizedDescription)"
        }
        isBusy = false

        guard trustState == .untrusted || trustState == .identityChanged,
              let packageIdentifier = preview?.candidate.packageIdentifier,
              let contentDigest = preview?.candidate.workflowContentDigest
        else { return }

        // Let the file-importer dismissal and preview update commit before presenting
        // the trust decision. Presenting both from the import callback can be dropped.
        await Task.yield()
        await Task.yield()
        guard !Task.isCancelled,
              preview?.candidate.packageIdentifier == packageIdentifier,
              preview?.candidate.workflowContentDigest == contentDigest,
              trustState == .untrusted || trustState == .identityChanged
        else { return }
        isShowingTrustPrompt = true
    }

    func confirmTrust() async {
        guard let preview else { return }
        isBusy = true
        do {
            _ = try await workflowRuntime.sessions.withPackageSessionsEnded(
                for: preview.candidate.packageIdentifier
            ) {
                try await importCoordinator.trust(preview, replacingIdentity: isReplacingIdentity)
            }
            trustState = .trusted
            statusMessage = "已保存信任记录。信任不会自动授予 Package 能力。"
            if selectedInstalledWorkflowIdentifier == preview.candidate.packageIdentifier {
                await inspectInstalledWorkflow(identifier: preview.candidate.packageIdentifier)
            }
        } catch {
            statusMessage = "保存信任失败：\(error.localizedDescription)"
        }
        isBusy = false
    }

    func revokeTrust() async {
        guard let packageIdentifier = preview?.candidate.packageIdentifier else { return }
        isBusy = true
        do {
            _ = try await workflowRuntime.sessions.withPackageSessionsEnded(for: packageIdentifier) {
                try await importCoordinator.revoke(packageIdentifier: packageIdentifier)
            }
            trustState = .untrusted
            statusMessage = "已撤销此插件的信任。"
            if selectedInstalledWorkflowIdentifier == packageIdentifier {
                await inspectInstalledWorkflow(identifier: packageIdentifier)
            }
        } catch {
            statusMessage = "撤销信任失败：\(error.localizedDescription)"
        }
        isBusy = false
    }

    func install() async {
        guard let preview, trustState == .trusted else { return }
        isBusy = true
        do {
            _ = try await workflowRuntime.sessions.withPackageSessionsEnded(
                for: preview.candidate.packageIdentifier
            ) {
                try await importCoordinator.install(preview)
            }
            try await reloadInstalledPackages()
            selectedInstalledWorkflowIdentifier = preview.candidate.packageIdentifier
            statusMessage = "插件已安装。运行前还需单独确认本次所需的 Package 能力。"
            await inspectInstalledWorkflow(identifier: preview.candidate.packageIdentifier)
        } catch {
            statusMessage = "安装失败：\(error.localizedDescription)"
        }
        isBusy = false
    }

    private func reloadInstalledPackages() async throws {
        installedPackages = try await packageLibrary.installedPackages()
    }

}

struct PluginPackageImportView: View {
    @StateObject private var model: PluginPackageImportModel
    @Environment(\.scenePhase) private var scenePhase

    init(capabilityOffers: [PluginWorkflowCapabilityOffer]? = nil) {
        _model = StateObject(wrappedValue: PluginPackageImportModel(capabilityOffers: capabilityOffers))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("直接从“文件”选择 .emugin 插件包。eMathica 会先静态检查，再显示来源和信任状态。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button {
                        model.isShowingFileImporter = true
                    } label: {
                        Label("导入插件包…", systemImage: "square.and.arrow.down")
                    }
                    .accessibilityIdentifier("plugin-package-import-button")
                    .disabled(model.isBusy)
                }

                if model.isBusy {
                    Section { ProgressView("正在处理插件包…") }
                }

                if let preview = model.preview {
                    packageSection(preview)
                    trustSection(preview)
                    installSection(preview)
                }

                if !model.installedPackages.isEmpty {
                    Section("已安装插件") {
                        ForEach(model.installedPackages, id: \.manifest.plugin.identifier) { package in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(package.manifest.plugin.displayName)
                                Text("版本 \(package.manifest.plugin.version) · \(package.manifest.plugin.identifier)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    workflowSection
                }

                if let statusMessage = model.statusMessage {
                    Section("状态") {
                        Text(statusMessage)
                            .font(.callout)
                            .textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("eMathica Plugins")
            .task {
                await model.refreshInstalledWorkflows()
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-inspect-plugin-import-fixture-directly"),
                   let documentsURL = FileManager.default.urls(
                       for: .documentDirectory,
                       in: .userDomainMask
                   ).first {
                    await model.inspect(
                        documentsURL.appendingPathComponent("PluginImportUITest.emugin")
                    )
                }
                #endif
            }
            .onDisappear { model.cancelWorkflow() }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { model.cancelWorkflow() }
            }
            .fileImporter(
                isPresented: $model.isShowingFileImporter,
                allowedContentTypes: [.eMathicaPluginPackage],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case let .success(urls):
                    guard let url = urls.first else { return }
                    Task { await model.inspect(url) }
                case let .failure(error):
                    model.isShowingTrustPrompt = false
                    // The picker error is displayed in the same status area as package errors.
                    Task { await model.reportPickerFailure(error) }
                }
            }
            .confirmationDialog(
                model.trustPromptTitle,
                isPresented: $model.isShowingTrustPrompt,
                titleVisibility: .visible
            ) {
                Button(model.trustActionTitle) {
                    Task { await model.confirmTrust() }
                }
                Button("暂不信任") {
                    model.isShowingTrustPrompt = false
                }
            } message: {
                Text(model.trustPromptMessage)
            }
            .confirmationDialog(
                "允许本次工作流使用宿主能力？",
                isPresented: $model.isShowingWorkflowAuthorization,
                titleVisibility: .visible
            ) {
                Button("仅本次允许运行") {
                    model.runInstalledWorkflowOnce()
                }
                .accessibilityIdentifier("plugin-workflow-run-confirm")
                Button("取消", role: .cancel) {}
            } message: {
                Text(model.workflowAuthorizationSummary)
            }
        }
    }

    @ViewBuilder
    private var workflowSection: some View {
        Section("运行已安装工作流") {
            Picker("工作流插件", selection: $model.selectedInstalledWorkflowIdentifier) {
                Text("选择已安装插件").tag(String?.none)
                ForEach(model.installedPackages, id: \.manifest.plugin.identifier) { package in
                    Text("\(package.manifest.plugin.displayName) · \(package.manifest.plugin.version)")
                        .tag(Optional(package.manifest.plugin.identifier))
                }
            }
            .accessibilityIdentifier("plugin-workflow-installed-picker")

            if let preview = model.installedWorkflowPreview {
                LabeledContent("已安装内容 SHA-256", value: preview.candidate.workflowContentDigest)
                    .textSelection(.enabled)

                if let trustMessage = model.installedWorkflowTrustMessage {
                    Label(trustMessage, systemImage: "exclamationmark.shield")
                        .foregroundStyle(.orange)
                } else {
                    Label("已安装包当前受信任", systemImage: "checkmark.shield.fill")
                        .foregroundStyle(.green)
                }

                if !preview.package.manifest.capabilityRequirements.isEmpty {
                    Text("此工作流声明的宿主能力")
                        .font(.subheadline.weight(.semibold))
                    ForEach(preview.package.manifest.capabilityRequirements, id: \.capability.identifier) { requirement in
                        if requirement.requirement == .required {
                            if let offer = model.capabilityOffer(for: requirement) {
                                capabilityRow(offer, requirement: requirement, label: "必需")
                            } else {
                                Label(
                                    "宿主尚未提供必需能力：\(requirement.capability.identifier) · 契约 \(requirement.capability.contractVersion)",
                                    systemImage: "xmark.circle"
                                )
                                .foregroundStyle(.orange)
                            }
                        } else if let offer = model.capabilityOffer(for: requirement) {
                            Toggle(
                                isOn: Binding(
                                    get: { model.isOptionalCapabilitySelected(requirement.capability.identifier) },
                                    set: { model.setOptionalCapabilitySelected(requirement.capability.identifier, selected: $0) }
                                )
                            ) {
                                capabilityRow(offer, requirement: requirement, label: "可选")
                            }
                        } else {
                            capabilityRow(nil, requirement: requirement, label: "可选；未接入")
                        }
                    }
                } else {
                    Text("该工作流没有声明宿主 Package 能力。")
                        .foregroundStyle(.secondary)
                }

                Button {
                    model.requestWorkflowRun()
                } label: {
                    if model.isWorkflowRunning {
                        Label("正在运行工作流…", systemImage: "hourglass")
                    } else {
                        Label("运行工作流…", systemImage: "play.fill")
                    }
                }
                .accessibilityIdentifier("plugin-workflow-run-button")
                .disabled(!model.canRunSelectedInstalledWorkflow)

                if model.isWorkflowRunning {
                    Button("取消运行", role: .cancel) { model.cancelWorkflow() }
                        .accessibilityIdentifier("plugin-workflow-cancel-button")
                }

                if let workflowStatusMessage = model.workflowStatusMessage {
                    Text(workflowStatusMessage)
                        .font(.callout)
                        .accessibilityIdentifier("plugin-workflow-run-status")
                        .textSelection(.enabled)
                }
                if let workflowResultText = model.workflowResultText {
                    Text(workflowResultText)
                        .font(.system(.caption, design: .monospaced))
                        .accessibilityIdentifier("plugin-workflow-run-result")
                        .textSelection(.enabled)
                }
            } else {
                Text("选择一个已安装插件后，eMathica 会重新核对当前信任和包摘要。")
                    .foregroundStyle(.secondary)
            }
            Text("每次运行都需单独确认能力。宿主只会注入对应 Feature 提供的类型化 Package 接口；本授权不保存为后续运行权限。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func capabilityRow(
        _ offer: PluginWorkflowCapabilityOffer?,
        requirement: PluginWireCapabilityRequirementDescriptor,
        label: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(offer?.displayName ?? label)
                .font(.body)
            if let offer {
                Text(offer.authorizationDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("\(requirement.capability.identifier) · 契约 \(requirement.capability.contractVersion) · \(label)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func packageSection(_ preview: PluginPackageImportPreview) -> some View {
        Section("插件信息") {
            LabeledContent("名称", value: preview.package.manifest.plugin.displayName)
            LabeledContent("版本", value: preview.package.manifest.plugin.version)
            LabeledContent("插件 ID", value: preview.candidate.packageIdentifier)
                .textSelection(.enabled)
            Text(preview.package.manifest.plugin.summary.isEmpty ? "没有说明。" : preview.package.manifest.plugin.summary)
            LabeledContent("SHA-256", value: preview.candidate.workflowContentDigest)
                .textSelection(.enabled)
            if let provenance = preview.candidate.githubProvenance {
                LabeledContent("GitHub 仓库", value: provenance.repositoryFullName)
                LabeledContent("附件上传账号", value: "\(provenance.assetUploaderLogin)（ID \(provenance.assetUploaderAccountID)）")
            } else if let githubMessage = preview.githubVerificationMessage {
                Label("GitHub 来源未验证", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                Text(githubMessage).font(.caption).foregroundStyle(.secondary)
            }
            Text("预览只检查声明数据，不执行工作流。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func trustSection(_ preview: PluginPackageImportPreview) -> some View {
        Section("信任") {
            switch model.trustState {
            case .trusted:
                Label("此插件已信任", systemImage: "checkmark.shield.fill")
                    .foregroundStyle(.green)
                Button("撤销信任", role: .destructive) {
                    Task { await model.revokeTrust() }
                }
            case .untrusted:
                Text("未信任。你可以选择只信任当前文件摘要。")
                    .foregroundStyle(.secondary)
                Button("仅信任当前文件…") {
                    model.isShowingTrustPrompt = true
                }
            case .identityChanged:
                Label("与此前已信任的身份或内容不同", systemImage: "exclamationmark.shield")
                    .foregroundStyle(.orange)
                Button("确认新身份并信任…") {
                    model.isShowingTrustPrompt = true
                }
            case .unavailable:
                Text(preview.trustStoreErrorMessage ?? "信任状态不可用，不能安装。")
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func installSection(_ preview: PluginPackageImportPreview) -> some View {
        let installedVersion = model.installedPackages.first {
            $0.manifest.plugin.identifier == preview.candidate.packageIdentifier
        }?.manifest.plugin.version ?? preview.installedVersion
        Section("插件库") {
            if let installedVersion {
                Text("当前已安装版本：\(installedVersion)")
            } else {
                Text("尚未安装")
                    .foregroundStyle(.secondary)
            }
            Button(installedVersion == nil ? "安装插件…" : "更新插件…") {
                Task { await model.install() }
            }
            .disabled(model.isBusy || model.trustState != .trusted)
            Text("信任和安装不会自动授予插件请求的 Package 能力。每次运行前仍需单独确认本次调用的宿主操作。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private extension PluginPackageImportModel {
    func reportPickerFailure(_ error: Error) async {
        statusMessage = "文件选择失败：\(error.localizedDescription)"
    }
}
