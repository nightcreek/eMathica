import Foundation
import Testing
@testable import PlaneRegionLab

struct SelfPowerEpigraphTests {
    typealias E=SelfPowerEpigraph
    @Test func nearXAxisAndStrictBoundary() throws {
        #expect(E.side(0,2) == .outside)
        #expect(E.side(-0.5,2) == .outside)
        #expect(E.side(Double.leastNonzeroMagnitude,1.1) == .inside)
        #expect(E.side(Double.leastNonzeroMagnitude,0.9) == .outside)
        #expect(E.side(1,1) == .outside)
        #expect(E.side(2,4) == .nearBoundary)
        #expect(E.side(2,4.01) == .inside)
        #expect(E.side(2,3.99) == .outside)
        #expect(E.side(1000,1e300) == .outside)
        let p=try #require(E.plan(.init(xmin:-2,xmax:3,ymin:1.1,ymax:2)))
        #expect(p.domainStartsOpen)
        #expect(p.strips.first?.lo==0)
        #expect(p.strips.first?.lower == .includedViewportBottom)
        #expect(p.roots.count==2)
    }
    @Test func thinWindowDetectsBothSidesOfMinimum() throws {
        let p=try #require(E.plan(.init(xmin:-1,xmax:2,ymin:0.65,ymax:0.75)))
        #expect(p.roots.count==2)
        let r=p.roots.map(\.estimate).sorted()
        #expect(r[0]<E.turning && r[1]>E.turning)
        #expect(p.strips.filter{$0.lower == .strictCurve}.count==2)
        #expect(p.strips.first?.lower == E.LowerEdge.none)
        #expect(p.strips.last?.lower == E.LowerEdge.none)
        for x in r { #expect(abs(pow(x,x)-0.75)<1e-14) }
        let below=try #require(E.plan(.init(xmin:0,xmax:2,ymin:0,ymax:0.69)))
        #expect(below.roots.isEmpty && below.strips.allSatisfy { $0.lower == .none })
    }
    @Test func logarithmicClippingAgreesWithDirectPowerOracleAwayFromSeams() throws {
        var count=0
        let cases:[(Double,Double,Double,Double)] = [(-1,3,0.8,0.9),(0,3,0.72,1),(-1,6,0,400),(-1,1000,0,1e300),(0.001,0.2,0.75,0.95),(0.5,2,0.65,0.7),(-4,-0.1,0,1)]
        for (lo,hi,bottom,top) in cases {
            let p=try #require(E.plan(.init(xmin:lo,xmax:hi,ymin:bottom,ymax:top)))
            #expect(p.probeCount<=6)
            for i in 0..<2000 {
                let x=lo+(hi-lo)*(Double(i)+0.173)/2000
                if x<=0 { #expect(p.strips.allSatisfy{$0.lo>=0});continue }
                let wall=pow(x,x)
                if abs(wall-top)<=1e-12 || abs(wall-bottom)<=1e-12 { continue }
                let s=try #require(p.strips.first{$0.lo<x && x<$0.hi})
                let expected:E.LowerEdge = wall>top ? .none : (wall<bottom ? .includedViewportBottom:.strictCurve)
                #expect(s.lower==expected)
                count+=1
            }
        }
        #expect(count>10_000)
        print("SELF_POWER strips=7_viewports verified=\(count)")
    }
}
