import Foundation
import Testing
@testable import PlaneRegionLab

struct OffsetDisksTests {
    func disk(_ x:Int64,_ y:Int64,_ r:Int64,_ closed:Bool=true)->OffsetDisk {
        .init(x:x,y:y,r:r,closed:closed)
    }
    @Test func tiltedLensHasExactRootsAndSelectableArcs() throws {
        let v=try #require(OffsetDiskSplit(disk(0,0,5),disk(3,4,5,false)))
        let c=try #require(v.contacts)
        #expect(v.relation == .secant)
        #expect(c.count==2 && c.discriminant==1875 && c.denominator==50)
        #expect(c.x==75 && c.y==100 && c.vx == -4 && c.vy==3)
        #expect(v.selectedInteriorFaces(.intersection)==[.both])
        #expect(v.selectedInteriorFaces(.union)==[.aOnly,.bOnly,.both])
        #expect(v.selectedInteriorFaces(.difference)==[.aOnly])
        #expect(v.includesSecantArc(.aInsideB,.intersection)==true)
        #expect(v.includesSecantArc(.bInsideA,.intersection)==false)
        #expect(v.includesSecantArc(.bInsideA,.difference)==true)
        #expect(v.includesContact(.intersection)==false)
        #expect(v.includesContact(.difference)==true)
    }

    @Test(arguments:[false,true],[false,true])
    func tangencyAndCoincidenceRespectClosedness(_ ac:Bool,_ bc:Bool) throws {
        let external=try #require(OffsetDiskSplit(disk(1,1,2,ac),disk(4,5,3,bc)))
        #expect(external.relation == .exteriorTangent)
        #expect(external.selectedInteriorFaces(.intersection).isEmpty)
        #expect(external.contacts?.count==1)
        #expect(external.includesContact(.intersection)==(ac && bc))
        let inner=try #require(OffsetDiskSplit(disk(0,0,2,ac),disk(3,4,7,bc)))
        #expect(inner.relation == .aInsideTangent)
        #expect(inner.selectedInteriorFaces(.difference).isEmpty)
        #expect(inner.includesContact(.difference)==(ac && !bc))
        let same=try #require(OffsetDiskSplit(disk(0,0,2,ac),disk(0,0,2,bc)))
        #expect(same.relation == .coincident)
        #expect(same.selectedInteriorFaces(.difference).isEmpty)
        #expect(same.includesCoincidentCurve(.difference)==(ac && !bc))
    }

    @Test func randomGeometryAgreesWithIndependentDistanceAndCircleChecks() throws {
        var rng=RandomCurvedBoundaryTests.RNG(state:53173)
        var counts:[String:Int]=[:]
        var endpoints=0
        for _ in 0..<2000 {
            let a=disk(rng.next(31)-15,rng.next(31)-15,1+rng.next(20))
            let b=disk(rng.next(31)-15,rng.next(31)-15,1+rng.next(20))
            let v=try #require(OffsetDiskSplit(a,b))
            let d=hypot(Double(a.x-b.x),Double(a.y-b.y))
            let sum=Double(a.r+b.r), diff=Double(abs(a.r-b.r))
            let expected:OffsetDiskSplit.Relation
            if d==0 && diff==0 { expected = .coincident }
            else if abs(d-sum)<1e-9 { expected = .exteriorTangent }
            else if d>sum { expected = .disjoint }
            else if abs(d-diff)<1e-9 { expected = a.r<b.r ? .aInsideTangent:.bInsideTangent }
            else if d<diff { expected = a.r<b.r ? .aInsideB:.bInsideA }
            else { expected = .secant }
            #expect(v.relation==expected)
            counts[expected.rawValue,default:0]+=1
            if let c=v.contacts {
                for sign in (c.count==1 ? [0.0]:[-1.0,1.0]) {
                    let root=sign*sqrt(Double(c.discriminant))
                    let x=(Double(c.x)+root*Double(c.vx))/Double(c.denominator)
                    let y=(Double(c.y)+root*Double(c.vy))/Double(c.denominator)
                    #expect(abs(hypot(x-Double(a.x),y-Double(a.y))-Double(a.r))<1e-9)
                    #expect(abs(hypot(x-Double(b.x),y-Double(b.y))-Double(b.r))<1e-9)
                    endpoints+=1
                }
            }
        }
        #expect(counts["secant",default:0]>500)
        #expect(endpoints>1000)
        print("OFFSET_CIRCLES pairs=2000 verifiedEndpoints=\(endpoints) \(counts.sorted{ $0.key<$1.key })")
    }
}
