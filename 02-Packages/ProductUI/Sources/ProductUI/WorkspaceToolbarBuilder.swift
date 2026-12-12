import Foundation

public extension WorkspaceToolbarEntry {
    /// Standard sidebar/inspector toggle button for workspace toolbars.
    static func panelToggle(
        id: String,
        systemImage: String,
        label: String,
        isActive: Bool,
        action: @escaping @MainActor () -> Void
    ) -> WorkspaceToolbarEntry {
        .button(WorkspaceToolbarActionItem(
            id: id,
            systemImage: systemImage,
            label: label,
            isActive: isActive,
            style: .circle,
            action: action
        ))
    }

    /// Standard file operations menu (Open / Save / Save As / Restore).
    static func fileMenu(
        id: String,
        label: String = "文件操作",
        isEnabled: Bool = true,
        onOpen: (@MainActor () -> Void)? = nil,
        onSave: (@MainActor () -> Void)? = nil,
        onSaveAs: (@MainActor () -> Void)? = nil,
        onRestoreOpened: (@MainActor () -> Void)? = nil
    ) -> WorkspaceToolbarEntry {
        var items: [WorkspaceToolbarMenuItem] = []
        if let onOpen {
            items.append(WorkspaceToolbarMenuItem(
                id: "\(id)-open",
                systemImage: "folder",
                label: "打开…",
                isEnabled: isEnabled,
                action: onOpen
            ))
        }
        if let onSave {
            items.append(WorkspaceToolbarMenuItem(
                id: "\(id)-save",
                systemImage: "square.and.arrow.down",
                label: "保存",
                isEnabled: isEnabled,
                action: onSave
            ))
        }
        if let onSaveAs {
            items.append(WorkspaceToolbarMenuItem(
                id: "\(id)-save-as",
                systemImage: "square.and.arrow.down.on.square",
                label: "另存为…",
                isEnabled: isEnabled,
                action: onSaveAs
            ))
        }
        if let onRestoreOpened {
            items.append(WorkspaceToolbarMenuItem(
                id: "\(id)-restore",
                systemImage: "arrow.counterclockwise",
                label: "恢复到打开状态",
                isEnabled: isEnabled,
                action: onRestoreOpened
            ))
        }
        return .menu(WorkspaceToolbarMenu(
            id: id,
            systemImage: "folder",
            label: label,
            style: .circle,
            items: items
        ))
    }

    /// Standard undo button for workspace toolbars.
    static func undoButton(
        id: String,
        label: String = "撤销",
        isEnabled: Bool,
        action: @escaping @MainActor () -> Void
    ) -> WorkspaceToolbarEntry {
        .button(WorkspaceToolbarActionItem(
            id: id,
            systemImage: "arrow.uturn.backward",
            label: label,
            isEnabled: isEnabled,
            style: .circle,
            action: action
        ))
    }

    /// Standard redo button for workspace toolbars.
    static func redoButton(
        id: String,
        label: String = "重做",
        isEnabled: Bool,
        action: @escaping @MainActor () -> Void
    ) -> WorkspaceToolbarEntry {
        .button(WorkspaceToolbarActionItem(
            id: id,
            systemImage: "arrow.uturn.forward",
            label: label,
            isEnabled: isEnabled,
            style: .circle,
            action: action
        ))
    }
}
