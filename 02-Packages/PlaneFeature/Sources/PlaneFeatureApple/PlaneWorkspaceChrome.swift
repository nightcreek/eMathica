import ProductUI
import ProductUIApple
import SwiftUI

enum PlaneCanvasDisplayMode: CaseIterable, Equatable {
    case real, complexPlane, complexModulus

    static func resolved(
        override: Self?, selectedIsComplex: Bool,
        canShowComplexSurface: Bool, supportsComplexView: Bool
    ) -> Self {
        guard supportsComplexView else { return .real }
        switch override {
        case .complexModulus: return canShowComplexSurface ? .complexModulus : .complexPlane
        case .complexPlane: return .complexPlane
        case .real: return .real
        case nil: return selectedIsComplex ? .complexPlane : .real
        }
    }

    var id: String {
        switch self {
        case .real: "plane-canvas-mode-real"
        case .complexPlane: "plane-canvas-mode-complex"
        case .complexModulus: "plane-complex-3d-toggle"
        }
    }

    var title: String {
        switch self {
        case .real: "实数平面"
        case .complexPlane: "二维复平面"
        case .complexModulus: "三维复模"
        }
    }

    var icon: String {
        switch self {
        case .real: "chart.xyaxis.line"
        case .complexPlane: "square.grid.2x2"
        case .complexModulus: "cube"
        }
    }

    func toolbarItem(
        current: Self, supportsComplexView: Bool, canShowComplexSurface: Bool,
        action: @escaping @MainActor (Self) -> Void
    ) -> WorkspaceToolbarMenuItem {
        WorkspaceToolbarMenuItem(
            id: id, systemImage: icon,
            label: self == .complexModulus && !canShowComplexSurface ? "三维复模（先选中可见的复模对象）" : title,
            isSelected: self == current,
            isEnabled: self == .real || (supportsComplexView && (self != .complexModulus || canShowComplexSurface)),
            action: { action(self) }
        )
    }
}

enum PlaneGeometryToolDestination: Equatable {
    case workspace
    case newCircle

    static func toolbarMenu(
        onOpen: @escaping @MainActor (Self) -> Void
    ) -> WorkspaceToolbarMenu {
        WorkspaceToolbarMenu(
            id: "plane-geometry-tools",
            glyph: .text("几何"),
            label: "几何工具",
            style: .capsule(showsDropdownIndicator: true),
            items: [
                WorkspaceToolbarMenuItem(
                    id: "plane-geometry-circle",
                    systemImage: "circle",
                    label: "通过坐标新建圆",
                    action: { onOpen(.newCircle) }
                ),
                WorkspaceToolbarMenuItem(
                    id: "plane-geometry-point",
                    systemImage: "point.3.connected.trianglepath.dotted",
                    label: "管理几何对象",
                    action: { onOpen(.workspace) }
                ),
            ]
        )
    }
}

struct PlaneWorkspaceChrome: View {
    @ObservedObject var workspace: PlaneWorkspaceModel
    @Binding var showsExpressions: Bool
    @Binding var showsKeyboard: Bool
    @Binding var showsInspector: Bool
    let canUndo: Bool
    let canRedo: Bool
    let canvasMode: PlaneCanvasDisplayMode
    let supportsComplexView: Bool
    let canShowComplexSurface: Bool
    let onChangeCanvasMode: @MainActor (PlaneCanvasDisplayMode) -> Void
    let onSave: @MainActor () -> Void
    let onOpen: @MainActor () -> Void
    let onRestoreOpened: @MainActor () -> Void
    let onOpenGeometry: @MainActor (PlaneGeometryToolDestination) -> Void

    private var selectedPlot: PlaneRealtimePlotModel { workspace.selectedPlot }

    var body: some View {
        WorkspaceTopToolbar(configuration: toolbarConfiguration)
    }

    private var toolbarConfiguration: WorkspaceToolbarConfiguration {
        WorkspaceToolbarConfiguration(
            leading: [
                .panelToggle(
                    id: "plane-object-list-toggle",
                    systemImage: "sidebar.left",
                    label: "对象区",
                    isActive: showsExpressions,
                    action: { showsExpressions.toggle() }
                ),
                .fileMenu(
                    id: "plane-file-menu",
                    onOpen: onOpen,
                    onSave: onSave,
                    onRestoreOpened: onRestoreOpened
                ),
            ],
            center: [
                .menu(WorkspaceToolbarMenu(
                    id: "plane-canvas-tools",
                    systemImage: workspace.canvasTool == .select ? "cursorarrow" : "hand.draw",
                    label: "画布操作",
                    isActive: true,
                    style: .capsule(showsDropdownIndicator: true),
                    items: [
                        WorkspaceToolbarMenuItem(
                            id: "plane-canvas-select",
                            systemImage: "cursorarrow",
                            label: "选择对象",
                            isSelected: workspace.canvasTool == .select,
                            action: { workspace.selectCanvasTool(.select) }
                        ),
                        WorkspaceToolbarMenuItem(
                            id: "plane-canvas-pan",
                            systemImage: "hand.draw",
                            label: "画布平移",
                            isSelected: workspace.canvasTool == .pan,
                            action: { workspace.selectCanvasTool(.pan) }
                        ),
                    ]
                )),
                .menu(PlaneGeometryToolDestination.toolbarMenu(onOpen: onOpenGeometry)),
                .menu(WorkspaceToolbarMenu(
                    id: "plane-function-tools",
                    glyph: .text("f(x)"),
                    label: "函数对象构建",
                    style: .capsule(showsDropdownIndicator: true),
                    items: [
                        WorkspaceToolbarMenuItem(
                            id: "plane-function-explicit",
                            systemImage: "function",
                            label: "显函数",
                            isSelected: selectedPlot.curveAuthoringMode == .explicit,
                            action: { workspace.add(.explicit) }
                        ),
                        WorkspaceToolbarMenuItem(
                            id: "plane-function-parametric",
                            systemImage: "point.3.connected.trianglepath.dotted",
                            label: "参数曲线",
                            isSelected: selectedPlot.curveAuthoringMode == .parametric,
                            action: { workspace.add(.parametric) }
                        ),
                        WorkspaceToolbarMenuItem(
                            id: "plane-function-polar",
                            systemImage: "circle",
                            label: "极坐标曲线",
                            isSelected: selectedPlot.curveAuthoringMode == .polar,
                            action: { workspace.add(.polar) }
                        ),
                        WorkspaceToolbarMenuItem(
                            id: "plane-function-slider",
                            systemImage: "slider.horizontal.3",
                            label: "新增滑动条",
                            action: { workspace.addSlider() }
                        ),
                    ]
                )),
                .menu(WorkspaceToolbarMenu(
                    id: "plane-canvas-display-menu",
                    glyph: .text("视图"),
                    label: "画布视图：\(canvasMode.title)",
                    isActive: canvasMode != .real,
                    style: .capsule(showsDropdownIndicator: true),
                    items: PlaneCanvasDisplayMode.allCases.map { mode in
                        mode.toolbarItem(
                            current: canvasMode, supportsComplexView: supportsComplexView,
                            canShowComplexSurface: canShowComplexSurface, action: onChangeCanvasMode
                        )
                    }
                )),
            ],
            trailing: [
                .menu(WorkspaceToolbarMenu(
                    id:"plane-keyboard-diagnostics",systemImage:"keyboard",
                    label:"键盘日志",isActive:workspace.keyboardLoggingEnabled,
                    style:.capsule(showsDropdownIndicator:true),
                    items:[
                        WorkspaceToolbarMenuItem(id:"plane-keyboard-log-toggle",systemImage:"record.circle",
                            label:workspace.keyboardLoggingEnabled ? "暂停本地记录":"开启本地记录",
                            action:workspace.toggleKeyboardLogging),
                        WorkspaceToolbarMenuItem(id:"plane-keyboard-log-export",systemImage:"square.and.arrow.up",
                            label:"导出键盘日志（JSON）",action:workspace.exportKeyboardLogging),
                        WorkspaceToolbarMenuItem(id:"plane-keyboard-log-clear",systemImage:"trash",
                            label:"清空本次日志",action:workspace.clearKeyboardLogging),
                    ]
                )),
                .undoButton(
                    id: "plane-undo",
                    isEnabled: canUndo,
                    action: { selectedPlot.undoWorkspaceFormula() }
                ),
                .redoButton(
                    id: "plane-redo",
                    isEnabled: canRedo,
                    action: { selectedPlot.redoWorkspaceFormula() }
                ),
                .panelToggle(
                    id: "plane-inspector-toggle",
                    systemImage: "slider.horizontal.3",
                    label: "检查器",
                    isActive: showsInspector,
                    action: { showsInspector.toggle() }
                ),
            ],
            leadingAccessibilityLabel: "作品操作",
            centerAccessibilityLabel: "画布、几何与函数工具",
            trailingAccessibilityLabel: "编辑与检查器操作"
        )
    }
}
