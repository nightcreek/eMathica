import CanvasApple
#if canImport(SwiftUI) && canImport(AppKit)
import Formula
import ProductUIApple
import SpaceFeature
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
    let stageKeyboardTuple: @MainActor (Formula, SpaceWorkspaceMode) -> Bool
    let takeKeyboardTuple: @MainActor (SpaceWorkspaceMode) -> Formula?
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
    let hasObjects: Bool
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
    var onSubmitKeyboardTuple: ((Formula) -> Bool)? = nil
    var stageKeyboardTuple: ((Formula, SpaceWorkspaceMode) -> Bool)? = nil
    var draftRanges: [String] = []
    var draftNotation: ((Formula) -> Formula?)? = nil

    @ViewBuilder var viewport: Viewport
    @ViewBuilder var objectsContent: ObjectsContent
    @ViewBuilder var inspectorContent: InspectorContent

    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var liveDraft = SpaceFormulaDraftPreviewController()

    private func submitKeyboardTuple(_ formula: Formula) -> Bool {
        guard let target = SpaceWorkspaceSession.keyboardTupleMode(formula, current: mode) else { return false }
        if target != mode, let stageKeyboardTuple {
            let accepted = stageKeyboardTuple(formula, target)
            if accepted { liveDraft.clear() }
            return accepted
        }
        let previous = pointStore.latestAuthoredPlotID
        let accepted = onSubmitKeyboardTuple?(formula) ?? false
        if accepted { retainConfirmedDraft(formula, previousPlotID: previous) }
        return accepted
    }

    var body: some View {
        CalculatorWorkspaceShell(
            showsObjects: showsObjects && hasObjects,
            showsInspector: showsInspector,
            objectsAccessibilityLabel: "三维对象区",
            objectsAccessibilityIdentifier: "space-object-panel",
            inspectorAccessibilityLabel: "三维检查器",
            inspectorAccessibilityIdentifier: "space-inspector-panel"
        ) {
            viewport
                .environment(\.spaceFormulaDraftPreview, visibleDraftPreview)
                .background(Color(nsColor: CalculatorCanvasPalette.background(isDark: colorScheme == .dark)))
        } toolbar: {
            SpaceWorkspaceChrome(
                mode: $hostMode,
                showsObjects: Binding(
                    get: { showsObjects && hasObjects },
                    set: { if hasObjects { showsObjects = $0 } }
                ),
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
                modePicker
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        inspectorContent
                    }
                }
                .frame(maxHeight: 440)
            }
        } bottomBar: {
            formulaBar
        }
        .onChange(of: finishedRetainedPlot) { _, id in
            if let id { liveDraft.finish(id) }
        }
    }

    private var finishedRetainedPlot: UUID? {
        guard let id = liveDraft.retainedPlotID, !pointStore.isAuthoredPlotPending(id) else { return nil }
        return id
    }

    private var visibleDraftPreview: SpaceFormulaDraftPreview? {
        finishedRetainedPlot == nil ? liveDraft.preview : nil
    }
    private var tupleHandler: ((Formula) -> Bool)? {
        guard onSubmitKeyboardTuple != nil || stageKeyboardTuple != nil else { return nil }
        return { formula in submitKeyboardTuple(formula) }
    }

    private var formulaBar: some View {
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
            onSubmitKeyboardTuple: tupleHandler,
            onDraftPreview: previewDraft,
            onDiscardDraftPreview: liveDraft.clear,
            onSubmit: {
                let input = formula
                let previous = pointStore.latestAuthoredPlotID
                onSubmitFormula()
                retainConfirmedDraft(input, previousPlotID: previous)
            }
        )
    }

    private func notationForDraft(_ formula: Formula?) -> Formula? {
        guard let formula else { return nil }
        if SpaceKeyboardParametricFormula.hasTopLevelTuple(in: formula) { return formula }
        if let draftNotation { return draftNotation(formula) }
        return formula
    }

    private func retainConfirmedDraft(_ formula: Formula, previousPlotID: UUID?) {
        let id = pointStore.latestAuthoredPlotID.flatMap { candidate in
            candidate != previousPlotID && pointStore.isAuthoredPlotPending(candidate) ? candidate : nil
        }
        liveDraft.confirm(notationForDraft(formula), mode: mode, ranges: draftRanges, plotID: id)
    }

    private func previewDraft(_ formula: Formula?) {
        liveDraft.submit(notationForDraft(formula), mode: mode, ranges: draftRanges)
    }

    private var modePicker: some View {
        Picker("图形视图", selection: $hostMode) {
            ForEach(SpaceWorkspaceMode.allCases) { option in
                Text(option.title).tag(option)
            }
        }
        .accessibilityIdentifier("space-inspector-plot-mode")
    }

}
#endif
