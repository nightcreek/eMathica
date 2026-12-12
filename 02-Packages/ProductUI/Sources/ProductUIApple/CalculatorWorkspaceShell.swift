import SwiftUI

/// Shared full-bleed calculator workspace layout:
/// - full-bleed canvas
/// - floating top toolbar
/// - collapsible floating top-leading objects panel (`GlassBed`)
/// - collapsible floating top-trailing inspector panel (`GlassBed`)
/// - bottom overlay slot (formula input bar / math keyboard)
public struct CalculatorWorkspaceShell<
    CanvasContent: View,
    ToolbarContent: View,
    ObjectsContent: View,
    InspectorContent: View,
    BottomBarContent: View
>: View {
    let showsObjects: Bool
    let showsInspector: Bool
    let objectsWidth: CGFloat
    let inspectorWidth: CGFloat
    let objectsAccessibilityLabel: String
    let objectsAccessibilityIdentifier: String
    let inspectorAccessibilityLabel: String
    let inspectorAccessibilityIdentifier: String

    @ViewBuilder var canvas: CanvasContent
    @ViewBuilder var toolbar: ToolbarContent
    @ViewBuilder var objectsContent: ObjectsContent
    @ViewBuilder var inspectorContent: InspectorContent
    @ViewBuilder var bottomBar: BottomBarContent

    public init(
        showsObjects: Bool,
        showsInspector: Bool,
        objectsWidth: CGFloat = 288,
        inspectorWidth: CGFloat = 288,
        objectsAccessibilityLabel: String = "对象区",
        objectsAccessibilityIdentifier: String = "workspace-object-panel",
        inspectorAccessibilityLabel: String = "检查器",
        inspectorAccessibilityIdentifier: String = "workspace-inspector-panel",
        @ViewBuilder canvas: () -> CanvasContent,
        @ViewBuilder toolbar: () -> ToolbarContent,
        @ViewBuilder objectsContent: () -> ObjectsContent,
        @ViewBuilder inspectorContent: () -> InspectorContent,
        @ViewBuilder bottomBar: () -> BottomBarContent
    ) {
        self.showsObjects = showsObjects
        self.showsInspector = showsInspector
        self.objectsWidth = objectsWidth
        self.inspectorWidth = inspectorWidth
        self.objectsAccessibilityLabel = objectsAccessibilityLabel
        self.objectsAccessibilityIdentifier = objectsAccessibilityIdentifier
        self.inspectorAccessibilityLabel = inspectorAccessibilityLabel
        self.inspectorAccessibilityIdentifier = inspectorAccessibilityIdentifier
        self.canvas = canvas()
        self.toolbar = toolbar()
        self.objectsContent = objectsContent()
        self.inspectorContent = inspectorContent()
        self.bottomBar = bottomBar()
    }

    public var body: some View {
        canvas
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                if showsObjects {
                    GlassBed(
                        configuration: .popup,
                        shape: RoundedRectangle(cornerRadius: 22, style: .continuous),
                        blocksUnderlyingPointer: true
                    ) {
                        objectsContent
                            .padding(12)
                            .frame(width: objectsWidth, alignment: .leading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 70)
                    .padding(.leading, 12)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(objectsAccessibilityLabel)
                    .accessibilityIdentifier(objectsAccessibilityIdentifier)
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: showsObjects)
            .overlay(alignment: .topTrailing) {
                if showsInspector {
                    GlassBed(
                        configuration: .popup,
                        shape: RoundedRectangle(cornerRadius: 22, style: .continuous),
                        blocksUnderlyingPointer: true
                    ) {
                        inspectorContent
                            .padding(12)
                            .frame(width: inspectorWidth, alignment: .leading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 70)
                    .padding(.trailing, 12)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(inspectorAccessibilityLabel)
                    .accessibilityIdentifier(inspectorAccessibilityIdentifier)
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: showsInspector)
            .overlay(alignment: .top) {
                toolbar
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
            }
            .overlay(alignment: .bottom) {
                bottomBar
            }
    }
}
