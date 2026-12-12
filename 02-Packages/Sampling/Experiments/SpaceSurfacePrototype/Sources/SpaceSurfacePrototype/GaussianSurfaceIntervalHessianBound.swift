import Foundation

/// Outward-widened Hessian enclosure for a Gaussian height graph.
/// The exponential is bounded using exp(-q) <= 1/(1+q), q >= 0.
public enum GaussianSurfaceIntervalHessianBound {
    public static func frobeniusNormUpperBound(
        over cell: ParameterCell,
        scaleU: Double,
        scaleV: Double,
        centerU: Double = 0,
        centerV: Double = 0
    ) -> Double? {
        bound(over: cell, scaleU: scaleU, scaleV: scaleV,
              centerU: centerU, centerV: centerV, useSeriesExponential: false)
    }

    /// Experimental variant using a downward-rounded Taylor lower bound for
    /// `exp(q)` on moderate `q`, raised by squaring. It falls back to the
    /// rational enclosure for very large or unusable intermediate ranges.
    public static func frobeniusNormUpperBoundUsingSeriesExponential(
        over cell: ParameterCell,
        scaleU: Double,
        scaleV: Double,
        centerU: Double = 0,
        centerV: Double = 0
    ) -> Double? {
        bound(over: cell, scaleU: scaleU, scaleV: scaleV,
              centerU: centerU, centerV: centerV, useSeriesExponential: true)
    }

    private static func bound(
        over cell: ParameterCell,
        scaleU: Double,
        scaleV: Double,
        centerU: Double,
        centerV: Double,
        useSeriesExponential: Bool
    ) -> Double? {
        guard scaleU.isFinite, scaleV.isFinite, scaleU >= 0, scaleV >= 0,
              centerU.isFinite, centerV.isFinite,
              cell.u.lowerBound.isFinite, cell.u.upperBound.isFinite,
              cell.v.lowerBound.isFinite, cell.v.upperBound.isFinite,
              cell.u.lowerBound <= cell.u.upperBound,
              cell.v.lowerBound <= cell.v.upperBound,
              let u = I(cell.u.lowerBound, cell.u.upperBound)?.sub(I.point(centerU)),
              let v = I(cell.v.lowerBound, cell.v.upperBound)?.sub(I.point(centerV)),
              let u2 = u.square(), let v2 = v.square() else { return nil }

        // q = a*u^2 + b*v^2. A lower enclosure for q gives an upper
        // enclosure for exp(-q) by monotonicity and the rational inequality.
        let qLower = max(0, ((u2.lo * scaleU).nextDown + (v2.lo * scaleV).nextDown).nextDown)
        let denominatorLower = (1 + qLower).nextDown
        guard denominatorLower > 0, denominatorLower.isFinite else { return nil }
        let gaussianUpper: Double
        if useSeriesExponential, qLower <= 700,
           let expLower = exponentialLowerBound(qLower), expLower > 0 {
            gaussianUpper = (1 / expLower).nextUp
        } else {
            gaussianUpper = (1 / denominatorLower).nextUp
        }

        let a = I.point(scaleU), b = I.point(scaleV)
        guard let uuCoefficient = a.mult(a)?.scaled(4),
              let vvCoefficient = b.mult(b)?.scaled(4),
              let uvCoefficient = a.mult(b)?.scaled(4),
              let uuConstant = a.scaled(2), let vvConstant = b.scaled(2),
              let uuPoly = u2.mult(uuCoefficient)?.sub(uuConstant),
              let vvPoly = v2.mult(vvCoefficient)?.sub(vvConstant),
              let uvPoly = uvCoefficient.mult(u)?.mult(v) else { return nil }
        guard let uuAbs = uuPoly.absUpper, let vvAbs = vvPoly.absUpper,
              let uvAbs = uvPoly.absUpper else { return nil }
        let muu = (uuAbs * gaussianUpper).nextUp
        let mvv = (vvAbs * gaussianUpper).nextUp
        let muv = (uvAbs * gaussianUpper).nextUp
        guard muu.isFinite, mvv.isFinite, muv.isFinite else { return nil }
        let uuSquared = (muu * muu).nextUp
        let vvSquared = (mvv * mvv).nextUp
        let uvSquaredTwice = (2 * (muv * muv).nextUp).nextUp
        let firstSum = (uuSquared + vvSquared).nextUp
        let sum = (firstSum + uvSquaredTwice).nextUp
        guard sum.isFinite, sum >= 0 else { return nil }
        let result = sqrt(sum).nextUp
        return result.isFinite ? result : nil
    }

    /// `exp(q) = exp(q/n)^n`; a positive Taylor partial sum is a lower bound
    /// for each small factor. Every operation is rounded downward explicitly.
    private static func exponentialLowerBound(_ q: Double) -> Double? {
        guard q.isFinite, q >= 0 else { return nil }
        if q == 0 { return 1 }
        let n = max(1, Int(ceil(q / 8)))
        let x = max(0, (q / Double(n)).nextDown)
        guard x <= 8 else { return nil }

        var term = 1.0
        var sum = 1.0
        for degree in 1...24 {
            let productLower = max(0, (term * x).nextDown)
            term = max(0, (productLower / Double(degree)).nextDown)
            sum = max(0, (sum + term).nextDown)
        }

        var exponent = n
        var factor = sum
        var result = 1.0
        while exponent > 0 {
            if exponent.isMultiple(of: 2) == false {
                result = max(0, (result * factor).nextDown)
            }
            exponent /= 2
            if exponent > 0 { factor = max(0, (factor * factor).nextDown) }
        }
        return result.isFinite && result > 0 ? result : nil
    }
}

private struct I {
    let lo: Double
    let hi: Double

    init?(_ lo: Double, _ hi: Double) {
        guard lo.isFinite, hi.isFinite, lo <= hi else { return nil }
        self.lo = lo
        self.hi = hi
    }

    static func point(_ x: Double) -> I { I(x, x)! }

    func sub(_ b: I) -> I? { I((lo - b.hi).nextDown, (hi - b.lo).nextUp) }

    func mult(_ b: I) -> I? {
        let a = self
        let p = [a.lo * b.lo, a.lo * b.hi, a.hi * b.lo, a.hi * b.hi]
        guard p.allSatisfy(\.isFinite), let minP = p.min(), let maxP = p.max() else { return nil }
        return I(minP.nextDown, maxP.nextUp)
    }

    func scaled(_ b: Double) -> I? {
        guard b.isFinite else { return nil }
        return mult(I.point(b))
    }

    func square() -> I? {
        let top = max(lo * lo, hi * hi)
        let bottom = lo <= 0 && hi >= 0 ? 0 : min(lo * lo, hi * hi)
        guard top.isFinite, bottom.isFinite else { return nil }
        return I(max(0, bottom.nextDown), top.nextUp)
    }

    var absUpper: Double? {
        let value = max(abs(lo), abs(hi)).nextUp
        return value.isFinite ? value : nil
    }
}
