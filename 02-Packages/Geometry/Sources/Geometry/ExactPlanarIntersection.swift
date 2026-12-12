/// A value-only result in the Cartesian frame supplied by the caller.
/// This is a narrow, draft computation entry, not a persistent Geometry object.
public enum GeometryExactPlanarIntersection: Equatable, Sendable {
    case point(FreePointDefinition)
    case parallel
    case disjoint
    case nonUnique
}

public enum GeometryExactPlanarIntersectionError: Error, Equatable, Sendable {
    case repeatedPoints
    case arithmeticLimit
    case inconsistentPredicates
}

/// Computes exact intersections of two lines or two closed segments. The caller
/// must supply all four points in the same two-dimensional Cartesian frame.
/// Arithmetic is bounded; representable answers can still exceed intermediate limits.
public enum GeometryExactPlanarIntersections {
    public static func lines(
        firstStart: FreePointDefinition, firstEnd: FreePointDefinition,
        secondStart: FreePointDefinition, secondEnd: FreePointDefinition
    ) throws -> GeometryExactPlanarIntersection {
        do {
            let first = try ExactPlanarLine(firstStart, firstEnd)
            let second = try ExactPlanarLine(secondStart, secondEnd)
            return convert(try ExactPlanarRelations.intersection(first, second))
        } catch let error as ExactPlanarError {
            throw convert(error)
        }
    }

    public static func segments(
        firstStart: FreePointDefinition, firstEnd: FreePointDefinition,
        secondStart: FreePointDefinition, secondEnd: FreePointDefinition
    ) throws -> GeometryExactPlanarIntersection {
        do {
            let first = try ExactPlanarSegment(firstStart, firstEnd)
            let second = try ExactPlanarSegment(secondStart, secondEnd)
            return convert(try ExactPlanarRelations.intersection(first, second))
        } catch let error as ExactPlanarError {
            throw convert(error)
        }
    }

    private static func convert(_ result: ExactPlanarIntersection) -> GeometryExactPlanarIntersection {
        switch result {
        case .point(let point): return .point(point)
        case .parallel: return .parallel
        case .disjoint: return .disjoint
        case .nonUnique: return .nonUnique
        }
    }

    private static func convert(_ error: ExactPlanarError) -> GeometryExactPlanarIntersectionError {
        switch error {
        case .repeatedPoints: return .repeatedPoints
        case .arithmeticLimit: return .arithmeticLimit
        case .inconsistentPredicates: return .inconsistentPredicates
        }
    }
}
