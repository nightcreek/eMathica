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
    var commitCircle: ((PlaneGeometryCircleCommand) throws -> Void)?
    var onActivity: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)?
    var keyboardHandedness: MathKeyboardHandedness = .right
    var panelMaterialStrength: Double = 0.28
    var formulaPreviewMaterialStrength: Double = 0.28

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.calculatorUsesExternalKeyboard) private var usesExternalKeyboard

    private let maximumKeyboardWidth: CGFloat = 1_120
    private let maximumKeyboardHeight: CGFloat = 330

    private var keyboardAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.88)
    }

    var body: some View {
        GeometryReader { geometry in
            let renderedWidth = max(1, min(maximumKeyboardWidth, geometry.size.width - 32))
            let committedLayout = showsCommittedFormulaPreview
                ? model.committedWorkspaceDisplayLayout()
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

            // The board hugs the bottom of its allotted frame; the unused space above it
            // is not part of the keyboard. Anchor the preview to its visible top edge.
            let keyboardMetrics = MathKeyboardView.boardMetrics(
                in: CGSize(width: renderedWidth, height: availableKeyboardHeight)
            )
            let showsInternalKeyboard = !workspaceIdlePreview && !usesExternalKeyboard && showsKeyboard

            ZStack(alignment: .bottom) {
                if !workspaceIdlePreview && !usesExternalKeyboard {
                    keyboard()
                        .frame(width: renderedWidth, height: availableKeyboardHeight, alignment: .bottom)
                        .offset(y: showsInternalKeyboard ? 0 : availableKeyboardHeight + 36)
                        .opacity(showsInternalKeyboard ? 1 : 0)
                        .allowsHitTesting(showsInternalKeyboard)
                        .accessibilityHidden(!showsInternalKeyboard)
                }

                Group {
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
                .offset(y: showsInternalKeyboard ? -(keyboardMetrics.height + keyboardMetrics.keyGap) : 0)
            }
            .animation(keyboardAnimation, value: showsInternalKeyboard)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
    }

    private func keyboard() -> MathKeyboardView {
        let cancel: (() -> Void)?
        if workspaceEditing { cancel = { model.cancelWorkspaceDraft() } }
        else { cancel = nil }
        return MathKeyboardView(
            panelMaterialStrength: panelMaterialStrength,
            topAccessory: nil,
            handedness: keyboardHandedness,
            onCancelEditing: cancel,
            onIntent: { intent in
                if workspaceEditing, intent == .confirm, commitCircle != nil {
                    _ = model.confirmWorkspaceInput(commitCircle: commitCircle)
                } else {
                    model.receiveKeyboardIntent(intent)
                }
            }
        )
    }

    private func formulaSurface() -> PlaneRealtimePlotRenderSurface {
        let keyHandler: ((NSEvent) -> Bool)?
        if workspaceEditing { keyHandler = { model.handleWorkspaceFormulaKey($0, commitCircle: commitCircle) } }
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

    @ViewBuilder
    private func formulaPreview(formulaContentHeight: CGFloat) -> some View {
        if workspaceIdlePreview || workspaceEditing {
            WorkspaceFormulaPreviewPanel(
                materialStrength: formulaPreviewMaterialStrength, contentHeight: formulaContentHeight,
                editing: workspaceEditing, showsKeyboard: showsKeyboard, identifierPrefix: "plane-preview",
                onToggleKeyboard: usesExternalKeyboard ? nil : onToggleKeyboard,
                onCancel: model.cancelWorkspaceDraft,
                onConfirm: { _ = model.confirmWorkspaceInput(commitCircle: commitCircle) }
            ) {
                EmptyView()
            } formulaContent: {
                if workspaceIdlePreview {
                    if showsCommittedFormulaPreview,
                       let layout = model.committedWorkspaceDisplayLayout() {
                        if let suffix = model.committedParametricRangeSuffix {
                            PlaneParametricEquationDisplay(layout: layout, suffix: suffix, suffixSize: 14, maxScale: 1)
                                .padding(.leading, 10)
                        } else {
                            CommittedFormulaPreview(layout: layout)
                        }
                    } else {
                        Color.clear.accessibilityHidden(true)
                    }
                } else {
                    formulaSurface()
                }
            }
        } else {
            FormulaPreviewGlass(materialStrength: formulaPreviewMaterialStrength) {
                VStack(spacing: 0) {
                    authoringControls
                    formulaSurface()
                        .frame(maxWidth: .infinity)
                        .frame(height: formulaContentHeight)
                        .padding(.horizontal, 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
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

/// The formula canvas takes only its ink width, so the domain follows the brace
/// instead of being pushed to the opposite edge of a wide preview.
struct PlaneParametricEquationDisplay: View {
    let layout: CoreTextFormulaLayout
    let suffix: String?
    var suffixSize: CGFloat = 11
    var maxScale: CGFloat = 0.88

    var body: some View {
        GeometryReader { space in
            let metric = layout.plan.bounds.size
            let scale = min(maxScale, max(1, space.size.height - 4) / max(1, CGFloat(metric.height)))
            let available = suffix == nil ? space.size.width : space.size.width * 0.70
            let ink = min(max(1, available), max(1, CGFloat(metric.width) * scale))
            HStack(spacing: 2) {
                PlaneCommittedFormula(layout: layout, maxScale: maxScale)
                    .frame(width: ink, height: space.size.height)
                if let suffix { PlaneParametricRangeSuffix(text: suffix, size: suffixSize) }
                Spacer(minLength: 0)
            }
        }
    }
}

struct PlaneParametricRangeSuffix: View {
    let text: String
    var size: CGFloat = 11

    var body: some View {
        Text(text)
            .font(.system(size: size, design: .serif))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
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
