import CanvasCore
import PlaneFeature
import Testing

@Suite("Plane viewport configuration")
struct PlaneViewportTests {
    private var initial: PlaneViewportConfiguration {
        PlaneViewportConfiguration(viewport: CanvasCartesianViewport(
            xRange: try! CanvasRange(lowerBound: -5, upperBound: 5),
            yRange: try! CanvasRange(lowerBound: -4, upperBound: 6),
            size: try! CanvasSize(width: 1_000, height: 500)
        ))
    }

    @Test func mathScreenTransformRoundTripsAndReportsOrigin() throws {
        let viewport = initial.viewport
        let math = CanvasPoint(x: 1.25, y: 2.5)
        let screen = try viewport.project(math)
        let roundTrip = try viewport.unproject(screen)
        #expect(abs(roundTrip.x - math.x) < 1e-12)
        #expect(abs(roundTrip.y - math.y) < 1e-12)
        #expect(try initial.screenOrigin() == CanvasPoint(x: 500, y: 300))
    }

    @Test func panChangesOnlyOneViewConfigurationAndTranslatesContent() throws {
        let first = initial
        let second = PlaneViewportConfiguration(viewport: first.viewport)
        let panned = try first.panned(byScreenDelta: CanvasPoint(x: 100, y: 50))

        #expect(panned.basis.viewIdentity == first.basis.viewIdentity)
        #expect(panned.basis.revision == first.basis.revision + 1)
        #expect(panned.viewport.xRange == (try CanvasRange(lowerBound: -6, upperBound: 4)))
        #expect(panned.viewport.yRange == (try CanvasRange(lowerBound: -3, upperBound: 7)))
        #expect(second.basis.revision == 0)
        #expect(second.viewport == first.viewport)
    }

    @Test(arguments: [
        CanvasPoint(x: 40, y: 0),
        CanvasPoint(x: 0, y: 30),
        CanvasPoint(x: 40, y: 30),
    ])
    func pannedSceneFollowsHorizontalVerticalAndDiagonalPointerMotion(_ delta: CanvasPoint) throws {
        let source = initial
        let mathPoint = CanvasPoint(x: 1.25, y: 2.5)
        let before = try source.viewport.project(mathPoint)
        let panned = try source.panned(byScreenDelta: delta)
        let after = try panned.viewport.project(mathPoint)
        #expect(abs((after.x - before.x) - delta.x) < 1e-9)
        #expect(abs((after.y - before.y) - delta.y) < 1e-9)
        #expect(panned.basis.revision == source.basis.revision + 1)
    }

    @Test(arguments: [
        (CanvasPoint(x: 500, y: 250), 2.0),
        (CanvasPoint(x: 173, y: 91), 1.7),
        (CanvasPoint(x: 821, y: 402), 0.55),
    ])
    func zoomKeepsCenterAndOffCenterAnchorsStable(_ anchor: CanvasPoint, _ scale: Double) throws {
        let before = initial
        let mathAnchor = try before.viewport.unproject(anchor)
        let zoomed = try before.zoomed(by: scale, aroundScreenPoint: anchor)
        let afterScreen = try zoomed.viewport.project(mathAnchor)

        #expect(abs(afterScreen.x - anchor.x) < 1e-9)
        #expect(abs(afterScreen.y - anchor.y) < 1e-9)
        #expect(zoomed.basis.revision == before.basis.revision + 1)
    }

    @Test(arguments: [1e-20, 1e20])
    func zoomBoundsVisibleSpan(_ scale: Double) throws {
        let zoomed = try initial.zoomed(by: scale, aroundScreenPoint: CanvasPoint(x: 420, y: 180))
        let xSpan = zoomed.visibleXRange.upperBound - zoomed.visibleXRange.lowerBound
        let ySpan = zoomed.visibleYRange.upperBound - zoomed.visibleYRange.lowerBound
        #expect(xSpan >= PlaneViewportLimits.standard.minimumVisibleSpan)
        #expect(ySpan >= PlaneViewportLimits.standard.minimumVisibleSpan)
        #expect(xSpan <= PlaneViewportLimits.standard.maximumVisibleSpan)
        #expect(ySpan <= PlaneViewportLimits.standard.maximumVisibleSpan)
    }

    @Test func invalidZoomAndExtremePanAreRejectedWithoutMutatingSource() throws {
        let source = initial
        #expect(throws: PlaneViewportError.self) {
            try source.zoomed(by: 0, aroundScreenPoint: CanvasPoint(x: 500, y: 250))
        }
        #expect(throws: PlaneViewportError.self) {
            try source.zoomed(by: .infinity, aroundScreenPoint: CanvasPoint(x: 500, y: 250))
        }
        #expect(source.basis.revision == 0)
        #expect(source.viewport == initial.viewport)
    }

    @Test func overscanPolicyIsBoundedAndSeparatesReprojectionFromResampling() throws {
        let config = initial
        let policy = try PlaneSamplingDomainPolicy(overscanFraction: 0.2)
        let domain = try policy.domain(for: config.visibleXRange)
        #expect(domain.lowerBound == -7)
        #expect(domain.upperBound == 7)

        let smallPan = try config.panned(byScreenDelta: CanvasPoint(x: 50, y: 0))
        #expect(policy.covers(smallPan.visibleXRange, with: domain))
        let farPan = try config.panned(byScreenDelta: CanvasPoint(x: 600, y: 0))
        #expect(!policy.covers(farPan.visibleXRange, with: domain))
        let nextDomain = try policy.domain(for: farPan.visibleXRange)
        #expect(policy.covers(farPan.visibleXRange, with: nextDomain))
    }
}
