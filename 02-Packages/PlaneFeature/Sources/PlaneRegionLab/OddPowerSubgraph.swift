import Foundation

/// A numeric viewport slice for y^n < ax² + bx + c, with n positive and odd.
/// Restricted to bounded coefficients, viewports, and sampling work; not a general implicit solver.
struct OddPowerSubgraph: Sendable {
    typealias Viewport = SelfPowerEpigraph.Viewport
    struct Point: Equatable, Sendable { let x: Double, y: Double }
    struct Plan: Sendable {
        /// Each loop is a single clipped component, without repeated closing vertex.
        let components: [[Point]]
        /// Only true equation edges. These are excluded boundaries of the strict relation.
        let strictBoundary: [[Point]]
        /// Isolated contacts of the true curve with the clipping rectangle.
        let contacts: [Point]
    }
    enum Side { case inside, outside, nearBoundary }
    private struct Mark { let x: Double; var pinnedY: Double? }

    let quadratic: Double, linear: Double, constant: Double, oddPower: Int
    init?(quadratic: Double, linear: Double, constant: Double, oddPower: Int) {
        guard [quadratic, linear, constant].allSatisfy({ $0.isFinite && abs($0) <= 1e6 }),
              (1...9).contains(oddPower), oddPower % 2 == 1 else { return nil }
        self.quadratic = quadratic
        self.linear = linear
        self.constant = constant
        self.oddPower = oddPower
    }
    private func q(_ x: Double) -> Double {
        constant.addingProduct(linear.addingProduct(quadratic, x), x)
    }
    private func power(_ y: Double) -> Double {
        // Small integer exponents: avoid rounded nonintegral powers for sign and zero.
        (0..<oddPower).reduce(1.0) { a, _ in a * y }
    }
    private func oddRoot(_ value: Double) -> Double {
        if oddPower == 1 || value == 0 { return value }
        if oddPower == 3 { return cbrt(value) }
        let m = pow(abs(value), 1 / Double(oddPower))
        return value < 0 ? -m : m
    }
    func side(_ x: Double, _ y: Double) -> Side {
        guard x.isFinite, y.isFinite, abs(x) <= 1e3, abs(y) <= 1e3 else { return .nearBoundary }
        let rhs = q(x), lhs = power(y)
        // Scale by all terms so cancellation near a quadratic root is not misreported.
        let scale = max(abs(quadratic*x*x), abs(linear*x), abs(constant), abs(lhs))
        let margin = 16 * scale.ulp
        let d = rhs - lhs
        if abs(d) <= margin { return .nearBoundary }
        return d > 0 ? .inside : .outside
    }

    private func roots(at y: Double) -> [Double] {
        let a = quadratic, b = linear, c = constant - power(y)
        if a == 0 { return b == 0 ? [] : [-c/b] }
        // Scaled normal form avoids overflow/underflow in the discriminant.
        let scale = max(abs(a), abs(b), abs(c))
        let aa = a/scale, bb = b/scale, cc = c/scale
        let d = (bb*bb).addingProduct(-4*aa, cc)
        if d < 0 { return [] }
        if d == 0 { return [-0.5*bb/aa] }
        let s = sqrt(d)
        let h = -0.5 * (bb + (bb >= 0 ? s : -s))
        return h == 0 ? [-0.5*bb/aa] : [h/aa, cc/h]
    }

    func plan(
        _ viewport: Viewport, pixelWidth: Double, pixelHeight: Double,
        pixelTolerance: Double = 0.75
    ) -> Plan? {
        let v = viewport
        guard v.valid, abs(v.ymin) <= 1e3, abs(v.ymax) <= 1e3,
              pixelWidth.isFinite, pixelHeight.isFinite,
              pixelWidth > 0, pixelHeight > 0, pixelWidth <= 16_384, pixelHeight <= 16_384,
              pixelTolerance.isFinite, (0.25...16).contains(pixelTolerance) else { return nil }
        let sx = pixelWidth / (v.xmax-v.xmin), sy = pixelHeight / (v.ymax-v.ymin)
        guard sx.isFinite, sy.isFinite else { return nil }
        var marks = [Mark(x: v.xmin), Mark(x: v.xmax)]
        let vertex = quadratic == 0 ? .infinity : -0.5*linear/quadratic
        if v.xmin < vertex, vertex < v.xmax { marks.append(Mark(x: vertex)) }
        // Include y=0 on clip or inside it to separate fractional-power vertical tangencies.
        for edge in Set([v.ymin, v.ymax] + ((v.ymin < 0 && v.ymax > 0) ? [0] : [])) {
            for x in roots(at: edge) where x.isFinite && x >= v.xmin && x <= v.xmax {
                marks.append(Mark(x: x, pinnedY: edge))
            }
        }
        var breaks: [Mark] = []
        for mark in marks.sorted(by: { $0.x < $1.x }) {
            if let last = breaks.last, last.x == mark.x {
                if let a = last.pinnedY, let b = mark.pinnedY, a != b { return nil }
                if last.pinnedY == nil { breaks[breaks.count-1].pinnedY = mark.pinnedY }
            } else { breaks.append(mark) }
        }
        let bottom = power(v.ymin), top = power(v.ymax)
        var components: [[Point]] = [], boundaries: [[Point]] = []
        var crown: [Point] = []
        var work = 0
        func flush() {
            if let first = crown.first, let last = crown.last, first.x < last.x {
                var loop = crown
                let right = Point(x: last.x, y: v.ymin)
                let left = Point(x: first.x, y: v.ymin)
                if loop.last != right { loop.append(right) }
                if loop.first != left { loop.append(left) }
                if loop.count >= 3 { components.append(loop) }
            }
            crown.removeAll(keepingCapacity: true)
        }
        func clamp(_ y: Double) -> Double { min(v.ymax, max(v.ymin, y)) }
        func point(_ mark: Mark) -> Point {
            .init(x: mark.x, y: clamp(mark.pinnedY ?? oddRoot(q(mark.x))))
        }
        // On a segment between planned splits the graph is monotone. In the projected
        // bounding rectangle, the two off-diagonal corners give a conservative chord-
        // distance bound for all monotone positions, not just a midpoint probe.
        func refine(_ a: Point, _ b: Point, _ depth: Int, into out: inout [Point]) -> Bool {
            work += 1
            guard work <= 40_000 else { return false }
            let dx = (b.x-a.x)*sx, dy = abs((b.y-a.y)*sy)
            let span = hypot(dx, dy)
            if span == 0 || (dx/span)*dy <= pixelTolerance {
                if out.last != b { out.append(b) }
                return true
            }
            let m = a.x+(b.x-a.x)/2
            guard depth < 48, a.x < m, m < b.x else { return false }
            let c = Point(x: m, y: clamp(oddRoot(q(m))))
            return refine(a,c,depth+1,into:&out) && refine(c,b,depth+1,into:&out)
        }
        for (a,b) in zip(breaks, breaks.dropFirst()) {
            let mid = a.x+(b.x-a.x)/2
            guard a.x < mid, mid < b.x else { return nil }
            let value = q(mid)
            if value <= bottom {
                // The viewport has no positive-area fill here. Still show a
                // constant true boundary coinciding with the viewport edge.
                if quadratic == 0, linear == 0, value == bottom {
                    boundaries.append([.init(x:a.x,y:v.ymin), .init(x:b.x,y:v.ymin)])
                }
                flush()
                continue
            }
            let first = point(a), last = point(b)
            let edge: [Point]
            if value > top {
                edge = [Point(x: a.x, y: v.ymax), Point(x: b.x, y: v.ymax)]
            } else {
                var trace = [first]
                guard refine(first,last,0,into:&trace) else { return nil }
                edge = trace
                if trace.count >= 2 { boundaries.append(trace) }
            }
            // Shared seam joins components only when y=ymin has a nonzero strict interval above it.
            if let previous = crown.last, previous.x != a.x || previous.y <= v.ymin { flush() }
            for p in edge where crown.last != p { crown.append(p) }
        }
        flush()
        let contacts = breaks.compactMap { mark -> Point? in
            guard let y=mark.pinnedY, y == v.ymin || y == v.ymax,
                  !boundaries.contains(where: { $0.first == .init(x:mark.x,y:y) || $0.last == .init(x:mark.x,y:y) })
            else { return nil }
            return .init(x:mark.x,y:y)
        }
        return Plan(components: components, strictBoundary: boundaries, contacts: contacts)
    }
}
