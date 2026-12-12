// RegionSliceTests.swift
import Testing
import MathSemantics
@testable import PlaneRegionLab

@Suite struct RegionSliceTests {
    private let space = CoordinateSpace.math("plane")
    private func pt(_ nx: Int64, _ dx: Int64 = 1, _ ny: Int64 = 0, _ dy: Int64 = 1,
                    space: CoordinateSpace? = nil) throws -> Point2D {
        Point2D(x: try ExactNumber(numerator: nx, denominator: dx),
                y: try ExactNumber(numerator: ny, denominator: dy),
                space: space ?? self.space)
    }

    @Test func openOpenFirstSlice() throws {
        let r = try Region2D.firstSlice()
        #expect(r.contains(try pt(-1, 2, 0)) == .within)
        #expect(r.contains(try pt(0)) == .outside)
        #expect(r.contains(try pt(-1)) == .outside)
        #expect(r.contains(try pt(0, 1, 1)) == .outside)
        #expect(r.contains(try pt(0, 1, -1)) == .outside)
    }

    @Test func boundaryCombinations() throws {
        let closedDiskOpenLine = try Region2D.firstSlice(diskBoundary: .closed, halfPlaneBoundary: .open)
        #expect(closedDiskOpenLine.contains(try pt(-1)) == .within)
        #expect(closedDiskOpenLine.contains(try pt(0, 1, 1)) == .outside)
        #expect(closedDiskOpenLine.contains(try pt(0, 1, -1)) == .outside)

        let openDiskClosedLine = try Region2D.firstSlice(diskBoundary: .open, halfPlaneBoundary: .closed)
        #expect(openDiskClosedLine.contains(try pt(0)) == .within)
        #expect(openDiskClosedLine.contains(try pt(-1)) == .outside)
        #expect(openDiskClosedLine.contains(try pt(0, 1, 1)) == .outside)

        let bothClosed = try Region2D.firstSlice(diskBoundary: .closed, halfPlaneBoundary: .closed)
        #expect(bothClosed.contains(try pt(0)) == .within)
        #expect(bothClosed.contains(try pt(-1)) == .within)
        #expect(bothClosed.contains(try pt(0, 1, 1)) == .within)
        #expect(bothClosed.contains(try pt(0, 1, -1)) == .within)
    }

    @Test func spaceMismatchViewportAndThreeValuedLogic() throws {
        let z = try ExactNumber(numerator: 0), one = try ExactNumber(numerator: 1)
        let neg = try ExactNumber(numerator: -1)
        let badHalf = Region2D.halfPlane(.init(a: z, b: z, c: one, boundary: .open, space: space, source: "deg"))
        let negDisk = Region2D.disk(.init(centerX: z, centerY: z, radiusSquared: neg, boundary: .closed, space: space, source: "neg"))
        let validHalf = Region2D.halfPlane(.init(a: one, b: z, c: z, boundary: .open, space: space, source: "x<0"))
        #expect(Region2D.intersection(validHalf, badHalf).contains(try pt(1)) == .outside)
        #expect(Region2D.intersection(validHalf, badHalf).contains(try pt(-1)) == .unknown)
        #expect(negDisk.contains(try pt(0)) == .unknown)

        let other = CoordinateSpace.math("other")
        let cross = Region2D.intersection(validHalf, Region2D.disk(.init(centerX: z, centerY: z, radiusSquared: one, boundary: .open, space: other, source: "B")))
        #expect(cross.contains(try pt(1)) == .unknown)
        #expect(try Region2D.firstSlice().contains(try pt(-1, 2, 0, space: .viewport)) == .unknown)
    }

    @Test func overflowAndInt64MinSafety() throws {
        let r = try Region2D.firstSlice()
        guard case let .intersection(disk, _) = r else {
            Issue.record("firstSlice should be the intersection of the disk and half-plane")
            return
        }
        #expect(disk.contains(try pt(Int64.max)) == .unknown)
        #expect(disk.contains(try pt(Int64.min)) == .unknown)
        // An exactly false half-plane still determines the intersection, even
        // when the disk predicate cannot be decided within the arithmetic bound.
        #expect(r.contains(try pt(Int64.max)) == .outside)
        #expect(r.contains(try pt(Int64.min)) == .unknown)
    }
}
