import Foundation
import Geometry
import SpaceFeature

enum SpaceSpatialPointDragPolicy {
    /// Keeps the ray-plane denominator amplification at or below 100.
    /// This is an experimental interaction cutoff, not a geometric error bound.
    static let minimumIncidence = 0.01
    static let rejectionMessage =
        "the pointer ray is too close to parallel with the selected plane; move the camera or choose another plane."
    static let accuracyRejectionMessage =
        "the ray-plane solver's arithmetic error is unknown or exceeds half a decimal step; change the view or constraint."

    static func accepts(incidence: Double) -> Bool {
        incidence.isFinite && incidence >= minimumIncidence
    }

    static func mappedRadius(_ radius: Double, center: Double, scale: Double) -> Double? {
        guard radius.isFinite, radius >= 0, center.isFinite, scale.isFinite, scale > 0 else { return nil }
        if scale == 1 { return radius }
        let scaledRadius = radius / scale
        let mappedCenter = center / scale
        guard scaledRadius.isFinite, mappedCenter.isFinite else { return nil }
        let propagatedRadius = scaledRadius.nextUp
        let upper = (propagatedRadius + mappedCenter.ulp).nextUp
        return upper.isFinite ? upper : nil
    }
}

enum SpaceSpatialPointDragConstraintPlane {
    static func make(
        through anchor: SpatialPoint3D,
        constraint: SpatialPointMoveConstraint
    ) -> SpatialPlane3D? {
        let normal: SpatialVector3D
        switch constraint {
        case .xy: normal = SpatialVector3D(x: 0, y: 1, z: 0)!
        case .xz: normal = SpatialVector3D(x: 0, y: 0, z: 1)!
        case .yz: normal = SpatialVector3D(x: 1, y: 0, z: 0)!
        }
        return SpatialPlane3D(point: anchor, normal: normal)
    }
}
