// RegionSlice.swift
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
    private static func atom(_ condition:Condition)->RegionLabFormula? {
        guard let (l,r,boundary)=comparison(condition) else { return nil }
        if boundary == .open,isName(r,"y"),let (base,exp)=power(l),isName(base,"x"),isName(exp,"x") { return .epigraph }
        if case let .binary(.add,first,second)=l,let x=squaredName(first),let y=squaredName(second),
           Set([x,y])==Set(["x","y"]),let value=affine(r),value.isScalar,value.c.n>0,
           let r2=value.c.exact,let zero=Rational.zero.exact {
            return .diskOnly(Disk2D(centerX:zero,centerY:zero,radiusSquared:r2,boundary:boundary,space:space,source:"workspace.disk"))
        }
        guard let left=affine(l),let right=affine(r),let minus=Rational.make(-1,1),
              let diff=right.scaled(minus).flatMap(left.adding),!diff.isScalar,
              let a=diff.a.exact,let b=diff.b.exact,let c=Rational.zero.sub(diff.c)?.exact else { return nil }
        return .halfPlaneOnly(HalfPlane2D(a:a,b:b,c:c,boundary:boundary,space:space,source:"workspace.wall"))
    }
    package static func resolve(_ condition:Condition)->PlaneWorkspaceRegion? {
        if case let .allOf(children)=condition {
            guard children.count==2,let a=atom(children[0]),let b=atom(children[1]) else { return nil }
            switch (a,b) {
            case (.diskOnly(let disk),.halfPlaneOnly(let wall)),(.halfPlaneOnly(let wall),.diskOnly(let disk)):
                let clip=Region2D.intersection(.disk(disk),.halfPlane(wall)).analyticDiskClip()
                guard clip != .unknown,clip != .unsupported else { return nil }
                return Self(drawing:.diskLine(disk,wall,clip))
            case (.epigraph,.halfPlaneOnly(let wall)),(.halfPlaneOnly(let wall),.epigraph):
                guard wall.a.numerator<0,wall.b.numerator==0,wall.c.numerator==0 else { return nil }
                return Self(drawing:.epigraph)
            default:return nil
            }
        }
        return atom(condition).map { Self(drawing:$0) }
    }
}
