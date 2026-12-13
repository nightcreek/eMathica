import Foundation
import Testing
@testable import PlaneRegionLab

struct OddPowerSubgraphTests {
    typealias G = OddPowerSubgraph
    typealias V = G.Viewport
    typealias P = G.Point

    private func fill(_ plan: G.Plan, at p: P) -> Bool {
        plan.components.contains { polygon in
            var odd = false
            for (a,b) in zip(polygon, Array(polygon.dropFirst())+[polygon[0]]) {
                if (a.y > p.y) != (b.y > p.y),
                   p.x < (b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x { odd.toggle() }
            }
            return odd
        }
    }
    private func distance(_ p:P, _ a:P, _ b:P, scaleX:Double, scaleY:Double) -> Double {
        let dx=(b.x-a.x)*scaleX,dy=(b.y-a.y)*scaleY
        let x=(p.x-a.x)*scaleX,y=(p.y-a.y)*scaleY
        let d=dx*dx+dy*dy
        let t=d == 0 ? 0 : min(1,max(0,(x*dx+y*dy)/d))
        return hypot(x-t*dx,y-t*dy)
    }

    @Test func targetStrictSidesAndBothVerticalTangencies() throws {
        let g = try #require(G(quadratic:-1,linear:0,constant:1,oddPower:3))
        #expect(g.side(0,0) == .inside)
        #expect(g.side(0,2) == .outside)
        #expect(g.side(1,0) == .nearBoundary)
        #expect(g.side(-1,0) == .nearBoundary)
        #expect(g.side(1,-0.01) == .inside)
        #expect(g.side(-1,0.01) == .outside)
        let v = V(xmin:-2,xmax:2,ymin:-2,ymax:2)
        let plan = try #require(g.plan(v,pixelWidth:960,pixelHeight:640))
        #expect(plan.components.count == 1)
        let curve = plan.strictBoundary.flatMap { $0 }
        #expect(curve.contains(P(x:-1,y:0)))
        #expect(curve.contains(P(x:1,y:0)))
        #expect(curve.allSatisfy { abs($0.x*$0.x+$0.y*$0.y*$0.y-1) < 1e-13 })
        for segment in plan.strictBoundary {
            for (lo,hi) in zip(segment,segment.dropFirst()) {
                for t in [0.01,0.1,0.25,0.5,0.75,0.9,0.99] {
                    let x = lo.x+(hi.x-lo.x)*t
                    let p = P(x:x,y:cbrt(1-x*x))
                    #expect(distance(p,lo,hi,scaleX:240,scaleY:160) <= 0.75+1e-10)
                }
            }
        }
        for i in 0..<60 {
            let x = -2 + (Double(i)+0.123)/15
            if abs(abs(x)-1) < 0.05 { continue }
            let y = cbrt(1-x*x)
            #expect(fill(plan,at:P(x:x,y:y-0.07)))
            #expect(!fill(plan,at:P(x:x,y:y+0.07)))
        }
    }

    @Test func detectsBothComponentsAndHandlesTouchWithoutBridge() throws {
        let g = try #require(G(quadratic:1,linear:0,constant:0,oddPower:3))
        for minY in [0.0,0.25] {
            let p = try #require(g.plan(V(xmin:-2,xmax:2,ymin:minY,ymax:0.8),pixelWidth:800,pixelHeight:500))
            #expect(p.components.count == 2)
            #expect(fill(p,at:P(x:-1,y:0.5)))
            #expect(fill(p,at:P(x:1,y:0.5)))
            #expect(!fill(p,at:P(x:0,y:0.5)))
            #expect(p.strictBoundary.flatMap { $0 }.allSatisfy { $0.y >= minY && $0.y <= 0.8 })
        }
    }

    @Test func fullEmptyAndIncludedViewportEdgesAreNotEquationStrokes() throws {
        let g = try #require(G(quadratic:-1,linear:0,constant:1,oddPower:3))
        let full = try #require(g.plan(V(xmin:-0.1,xmax:0.1,ymin:-2,ymax:-1),pixelWidth:500,pixelHeight:500))
        #expect((full.components.first?.count ?? 0) >= 4)
        #expect(full.strictBoundary.isEmpty)
        let empty = try #require(g.plan(V(xmin:-2,xmax:2,ymin:1,ymax:2),pixelWidth:500,pixelHeight:500))
        #expect(empty.components.isEmpty)
        let linear = try #require(G(quadratic:0,linear:1,constant:-0.1,oddPower:5))
        let p = try #require(linear.plan(V(xmin:-1,xmax:1,ymin:-1.2,ymax:1.2),pixelWidth:600,pixelHeight:450))
        #expect(p.components.count == 1)
        #expect(p.strictBoundary.flatMap { $0 }.contains(P(x:0.1,y:0)))
        #expect(G(quadratic:1,linear:0,constant:0,oddPower:2) == nil)
        #expect(linear.plan(V(xmin:-1,xmax:1,ymin:-1,ymax:1),pixelWidth:0,pixelHeight:450) == nil)
    }
}


@Test func isolatedCubicContactAndConstantEdgeAreNotRenderedAsArea() throws {
    let viewport=SelfPowerEpigraph.Viewport(xmin:-2,xmax:2,ymin:0,ymax:1)
    let tangent=try #require(OddPowerSubgraph(quadratic:-1,linear:0,constant:0,oddPower:3))
    let point=try #require(tangent.plan(viewport,pixelWidth:800,pixelHeight:450))
    #expect(point.components.isEmpty)
    #expect(point.contacts == [.init(x:0,y:0)])
    let constant=try #require(OddPowerSubgraph(quadratic:0,linear:0,constant:0,oddPower:3))
    let line=try #require(constant.plan(viewport,pixelWidth:800,pixelHeight:450))
    #expect(line.components.isEmpty)
    #expect(line.strictBoundary == [[.init(x:-2,y:0),.init(x:2,y:0)]])
}
