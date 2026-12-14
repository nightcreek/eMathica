import AppKit
import Combine
import DataFeature
import DataAnalysis
import Dispatch
import PlaneFeatureApple
import PluginSystemPackage
import SpaceFeatureApple
import Persistence
import SwiftUI
import UniformTypeIdentifiers

private extension UTType {
    static let emathicaDocument = UTType(exportedAs: "org.emathica.document", conformingTo: .data)
}

enum AppWorkspaceDestination: String, CaseIterable, Hashable, Identifiable, Sendable {
    case plane
    case space
    case data
    case notebook
    case plugins
#if DEBUG
    case materialLab
    case formulaEditorPlayground
#endif

    var id: String { rawValue }

    var title: String {
        switch self {
        case .plane: "Plane"
        case .space: "Space"
        case .data: "Data"
        case .notebook: "Notebook"
        case .plugins: "Plugins"
#if DEBUG
        case .materialLab: "Material Lab"
        case .formulaEditorPlayground: "Formula Editor Playground"
#endif
        }
    }

    var subtitle: String {
        switch self {
        case .plane: "二维函数、参数方程与极坐标交互式绘图"
        case .space: "三维显式曲面、参数曲线与隐式曲面实验"
        case .data: "数据表格、统计分析与机器学习训练工作台"
        case .notebook: "自由排版文本、公式与嵌入式计算器画布"
        case .plugins: "工作流插件包与系统扩展信任管理"
#if DEBUG
        case .materialLab: "材质与视觉表面实验台（Debug）"
        case .formulaEditorPlayground: "结构化公式编辑与键盘排版沙盒（Debug）"
#endif
        }
    }

    var systemImage: String {
        switch self {
        case .plane: "function"
        case .space: "cube.transparent"
        case .data: "tablecells"
        case .notebook: "book.pages"
        case .plugins: "puzzlepiece.extension"
#if DEBUG
        case .materialLab: "sparkles.rectangle.stack"
        case .formulaEditorPlayground: "character.textbox"
#endif
        }
    }

    var accentColor: Color {
        switch self {
        case .plane: .blue
        case .space: .indigo
        case .data: .teal
        case .notebook: .purple
        case .plugins: .orange
#if DEBUG
        case .materialLab: .purple
        case .formulaEditorPlayground: .pink
#endif
        }
    }

    var shortcutHint: String? {
        switch self {
        case .plane: "⌘1"
        case .space: "⌘2"
        case .data: "⌘3"
        case .notebook: "⌘4"
        case .plugins: "⌘5"
#if DEBUG
        case .materialLab, .formulaEditorPlayground: nil
#endif
        }
    }

    var badgeText: String? {
        switch self {
        case .space: "实验"
#if DEBUG
        case .materialLab, .formulaEditorPlayground: "Debug"
#endif
        default: nil
        }
    }

    static var primaryWorkspaces: [AppWorkspaceDestination] {
        [.plane, .space, .data, .notebook]
    }

    static var extensionDestinations: [AppWorkspaceDestination] {
        [.plugins]
    }

#if DEBUG
    static var debugDestinations: [AppWorkspaceDestination] {
        [.materialLab, .formulaEditorPlayground]
    }
#endif
}

struct PlaneDepartureRequest: Equatable {
    let id = UUID()
    let destination: AppWorkspaceDestination?
}

struct WorkspaceNavigationAction {
    let navigate: @MainActor (AppWorkspaceDestination?) -> Void

    @MainActor
    func callAsFunction(_ destination: AppWorkspaceDestination?) {
        navigate(destination)
    }
}

private struct WorkspaceNavigationActionKey: FocusedValueKey {
    typealias Value = WorkspaceNavigationAction
}

extension FocusedValues {
    var workspaceNavigationAction: WorkspaceNavigationAction? {
        get { self[WorkspaceNavigationActionKey.self] }
        set { self[WorkspaceNavigationActionKey.self] = newValue }
    }
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var dataDocument: DataDocumentStore
    @StateObject private var computeResources: AppComputeResourceCoordinator
    @State private var showsHomeSidebar = true
    @State private var selectedDestination: AppWorkspaceDestination?
    @State private var pendingPlaneDeparture: PlaneDepartureRequest?
    @State private var isDataWorkspaceActive = false
    @State private var openedPluginPackage: PluginPackageOpenRequest?

    init() {
        let store = DataDocumentStore()
        _dataDocument = StateObject(wrappedValue: store)
        _computeResources = StateObject(wrappedValue: AppComputeResourceCoordinator(dataStore: store))
    }

    var body: some View {
        Group {
            if let destination = selectedDestination {
                VStack(spacing: 0) {
                    DataBackgroundTrainingStatusView(
                        store: dataDocument,
                        isDataWorkspaceActive: isDataWorkspaceActive
                    )

                    NavigationStack {
                        workspaceDestinationView(for: destination)
                    }
                    .id(destination)
                }
            } else {
                let sidebarAnimation: Animation? = reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.88)
                ZStack(alignment: .topLeading) {
                    AppHomeAmbientCanvasBackground()
                        .ignoresSafeArea(.all)

                    VStack(spacing: 0) {
                        DataBackgroundTrainingStatusView(
                            store: dataDocument,
                            isDataWorkspaceActive: isDataWorkspaceActive
                        )

                        AppWorkspaceHomeView(
                            statusMessage: computeResources.statusMessage,
                            onSelectDestination: { destination in
                                requestDestination(destination)
                            }
                        )
                    }
                    .padding(.leading, showsHomeSidebar ? 248 : 0)
                    .animation(sidebarAnimation, value: showsHomeSidebar)

                    floatingGlassSidebarView
                        .frame(width: 232)
                        .padding(.leading, 14)
                        .padding(.top, 42)
                        .padding(.bottom, 14)
                        .offset(x: showsHomeSidebar ? 0 : -262)
                        .opacity(showsHomeSidebar ? 1 : 0)
                        .allowsHitTesting(showsHomeSidebar)
                        .accessibilityHidden(!showsHomeSidebar)
                        .animation(sidebarAnimation, value: showsHomeSidebar)

                    floatingSidebarToggleButton(animation: sidebarAnimation)
                        .padding(.leading, showsHomeSidebar ? 206 : 16)
                        .padding(.top, 10)
                        .animation(sidebarAnimation, value: showsHomeSidebar)
                }
                .ignoresSafeArea(.all, edges: .top)
                .modifier(HomeTransparentTitlebarModifier())
            }
        }
        .frame(minWidth: 960, minHeight: 720)
        .focusedSceneValue(
            \.workspaceNavigationAction,
            WorkspaceNavigationAction { destination in
                requestDestination(destination)
            }
        )
        .onChange(of: selectedDestination) { _, destination in
            if destination != .data && isDataWorkspaceActive {
                isDataWorkspaceActive = false
                computeResources.setDataWorkspaceActive(false)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            computeResources.applicationSceneChanged(phase)
        }
        .onChange(of: dataDocument.neuralNetworkTrainingState.phase) { _, _ in
            computeResources.trainingStateChanged()
        }
        .onOpenURL { url in
            let supportedExtensions = [
                PluginPackageInspector.singleFileExtension,
                PluginPackageInspector.fileExtension
            ]
            guard supportedExtensions.contains(url.pathExtension.lowercased()) else { return }
            openedPluginPackage = PluginPackageOpenRequest(url: url)
        }
        .sheet(item: $openedPluginPackage) { request in
            PluginPackagePreviewView(packageURL: request.url)
        }
    }

    private func floatingSidebarToggleButton(animation: Animation?) -> some View {
        let shape = Circle()
        return Button {
            withAnimation(animation) {
                showsHomeSidebar.toggle()
            }
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 30, height: 30)
                .background {
                    if #available(macOS 26.0, *) {
                        GlassEffectContainer {
                            shape
                                .fill(.clear)
                                .glassEffect(.regular, in: shape)
                        }
                    } else {
                        shape.fill(.ultraThinMaterial)
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? 0.22 : 0.65),
                        lineWidth: 0.8
                    )
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(showsHomeSidebar ? "隐藏边栏" : "显示边栏")
        .accessibilityLabel(showsHomeSidebar ? "隐藏边栏" : "显示边栏")
        .accessibilityIdentifier("home-sidebar-toggle")
    }

    private var floatingGlassSidebarView: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                sidebarHomeRow

                sidebarSection(title: "工作区", destinations: AppWorkspaceDestination.primaryWorkspaces)

                sidebarSection(title: "扩展", destinations: AppWorkspaceDestination.extensionDestinations)

#if DEBUG
                sidebarSection(title: "开发工具", destinations: AppWorkspaceDestination.debugDestinations)
#endif
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 16)
        }
        .scrollIndicators(.hidden)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            if #available(macOS 26.0, *) {
                GlassEffectContainer {
                    shape
                        .fill(.clear)
                        .glassEffect(.regular, in: shape)
                }
            } else {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay(
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(colorScheme == .dark ? 0.10 : 0.42),
                                    Color.white.opacity(colorScheme == .dark ? 0.02 : 0.14)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    )
            }
        }
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(colorScheme == .dark ? 0.28 : 0.78),
                        Color.white.opacity(colorScheme == .dark ? 0.08 : 0.24)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
        }
        .clipShape(shape)
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.32 : 0.12),
            radius: 22,
            x: 0,
            y: 10
        )
    }

    private func sidebarSection(
        title: String,
        destinations: [AppWorkspaceDestination]
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.bottom, 2)

            ForEach(destinations) { destination in
                sidebarRow(for: destination)
            }
        }
    }

    private var sidebarHomeRow: some View {
        let isSelected = selectedDestination == nil
        return Button {
            requestDestination(nil)
        } label: {
            HStack(spacing: 8) {
                Label("概览", systemImage: "square.grid.2x2")
                    .font(.body.weight(isSelected ? .medium : .regular))
                Spacer(minLength: 4)
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(colorScheme == .dark ? 0.26 : 0.18) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? Color.accentColor : .primary)
        .accessibilityIdentifier("sidebar-home")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func sidebarRow(for destination: AppWorkspaceDestination) -> some View {
        let isSelected = selectedDestination == destination
        return Button {
            requestDestination(destination)
        } label: {
            HStack(spacing: 8) {
                Label(destination.title, systemImage: destination.systemImage)
                    .font(.body.weight(isSelected ? .medium : .regular))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let badge = destination.badgeText {
                    Text(badge)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(colorScheme == .dark ? 0.26 : 0.18) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? Color.accentColor : .primary)
        .accessibilityLabel(destination.title)
        .accessibilityHint(destination.subtitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func workspaceDestinationView(for destination: AppWorkspaceDestination) -> some View {
        switch destination {
        case .data:
            DataWorkspaceHostView(
                store: dataDocument,
                computeResources: computeResources
            )
            .toolbar {
                homeBackToolbarItem
            }
            .onAppear {
                isDataWorkspaceActive = true
                computeResources.setDataWorkspaceActive(true)
            }
            .onDisappear {
                isDataWorkspaceActive = false
                computeResources.setDataWorkspaceActive(false)
            }
        case .plane:
            PlaneCompositionView(
                computeResources: computeResources,
                pendingDepartureRequest: $pendingPlaneDeparture,
                onCompleteDeparture: { target in
                    selectedDestination = target
                }
            )
            .navigationTitle("Plane")
            .modifier(PlaneTransparentToolbarBackground())
        case .space:
            SpaceFeatureHomeView(host: MacSpaceDocumentHost())
                .navigationTitle("Space")
                .toolbar {
                    homeBackToolbarItem
                }
        case .notebook:
            NotebookPreviewView()
                .toolbar {
                    homeBackToolbarItem
                }
        case .plugins:
            PluginManagementView()
                .toolbar {
                    homeBackToolbarItem
                }
        #if DEBUG
        case .materialLab:
            MaterialLabView()
                .navigationTitle("Material Lab")
                .toolbar {
                    homeBackToolbarItem
                }
        case .formulaEditorPlayground:
            FormulaEditorPlaygroundView()
                .navigationTitle("Formula Editor Playground")
                .toolbar {
                    homeBackToolbarItem
                }
        #endif
        }
    }

    @ToolbarContentBuilder
    private var homeBackToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button {
                requestDestination(nil)
            } label: {
                Label("Back", systemImage: "chevron.backward")
            }
            .help("返回首页")
        }
    }

    private func requestDestination(_ destination: AppWorkspaceDestination?) {
        guard destination != selectedDestination else { return }
        if selectedDestination == .plane {
            pendingPlaneDeparture = PlaneDepartureRequest(destination: destination)
        } else {
            selectedDestination = destination
        }
    }
}

private struct AppWorkspaceHomeView: View {
    @Environment(\.colorScheme) private var colorScheme
    let statusMessage: String?
    let onSelectDestination: (AppWorkspaceDestination) -> Void

    private let cardColumns = [
        GridItem(.adaptive(minimum: 260, maximum: 380), spacing: 16)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                headerSection

                    if let statusMessage, !statusMessage.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(.secondary)
                            Text(statusMessage)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08), lineWidth: 1)
                        )
                    }

                    workspaceSection(
                        title: "工作区",
                        destinations: AppWorkspaceDestination.primaryWorkspaces
                    )

                    workspaceSection(
                        title: "扩展与系统",
                        destinations: AppWorkspaceDestination.extensionDestinations
                    )

#if DEBUG
                    workspaceSection(
                        title: "开发与验证工具（仅 Debug）",
                        destinations: AppWorkspaceDestination.debugDestinations
                    )
#endif
                }
                .frame(maxWidth: 840, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.vertical, 28)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            EMathicaWordmarkView()
            Text("数学创作、可视化与数据分析工作台。从左侧边栏或下方卡片进入工作区。")
                .font(.title3)
                .foregroundStyle(.secondary)
        }
    }

    private func workspaceSection(
        title: String,
        destinations: [AppWorkspaceDestination]
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)

            LazyVGrid(columns: cardColumns, alignment: .leading, spacing: 16) {
                ForEach(destinations) { destination in
                    workspaceCard(for: destination)
                }
            }
        }
    }

    private func workspaceCard(for destination: AppWorkspaceDestination) -> some View {
        Button {
            onSelectDestination(destination)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: destination.systemImage)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(destination.accentColor)
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(destination.accentColor.opacity(colorScheme == .dark ? 0.20 : 0.14))
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(destination.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            if let badge = destination.badgeText {
                                Text(badge)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.quaternary, in: Capsule())
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    if let shortcutHint = destination.shortcutHint {
                        Text(shortcutHint)
                            .font(.caption.monospaced())
                            .foregroundStyle(.tertiary)
                    }
                }

                Text(destination.subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
            .background(
                .ultraThinMaterial,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.18 : 0.65),
                                Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.08)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home-card-\(destination.rawValue)")
        .accessibilityLabel("打开 \(destination.title) 工作区")
    }
}

/// Handwritten brush-script `eMathica` wordmark with a tapered curved brush underline swash.
private struct EMathicaWordmarkView: View {
    @Environment(\.colorScheme) private var colorScheme

    private var scriptFontName: String {
        for candidate in ["SignPainter-HouseScript", "SnellRoundhand-Bold", "BradleyHandITCTT-Bold"] {
            if NSFont(name: candidate, size: 64) != nil {
                return candidate
            }
        }
        return "SnellRoundhand-Bold"
    }

    private var inkGradient: LinearGradient {
        if colorScheme == .dark {
            LinearGradient(
                colors: [
                    Color.white,
                    Color(red: 0.84, green: 0.91, blue: 1.00)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            LinearGradient(
                colors: [
                    Color(red: 0.11, green: 0.16, blue: 0.44),
                    Color(red: 0.19, green: 0.24, blue: 0.56)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: -14) {
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text("e")
                    .font(.custom(scriptFontName, size: 88))
                Text("M")
                    .font(.custom(scriptFontName, size: 118))
                Text("athica")
                    .font(.custom(scriptFontName, size: 94))
                    .tracking(3.5)
            }
            .italic()
            .scaleEffect(x: 1.18, y: 1.0, anchor: .leading)
            .foregroundStyle(inkGradient)
            .shadow(
                color: colorScheme == .dark
                    ? Color(red: 0.42, green: 0.68, blue: 1.00).opacity(0.28)
                    : Color(red: 0.12, green: 0.17, blue: 0.46).opacity(0.12),
                radius: 12,
                x: 0,
                y: 4
            )

            EMathicaBrushSwashShape()
                .fill(inkGradient)
                .frame(width: 390, height: 32)
                .padding(.leading, 56)
                .shadow(
                    color: colorScheme == .dark
                        ? Color(red: 0.42, green: 0.68, blue: 1.00).opacity(0.24)
                        : Color(red: 0.12, green: 0.17, blue: 0.46).opacity(0.10),
                    radius: 8,
                    x: 0,
                    y: 2
                )
        }
        .padding(.top, 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("eMathica")
        .accessibilityAddTraits(.isHeader)
    }
}

/// Tapered brush-stroke underline sweeping upward from beneath "M" and feathering out under "ca".
private struct EMathicaBrushSwashShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()

        // Start with a rounded brush entry at lower-left
        path.move(to: CGPoint(x: w * 0.01, y: h * 0.86))
        // Upper edge of the tapered brush arc
        path.addCurve(
            to: CGPoint(x: w * 0.99, y: h * 0.26),
            control1: CGPoint(x: w * 0.28, y: h * 0.22),
            control2: CGPoint(x: w * 0.66, y: h * 0.10)
        )
        // Return along the lower edge, thickening smoothly toward the left start
        path.addCurve(
            to: CGPoint(x: w * 0.03, y: h * 0.98),
            control1: CGPoint(x: w * 0.66, y: h * 0.20),
            control2: CGPoint(x: w * 0.29, y: h * 0.42)
        )
        // Soft rounded brush start cap
        path.addQuadCurve(
            to: CGPoint(x: w * 0.01, y: h * 0.86),
            control: CGPoint(x: 0, y: h * 0.94)
        )
        path.closeSubpath()
        return path
    }
}

private struct PlaneTransparentToolbarBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        } else {
            content
        }
    }
}

private struct HomeTransparentTitlebarModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .background(WindowTitlebarTransparencyBridge(isTransparent: true))
        } else {
            content
                .background(WindowTitlebarTransparencyBridge(isTransparent: true))
        }
    }
}

@MainActor
private struct WindowTitlebarTransparencyBridge: NSViewRepresentable {
    let isTransparent: Bool

    func makeNSView(context: Context) -> TitlebarBridgeView {
        let view = TitlebarBridgeView(frame: .zero)
        view.isTransparent = isTransparent
        return view
    }

    func updateNSView(_ nsView: TitlebarBridgeView, context: Context) {
        nsView.isTransparent = isTransparent
        nsView.applyToWindow()
    }

    static func dismantleNSView(_ nsView: TitlebarBridgeView, coordinator: ()) {
        nsView.restoreWindow()
    }

    @MainActor
    final class TitlebarBridgeView: NSView {
        var isTransparent = true
        private weak var configuredWindow: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyToWindow()
        }

        func applyToWindow() {
            guard let window else { return }
            configuredWindow = window
            window.titlebarAppearsTransparent = isTransparent
            if isTransparent {
                window.styleMask.insert(.fullSizeContentView)
                window.titleVisibility = .hidden
                window.toolbar?.isVisible = false
                window.tabbingMode = .disallowed
            }
        }

        func restoreWindow() {
            configuredWindow?.titlebarAppearsTransparent = false
            configuredWindow?.titleVisibility = .visible
            configuredWindow?.toolbar?.isVisible = true
            configuredWindow = nil
        }
    }
}

/// Dynamic curved glass-silk SwiftUI Canvas backdrop with flowing light ribbons.
/// Light mode matches the airy sky-blue / lavender / rose-pink silk waves;
/// Dark mode maps the blue to deep sapphire/cobalt and the rose-pink to luminous magenta.
private struct AppHomeAmbientCanvasBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isDark = colorScheme == .dark
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas(opaque: true, colorMode: .linear, rendersAsynchronously: true) { context, size in
                let rect = CGRect(origin: .zero, size: size)
                let minDimension = max(320, min(size.width, size.height))

                // 1. Base diagonal atmospheric gradient (Sky Blue -> Lavender / Deep Sapphire -> Magenta-Violet)
                let baseColors: [Color] = isDark
                    ? [
                        Color(red: 0.032, green: 0.115, blue: 0.275),
                        Color(red: 0.055, green: 0.090, blue: 0.235),
                        Color(red: 0.135, green: 0.065, blue: 0.245),
                        Color(red: 0.230, green: 0.055, blue: 0.265)
                    ]
                    : [
                        Color(red: 0.675, green: 0.835, blue: 0.995),
                        Color(red: 0.775, green: 0.865, blue: 0.995),
                        Color(red: 0.805, green: 0.790, blue: 0.990),
                        Color(red: 0.855, green: 0.745, blue: 0.985)
                    ]
                context.fill(
                    Path(rect),
                    with: .linearGradient(
                        Gradient(colors: baseColors),
                        startPoint: CGPoint(x: 0, y: size.height * 0.15),
                        endPoint: CGPoint(x: size.width, y: size.height * 0.88)
                    )
                )

                // Soft central atmospheric glow (sky-blue on left, rose/magenta on upper-right)
                context.fill(
                    Path(rect),
                    with: .radialGradient(
                        Gradient(colors: [
                            (isDark
                                ? Color(red: 0.02, green: 0.44, blue: 0.88).opacity(0.32)
                                : Color(red: 0.62, green: 0.84, blue: 1.00).opacity(0.55)),
                            .clear
                        ]),
                        center: CGPoint(
                            x: size.width * (0.24 + 0.03 * sin(time * 0.18)),
                            y: size.height * (0.48 + 0.03 * cos(time * 0.15))
                        ),
                        startRadius: 10,
                        endRadius: minDimension * 0.85
                    )
                )

                context.fill(
                    Path(rect),
                    with: .radialGradient(
                        Gradient(colors: [
                            (isDark
                                ? Color(red: 0.78, green: 0.14, blue: 0.56).opacity(0.30)
                                : Color(red: 0.98, green: 0.74, blue: 0.94).opacity(0.50)),
                            .clear
                        ]),
                        center: CGPoint(
                            x: size.width * (0.86 + 0.025 * cos(time * 0.21)),
                            y: size.height * (0.24 + 0.03 * sin(time * 0.17))
                        ),
                        startRadius: 8,
                        endRadius: minDimension * 0.65
                    )
                )

                // Subtle gentle drift offsets so the silk veils breathe organically
                let driftA = CGFloat(sin(time * 0.22)) * minDimension * 0.014
                let driftB = CGFloat(cos(time * 0.19)) * minDimension * 0.014
                let driftC = CGFloat(sin(time * 0.25 + 1.3)) * minDimension * 0.012

                // Traveling highlight positions [0, 1] along each curved ridge
                let shimmer1 = 0.5 + 0.36 * sin(time * 0.34)
                let shimmer2 = 0.5 + 0.34 * cos(time * 0.29 + 1.1)
                let shimmer3 = 0.52 + 0.32 * sin(time * 0.38 + 2.4)
                let shimmer4 = 0.48 + 0.36 * cos(time * 0.31 + 0.7)
                let shimmer5 = 0.5 + 0.35 * sin(time * 0.27 + 3.2)

                // 2. Top-Left Outer Curved Silk Veil (continuous from left edge to top edge)
                let topLeftOuterStart = CGPoint(x: -size.width * 0.08, y: size.height * 0.66 + driftA)
                let topLeftOuterEnd = CGPoint(x: size.width * 0.46 + driftB, y: -size.height * 0.08)
                let topLeftOuterC1 = CGPoint(x: size.width * 0.16, y: size.height * 0.54 + driftB)
                let topLeftOuterC2 = CGPoint(x: size.width * 0.29, y: size.height * 0.22 - driftA)
                Self.drawSilkVeil(
                    in: &context,
                    edgeStart: topLeftOuterStart,
                    edgeEnd: topLeftOuterEnd,
                    control1: topLeftOuterC1,
                    control2: topLeftOuterC2,
                    closeCorners: [
                        CGPoint(x: -size.width * 0.08, y: -size.height * 0.08)
                    ],
                    fillColors: isDark
                        ? [
                            Color(red: 0.02, green: 0.36, blue: 0.78).opacity(0.32),
                            Color(red: 0.06, green: 0.20, blue: 0.54).opacity(0.16),
                            Color(red: 0.12, green: 0.46, blue: 0.88).opacity(0.24)
                        ]
                        : [
                            Color(red: 0.62, green: 0.82, blue: 1.00).opacity(0.46),
                            Color(red: 0.84, green: 0.92, blue: 1.00).opacity(0.26),
                            Color.white.opacity(0.48)
                        ],
                    rimBaseColor: isDark
                        ? Color(red: 0.18, green: 0.56, blue: 0.96)
                        : Color(red: 0.84, green: 0.92, blue: 1.00),
                    rimPeakColor: isDark
                        ? Color(red: 0.72, green: 0.92, blue: 1.00)
                        : Color.white,
                    rimGlowColor: isDark
                        ? Color(red: 0.22, green: 0.68, blue: 1.00)
                        : Color.white,
                    shimmerLocation: shimmer1,
                    rimWidth: 2.0
                )

                // 3. Top-Left Inner Crest Fold (continuous from left edge to top edge)
                let topLeftInnerStart = CGPoint(x: -size.width * 0.08, y: size.height * 0.40 - driftB)
                let topLeftInnerEnd = CGPoint(x: size.width * 0.44 + driftA * 0.6, y: -size.height * 0.08)
                let topLeftInnerC1 = CGPoint(x: size.width * 0.18, y: size.height * 0.36 + driftA)
                let topLeftInnerC2 = CGPoint(x: size.width * 0.31, y: size.height * 0.22)
                Self.drawSilkVeil(
                    in: &context,
                    edgeStart: topLeftInnerStart,
                    edgeEnd: topLeftInnerEnd,
                    control1: topLeftInnerC1,
                    control2: topLeftInnerC2,
                    closeCorners: [
                        CGPoint(x: -size.width * 0.08, y: -size.height * 0.08)
                    ],
                    fillColors: isDark
                        ? [
                            Color(red: 0.04, green: 0.42, blue: 0.86).opacity(0.30),
                            Color(red: 0.02, green: 0.24, blue: 0.62).opacity(0.14),
                            Color(red: 0.24, green: 0.68, blue: 1.00).opacity(0.20)
                        ]
                        : [
                            Color(red: 0.74, green: 0.88, blue: 1.00).opacity(0.42),
                            Color(red: 0.88, green: 0.94, blue: 1.00).opacity(0.24),
                            Color.white.opacity(0.52)
                        ],
                    rimBaseColor: isDark
                        ? Color(red: 0.26, green: 0.68, blue: 1.00)
                        : Color(red: 0.88, green: 0.95, blue: 1.00),
                    rimPeakColor: isDark
                        ? Color(red: 0.84, green: 0.96, blue: 1.00)
                        : Color.white,
                    rimGlowColor: isDark
                        ? Color(red: 0.36, green: 0.78, blue: 1.00)
                        : Color.white,
                    shimmerLocation: shimmer2,
                    rimWidth: 2.2
                )

                // Blue misty bloom gliding strictly along the top-left blue silk folds
                Self.drawCurveMistBloom(
                    in: &context,
                    rect: rect,
                    p0: topLeftInnerStart,
                    p1: topLeftInnerC1,
                    p2: topLeftInnerC2,
                    p3: topLeftInnerEnd,
                    t: shimmer2,
                    normalOffset: CGPoint(x: -minDimension * 0.05, y: -minDimension * 0.04),
                    radius: minDimension * 0.42,
                    peakColor: isDark
                        ? Color(red: 0.14, green: 0.66, blue: 1.00)
                        : Color(red: 0.70, green: 0.90, blue: 1.00),
                    midColor: isDark
                        ? Color(red: 0.02, green: 0.40, blue: 0.88)
                        : Color(red: 0.56, green: 0.82, blue: 1.00),
                    intensity: (isDark ? 0.34 : 0.46) * (0.80 + 0.20 * sin(time * 0.44))
                )

                // 4. Right-Middle Rising Arch (extends seamlessly from below bottom edge to beyond right edge)
                let rightArchStart = CGPoint(x: size.width * 0.52, y: size.height * 1.08)
                let rightArchEnd = CGPoint(x: size.width * 1.08, y: size.height * 0.14 - driftA)
                let rightArchC1 = CGPoint(x: size.width * 0.64, y: size.height * 0.42 + driftB)
                let rightArchC2 = CGPoint(x: size.width * 0.80, y: size.height * 0.16 + driftC)
                Self.drawSilkVeil(
                    in: &context,
                    edgeStart: rightArchStart,
                    edgeEnd: rightArchEnd,
                    control1: rightArchC1,
                    control2: rightArchC2,
                    closeCorners: [
                        CGPoint(x: size.width * 1.08, y: size.height * 1.08)
                    ],
                    fillColors: isDark
                        ? [
                            Color(red: 0.48, green: 0.14, blue: 0.68).opacity(0.22),
                            Color(red: 0.78, green: 0.16, blue: 0.56).opacity(0.32),
                            Color(red: 0.36, green: 0.10, blue: 0.54).opacity(0.24)
                        ]
                        : [
                            Color(red: 0.82, green: 0.76, blue: 0.99).opacity(0.32),
                            Color(red: 0.98, green: 0.76, blue: 0.94).opacity(0.48),
                            Color(red: 0.86, green: 0.74, blue: 0.98).opacity(0.36)
                        ],
                    rimBaseColor: isDark
                        ? Color(red: 0.64, green: 0.24, blue: 0.82)
                        : Color(red: 0.94, green: 0.82, blue: 0.98),
                    rimPeakColor: isDark
                        ? Color(red: 1.00, green: 0.56, blue: 0.86)
                        : Color(red: 1.00, green: 0.92, blue: 0.98),
                    rimGlowColor: isDark
                        ? Color(red: 0.96, green: 0.32, blue: 0.72)
                        : Color(red: 1.00, green: 0.78, blue: 0.95),
                    shimmerLocation: shimmer3,
                    rimWidth: 2.2
                )

                // Rose-pink / magenta misty bloom gliding strictly along the right arch
                Self.drawCurveMistBloom(
                    in: &context,
                    rect: rect,
                    p0: rightArchStart,
                    p1: rightArchC1,
                    p2: rightArchC2,
                    p3: rightArchEnd,
                    t: min(max(shimmer3 + 0.08, 0.36), 0.88),
                    normalOffset: CGPoint(x: minDimension * 0.04, y: minDimension * 0.03),
                    radius: minDimension * 0.36,
                    peakColor: isDark
                        ? Color(red: 1.00, green: 0.44, blue: 0.80)
                        : Color(red: 1.00, green: 0.86, blue: 0.96),
                    midColor: isDark
                        ? Color(red: 0.80, green: 0.14, blue: 0.56)
                        : Color(red: 0.98, green: 0.72, blue: 0.94),
                    intensity: (isDark ? 0.38 : 0.62) * (0.78 + 0.22 * cos(time * 0.39 + 0.8))
                )

                // 5. Lower-Left Companion Horizon Fold (continuous from left edge to bottom-right edge)
                let lowerLeftStart = CGPoint(x: -size.width * 0.08, y: size.height * 0.82 + driftB)
                let lowerLeftEnd = CGPoint(x: size.width * 1.08, y: size.height * 0.94 - driftA)
                let lowerLeftC1 = CGPoint(x: size.width * 0.24, y: size.height * 0.76 - driftC)
                let lowerLeftC2 = CGPoint(x: size.width * 0.64, y: size.height * 0.82 + driftA)
                Self.drawSilkVeil(
                    in: &context,
                    edgeStart: lowerLeftStart,
                    edgeEnd: lowerLeftEnd,
                    control1: lowerLeftC1,
                    control2: lowerLeftC2,
                    closeCorners: [
                        CGPoint(x: size.width * 1.08, y: size.height * 1.08),
                        CGPoint(x: -size.width * 0.08, y: size.height * 1.08)
                    ],
                    fillColors: isDark
                        ? [
                            Color(red: 0.04, green: 0.34, blue: 0.76).opacity(0.24),
                            Color(red: 0.14, green: 0.18, blue: 0.54).opacity(0.28)
                        ]
                        : [
                            Color.white.opacity(0.50),
                            Color(red: 0.74, green: 0.86, blue: 1.00).opacity(0.30)
                        ],
                    rimBaseColor: isDark
                        ? Color(red: 0.20, green: 0.54, blue: 0.94)
                        : Color(red: 0.86, green: 0.93, blue: 1.00),
                    rimPeakColor: isDark
                        ? Color(red: 0.62, green: 0.88, blue: 1.00)
                        : Color.white,
                    rimGlowColor: isDark
                        ? Color(red: 0.22, green: 0.64, blue: 1.00)
                        : Color.white,
                    shimmerLocation: shimmer4,
                    rimWidth: 1.6
                )

                // Soft blue misty bloom gliding strictly along the lower-left blue horizon fold
                Self.drawCurveMistBloom(
                    in: &context,
                    rect: rect,
                    p0: lowerLeftStart,
                    p1: lowerLeftC1,
                    p2: lowerLeftC2,
                    p3: lowerLeftEnd,
                    t: min(max(shimmer4 * 0.65, 0.12), 0.52),
                    normalOffset: CGPoint(x: 0, y: minDimension * 0.03),
                    radius: minDimension * 0.34,
                    peakColor: isDark
                        ? Color(red: 0.18, green: 0.62, blue: 1.00)
                        : Color.white,
                    midColor: isDark
                        ? Color(red: 0.04, green: 0.36, blue: 0.86)
                        : Color(red: 0.68, green: 0.86, blue: 1.00),
                    intensity: (isDark ? 0.26 : 0.45) * (0.80 + 0.20 * sin(time * 0.35 + 1.9))
                )

                // 6. Hero Bottom Foreground Sweeping Silk Wave (continuous from bottom edge to beyond right edge)
                let bottomHeroStart = CGPoint(x: size.width * 0.18 - driftA, y: size.height * 1.08)
                let bottomHeroEnd = CGPoint(x: size.width * 1.08, y: size.height * 0.58 + driftB)
                let bottomHeroC1 = CGPoint(x: size.width * 0.42, y: size.height * 0.72 + driftC)
                let bottomHeroC2 = CGPoint(x: size.width * 0.74, y: size.height * 0.52 - driftA)
                Self.drawSilkVeil(
                    in: &context,
                    edgeStart: bottomHeroStart,
                    edgeEnd: bottomHeroEnd,
                    control1: bottomHeroC1,
                    control2: bottomHeroC2,
                    closeCorners: [
                        CGPoint(x: size.width * 1.08, y: size.height * 1.08)
                    ],
                    fillColors: isDark
                        ? [
                            Color(red: 0.06, green: 0.32, blue: 0.76).opacity(0.34),
                            Color(red: 0.34, green: 0.20, blue: 0.74).opacity(0.36),
                            Color(red: 0.56, green: 0.14, blue: 0.52).opacity(0.42)
                        ]
                        : [
                            Color(red: 0.76, green: 0.87, blue: 1.00).opacity(0.54),
                            Color(red: 0.82, green: 0.82, blue: 0.99).opacity(0.56),
                            Color(red: 0.87, green: 0.74, blue: 0.99).opacity(0.66)
                        ],
                    rimBaseColor: isDark
                        ? Color(red: 0.42, green: 0.64, blue: 0.98)
                        : Color(red: 0.92, green: 0.94, blue: 1.00),
                    rimPeakColor: isDark
                        ? Color(red: 0.94, green: 0.96, blue: 1.00)
                        : Color.white,
                    rimGlowColor: isDark
                        ? Color(red: 0.64, green: 0.66, blue: 1.00)
                        : Color.white,
                    shimmerLocation: shimmer5,
                    rimWidth: 2.5
                )

                // Violet-lavender misty bloom gliding strictly along the bottom foreground wave
                Self.drawCurveMistBloom(
                    in: &context,
                    rect: rect,
                    p0: bottomHeroStart,
                    p1: bottomHeroC1,
                    p2: bottomHeroC2,
                    p3: bottomHeroEnd,
                    t: shimmer5,
                    normalOffset: CGPoint(x: minDimension * 0.02, y: minDimension * 0.05),
                    radius: minDimension * 0.40,
                    peakColor: isDark
                        ? Color(red: 0.66, green: 0.44, blue: 1.00)
                        : Color(red: 0.92, green: 0.86, blue: 1.00),
                    midColor: isDark
                        ? Color(red: 0.46, green: 0.18, blue: 0.72)
                        : Color(red: 0.84, green: 0.74, blue: 0.99),
                    intensity: (isDark ? 0.30 : 0.44) * (0.78 + 0.22 * cos(time * 0.33 + 2.6))
                )
            }
        }
        .allowsHitTesting(false)
    }

    private nonisolated static func cubicBezierPoint(
        t: Double,
        p0: CGPoint,
        p1: CGPoint,
        p2: CGPoint,
        p3: CGPoint
    ) -> CGPoint {
        let u = 1.0 - t
        let tt = t * t
        let uu = u * u
        let uuu = uu * u
        let ttt = tt * t
        let x = uuu * p0.x + 3.0 * uu * t * p1.x + 3.0 * u * tt * p2.x + ttt * p3.x
        let y = uuu * p0.y + 3.0 * uu * t * p1.y + 3.0 * u * tt * p2.y + ttt * p3.y
        return CGPoint(x: x, y: y)
    }

    private nonisolated static func drawCurveMistBloom(
        in context: inout GraphicsContext,
        rect: CGRect,
        p0: CGPoint,
        p1: CGPoint,
        p2: CGPoint,
        p3: CGPoint,
        t: Double,
        normalOffset: CGPoint,
        radius: CGFloat,
        peakColor: Color,
        midColor: Color,
        intensity: Double
    ) {
        let anchor = cubicBezierPoint(t: t, p0: p0, p1: p1, p2: p2, p3: p3)
        let center = CGPoint(x: anchor.x + normalOffset.x, y: anchor.y + normalOffset.y)
        let gradient = Gradient(stops: [
            .init(color: peakColor.opacity(intensity), location: 0.0),
            .init(color: midColor.opacity(intensity * 0.45), location: 0.42),
            .init(color: .clear, location: 1.0),
        ])
        context.fill(
            Path(rect),
            with: .radialGradient(
                gradient,
                center: center,
                startRadius: 2,
                endRadius: radius
            )
        )
    }

    private nonisolated static func drawSilkVeil(
        in context: inout GraphicsContext,
        edgeStart: CGPoint,
        edgeEnd: CGPoint,
        control1: CGPoint,
        control2: CGPoint,
        closeCorners: [CGPoint],
        fillColors: [Color],
        rimBaseColor: Color,
        rimPeakColor: Color,
        rimGlowColor: Color,
        shimmerLocation: Double,
        rimWidth: CGFloat
    ) {
        var fillPath = Path()
        fillPath.move(to: edgeStart)
        fillPath.addCurve(to: edgeEnd, control1: control1, control2: control2)
        for corner in closeCorners {
            fillPath.addLine(to: corner)
        }
        fillPath.closeSubpath()

        context.fill(
            fillPath,
            with: .linearGradient(
                Gradient(colors: fillColors),
                startPoint: edgeStart,
                endPoint: edgeEnd
            )
        )

        var rimPath = Path()
        rimPath.move(to: edgeStart)
        rimPath.addCurve(to: edgeEnd, control1: control1, control2: control2)

        let centerLoc = min(max(shimmerLocation, 0.18), 0.82)
        let leftShoulder = max(0.02, centerLoc - 0.24)
        let rightShoulder = min(0.98, centerLoc + 0.24)

        let glowGradient = Gradient(stops: [
            .init(color: rimGlowColor.opacity(0.06), location: 0.0),
            .init(color: rimGlowColor.opacity(0.24), location: leftShoulder),
            .init(color: rimGlowColor.opacity(0.68), location: centerLoc),
            .init(color: rimGlowColor.opacity(0.24), location: rightShoulder),
            .init(color: rimGlowColor.opacity(0.06), location: 1.0),
        ])

        // Soft diffused silk glow with traveling brightness gradient along the fold ridge
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 14))
            layer.stroke(
                rimPath,
                with: .linearGradient(
                    glowGradient,
                    startPoint: edgeStart,
                    endPoint: edgeEnd
                ),
                style: StrokeStyle(lineWidth: rimWidth * 5.2, lineCap: .round)
            )
        }

        let rimGradient = Gradient(stops: [
            .init(color: rimBaseColor.opacity(0.14), location: 0.0),
            .init(color: rimBaseColor.opacity(0.42), location: leftShoulder),
            .init(color: rimPeakColor.opacity(0.95), location: centerLoc),
            .init(color: rimBaseColor.opacity(0.42), location: rightShoulder),
            .init(color: rimBaseColor.opacity(0.14), location: 1.0),
        ])

        // Crisp glass-like specular edge line with animated luminance peak
        context.stroke(
            rimPath,
            with: .linearGradient(
                rimGradient,
                startPoint: edgeStart,
                endPoint: edgeEnd
            ),
            style: StrokeStyle(lineWidth: rimWidth, lineCap: .round)
        )
    }
}

/// App-host owner of cross-feature resource signals and scheduling policy.
private enum PlaneActivityKind: Hashable {
    case viewportGesture
    case formulaSelection
    case sampling
    case authoringInput
}

private struct PlaneWorkspaceSession {
    let id: UUID
    var activeActivities: Set<PlaneActivityKind> = []
}

@MainActor
final class AppComputeResourceCoordinator: ObservableObject {
    @Published private(set) var statusMessage: String?

    private let dataStore: DataDocumentStore
    private var thermalObserver: NSObjectProtocol?
    private var powerObserver: NSObjectProtocol?
    private var memoryPressureSource: (any DispatchSourceMemoryPressure)?
    private var resumeTask: Task<Void, Never>?
    private var planeWorkspace: PlaneWorkspaceSession?
    private var authoringIdleTask: Task<Void, Never>?
    private var dataInteractionIdleTask: Task<Void, Never>?
    private var dataForegroundInteractionActive = false
    private var dataWorkspaceIsActive = false
    private var lastDataInteractionSignal: ContinuousClock.Instant?
    private let interactionClock = ContinuousClock()
    private var trainingYieldTask: Task<Void, Never>?
    private var applicationIsActive = true
    private var resourceConstraintActive = false
    private var memoryPressureIsElevated = false
    private var observedThermalState: ProcessInfo.ThermalState
    private let stableResourceInterval: Duration

    init(dataStore: DataDocumentStore, stableResourceInterval: Duration = .seconds(3)) {
        self.dataStore = dataStore
        self.stableResourceInterval = stableResourceInterval
        observedThermalState = ProcessInfo.processInfo.thermalState
        observeSystemResources()
        handleThermalState(observedThermalState)
        handleLowPowerMode(ProcessInfo.processInfo.isLowPowerModeEnabled)
    }

    deinit {
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
        if let powerObserver { NotificationCenter.default.removeObserver(powerObserver) }
        memoryPressureSource?.cancel()
        resumeTask?.cancel()
        authoringIdleTask?.cancel()
        dataInteractionIdleTask?.cancel()
        trainingYieldTask?.cancel()
    }

    private func observeSystemResources() {
        _ = ProcessInfo.processInfo.thermalState
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleThermalState(ProcessInfo.processInfo.thermalState)
            }
        }
        powerObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleLowPowerMode(ProcessInfo.processInfo.isLowPowerModeEnabled)
            }
        }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: .all, queue: .main)
        source.setEventHandler { [weak self, weak source] in
            let pressure = source?.data ?? []
            Task { @MainActor [weak self] in self?.handleMemoryPressure(pressure) }
        }
        memoryPressureSource = source
        source.resume()
    }

    func applicationSceneChanged(_ phase: ScenePhase) {
        applicationIsActive = phase == .active
        if phase == .background {
            resourceConstraintActive = true
            resumeTask?.cancel()
            Task { await dataStore.handleApplicationBackgrounded() }
            statusMessage = "应用进入后台，训练将在安全批次边界暂停。"
        } else if phase == .active {
            handleThermalState(ProcessInfo.processInfo.thermalState)
            handleLowPowerMode(ProcessInfo.processInfo.isLowPowerModeEnabled)
        }
    }

    func enterPlaneWorkspace() async -> Bool {
        await enterPlaneWorkspaceSession() != nil
    }

    func enterPlaneWorkspaceSession() async -> UUID? {
        guard !Task.isCancelled else { return nil }
        let entryID = UUID()
        planeWorkspace = PlaneWorkspaceSession(id: entryID)
        authoringIdleTask?.cancel()
        authoringIdleTask = nil
        resumeTask?.cancel()
        guard !hasSystemSafetyConstraint, applicationIsActive else {
            statusMessage = "系统资源条件暂不适合启动 Plane 实时采样，可稍后重试。"
            finishPlaneWorkspaceEntry(entryID)
            return nil
        }
        guard !Task.isCancelled, planeWorkspace?.id == entryID else {
            finishPlaneWorkspaceEntry(entryID)
            return nil
        }
        statusMessage = nil
        scheduleAutomaticResume()
        return entryID
    }

    func leavePlaneWorkspace() {
        guard let entryID = planeWorkspace?.id else { return }
        leavePlaneWorkspace(entryID: entryID)
    }

    func leavePlaneWorkspace(entryID: UUID) {
        guard planeWorkspace?.id == entryID else { return }
        planeWorkspace = nil
        authoringIdleTask?.cancel()
        authoringIdleTask = nil
        scheduleAutomaticResume()
    }

    private func finishPlaneWorkspaceEntry(_ entryID: UUID) {
        if planeWorkspace?.id == entryID {
            planeWorkspace = nil
            scheduleAutomaticResume()
        }
    }

    func makePlaneActivityHandler(
        for workspaceID: UUID? = nil
    ) -> @MainActor @Sendable (PlaneHostResourceActivity) -> Void {
        let workspaceID = workspaceID ?? planeWorkspace?.id
        return { [weak self] activity in
            self?.planeActivityChanged(activity, workspaceID: workspaceID)
        }
    }

    /// Records a Data workbench input pulse and yields GPU training until interaction settles.
    func reportDataForegroundInteraction() {
        guard dataWorkspaceIsActive else { return }
        lastDataInteractionSignal = interactionClock.now
        dataForegroundInteractionActive = true
        if dataInteractionIdleTask == nil {
            let idlePollInterval = max(.milliseconds(1), min(stableResourceInterval, .milliseconds(100)))
            dataInteractionIdleTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: idlePollInterval)
                    guard !Task.isCancelled else { return }
                    guard let self else { return }
                    if self.finishDataForegroundInteractionIfQuiet() { return }
                }
            }
        }
        if dataStore.isGPUFloat32TrainingRunning {
            requestGPUTrainingYield(reason: "Data 正在响应前台操作；GPU 训练将在安全批次边界让渡。")
        }
    }

    private func finishDataForegroundInteractionIfQuiet() -> Bool {
        guard let lastSignal = lastDataInteractionSignal,
              lastSignal.duration(to: interactionClock.now) >= stableResourceInterval else { return false }
        dataForegroundInteractionActive = false
        dataInteractionIdleTask = nil
        lastDataInteractionSignal = nil
        scheduleAutomaticResume()
        return true
    }

    func setDataWorkspaceActive(_ isActive: Bool) {
        dataWorkspaceIsActive = isActive
        guard !isActive else { return }
        dataInteractionIdleTask?.cancel()
        dataInteractionIdleTask = nil
        dataForegroundInteractionActive = false
        lastDataInteractionSignal = nil
        scheduleAutomaticResume()
    }

    private func planeActivityChanged(_ activity: PlaneHostResourceActivity, workspaceID: UUID?) {
        guard let workspaceID, workspaceID == planeWorkspace?.id else { return }
        switch activity {
        case .viewportGesture(let isActive):
            setPlaneActivity(.viewportGesture, active: isActive)
        case .formulaSelection(let isActive):
            setPlaneActivity(.formulaSelection, active: isActive)
        case .sampling(let isActive):
            setPlaneActivity(.sampling, active: isActive)
        case .authoringInput:
            planeWorkspace?.activeActivities.insert(.authoringInput)
            authoringIdleTask?.cancel()
            authoringIdleTask = Task { [weak self] in
                guard let self else { return }
                try? await Task.sleep(for: stableResourceInterval)
                guard !Task.isCancelled else { return }
                guard planeWorkspace?.id == workspaceID else { return }
                planeWorkspace?.activeActivities.remove(.authoringInput)
                scheduleAutomaticResume()
            }
        }
        if foregroundInteractionActive {
            resumeTask?.cancel()
            requestGPUTrainingYield(reason: "前台交互正在进行；GPU 训练将在安全批次边界让渡。")
        } else {
            scheduleAutomaticResume()
        }
    }

    private var planeRealtimeActivityActive: Bool {
        planeWorkspace.map { !$0.activeActivities.isEmpty } ?? false
    }

    private var foregroundInteractionActive: Bool {
        planeRealtimeActivityActive || dataForegroundInteractionActive
    }

    private func setPlaneActivity(_ activity: PlaneActivityKind, active: Bool) {
        if active {
            planeWorkspace?.activeActivities.insert(activity)
        } else {
            planeWorkspace?.activeActivities.remove(activity)
        }
    }

    private func requestGPUTrainingYield(reason: String) {
        guard dataStore.isGPUFloat32TrainingRunning else { return }
        requestTrainingYield(reason: reason)
    }

    private func requestTrainingYield(reason: String) {
        guard dataStore.isNeuralNetworkTrainingRunning, trainingYieldTask == nil,
              !dataStore.neuralNetworkTrainingWasUserPaused else { return }
        statusMessage = reason
        trainingYieldTask = Task { [weak self] in
            guard let self else { return }
            defer { trainingYieldTask = nil }
            _ = await dataStore.pauseNeuralNetworkTrainingForResourceDemand(reason: reason)
            trainingStateChanged()
        }
    }

    func trainingStateChanged() {
        if dataStore.isNeuralNetworkTrainingRunning,
           resourceConstraintActive,
           !dataStore.neuralNetworkTrainingWasUserPaused {
            requestTrainingYield(reason: "系统资源约束仍生效；训练将在当前完整批次后安全暂停。")
        } else if dataStore.isGPUFloat32TrainingRunning,
                  foregroundInteractionActive,
                  !dataStore.neuralNetworkTrainingWasUserPaused {
            requestGPUTrainingYield(reason: "前台交互正在进行；GPU 训练将在当前完整批次后安全暂停。")
        }
        if !dataStore.isNeuralNetworkTrainingRunning,
           dataStore.neuralNetworkTrainingState.phase == .failed {
            statusMessage = "Data 训练无法继续，请在 Data 中查看具体诊断。"
        }
        scheduleAutomaticResume()
    }

    func handleThermalState(_ state: ProcessInfo.ThermalState) {
        dataStore.handleThermalStateChange(state)
        observedThermalState = state
        guard state == .serious || state == .critical else {
            if !ProcessInfo.processInfo.isLowPowerModeEnabled { clearConstraintAfterStability() }
            return
        }
        resourceConstraintActive = true
        resumeTask?.cancel()
        statusMessage = "系统热状态偏高，后台训练将在安全批次边界暂停。"
    }

    func handleLowPowerMode(_ enabled: Bool) {
        dataStore.handleLowPowerModeChange(enabled)
        guard enabled else {
            if thermalStateAllowsBackgroundWork(observedThermalState) {
                clearConstraintAfterStability()
            }
            return
        }
        resourceConstraintActive = true
        resumeTask?.cancel()
        statusMessage = "低电量模式已启用，后台训练将在安全批次边界暂停。"
    }

    func handleMemoryPressure(_ pressure: DispatchSource.MemoryPressureEvent) {
        dataStore.handleMemoryPressureChange(pressure)
        if pressure.contains(.warning) || pressure.contains(.critical) {
            memoryPressureIsElevated = true
            resourceConstraintActive = true
            resumeTask?.cancel()
            statusMessage = "系统内存压力偏高，后台训练将在安全批次边界暂停。"
        } else if pressure.contains(.normal) {
            memoryPressureIsElevated = false
            clearConstraintAfterStability()
        }
    }

    private func clearConstraintAfterStability() {
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled,
              thermalStateAllowsBackgroundWork(observedThermalState),
              !memoryPressureIsElevated else { return }
        resourceConstraintActive = false
        scheduleAutomaticResume()
    }

    private var hasSystemSafetyConstraint: Bool {
        !applicationIsActive || memoryPressureIsElevated
            || !thermalStateAllowsBackgroundWork(observedThermalState)
    }

    private func scheduleAutomaticResume() {
        guard !foregroundInteractionActive, applicationIsActive, !resourceConstraintActive,
              dataStore.canAutomaticallyResumeNeuralNetworkTraining else { return }
        resumeTask?.cancel()
        resumeTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: stableResourceInterval)
            guard !Task.isCancelled, !foregroundInteractionActive, applicationIsActive,
                  !resourceConstraintActive,
                  thermalStateAllowsBackgroundWork(observedThermalState),
                  !ProcessInfo.processInfo.isLowPowerModeEnabled,
                  dataStore.canAutomaticallyResumeNeuralNetworkTraining else { return }
            _ = dataStore.resumeNeuralNetworkTrainingForResourceAvailability()
            statusMessage = nil
        }
    }

    private func thermalStateAllowsBackgroundWork(_ state: ProcessInfo.ThermalState) -> Bool {
        state != .serious && state != .critical
    }
}

@MainActor
private struct DataForegroundInputMonitor: NSViewRepresentable {
    let onInteraction: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PassThroughInputView {
        let view = PassThroughInputView(frame: .zero)
        view.windowDidChange = { [weak coordinator = context.coordinator] window in
            coordinator?.setWindow(window)
        }
        return view
    }

    func updateNSView(_ view: PassThroughInputView, context: Context) {
        context.coordinator.update(onInteraction: onInteraction)
        context.coordinator.setWindow(view.window)
    }

    static func dismantleNSView(_ view: PassThroughInputView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator {
        private weak var window: NSWindow?
        private var monitor: Any?
        private var onInteraction: (@MainActor () -> Void)?

        func update(onInteraction: @escaping @MainActor () -> Void) {
            self.onInteraction = onInteraction
            installMonitorIfNeeded()
        }

        func setWindow(_ window: NSWindow?) {
            guard self.window !== window else { return }
            removeMonitor()
            self.window = window
            installMonitorIfNeeded()
        }

        func stop() {
            onInteraction = nil
            removeMonitor()
            window = nil
        }

        private func installMonitorIfNeeded() {
            guard monitor == nil, window != nil else { return }
            let inputEvents: NSEvent.EventTypeMask = [
                .leftMouseDown, .rightMouseDown, .otherMouseDown,
                .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                .scrollWheel, .keyDown
            ]
            monitor = NSEvent.addLocalMonitorForEvents(matching: inputEvents) { [weak self] event in
                let eventWindowNumber = event.window?.windowNumber
                MainActor.assumeIsolated {
                    guard let self,
                          self.window?.windowNumber == eventWindowNumber else { return }
                    self.onInteraction?()
                }
                return event
            }
        }

        private func removeMonitor() {
            guard let monitor else { return }
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    @MainActor
    final class PassThroughInputView: NSView {
        var windowDidChange: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            windowDidChange?(window)
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }
}

@MainActor
struct DataWorkspaceHostView: View {
    @ObservedObject var store: DataDocumentStore
    @ObservedObject var computeResources: AppComputeResourceCoordinator
    @State private var pendingReplacement: DataReplacementAction?
    @State private var pendingSaveDirectory: URL?
    @State private var pendingSaveTarget: URL?
    @State private var saveName = "Untitled"
    @State private var isSaveNamePromptPresented = false
    @State private var isOverwriteConfirmationPresented = false
    @State private var errorMessage: String?
    @State private var pendingCSVArtifact: CSVExportArtifact?
    @State private var csvExportCompletion: ((DataCSVExportOutcome) -> Void)?
    @State private var pendingCSVExportDirectory: URL?
    @State private var pendingCSVExportTarget: URL?
    @State private var csvExportName = ""
    @State private var isCSVExportNamePromptPresented = false
    @State private var isCSVOverwriteConfirmationPresented = false

    var body: some View {
        let transformResult = store.analysisTransformResult
        let documentSessionID = store.documentSessionID
        return DataWorkbenchView(
            table: store.table,
            documentName: store.documentName,
            documentSessionID: store.documentSessionID,
            isSaved: store.isSaved,
            isSaving: store.isSaving,
            canUndo: store.canUndo,
            canRedo: store.canRedo,
            bernoulliStudy: store.bernoulliStudy,
            continuousUniformStudy: store.continuousUniformStudy,
            normalStudy: store.normalStudy,
            exponentialStudy: store.exponentialStudy,
            binomialStudy: store.binomialStudy,
            poissonStudy: store.poissonStudy,
            binomialSamplingStudy: store.binomialSamplingStudy,
            poissonSamplingStudy: store.poissonSamplingStudy,
            linearRegressionConfiguration: store.linearRegressionConfiguration,
            savedLinearSVMModel: store.linearSVMModel,
            savedLinearSVMExperiment: store.linearSVMExperiment,
            savedNeuralNetworkExperiment: store.neuralNetworkExperiment,
            savedNeuralNetworkFloat32Experiment: store.neuralNetworkFloat32Experiment,
            linearSVMExecutionState: store.linearSVMExecutionState,
            neuralNetworkTrainingState: store.neuralNetworkTrainingState,
            samplingExecutionState: store.samplingExecutionState,
            projectedAttentionStudy: store.projectedAttentionStudy,
            crossAttentionStudy: store.crossAttentionStudy,
            crossAttentionResult: store.crossAttentionResult,
            isEvaluatingCrossAttention: store.isEvaluatingCrossAttention,
            crossAttentionError: store.crossAttentionError,
            attentionLessonResult: store.attentionLessonResult,
            isEvaluatingAttentionLesson: store.isEvaluatingAttentionLesson,
            attentionLessonError: store.attentionLessonError,
            transformerEncoderStackResult: store.transformerEncoderStackResult,
            isEvaluatingTransformerEncoderStack: store.isEvaluatingTransformerEncoderStack,
            transformerEncoderStackDiagnostic: store.transformerEncoderStackDiagnostic,
            transformerEncoderDecoderStudy: store.transformerEncoderDecoderStudy,
            transformerEncoderDecoderResult: store.transformerEncoderDecoderResult,
            isEvaluatingTransformerEncoderDecoder: store.isEvaluatingTransformerEncoderDecoder,
            transformerEncoderDecoderDiagnostic: store.transformerEncoderDecoderDiagnostic,
            materializationProvenance: store.materializationProvenance,
            analysisBasisRevision: store.analysisBasisRevision,
            analysisTable: transformResult?.table ?? store.table,
            transformPipeline: store.transformPipeline,
            transformReceipts: transformResult?.receipts ?? [],
            groupedNumericSummary: transformResult?.groupedNumericSummary,
            onEdit: { rowID, columnID, rawValue in
                store.edit(rowID: rowID, columnID: columnID, rawValue: rawValue, forDocumentSession: documentSessionID)
            },
            onPaste: { rowID, columnID, text in
                store.pasteCells(rowID: rowID, columnID: columnID, text: text, forDocumentSession: documentSessionID)
            },
            onCreateTable: requestNewTable,
            onCreateClassificationPracticeTable: requestClassificationPracticeTable,
            onLoadAttentionPracticeTable: requestAttentionPracticeTable,
            onMaterialize: store.materializeAnalysisAsNewDocument,
            onAddRow: store.addRow,
            onAddColumn: store.addColumn,
            onRenameColumn: store.renameColumn,
            onDeleteRow: store.removeRow,
            onDeleteColumn: store.removeColumn,
            onImport: store.importTable,
            onChooseCSV: chooseCSV,
            onOpenDocument: requestOpen,
            onSaveDocument: save,
            onExportCSV: exportCSV,
            onUndo: store.undo,
            onRedo: store.redo,
            onBernoulliStudyChange: store.setBernoulliStudy,
            onContinuousUniformStudyChange: store.setContinuousUniformStudy,
            onNormalStudyChange: store.setNormalStudy,
            onExponentialStudyChange: store.setExponentialStudy,
            onBinomialStudyChange: store.setBinomialStudy,
            onPoissonStudyChange: store.setPoissonStudy,
            onBinomialSamplingStudyChange: store.setBinomialSamplingStudy,
            onPoissonSamplingStudyChange: store.setPoissonSamplingStudy,
            onRunSampling: { request in
                store.startSamplingExecution(request, forDocumentSession: documentSessionID)
            },
            onCancelSampling: { store.cancelSamplingExecution() },
            onInvalidateSampling: { message in store.invalidateSamplingExecution(message: message) },
            onLinearRegressionConfigurationChange: { configuration in
                store.setLinearRegressionConfiguration(configuration, forDocumentSession: documentSessionID)
            },
            onKeepLinearSVMModel: store.keepLinearSVMModel,
            onRunLinearSVM: { request in
                store.startLinearSVMExecution(request, forDocumentSession: documentSessionID)
            },
            onCancelLinearSVM: { store.cancelLinearSVMExecution() },
            onInvalidateLinearSVM: { message in store.invalidateLinearSVMExecution(message: message) },
            onKeepLinearSVMExperiment: store.keepLinearSVMExperiment,
            onKeepNeuralNetworkExperiment: store.keepNeuralNetworkExperiment,
            onStartNeuralNetworkTrainingWithProfile: { split, configuration, profile in
                store.startNeuralNetworkTraining(split: split, configuration: configuration, profile: profile,
                                                 forDocumentSession: documentSessionID)
            },
            onKeepNeuralNetworkFloat32Experiment: store.keepNeuralNetworkFloat32Experiment,
            onPauseNeuralNetworkTraining: store.pauseNeuralNetworkTraining,
            onCancelNeuralNetworkTraining: store.cancelNeuralNetworkTraining,
            onInvalidateNeuralNetworkTraining: store.invalidateNeuralNetworkTrainingForInputChange,
            onProjectedAttentionStudyChange: { study in
                store.setProjectedAttentionStudy(study, forDocumentSession: documentSessionID)
            },
            onCrossAttentionStudyChange: { study in
                store.setCrossAttentionStudy(study, forDocumentSession: documentSessionID)
            },
            onEvaluateAttentionLesson: { request in
                store.evaluateAttentionLesson(request, forDocumentSession: documentSessionID)
            },
            onCancelAttentionLessonEvaluation: {
                guard store.documentSessionID == documentSessionID else { return }
                store.cancelAttentionLessonEvaluation()
            },
            onSelectTransformerEncoderStackQueryRow: { row in
                store.selectTransformerEncoderStackQueryRow(row, forDocumentSession: documentSessionID)
            },
            onEvaluateTransformerEncoderStack: {
                store.evaluateTransformerEncoderStack(forDocumentSession: documentSessionID)
            },
            onCancelTransformerEncoderStackEvaluation: { store.cancelTransformerEncoderStackEvaluation() },
            onSaveTransformerEncoderDecoderStudy: { study in
                store.setTransformerEncoderDecoderStudy(study, forDocumentSession: documentSessionID)
            },
            onEvaluateTransformerEncoderDecoder: {
                store.evaluateTransformerEncoderDecoder(forDocumentSession: documentSessionID)
            },
            onCancelTransformerEncoderDecoder: {
                guard store.documentSessionID == documentSessionID else { return }
                store.cancelTransformerEncoderDecoderEvaluation()
            },
            onAddCategoryFilter: store.appendCategoryFilter,
            onAddTextFilter: store.appendTextFilter,
            onAddNumericRangeFilter: store.appendNumericRangeFilter,
            onAddValidValueFilter: store.appendValidValueFilter,
            onAddMissingNumberReplacement: store.appendMissingNumberReplacement,
            onAddMissingCategoryReplacement: store.appendMissingCategoryReplacement,
            onAddMissingTextReplacement: store.appendMissingTextReplacement,
            onAddTextNormalization: store.appendTextNormalization,
            onAddColumnProjection: store.appendColumnProjection,
            onAddComputedNumericColumn: store.appendComputedNumericColumn,
            onUpdateComputedNumericColumn: store.updateComputedNumericColumn,
            onAddGroupedNumericSummary: store.appendGroupedNumericSummary,
            onRemoveTransformStep: store.removeTransformStep,
            onMoveTransformStep: store.moveTransformStep,
            onClearTransformPipeline: store.clearTransformPipeline
        )
        .disabled(store.isOpeningDocument)
        .background(
            DataForegroundInputMonitor(
                onInteraction: computeResources.reportDataForegroundInteraction
            )
        )
        .overlay {
            if store.isOpeningDocument {
                ProgressView("正在读取 Data 文档…")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .alert("替换当前 Data 文档？", isPresented: Binding(
            get: { pendingReplacement != nil },
            set: { if !$0 { pendingReplacement = nil } }
        )) {
            Button(replacementConfirmationTitle, role: .destructive) {
                let action = pendingReplacement
                pendingReplacement = nil
                switch action {
                case .some(.open): openPanel()
                case .some(.newTable): store.createEmptyTable()
                case .some(.classificationPractice):
                    if let error = store.createClassificationPracticeTable() { errorMessage = error }
                case .some(.attentionPractice):
                    if let error = store.createAttentionPracticeTable() { errorMessage = error }
                case nil: break
                }
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("载入新数据会替换当前表格及其已保存的学习配置，并丢弃所有未保存的修改。")
        }
        .alert("Data 文档", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("保存 Data 文档", isPresented: $isSaveNamePromptPresented) {
            TextField("文档名称", text: $saveName)
            Button("保存") { saveNewDocument() }
            Button("取消", role: .cancel) { pendingSaveDirectory = nil }
        } message: {
            Text("请为所选文件夹中的 .emathica 文档命名。")
        }
        .alert("替换现有文档？", isPresented: $isOverwriteConfirmationPresented) {
            Button("替换", role: .destructive) { confirmSaveNewDocument() }
            Button("取消", role: .cancel) { pendingSaveTarget = nil }
        } message: {
            Text("所选文件夹中已存在同名文档。")
        }
        .alert("导出 CSV", isPresented: $isCSVExportNamePromptPresented) {
            TextField("CSV 文件名", text: $csvExportName)
            Button("导出") { confirmCSVExportName() }
            Button("取消", role: .cancel) { finishCSVExport(.cancelled) }
        } message: {
            Text("请为所选文件夹中的 CSV 文件命名。")
        }
        .alert("替换现有 CSV 文件？", isPresented: $isCSVOverwriteConfirmationPresented) {
            Button("替换", role: .destructive) { publishCSVExport() }
            Button("取消", role: .cancel) { finishCSVExport(.cancelled) }
        } message: {
            Text("所选文件夹中已存在同名文件。")
        }
    }

    private func chooseCSV(completion: @escaping (DataCSVFileSelection) -> Void) {
        let panel = NSOpenPanel()
        panel.title = "导入 CSV"
        panel.message = "选择 CSV 或纯文本文件进行预览和导入。"
        panel.prompt = "选择文件"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        guard panel.runModal() == .OK, let url = panel.url else {
            completion(.cancelled)
            return
        }
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing { url.stopAccessingSecurityScopedResource() }
        }
        do {
            completion(.selected(data: try Data(contentsOf: url), fileName: url.lastPathComponent))
        } catch {
            completion(.failed("无法读取 CSV：\(error.localizedDescription)"))
        }
    }

    private func requestOpen() {
        if store.isSaved { openPanel() }
        else { pendingReplacement = .open }
    }

    private func requestNewTable() {
        if store.isSaved { store.createEmptyTable() }
        else { pendingReplacement = .newTable }
    }

    private func requestClassificationPracticeTable() {
        if store.isSaved {
            if let error = store.createClassificationPracticeTable() { errorMessage = error }
        } else {
            pendingReplacement = .classificationPractice
        }
    }

    private func requestAttentionPracticeTable() {
        if store.isSaved {
            if let error = store.createAttentionPracticeTable() { errorMessage = error }
        } else {
            pendingReplacement = .attentionPractice
        }
    }

    private var replacementConfirmationTitle: String {
        switch pendingReplacement {
        case .open: "打开并替换…"
        case .newTable: "新建表格并替换"
        case .classificationPractice: "载入分类练习并替换"
        case .attentionPractice: "载入 Attention 练习并替换"
        case nil: "继续"
        }
    }

    private func openPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.emathicaDocument]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let directoryURL = panel.directoryURL
        Task {
            do { try await store.openAsynchronously(from: url, directoryURL: directoryURL) }
            catch { errorMessage = "无法打开此 .emathica 文档：\(error.localizedDescription)" }
        }
    }

    private func save() {
        if let url = store.currentURL, !store.requiresDirectoryAuthorization {
            Task { await publishDataDocument(url, in: nil) }
            return
        }

        let panel = NSOpenPanel()
        panel.title = "Choose Data document folder"
        panel.message = "Select a folder where eMathica can save the document."
        panel.prompt = "Choose Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = store.currentURL?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        pendingSaveDirectory = directory
        saveName = store.currentURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
        isSaveNamePromptPresented = true
    }

    private func saveNewDocument() {
        guard let directory = pendingSaveDirectory else { return }
        let name = saveName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains(":"), name != ".", name != ".." else {
            pendingSaveDirectory = nil
            errorMessage = "Enter a valid document name."
            return
        }
        let fileName = name.lowercased().hasSuffix(".emathica") ? name : "\(name).emathica"
        let destination = directory.appendingPathComponent(fileName, isDirectory: false)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            pendingSaveTarget = destination
            isOverwriteConfirmationPresented = true
            return
        }
        pendingSaveDirectory = nil
        Task { await publishDataDocument(destination, in: directory) }
    }

    private func confirmSaveNewDocument() {
        guard let destination = pendingSaveTarget,
              let directory = pendingSaveDirectory else { return }
        pendingSaveTarget = nil
        pendingSaveDirectory = nil
        Task { await publishDataDocument(destination, in: directory) }
    }

    private func publishDataDocument(_ url: URL, in directoryURL: URL?) async {
        do { try await store.save(to: url, directoryURL: directoryURL) }
        catch { errorMessage = "Save could not be confirmed: \(error)" }
    }

    private func exportCSV(
        _ artifact: CSVExportArtifact,
        defaultFilename: String,
        completion: @escaping (DataCSVExportOutcome) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.title = "Choose CSV export folder"
        panel.message = "Select a folder where eMathica can save the CSV file."
        panel.prompt = "Choose Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = store.currentURL?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let directory = panel.url else {
            completion(.cancelled)
            return
        }
        pendingCSVArtifact = artifact
        csvExportCompletion = completion
        pendingCSVExportDirectory = directory
        csvExportName = defaultFilename
        isCSVExportNamePromptPresented = true
    }

    private func confirmCSVExportName() {
        guard let directory = pendingCSVExportDirectory else {
            finishCSVExport(.failed("The CSV export folder is no longer available."))
            return
        }
        let didStartAccessing = directory.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing { directory.stopAccessingSecurityScopedResource() }
        }
        let name = csvExportName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains(":"), name != ".", name != ".." else {
            finishCSVExport(.failed("Enter a valid CSV file name."))
            return
        }
        let fileName = name.lowercased().hasSuffix(".csv") ? name : "\(name).csv"
        let destination = directory.appendingPathComponent(fileName, isDirectory: false)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            pendingCSVExportTarget = destination
            isCSVOverwriteConfirmationPresented = true
            return
        }
        pendingCSVExportTarget = destination
        publishCSVExport()
    }

    private func publishCSVExport() {
        guard let artifact = pendingCSVArtifact,
              let destination = pendingCSVExportTarget,
              let directory = pendingCSVExportDirectory else {
            finishCSVExport(.failed("The CSV export is no longer available."))
            return
        }
        let didStartAccessing = directory.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing { directory.stopAccessingSecurityScopedResource() }
        }
        do {
            try artifact.data.write(to: destination, options: .atomic)
            finishCSVExport(.completed)
        } catch {
            finishCSVExport(.failed("Could not export CSV: \(error.localizedDescription)"))
        }
    }

    private func finishCSVExport(_ outcome: DataCSVExportOutcome) {
        let completion = csvExportCompletion
        pendingCSVArtifact = nil
        csvExportCompletion = nil
        pendingCSVExportDirectory = nil
        pendingCSVExportTarget = nil
        isCSVExportNamePromptPresented = false
        isCSVOverwriteConfirmationPresented = false
        completion?(outcome)
    }

    private static func normalized(_ url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath()
    }

}

private enum DataReplacementAction: Equatable {
    case open
    case newTable
    case classificationPractice
    case attentionPractice
}

#Preview {
    ContentView()
}
