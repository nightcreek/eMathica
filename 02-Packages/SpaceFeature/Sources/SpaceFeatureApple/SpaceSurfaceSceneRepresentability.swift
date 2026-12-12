import Foundation
import SpaceFeature

/// Validates the finite-precision boundary between mathematical samples and SceneKit.
/// The sampled mesh remains in Double precision; this only decides whether its current
/// display coordinates can safely be installed in SceneKit's Float vertex buffers.
enum SpaceSurfaceSceneRepresentability {
    static func diagnostic(for mesh: SpaceSurfaceMesh) -> String? {
        let heightScale = mesh.displayHeightScale
        guard heightScale.isFinite, heightScale > 0,
              mesh.vertices.allSatisfy({
                  Float($0.x).isFinite
                      && Float($0.y).isFinite
                      && Float($0.z * heightScale).isFinite
              }),
              preservesSampledPlanarSpacing(in: mesh.xDomain, expectedCount: mesh.gridSideLength),
              preservesSampledPlanarSpacing(in: mesh.yDomain, expectedCount: mesh.gridSideLength),
              cameraFitIsRepresentable(mesh, heightScale: heightScale) else {
            return "This surface exceeds the finite range or precision supported by the 3D display."
        }
        return nil
    }

    private static func preservesSampledPlanarSpacing(
        in range: ClosedRange<Double>, expectedCount: Int
    ) -> Bool {
        guard range.lowerBound.isFinite, range.upperBound.isFinite,
              range.lowerBound < range.upperBound, expectedCount >= 2 else { return false }
        let span = range.upperBound - range.lowerBound
        let step = span / Double(expectedCount - 1)
        var previousCoordinate: Double?
        var previousSceneCoordinate: Float?

        for index in 0..<expectedCount {
            let coordinate: Double
            if index == 0 {
                coordinate = range.lowerBound
            } else if index == expectedCount - 1 {
                coordinate = range.upperBound
            } else if span.isFinite {
                coordinate = range.lowerBound + Double(index) * step
            } else {
                let fraction = Double(index) / Double(expectedCount - 1)
                coordinate = range.lowerBound * (1 - fraction) + range.upperBound * fraction
            }
            guard coordinate.isFinite,
                  previousCoordinate.map({ coordinate > $0 }) ?? true else { return false }
            let sceneCoordinate = Float(coordinate)
            guard sceneCoordinate.isFinite,
                  previousSceneCoordinate.map({ sceneCoordinate > $0 }) ?? true else { return false }
            previousCoordinate = coordinate
            previousSceneCoordinate = sceneCoordinate
        }
        return true
    }

    private static func cameraFitIsRepresentable(_ mesh: SpaceSurfaceMesh, heightScale: Double) -> Bool {
        guard let first = mesh.vertices.first else { return true }
        var minimumX = first.x, maximumX = first.x
        var minimumY = first.y, maximumY = first.y
        var minimumZ = first.z * heightScale, maximumZ = minimumZ
        for point in mesh.vertices.dropFirst() {
            minimumX = min(minimumX, point.x)
            maximumX = max(maximumX, point.x)
            minimumY = min(minimumY, point.y)
            maximumY = max(maximumY, point.y)
            let displayZ = point.z * heightScale
            minimumZ = min(minimumZ, displayZ)
            maximumZ = max(maximumZ, displayZ)
        }
        let centerX = (minimumX + maximumX) / 2
        let centerY = (minimumY + maximumY) / 2
        let centerZ = (minimumZ + maximumZ) / 2
        let halfDiagonal = hypot(hypot(maximumX - minimumX, maximumY - minimumY), maximumZ - minimumZ) / 2
        let fieldOfViewRadians = 50 * Double.pi / 180
        let distance = max(halfDiagonal / sin(fieldOfViewRadians / 2) * 1.5, 8)
        let directionLength = sqrt(2 + pow(0.72, 2))
        let horizontalOffset = distance / directionLength
        let verticalOffset = distance * 0.72 / directionLength
        let target = SIMD3(Float(centerX), Float(centerZ), Float(centerY))
        let camera = SIMD3(
            Float(centerX + horizontalOffset),
            Float(centerZ + verticalOffset),
            Float(centerY + horizontalOffset)
        )
        return [centerX, centerY, centerZ, halfDiagonal, distance].allSatisfy { $0.isFinite }
            && [camera.x, camera.y, camera.z].allSatisfy(\.isFinite)
            && (camera.x != target.x || camera.y != target.y || camera.z != target.z)
    }
}
