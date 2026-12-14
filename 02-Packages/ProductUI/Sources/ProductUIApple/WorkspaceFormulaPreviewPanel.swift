import SwiftUI

/// Shared floating preview: identical glass, content inset and editing controls across workspaces.
public struct WorkspaceFormulaPreviewPanel<Leading: View, FormulaContent: View>: View {
    public static var actionHeight: CGFloat { 44 }
    public static var editHeaderHeight: CGFloat { 56 }
    public static var idleExtraHeight: CGFloat { 52 }

    private let materialStrength: Double
    private let contentHeight: CGFloat
    private let editing: Bool
    private let showsKeyboard: Bool
    private let canConfirm: Bool
    private let identifierPrefix: String
    private let onToggleKeyboard: (() -> Void)?
    private let onCancel: () -> Void
    private let onConfirm: () -> Void
    private let leading: Leading
    private let formulaContent: FormulaContent

    public init(
        materialStrength: Double = 0.28, contentHeight: CGFloat, editing: Bool,
        showsKeyboard: Bool, canConfirm: Bool = true, identifierPrefix: String,
        onToggleKeyboard: (() -> Void)?, onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void,
        @ViewBuilder leading: () -> Leading, @ViewBuilder formulaContent: () -> FormulaContent
    ) {
        self.materialStrength = materialStrength
        self.contentHeight = contentHeight
        self.editing = editing
        self.showsKeyboard = showsKeyboard
        self.canConfirm = canConfirm
        self.identifierPrefix = identifierPrefix
        self.onToggleKeyboard = onToggleKeyboard
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        self.leading = leading()
        self.formulaContent = formulaContent()
    }

    public var body: some View {
        FormulaPreviewGlass(materialStrength: materialStrength) {
            VStack(spacing: 0) {
                if editing {
                    HStack(spacing: 8) {
                        leading
                        Spacer(minLength: 0)
                        if let onToggleKeyboard {
                            action(
                                showsKeyboard ? "keyboard.chevron.compact.down" : "keyboard",
                                title: showsKeyboard ? "收起键盘" : "打开键盘",
                                id: "keyboard-toggle", perform: onToggleKeyboard
                            )
                        }
                        action("xmark", title: "取消编辑", id: "cancel", perform: onCancel)
                        action("checkmark", title: "确认编辑", id: "confirm", perform: onConfirm)
                            .disabled(!canConfirm)
                            .opacity(canConfirm ? 1 : 0.45)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                }
                formulaContent
                    .frame(maxWidth: .infinity)
                    .frame(height: contentHeight)
                    .padding(.horizontal, 10)
                    .frame(height: editing ? contentHeight : contentHeight + Self.idleExtraHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func action(_ icon: String, title: String, id: String, perform: @escaping () -> Void) -> some View {
        GlassControl(variant: .regular, shape: .circle, outlineOpacity: 0.20, contentInsets: EdgeInsets(), action: perform) {
            Image(systemName: icon)
                .frame(width: Self.actionHeight, height: Self.actionHeight)
                .contentShape(Circle())
                .help(title)
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifierPrefix + "-" + id)
        }
    }
}
