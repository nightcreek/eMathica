import AppKit
import PluginSystemMacOS
import PluginSystemPackage
import PluginSystemGitHub
import PluginSystemPackageTrust
import PluginSystemPackageStore
import PluginSystemPackageRuntime
import PluginSystemWire
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let emathicaPluginPackageFile = UTType(
        exportedAs: "org.emathica.plugin-package-file",
        conformingTo: .json
    )
    static let emathicaPluginPackageDirectory = UTType(
        exportedAs: "org.emathica.plugin-package",
        conformingTo: .package
    )
}

struct PluginPackageOpenRequest: Identifiable {
    let id = UUID()
    let url: URL
}

struct PluginPackagePreviewView: View {
    let packageURL: URL

    @Environment(\.dismiss) private var dismiss
    @State private var package: PluginPackage?
    @State private var candidate: PluginPackageTrustCandidate?
    @State private var githubProvenance: PluginGitHubReleaseProvenance?
    @State private var githubVerificationMessage: String?
    @State private var importPreview: PluginPackageImportPreview?
    @State private var trustResolution: PluginPackageTrustResolution?
    @State private var trustStoreErrorMessage: String?
    @State private var packageLibraryErrorMessage: String?
    @State private var failureMessage: String?
    @State private var actionMessage: String?
    @State private var isLoading = true
    @State private var pendingTrustPrompt = false
    @State private var isIdentityChange = false
    @State private var hasTrusted = false
    @State private var installedVersion: String?
    @State private var isInstalling = false

    private var packageImporter: PluginPackageImportCoordinator {
        PluginRuntimeServices.shared.packageImporter
    }

    private var canInstallPackage: Bool {
        guard trustStoreErrorMessage == nil,
              packageLibraryErrorMessage == nil,
              !isInstalling,
              case .some(.trusted) = trustResolution else {
            return false
        }
        return true
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("正在检查插件包…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let failureMessage {
                    ContentUnavailableView(
                        "无法打开插件包",
                        systemImage: "exclamationmark.triangle",
                        description: Text(failureMessage)
                    )
                    .padding()
                } else if let package, let candidate {
                    packageDetails(package, candidate: candidate)
                }
            }
            .navigationTitle(package?.manifest.plugin.displayName ?? "插件包")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .confirmationDialog(
                isIdentityChange ? "插件身份已变化" : "是否信任此插件？",
                isPresented: $pendingTrustPrompt,
                titleVisibility: .visible
            ) {
                if let candidate {
                    Button(trustActionTitle) {
                        trust(candidate, replacingIdentity: isIdentityChange)
                    }
                }
                Button("暂不信任", role: .cancel) {}
            } message: {
                Text(trustPromptMessage)
            }
            .task { await inspectPackage() }
        }
        .frame(minWidth: 540, minHeight: 500)
    }

    private func packageDetails(_ package: PluginPackage, candidate: PluginPackageTrustCandidate) -> some View {
        List {
            Section("插件信息") {
                LabeledContent("名称", value: package.manifest.plugin.displayName)
                LabeledContent("版本", value: package.manifest.plugin.version)
                LabeledContent("插件 ID", value: package.manifest.plugin.identifier)
                    .textSelection(.enabled)
                Text(package.manifest.plugin.summary.isEmpty ? "没有说明。" : package.manifest.plugin.summary)
                    .textSelection(.enabled)
                if let selfReportedPublisher = package.manifest.plugin.publisherDisplayName {
                    LabeledContent("清单自述发布者", value: selfReportedPublisher)
                    Text("此名称来自插件清单，不作为签名或信任依据。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("签名事实") {
                if let identity = candidate.publisherIdentity {
                    Label("签名有效", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    LabeledContent("Team ID", value: identity.teamIdentifier)
                    LabeledContent("签名标识", value: identity.signingIdentifier)
                        .textSelection(.enabled)
                    LabeledContent("Bundle ID", value: identity.bundleIdentifier)
                        .textSelection(.enabled)
                    Text("签名证明发布者身份，不代表 eMathica 判断该工作流安全。是否信任由你决定。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if candidate.hasValidCodeSignature {
                    Label("签名有效，但未提供 Team ID", systemImage: "checkmark.seal")
                    Text("该包的信任只对应当前清单和工作流内容；内容变化会再次询问。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Label("未签名", systemImage: "questionmark.diamond")
                    Text("该包的信任只对应当前清单和工作流内容；内容变化会再次询问。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if package.manifest.githubRelease != nil {
                Section("GitHub Release 来源") {
                    if let githubProvenance {
                        Label("附件摘要匹配", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                        LabeledContent("仓库", value: githubProvenance.repositoryFullName)
                        LabeledContent("Release 标签", value: githubProvenance.releaseTagName)
                        LabeledContent("附件上传账号", value: "\(githubProvenance.assetUploaderLogin)（ID \(githubProvenance.assetUploaderAccountID)）")
                        LabeledContent("Release 作者", value: "\(githubProvenance.releaseAuthorLogin)（ID \(githubProvenance.releaseAuthorAccountID)）")
                        LabeledContent("SHA-256", value: githubProvenance.sha256)
                            .textSelection(.enabled)
                        Text("已将当前文件字节与 GitHub Release 附件摘要核对。该来源记录用于追溯，不表示插件安全，也不授予 Package 能力。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Label("GitHub 来源尚未验证", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                        Text(githubVerificationMessage ?? "正在等待 GitHub 核验结果。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("请求的 Package 能力") {
                if package.manifest.capabilityRequirements.isEmpty {
                    Text("无")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(package.manifest.capabilityRequirements.enumerated()), id: \.offset) { _, requirement in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(requirement.capability.identifier)
                                .font(.body.monospaced())
                            Text("契约版本 \(requirement.capability.contractVersion) · \(requirement.requirement == .required ? "必需" : "可选")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Text("此页只检查并显示信息，不会执行工作流，也不会授予这些能力。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("插件库") {
                if let installedVersion {
                    Label("已安装版本 \(installedVersion)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Text("尚未安装到 eMathica 插件库。")
                        .foregroundStyle(.secondary)
                }
                if isInstalling {
                    ProgressView("正在校验并安装…")
                } else {
                    Button(installedVersion == nil ? "安装到 eMathica…" : "更新已安装版本…") {
                        installPackage(candidate)
                    }
                    .disabled(!canInstallPackage)
                    .accessibilityIdentifier("plugin-package-install")
                }
                Text("安装会将文件包复制到 eMathica 的 Application Support 插件库，并在替换前再次校验；不会启用工作流或授予能力。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("信任") {
                if let trustStoreErrorMessage {
                    Label("信任记录暂不可用", systemImage: "exclamationmark.shield")
                        .foregroundStyle(.orange)
                    Text("仍可查看插件包信息；eMathica 无法读取信任状态，因此不会询问或执行信任操作。\(trustStoreErrorMessage)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    if let trustResolution {
                        switch trustResolution {
                        case .trusted:
                            Label(hasTrusted ? "已保存信任记录" : "此身份已信任", systemImage: "checkmark.shield.fill")
                                .foregroundStyle(.green)
                            Button("撤销此插件的信任", role: .destructive) {
                                revoke(candidate.packageIdentifier)
                            }
                        case .untrusted:
                            Text("尚未信任。打开文件只进行静态检查，不会执行工作流。")
                                .foregroundStyle(.secondary)
                            Button(trustActionTitle + "…") {
                                isIdentityChange = false
                                pendingTrustPrompt = true
                            }
                        case .identityChanged:
                            Label("与先前记录的身份或内容不同", systemImage: "exclamationmark.shield")
                                .foregroundStyle(.orange)
                            Button("确认新身份并信任…") {
                                isIdentityChange = true
                                pendingTrustPrompt = true
                            }
                        }
                    } else {
                        Text("信任状态暂不可用；仍可查看包信息，但不能执行信任操作。")
                            .foregroundStyle(.secondary)
                    }
                }
                if let actionMessage {
                    Text(actionMessage)
                        .foregroundStyle(.red)
                }
            }
        }
        .listStyle(.automatic)
    }

    private var trustPromptMessage: String {
        guard let candidate else { return "" }
        let publisher: String
        if let provenance = candidate.githubProvenance {
            publisher = "GitHub 仓库：\(provenance.repositoryFullName)（仓库 ID \(provenance.repositoryID)，所有者账号 ID \(provenance.repositoryOwnerAccountID)）；附件上传账号：\(provenance.assetUploaderLogin)（账号 ID \(provenance.assetUploaderAccountID)）。文件摘要：\(provenance.sha256)。"
        } else if let identity = candidate.publisherIdentity {
            publisher = "发布者 Team ID：\(identity.teamIdentifier)，签名标识：\(identity.signingIdentifier)。"
        } else {
            let sourceFailure = package?.manifest.githubRelease == nil
                ? "此包没有声明 GitHub Release 来源。"
                : "GitHub 来源没有核验通过（\(githubVerificationMessage ?? "无法取得匹配的 Release 附件信息")）。"
            publisher = "\(sourceFailure)如果你选择手动信任，eMathica 只记录当前插件内容的 SHA-256：\(candidate.workflowContentDigest)；内容变化后会再次询问。此选择代表你的信任决定，不是安全结论。"
        }
        let capabilities = package?.manifest.capabilityRequirements.map { $0.capability.identifier }.joined(separator: "、") ?? "无"
        return "插件：\(candidate.displayName)（\(candidate.packageIdentifier)）\n\(publisher)\n声明的能力：\(capabilities)。信任不会自动授予这些 Package 能力；本页也不会执行工作流。"
    }

    private var trustActionTitle: String {
        if isIdentityChange { return "确认新身份并信任" }
        if candidate?.githubProvenance != nil { return "信任此 GitHub 来源" }
        if candidate?.publisherIdentity != nil { return "信任此签名发布者" }
        return package?.representation == .singleFile ? "仅信任当前文件" : "仅信任当前包内容"
    }

    @MainActor
    private func inspectPackage() async {
        isLoading = true
        failureMessage = nil
        actionMessage = nil
        githubVerificationMessage = nil
        do {
            let preview = try await packageImporter.inspect(packageURL)
            importPreview = preview
            package = preview.package
            candidate = preview.candidate
            githubProvenance = preview.candidate.githubProvenance
            githubVerificationMessage = preview.githubVerificationMessage
            trustResolution = preview.trustResolution
            trustStoreErrorMessage = preview.trustStoreErrorMessage
            packageLibraryErrorMessage = preview.packageLibraryMessage
            installedVersion = preview.installedVersion
            actionMessage = preview.trustHistoryMessage ?? preview.packageLibraryMessage
            guard trustStoreErrorMessage == nil else {
                isLoading = false
                return
            }
            switch preview.trustResolution {
            case .some(.trusted):
                break
            case .some(.untrusted):
                isIdentityChange = false
                pendingTrustPrompt = true
            case .some(.identityChanged):
                isIdentityChange = true
                pendingTrustPrompt = true
            case .none:
                break
            }
        } catch {
            failureMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func trust(_ candidate: PluginPackageTrustCandidate, replacingIdentity: Bool) {
        guard let importPreview, importPreview.candidate == candidate else { return }
        Task {
            do {
                let record = try await PluginRuntimeServices.shared.packageWorkflowSessions
                    .withPackageSessionsEnded(for: candidate.packageIdentifier) {
                        try await packageImporter.trust(importPreview, replacingIdentity: replacingIdentity)
                    }
                trustResolution = .trusted(record)
                hasTrusted = true
                actionMessage = nil
            } catch {
                actionMessage = "保存信任记录失败：\(error.localizedDescription)"
            }
        }
    }

    private func revoke(_ packageIdentifier: String) {
        Task {
            do {
                _ = try await PluginRuntimeServices.shared.packageWorkflowSessions
                    .withPackageSessionsEnded(for: packageIdentifier) {
                        try await packageImporter.revoke(packageIdentifier: packageIdentifier)
                    }
                trustResolution = .untrusted
                hasTrusted = false
            } catch {
                actionMessage = "撤销信任失败：\(error.localizedDescription)"
            }
        }
    }

    private func installPackage(_ candidate: PluginPackageTrustCandidate) {
        guard let importPreview, importPreview.candidate == candidate else { return }
        isInstalling = true
        Task {
            do {
                let installedURL = try await PluginRuntimeServices.shared.packageWorkflowSessions
                    .withPackageSessionsEnded(for: candidate.packageIdentifier) {
                        try await packageImporter.install(importPreview)
                    }
                installedVersion = try PluginPackageInspector.inspect(at: installedURL).manifest.plugin.version
                actionMessage = nil
            } catch {
                actionMessage = "安装失败：\(error.localizedDescription)"
            }
            isInstalling = false
        }
    }
}
