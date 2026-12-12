import Testing
@testable import PlaneRegionLab

struct RandomCurvedBoundaryTests {
    struct RNG {
        var state:UInt64
        mutating func next(_ n:Int64)->Int64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int64((state >> 32) % UInt64(n))
        }
    }

    @Test func deterministicRandomIntersectionsAgainstIndependentOracle() throws {
        var crossings=0, comparisons=0, coincident=0, knots=0
        for seed in [UInt64(41),103,1009,6401] {
            var rng=RNG(state:seed)
            for k in 0..<32 {
                let n=16
                let a=(0..<n).map { _ in 2+rng.next(75) }
                var b=(0..<n).map { _ in 2+rng.next(75) }
                if k%5==0 { b[3]=a[3]; b[4]=a[4]; b[8]=a[8] }
                let ca=k%2==0,cb=k%4<2
                let plan=try #require(RadialCurveArrangement(a:a,b:b,closedA:ca,closedB:cb))
                for i in 0..<n {
                    let j=(i+1)%n, l=a[i]-b[i], r=a[j]-b[j]
                    var directions:[(Int64,Int64)]=(0...16).map{(Int64($0),16)}
                    if let c=plan.sectors[i].crossing {
                        guard l*r<0 && l*c.den+(r-l)*c.num==0 else { Issue.record("incorrect crossing");return }
                        crossings += 1
                        directions.append((c.num,c.den))
                    } else if l*r<0 { Issue.record("missing crossing"); return }
                    if l==0 { knots += 1 }
                    if plan.sectors[i].coincident { coincident += 1 }
                    for (p,q) in directions {
                        // Direct integer membership oracle, independent of ordering/split.
                        let av=a[i]*q+(a[j]-a[i])*p
                        let bv=b[i]*q+(b[j]-b[i])*p
                        let radii:[Int64]=[0,max(0,av-1),av,av+1,max(0,bv-1),bv,bv+1,100*q]
                        for radius in radii {
                            let af=radius<av || (radius==av && ca)
                            let bf=radius<bv || (radius==bv && cb)
                            let expected=[af && bf,af || bf,af && !bf]
                            for (index,op) in FaceBoolean.allCases.enumerated() {
                                comparisons += 1
                                guard plan.membership(op,sector:i,p:p,q:q,rNum:radius,rDen:q)==expected[index] else {
                                    Issue.record("seed \(seed), case \(k), sector \(i), t=\(p)/\(q), radial squared \(radius)/\(q), \(op)")
                                    return
                                }
                            }
                        }
                    }
                }
            }
        }
        #expect(crossings>600 && coincident>20 && knots>70)
        print("RANDOM_CURVED cases=128 crossings=\(crossings) coincidentSectors=\(coincident) coincidentKnots=\(knots) comparisons=\(comparisons)")
    }

    @Test func closedMinusOpenRetainsOnlyTheCurve() throws {
        let plan=try #require(RadialCurveArrangement(a:[1,8,2,11],b:[1,8,2,11],closedA:true,closedB:false))
        #expect(plan.crossings==0)
        #expect(plan.angularParts==4)
        #expect(plan.membership(.difference,sector:0,p:1,q:3,rNum:10,rDen:3)==true)
        #expect(plan.membership(.difference,sector:0,p:1,q:3,rNum:9,rDen:3)==false)
        #expect(plan.membership(.difference,sector:0,p:1,q:3,rNum:11,rDen:3)==false)
        #expect(plan.membership(.difference,sector:0,p:3,q:3,rNum:8,rDen:1)==plan.membership(.difference,sector:1,p:0,q:3,rNum:8,rDen:1))
        #expect(plan.membership(.union,sector:0,p:4,q:3,rNum:8,rDen:1)==nil)
        #expect(RadialCurveArrangement(a:[0,1,3],b:[2,1,3],closedA:true,closedB:true)==nil)
    }
}
