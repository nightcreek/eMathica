import DataAnalysis
import Notebook
import PlaneFeatureApple
import SpaceFeatureApple
import SwiftUI

/// Preview-only placement types: this does not claim production module-data serialization.
enum NotebookPreviewCalculator: String, CaseIterable, Hashable {
    case plane, space, data

    var moduleType: NotebookModuleTypeID { .init(rawValue: "preview.workspace." + rawValue) }
    init?(id: NotebookModuleTypeID) {
        guard let match = Self.allCases.first(where: { $0.moduleType == id }) else { return nil }
        self = match
    }

    var title: String {
        switch self {
        case .plane: "平面"
        case .space: "立体"
        case .data: "数据"
        }
    }

    var icon: String {
        switch self {
        case .plane: "function"
        case .space: "cube"
        case .data: "tablecells"
        }
    }
}

/// The real feature views, embedded instead of launching another window.
struct NotebookPreviewCalculatorHost: View {
    let kind: NotebookPreviewCalculator
    let editing: Bool
    let onPlaneWorkspace: (PlaneWorkspaceModel?) -> Void
    var body: some View {
        if !editing && kind != .data {
            Label(kind.title + "计算器", systemImage: kind.icon)
                .font(.title3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(.secondary)
        } else {
        switch kind {
        case .plane:
            NotebookPreviewPlaneHost(onWorkspace: onPlaneWorkspace)
        case .space:
            NotebookPreviewSpaceHost()
        case .data:
            NotebookPreviewDataHost(editing: editing)
        }
        }
    }
}

private struct NotebookPreviewSpaceHost: View {
    @State private var host = MacSpaceDocumentHost()
    var body: some View { SpaceFeatureHomeView(host: host) }
}

private struct NotebookPreviewPlaneHost: View {
    let onWorkspace: (PlaneWorkspaceModel?) -> Void
    @State private var workspace: PlaneWorkspaceModel?
    @State private var failure: String?
    var body: some View {
        Group {
            if let workspace {
                PlaneFormalWorkspaceView(workspace: workspace)
            } else if let failure {
                Text(failure).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .task {
            guard workspace == nil else { return }
            do {
                let ready = try PlaneWorkspaceModel()
                workspace = ready
                onWorkspace(ready)
            }
            catch { failure = error.localizedDescription }
        }
        .onDisappear {
            if let workspace {
                self.workspace = nil
                onWorkspace(nil)
                Task { await workspace.cancelSamplingForHostDeparture() }
            }
        }
    }
}

private struct NotebookPreviewDataHost: View {
    let editing: Bool
    @StateObject private var document: DataDocumentStore
    @StateObject private var resources: AppComputeResourceCoordinator

    init(editing: Bool) {
        self.editing = editing
        let store = DataDocumentStore()
        _document = StateObject(wrappedValue: store)
        _resources = StateObject(wrappedValue: AppComputeResourceCoordinator(dataStore: store))
    }

    var body: some View {
        Group {
            if editing {
                DataWorkspaceHostView(store: document, computeResources: resources)
            } else {
                tablePreview
            }
        }
            .onAppear { resources.setDataWorkspaceActive(true) }
            .onDisappear {
                resources.setDataWorkspaceActive(false)
                document.cancelNeuralNetworkTraining()
                document.cancelLinearSVMExecution()
                document.cancelSamplingExecution()
                document.cancelCrossAttentionEvaluation()
                document.cancelAttentionLessonEvaluation()
                document.cancelTransformerEncoderStackEvaluation()
                document.cancelTransformerEncoderDecoderEvaluation()
            }
    }

    private var tablePreview: some View {
        let columns = Array(document.table.columns.prefix(4))
        return Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
                ForEach(columns, id: \.id) { column in
                    Text(column.name).font(.caption.weight(.semibold)).lineLimit(1)
                }
            }
            if !columns.isEmpty { Divider() }
            ForEach(Array(document.table.rowIDs.prefix(8).indices), id: \.self) { row in
                GridRow {
                    ForEach(columns, id: \.id) { column in
                        Text(cellText(column.cells[row])).font(.callout.monospacedDigit()).lineLimit(1)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityLabel("数据表预览")
    }

    private func cellText(_ cell: TableCell) -> String {
        switch cell {
        case .number(let number): number.formatted()
        case .text(let text), .category(let text), .invalid(let text, _): text
        case .missing: ""
        case .boolean(let value): value ? "true" : "false"
        }
    }

}
