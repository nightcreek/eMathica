import Foundation

/// Visual shape and indicator style for an item in the shared workspace top toolbar.
public enum WorkspaceToolbarButtonStyle: Equatable, Sendable {
    case circle
    case capsule(showsDropdownIndicator: Bool = true)
}

/// Horizontal anchor for a morphing panel expanding from a toolbar trigger.
public enum WorkspaceToolbarPanelAlignment: Equatable, Sendable {
    case leading
    case trailing
}

/// Visual glyph representation inside a toolbar trigger.
public enum WorkspaceToolbarGlyph: Equatable, Sendable {
    case systemImage(String)
    case text(String)
    case dot(size: Double = 6)
}

/// Host-supplied button descriptor for `ProductUI` toolbars.
public struct WorkspaceToolbarActionItem: Identifiable {
    public let id: String
    public let glyph: WorkspaceToolbarGlyph
    public let label: String
    public let isActive: Bool
    public let isEnabled: Bool
    public let style: WorkspaceToolbarButtonStyle
    public let panelAlignment: WorkspaceToolbarPanelAlignment?
    public let action: @MainActor () -> Void

    public init(
        id: String,
        glyph: WorkspaceToolbarGlyph,
        label: String,
        isActive: Bool = false,
        isEnabled: Bool = true,
        style: WorkspaceToolbarButtonStyle = .circle,
        panelAlignment: WorkspaceToolbarPanelAlignment? = nil,
        action: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.glyph = glyph
        self.label = label
        self.isActive = isActive
        self.isEnabled = isEnabled
        self.style = style
        self.panelAlignment = panelAlignment
        self.action = action
    }

    public init(
        id: String,
        systemImage: String,
        label: String,
        isActive: Bool = false,
        isEnabled: Bool = true,
        style: WorkspaceToolbarButtonStyle = .circle,
        panelAlignment: WorkspaceToolbarPanelAlignment? = nil,
        action: @escaping @MainActor () -> Void
    ) {
        self.init(
            id: id,
            glyph: .systemImage(systemImage),
            label: label,
            isActive: isActive,
            isEnabled: isEnabled,
            style: style,
            panelAlignment: panelAlignment,
            action: action
        )
    }
}

/// Host-supplied menu row descriptor inside a `WorkspaceToolbarMenu`.
public struct WorkspaceToolbarMenuItem: Identifiable {
    public let id: String
    public let systemImage: String
    public let label: String
    public let isSelected: Bool
    public let isEnabled: Bool
    public let action: @MainActor () -> Void

    public init(
        id: String,
        systemImage: String,
        label: String,
        isSelected: Bool = false,
        isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.systemImage = systemImage
        self.label = label
        self.isSelected = isSelected
        self.isEnabled = isEnabled
        self.action = action
    }
}

/// Host-supplied expandable menu descriptor for `ProductUI` toolbars.
public struct WorkspaceToolbarMenu: Identifiable {
    public let id: String
    public let glyph: WorkspaceToolbarGlyph
    public let label: String
    public let isActive: Bool
    public let isEnabled: Bool
    public let style: WorkspaceToolbarButtonStyle
    public let items: [WorkspaceToolbarMenuItem]

    public init(
        id: String,
        glyph: WorkspaceToolbarGlyph,
        label: String,
        isActive: Bool = false,
        isEnabled: Bool = true,
        style: WorkspaceToolbarButtonStyle = .circle,
        items: [WorkspaceToolbarMenuItem]
    ) {
        self.id = id
        self.glyph = glyph
        self.label = label
        self.isActive = isActive
        self.isEnabled = isEnabled
        self.style = style
        self.items = items
    }

    public init(
        id: String,
        systemImage: String,
        label: String,
        isActive: Bool = false,
        isEnabled: Bool = true,
        style: WorkspaceToolbarButtonStyle = .circle,
        items: [WorkspaceToolbarMenuItem]
    ) {
        self.init(
            id: id,
            glyph: .systemImage(systemImage),
            label: label,
            isActive: isActive,
            isEnabled: isEnabled,
            style: style,
            items: items
        )
    }
}

/// Entry inside a leading, center, or trailing toolbar group.
public enum WorkspaceToolbarEntry: Identifiable {
    case button(WorkspaceToolbarActionItem)
    case menu(WorkspaceToolbarMenu)

    public var id: String {
        switch self {
        case .button(let item): item.id
        case .menu(let menu): menu.id
        }
    }
}

/// Three-group floating top toolbar configuration shared across calculator features.
public struct WorkspaceToolbarConfiguration {
    public let leading: [WorkspaceToolbarEntry]
    public let center: [WorkspaceToolbarEntry]
    public let trailing: [WorkspaceToolbarEntry]
    public let leadingAccessibilityLabel: String
    public let centerAccessibilityLabel: String
    public let trailingAccessibilityLabel: String

    public init(
        leading: [WorkspaceToolbarEntry],
        center: [WorkspaceToolbarEntry],
        trailing: [WorkspaceToolbarEntry],
        leadingAccessibilityLabel: String = "工作区操作",
        centerAccessibilityLabel: String = "主要工具",
        trailingAccessibilityLabel: String = "编辑与检查器"
    ) {
        self.leading = leading
        self.center = center
        self.trailing = trailing
        self.leadingAccessibilityLabel = leadingAccessibilityLabel
        self.centerAccessibilityLabel = centerAccessibilityLabel
        self.trailingAccessibilityLabel = trailingAccessibilityLabel
    }
}
