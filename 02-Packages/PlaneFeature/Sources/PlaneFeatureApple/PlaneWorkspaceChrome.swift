import ProductUI
import ProductUIApple
import SwiftUI

struct PlaneWorkspaceChrome: View {
    @ObservedObject var workspace: PlaneWorkspaceModel
    @Binding var showsExpressions: Bool
    @Binding var showsKeyboard: Bool
    @Binding var showsInspector: Bool
    let canUndo: Bool
    let canRedo: Bool
    let onSave: @MainActor () -> Void
    let onOpen: @MainActor () -> Void
    let onRestoreOpened: @MainActor () -> Void
    let onOpenGeometry: @MainActor () -> Void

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
                .menu(WorkspaceToolbarMenu(
                    id: "plane-geometry-tools",
                    glyph: .dot(size: 5),
                    label: "几何对象构建",
                    style: .capsule(showsDropdownIndicator: true),
                    items: [
                        WorkspaceToolbarMenuItem(
                            id: "plane-geometry-point",
                            systemImage: "circle",
                            label: "点与过点圆构建",
                            action: onOpenGeometry
                        ),
                        WorkspaceToolbarMenuItem(
                            id: "plane-geometry-circle",
                            systemImage: "circle.dotted",
                            label: "圆构建工作区",
                            action: onOpenGeometry
                        ),
                    ]
                )),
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
