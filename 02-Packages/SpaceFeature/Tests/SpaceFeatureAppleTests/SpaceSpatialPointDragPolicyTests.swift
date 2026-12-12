@testable import SpaceFeatureApple
import SceneKit
import Testing
import Geometry
import SpaceFeature

@Test func pointDragRejectsNearParallelIncidenceAtTheDocumentedBoundary() {
    #expect(!SpaceSpatialPointDragPolicy.accepts(incidence: 0))
    #expect(!SpaceSpatialPointDragPolicy.accepts(incidence: Double(0.01).nextDown))
    #expect(SpaceSpatialPointDragPolicy.accepts(incidence: 0.01))
    #expect(SpaceSpatialPointDragPolicy.accepts(incidence: 1))
    #expect(!SpaceSpatialPointDragPolicy.accepts(incidence: .nan))
}

@Test func mappedErrorRadiusIncludesDisplayScaleRoundoff() throws {
    let unscaled = try #require(SpaceSpatialPointDragPolicy.mappedRadius(0.0000001, center: 2, scale: 1))
    let scaled = try #require(SpaceSpatialPointDragPolicy.mappedRadius(0.0000001, center: 2, scale: 4))

    #expect(unscaled == 0.0000001)
    #expect(scaled >= 0.000000025)
    #expect(SpaceSpatialPointDragPolicy.mappedRadius(1, center: .infinity, scale: 2) == nil)
}

@Test func sceneKitPointerRayWidensCoordinatesBeforeSubtracting() throws {
    let extent = Float.greatestFiniteMagnitude
    let ray = try #require(SpaceSpatialPointDragRayBuilder.make(
        near: SCNVector3(-extent, 0, 0),
        far: SCNVector3(extent, 1, 0)
    ))

    #expect(ray.origin.x == -Double(extent))
    #expect(ray.direction.x == 1)
    #expect(ray.direction.y > 0)
}

@Test func sceneKitPointerRayRejectsNonFiniteCoordinates() {
    #expect(SpaceSpatialPointDragRayBuilder.make(
        near: SCNVector3(Float.nan, 0, 0),
        far: SCNVector3(1, 0, 0)
    ) == nil)
}

@Test func pointDragConstraintPlaneStaysAnchoredToTheStartOfTheGesture() throws {
    let start = try #require(SpatialPoint3D(x: 1, y: 2, z: 3))
    let plane = try #require(SpaceSpatialPointDragConstraintPlane.make(through: start, constraint: .xy))

    let firstRay = try #require(SpatialRay3D(
        origin: SpatialPoint3D(x: 0, y: 0, z: 3)!,
        direction: SpatialVector3D(x: 1, y: 1, z: 0)!
    ))
    let previewAfterFirstMove = try #require(SpatialPoint3D(x: 2, y: 2.0000002, z: 3))
    let secondRay = try #require(SpatialRay3D(
        origin: SpatialPoint3D(x: 4, y: 0, z: 5)!,
        direction: SpatialVector3D(x: 0, y: 1, z: -1)!
    ))

    guard case let .success(first) = SpatialInteractionSolver.intersect(ray: firstRay, plane: plane),
          case let .success(second) = SpatialInteractionSolver.intersect(ray: secondRay, plane: plane) else {
        Issue.record("Expected both pointer rays to intersect the captured constraint plane")
        return
    }

    #expect(first.point.y == start.y)
    #expect(second.point.y == start.y)
    #expect(previewAfterFirstMove.y != start.y)
}
