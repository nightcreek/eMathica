#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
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
    let onSubmit: () -> Void

    @StateObject private var editorModel: SpaceFormulaEditorModel

    private let maximumKeyboardWidth: CGFloat = 1_120
    private let maximumKeyboardHeight: CGFloat = 330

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
        self.onSubmit = onSubmit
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
            let editingHeaderHeight: CGFloat = 56
            let previewHeight = isEditing
                ? formulaContentHeight + editingHeaderHeight
                : formulaContentHeight + 52
            let verticalSpacing: CGFloat = 14
            let availableKeyboardHeight = max(
                110,
                min(maximumKeyboardHeight, geometry.size.height - previewHeight - verticalSpacing - 32)
            )
            let compositionHeight = previewHeight + availableKeyboardHeight + verticalSpacing

            Group {
                if isEditing {
                    if showsKeyboard {
                        MathKeyboardView(
                            panelMaterialStrength: 0.28,
                            topAccessory: AnyView(
                                formulaPreview(formulaContentHeight: formulaContentHeight)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            ),
                            topAccessoryHeight: previewHeight,
                            onCancelEditing: { isEditing = false },
                            onIntent: editorModel.receiveKeyboardIntent
                        )
                        .frame(width: renderedWidth, height: compositionHeight, alignment: .bottom)
                    } else {
                        formulaPreview(formulaContentHeight: formulaContentHeight)
                            .frame(width: renderedWidth, height: previewHeight)
                    }
                } else {
                    Button {
                        isEditing = true
                        showsKeyboard = true
                    } label: {
                        formulaPreview(formulaContentHeight: formulaContentHeight)
                            .frame(width: renderedWidth, height: previewHeight)
                            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("点击打开公式编辑器与数学键盘")
                    .accessibilityLabel("编辑三维公式：\(formulaSummary)")
                    .accessibilityIdentifier("space-function-entry")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .onChange(of: sourceText) { _, value in
            if let parsed = try? SpaceSurfaceExpressionParser.parse(value) {
                formula = parsed.formula
            }
        }
        .onChange(of: formula) { _, value in
            if value.content != editorModel.formula.content {
                editorModel.replaceFormula(value)
            }
        }
        .onChange(of: editorModel.formula) { _, value in
            formula = value
            sourceText = SpaceFormulaInfixDescription.make(from: value) ?? "Structured Formula"
        }
    }

    private func formulaPreview(formulaContentHeight: CGFloat) -> some View {
        FormulaPreviewGlass(materialStrength: 0.28) {
            VStack(spacing: 0) {
                if isEditing {
                    HStack(spacing: 8) {
                        if components.isEmpty {
                            Text(modeSignature)
                                .font(.system(.caption, design: .serif).weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                        } else {
                            FormulaComponentPillBar(
                                components: components,
                                activeComponentID: activeComponentID,
                                onSelect: { id in onSelectComponent?(id) }
                            )
                        }

                        if isError {
                            Text(statusText)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        } else if hasUnplottedChanges {
                            Label("待重绘", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }

                        Spacer(minLength: 0)

                        GlassControl(
                            variant: .regular,
                            shape: .circle,
                            outlineOpacity: 0.20,
                            contentInsets: EdgeInsets(),
                            action: { showsKeyboard.toggle() }
                        ) {
                            Image(systemName: showsKeyboard ? "keyboard.chevron.compact.down" : "keyboard")
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                                .help(showsKeyboard ? "收起键盘" : "打开键盘")
                                .accessibilityLabel(showsKeyboard ? "收起键盘" : "打开键盘")
                                .accessibilityIdentifier("space-preview-keyboard-toggle")
                        }

                        GlassControl(
                            variant: .regular,
                            shape: .circle,
                            outlineOpacity: 0.20,
                            contentInsets: EdgeInsets(),
                            action: { isEditing = false }
                        ) {
                            Image(systemName: "xmark")
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                                .help("收起公式编辑栏")
                                .accessibilityLabel("收起公式编辑栏")
                                .accessibilityIdentifier("space-preview-cancel")
                        }

                        GlassControl(
                            variant: .regular,
                            shape: .circle,
                            outlineOpacity: 0.20,
                            contentInsets: EdgeInsets(),
                            action: confirmAndPlot
                        ) {
                            Image(systemName: "checkmark")
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                                .help("确认编辑并绘制")
                                .accessibilityLabel("确认编辑并绘制")
                                .accessibilityIdentifier("space-preview-confirm")
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)

                    FormulaAuthoringSurface(
                        layout: editorModel.layout,
                        formulaBasis: editorModel.formula.basis,
                        caretRect: editorModel.caretRect,
                        selectionRects: editorModel.selectionRects,
                        style: FormulaRenderStyle(
                            glyphColor: NSColor.labelColor.cgColor,
                            ruleColor: NSColor.labelColor.cgColor,
                            selectionColor: NSColor.selectedTextBackgroundColor.withAlphaComponent(0.3).cgColor,
                            caretColor: NSColor.labelColor.cgColor
                        ),
                        onEvent: editorModel.send,
                        onPointer: editorModel.select,
                        onDragSelection: editorModel.extendPointerSelection,
                        onVerticalMove: editorModel.moveVertically,
                        onSelectAll: editorModel.selectAll,
                        onExtendSelection: editorModel.extendSelection,
                        onDeleteForward: editorModel.deleteForward
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: formulaContentHeight)
                    .padding(.horizontal, 10)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Structured formula editor")
                    .accessibilityValue(editorModel.accessibilityValue)
                    .accessibilityHint("Type or use the math keyboard. Use Left and Right to move the caret; Shift plus Left or Right selects formula structure.")
                    .overlay(alignment: .bottomLeading) {
                        if let preview = editorModel.activeRunText, !preview.isEmpty {
                            Text(preview)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 18)
                                .offset(y: 12)
                                .accessibilityLabel("Pending input: \(preview)")
                        }
                    }
                } else {
                    HStack(spacing: 12) {
                        Text(modeSignature)
                            .font(.system(.callout, design: .serif).weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.08), in: Capsule())

                        SpaceCommittedFormulaView(
                            formula: formula,
                            fallbackText: formulaSummary,
                            maxScale: 0.95
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: formulaContentHeight)
                    }
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity)
                    .frame(height: formulaContentHeight + 52)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func confirmAndPlot() {
        editorModel.send(.boundary(.explicitCommit))
        formula = editorModel.formula
        sourceText = SpaceFormulaInfixDescription.make(from: editorModel.formula) ?? sourceText
        onSubmit()
        isEditing = false
    }
}
#endif
