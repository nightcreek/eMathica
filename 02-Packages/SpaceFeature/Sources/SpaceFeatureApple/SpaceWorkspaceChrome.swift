#if canImport(SwiftUI) && canImport(AppKit)
import ProductUI
import ProductUIApple
import SpaceFeature
import SwiftUI

public enum SpaceWorkspaceMode: String, CaseIterable, Identifiable, Sendable {
    case explicitSurface
    case parametricCurve
    case parametricSurface
    case implicitSurface

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .explicitSurface: "显式曲面"
        case .parametricCurve: "参数曲线"
        case .parametricSurface: "参数曲面"
        case .implicitSurface: "隐式曲面"
        }
    }

    public var equationSignature: String {
        switch self {
        case .explicitSurface: "z = f(x, y)"
        case .parametricCurve: "(x(t), y(t), z(t))"
        case .parametricSurface: "(x(u, v), y(u, v), z(u, v))"
        case .implicitSurface: "F(x, y, z) = 0"
        }
    }

    public var systemImage: String {
        switch self {
        case .explicitSurface: "square.3.layers.3d"
        case .parametricCurve: "point.3.connected.trianglepath.dotted"
        case .parametricSurface: "globe"
        case .implicitSurface: "cube.transparent"
        }
    }
}

struct SpaceWorkspaceChrome: View {
    @Binding var mode: SpaceWorkspaceMode
    @Binding var showsObjects: Bool
    @Binding var showsInspector: Bool
    @Binding var showsComparisonView: Bool
    let pointStore: SpaceSpatialPointStore
    let isWorking: Bool
    let showsReferenceGeometry: Bool
    let canFramePlot: Bool
    let onOpen: @MainActor () -> Void
    let onSave: @MainActor () -> Void
    let onSaveAs: @MainActor () -> Void
    let onFramePlot: @MainActor () -> Void
    let onResetView: @MainActor () -> Void
    let onToggleReferenceGeometry: @MainActor () -> Void
    let onAddSpatialPoint: @MainActor () -> Void
    let onUndo: @MainActor () -> Void
    let onRedo: @MainActor () -> Void

    var body: some View {
        WorkspaceTopToolbar(configuration: toolbarConfiguration)
    }

    private var toolbarConfiguration: WorkspaceToolbarConfiguration {
        var viewMenuItems: [WorkspaceToolbarMenuItem] = [
            WorkspaceToolbarMenuItem(
                id: "space-tool-orbit",
                systemImage: "cursorarrow",
                label: "旋转与浏览视角",
                isSelected: !pointStore.pointMoveModeEnabled,
                action: { pointStore.pointMoveModeEnabled = false }
            ),
            WorkspaceToolbarMenuItem(
                id: "space-tool-move-xy",
                systemImage: "move.3d",
                label: "拖动三维点 (XY 平面)",
                isSelected: pointStore.pointMoveModeEnabled && pointStore.pointMoveConstraint == .xy,
                isEnabled: !pointStore.points.isEmpty,
                action: {
                    pointStore.pointMoveConstraint = .xy
                    pointStore.pointMoveModeEnabled = true
                }
            ),
            WorkspaceToolbarMenuItem(
                id: "space-tool-move-xz",
                systemImage: "move.3d",
                label: "拖动三维点 (XZ 平面)",
                isSelected: pointStore.pointMoveModeEnabled && pointStore.pointMoveConstraint == .xz,
                isEnabled: !pointStore.points.isEmpty,
                action: {
                    pointStore.pointMoveConstraint = .xz
                    pointStore.pointMoveModeEnabled = true
                }
            ),
            WorkspaceToolbarMenuItem(
                id: "space-tool-move-yz",
                systemImage: "move.3d",
                label: "拖动三维点 (YZ 平面)",
                isSelected: pointStore.pointMoveModeEnabled && pointStore.pointMoveConstraint == .yz,
                isEnabled: !pointStore.points.isEmpty,
                action: {
                    pointStore.pointMoveConstraint = .yz
                    pointStore.pointMoveModeEnabled = true
                }
            ),
            WorkspaceToolbarMenuItem(
                id: "space-tool-frame-plot",
                systemImage: "viewfinder",
                label: "居中图形",
                isEnabled: canFramePlot,
                action: onFramePlot
            ),
            WorkspaceToolbarMenuItem(
                id: "space-tool-reset-view",
                systemImage: "arrow.counterclockwise",
                label: "重置视角",
                action: onResetView
            ),
            WorkspaceToolbarMenuItem(
                id: "space-tool-axes-grid",
                systemImage: "grid",
                label: "显示坐标轴与网格",
                isSelected: showsReferenceGeometry,
                action: onToggleReferenceGeometry
            ),
        ]

        if mode == .explicitSurface {
            viewMenuItems.append(
                WorkspaceToolbarMenuItem(
                    id: "space-tool-comparison-view",
                    systemImage: "rectangle.split.2x1",
                    label: "双视图对比",
                    isSelected: showsComparisonView,
                    action: { showsComparisonView.toggle() }
                )
            )
        }

        return WorkspaceToolbarConfiguration(
            leading: [
                .panelToggle(
                    id: "space-object-list-toggle",
                    systemImage: "sidebar.left",
                    label: "对象区",
                    isActive: showsObjects,
                    action: { showsObjects.toggle() }
                ),
                .fileMenu(
                    id: "space-file-menu",
                    isEnabled: !isWorking,
                    onOpen: onOpen,
                    onSave: onSave,
                    onSaveAs: onSaveAs
                ),
            ],
            center: [
                .menu(WorkspaceToolbarMenu(
                    id: "space-canvas-tools",
                    systemImage: pointStore.pointMoveModeEnabled ? "move.3d" : "cursorarrow",
                    label: "三维视角与点操作",
                    isActive: true,
                    style: .capsule(showsDropdownIndicator: true),
                    items: viewMenuItems
                )),
                .menu(WorkspaceToolbarMenu(
                    id: "space-geometry-tools",
                    glyph: .dot(size: 5),
                    label: "三维点构建",
                    style: .capsule(showsDropdownIndicator: true),
                    items: [
                        WorkspaceToolbarMenuItem(
                            id: "space-geometry-add-point",
                            systemImage: "plus.circle",
                            label: "添加精确三维点…",
                            action: onAddSpatialPoint
                        ),
                        WorkspaceToolbarMenuItem(
                            id: "space-geometry-show-objects",
                            systemImage: "list.bullet",
                            label: showsObjects ? "隐藏对象区" : "在对象区查看三维点 (\(pointStore.points.count))",
                            action: { showsObjects = true }
                        ),
                    ]
                )),
                .menu(WorkspaceToolbarMenu(
                    id: "space-function-tools",
                    glyph: .text("f(x,y)"),
                    label: "三维函数与曲面类型",
                    style: .capsule(showsDropdownIndicator: true),
                    items: SpaceWorkspaceMode.allCases.map { item in
                        WorkspaceToolbarMenuItem(
                            id: "space-mode-\(item.rawValue)",
                            systemImage: item.systemImage,
                            label: "\(item.title)  \(item.equationSignature)",
                            isSelected: mode == item,
                            action: { mode = item }
                        )
                    }
                )),
            ],
            trailing: [
                .undoButton(
                    id: "space-undo",
                    isEnabled: pointStore.canUndo,
                    action: onUndo
                ),
                .redoButton(
                    id: "space-redo",
                    isEnabled: pointStore.canRedo,
                    action: onRedo
                ),
                .panelToggle(
                    id: "space-inspector-toggle",
                    systemImage: "slider.horizontal.3",
                    label: "检查器",
                    isActive: showsInspector,
                    action: { showsInspector.toggle() }
                ),
            ],
            leadingAccessibilityLabel: "作品操作",
            centerAccessibilityLabel: "视角、三维点与曲面类型工具",
            trailingAccessibilityLabel: "编辑与检查器操作"
        )
    }
}
#endif
