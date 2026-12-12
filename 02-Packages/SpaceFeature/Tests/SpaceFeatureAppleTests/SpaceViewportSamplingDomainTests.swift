import Foundation
import AppKit
import SceneKit
import Testing
import simd
import SpaceFeature
@testable import SpaceFeatureApple

private struct ViewportTestPointKey: Hashable {
    let x: Double
    let y: Double
    let z: Double

    init(_ point: SpacePoint3D) {
        x = point.x
        y = point.y
        z = point.z
    }
}

@MainActor
@Test func controlledSceneViewBoundsNativeSceneKitOrbitToMatchCameraButtons() {
    let view = SpaceControlledSceneView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    view.allowsCameraControl = true

    let camera = SCNNode()
    camera.camera = SCNCamera()
    camera.position = SCNVector3(1, 0.72, 1)
    let target = SCNNode()

    view.connect(cameraNode: camera, target: target)

    #expect(abs(Double(view.defaultCameraController.minimumVerticalAngle)
        + SpaceSceneCameraController.maximumOrbitElevation) < 1e-6)
    #expect(abs(Double(view.defaultCameraController.maximumVerticalAngle)
        - SpaceSceneCameraController.maximumOrbitElevation) < 1e-6)
}

@Test func viewportPreviewFreshnessSeparatesUnavailableStaleAndCurrentResults() {
    var freshness = SpaceViewportPreviewFreshness()
    #expect(freshness.state == .unavailable)

    freshness.requestStarted(retainingCandidate: false)
    #expect(freshness.state == .unavailable)
    freshness.candidateAccepted()
    #expect(freshness.state == .current)

    freshness.requestStarted(retainingCandidate: true)
    #expect(freshness.state == .stale)
    freshness.candidateAccepted()
    #expect(freshness.state == .current)

    freshness.clear()
    #expect(freshness.state == .unavailable)
}

@Test func perspectiveSamplingDomainKeepsItsScreenTargetFixedAsViewScaleChanges() throws {
    let policy = SpaceViewportSamplingDomain.DepthPolicy(nearScale: 0.25, farScale: 1.5)
    func domain(camera: SIMD3<Double>, target: SIMD3<Double>) throws -> SpaceViewportSamplingDomain {
        try .make(cameraPosition: camera, target: target, upDirection: SIMD3(0, 1, 0),
                  projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
                  viewportPixels: SIMD2(1200, 800), targetSideFraction: 0.8,
                  depthPolicy: policy)
    }

    let near = try domain(camera: SIMD3(0, 0, 10), target: .zero)
    let zoomedOut = try domain(camera: SIMD3(0, 0, 20), target: .zero)
    #expect(near.targetScreenSidePixels == 640)
    #expect(zoomedOut.targetScreenSidePixels == 640)
    #expect(abs(zoomedOut.targetWorldSide / near.targetWorldSide - 2) < 1e-12)
    let nearWindow = try #require(near.parameterWindow(xDomain: -100...100, yDomain: -100...100))
    let zoomedOutWindow = try #require(zoomedOut.parameterWindow(xDomain: -100...100, yDomain: -100...100))
    #expect(abs((zoomedOutWindow.x.upperBound - zoomedOutWindow.x.lowerBound)
        / (nearWindow.x.upperBound - nearWindow.x.lowerBound) - 2) < 1e-12)
    #expect(near.mathematicalCorners.count == 8)
    #expect(near.nearDepth > 0 && near.farDepth > near.nearDepth)
}

@Test func explicitSurfaceViewportSamplingKeepsBudgetAndRefinesWorldSpacingWhenZoomedIn() throws {
    let policy = SpaceViewportSamplingDomain.DepthPolicy(nearScale: 0.25, farScale: 1.5)
    func sample(cameraDistance: Double) throws -> SpaceSurfaceMesh {
        let domain = try SpaceViewportSamplingDomain.make(
            cameraPosition: SIMD3(0, 0, cameraDistance), target: .zero,
            upDirection: SIMD3(0, 1, 0),
            projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
            viewportPixels: SIMD2(1200, 800), targetSideFraction: 0.8,
            computeMarginPixels: 40, depthPolicy: policy
        )
        let window = try #require(domain.parameterWindow(xDomain: -100...100, yDomain: -100...100))
        return try SpaceSurfaceSampler().sample(
            SpaceSurfaceExpressionParser.parse("x^2 + y^2"),
            xDomain: window.x, yDomain: window.y, subdivisions: 40
        )
    }

    let zoomedOut = try sample(cameraDistance: 10)
    let zoomedIn = try sample(cameraDistance: 5)
    let zoomedOutStep = zoomedOut.vertices[1].x - zoomedOut.vertices[0].x
    let zoomedInStep = zoomedIn.vertices[1].x - zoomedIn.vertices[0].x

    #expect(zoomedOut.gridSideLength == 41)
    #expect(zoomedIn.gridSideLength == 41)
    #expect(zoomedOut.vertices.count == 1_681)
    #expect(zoomedIn.vertices.count == 1_681)
    #expect(zoomedIn.xDomain.upperBound - zoomedIn.xDomain.lowerBound
        < zoomedOut.xDomain.upperBound - zoomedOut.xDomain.lowerBound)
    #expect(zoomedInStep < zoomedOutStep)
    #expect(abs(zoomedInStep / zoomedOutStep - 0.5) < 1e-12)
}

@Test func perspectiveSamplingDomainFollowsPanAndOrbitInMathematicalCoordinates() throws {
    let policy = SpaceViewportSamplingDomain.DepthPolicy(nearScale: 0.1, farScale: 1)
    let parameters: (SIMD3<Double>, SIMD3<Double>) -> SpaceViewportSamplingDomain = { camera, target in
        try! .make(cameraPosition: camera, target: target, upDirection: SIMD3(0, 1, 0),
                   projection: .perspective(verticalFieldOfViewRadians: .pi / 4),
                   viewportPixels: SIMD2(900, 600), targetSideFraction: 0.8,
                   depthPolicy: policy)
    }
    let original = parameters(SIMD3(0, 0, 8), .zero)
    let panned = parameters(SIMD3(3, 2, 8), SIMD3(3, 2, 0))
    let rotated = parameters(SIMD3(8, 0, 0), .zero)
    #expect(abs(panned.mathematicalCorners[0].x - original.mathematicalCorners[0].x - 3) < 1e-10)
    #expect(abs(panned.mathematicalCorners[0].z - original.mathematicalCorners[0].z - 2) < 1e-10)
    let originalRight = original.mathematicalCorners[1] - original.mathematicalCorners[0]
    let rotatedRight = rotated.mathematicalCorners[1] - rotated.mathematicalCorners[0]
    #expect(abs(originalRight.x) > 0.1)
    #expect(abs(rotatedRight.x) < 1e-10)
    #expect(abs(rotatedRight.y) > 0.1)
}

@Test func orthographicDomainHasScaleIndependentCrossSectionAndRejectsDegeneracy() throws {
    let policy = SpaceViewportSamplingDomain.DepthPolicy(nearScale: 0.2, farScale: 0.8)
    let first = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 10), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .orthographic(verticalWorldHeight: 12), viewportPixels: SIMD2(1000, 500),
        depthPolicy: policy
    )
    let next = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 20), target: SIMD3(0, 0, 10), upDirection: SIMD3(0, 1, 0),
        projection: .orthographic(verticalWorldHeight: 12), viewportPixels: SIMD2(1000, 500),
        depthPolicy: policy
    )
    #expect(first.targetWorldSide == 9.6)
    #expect(next.targetWorldSide == first.targetWorldSide)

    #expect(throws: SpaceViewportSamplingDomain.Failure.invalidCamera) {
        try SpaceViewportSamplingDomain.make(
            cameraPosition: .zero, target: .zero, upDirection: SIMD3(0, 1, 0),
            projection: .orthographic(verticalWorldHeight: 12), viewportPixels: SIMD2(1000, 500),
            depthPolicy: policy
        )
    }
    #expect(throws: SpaceViewportSamplingDomain.Failure.invalidCamera) {
        try SpaceViewportSamplingDomain.make(
            cameraPosition: SIMD3(0, 0, 10), target: .zero, upDirection: SIMD3(0, 0, 1),
            projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
            viewportPixels: SIMD2(1000, 500), depthPolicy: policy
        )
    }
}

@Test func viewportDomainCornersProjectToCenteredBufferedSquareForBothProjectionTypes() throws {
    let camera = SIMD3<Double>(3, 4, 8)
    let target = SIMD3<Double>.zero
    let up = SIMD3<Double>(0, 1, 0)
    let viewport = SIMD2<Double>(1200, 800)
    let displayHeightScale = 3.25
    let margin = 31.5
    let fov = Double.pi / 3
    let verticalWorldHeight = 12.0
    let targetSidePixels = 0.8 * min(viewport.x, viewport.y)

    func projectedBounds(_ corners: [SIMD3<Double>], verticalScale: Double?) -> (Double, Double, Double, Double) {
        let forward = simd_normalize(target - camera)
        let right = simd_normalize(simd_cross(forward, up))
        let viewUp = simd_cross(right, forward)
        let projected = corners.map { point -> SIMD2<Double> in
            let displayed = SIMD3(point.x, point.z * displayHeightScale, point.y)
            let offset = displayed - camera
            let xPixels: Double
            let yPixels: Double
            if let verticalScale {
                let depth = simd_dot(offset, forward)
                let tangent = tan(verticalScale / 2)
                xPixels = viewport.x / 2 + simd_dot(offset, right) / (depth * tangent) * viewport.y / 2
                yPixels = viewport.y / 2 - simd_dot(offset, viewUp) / (depth * tangent) * viewport.y / 2
            } else {
                xPixels = viewport.x / 2 + simd_dot(offset, right) / verticalWorldHeight * viewport.y
                yPixels = viewport.y / 2 - simd_dot(offset, viewUp) / verticalWorldHeight * viewport.y
            }
            return SIMD2(xPixels, yPixels)
        }
        return (
            projected.map(\.x).min()!, projected.map(\.x).max()!,
            projected.map(\.y).min()!, projected.map(\.y).max()!
        )
    }

    let perspective = try SpaceViewportSamplingDomain.make(
        cameraPosition: camera, target: target, upDirection: up,
        projection: .perspective(verticalFieldOfViewRadians: fov),
        viewportPixels: viewport, targetSideFraction: 0.8, computeMarginPixels: margin,
        sceneAxisScale: SIMD3(1, displayHeightScale, 1),
        depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
    )
    let orthographic = try SpaceViewportSamplingDomain.make(
        cameraPosition: camera, target: target, upDirection: up,
        projection: .orthographic(verticalWorldHeight: verticalWorldHeight),
        viewportPixels: viewport, targetSideFraction: 0.8, computeMarginPixels: margin,
        sceneAxisScale: SIMD3(1, displayHeightScale, 1),
        depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
    )

    for (domain, computeBounds, targetBounds) in [
        (perspective, projectedBounds(perspective.mathematicalCorners, verticalScale: fov),
         projectedBounds(perspective.targetMathematicalCorners, verticalScale: fov)),
        (orthographic, projectedBounds(orthographic.mathematicalCorners, verticalScale: nil),
         projectedBounds(orthographic.targetMathematicalCorners, verticalScale: nil))
    ] {
        let expectedComputeSide = targetSidePixels + 2 * margin
        #expect(domain.targetScreenSidePixels == targetSidePixels)
        #expect(domain.computeScreenSidePixels == expectedComputeSide)
        #expect(abs(computeBounds.0 - (viewport.x - expectedComputeSide) / 2) < 1e-8)
        #expect(abs(computeBounds.1 - (viewport.x + expectedComputeSide) / 2) < 1e-8)
        #expect(abs(computeBounds.2 - (viewport.y - expectedComputeSide) / 2) < 1e-8)
        #expect(abs(computeBounds.3 - (viewport.y + expectedComputeSide) / 2) < 1e-8)
        #expect(abs(targetBounds.0 - (viewport.x - targetSidePixels) / 2) < 1e-8)
        #expect(abs(targetBounds.1 - (viewport.x + targetSidePixels) / 2) < 1e-8)
        #expect(abs(targetBounds.2 - (viewport.y - targetSidePixels) / 2) < 1e-8)
        #expect(abs(targetBounds.3 - (viewport.y + targetSidePixels) / 2) < 1e-8)
        #expect(expectedComputeSide > targetSidePixels)
    }
}

@Test func perspectiveTargetCornersKeepTheRequestedScreenSquareAcrossFOVAspectAndRotation() throws {
    let target = SIMD3<Double>(0.75, -1.25, 2)
    let up = SIMD3<Double>(0, 1, 0)
    let viewports = [SIMD2<Double>(800, 800), SIMD2(1200, 800), SIMD2(700, 1000)]
    let fieldsOfView = [0.1, Double.pi / 4, Double.pi / 2, Double.pi * 2 / 3, 2.9]
    let sceneAxisScales = [SIMD3<Double>(repeating: 1), SIMD3(0.7, 3.25, 0.4)]
    let orientations: [(azimuth: Double, elevation: Double)] = [
        (0, -0.9), (0.7, -0.3), (1.8, 0.2), (2.6, 0.9)
    ]

    for sceneAxisScale in sceneAxisScales {
        let displayedTarget = SIMD3(
            target.x * sceneAxisScale.x,
            target.z * sceneAxisScale.y,
            target.y * sceneAxisScale.z
        )
        for viewport in viewports {
            let expectedSide = 0.8 * min(viewport.x, viewport.y)
            for fov in fieldsOfView {
                for orientation in orientations {
                    let distance = 10.0
                    let directionFromTarget = SIMD3(
                        cos(orientation.elevation) * sin(orientation.azimuth),
                        sin(orientation.elevation),
                        cos(orientation.elevation) * cos(orientation.azimuth)
                    )
                    let camera = displayedTarget + directionFromTarget * distance
                    let domain = try SpaceViewportSamplingDomain.make(
                        cameraPosition: camera, target: displayedTarget, upDirection: up,
                        projection: .perspective(verticalFieldOfViewRadians: fov),
                        viewportPixels: viewport, targetSideFraction: 0.8,
                        sceneAxisScale: sceneAxisScale,
                        depthPolicy: .init(nearScale: 0.001, farScale: 0.5)
                    )
                    let forward = simd_normalize(displayedTarget - camera)
                    let right = simd_normalize(simd_cross(forward, up))
                    let viewUp = simd_cross(right, forward)
                    let tangent = tan(fov / 2)
                    let projected = domain.targetMathematicalCorners.map { point -> SIMD2<Double> in
                        let displayed = SIMD3(
                            point.x * sceneAxisScale.x,
                            point.z * sceneAxisScale.y,
                            point.y * sceneAxisScale.z
                        )
                        let offset = displayed - camera
                        let depth = simd_dot(offset, forward)
                        return SIMD2(
                            viewport.x / 2 + simd_dot(offset, right) / (depth * tangent) * viewport.y / 2,
                            viewport.y / 2 - simd_dot(offset, viewUp) / (depth * tangent) * viewport.y / 2
                        )
                    }
                    let minimumX = projected.map(\.x).min() ?? .infinity
                    let maximumX = projected.map(\.x).max() ?? -.infinity
                    let minimumY = projected.map(\.y).min() ?? .infinity
                    let maximumY = projected.map(\.y).max() ?? -.infinity
                    #expect(abs(minimumX - (viewport.x - expectedSide) / 2) < 2e-7)
                    #expect(abs(maximumX - (viewport.x + expectedSide) / 2) < 2e-7)
                    #expect(abs(minimumY - (viewport.y - expectedSide) / 2) < 2e-7)
                    #expect(abs(maximumY - (viewport.y + expectedSide) / 2) < 2e-7)
                    #expect(domain.targetWorldSide.isFinite)
                }
            }
        }
    }
}

@Test func viewportCurvePreviewClipsSampledSegmentsAndPreservesGaps() throws {
    let mesh = try SpaceParametricCurveSampler().sample(
        SpaceParametricCurveExpressionParser.parse(x: "t", y: "0", z: "0"),
        parameterRange: -10...10, subdivisions: 20
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 5), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(200, 200), targetSideFraction: 0.2,
        depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
    )
    let preview = try #require(SpaceViewportCurvePreview.make(from: mesh, clippedTo: domain))
    #expect(!preview.segmentIndices.isEmpty)
    #expect(preview.vertices.count == preview.segmentIndices.count)
    for vertex in preview.vertices {
        let point = SIMD3(vertex.x, vertex.y, vertex.z)
        #expect(domain.inwardHalfSpaces.allSatisfy { $0.signedDistance(to: point) <= 1e-10 })
    }
    #expect((preview.vertices.map(\.x).max() ?? 0) < 2)
    #expect((preview.vertices.map(\.x).min() ?? 0) > -2)

    let crossingChord = try SpaceParametricCurveSampler().sample(
        SpaceParametricCurveExpressionParser.parse(x: "t", y: "0", z: "0"),
        parameterRange: -10...10, subdivisions: 1
    )
    #expect(crossingChord.vertices.allSatisfy { abs($0.x) > 2 })
    let crossingPreview = try #require(
        SpaceViewportCurvePreview.make(from: crossingChord, clippedTo: domain)
    )
    #expect(crossingPreview.segmentIndices.count == 2)
    #expect(crossingPreview.vertices.allSatisfy { abs($0.x) < 2 })

    let gappedMesh = try SpaceParametricCurveSampler().sample(
        SpaceParametricCurveExpressionParser.parse(x: "1 / t", y: "0", z: "0"),
        parameterRange: -2...2, subdivisions: 4
    )
    let gappedPreview = try #require(SpaceViewportCurvePreview.make(from: gappedMesh, clippedTo: domain))
    #expect(gappedMesh.segmentCount == 2)
    #expect(gappedPreview.segmentIndices.count == 2 * gappedMesh.segmentCount)
    let outsideMesh = try SpaceParametricCurveSampler().sample(
        SpaceParametricCurveExpressionParser.parse(x: "10", y: "0", z: "0"),
        parameterRange: -1...1, subdivisions: 2
    )
    let outsidePreview = try #require(SpaceViewportCurvePreview.make(from: outsideMesh, clippedTo: domain))
    #expect(outsidePreview.segmentIndices.isEmpty)
}

@Test func viewportDomainMapsUniformSceneScaleBackToMathematicalAxes() throws {
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 0.5), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(800, 800), targetSideFraction: 0.8,
        sceneAxisScale: SIMD3(repeating: 0.1),
        depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
    )
    let unscaled = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 0.5), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(800, 800), targetSideFraction: 0.8,
        depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
    )
    #expect(domain.mathematicalCorners.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    #expect(abs(domain.mathematicalCorners[1].x / unscaled.mathematicalCorners[1].x - 10) < 1e-10)
    #expect(abs(domain.mathematicalCorners[2].z / unscaled.mathematicalCorners[2].z - 10) < 1e-10)
}

@MainActor
@Test func controlledSceneViewRebuildsDomainFromItsLiveSceneKitCamera() async throws {
    let view = SpaceControlledSceneView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    let camera = SCNNode()
    camera.camera = SCNCamera()
    camera.camera?.fieldOfView = 60
    camera.position = SCNVector3(0, 0, 10)
    let target = SCNNode()
    view.connect(cameraNode: camera, target: target)
    var notifications = 0
    view.onViewportSamplingDomainChange = { _, _ in notifications += 1 }
    view.refreshViewportSamplingDomain()
    let first = try #require(view.viewportSamplingDomain)
    #expect(notifications == 0)
    await Task.yield()
    view.refreshViewportSamplingDomain()
    #expect(notifications == 1)
    await Task.yield()
    #expect(notifications == 1)

    camera.position = SCNVector3(0, 0, 20)
    view.refreshViewportSamplingDomain()
    let second = try #require(view.viewportSamplingDomain)
    #expect(notifications == 1)
    await Task.yield()
    #expect(notifications == 2)
    #expect(second.targetScreenSidePixels == first.targetScreenSidePixels)
    #expect(abs(second.targetWorldSide / first.targetWorldSide - 2) < 1e-5)

    view.setFrameSize(NSSize(width: 800, height: 400))
    let resized = try #require(view.viewportSamplingDomain)
    #expect(notifications == 2)
    await Task.yield()
    #expect(notifications == 3)
    #expect(abs(resized.targetScreenSidePixels / second.targetScreenSidePixels - 2.0 / 3.0) < 1e-8)
    #expect(abs(resized.targetWorldSide / second.targetWorldSide - 1) < 1e-5)
}

@Test func sampledSurfacePreviewClipsCrossingTrianglesToFiniteVolume() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("0"),
        xDomain: -4...4, yDomain: -4...4, subdivisions: 16
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 5), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(600, 600), targetSideFraction: 0.4,
        depthPolicy: .init(nearScale: 0.2, farScale: 1)
    )
    let clipped = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))
    #expect(!clipped.triangleIndices.isEmpty)
    #expect(Set(clipped.vertices.map(ViewportTestPointKey.init)).count == clipped.vertices.count)
    let clippedWidth = (clipped.vertices.map(\.x).max() ?? 0) - (clipped.vertices.map(\.x).min() ?? 0)
    #expect(clippedWidth < mesh.xDomain.upperBound - mesh.xDomain.lowerBound)
    for vertex in clipped.vertices {
        let point = SIMD3(vertex.x, vertex.y, vertex.z)
        #expect(domain.inwardHalfSpaces.allSatisfy { $0.signedDistance(to: point) < 1e-10 })
    }
}

@Test func viewportClipKeepsTriangleWhoseThreeVerticesAreOutsideDifferentFaces() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("0"),
        xDomain: -4...4, yDomain: -4...4, subdivisions: 2
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0.6, 0, 5.4), target: SIMD3(0.6, 0, 0.4), upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(800, 800), targetSideFraction: 0.05,
        depthPolicy: .init(nearScale: 0.2, farScale: 1)
    )
    #expect(mesh.vertices.allSatisfy { vertex in
        let point = SIMD3(vertex.x, vertex.y, vertex.z)
        return domain.inwardHalfSpaces.contains { $0.signedDistance(to: point) > 0 }
    })
    #expect(!domain.inwardHalfSpaces.contains { plane in
        mesh.vertices.allSatisfy { plane.signedDistance(to: SIMD3($0.x, $0.y, $0.z)) > 0 }
    })

    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))

    #expect(preview.triangleIndices.count > 0)
    #expect(preview.vertices.allSatisfy { vertex in
        let point = SIMD3(vertex.x, vertex.y, vertex.z)
        return domain.inwardHalfSpaces.allSatisfy { $0.signedDistance(to: point) <= 1e-10 }
    })
}

@Test func viewportPreviewKeepsFullyContainedTrianglesUnchanged() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("0"),
        xDomain: -3...3, yDomain: -3...3, subdivisions: 4
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 20), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 2),
        viewportPixels: SIMD2(800, 800), targetSideFraction: 0.8,
        depthPolicy: .init(nearScale: 0.1, farScale: 2)
    )
    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))

    #expect(preview.triangleIndices.count == mesh.triangleIndices.count)
    #expect(preview.vertices.count == mesh.vertices.count)
    #expect(Set(preview.triangleIndices).count == mesh.vertices.count)
    #expect(mesh.vertices.allSatisfy(preview.vertices.contains))
}

@Test func viewportPreviewPreservesSharedVerticesForContainedSurface() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("x^2 + y^2"),
        xDomain: -2...2, yDomain: -2...2, subdivisions: 8
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 100), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(1000, 1000), targetSideFraction: 0.8,
        depthPolicy: .init(nearScale: 1.05, farScale: 2)
    )
    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))

    #expect(preview.triangleIndices.count == mesh.triangleIndices.count)
    #expect(preview.vertices.count == mesh.vertices.count)
    #expect(mesh.vertices.allSatisfy(preview.vertices.contains))
    #expect(Set(preview.triangleIndices).count < preview.triangleIndices.count)

    let heightScale = mesh.displayHeightScale
    let sourceSceneVertices = mesh.vertices.map {
        SCNVector3($0.x, $0.z * heightScale, $0.y)
    }
    var sourceSceneIndices: [UInt32] = []
    for offset in stride(from: 0, to: mesh.triangleIndices.count, by: 3) {
        sourceSceneIndices.append(contentsOf: [
            mesh.triangleIndices[offset], mesh.triangleIndices[offset + 2], mesh.triangleIndices[offset + 1]
        ])
    }
    let expectedNormalData = try #require(
        SpaceSceneGeometry.normalData(vertices: sourceSceneVertices, indices: sourceSceneIndices)
    )
    #expect(expectedNormalData.count == mesh.vertices.count * SpaceSceneGeometry.normalDataStride)
    #expect(preview.normalData.count == preview.vertices.count * SpaceSceneGeometry.normalDataStride)
    let expectedNormals = expectedNormalData.withUnsafeBytes { rawBuffer in
        (0..<(expectedNormalData.count / MemoryLayout<Float>.size)).map {
            rawBuffer.loadUnaligned(
                fromByteOffset: $0 * MemoryLayout<Float>.size,
                as: Float.self
            )
        }
    }
    let actualNormals = preview.normalData.withUnsafeBytes { rawBuffer in
        (0..<(preview.normalData.count / MemoryLayout<Float>.size)).map {
            rawBuffer.loadUnaligned(
                fromByteOffset: $0 * MemoryLayout<Float>.size,
                as: Float.self
            )
        }
    }
    for (sourceIndex, point) in mesh.vertices.enumerated() {
        let previewIndex = try #require(preview.vertices.firstIndex(of: point))
        for component in 0..<3 {
            #expect(actualNormals[previewIndex * 3 + component] == expectedNormals[sourceIndex * 3 + component])
        }
    }
}

@Test func viewportPreviewClipsParametricTriangleMeshWithoutChangingItsMathVertices() throws {
    let definition = try SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "0")
    let mesh = try SpaceParametricSurfaceSampler().sample(
        definition, uRange: -10...10, vRange: -10...10, subdivisions: 8
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 5), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(800, 600), targetSideFraction: 0.8,
        depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
    )

    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))
    #expect(!preview.triangleIndices.isEmpty)
    #expect(preview.vertices.allSatisfy { abs($0.z) < 1e-12 })
    #expect(preview.vertices.allSatisfy { point in
        let coordinate = SIMD3(point.x, point.y, point.z)
        return domain.inwardHalfSpaces.allSatisfy { $0.signedDistance(to: coordinate) <= 1e-10 }
    })
    #expect(preview.normalData.count == preview.vertices.count * SpaceSceneGeometry.normalDataStride)
}

@Test func viewportClipPreservesParametricSurfaceHolesAtUndefinedColumns() throws {
    let definition = try SpaceParametricSurfaceExpressionParser.parse(
        x: "u", y: "v", z: "1 / (u - 0.5)"
    )
    let mesh = try SpaceParametricSurfaceSampler().sample(
        definition, uRange: 0...1, vRange: -1...1, subdivisions: 40
    )
    #expect(mesh.omittedParameterSamples > 0)

    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0.5, 0, 8), target: SIMD3(0.5, 0, 0), upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(800, 600), targetSideFraction: 0.8,
        depthPolicy: .init(nearScale: 0.05, farScale: 1)
    )

    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))
    for offset in stride(from: 0, to: preview.triangleIndices.count, by: 3) {
        let uCoordinates = (0..<3).map { corner in
            preview.vertices[Int(preview.triangleIndices[offset + corner])].x
        }
        #expect(!(uCoordinates.contains(where: { $0 < 0.5 })
            && uCoordinates.contains(where: { $0 > 0.5 })))
    }
}

@Test func sceneNormalDataMatchesDeclaredFloatVertexLayout() throws {
    let data = try #require(SpaceSceneGeometry.normalData(
        vertices: [SCNVector3(0, 0, 0), SCNVector3(1, 0, 0), SCNVector3(0, 1, 0)],
        indices: [0, 1, 2]
    ))

    #expect(data.count == 3 * 3 * MemoryLayout<Float>.size)
    let components = data.withUnsafeBytes { rawBuffer in
        (0..<(data.count / MemoryLayout<Float>.size)).map {
            rawBuffer.loadUnaligned(fromByteOffset: $0 * MemoryLayout<Float>.size, as: Float.self)
        }
    }
    #expect(components == [0, 0, 1, 0, 0, 1, 0, 0, 1])
}

@Test func viewportClipDoesNotEmitTrianglesCollapsedBySceneKitFloatCoordinates() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("0"),
        xDomain: 100_000_000...100_000_016, yDomain: -8...8, subdivisions: 2
    )
    #expect(SpaceSurfaceSceneRepresentability.diagnostic(for: mesh) == nil)
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(100_000_008, 0, 5),
        target: SIMD3(100_000_008, 0, 0), upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(200, 200), targetSideFraction: 0.01,
        computeMarginPixels: 0, depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
    )

    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))
    #expect(preview.triangleIndices.isEmpty)
}

@Test func viewportClipsTrianglesWithNoSampleVertexInsideTheVolume() throws {
    // The coarse source grid has x/y coordinates -2, 0, 2. Centering a narrow
    // view between those coordinates means the retained region is crossed by
    // triangles whose three source vertices are all outside the view volume.
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("0"),
        xDomain: -2...2, yDomain: -2...2, subdivisions: 2
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0.4, 0, 5), target: SIMD3(0.4, 0, 0), upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(200, 200), targetSideFraction: 0.1,
        depthPolicy: .init(nearScale: 0.1, farScale: 0.1)
    )
    let sourcePoints = stride(from: 0, to: mesh.triangleIndices.count, by: 3).map { offset in
        (0..<3).map { corner in
            let vertex = mesh.vertices[Int(mesh.triangleIndices[offset + corner])]
            return SIMD3(vertex.x, vertex.y, vertex.z)
        }
    }
    #expect(sourcePoints.allSatisfy { triangle in
        triangle.allSatisfy { point in domain.inwardHalfSpaces.contains { $0.signedDistance(to: point) > 0 } }
    })

    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))
    #expect(!preview.triangleIndices.isEmpty)
    #expect(preview.vertices.allSatisfy { vertex in
        let point = SIMD3(vertex.x, vertex.y, vertex.z)
        return domain.inwardHalfSpaces.allSatisfy { $0.signedDistance(to: point) < 1e-10 }
    })
}

@Test func viewportClipsSurfaceAcrossAllSixFiniteVolumeFaces() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("x + y"),
        xDomain: -20...20, yDomain: -20...20, subdivisions: 40
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(-6, -6, 2), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(800, 800), targetSideFraction: 0.8,
        depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
    )
    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))
    #expect(!preview.triangleIndices.isEmpty)

    for plane in domain.inwardHalfSpaces {
        let nearestBoundaryDistance = preview.vertices.map { vertex in
            abs(plane.signedDistance(to: SIMD3(vertex.x, vertex.y, vertex.z)))
        }.min()
        #expect(nearestBoundaryDistance.map { $0 < 1e-8 } == true)
    }
    #expect(preview.vertices.allSatisfy { vertex in
        let point = SIMD3(vertex.x, vertex.y, vertex.z)
        return domain.inwardHalfSpaces.allSatisfy { $0.signedDistance(to: point) <= 1e-8 }
    })
}

@Test func viewportClipDoesNotEmitDegenerateTrianglesWhenVerticesLieOnSideFace() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("0"),
        xDomain: -4...4, yDomain: -4...4, subdivisions: 4
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 5), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 2),
        viewportPixels: SIMD2(500, 500), targetSideFraction: 0.4,
        computeMarginPixels: 0, depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
    )
    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))
    #expect(!preview.triangleIndices.isEmpty)

    for offset in stride(from: 0, to: preview.triangleIndices.count, by: 3) {
        let ids = [preview.triangleIndices[offset], preview.triangleIndices[offset + 1], preview.triangleIndices[offset + 2]]
        #expect(Set(ids).count == 3)
        let a = preview.vertices[Int(ids[0])]
        let b = preview.vertices[Int(ids[1])]
        let c = preview.vertices[Int(ids[2])]
        let ab = SIMD3(b.x - a.x, b.y - a.y, b.z - a.z)
        let ac = SIMD3(c.x - a.x, c.y - a.y, c.z - a.z)
        #expect(simd_length(simd_cross(ab, ac)) > 0)
    }
}

@Test func viewportClipDoesNotEmitDegenerateTrianglesAtSingleVertexCornerTangency() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("0"),
        xDomain: -2...2, yDomain: -2...2, subdivisions: 2
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(1, 1, 10), target: SIMD3(1, 1, 0), upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 2),
        viewportPixels: SIMD2(100, 100), targetSideFraction: 0.1,
        computeMarginPixels: 0, depthPolicy: .init(nearScale: 0.1, farScale: 1)
    )

    let tangentCorner = SIMD3<Double>.zero
    #expect(domain.inwardHalfSpaces.filter {
        abs($0.signedDistance(to: tangentCorner)) < 1e-12
    }.count >= 2)
    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))
    #expect(!preview.triangleIndices.isEmpty)

    for offset in stride(from: 0, to: preview.triangleIndices.count, by: 3) {
        let a = preview.vertices[Int(preview.triangleIndices[offset])]
        let b = preview.vertices[Int(preview.triangleIndices[offset + 1])]
        let c = preview.vertices[Int(preview.triangleIndices[offset + 2])]
        let ab = SIMD3(b.x - a.x, b.y - a.y, b.z - a.z)
        let ac = SIMD3(c.x - a.x, c.y - a.y, c.z - a.z)
        #expect(simd_length(simd_cross(ab, ac)) > 0)
    }
}

@Test func viewportTangencyAtNearDepthFaceDoesNotCreatePreviewArea() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("4 + x^2 + y^2"),
        xDomain: -1...1, yDomain: -1...1, subdivisions: 40
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 5), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(800, 800), targetSideFraction: 0.8,
        depthPolicy: .init(nearScale: 4 / (2 * 5 * tan(Double.pi / 6) * 0.8), farScale: 2)
    )
    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))

    // The z = 4 + x² + y² mesh touches the near face only at the origin; that zero-area
    // mathematical contact must not become a display triangle.
    #expect(preview.triangleIndices.isEmpty)
}

@Test func viewportTangencyAlongNearDepthLineDoesNotCreateZeroAreaTriangles() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("4 + x^2"),
        xDomain: -1...1, yDomain: -1...1, subdivisions: 40
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 5), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(800, 800), targetSideFraction: 0.8,
        depthPolicy: .init(
            nearScale: 4 / (2 * 5 * tan(Double.pi / 6) * 0.8), farScale: 2
        )
    )

    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))
    #expect(preview.triangleIndices.count == 0)
}

@MainActor
@Test func viewportPreviewUsesTheExistingSmoothNormalsInSceneGeometry() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("x^2 + y^2"),
        xDomain: -2...2, yDomain: -2...2, subdivisions: 12
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 5), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(800, 800), targetSideFraction: 0.8,
        computeMarginPixels: 40, depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
    )
    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))
    let sceneVertices = preview.vertices.map {
        SCNVector3($0.x, $0.z * mesh.displayHeightScale, $0.y)
    }
    var sceneIndices: [UInt32] = []
    for offset in stride(from: 0, to: preview.triangleIndices.count, by: 3) {
        sceneIndices.append(contentsOf: [
            preview.triangleIndices[offset], preview.triangleIndices[offset + 2], preview.triangleIndices[offset + 1]
        ])
    }
    var accumulated = Array(repeating: SCNVector3Zero, count: sceneVertices.count)
    for offset in stride(from: 0, to: sceneIndices.count, by: 3) {
        let first = Int(sceneIndices[offset])
        let second = Int(sceneIndices[offset + 1])
        let third = Int(sceneIndices[offset + 2])
        let a = sceneVertices[first]
        let b = sceneVertices[second]
        let c = sceneVertices[third]
        let ab = SCNVector3(b.x - a.x, b.y - a.y, b.z - a.z)
        let ac = SCNVector3(c.x - a.x, c.y - a.y, c.z - a.z)
        let normal = SCNVector3(
            ab.y * ac.z - ab.z * ac.y,
            ab.z * ac.x - ab.x * ac.z,
            ab.x * ac.y - ab.y * ac.x
        )
        accumulated[first] = SCNVector3(
            accumulated[first].x + normal.x, accumulated[first].y + normal.y, accumulated[first].z + normal.z
        )
        accumulated[second] = SCNVector3(
            accumulated[second].x + normal.x, accumulated[second].y + normal.y, accumulated[second].z + normal.z
        )
        accumulated[third] = SCNVector3(
            accumulated[third].x + normal.x, accumulated[third].y + normal.y, accumulated[third].z + normal.z
        )
    }
    let expectedNormals = accumulated.map { normal -> SCNVector3 in
        let length = sqrt(normal.x * normal.x + normal.y * normal.y + normal.z * normal.z)
        guard length.isFinite, length > 0 else { return SCNVector3(0, 1, 0) }
        return SCNVector3(normal.x / length, normal.y / length, normal.z / length)
    }
    let expectedNormalComponents = expectedNormals.flatMap { [Float($0.x), Float($0.y), Float($0.z)] }
    let expectedNormalData = expectedNormalComponents.withUnsafeBufferPointer { Data(buffer: $0) }
    #expect(preview.normalData == expectedNormalData)

    let coordinator = SpaceSceneCoordinator()
    coordinator.install(
        mesh, selectedPoint: nil, spatialPoints: [], resetRequest: UUID(), framePlotRequest: UUID(),
        cameraCommand: nil, showsReferenceGeometry: false, cameraConfiguration: nil,
        onCameraConfigurationChange: { _ in }, viewportPreview: preview
    )
    let surface = try #require(coordinator.scene.rootNode.childNodes.first { $0.name == "surface: z = \(mesh.sourceText)" })
    let normalSource = try #require(surface.geometry?.sources.first { $0.semantic == .normal })
    #expect(normalSource.data == preview.normalData)
    #expect(normalSource.vectorCount == preview.vertices.count)
    #expect(normalSource.usesFloatComponents)
    #expect(normalSource.bytesPerComponent == MemoryLayout<Float>.size)
    #expect(normalSource.dataStride == SpaceSceneGeometry.normalDataStride)
}

@Test func viewportSampleReuseAcceptsBufferedPanButRejectsUnsafeScaleAndOrbit() throws {
    func make(camera: SIMD3<Double>, target: SIMD3<Double>, margin: Double = 40) throws -> SpaceViewportSamplingDomain {
        try .make(cameraPosition: camera, target: target, upDirection: SIMD3(0, 1, 0),
                  projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
                  viewportPixels: SIMD2(1200, 800), targetSideFraction: 0.8,
                  computeMarginPixels: margin, depthPolicy: .init(nearScale: 0.25, farScale: 1.5))
    }
    let original = try make(camera: SIMD3(0, 0, 10), target: .zero)
    let pan = try make(camera: SIMD3(0.1, 0, 10), target: SIMD3(0.1, 0, 0))
    let zoomIn = try make(camera: SIMD3(0, 0, 9.9), target: .zero)
    let zoomOutWithinScreenMargin = try make(camera: SIMD3(0, 0, 10.2), target: .zero)
    let zoomOutBeyondScreenMargin = try make(camera: SIMD3(0, 0, 11), target: .zero)
    let orbit = try make(camera: SIMD3(1, 0, 9.95), target: .zero)
    let outsideBuffer = try make(camera: SIMD3(4, 0, 10), target: SIMD3(4, 0, 0))
    let authoredX = -100.0...100.0
    let authoredY = -100.0...100.0
    let originalWindow = try #require(original.parameterWindow(xDomain: authoredX, yDomain: authoredY))
    let cachedMesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("x^2 + y^2"),
        xDomain: originalWindow.x, yDomain: originalWindow.y, subdivisions: 40
    )
    func requiredWindow(for domain: SpaceViewportSamplingDomain) throws -> (x: ClosedRange<Double>, y: ClosedRange<Double>) {
        try #require(domain.targetParameterWindow(xDomain: authoredX, yDomain: authoredY))
    }
    #expect(SpaceViewportSampleReuse.canReuse(
        cachedMesh, sampledFor: original, current: pan, requiredWindow: try requiredWindow(for: pan)
    ))
    #expect(!SpaceViewportSampleReuse.canReuse(
        cachedMesh, sampledFor: original, current: zoomIn, requiredWindow: try requiredWindow(for: zoomIn)
    ))
    // The 40-pixel screen margin does not extend the finite depth interval. At this
    // 2% zoom-out, the current target's y parameter envelope extends past the cached mesh.
    let zoomOutWindow = try requiredWindow(for: zoomOutWithinScreenMargin)
    #expect(zoomOutWindow.y.lowerBound < cachedMesh.yDomain.lowerBound)
    #expect(!SpaceViewportSampleReuse.canReuse(
        cachedMesh, sampledFor: original, current: zoomOutWithinScreenMargin,
        requiredWindow: try requiredWindow(for: zoomOutWithinScreenMargin)
    ))
    #expect(!SpaceViewportSampleReuse.canReuse(
        cachedMesh, sampledFor: original, current: zoomOutBeyondScreenMargin,
        requiredWindow: try requiredWindow(for: zoomOutBeyondScreenMargin)
    ))
    #expect(!SpaceViewportSampleReuse.canReuse(
        cachedMesh, sampledFor: original, current: orbit, requiredWindow: try requiredWindow(for: orbit)
    ))
    #expect(!SpaceViewportSampleReuse.canReuse(
        cachedMesh, sampledFor: original, current: outsideBuffer,
        requiredWindow: try requiredWindow(for: outsideBuffer)
    ))

    let unbuffered = try make(camera: SIMD3(0, 0, 10), target: .zero, margin: 0)
    let unbufferedPan = try make(camera: SIMD3(0.1, 0, 10), target: SIMD3(0.1, 0, 0), margin: 0)
    let unbufferedWindow = try #require(unbuffered.parameterWindow(xDomain: authoredX, yDomain: authoredY))
    let unbufferedMesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("x^2 + y^2"),
        xDomain: unbufferedWindow.x, yDomain: unbufferedWindow.y, subdivisions: 40
    )
    #expect(SpaceViewportSampleReuse.canReuse(
        unbufferedMesh, sampledFor: unbuffered, current: unbuffered,
        requiredWindow: unbufferedWindow
    ))
    #expect(!SpaceViewportSampleReuse.canReuse(
        unbufferedMesh, sampledFor: unbuffered, current: unbufferedPan,
        requiredWindow: try requiredWindow(for: unbufferedPan)
    ))
}

@Test func viewportPreviewResolutionTracksBackingPixelsWithinSamplingBudget() throws {
    func make(viewport: SIMD2<Double>) throws -> SpaceViewportSamplingDomain {
        try .make(
            cameraPosition: SIMD3(0, 0, 10), target: .zero, upDirection: SIMD3(0, 1, 0),
            projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
            viewportPixels: viewport, targetSideFraction: 0.8, computeMarginPixels: 40,
            depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
        )
    }

    let original = try make(viewport: SIMD2(1200, 800))
    let doubledBackingPixels = try make(viewport: SIMD2(2400, 1600))
    #expect(doubledBackingPixels.targetWorldSide == original.targetWorldSide)
    #expect(doubledBackingPixels.targetScreenSidePixels == 2 * original.targetScreenSidePixels)

    let authored = -20.0...20.0
    let originalWindow = try #require(original.parameterWindow(xDomain: authored, yDomain: authored))
    let cached = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("x^2 + y^2"),
        xDomain: originalWindow.x, yDomain: originalWindow.y, subdivisions: 40
    )
    let targetWindow = try #require(doubledBackingPixels.targetParameterWindow(
        xDomain: authored, yDomain: authored
    ))
    let requested = SpaceViewportSampleReuse.requestedSubdivisions(
        authoredSubdivisions: 40,
        cachedMesh: cached,
        sampledFor: original,
        current: doubledBackingPixels
    )
    #expect(requested == 80)
    #expect(!SpaceViewportSampleReuse.canReuse(
        cached, sampledFor: original, current: doubledBackingPixels,
        requiredWindow: targetWindow, requiredSubdivisions: requested
    ))

    let reducedBackingPixels = try make(viewport: SIMD2(600, 400))
    #expect(SpaceViewportSampleReuse.requestedSubdivisions(
        authoredSubdivisions: 40,
        cachedMesh: cached,
        sampledFor: original,
        current: reducedBackingPixels
    ) == 40)

    let doubledWindow = try #require(doubledBackingPixels.parameterWindow(
        xDomain: authored, yDomain: authored
    ))
    let higherResolutionCache = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("x^2 + y^2"),
        xDomain: doubledWindow.x, yDomain: doubledWindow.y, subdivisions: 80
    )
    #expect(SpaceViewportSampleReuse.requestedSubdivisions(
        authoredSubdivisions: 40,
        cachedMesh: higherResolutionCache,
        sampledFor: doubledBackingPixels,
        current: reducedBackingPixels
    ) == 40)

    let veryLarge = try make(viewport: SIMD2(48_000, 32_000))
    #expect(SpaceViewportSampleReuse.requestedSubdivisions(
        authoredSubdivisions: 40,
        cachedMesh: cached,
        sampledFor: original,
        current: veryLarge
    ) == 256)
}

@Test func viewportDomainRejectsInvalidAndBehindCameraRangesButSupportsLargeFiniteScales() throws {
    let policy = SpaceViewportSamplingDomain.DepthPolicy(nearScale: 0.2, farScale: 1)
    #expect(throws: SpaceViewportSamplingDomain.Failure.invalidProjection) {
        try SpaceViewportSamplingDomain.make(
            cameraPosition: SIMD3(0, 0, 5), target: .zero, upDirection: SIMD3(0, 1, 0),
            projection: .perspective(verticalFieldOfViewRadians: .pi),
            viewportPixels: SIMD2(800, 600), depthPolicy: policy
        )
    }
    #expect(throws: SpaceViewportSamplingDomain.Failure.nearPlaneBehindCamera) {
        try SpaceViewportSamplingDomain.make(
            cameraPosition: SIMD3(0, 0, 1), target: .zero, upDirection: SIMD3(0, 1, 0),
            projection: .perspective(verticalFieldOfViewRadians: .pi * 0.8),
            viewportPixels: SIMD2(800, 600), depthPolicy: .init(nearScale: 1, farScale: 1)
        )
    }
    let large = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(1e200, 0, 0), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 4),
        viewportPixels: SIMD2(1200, 800), depthPolicy: policy
    )
    #expect(large.nearDepth.isFinite && large.farDepth.isFinite)
    #expect(large.mathematicalCorners.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
}

@Test func viewportDomainBuildsAllFiniteHalfSpacesAtLargeScales() throws {
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 1e200), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(1000, 800), targetSideFraction: 0.8,
        depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
    )

    let halfSpaces = domain.inwardHalfSpaces
    #expect(halfSpaces.count == 6)
    #expect(halfSpaces.allSatisfy {
        $0.normal.x.isFinite && $0.normal.y.isFinite && $0.normal.z.isFinite
            && $0.anchor.x.isFinite && $0.anchor.y.isFinite && $0.anchor.z.isFinite
    })
    #expect(halfSpaces.allSatisfy { $0.signedDistance(to: .zero) <= 0 })

    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("0"),
        xDomain: -1e308...1e308, yDomain: -1e308...1e308, subdivisions: 2
    )
    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))
    #expect(!preview.triangleIndices.isEmpty)
    #expect(preview.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    #expect(preview.vertices.allSatisfy { vertex in
        let point = SIMD3(vertex.x, vertex.y, vertex.z)
        return halfSpaces.allSatisfy { $0.signedDistance(to: point) <= 1e185 }
    })
}

@Test func viewportDomainRejectsCornersThatCollapseUnderMathematicalAxisMapping() {
    #expect(throws: SpaceViewportSamplingDomain.Failure.unrepresentableDomain) {
        try SpaceViewportSamplingDomain.make(
            cameraPosition: SIMD3(0, 1e308, 2e291),
            target: SIMD3(0, 1e308, 0),
            upDirection: SIMD3(0, 1, 0),
            projection: .perspective(verticalFieldOfViewRadians: .pi / 2),
            viewportPixels: SIMD2(1000, 1000),
            targetSideFraction: 0.8,
            sceneAxisScale: SIMD3(1, 1e308, 1),
            depthPolicy: .init(nearScale: 0.1, farScale: 0.1)
        )
    }
}

@Test func viewportDomainRejectsCollapsedTargetEvenWhenComputeMarginIsRepresentable() {
    #expect(throws: SpaceViewportSamplingDomain.Failure.unrepresentableDomain) {
        try SpaceViewportSamplingDomain.make(
            cameraPosition: SIMD3(0, 1e308, 2e291),
            target: SIMD3(0, 1e308, 0),
            upDirection: SIMD3(0, 1, 0),
            projection: .perspective(verticalFieldOfViewRadians: .pi / 2),
            viewportPixels: SIMD2(1000, 1000),
            targetSideFraction: 0.8,
            computeMarginPixels: 100_000_000,
            sceneAxisScale: SIMD3(repeating: 1e308),
            depthPolicy: .init(nearScale: 0.1, farScale: 0.1)
        )
    }
}
