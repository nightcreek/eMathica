import Foundation
import simd
import SpaceFeature
import Testing

@Suite("Space 3D Plot Box")
struct SpacePlotBoxTests {
    @Test func regularCubeConfigurationIgnoresUnequalMathRanges() {
        let config = SpacePlotBoxConfiguration.default
        let bounds = SpacePlotBoxMathBounds(xRange: -10...10, yRange: -2...2, zRange: 0...100)
        let transform = SpacePlotBoxCoordinateTransform(mathBounds: bounds, boxConfiguration: config)

        // Plot box scene half-extents remain a regular 1:1:1 cube regardless of math spans.
        #expect(config.sceneHalfExtents == SIMD3(2, 2, 2))

        // Min corner maps to (-2, -2, -2) and max corner maps to (+2, +2, +2).
        let minCorner = transform.scenePosition(for: SpacePoint3D(x: -10, y: -2, z: 0))
        let maxCorner = transform.scenePosition(for: SpacePoint3D(x: 10, y: 2, z: 100))
        #expect(simd_distance(minCorner, SIMD3(-2, -2, -2)) < 1e-9)
        #expect(simd_distance(maxCorner, SIMD3(2, 2, 2)) < 1e-9)

        // Round-trip inverse mapping restores exact mathematical coordinates.
        let sample = SpacePoint3D(x: 3.5, y: 0.75, z: 42.0)
        let sceneSample = transform.scenePosition(for: sample)
        let roundTripped = transform.mathPoint(forScenePosition: sceneSample)
        #expect(abs(roundTripped.x - sample.x) < 1e-9)
        #expect(abs(roundTripped.y - sample.y) < 1e-9)
        #expect(abs(roundTripped.z - sample.z) < 1e-9)
    }

    @Test func mathBoundsPanAndZoomPreserveBoxGeometry() {
        var bounds = SpacePlotBoxMathBounds(xRange: -4...4, yRange: -4...4, zRange: -4...4)
        bounds.pan(deltaNormalized: SIMD3(0.25, -0.5, 0.125))
        #expect(bounds.xRange == -2...6)
        #expect(bounds.yRange == -8...0)
        #expect(bounds.zRange == -3...5)

        bounds.zoom(factor: 0.5)
        #expect(bounds.xRange == 0...4)
        #expect(bounds.yRange == -6...(-2))
        #expect(bounds.zRange == -1...3)
    }

    @Test func clippingBoundaryClipsSegmentsAndPointsOutsideBox() {
        let bounds = SpacePlotBoxMathBounds(xRange: -1...1, yRange: -1...1, zRange: -1...1)
        let clipping = SpacePlotBoxClippingBoundary(mathBounds: bounds)

        #expect(clipping.contains(SpacePoint3D(x: 0.5, y: -0.5, z: 1.0)))
        #expect(!clipping.contains(SpacePoint3D(x: 1.5, y: 0, z: 0)))

        let clipped = clipping.clipSegment(
            SpacePoint3D(x: -2, y: 0, z: 0),
            SpacePoint3D(x: 3, y: 0, z: 0)
        )
        #expect(clipped != nil)
        if let clipped {
            #expect(abs(clipped.0.x - (-1)) < 1e-9)
            #expect(abs(clipped.1.x - 1) < 1e-9)
        }

        let outside = clipping.clipSegment(
            SpacePoint3D(x: 2, y: 0, z: 0),
            SpacePoint3D(x: 4, y: 0, z: 0)
        )
        #expect(outside == nil)
    }

    @Test func clippingBoundaryClipsTrianglesExtendingOutsideBox() {
        let bounds = SpacePlotBoxMathBounds(xRange: -1...1, yRange: -1...1, zRange: -1...1)
        let clipping = SpacePlotBoxClippingBoundary(mathBounds: bounds)
        let vertices = [
            SpacePoint3D(x: 0, y: 0, z: 0),
            SpacePoint3D(x: 2, y: 0, z: 0),
            SpacePoint3D(x: 0, y: 2, z: 0),
        ]
        let indices: [UInt32] = [0, 1, 2]
        let clipped = clipping.clipTriangles(vertices: vertices, triangleIndices: indices)
        #expect(!clipped.vertices.isEmpty)
        #expect(!clipped.triangleIndices.isEmpty)
        #expect(clipped.vertices.allSatisfy { clipping.contains($0) })
    }
}
