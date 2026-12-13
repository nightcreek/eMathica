import Foundation
import ProductUI
import Testing

struct WorkspaceToolbarMotionTests {
    @Test func followsActualPanelCenterForLeadingAndTrailingTriggers() {
        let trigger = CGSize(width: 40, height: 40)
        let panel = CGSize(width: 224, height: 140)
        let expected: [(WorkspaceToolbarPanelAlignment, Double)] = [(.leading, 92), (.trailing, -92)]
        for (alignment, x) in expected {
            let destination = WorkspaceToolbarMotion.panelDisplacement(
                trigger: trigger, panel: panel, gap: 10, alignment: alignment
            )
            #expect(Double(destination.width) == x)
            #expect(destination.height == 100)
            let halfway = WorkspaceToolbarMotion.flightOffset(toward: destination, fraction: 0.5)
            #expect(Double(halfway.width) == x / 2)
            #expect(halfway.height == 50)
        }
    }

    @Test func startsAndReturnsToOriginAndCannotCrossTheHalfwayPoint() {
        let destination = WorkspaceToolbarMotion.panelDisplacement(
            trigger: CGSize(width: 160, height: 40), panel: CGSize(width: 100, height: 60),
            gap: 10, alignment: .leading
        )
        let offsets = [0.0, 0.25, 0.5, 0.8, 0.2, 0.0, -0.1].map {
            WorkspaceToolbarMotion.flightOffset(toward: destination, fraction: $0)
        }
        #expect(destination.width == -30)
        #expect(destination.height == 60)
        #expect(offsets.map(\.width) == [0, -7.5, -15, -15, -6, 0, 0])
        #expect(offsets.map(\.height) == [0, 15, 30, 30, 12, 0, 0])
    }
}
