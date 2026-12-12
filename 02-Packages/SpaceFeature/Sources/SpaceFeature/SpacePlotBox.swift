import Foundation
import simd

/// Visual geometry configuration of the 3D Plot Box container in scene space.
/// By default, the plot box is a regular cube (`aspectRatio = (1, 1, 1)`) centered at the scene origin,
/// independent of the mathematical coordinate ranges.
public struct SpacePlotBoxConfiguration: Equatable, Sendable {
    public let halfExtent: Double
    public let aspectRatio: SIMD3<Double>

    public static let `default` = SpacePlotBoxConfiguration(halfExtent: 2.0)

    public init(halfExtent: Double = 2.0, aspectRatio: SIMD3<Double> = SIMD3(1, 1, 1)) {
        let validHalfExtent = halfExtent.isFinite && halfExtent > 0 ? halfExtent : 2.0
        let validAspect = SIMD3<Double>(
            aspectRatio.x.isFinite && aspectRatio.x > 0 ? aspectRatio.x : 1.0,
            aspectRatio.y.isFinite && aspectRatio.y > 0 ? aspectRatio.y : 1.0,
            aspectRatio.z.isFinite && aspectRatio.z > 0 ? aspectRatio.z : 1.0
        )
        self.halfExtent = validHalfExtent
        self.aspectRatio = validAspect
    }

    /// Half-extents along mathematical (x, y, z) in scene units.
    public var sceneHalfExtents: SIMD3<Double> {
        aspectRatio * halfExtent
    }
}

/// Mathematical coordinate range `[xMin, xMax] × [yMin, yMax] × [zMin, zMax]` displayed inside the Plot Box.
/// This is distinct from both the Plot Box's fixed visual geometry and the sampler's sampling domain.
public struct SpacePlotBoxMathBounds: Equatable, Sendable {
    public var xRange: ClosedRange<Double>
    public var yRange: ClosedRange<Double>
    public var zRange: ClosedRange<Double>

    public static let `default` = SpacePlotBoxMathBounds(
        xRange: -4...4,
        yRange: -4...4,
        zRange: -4...4
    )

    public init(
        xRange: ClosedRange<Double>,
        yRange: ClosedRange<Double>,
        zRange: ClosedRange<Double>
    ) {
        self.xRange = Self.sanitized(xRange, fallback: -4...4)
        self.yRange = Self.sanitized(yRange, fallback: -4...4)
        self.zRange = Self.sanitized(zRange, fallback: -4...4)
    }

    public var xSpan: Double { xRange.upperBound - xRange.lowerBound }
    public var ySpan: Double { yRange.upperBound - yRange.lowerBound }
    public var zSpan: Double { zRange.upperBound - zRange.lowerBound }

    public var center: SpacePoint3D {
        SpacePoint3D(
            x: (xRange.lowerBound + xRange.upperBound) * 0.5,
            y: (yRange.lowerBound + yRange.upperBound) * 0.5,
            z: (zRange.lowerBound + zRange.upperBound) * 0.5
        )
    }

    /// Translates the mathematical bounds by normalized fractions of each axis span.
    public mutating func pan(deltaNormalized: SIMD3<Double>) {
        if deltaNormalized.x.isFinite {
            let dx = deltaNormalized.x * xSpan
            xRange = (xRange.lowerBound + dx)...(xRange.upperBound + dx)
        }
        if deltaNormalized.y.isFinite {
            let dy = deltaNormalized.y * ySpan
            yRange = (yRange.lowerBound + dy)...(yRange.upperBound + dy)
        }
        if deltaNormalized.z.isFinite {
            let dz = deltaNormalized.z * zSpan
            zRange = (zRange.lowerBound + dz)...(zRange.upperBound + dz)
        }
    }

    /// Scales the mathematical bounds around their current center (`factor < 1` zooms in, `factor > 1` zooms out).
    public mutating func zoom(factor: Double, minimumSpan: Double = 1e-4, maximumSpan: Double = 1e6) {
        guard factor.isFinite, factor > 0 else { return }
        xRange = Self.scaled(xRange, factor: factor, minimumSpan: minimumSpan, maximumSpan: maximumSpan)
        yRange = Self.scaled(yRange, factor: factor, minimumSpan: minimumSpan, maximumSpan: maximumSpan)
        zRange = Self.scaled(zRange, factor: factor, minimumSpan: minimumSpan, maximumSpan: maximumSpan)
    }

    private static func sanitized(_ range: ClosedRange<Double>, fallback: ClosedRange<Double>) -> ClosedRange<Double> {
        guard range.lowerBound.isFinite, range.upperBound.isFinite, range.lowerBound < range.upperBound else {
            return fallback
        }
        return range
    }

    private static func scaled(
        _ range: ClosedRange<Double>,
        factor: Double,
        minimumSpan: Double,
        maximumSpan: Double
    ) -> ClosedRange<Double> {
        let mid = (range.lowerBound + range.upperBound) * 0.5
        let rawSpan = (range.upperBound - range.lowerBound) * factor
        let clampedSpan = min(max(rawSpan, minimumSpan), maximumSpan)
        let half = clampedSpan * 0.5
        return (mid - half)...(mid + half)
    }
}

/// Maps between mathematical coordinates `(x, y, z)` and the Plot Box's SceneKit coordinates `(x, z_up, y)`.
public struct SpacePlotBoxCoordinateTransform: Equatable, Sendable {
    public let mathBounds: SpacePlotBoxMathBounds
    public let boxConfiguration: SpacePlotBoxConfiguration

    public init(
        mathBounds: SpacePlotBoxMathBounds,
        boxConfiguration: SpacePlotBoxConfiguration = .default
    ) {
        self.mathBounds = mathBounds
        self.boxConfiguration = boxConfiguration
    }

    /// Maps a mathematical point `(x, y, z)` into SceneKit world coordinates `(sceneX, sceneY_up, sceneZ)`
    /// inside `[-halfExtent, +halfExtent]^3`.
    public func scenePosition(for point: SpacePoint3D) -> SIMD3<Double> {
        let half = boxConfiguration.sceneHalfExtents
        let nx = ((point.x - mathBounds.xRange.lowerBound) / mathBounds.xSpan) * 2.0 - 1.0
        let ny = ((point.y - mathBounds.yRange.lowerBound) / mathBounds.ySpan) * 2.0 - 1.0
        let nz = ((point.z - mathBounds.zRange.lowerBound) / mathBounds.zSpan) * 2.0 - 1.0
        // SceneKit is Y-up: math X -> scene X, math Z -> scene Y, math Y -> scene Z.
        return SIMD3<Double>(nx * half.x, nz * half.z, ny * half.y)
    }

    /// Inverse mapping from SceneKit world coordinates `(sceneX, sceneY_up, sceneZ)` to mathematical `(x, y, z)`.
    public func mathPoint(forScenePosition scenePosition: SIMD3<Double>) -> SpacePoint3D {
        let half = boxConfiguration.sceneHalfExtents
        let nx = (scenePosition.x / half.x + 1.0) * 0.5
        let ny = (scenePosition.z / half.y + 1.0) * 0.5
        let nz = (scenePosition.y / half.z + 1.0) * 0.5
        return SpacePoint3D(
            x: mathBounds.xRange.lowerBound + nx * mathBounds.xSpan,
            y: mathBounds.yRange.lowerBound + ny * mathBounds.ySpan,
            z: mathBounds.zRange.lowerBound + nz * mathBounds.zSpan
        )
    }
}

/// Axis-aligned render clipping boundary in mathematical space matching the Plot Box bounds.
/// Clips curves, surfaces, points, and vectors so nothing renders outside the Plot Box container.
public struct SpacePlotBoxClippingBoundary: Equatable, Sendable {
    public struct HalfSpace: Equatable, Sendable {
        public let normal: SIMD3<Double>
        public let anchor: SIMD3<Double>

        /// Signed distance in mathematical space; `<= 0` means inside the box.
        public func signedDistance(to point: SIMD3<Double>) -> Double {
            simd_dot(normal, point - anchor)
        }
    }

    public let mathBounds: SpacePlotBoxMathBounds
    public let halfSpaces: [HalfSpace]

    public init(mathBounds: SpacePlotBoxMathBounds) {
        self.mathBounds = mathBounds
        self.halfSpaces = [
            HalfSpace(normal: SIMD3(-1, 0, 0), anchor: SIMD3(mathBounds.xRange.lowerBound, 0, 0)),
            HalfSpace(normal: SIMD3(1, 0, 0), anchor: SIMD3(mathBounds.xRange.upperBound, 0, 0)),
            HalfSpace(normal: SIMD3(0, -1, 0), anchor: SIMD3(0, mathBounds.yRange.lowerBound, 0)),
            HalfSpace(normal: SIMD3(0, 1, 0), anchor: SIMD3(0, mathBounds.yRange.upperBound, 0)),
            HalfSpace(normal: SIMD3(0, 0, -1), anchor: SIMD3(0, 0, mathBounds.zRange.lowerBound)),
            HalfSpace(normal: SIMD3(0, 0, 1), anchor: SIMD3(0, 0, mathBounds.zRange.upperBound)),
        ]
    }

    public func contains(_ point: SpacePoint3D, tolerance: Double = 1e-9) -> Bool {
        point.x.isFinite && point.y.isFinite && point.z.isFinite
            && point.x >= mathBounds.xRange.lowerBound - tolerance
            && point.x <= mathBounds.xRange.upperBound + tolerance
            && point.y >= mathBounds.yRange.lowerBound - tolerance
            && point.y <= mathBounds.yRange.upperBound + tolerance
            && point.z >= mathBounds.zRange.lowerBound - tolerance
            && point.z <= mathBounds.zRange.upperBound + tolerance
    }

    /// Clips a mathematical line segment `[a, b]` against the 6 Plot Box faces.
    public func clipSegment(_ a: SpacePoint3D, _ b: SpacePoint3D) -> (SpacePoint3D, SpacePoint3D)? {
        var start = SIMD3(a.x, a.y, a.z)
        var end = SIMD3(b.x, b.y, b.z)
        guard start.x.isFinite, start.y.isFinite, start.z.isFinite,
              end.x.isFinite, end.y.isFinite, end.z.isFinite else { return nil }

        for plane in halfSpaces {
            let dStart = plane.signedDistance(to: start)
            let dEnd = plane.signedDistance(to: end)
            let startInside = dStart <= 0
            let endInside = dEnd <= 0
            guard startInside || endInside else { return nil }
            guard startInside != endInside else { continue }
            let t = abs(dStart) / (abs(dStart) + abs(dEnd))
            guard t.isFinite else { return nil }
            let hit = start + (end - start) * min(max(t, 0), 1)
            if startInside {
                end = hit
            } else {
                start = hit
            }
        }
        return (
            SpacePoint3D(x: start.x, y: start.y, z: start.z),
            SpacePoint3D(x: end.x, y: end.y, z: end.z)
        )
    }

    /// Clips a triangle mesh in mathematical space against the 6 Plot Box faces using Sutherland-Hodgman polygon clipping.
    public func clipTriangles(
        vertices sourceVertices: [SpacePoint3D],
        triangleIndices sourceIndices: [UInt32]
    ) -> (vertices: [SpacePoint3D], triangleIndices: [UInt32]) {
        var outVertices: [SpacePoint3D] = []
        var outIndices: [UInt32] = []
        outVertices.reserveCapacity(sourceVertices.count)
        outIndices.reserveCapacity(sourceIndices.count)

        for offset in stride(from: 0, to: sourceIndices.count, by: 3) {
            guard offset + 2 < sourceIndices.count else { break }
            let i0 = Int(sourceIndices[offset])
            let i1 = Int(sourceIndices[offset + 1])
            let i2 = Int(sourceIndices[offset + 2])
            guard sourceVertices.indices.contains(i0),
                  sourceVertices.indices.contains(i1),
                  sourceVertices.indices.contains(i2) else { continue }

            let v0 = sourceVertices[i0]
            let v1 = sourceVertices[i1]
            let v2 = sourceVertices[i2]
            var polygon = [SIMD3(v0.x, v0.y, v0.z), SIMD3(v1.x, v1.y, v1.z), SIMD3(v2.x, v2.y, v2.z)]
            guard polygon.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { continue }

            for plane in halfSpaces {
                polygon = clipPolygon(polygon, against: plane)
                if polygon.count < 3 { break }
            }
            guard polygon.count >= 3 else { continue }

            let baseIndex = UInt32(outVertices.count)
            for p in polygon {
                outVertices.append(SpacePoint3D(x: p.x, y: p.y, z: p.z))
            }
            for fanIndex in 1..<(polygon.count - 1) {
                outIndices.append(baseIndex)
                outIndices.append(baseIndex + UInt32(fanIndex))
                outIndices.append(baseIndex + UInt32(fanIndex + 1))
            }
        }
        return (outVertices, outIndices)
    }

    private func clipPolygon(_ polygon: [SIMD3<Double>], against plane: HalfSpace) -> [SIMD3<Double>] {
        guard !polygon.isEmpty else { return [] }
        var output: [SIMD3<Double>] = []
        output.reserveCapacity(polygon.count + 1)

        var previous = polygon[polygon.count - 1]
        var previousDistance = plane.signedDistance(to: previous)
        var previousInside = previousDistance <= 0

        for current in polygon {
            let currentDistance = plane.signedDistance(to: current)
            let currentInside = currentDistance <= 0

            if currentInside != previousInside {
                let denom = abs(previousDistance) + abs(currentDistance)
                if denom > 0 {
                    let t = min(max(abs(previousDistance) / denom, 0), 1)
                    output.append(previous + (current - previous) * t)
                }
            }
            if currentInside {
                output.append(current)
            }
            previous = current
            previousDistance = currentDistance
            previousInside = currentInside
        }
        return output
    }
}
