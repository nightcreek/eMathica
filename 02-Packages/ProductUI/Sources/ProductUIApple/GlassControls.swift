import SwiftUI

public enum GlassVariant: String, CaseIterable, Identifiable, Sendable {
    case regular = "Regular"
    case clear = "Clear"

    public var id: String { rawValue }

    @available(macOS 26.0, iOS 26.0, *)
    public func glass(tintAlpha: Double, tintColor: Color = .cyan) -> Glass {
        let base: Glass = switch self {
        case .regular: .regular
        case .clear: .clear
        }
        let tint = tintAlpha > 0.001 ? tintColor.opacity(tintAlpha) : nil
        return base.tint(tint)
    }
}

public struct GlassControlShape: Shape, Sendable {
    public enum Style: Sendable {
        case capsule
        case circle
        case roundedRectangle
    }

    public var style: Style
    public var cornerRadius: CGFloat

    public static let capsule = GlassControlShape(style: .capsule)
    public static let circle = GlassControlShape(style: .circle)

    public static func roundedRectangle(cornerRadius: CGFloat) -> GlassControlShape {
        GlassControlShape(style: .roundedRectangle, cornerRadius: cornerRadius)
    }

    public init(style: Style, cornerRadius: CGFloat = 22) {
        self.style = style
        self.cornerRadius = cornerRadius
    }

    public var animatableData: CGFloat {
        get { cornerRadius }
        set { cornerRadius = newValue }
    }

    public func path(in rect: CGRect) -> Path {
        switch style {
        case .capsule: Capsule().path(in: rect)
        case .circle: Circle().path(in: rect)
        case .roundedRectangle: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: rect)
        }
    }
}

/// Shared glass material surface for individual controls, including menu labels.
public struct GlassControlSurface<Content: View>: View {
    let variant: GlassVariant
    let shape: GlassControlShape
    let tintAlpha: Double
    let tintColor: Color
    let outlineOpacity: Double
    let outlineColor: Color
    let glassLayerOpacity: Double
    let backingOpacity: Double
    let glassEffectIdentity: String?
    let glassEffectNamespace: Namespace.ID?
    let prefersReducedGlassMotion: Bool
    @ViewBuilder let content: Content

    public init(
        variant: GlassVariant,
        shape: GlassControlShape = .capsule,
        tintAlpha: Double = 0,
        tintColor: Color = .cyan,
        outlineOpacity: Double = 0.3,
        outlineColor: Color = .white,
        glassLayerOpacity: Double = 1,
        backingOpacity: Double = 0,
        glassEffectIdentity: String? = nil,
        glassEffectNamespace: Namespace.ID? = nil,
        prefersReducedGlassMotion: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.variant = variant
        self.shape = shape
        self.tintAlpha = tintAlpha
        self.tintColor = tintColor
        self.outlineOpacity = outlineOpacity
        self.outlineColor = outlineColor
        self.glassLayerOpacity = glassLayerOpacity
        self.backingOpacity = backingOpacity
        self.glassEffectIdentity = glassEffectIdentity
        self.glassEffectNamespace = glassEffectNamespace
        self.prefersReducedGlassMotion = prefersReducedGlassMotion
        self.content = content()
    }

    public var body: some View {
        content
            .background {
                surfaceBackground.opacity(glassLayerOpacity)
            }
            .overlay {
                shape.stroke(outlineColor.opacity(outlineOpacity), lineWidth: 1)
                    .opacity(glassLayerOpacity)
                    .allowsHitTesting(false)
            }
    }

    @ViewBuilder
    private var surfaceBackground: some View {
        #if os(macOS)
        if #available(macOS 26.0, *) {
            ZStack {
                if backingOpacity > 0.001 {
                    shape.fill(Color.white.opacity(backingOpacity))
                }
                glassLayer
            }
        } else {
            ZStack {
                shape.fill(.ultraThinMaterial)
                if tintAlpha > 0.001 {
                    shape.fill(tintColor.opacity(tintAlpha))
                }
            }
        }
        #else
        if #available(iOS 26.0, *) {
            ZStack {
                if backingOpacity > 0.001 {
                    shape.fill(Color.white.opacity(backingOpacity))
                }
                glassLayer
            }
        } else {
            ZStack {
                shape.fill(.ultraThinMaterial)
                if tintAlpha > 0.001 {
                    shape.fill(tintColor.opacity(tintAlpha))
                }
            }
        }
        #endif
    }

    @available(macOS 26.0, iOS 26.0, *)
    @ViewBuilder
    private var glassLayer: some View {
        let effect = shape.fill(.clear)
            .glassEffect(variant.glass(tintAlpha: tintAlpha, tintColor: tintColor).interactive(), in: shape)
        if let glassEffectIdentity, let glassEffectNamespace {
            if prefersReducedGlassMotion {
                effect
                    .glassEffectID(glassEffectIdentity, in: glassEffectNamespace)
                    .glassEffectTransition(.materialize)
            } else {
                effect
                    .glassEffectID(glassEffectIdentity, in: glassEffectNamespace)
                    .glassEffectTransition(.matchedGeometry)
            }
        } else {
            effect
        }
    }
}

/// Native interactive glass button with a capsule by default and per-control shapes when needed.
public struct GlassControl<Label: View>: View {
    let variant: GlassVariant
    let shape: GlassControlShape
    let tintAlpha: Double
    let tintColor: Color
    let outlineOpacity: Double
    let outlineColor: Color
    let glassLayerOpacity: Double
    let backingOpacity: Double
    let contentInsets: EdgeInsets
    let glassEffectIdentity: String?
    let glassEffectNamespace: Namespace.ID?
    let action: () -> Void
    @ViewBuilder let label: Label

    public init(
        variant: GlassVariant,
        shape: GlassControlShape = .capsule,
        tintAlpha: Double = 0,
        tintColor: Color = .cyan,
        outlineOpacity: Double = 0.3,
        outlineColor: Color = .white,
        glassLayerOpacity: Double = 1,
        backingOpacity: Double = 0,
        glassEffectIdentity: String? = nil,
        glassEffectNamespace: Namespace.ID? = nil,
        contentInsets: EdgeInsets = EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14),
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.variant = variant
        self.shape = shape
        self.tintAlpha = tintAlpha
        self.tintColor = tintColor
        self.outlineOpacity = outlineOpacity
        self.outlineColor = outlineColor
        self.glassLayerOpacity = glassLayerOpacity
        self.backingOpacity = backingOpacity
        self.contentInsets = contentInsets
        self.glassEffectIdentity = glassEffectIdentity
        self.glassEffectNamespace = glassEffectNamespace
        self.action = action
        self.label = label()
    }

    public var body: some View {
        GlassControlSurface(
            variant: variant,
            shape: shape,
            tintAlpha: tintAlpha,
            tintColor: tintColor,
            outlineOpacity: outlineOpacity,
            outlineColor: outlineColor,
            glassLayerOpacity: glassLayerOpacity,
            backingOpacity: backingOpacity,
            glassEffectIdentity: glassEffectIdentity,
            glassEffectNamespace: glassEffectNamespace
        ) {
            Button(action: action) {
                label.padding(contentInsets)
            }
            .buttonStyle(.plain)
        }
    }
}
