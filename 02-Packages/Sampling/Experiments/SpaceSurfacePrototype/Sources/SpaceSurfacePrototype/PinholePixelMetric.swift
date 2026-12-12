import Foundation

/// Conditional perspective metric for points inside a caller-supplied convex
/// camera-space box: z >= minimumDepth, |x| <= maximumAbsoluteX,
/// |y| <= maximumAbsoluteY. The box must contain both compared points.
struct PinholePixelMetric: Sendable {
    let focalLengthXPixels: Double
    let focalLengthYPixels: Double
    let minimumDepth: Double
    let maximumAbsoluteX: Double
    let maximumAbsoluteY: Double

    /// Frobenius-norm upper bound for the pinhole projection Jacobian over the
    /// declared box. `nextUp` guards ordinary round-to-nearest arithmetic; this
    /// is not an end-to-end directed-rounding certificate.
    func jacobianFrobeniusUpperBound() -> Double? {
        guard focalLengthXPixels.isFinite, focalLengthXPixels > 0,
              focalLengthYPixels.isFinite, focalLengthYPixels > 0,
              minimumDepth.isFinite, minimumDepth > 0,
              maximumAbsoluteX.isFinite, maximumAbsoluteX >= 0,
              maximumAbsoluteY.isFinite, maximumAbsoluteY >= 0 else { return nil }

        guard let fxOverZ = Self.dividedUp(focalLengthXPixels, by: minimumDepth),
              let fyOverZ = Self.dividedUp(focalLengthYPixels, by: minimumDepth),
              let fxX = Self.multipliedUp(focalLengthXPixels, maximumAbsoluteX),
              let fyY = Self.multipliedUp(focalLengthYPixels, maximumAbsoluteY),
              let fxXOverZ = Self.dividedUp(fxX, by: minimumDepth),
              let fyYOverZ = Self.dividedUp(fyY, by: minimumDepth),
              let fxXOverZ2 = Self.dividedUp(fxXOverZ, by: minimumDepth),
              let fyYOverZ2 = Self.dividedUp(fyYOverZ, by: minimumDepth),
              let rowX = Self.hypotUp(fxOverZ, fxXOverZ2),
              let rowY = Self.hypotUp(fyOverZ, fyYOverZ2),
              let result = Self.hypotUp(rowX, rowY) else { return nil }
        return result
    }

    /// Sufficient world-space tolerance for a requested pixel tolerance, under
    /// the same fixed projection and convex camera-space enclosure.
    func worldTolerance(forPixelTolerance pixelTolerance: Double) -> Double? {
        guard pixelTolerance.isFinite, pixelTolerance > 0,
              let lipschitz = jacobianFrobeniusUpperBound() else { return nil }
        let quotient = pixelTolerance / lipschitz
        guard quotient.isFinite, quotient > 0 else { return nil }
        let conservative = quotient.nextDown
        return conservative > 0 ? conservative : nil
    }

    func project(_ point: Vector3) -> (x: Double, y: Double)? {
        guard point.x.isFinite, point.y.isFinite, point.z.isFinite,
              point.z >= minimumDepth,
              abs(point.x) <= maximumAbsoluteX,
              abs(point.y) <= maximumAbsoluteY else { return nil }
        let x = focalLengthXPixels * point.x / point.z
        let y = -focalLengthYPixels * point.y / point.z
        guard x.isFinite, y.isFinite else { return nil }
        return (x, y)
    }

    private static func multipliedUp(_ lhs: Double, _ rhs: Double) -> Double? {
        if lhs == 0 || rhs == 0 { return 0 }
        let value = lhs * rhs
        guard value.isFinite, value >= 0 else { return nil }
        return value.nextUp
    }

    private static func dividedUp(_ numerator: Double, by denominator: Double) -> Double? {
        guard denominator > 0 else { return nil }
        if numerator == 0 { return 0 }
        let value = numerator / denominator
        guard value.isFinite, value >= 0 else { return nil }
        return value.nextUp
    }

    private static func hypotUp(_ lhs: Double, _ rhs: Double) -> Double? {
        let value = hypot(lhs, rhs)
        guard value.isFinite, value >= 0 else { return nil }
        return value == 0 ? 0 : value.nextUp
    }
}
