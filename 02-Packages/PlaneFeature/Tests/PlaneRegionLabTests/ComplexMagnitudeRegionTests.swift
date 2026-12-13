import CoreGraphics
import Foundation
import Testing
@testable import PlaneRegionLab

struct ComplexMagnitudeRegionTests {
    typealias R=ComplexMagnitudeRegion

    @Test func circleSeparatesMembershipFromBoundaryStyle() throws {
        let strict=R(function:.identity,q:1,relation:.less)
        let closed=R(function:.identity,q:1,relation:.lessOrEqual)
        #expect(strict.contains(.init(re:0,im:0)) == true)
        #expect(strict.contains(.init(re:1,im:0)) == false)
        #expect(closed.contains(.init(re:1,im:0)) == true)
        #expect(closed.contains(.init(re:1.01,im:0)) == false)
        guard case .components(let loops)=strict.geometry(displayScale:300) else { Issue.record("Expected one disk"); return }
        #expect(loops.count == 1)
        #expect(loops.joined().allSatisfy { abs(strict.magnitude(at:$0)-1)<1e-12 })
    }

    @Test func separatedInverseLoopsMatchTheIndependentAlgebraicOracle() throws {
        let r=R(function:.squarePlusOne,q:0.2,relation:.less)
        guard case .components(let loops)=r.geometry(displayScale:420), loops.count == 2 else {
            Issue.record("Expected two lobes"); return
        }
        #expect(loops[0].allSatisfy { $0.im>0 })
        #expect(loops[1].allSatisfy { $0.im<0 })
        #expect(loops.joined().allSatisfy { abs(r.magnitude(at:$0)-0.2)<1e-11 })
        let display=CGMutablePath()
        for loop in loops {
            display.move(to:.init(x:loop[0].re,y:loop[0].im))
            for p in loop.dropFirst() { display.addLine(to:.init(x:p.re,y:p.im)) }
            display.closeSubpath()
        }
        #expect(display.contains(.init(x:0,y:1)))
        #expect(display.contains(.init(x:0,y:-1)))
        #expect(!display.contains(.zero))
        for i in -30...30 {
            for j in -70...70 {
                let x=Double(i)/50,y=Double(j)/50
                let reference=pow(x*x+y*y,2)+2*(x*x-y*y)+1
                if abs(reference-0.04)>0.001 {
                    #expect(display.contains(.init(x:x,y:y)) == (reference<0.04))
                }
            }
        }
    }

    @Test func negativeAndZeroThresholdsAndTopologyLimitAreExplicit() {
        for function in R.Function.allCases {
            if case .empty=R(function:function,q:-1,relation:.lessOrEqual).geometry(displayScale:250) {} else {
                Issue.record("Negative threshold must be the empty set")
            }
            if case .empty=R(function:function,q:0,relation:.less).geometry(displayScale:250) {} else {
                Issue.record("Strict zero threshold must be the empty set")
            }
            if case .points(let points)=R(function:function,q:0,relation:.lessOrEqual).geometry(displayScale:250) {
                #expect(points.count == (function == .identity ? 1 : 2))
                #expect(points.allSatisfy { R(function:function,q:0,relation:.lessOrEqual).contains($0) == true })
            } else { Issue.record("Non-strict zero threshold should show roots only") }
        }
        if case .unsupported=R(function:.squarePlusOne,q:1,relation:.less).geometry(displayScale:250) {} else {
            Issue.record("Unsupported merger must not look like an empty set")
        }
    }
}
