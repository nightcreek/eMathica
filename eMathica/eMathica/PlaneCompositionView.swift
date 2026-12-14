import PlaneFeature
import PlaneFeatureApple
import SwiftUI

/// App-owned lifetime boundary for the currently available Plane feature composition.
struct PlaneCompositionView: View {
    @ObservedObject var computeResources: AppComputeResourceCoordinator
    @Binding var pendingDepartureRequest: PlaneDepartureRequest?
    private let onCompleteDeparture: ((AppWorkspaceDestination?) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var model: PlaneWorkspaceModel?
    @State private var samplingInspectionPlugin: PlaneSamplingInspectionPluginController?
    @State private var isPreparing = true
    @State private var isShowingDraftDepartureConfirmation = false
    @State private var activeDepartureTarget: AppWorkspaceDestination?
    @State private var startupError: String?
    @State private var resourceActivityHandler: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)?
    @State private var resourceWorkspaceID: UUID?

    init(
        computeResources: AppComputeResourceCoordinator,
        pendingDepartureRequest: Binding<PlaneDepartureRequest?> = .constant(nil),
        onCompleteDeparture: ((AppWorkspaceDestination?) -> Void)? = nil
    ) {
        self.computeResources = computeResources
        self._pendingDepartureRequest = pendingDepartureRequest
        self.onCompleteDeparture = onCompleteDeparture
    }

    var body: some View {
        Group {
            if let model {
                PlaneFormalWorkspaceView(workspace: model, onActivity: resourceActivityHandler)
                    .overlay(alignment: .topTrailing) {
                        if let samplingInspectionPlugin {
                            PlaneSamplingInspectionPluginControl(controller: samplingInspectionPlugin)
                                .padding(.top, 14)
                                .padding(.trailing, 154)
                        }
                    }
            } else if let startupError {
                ContentUnavailableView {
                    Label("Plane 无法启动", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(startupError)
                } actions: {
                    Button("重试") { Task { await preparePlane() } }
                        .buttonStyle(.borderedProminent)
                }
            } else if isPreparing {
                ProgressView("正在为 Plane 实时交互准备计算资源…")
            } else {
                ContentUnavailableView {
                    Label("Plane 暂不可用", systemImage: "cpu")
                } description: {
                    Text(computeResources.statusMessage ?? "系统资源条件暂不满足，请稍后重试。")
                } actions: {
                    Button("重试") { Task { await preparePlane() } }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .task { await preparePlane() }
        .onChange(of: pendingDepartureRequest) { _, request in
            guard let request else { return }
            pendingDepartureRequest = nil
            requestDeparture(to: request.destination)
        }
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button(action: { requestDeparture(to: nil) }) {
                    Label("Back", systemImage: "chevron.backward")
                }
                .help("返回概览")
                .accessibilityIdentifier("plane-navigation-back")
            }
        }
        .confirmationDialog(
            "公式草稿尚未提交",
            isPresented: $isShowingDraftDepartureConfirmation,
            titleVisibility: .visible
        ) {
            Button("确认草稿并离开") { confirmDraftAndLeave() }
            Button("丢弃草稿并离开", role: .destructive) { discardDraftAndLeave() }
            Button("留在 Plane", role: .cancel) { activeDepartureTarget = nil }
        } message: {
            Text("离开 Plane 前，请选择如何处理当前公式草稿。")
        }
        .onDisappear {
            let workspaceID = resourceWorkspaceID
            let departingModel = model
            let departingPlugin = samplingInspectionPlugin
            resourceWorkspaceID = nil
            resourceActivityHandler = nil
            model = nil
            samplingInspectionPlugin = nil
            guard let workspaceID else { return }
            Task { @MainActor in
                await departingPlugin?.disable()
                await departingModel?.cancelSamplingForHostDeparture()
                computeResources.leavePlaneWorkspace(entryID: workspaceID)
            }
        }
    }

    private func requestDeparture(to destination: AppWorkspaceDestination?) {
        activeDepartureTarget = destination
        guard let model, model.hasActiveFormulaDraft else {
            completeDeparture(to: destination)
            return
        }
        isShowingDraftDepartureConfirmation = true
    }

    private func confirmDraftAndLeave() {
        let target = activeDepartureTarget
        guard let model else {
            completeDeparture(to: target)
            return
        }
        let outcome = model.requestCommitSelectedFormulaDraftForDeparture {
            completeDeparture(to: target)
        }
        if outcome == .committed {
            completeDeparture(to: target)
        }
    }

    private func discardDraftAndLeave() {
        let target = activeDepartureTarget
        model?.discardSelectedFormulaDraftForDeparture()
        completeDeparture(to: target)
    }

    private func completeDeparture(to destination: AppWorkspaceDestination?) {
        activeDepartureTarget = nil
        if let onCompleteDeparture {
            onCompleteDeparture(destination)
        } else {
            dismiss()
        }
    }

    @MainActor
    private func preparePlane() async {
        isPreparing = true
        startupError = nil
        guard let workspaceID = await computeResources.enterPlaneWorkspaceSession() else {
            isPreparing = false
            return
        }
        resourceWorkspaceID = workspaceID
        guard !Task.isCancelled else {
            isPreparing = false
            computeResources.leavePlaneWorkspace(entryID: workspaceID)
            resourceWorkspaceID = nil
            return
        }
        do {
            let activityHandler = computeResources.makePlaneActivityHandler(for: workspaceID)
            resourceActivityHandler = activityHandler
            let workspaceModel = try PlaneWorkspaceModel(onActivity: activityHandler)
            model = workspaceModel
            samplingInspectionPlugin = PlaneSamplingInspectionPluginController(workspace: workspaceModel)
            isPreparing = false
        } catch {
            samplingInspectionPlugin = nil
            startupError = "Plane 无法启动：\(error)"
            isPreparing = false
            computeResources.leavePlaneWorkspace(entryID: workspaceID)
            resourceWorkspaceID = nil
        }
    }

}
