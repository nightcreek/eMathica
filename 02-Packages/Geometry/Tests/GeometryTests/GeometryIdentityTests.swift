import Foundation
import MathSemantics
import Testing
@testable import Geometry

private func id(_ value: UInt8) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012X", value))!
}

private func number(_ value: Int64) throws -> ExactNumber {
    try ExactNumber(numerator: value)
}

private func fixture() throws -> GeometryContent<UUID> {
    let a = GeometryPoint(id: id(1), label: "A", definition: FreePointDefinition(x: try number(0), y: try number(0)))
    let b = GeometryPoint(id: id(2), label: "B", definition: FreePointDefinition(x: try number(3), y: try number(4)))
    let c = GeometryCircle(id: id(3), label: "C", definition: CircleThroughPointsDefinition(
        center: PointReference(id(1)), through: PointReference(id(2))
    ))
    return try GeometryContent(points: [a, b], circles: [c])
}

@Test func circleReferenceResolvesByIdentityEvenWhenLabelsRepeat() throws {
    let a = GeometryPoint(id: id(1), label: "P", definition: FreePointDefinition(x: try number(0), y: try number(0)))
    let b = GeometryPoint(id: id(2), label: "P", definition: FreePointDefinition(x: try number(3), y: try number(4)))
    let c = GeometryCircle(id: id(3), label: "C", definition: CircleThroughPointsDefinition(
        center: PointReference(id(1)), through: PointReference(id(2))
    ))
    let content = try GeometryContent(points: [a, b], circles: [c])
    let resolved = try content.resolvedCircle(id(3))
    #expect(resolved.center.id == id(1))
    #expect(resolved.through.id == id(2))
    #expect(resolved.center.label == resolved.through.label)
    #expect(resolved.center.id != resolved.through.id)
}

@Test func spatialFreePointKeepsItsDeclaredSpaceAndThreeExactCoordinates() throws {
    let space = SpatialSpace(id: id(20), label: "World", frame: SpatialCoordinateFrame(unitSymbol: "m"))
    let definition = SpatialFreePointDefinition(
        space: SpatialSpaceReference(id(20)),
        x: try number(1),
        y: try number(2),
        z: try number(3)
    )
    let point = GeometrySpatialPoint(id: id(21), label: "P", definition: definition)

    #expect(space.frame.handedness == .right)
    #expect(space.frame.unitSymbol == "m")
    #expect(point.id == id(21))
    #expect(point.definition.space.key == space.id)
    #expect(point.definition.x == (try number(1)))
    #expect(point.definition.y == (try number(2)))
    #expect(point.definition.z == (try number(3)))
}

@Test func spatialPointDoesNotImplicitlyAcceptOrEmbedAPlanarPoint() throws {
    let planar = FreePointDefinition(x: try number(1), y: try number(2))
    let spatial = SpatialFreePointDefinition(
        space: SpatialSpaceReference(id(20)),
        x: try number(1),
        y: try number(2),
        z: try number(0)
    )

    #expect(planar.x == spatial.x)
    #expect(planar.y == spatial.y)
    #expect(spatial.space != SpatialSpaceReference(id(21)))
}

@Test func updatingSpatialPointPreservesIdentityLabelSpaceAndOtherObjects() throws {
    let space = SpatialSpace(id: id(20), label: "World", frame: SpatialCoordinateFrame(unitSymbol: "m"))
    let point = GeometrySpatialPoint(
        id: id(21), label: "P",
        definition: SpatialFreePointDefinition(
            space: SpatialSpaceReference(id(20)), x: try number(1), y: try number(2), z: try number(3)
        )
    )
    let planar = GeometryPoint(id: id(22), label: "A", definition: FreePointDefinition(x: try number(4), y: try number(5)))
    let content = try GeometryContent(points: [planar], spatialPoints: [point], spatialSpaces: [space], circles: [])

    let updated = try content.updatingSpatialPoint(id(21), x: number(7), y: number(-2), z: number(9))
    let moved = try #require(updated.spatialPoints.first)
    #expect(moved.id == point.id)
    #expect(moved.label == point.label)
    #expect(moved.definition.space == point.definition.space)
    #expect(moved.definition.x == (try number(7)))
    #expect(moved.definition.y == (try number(-2)))
    #expect(moved.definition.z == (try number(9)))
    #expect(updated.spatialSpaces == [space])
    #expect(updated.points == [planar])
    #expect(content.spatialPoints == [point])

    #expect(throws: GeometryContentError<UUID>.missingObject(id(23))) {
        _ = try content.updatingSpatialPoint(id(23), x: number(0), y: number(0), z: number(0))
    }
}

@Test func updatingPlanarPointPreservesIdentityReferencesAndRecomputesCircleState() throws {
    let original = try fixture()
    let moved = try original.updatingPoint(id(2), definition: FreePointDefinition(
        x: try number(6), y: try number(8)
    ))
    let updatedPoint = try #require(moved.points.first(where: { $0.id == id(2) }))
    #expect(updatedPoint.id == id(2))
    #expect(updatedPoint.label == "B")
    #expect(updatedPoint.definition.x == (try number(6)))
    #expect(updatedPoint.definition.y == (try number(8)))
    #expect(try moved.resolvedCircle(id(3)).through.id == id(2))
    #expect(try moved.evaluateCircle(id(3)).state == .regularCircle(radius: .number(try number(10))))
    #expect(try original.point(for: PointReference(id(2))).definition.x == (try number(3)))
    #expect(throws: GeometryContentError<UUID>.missingObject(id(4))) {
        _ = try original.updatingPoint(id(4), definition: FreePointDefinition(x: number(0), y: number(0)))
    }
}

@Test func planarAndSpatialPointsShareHostIdentityWithoutSharingPointRoles() throws {
    let planar = GeometryPoint(id: id(1), label: "P", definition: FreePointDefinition(
        x: try number(1), y: try number(2)
    ))
    let spatial = GeometrySpatialPoint(id: id(2), label: "P", definition: SpatialFreePointDefinition(
        space: SpatialSpaceReference(id(20)), x: try number(1), y: try number(2), z: try number(3)
    ))
    let space = SpatialSpace(id: id(20), label: "World", frame: SpatialCoordinateFrame(unitSymbol: "m"))
    let content = try GeometryContent(points: [planar], spatialPoints: [spatial], spatialSpaces: [space], circles: [])

    #expect(try content.point(for: PointReference(id(1))) == planar)
    #expect(try content.spatialPoint(for: SpatialPointReference(id(2))) == spatial)
    #expect(try content.resolvedSpatialPoint(SpatialPointReference(id(2))).space == space)
    #expect(throws: GeometryContentError<UUID>.missingReference(PointReference(id(2)))) {
        _ = try content.point(for: PointReference(id(2)))
    }
    #expect(throws: GeometryContentError<UUID>.missingSpatialReference(SpatialPointReference(id(1)))) {
        _ = try content.spatialPoint(for: SpatialPointReference(id(1)))
    }
    #expect(throws: GeometryContentError<UUID>.duplicateObjectIdentity(id(20))) {
        _ = try GeometryContent(points: [], spatialPoints: [], spatialSpaces: [space,
            SpatialSpace(id: id(20), label: "Duplicate", frame: space.frame),
        ], circles: [])
    }

    #expect(throws: GeometryContentError<UUID>.duplicateObjectIdentity(id(1))) {
        _ = try GeometryContent(points: [planar], spatialPoints: [
            GeometrySpatialPoint(id: id(1), label: "Q", definition: spatial.definition),
        ], circles: [])
    }

    let deleted = try content.removingSpatialPoint(id(2))
    #expect(deleted.spatialPoints.isEmpty)
    #expect(deleted.spatialSpaces == [space])
    #expect(deleted.points == [planar])
    #expect(content.spatialPoints == [spatial])
    let withoutSpace = try content.removingSpatialSpace(id(20))
    #expect(withoutSpace.spatialPoints.first?.definition.space.key == id(20))
    #expect(throws: GeometryContentError<UUID>.missingSpatialSpaceReference(SpatialSpaceReference(id(20)))) {
        _ = try withoutSpace.resolvedSpatialPoint(SpatialPointReference(id(2)))
    }

    let copy = try content.copying([id(2)]) { _ in id(3) }
    #expect(copy.mapping == [id(2): id(3)])
    #expect(copy.content.spatialPoints.map(\.id) == [id(2), id(3)])
    #expect(try copy.content.spatialPoint(for: SpatialPointReference(id(3))).definition.space.key == id(20))
    #expect(throws: GeometryContentError<UUID>.externalSpatialSpaceReferences([SpatialSpaceReference(id(20))])) {
        _ = try content.copyingClosedSubgraph([id(2)]) { _ in id(4) }
    }
    let closed = try content.copyingClosedSubgraph([id(2), id(20)]) { key in key == id(2) ? id(4) : id(30) }
    #expect(try closed.content.resolvedSpatialPoint(SpatialPointReference(id(4))).space.id == id(30))
}

@Test func missingReferenceIsExplicitAndNeverReboundByLabel() throws {
    let a = GeometryPoint(id: id(1), label: "A", definition: FreePointDefinition(x: try number(0), y: try number(0)))
    let c = GeometryCircle(id: id(3), label: "C", definition: CircleThroughPointsDefinition(
        center: PointReference(id(1)), through: PointReference(id(2))
    ))
    let content = try GeometryContent(points: [a], circles: [c])
    #expect(throws: GeometryContentError<UUID>.missingReference(PointReference(id(2)))) {
        _ = try content.resolvedCircle(id(3))
    }

    let replacement = GeometryPoint(id: id(4), label: "B", definition: FreePointDefinition(x: try number(3), y: try number(4)))
    let replaced = try GeometryContent(points: [a, replacement], circles: [c])
    #expect(throws: GeometryContentError<UUID>.missingReference(PointReference(id(2)))) {
        _ = try replaced.resolvedCircle(id(3))
    }
}

@Test func deletingReferencedPointKeepsCircleAndReferenceForDiagnostic() throws {
    let content = try fixture()
    let deleted = try content.removingPoint(id(2))
    #expect(deleted.points.map(\.id) == [id(1)])
    #expect(deleted.circles.map(\.id) == [id(3)])
    #expect(deleted.circles[0].definition.through.key == id(2))
    #expect(throws: GeometryContentError<UUID>.missingReference(PointReference(id(2)))) {
        _ = try deleted.resolvedCircle(id(3))
    }
    #expect(try content.resolvedCircle(id(3)).through.id == id(2))
}

@Test func sameDocumentCopyRewritesSelectedInternalReferencesAndPreservesOriginal() throws {
    let content = try fixture()
    let copies: [UUID: UUID] = [id(1): id(11), id(2): id(12), id(3): id(13)]
    let result = try content.copying(Set(copies.keys)) { copies[$0]! }

    #expect(result.mapping == copies)
    #expect(result.content.points.count == 4)
    #expect(result.content.circles.count == 2)
    let copy = try result.content.resolvedCircle(id(13))
    #expect(copy.center.id == id(11))
    #expect(copy.through.id == id(12))
    #expect(try content.resolvedCircle(id(3)).center.id == id(1))
    #expect(try content.resolvedCircle(id(3)).through.id == id(2))
}

@Test func copyingOneCircleKeepsExplicitSharedDependencies() throws {
    let content = try fixture()
    let result = try content.copying([id(3)]) { _ in id(13) }
    let copy = try result.content.resolvedCircle(id(13))
    #expect(copy.center.id == id(1))
    #expect(copy.through.id == id(2))
}

@Test func closedSubgraphCopyAcceptsStandaloneAndFullySelectedReferenceGraph() throws {
    let content = try fixture()
    let standalone = try content.copyingClosedSubgraph([id(1)]) { _ in id(11) }
    #expect(standalone.mapping == [id(1): id(11)])
    #expect(standalone.content.points.map(\.id) == [id(11)])
    #expect(standalone.content.circles.isEmpty)

    let copies: [UUID: UUID] = [id(1): id(11), id(2): id(12), id(3): id(13)]
    let closed = try content.copyingClosedSubgraph(Set(copies.keys)) { copies[$0]! }
    #expect(closed.mapping == copies)
    #expect(closed.content.points.map(\.id) == [id(11), id(12)])
    let copiedCircle = try closed.content.resolvedCircle(id(13))
    #expect(copiedCircle.center.id == id(11))
    #expect(copiedCircle.through.id == id(12))
    #expect(content.points.map(\.id) == [id(1), id(2)])
    #expect(try content.resolvedCircle(id(3)).center.id == id(1))
}

@Test func closedSubgraphCopyRejectsAllUnselectedLiveReferences() throws {
    let content = try fixture()
    #expect(throws: GeometryContentError<UUID>.externalReferences([
        PointReference(id(1)), PointReference(id(2)),
    ])) {
        _ = try content.copyingClosedSubgraph([id(3)]) { _ in id(13) }
    }
    #expect(throws: GeometryContentError<UUID>.externalReferences([PointReference(id(2))])) {
        _ = try content.copyingClosedSubgraph([id(1), id(3)]) { sourceID in
            sourceID == id(1) ? id(11) : id(13)
        }
    }
}

@Test func closedSubgraphCopyRejectsBrokenSourceAndDestinationIdentityCollision() throws {
    let content = try fixture()
    let broken = try content.removingPoint(id(2))
    #expect(throws: GeometryContentError<UUID>.missingReference(PointReference(id(2)))) {
        _ = try broken.copyingClosedSubgraph([id(3)]) { _ in id(13) }
    }
    #expect(throws: GeometryContentError<UUID>.generatedIdentityCollision(id(11))) {
        _ = try content.copyingClosedSubgraph([id(1)], avoiding: [id(11)]) { _ in id(11) }
    }
}

@Test func duplicateIdentityAcrossObjectKindsRejectsContent() throws {
    let point = GeometryPoint(id: id(1), label: "A", definition: FreePointDefinition(x: try number(0), y: try number(0)))
    let circle = GeometryCircle(id: id(1), label: "A", definition: CircleThroughPointsDefinition(
        center: PointReference(id(1)), through: PointReference(id(1))
    ))
    #expect(throws: GeometryContentError<UUID>.duplicateObjectIdentity(id(1))) {
        _ = try GeometryContent(points: [point], circles: [circle])
    }
}

private func circleContent(
    throughID: UInt8 = 2,
    throughLabel: String = "B",
    throughX: Int64 = 3,
    throughY: Int64 = 4,
    includeThrough: Bool = true
) throws -> GeometryContent<UUID> {
    let a = GeometryPoint(id: id(1), label: "A", definition: FreePointDefinition(x: try number(0), y: try number(0)))
    let b = GeometryPoint(id: id(throughID), label: throughLabel,
                          definition: FreePointDefinition(x: try number(throughX), y: try number(throughY)))
    let c = GeometryCircle(id: id(3), label: "C", definition: CircleThroughPointsDefinition(
        center: PointReference(id(1)), through: PointReference(id(2))
    ))
    return try GeometryContent(points: includeThrough ? [a, b] : [a], circles: [c])
}

@Test func exactCircleClassificationRetainsDefinitionAndIdentity() throws {
    let regular = try circleContent()
    let regularValue = try regular.evaluateCircle(id(3))
    #expect(regularValue.circle.id == id(3))
    #expect(regularValue.circle.definition.center.key == id(1))
    #expect(regularValue.circle.definition.through.key == id(2))
    #expect(regularValue.state == .regularCircle(radius: .number(try number(5))))

    let irrational = try circleContent(throughX: 1, throughY: 1)
    #expect(try irrational.evaluateCircle(id(3)).state == .regularCircle(
        radius: .unary(.squareRoot, .number(try number(2)))
    ))

    let degenerate = try circleContent(throughX: 0, throughY: 0)
    #expect(try degenerate.evaluateCircle(id(3)).state == .degenerateZeroRadius(radius: try number(0)))
    #expect(degenerate.circles.first?.id == id(3))
}

@Test func approximateCoordinatesNeverUpgradeRepresentativeEqualityToCircleProof() throws {
    let xSlot = UUID(uuidString: "A0000000-0000-4000-8000-000000000001")!
    let ySlot = UUID(uuidString: "A0000000-0000-4000-8000-000000000002")!
    let secondXSlot = UUID(uuidString: "A0000000-0000-4000-8000-000000000003")!
    let secondYSlot = UUID(uuidString: "A0000000-0000-4000-8000-000000000004")!
    let approximate = ApproximateFreePointDefinition(
        x: try ApproximatePlanarCoordinate(representative: 1.25, source: .numericEditor, localSymbolSlot: xSlot),
        y: try ApproximatePlanarCoordinate(representative: 2.5, uncertainty: .absoluteBound(0.1),
                                           source: .numericEditor, localSymbolSlot: ySlot)
    )
    let a = GeometryPoint(id: id(41), label: "A", definition: approximate)
    let secondApproximate = ApproximateFreePointDefinition(
        x: try ApproximatePlanarCoordinate(representative: 1.25, source: .numericEditor, localSymbolSlot: secondXSlot),
        y: try ApproximatePlanarCoordinate(representative: 2.5, source: .numericEditor, localSymbolSlot: secondYSlot)
    )
    let b = GeometryPoint(id: id(42), label: "B", definition: secondApproximate)
    let circle = GeometryCircle(id: id(43), label: "C", definition: CircleThroughPointsDefinition(
        center: PointReference(id(41)), through: PointReference(id(42))))
    let content = try GeometryContent(points: [a, b], circles: [circle])

    #expect(try content.evaluateCircle(id(43)).state == .classificationUnknown)
    #expect(content.approximateCoordinateBindings.map(\.localSymbolSlot) == [xSlot, ySlot, secondXSlot, secondYSlot])
    #expect(content.approximateCoordinateBindings[1].uncertainty == .absoluteBound(0.1))
}

@Test func numericalCirclePreviewDoesNotChangeUnknownClassification() throws {
    let a = GeometryPoint(id: id(45), label: "A", definition: ApproximateFreePointDefinition(
        x: try ApproximatePlanarCoordinate(representative: 0, source: .screenDrag),
        y: try ApproximatePlanarCoordinate(representative: 0, source: .screenDrag)))
    let b = GeometryPoint(id: id(46), label: "B", definition: ApproximateFreePointDefinition(
        x: try ApproximatePlanarCoordinate(representative: 3, source: .screenDrag),
        y: try ApproximatePlanarCoordinate(representative: 4, source: .screenDrag)))
    let circle = GeometryCircle(id: id(47), label: "C", definition: CircleThroughPointsDefinition(
        center: PointReference(id(45)), through: PointReference(id(46))))
    let content = try GeometryContent(points: [a, b], circles: [circle])
    let result = try content.evaluateCircle(id(47), using: FixedGeometryScalarCapability(value: 5))

    #expect(result.state == .classificationUnknown)
    #expect(result.approximatePreview == (try ApproximateCirclePreview(centerX: 5, centerY: 5, radius: 5)))
}

private struct FixedGeometryScalarCapability: GeometryScalarEvaluationCapability {
    let value: Double

    func evaluate(_ expression: Expr, bindings: [Symbol: Double]) -> GeometryScalarObservation {
        .value(value)
    }
}

@Test func approximateCoordinateRequiresFiniteRepresentativeAndErrorBound() throws {
    #expect(throws: ApproximatePlanarCoordinateError.nonFiniteRepresentative) {
        try ApproximatePlanarCoordinate(representative: .infinity, source: .screenDrag)
    }
    #expect(throws: ApproximatePlanarCoordinateError.invalidErrorBound) {
        try ApproximatePlanarCoordinate(representative: 1, uncertainty: .absoluteBound(.nan), source: .numericEditor)
    }
    #expect(throws: ApproximatePlanarCoordinateError.invalidErrorBound) {
        try ApproximatePlanarCoordinate(representative: 1, uncertainty: .absoluteBound(-1), source: .numericEditor)
    }
}

@Test func deletingThroughPointYieldsMissingReferenceNotDegeneracyAndRestoreIsExplicit() throws {
    let original = try circleContent()
    let deleted = try original.removingPoint(id(2))
    let deletedState = try deleted.evaluateCircle(id(3))
    #expect(deletedState.state == .missingReference(PointReference(id(2))))
    #expect(deletedState.circle.id == id(3))
    #expect(deleted.circles.first?.definition.through.key == id(2))

    let sameNameDifferentID = try circleContent(throughID: 4, throughLabel: "B")
    #expect(try sameNameDifferentID.evaluateCircle(id(3)).state == .missingReference(PointReference(id(2))))

    let restoredPoint = GeometryPoint(id: id(2), label: "B restored", definition: FreePointDefinition(
        x: try number(3), y: try number(4)
    ))
    let restored = try GeometryContent(points: deleted.points + [restoredPoint], circles: deleted.circles)
    #expect(try restored.evaluateCircle(id(3)).state == .regularCircle(radius: .number(try number(5))))
    #expect(try deleted.evaluateCircle(id(3)).state == .missingReference(PointReference(id(2))))
}
