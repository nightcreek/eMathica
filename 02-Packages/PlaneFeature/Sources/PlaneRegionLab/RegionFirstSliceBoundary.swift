// RegionFirstSliceBoundary.swift
import MathSemantics

internal struct LeftSemicircularArc: Hashable, Sendable {
    internal let center: Point2D
    internal let radiusSquared: ExactNumber
    internal let upperEndpoint: Point2D
    internal let midpoint: Point2D
    internal let lowerEndpoint: Point2D
    internal let interiorBoundary: Boundary
    internal let space: CoordinateSpace
}

internal struct VerticalDiameterSegment: Hashable, Sendable {
    internal let upperEndpoint: Point2D
    internal let lowerEndpoint: Point2D
    internal let interiorBoundary: Boundary
    internal let space: CoordinateSpace
}

internal struct FirstSliceBoundary: Hashable, Sendable {
    internal let space: CoordinateSpace
    internal let arc: LeftSemicircularArc
    internal let diameter: VerticalDiameterSegment
    internal let endpointsBoundary: Boundary

    internal var areEndpointsIncluded: Bool { endpointsBoundary == .closed }
}

internal extension Region2D {
    func firstSliceBoundary() -> FirstSliceBoundary? {
        guard case .intersection(let lhs, let rhs) = self else { return nil }
        let pair: (Disk2D, HalfPlane2D)? = switch (lhs, rhs) {
        case (.disk(let d), .halfPlane(let h)), (.halfPlane(let h), .disk(let d)):
            (d, h)
        default:
            nil
        }
        guard let (disk, half) = pair,
              disk.space.isMath,
              disk.space == half.space,
              disk.centerX.isExactZero,
              disk.centerY.isExactZero,
              disk.radiusSquared.isExactOne,
              half.a.isStrictlyPositive,
              half.b.isExactZero,
              half.c.isExactZero,
              let zero = try? ExactNumber(numerator: 0),
              let one = try? ExactNumber(numerator: 1),
              let negOne = try? ExactNumber(numerator: -1) else {
            return nil
        }

        let space = disk.space
        let origin = Point2D(x: zero, y: zero, space: space)
        let upper = Point2D(x: zero, y: one, space: space)
        let leftMid = Point2D(x: negOne, y: zero, space: space)
        let lower = Point2D(x: zero, y: negOne, space: space)

        let arc = LeftSemicircularArc(
            center: origin,
            radiusSquared: one,
            upperEndpoint: upper,
            midpoint: leftMid,
            lowerEndpoint: lower,
            interiorBoundary: disk.boundary,
            space: space
        )
        let diameter = VerticalDiameterSegment(
            upperEndpoint: upper,
            lowerEndpoint: lower,
            interiorBoundary: half.boundary,
            space: space
        )
        let endpointsBoundary: Boundary =
            (disk.boundary == .closed && half.boundary == .closed) ? .closed : .open

        return FirstSliceBoundary(
            space: space,
            arc: arc,
            diameter: diameter,
            endpointsBoundary: endpointsBoundary
        )
    }
}

private extension ExactNumber {
    var isExactZero: Bool { numerator == 0 && denominator > 0 }
    var isExactOne: Bool { numerator > 0 && numerator == denominator }
    var isStrictlyPositive: Bool { numerator > 0 && denominator > 0 }
}
