import SceneKit
import simd

struct SpaceSceneOverviewBounds: Equatable {
    private(set) var minimum = SIMD3<Float>(repeating: .infinity)
    private(set) var maximum = SIMD3<Float>(repeating: -.infinity)

    var isEmpty: Bool { minimum.x.isInfinite }

    mutating func include(_ position: SCNVector3) {
        guard position.x.isFinite, position.y.isFinite, position.z.isFinite else { return }
        let value = SIMD3(Float(position.x), Float(position.y), Float(position.z))
        minimum = simd_min(minimum, value)
        maximum = simd_max(maximum, value)
    }

    var framingPositions: [SCNVector3] {
        guard !isEmpty else { return [] }
        return [
            SCNVector3(minimum.x, minimum.y, minimum.z),
            SCNVector3(minimum.x, minimum.y, maximum.z),
            SCNVector3(minimum.x, maximum.y, minimum.z),
            SCNVector3(minimum.x, maximum.y, maximum.z),
            SCNVector3(maximum.x, minimum.y, minimum.z),
            SCNVector3(maximum.x, minimum.y, maximum.z),
            SCNVector3(maximum.x, maximum.y, minimum.z),
            SCNVector3(maximum.x, maximum.y, maximum.z),
        ]
    }
}

struct SpaceSceneOverviewMeshBoundsCache {
    private var meshRevisions: Set<UUID>?
    private var displayScale: Double?
    private var cachedBounds = SpaceSceneOverviewBounds()

    mutating func resolve(
        meshRevisions nextMeshRevisions: Set<UUID>,
        displayScale nextDisplayScale: Double,
        compute: () -> SpaceSceneOverviewBounds
    ) -> SpaceSceneOverviewBounds {
        guard meshRevisions != nextMeshRevisions || displayScale != nextDisplayScale else {
            return cachedBounds
        }
        meshRevisions = nextMeshRevisions
        displayScale = nextDisplayScale
        cachedBounds = compute()
        return cachedBounds
    }
}
