#if os(macOS)
import CoreGraphics
import Testing
@testable import PlaneRegionLab

@MainActor
struct CollectionPresentationTests {
    let size=CGSize(width:800,height:640)
    @Test func halfDiskAndEpigraphKeepMathCoordinatesAfterPanAndZoom() {
        guard #available(macOS 14.0, *) else { return }
        typealias V=PlaneRegionTestView
        for pose in [V.Projection(size:size,zoom:1,shift:.zero),V.Projection(size:size,zoom:1.6,shift:CGSize(width:80,height:-40))] {
            let half=V.projection(pose,example:.diskLine,operation:.intersection)
            #expect(half.fill.contains(pose.point(-0.5,0)))
            #expect(!half.fill.contains(pose.point(0.5,0)))
            #expect(!half.fill.contains(pose.point(-1.5,0)))
            #expect(half.dashed)
            let epi=V.projection(pose,example:.epigraph,operation:.intersection)
            #expect(epi.fill.contains(pose.point(0.5,1.2)))
            #expect(!epi.fill.contains(pose.point(0.5,0.5)))
            #expect(!epi.fill.contains(pose.point(-0.5,1.2)))
            #expect(epi.dashed)
        }
    }
    @Test func areaZeroCanRemainAPointAndHoleStaysOpen() {
        guard #available(macOS 14.0, *) else { return }
        typealias V=PlaneRegionTestView
        let p=V.Projection(size:size,zoom:1,shift:.zero)
        let ring=V.projection(p,example:.rects,operation:.difference)
        #expect(ring.fill.contains(p.point(2.5,0.5)))
        #expect(!ring.fill.contains(p.point(0,0)))
        let tangent=V.projection(p,example:.diskLine,operation:.intersection,offset:-1,closed:true)
        #expect(tangent.fill.isEmpty)
        #expect(tangent.points == [p.point(-1,0)])
        let open=V.projection(p,example:.diskLine,operation:.intersection,offset:-1)
        #expect(open.fill.isEmpty && open.points.isEmpty)
    }
    @Test func closedCurvedExamplesHaveNonemptyPresentations() {
        guard #available(macOS 14.0, *) else { return }
        typealias V=PlaneRegionTestView
        let p=V.Projection(size:size,zoom:1,shift:.zero)
        for example in [V.Example.disks,.radial] {
            let overlap=V.projection(p,example:example,operation:.intersection)
            let diff=V.projection(p,example:example,operation:.difference)
            #expect(overlap.fill.contains(p.point(0,0)))
            #expect(!diff.fill.isEmpty)
            #expect(!diff.fill.contains(p.point(0,0)))
        }
    }
}
#endif
