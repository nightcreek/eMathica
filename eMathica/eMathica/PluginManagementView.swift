import AppKit
import Combine
import ExtensionKit
import ExtensionFoundation
import Observation
import PluginSystemMacOS
import PluginSystemPackage
import PluginSystemWire
import SwiftUI
import UniformTypeIdentifiers

@available(macOS 26.0, *)
extension AppExtensionPoint {
    @Definition
    static var eMathicaPlugin: AppExtensionPoint {
        Name("Plugin")
        Scope(restriction: .none)
    }
}

struct PluginManagementView: View {
    private enum TrustPrompt {
        case firstTrust(PluginProviderExtensionCandidate, connectAfterTrust: Bool)
        case identityChanged(
            PluginProviderExtensionCandidate,
            previousRecord: PluginProviderTrustRecord,
            connectAfterTrust: Bool
        )

        var candidate: PluginProviderExtensionCandidate {
            switch self {
            case let .firstTrust(candidate, _), let .identityChanged(candidate, _, _): candidate
            }
        }

        var connectAfterTrust: Bool {
            switch self {
            case let .firstTrust(_, shouldConnect), let .identityChanged(_, _, shouldConnect): shouldConnect
            }
        }

        var isIdentityChange: Bool {
            if case .identityChanged = self { return true }
            return false
        }

        var message: String {
            let candidate = candidate
            let pluginIdentity = "Team ID：\(candidate.plugin.teamIdentifier) · 签名标识：\(candidate.plugin.signingIdentifier) · 扩展 ID：\(candidate.plugin.bundleIdentifier) · 扩展点：\(candidate.extensionPointIdentifier)"
            let providerIdentity = "Provider App：\(candidate.provider.bundleIdentifier)（\(candidate.provider.teamIdentifier)）"
            if isIdentityChange {
                guard case let .identityChanged(_, previousRecord, _) = self else { return "插件身份与已保存记录不同。" }
                let previousPluginIdentity = "Team ID：\(previousRecord.plugin.teamIdentifier) · 签名标识：\(previousRecord.plugin.signingIdentifier) · 扩展 ID：\(previousRecord.plugin.bundleIdentifier) · 扩展点：\(previousRecord.extensionPointIdentifier)"
                let previousProviderIdentity = "Provider App：\(previousRecord.provider.bundleIdentifier)（\(previousRecord.provider.teamIdentifier)）"
                return "\(candidate.displayName) 的身份与已保存记录不同。已保存：\(previousPluginIdentity)；\(previousProviderIdentity)。新身份：\(pluginIdentity)；\(providerIdentity)。eMathica 不会自动判断插件是否安全，是否信任由你决定。确认后会替换原信任记录\(connectAfterTrust ? "并尝试连接" : "")。"
            }
            return "\(candidate.displayName) 尚无 eMathica 信任记录。签名身份已验证：\(pluginIdentity)；\(providerIdentity)。签名验证只说明发布者身份，eMathica 不会自动判断插件是否安全，是否信任由你决定。信任只允许 eMathica 尝试建立当前已接入的插件会话能力，不会自动授予其他 Package 数据能力；macOS 的系统批准仍单独管理。\(connectAfterTrust ? "确认后会保存信任并尝试连接。" : "")"
        }
    }

    @StateObject private var model = PluginManagementModel()
    @State private var pendingTrustPrompt: TrustPrompt?
    @State private var packageToPreview: PluginPackageOpenRequest?
    @State private var isShowingSystemExtensionBrowser = false

    var body: some View {
        List {
            Section("受限工作流插件包") {
                Label("新版单文件插件使用 .emugin；旧版 .emplugin 单文件和目录包仍可导入。打开后会检查工作流和来源，再显示插件信息。", systemImage: "doc.zipper")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text("首版工作流只组合已声明的类型化 Package 接口；没有脚本或原生代码。信任、能力授权和执行分别控制。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("第三方插件") {
                if #available(macOS 26.0, *) {
                    Label("使用系统工具栏的“选择 Provider App”按钮添加插件。", systemImage: "puzzlepiece.extension")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    if model.isInspecting {
                        ProgressView("正在验签并检查扩展…")
                            .accessibilityIdentifier("plugin-provider-inspection-progress")
                    }

                    if let message = model.statusMessage {
                        Text(message)
                            .font(.callout)
                            .foregroundStyle(model.hasError ? .red : .secondary)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("plugin-provider-inspection-status")
                    }

                    Text(model.monitorSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("扩展安装、系统批准和启用状态由 macOS 管理。此系统界面会列出与 eMathica 扩展点关联的扩展；在系统界面作出更改后，eMathica 会重新读取可用状态。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("打开 macOS 扩展管理…") {
                        isShowingSystemExtensionBrowser = true
                    }
                    .accessibilityIdentifier("plugin-system-extension-browser")
                    Button("刷新系统状态") {
                        Task { await model.reloadTrustAndSystemState() }
                    }

                    if !model.candidates.isEmpty {
                        ForEach(model.candidates) { candidate in
                            candidateRow(candidate)
                        }
                    } else if !model.isInspecting && !model.hasInspectedProviderApp {
                        ContentUnavailableView(
                            "尚未选择 Provider App",
                            systemImage: "puzzlepiece.extension",
                            description: Text("选择一个 Provider App 后，eMathica 会验证签名并列出实现 eMathica 插件扩展点的扩展。")
                        )
                    } else if !model.isInspecting {
                        Text("所选 Provider App 没有实现 eMathica 插件扩展点。")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ContentUnavailableView(
                        "需要 macOS 26",
                        systemImage: "puzzlepiece.extension",
                        description: Text("第三方 ExtensionKit 插件管理需要 macOS 26 或更新版本。内置插件与 eMathica 的其他功能仍可在 macOS 14 或更新版本运行。")
                    )
                }
            }

            Section("eMathica 信任记录") {
                if model.trustedRecords.isEmpty {
                    Text("尚无已信任插件。")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.trustedRecords) { record in
                        trustedRecordRow(record)
                    }
                }
            }

            Section {
                Text("eMathica 信任只允许本应用尝试建立插件会话。通用会话仅交换插件 manifest，不会自动授予工作区或 Package 数据能力；具体功能由 Feature 适配器逐项提供。macOS 独立管理扩展的安装、启用和系统批准状态；移除 eMathica 信任不会卸载扩展，也不会改变 macOS 的批准设置。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Plugins")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    chooseWorkflowPackage()
                } label: {
                    Label("打开插件包…", systemImage: "doc.badge.gearshape")
                }
                .accessibilityIdentifier("plugin-package-open")
            }
            if #available(macOS 26.0, *) {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        chooseProviderApp()
                    } label: {
                        Label("选择 Provider App…", systemImage: "plus")
                    }
                    .accessibilityLabel("选择 Provider App")
                    .accessibilityIdentifier("plugin-provider-app-picker")
                    .disabled(model.isInspecting)
                }
            }
        }
        .task {
            await model.reloadTrustAndSystemState()
            if #available(macOS 26.0, *) {
                await model.observeSystemStateChanges()
            }
        }
        .task {
            if #available(macOS 26.0, *) {
                await model.observeRuntimeSessionChanges()
            }
        }
        .sheet(item: $packageToPreview) { request in
            PluginPackagePreviewView(packageURL: request.url)
        }
        .sheet(
            isPresented: $isShowingSystemExtensionBrowser,
            onDismiss: {
                Task { await model.reloadTrustAndSystemState() }
            }
        ) {
            if #available(macOS 26.0, *) {
                SystemAppExtensionBrowser()
                    .frame(minWidth: 560, minHeight: 420)
            } else {
                ContentUnavailableView(
                    "需要 macOS 26",
                    systemImage: "puzzlepiece.extension",
                    description: Text("第三方 ExtensionKit 扩展管理需要 macOS 26 或更新版本。")
                )
                .frame(minWidth: 560, minHeight: 420)
            }
        }
        .confirmationDialog(
            "插件信任确认",
            isPresented: Binding(
                get: { pendingTrustPrompt != nil },
                set: { if !$0 { pendingTrustPrompt = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let prompt = pendingTrustPrompt {
                if prompt.isIdentityChange {
                    Button(prompt.connectAfterTrust ? "确认身份并尝试连接" : "确认并更新信任", role: .destructive) {
                        pendingTrustPrompt = nil
                        model.reapprove(prompt.candidate, connectAfterTrust: prompt.connectAfterTrust)
                    }
                } else {
                    Button(prompt.connectAfterTrust ? "信任并尝试连接" : "信任此插件") {
                        pendingTrustPrompt = nil
                        model.approve(prompt.candidate, connectAfterTrust: prompt.connectAfterTrust)
                    }
                }
            }
            Button("取消", role: .cancel) {
                pendingTrustPrompt = nil
            }
        } message: {
            if let prompt = pendingTrustPrompt {
                Text(prompt.message)
            }
        }
    }

    @ViewBuilder
    private func candidateRow(_ candidate: PluginProviderExtensionCandidate) -> some View {
        let trustResolution = PluginProviderTrustResolution(
            candidate: candidate,
            records: model.trustedRecords
        )
        let isSystemAvailable = model.isSystemAvailable(candidate)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(candidate.displayName)
                    .font(.headline)
                Spacer()
                if case .trusted = trustResolution {
                    Label("已信任", systemImage: "checkmark.shield.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
            Text(candidate.plugin.bundleIdentifier)
                .font(.caption.monospaced())
                .textSelection(.enabled)
            Text("发布者 Team ID：\(candidate.plugin.teamIdentifier) · 签名标识：\(candidate.plugin.signingIdentifier)")
                .font(.caption)
                .textSelection(.enabled)
            if let version = candidate.shortVersion {
                Text("版本 \(version)\(candidate.buildVersion.map { " (\($0))" } ?? "")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if #available(macOS 26.0, *), model.isSystemAvailable(candidate) {
                Label("macOS 已向 eMathica 提供此扩展", systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else {
                Label("macOS 当前未向 eMathica 提供此扩展；请检查安装和系统批准状态", systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                switch trustResolution {
                case .trusted:
                    if isSystemAvailable {
                        Button("连接并使用") {
                            if #available(macOS 26.0, *) {
                                model.connect(candidate.plugin.bundleIdentifier)
                            }
                        }
                        .disabled(model.isConnecting(candidate.plugin.bundleIdentifier))
                    } else {
                        Text("相同签名身份的版本更新会延续信任。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                case let .identityChanged(previousRecord):
                    Button(isSystemAvailable ? "确认身份并使用…" : "重新确认身份…") {
                        pendingTrustPrompt = .identityChanged(
                            candidate,
                            previousRecord: previousRecord,
                            connectAfterTrust: isSystemAvailable
                        )
                    }
                case .untrusted:
                    Button(isSystemAvailable ? "使用插件…" : "信任此插件…") {
                        pendingTrustPrompt = .firstTrust(candidate, connectAfterTrust: isSystemAvailable)
                    }
                }
            }
        }
        .padding(.vertical, 5)
        .accessibilityIdentifier("plugin-provider-candidate-\(candidate.plugin.bundleIdentifier)")
    }

    @ViewBuilder
    private func trustedRecordRow(_ record: PluginProviderTrustRecord) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(record.displayName)
                    .font(.headline)
                Spacer()
                Button("撤销信任", role: .destructive) {
                    model.revoke(record)
                }
            }
            Text(record.plugin.bundleIdentifier)
                .font(.caption.monospaced())
                .textSelection(.enabled)
            Text("Team ID：\(record.plugin.teamIdentifier) · 签名标识：\(record.plugin.signingIdentifier)")
                .font(.caption)
                .textSelection(.enabled)
            Text("来源 Provider：\(record.provider.bundleIdentifier) · 最后核验：\(record.lastVerifiedAt.formatted())")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if #available(macOS 26.0, *), model.isSystemAvailable(record.plugin.bundleIdentifier) {
                Label("macOS 当前可用", systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else if #available(macOS 26.0, *) {
                Label("macOS 当前不可用或尚未获批", systemImage: "minus.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Label("第三方扩展管理需要 macOS 26 或更新版本", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if model.isSessionActive(record.plugin.bundleIdentifier) {
                HStack {
                    Label("会话已连接", systemImage: "point.3.connected.trianglepath.dotted")
                        .font(.caption)
                        .foregroundStyle(.green)
                    Spacer()
                    Button("断开会话") {
                        model.disconnect(record)
                    }
                }
                if let manifest = model.sessionManifest(for: record.plugin.bundleIdentifier) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("插件：\(manifest.displayName) · 版本 \(manifest.version)")
                            .font(.caption)
                        Text("插件标识：\(manifest.pluginIdentifier)")
                            .font(.caption2.monospaced())
                        Text("可调用操作：\(manifest.operations.isEmpty ? "无" : manifest.operations.joined(separator: "、"))")
                            .font(.caption2)
                        Text("请求宿主能力：\(manifest.capabilities.isEmpty ? "无" : manifest.capabilities.joined(separator: "、"))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .textSelection(.enabled)
                }
            } else if #available(macOS 26.0, *), model.isSystemAvailable(record.plugin.bundleIdentifier) {
                Button(model.isConnecting(record.plugin.bundleIdentifier) ? "正在连接…" : "连接并启动") {
                    model.connect(record.plugin.bundleIdentifier)
                }
                .disabled(model.isConnecting(record.plugin.bundleIdentifier))
            }
        }
        .padding(.vertical, 5)
    }

    @MainActor
    private func chooseWorkflowPackage() {
        let panel = NSOpenPanel()
        panel.title = "打开 eMathica 插件包"
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        // v2 packages are files while legacy v1 packages are directories.
        // Let the static inspector decide which supported package representation
        // is valid after the user selects it.
        panel.canChooseDirectories = true
        // The two supported formats now use distinct filename extensions.
        panel.treatsFilePackagesAsDirectories = false
        panel.resolvesAliases = true
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        panel.prompt = "选择"
        panel.message = "选择一个 .emugin 文件或旧版 .emplugin 插件包。eMathica 会先检查内容，再显示插件信息。"

        // Present independently: attaching this panel to the SwiftUI window as
        // a sheet left its Select action disabled in the Release host.
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let supportedExtensions = [
                PluginPackageInspector.singleFileExtension,
                PluginPackageInspector.fileExtension
            ]
            guard supportedExtensions.contains(url.pathExtension.lowercased()) else {
                model.setError("所选项目不是受支持的插件包。")
                return
            }
            packageToPreview = PluginPackageOpenRequest(url: url)
        }
    }

    @MainActor
    private func chooseProviderApp() {
        let panel = NSOpenPanel()
        panel.title = "选择 Provider App"
        panel.allowsMultipleSelection = false
        // Treat `.app` bundles as selectable application files. The caller
        // validates the selected URL before inspecting its signature.
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.treatsFilePackagesAsDirectories = false
        panel.resolvesAliases = true
        panel.allowedContentTypes = [.applicationBundle]
        // App bundles are files as well as directory-backed packages. Permit
        // both so the Open panel can return the selected bundle URL, then
        // validate the `.app` suffix before any signature scan.
        panel.prompt = "选择"
        panel.message = "选择一个 Provider App。eMathica 会验证其签名并检查插件扩展。"

        // Keep this independent of the SwiftUI host window. The attached sheet
        // path left selectable file packages with a disabled Select button in
        // the Release host; the standalone panel allows the chosen app bundle
        // URL to be returned for the signature inspection below.
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            guard url.pathExtension.lowercased() == "app" else {
                model.setError("所选项目不是 Provider App；请选择以 .app 结尾的应用包。")
                return
            }
            model.inspectProviderApp(at: url)
        }
    }

}

@available(macOS 26.0, *)
private struct SystemAppExtensionBrowser: NSViewControllerRepresentable {
    func makeNSViewController(context: Context) -> EXAppExtensionBrowserViewController {
        EXAppExtensionBrowserViewController()
    }

    func updateNSViewController(
        _ viewController: EXAppExtensionBrowserViewController,
        context: Context
    ) {}
}

@MainActor
final class PluginManagementModel: ObservableObject {
    typealias RuntimeSessionSnapshotProvider = @MainActor @Sendable () async -> Set<String>

    @Published private(set) var candidates: [PluginProviderExtensionCandidate] = []
    @Published private(set) var trustedRecords: [PluginProviderTrustRecord] = []
    @Published private(set) var isInspecting = false
    @Published private(set) var hasInspectedProviderApp = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var hasError = false

    @Published private(set) var systemAvailableBundleIdentifiers: Set<String> = []
    @Published private(set) var unapprovedCount = 0
    @Published private(set) var disabledCount = 0
    @Published private(set) var activeSessionBundleIdentifiers: Set<String> = []
    @Published private(set) var connectingBundleIdentifiers: Set<String> = []

    private let inspector = PluginProviderAppInspector()
    private let trustStore = PluginRuntimeServices.shared.trustStore
    private let runtimeSessionSnapshotProvider: RuntimeSessionSnapshotProvider
    private let runtimeSessionPollingInterval: Duration
    // The App target supports macOS 14; this stores only the macOS 26 monitor instance
    // behind availability-checked helpers and never carries plugin or domain payloads.
    private var extensionMonitorStorage: Any?
    private var systemIdentitiesByBundleIdentifier: [String: AppExtensionIdentity] = [:]
    @Published private(set) var sessionManifests: [String: PluginSessionManifestPresentation] = [:]

    @available(macOS 26.0, *)
    private var extensionHost: PluginExtensionRuntimeHost {
        PluginRuntimeServices.shared.extensionHost
    }

    init(
        runtimeSessionSnapshotProvider: RuntimeSessionSnapshotProvider? = nil,
        runtimeSessionPollingInterval: Duration = .seconds(1)
    ) {
        self.runtimeSessionSnapshotProvider = runtimeSessionSnapshotProvider ?? {
            guard #available(macOS 26.0, *) else { return [] }
            return await PluginRuntimeServices.shared.extensionHost.activeExtensionBundleIdentifiers()
        }
        self.runtimeSessionPollingInterval = runtimeSessionPollingInterval
    }

    func reloadTrustAndSystemState() async {
        do {
            trustedRecords = try await trustStore.records()
            if #available(macOS 26.0, *) {
                await refreshRuntimeSessionSnapshot()
            } else {
                activeSessionBundleIdentifiers = []
                sessionManifests = [:]
            }
        } catch {
            setError("读取本地插件信任记录失败：\(error.localizedDescription)")
        }
        if #available(macOS 26.0, *) {
            await refreshSystemState()
        }
    }

    @available(macOS 26.0, *)
    func observeRuntimeSessionChanges() async {
        while !Task.isCancelled {
            await refreshRuntimeSessionSnapshot()
            do {
                try await Task.sleep(for: runtimeSessionPollingInterval)
            } catch {
                return
            }
        }
    }

    @available(macOS 26.0, *)
    func refreshRuntimeSessionSnapshot() async {
        await applyRuntimeSessionSnapshot(await runtimeSessionSnapshotProvider())
    }

    @available(macOS 26.0, *)
    func applyRuntimeSessionSnapshot(_ activeBundleIdentifiers: Set<String>) async {
        let endedBundleIdentifiers = activeSessionBundleIdentifiers.subtracting(activeBundleIdentifiers)
        guard activeBundleIdentifiers != activeSessionBundleIdentifiers else { return }

        activeSessionBundleIdentifiers = activeBundleIdentifiers
        await refreshSessionManifests()

        if !endedBundleIdentifiers.isEmpty {
            let identifiers = endedBundleIdentifiers.sorted().joined(separator: "、")
            statusMessage = "插件会话已中断（\(identifiers)）。本地信任仍保留，可重新连接。"
            hasError = true
        }
    }

    @available(macOS 26.0, *)
    func observeSystemStateChanges() async {
        do {
            let monitor = try await extensionMonitor()
            let updates = Observations { monitor.state }
            for await state in updates {
                guard !Task.isCancelled else { return }
                apply(systemState: state)
            }
        } catch {
            statusMessage = "无法监听 macOS 扩展状态：\(error.localizedDescription)"
            hasError = true
        }
    }

    func inspectProviderApp(at url: URL) {
        guard #available(macOS 26.0, *) else {
            setError("第三方插件需要 macOS 26 或更新版本。")
            return
        }

        let extensionHost = self.extensionHost
        isInspecting = true
        candidates = []
        hasInspectedProviderApp = false
        statusMessage = nil
        hasError = false
        Task {
            let extensionPointIdentifier = AppExtensionPoint.eMathicaPlugin.id
            do {
                let found = try await Task.detached(priority: .userInitiated) { [inspector] in
                    let didStartAccess = url.startAccessingSecurityScopedResource()
                    guard didStartAccess else {
                        throw ProviderAppSecurityScopeAccessError.unavailable
                    }
                    defer { url.stopAccessingSecurityScopedResource() }
                    return try inspector.inspect(
                        providerAppURL: url,
                        extensionPointIdentifier: extensionPointIdentifier
                    )
                }.value

                candidates = found
                hasInspectedProviderApp = true
                for candidate in found {
                    if case .trusted = PluginProviderTrustResolution(
                        candidate: candidate,
                        records: trustedRecords
                    ) {
                        _ = try await extensionHost.approve(candidate)
                    }
                }
                trustedRecords = try await trustStore.records()
                activeSessionBundleIdentifiers = await extensionHost.activeExtensionBundleIdentifiers()
                await refreshSessionManifests()
                statusMessage = found.isEmpty
                    ? "签名验证通过，但该 Provider App 没有实现 eMathica 的插件扩展点。"
                    : "已验证 Provider App 与扩展签名。macOS 的系统批准状态独立于此列表中的 eMathica 信任。"
                hasError = false
                await refreshSystemState()
            } catch {
                statusMessage = "检查失败：\(error.localizedDescription)"
                hasError = true
            }
            isInspecting = false
        }
    }

    func approve(_ candidate: PluginProviderExtensionCandidate, connectAfterTrust: Bool = false) {
        let trustStore = self.trustStore
        Task {
            do {
                if #available(macOS 26.0, *) {
                    _ = try await extensionHost.approve(candidate)
                } else {
                    _ = try await trustStore.approve(candidate)
                }
                trustedRecords = try await trustStore.records()
                statusMessage = "已保存 eMathica 对 \(candidate.displayName) 的本地信任记录。此操作不会安装或启动扩展。"
                hasError = false
                if connectAfterTrust, #available(macOS 26.0, *) {
                    connect(candidate.plugin.bundleIdentifier)
                }
            } catch {
                if case PluginProviderTrustStoreError.identityChangeRequiresConfirmation = error {
                    statusMessage = "此 bundle ID 已有不同签名身份的记录；请使用“重新确认身份”。"
                } else {
                    statusMessage = "保存信任记录失败：\(error.localizedDescription)"
                }
                hasError = true
            }
        }
    }

    func reapprove(_ candidate: PluginProviderExtensionCandidate, connectAfterTrust: Bool = false) {
        let trustStore = self.trustStore
        Task {
            do {
                if #available(macOS 26.0, *) {
                    _ = try await extensionHost.reapprove(candidate)
                    activeSessionBundleIdentifiers = await extensionHost.activeExtensionBundleIdentifiers()
                } else {
                    _ = try await trustStore.reapprove(candidate)
                }
                trustedRecords = try await trustStore.records()
                statusMessage = "已按你的确认替换 eMathica 本地信任记录。系统安装和批准状态没有改变。"
                hasError = false
                if connectAfterTrust, #available(macOS 26.0, *) {
                    connect(candidate.plugin.bundleIdentifier)
                }
            } catch {
                setError("更新信任记录失败：\(error.localizedDescription)")
            }
        }
    }

    func revoke(_ record: PluginProviderTrustRecord) {
        let trustStore = self.trustStore
        Task {
            do {
                if #available(macOS 26.0, *) {
                    _ = try await extensionHost.revokeTrust(
                        forExtensionBundleIdentifier: record.plugin.bundleIdentifier
                    )
                    activeSessionBundleIdentifiers = await extensionHost.activeExtensionBundleIdentifiers()
                } else {
                    _ = try await trustStore.revoke(
                        extensionBundleIdentifier: record.plugin.bundleIdentifier
                    )
                }
                trustedRecords = try await trustStore.records()
                statusMessage = "已关闭 \(record.displayName) 的 eMathica 会话并移除本地信任。macOS 的安装和批准状态没有改变。"
                hasError = false
            } catch {
                setError("撤销信任失败：\(error.localizedDescription)")
            }
        }
    }

    func disconnect(_ record: PluginProviderTrustRecord) {
        Task {
            let didDisconnect: Bool
            if #available(macOS 26.0, *) {
                didDisconnect = await extensionHost.disconnect(record.plugin.bundleIdentifier)
                activeSessionBundleIdentifiers = await extensionHost.activeExtensionBundleIdentifiers()
                sessionManifests[record.plugin.bundleIdentifier] = nil
            } else {
                didDisconnect = false
            }
            statusMessage = didDisconnect
                ? "已断开 \(record.displayName) 的插件会话；本地信任记录仍保留。"
                : "没有找到 \(record.displayName) 的活动插件会话。"
            hasError = false
        }
    }

    func isSessionActive(_ bundleIdentifier: String) -> Bool {
        activeSessionBundleIdentifiers.contains(bundleIdentifier)
    }

    func isConnecting(_ bundleIdentifier: String) -> Bool {
        connectingBundleIdentifiers.contains(bundleIdentifier)
    }

    func sessionManifest(for bundleIdentifier: String) -> PluginSessionManifestPresentation? {
        sessionManifests[bundleIdentifier]
    }

    @available(macOS 26.0, *)
    func connect(_ bundleIdentifier: String) {
        guard let identity = systemIdentitiesByBundleIdentifier[bundleIdentifier] else {
            setError("macOS 当前没有提供可启动的 \(bundleIdentifier) 扩展身份。请刷新系统状态后重试。")
            return
        }
        guard trustedRecords.contains(where: { $0.plugin.bundleIdentifier == bundleIdentifier }) else {
            setError("此插件尚未获得 eMathica 信任，不能启动。")
            return
        }
        guard connectingBundleIdentifiers.insert(bundleIdentifier).inserted else { return }

        let extensionHost = self.extensionHost
        Task {
            defer { connectingBundleIdentifiers.remove(bundleIdentifier) }
            do {
                // Generic management deliberately grants no domain capabilities. A package
                // integration must provide its own narrowly scoped bindings.
                let manifest = try await extensionHost.connect(to: identity, hostCapabilities: [])
                activeSessionBundleIdentifiers = await extensionHost.activeExtensionBundleIdentifiers()
                sessionManifests[bundleIdentifier] = PluginSessionManifestPresentation(manifest)
                statusMessage = "已启动并连接 \(manifest.displayName)。此通用管理入口未授予宿主数据能力。"
                hasError = false
            } catch {
                activeSessionBundleIdentifiers = await extensionHost.activeExtensionBundleIdentifiers()
                sessionManifests[bundleIdentifier] = nil
                setError("启动插件失败：\(error.localizedDescription)")
            }
        }
    }

    func isSystemAvailable(_ candidate: PluginProviderExtensionCandidate) -> Bool {
        isSystemAvailable(candidate.plugin.bundleIdentifier)
    }

    func isSystemAvailable(_ bundleIdentifier: String) -> Bool {
        systemAvailableBundleIdentifiers.contains(bundleIdentifier)
    }

    @available(macOS 26.0, *)
    var monitorSummary: String {
        "ExtensionKit 汇总：未批准 \(unapprovedCount)，已停用 \(disabledCount)（系统总数，不代表某一插件的状态）"
    }

    func setError(_ message: String) {
        statusMessage = message
        hasError = true
    }

    @available(macOS 26.0, *)
    private func refreshSystemState() async {
        do {
            let monitor = try await extensionMonitor()
            apply(systemState: monitor.state)
        } catch {
            statusMessage = "无法读取 macOS 扩展状态：\(error.localizedDescription)"
            hasError = true
        }
    }

    @available(macOS 26.0, *)
    private func extensionMonitor() async throws -> AppExtensionPoint.Monitor {
        if let monitor = extensionMonitorStorage as? AppExtensionPoint.Monitor {
            return monitor
        }
        let monitor = try await AppExtensionPoint.Monitor(
            appExtensionPoint: AppExtensionPoint.eMathicaPlugin
        )
        extensionMonitorStorage = monitor
        return monitor
    }

    @available(macOS 26.0, *)
    private func apply(systemState state: AppExtensionPoint.Monitor.State) {
        systemAvailableBundleIdentifiers = Set(state.identities.map(\.bundleIdentifier))
        systemIdentitiesByBundleIdentifier = state.identities.reduce(into: [:]) { result, identity in
            result[identity.bundleIdentifier] = identity
        }
        unapprovedCount = state.unapprovedCount
        disabledCount = state.disabledCount
    }

    @available(macOS 26.0, *)
    private func refreshSessionManifests() async {
        var refreshed: [String: PluginSessionManifestPresentation] = [:]
        for bundleIdentifier in activeSessionBundleIdentifiers {
            guard let session = await extensionHost.session(forExtensionBundleIdentifier: bundleIdentifier) else {
                continue
            }
            let manifest = await session.pluginManifest
            refreshed[bundleIdentifier] = PluginSessionManifestPresentation(manifest)
        }
        sessionManifests = refreshed
    }
}

private enum ProviderAppSecurityScopeAccessError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        "macOS 未向 eMathica 授予所选 Provider App 的安全范围访问权。请通过系统文件选择面板重新选择。"
    }
}

struct PluginSessionManifestPresentation {
    let pluginIdentifier: String
    let displayName: String
    let version: String
    let operations: [String]
    let capabilities: [String]

    init(_ manifest: PluginWireManifest) {
        pluginIdentifier = manifest.pluginIdentifier
        displayName = manifest.displayName
        version = manifest.pluginVersion
        operations = manifest.operations.map { "\($0.identifier) v\($0.contractVersion)" }
        capabilities = manifest.capabilityRequirements.map {
            "\($0.capability.identifier) v\($0.capability.contractVersion) (\($0.requirement.rawValue))"
        }
    }
}
