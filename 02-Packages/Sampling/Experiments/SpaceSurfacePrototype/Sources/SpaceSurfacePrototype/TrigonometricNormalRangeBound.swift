import Foundation

/// Interval bound for the angle between the analytic normal of
/// S(u,v)=(sin u,sin v,sin(u+v)) and a mesh face normal.
/// The supplied mesh positions and parameters are treated as exact Double
/// inputs; all arithmetic after those inputs is outward widened. This does
/// not enclose the sampler's sin evaluation error when creating the vertices.
public enum TrigonometricNormalRangeBound {
    public static func bound(
        vertices: [MeshVertex], triangles: [Triangle], cacheCosineRanges: Bool = true
    ) -> (maximum: Double?, certifiedFaceMaximum: Double?, certifiedTriangles: Int, unknownTriangles: Int) {
    var cosineCache: [UInt64: RangeInterval] = [:]
    var maximum = 0.0
    var certified = 0
    var unknown = 0

    for triangle in triangles {
        guard triangle.a >= 0, triangle.a < vertices.count,
              triangle.b >= 0, triangle.b < vertices.count,
              triangle.c >= 0, triangle.c < vertices.count else {
            unknown += 1
            continue
        }
        let va = vertices[triangle.a], vb = vertices[triangle.b], vc = vertices[triangle.c]
        let p0 = va.parameter, p1 = vb.parameter, p2 = vc.parameter
        let coordinates = [p0.u, p0.v, p1.u, p1.v, p2.u, p2.v,
                           va.position.x, va.position.y, va.position.z,
                           vb.position.x, vb.position.y, vb.position.z,
                           vc.position.x, vc.position.y, vc.position.z]
        guard coordinates.allSatisfy(\.isFinite),
              [p0.u, p1.u, p2.u, p0.v, p1.v, p2.v].allSatisfy({ (-1...1).contains($0) }),
              [va.position.x, va.position.y, va.position.z,
               vb.position.x, vb.position.y, vb.position.z,
               vc.position.x, vc.position.y, vc.position.z].allSatisfy({ abs($0) <= 1.000001 }) else {
            unknown += 1
            continue
        }
        let e10u = RangeInterval.difference(p1.u, p0.u)
        let e10v = RangeInterval.difference(p1.v, p0.v)
        let e20u = RangeInterval.difference(p2.u, p0.u)
        let e20v = RangeInterval.difference(p2.v, p0.v)
        guard let determinant = e10u.multiplied(by: e20v)?.subtracting(e10v.multiplied(by: e20u)!),
              determinant.lower > 0 else {
            unknown += 1
            continue
        }

        let s0 = va.position, s1 = vb.position, s2 = vc.position
        let dS1 = [RangeInterval.difference(s1.x, s0.x),
                   RangeInterval.difference(s1.y, s0.y),
                   RangeInterval.difference(s1.z, s0.z)]
        let dS2 = [RangeInterval.difference(s2.x, s0.x),
                   RangeInterval.difference(s2.y, s0.y),
                   RangeInterval.difference(s2.z, s0.z)]
        var facetU: [RangeInterval] = []
        var facetV: [RangeInterval] = []
        var valid = true
        for axis in 0..<3 {
            guard let uNumerator = dS1[axis].multiplied(by: e20v)?.subtracting(
                      dS2[axis].multiplied(by: e10v)!),
                  let vNumerator = dS2[axis].multiplied(by: e10u)?.subtracting(
                      dS1[axis].multiplied(by: e20u)!),
                  let u = uNumerator.divided(by: determinant),
                  let v = vNumerator.divided(by: determinant) else {
                valid = false
                break
            }
            facetU.append(u)
            facetV.append(v)
        }
        guard valid, facetU.count == 3, facetV.count == 3 else {
            unknown += 1
            continue
        }

        let u = min(p0.u, p1.u, p2.u)...max(p0.u, p1.u, p2.u)
        let v = min(p0.v, p1.v, p2.v)...max(p0.v, p1.v, p2.v)
        let sumRange = (u.lowerBound + v.lowerBound).nextDown
            ... (u.upperBound + v.upperBound).nextUp
        guard let cosU = cosineRange(u, cache: &cosineCache, enabled: cacheCosineRanges),
              let cosV = cosineRange(v, cache: &cosineCache, enabled: cacheCosineRanges),
              let cosSum = cosineRange(sumRange, cache: &cosineCache, enabled: cacheCosineRanges) else {
            unknown += 1
            continue
        }

        // (S_u × S_v) = (-cos(u+v)cos(v), -cos(u)cos(u+v), cos(u)cos(v)).
        guard let surfaceW0 = cosSum.multiplied(by: cosV)?.negated(),
              let surfaceW1 = cosU.multiplied(by: cosSum)?.negated(),
              let surfaceW2 = cosU.multiplied(by: cosV),
              let facetW0 = facetU[1].multiplied(by: facetV[2])?.subtracting(
                  facetU[2].multiplied(by: facetV[1])!),
              let facetW1 = facetU[2].multiplied(by: facetV[0])?.subtracting(
                  facetU[0].multiplied(by: facetV[2])!),
              let facetW2 = facetU[0].multiplied(by: facetV[1])?.subtracting(
                  facetU[1].multiplied(by: facetV[0])!) else {
            unknown += 1
            continue
        }
        let surfaceW = [surfaceW0, surfaceW1, surfaceW2]
        let facetW = [facetW0, facetW1, facetW2]
        var differenceSquaredUpper = 0.0
        var facetNormSquaredLower = 0.0
        for axis in 0..<3 {
            guard let difference = surfaceW[axis].subtracting(facetW[axis]) else {
                valid = false
                break
            }
            let magnitude = difference.maximumMagnitude
            let minimum = facetW[axis].minimumMagnitude
            differenceSquaredUpper = (differenceSquaredUpper + (magnitude * magnitude).nextUp).nextUp
            facetNormSquaredLower = max(0, (facetNormSquaredLower + (minimum * minimum).nextDown).nextDown)
        }
        guard valid, differenceSquaredUpper.isFinite, facetNormSquaredLower.isFinite,
              facetNormSquaredLower > 0 else {
            unknown += 1
            continue
        }
        let errorUpper = sqrt(differenceSquaredUpper).nextUp
        let facetNormLower = sqrt(facetNormSquaredLower).nextDown
        let ratioUpper = (errorUpper / facetNormLower).nextUp
        guard facetNormLower > 0, ratioUpper.isFinite, ratioUpper < 1 else {
            unknown += 1
            continue
        }
        // In asin(r)=r+Σ_{n≥1} c_n r^(2n+1), coefficients satisfy
        // 0<c_n≤c_1=1/6. Bound the remaining geometric series by
        // r³/(6(1−r²)), avoiding inverse-trigonometric libm accuracy.
        let ratioSquaredUpper = (ratioUpper * ratioUpper).nextUp
        let denominatorLower = (1 - ratioSquaredUpper).nextDown
        guard denominatorLower > 0 else {
            unknown += 1
            continue
        }
        let ratioCubedUpper = (ratioUpper * ratioSquaredUpper).nextUp
        let tailNumeratorUpper = (ratioCubedUpper / 6).nextUp
        let tailUpper = (tailNumeratorUpper / denominatorLower).nextUp
        let angleUpper = (ratioUpper + tailUpper).nextUp
        guard angleUpper.isFinite else {
            unknown += 1
            continue
        }
        maximum = max(maximum, angleUpper)
        certified += 1
    }
        return (unknown == 0 ? maximum : nil, unknown == 0 ? maximum : nil, certified, unknown)
    }
}

private func cosineRange(
    _ input: ClosedRange<Double>, cache: inout [UInt64: RangeInterval], enabled: Bool
) -> RangeInterval? {
    guard input.lowerBound.isFinite, input.upperBound.isFinite,
          input.lowerBound <= input.upperBound,
          max(abs(input.lowerBound), abs(input.upperBound)) <= 2.000001 else { return nil }
    let minimumAbsolute = input.contains(0) ? 0 : min(abs(input.lowerBound), abs(input.upperBound))
    let maximumAbsolute = max(abs(input.lowerBound), abs(input.upperBound)).nextUp
    func point(_ x: Double) -> RangeInterval? {
        if enabled, let cached = cache[x.bitPattern] { return cached }
        guard let value = cosinePoint(x) else { return nil }
        if enabled { cache[x.bitPattern] = value }
        return value
    }
    guard let lowPoint = point(maximumAbsolute),
          let highPoint = point(minimumAbsolute) else { return nil }
    return RangeInterval(max(-1, lowPoint.lower), min(1, highPoint.upper))
}

/// Taylor polynomial through degree 18 with the degree-19 Lagrange remainder.
/// For |x|≤2.000001 the remainder is below 4.32e-12; all polynomial arithmetic is
/// interval widened, and cosine is even and decreasing on [0,2].
private func cosinePoint(_ x: Double) -> RangeInterval? {
    guard x.isFinite, x >= 0, x <= 2.000001,
          let xRange = RangeInterval(x, x),
          let square = xRange.multiplied(by: xRange) else { return nil }
    func coefficient(_ k: Int) -> RangeInterval? {
        var factorial = 1.0
        if k > 0 {
            for value in 2...(2 * k) { factorial *= Double(value) }
        }
        let exactRounded = 1 / factorial
        let signed = k.isMultiple(of: 2) ? exactRounded : -exactRounded
        return RangeInterval(signed.nextDown, signed.nextUp)
    }
    guard var polynomial = coefficient(9) else { return nil }
    for k in stride(from: 8, through: 0, by: -1) {
        guard let product = polynomial.multiplied(by: square),
              let term = coefficient(k),
              let sum = product.adding(term) else { return nil }
        polynomial = sum
    }
    let remainder = 4.32e-12.nextUp
    return RangeInterval(max(-1, (polynomial.lower - remainder).nextDown),
                         min(1, (polynomial.upper + remainder).nextUp))
}

private struct RangeInterval {
    let lower: Double
    let upper: Double

    init?(_ lower: Double, _ upper: Double) {
        guard lower.isFinite, upper.isFinite, lower <= upper else { return nil }
        self.lower = lower
        self.upper = upper
    }

    static func difference(_ lhs: Double, _ rhs: Double) -> RangeInterval {
        RangeInterval((lhs - rhs).nextDown, (lhs - rhs).nextUp)!
    }

    var maximumMagnitude: Double { max(abs(lower), abs(upper)).nextUp }
    var minimumMagnitude: Double {
        lower <= 0 && upper >= 0 ? 0 : min(abs(lower), abs(upper)).nextDown
    }

    func adding(_ other: RangeInterval) -> RangeInterval? {
        RangeInterval((lower + other.lower).nextDown, (upper + other.upper).nextUp)
    }

    func subtracting(_ other: RangeInterval) -> RangeInterval? {
        RangeInterval((lower - other.upper).nextDown, (upper - other.lower).nextUp)
    }

    func negated() -> RangeInterval? {
        RangeInterval((-upper).nextDown, (-lower).nextUp)
    }

    func multiplied(by other: RangeInterval) -> RangeInterval? {
        let products = [lower * other.lower, lower * other.upper,
                        upper * other.lower, upper * other.upper]
        guard products.allSatisfy(\.isFinite) else { return nil }
        return RangeInterval(products.min()!.nextDown, products.max()!.nextUp)
    }

    func divided(by other: RangeInterval) -> RangeInterval? {
        guard other.lower > 0 || other.upper < 0 else { return nil }
        let quotients = [lower / other.lower, lower / other.upper,
                         upper / other.lower, upper / other.upper]
        guard quotients.allSatisfy(\.isFinite) else { return nil }
        return RangeInterval(quotients.min()!.nextDown, quotients.max()!.nextUp)
    }
}
