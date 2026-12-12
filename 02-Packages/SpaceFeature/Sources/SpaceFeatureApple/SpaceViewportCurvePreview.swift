import Foundation
import SpaceFeature
import simd

/// A view-only clipped sampled polyline. Boundary points interpolate source mesh
/// segments and are not exact intersections with the underlying mathematical curve.
struct SpaceViewportCurvePreview: Sendable {
    let identity: UUID
    let vertices: [SpacePoint3D]
    let segmentIndices: [UInt32]

    static func make(
        from mesh: SpaceParametricCurveMesh,
        clippedTo domain: SpaceViewportSamplingDomain,
        cancellation: SpaceSamplingCancellation? = nil
    ) -> Self? {
        let planes = domain.inwardHalfSpaces
        guard planes.count == 6 else { return nil }
        var vertices: [SpacePoint3D] = []
        var indices: [UInt32] = []
        vertices.reserveCapacity(mesh.segmentIndices.count)
        indices.reserveCapacity(mesh.segmentIndices.count)

        for offset in stride(from: 0, to: mesh.segmentIndices.count, by: 2) {
            if offset.isMultiple(of: 512), cancellation?.isCancelled == true { return nil }
            let sourceStart = mesh.vertices[Int(mesh.segmentIndices[offset])]
            let sourceEnd = mesh.vertices[Int(mesh.segmentIndices[offset + 1])]
            guard let (start, end) = clip(
                SIMD3(sourceStart.x, sourceStart.y, sourceStart.z),
                SIMD3(sourceEnd.x, sourceEnd.y, sourceEnd.z),
                against: planes
            ) else { continue }
            guard start != end else { continue }
            let first = UInt32(vertices.count)
            vertices.append(SpacePoint3D(x: start.x, y: start.y, z: start.z))
            vertices.append(SpacePoint3D(x: end.x, y: end.y, z: end.z))
            indices.append(first)
            indices.append(first + 1)
        }
        return Self(identity: UUID(), vertices: vertices, segmentIndices: indices)
    }

    private static func clip(
        _ sourceStart: SIMD3<Double>, _ sourceEnd: SIMD3<Double>,
        against planes: [SpaceViewportSamplingDomain.Plane]
    ) -> (SIMD3<Double>, SIMD3<Double>)? {
        var start = sourceStart
        var end = sourceEnd
        for plane in planes {
            let coordinateScale = max(
                abs(start.x), abs(start.y), abs(start.z),
                abs(end.x), abs(end.y), abs(end.z),
                abs(plane.anchor.x), abs(plane.anchor.y), abs(plane.anchor.z)
            )
            guard coordinateScale.isFinite else { return nil }
            guard coordinateScale > 0 else { continue }
            let startDistance = plane.scaledSignedDistance(to: start, coordinateScale: coordinateScale)
            let endDistance = plane.scaledSignedDistance(to: end, coordinateScale: coordinateScale)
            let startInside = startDistance <= 0
            let endInside = endDistance <= 0
            guard startInside || endInside else { return nil }
            guard startInside != endInside else { continue }
            guard let intersection = intersection(
                start, startDistance, end, endDistance
            ) else { return nil }
            if startInside {
                end = intersection
            } else {
                start = intersection
            }
        }
        return (start, end)
    }

    private static func intersection(
        _ start: SIMD3<Double>, _ startDistance: Double,
        _ end: SIMD3<Double>, _ endDistance: Double
    ) -> SIMD3<Double>? {
        let startMagnitude = abs(startDistance)
        let endMagnitude = abs(endDistance)
        let larger = max(startMagnitude, endMagnitude)
        guard larger.isFinite, larger > 0 else { return nil }
        let smallerToLarger = min(startMagnitude, endMagnitude) / larger
        guard smallerToLarger.isFinite else { return nil }
        let fraction = smallerToLarger / (1 + smallerToLarger)
        let point: SIMD3<Double>
        if startMagnitude <= endMagnitude {
            point = start * (1 - fraction) + end * fraction
        } else {
            point = end * (1 - fraction) + start * fraction
        }
        guard point.x.isFinite, point.y.isFinite, point.z.isFinite else { return nil }
        return point
    }
}
