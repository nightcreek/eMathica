import Geometry

/// An explicit caller assertion: all four exact point values use one 2D Cartesian
/// mathematical frame. This value does not verify identity, transform coordinates,
/// resolve document objects, or establish freshness of the caller's snapshot.
public struct PlaneSameSpaceExactIntersectionRequest: Sendable {
    public enum Primitive: Sendable {
        case lines
        case closedSegments
    }

    public let primitive: Primitive
    public let firstStart: FreePointDefinition
    public let firstEnd: FreePointDefinition
    public let secondStart: FreePointDefinition
    public let secondEnd: FreePointDefinition

    public init(
        assumingSameCartesianSpace primitive: Primitive,
        firstStart: FreePointDefinition, firstEnd: FreePointDefinition,
        secondStart: FreePointDefinition, secondEnd: FreePointDefinition
    ) {
        self.primitive = primitive
        self.firstStart = firstStart
        self.firstEnd = firstEnd
        self.secondStart = secondStart
        self.secondEnd = secondEnd
    }
}

/// Plane use-case route; Geometry owns the calculation and diagnostics.
public enum PlaneExactIntersection {
    public static func evaluate(
        _ request: PlaneSameSpaceExactIntersectionRequest
    ) throws -> GeometryExactPlanarIntersection {
        switch request.primitive {
        case .lines:
            return try GeometryExactPlanarIntersections.lines(
                firstStart: request.firstStart, firstEnd: request.firstEnd,
                secondStart: request.secondStart, secondEnd: request.secondEnd
            )
        case .closedSegments:
            return try GeometryExactPlanarIntersections.segments(
                firstStart: request.firstStart, firstEnd: request.firstEnd,
                secondStart: request.secondStart, secondEnd: request.secondEnd
            )
        }
    }
}
