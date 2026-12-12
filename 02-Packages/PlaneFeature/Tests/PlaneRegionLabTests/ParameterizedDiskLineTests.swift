import MathSemantics
import Testing
@testable import PlaneRegionLab

struct ParameterizedDiskLineTests {
    func q(_ n:Int64,_ d:Int64=1) -> ExactNumber { try! ExactNumber(numerator:n,denominator:d) }
    func template(_ cx: ParameterValue = .variable("h")) -> ParameterizedDiskLine {
        .init(centerX:cx,centerY:.fixed(q(0)),radius:.variable("r"),
              lineA:.fixed(q(1)),lineB:.variable("m"),threshold:.variable("a"),
              diskBoundary:.closed,wallBoundary:.open)
    }
    @Test func sweepThresholdMovesAcrossTopologies() throws {
        let request = template(.fixed(q(0)))
        for a in [-2,-1,0,1,2] as [Int64] {
            let v = request.evaluate(["r":q(1),"m":q(0),"a":q(a)])
            switch (a,v) {
            case (-2,.ready(.empty,nil)),(-1,.ready(.empty,nil)),(2,.ready(.full,nil)): break
            case (0,.ready(.arcChord(let shape),let faces)):
                #expect(shape.foot.x == q(0))
                #expect(faces?.selected(.intersection) == [.diskLeft])
                #expect(faces?.witnessCount == 4)
            case (1,.ready(.fullExcept(_,let point),nil)):
                #expect(point.x == q(1))
                #expect(point.y == q(0))
            default: Issue.record("unexpected topology for a=\(a)")
            }
        }
    }
    @Test func changingRadiusCenterAndSlopeRecomputes() {
        let request = template()
        let bindings = ["r":q(3,2),"h":q(2),"m":q(1),"a":q(1)]
        let first = request.evaluate(bindings)
        guard case let .ready(.arcChord(clip),faces) = first else {
            Issue.record("expected a secant"); return
        }
        #expect(clip.foot.x == q(3,2))
        #expect(clip.foot.y == q(-1,2))
        #expect(clip.disk.radiusSquared == q(9,4))
        #expect(clip.radicand == q(7,8))
        #expect(faces?.witnessCount == 4)
        var changed = bindings
        changed["r"] = q(1,2)
        if case .ready(.empty,nil) = request.evaluate(changed) {} else { Issue.record("expected empty with a smaller radius") }
        changed["h"] = q(0)
        changed["m"] = q(0)
        if case .ready(.full,nil) = request.evaluate(changed) {} else { Issue.record("expected full after center and slope changed") }
    }
    @Test func missingInvalidAndOverflowAreNotEmpty() {
        let request = template()
        let all = ["r":q(1),"h":q(0),"m":q(0),"a":q(0)]
        if case .unbound(let names) = request.evaluate(["h":q(0)]) {
            #expect(names == ["a","m","r"])
        } else { Issue.record("expected explicit unbound names") }
        if case .invalidName("x") = template(.variable("x")).evaluate(all) {} else { Issue.record("expected reserved coordinate") }
        var bad = all
        bad["r"] = q(-1)
        if case .invalidRadius = request.evaluate(bad) {} else { Issue.record("expected negative-radius rejection") }
        bad["r"] = q(Int64.max)
        if case .unknown = request.evaluate(bad) {} else { Issue.record("expected representability failure") }
        let flat = ParameterizedDiskLine(centerX:.fixed(q(0)),centerY:.fixed(q(0)),radius:.fixed(q(1)),lineA:.fixed(q(0)),lineB:.variable("m"),threshold:.fixed(q(0)))
        if case .invalidNormal = flat.evaluate(all) {} else { Issue.record("expected zero normal rejection") }
    }
}
