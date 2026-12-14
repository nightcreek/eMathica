// RegionSlice.swift
import Geometry
import MathSemantics

enum CoordinateSpace: Hashable, Sendable {
    case math(String)
    case viewport
    var isMath: Bool { if case .math = self { true } else { false } }
}

enum Boundary: Hashable, Sendable { case open, closed }
enum Membership: Equatable, Sendable { case within, outside, unknown }

struct Point2D: Hashable, Sendable {
    let x: ExactNumber
    let y: ExactNumber
    let space: CoordinateSpace
}

struct Disk2D: Hashable, Sendable {
    let centerX: ExactNumber, centerY: ExactNumber, radiusSquared: ExactNumber
    let boundary: Boundary, space: CoordinateSpace, source: String
}

enum GeometryDiskProjectionError: Error, Equatable, Sendable {
    case notMathSpace, inexactConstruction, radiusOutsideArithmeticBudget
}

/// A read-only region input from a fixed Geometry content snapshot.
/// This does not alter the constructed circle or establish a persisted live link.
struct GeometryDiskProjection<Key: Hashable & Codable & Sendable>: Sendable {
    let circleID: Key
    let disk: Disk2D

    init(circleID: Key, geometry: GeometryContent<Key>, boundary: Boundary, space: CoordinateSpace) throws {
        guard space.isMath else { throw GeometryDiskProjectionError.notMathSpace }
        let resolved = try geometry.resolvedCircle(circleID)
        guard let center = resolved.center.exactDefinition, resolved.through.exactDefinition != nil else {
            throw GeometryDiskProjectionError.inexactConstruction
        }
        let squared: ExactNumber
        switch try geometry.evaluateCircle(circleID).state {
        case .degenerateZeroRadius:
            squared = try ExactNumber(numerator: 0)
        case .regularCircle(.unary(.squareRoot, .number(let radicand))):
            squared = radicand
        case .regularCircle(.number(let radius)):
            guard let exact = Rational(radius), let result = exact.mul(exact)?.exact else {
                throw GeometryDiskProjectionError.radiusOutsideArithmeticBudget
            }
            squared = result
        case .regularCircle:
            throw GeometryDiskProjectionError.radiusOutsideArithmeticBudget
        default:
            throw GeometryDiskProjectionError.inexactConstruction
        }
        self.circleID = resolved.circle.id
        self.disk = Disk2D(centerX: center.x, centerY: center.y, radiusSquared: squared,
                           boundary: boundary, space: space, source: resolved.circle.label)
    }
}

struct HalfPlane2D: Hashable, Sendable {
    let a: ExactNumber, b: ExactNumber, c: ExactNumber
    let boundary: Boundary, space: CoordinateSpace, source: String
}

indirect enum Region2D: Hashable, Sendable {
    case disk(Disk2D)
    case halfPlane(HalfPlane2D)
    case intersection(Region2D, Region2D)

    static func firstSlice(
        diskBoundary: Boundary = .open,
        halfPlaneBoundary: Boundary = .open,
        space: CoordinateSpace = .math("plane"),
        source: String = "A∩B"
    ) throws -> Region2D {
        let zero = try ExactNumber(numerator: 0)
        let one = try ExactNumber(numerator: 1)
        let disk = Disk2D(centerX: zero, centerY: zero, radiusSquared: one,
                          boundary: diskBoundary, space: space, source: "\(source).A")
        let half = HalfPlane2D(a: one, b: zero, c: zero,
                               boundary: halfPlaneBoundary, space: space, source: "\(source).B")
        return .intersection(.disk(disk), .halfPlane(half))
    }

    func contains(_ point: Point2D) -> Membership {
        guard let space = consistentMathSpace, point.space == space else { return .unknown }
        return evaluate(point)
    }

    private var consistentMathSpace: CoordinateSpace? {
        switch self {
        case .disk(let d): d.space.isMath ? d.space : nil
        case .halfPlane(let h): h.space.isMath ? h.space : nil
        case .intersection(let l, let r):
            if let ls = l.consistentMathSpace, let rs = r.consistentMathSpace, ls == rs { ls } else { nil }
        }
    }

    private func evaluate(_ p: Point2D) -> Membership {
        switch self {
        case .disk(let d):
            guard let px = Rational(p.x), let py = Rational(p.y),
                  let cx = Rational(d.centerX), let cy = Rational(d.centerY),
                  let r2 = Rational(d.radiusSquared), r2.cmp(.zero) >= 0,
                  let dx = px.sub(cx), let dy = py.sub(cy),
                  let dx2 = dx.mul(dx), let dy2 = dy.mul(dy),
                  let d2 = dx2.add(dy2) else { return .unknown }
            return compare(d2, to: r2, boundary: d.boundary)
        case .halfPlane(let h):
            guard let px = Rational(p.x), let py = Rational(p.y),
                  let a = Rational(h.a), let b = Rational(h.b), let c = Rational(h.c),
                  !(a.n == 0 && b.n == 0),
                  let ax = a.mul(px), let by = b.mul(py),
                  let lhs = ax.add(by) else { return .unknown }
            return compare(lhs, to: c, boundary: h.boundary)
        case .intersection(let l, let r):
            let lv = l.evaluate(p), rv = r.evaluate(p)
            if lv == .outside || rv == .outside { return .outside }
            return (lv == .within && rv == .within) ? .within : .unknown
        }
    }

    private func compare(_ lhs: Rational, to rhs: Rational, boundary: Boundary) -> Membership {
        let ord = lhs.cmp(rhs)
        if ord < 0 { return .within }
        if ord > 0 { return .outside }
        return boundary == .closed ? .within : .outside
    }
}

private struct Rational {
    let n: Int64, d: Int64
    static let zero = Rational(n: 0, d: 1)

    init?(_ exact: ExactNumber) {
        guard let r = Self.make(exact.numerator, exact.denominator) else { return nil }
        self = r
    }
    private init(n: Int64, d: Int64) { self.n = n; self.d = d }

    static func make(_ num: Int64, _ den: Int64) -> Rational? {
        guard den != 0 else { return nil }
        var n = num, d = den
        if d < 0 {
            let (nn, o1) = Int64(0).subtractingReportingOverflow(n)
            let (nd, o2) = Int64(0).subtractingReportingOverflow(d)
            guard !o1, !o2 else { return nil }
            n = nn; d = nd
        }
        if n == 0 { return .zero }
        let g = gcd(n.magnitude, d.magnitude)
        let (rn, o1) = n.dividedReportingOverflow(by: Int64(g))
        let (rd, o2) = d.dividedReportingOverflow(by: Int64(g))
        guard !o1, !o2 else { return nil }
        return Rational(n: rn, d: rd)
    }

    private static func gcd(_ a: UInt64, _ b: UInt64) -> UInt64 {
        var x = a, y = b
        while y != 0 { (x, y) = (y, x % y) }
        return x
    }

    func add(_ other: Rational) -> Rational? {
        let g = Int64(Self.gcd(d.magnitude, other.d.magnitude))
        let d1 = d / g, d2 = other.d / g
        let (t1, o1) = n.multipliedReportingOverflow(by: d2)
        let (t2, o2) = other.n.multipliedReportingOverflow(by: d1)
        let (sn, o3) = t1.addingReportingOverflow(t2)
        let (sd, o4) = d.multipliedReportingOverflow(by: d2)
        guard !o1, !o2, !o3, !o4 else { return nil }
        return Self.make(sn, sd)
    }

    func sub(_ other: Rational) -> Rational? {
        let (neg, ov) = Int64(0).subtractingReportingOverflow(other.n)
        guard !ov else { return nil }
        return add(Rational(n: neg, d: other.d))
    }

    func mul(_ other: Rational) -> Rational? {
        let g1 = Int64(Self.gcd(n.magnitude, other.d.magnitude))
        let g2 = Int64(Self.gcd(other.n.magnitude, d.magnitude))
        let (rn, o1) = (n / g1).multipliedReportingOverflow(by: other.n / g2)
        let (rd, o2) = (d / g2).multipliedReportingOverflow(by: other.d / g1)
        guard !o1, !o2 else { return nil }
        return Self.make(rn, rd)
    }

    func cmp(_ other: Rational) -> Int {
        let p1 = n.multipliedFullWidth(by: other.d)
        let p2 = other.n.multipliedFullWidth(by: d)
        if p1.high != p2.high { return p1.high < p2.high ? -1 : 1 }
        if p1.low != p2.low { return p1.low < p2.low ? -1 : 1 }
        return 0
    }
}

// Standalone disk/half-plane clip; exact result, no viewport or tessellation.
struct ArcChordClip: Hashable, Sendable {
    let disk: Disk2D
    let halfPlane: HalfPlane2D
    let foot: Point2D
    let direction: Point2D
    let radicand: ExactNumber
    // Endpoints are foot ± direction * √radicand. The arc is the portion
    // facing the included half-plane. Relative interiors may differ.
    var arcBoundary: Boundary { disk.boundary }
    var chordBoundary: Boundary { halfPlane.boundary }
    var endpointsIncluded: Bool { disk.boundary == .closed && halfPlane.boundary == .closed }
}

enum DiskClipResult: Hashable, Sendable {
    case unsupported, unknown, empty
    case point(Point2D)
    case full(Disk2D)
    case fullExcept(Disk2D, Point2D)
    case arcChord(ArcChordClip)
}

extension Region2D {
    func analyticDiskClip() -> DiskClipResult {
        guard case let .intersection(l,r) = self else { return .unsupported }
        let disk: Disk2D
        let wall: HalfPlane2D
        switch (l,r) {
        case (.disk(let d), .halfPlane(let h)), (.halfPlane(let h), .disk(let d)):
            disk = d; wall = h
        default: return .unsupported
        }
        guard disk.space.isMath, disk.space == wall.space else { return .unknown }
        guard let x = Rational(disk.centerX), let y = Rational(disk.centerY),
              let radius2 = Rational(disk.radiusSquared), radius2.n >= 0,
              let a = Rational(wall.a), let b = Rational(wall.b), let c = Rational(wall.c),
              a.n != 0 || b.n != 0,
              let ax = a.mul(x), let by = b.mul(y),
              let dot = ax.add(by), let d = c.sub(dot) else { return .unknown }
        let center = Point2D(x: disk.centerX, y: disk.centerY, space: disk.space)
        if radius2.n == 0 {
            if disk.boundary == .open || d.n < 0 || (d.n == 0 && wall.boundary == .open) { return .empty }
            return .point(center)
        }
        guard let aa = a.mul(a), let bb = b.mul(b), let norm2 = aa.add(bb),
              let r2n = radius2.mul(norm2), let dd = d.mul(d) else { return .unknown }
        let kind = dd.cmp(r2n)
        if kind > 0 { return d.n > 0 ? .full(disk) : .empty }
        if kind == 0 {
            if d.n > 0 && (wall.boundary == .closed || disk.boundary == .open) { return .full(disk) }
            if d.n < 0 && (wall.boundary == .open || disk.boundary == .open) { return .empty }
        }

        guard let reciprocal = Rational.make(norm2.d,norm2.n), let k = d.mul(reciprocal),
              let kx = a.mul(k), let ky = b.mul(k),
              let fx = x.add(kx)?.exact, let fy = y.add(ky)?.exact else { return .unknown }
        let foot = Point2D(x: fx,y: fy,space: disk.space)
        if kind == 0 { return d.n > 0 ? .fullExcept(disk,foot) : .point(foot) }
        guard let vx = Rational.zero.sub(b)?.exact,
              let q = r2n.sub(dd)?.mul(reciprocal)?.mul(reciprocal)?.exact else { return .unknown }
        let direction = Point2D(x:vx,y:wall.a,space:disk.space)
        return .arcChord(ArcChordClip(disk:disk,halfPlane:wall,foot:foot,direction:direction,radicand:q))
    }
}

private extension Rational {
    var exact: ExactNumber? { try? ExactNumber(numerator: n, denominator: d) }
}

// Strict secant arrangement. Other disk clip topology still uses analyticDiskClip.
enum FaceBoolean: CaseIterable, Hashable, Sendable {
    case intersection, union, difference
    func accepts(_ disk: Bool, _ wall: Bool) -> Bool {
        switch self {
        case .intersection: disk && wall
        case .union: disk || wall
        case .difference: disk && !wall
        }
    }
}

struct DiskLineFaces: Sendable {
    struct Face: Sendable {
        enum Role: CaseIterable, Hashable, Sendable {
            case diskLeft, diskRight, outsideLeft, outsideRight
        }
        let role: Role
        let witness: Point2D
        let inDisk: Bool
        let inWall: Bool
    }

    enum Edge: CaseIterable, Hashable, Sendable {
        case acceptedArc, rejectedArc, chord, negativeRay, positiveRay
    }

    let split: ArcChordClip
    let faces: [Face]
    var witnessCount: Int { faces.count }
    func selected(_ op: FaceBoolean) -> [Face.Role] {
        faces.filter { op.accepts($0.inDisk,$0.inWall) }.map(\.role)
    }
    func includes(_ edge: Edge, for op: FaceBoolean) -> Bool {
        let dc = split.disk.boundary == .closed
        let wc = split.halfPlane.boundary == .closed
        switch edge {
        case .acceptedArc: return op.accepts(dc,true)
        case .rejectedArc: return op.accepts(dc,false)
        case .chord: return op.accepts(true,wc)
        case .negativeRay, .positiveRay: return op.accepts(false,wc)
        }
    }
    func includesVertices(for op: FaceBoolean) -> Bool {
        op.accepts(split.disk.boundary == .closed, split.halfPlane.boundary == .closed)
    }
}

extension Region2D {
    func classifyDiskLineFaces() -> DiskLineFaces? {
        guard case let .arcChord(split) = analyticDiskClip() else { return nil }
        return Self.classifyDiskLineFaces(split)
    }

    fileprivate static func classifyDiskLineFaces(_ split: ArcChordClip) -> DiskLineFaces? {
        guard let a = Rational(split.halfPlane.a), let b = Rational(split.halfPlane.b),
              let fX = Rational(split.foot.x), let fY = Rational(split.foot.y),
              let c = Rational(split.halfPlane.c), let q = Rational(split.radicand),
              let x = Rational(split.disk.centerX), let y = Rational(split.disk.centerY),
              let r2 = Rational(split.disk.radiusSquared),
              let aa = a.mul(a), let bb = b.mul(b), let n = aa.add(bb),
              let inv = Rational.make(n.d,n.n),
              let ax = a.mul(x), let by = b.mul(y), let dot = ax.add(by),
              let k = c.sub(dot)?.mul(inv),
              let absK = k.n < 0 ? Rational.zero.sub(k) : k,
              let one = Rational.make(1,1), let two = Rational.make(2,1),
              let marginDen = absK.mul(two)?.add(one)?.mul(two),
              let invMargin = Rational.make(marginDen.d,marginDen.n),
              let cap = q.mul(invMargin),
              let half = Rational.make(1,2),
              let radiusAtNormal = r2.mul(inv),
              let far = one.add(absK)?.add(radiusAtNormal) else { return nil }

        // Since |C − foot| = |k|*|normal|, each near witness stays in the
        // disk if 2*|k|*step + step² < q. The far step safely exceeds
        // |k| + sqrt(radius²/n). No scan or numerical root is used.
        let near = cap.cmp(half) < 0 ? cap : half
        let planned: [(DiskLineFaces.Face.Role, Rational, Bool, Bool)] = [
            (.diskLeft,near,true,true), (.diskRight,near,true,false),
            (.outsideLeft,far,false,true), (.outsideRight,far,false,false)
        ]
        let diskValue = Region2D.disk(split.disk)
        let wallValue = Region2D.halfPlane(split.halfPlane)
        var faces: [DiskLineFaces.Face] = []
        for (role,step,inDisk,inWall) in planned {
            guard let signed = inWall ? Rational.zero.sub(step) : step,
                  let dx = a.mul(signed), let dy = b.mul(signed),
                  let px = fX.add(dx)?.exact, let py = fY.add(dy)?.exact else { return nil }
            let witness = Point2D(x:px,y:py,space:split.disk.space)
            let atDisk = diskValue.contains(witness), atWall = wallValue.contains(witness)
            guard atDisk == (inDisk ? .within : .outside),
                  atWall == (inWall ? .within : .outside) else { return nil }
            faces.append(.init(role:role,witness:witness,inDisk:atDisk == .within,inWall:atWall == .within))
        }
        return DiskLineFaces(split:split,faces:faces)
    }
}

enum ParameterValue: Sendable {
    case fixed(ExactNumber), variable(String)
    var name: String? {
        if case .variable(let name) = self { return name }
        return nil
    }
    func resolve(_ bindings: [String:ExactNumber]) -> ExactNumber? {
        switch self {
        case .fixed(let value): value
        case .variable(let name): bindings[name]
        }
    }
}

struct ParameterizedDiskLine: Sendable {
    let centerX: ParameterValue
    let centerY: ParameterValue
    let radius: ParameterValue
    let lineA: ParameterValue
    let lineB: ParameterValue
    let threshold: ParameterValue
    var diskBoundary: Boundary = .open
    var wallBoundary: Boundary = .open
    var space: CoordinateSpace = .math("plane")

    enum Result: Sendable {
        case invalidName(String), unbound([String])
        case invalidRadius, invalidNormal, unknown
        case ready(DiskClipResult, DiskLineFaces?)
    }

    func evaluate(_ bindings: [String:ExactNumber]) -> Result {
        let parameters = Set([centerX,centerY,radius,lineA,lineB,threshold].compactMap(\.name)).sorted()
        if let bad = parameters.first(where:{ $0.isEmpty || $0 == "x" || $0 == "y" }) {
            return .invalidName(bad)
        }
        let missing = parameters.filter { bindings[$0] == nil }
        if !missing.isEmpty { return .unbound(missing) }
        guard let cx = centerX.resolve(bindings), let cy = centerY.resolve(bindings),
              let r = radius.resolve(bindings).flatMap(Rational.init),
              let a = lineA.resolve(bindings), let b = lineB.resolve(bindings),
              let c = threshold.resolve(bindings) else { return .unknown }
        guard r.n >= 0 else { return .invalidRadius }
        guard a.numerator != 0 || b.numerator != 0 else { return .invalidNormal }
        guard let r2 = r.mul(r)?.exact else { return .unknown }

        let d = Region2D.disk(Disk2D(centerX:cx,centerY:cy,radiusSquared:r2,
                                     boundary:diskBoundary,space:space,source:"parameterized.disk"))
        let h = Region2D.halfPlane(HalfPlane2D(a:a,b:b,c:c,boundary:wallBoundary,
                                               space:space,source:"parameterized.wall"))
        let region = Region2D.intersection(d,h)
        let clip = region.analyticDiskClip()
        switch clip {
        case .unknown, .unsupported: return .unknown
        case .arcChord(let split):
            guard let faces = Region2D.classifyDiskLineFaces(split) else { return .unknown }
            return .ready(clip,faces)
        default: return .ready(clip,nil)
        }
    }
}

/// A pair of opposite axis half-planes. Exact boundary membership is separate
/// from the display rectangle and its viewport-clipped reference lines.
struct PlaneAxisStrip: Sendable {
    enum Axis: Sendable { case x, y }
    let axis: Axis
    let lower: ExactNumber
    let upper: ExactNumber
    let lowerBoundary: Boundary
    let upperBoundary: Boundary
    let order: Int

    init?(_ first: HalfPlane2D, _ second: HalfPlane2D) {
        guard first.space == second.space, first.space.isMath else { return nil }
        func edge(_ wall: HalfPlane2D) -> (Axis, isLower: Bool, Rational, Boundary)? {
            let axis: Axis, coefficient: ExactNumber
            if wall.b.numerator == 0 { axis = .x; coefficient = wall.a }
            else if wall.a.numerator == 0 { axis = .y; coefficient = wall.b }
            else { return nil }
            guard let k = Rational(coefficient), let inverse = Rational.make(k.d,k.n),
                  let value = Rational(wall.c)?.mul(inverse) else { return nil }
            return (axis, k.n < 0, value, wall.boundary)
        }
        guard let a = edge(first), let b = edge(second), a.0 == b.0, a.isLower != b.isLower else { return nil }
        let lo = a.isLower ? a : b, hi = a.isLower ? b : a
        guard let lower = lo.2.exact, let upper = hi.2.exact else { return nil }
        axis = lo.0
        self.lower = lower
        self.upper = upper
        lowerBoundary = lo.3
        upperBoundary = hi.3
        order = lo.2.cmp(hi.2)
    }

    var isEmpty: Bool { order > 0 || (order == 0 && (lowerBoundary == .open || upperBoundary == .open)) }

    func contains(_ coordinate: ExactNumber) -> Membership {
        guard !isEmpty else { return .outside }
        guard let v = Rational(coordinate), let lo = Rational(lower), let hi = Rational(upper) else { return .unknown }
        let l = v.cmp(lo), u = v.cmp(hi)
        guard l >= 0, u <= 0, l != 0 || lowerBoundary == .closed, u != 0 || upperBoundary == .closed else {
            return .outside
        }
        return .within
    }
}

// A workspace region is derived from MathSemantics Condition, not from the
// textual test-input parser or from an ordinary curve approximation.
package struct PlaneWorkspaceRegion: Sendable {
    let drawing:RegionLabFormula
    private static let space=CoordinateSpace.math("plane")
    private struct Affine {
        var a:Rational,b:Rational,c:Rational
        var isScalar:Bool { a.n==0 && b.n==0 }
        func scaled(_ k:Rational)->Affine? {
            guard let x=a.mul(k),let y=b.mul(k),let z=c.mul(k) else { return nil }
            return .init(a:x,b:y,c:z)
        }
        func adding(_ v:Affine)->Affine? {
            guard let x=a.add(v.a),let y=b.add(v.b),let z=c.add(v.c) else { return nil }
            return .init(a:x,b:y,c:z)
        }
    }
    private static func affine(_ e:Expr,depth:Int=0)->Affine? {
        guard depth<24,let one=Rational.make(1,1),let minus=Rational.make(-1,1) else { return nil }
        switch e {
        case .number(let n):
            guard let v=Rational(n) else { return nil }
            return .init(a:.zero,b:.zero,c:v)
        case .symbol(let s) where s.name=="x": return .init(a:one,b:.zero,c:.zero)
        case .symbol(let s) where s.name=="y": return .init(a:.zero,b:one,c:.zero)
        case .unary(let op,let e):
            guard let sub=affine(e,depth:depth+1) else { return nil }
            switch op { case .positive:return sub;case .negate:return sub.scaled(minus);default:return nil }
        case .binary(let op,let l,let r):
            guard let x=affine(l,depth:depth+1),let y=affine(r,depth:depth+1) else { return nil }
            switch op {
            case .add: return x.adding(y)
            case .subtract: return y.scaled(minus).flatMap(x.adding)
            case .multiply:
                if x.isScalar { return y.scaled(x.c) }
                if y.isScalar { return x.scaled(y.c) }
                return nil
            case .divide:
                guard y.isScalar,let inverse=Rational.make(y.c.d,y.c.n) else { return nil }
                return x.scaled(inverse)
            default: return nil
            }
        default: return nil
        }
    }
    private static func comparison(_ condition:Condition)->(Expr,Expr,Boundary)? {
        guard case let .comparison(relation,lhs,rhs)=condition else { return nil }
        switch relation {
        case .lessThan: return (lhs,rhs,.open)
        case .lessThanOrEqual: return (lhs,rhs,.closed)
        case .greaterThan: return (rhs,lhs,.open)
        case .greaterThanOrEqual: return (rhs,lhs,.closed)
        default:return nil
        }
    }
    private static func power(_ expression:Expr)->(Expr,Expr)? {
        guard case let .binary(.power,b,e)=expression else { return nil };return (b,e)
    }
    private static func isName(_ expr:Expr,_ name:String)->Bool {
        if case .symbol(let symbol)=expr { return symbol.name==name };return false
    }
    private static func squaredName(_ e:Expr)->String? {
        guard let (b,p)=power(e),case .symbol(let s)=b,case .number(let n)=p,
              n.numerator==2,n.denominator==1 else { return nil }
        return s.name
    }
    // Bounded sparse polynomial for a single monotonic odd power of y, with
    // a quadratic x side. A mixed term or multiple powers of y is rejected.
    private enum Monomial: Hashable { case constant, x, xSquared, yOdd(Int) }
    private static func polynomial(_ expr: Expr, depth: Int = 0) -> [Monomial: Rational]? {
        guard depth < 24, let one = Rational.make(1,1), let minus = Rational.make(-1,1) else { return nil }
        func scaled(_ p: [Monomial:Rational], _ k: Rational) -> [Monomial:Rational]? {
            var result = [Monomial:Rational]()
            for (term,value) in p {
                guard let coefficient = value.mul(k) else { return nil }
                if coefficient.n != 0 { result[term] = coefficient }
            }
            return result
        }
        switch expr {
        case .number(let number): return Rational(number).map { [.constant:$0] }
        case .symbol(let symbol) where symbol.name == "x": return [.x:one]
        case .symbol(let symbol) where symbol.name == "y": return [.yOdd(1):one]
        case .binary(.power, let base, let exponent):
            guard case .number(let n) = exponent, n.denominator == 1 else { return nil }
            if isName(base,"x") && n.numerator == 2 { return [.xSquared:one] }
            if isName(base,"y") && [1,3,5,7,9].contains(n.numerator) { return [.yOdd(Int(n.numerator)):one] }
            return nil
        case .unary(let op, let value):
            guard let sub = polynomial(value,depth:depth+1) else { return nil }
            switch op { case .positive: return sub; case .negate: return scaled(sub,minus); default: return nil }
        case .binary(let op, let lhs, let rhs):
            guard let a = polynomial(lhs,depth:depth+1), let b = polynomial(rhs,depth:depth+1) else { return nil }
            switch op {
            case .add,.subtract:
                guard let terms = scaled(b,op == .add ? one : minus) else { return nil }
                var sum = a
                for (term,value) in terms {
                    guard let total = (sum[term] ?? .zero).add(value) else { return nil }
                    sum[term] = total.n == 0 ? nil : total
                }
                return sum
            case .multiply:
                if a.keys.allSatisfy({ $0 == .constant }) { return scaled(b,a[.constant] ?? .zero) }
                if b.keys.allSatisfy({ $0 == .constant }) { return scaled(a,b[.constant] ?? .zero) }
                return nil
            case .divide:
                guard b.keys.allSatisfy({ $0 == .constant }), let k = b[.constant], let inv = Rational.make(k.d,k.n)
                else { return nil }
                return scaled(a,inv)
            default: return nil
            }
        default: return nil
        }
    }

    private static func oddPower(_ l: Expr, _ r: Expr, boundary: Boundary) -> RegionLabFormula? {
        guard let p = polynomial(.binary(.subtract,l,r)) else { return nil }
        let powers = p.keys.compactMap { key -> Int? in
            if case .yOdd(let power) = key { return power }
            return nil
        }
        guard powers.count == 1, let power = powers.first, let y = p[.yOdd(power)],
              let inverseMagnitude = Rational.make(y.d,y.n > 0 ? y.n : (Rational.zero.sub(y)?.n ?? 0)),
              let k = Rational.zero.sub(inverseMagnitude) else { return nil }
        func side(_ term: Monomial) -> Double? {
            guard let v = (p[term] ?? .zero).mul(k) else { return nil }
            return Double(v.n) / Double(v.d)
        }
        guard let a = side(.xSquared), let b = side(.x), let c = side(.constant),
              let curve = OddPowerSubgraph(quadratic:a,linear:b,constant:c,oddPower:power) else { return nil }
        return .oddPower(curve,reflected:y.n < 0,boundary:boundary)
    }

    private static func atom(_ condition:Condition)->RegionLabFormula? {
        guard let (l,r,boundary)=comparison(condition) else { return nil }
        if boundary == .open,isName(r,"y"),let (base,exp)=power(l),isName(base,"x"),isName(exp,"x") { return .epigraph }
        if case let .binary(.add,first,second)=l,let x=squaredName(first),let y=squaredName(second),
           Set([x,y])==Set(["x","y"]),let value=affine(r),value.isScalar {
            // On the real plane x²+y² has an attained minimum of exactly zero.
            // Decide the sign using the exact rational, before making any geometry.
            if value.c.n < 0 || (value.c.n == 0 && boundary == .open) { return .emptyReal }
            if value.c.n == 0 { return .realOrigin }
            guard let r2=value.c.exact,let zero=Rational.zero.exact else { return nil }
            return .diskOnly(Disk2D(centerX:zero,centerY:zero,radiusSquared:r2,boundary:boundary,space:space,source:"workspace.disk"))
        }
        if let left=affine(l),let right=affine(r),let minus=Rational.make(-1,1),
           let diff=right.scaled(minus).flatMap(left.adding),!diff.isScalar,
           let a=diff.a.exact,let b=diff.b.exact,let c=Rational.zero.sub(diff.c)?.exact {
            return .halfPlaneOnly(HalfPlane2D(a:a,b:b,c:c,boundary:boundary,space:space,source:"workspace.wall"))
        }
        return oddPower(l,r,boundary:boundary)
    }
    package enum RealDegeneracy: Sendable { case empty, origin }

    package var realDegeneracy: RealDegeneracy? {
        switch drawing {
        case .emptyReal: .empty
        case .realOrigin: .origin
        default: nil
        }
    }

    package var isComplexMagnitude: Bool {
        if case .complexMagnitude = drawing { return true }
        return false
    }

    package var isEmptyComplexMagnitude: Bool {
        if case .complexMagnitude(let value) = drawing { return value.isEmpty }
        return false
    }

    package var complexMagnitudeUnsupportedReason: String? {
        guard case .complexMagnitude(let value) = drawing, !value.isSupported else { return nil }
        return value.function == .identity ? "复模测试版仅支持 |z| 的阈值 q ≤ 16。"
            : "复模测试版只覆盖 |z²+1| 的 q < 1；相接或合并暂不支持。"
    }

    // The caller interprets the notation in a dedicated scope containing only z.
    // Never fall back to an ordering on complex numbers or to a real slider.
    package static func resolveComplexMagnitude(_ condition: Condition, symbol: Symbol) -> Self? {
        guard let (lhs,rhs,boundary) = comparison(condition),
              case .absoluteValue(let expression) = lhs,
              let scalar = affine(rhs), scalar.isScalar else { return nil }
        func isZ(_ expr: Expr) -> Bool {
            if case .symbol(let value) = expr { return value == symbol }
            return false
        }
        func isNatural(_ expr: Expr, _ value: Int64) -> Bool {
            if case .number(let number) = expr { return number.numerator == value && number.denominator == 1 }
            return false
        }
        func isSquare(_ expr: Expr) -> Bool {
            guard let (base, exponent) = power(expr) else { return false }
            return isZ(base) && isNatural(exponent, 2)
        }
        let function: ComplexMagnitudeRegion.Function
        if isZ(expression) { function = .identity }
        else if case .binary(.add, let a, let b) = expression,
                (isSquare(a) && isNatural(b,1)) || (isSquare(b) && isNatural(a,1)) {
            function = .squarePlusOne
        } else { return nil }
        return Self(drawing:.complexMagnitude(.init(function:function,
            q:Double(scalar.c.n)/Double(scalar.c.d), relation:boundary == .open ? .less : .lessOrEqual)))
    }

    /// Opaque, normalized half-plane input for the exact Geometry preview.
    /// Keep RegionLab's coordinates and membership model private to this target.
    package struct GeometryCut: Sendable {
        fileprivate let wall: HalfPlane2D

        package init?(condition: Condition) {
            guard case .halfPlaneOnly(let wall) = PlaneWorkspaceRegion.atom(condition) else { return nil }
            self.wall = wall
        }

        package init?(affineText: String) {
            guard let wall = try? RegionLabFormula.parseHalfPlane(affineText, space: PlaneWorkspaceRegion.space)
            else { return nil }
            self.wall = wall
        }
    }

    /// Derive a preview from the selected geometry circle, without publishing a document object.
    package static func openGeometryDiskIntersection<Key: Hashable & Codable & Sendable>(
        circleID: Key, geometry: GeometryContent<Key>, cut: GeometryCut
    ) -> Self? {
        guard let disk = try? GeometryDiskProjection(circleID: circleID, geometry: geometry,
                                                      boundary: .open, space: space).disk else { return nil }
        return diskIntersection(disk, cut.wall)
    }

    package var isEmptyDiskIntersection: Bool {
        if case .diskLine(_, _, .empty) = drawing { return true }
        return false
    }

    private static func diskIntersection(_ disk: Disk2D, _ wall: HalfPlane2D) -> Self? {
        let clip = Region2D.intersection(.disk(disk), .halfPlane(wall)).analyticDiskClip()
        guard clip != .unknown, clip != .unsupported else { return nil }
        return Self(drawing: .diskLine(disk, wall, clip))
    }

    package static func resolve(_ condition:Condition)->PlaneWorkspaceRegion? {
        if case let .allOf(children)=condition {
            guard children.count==2,let a=atom(children[0]),let b=atom(children[1]) else { return nil }
            switch (a,b) {
            case (.halfPlaneOnly(let first),.halfPlaneOnly(let second)):
                guard let strip = PlaneAxisStrip(first,second) else { return nil }
                return Self(drawing:.strip(strip))
            case (.diskOnly(let disk),.halfPlaneOnly(let wall)),(.halfPlaneOnly(let wall),.diskOnly(let disk)):
                return diskIntersection(disk, wall)
            case (.epigraph,.halfPlaneOnly(let wall)),(.halfPlaneOnly(let wall),.epigraph):
                guard wall.a.numerator<0,wall.b.numerator==0,wall.c.numerator==0 else { return nil }
                return Self(drawing:.epigraph)
            default:return nil
            }
        }
        return atom(condition).map { Self(drawing:$0) }
    }
}
