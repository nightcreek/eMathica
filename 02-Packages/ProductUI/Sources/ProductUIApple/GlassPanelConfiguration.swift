import Foundation

/// Reusable eMathica Liquid Glass settings for panel roles across all calculator workspaces.
/// These values tune the composition around Apple's system glass; blur and base
/// translucency remain system controlled.
public struct GlassPanelConfiguration: Equatable, Sendable {
    public static let darkOutlineOpacityLimit = 0.18

    public var regularShare: Double
    public var regularTransparency: Double
    /// Light appearance value, preserved from the Material Lab panel presets.
    public var outlineOpacity: Double
    /// Dark appearance value, independently adjustable up to 18%.
    public var darkOutlineOpacity: Double {
        didSet {
            darkOutlineOpacity = min(max(darkOutlineOpacity, 0), Self.darkOutlineOpacityLimit)
        }
    }
    public var tintAlpha: Double

    public init(
        regularShare: Double,
        regularTransparency: Double = 0,
        outlineOpacity: Double,
        darkOutlineOpacity: Double? = nil,
        tintAlpha: Double = 0
    ) {
        self.regularShare = min(max(regularShare, 0), 1)
        self.regularTransparency = min(max(regularTransparency, 0), 1)
        let lightOutline = min(max(outlineOpacity, 0), 1)
        self.outlineOpacity = lightOutline
        self.darkOutlineOpacity = min(
            max(darkOutlineOpacity ?? lightOutline, 0),
            Self.darkOutlineOpacityLimit
        )
        self.tintAlpha = min(max(tintAlpha, 0), 1)
    }

    // Captured from the Material Lab reference settings (2026-11-06).
    public static let keyboardBase = GlassPanelConfiguration(
        regularShare: 0.19,
        outlineOpacity: 0.60
    )
    public static let key = GlassPanelConfiguration(
        regularShare: 0.85,
        outlineOpacity: 0
    )
    public static let input = GlassPanelConfiguration(
        regularShare: 0.63,
        regularTransparency: 0.62,
        outlineOpacity: 0.29
    )
    public static let tool = GlassPanelConfiguration(
        regularShare: 0.85,
        outlineOpacity: 0.20
    )
    public static let popup = GlassPanelConfiguration(
        regularShare: 0.85,
        outlineOpacity: 0.60
    )
    public static let status = GlassPanelConfiguration(
        regularShare: 0.85,
        outlineOpacity: 0
    )
}
