#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import FormulaUIApple
import MathKeyboard
import MathKeyboardApple
import ProductUIApple
import SwiftUI

/// Plane's authoring surface floats over the graph; the canvas keeps the full view bounds.
struct PlaneRealtimePlotInputOverlay: View {
    @ObservedObject var model: PlaneRealtimePlotModel
    var workspaceEditing = false
    var workspaceIdlePreview = false
    var showsCommittedFormulaPreview = true
    var showsKeyboard = true
    var onToggleKeyboard: () -> Void = {}
    var onActivateIdlePreview: () -> Void = {}
    var onActivity: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)?
    var keyboardHandedness: MathKeyboardHandedness = .right
    var panelMaterialStrength: Double = 0.28
    var formulaPreviewMaterialStrength: Double = 0.28

    private let maximumKeyboardWidth: CGFloat = 1_120
    private let maximumKeyboardHeight: CGFloat = 330

    var body: some View {
        GeometryReader { geometry in
            let renderedWidth = max(1, min(maximumKeyboardWidth, geometry.size.width - 32))
            let committedLayout = showsCommittedFormulaPreview
                ? model.committedLayout(for: model.activeAuthoringComponent)
                : nil
            let plan = (workspaceIdlePreview ? committedLayout?.plan : model.frame.formula?.plan)?.bounds.size
            let planWidth = max(1, CGFloat(plan?.width ?? 0))
            let planHeight = CGFloat(plan?.height ?? 0)
            let formulaScale = min(1, max(1, renderedWidth - 56) / planWidth)
            let desiredFormulaHeight = max(52, planHeight * formulaScale + 36)
            let formulaContentHeight = min(desiredFormulaHeight, max(52, geometry.size.height * 0.32))
            let authoringControlsHeight: CGFloat = model.curveAuthoringMode == .explicit ? 58 : 78
            let editingHeaderHeight: CGFloat = 56
            let previewHeight = workspaceIdlePreview
                ? formulaContentHeight + 52
                : formulaContentHeight + (workspaceEditing ? editingHeaderHeight : authoringControlsHeight + 20)
            let verticalSpacing: CGFloat = 14
            let availableKeyboardHeight = max(
                110,
                min(maximumKeyboardHeight, geometry.size.height - previewHeight - verticalSpacing - 32)
            )
            let compositionHeight = previewHeight + availableKeyboardHeight + verticalSpacing

            Group {
                if showsKeyboard {
                    keyboard(previewHeight: previewHeight, formulaContentHeight: formulaContentHeight)
                        .frame(width: renderedWidth, height: compositionHeight, alignment: .bottom)
                } else {
                    if workspaceIdlePreview {
                        Button(action: onActivateIdlePreview) {
                            formulaPreview(formulaContentHeight: formulaContentHeight)
                                .frame(width: renderedWidth, height: previewHeight)
                                .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(showsCommittedFormulaPreview ? "编辑所选函数" : "新建函数")
                        .accessibilityIdentifier("plane-function-entry")
                    } else {
                        formulaPreview(formulaContentHeight: formulaContentHeight)
                            .frame(width: renderedWidth, height: previewHeight)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
    }

    private func keyboard(previewHeight: CGFloat, formulaContentHeight: CGFloat) -> MathKeyboardView {
        let cancel: (() -> Void)?
        if workspaceEditing { cancel = { model.cancelWorkspaceDraft() } }
        else { cancel = nil }
        return MathKeyboardView(
            panelMaterialStrength: panelMaterialStrength,
            topAccessory: AnyView(
                formulaPreview(formulaContentHeight: formulaContentHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            ),
            topAccessoryHeight: previewHeight,
            handedness: keyboardHandedness,
            onCancelEditing: cancel,
            onIntent: model.receiveKeyboardIntent
        )
    }

    private func formulaSurface() -> PlaneRealtimePlotRenderSurface {
        let keyHandler: ((NSEvent) -> Bool)?
        if workspaceEditing { keyHandler = { model.handleWorkspaceFormulaKey($0) } }
        else { keyHandler = nil }
        return PlaneRealtimePlotRenderSurface(
            frame: model.frame,
            showsFormula: true,
            didAcceptPlane: model.acceptRenderInput,
            didCompletePlane: model.markPlaneFrameTransactionCompleted,
            didAcceptFormula: model.acceptFormulaRenderInput,
            didCompleteFormula: model.markFormulaFrameTransactionCompleted,
            didFormulaPointer: model.updateFormulaSelection,
            didFormulaArrow: model.handleFormulaArrow,
            didFormulaKey: keyHandler,
            focusFormula: workspaceEditing,
            didChangeResourceActivity: onActivity
        )
    }

    private func formulaPreview(formulaContentHeight: CGFloat) -> some View {
        FormulaPreviewGlass(
            materialStrength: formulaPreviewMaterialStrength
        ) {
            VStack(spacing: 0) {
                if workspaceIdlePreview {
                    Group {
                        if showsCommittedFormulaPreview,
                           let layout = model.committedLayout(for: model.activeAuthoringComponent) {
                            CommittedFormulaPreview(layout: layout)
                                .frame(maxWidth: .infinity)
                                .frame(height: formulaContentHeight)
                                .padding(.horizontal, 10)
                        } else {
                            Color.clear
                                .accessibilityHidden(true)
                        }
                    }
                    // Keep the glass surface sized and tappable after a canvas tap clears the formula.
                    .frame(maxWidth: .infinity)
                    .frame(height: formulaContentHeight + 52)
                } else if workspaceEditing {
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        GlassControl(
                            variant: .regular,
                            shape: .circle,
                            outlineOpacity: 0.20,
                            contentInsets: EdgeInsets(),
                            action: onToggleKeyboard
                        ) {
                            Image(systemName: showsKeyboard ? "keyboard.chevron.compact.down" : "keyboard")
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                            .help(showsKeyboard ? "收起键盘" : "打开键盘")
                            .accessibilityLabel(showsKeyboard ? "收起键盘" : "打开键盘")
                            .accessibilityIdentifier("plane-preview-keyboard-toggle")
                        }

                        GlassControl(
                            variant: .regular,
                            shape: .circle,
                            outlineOpacity: 0.20,
                            contentInsets: EdgeInsets(),
                            action: model.cancelWorkspaceDraft
                        ) {
                            Image(systemName: "xmark")
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                            .help("取消编辑")
                            .accessibilityLabel("取消编辑")
                            .accessibilityIdentifier("plane-preview-cancel")
                        }

                        GlassControl(
                            variant: .regular,
                            shape: .circle,
                            outlineOpacity: 0.20,
                            contentInsets: EdgeInsets(),
                            action: {
                                _ = model.commitWorkspaceDraft(queueIfSampling: true)
                            }
                        ) {
                            Image(systemName: "checkmark")
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                            .help("确认编辑")
                            .accessibilityLabel("确认编辑")
                            .accessibilityIdentifier("plane-preview-confirm")
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                } else {
                    authoringControls
                }
                if workspaceIdlePreview {
                    EmptyView()
                } else {
                    formulaSurface()
                        .frame(maxWidth: .infinity)
                        .frame(height: formulaContentHeight)
                        .padding(.horizontal, 10)
                }
            }
            // The preview is a persistent workspace component. Expand its glass surface to
            // the frame supplied by the bottom overlay even when its formula content is empty.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var authoringControls: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if !workspaceEditing {
                    modeButton("y = f(x)", mode: .explicit)
                    modeButton("Parametric", mode: .parametric)
                    modeButton("Polar", mode: .polar)
                } else if model.curveAuthoringMode == .explicit {
                    Text("f(x)").font(.caption.weight(.semibold))
                }

                if model.curveAuthoringMode == .parametric {
                    componentButton("x(t)", component: .parametricX)
                    componentButton("y(t)", component: .parametricY)
                } else if model.curveAuthoringMode == .polar {
                    Text("r(θ)").font(.caption.weight(.semibold)).padding(.horizontal, 6)
                }

                if model.curveAuthoringMode != .explicit {
                    let parameter = model.curveAuthoringMode == .polar ? "θ" : "t"
                    Text("\(parameter) ∈ [")
                    rangeField(placeholder: "0", value: model.parameterRangeLowerText, parameter: parameter, bound: "Lower") { model.updateParameterRangeDraft(lower: $0) }
                        .frame(width: 64)
                        .onSubmit { model.applyParameterRange() }
                    Text(",")
                    rangeField(placeholder: "2π", value: model.parameterRangeUpperText, parameter: parameter, bound: "Upper") { model.updateParameterRangeDraft(upper: $0) }
                        .frame(width: 84)
                        .onSubmit { model.applyParameterRange() }
                    Text("]")
                    if model.curveAuthoringMode == .polar {
                        Text("rad").font(.caption2).foregroundStyle(.secondary)
                    }
                    Button("Apply", action: model.applyParameterRange).buttonStyle(.bordered)
                }
            }

            HStack(spacing: 4) {
                if let error = model.parameterRangeError {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Text(error).foregroundStyle(.red).help(error)
                } else {
                    Text(model.authoringStatus).foregroundStyle(.secondary)
                        .accessibilityIdentifier("plane-draft-status")
                }
            }
            .font(.caption2)
            .lineLimit(1)
            .truncationMode(.tail)
        }
        .controlSize(.small)
        .padding(.horizontal, 10)
        .padding(.top, 8)
    }

    private func rangeField(placeholder: String, value: String, parameter: String, bound: String, update: @escaping @MainActor @Sendable (String) -> Void) -> some View {
        TextField(placeholder, text: Binding(get: { value }, set: update))
            .multilineTextAlignment(.trailing)
            .accessibilityLabel("\(bound) \(parameter) bound")
            .help("Accepts numbers, π, + − × ÷ and parentheses, e.g. 2π or π/2. Press Return to apply.")
    }

    private func modeButton(_ title: String, mode: PlaneCurveAuthoringMode) -> some View {
        Button(title) { model.selectCurveAuthoringMode(mode) }
            .buttonStyle(.bordered)
            .tint(model.curveAuthoringMode == mode ? .accentColor : .secondary)
    }

    private func componentButton(_ title: String, component: PlaneCurveAuthoringComponent) -> some View {
        Button(title) { model.selectCurveAuthoringComponent(component) }
            .buttonStyle(.bordered)
            .tint(model.activeAuthoringComponent == component ? .accentColor : .secondary)
    }
}

private struct CommittedFormulaPreview: View {
    let layout: CoreTextFormulaLayout?

    var body: some View {
        SwiftUI.Canvas { context, size in
            guard let layout else { return }
            let bounds = layout.plan.bounds
            let width = max(1, bounds.size.width)
            let height = max(1, bounds.size.height)
            let scale = min(1, max(1, size.width - 36) / width, max(1, size.height - 12) / height)
            guard scale.isFinite, scale > 0 else { return }
            context.withCGContext { cg in
                let ink = NSColor.labelColor.cgColor
                cg.translateBy(x: 18 - bounds.minX * scale, y: (size.height + height * scale) / 2)
                cg.scaleBy(x: scale, y: -scale)
                try? CoreGraphicsFormulaRenderer().draw(
                    plan: layout.plan, resources: layout.fontResources, in: cg,
                    style: FormulaRenderStyle(glyphColor: ink, ruleColor: ink, caretColor: ink)
                )
            }
        }
        .accessibilityHidden(true)
    }
}
#endif
