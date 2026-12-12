import Foundation

/// Conditional continuous normal-angle bound for a regular parameter triangle.
///
/// The caller must provide sound whole-triangle bounds for the vector Hessian
/// norm, Jacobian operator norm, and minimum Jacobian singular value. The
/// parameter triangle must be counter-clockwise, and the surface orientation
/// is the one induced by `(u,v)`. The returned value is a real-arithmetic
/// theorem bound; this helper does not account for floating-point construction
/// or evaluator error. Reversed or degenerate parameter triangles return nil.
public enum NormalAngleBound {
    /// Returns a continuous angle bound for a height graph
    /// `S(u,v) = (u,v,f(u,v))` with a sound Hessian norm bound for `f` on the
    /// complete triangle. The graph Jacobian has minimum singular value at
    /// least one, and its unit-normal map is 1-Lipschitz in `gradient(f)`.
    /// The returned angle uses the upward graph orientation. Reversed,
    /// degenerate, or numerically uncertain parameter triangles return nil.
    public static func graphAngle(
        at p0: (u: Double, v: Double),
        _ p1: (u: Double, v: Double),
        _ p2: (u: Double, v: Double),
        hessianNormUpperBound m: Double
    ) -> Double? {
        guard hasPositiveParameterOrientation(at: p0, p1, p2) else { return nil }
        guard let delta = firstDerivativeErrorBound(at: p0, p1, p2,
            hessianNormUpperBound: m) else { return nil }
        return graphAngle(gradientDeviationUpperBound: delta)
    }

    /// Converts any whole-triangle upper bound on
    /// `||gradient(f) - gradient(I_K f)||₂` into a height-graph normal-angle
    /// bound. This lets callers use a tighter gradient range than the generic
    /// Hessian-only estimate when one is available.
    public static func graphAngle(gradientDeviationUpperBound delta: Double) -> Double? {
        guard delta.isFinite, delta >= 0 else { return nil }
        if delta == 0 { return 0 }
        // The unit graph-normal map n(q)=(-q₁,-q₂,1)/sqrt(1+||q||²)
        // has differential operator norm at most one. Along the straight
        // slope segment, spherical arc length is therefore at most ||Δq||;
        // geodesic distance between the endpoints cannot exceed that length.
        return min(Double.pi, delta.nextUp)
    }

    /// Converts an axis-aligned enclosure of the surface gradient over a
    /// triangle, together with the affine facet gradient, into a normal-angle
    /// bound. The farthest point in the gradient rectangle is a corner. The
    /// caller must supply sound whole-triangle ranges and an exact facet
    /// gradient; this method does not enclose floating-point input error.
    public static func graphAngle(
        affineGradient: (u: Double, v: Double),
        enclosedSurfaceGradientU: ClosedRange<Double>,
        enclosedSurfaceGradientV: ClosedRange<Double>
    ) -> Double? {
        guard affineGradient.u.isFinite, affineGradient.v.isFinite,
              enclosedSurfaceGradientU.lowerBound.isFinite,
              enclosedSurfaceGradientU.upperBound.isFinite,
              enclosedSurfaceGradientV.lowerBound.isFinite,
              enclosedSurfaceGradientV.upperBound.isFinite else { return nil }
        let deltaU = max(abs(enclosedSurfaceGradientU.lowerBound - affineGradient.u),
                         abs(enclosedSurfaceGradientU.upperBound - affineGradient.u))
        let deltaV = max(abs(enclosedSurfaceGradientV.lowerBound - affineGradient.v),
                         abs(enclosedSurfaceGradientV.upperBound - affineGradient.v))
        let deviation = hypot(deltaU, deltaV)
        guard deviation.isFinite else { return nil }
        return graphAngle(gradientDeviationUpperBound: deviation)
    }

    /// Returns nil when the triangle is degenerate or the sufficient
    /// non-degeneracy conditions cannot certify a finite angle bound.
    public static func angle(
        at p0: (u: Double, v: Double),
        _ p1: (u: Double, v: Double),
        _ p2: (u: Double, v: Double),
        hessianNormUpperBound m: Double,
        jacobianNormUpperBound l: Double,
        minimumSingularValueLowerBound sigma: Double
    ) -> Double? {
        guard m.isFinite, m >= 0,
              l.isFinite, l >= 0,
              sigma.isFinite, sigma > 0 else { return nil }
        guard l >= sigma else { return nil }
        guard hasPositiveParameterOrientation(at: p0, p1, p2) else { return nil }
        guard let delta = firstDerivativeColumnErrorBounds(at: p0, p1, p2,
            hessianNormUpperBound: m) else { return nil }
        let areaLowerBound = sigma * sigma
        guard areaLowerBound.isFinite, areaLowerBound > 0 else { return nil }
        let rawEta = l * (delta.u + delta.v) + delta.u * delta.v
        let eta = rawEta == 0
            ? ((delta.u > 0 || delta.v > 0) ? Double.leastNonzeroMagnitude : 0)
            : rawEta.nextUp
        guard delta.u.isFinite, delta.v.isFinite, eta.isFinite,
              eta < areaLowerBound else { return nil }
        if eta == 0 { return 0 }

        // Column-specific derivative errors give
        // |b_u × b_v - a_u × a_v| <= L(δ_u + δ_v) + δ_u δ_v.
        // The exact area vector has norm at least A. The interpolated area
        // vector lies within eta of it, so its direction stays inside the
        // tangent cone to the radius-eta disk around the exact vector.
        let argument = eta / areaLowerBound
        guard argument.isFinite, argument >= 0, argument < 1 else { return nil }
        return asin(argument).nextUp
    }

    private static func firstDerivativeErrorBound(
        at p0: (u: Double, v: Double),
        _ p1: (u: Double, v: Double),
        _ p2: (u: Double, v: Double),
        hessianNormUpperBound m: Double
    ) -> Double? {
        guard m.isFinite, m >= 0 else { return nil }
        let e10 = (u: p1.u - p0.u, v: p1.v - p0.v)
        let e20 = (u: p2.u - p0.u, v: p2.v - p0.v)
        let determinant = e10.u * e20.v - e10.v * e20.u
        guard determinant.isFinite, determinant != 0 else { return nil }

        let inverseDeterminant = 1 / abs(determinant)
        let gradient1 = hypot(e20.v, e20.u) * inverseDeterminant
        let gradient2 = hypot(e10.v, e10.u) * inverseDeterminant
        let gradient0 = hypot(e20.v - e10.v, e10.u - e20.u) * inverseDeterminant
        let gradientNorms = [gradient0, gradient1, gradient2]
        let points = [p0, p1, p2]
        var maximumWeightedSquaredDistance = 0.0
        for base in points {
            var weightedSquaredDistance = 0.0
            for i in points.indices {
                let du = points[i].u - base.u
                let dv = points[i].v - base.v
                weightedSquaredDistance += gradientNorms[i] * (du * du + dv * dv)
            }
            maximumWeightedSquaredDistance = max(maximumWeightedSquaredDistance,
                                                  weightedSquaredDistance)
        }
        let rawDelta = m * maximumWeightedSquaredDistance / 2
        let delta = rawDelta == 0
            ? ((m > 0 && maximumWeightedSquaredDistance > 0) ? Double.leastNonzeroMagnitude : 0)
            : rawDelta.nextUp
        return delta.isFinite ? delta : nil
    }

    private static func firstDerivativeColumnErrorBounds(
        at p0: (u: Double, v: Double),
        _ p1: (u: Double, v: Double),
        _ p2: (u: Double, v: Double),
        hessianNormUpperBound m: Double
    ) -> (u: Double, v: Double)? {
        guard m.isFinite, m >= 0 else { return nil }
        let e10 = (u: p1.u - p0.u, v: p1.v - p0.v)
        let e20 = (u: p2.u - p0.u, v: p2.v - p0.v)
        let determinant = e10.u * e20.v - e10.v * e20.u
        guard determinant.isFinite, determinant != 0 else { return nil }
        let inverseDeterminant = 1 / abs(determinant)
        guard inverseDeterminant.isFinite else { return nil }
        let gradientU = [
            (e10.v - e20.v) * inverseDeterminant,
            e20.v * inverseDeterminant,
            -e10.v * inverseDeterminant
        ]
        let gradientV = [
            (e20.u - e10.u) * inverseDeterminant,
            -e20.u * inverseDeterminant,
            e10.u * inverseDeterminant
        ]
        guard gradientU.allSatisfy({ $0.isFinite }),
              gradientV.allSatisfy({ $0.isFinite }) else { return nil }
        let points = [p0, p1, p2]
        var maximumU = 0.0
        var maximumV = 0.0
        for base in points {
            var weightedU = 0.0
            var weightedV = 0.0
            for i in points.indices {
                let du = points[i].u - base.u
                let dv = points[i].v - base.v
                let squaredDistance = du * du + dv * dv
                guard squaredDistance.isFinite else { return nil }
                weightedU += abs(gradientU[i]) * squaredDistance
                weightedV += abs(gradientV[i]) * squaredDistance
            }
            guard weightedU.isFinite, weightedV.isFinite else { return nil }
            maximumU = max(maximumU, weightedU)
            maximumV = max(maximumV, weightedV)
        }
        let rawU = m * maximumU / 2
        let rawV = m * maximumV / 2
        let deltaU = rawU == 0
            ? ((m > 0 && maximumU > 0) ? Double.leastNonzeroMagnitude : 0)
            : rawU.nextUp
        let deltaV = rawV == 0
            ? ((m > 0 && maximumV > 0) ? Double.leastNonzeroMagnitude : 0)
            : rawV.nextUp
        guard deltaU.isFinite, deltaV.isFinite else { return nil }
        return (deltaU, deltaV)
    }

    private static func hasPositiveParameterOrientation(
        at p0: (u: Double, v: Double),
        _ p1: (u: Double, v: Double),
        _ p2: (u: Double, v: Double)
    ) -> Bool {
        let e10 = (u: p1.u - p0.u, v: p1.v - p0.v)
        let e20 = (u: p2.u - p0.u, v: p2.v - p0.v)
        let left = e10.u * e20.v
        let right = e10.v * e20.u
        let determinant = left - right
        let determinantMagnitude = (abs(left) + abs(right)).nextUp
        let unitRoundoff = Double.ulpOfOne / 2
        let errorFactor = ((3 + 16 * unitRoundoff) * unitRoundoff).nextUp
        let errorBound = (errorFactor * determinantMagnitude).nextUp
        return e10.u.isFinite && e10.v.isFinite && e20.u.isFinite && e20.v.isFinite
            && left.isFinite && right.isFinite && determinant.isFinite
            && determinantMagnitude.isFinite
            && determinantMagnitude >= Double.leastNormalMagnitude
            && errorBound.isFinite && determinant > errorBound
    }
}
