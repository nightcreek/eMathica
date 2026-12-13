import Foundation

/// Geometry for the expanding panel and centered toolbar press feedback.
package enum WorkspaceToolbarMotion {
    package static func panelDisplacement(
        trigger: CGSize, panel: CGSize, gap: CGFloat, alignment: WorkspaceToolbarPanelAlignment
    ) -> CGSize {
        let width = max(panel.width, 40)
        let height = max(panel.height, 40)
        let direction: CGFloat = alignment == .leading ? 1 : -1
        return CGSize(width: direction * (width - trigger.width) / 2,
                      height: (height + trigger.height) / 2 + gap)
    }

    /// The lens swells outwards while the glyph stays crisp and settles inward.
    package static func pressScale(active: Bool, reduceMotion: Bool) -> (lens: CGSize, glyph: CGFloat) {
        guard active, !reduceMotion else { return (CGSize(width: 1, height: 1), 1) }
        return (CGSize(width: 1.12, height: 1.17), 0.94)
    }
}
