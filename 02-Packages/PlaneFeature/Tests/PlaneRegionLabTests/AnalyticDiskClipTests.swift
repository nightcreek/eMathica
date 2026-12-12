import MathSemantics
import Testing
@testable import PlaneRegionLab

struct AnalyticDiskClipTests {
    private let space = CoordinateSpace.math("plane")
    private func q(_ n: Int64, _ d: Int64 = 1) -> ExactNumber { try! ExactNumber(numerator:n,denominator:d) }
    private func p(_ x: ExactNumber, _ y: ExactNumber) -> Point2D { Point2D(x:x,y:y,space:space) }
    private func make(_ x: Int64, _ y: Int64, _ rad2: Int64,
                      _ a: Int64, _ b: Int64, _ c: Int64, _ diskB: Boundary = .closed,
                      _ wallB: Boundary = .closed, _ reversed: Bool = false) -> Region2D {
        let disk = Region2D.disk(Disk2D(centerX:q(x),centerY:q(y),radiusSquared:q(rad2),boundary:diskB,space:space,source:"disk"))
        let wall = Region2D.halfPlane(HalfPlane2D(a:q(a),b:q(b),c:q(c),boundary:wallB,space:space,source:"wall"))
        return reversed ? .intersection(wall,disk) : .intersection(disk,wall)
    }

    @Test func translatedTiltedSecantKeepsExactEndpointsAndMembership() throws {
        // (x-2)^2+(y+1)^2 ≤ 4; x+y < 2; foot at (5/2,-1/2);
        // endpoints use irrational √7/2 drawn from an exact radicand of 7/4.
        let region = make(2,-1,4,1,1,2,.closed,.open)
        let regionReversed = make(2,-1,4,1,1,2,.closed,.open,true)
        guard case let .arcChord(clip) = region.analyticDiskClip() else {
            Issue.record("expected proper secant"); return
        }
        #expect(regionReversed.analyticDiskClip() == .arcChord(clip))
        #expect(clip.foot == p(q(5,2),q(-1,2)))
        #expect(clip.direction == p(q(-1),q(1)))
        #expect(clip.radicand == q(7,4))
        #expect(clip.arcBoundary == .closed)
        #expect(clip.chordBoundary == .open)
        #expect(!clip.endpointsIncluded)
        #expect(region.contains(clip.foot) == .outside)
        #expect(region.contains(p(q(0),q(-1))) == .within)
        #expect(region.contains(p(q(4),q(-1))) == .outside)
    }

    @Test(arguments: [Boundary.open,.closed], [Boundary.open,.closed])
    func tangencies(_ diskB:Boundary, _ wallB:Boundary) {
        let inner = make(2,-1,4,1,0,4,diskB,wallB)
        let outer = make(2,-1,4,1,0,0,diskB,wallB)
        let inward = p(q(4),q(-1)), outward = p(q(0),q(-1))
        if diskB == .closed && wallB == .closed {
            #expect(outer.analyticDiskClip() == .point(outward))
            #expect(outer.contains(outward) == .within)
        } else {
            #expect(outer.analyticDiskClip() == .empty)
            #expect(outer.contains(outward) == .outside)
        }
        if diskB == .closed && wallB == .open {
            guard case let .fullExcept(_,point) = inner.analyticDiskClip() else {
                Issue.record("expected excluded tangent"); return
            }
            #expect(point == inward)
            #expect(inner.contains(point) == .outside)
        } else {
            guard case .full = inner.analyticDiskClip() else {
                Issue.record("expected unchanged disk"); return
            }
        }
        #expect(inner.contains(p(q(2),q(-1))) == .within)
    }

    @Test func disjointContainedDegenerateAndOverflow() {
        #expect(make(2,-1,4,1,0,-1).analyticDiskClip() == .empty)
        guard case .full = make(2,-1,4,1,0,5).analyticDiskClip() else {
            Issue.record("expected full disk"); return
        }
        #expect(make(2,-1,0,1,1,1).analyticDiskClip() == .point(p(q(2),q(-1))))
        #expect(make(2,-1,0,1,1,1,.closed,.open).analyticDiskClip() == .empty)
        #expect(make(2,-1,0,1,1,100,.open).analyticDiskClip() == .empty)
        #expect(make(2,-1,4,0,0,100).analyticDiskClip() == .unknown)
        #expect(make(0,0,1,Int64.max,1,1).analyticDiskClip() == .unknown)
    }

    @Test func coefficientsFromEitherDirection() {
        let left = make(0,0,1,1,0,0)
        let right = make(0,0,1,-1,0,0)
        guard case let .arcChord(l) = left.analyticDiskClip(), case let .arcChord(r) = right.analyticDiskClip() else {
            Issue.record("expected two clips"); return
        }
        #expect(l.foot == r.foot)
        #expect(l.radicand == r.radicand)
        #expect(l.endpointsIncluded && r.endpointsIncluded)
        #expect(l.halfPlane != r.halfPlane)
        #expect(left.contains(p(q(-1,2),q(0))) == .within)
        #expect(right.contains(p(q(-1,2),q(0))) == .outside)
    }
}
