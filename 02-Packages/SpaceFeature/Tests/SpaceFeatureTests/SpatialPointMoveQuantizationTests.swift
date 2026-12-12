import Foundation
import Geometry
import MathSemantics
import Testing
@testable import SpaceFeature

private let moveSpace = SpatialSpaceReference(UUID())

private func exactMoveNumber(_ numerator: Int64, _ denominator: Int64 = 1) throws -> ExactNumber {
    try ExactNumber(numerator: numerator, denominator: denominator)
}

private func spatialDefinition(x: ExactNumber, y: ExactNumber, z: ExactNumber) -> SpatialFreePointDefinition<UUID> {
    SpatialFreePointDefinition(space: moveSpace, x: x, y: y, z: z)
}

@Test func xyMoveSnapsTwoCoordinatesAndPreservesExactZ() throws {
    let exactZ = try exactMoveNumber(7, 3)
    let current = spatialDefinition(
        x: try exactMoveNumber(1), y: try exactMoveNumber(2), z: exactZ
    )
    let moved = try SpatialPointMoveQuantizer.quantize(
        candidate: SpatialPoint3D(x: -1.2345674, y: 5.0000002, z: 100)!,
        preserving: current,
        on: .xy
    )

    #expect(moved.x == (try ExactNumber(numerator: -1_234_567, denominator: 1_000_000)))
    #expect(moved.y == (try ExactNumber(decimalLexeme: "5")))
    #expect(moved.z == exactZ)
    #expect(moved.maximumCoordinateSnapError <= SpatialPointMoveQuantization.maximumSnapError)
}

@Test func xzAndYZConstraintsRetainTheirNormalCoordinateExactly() throws {
    let current = spatialDefinition(
        x: try exactMoveNumber(4, 5), y: try exactMoveNumber(-2, 3), z: try exactMoveNumber(9, 7)
    )
    let xz = try SpatialPointMoveQuantizer.quantize(
        candidate: SpatialPoint3D(x: 2.125, y: 300, z: -0.25)!, preserving: current, on: .xz
    )
    let yz = try SpatialPointMoveQuantizer.quantize(
        candidate: SpatialPoint3D(x: 300, y: 1.5, z: 8.75)!, preserving: current, on: .yz
    )

    #expect(xz.x == (try ExactNumber(decimalLexeme: "2.125")))
    #expect(xz.y == current.y)
    #expect(xz.z == (try ExactNumber(numerator: -1, denominator: 4)))
    #expect(yz.x == current.x)
    #expect(yz.y == (try ExactNumber(decimalLexeme: "1.5")))
    #expect(yz.z == (try ExactNumber(decimalLexeme: "8.75")))
}

@Test func coordinatesOutsideExactNumberRangeAreRejected() throws {
    let current = spatialDefinition(
        x: try exactMoveNumber(0), y: try exactMoveNumber(0), z: try exactMoveNumber(0)
    )

    #expect(throws: SpatialPointMoveQuantizationError.coordinateOutOfRange) {
        try SpatialPointMoveQuantizer.quantize(
            candidate: SpatialPoint3D(x: 10_000_000_000_000, y: 0, z: 0)!,
            preserving: current,
            on: .xy
        )
    }
}

@Test func arithmeticErrorBudgetChecksOnlyTheCoordinatesBeingMoved() throws {
    let radius = try #require(SpatialPoint3DErrorRadius(x: 0.0000005, y: 0, z: 1))

    #expect(SpatialPointMoveQuantizer.arithmeticErrorFitsDecimalBudget(radius, on: .xy))
    #expect(!SpatialPointMoveQuantizer.arithmeticErrorFitsDecimalBudget(radius, on: .xz))
    #expect(!SpatialPointMoveQuantizer.arithmeticErrorFitsDecimalBudget(radius, on: .yz))
    #expect(!SpatialPointMoveQuantizer.arithmeticErrorFitsDecimalBudget(nil, on: .xy))
    let overBudget = try #require(SpatialPoint3DErrorRadius(x: 0.0000005000001, y: 0, z: 0))
    #expect(!SpatialPointMoveQuantizer.arithmeticErrorFitsDecimalBudget(overBudget, on: .xy))
}

@Test func halfStepQuantizationUsesTheExactBinary64Input() throws {
    let current = spatialDefinition(
        x: try exactMoveNumber(0), y: try exactMoveNumber(0), z: try exactMoveNumber(0)
    )
    let halfStep = 0.0000005
    let belowPositiveHalf = try SpatialPointMoveQuantizer.quantize(
        candidate: SpatialPoint3D(x: halfStep, y: 0, z: 0)!, preserving: current, on: .xy
    )
    let abovePositiveHalf = try SpatialPointMoveQuantizer.quantize(
        candidate: SpatialPoint3D(x: halfStep.nextUp, y: 0, z: 0)!, preserving: current, on: .xy
    )
    let belowNegativeHalf = try SpatialPointMoveQuantizer.quantize(
        candidate: SpatialPoint3D(x: -halfStep, y: 0, z: 0)!, preserving: current, on: .xy
    )
    let aboveNegativeHalf = try SpatialPointMoveQuantizer.quantize(
        candidate: SpatialPoint3D(x: (-halfStep).nextDown, y: 0, z: 0)!, preserving: current, on: .xy
    )

    #expect(belowPositiveHalf.x == (try ExactNumber(numerator: 0)))
    #expect(belowPositiveHalf.maximumCoordinateSnapError == SpatialPointMoveQuantization.maximumSnapError)
    #expect(abovePositiveHalf.x == (try ExactNumber(numerator: 1, denominator: 1_000_000)))
    #expect(belowNegativeHalf.x == (try ExactNumber(numerator: 0)))
    #expect(aboveNegativeHalf.x == (try ExactNumber(numerator: -1, denominator: 1_000_000)))
}
