import MathSemantics

// Internal, value-only calculations in one Cartesian coordinate frame. These
// values have no object identity or persistent references.
enum ExactPlanarError: Error, Equatable {
    case repeatedPoints
    case arithmeticLimit
    case inconsistentPredicates
}

struct ExactPlanarLine {
    let first: FreePointDefinition
    let second: FreePointDefinition

    init(_ first: FreePointDefinition, _ second: FreePointDefinition) throws {
        guard first != second else { throw ExactPlanarError.repeatedPoints }
        self.first = first
        self.second = second
    }
}

struct ExactPlanarSegment {
    let line: ExactPlanarLine

    init(_ first: FreePointDefinition, _ second: FreePointDefinition) throws {
        line = try ExactPlanarLine(first, second)
    }
}

enum ExactLineRelation: Equatable {
    case intersecting, parallel, coincident
}

enum ExactSegmentRelation: Equatable {
    case crossing, touching, overlapping, disjoint
}

// A non-unique intersection is an entire coincident line or a nonzero segment.
enum ExactPlanarIntersection: Equatable {
    case point(FreePointDefinition)
    case parallel
    case disjoint
    case nonUnique
}

enum ExactPlanarRelations {
    static func intersection(_ a: ExactPlanarLine, _ b: ExactPlanarLine) throws -> ExactPlanarIntersection {
        switch try lines(a, b) {
        case .parallel: return .parallel
        case .coincident: return .nonUnique
        case .intersecting: return .point(try intersectionPoint(a, b))
        }
    }

    static func intersection(_ a: ExactPlanarSegment, _ b: ExactPlanarSegment) throws -> ExactPlanarIntersection {
        switch try segments(a, b) {
        case .disjoint: return .disjoint
        case .overlapping: return .nonUnique
        case .crossing: return .point(try intersectionPoint(a.line, b.line))
        case .touching:
            // A single-point contact of closed, nondegenerate segments is an endpoint.
            for candidate in [a.line.first, a.line.second] {
                if try orientation(b.line.first, b.line.second, candidate) == 0 &&
                    onSegment(candidate, b.line.first, b.line.second) { return .point(candidate) }
            }
            for candidate in [b.line.first, b.line.second] {
                if try orientation(a.line.first, a.line.second, candidate) == 0 &&
                    onSegment(candidate, a.line.first, a.line.second) { return .point(candidate) }
            }
            // Unreachable if the predicates agree; never invent an intersection.
            throw ExactPlanarError.inconsistentPredicates
        }
    }

    // p + t(q-p), t = cross(r-p,s-r) / cross(q-p,s-r).
    // Called only after predicates establish that the supporting lines intersect uniquely.
    private static func intersectionPoint(_ a: ExactPlanarLine, _ b: ExactPlanarLine) throws -> FreePointDefinition {
        let dx = try difference(a.second.x, a.first.x)
        let dy = try difference(a.second.y, a.first.y)
        let ex = try difference(b.second.x, b.first.x)
        let ey = try difference(b.second.y, b.first.y)
        let rx = try difference(b.first.x, a.first.x)
        let ry = try difference(b.first.y, a.first.y)
        let t = try quotient(cross(rx, ry, ex, ey), cross(dx, dy, ex, ey))
        return try FreePointDefinition(x: sum(a.first.x, product(t, dx)),
                                   y: sum(a.first.y, product(t, dy)))
    }

    static func lines(_ a: ExactPlanarLine, _ b: ExactPlanarLine) throws -> ExactLineRelation {
        let directionCross = try cross(
            difference(a.second.x, a.first.x), difference(a.second.y, a.first.y),
            difference(b.second.x, b.first.x), difference(b.second.y, b.first.y)
        )
        if directionCross.numerator != 0 { return .intersecting }
        return try orientation(a.first, a.second, b.first) == 0 ? .coincident : .parallel
    }

    static func segments(_ a: ExactPlanarSegment, _ b: ExactPlanarSegment) throws -> ExactSegmentRelation {
        let p = a.line.first, q = a.line.second
        let r = b.line.first, s = b.line.second
        let o1 = try orientation(p, q, r)
        let o2 = try orientation(p, q, s)
        let o3 = try orientation(r, s, p)
        let o4 = try orientation(r, s, q)

        if o1 == 0 && o2 == 0 && o3 == 0 && o4 == 0 {
            // A nondegenerate segment has a nonconstant x or y coordinate.
            let useX = p.x != q.x
            let a0 = useX ? p.x : p.y, a1 = useX ? q.x : q.y
            let b0 = useX ? r.x : r.y, b1 = useX ? s.x : s.y
            let (loA, hiA) = try ordered(a0, a1)
            let (loB, hiB) = try ordered(b0, b1)
            let lower = try compare(loA, loB) >= 0 ? loA : loB
            let upper = try compare(hiA, hiB) <= 0 ? hiA : hiB
            switch try compare(lower, upper) {
            case ..<0: return .overlapping
            case 0: return .touching
            default: return .disjoint
            }
        }
        if o1 * o2 < 0 && o3 * o4 < 0 { return .crossing }
        if try (o1 == 0 && onSegment(r, p, q)) ||
            (o2 == 0 && onSegment(s, p, q)) ||
            (o3 == 0 && onSegment(p, r, s)) ||
            (o4 == 0 && onSegment(q, r, s)) { return .touching }
        return .disjoint
    }

    private static func orientation(_ p: FreePointDefinition, _ q: FreePointDefinition, _ r: FreePointDefinition) throws -> Int {
        let value = try cross(difference(q.x, p.x), difference(q.y, p.y),
                              difference(r.x, p.x), difference(r.y, p.y))
        return value.numerator == 0 ? 0 : (value.numerator < 0 ? -1 : 1)
    }

    private static func onSegment(_ p: FreePointDefinition, _ a: FreePointDefinition, _ b: FreePointDefinition) throws -> Bool {
        let (minX, maxX) = try ordered(a.x, b.x)
        let (minY, maxY) = try ordered(a.y, b.y)
        return try compare(p.x, minX) >= 0 && compare(p.x, maxX) <= 0 &&
            compare(p.y, minY) >= 0 && compare(p.y, maxY) <= 0
    }

    private static func ordered(_ a: ExactNumber, _ b: ExactNumber) throws -> (ExactNumber, ExactNumber) {
        try compare(a, b) <= 0 ? (a, b) : (b, a)
    }

    private static func compare(_ a: ExactNumber, _ b: ExactNumber) throws -> Int {
        if a == b { return 0 }
        let left = try multiply(a.numerator, b.denominator)
        let right = try multiply(b.numerator, a.denominator)
        return left < right ? -1 : 1
    }

    private static func cross(_ ax: ExactNumber, _ ay: ExactNumber, _ bx: ExactNumber, _ by: ExactNumber) throws -> ExactNumber {
        try difference(product(ax, by), product(ay, bx))
    }

    private static func product(_ a: ExactNumber, _ b: ExactNumber) throws -> ExactNumber {
        try rational(multiply(a.numerator, b.numerator), multiply(a.denominator, b.denominator))
    }

    private static func quotient(_ a: ExactNumber, _ b: ExactNumber) throws -> ExactNumber {
        guard b.numerator != 0 else { throw ExactPlanarError.arithmeticLimit }
        return try rational(multiply(a.numerator, b.denominator), multiply(a.denominator, b.numerator))
    }

    private static func sum(_ a: ExactNumber, _ b: ExactNumber) throws -> ExactNumber {
        let left = try multiply(a.numerator, b.denominator)
        let right = try multiply(b.numerator, a.denominator)
        let (numerator, overflow) = left.addingReportingOverflow(right)
        guard !overflow else { throw ExactPlanarError.arithmeticLimit }
        return try rational(numerator, multiply(a.denominator, b.denominator))
    }

    private static func difference(_ a: ExactNumber, _ b: ExactNumber) throws -> ExactNumber {
        let left = try multiply(a.numerator, b.denominator)
        let right = try multiply(b.numerator, a.denominator)
        let (numerator, overflow) = left.subtractingReportingOverflow(right)
        guard !overflow else { throw ExactPlanarError.arithmeticLimit }
        return try rational(numerator, multiply(a.denominator, b.denominator))
    }

    private static func multiply(_ a: Int64, _ b: Int64) throws -> Int64 {
        let (result, overflow) = a.multipliedReportingOverflow(by: b)
        guard !overflow else { throw ExactPlanarError.arithmeticLimit }
        return result
    }

    private static func rational(_ numerator: Int64, _ denominator: Int64) throws -> ExactNumber {
        do { return try ExactNumber(numerator: numerator, denominator: denominator) }
        catch { throw ExactPlanarError.arithmeticLimit }
    }
}
