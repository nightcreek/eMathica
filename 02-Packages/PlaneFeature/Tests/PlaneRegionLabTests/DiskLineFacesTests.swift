import MathSemantics
import Testing
@testable import PlaneRegionLab

struct DiskLineFacesTests {
    let s = CoordinateSpace.math("plane")
    func q(_ n:Int64,_ d:Int64 = 1) -> ExactNumber { try! ExactNumber(numerator:n,denominator:d) }
    func region(_ x:Int64,_ y:Int64,_ r2:Int64,_ a:Int64,_ b:Int64,_ c:ExactNumber, _ db:Boundary = .open, _ wb:Boundary = .open) -> Region2D {
        .intersection(.disk(.init(centerX:q(x),centerY:q(y),radiusSquared:q(r2),boundary:db,space:s,source:"d")),
        .halfPlane(.init(a:q(a),b:q(b),c:c,boundary:wb,space:s,source:"h")))
    }

    @Test func unitCircleThreeOperationsReuseExactlyFourWitnesses() throws {
        let result = try #require(try Region2D.firstSlice().classifyDiskLineFaces())
        #expect(result.witnessCount == 4)
        #expect(result.selected(.intersection) == [.diskLeft])
        #expect(result.selected(.union) == [.diskLeft,.diskRight,.outsideLeft])
        #expect(result.selected(.difference) == [.diskRight])
        #expect(result.faces.map(\.witness.x) == [q(-1,2),q(1,2),q(-2),q(2)])
        #expect(result.faces.allSatisfy { $0.witness.y == q(0) })
        #expect(!result.includes(.acceptedArc,for:.intersection))
        #expect(!result.includes(.chord,for:.intersection))
        #expect(result.includes(.chord,for:.difference))
        #expect(!result.includesVertices(for:.union))
    }

    @Test(arguments: [Boundary.open,.closed], [Boundary.open,.closed])
    func edgeAndVertexMembership(_ db:Boundary,_ wb:Boundary) throws {
        let result = try #require(region(0,0,1,1,0,q(0),db,wb).classifyDiskLineFaces())
        #expect(result.selected(.intersection) == [.diskLeft])
        #expect(result.includes(.acceptedArc,for:.intersection) == (db == .closed))
        #expect(result.includes(.chord,for:.intersection) == (wb == .closed))
        #expect(result.includesVertices(for:.intersection) == (db == .closed && wb == .closed))
        #expect(result.includesVertices(for:.difference) == (db == .closed && wb == .open))
        #expect(result.includes(.negativeRay,for:.union) == (wb == .closed))
    }

    @Test func obliqueAndNearTangentUseStrictWitnesses() throws {
        let inputs = [region(2,-1,4,1,1,q(2)),region(2,-1,4,-1,-1,q(-2)),
                      region(0,0,1,1,0,q(999,1000)),region(0,0,1,1,0,q(-999,1000)),
                      region(0,0,4,0,-2,q(1))]
        for r in inputs {
            let v = try #require(r.classifyDiskLineFaces())
            #expect(Set(v.faces.map(\.role)).count == 4)
            #expect(v.selected(.intersection) == [.diskLeft])
            guard case let .intersection(d,w) = r else { return }
            for f in v.faces {
                #expect(d.contains(f.witness) == (f.inDisk ? .within : .outside))
                #expect(w.contains(f.witness) == (f.inWall ? .within : .outside))
            }
        }
        let tangent = region(0,0,1,1,0,q(1))
        #expect(tangent.classifyDiskLineFaces() == nil)
        if case .full = tangent.analyticDiskClip() {} else { Issue.record("tangent must use the analytic clip") }
    }
}
