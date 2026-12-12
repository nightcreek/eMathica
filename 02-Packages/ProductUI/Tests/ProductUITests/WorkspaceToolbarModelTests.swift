import Testing
@testable import ProductUI

@Suite("WorkspaceToolbarModel Tests")
struct WorkspaceToolbarModelTests {
    @Test("Builds leading, center, and trailing toolbar groups with stable IDs and glyphs")
    func toolbarConfigurationPreservesGroupsAndIdentifiers() {
        let configuration = WorkspaceToolbarConfiguration(
            leading: [
                .button(WorkspaceToolbarActionItem(
                    id: "leading-sidebar",
                    systemImage: "sidebar.left",
                    label: "对象区",
                    isActive: true,
                    action: {}
                )),
            ],
            center: [
                .menu(WorkspaceToolbarMenu(
                    id: "center-select",
                    systemImage: "cursorarrow",
                    label: "画布操作",
                    isActive: true,
                    style: .capsule(showsDropdownIndicator: true),
                    items: [
                        WorkspaceToolbarMenuItem(
                            id: "item-select",
                            systemImage: "cursorarrow",
                            label: "选择对象",
                            isSelected: true,
                            action: {}
                        ),
                    ]
                )),
                .menu(WorkspaceToolbarMenu(
                    id: "center-geometry",
                    glyph: .dot(size: 5),
                    label: "几何对象构建",
                    style: .capsule(showsDropdownIndicator: true),
                    items: []
                )),
                .menu(WorkspaceToolbarMenu(
                    id: "center-function",
                    glyph: .text("f(x)"),
                    label: "函数对象构建",
                    style: .capsule(showsDropdownIndicator: true),
                    items: []
                )),
            ],
            trailing: [
                .button(WorkspaceToolbarActionItem(
                    id: "trailing-undo",
                    systemImage: "arrow.uturn.backward",
                    label: "撤销",
                    isEnabled: false,
                    action: {}
                )),
            ]
        )

        #expect(configuration.leading.map(\.id) == ["leading-sidebar"])
        #expect(configuration.center.map(\.id) == ["center-select", "center-geometry", "center-function"])
        #expect(configuration.trailing.map(\.id) == ["trailing-undo"])
    }
}
