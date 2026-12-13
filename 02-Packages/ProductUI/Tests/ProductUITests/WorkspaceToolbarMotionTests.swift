import Foundation
import ProductUI
import Testing

struct WorkspaceToolbarMotionTests {
    @Test func panelStillOpensTowardItsCenterForLeadingAndTrailingTriggers() {
        let trigger = CGSize(width: 40, height: 40)
        let panel = CGSize(width: 224, height: 140)
        let expected: [(WorkspaceToolbarPanelAlignment, Double)] = [(.leading, 92), (.trailing, -92)]
        for (alignment, x) in expected {
            let destination = WorkspaceToolbarMotion.panelDisplacement(
                trigger: trigger, panel: panel, gap: 10, alignment: alignment
            )
            #expect(Double(destination.width) == x)
            #expect(destination.height == 100)
        }
    }

    @Test func pressExpandsLensWithoutExpandingGlyphAndRespectsReducedMotion() {
        let pressed = WorkspaceToolbarMotion.pressScale(active: true, reduceMotion: false)
        #expect(pressed.lens.width >= 1.10)
        #expect(pressed.lens.height > pressed.lens.width)
        #expect(pressed.glyph < 1)
        for (active, reduce) in [(false, false), (true, true)] {
            let idle = WorkspaceToolbarMotion.pressScale(active: active, reduceMotion: reduce)
            #expect(idle.lens.width == 1)
            #expect(idle.lens.height == 1)
            #expect(idle.glyph == 1)
        }
    }
}
