import Combine
import DataAnalysis
import Notebook
import PlaneFeatureApple
import ProductUIApple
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
    var accentColor: Color {
        switch self {
        case .plane: .blue
        case .space: .indigo
        case .data: .teal
        }
    }
}

/// Retains live calculator sessions per Notebook canvas object ID so work done in the centered
/// editor is preserved and immediately reflected on the Notebook canvas preview card.
@MainActor
final class NotebookEmbeddedCalculatorRegistry: ObservableObject {
    final class DataSession {
        let document: DataDocumentStore
        let resources: AppComputeResourceCoordinator

        init() {
            let store = DataDocumentStore()
            self.document = store
            self.resources = AppComputeResourceCoordinator(dataStore: store)
        }

        func shutdown() {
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

    private var planeWorkspaces: [UUID: PlaneWorkspaceModel] = [:]
    private var dataSessions: [UUID: DataSession] = [:]

    func planeWorkspace(for id: UUID) throws -> PlaneWorkspaceModel {
        if let existing = planeWorkspaces[id] {
            return existing
        }
        let created = try PlaneWorkspaceModel()
        planeWorkspaces[id] = created
        return created
    }

    func existingPlaneWorkspace(for id: UUID) -> PlaneWorkspaceModel? {
        planeWorkspaces[id]
    }

    func dataSession(for id: UUID) -> DataSession {
        if let existing = dataSessions[id] {
            return existing
        }
        let created = DataSession()
        dataSessions[id] = created
        return created
    }

    func remove(id: UUID) {
        if let plane = planeWorkspaces.removeValue(forKey: id) {
            Task { await plane.cancelSamplingForHostDeparture() }
        }
        if let data = dataSessions.removeValue(forKey: id) {
            data.shutdown()
        }
    }

    func removeAll() {
        let planes = Array(planeWorkspaces.values)
        planeWorkspaces.removeAll()
        for plane in planes {
            Task { await plane.cancelSamplingForHostDeparture() }
        }
        let datas = Array(dataSessions.values)
        dataSessions.removeAll()
        for data in datas {
            data.shutdown()
        }
    }
}

/// The real feature views, embedded instead of launching another window.
struct NotebookPreviewCalculatorHost: View {
    let objectID: UUID
    let kind: NotebookPreviewCalculator
    let editing: Bool
    let registry: NotebookEmbeddedCalculatorRegistry
    let onPlaneWorkspace: (PlaneWorkspaceModel?) -> Void
    var spaceSession: SpaceWorkspaceSession? = nil

    var body: some View {
        switch kind {
        case .plane:
            NotebookPreviewPlaneHost(
                objectID: objectID,
                editing: editing,
                registry: registry,
                onWorkspace: onPlaneWorkspace
            )
        case .space:
            if editing, let spaceSession {
                NotebookPreviewSpaceHost(session: spaceSession)
                    .id(objectID)
            } else {
                NotebookCalculatorPreviewCard(kind: .space)
            }
        case .data:
            NotebookPreviewDataHost(
                session: registry.dataSession(for: objectID),
                editing: editing
            )
        }
    }
}

private struct NotebookCalculatorPreviewCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let kind: NotebookPreviewCalculator

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack {
            // Subtle studio backdrop matching the calculator's own aesthetic
            Canvas { context, size in
                drawMiniatureBackdrop(in: &context, size: size, isDark: colorScheme == .dark)
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: kind.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(kind.accentColor)
                        .frame(width: 26, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(kind.accentColor.opacity(colorScheme == .dark ? 0.22 : 0.14))
                        )
                    Text(kind.title + "计算器")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("双击编辑")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.quaternary, in: Capsule())
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)

                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            shape.fill(
                colorScheme == .dark
                    ? Color(red: 0.09, green: 0.11, blue: 0.15)
                    : Color.white.opacity(0.92)
            )
        )
        .overlay(
            shape.strokeBorder(
                Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.10),
                lineWidth: 1
            )
        )
        .clipShape(shape)
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.26 : 0.08),
            radius: 10,
            x: 0,
            y: 4
        )
    }

    private func drawMiniatureBackdrop(in context: inout GraphicsContext, size: CGSize, isDark: Bool) {
        let gridColor = isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.05)
        let axisColor = isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.16)

        switch kind {
        case .plane:
            let step: CGFloat = 24
            var grid = Path()
            var x: CGFloat = step
            while x < size.width {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y: CGFloat = step
            while y < size.height {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
            context.stroke(grid, with: .color(gridColor), lineWidth: 0.7)

            let midX = size.width * 0.5
            let midY = size.height * 0.56
            var axes = Path()
            axes.move(to: CGPoint(x: 16, y: midY))
            axes.addLine(to: CGPoint(x: size.width - 16, y: midY))
            axes.move(to: CGPoint(x: midX, y: 46))
            axes.addLine(to: CGPoint(x: midX, y: size.height - 16))
            context.stroke(axes, with: .color(axisColor), lineWidth: 1.1)

        case .space:
            let cx = size.width * 0.5
            let cy = size.height * 0.58
            let r = min(size.width, size.height) * 0.24
            let dx = r * 0.866
            let dy = r * 0.5

            let top = CGPoint(x: cx, y: cy - r)
            let topL = CGPoint(x: cx - dx, y: cy - dy)
            let topR = CGPoint(x: cx + dx, y: cy - dy)
            let center = CGPoint(x: cx, y: cy)
            let botL = CGPoint(x: cx - dx, y: cy + dy)
            let botR = CGPoint(x: cx + dx, y: cy + dy)
            let bottom = CGPoint(x: cx, y: cy + r)

            var cube = Path()
            cube.move(to: top); cube.addLine(to: topL); cube.addLine(to: botL); cube.addLine(to: bottom)
            cube.addLine(to: botR); cube.addLine(to: topR); cube.closeSubpath()
            cube.move(to: topL); cube.addLine(to: center); cube.addLine(to: topR)
            cube.move(to: center); cube.addLine(to: bottom)
            context.stroke(cube, with: .color(Color.indigo.opacity(isDark ? 0.42 : 0.34)), lineWidth: 1.2)

            var axes = Path()
            axes.move(to: center); axes.addLine(to: CGPoint(x: cx, y: cy - r * 1.25))
            axes.move(to: center); axes.addLine(to: CGPoint(x: cx + dx * 1.2, y: cy + dy * 1.2))
            axes.move(to: center); axes.addLine(to: CGPoint(x: cx - dx * 1.2, y: cy + dy * 1.2))
            context.stroke(axes, with: .color(axisColor), lineWidth: 1.0)

        case .data:
            let topOffset: CGFloat = 52
            let rowHeight: CGFloat = 24
            let colWidth: CGFloat = max(60, (size.width - 32) / 3)
            var tablePath = Path()
            var y = topOffset
            while y < size.height - 14 {
                tablePath.move(to: CGPoint(x: 16, y: y))
                tablePath.addLine(to: CGPoint(x: size.width - 16, y: y))
                y += rowHeight
            }
            var x: CGFloat = 16
            while x <= size.width - 16 {
                tablePath.move(to: CGPoint(x: x, y: topOffset))
                tablePath.addLine(to: CGPoint(x: x, y: size.height - 14))
                x += colWidth
            }
            context.stroke(tablePath, with: .color(gridColor), lineWidth: 0.9)
        }
    }
}

private struct NotebookPreviewSpaceHost: View {
    @State private var host = MacSpaceDocumentHost()
    let session: SpaceWorkspaceSession
    var body: some View { SpaceFeatureHomeView(host: host, session: session) }
}

private struct NotebookPreviewPlaneHost: View {
    let objectID: UUID
    let editing: Bool
    let registry: NotebookEmbeddedCalculatorRegistry
    let onWorkspace: (PlaneWorkspaceModel?) -> Void
    @State private var workspace: PlaneWorkspaceModel?
    @State private var failure: String?

    var body: some View {
        Group {
            if let workspace {
                NotebookPreviewPlaneContent(workspace: workspace, editing: editing)
            } else if let failure {
                Text(failure).foregroundStyle(.secondary)
            } else {
                NotebookCalculatorPreviewCard(kind: .plane)
            }
        }
        .task(id: objectID) {
            do {
                let ready = try registry.planeWorkspace(for: objectID)
                workspace = ready
                onWorkspace(ready)
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

private struct NotebookPreviewPlaneContent: View {
    @ObservedObject var workspace: PlaneWorkspaceModel
    let editing: Bool

    var body: some View {
        if editing {
            PlaneFormalWorkspaceView(workspace: workspace)
        } else {
            ZStack(alignment: .topLeading) {
                PlaneFormalWorkspaceView(workspace: workspace)
                    .environment(\.calculatorHidesChrome, true)
                    .environment(\.calculatorHidesBottomBar, true)
                    .allowsHitTesting(false)
                HStack(spacing: 6) {
                    Image(systemName: NotebookPreviewCalculator.plane.icon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.blue)
                    Text("平面计算器")
                        .font(.caption.weight(.semibold))
                    Text("· 双击编辑")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.regularMaterial, in: Capsule())
                .padding(10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )
        }
    }
}

private struct NotebookPreviewDataHost: View {
    @ObservedObject private var document: DataDocumentStore
    @ObservedObject private var resources: AppComputeResourceCoordinator
    let editing: Bool

    init(session: NotebookEmbeddedCalculatorRegistry.DataSession, editing: Bool) {
        self._document = ObservedObject(wrappedValue: session.document)
        self._resources = ObservedObject(wrappedValue: session.resources)
        self.editing = editing
    }

    var body: some View {
        Group {
            if editing {
                DataWorkspaceHostView(store: document, computeResources: resources)
            } else {
                tablePreview
            }
        }
        .onAppear {
            if editing {
                resources.setDataWorkspaceActive(true)
            }
        }
        .onDisappear {
            if editing {
                resources.setDataWorkspaceActive(false)
            }
        }
    }

    @ViewBuilder
    private var tablePreview: some View {
        let columns = Array(document.table.columns.prefix(4))
        if columns.isEmpty {
            NotebookCalculatorPreviewCard(kind: .data)
        } else {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: NotebookPreviewCalculator.data.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.teal)
                    Text("数据计算器")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(document.table.columns.count) 列 · \(document.table.rowIDs.count) 行")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Divider()
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        ForEach(columns, id: \.id) { column in
                            Text(column.name).font(.caption.weight(.semibold)).lineLimit(1)
                        }
                    }
                    ForEach(Array(document.table.rowIDs.prefix(6).indices), id: \.self) { row in
                        GridRow {
                            ForEach(columns, id: \.id) { column in
                                Text(cellText(column.cells[row])).font(.caption.monospacedDigit()).lineLimit(1)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
            .clipShape(shape)
            .accessibilityLabel("数据表预览")
        }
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
