import SwiftUI

/// Component option for multi-component parametric/vector expressions (e.g. x(t), y(t), z(t)).
public struct FormulaComponentOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

/// Capsule pill selector for switching between formula components.
public struct FormulaComponentPillBar: View {
    public let components: [FormulaComponentOption]
    public let activeComponentID: String?
    public let onSelect: (String) -> Void

    public init(
        components: [FormulaComponentOption],
        activeComponentID: String?,
        onSelect: @escaping (String) -> Void
    ) {
        self.components = components
        self.activeComponentID = activeComponentID
        self.onSelect = onSelect
    }

    public var body: some View {
        HStack(spacing: 6) {
            ForEach(components) { component in
                let selected = component.id == activeComponentID
                Button(component.title) {
                    onSelect(component.id)
                }
                .buttonStyle(.plain)
                .font(.system(.caption, design: .monospaced).weight(selected ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06),
                    in: Capsule()
                )
                .foregroundStyle(selected ? Color.accentColor : Color.primary)
            }
        }
    }
}

/// Shared collapsible bottom formula bar:
/// - Idle state: floating glass pill that activates editing on tap.
/// - Editing state: header bar with leading slot + circular glass actions (keyboard toggle, close, confirm)
///   above the caller-provided formula/keyboard editor body.
public struct CollapsibleFormulaInputBar<
    IdleContent: View,
    HeaderLeading: View,
    EditorBody: View
>: View {
    @Binding var isEditing: Bool
    @Binding var showsKeyboard: Bool
    let maxIdleWidth: CGFloat
    let maxEditingWidth: CGFloat
    let idleAccessibilityLabel: String
    let idleAccessibilityIdentifier: String
    let onActivateIdle: () -> Void
    let onCancelEditing: () -> Void
    let onConfirmEditing: () -> Void
    @ViewBuilder var idleContent: IdleContent
    @ViewBuilder var headerLeading: HeaderLeading
    @ViewBuilder var editorBody: EditorBody

    public init(
        isEditing: Binding<Bool>,
        showsKeyboard: Binding<Bool>,
        maxIdleWidth: CGFloat = 760,
        maxEditingWidth: CGFloat = 1_120,
        idleAccessibilityLabel: String = "编辑公式",
        idleAccessibilityIdentifier: String = "workspace-formula-entry",
        onActivateIdle: @escaping () -> Void,
        onCancelEditing: @escaping () -> Void,
        onConfirmEditing: @escaping () -> Void,
        @ViewBuilder idleContent: () -> IdleContent,
        @ViewBuilder headerLeading: () -> HeaderLeading,
        @ViewBuilder editorBody: () -> EditorBody
    ) {
        self._isEditing = isEditing
        self._showsKeyboard = showsKeyboard
        self.maxIdleWidth = maxIdleWidth
        self.maxEditingWidth = maxEditingWidth
        self.idleAccessibilityLabel = idleAccessibilityLabel
        self.idleAccessibilityIdentifier = idleAccessibilityIdentifier
        self.onActivateIdle = onActivateIdle
        self.onCancelEditing = onCancelEditing
        self.onConfirmEditing = onConfirmEditing
        self.idleContent = idleContent()
        self.headerLeading = headerLeading()
        self.editorBody = editorBody()
    }

    public var body: some View {
        VStack(spacing: 8) {
            if isEditing {
                editingHeaderBar
                    .frame(maxWidth: maxEditingWidth)

                editorBody
                    .frame(maxWidth: maxEditingWidth)
            } else {
                Button(action: onActivateIdle) {
                    GlassBed(
                        configuration: .input,
                        shape: RoundedRectangle(cornerRadius: 26, style: .continuous),
                        blocksUnderlyingPointer: true
                    ) {
                        idleContent
                            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: maxIdleWidth)
                .accessibilityLabel(idleAccessibilityLabel)
                .accessibilityIdentifier(idleAccessibilityIdentifier)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: isEditing)
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: showsKeyboard)
    }

    private var editingHeaderBar: some View {
        HStack(spacing: 8) {
            GlassBed(
                configuration: .popup,
                shape: RoundedRectangle(cornerRadius: 22, style: .continuous),
                blocksUnderlyingPointer: true
            ) {
                headerLeading
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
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
            }

            GlassControl(
                variant: .regular,
                shape: .circle,
                outlineOpacity: 0.20,
                contentInsets: EdgeInsets(),
                action: onCancelEditing
            ) {
                Image(systemName: "xmark")
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .help("收起公式编辑栏")
                    .accessibilityLabel("收起公式编辑栏")
            }

            GlassControl(
                variant: .regular,
                shape: .circle,
                outlineOpacity: 0.20,
                contentInsets: EdgeInsets(),
                action: onConfirmEditing
            ) {
                Image(systemName: "checkmark")
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .help("确认并绘制")
                    .accessibilityLabel("确认并绘制")
            }
        }
        .padding(.horizontal, 4)
    }
}
