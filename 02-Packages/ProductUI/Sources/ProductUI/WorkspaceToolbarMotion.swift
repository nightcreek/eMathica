import Foundation

/// Shared geometry: the launch animation and panel use the same center-to-center vector.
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

    package static func flightOffset(toward target: CGSize, fraction: CGFloat) -> CGSize {
        let fraction = min(0.5, max(0, fraction))
        return CGSize(width: target.width * fraction, height: target.height * fraction)
    }
}
