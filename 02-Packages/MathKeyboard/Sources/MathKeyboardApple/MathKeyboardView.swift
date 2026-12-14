#if canImport(SwiftUI)
import MathKeyboard
import SwiftUI

/// SwiftUI frontend for the structured keyboard. The view owns only transient keyboard state.
public struct MathKeyboardView: View {
    private let onIntent: (MathKeyboardIntent) -> Void
    private let panelMaterialStrength: Double
    private let onCancelEditing: (() -> Void)?
    private let topAccessory: AnyView?
    private let topAccessoryHeight: CGFloat
    private let handedness: MathKeyboardHandedness
    @Environment(\.colorScheme) private var colorScheme
    @State private var state = MathKeyboardState()
    @State private var handwritingStrokes: [[CGPoint]] = []
    @State private var isDrawingStroke = false

    private static let referenceKeyWidth: CGFloat = 66

    public init(
        panelMaterialStrength: Double = 0.28,
        topAccessory: AnyView? = nil,
        topAccessoryHeight: CGFloat = 38,
        handedness: MathKeyboardHandedness = .right,
        onCancelEditing: (() -> Void)? = nil,
        onIntent: @escaping (MathKeyboardIntent) -> Void
    ) {
        self.panelMaterialStrength = min(max(panelMaterialStrength, 0), 0.5)
        self.topAccessory = topAccessory
        self.topAccessoryHeight = max(38, topAccessoryHeight)
        self.handedness = handedness
        self.onCancelEditing = onCancelEditing
        self.onIntent = onIntent
    }

    public var body: some View {
        GeometryReader { geometry in
            let sizing = resolvedSizing(for: geometry.size)
            let accessorySpacing = max(12, sizing.keyGap * 1.8)
            VStack(spacing: accessorySpacing) {
                if let topAccessory {
                    HStack(alignment: .center, spacing: 8) {
                        topAccessory
                            .frame(maxWidth: .infinity)
                            .frame(height: topAccessoryHeight)
                    }
                    .frame(maxWidth: min(sizing.totalWidth, geometry.size.width), minHeight: topAccessoryHeight, maxHeight: topAccessoryHeight)
                }

                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        materialKeyboard(sizing: sizing)
                            .frame(width: sizing.totalWidth, height: sizing.keyboardHeight)
                        Spacer(minLength: 0)
                    }
                    .frame(minWidth: geometry.size.width)
                }
                .frame(height: sizing.keyboardHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .foregroundStyle(palette.ink)
        }
        .onAppear {
            if state.handedness != handedness {
                state.apply(.setHandedness(handedness))
            }
        }
        .onChange(of: handedness) { newValue in
            if state.handedness != newValue {
                state.apply(.setHandedness(newValue))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Math keyboard")
    }

    private var palette: KeyboardPalette {
        colorScheme == .dark ? .dark : .light
    }

    private func handednessControl(sizing: KeyboardSizing) -> some View {
        HStack(spacing: 2) {
            handednessButton(.left, title: "左", identifier: "math-keyboard-handedness-left", sizing: sizing)
            handednessButton(.right, title: "右", identifier: "math-keyboard-handedness-right", sizing: sizing)
        }
        .padding(.horizontal, 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("键盘布局")
        .accessibilityIdentifier("math-keyboard-handedness")
    }

    private func handednessButton(
        _ handedness: MathKeyboardHandedness,
        title: String,
        identifier: String,
        sizing: KeyboardSizing
    ) -> some View {
        let selected = state.handedness == handedness
        return Button {
            dispatch(.setHandedness(handedness))
        } label: {
            Text(title)
                .font(.system(size: max(9, sizing.keyWidth * 0.17), weight: selected ? .medium : .regular))
                .foregroundStyle(palette.ink)
                .frame(maxWidth: .infinity, minHeight: sizing.dockButtonHeight * 0.58)
                .keyboardMaterialSurface(
                    cornerRadius: 8,
                    fallback: selected ? palette.selected : palette.keyFill
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(handedness == .left ? "左手键盘布局" : "右手键盘布局")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func materialKeyboard(sizing: KeyboardSizing) -> some View {
        keyboard(sizing: sizing)
    }

    private func keyboard(sizing: KeyboardSizing) -> some View {
        HStack(spacing: sizing.sectionGap) {
            if state.handedness == .left {
                mainBoard(sizing: sizing)
                dock(sizing: sizing)
            } else {
                dock(sizing: sizing)
                mainBoard(sizing: sizing)
            }
        }
        .frame(height: sizing.keyboardHeight)
        .animation(.easeInOut(duration: 0.18), value: state.handedness)
    }

    private func mainBoard(sizing: KeyboardSizing) -> some View {
        let expandedLayer = state.layer == .alphabet || state.layer == .handwriting
        let expandedWidth = sizing.switchPanelWidth + sizing.sectionGap + sizing.fixedPanelWidth

        return HStack(spacing: sizing.sectionGap) {
            if state.handedness == .left {
                if expandedLayer {
                    layerPanel(sizing: sizing, expandedWidth: expandedWidth)
                    controlArea(sizing: sizing)
                } else {
                    fixedKeypad(sizing: sizing)
                    layerPanel(sizing: sizing, expandedWidth: expandedWidth)
                    controlArea(sizing: sizing)
                }
            } else if expandedLayer {
                controlArea(sizing: sizing)
                layerPanel(sizing: sizing, expandedWidth: expandedWidth)
            } else {
                controlArea(sizing: sizing)
                layerPanel(sizing: sizing, expandedWidth: expandedWidth)
                fixedKeypad(sizing: sizing)
            }
        }
        .padding(sizing.boardPadding)
        .frame(height: sizing.boardHeight)
        .keyboardGlassPanelSurface(
            cornerRadius: 24,
            stroke: palette.backplateEdge,
            materialStrength: panelMaterialStrength
        )
    }

    private func layerPanel(sizing: KeyboardSizing, expandedWidth: CGFloat) -> some View {
        Group {
            if state.layer == .handwriting {
                handwritingPanel(sizing: sizing)
                    .frame(width: expandedWidth - sizing.switchPanelPadding * 2, height: sizing.gridHeight)
            } else if state.layer == .alphabet {
                alphabetKeyLayer(sizing: sizing)
                    .frame(width: expandedWidth - sizing.switchPanelPadding * 2, height: sizing.gridHeight)
            } else {
                keyLayer(sizing: sizing)
                    .frame(width: sizing.switchContentWidth, height: sizing.gridHeight)
            }
        }
        .padding(sizing.switchPanelPadding)
        .frame(width: state.layer == .alphabet || state.layer == .handwriting ? expandedWidth : sizing.switchPanelWidth,
               height: sizing.switchPanelHeight)
        .keyboardGlassPanelSurface(
            cornerRadius: 25,
            stroke: palette.backplateEdge,
            materialStrength: panelMaterialStrength,
            appliesTint: false
        )
    }

    private func dock(sizing: KeyboardSizing) -> some View {
        let horizontalPadding = sizing.keyGap * 0.65
        let verticalPadding = sizing.keyGap * 0.9
        let buttonSpacing = sizing.keyGap * 0.55
        let outerRadius = sizing.dockWidth / 2
        let innerRadius = max(14, (sizing.dockWidth - horizontalPadding * 2) / 2)

        return VStack(spacing: buttonSpacing) {
            ForEach(MathKeyboardLayer.allCases, id: \.self) { layer in
                dockButton(layer, sizing: sizing, cornerRadius: innerRadius)
            }
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .frame(width: sizing.dockWidth, height: sizing.dockHeight)
        .keyboardGlassPanelSurface(
            cornerRadius: outerRadius,
            stroke: palette.backplateEdge,
            materialStrength: panelMaterialStrength
        )
    }

    private func dockButton(_ layer: MathKeyboardLayer, sizing: KeyboardSizing, cornerRadius: CGFloat) -> some View {
        let selected = state.layer == layer
        return Button {
            dispatch(.switchLayer(layer))
        } label: {
            Text(layerTitle(layer))
                .font(dockFont(for: layer, sizing: sizing))
                .foregroundStyle(palette.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .keyboardMaterialSurface(
                    cornerRadius: cornerRadius,
                    isSelected: selected,
                    selectedOnly: true
                )
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(layerTitle(layer))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func keyLayer(sizing: KeyboardSizing) -> some View {
            LazyVGrid(columns: sizing.switchColumns, spacing: sizing.keyGap) {
            ForEach(MathKeyboardKeyCatalog.keys(for: state.layer)) { key in
                keyButton(key, sizing: sizing, style: .math)
            }
        }
        .frame(width: sizing.switchContentWidth, height: sizing.gridHeight, alignment: .center)
    }

    private func alphabetKeyLayer(sizing: KeyboardSizing) -> some View {
        let keys = MathKeyboardKeyCatalog.alphabetKeys(state.alphabet)
        let numbers = keys.filter { $0.id.hasPrefix("alphabet-digit-") }
        let symbols = keys.filter { $0.id.hasPrefix("alpha-") }
        let letterWidth = sizing.letterWidth

        return HStack(spacing: sizing.sectionGap) {
            VStack(spacing: sizing.letterGap) {
                HStack(spacing: sizing.letterGap) { ForEach(numbers) { keyButton($0, sizing: sizing, style: .letter) } }
                physicalRow("qwertyuiop", keys: keys, sizing: sizing)
                physicalRow("asdfghjkl", keys: keys, sizing: sizing)
                HStack(spacing: sizing.letterGap) {
                    modifierButton(title: state.shiftState == .capsLock ? "⇪" : "⇧", sizing: sizing, selected: state.shiftState != .off) {
                        let next: MathKeyboardShiftState = state.shiftState == .off ? .oneShot : (state.shiftState == .oneShot ? .capsLock : .off)
                        dispatch(.setShiftState(next))
                    }
                    HStack(spacing: sizing.letterGap) {
                        ForEach(physicalRowKeys("zxcvbnm", keys: keys)) {
                            keyButton($0, sizing: sizing, style: .letter)
                        }
                    }
                    modifierButton(title: state.alphabet == .latin ? "α" : "A", sizing: sizing, selected: false) {
                        dispatch(.switchAlphabet(state.alphabet == .latin ? .greek : .latin))
                    }
                    .help(state.alphabet == .latin ? "Switch to Greek" : "Switch to Latin")
                }
            }
            .frame(maxWidth: .infinity)

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(letterWidth), spacing: sizing.letterGap), count: 2), spacing: sizing.letterGap) {
                ForEach(symbols) { keyButton($0, sizing: sizing, style: .letterSymbol) }
            }
            .frame(width: letterWidth * 2 + sizing.letterGap, height: sizing.gridHeight)
        }
        .frame(width: sizing.expandedLayerContentWidth - sizing.switchPanelPadding * 2, height: sizing.gridHeight)
    }

    private func physicalRow(_ row: String, keys: [MathKeyboardKey], sizing: KeyboardSizing) -> some View {
        HStack(spacing: sizing.letterGap) {
            ForEach(physicalRowKeys(row, keys: keys)) {
                keyButton($0, sizing: sizing, style: .letter)
            }
        }
        .frame(height: sizing.letterHeight)
    }

    private func physicalRowKeys(_ row: String, keys: [MathKeyboardKey]) -> [MathKeyboardKey] {
        row.compactMap { physical in
            keys.first { $0.id == "\(state.alphabet == .latin ? "letter" : "greek")-\(physical)" }
        }
    }

    private func modifierButton(title: String, sizing: KeyboardSizing, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: max(12, sizing.letterWidth * 0.3), weight: .medium))
                .foregroundStyle(palette.ink)
                .frame(width: sizing.letterWidth * 1.12, height: sizing.letterHeight)
                .keyboardMaterialSurface(
                    cornerRadius: 17,
                    fallback: selected ? palette.selected : palette.keyFill
                )
        }
        .buttonStyle(.plain)
    }

    private func fixedKeypad(sizing: KeyboardSizing) -> some View {
        LazyVGrid(columns: sizing.fixedColumns, spacing: sizing.fixedKeyGap) {
            ForEach(MathKeyboardKeyCatalog.fixed) { key in
                keyButton(key, sizing: sizing, style: .fixed)
            }
        }
        .frame(width: sizing.fixedPanelWidth, height: sizing.gridHeight, alignment: .center)
    }

    private func controlArea(sizing: KeyboardSizing) -> some View {
        VStack(spacing: sizing.keyGap) {
            HStack(spacing: sizing.keyGap) {
                actionButton("arrow.uturn.backward", title: "Undo", sizing: sizing, intent: .undo)
                actionButton("arrow.uturn.forward", title: "Redo", sizing: sizing, intent: .redo)
            }
            HStack(spacing: sizing.keyGap) {
                actionButton("delete.left", title: "Delete backward", sizing: sizing, intent: .deleteBackward)
                actionButton("return", title: "Confirm", sizing: sizing, intent: .confirm)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: sizing.keyGap), count: 3), spacing: sizing.keyGap) {
                Color.clear.frame(height: sizing.controlKeyHeight)
                arrowButton("↑", title: "Navigate up", sizing: sizing, direction: .up)
                Color.clear.frame(height: sizing.controlKeyHeight)
                arrowButton("←", title: "Navigate left", sizing: sizing, direction: .left)
                arrowButton("↓", title: "Navigate down", sizing: sizing, direction: .down)
                arrowButton("→", title: "Navigate right", sizing: sizing, direction: .right)
            }
            .frame(height: sizing.arrowHeight)
        }
        .frame(width: sizing.controlAreaWidth, height: sizing.controlAreaHeight)
    }

    private func actionButton(_ symbol: String, title: String, sizing: KeyboardSizing, intent: MathKeyboardIntent) -> some View {
        Button { dispatch(intent) } label: {
            Image(systemName: symbol)
                .font(.system(size: sizing.keyWidth * 0.32, weight: .regular))
                .foregroundStyle(palette.ink)
                .frame(maxWidth: .infinity, minHeight: sizing.controlKeyHeight)
                .legacyKeyboardKeySurface(cornerRadius: 18, role: .standard, isInteractive: true)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }

    private func arrowButton(
        _ title: String,
        title accessibilityTitle: String,
        sizing: KeyboardSizing,
        direction: MathKeyboardDirection
    ) -> some View {
        return Button {
            dispatch(.navigate(direction))
        } label: {
            Text(title)
                .font(.system(size: sizing.keyWidth * 0.38, weight: .regular))
                .foregroundStyle(palette.ink)
                .frame(maxWidth: .infinity, minHeight: sizing.controlKeyHeight)
                .legacyKeyboardKeySurface(cornerRadius: 18, role: .system, isInteractive: true)
        }
        .buttonStyle(.plain)
        .help(accessibilityTitle)
        .accessibilityLabel(accessibilityTitle)
    }

    private func handwritingPanel(sizing: KeyboardSizing) -> some View {
        VStack(spacing: sizing.keyGap) {
            HStack(spacing: sizing.keyGap) {
                Text("Handwriting input")
                    .font(.system(size: max(10, sizing.keyWidth * 0.18), weight: .medium))
                Spacer()
                handwritingAction("Clear", action: .clear, sizing: sizing, disabled: !state.handwritingHasInk)
                handwritingAction("Cancel", action: .cancel, sizing: sizing)
                handwritingAction("Confirm", action: .confirm, sizing: sizing, disabled: !state.handwritingHasInk)
            }
            .foregroundStyle(palette.muted)

            Canvas { context, _ in
                for stroke in handwritingStrokes where stroke.count > 1 {
                    var path = Path()
                    path.addLines(stroke)
                    context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
            }
            .keyboardMaterialSurface(cornerRadius: 20, fallback: palette.keyFill)
            .overlay {
                if handwritingStrokes.isEmpty {
                    Text("Draw here · recognition is not connected")
                        .font(.system(size: max(10, sizing.keyWidth * 0.18)))
                        .foregroundStyle(palette.muted)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if isDrawingStroke {
                            handwritingStrokes[handwritingStrokes.count - 1].append(value.location)
                        } else {
                            handwritingStrokes.append([value.location])
                            isDrawingStroke = true
                        }
                        state.setHandwritingHasInk(true)
                    }
                    .onEnded { _ in isDrawingStroke = false }
            )
            .accessibilityLabel("Handwriting drawing surface, recognition unavailable")
        }
        .padding(sizing.switchPanelPadding / 2)
    }

    private func handwritingAction(
        _ title: String,
        action: MathKeyboardHandwritingAction,
        sizing: KeyboardSizing,
        disabled: Bool = false
    ) -> some View {
        Button(title) {
            if action == .clear || action == .cancel {
                handwritingStrokes.removeAll()
                isDrawingStroke = false
            }
            dispatch(.handwriting(action))
        }
        .font(.system(size: max(10, sizing.keyWidth * 0.16)))
        .foregroundStyle(palette.ink)
        .padding(.horizontal, sizing.letterGap * 2)
        .frame(minHeight: sizing.dockButtonHeight * 0.7)
        .keyboardMaterialSurface(cornerRadius: 9, fallback: palette.keyFill)
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1)
    }

    private func keyButton(_ key: MathKeyboardKey, sizing: KeyboardSizing, style: KeyStyle) -> some View {
        let intent = MathKeyboardKeyCatalog.intent(for: key, in: state)
        let keyIsUnavailable = intent == nil
        let title = MathKeyboardKeyCatalog.title(for: key, in: state)
        let keyForeground = legacyKeyRole(for: key) == .accent ? Color.white : palette.ink

        return Button {
            guard let intent else { return }
            dispatch(intent)
        } label: {
            MathKeyboardFormulaKeycap(key: key, intent: intent, title: title, foreground: keyForeground)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .legacyKeyboardKeySurface(
                    cornerRadius: style == .letter ? 17 : 19,
                    role: legacyKeyRole(for: key),
                    isInteractive: !keyIsUnavailable
                )
                .overlay(alignment: .topTrailing) {
                    if !key.variants.isEmpty {
                        Circle()
                            .fill(palette.muted.opacity(0.55))
                            .frame(width: 4, height: 4)
                            .padding(8)
                    }
                }
                .opacity(keyIsUnavailable ? 0.38 : 1)
                .contentShape(RoundedRectangle(
                    cornerRadius: style == .letter ? 17 : 19,
                    style: .continuous
                ))
        }
        .buttonStyle(.plain)
        .disabled(keyIsUnavailable)
        .frame(width: style == .letter ? sizing.letterWidth : sizing.keyWidth,
               height: style == .letter ? sizing.letterHeight : sizing.keyHeight)
        .accessibilityLabel(title)
        .accessibilityHint(key.variants.isEmpty ? "" : "Press and hold for variants")
        .help(keyIsUnavailable ? unavailableText(key.availability) : (key.variants.isEmpty ? title : "\(title) · press and hold for variants"))
        .contextMenu {
            if !key.variants.isEmpty {
                ForEach(key.variants) { variant in
                    Button(variant.title) {
                        guard case .supported = variant.availability, let intent = variant.intent else { return }
                        dispatch(intent)
                    }
                    .disabled(isUnavailable(variant.availability))
                }
            }
        }
    }

    private func legacyKeyRole(for key: MathKeyboardKey) -> LegacyKeyboardKeyRole {
        if key.id == "fixed-=" { return .accent }
        switch key.id {
        case "fraction", "sqrt", "square", "power", "subscript", "group-parentheses",
             "alpha-power", "alpha-sqrt", "alpha-fraction", "alpha-group", "alpha-subscript":
            return .template
        default:
            return .standard
        }
    }

    private func dockFont(for layer: MathKeyboardLayer, sizing: KeyboardSizing) -> Font {
        let size = min(20, sizing.keyWidth * 0.30)
        return switch layer {
        case .functions: .system(size: size, weight: .regular, design: .serif).italic()
        case .alphabet: .system(size: size, weight: .regular, design: .serif)
        case .operators, .setLogic: .system(size: size * 0.9, weight: .regular, design: .serif)
        case .handwriting: .system(size: size, weight: .regular)
        }
    }

    private func layerTitle(_ layer: MathKeyboardLayer) -> String {
        switch layer {
        case .functions: "f(x)"
        case .alphabet: "aBγ"
        case .operators: "∑∫≠"
        case .setLogic: "∈&¬"
        case .handwriting: "✎"
        }
    }

    private func isUnavailable(_ availability: MathKeyboardKeyAvailability) -> Bool {
        if case .unavailable = availability { true } else { false }
    }

    private func unavailableText(_ availability: MathKeyboardKeyAvailability) -> String {
        guard case .unavailable(let reason) = availability else { return "" }
        return String(describing: reason)
    }

    private func dispatch(_ intent: MathKeyboardIntent) {
        state.apply(intent)
        onIntent(intent)
        if case .insertSymbol(let symbol) = intent, symbol != ";", state.shiftState == .oneShot {
            state.apply(.setShiftState(.off))
        }
    }

    private func resolvedSizing(for size: CGSize) -> KeyboardSizing {
        let availableBoardHeight: CGFloat
        if topAccessory != nil {
            let headerHeight = max(38, topAccessoryHeight)
            availableBoardHeight = max(1, size.height - headerHeight - 14)
        } else {
            availableBoardHeight = max(1, size.height)
        }
        return Self.boardSizing(availableWidth: size.width, availableHeight: availableBoardHeight)
    }

    /// The visible board geometry when used without an accessory.
    public static func boardMetrics(in size: CGSize) -> (height: CGFloat, keyGap: CGFloat) {
        let sizing = boardSizing(availableWidth: size.width, availableHeight: max(1, size.height))
        return (sizing.keyboardHeight, sizing.keyGap)
    }

    private static func boardSizing(availableWidth: CGFloat, availableHeight: CGFloat) -> KeyboardSizing {
        var lower = CGFloat(32)
        var upper = referenceKeyWidth

        for _ in 0..<18 {
            let candidateWidth = (lower + upper) / 2
            let candidate = KeyboardSizing(keyWidth: candidateWidth)
            if candidate.totalWidth <= availableWidth,
               candidate.keyboardHeight <= availableHeight {
                lower = candidateWidth
            } else {
                upper = candidateWidth
            }
        }

        return KeyboardSizing(keyWidth: lower)
    }
}

private enum KeyStyle {
    case math
    case fixed
    case letter
    case letterSymbol
}

private struct KeyboardSizing {
    let keyWidth: CGFloat

    var keyGap: CGFloat { max(3, keyWidth * 7 / 66) }
    var fixedKeyGap: CGFloat { max(2, keyWidth * 4.375 / 66) }
    var sectionGap: CGFloat { max(12, keyWidth * 22 / 66) }
    var boardPadding: CGFloat { max(6, keyWidth * 12 / 66) }
    var switchPanelPadding: CGFloat { max(7, keyWidth * 10 / 66) }
    var dockWidth: CGFloat { max(40, keyWidth * 56 / 66) }
    var controlAreaWidth: CGFloat { max(108, keyWidth * 162 / 66) }
    var controlKeyHeight: CGFloat { max(25, keyHeight) }
    var dockButtonHeight: CGFloat { max(22, keyWidth * 42 / 66) }
    var letterGap: CGFloat { max(2, keyWidth * 4 / 66) }
    var keyHeight: CGFloat { keyWidth / 1.3 }
    var gridHeight: CGFloat { keyHeight * 4 + keyGap * 3 }
    var switchContentWidth: CGFloat { keyWidth * 6 + keyGap * 5 }
    var switchPanelWidth: CGFloat { switchContentWidth + switchPanelPadding * 2 }
    var switchPanelHeight: CGFloat { gridHeight + switchPanelPadding * 2 }
    var fixedPanelWidth: CGFloat { keyWidth * 5 + fixedKeyGap * 4 }
    var boardHeight: CGFloat { max(switchPanelHeight, controlAreaHeight) + boardPadding * 2 }
    var dockHeight: CGFloat { boardHeight }
    var keyboardHeight: CGFloat { max(boardHeight, dockHeight) }
    var arrowHeight: CGFloat { controlKeyHeight * 2 + keyGap }
    var controlAreaHeight: CGFloat { controlKeyHeight * 2 + arrowHeight + keyGap * 3 }
    var letterWidth: CGFloat {
        let contentWidth = switchPanelWidth + fixedPanelWidth + sectionGap
        let widthFit = (contentWidth - switchPanelPadding * 2 - sectionGap - letterGap * 10) / 12
        let heightFit = ((gridHeight - 12) / 4) * 1.3
        return max(24, min(widthFit, heightFit))
    }
    var letterHeight: CGFloat { max(24, letterWidth / 1.3) }
    var expandedLayerContentWidth: CGFloat { switchPanelWidth + fixedPanelWidth + sectionGap }
    var totalWidth: CGFloat {
        dockWidth + sectionGap + boardPadding * 2 + controlAreaWidth
            + sectionGap * 2 + switchPanelWidth + fixedPanelWidth
    }
    var switchColumns: [GridItem] { Array(repeating: GridItem(.fixed(keyWidth), spacing: keyGap), count: 6) }
    var fixedColumns: [GridItem] { Array(repeating: GridItem(.fixed(keyWidth), spacing: fixedKeyGap), count: 5) }

    init(keyWidth: CGFloat) { self.keyWidth = keyWidth }
}

private struct KeyboardPalette {
    let ink: Color
    let muted: Color
    let edge: Color
    let selected: Color
    let keyFill: Color
    let backplateEdge: Color

    static let light = KeyboardPalette(
        ink: Color(red: 0.125, green: 0.145, blue: 0.169),
        muted: Color(red: 0.412, green: 0.455, blue: 0.475),
        edge: Color(red: 0.412, green: 0.455, blue: 0.475).opacity(0.16),
        selected: Color.accentColor.opacity(0.10),
        keyFill: Color.primary.opacity(0.025),
        backplateEdge: Color.primary.opacity(0.14)
    )

    static let dark = KeyboardPalette(
        ink: .white,
        muted: Color(red: 0.67, green: 0.71, blue: 0.74),
        edge: Color.white.opacity(0.10),
        selected: Color.black.opacity(0.44),
        keyFill: Color.black.opacity(0.56),
        backplateEdge: Color.white.opacity(0.19)
    )
}

/// Panel surface matching the previous FormulaKeyboard's native Glass path.
private struct KeyboardPanelGlassSurface: ViewModifier {
    let cornerRadius: CGFloat
    var stroke: Color? = nil
    var materialStrength: Double = 0.28
    var appliesTint = true
    @Environment(\.colorScheme) private var colorScheme

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var resolvedMaterialOpacity: Double {
        min(max(materialStrength / 0.5, 0), 1)
    }

    private var mixedTint: Color {
        guard appliesTint else { return .clear }
        return colorScheme == .dark ? Color.black.opacity(0.48) : Color.primary.opacity(0.025)
    }

    private var mixedGlassTint: Color {
        guard appliesTint else { return .clear }
        return colorScheme == .dark ? Color.black.opacity(0.16) : Color.primary.opacity(0.025)
    }

    func body(content: Content) -> some View {
        let resolvedStroke = stroke ?? Color.primary.opacity(0.14)
        Group {
            if #available(macOS 26.0, iOS 26.0, *) {
                content
                    .background {
                        ZStack {
                            shape.fill(.ultraThinMaterial).opacity(resolvedMaterialOpacity)
                            shape.fill(mixedTint)
                            Color.clear.glassEffect(.clear.tint(mixedGlassTint), in: shape)
                        }
                    }
                    .overlay { shape.stroke(resolvedStroke, lineWidth: 0.8) }
                    .clipShape(shape)
            } else {
                content
                    .background {
                        ZStack {
                            shape.fill(.ultraThinMaterial).opacity(resolvedMaterialOpacity)
                            shape.fill(mixedTint)
                        }
                    }
                    .overlay {
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.05), Color.white.opacity(0.03), .clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                    }
                    .overlay { shape.stroke(resolvedStroke, lineWidth: 0.8) }
                    .shadow(color: .black.opacity(0.07), radius: 3, y: 1.5)
                    .clipShape(shape)
            }
        }
    }

}

private struct KeyboardMaterialSurface: ViewModifier {
    let cornerRadius: CGFloat
    var fallback: Color? = nil
    var isSelected = false
    var selectedOnly = false

    @available(macOS 26.0, iOS 26.0, *)
    private var selectedGlass: Glass {
        if isSelected {
            .regular.interactive()
        } else {
            .clear.tint(fallback == .clear ? nil : fallback).interactive()
        }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if selectedOnly && !isSelected {
            content
        } else {
            content
                .background {
                    Group {
                        if #available(macOS 26.0, iOS 26.0, *) {
                            GlassEffectContainer {
                                shape
                                    .fill(.clear)
                                    .glassEffect(selectedGlass, in: shape)
                                    .overlay {
                                        shape.stroke(
                                            Color.primary.opacity(isSelected ? 0.22 : 0.14),
                                            lineWidth: 0.8
                                        )
                                    }
                            }
                        } else {
                            ZStack {
                                shape.fill(isSelected ? .regularMaterial : .ultraThinMaterial)
                                if let fallback {
                                    shape.fill(fallback)
                                }
                                shape.fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(isSelected ? 0.09 : 0.04),
                                            Color.white.opacity(isSelected ? 0.04 : 0.02),
                                            .clear
                                        ],
                                        startPoint: .top,
                                        endPoint: .center
                                    )
                                )
                            }
                            .overlay {
                                shape.stroke(Color.primary.opacity(isSelected ? 0.22 : 0.14), lineWidth: 0.8)
                            }
                            .shadow(color: .black.opacity(0.07), radius: 3, y: 1.5)
                        }
                    }
                }
                .clipShape(shape)
        }
    }
}

private enum LegacyKeyboardKeyRole: Equatable {
    case standard
    case template
    case accent
    case system
}

/// A key-cap surface behind its legend, using the previous eMathica keyboard's clear Glass style.
private struct LegacyKeyboardKeySurface: ViewModifier {
    let cornerRadius: CGFloat
    let role: LegacyKeyboardKeyRole
    let isInteractive: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var tint: Color {
        switch role {
        case .standard:
            colorScheme == .dark ? Color.black.opacity(0.56) : Color.primary.opacity(0.025)
        case .template:
            colorScheme == .dark ? Color.black.opacity(0.50) : Color.accentColor.opacity(0.05)
        case .system:
            colorScheme == .dark ? Color.black.opacity(0.52) : Color.primary.opacity(0.05)
        case .accent:
            colorScheme == .dark ? Color.black.opacity(0.48) : Color.accentColor.opacity(0.10)
        }
    }

    private var outline: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.18 : 0.12)
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                ZStack {
                    if #available(macOS 26.0, iOS 26.0, *) {
                        GlassEffectContainer {
                            shape.fill(.clear)
                                .glassEffect(.clear.tint(tint).interactive(isInteractive), in: shape)
                        }
                    } else {
                        ZStack {
                            shape.fill(.thinMaterial).opacity(0.74)
                            shape.fill(tint)
                            shape.fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.05), Color.white.opacity(0.03), .clear],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                        }
                    }
                    shape.stroke(outline, lineWidth: 0.8)
                }
            }
            .shadow(color: .black.opacity(0.07), radius: 3, y: 1.5)
            .clipShape(shape)
            .contentShape(shape)
    }
}

private extension View {
    func keyboardGlassPanelSurface(
        cornerRadius: CGFloat,
        stroke: Color? = nil,
        materialStrength: Double = 0.28,
        appliesTint: Bool = true
    ) -> some View {
        modifier(KeyboardPanelGlassSurface(
            cornerRadius: cornerRadius,
            stroke: stroke,
            materialStrength: min(max(materialStrength, 0), 0.5),
            appliesTint: appliesTint
        ))
    }
}

private extension View {
    func legacyKeyboardKeySurface(cornerRadius: CGFloat, role: LegacyKeyboardKeyRole, isInteractive: Bool) -> some View {
        modifier(LegacyKeyboardKeySurface(cornerRadius: cornerRadius, role: role, isInteractive: isInteractive))
    }
}

private extension View {
    func keyboardMaterialSurface(
        cornerRadius: CGFloat,
        fallback: Color? = nil,
        isSelected: Bool = false,
        selectedOnly: Bool = false
    ) -> some View {
        modifier(KeyboardMaterialSurface(
            cornerRadius: cornerRadius,
            fallback: fallback,
            isSelected: isSelected,
            selectedOnly: selectedOnly
        ))
    }
}
#endif
