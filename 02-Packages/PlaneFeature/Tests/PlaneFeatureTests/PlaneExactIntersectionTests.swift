import Geometry
import MathSemantics
import PlaneFeature
import Testing

private func exactPoint(_ x: Int64, _ y: Int64) throws -> FreePointDefinition {
    try FreePointDefinition(x: ExactNumber(numerator: x), y: ExactNumber(numerator: y))
}

private func request(
    _ kind: PlaneSameSpaceExactIntersectionRequest.Primitive,
    _ a: FreePointDefinition, _ b: FreePointDefinition,
    _ c: FreePointDefinition, _ d: FreePointDefinition
) -> PlaneSameSpaceExactIntersectionRequest {
    PlaneSameSpaceExactIntersectionRequest(
        assumingSameCartesianSpace: kind,
        firstStart: a, firstEnd: b, secondStart: c, secondEnd: d
    )
}

@Suite("Plane exact intersection route")
struct PlaneExactIntersectionTests {
    @Test func exactFractionForLinesAndSegments() throws {
        let a = try exactPoint(0, 0), b = try exactPoint(2, 2)
        let c = try exactPoint(0, 1), d = try exactPoint(2, 0)
        let fraction = try ExactNumber(numerator: 2, denominator: 3)
        let expected = FreePointDefinition(x: fraction, y: fraction)
        #expect(try PlaneExactIntersection.evaluate(request(.lines, a, b, c, d)) == .point(expected))
        #expect(try PlaneExactIntersection.evaluate(request(.closedSegments, b, a, d, c)) == .point(expected))
    }

    @Test func parallelDisjointOverlapAndContactStayDistinct() throws {
        let a = try exactPoint(0, 0), b = try exactPoint(2, 0)
        let c = try exactPoint(0, 1), d = try exactPoint(2, 1)
        let e = try exactPoint(3, 0), f = try exactPoint(1, 0)
        let far1 = try exactPoint(3, -1), far2 = try exactPoint(3, 1)
        #expect(try PlaneExactIntersection.evaluate(request(.lines, a, b, c, d)) == .parallel)
        #expect(try PlaneExactIntersection.evaluate(request(.lines, a, b, e, f)) == .nonUnique)
        #expect(try PlaneExactIntersection.evaluate(request(.closedSegments, a, b, e, f)) == .nonUnique)
        #expect(try PlaneExactIntersection.evaluate(request(.closedSegments, a, b, far1, far2)) == .disjoint)
        #expect(try PlaneExactIntersection.evaluate(request(.closedSegments, a, b, e, b)) == .point(b))
    }

    @Test func repeatedPointsAndArithmeticLimitsStayDistinct() throws {
        let a = try exactPoint(0, 0), b = try exactPoint(0, 1)
        let lo = try exactPoint(Int64.min, 0), hi = try exactPoint(Int64.max, 0)
        for kind in [PlaneSameSpaceExactIntersectionRequest.Primitive.lines, .closedSegments] {
            #expect(throws: GeometryExactPlanarIntersectionError.repeatedPoints) {
                try PlaneExactIntersection.evaluate(request(kind, a, a, a, b))
            }
            #expect(throws: GeometryExactPlanarIntersectionError.arithmeticLimit) {
                try PlaneExactIntersection.evaluate(request(kind, lo, hi, a, b))
            }
        }
    }
}
