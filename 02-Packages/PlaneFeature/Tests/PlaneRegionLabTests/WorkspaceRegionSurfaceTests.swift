#if os(macOS)
import CoreGraphics
import MathSemantics
import Testing
@testable import PlaneRegionLab

@MainActor
struct WorkspaceRegionSurfaceTests {
    @Test func typedHalfPlaneFillsCorrectSideInAnUnequalWorkspaceViewport() throws {
        guard #available(macOS 14,*) else { return }
        let (scope,declaration)=try SymbolScope().addingDeclaration(named:"x")
        let x=Expr.symbol(try scope.symbol(for:declaration)),z=Expr.number(try ExactNumber(numerator:0))
        let lhs=try #require(PlaneWorkspaceRegion.resolve(.comparison(.greaterThan,x,z)))
        let rhs=try #require(PlaneWorkspaceRegion.resolve(.comparison(.lessThanOrEqual,x,z)))
        typealias V=PlaneRegionTestView
        let p=V.Projection(size:CGSize(width:800,height:450),x:-3...5,y:-1...3)
        let right=V.formulaProjection(p,lhs.drawing),left=V.formulaProjection(p,rhs.drawing)
        #expect(right.fill.contains(p.point(2,0.5)))
        #expect(!right.fill.contains(p.point(-1,0.5)))
        #expect(left.fill.contains(p.point(-1,2)))
        #expect(!left.fill.contains(p.point(2,2)))
        #expect(right.dashed && !left.dashed)
    }
}
#endif
