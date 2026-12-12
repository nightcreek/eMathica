#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import Formula
import FormulaUI
import FormulaUIApple
import Geometry
import ProductUIApple
import SwiftUI

/// Floating glass panel bed for Space workspace overlays, blocking pointer/scroll
/// events from falling through to the underlying 3D SceneKit viewport.
struct SpaceGlassPanel<Content: View>: View {
    let configuration: GlassPanelConfiguration
    let cornerRadius: CGFloat
    @ViewBuilder var content: Content

    init(
        configuration: GlassPanelConfiguration = .popup,
        cornerRadius: CGFloat = 22,
        @ViewBuilder content: () -> Content
    ) {
        self.configuration = configuration
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        GlassBed(configuration: configuration, shape: shape, blocksUnderlyingPointer: true) {
            content
        }
        .contentShape(shape)
    }
}

/// Plane-style circular visibility toggle button for Space objects.
struct SpaceObjectVisibilityColorButton: View {
    let isVisible: Bool
    let color: Color
    let accessibilityLabel: String
    let onToggleVisibility: () -> Void

    var body: some View {
        Button(action: onToggleVisibility) {
            Circle()
                .fill(isVisible ? color : .clear)
                .frame(width: 18, height: 18)
                .overlay {
                    Circle()
                        .stroke(color, lineWidth: 1.8)
                }
                .padding(3)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(accessibilityLabel)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Renders a committed `Formula` using `CoreTextFormulaLayoutMetrics` + `CoreGraphicsFormulaRenderer`,
/// matching Plane's `PlaneCommittedFormula`.
struct SpaceCommittedFormulaView: View {
    let formula: Formula
    let fallbackText: String
    var maxScale: CGFloat = 0.82

    private var layout: CoreTextFormulaLayout? {
        guard let font = try? CoreTextFormulaFont.xitsMath(size: 20) else { return nil }
        let metrics = CoreTextFormulaLayoutMetrics(font: font, revision: 1)
        let request = LayoutRequest(availableWidth: 640)
        return try? metrics.makeLayout {
            try FormulaLayoutEngine.makePlan(for: formula, metrics: $0, request: request)
        }
    }

    var body: some View {
        if let layout {
            SwiftUI.Canvas { context, size in
                let bounds = layout.plan.bounds
                let width = max(1, bounds.size.width)
                let height = max(1, bounds.size.height)
                let scale = min(maxScale, min(size.width / width, size.height / height))
                guard scale.isFinite, scale > 0 else { return }
                context.withCGContext { cg in
                    let ink = NSColor.labelColor.cgColor
                    cg.translateBy(x: -bounds.minX * scale, y: (size.height + height * scale) / 2)
                    cg.scaleBy(x: scale, y: -scale)
                    try? CoreGraphicsFormulaRenderer().draw(
                        plan: layout.plan,
                        resources: layout.fontResources,
                        in: cg,
                        style: FormulaRenderStyle(glyphColor: ink, ruleColor: ink, caretColor: ink)
                    )
                }
            }
            .accessibilityHidden(true)
        } else {
            Text(fallbackText)
                .font(.system(.callout, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}

struct SpaceObjectRowComponent: Identifiable {
    let id: String
    let label: String
    let formula: Formula
    let fallbackText: String
    let onTap: () -> Void
}

/// Plane-style object row for Space 对象区:
/// `[visibility circle] [label  rendered formula(s)] [...]`
struct SpaceObjectRowView: View {
    let isVisible: Bool
    let isSelected: Bool
    let color: Color
    let visibilityAccessibilityLabel: String
    let components: [SpaceObjectRowComponent]
    let onToggleVisibility: () -> Void
    let onInspect: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 7) {
            SpaceObjectVisibilityColorButton(
                isVisible: isVisible,
                color: color,
                accessibilityLabel: visibilityAccessibilityLabel,
                onToggleVisibility: onToggleVisibility
            )

            VStack(alignment: .leading, spacing: 4) {
                ForEach(components) { component in
                    HStack(alignment: .center, spacing: 6) {
                        Text(component.label)
                            .font(.system(.callout, design: .serif))
                            .foregroundStyle(.secondary)
                        Button(action: component.onTap) {
                            SpaceCommittedFormulaView(
                                formula: component.formula,
                                fallbackText: component.fallbackText
                            )
                            .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 30, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onInspect) {
                Image(systemName: "ellipsis")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("更多属性")
            .accessibilityLabel("更多属性")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            isSelected ? Color.primary.opacity(0.08) : Color.clear,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }
}

/// Shared spatial-points section rendered inside the Space 对象区 panel when points exist.
struct SpaceSpatialPointsPanelSection: View {
    private struct EditingPointItem: Identifiable {
        let point: GeometrySpatialPoint<UUID>
        var id: UUID { point.id }
    }

    let store: SpaceSpatialPointStore
    let onPointChange: (() -> Void)?
    @State private var isShowingAddSheet = false
    @State private var editingPoint: EditingPointItem?
    @State private var actionError: String?

    init(store: SpaceSpatialPointStore, onPointChange: (() -> Void)? = nil) {
        self.store = store
        self.onPointChange = onPointChange
    }

    var body: some View {
        Group {
            if !store.points.isEmpty || store.pointMoveModeEnabled || !store.pointMoveStatus.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(store.points, id: \.id) { point in
                        WorkspaceObjectRow(cornerRadius: 14) {
                            Circle()
                                .fill(Color.teal)
                                .frame(width: 14, height: 14)
                        } content: {
                            HStack(spacing: 6) {
                                Text(point.label)
                                    .font(.callout.weight(.medium))
                                Text("(\(SpaceSpatialPointCoordinates.exactText(point.definition.x.numerator, point.definition.x.denominator)), \(SpaceSpatialPointCoordinates.exactText(point.definition.y.numerator, point.definition.y.denominator)), \(SpaceSpatialPointCoordinates.exactText(point.definition.z.numerator, point.definition.z.denominator)))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        } trailingActions: {
                            Button {
                                editingPoint = EditingPointItem(point: point)
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .help("编辑 \(point.label)")
                            .accessibilityLabel("编辑 \(point.label)")

                            Button(role: .destructive) {
                                remove(point.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .help("删除 \(point.label)")
                            .accessibilityLabel("删除 \(point.label)")
                        }
                    }

                    if store.pointMoveModeEnabled, let constraint = store.pointMoveConstraint {
                        HStack(spacing: 6) {
                            Image(systemName: "move.3d")
                                .foregroundStyle(.orange)
                            Text("拖动点 · \(constraint.rawValue.uppercased()) 平面")
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("退出") {
                                store.pointMoveModeEnabled = false
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    if !store.pointMoveStatus.isEmpty {
                        Text(store.pointMoveStatus)
                            .font(.caption2)
                            .foregroundStyle(store.pointMoveStatusIsError ? .red : .secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
        .sheet(isPresented: $isShowingAddSheet) {
            SpaceSpatialPointAddSheet { x, y, z in
                _ = try store.addPoint(x: x, y: y, z: z)
                onPointChange?()
            }
        }
        .sheet(item: $editingPoint) { item in
            SpaceSpatialPointEditSheet(point: item.point) { x, y, z in
                try store.updatePoint(item.point.id, x: x, y: y, z: z)
                onPointChange?()
            }
        }
        .alert("三维点操作失败", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("确定", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
    }

    private func remove(_ id: UUID) {
        do {
            try store.removePoint(id)
            onPointChange?()
        } catch {
            actionError = error.localizedDescription
        }
    }
}
#endif
