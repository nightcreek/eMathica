import SwiftUI

private struct CalculatorHidesChromeKey: EnvironmentKey {
    static let defaultValue = false
}

private struct CalculatorHidesBottomBarKey: EnvironmentKey {
    static let defaultValue = false
}

private struct CalculatorUsesExternalKeyboardKey: EnvironmentKey {
    static let defaultValue = false
}

public extension EnvironmentValues {
    /// When `true`, hides the calculator's top toolbar, objects panel, and inspector panel.
    var calculatorHidesChrome: Bool {
        get { self[CalculatorHidesChromeKey.self] }
        set { self[CalculatorHidesChromeKey.self] = newValue }
    }

    /// When `true`, hides the calculator's bottom input bar / keyboard overlay.
    var calculatorHidesBottomBar: Bool {
        get { self[CalculatorHidesBottomBarKey.self] }
        set { self[CalculatorHidesBottomBarKey.self] = newValue }
    }

    /// When `true`, suppresses the calculator's internal virtual math keyboard so a host (e.g. Notebook)
    /// can present a single shared outer keyboard instead.
    var calculatorUsesExternalKeyboard: Bool {
        get { self[CalculatorUsesExternalKeyboardKey.self] }
        set { self[CalculatorUsesExternalKeyboardKey.self] = newValue }
    }
}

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
    @Environment(\.calculatorHidesChrome) private var hidesChrome
    @Environment(\.calculatorHidesBottomBar) private var hidesBottomBar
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
        let effectiveShowsObjects = showsObjects && !hidesChrome
        let effectiveShowsInspector = showsInspector && !hidesChrome

        canvas
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                if effectiveShowsObjects {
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
            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: effectiveShowsObjects)
            .overlay(alignment: .topTrailing) {
                if effectiveShowsInspector {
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
            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: effectiveShowsInspector)
            .overlay(alignment: .top) {
                if !hidesChrome {
                    toolbar
                        .padding(.horizontal, 12)
                        .padding(.top, 12)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.30, dampingFraction: 0.88), value: hidesChrome)
            .overlay(alignment: .bottom) {
                if !hidesBottomBar {
                    bottomBar
                }
            }
    }
}
