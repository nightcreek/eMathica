import PlaneFeature
import PlaneFeatureApple
import SwiftUI

/// App-owned lifetime boundary for the currently available Plane feature composition.
struct PlaneCompositionView: View {
    @ObservedObject var computeResources: AppComputeResourceCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var model: PlaneWorkspaceModel?
    @State private var samplingInspectionPlugin: PlaneSamplingInspectionPluginController?
    @State private var isPreparing = true
    @State private var isShowingCollectionLab = false
    @State private var isShowingDraftDepartureConfirmation = false
    @State private var startupError: String?
    @State private var resourceActivityHandler: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)?
    @State private var resourceWorkspaceID: UUID?

    init(computeResources: AppComputeResourceCoordinator) {
        self.computeResources = computeResources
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
                Text(startupError).foregroundStyle(.secondary)
                Button("重试") { Task { await preparePlane() } }
            } else if isPreparing {
                ProgressView("正在为 Plane 实时交互准备计算资源…")
            } else {
                Text(computeResources.statusMessage ?? "Plane 暂不可用，请稍后重试。")
                    .foregroundStyle(.secondary)
                Button("重试") { Task { await preparePlane() } }
            }
        }
        .task { await preparePlane() }
        .navigationBarBackButtonHidden(true)
        .sheet(isPresented: $isShowingCollectionLab) { PlaneCollectionLabEntry() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("集合 / CAS 测试") { isShowingCollectionLab = true }
                    .accessibilityIdentifier("plane-collection-lab")
                    .disabled(model == nil)
            }
            ToolbarItem(placement: .navigation) {
                Button(action: requestDeparture) {
                    Label("Back", systemImage: "chevron.backward")
                }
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
            Button("留在 Plane", role: .cancel) { }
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

    private func requestDeparture() {
        guard let model, model.hasActiveFormulaDraft else {
            dismiss()
            return
        }
        isShowingDraftDepartureConfirmation = true
    }

    private func confirmDraftAndLeave() {
        guard let model else {
            dismiss()
            return
        }
        let outcome = model.requestCommitSelectedFormulaDraftForDeparture {
            dismiss()
        }
        if outcome == .committed {
            dismiss()
        }
    }

    private func discardDraftAndLeave() {
        model?.discardSelectedFormulaDraftForDeparture()
        dismiss()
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
