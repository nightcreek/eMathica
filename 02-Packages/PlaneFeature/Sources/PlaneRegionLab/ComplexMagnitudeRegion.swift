import Foundation

/// First explicit complex-modulus slice; does not change real comparisons.
struct ComplexMagnitudeRegion: Sendable {
    enum Function: Hashable, CaseIterable, Identifiable {
        case identity, squarePlusOne
        var id: Self { self }
        var expression: String { self == .identity ? "|z|" : "|z²+1|" }
        var defaultThreshold: String { self == .identity ? "1" : "0.2" }
    }
    struct Point: Equatable {
        var re: Double
        var im: Double
        var reflected: Self { .init(re: -re, im: -im) }
    }
    enum Relation { case less, lessOrEqual }
    enum Geometry {
        case unsupported
        case empty
        case points([Point])
        case components([[Point]])
    }

    let function: Function
    let q: Double
    let relation: Relation

    var isEmpty: Bool { q < 0 || (q == 0 && relation == .less) }

    var isSupported: Bool {
        guard q.isFinite else { return false }
        if q <= 0 { return true }
        switch function {
        case .identity: return q <= 16
        case .squarePlusOne: return q < 1
        }
    }

    func magnitude(at z: Point) -> Double {
        switch function {
        case .identity: hypot(z.re,z.im)
        case .squarePlusOne: hypot(1+z.re*z.re-z.im*z.im,2*z.re*z.im)
        }
    }

    /// An exact sign policy over the calculated magnitude, not over display polygons.
    func contains(_ z: Point) -> Bool? {
        guard isSupported, z.re.isFinite, z.im.isFinite else { return nil }
        let m = magnitude(at:z)
        guard m.isFinite else { return nil }
        return relation == .less ? m < q : m <= q
    }

    func geometry(displayScale: Double) -> Geometry {
        guard isSupported, displayScale.isFinite, displayScale > 0 else { return .unsupported }
        if isEmpty { return .empty }
        if q == 0 {
            return .points(function == .identity ? [.init(re:0,im:0)] : [.init(re:0,im:1),.init(re:0,im:-1)])
        }
        // Bound the interpolation error by max |z''(t)| (Δt)²/8.
        // For z²+1=q e^(it), |z|≥sqrt(1−q), so differentiation bounds both terms of z''.
        let secondDerivative: Double
        switch function {
        case .identity: secondDerivative = q
        case .squarePlusOne:
            let lower = sqrt(1-q)
            secondDerivative = q/(2*lower) + q*q/(4*lower*lower*lower)
        }
        let estimate = 2*Double.pi*sqrt(displayScale*secondDerivative/(8*0.25))
        guard estimate.isFinite, estimate <= 2048 else { return .unsupported }
        let count = max(48,Int(ceil(estimate)))
        let loop = (0..<count).map { k -> Point in
            let t = 2*Double.pi*Double(k)/Double(count)
            switch function {
            case .identity:
                return .init(re:q*cos(t),im:q*sin(t))
            case .squarePlusOne:
                // The inverse over the left half-plane has a continuous root
                // with positive imaginary part. Mirroring gives its disjoint mate.
                let a = q*cos(t)-1, b = q*sin(t)
                let im = sqrt((hypot(a,b)-a)/2)
                return .init(re:b/(2*im),im:im)
            }
        }
        return .components(function == .identity ? [loop] : [loop,loop.map(\.reflected)])
    }
}
