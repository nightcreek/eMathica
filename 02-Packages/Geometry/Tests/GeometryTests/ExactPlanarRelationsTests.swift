import MathSemantics
import Testing
@testable import Geometry

private func point(_ x: Int64, _ y: Int64) throws -> FreePointDefinition {
    try FreePointDefinition(x: ExactNumber(numerator: x), y: ExactNumber(numerator: y))
}

private func segment(_ x1: Int64, _ y1: Int64, _ x2: Int64, _ y2: Int64) throws -> ExactPlanarSegment {
    try ExactPlanarSegment(point(x1, y1), point(x2, y2))
}

@Test func exactSegmentTopology() throws {
    let base = try segment(0, 0, 4, 0)
    #expect(try ExactPlanarRelations.segments(base, segment(2, -1, 2, 1)) == .crossing)
    #expect(try ExactPlanarRelations.segments(base, segment(4, 0, 4, 2)) == .touching)
    #expect(try ExactPlanarRelations.segments(base, segment(2, 0, 2, 2)) == .touching)
    #expect(try ExactPlanarRelations.segments(base, segment(1, 0, 3, 0)) == .overlapping)
    #expect(try ExactPlanarRelations.segments(base, segment(6, 0, 4, 0)) == .touching)
    #expect(try ExactPlanarRelations.segments(base, segment(5, 0, 6, 0)) == .disjoint)
    #expect(try ExactPlanarRelations.segments(base, segment(0, 1, 4, 1)) == .disjoint)
    #expect(try ExactPlanarRelations.segments(segment(0, 4, 0, 0), segment(0, 3, 0, 1)) == .overlapping)
    #expect(try ExactPlanarRelations.segments(segment(2, -1, 2, 1), base) == .crossing)
}

@Test func exactLineRelations() throws {
    let a = try ExactPlanarLine(point(0, 0), point(4, 0))
    #expect(try ExactPlanarRelations.lines(a, ExactPlanarLine(point(2, -1), point(2, 1))) == .intersecting)
    #expect(try ExactPlanarRelations.lines(a, ExactPlanarLine(point(0, 1), point(4, 1))) == .parallel)
    #expect(try ExactPlanarRelations.lines(a, ExactPlanarLine(point(8, 0), point(2, 0))) == .coincident)
}

@Test func exactRationalCoordinatesAreUsed() throws {
    let half = try ExactNumber(numerator: 1, denominator: 2)
    let zero = try ExactNumber(numerator: 0)
    let one = try ExactNumber(numerator: 1)
    let horizontal = try ExactPlanarSegment(FreePointDefinition(x: zero, y: zero), FreePointDefinition(x: one, y: zero))
    let vertical = try ExactPlanarSegment(FreePointDefinition(x: half, y: zero), FreePointDefinition(x: half, y: one))
    #expect(try ExactPlanarRelations.segments(horizontal, vertical) == .touching)
}

@Test func repeatedPointsAndArithmeticLimitAreDistinct() throws {
    let edge = try point(Int64.min, Int64.max)
    #expect(throws: ExactPlanarError.repeatedPoints) { try ExactPlanarLine(edge, edge) }
    #expect(throws: ExactPlanarError.repeatedPoints) { try ExactPlanarSegment(edge, edge) }
    let huge = try segment(Int64.min, 0, Int64.max, 0)
    let other = try segment(0, -1, 0, 1)
    #expect(throws: ExactPlanarError.arithmeticLimit) { try ExactPlanarRelations.segments(huge, other) }
    #expect(throws: ExactPlanarError.arithmeticLimit) { try ExactPlanarRelations.lines(huge.line, other.line) }
    // Extreme coordinates are valid inputs when the required operations fit.
    let nearMax = try segment(Int64.max - 1, 0, Int64.max, 0)
    let nearMaxVertical = try segment(Int64.max, 0, Int64.max, 1)
    #expect(try ExactPlanarRelations.segments(nearMax, nearMaxVertical) == .touching)
}

@Test func exactUniqueIntersections() throws {
    let a = try ExactPlanarLine(point(0, 0), point(2, 2))
    let b = try ExactPlanarLine(point(0, 1), point(2, 0))
    let expected = try FreePointDefinition(x: ExactNumber(numerator: 2, denominator: 3),
                                           y: ExactNumber(numerator: 2, denominator: 3))
    #expect(try ExactPlanarRelations.intersection(a, b) == .point(expected))
    #expect(try ExactPlanarRelations.intersection(
        ExactPlanarLine(point(2, 2), point(0, 0)),
        ExactPlanarLine(point(2, 0), point(0, 1))) == .point(expected))
    #expect(try ExactPlanarRelations.intersection(segment(0, 0, 2, 2), segment(0, 1, 2, 0)) == .point(expected))
    #expect(try ExactPlanarRelations.intersection(segment(2, 0, 0, 1), segment(2, 2, 0, 0)) == .point(expected))
    #expect(try ExactPlanarRelations.intersection(segment(0, 2, 4, 2), segment(1, 0, 1, 4)) == .point(point(1, 2)))
}

@Test func exactIntersectionClassifications() throws {
    let horizontal = try segment(0, 0, 2, 0)
    let outside = try segment(3, -1, 3, 1)
    #expect(try ExactPlanarRelations.intersection(horizontal.line, outside.line) == .point(point(3, 0)))
    #expect(try ExactPlanarRelations.intersection(horizontal, outside) == .disjoint)
    #expect(try ExactPlanarRelations.intersection(horizontal.line, segment(0, 1, 2, 1).line) == .parallel)
    #expect(try ExactPlanarRelations.intersection(horizontal.line, segment(3, 0, 4, 0).line) == .nonUnique)
    #expect(try ExactPlanarRelations.intersection(horizontal, segment(4, 0, 2, 0)) == .point(point(2, 0)))
    #expect(try ExactPlanarRelations.intersection(horizontal, segment(3, 0, 1, 0)) == .nonUnique)
    #expect(try ExactPlanarRelations.intersection(horizontal, segment(3, 0, 4, 0)) == .disjoint)
    #expect(try ExactPlanarRelations.intersection(horizontal, segment(1, 0, 1, 1)) == .point(point(1, 0)))
}

@Test func exactIntersectionLimitsAndDegeneracy() throws {
    let edge = try point(Int64.min, 0)
    #expect(throws: ExactPlanarError.repeatedPoints) { try ExactPlanarLine(edge, edge) }
    #expect(throws: ExactPlanarError.repeatedPoints) { try ExactPlanarSegment(edge, edge) }
    let huge = try segment(Int64.min, 0, Int64.max, 0)
    let vertical = try segment(0, -1, 0, 1)
    #expect(throws: ExactPlanarError.arithmeticLimit) { try ExactPlanarRelations.intersection(huge, vertical) }
    #expect(throws: ExactPlanarError.arithmeticLimit) { try ExactPlanarRelations.intersection(huge.line, vertical.line) }

    // The determinant is Int64.min; its ratio with itself normalizes exactly.
    let axis = try ExactPlanarLine(point(0, 0), point(1, 0))
    let minDirection = try ExactPlanarLine(point(1, 0), point(1, Int64.min))
    #expect(try ExactPlanarRelations.intersection(axis, minDirection) == .point(point(1, 0)))

    // The supporting-line predicates fit, but the positive denominator 2^63
    // needed for the unique rational point does not fit ExactNumber.
    let offset = try ExactPlanarLine(point(0, 1), point(1, Int64.min + 1))
    #expect(throws: ExactPlanarError.arithmeticLimit) { try ExactPlanarRelations.intersection(axis, offset) }

    // The relation predicate succeeds, but the intersection numerator overflows.
    let farVertical = try ExactPlanarLine(point(Int64.max, -1), point(Int64.max, 1))
    #expect(try ExactPlanarRelations.lines(axis, farVertical) == .intersecting)
    #expect(throws: ExactPlanarError.arithmeticLimit) { try ExactPlanarRelations.intersection(axis, farVertical) }
}
