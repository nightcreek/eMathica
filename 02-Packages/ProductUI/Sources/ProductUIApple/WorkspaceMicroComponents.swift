import SwiftUI

/// Standard selectable row for workspace object lists (curves, implicit layers, 3D points, etc.).
public struct WorkspaceObjectRow<
    LeadingAccessory: View,
    Content: View,
    TrailingActions: View
>: View {
    let isSelected: Bool
    let cornerRadius: CGFloat
    @ViewBuilder var leadingAccessory: LeadingAccessory
    @ViewBuilder var content: Content
    @ViewBuilder var trailingActions: TrailingActions

    public init(
        isSelected: Bool = false,
        cornerRadius: CGFloat = 10,
        @ViewBuilder leadingAccessory: () -> LeadingAccessory,
        @ViewBuilder content: () -> Content,
        @ViewBuilder trailingActions: () -> TrailingActions = { EmptyView() }
    ) {
        self.isSelected = isSelected
        self.cornerRadius = cornerRadius
        self.leadingAccessory = leadingAccessory()
        self.content = content()
        self.trailingActions = trailingActions()
    }

    public var body: some View {
        HStack(spacing: 6) {
            leadingAccessory
            content
            Spacer(minLength: 4)
            trailingActions
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05),
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }
}

/// Shared domain/parameter range input row (`x  [min] ~ [max]`).
public struct DomainRangeInputRow: View {
    let axis: String
    @Binding var lowerText: String
    @Binding var upperText: String
    let lowerPlaceholder: String
    let upperPlaceholder: String
    let lowerAccessibilityLabel: String
    let upperAccessibilityLabel: String
    let onSubmit: () -> Void

    public init(
        axis: String,
        lowerText: Binding<String>,
        upperText: Binding<String>,
        lowerPlaceholder: String = "min",
        upperPlaceholder: String = "max",
        lowerAccessibilityLabel: String,
        upperAccessibilityLabel: String,
        onSubmit: @escaping () -> Void
    ) {
        self.axis = axis
        self._lowerText = lowerText
        self._upperText = upperText
        self.lowerPlaceholder = lowerPlaceholder
        self.upperPlaceholder = upperPlaceholder
        self.lowerAccessibilityLabel = lowerAccessibilityLabel
        self.upperAccessibilityLabel = upperAccessibilityLabel
        self.onSubmit = onSubmit
    }

    public var body: some View {
        HStack(spacing: 6) {
            Text(axis)
                .font(.system(.callout, design: .serif))
                .foregroundStyle(.secondary)
                .frame(width: 14, alignment: .leading)
            TextField(lowerPlaceholder, text: $lowerText)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(lowerAccessibilityLabel)
                .onSubmit(onSubmit)
            Text("~").foregroundStyle(.secondary)
            TextField(upperPlaceholder, text: $upperText)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(upperAccessibilityLabel)
                .onSubmit(onSubmit)
        }
        .font(.callout)
    }
}

/// Shared inspector section container with a consistent `.subheadline.weight(.semibold)` header.
public struct InspectorSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            content
        }
    }
}

/// Shared key-value row for inspector panels.
public struct InspectorKeyValueRow: View {
    let label: String
    let value: String

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }

    public var body: some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
        }
        .font(.callout)
    }
}

/// Shared stepper row for inspector panels.
public struct InspectorStepperRow: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    let valueText: String
    let stepperWidth: CGFloat

    public init(
        label: String,
        value: Binding<Int>,
        in range: ClosedRange<Int>,
        step: Int = 1,
        valueText: String? = nil,
        stepperWidth: CGFloat = 110
    ) {
        self.label = label
        self._value = value
        self.range = range
        self.step = step
        self.valueText = valueText ?? "\(value.wrappedValue)"
        self.stepperWidth = stepperWidth
    }

    public var body: some View {
        HStack {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Stepper(value: $value, in: range, step: step) {
                Text(valueText)
                    .monospacedDigit()
            }
            .frame(width: stepperWidth)
        }
    }
}

/// Color palette swatches + system ColorPicker row shared across curve/layer/canvas inspectors.
public struct ColorSwatchPickerRow: View {
    let title: String
    let swatches: [CGColor]
    let currentColor: CGColor
    @Binding var pickerColor: Color
    let onSelectSwatch: (CGColor) -> Void

    public init(
        title: String = "颜色",
        swatches: [CGColor],
        currentColor: CGColor,
        pickerColor: Binding<Color>,
        onSelectSwatch: @escaping (CGColor) -> Void
    ) {
        self.title = title
        self.swatches = swatches
        self.currentColor = currentColor
        self._pickerColor = pickerColor
        self.onSelectSwatch = onSelectSwatch
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                ColorPicker("", selection: $pickerColor, supportsOpacity: false)
                    .labelsHidden()
            }
            HStack(spacing: 8) {
                ForEach(Array(swatches.enumerated()), id: \.offset) { _, swatch in
                    let isSelected = Self.colorsApproximatelyEqual(swatch, currentColor)
                    Button {
                        onSelectSwatch(swatch)
                    } label: {
                        Circle()
                            .fill(Color(cgColor: swatch))
                            .frame(width: 18, height: 18)
                            .overlay {
                                if isSelected {
                                    Circle().stroke(Color.primary, lineWidth: 2)
                                        .padding(-2)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private static func colorsApproximatelyEqual(_ lhs: CGColor, _ rhs: CGColor) -> Bool {
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let l = lhs.converted(to: srgb, intent: .defaultIntent, options: nil)?.components,
              let r = rhs.converted(to: srgb, intent: .defaultIntent, options: nil)?.components,
              l.count >= 3, r.count >= 3 else {
            return false
        }
        return abs(l[0] - r[0]) < 0.02 && abs(l[1] - r[1]) < 0.02 && abs(l[2] - r[2]) < 0.02
    }
}

/// Shared status pill / badge for unplotted changes or error states.
public struct WorkspaceStatusBadge: View {
    public enum Kind {
        case unplottedChanges
        case error
        case info
    }

    let kind: Kind
    let text: String

    public init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
    }

    public var body: some View {
        HStack(spacing: 4) {
            switch kind {
            case .unplottedChanges:
                Image(systemName: "arrow.triangle.2.circlepath")
            case .error:
                Image(systemName: "exclamationmark.triangle.fill")
            case .info:
                Image(systemName: "info.circle")
            }
            Text(text)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(.caption)
        .foregroundStyle(foregroundColor)
    }

    private var foregroundColor: Color {
        switch kind {
        case .unplottedChanges: .orange
        case .error: .red
        case .info: .secondary
        }
    }
}

/// Shared side-by-side comparison container for dual-viewport modes.
public struct SplitComparisonViewport<PrimaryView: View, SecondaryView: View>: View {
    let showsComparison: Bool
    @ViewBuilder var primary: PrimaryView
    @ViewBuilder var secondary: SecondaryView

    public init(
        showsComparison: Bool,
        @ViewBuilder primary: () -> PrimaryView,
        @ViewBuilder secondary: () -> SecondaryView
    ) {
        self.showsComparison = showsComparison
        self.primary = primary()
        self.secondary = secondary()
    }

    public var body: some View {
        if showsComparison {
            HStack(spacing: 8) {
                primary
                Divider()
                secondary
            }
        } else {
            primary
        }
    }
}
