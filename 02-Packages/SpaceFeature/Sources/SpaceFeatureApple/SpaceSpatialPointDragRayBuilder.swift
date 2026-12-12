import Geometry
import SceneKit

enum SpaceSpatialPointDragRayBuilder {
    static func make(near: SCNVector3, far: SCNVector3) -> SpatialRay3D? {
        guard [near.x, near.y, near.z, far.x, far.y, far.z].allSatisfy(\.isFinite),
              let origin = SpatialPoint3D(x: Double(near.x), y: Double(near.y), z: Double(near.z)),
              let direction = SpatialVector3D(
                x: Double(far.x) - Double(near.x),
                y: Double(far.y) - Double(near.y),
                z: Double(far.z) - Double(near.z)
              ) else { return nil }
        return SpatialRay3D(origin: origin, direction: direction)
    }
}
