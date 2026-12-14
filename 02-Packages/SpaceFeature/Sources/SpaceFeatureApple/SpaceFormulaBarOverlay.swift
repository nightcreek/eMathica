#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import Combine
import Formula
import FormulaUI
import FormulaUIApple
import MathKeyboard
import MathKeyboardApple
import ProductUIApple
import SpaceFeature
import SwiftUI

typealias SpaceFormulaComponentOption = FormulaComponentOption

/// Plane-style floating bottom formula bar & collapsible math keyboard for Space.
/// Mirrors `PlaneRealtimePlotInputOverlay`: `FormulaPreviewGlass` houses the
/// top action controls and `FormulaAuthoringSurface`, and passes directly as
/// `topAccessory` into `MathKeyboardView` when the keyboard is open.
struct SpaceFormulaBarOverlay: View {
    let modeSignature: String
    let formulaSummary: String
    let statusText: String
    let isError: Bool
    let hasUnplottedChanges: Bool
    let components: [FormulaComponentOption]
    let activeComponentID: String?
    let onSelectComponent: ((String) -> Void)?
    @Binding var formula: Formula
    @Binding var sourceText: String
    @Binding var isEditing: Bool
    @Binding var showsKeyboard: Bool
    let onSubmitKeyboardTuple: ((Formula) -> Bool)?
    let onSubmit: () -> Void
    let onDraftPreview: (Formula?) -> Void
    let onDiscardDraftPreview: () -> Void

    @StateObject private var editorModel: SpaceFormulaEditorModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.calculatorUsesExternalKeyboard) private var usesExternalKeyboard
    @Environment(\.spaceExternalMathKeyboardRelay) private var externalRelay
    @Environment(\.spaceExternalMathKeyboardInset) private var externalKeyboardInset
    @State private var externalRecipient = UUID()
    @State private var draftError: String?

    private var externalDeliveries: AnyPublisher<SpaceEmbeddedMathKeyboardRelay.Delivery, Never> {
        guard usesExternalKeyboard, let externalRelay else { return Empty().eraseToAnyPublisher() }
        return externalRelay.deliveries
    }

    private let maximumKeyboardWidth: CGFloat = 1_120
    private let maximumKeyboardHeight: CGFloat = 330

    private var keyboardAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.88)
    }

    init(
        modeSignature: String,
        formulaSummary: String,
        statusText: String,
        isError: Bool,
        hasUnplottedChanges: Bool,
        components: [FormulaComponentOption] = [],
        activeComponentID: String? = nil,
        onSelectComponent: ((String) -> Void)? = nil,
        formula: Binding<Formula>,
        sourceText: Binding<String>,
        isEditing: Binding<Bool>,
        showsKeyboard: Binding<Bool>,
        onSubmitKeyboardTuple: ((Formula) -> Bool)? = nil,
        onDraftPreview: @escaping (Formula?) -> Void = { _ in },
        onDiscardDraftPreview: @escaping () -> Void = {},
        onSubmit: @escaping () -> Void
    ) {
        self.modeSignature = modeSignature
        self.formulaSummary = formulaSummary
        self.statusText = statusText
        self.isError = isError
        self.hasUnplottedChanges = hasUnplottedChanges
        self.components = components
        self.activeComponentID = activeComponentID
        self.onSelectComponent = onSelectComponent
        self._formula = formula
        self._sourceText = sourceText
        self._isEditing = isEditing
        self._showsKeyboard = showsKeyboard
        self.onSubmitKeyboardTuple = onSubmitKeyboardTuple
        self.onSubmit = onSubmit
        self.onDraftPreview = onDraftPreview
        self.onDiscardDraftPreview = onDiscardDraftPreview
        _editorModel = StateObject(wrappedValue: try! SpaceFormulaEditorModel(formula: formula.wrappedValue))
    }

    var body: some View {
        GeometryReader { geometry in
            let renderedWidth = max(1, min(maximumKeyboardWidth, geometry.size.width - 32))
            let plan = editorModel.layout.plan.bounds.size
            let planWidth = max(1, CGFloat(plan.width))
            let planHeight = CGFloat(plan.height)
            let formulaScale = min(1, max(1, renderedWidth - 56) / planWidth)
            let desiredFormulaHeight = max(52, planHeight * formulaScale + 36)
            let formulaContentHeight = min(desiredFormulaHeight, max(52, geometry.size.height * 0.32))
            let editing = isEditing || showsKeyboard || usesExternalKeyboard
            let previewHeight = formulaContentHeight + (editing ? 56 : 52)
            let availableKeyboardHeight = max(110, min(maximumKeyboardHeight,
                geometry.size.height - previewHeight - 14 - 32))
            let keyboardMetrics = MathKeyboardView.boardMetrics(
                in: CGSize(width: renderedWidth, height: availableKeyboardHeight))
            let showsInternalKeyboard = !usesExternalKeyboard && showsKeyboard

            ZStack(alignment: .bottom) {
                if !usesExternalKeyboard {
                    // Keep MathKeyboardView mounted so toggling uses a pure GPU slide with zero glass-view creation spike.
                    MathKeyboardView(
                        panelMaterialStrength: 0.28,
                        topAccessory: nil,
                        onCancelEditing: { withAnimation(keyboardAnimation) { cancelEditing() } },
                        onIntent: receiveKeyboardIntent
                    )
                    .frame(width: renderedWidth, height: availableKeyboardHeight, alignment: .bottom)
                    .offset(y: showsInternalKeyboard ? 0 : availableKeyboardHeight + 36)
                    .opacity(showsInternalKeyboard ? 1 : 0)
                    .allowsHitTesting(showsInternalKeyboard)
                    .accessibilityHidden(!showsInternalKeyboard)
                }

                Group {
                    if editing {
                        formulaPreview(contentHeight: formulaContentHeight, editing: true)
                    } else {
                        Button {
                            withAnimation(keyboardAnimation) { isEditing = true; showsKeyboard = true }
                        } label: {
                            formulaPreview(contentHeight: formulaContentHeight, editing: false)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("编辑所选公式")
                        .accessibilityIdentifier("space-function-entry-idle")
                    }
                }
                .frame(width: renderedWidth, height: previewHeight)
                .offset(y: showsInternalKeyboard ? -(keyboardMetrics.height + keyboardMetrics.keyGap)
                    : (usesExternalKeyboard ? -externalKeyboardInset : 0))
            }
            .animation(keyboardAnimation, value: showsInternalKeyboard)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .onAppear { if usesExternalKeyboard { externalRelay?.attach(externalRecipient) } }
        .onDisappear {
            externalRelay?.detach(externalRecipient)
            onDiscardDraftPreview()
        }
        .onChange(of: editorModel.formula.basis) { _, _ in publishDraftPreview() }
        .onChange(of: editorModel.activeRunText) { _, _ in publishDraftPreview() }
        .onReceive(externalDeliveries) { delivery in
            guard delivery.recipient == externalRecipient else { return }
            switch delivery.input {
            case .intent(let intent): receiveKeyboardIntent(intent)
            case .cancel: cancelEditing()
            }
        }
        .onChange(of: formula) { _, value in
            if value.content != editorModel.formula.content {
                editorModel.replaceFormula(value)
            }
        }

    }

    private func formulaPreview(contentHeight: CGFloat, editing: Bool) -> some View {
        let blank = editorModel.formula.content.isEmpty && (editorModel.activeRunText?.isEmpty ?? true)
        return WorkspaceFormulaPreviewPanel(
            contentHeight: contentHeight, editing: editing, showsKeyboard: showsKeyboard,
            canConfirm: !blank, identifierPrefix: "space-preview",
            onToggleKeyboard: usesExternalKeyboard ? nil : { withAnimation(keyboardAnimation) { showsKeyboard.toggle() } },
            onCancel: cancelEditing, onConfirm: confirmAndPlot
        ) {
            if !components.isEmpty && !SpaceKeyboardParametricFormula.hasTopLevelTuple(in: editorModel.formula) {
                FormulaComponentPillBar(components: components, activeComponentID: activeComponentID,
                                        onSelect: { onSelectComponent?($0) })
            }
            if isError || draftError != nil {
                Text(draftError ?? statusText).font(.caption).foregroundStyle(.red).lineLimit(1)
            } else if hasUnplottedChanges {
                Text("回车确认绘制").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        } formulaContent: {
            if editing {
                FormulaAuthoringSurface(
                    layout: editorModel.layout, formulaBasis: editorModel.formula.basis,
                    caretRect: editorModel.caretRect, selectionRects: editorModel.selectionRects,
                    style: FormulaRenderStyle(
                        glyphColor: NSColor.labelColor.cgColor, ruleColor: NSColor.labelColor.cgColor,
                        selectionColor: NSColor.selectedTextBackgroundColor.withAlphaComponent(0.3).cgColor,
                        caretColor: NSColor.labelColor.cgColor
                    ),
                    onEvent: receiveAuthoringEvent,
                    onPointer: editorModel.select, onDragSelection: editorModel.extendPointerSelection,
                    onVerticalMove: editorModel.moveVertically, onSelectAll: editorModel.selectAll,
                    onExtendSelection: editorModel.extendSelection, onDeleteForward: editorModel.deleteForward,
                    focusesOnMount: true, onPhysicalKey: receivePhysicalKey
                )
                .accessibilityLabel("公式编辑")
                .accessibilityIdentifier("space-function-entry")
                .accessibilityValue(editorModel.accessibilityValue)
            } else if !blank {
                FormulaAuthoringSurface(
                    layout: editorModel.layout, formulaBasis: editorModel.formula.basis,
                    caretRect: nil, selectionRects: [],
                    style: FormulaRenderStyle(
                        glyphColor: NSColor.labelColor.cgColor, ruleColor: NSColor.labelColor.cgColor,
                        selectionColor: NSColor.clear.cgColor, caretColor: NSColor.clear.cgColor
                    ),
                    onEvent: { _ in }, onPointer: { _ in nil }, onDragSelection: { _, _ in },
                    onVerticalMove: { _ in }, onSelectAll: {}, onExtendSelection: { _ in }, onDeleteForward: {}
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            } else {
                Color.clear.accessibilityHidden(true)
            }
        }
    }

    private func publishDraftPreview() {
        guard isEditing || usesExternalKeyboard,
              let draft = editorModel.draftPreviewFormula(), draft.content != formula.content else {
            onDraftPreview(nil)
            return
        }
        onDraftPreview(draft)
    }

    private func cancelEditing() {
        onDiscardDraftPreview()
        draftError = nil
        editorModel.replaceFormula(formula)
        showsKeyboard = false
        isEditing = false
    }

    private func receiveKeyboardIntent(_ intent: MathKeyboardIntent) {
        draftError = nil
        if onSubmitKeyboardTuple != nil,
           intent == .insertNamedOperation(.parametric) || intent == .insertNamedOperation(.parametricThreeDimensional) {
            guard let empty = try? Formula(content: []) else { return }
            // A tuple is a new full-formula draft. Keep the previous committed
            // scalar bindings intact so cancel or rejected input restores them.
            editorModel.replaceFormula(empty)
            editorModel.receiveKeyboardIntent(.insertNamedOperation(.parametricThreeDimensional))
        } else if intent == .confirm {
            confirmAndPlot()
        } else {
            editorModel.receiveKeyboardIntent(intent)
        }
    }

    private func receivePhysicalKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        if flags.contains(.command) {
            guard event.charactersIgnoringModifiers?.lowercased() == "z" else { return false }
            receiveKeyboardIntent(flags.contains(.shift) ? .redo : .undo)
            return true
        }
        guard !flags.contains(.control) else { return false }
        switch event.keyCode {
        case 53: cancelEditing(); return true
        case 36, 76: confirmAndPlot(); return true
        default: break
        }
        let relation: FormulaOperator
        switch event.characters {
        case "=": relation = .equal
        case "<": relation = .lessThan
        case ">": relation = .greaterThan
        case "≤": relation = .lessThanOrEqual
        case "≥": relation = .greaterThanOrEqual
        case "≠": relation = .notEqual
        default: return false
        }
        editorModel.send(.explicitVirtualKey(.insertTypedOperation(relation)))
        return true
    }

    private func receiveAuthoringEvent(_ event: FormulaAuthoringInputEvent) {
        switch event {
        case .boundary(.enter), .boundary(.explicitCommit):
            confirmAndPlot()
        default:
            editorModel.send(event)
        }
    }

    private func confirmAndPlot() {
        editorModel.send(.boundary(.explicitCommit))
        if let onSubmitKeyboardTuple,
           SpaceKeyboardParametricFormula.hasTopLevelTuple(in: editorModel.formula) {
            if onSubmitKeyboardTuple(editorModel.formula) {
                editorModel.replaceFormula(formula)
                isEditing = false
                showsKeyboard = false
            } else if !isError {
                draftError = "补全 x、y、z；用 t 输入曲线，或用 u、v 输入曲面。"
            }
            return
        }
        guard !editorModel.formula.content.isEmpty else { return }
        formula = editorModel.formula
        sourceText = SpaceParametricCurveNotationProjection.coordinate(editorModel.formula) ?? "结构化公式"
        onSubmit()
        isEditing = false
        showsKeyboard = false
    }
}
#endif
