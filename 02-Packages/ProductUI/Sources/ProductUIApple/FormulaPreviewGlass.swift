import SwiftUI

/// Shared bottom formula preview glass container used by Plane and Space
/// for both the idle formula pill and the editing `topAccessory` inside `MathKeyboardView`.
public struct FormulaPreviewGlass<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    private let content: Content
    private let materialStrength: Double
    private let cornerRadius: CGFloat

    public init(
        materialStrength: Double = 0.28,
        cornerRadius: CGFloat = 26,
        @ViewBuilder content: () -> Content
    ) {
        self.materialStrength = min(max(materialStrength, 0), 0.5)
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    private var resolvedMaterialOpacity: Double {
        min(max(materialStrength / 0.5, 0), 1)
    }

    public var body: some View {
        content
            .background(panelBackground)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(colorScheme == .dark ? 0.14 : 0.08), lineWidth: 1)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(resolvedHighlight)
                    .blendMode(colorScheme == .dark ? .screen : .softLight)
                    .allowsHitTesting(false)
            }
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.08 : 0.06), radius: 12, x: 0, y: 6)
    }

    @ViewBuilder
    private var panelBackground: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, iOS 26.0, *) {
            ZStack {
                shape.fill(.ultraThinMaterial).opacity(resolvedMaterialOpacity)
                Color.clear
                    .glassEffect(.clear.tint(Color.primary.opacity(0.025)), in: .rect(cornerRadius: cornerRadius))
            }
        } else {
            ZStack {
                shape.fill(.ultraThinMaterial).opacity(resolvedMaterialOpacity)
                shape.fill(Color.primary.opacity(0.025))
            }
        }
    }

    private var resolvedHighlight: LinearGradient {
        LinearGradient(
            colors: [Color.white.opacity(colorScheme == .dark ? 0.035 : 0.06), .clear],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
