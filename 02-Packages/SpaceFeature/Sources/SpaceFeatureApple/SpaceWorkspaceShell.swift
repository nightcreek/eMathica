import CanvasApple
#if canImport(SwiftUI) && canImport(AppKit)
import Formula
import ProductUIApple
import SwiftUI

/// Shared host bindings passed from `SpaceFeatureHomeView` so switching between
/// Space modes preserves toolbar, panel, and editing chrome state.
struct SpaceWorkspaceHostBindings {
    @Binding var mode: SpaceWorkspaceMode
    @Binding var showsObjects: Bool
    @Binding var showsInspector: Bool
    @Binding var isEditingFormula: Bool
    @Binding var showsKeyboard: Bool
    let isWorking: Bool
    let onOpen: @MainActor () -> Void
    let onSave: @MainActor () -> Void
    let onSaveAs: @MainActor () -> Void
    let onAddSpatialPoint: @MainActor () -> Void
    let onUndo: @MainActor () -> Void
    let onRedo: @MainActor () -> Void
}

/// Plane-style full-bleed 3D workspace layout shared across all Space modes,
/// backed by `ProductUIApple.CalculatorWorkspaceShell`.
struct SpaceWorkspaceShell<Viewport: View, ObjectsContent: View, InspectorContent: View>: View {
    let mode: SpaceWorkspaceMode
    @Binding var hostMode: SpaceWorkspaceMode
    @Binding var showsObjects: Bool
    @Binding var showsInspector: Bool
    @Binding var showsComparisonView: Bool
    @Binding var isEditingFormula: Bool
    @Binding var showsKeyboard: Bool

    let pointStore: SpaceSpatialPointStore
    let isWorking: Bool
    let showsReferenceGeometry: Bool
    let canFramePlot: Bool
    let formulaSummary: String
    let statusText: String
    let isError: Bool
    let hasUnplottedChanges: Bool
    let components: [FormulaComponentOption]
    let activeComponentID: String?
    let onSelectComponent: ((String) -> Void)?
    @Binding var formula: Formula
    @Binding var sourceText: String

    let onOpen: @MainActor () -> Void
    let onSave: @MainActor () -> Void
    let onSaveAs: @MainActor () -> Void
    let onFramePlot: @MainActor () -> Void
    let onResetView: @MainActor () -> Void
    let onToggleReferenceGeometry: @MainActor () -> Void
    let onAddSpatialPoint: @MainActor () -> Void
    let onUndo: @MainActor () -> Void
    let onRedo: @MainActor () -> Void
    let onSubmitFormula: () -> Void

    @ViewBuilder var viewport: Viewport
    @ViewBuilder var objectsContent: ObjectsContent
    @ViewBuilder var inspectorContent: InspectorContent

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        CalculatorWorkspaceShell(
            showsObjects: showsObjects,
            showsInspector: showsInspector,
            objectsAccessibilityLabel: "三维对象区",
            objectsAccessibilityIdentifier: "space-object-panel",
            inspectorAccessibilityLabel: "三维检查器",
            inspectorAccessibilityIdentifier: "space-inspector-panel"
        ) {
            viewport
                .background(Color(nsColor: CalculatorCanvasPalette.background(isDark: colorScheme == .dark)))
        } toolbar: {
            SpaceWorkspaceChrome(
                mode: $hostMode,
                showsObjects: $showsObjects,
                showsInspector: $showsInspector,
                showsComparisonView: $showsComparisonView,
                pointStore: pointStore,
                isWorking: isWorking,
                showsReferenceGeometry: showsReferenceGeometry,
                canFramePlot: canFramePlot,
                onOpen: onOpen,
                onSave: onSave,
                onSaveAs: onSaveAs,
                onFramePlot: onFramePlot,
                onResetView: onResetView,
                onToggleReferenceGeometry: onToggleReferenceGeometry,
                onAddSpatialPoint: onAddSpatialPoint,
                onUndo: onUndo,
                onRedo: onRedo
            )
        } objectsContent: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("对象区")
                        .font(.headline)
                    Spacer()
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        objectsContent
                    }
                }
                .frame(maxHeight: 360)
            }
        } inspectorContent: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("检查器")
                        .font(.headline)
                    Spacer()
                    Text(mode.equationSignature)
                        .font(.system(.caption, design: .serif))
                        .foregroundStyle(.secondary)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        inspectorContent
                    }
                }
                .frame(maxHeight: 440)
            }
        } bottomBar: {
            SpaceFormulaBarOverlay(
                modeSignature: mode.equationSignature,
                formulaSummary: formulaSummary,
                statusText: statusText,
                isError: isError,
                hasUnplottedChanges: hasUnplottedChanges,
                components: components,
                activeComponentID: activeComponentID,
                onSelectComponent: onSelectComponent,
                formula: $formula,
                sourceText: $sourceText,
                isEditing: $isEditingFormula,
                showsKeyboard: $showsKeyboard,
                onSubmit: onSubmitFormula
            )
        }
    }
}
#endif
