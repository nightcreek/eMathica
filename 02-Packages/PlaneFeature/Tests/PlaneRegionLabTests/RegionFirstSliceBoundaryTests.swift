// RegionFirstSliceBoundaryTests.swift
import Testing
import MathSemantics
@testable import PlaneRegionLab

@Suite struct RegionFirstSliceBoundaryTests {
    private let space = CoordinateSpace.math("plane")

    private func exact(_ n: Int64, _ d: Int64 = 1) throws -> ExactNumber {
        try ExactNumber(numerator: n, denominator: d)
    }

    private func pt(_ nx: Int64, _ dx: Int64 = 1, _ ny: Int64 = 0, _ dy: Int64 = 1) throws -> Point2D {
        Point2D(x: try exact(nx, dx), y: try exact(ny, dy), space: space)
    }

    private func unitDisk(_ boundary: Boundary, space: CoordinateSpace? = nil) throws -> Disk2D {
        let z = try exact(0), one = try exact(1)
        return Disk2D(centerX: z, centerY: z, radiusSquared: one,
                      boundary: boundary, space: space ?? self.space, source: "A")
    }

    private func leftHalf(_ boundary: Boundary, aNum: Int64 = 1, aDen: Int64 = 1,
                          space: CoordinateSpace? = nil) throws -> HalfPlane2D {
        let z = try exact(0)
        return HalfPlane2D(a: try exact(aNum, aDen), b: z, c: z,
                           boundary: boundary, space: space ?? self.space, source: "B")
    }

    @Test(arguments: [
        (Boundary.open, Boundary.open),
        (Boundary.closed, Boundary.open),
        (Boundary.open, Boundary.closed),
        (Boundary.closed, Boundary.closed)
    ])
    func fourBoundaryStatesMatchContainsAndReverseOrder(
        diskB: Boundary,
        halfB: Boundary
    ) throws {
        let forward = Region2D.intersection(.disk(try unitDisk(diskB)), .halfPlane(try leftHalf(halfB)))
        let reversed = Region2D.intersection(.halfPlane(try leftHalf(halfB, aNum: 2, aDen: 3)), .disk(try unitDisk(diskB)))

        let model = try #require(forward.firstSliceBoundary())
        let revModel = try #require(reversed.firstSliceBoundary())
        #expect(model == revModel)
        #expect(model.space == space)
        #expect(model.arc.space == space)
        #expect(model.diameter.space == space)

        let expectedOrigin = try pt(0, 1, 0, 1)
        let expectedUpper = try pt(0, 1, 1, 1)
        let expectedMid = try pt(-1, 1, 0, 1)
        let expectedLower = try pt(0, 1, -1, 1)

        #expect(model.arc.center == expectedOrigin)
        #expect(model.arc.radiusSquared == (try exact(1)))
        #expect(model.arc.upperEndpoint == expectedUpper)
        #expect(model.arc.midpoint == expectedMid)
        #expect(model.arc.lowerEndpoint == expectedLower)
        #expect(model.diameter.upperEndpoint == expectedUpper)
        #expect(model.diameter.lowerEndpoint == expectedLower)

        #expect(model.arc.interiorBoundary == diskB)
        #expect(model.diameter.interiorBoundary == halfB)

        let arcInteriorSample = try pt(-3, 5, 4, 5)
        let expectedArcMem: Membership = (diskB == .closed) ? .within : .outside
        #expect(forward.contains(model.arc.midpoint) == expectedArcMem)
        #expect(forward.contains(arcInteriorSample) == expectedArcMem)
        #expect(reversed.contains(model.arc.midpoint) == expectedArcMem)

        let expectedDiaMem: Membership = (halfB == .closed) ? .within : .outside
        #expect(forward.contains(expectedOrigin) == expectedDiaMem)
        #expect(reversed.contains(expectedOrigin) == expectedDiaMem)

        let bothClosed = (diskB == .closed && halfB == .closed)
        #expect(model.areEndpointsIncluded == bothClosed)
        #expect(model.endpointsBoundary == (bothClosed ? .closed : .open))

        let expectedEndMem: Membership = bothClosed ? .within : .outside
        #expect(forward.contains(model.arc.upperEndpoint) == expectedEndMem)
        #expect(forward.contains(model.arc.lowerEndpoint) == expectedEndMem)
        #expect(reversed.contains(model.diameter.upperEndpoint) == expectedEndMem)
        #expect(reversed.contains(model.diameter.lowerEndpoint) == expectedEndMem)
    }

    @Test func spaceMismatchAndViewportReturnNil() throws {
        let other = CoordinateSpace.math("other")
        let mismatched = Region2D.intersection(
            .disk(try unitDisk(.closed, space: space)),
            .halfPlane(try leftHalf(.closed, space: other))
        )
        #expect(mismatched.firstSliceBoundary() == nil)

        let bothViewport = Region2D.intersection(
            .disk(try unitDisk(.open, space: .viewport)),
            .halfPlane(try leftHalf(.open, space: .viewport))
        )
        #expect(bothViewport.firstSliceBoundary() == nil)

        let mixedViewport = Region2D.intersection(
            .disk(try unitDisk(.open, space: space)),
            .halfPlane(try leftHalf(.open, space: .viewport))
        )
        #expect(mixedViewport.firstSliceBoundary() == nil)
    }

    @Test func unsupportedNodesAndGeometriesReturnNil() throws {
        let z = try exact(0), one = try exact(1), two = try exact(2), neg = try exact(-1)
        let validDisk = try unitDisk(.open)
        let validHalf = try leftHalf(.open)

        #expect(Region2D.disk(validDisk).firstSliceBoundary() == nil)
        #expect(Region2D.halfPlane(validHalf).firstSliceBoundary() == nil)
        #expect(Region2D.intersection(.disk(validDisk), .disk(validDisk)).firstSliceBoundary() == nil)
        #expect(Region2D.intersection(.halfPlane(validHalf), .halfPlane(validHalf)).firstSliceBoundary() == nil)
        #expect(Region2D.intersection(.intersection(.disk(validDisk), .halfPlane(validHalf)), .halfPlane(validHalf)).firstSliceBoundary() == nil)

        let shiftedDisk = Disk2D(centerX: one, centerY: z, radiusSquared: one, boundary: .open, space: space, source: "shift")
        let scaledDisk = Disk2D(centerX: z, centerY: z, radiusSquared: two, boundary: .open, space: space, source: "r2")
        let negDisk = Disk2D(centerX: z, centerY: z, radiusSquared: neg, boundary: .open, space: space, source: "neg")
        #expect(Region2D.intersection(.disk(shiftedDisk), .halfPlane(validHalf)).firstSliceBoundary() == nil)
        #expect(Region2D.intersection(.disk(scaledDisk), .halfPlane(validHalf)).firstSliceBoundary() == nil)
        #expect(Region2D.intersection(.disk(negDisk), .halfPlane(validHalf)).firstSliceBoundary() == nil)

        let rightHalf = HalfPlane2D(a: neg, b: z, c: z, boundary: .open, space: space, source: "negA")
        let zeroA = HalfPlane2D(a: z, b: one, c: z, boundary: .open, space: space, source: "zeroA")
        let tilted = HalfPlane2D(a: one, b: one, c: z, boundary: .open, space: space, source: "tilted")
        let shiftedC = HalfPlane2D(a: one, b: z, c: one, boundary: .open, space: space, source: "c!=0")
        #expect(Region2D.intersection(.disk(validDisk), .halfPlane(rightHalf)).firstSliceBoundary() == nil)
        #expect(Region2D.intersection(.disk(validDisk), .halfPlane(zeroA)).firstSliceBoundary() == nil)
        #expect(Region2D.intersection(.disk(validDisk), .halfPlane(tilted)).firstSliceBoundary() == nil)
        #expect(Region2D.intersection(.disk(validDisk), .halfPlane(shiftedC)).firstSliceBoundary() == nil)
    }
}
