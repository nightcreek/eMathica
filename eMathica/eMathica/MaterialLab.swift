import PlaneFeatureApple
import ProductUIApple
import SwiftUI

/// A small presentation wrapper around system Liquid Glass, with a system Material fallback.
struct GlassSurface<Content: View, SurfaceShape: Shape>: View {
    let variant: GlassVariant
    let shape: SurfaceShape
    let tintAlpha: Double
    let outlineOpacity: Double
    let glassLayerOpacity: Double
    @ViewBuilder var content: Content

    init(
        variant: GlassVariant,
        shape: SurfaceShape = RoundedRectangle(cornerRadius: 22, style: .continuous),
        tintAlpha: Double = 0,
        outlineOpacity: Double = 0.24,
        glassLayerOpacity: Double = 1,
        @ViewBuilder content: () -> Content
    ) {
        self.variant = variant
        self.shape = shape
        self.tintAlpha = tintAlpha
        self.outlineOpacity = outlineOpacity
        self.glassLayerOpacity = glassLayerOpacity
        self.content = content()
    }

    var body: some View {
        content
            .background {
                if #available(macOS 26.0, *) {
                    shape.fill(.clear)
                        .glassEffect(variant.glass(tintAlpha: tintAlpha), in: shape)
                        .opacity(glassLayerOpacity)
                } else {
                    shape.fill(.ultraThinMaterial).opacity(glassLayerOpacity)
                }
            }
            .overlay {
                shape.stroke(.white.opacity(outlineOpacity), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

/// Groups related glass samples so macOS 26 can coordinate their material rendering.
struct GlassGroup<Content: View>: View {
    @ViewBuilder var content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer { content }
        } else {
            content
        }
    }
}

private enum LabBackground: String, CaseIterable, Identifiable {
    case graph = "Coordinate grid"
    case text = "Dense text"
    case color = "Saturated color"
    case dark = "Dark environment"

    var id: String { rawValue }
}

private enum LabPanelKind: String, CaseIterable, Identifiable {
    case base = "底板面板"
    case keys = "按键面板"
    case input = "输入面板"
    case tools = "工具面板"
    case popup = "弹出面板"
    case status = "状态提示面板"

    var id: String { rawValue }

    var configuration: GlassPanelConfiguration {
        switch self {
        case .base: .keyboardBase
        case .keys: .key
        case .input: .input
        case .tools: .tool
        case .popup: .popup
        case .status: .status
        }
    }

    var subtitle: String {
        switch self {
        case .base: "键盘底板等高透光的大面积底层"
        case .keys: "点击区域覆盖整键，文字位于材质表面上方"
        case .input: "公式、参数和光标所在的输入区域"
        case .tools: "绘图与视角控制等紧凑工具组"
        case .popup: "叠放在数学内容上的菜单和上下文操作"
        case .status: "计算状态、结果和短提示信息"
        }
    }
}

struct MaterialLabView: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var background: LabBackground = .graph
    @State private var panel: LabPanelKind = .base
    @State private var appearance: ColorScheme = .light
    @State private var interactionCount = 0
    @State private var panelConfigurations = Dictionary(
        uniqueKeysWithValues: LabPanelKind.allCases.map { ($0, $0.configuration) }
    )

    private var activeConfiguration: GlassPanelConfiguration {
        panelConfigurations[panel] ?? panel.configuration
    }

    private var activeOutlineOpacity: Double {
        appearance == .dark ? activeConfiguration.darkOutlineOpacity : activeConfiguration.outlineOpacity
    }

    var body: some View {
        HStack(spacing: 0) {
            sampleStage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)

            controls
                .frame(width: 300)
                .padding(22)
                .background(.regularMaterial)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(appearance)
        .frame(minWidth: 900, minHeight: 620)
    }

    private var sampleStage: some View {
        ZStack {
            LabBackdrop(kind: background, appearance: appearance)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))

            VStack(spacing: 20) {
                Text("\(panel.rawValue) · \(background.rawValue)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.black.opacity(0.32), in: Capsule())
                    .foregroundStyle(.white)

                sampleContent
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var sampleContent: some View {
        if panel == .base {
            GlassBed(
                configuration: activeConfiguration,
                shape: RoundedRectangle(cornerRadius: 28, style: .continuous)
            ) {
                panelContents.frame(width: 456)
            }
            .foregroundStyle(.primary)
        } else if panel == .keys {
            keyPanel
        } else if panel == .tools {
            toolPanel
        } else {
            labPanelSurface(cornerRadius: 28) {
                panelContents.frame(width: 376)
            }
        }
    }

    private var keyPanel: some View {
        VStack(spacing: 6) {
            Text("点击区域 → 文字 → 材质按键").font(.caption.weight(.medium))
            HStack(spacing: 5) {
                ForEach(["7", "÷", "√", "x²"], id: \.self) { key in
                    Button {
                        interactionCount += 1
                    } label: {
                        labPanelSurface(cornerRadius: 13) {
                            Text(key).font(.system(size: 19, weight: .semibold, design: .rounded))
                                .frame(width: 42, height: 36)
                        }
                    }
                    .buttonStyle(.plain)
                    .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .accessibilityLabel("按键 \(key)")
                }
            }
            Text("已点击 \(interactionCount) 次").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var toolPanel: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("绘图工具", systemImage: "slider.horizontal.3").font(.headline)
            HStack(spacing: 6) {
                labTool("十字线", icon: "plus")
                labTool("缩放", icon: "magnifyingglass")
                labTool("视角", icon: "rotate.3d")
            }
            Text("小尺寸独立控件 · 当前 Regular / Clear 比例")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
    }

    @ViewBuilder
    private var panelContents: some View {
        switch panel {
        case .base:
            VStack(alignment: .leading, spacing: 12) {
                Label("GlassBed · 键盘底板", systemImage: "rectangle.bottomthird.inset.filled")
                    .font(.headline)
                Text("底板作为最底层材质；按键、文字和点击区域独立叠放在上方。")
                    .font(.caption)
                HStack(spacing: 8) {
                    ForEach(["x²", "sin", "∫", "π", "⌫"], id: \.self) { key in
                        Text(key).font(.system(size: 14, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity).frame(height: 34)
                            .background(.white.opacity(0.28), in: RoundedRectangle(cornerRadius: 9))
                    }
                }
            }
        case .keys:
            EmptyView()
        case .input:
            VStack(alignment: .leading, spacing: 10) {
                Label("公式输入", systemImage: "function")
                    .font(.headline)
                Text("f(x) = x² + 2x + 1")
                    .font(.system(.title3, design: .serif).weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.white.opacity(0.28), in: RoundedRectangle(cornerRadius: 12))
                Text("参数 · x ∈ [−2, 2]").font(.caption).foregroundStyle(.secondary)
            }
        case .tools:
            EmptyView()
        case .popup:
            VStack(alignment: .leading, spacing: 5) {
                Text("曲线选项").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                labPopupRow("编辑公式", icon: "pencil")
                labPopupRow("显示切线", icon: "tangent")
                labPopupRow("移除曲线", icon: "trash", destructive: true)
            }
        case .status:
            VStack(alignment: .leading, spacing: 10) {
                Label("计算完成", systemImage: "checkmark.circle.fill")
                    .font(.headline).foregroundStyle(.green)
                Text("积分结果").font(.caption).foregroundStyle(.secondary)
                Text("∫₀¹ (x² + 2x + 1) dx = 7/3")
                    .font(.system(.body, design: .serif).weight(.medium))
                Text("数值精度 · 0.0001").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func labTool(_ title: String, icon: String) -> some View {
        Button {} label: {
            labPanelSurface(cornerRadius: 12) {
                VStack(spacing: 5) {
                    Image(systemName: icon).font(.system(size: 15, weight: .medium))
                    Text(title).font(.caption2)
                }
                .frame(width: 58, height: 44)
            }
        }
        .buttonStyle(.plain)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func labPopupRow(_ title: String, icon: String, destructive: Bool = false) -> some View {
        Button {} label: {
            Label(title, systemImage: icon)
                .font(.subheadline)
                .foregroundStyle(destructive ? Color.red : Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 11).padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func labPanelSurface<Content: View>(
        cornerRadius: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let regularContribution = reduceTransparency ? 1 : activeConfiguration.regularShare
        let regularOpacity = reduceTransparency ? 1 : 1 - activeConfiguration.regularTransparency
        let tint = activeConfiguration.tintAlpha > 0.001
            ? Color.cyan.opacity(activeConfiguration.tintAlpha)
            : nil

        return content()
            .foregroundStyle(.primary)
            .background {
                if #available(macOS 26.0, *) {
                    ZStack {
                        shape.fill(.clear)
                            .glassEffect(Glass.regular.tint(tint), in: shape)
                            .opacity(regularContribution * regularOpacity)
                        shape.fill(.clear)
                            .glassEffect(Glass.clear.tint(tint), in: shape)
                            .opacity(1 - regularContribution)
                    }
                    .allowsHitTesting(false)
                } else {
                    shape.fill(.ultraThinMaterial)
                        .opacity(regularOpacity)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                shape.stroke(.white.opacity(activeOutlineOpacity), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    private var controls: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Material Lab").font(.title2.bold())
                Text("Compare native material over live content.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Picker("Background", selection: $background) {
                ForEach(LabBackground.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("面板种类", selection: $panel) {
                ForEach(LabPanelKind.allCases) { Text($0.rawValue).tag($0) }
            }
            Text(panel.subtitle)
                .font(.caption).foregroundStyle(.secondary)
            Picker("Appearance", selection: $appearance) {
                Text("Light").tag(ColorScheme.light)
                Text("Dark").tag(ColorScheme.dark)
            }

            Divider()
            VStack(alignment: .leading, spacing: 7) {
                Text("Apple 原生 SwiftUI API").font(.subheadline.weight(.semibold))
                Text("View.glassEffect(_:in:) · Glass.regular / .clear")
                Text("Glass.tint(_:) · Glass.interactive(_:) · GlassEffectContainer")
                Text("eMathica GlassBed · 键盘底板等高透光的最底层材质基底")
                Text("当前样例：\(panel.rawValue) · \(panel == .base ? "GlassBed" : "Regular + Clear 实验材质")")
                Text("点击区域与前景文字独立于底层材质")
                Text("SwiftUI Canvas · Button · Picker · Slider")
            }
            .font(.caption).foregroundStyle(.secondary)

            Divider()
            VStack(alignment: .leading, spacing: 7) {
                Text("Platform behavior").font(.subheadline.weight(.semibold))
                Text(supportsLiquidGlass
                     ? "System Liquid Glass API is available."
                     : "This macOS version uses SwiftUI ultraThinMaterial fallback.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("系统自动决定模糊、基础透光与折射；这些值没有对应的可调 Apple API。")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Apple Glass tint · 色调 alpha \(activeConfiguration.tintAlpha, format: .percent.precision(.fractionLength(0)))")
                    .font(.caption).foregroundStyle(.secondary)
                Slider(value: configurationBinding(\.tintAlpha), in: 0...0.7)
                    .disabled(!supportsLiquidGlass)
                    .accessibilityLabel("Apple Glass tint color alpha")
                Text("eMathica custom · 边缘描边透明度 \(activeOutlineOpacity, format: .percent.precision(.fractionLength(0)))")
                    .font(.caption).foregroundStyle(.secondary)
                Slider(
                    value: outlineOpacityBinding,
                    in: 0...(appearance == .dark ? GlassPanelConfiguration.darkOutlineOpacityLimit : 0.6)
                )
                    .accessibilityLabel("eMathica edge stroke opacity")
            }

            Divider()
            VStack(alignment: .leading, spacing: 9) {
                Text("Regular / Clear 组合比例").font(.subheadline.weight(.semibold))
                Text("两种 Apple 原生材质在同一形状、同一位置叠加；滑杆调整各自的混合权重。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text("Regular \(Int((activeConfiguration.regularShare * 100).rounded()))%")
                    Spacer()
                    Text("Clear \(100 - Int((activeConfiguration.regularShare * 100).rounded()))%")
                }
                .font(.caption.monospacedDigit())
                Slider(value: configurationBinding(\.regularShare), in: 0.15...0.85)
                    .disabled(!supportsLiquidGlass)
                    .accessibilityLabel("Regular and Clear glass blend ratio")
                Text(panel == .base
                    ? "GlassBed 面向键盘底板等位于最底层、需要高透光的面板。"
                    : "当前是此面板单独保存的材质预设；调整参数不会改动其他面板。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if !supportsLiquidGlass {
                Text("Liquid Glass 的 Regular/Clear 对比需要 macOS 26；当前仅显示系统 Material 回退。")
                    .font(.caption2).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 7) {
                Text("eMathica 合成 · Regular 层透明度 \(activeConfiguration.regularTransparency, format: .percent.precision(.fractionLength(0)))")
                    .font(.caption).foregroundStyle(.secondary)
                Slider(value: configurationBinding(\.regularTransparency), in: 0...0.8)
                    .accessibilityLabel("eMathica glass layer transparency")
                Text("通过 SwiftUI opacity 淡化玻璃材质层；不改变前景文字，也不是 Apple Glass 的透明度参数。")
                    .font(.caption2).foregroundStyle(.secondary)
            }

            Divider()
            VStack(alignment: .leading, spacing: 7) {
                Text("Accessibility environment").font(.subheadline.weight(.semibold))
                Text("Reduce Transparency: \(reduceTransparency ? "On" : "Off")")
                Text("Increased Contrast: \(colorSchemeContrast == .increased ? "On" : "Off")")
            }
            .font(.caption).foregroundStyle(.secondary)
            Text("Check System Settings → Accessibility → Display, then compare the sample again.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .pickerStyle(.menu)
        .padding(.vertical, 2)
        }
    }

    private var supportsLiquidGlass: Bool {
        if #available(macOS 26.0, *) { true } else { false }
    }

    private func configurationBinding(
        _ keyPath: WritableKeyPath<GlassPanelConfiguration, Double>
    ) -> Binding<Double> {
        Binding(
            get: { activeConfiguration[keyPath: keyPath] },
            set: { newValue in
                var configuration = activeConfiguration
                configuration[keyPath: keyPath] = newValue
                panelConfigurations[panel] = configuration
            }
        )
    }

    private var outlineOpacityBinding: Binding<Double> {
        Binding(
            get: { activeOutlineOpacity },
            set: { newValue in
                let keyPath: WritableKeyPath<GlassPanelConfiguration, Double> = appearance == .dark
                    ? \.darkOutlineOpacity
                    : \.outlineOpacity
                var configuration = activeConfiguration
                configuration[keyPath: keyPath] = newValue
                panelConfigurations[panel] = configuration
            }
        )
    }
}

private struct LabBackdrop: View {
    let kind: LabBackground
    let appearance: ColorScheme

    var body: some View {
        ZStack {
            switch kind {
            case .graph:
                appearance == .dark
                    ? Color(red: 0.055, green: 0.070, blue: 0.105)
                    : Color(red: 0.91, green: 0.94, blue: 0.97)
                CoordinatePlot(appearance: appearance)
            case .text:
                appearance == .dark
                    ? Color(red: 0.075, green: 0.080, blue: 0.105)
                    : Color(red: 0.98, green: 0.96, blue: 0.88)
                denseText
            case .color:
                LinearGradient(colors: [.red, .orange, .yellow, .cyan, .blue, .purple],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(.pink).frame(width: 300).offset(x: -170, y: -100)
                RoundedRectangle(cornerRadius: 35).fill(.green).frame(width: 260, height: 150).rotationEffect(.degrees(-22)).offset(x: 160, y: 130)
            case .dark:
                Color(red: 0.025, green: 0.035, blue: 0.08)
                CoordinatePlot(appearance: .dark).foregroundStyle(.cyan.opacity(0.5))
                Text("BLACK HOLE   ·   ∞   ·   ∇²φ = 0")
                    .font(.system(.caption, design: .monospaced).bold())
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomLeading) {
            Text("Backdrop is drawn live with SwiftUI shapes and Canvas")
                .font(.caption2.monospaced())
                .padding(12)
                .foregroundStyle(appearance == .dark || kind == .dark ? .white.opacity(0.75) : .black.opacity(0.65))
        }
    }

    private var denseText: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(0..<18, id: \.self) { index in
                Text("Theorem \(index + 1): limₓ→₀ sin(x)/x = 1 · ∑ₙ 1/n² = π²/6 · continuity and convergence")
                    .font(.system(size: 13, weight: index.isMultiple(of: 3) ? .bold : .regular, design: .serif))
                    .foregroundStyle(appearance == .dark
                        ? (index.isMultiple(of: 2) ? Color.cyan : Color.orange)
                        : (index.isMultiple(of: 2) ? Color.indigo : Color.brown))
            }
        }
        .padding(18)
        .rotationEffect(.degrees(-5))
    }
}

private struct CoordinatePlot: View {
    let appearance: ColorScheme

    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 28
            var grid = Path()
            stride(from: CGFloat.zero, through: size.width, by: step).forEach { x in
                grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            stride(from: CGFloat.zero, through: size.height, by: step).forEach { y in
                grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            let gridColor = appearance == .dark ? Color.cyan.opacity(0.24) : Color.blue.opacity(0.20)
            context.stroke(grid, with: .color(gridColor), lineWidth: 0.7)

            var axes = Path()
            axes.move(to: CGPoint(x: 0, y: size.height * 0.53)); axes.addLine(to: CGPoint(x: size.width, y: size.height * 0.53))
            axes.move(to: CGPoint(x: size.width * 0.5, y: 0)); axes.addLine(to: CGPoint(x: size.width * 0.5, y: size.height))
            let axisColor = appearance == .dark ? Color.white.opacity(0.62) : Color.black.opacity(0.55)
            context.stroke(axes, with: .color(axisColor), lineWidth: 1.5)

            var curve = Path()
            for index in 0...240 {
                let x = CGFloat(index) / 240 * size.width
                let normalized = (x / size.width * 4 - 2) * .pi
                let y = size.height * 0.53 - sin(normalized) * size.height * 0.22 - cos(normalized * 0.5) * size.height * 0.1
                let point = CGPoint(x: x, y: y)
                if index == 0 { curve.move(to: point) } else { curve.addLine(to: point) }
            }
            context.stroke(curve, with: .color(.orange), style: StrokeStyle(lineWidth: 3, lineCap: .round))

            for index in -6...6 {
                let x = size.width * 0.5 + CGFloat(index) * step * 2
                let labelColor = appearance == .dark ? Color.white.opacity(0.78) : Color.black.opacity(0.7)
                context.draw(Text("\(index)").font(.system(size: 9, design: .monospaced)).foregroundColor(labelColor), at: CGPoint(x: x, y: size.height * 0.53 + 10))
            }
        }
    }
}

#Preview {
    MaterialLabView()
}
