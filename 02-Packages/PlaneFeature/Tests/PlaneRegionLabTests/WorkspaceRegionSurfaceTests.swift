#if os(macOS)
import CoreGraphics
import MathSemantics
import Testing
@testable import PlaneRegionLab

@MainActor
struct WorkspaceRegionSurfaceTests {
    @Test func translatedDiskClipDrawsTheCorrectWorldSide() throws {
        guard #available(macOS 14,*) else { return }
        let space = CoordinateSpace.math("plane")
        func e(_ n: Int64) throws -> ExactNumber { try ExactNumber(numerator: n) }
        let disk = Disk2D(centerX: try e(2), centerY: try e(1), radiusSquared: try e(4),
                          boundary: .open, space: space, source: "translated")
        let wall = HalfPlane2D(a: try e(1), b: try e(0), c: try e(2),
                               boundary: .closed, space: space, source: "x≤2")
        let clip = Region2D.intersection(.disk(disk), .halfPlane(wall)).analyticDiskClip()
        let p = PlaneRegionTestView.Projection(size: CGSize(width:800,height:400), x:-5...5, y:-4...4)
        let picture = PlaneRegionTestView.formulaProjection(p, .diskLine(disk,wall,clip))
        #expect(picture.fill.contains(p.point(1,1)))
        #expect(!picture.fill.contains(p.point(3,1)))
        #expect(!picture.fill.contains(p.point(-1,0)))
        #expect(!picture.references.isEmpty && picture.dashed)
        #expect(!picture.solidReferences.isEmpty)
    }

    @Test func obliqueCutDrawsTheCorrectHalfOfATranslatedDisk() throws {
        guard #available(macOS 14,*) else { return }
        let space = CoordinateSpace.math("plane")
        func e(_ n: Int64) throws -> ExactNumber { try ExactNumber(numerator: n) }
        let disk = Disk2D(centerX: try e(2), centerY: try e(1), radiusSquared: try e(4),
                          boundary: .open, space: space, source: "translated")
        let wall = try RegionLabFormula.parseHalfPlane("x+y≥3", space: space)
        let clip = Region2D.intersection(.disk(disk), .halfPlane(wall)).analyticDiskClip()
        let p = PlaneRegionTestView.Projection(size: CGSize(width:820,height:480), x:-4...6, y:-5...5)
        let picture = PlaneRegionTestView.formulaProjection(p, .diskLine(disk,wall,clip))
        #expect(picture.fill.contains(p.point(2,2)))
        #expect(picture.fill.contains(p.point(3,1)))
        #expect(!picture.fill.contains(p.point(2,0)))
        #expect(!picture.fill.contains(p.point(1,1)))
        #expect(!picture.fill.contains(p.point(5,2)))
        #expect(!picture.solidReferences.isEmpty && !picture.references.isEmpty)
    }

    @Test func squaredSumRecognizesOnlyProvedRealDegeneracies() throws {
        guard #available(macOS 14,*) else { return }
        let (sx,dx) = try SymbolScope().addingDeclaration(named:"x")
        let (scope,dy) = try sx.addingDeclaration(named:"y")
        let x = Expr.symbol(try scope.symbol(for:dx)), y = Expr.symbol(try scope.symbol(for:dy))
        let zero = Expr.number(try ExactNumber(numerator:0))
        let one = Expr.number(try ExactNumber(numerator:1))
        let two = Expr.number(try ExactNumber(numerator:2))
        let three = Expr.number(try ExactNumber(numerator:3))
        let negative = Expr.number(try ExactNumber(numerator:-1,denominator:2))
        let xx = Expr.binary(.power,x,two), yy = Expr.binary(.power,y,two)
        let sum = Expr.binary(.add,xx,yy)
        let flipped = Expr.binary(.add,yy,xx)
        let strictNegative = try #require(PlaneWorkspaceRegion.resolve(.comparison(.lessThan,sum,negative)))
        let closedNegative = try #require(PlaneWorkspaceRegion.resolve(.comparison(.lessThanOrEqual,sum,negative)))
        let strictZero = try #require(PlaneWorkspaceRegion.resolve(.comparison(.lessThan,sum,zero)))
        let closedZero = try #require(PlaneWorkspaceRegion.resolve(.comparison(.greaterThanOrEqual,zero,flipped)))
        #expect(strictNegative.realDegeneracy == .empty)
        #expect(closedNegative.realDegeneracy == .empty)
        #expect(strictZero.realDegeneracy == .empty)
        #expect(closedZero.realDegeneracy == .origin)
        typealias V = PlaneRegionTestView
        let p = V.Projection(size:CGSize(width:800,height:400),x:-4...4,y:-2...2)
        let empty = V.formulaProjection(p,strictNegative.drawing)
        #expect(empty.fill.isEmpty && empty.references.isEmpty && empty.solidReferences.isEmpty && empty.points.isEmpty)
        let point = V.formulaProjection(p,closedZero.drawing)
        #expect(point.fill.isEmpty && point.references.isEmpty && point.solidReferences.isEmpty)
        #expect(point.points == [p.point(0,0)])
        let disk = try #require(PlaneWorkspaceRegion.resolve(.comparison(.lessThan,sum,one)))
        #expect(disk.realDegeneracy == nil)
        #expect(V.formulaProjection(p,disk.drawing).fill.contains(p.point(0.5,0)))
        let cubic = Expr.binary(.add,xx,.binary(.power,y,three))
        let negativeCubic = try #require(PlaneWorkspaceRegion.resolve(.comparison(.lessThan,cubic,negative)))
        #expect(negativeCubic.realDegeneracy == nil)
        let cubicPicture = V.formulaProjection(p,negativeCubic.drawing)
        #expect(cubicPicture.fill.contains(p.point(0,-1)))
        #expect(!cubicPicture.fill.contains(p.point(0,0)))
        let product = Expr.binary(.multiply,x,y)
        #expect(PlaneWorkspaceRegion.resolve(.comparison(.lessThan,product,zero)) == nil)
        #expect(PlaneWorkspaceRegion.resolve(.comparison(.greaterThan,sum,negative)) == nil)
    }
    @Test func complexWorkspaceProjectionSeparatesLobesAndEdges() throws {
        guard #available(macOS 14,*) else { return }
        typealias V = PlaneRegionTestView
        let p = V.Projection(size:CGSize(width:800,height:450),x:-4...4,y:-2.25...2.25)
        let strict = V.formulaProjection(p,.complexMagnitude(.init(function:.squarePlusOne,q:0.2,relation:.less)))
        #expect(strict.fill.contains(p.point(0,1)))
        #expect(strict.fill.contains(p.point(0,-1)))
        #expect(!strict.fill.contains(p.point(0,0)))
        #expect(!strict.references.isEmpty && strict.solidReferences.isEmpty)
        let closed = V.formulaProjection(p,.complexMagnitude(.init(function:.identity,q:1,relation:.lessOrEqual)))
        #expect(closed.fill.contains(p.point(0,0)))
        #expect(!closed.fill.contains(p.point(1.1,0)))
        #expect(closed.references.isEmpty && !closed.solidReferences.isEmpty)
        let roots = V.formulaProjection(p,.complexMagnitude(.init(function:.squarePlusOne,q:0,relation:.lessOrEqual)))
        #expect(roots.fill.isEmpty)
        #expect(Set(roots.points.map(\.y)) == Set([p.point(0,1).y,p.point(0,-1).y]))
    }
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
    @Test func intervalHasExactMixedEdgesAndNoFillForEmptyIntervals() throws {
        guard #available(macOS 14,*) else { return }
        let (scope,d)=try SymbolScope().addingDeclaration(named:"x")
        let x=Expr.symbol(try scope.symbol(for:d))
        let zero=try ExactNumber(numerator:0), one=try ExactNumber(numerator:1)
        let region=try #require(PlaneWorkspaceRegion.resolve(.allOf([.comparison(.lessThan,.number(zero),x),
            .comparison(.lessThanOrEqual,x,.number(one))])))
        guard case .strip(let strip)=region.drawing else { Issue.record("Expected strip"); return }
        #expect(strip.contains(zero) == .outside)
        #expect(strip.contains(one) == .within)
        #expect(strip.contains(try ExactNumber(numerator:1,denominator:2)) == .within)
        #expect(strip.contains(try ExactNumber(numerator:2)) == .outside)
        typealias V=PlaneRegionTestView
        let p=V.Projection(size:CGSize(width:800,height:450),x:-3...5,y:-1...3)
        let picture=V.formulaProjection(p,region.drawing)
        #expect(picture.fill.contains(p.point(0.5,2)))
        #expect(!picture.fill.contains(p.point(1.5,2)))
        #expect(!picture.references.isEmpty && !picture.solidReferences.isEmpty)
        let empty=try #require(PlaneWorkspaceRegion.resolve(.allOf([.comparison(.lessThan,.number(one),x),
            .comparison(.lessThanOrEqual,x,.number(zero))])))
        #expect(V.formulaProjection(p,empty.drawing).fill.isEmpty)
        let pointStrip=try #require(PlaneWorkspaceRegion.resolve(.allOf([.comparison(.lessThanOrEqual,.number(one),x),
            .comparison(.lessThanOrEqual,x,.number(one))])))
        let singleton=V.formulaProjection(p,pointStrip.drawing)
        #expect(singleton.fill.isEmpty && !singleton.solidReferences.isEmpty)
    }

    @Test func cubicImplicitFillsBelowOrAboveWithoutTreatingNegativeYAsUndefined() throws {
        guard #available(macOS 14,*) else { return }
        let (sx,dx)=try SymbolScope().addingDeclaration(named:"x")
        let (scope,dy)=try sx.addingDeclaration(named:"y")
        let x=Expr.symbol(try scope.symbol(for:dx)), y=Expr.symbol(try scope.symbol(for:dy))
        func n(_ value:Int64) throws -> Expr { .number(try ExactNumber(numerator:value)) }
        let lhs=Expr.binary(.add,.binary(.power,x,try n(2)),.binary(.power,y,try n(3)))
        typealias V=PlaneRegionTestView
        let p=V.Projection(size:CGSize(width:800,height:450),x:-2...2,y:-2...2)
        let below=try #require(PlaneWorkspaceRegion.resolve(.comparison(.lessThan,lhs,try n(1))))
        let above=try #require(PlaneWorkspaceRegion.resolve(.comparison(.greaterThanOrEqual,lhs,try n(1))))
        let bp=V.formulaProjection(p,below.drawing), ap=V.formulaProjection(p,above.drawing)
        for (px,py) in [(0.0,0.0),(1.0,-0.1),(1.5,-1.3),(-1.5,-1.3)] {
            #expect(bp.fill.contains(p.point(px,py)))
            #expect(!ap.fill.contains(p.point(px,py)))
        }
        for (px,py) in [(0.0,1.2),(1.0,0.1),(1.5,-0.6),(-1.5,0.1)] {
            #expect(!bp.fill.contains(p.point(px,py)))
            #expect(ap.fill.contains(p.point(px,py)))
        }
        #expect(!bp.references.isEmpty && bp.solidReferences.isEmpty)
        #expect(ap.references.isEmpty && !ap.solidReferences.isEmpty)
    }
}
#endif
