import Foundation

/// A finite, approximate point in a three-dimensional coordinate frame.
/// This value is computational evidence and is not an exact Geometry definition.
public struct SpatialPoint3D: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let z: Double

    public init?(x: Double, y: Double, z: Double) {
        guard x.isFinite, y.isFinite, z.isFinite else { return nil }
        self.x = x
        self.y = y
        self.z = z
    }
}

/// A finite direction vector. Rays and planes normalize it when they are created.
public struct SpatialVector3D: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let z: Double

    public init?(x: Double, y: Double, z: Double) {
        guard x.isFinite, y.isFinite, z.isFinite else { return nil }
        self.x = x
        self.y = y
        self.z = z
    }

    fileprivate var normalized: Self? {
        let scale = max(abs(x), abs(y), abs(z))
        guard scale > 0 else { return nil }
        let sx = x / scale
        let sy = y / scale
        let sz = z / scale
        let length = hypot(hypot(sx, sy), sz)
        guard length.isFinite, length > 0 else { return nil }
        return Self(x: sx / length, y: sy / length, z: sz / length)
    }
}

/// A forward ray in a declared spatial coordinate frame.
public struct SpatialRay3D: Equatable, Sendable {
    public let origin: SpatialPoint3D
    public let direction: SpatialVector3D

    public init?(origin: SpatialPoint3D, direction: SpatialVector3D) {
        guard let direction = direction.normalized else { return nil }
        self.origin = origin
        self.direction = direction
    }
}

/// An infinite plane defined by one point and a nonzero normal.
public struct SpatialPlane3D: Equatable, Sendable {
    public let point: SpatialPoint3D
    public let normal: SpatialVector3D

    public init?(point: SpatialPoint3D, normal: SpatialVector3D) {
        guard let normal = normal.normalized else { return nil }
        self.point = point
        self.normal = normal
    }
}

/// The finite-precision result of intersecting a ray with an explicit plane.
/// `incidence` is |ray direction · plane normal|; callers can use it to reject
/// poorly conditioned near-parallel pointer updates without a global epsilon.
public struct SpatialRayPlaneIntersection: Equatable, Sendable {
    public let point: SpatialPoint3D
    public let rayDistance: Double
    public let incidence: Double
    /// Optional absolute error enclosure for arithmetic on the represented ray/plane inputs.
    /// It excludes error introduced before those inputs were constructed (for example, camera unprojection).
    /// A nil value means this implementation could not certify a finite bound.
    public let arithmeticErrorBound: SpatialRayPlaneArithmeticErrorBound?

    fileprivate init(
        point: SpatialPoint3D,
        rayDistance: Double,
        incidence: Double,
        arithmeticErrorBound: SpatialRayPlaneArithmeticErrorBound?
    ) {
        self.point = point
        self.rayDistance = rayDistance
        self.incidence = incidence
        self.arithmeticErrorBound = arithmeticErrorBound
    }
}

/// Coordinate-wise absolute radii enclosing arithmetic error around a ray-plane result.
public struct SpatialPoint3DErrorRadius: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let z: Double

    public init?(x: Double, y: Double, z: Double) {
        guard x.isFinite, y.isFinite, z.isFinite, x >= 0, y >= 0, z >= 0 else { return nil }
        self.x = x
        self.y = y
        self.z = z
    }
}

/// Absolute arithmetic error bounds for the returned ray parameter and hit coordinates.
public struct SpatialRayPlaneArithmeticErrorBound: Equatable, Sendable {
    /// Radius around `rayDistance`, in the ray's parameter units.
    public let rayDistance: Double
    /// Coordinate-wise radii around `point`, in the plane's coordinate frame.
    public let point: SpatialPoint3DErrorRadius

    fileprivate init?(rayDistance: Double, point: SpatialPoint3DErrorRadius) {
        guard rayDistance.isFinite, rayDistance >= 0 else { return nil }
        self.rayDistance = rayDistance
        self.point = point
    }
}

public enum SpatialRayPlaneIntersectionError: Error, Equatable, Sendable {
    case parallel
    case containedInPlane
    case behindRay
    case nonFiniteResult
}

/// Computes the forward intersection of a normalized ray and an explicit plane.
/// No depth plane is inferred and the approximate result is not an exact point definition.
public enum SpatialInteractionSolver {
    public static func intersect(
        ray: SpatialRay3D,
        plane: SpatialPlane3D
    ) -> Result<SpatialRayPlaneIntersection, SpatialRayPlaneIntersectionError> {
        let direction = ray.direction
        let normal = plane.normal
        let denominator = direction.x * normal.x + direction.y * normal.y + direction.z * normal.z
        guard denominator.isFinite else { return .failure(.nonFiniteResult) }

        let denominatorError = dotRoundoffBound(
            direction.x, direction.y, direction.z,
            normal.x, normal.y, normal.z,
            inputErrors: (0, 0, 0)
        )

        let dx = plane.point.x - ray.origin.x
        let dy = plane.point.y - ray.origin.y
        let dz = plane.point.z - ray.origin.z
        let directOffset = dx * normal.x + dy * normal.y + dz * normal.z
        let signedOffset: Double
        let signedOffsetError: Double?
        if dx.isFinite, dy.isFinite, dz.isFinite, directOffset.isFinite {
            signedOffset = directOffset
            signedOffsetError = dotRoundoffBound(
                dx, dy, dz,
                normal.x, normal.y, normal.z,
                inputErrors: (dx.ulp, dy.ulp, dz.ulp)
            )
        } else {
            guard let scaledOffset = scaledSignedOffset(from: ray.origin, to: plane.point, normal: normal) else {
                return .failure(.nonFiniteResult)
            }
            signedOffset = scaledOffset
            signedOffsetError = nil
        }
        guard signedOffset.isFinite else { return .failure(.nonFiniteResult) }
        guard denominator != 0 else {
            return .failure(signedOffset == 0 ? .containedInPlane : .parallel)
        }

        let distance = signedOffset / denominator
        guard distance.isFinite else { return .failure(.nonFiniteResult) }
        guard distance >= 0 else { return .failure(.behindRay) }

        guard let point = SpatialPoint3D(
            x: ray.origin.x + distance * direction.x,
            y: ray.origin.y + distance * direction.y,
            z: ray.origin.z + distance * direction.z
        ) else { return .failure(.nonFiniteResult) }

        let arithmeticErrorBound = certifiedErrorBound(
            numerator: signedOffset,
            numeratorError: signedOffsetError,
            denominator: denominator,
            denominatorError: denominatorError,
            distance: distance,
            ray: ray
        )

        return .success(SpatialRayPlaneIntersection(
            point: point,
            rayDistance: distance,
            incidence: abs(denominator),
            arithmeticErrorBound: arithmeticErrorBound
        ))
    }

    /// Bounds each rounded operation with one full ulp, then rounds positive bound sums/products upward.
    /// This deliberately overestimates the standard round-to-nearest error, including subnormal results.
    private static func dotRoundoffBound(
        _ ax: Double, _ ay: Double, _ az: Double,
        _ bx: Double, _ by: Double, _ bz: Double,
        inputErrors: (Double, Double, Double)
    ) -> Double? {
        let termX = ax * bx
        let termY = ay * by
        let termZ = az * bz
        guard termX.isFinite, termY.isFinite, termZ.isFinite,
              let propagatedX = upwardProduct(abs(bx), inputErrors.0),
              let propagatedY = upwardProduct(abs(by), inputErrors.1),
              let propagatedZ = upwardProduct(abs(bz), inputErrors.2),
              let errorX = upwardSum(propagatedX, termX.ulp),
              let errorY = upwardSum(propagatedY, termY.ulp),
              let errorZ = upwardSum(propagatedZ, termZ.ulp) else { return nil }
        let first = termX + termY
        let second = first + termZ
        guard first.isFinite, second.isFinite,
              let firstError = upwardSum(errorX, errorY),
              let firstErrorWithSum = upwardSum(firstError, first.ulp),
              let secondError = upwardSum(firstErrorWithSum, errorZ),
              let completeError = upwardSum(secondError, second.ulp) else { return nil }
        return completeError
    }

    private static func certifiedErrorBound(
        numerator: Double,
        numeratorError: Double?,
        denominator: Double,
        denominatorError: Double?,
        distance: Double,
        ray: SpatialRay3D
    ) -> SpatialRayPlaneArithmeticErrorBound? {
        guard let numeratorError, let denominatorError,
              let numeratorInterval = interval(around: numerator, radius: numeratorError),
              let denominatorInterval = interval(around: denominator, radius: denominatorError),
              denominatorInterval.lower > 0 || denominatorInterval.upper < 0,
              let distanceInterval = quotient(numeratorInterval, denominatorInterval),
              let distanceRadius = radius(of: distance, enclosing: distanceInterval),
              let xInterval = coordinateInterval(origin: ray.origin.x, direction: ray.direction.x, distance: distanceInterval),
              let yInterval = coordinateInterval(origin: ray.origin.y, direction: ray.direction.y, distance: distanceInterval),
              let zInterval = coordinateInterval(origin: ray.origin.z, direction: ray.direction.z, distance: distanceInterval),
              let xRadius = radius(of: ray.origin.x + distance * ray.direction.x, enclosing: xInterval),
              let yRadius = radius(of: ray.origin.y + distance * ray.direction.y, enclosing: yInterval),
              let zRadius = radius(of: ray.origin.z + distance * ray.direction.z, enclosing: zInterval),
              let pointRadius = SpatialPoint3DErrorRadius(x: xRadius, y: yRadius, z: zRadius) else { return nil }
        return SpatialRayPlaneArithmeticErrorBound(rayDistance: distanceRadius, point: pointRadius)
    }

    private struct Interval {
        let lower: Double
        let upper: Double
    }

    private static func interval(around value: Double, radius: Double) -> Interval? {
        guard let lower = outwardDown(value - radius),
              let upper = outwardUp(value + radius) else { return nil }
        return Interval(lower: lower, upper: upper)
    }

    private static func quotient(_ numerator: Interval, _ denominator: Interval) -> Interval? {
        guard let lowerLower = quotientBounds(numerator.lower, denominator.lower),
              let lowerUpper = quotientBounds(numerator.lower, denominator.upper),
              let upperLower = quotientBounds(numerator.upper, denominator.lower),
              let upperUpper = quotientBounds(numerator.upper, denominator.upper) else { return nil }
        return Interval(
            lower: min(min(lowerLower.lower, lowerUpper.lower), min(upperLower.lower, upperUpper.lower)),
            upper: max(max(lowerLower.upper, lowerUpper.upper), max(upperLower.upper, upperUpper.upper))
        )
    }

    private static func quotientBounds(_ numerator: Double, _ denominator: Double) -> Interval? {
        guard denominator != 0,
              let lower = outwardDown(numerator / denominator),
              let upper = outwardUp(numerator / denominator) else { return nil }
        return Interval(lower: lower, upper: upper)
    }

    private static func coordinateInterval(origin: Double, direction: Double, distance: Interval) -> Interval? {
        guard let aLow = outwardDown(distance.lower * direction),
              let aHigh = outwardUp(distance.lower * direction),
              let bLow = outwardDown(distance.upper * direction),
              let bHigh = outwardUp(distance.upper * direction),
              let lower = outwardDown(origin + min(aLow, bLow)),
              let upper = outwardUp(origin + max(aHigh, bHigh)) else { return nil }
        return Interval(lower: lower, upper: upper)
    }

    private static func radius(of value: Double, enclosing interval: Interval) -> Double? {
        guard value.isFinite else { return nil }
        let lowerRadius = abs(value - interval.lower)
        let upperRadius = abs(interval.upper - value)
        guard lowerRadius.isFinite, upperRadius.isFinite else { return nil }
        let radius = max(lowerRadius, upperRadius).nextUp
        return radius.isFinite ? radius : nil
    }

    private static func upwardSum(_ lhs: Double, _ rhs: Double) -> Double? {
        let sum = lhs + rhs
        guard sum.isFinite, sum >= 0 else { return nil }
        let upper = sum.nextUp
        return upper.isFinite ? upper : nil
    }

    private static func upwardProduct(_ lhs: Double, _ rhs: Double) -> Double? {
        guard lhs >= 0, rhs >= 0 else { return nil }
        let product = lhs * rhs
        guard product.isFinite else { return nil }
        if product == 0, lhs > 0, rhs > 0 { return Double.leastNonzeroMagnitude }
        let upper = product.nextUp
        return upper.isFinite ? upper : nil
    }

    private static func outwardDown(_ value: Double) -> Double? {
        guard value.isFinite else { return nil }
        let result = value.nextDown
        return result.isFinite ? result : nil
    }

    private static func outwardUp(_ value: Double) -> Double? {
        guard value.isFinite else { return nil }
        let result = value.nextUp
        return result.isFinite ? result : nil
    }

    /// Avoids overflowing finite point differences or projection sums before terms cancel.
    /// Ordinary coordinates keep the direct path's precision. If scaling erases a nonzero normal
    /// contribution, fail closed.
    private static func scaledSignedOffset(
        from origin: SpatialPoint3D,
        to point: SpatialPoint3D,
        normal: SpatialVector3D
    ) -> Double? {
        let scale = [
            abs(origin.x), abs(origin.y), abs(origin.z),
            abs(point.x), abs(point.y), abs(point.z)
        ].max() ?? 0
        guard scale > 0 else { return 0 }

        let axes: [(point: Double, origin: Double, normal: Double)] = [
            (point.x, origin.x, normal.x),
            (point.y, origin.y, normal.y),
            (point.z, origin.z, normal.z),
        ]
        var normalizedOffset = 0.0
        for axis in axes {
            let scaledPoint = axis.point / scale
            let scaledOrigin = axis.origin / scale
            let scaledDifference = scaledPoint - scaledOrigin
            if scaledDifference == 0, axis.point != axis.origin, axis.normal != 0 {
                return nil
            }
            normalizedOffset += scaledDifference * axis.normal
        }
        let result = normalizedOffset * scale
        return result.isFinite ? result : nil
    }
}
