import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

/// eMathica's adjustable glass base for floating panels and surfaces.
public struct GlassBed<Content: View, SurfaceShape: Shape>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    let configuration: GlassPanelConfiguration
    let shape: SurfaceShape
    let tintColor: Color
    let blocksUnderlyingPointer: Bool
    @ViewBuilder var content: Content

    public init(
        configuration: GlassPanelConfiguration = .keyboardBase,
        shape: SurfaceShape,
        tintColor: Color = .cyan,
        blocksUnderlyingPointer: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.configuration = configuration
        self.shape = shape
        self.tintColor = tintColor
        self.blocksUnderlyingPointer = blocksUnderlyingPointer
        self.content = content()
    }

    public var body: some View {
        content
            .background {
                ZStack {
                    #if os(macOS)
                    if blocksUnderlyingPointer {
                        GlassBedPointerBlocker()
                            .clipShape(shape)
                    }
                    if #available(macOS 26.0, *) {
                        ZStack {
                            shape.fill(.clear)
                                .glassEffect(Glass.regular.tint(tint), in: shape)
                                .opacity(resolvedRegularShare * (1 - resolvedRegularTransparency))
                            shape.fill(.clear)
                                .glassEffect(Glass.clear.tint(tint), in: shape)
                                .opacity(1 - resolvedRegularShare)
                        }
                        .allowsHitTesting(false)
                    } else {
                        shape.fill(.ultraThinMaterial)
                            .opacity(1 - resolvedRegularTransparency)
                            .allowsHitTesting(false)
                    }
                    #else
                    if #available(iOS 26.0, *) {
                        ZStack {
                            shape.fill(.clear)
                                .glassEffect(Glass.regular.tint(tint), in: shape)
                                .opacity(resolvedRegularShare * (1 - resolvedRegularTransparency))
                            shape.fill(.clear)
                                .glassEffect(Glass.clear.tint(tint), in: shape)
                                .opacity(1 - resolvedRegularShare)
                        }
                        .allowsHitTesting(false)
                    } else {
                        shape.fill(.ultraThinMaterial)
                            .opacity(1 - resolvedRegularTransparency)
                            .allowsHitTesting(false)
                    }
                    #endif
                }
            }
            .overlay {
                shape.stroke(.white.opacity(resolvedOutlineOpacity), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    @available(macOS 26.0, iOS 26.0, *)
    private var tint: Color? {
        configuration.tintAlpha > 0.001 ? tintColor.opacity(configuration.tintAlpha) : nil
    }

    private var resolvedRegularShare: Double {
        reduceTransparency ? 1 : configuration.regularShare
    }

    private var resolvedRegularTransparency: Double {
        reduceTransparency ? 0 : configuration.regularTransparency
    }

    private var resolvedOutlineOpacity: Double {
        colorScheme == .dark ? configuration.darkOutlineOpacity : configuration.outlineOpacity
    }
}

#if canImport(AppKit)
private struct GlassBedPointerBlocker: NSViewRepresentable {
    func makeNSView(context: Context) -> BlockerNSView {
        BlockerNSView()
    }

    func updateNSView(_ nsView: BlockerNSView, context: Context) {}

    final class BlockerNSView: NSView {
        override func mouseDown(with event: NSEvent) {}
        override func mouseDragged(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) {}
        override func rightMouseDown(with event: NSEvent) {}
        override func rightMouseDragged(with event: NSEvent) {}
        override func rightMouseUp(with event: NSEvent) {}
        override func scrollWheel(with event: NSEvent) {}
        override func magnify(with event: NSEvent) {}
    }
}
#endif
