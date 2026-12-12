import Testing
@testable import PlaneRegionLab

struct RegionLabFormulaTests {
    @Test func producesTypedExactOperandsWithoutReplacingInput() throws {
        let parsed=try RegionLabFormula.parse(" 2x − 1/2*y ≥ 0.5 ","y² + x² < 2")
        guard case .diskLine(let disk,let wall,let clip) = parsed else {
            Issue.record("expected disk/line");return
        }
        #expect(disk.radiusSquared.numerator==2 && disk.boundary == .open)
        #expect(wall.a.numerator == -2)
        #expect(wall.b.numerator==1 && wall.b.denominator==2)
        #expect(wall.c.numerator == -1 && wall.c.denominator==2)
        #expect(wall.boundary == .closed)
        if case .arcChord = clip {} else { Issue.record("expected secant") }
    }
    @Test func rejectsUnsupportedAndInvalidInputsExplicitly() {
        #expect(throws:RegionLabFormula.InputFailure.unsupported) { try RegionLabFormula.parse("sin(x)>y","x>0") }
        #expect(throws:RegionLabFormula.InputFailure.unsupported) { try RegionLabFormula.parse("x²+y²>1","x>0") }
        #expect(throws:RegionLabFormula.InputFailure.unsupported) { try RegionLabFormula.parse("x²+y²<1","x+y+x<0") }
        #expect(throws:RegionLabFormula.InputFailure.invalidNumber) { try RegionLabFormula.parse("x²+y²<1/0","x<0") }
        #expect(throws:RegionLabFormula.InputFailure.invalidNumber) { try RegionLabFormula.parse("x²+y²<1.+2","x<0") }
        #expect(throws:RegionLabFormula.InputFailure.invalidNumber) { try RegionLabFormula.parse("x²+y²<1 2","x<0") }
        #expect(throws:RegionLabFormula.InputFailure.degenerateLine) { try RegionLabFormula.parse("x²+y²<1","0x+0y<0") }
    }
    @Test func epigraphAndDegenerateIntersectionHaveDistinctStates() throws {
        if case .epigraph = try RegionLabFormula.parse("x > 0","y > x^x") {}
        else { Issue.record("expected epigraph") }
        let tangent=try RegionLabFormula.parse("x²+y²≤1","x≥1")
        if case .diskLine(_,_,.point(let p))=tangent { #expect(p.x.numerator==1 && p.y.numerator==0) }
        else { Issue.record("closed tangent should be a point") }
        let open=try RegionLabFormula.parse("x²+y²≤1","x>1")
        if case .diskLine(_,_,.empty)=open {} else { Issue.record("strict tangent should be empty") }
    }
}
#if os(macOS)
import CoreGraphics
@MainActor
struct RegionLabFormulaPresentationTests {
    @Test func actualInputChangesTheFillAndInvalidInputClearsIt() throws {
        guard #available(macOS 14,*) else { return }
        typealias V=PlaneRegionTestView
        let p=V.Projection(size:CGSize(width:800,height:640),zoom:1.35,shift:CGSize(width:60,height:-40))
        let a=try RegionLabFormula.parse("x^2+y^2 < 1","x<0")
        let b=try RegionLabFormula.parse("x^2+y^2 < 1","x>=0")
        let aa=V.formulaProjection(p,a),bb=V.formulaProjection(p,b)
        #expect(aa.fill.contains(p.point(-0.5,0)) && !aa.fill.contains(p.point(0.5,0)))
        #expect(!bb.fill.contains(p.point(-0.5,0)) && bb.fill.contains(p.point(0.5,0)))
        #expect(!bb.references.isEmpty && !bb.solidReferences.isEmpty)
        let wrong=try? RegionLabFormula.parse("y>sin(x)","x>0")
        #expect(V.formulaProjection(p,wrong).fill.isEmpty)
    }
}
#endif
