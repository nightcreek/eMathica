import ProductUI
import SwiftUI

private struct ToolbarTriggerAnchorKey: PreferenceKey {
    nonisolated(unsafe) static var defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Shared three-group floating top toolbar for eMathica calculators.
/// Uses a strict three-layer sandwich:
/// 1. Background (`backgroundPreferenceValue`): per-panel `GlassEffectContainer` metaball glass only.
/// 2. Middle (`toolbarRow`): crisp, independent trigger buttons (no `.interactive()` blur residue).
/// 3. Overlay (`overlayPreferenceValue`): crisp foreground panel content outside any glass container.
public struct WorkspaceTopToolbar<PanelContent: View>: View {
    public let configuration: WorkspaceToolbarConfiguration
    private let panelContent: (String) -> PanelContent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var activeMenuIdentifier: String?
    @State private var panelStates: [String: MorphPanelRuntimeState] = [:]

    private let buttonHeight: CGFloat = 40
    private let panelGap: CGFloat = 10

    public init(
        configuration: WorkspaceToolbarConfiguration,
        @ViewBuilder panelContent: @escaping (String) -> PanelContent
    ) {
        self.configuration = configuration
        self.panelContent = panelContent
    }

    public init(configuration: WorkspaceToolbarConfiguration) where PanelContent == EmptyView {
        self.configuration = configuration
        self.panelContent = { _ in EmptyView() }
    }

    public var body: some View {
        let toolbarRow = HStack(alignment: .top, spacing: 0) {
            toolbarGroup(
                entries: configuration.leading,
                spacing: 10,
                accessibilityLabel: configuration.leadingAccessibilityLabel
            )
            Spacer(minLength: 16)
            toolbarGroup(
                entries: configuration.center,
                spacing: 10,
                accessibilityLabel: configuration.centerAccessibilityLabel
            )
            Spacer(minLength: 16)
            toolbarGroup(
                entries: configuration.trailing,
                spacing: 10,
                accessibilityLabel: configuration.trailingAccessibilityLabel
            )
        }
        .frame(maxWidth: .infinity, alignment: .top)

        let descriptors = allExpandableDescriptors
        let expansionMap = Dictionary(uniqueKeysWithValues: descriptors.map { ($0.id, $0.isExpanded) })

        ZStack(alignment: .top) {
            if hasAnyExpandedItem {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismissAllExpanded()
                    }
                    .ignoresSafeArea()
            }

            toolbarRow
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Layer 1 (bottom): Pure glass metaball shells behind the toolbar buttons.
        .backgroundPreferenceValue(ToolbarTriggerAnchorKey.self) { anchors in
            GeometryReader { proxy in
                ZStack(alignment: .topLeading) {
                    ForEach(descriptors) { descriptor in
                        if let anchor = anchors[descriptor.id],
                           let state = panelStates[descriptor.id],
                           state.isMounted {
                            MetaballGlassLayer(
                                descriptor: descriptor,
                                triggerRect: proxy[anchor],
                                panelGap: panelGap,
                                state: state,
                                colorScheme: colorScheme
                            )
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .allowsHitTesting(false)
        }
        // Layer 3 (top): Crisp foreground content outside GlassEffectContainer.
        .overlayPreferenceValue(ToolbarTriggerAnchorKey.self) { anchors in
            GeometryReader { proxy in
                ZStack(alignment: .topLeading) {
                    ForEach(descriptors) { descriptor in
                        if let anchor = anchors[descriptor.id] {
                            let state = panelStates[descriptor.id] ?? MorphPanelRuntimeState()
                            MetaballForegroundLayer(
                                descriptor: descriptor,
                                triggerRect: proxy[anchor],
                                panelGap: panelGap,
                                state: state,
                                onMeasuredSize: { size in
                                    var updated = panelStates[descriptor.id] ?? MorphPanelRuntimeState()
                                    if updated.measuredSize != size {
                                        updated.measuredSize = size
                                        panelStates[descriptor.id] = updated
                                    }
                                },
                                content: {
                                    expandedBody(for: descriptor)
                                }
                            )
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .onAppear {
            syncPanelStates(expansionMap: expansionMap)
        }
        .onChange(of: expansionMap) { newExpansionMap in
            syncPanelStates(expansionMap: newExpansionMap)
        }
    }

    private func syncPanelStates(expansionMap: [String: Bool]) {
        for (id, isExpanded) in expansionMap {
            let current = panelStates[id] ?? MorphPanelRuntimeState()
            if isExpanded && !current.targetExpanded {
                var next = current
                next.targetExpanded = true
                next.generation += 1
                let expectedGeneration = next.generation
                let wasMounted = next.isMounted
                next.isMounted = true
                if !wasMounted {
                    next.progress = 0
                }
                panelStates[id] = next

                if wasMounted {
                    withAnimation(morphAnimation(expanding: true)) {
                        panelStates[id]?.progress = 1
                    }
                } else {
                    Task { @MainActor in
                        await Task.yield()
                        guard panelStates[id]?.generation == expectedGeneration else { return }
                        withAnimation(morphAnimation(expanding: true)) {
                            panelStates[id]?.progress = 1
                        }
                    }
                }
            } else if !isExpanded && current.targetExpanded {
                var next = current
                next.targetExpanded = false
                next.generation += 1
                let expectedGeneration = next.generation
                panelStates[id] = next

                if #available(macOS 14.0, *) {
                    withAnimation(morphAnimation(expanding: false), completionCriteria: .logicallyComplete) {
                        panelStates[id]?.progress = 0
                    } completion: {
                        guard panelStates[id]?.generation == expectedGeneration,
                              panelStates[id]?.targetExpanded == false else { return }
                        panelStates[id]?.isMounted = false
                    }
                } else {
                    withAnimation(morphAnimation(expanding: false)) {
                        panelStates[id]?.progress = 0
                    }
                    panelStates[id]?.isMounted = false
                }
            }
        }
    }

    private func toolbarGroup(
        entries: [WorkspaceToolbarEntry],
        spacing: CGFloat,
        accessibilityLabel: String
    ) -> some View {
        HStack(alignment: .top, spacing: spacing) {
            ForEach(entries) { entry in
                switch entry {
                case .button(let item):
                    actionButton(item)
                case .menu(let menu):
                    menuButton(menu)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func actionButton(_ item: WorkspaceToolbarActionItem) -> some View {
        let isHighlighted = item.isActive

        return triggerButtonView(
            id: item.id,
            glyph: item.glyph,
            label: item.label,
            style: item.style,
            isActive: isHighlighted,
            isEnabled: item.isEnabled,
            panelAlignment: item.panelAlignment
        ) {
            if activeMenuIdentifier != nil {
                activeMenuIdentifier = nil
            }
            item.action()
        }
    }

    private func menuButton(_ menu: WorkspaceToolbarMenu) -> some View {
        let isExpanded = activeMenuIdentifier == menu.id
        let isHighlighted = menu.isActive || isExpanded

        return triggerButtonView(
            id: menu.id,
            glyph: menu.glyph,
            label: menu.label,
            style: menu.style,
            isActive: isHighlighted,
            isEnabled: menu.isEnabled,
            panelAlignment: .leading
        ) {
            toggleMenu(menu.id)
        }
    }

    private func triggerButtonView(
        id: String,
        glyph: WorkspaceToolbarGlyph,
        label: String,
        style: WorkspaceToolbarButtonStyle,
        isActive: Bool,
        isEnabled: Bool,
        panelAlignment: WorkspaceToolbarPanelAlignment?,
        action: @escaping () -> Void
    ) -> some View {
        let shape: GlassControlShape = switch style {
        case .circle: .circle
        case .capsule: .capsule
        }
        let isPillHighlighted = isActive && style != .circle

        return Button(action: action) {
            buttonLabel(
                glyph: glyph,
                style: style,
                isActive: isActive,
                isEnabled: isEnabled
            )
        }
        .buttonStyle(ToolbarPressStyle(
            shape: shape,
            tint: isPillHighlighted ? Color.accentColor : nil,
            outlineColor: isPillHighlighted ? Color.accentColor : toolOutlineColor,
            outlineOpacity: isPillHighlighted ? 0.30 : toolOutlineOpacity
        ))
        .disabled(!isEnabled)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
        .anchorPreference(key: ToolbarTriggerAnchorKey.self, value: .bounds) { anchor in
            panelAlignment != nil ? [id: anchor] : [:]
        }
    }

    @ViewBuilder
    private func buttonLabel(
        glyph: WorkspaceToolbarGlyph,
        style: WorkspaceToolbarButtonStyle,
        isActive: Bool,
        isEnabled: Bool
    ) -> some View {
        let foregroundColor: Color = if !isEnabled {
            Color.primary.opacity(0.32)
        } else if isActive && style == .circle {
            Color.accentColor
        } else {
            Color.primary.opacity(0.92)
        }

        switch style {
        case .circle:
            glyphView(glyph)
                .foregroundStyle(foregroundColor)
                .frame(width: buttonHeight, height: buttonHeight)
                .contentShape(Circle())
        case .capsule(let showsDropdownIndicator):
            HStack(spacing: 6) {
                glyphView(glyph)
                if showsDropdownIndicator {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .opacity(0.72)
                }
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, showsDropdownIndicator ? 15 : 16)
            .frame(minWidth: showsDropdownIndicator ? 62 : buttonHeight, minHeight: buttonHeight, maxHeight: buttonHeight)
            .contentShape(Capsule())
        }
    }

    @ViewBuilder
    private func glyphView(_ glyph: WorkspaceToolbarGlyph) -> some View {
        switch glyph {
        case .systemImage(let name):
            Image(systemName: name)
                .font(.system(size: 15, weight: .medium))
        case .text(let title):
            Text(title)
                .font(.system(size: 13, weight: .medium, design: .serif))
        case .dot(let size):
            Circle()
                .frame(width: size, height: size)
        }
    }

    @ViewBuilder
    private func expandedBody(for descriptor: ExpandableDescriptor) -> some View {
        switch descriptor.kind {
        case .menu(let menu):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(menu.items) { item in
                    menuItemRow(item, menuIdentifier: menu.id)
                }
            }
            .padding(9)
            .frame(width: 224)
        case .panel(let itemID, _):
            panelContent(itemID)
        }
    }

    private func menuItemRow(_ item: WorkspaceToolbarMenuItem, menuIdentifier: String) -> some View {
        Button {
            activeMenuIdentifier = nil
            item.action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.systemImage)
                    .frame(width: 18)
                Text(item.label)
                Spacer(minLength: 0)
                if item.isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .font(.system(size: 14, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(
                item.isSelected ? Color.accentColor.opacity(0.10) : Color.clear,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundStyle(item.isEnabled ? Color.primary : Color.secondary)
        .disabled(!item.isEnabled)
        .help(item.label)
        .accessibilityLabel(item.label)
        .accessibilityIdentifier(item.id)
    }

    private var allExpandableDescriptors: [ExpandableDescriptor] {
        let allEntries = configuration.leading + configuration.center + configuration.trailing
        return allEntries.compactMap { entry in
            switch entry {
            case .menu(let menu):
                return ExpandableDescriptor(
                    id: menu.id,
                    isExpanded: activeMenuIdentifier == menu.id,
                    alignment: .leading,
                    triggerShape: menu.style == .circle ? .circle : .capsule,
                    kind: .menu(menu)
                )
            case .button(let item):
                guard let panelAlignment = item.panelAlignment else { return nil }
                return ExpandableDescriptor(
                    id: item.id,
                    isExpanded: item.isActive,
                    alignment: panelAlignment,
                    triggerShape: item.style == .circle ? .circle : .capsule,
                    kind: .panel(item.id, panelAlignment)
                )
            }
        }
    }

    private var hasAnyExpandedItem: Bool {
        if activeMenuIdentifier != nil { return true }
        let allEntries = configuration.leading + configuration.center + configuration.trailing
        return allEntries.contains { entry in
            if case .button(let item) = entry, item.panelAlignment != nil, item.isActive {
                return true
            }
            return false
        }
    }

    private func dismissAllExpanded() {
        activeMenuIdentifier = nil
        let allEntries = configuration.leading + configuration.center + configuration.trailing
        for entry in allEntries {
            if case .button(let item) = entry, item.panelAlignment != nil, item.isActive {
                item.action()
            }
        }
    }

    private var toolOutlineOpacity: Double {
        let config = GlassPanelConfiguration.tool
        return colorScheme == .dark ? config.darkOutlineOpacity : 0.10
    }

    private var toolOutlineColor: Color {
        colorScheme == .dark ? .white : .black
    }

    private func toggleMenu(_ identifier: String) {
        if activeMenuIdentifier == identifier {
            activeMenuIdentifier = nil
        } else {
            activeMenuIdentifier = identifier
        }
    }

    private func morphAnimation(expanding: Bool) -> Animation {
        if reduceMotion { return .easeInOut(duration: 0.14) }
        // Respond promptly, then settle without the spring's size overshoot.
        return expanding
            ? .timingCurve(0.20, 0.55, 0.28, 1, duration: 0.32)
            : .timingCurve(0.32, 0, 0.45, 1, duration: 0.24)
    }
}

/// The lens and label scale about the same fixed center; the native hit shape never moves.
private struct ToolbarPressStyle: ButtonStyle {
    let shape: GlassControlShape
    let tint: Color?
    let outlineColor: Color
    let outlineOpacity: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isEnabled
        let scales = WorkspaceToolbarMotion.pressScale(active: pressed, reduceMotion: reduceMotion)
        return ZStack {
            configuration.label
                .scaleEffect(scales.glyph, anchor: .center)
                .background {
                    GeometryReader { geometry in
                        let size = geometry.size
                        ToolbarTriggerLens(
                            shape: shape, tint: tint, outlineColor: outlineColor,
                            outlineOpacity: outlineOpacity
                        )
                        // Resize the actual material around the center without changing layout.
                        .frame(width: size.width * scales.lens.width,
                               height: size.height * scales.lens.height)
                        .position(x: size.width / 2, y: size.height / 2)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
        }
        .contentShape(shape)
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78), value: pressed)
        .zIndex(pressed ? 1 : 0)
    }
}

private struct ToolbarTriggerLens: View {
    let shape: GlassControlShape
    let tint: Color?
    let outlineColor: Color
    let outlineOpacity: Double

    var body: some View {
        glass
            .overlay {
                shape.stroke(outlineColor.opacity(outlineOpacity), lineWidth: 1)
            }
    }

    @ViewBuilder
    private var glass: some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            // Keep AppKit's native press tracking on Button rather than adding
            // a second interactive glass state that can linger after dismissal.
            shape.fill(.clear)
                .glassEffect(Glass.regular.tint(tint?.opacity(0.22)), in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
                .overlay { if let tint { shape.fill(tint.opacity(0.18)) } }
        }
    }
}

private struct ExpandableDescriptor: Identifiable {
    enum Kind {
        case menu(WorkspaceToolbarMenu)
        case panel(String, WorkspaceToolbarPanelAlignment)
    }

    let id: String
    let isExpanded: Bool
    let alignment: WorkspaceToolbarPanelAlignment
    let triggerShape: GlassControlShape
    let kind: Kind

    var expansionToken: String {
        "\(id):\(isExpanded)"
    }
}

private struct MorphPanelRuntimeState: Sendable {
    var measuredSize: CGSize = CGSize(width: 224, height: 140)
    var isMounted = false
    var targetExpanded = false
    var progress: CGFloat = 0
    var generation = 0
}

private struct MorphGeometry {
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    let startCenter: CGPoint
    let currentCenter: CGPoint
    let dynamicSpacing: CGFloat
    let shellOpacity: CGFloat
    let contentOpacity: CGFloat
    let bridgeOpacity: CGFloat

    init(descriptor: ExpandableDescriptor, triggerRect: CGRect, panelGap: CGFloat, state: MorphPanelRuntimeState) {
        let targetWidth = max(state.measuredSize.width, 40)
        let targetHeight = max(state.measuredSize.height, 40)
        let collapsedSize = min(triggerRect.width, triggerRect.height)

        let progress = min(1, max(0, state.progress))
        width = collapsedSize + (targetWidth - collapsedSize) * progress
        height = collapsedSize + (targetHeight - collapsedSize) * progress
        cornerRadius = (collapsedSize / 2) + (22 - (collapsedSize / 2)) * progress

        startCenter = CGPoint(x: triggerRect.midX, y: triggerRect.midY)
        let displacement = WorkspaceToolbarMotion.panelDisplacement(
            trigger: triggerRect.size, panel: state.measuredSize, gap: panelGap, alignment: descriptor.alignment
        )
        currentCenter = CGPoint(
            x: startCenter.x + displacement.width * progress,
            y: startCenter.y + displacement.height * progress
        )

        dynamicSpacing = 38 * max(0, 1 - progress)
        shellOpacity = Self.fade(progress, from: 0, to: 0.16)
        contentOpacity = Self.fade(progress, from: 0.28, to: 0.78)
        bridgeOpacity = shellOpacity * (1 - Self.fade(progress, from: 0.12, to: 0.48))
    }

    private static func fade(_ progress: CGFloat, from start: CGFloat, to end: CGFloat) -> CGFloat {
        let t = min(1, max(0, (progress - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }
}

/// Bottom glass layer rendered behind the toolbar triggers inside its own `GlassEffectContainer`.
private struct MetaballGlassLayer: View, Animatable {
    let descriptor: ExpandableDescriptor
    let triggerRect: CGRect
    let panelGap: CGFloat
    nonisolated var state: MorphPanelRuntimeState
    nonisolated var animatableData: CGFloat {
        get { state.progress }
        set { state.progress = newValue }
    }
    let colorScheme: ColorScheme

    var body: some View {
        let geom = MorphGeometry(descriptor: descriptor, triggerRect: triggerRect, panelGap: panelGap, state: state)
        let shape = RoundedRectangle(cornerRadius: geom.cornerRadius, style: .continuous)

        metaballContainer(spacing: geom.dynamicSpacing) {
            ZStack(alignment: .topLeading) {
                triggerBridgeAnchor
                    .position(geom.startCenter)
                    .opacity(geom.bridgeOpacity)

                panelGlass(shape: shape)
                    .frame(width: geom.width, height: geom.height)
                    .opacity(geom.shellOpacity)
                    .position(geom.currentCenter)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func metaballContainer<Inner: View>(spacing: CGFloat, @ViewBuilder inner: () -> Inner) -> some View {
        #if os(macOS)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                inner()
            }
        } else {
            inner()
        }
        #else
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                inner()
            }
        } else {
            inner()
        }
        #endif
    }

    @ViewBuilder
    private var triggerBridgeAnchor: some View {
        #if os(macOS)
        if #available(macOS 26.0, *) {
            descriptor.triggerShape.fill(.clear)
                .frame(width: triggerRect.width, height: triggerRect.height)
                .glassEffect(Glass.regular, in: descriptor.triggerShape)
        } else {
            EmptyView()
        }
        #else
        if #available(iOS 26.0, *) {
            descriptor.triggerShape.fill(.clear)
                .frame(width: triggerRect.width, height: triggerRect.height)
                .glassEffect(Glass.regular, in: descriptor.triggerShape)
        } else {
            EmptyView()
        }
        #endif
    }

    @ViewBuilder
    private func panelGlass(shape: RoundedRectangle) -> some View {
        let popupConfig = GlassPanelConfiguration.popup
        let outlineOpacity = colorScheme == .dark ? popupConfig.darkOutlineOpacity : popupConfig.outlineOpacity

        #if os(macOS)
        if #available(macOS 26.0, *) {
            shape.fill(.clear)
                .glassEffect(Glass.regular, in: shape)
                .overlay {
                    shape.stroke(.white.opacity(outlineOpacity), lineWidth: 1)
                        .allowsHitTesting(false)
                }
        } else {
            shape.fill(.ultraThinMaterial)
                .overlay {
                    shape.stroke(.white.opacity(outlineOpacity), lineWidth: 1)
                        .allowsHitTesting(false)
                }
        }
        #else
        if #available(iOS 26.0, *) {
            shape.fill(.clear)
                .glassEffect(Glass.regular, in: shape)
                .overlay {
                    shape.stroke(.white.opacity(outlineOpacity), lineWidth: 1)
                        .allowsHitTesting(false)
                }
        } else {
            shape.fill(.ultraThinMaterial)
                .overlay {
                    shape.stroke(.white.opacity(outlineOpacity), lineWidth: 1)
                        .allowsHitTesting(false)
                }
        }
        #endif
    }
}

/// Crisp foreground content layer rendered above the toolbar and outside any glass container.
private struct MetaballForegroundLayer<Content: View>: View, Animatable {
    let descriptor: ExpandableDescriptor
    let triggerRect: CGRect
    let panelGap: CGFloat
    nonisolated var state: MorphPanelRuntimeState
    nonisolated var animatableData: CGFloat {
        get { state.progress }
        set { state.progress = newValue }
    }
    let onMeasuredSize: (CGSize) -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        if state.isMounted {
            let geom = MorphGeometry(descriptor: descriptor, triggerRect: triggerRect, panelGap: panelGap, state: state)
            let shape = RoundedRectangle(cornerRadius: geom.cornerRadius, style: .continuous)

            content()
                .fixedSize()
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { onMeasuredSize(geo.size) }
                            .onChange(of: geo.size) { newSize in
                                onMeasuredSize(newSize)
                            }
                    }
                )
                .opacity(geom.contentOpacity)
                .frame(width: geom.width, height: geom.height)
                .clipShape(shape)
                .position(geom.currentCenter)
                .allowsHitTesting(descriptor.isExpanded)
        }
    }
}
