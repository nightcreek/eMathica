import CanvasCore
import PlaneFeature
import Testing

@Suite("Plane viewport interaction policy")
struct PlaneViewportInteractionTests {
    private let policy = PlaneViewportInteractionPolicy.productDefault
    private let anchor = CanvasPoint(x: 120, y: 80)

    @Test func preciseScrollPansFollowingFingerAndWheelZoomsAtPointer() throws {
        let trackpad = try #require(policy.scrollIntent(
            isPrecise: true, deltaX: 12, deltaY: -9, anchor: anchor
        ))
        #expect(trackpad == .pan(source: .trackpadScroll, screenDelta: CanvasPoint(x: 18, y: -13.5)))

        let wheel = try #require(policy.scrollIntent(
            isPrecise: false, deltaX: 0, deltaY: 1, anchor: anchor
        ))
        guard case .zoom(source: .mouseWheel, let scale, let zoomAnchor) = wheel else {
            Issue.record("Traditional wheel must zoom at the pointer")
            return
        }
        #expect(scale > 1)
        #expect(zoomAnchor == anchor)
    }

    @Test func pinchUsesBoundedExponentialSensitivity() throws {
        let small = try #require(policy.magnifyIntent(delta: 0.01, anchor: anchor))
        guard case .zoom(_, let smallScale, _) = small else {
            Issue.record("Pinch must produce a zoom intent")
            return
        }
        #expect(smallScale > 1)
        #expect(smallScale < policy.maximumEventScale)

        let extremeIn = try #require(policy.magnifyIntent(delta: 10_000, anchor: anchor))
        let extremeOut = try #require(policy.magnifyIntent(delta: -10_000, anchor: anchor))
        guard case .zoom(_, let inScale, _) = extremeIn,
              case .zoom(_, let outScale, _) = extremeOut else {
            Issue.record("Pinch must produce zoom intents")
            return
        }
        #expect(inScale == policy.maximumEventScale)
        #expect(outScale == policy.minimumEventScale)
    }

    @Test func nonfiniteInputsAreRejected() {
        #expect(policy.scrollIntent(
            isPrecise: true, deltaX: .nan, deltaY: 0, anchor: anchor
        ) == nil)
        #expect(policy.magnifyIntent(delta: .infinity, anchor: anchor) == nil)
    }

    @Test func continuousGestureRetainsIdentityAndCountsEvents() {
        var session = PlaneViewportGestureSession()
        session.receive(kind: .trackpadScroll, phase: .began)
        let id = session.identity
        session.receive(kind: .trackpadScroll, phase: .changed)
        session.receive(kind: .trackpadScroll, phase: .changed)
        #expect(session.identity == id)
        #expect(session.eventCount == 3)
        session.receive(kind: .trackpadScroll, phase: .ended)
        #expect(session.identity == nil)
        #expect(session.inputKind == nil)
    }

    @Test func wheelActionsAreDiscreteGestureSessions() {
        var session = PlaneViewportGestureSession()
        session.receive(kind: .mouseWheel, phase: .began)
        let id = session.identity
        session.receive(kind: .mouseWheel, phase: .ended)
        #expect(id != nil)
        #expect(session.identity == nil)
        #expect(session.eventCount == 2)
    }
}
