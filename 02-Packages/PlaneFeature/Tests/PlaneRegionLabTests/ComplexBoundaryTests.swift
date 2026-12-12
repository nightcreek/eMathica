import MathSemantics
import Testing
@testable import PlaneRegionLab

struct ComplexBoundaryTests {
    func rect(_ x0:Int,_ y0:Int,_ x1:Int,_ y1:Int,_ flags:[Bool] = [true,true,true,true]) -> LabSet {
        .rect(.init(x0,y0,x1,y1,flags))
    }
    @Test(arguments: [false,true])
    func holeDoesNotGetFilled(_ inclusiveInner:Bool) throws {
        let r=try #require(RectilinearArrangement(.difference(rect(0,0,6,6),rect(2,2,4,4, Array(repeating:inclusiveInner,count:4)))))
        #expect(r.area == 32)
        #expect(r.holes == 1)
        #expect(r.countComponents(true) == 1)
        #expect(!r.containsDoubled(6,6))
        #expect(r.containsDoubled(4,6) == !inclusiveInner)
        #expect(r.containsDoubled(4,4) == !inclusiveInner)
        #expect(r.containsDoubled(1,1))
    }
    @Test func nestedIslandInsideHole() throws {
        let ring=LabSet.difference(rect(0,0,10,10),rect(2,2,8,8))
        let r=try #require(RectilinearArrangement(.union(ring,rect(4,4,6,6))))
        #expect(r.area == 68)
        #expect(r.holes == 1)
        #expect(r.countComponents(true) == 2)
        #expect(r.containsDoubled(10,10))
        #expect(!r.containsDoubled(7,7))
    }
    @Test func concavityAndDisconnectedThenClipped() throws {
        let L=LabSet.union(rect(0,0,4,1),rect(0,0,1,4))
        let islands=LabSet.union(L,rect(7,0,9,2))
        let r=try #require(RectilinearArrangement(.intersection(islands,rect(0,0,8,3))))
        #expect(r.area == 8)
        #expect(r.countComponents(true) == 2)
        #expect(r.holes == 0)
        #expect(!r.containsDoubled(4,4))
        #expect(r.containsDoubled(15,1))
        #expect(!r.containsDoubled(17,1))
        for x in -1...19 {
            for y in -1...9 {
                let oracle = (x>=0 && y>=0 && ((x<=8 && y<=2) || (x<=2 && y<=6))) ||
                    ((14...16).contains(x) && (0...4).contains(y))
                #expect(r.containsDoubled(x,y) == oracle)
            }
        }
    }
    @Test func onlySharedEdgeOrVertex() throws {
        let d=rect(0,0,2,2)
        let common=try #require(RectilinearArrangement(.intersection(d,rect(2,0,4,2))))
        #expect(common.area == 0)
        #expect(common.countComponents(true) == 1)
        #expect(common.containsDoubled(4,1))
        #expect(!common.containsDoubled(3,1))
        let corner=try #require(RectilinearArrangement(.intersection(d,rect(2,2,4,4))))
        #expect(corner.area == 0)
        #expect(corner.countComponents(true) == 1)
        #expect(corner.containsDoubled(4,4))
        #expect(!corner.containsDoubled(4,5))
        let open=try #require(RectilinearArrangement(.intersection(d,rect(2,0,4,2,[false,true,true,true]))))
        #expect(open.countComponents(true) == 0)
        let disconnected=try #require(RectilinearArrangement(.union(rect(0,0,2,2,[false,false,false,false]),rect(2,2,4,4,[false,false,false,false]))))
        #expect(disconnected.countComponents(true) == 2)
    }
    @Test func nonUniformCoordinateScaleDoesNotIncreaseProbes() throws {
        let a=try #require(RectilinearArrangement(.difference(rect(0,0,6,6),rect(2,2,4,4))))
        let b=try #require(RectilinearArrangement(.difference(rect(0,0,6000,6000),rect(2000,2000,4000,4000))))
        #expect(a.probes == 121)
        #expect(a.probes == b.probes)
        #expect(a.holes == b.holes)
        #expect(b.area == 1_000_000*a.area)
        #expect(RectilinearArrangement(rect(4,1,2,3)) == nil)
    }
}
