import Foundation
import Testing
@testable import Geometry

private func point(_ x: Double, _ y: Double, _ z: Double) -> SpatialPoint3D {
    SpatialPoint3D(x: x, y: y, z: z)!
}

private func vector(_ x: Double, _ y: Double, _ z: Double) -> SpatialVector3D {
    SpatialVector3D(x: x, y: y, z: z)!
}

@Test func rayIntersectsObliquePlaneAndReportsApproximateEvidence() throws {
    let ray = try #require(SpatialRay3D(origin: point(0, 0, 0), direction: vector(1, 1, 1)))
    let plane = try #require(SpatialPlane3D(point: point(2, 0, 0), normal: vector(1, 1, 0)))

    guard case let .success(hit) = SpatialInteractionSolver.intersect(ray: ray, plane: plane) else {
        Issue.record("Expected a forward intersection")
        return
    }
    #expect(abs(hit.point.x - 1) < 1e-12)
    #expect(abs(hit.point.y - 1) < 1e-12)
    #expect(abs(hit.point.z - 1) < 1e-12)
    #expect(abs(hit.rayDistance - sqrt(3)) < 1e-12)
    #expect(abs(hit.incidence - sqrt(2.0 / 3.0)) < 1e-12)
    let bound = try #require(hit.arithmeticErrorBound)
    #expect(bound.rayDistance.isFinite && bound.rayDistance >= 0)
    #expect(bound.rayDistance >= abs(hit.rayDistance - 1 / ray.direction.x))
    #expect(bound.point.x >= abs(hit.point.x - 1))
    #expect(bound.point.y >= abs(hit.point.y - 1))
    #expect(bound.point.z >= abs(hit.point.z - 1))
    #expect(bound.point.x < 1e-12)
    #expect(bound.point.y < 1e-12)
    #expect(bound.point.z < 1e-12)
}

@Test func rayParallelToPlaneReturnsExplicitFailure() throws {
    let ray = try #require(SpatialRay3D(origin: point(0, 0, 1), direction: vector(1, 0, 0)))
    let plane = try #require(SpatialPlane3D(point: point(0, 0, 0), normal: vector(0, 0, 1)))

    #expect(SpatialInteractionSolver.intersect(ray: ray, plane: plane) == .failure(.parallel))
}

@Test func rayContainedInPlaneDoesNotClaimUniqueIntersection() throws {
    let ray = try #require(SpatialRay3D(origin: point(0, 0, 0), direction: vector(1, 0, 0)))
    let plane = try #require(SpatialPlane3D(point: point(0, 0, 0), normal: vector(0, 0, 1)))

    #expect(SpatialInteractionSolver.intersect(ray: ray, plane: plane) == .failure(.containedInPlane))
}

@Test func planeBehindRayIsNotAcceptedAsPointerHit() throws {
    let ray = try #require(SpatialRay3D(origin: point(0, 0, 0), direction: vector(0, 0, 1)))
    let plane = try #require(SpatialPlane3D(point: point(0, 0, -2), normal: vector(0, 0, 1)))

    #expect(SpatialInteractionSolver.intersect(ray: ray, plane: plane) == .failure(.behindRay))
}

@Test func zeroDirectionAndZeroNormalCannotCreateRayOrPlane() {
    #expect(SpatialRay3D(origin: point(0, 0, 0), direction: vector(0, 0, 0)) == nil)
    #expect(SpatialPlane3D(point: point(0, 0, 0), normal: vector(0, 0, 0)) == nil)
}

@Test func normalizationHandlesLargeFiniteDirections() throws {
    let ray = try #require(SpatialRay3D(
        origin: point(0, 0, 0), direction: vector(Double.greatestFiniteMagnitude, 0, 0)
    ))
    let plane = try #require(SpatialPlane3D(point: point(2, 0, 0), normal: vector(1, 0, 0)))

    guard case let .success(hit) = SpatialInteractionSolver.intersect(ray: ray, plane: plane) else {
        Issue.record("Expected a finite intersection after scaled normalization")
        return
    }
    #expect(hit.point == point(2, 0, 0))
    #expect(hit.rayDistance == 2)
}

@Test func unrepresentableIntersectionIsReported() throws {
    let ray = try #require(SpatialRay3D(
        origin: point(Double.greatestFiniteMagnitude, 0, 0), direction: vector(1, 0, 0)
    ))
    let plane = try #require(SpatialPlane3D(point: point(-Double.greatestFiniteMagnitude, 0, 0), normal: vector(1, 0, 0)))

    #expect(SpatialInteractionSolver.intersect(ray: ray, plane: plane) == .failure(.nonFiniteResult))
}

@Test func overflowingCoordinateDifferencesCanStillClassifyAContainedRay() throws {
    let extreme = Double.greatestFiniteMagnitude
    let ray = try #require(SpatialRay3D(
        origin: point(extreme, extreme, 0),
        direction: vector(-1, -1, 0)
    ))
    let plane = try #require(SpatialPlane3D(
        point: point(-extreme, -extreme, 0),
        normal: vector(1, -1, 0)
    ))

    #expect(SpatialInteractionSolver.intersect(ray: ray, plane: plane) == .failure(.containedInPlane))
}

@Test func overflowingCoordinateDifferencesCanStillProduceAFiniteHitAfterCancellation() throws {
    let extreme = Double.greatestFiniteMagnitude
    let origin = point(extreme, extreme, 0)
    let ray = try #require(SpatialRay3D(origin: origin, direction: vector(-1, 0, 0)))
    let plane = try #require(SpatialPlane3D(
        point: point(-extreme, -extreme, 2),
        normal: vector(1, -1, 0)
    ))

    guard case let .success(hit) = SpatialInteractionSolver.intersect(ray: ray, plane: plane) else {
        Issue.record("Expected the finite zero-distance hit after signed offset cancellation")
        return
    }
    #expect(hit.point == origin)
    #expect(hit.rayDistance == 0)
}

@Test func overflowingProjectionSumCanStillProduceAFiniteHitAfterCancellation() throws {
    let extreme = Double.greatestFiniteMagnitude
    let ray = try #require(SpatialRay3D(origin: point(0, 0, 0), direction: vector(1, 0, 0)))
    let plane = try #require(SpatialPlane3D(
        point: point(extreme, extreme, -extreme),
        normal: vector(1, 1, 1)
    ))

    guard case let .success(hit) = SpatialInteractionSolver.intersect(ray: ray, plane: plane) else {
        Issue.record("Expected the finite hit after projection-sum cancellation")
        return
    }
    #expect(abs(hit.point.x / extreme - 1) < 1e-15)
    #expect(hit.point.y == 0)
    #expect(hit.point.z == 0)
    #expect(abs(hit.rayDistance / extreme - 1) < 1e-15)
    #expect(hit.arithmeticErrorBound == nil)
}

@Test func overflowFallbackDoesNotClaimACertifiedArithmeticBound() throws {
    let extreme = Double.greatestFiniteMagnitude
    let ray = try #require(SpatialRay3D(origin: point(extreme, extreme, 0), direction: vector(-1, 0, 0)))
    let plane = try #require(SpatialPlane3D(point: point(-extreme, -extreme, 2), normal: vector(1, -1, 0)))

    guard case let .success(hit) = SpatialInteractionSolver.intersect(ray: ray, plane: plane) else {
        Issue.record("Expected the finite hit after the overflow-safe offset fallback")
        return
    }
    #expect(hit.arithmeticErrorBound == nil)
}

@Test func denominatorIntervalTouchingZeroDoesNotClaimAnArithmeticBound() throws {
    let tiny = Double.leastNonzeroMagnitude
    let ray = try #require(SpatialRay3D(origin: point(0, 0, 0), direction: vector(1, 0, 0)))
    let plane = try #require(SpatialPlane3D(point: point(1, 0, 0), normal: vector(tiny, 1, 0)))

    guard case let .success(hit) = SpatialInteractionSolver.intersect(ray: ray, plane: plane) else {
        Issue.record("Expected the finite near-parallel hit")
        return
    }
    #expect(hit.arithmeticErrorBound == nil)
}
