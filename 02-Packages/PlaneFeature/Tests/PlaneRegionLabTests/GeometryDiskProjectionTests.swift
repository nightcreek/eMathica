import Geometry
import MathSemantics
import Testing
@testable import PlaneRegionLab

struct GeometryDiskProjectionTests {
    private let space = CoordinateSpace.math("plot")
    private func n(_ value: Int64) throws -> ExactNumber { try .init(numerator: value) }

    private func construction(_ x: Int64, _ y: Int64, _ throughX: Int64, _ throughY: Int64)
        throws -> GeometryContent<String> {
        let a = try GeometryPoint(id: "center", label: "A", definition: FreePointDefinition(x: n(x), y: n(y)))
        let b = try GeometryPoint(id: "edge", label: "B", definition: FreePointDefinition(x: n(throughX), y: n(throughY)))
        return try .init(points: [a, b], circles: [
            .init(id: "circle", label: "C", definition: .init(center: .init("center"), through: .init("edge")))
        ])
    }

    @Test func translatedCircleUsesExactOpenAndClosedEdgesAndFourFaces() throws {
        let geometry = try construction(1, 2, 4, 6) // radius 5, cut along the vertical diameter x=1
        for diskBoundary in [Boundary.open, .closed] {
            for lineBoundary in [Boundary.open, .closed] {
                let projection = try GeometryDiskProjection(circleID: "circle", geometry: geometry,
                    boundary: diskBoundary, space: space)
                #expect(projection.circleID == "circle")
                #expect(projection.disk.radiusSquared == (try n(25)))
                #expect(projection.disk.centerX == (try n(1)))
                let wall = try HalfPlane2D(a: n(1), b: n(0), c: n(1),
                    boundary: lineBoundary, space: space, source: "wall")
                let region = Region2D.intersection(.disk(projection.disk), .halfPlane(wall))
                let faces = try #require(region.classifyDiskLineFaces())
                #expect(faces.witnessCount == 4 && faces.selected(.intersection) == [.diskLeft])
                #expect(faces.includes(.acceptedArc, for: .intersection) == (diskBoundary == .closed))
                #expect(faces.includes(.chord, for: .intersection) == (lineBoundary == .closed))
                #expect(faces.includesVertices(for: .intersection) == (lineBoundary == .closed && diskBoundary == .closed))
                // Independent bounded integer oracle tests the whole small grid, not just witnesses.
                for x in Int64(-5)...7 {
                    for y in Int64(-4)...8 {
                        let d2 = (x - 1) * (x - 1) + (y - 2) * (y - 2)
                        let expected = (d2 < 25 || (d2 == 25 && diskBoundary == .closed))
                            && (x < 1 || (x == 1 && lineBoundary == .closed))
                        let point = try Point2D(x: n(x), y: n(y), space: space)
                        #expect(region.contains(point) == (expected ? .within : .outside))
                    }
                }
            }
        }
    }

    @Test func obliqueInputPreservesExactRationalCoefficientsAndBoundaryDirection() throws {
        let geometry = try construction(2, 1, 4, 1)
        for (input, closed) in [("1/2*x+0.5y>=1.5", true), ("1/2x+.5y>1.5", false)] {
            let cut = try #require(PlaneWorkspaceRegion.GeometryCut(affineText: input))
            let result = try #require(PlaneWorkspaceRegion.openGeometryDiskIntersection(
                circleID: "circle", geometry: geometry, cut: cut
            ))
            guard case .diskLine(let disk, let wall, .arcChord) = result.drawing else {
                Issue.record("Expected a secant with both direction coefficients nonzero")
                continue
            }
            let halfNegative = try ExactNumber(numerator: -1, denominator: 2)
            #expect(wall.a == halfNegative && wall.b == halfNegative)
            #expect(wall.c == (try ExactNumber(numerator: -3, denominator: 2)))
            let region = Region2D.intersection(.disk(disk), .halfPlane(wall))
            for x in Int64(-1)...5 {
                for y in Int64(-2)...4 {
                    let inside = (x - 2) * (x - 2) + (y - 1) * (y - 1) < 4
                    let side = x + y > 3 || (closed && x + y == 3)
                    let sample = try Point2D(x: n(x), y: n(y), space: wall.space)
                    #expect(region.contains(sample) == (inside && side ? .within : .outside))
                }
            }
        }
    }

    @Test func radicalAndZeroRadiiPreserveTheirMeaning() throws {
        let radical = try GeometryDiskProjection(circleID: "circle", geometry: construction(0, 0, 1, 1),
            boundary: .closed, space: space)
        #expect(radical.disk.radiusSquared == (try n(2)))
        let wall = try HalfPlane2D(a: n(1), b: n(0), c: n(0), boundary: .open, space: space, source: "x<0")
        let collapsed = try construction(-1, 2, -1, 2)
        let p = try Point2D(x: n(-1), y: n(2), space: space)
        for boundary in [Boundary.open, .closed] {
            let disk = try GeometryDiskProjection(circleID: "circle", geometry: collapsed, boundary: boundary, space: space)
            let region = Region2D.intersection(.disk(disk.disk), .halfPlane(wall))
            #expect(region.analyticDiskClip() == (boundary == .open ? .empty : .point(p)))
        }
    }

    @Test func unavailableGeometryIsNotMisrepresentedAsAnEmptyDisk() throws {
        let exact = try construction(0, 0, 1, 1)
        let sampleX = try ApproximatePlanarCoordinate(representative: 1, source: .screenDrag)
        let sampleY = try ApproximatePlanarCoordinate(representative: 1, source: .screenDrag)
        let a = try #require(exact.points.first)
        let dragged = GeometryPoint(id: "edge", label: "B", definition: ApproximateFreePointDefinition(x: sampleX, y: sampleY))
        let approximate = try GeometryContent(points: [a, dragged], circles: exact.circles)
        let missing = try GeometryContent(points: [a], circles: exact.circles)
        #expect(throws: GeometryDiskProjectionError.inexactConstruction) {
            _ = try GeometryDiskProjection(circleID: "circle", geometry: approximate, boundary: .closed, space: space)
        }
        #expect(throws: GeometryContentError<String>.self) {
            _ = try GeometryDiskProjection(circleID: "circle", geometry: missing, boundary: .closed, space: space)
        }
        #expect(throws: GeometryDiskProjectionError.notMathSpace) {
            _ = try GeometryDiskProjection(circleID: "circle", geometry: exact, boundary: .closed, space: .viewport)
        }
        let large = try construction(0, 0, Int64.max, 1)
        #expect(throws: GeometryDiskProjectionError.radiusOutsideArithmeticBudget) {
            _ = try GeometryDiskProjection(circleID: "circle", geometry: large, boundary: .closed, space: space)
        }
    }
}
