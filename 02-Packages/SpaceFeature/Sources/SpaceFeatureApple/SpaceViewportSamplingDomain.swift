import Foundation
import simd

/// A frozen, Space-owned view description. Coordinates are in SceneKit's displayed world;
/// the resulting corners are mapped back to the mathematical x/y/z coordinates.
struct SpaceViewportSamplingDomain: Sendable, Equatable {
    struct Plane: Sendable {
        let normal: SIMD3<Double>
        let anchor: SIMD3<Double>

        func signedDistance(to point: SIMD3<Double>) -> Double {
            let scale = coordinateScale(with: point)
            guard scale > 0 else { return 0 }
            return scaledSignedDistance(to: point, coordinateScale: scale) * scale
        }

        func coordinateScale(with point: SIMD3<Double>) -> Double {
            max(abs(point.x), abs(point.y), abs(point.z), abs(anchor.x), abs(anchor.y), abs(anchor.z))
        }

        func scaledSignedDistance(to point: SIMD3<Double>, coordinateScale: Double) -> Double {
            simd_dot(normal, point / coordinateScale - anchor / coordinateScale)
        }
    }
    enum Projection: Sendable {
        case perspective(verticalFieldOfViewRadians: Double)
        case orthographic(verticalWorldHeight: Double)
    }

    struct DepthPolicy: Sendable {
        let nearScale: Double
        let farScale: Double
    }

    enum Failure: Error, Equatable {
        case invalidCamera
        case invalidViewport
        case invalidProjection
        case invalidPolicy
        case nearPlaneBehindCamera
        case unrepresentableDomain
    }

    let targetScreenSidePixels: Double
    let computeScreenSidePixels: Double
    let targetDepth: Double
    let targetWorldSide: Double
    let nearDepth: Double
    let farDepth: Double
    /// The finite target region used to decide whether a prior buffered result can be reused.
    let targetMathematicalCorners: [SIMD3<Double>]
    /// Near-face corners followed by far-face corners, counter-clockwise from lower left.
    let mathematicalCorners: [SIMD3<Double>]

    var inwardHalfSpaces: [Plane] {
        Self.inwardHalfSpaces(for: mathematicalCorners)
    }

    private static func inwardHalfSpaces(for corners: [SIMD3<Double>]) -> [Plane] {
        let faces = [[0, 1, 2, 3], [4, 5, 6, 7], [0, 4, 5, 1],
                     [1, 5, 6, 2], [2, 6, 7, 3], [3, 7, 4, 0]]
        let scale = corners.reduce(0.0) { pointScale, point in
            max(pointScale, abs(point.x), abs(point.y), abs(point.z))
        }
        let center = scale > 0
            ? corners.reduce(SIMD3<Double>.zero) { $0 + $1 / scale } / 8 * scale
            : SIMD3<Double>.zero
        return faces.compactMap { face in
            let a = corners[face[0]]
            let b = corners[face[1]]
            let c = corners[face[2]]
            guard let edgeAB = Self.direction(from: a, to: b),
                  let edgeAC = Self.direction(from: a, to: c) else { return nil }
            var normal = simd_cross(edgeAB, edgeAC)
            let length = simd_length(normal)
            guard length.isFinite, length > 0 else { return nil }
            normal /= length
            var plane = Plane(normal: normal, anchor: a)
            if plane.signedDistance(to: center) > 0 {
                normal = -normal
                plane = Plane(normal: normal, anchor: a)
            }
            return plane
        }
    }

    private static func isRepresentableVolume(_ corners: [SIMD3<Double>]) -> Bool {
        let halfSpaces = inwardHalfSpaces(for: corners)
        let coordinateScale = corners.reduce(0.0) { scale, point in
            max(scale, abs(point.x), abs(point.y), abs(point.z))
        }
        guard coordinateScale.isFinite, coordinateScale > 0, halfSpaces.count == 6 else {
            return false
        }
        let center = corners.reduce(SIMD3<Double>.zero) { $0 + $1 / coordinateScale }
            / Double(corners.count) * coordinateScale
        return finite(center) && halfSpaces.allSatisfy {
            let distance = $0.signedDistance(to: center)
            return distance.isFinite && distance < 0
        }
    }

    private static func direction(from start: SIMD3<Double>, to end: SIMD3<Double>) -> SIMD3<Double>? {
        let scale = max(
            abs(start.x), abs(start.y), abs(start.z),
            abs(end.x), abs(end.y), abs(end.z)
        )
        guard scale.isFinite, scale > 0 else { return nil }
        let scaledDifference = end / scale - start / scale
        let length = simd_length(scaledDifference)
        guard length.isFinite, length > 0 else { return nil }
        return scaledDifference / length
    }

    func parameterWindow(
        xDomain: ClosedRange<Double>, yDomain: ClosedRange<Double>
    ) -> (x: ClosedRange<Double>, y: ClosedRange<Double>)? {
        guard let envelope = parameterEnvelope() else { return nil }
        return intersect(envelope, xDomain: xDomain, yDomain: yDomain)
    }

    func targetParameterWindow(
        xDomain: ClosedRange<Double>, yDomain: ClosedRange<Double>
    ) -> (x: ClosedRange<Double>, y: ClosedRange<Double>)? {
        guard let envelope = parameterEnvelope(in: targetMathematicalCorners) else { return nil }
        return intersect(envelope, xDomain: xDomain, yDomain: yDomain)
    }

    private func intersect(
        _ envelope: (x: ClosedRange<Double>, y: ClosedRange<Double>),
        xDomain: ClosedRange<Double>, yDomain: ClosedRange<Double>
    ) -> (x: ClosedRange<Double>, y: ClosedRange<Double>)? {
        let lowerX = max(xDomain.lowerBound, envelope.x.lowerBound)
        let upperX = min(xDomain.upperBound, envelope.x.upperBound)
        let lowerY = max(yDomain.lowerBound, envelope.y.lowerBound)
        let upperY = min(yDomain.upperBound, envelope.y.upperBound)
        guard lowerX.isFinite, upperX.isFinite, lowerY.isFinite, upperY.isFinite,
              lowerX < upperX, lowerY < upperY else { return nil }
        return (lowerX...upperX, lowerY...upperY)
    }

    private func parameterEnvelope() -> (x: ClosedRange<Double>, y: ClosedRange<Double>)? {
        parameterEnvelope(in: mathematicalCorners)
    }

    private func parameterEnvelope(in corners: [SIMD3<Double>]) -> (x: ClosedRange<Double>, y: ClosedRange<Double>)? {
        let xs = corners.map(\.x)
        let ys = corners.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else {
            return nil
        }
        guard minX.isFinite, maxX.isFinite, minY.isFinite, maxY.isFinite,
              minX < maxX, minY < maxY else { return nil }
        return (minX...maxX, minY...maxY)
    }

    static func make(
        cameraPosition: SIMD3<Double>,
        target: SIMD3<Double>,
        upDirection: SIMD3<Double>,
        projection: Projection,
        viewportPixels: SIMD2<Double>,
        targetSideFraction: Double = 0.8,
        computeMarginPixels: Double = 0,
        sceneAxisScale: SIMD3<Double> = SIMD3(repeating: 1),
        depthPolicy: DepthPolicy
    ) throws -> Self {
        guard finite(cameraPosition), finite(target), finite(upDirection),
              finite(sceneAxisScale), sceneAxisScale.x > 0, sceneAxisScale.y > 0,
              sceneAxisScale.z > 0 else { throw Failure.invalidCamera }
        guard finite(viewportPixels), viewportPixels.x > 0, viewportPixels.y > 0,
              targetSideFraction.isFinite, targetSideFraction > 0, targetSideFraction <= 1,
              computeMarginPixels.isFinite, computeMarginPixels >= 0 else { throw Failure.invalidViewport }
        guard depthPolicy.nearScale.isFinite, depthPolicy.nearScale > 0,
              depthPolicy.farScale.isFinite, depthPolicy.farScale > 0 else { throw Failure.invalidPolicy }

        let offset = target - cameraPosition
        guard let (forward, distance) = normalizedWithLength(offset), distance > 0,
              let up = normalized(upDirection) else { throw Failure.invalidCamera }
        let rightRaw = simd_cross(forward, up)
        guard let right = normalized(rightRaw), simd_length(rightRaw) > 1e-12 else {
            throw Failure.invalidCamera
        }
        let viewUp = simd_cross(right, forward)

        let viewportShortSide = min(viewportPixels.x, viewportPixels.y)
        let targetPixels = targetSideFraction * viewportShortSide
        let computePixels = targetPixels + 2 * computeMarginPixels
        guard targetPixels.isFinite, computePixels.isFinite else { throw Failure.unrepresentableDomain }
        let sideAtTarget: Double
        let targetHalfWidthPerDepth: Double
        let computeHalfWidthPerDepth: Double
        switch projection {
        case .perspective(let fov):
            guard fov.isFinite, fov > 0, fov < .pi else { throw Failure.invalidProjection }
            targetHalfWidthPerDepth = tan(fov / 2) * targetPixels / viewportPixels.y
            computeHalfWidthPerDepth = tan(fov / 2) * computePixels / viewportPixels.y
            sideAtTarget = 2 * distance * tan(fov / 2) * targetPixels / viewportPixels.y
        case .orthographic(let height):
            guard height.isFinite, height > 0 else { throw Failure.invalidProjection }
            targetHalfWidthPerDepth = height * targetPixels / (2 * viewportPixels.y)
            computeHalfWidthPerDepth = height * computePixels / (2 * viewportPixels.y)
            sideAtTarget = height * targetPixels / viewportPixels.y
        }
        let near = distance - depthPolicy.nearScale * sideAtTarget
        let far = distance + depthPolicy.farScale * sideAtTarget
        guard sideAtTarget.isFinite, sideAtTarget > 0, near.isFinite, far.isFinite,
              near > 0 else { throw Failure.nearPlaneBehindCamera }
        guard far > near, far - near > max(abs(far), abs(near)) * Double.ulpOfOne * 8 else {
            throw Failure.unrepresentableDomain
        }

        let halfWidthAtDepth: (Double, Double) -> Double = { depth, halfWidthPerDepth in
            switch projection {
            case .perspective: halfWidthPerDepth * depth
            case .orthographic: halfWidthPerDepth
            }
        }
        func corners(at depth: Double, halfWidthPerDepth: Double) -> [SIMD3<Double>] {
            let h = halfWidthAtDepth(depth, halfWidthPerDepth)
            let center = cameraPosition + forward * depth
            // Corner order remains stable at both depth planes.
            return [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { sx, sy in
                let displayed = center + right * (sx * h) + viewUp * (sy * h)
                return SIMD3(
                    displayed.x / sceneAxisScale.x,
                    displayed.z / sceneAxisScale.z,
                    displayed.y / sceneAxisScale.y
                )
            }
        }
        let targetCorners = corners(at: near, halfWidthPerDepth: targetHalfWidthPerDepth)
            + corners(at: far, halfWidthPerDepth: targetHalfWidthPerDepth)
        let allCorners = corners(at: near, halfWidthPerDepth: computeHalfWidthPerDepth)
            + corners(at: far, halfWidthPerDepth: computeHalfWidthPerDepth)
        guard targetCorners.allSatisfy(finite), allCorners.allSatisfy(finite) else {
            throw Failure.unrepresentableDomain
        }
        guard isRepresentableVolume(targetCorners), isRepresentableVolume(allCorners) else {
            throw Failure.unrepresentableDomain
        }
        return Self(targetScreenSidePixels: targetPixels, computeScreenSidePixels: computePixels,
                    targetDepth: distance, targetWorldSide: sideAtTarget, nearDepth: near,
                    farDepth: far, targetMathematicalCorners: targetCorners,
                    mathematicalCorners: allCorners)
    }

    private static func finite(_ value: SIMD3<Double>) -> Bool {
        value.x.isFinite && value.y.isFinite && value.z.isFinite
    }

    private static func finite(_ value: SIMD2<Double>) -> Bool {
        value.x.isFinite && value.y.isFinite
    }

    private static func normalized(_ value: SIMD3<Double>) -> SIMD3<Double>? {
        let scale = max(abs(value.x), abs(value.y), abs(value.z))
        guard scale.isFinite, scale > 0 else { return nil }
        let scaled = value / scale
        let length = sqrt(simd_dot(scaled, scaled))
        guard length.isFinite, length > 0 else { return nil }
        return scaled / length
    }

    private static func normalizedWithLength(_ value: SIMD3<Double>) -> (SIMD3<Double>, Double)? {
        let scale = max(abs(value.x), abs(value.y), abs(value.z))
        guard scale.isFinite, scale > 0 else { return nil }
        let scaled = value / scale
        let scaledLength = sqrt(simd_dot(scaled, scaled))
        let length = scale * scaledLength
        guard scaledLength.isFinite, scaledLength > 0, length.isFinite else { return nil }
        return (scaled / scaledLength, length)
    }
}
