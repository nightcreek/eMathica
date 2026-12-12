import Foundation
import SceneKit
import SpaceFeature
import simd

struct SpaceViewportPreviewFreshness: Equatable, Sendable {
    enum State: Equatable, Sendable {
        case unavailable
        case stale
        case current
    }

    private(set) var state: State = .unavailable

    mutating func requestStarted(retainingCandidate: Bool) {
        state = retainingCandidate ? .stale : .unavailable
    }

    mutating func candidateAccepted() {
        state = .current
    }

    mutating func clear() {
        state = .unavailable
    }
}

/// View-only clipped triangles. Vertices on a clipping plane are interpolants on the
/// sampled mesh, not exact intersections with the underlying mathematical surface.
struct SpaceViewportSurfacePreview: Sendable {
    let identity: UUID
    let vertices: [SpacePoint3D]
    let triangleIndices: [UInt32]
    let normalData: Data

    init(identity: UUID, vertices: [SpacePoint3D], triangleIndices: [UInt32], normalData: Data = Data()) {
        self.identity = identity
        self.vertices = vertices
        self.triangleIndices = triangleIndices
        self.normalData = normalData
    }

    static func make(
        from mesh: SpaceSurfaceMesh,
        clippedTo domain: SpaceViewportSamplingDomain,
        cancellation: SpaceSamplingCancellation? = nil
    ) -> Self? {
        make(
            vertices: mesh.vertices,
            triangleIndices: mesh.triangleIndices,
            sceneAxisScale: SIMD3(1, 1, mesh.displayHeightScale),
            clippedTo: domain,
            cancellation: cancellation
        )
    }

    static func make(
        from mesh: any SpaceTriangleMesh,
        clippedTo domain: SpaceViewportSamplingDomain,
        cancellation: SpaceSamplingCancellation? = nil
    ) -> Self? {
        make(
            vertices: mesh.vertices,
            triangleIndices: mesh.triangleIndices,
            sceneAxisScale: SIMD3(repeating: mesh.displayCoordinateScale),
            clippedTo: domain,
            cancellation: cancellation
        )
    }

    private static func make(
        vertices sourceVertices: [SpacePoint3D],
        triangleIndices sourceIndices: [UInt32],
        sceneAxisScale: SIMD3<Double>,
        clippedTo domain: SpaceViewportSamplingDomain,
        cancellation: SpaceSamplingCancellation?
    ) -> Self? {
        let planes = domain.inwardHalfSpaces
        guard planes.count == 6,
              sceneAxisScale.x.isFinite, sceneAxisScale.x > 0,
              sceneAxisScale.y.isFinite, sceneAxisScale.y > 0,
              sceneAxisScale.z.isFinite, sceneAxisScale.z > 0 else { return nil }
        var vertices: [SpacePoint3D] = []
        var indices: [UInt32] = []
        vertices.reserveCapacity(sourceVertices.count)
        indices.reserveCapacity(sourceIndices.count)
        var vertexIndices: [SpaceViewportPreviewVertexKey: UInt32] = [:]
        vertexIndices.reserveCapacity(sourceVertices.count)
        func index(for point: SpacePoint3D) -> UInt32 {
            let key = SpaceViewportPreviewVertexKey(point)
            if let index = vertexIndices[key] { return index }
            let index = UInt32(vertices.count)
            vertices.append(point)
            vertexIndices[key] = index
            return index
        }
        var polygon: [SIMD3<Double>] = []
        var scratch: [SIMD3<Double>] = []
        var polygonIndices: [UInt32] = []
        polygon.reserveCapacity(9)
        scratch.reserveCapacity(9)
        polygonIndices.reserveCapacity(9)
        var vertexOutsideCodes: [UInt8] = []
        vertexOutsideCodes.reserveCapacity(sourceVertices.count)
        let planeAnchorScales = planes.map { plane in
            max(abs(plane.anchor.x), abs(plane.anchor.y), abs(plane.anchor.z))
        }
        for (index, vertex) in sourceVertices.enumerated() {
            if index.isMultiple(of: 3_072), cancellation?.isCancelled == true { return nil }
            let coordinate = point(vertex)
            let pointScale = max(abs(coordinate.x), abs(coordinate.y), abs(coordinate.z))
            var outsideCode: UInt8 = 0
            for planeIndex in planes.indices {
                let plane = planes[planeIndex]
                let coordinateScale = max(pointScale, planeAnchorScales[planeIndex])
                guard coordinateScale.isFinite else { return nil }
                if coordinateScale > 0,
                   plane.scaledSignedDistance(to: coordinate, coordinateScale: coordinateScale) > 0 {
                    outsideCode |= UInt8(1 << planeIndex)
                }
            }
            vertexOutsideCodes.append(outsideCode)
        }
        for offset in stride(from: 0, to: sourceIndices.count, by: 3) {
            if offset.isMultiple(of: 3_072), cancellation?.isCancelled == true { return nil }
            let sourceA = Int(sourceIndices[offset])
            let sourceB = Int(sourceIndices[offset + 1])
            let sourceC = Int(sourceIndices[offset + 2])
            let codeA = vertexOutsideCodes[sourceA]
            let codeB = vertexOutsideCodes[sourceB]
            let codeC = vertexOutsideCodes[sourceC]
            // A shared outside half-space excludes the whole triangle's convex hull.
            if codeA & codeB & codeC != 0 {
                continue
            }
            // A triangle's convex hull is contained when all three vertices satisfy every half-space.
            if codeA == 0, codeB == 0, codeC == 0 {
                indices.append(index(for: sourceVertices[sourceA]))
                indices.append(index(for: sourceVertices[sourceB]))
                indices.append(index(for: sourceVertices[sourceC]))
                continue
            }
            polygon.removeAll(keepingCapacity: true)
            polygon.append(point(sourceVertices[sourceA]))
            polygon.append(point(sourceVertices[sourceB]))
            polygon.append(point(sourceVertices[sourceC]))
            var polygonCoordinateScale = polygon.reduce(0.0) { scale, vertex in
                max(scale, abs(vertex.x), abs(vertex.y), abs(vertex.z))
            }
            for plane in planes where !polygon.isEmpty {
                scratch.removeAll(keepingCapacity: true)
                polygonCoordinateScale = clip(
                    polygon, into: &scratch, against: plane,
                    polygonCoordinateScale: polygonCoordinateScale
                )
                swap(&polygon, &scratch)
            }
            guard polygon.count >= 3 else { continue }
            polygonIndices.removeAll(keepingCapacity: true)
            for point in polygon {
                polygonIndices.append(index(for: SpacePoint3D(x: point.x, y: point.y, z: point.z)))
            }
            let root = polygonIndices[0]
            for index in 1..<(polygonIndices.count - 1) {
                indices.append(root)
                indices.append(polygonIndices[index])
                indices.append(polygonIndices[index + 1])
            }
        }
        let sceneVertices = vertices.map {
            SCNVector3(
                $0.x * sceneAxisScale.x,
                $0.z * sceneAxisScale.z,
                $0.y * sceneAxisScale.y
            )
        }
        var renderableIndices: [UInt32] = []
        renderableIndices.reserveCapacity(indices.count)
        for offset in stride(from: 0, to: indices.count, by: 3) {
            let first = indices[offset]
            let second = indices[offset + 1]
            let third = indices[offset + 2]
            guard hasNonzeroSceneArea(
                sceneVertices[Int(first)], sceneVertices[Int(second)], sceneVertices[Int(third)]
            ) else { continue }
            renderableIndices.append(contentsOf: [first, second, third])
        }
        var sceneIndices: [UInt32] = []
        sceneIndices.reserveCapacity(renderableIndices.count)
        for offset in stride(from: 0, to: renderableIndices.count, by: 3) {
            sceneIndices.append(renderableIndices[offset])
            sceneIndices.append(renderableIndices[offset + 2])
            sceneIndices.append(renderableIndices[offset + 1])
        }
        guard let normalData = SpaceSceneGeometry.normalData(
            vertices: sceneVertices, indices: sceneIndices, cancellation: cancellation
        ) else { return nil }
        return Self(identity: UUID(), vertices: vertices, triangleIndices: renderableIndices, normalData: normalData)
    }

    private static func hasNonzeroSceneArea(_ a: SCNVector3, _ b: SCNVector3, _ c: SCNVector3) -> Bool {
        // SceneKit exposes CGFloat coordinates, while its rendered vertex path is
        // Float-backed. Test the quantized coordinates so clipping does not emit
        // triangles that collapse after the renderer converts them.
        let quantizedA = SIMD3<Double>(Double(Float(a.x)), Double(Float(a.y)), Double(Float(a.z)))
        let quantizedB = SIMD3<Double>(Double(Float(b.x)), Double(Float(b.y)), Double(Float(b.z)))
        let quantizedC = SIMD3<Double>(Double(Float(c.x)), Double(Float(c.y)), Double(Float(c.z)))
        // Overflow is handled by the existing scene representability gate; this
        // check is limited to finite coordinates whose distinct values collapse.
        guard quantizedA.x.isFinite, quantizedA.y.isFinite, quantizedA.z.isFinite,
              quantizedB.x.isFinite, quantizedB.y.isFinite, quantizedB.z.isFinite,
              quantizedC.x.isFinite, quantizedC.y.isFinite, quantizedC.z.isFinite else { return true }
        let edgeAB = quantizedB - quantizedA
        let edgeAC = quantizedC - quantizedA
        let scale = max(
            abs(edgeAB.x), abs(edgeAB.y), abs(edgeAB.z),
            abs(edgeAC.x), abs(edgeAC.y), abs(edgeAC.z)
        )
        guard scale.isFinite, scale > 0 else { return false }
        let normalizedArea = simd_cross(edgeAB / scale, edgeAC / scale)
        return max(abs(normalizedArea.x), abs(normalizedArea.y), abs(normalizedArea.z)) > 0
    }

    private static func point(_ value: SpacePoint3D) -> SIMD3<Double> {
        SIMD3(value.x, value.y, value.z)
    }

    private static func clip(
        _ polygon: [SIMD3<Double>], into result: inout [SIMD3<Double>],
        against plane: SpaceViewportSamplingDomain.Plane,
        polygonCoordinateScale: Double
    ) -> Double {
        guard let first = polygon.first else { return 0 }
        let coordinateScale = max(
            polygonCoordinateScale,
            abs(plane.anchor.x), abs(plane.anchor.y), abs(plane.anchor.z)
        )
        guard coordinateScale.isFinite, coordinateScale > 0 else { return 0 }
        var previous = polygon.last ?? first
        var previousDistance = plane.scaledSignedDistance(to: previous, coordinateScale: coordinateScale)
        var resultCoordinateScale = 0.0
        for current in polygon {
            let currentDistance = plane.scaledSignedDistance(to: current, coordinateScale: coordinateScale)
            let previousInside = previousDistance <= 0
            let currentInside = currentDistance <= 0
            if previousInside != currentInside {
                let previousMagnitude = abs(previousDistance)
                let currentMagnitude = abs(currentDistance)
                let smallerToLargerRatio = min(previousMagnitude, currentMagnitude)
                    / max(previousMagnitude, currentMagnitude)
                if smallerToLargerRatio.isFinite {
                    let fraction = smallerToLargerRatio / (1 + smallerToLargerRatio)
                    let intersection: SIMD3<Double>
                    if previousMagnitude <= currentMagnitude {
                        intersection = previous * (1 - fraction) + current * fraction
                    } else {
                        intersection = current * (1 - fraction) + previous * fraction
                    }
                    result.append(intersection)
                    resultCoordinateScale = max(
                        resultCoordinateScale,
                        abs(intersection.x), abs(intersection.y), abs(intersection.z)
                    )
                }
            }
            if currentInside {
                result.append(current)
                resultCoordinateScale = max(resultCoordinateScale, abs(current.x), abs(current.y), abs(current.z))
            }
            previous = current
            previousDistance = currentDistance
        }
        return resultCoordinateScale
    }
}

private struct SpaceViewportPreviewVertexKey: Hashable {
    let x: Double
    let y: Double
    let z: Double

    init(_ point: SpacePoint3D) {
        x = point.x
        y = point.y
        z = point.z
    }
}

/// Conservative one-entry display-result reuse. This checks the sampled parameter window,
/// view basis, and requested empirical grid density; it does not certify mathematical error.
enum SpaceViewportSampleReuse {
    static func requestedSubdivisions(
        authoredSubdivisions: Int,
        cachedMesh: SpaceSurfaceMesh?,
        sampledFor previous: SpaceViewportSamplingDomain?,
        current: SpaceViewportSamplingDomain
    ) -> Int {
        let base = min(max(authoredSubdivisions, 3), 256)
        guard let cachedMesh, let previous else { return base }

        let cachedSubdivisions = min(max(cachedMesh.gridSideLength - 1, base), 256)
        let pixelScale = current.targetScreenSidePixels / previous.targetScreenSidePixels
        guard pixelScale.isFinite else { return 256 }

        let scaled = ceil(Double(cachedSubdivisions) * pixelScale)
        guard scaled.isFinite, scaled < 256 else { return 256 }
        return max(base, Int(scaled))
    }

    static func canReuse(
        _ mesh: SpaceSurfaceMesh,
        sampledFor previous: SpaceViewportSamplingDomain,
        current: SpaceViewportSamplingDomain,
        requiredWindow: (x: ClosedRange<Double>, y: ClosedRange<Double>),
        requiredSubdivisions: Int? = nil
    ) -> Bool {
        let currentSubdivisions = max(mesh.gridSideLength - 1, 0)
        guard currentSubdivisions >= (requiredSubdivisions ?? currentSubdivisions),
              current.targetWorldSide >= previous.targetWorldSide,
              aligned(previous.mathematicalCorners, current.mathematicalCorners) else {
            return false
        }
        let epsilonX = max(max(abs(mesh.xDomain.lowerBound), abs(mesh.xDomain.upperBound)), 1) * 8 * Double.ulpOfOne
        let epsilonY = max(max(abs(mesh.yDomain.lowerBound), abs(mesh.yDomain.upperBound)), 1) * 8 * Double.ulpOfOne
        return requiredWindow.x.lowerBound >= mesh.xDomain.lowerBound - epsilonX
            && requiredWindow.x.upperBound <= mesh.xDomain.upperBound + epsilonX
            && requiredWindow.y.lowerBound >= mesh.yDomain.lowerBound - epsilonY
            && requiredWindow.y.upperBound <= mesh.yDomain.upperBound + epsilonY
    }

    private static func aligned(_ lhs: [SIMD3<Double>], _ rhs: [SIMD3<Double>]) -> Bool {
        guard lhs.count == 8, rhs.count == 8,
              let leftRight = normalized(lhs[1] - lhs[0]),
              let rightRight = normalized(rhs[1] - rhs[0]),
              let leftUp = normalized(lhs[3] - lhs[0]),
              let rightUp = normalized(rhs[3] - rhs[0]),
              let leftDepth = normalized(lhs[4] - lhs[0]),
              let rightDepth = normalized(rhs[4] - rhs[0]) else { return false }
        let minimumAlignment = 1 - 32 * Double.ulpOfOne
        return simd_dot(leftRight, rightRight) >= minimumAlignment
            && simd_dot(leftUp, rightUp) >= minimumAlignment
            && simd_dot(leftDepth, rightDepth) >= minimumAlignment
    }

    private static func normalized(_ vector: SIMD3<Double>) -> SIMD3<Double>? {
        let scale = max(abs(vector.x), abs(vector.y), abs(vector.z))
        guard scale.isFinite, scale > 0 else { return nil }
        let scaled = vector / scale
        let length = simd_length(scaled)
        guard length.isFinite, length > 0 else { return nil }
        return scaled / length
    }
}
