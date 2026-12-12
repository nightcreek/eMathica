import CanvasCore
import DocumentModel
import Foundation
import Geometry
import MathSemantics
import Testing
@testable import PlaneFeature

private func geometryDragID(_ suffix: UInt8) -> EntityID {
    EntityID(rawValue: UUID(uuidString: String(format: "60000000-0000-4000-8000-%012X", suffix))!)
}

@Suite("Plane Geometry point drag mapping")
struct PlaneGeometryPointDragMappingTests {
    private func presentation(
        pointID: EntityID,
        point: CanvasPoint = CanvasPoint(x: 1, y: 1),
        revision: UInt64 = 7,
        viewIdentity: UUID = UUID(),
        viewRevision: UInt64 = 3
    ) throws -> CanvasGeometryPresentation {
        try CanvasGeometryPresentation(
            sourceRevision: revision,
            viewConfigurationBasis: CanvasViewConfigurationBasis(
                viewIdentity: viewIdentity,
                revision: viewRevision
            ),
            viewport: CanvasCartesianViewport(
                xRange: try CanvasRange(lowerBound: -5, upperBound: 5),
                yRange: try CanvasRange(lowerBound: -5, upperBound: 5),
                size: try CanvasSize(width: 300, height: 300)
            ),
            points: [CanvasGeometryPointPresentation(
                sourceIdentifier: pointID.rawValue,
                displayInstanceIdentifier: UUID(),
                point: point,
                accuracy: .exactSourceProjectedToBinary64
            )],
            circles: []
        )
    }

    @Test func hitUsesProjectedDistanceAndCarriesBothFreshnessBases() throws {
        let pointID = geometryDragID(1)
        let viewIdentity = UUID()
        let value = try presentation(pointID: pointID, revision: 19, viewIdentity: viewIdentity, viewRevision: 4)

        let hit = try #require(PlaneGeometryPointDragMapping.hitTest(
            pointID: pointID,
            at: CanvasPoint(x: 183, y: 124),
            in: value
        ))

        #expect(hit.pointID == pointID)
        #expect(hit.displayInstanceIdentifier == value.points[0].displayInstanceIdentifier)
        #expect(hit.sourceRevision == 19)
        #expect(hit.viewConfigurationBasis == CanvasViewConfigurationBasis(viewIdentity: viewIdentity, revision: 4))
        #expect(abs(hit.screenDistance - 5) < 1e-12)
    }

    @Test func nearestPointHitReturnsDisplayIdentityAndUsesStableTieBreak() throws {
        let firstID = geometryDragID(10)
        let secondID = geometryDragID(11)
        let firstDisplay = UUID()
        let secondDisplay = UUID()
        let value = try CanvasGeometryPresentation(
            sourceRevision: 22,
            viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 5),
            viewport: CanvasCartesianViewport(
                xRange: try CanvasRange(lowerBound: -5, upperBound: 5),
                yRange: try CanvasRange(lowerBound: -5, upperBound: 5),
                size: try CanvasSize(width: 300, height: 300)
            ),
            points: [
                CanvasGeometryPointPresentation(
                    sourceIdentifier: secondID.rawValue,
                    displayInstanceIdentifier: secondDisplay,
                    point: CanvasPoint(x: 1, y: 1),
                    accuracy: .exactSourceProjectedToBinary64
                ),
                CanvasGeometryPointPresentation(
                    sourceIdentifier: firstID.rawValue,
                    displayInstanceIdentifier: firstDisplay,
                    point: CanvasPoint(x: 1, y: 1),
                    accuracy: .exactSourceProjectedToBinary64
                ),
            ],
            circles: []
        )

        let hit = try #require(PlaneGeometryPointDragMapping.hitTestNearestPoint(
            at: CanvasPoint(x: 180, y: 120),
            in: value
        ))

        #expect(hit.pointID == firstID)
        #expect(hit.displayInstanceIdentifier == firstDisplay)
        #expect(hit.sourceRevision == 22)
        #expect(hit.viewConfigurationBasis == value.viewConfigurationBasis)
        #expect(hit.screenDistance == 0)
    }

    @Test func hitRejectsOutsideToleranceViewportAndNonFiniteInput() throws {
        let pointID = geometryDragID(2)
        let value = try presentation(pointID: pointID)

        #expect(PlaneGeometryPointDragMapping.hitTest(
            pointID: pointID,
            at: CanvasPoint(x: 193, y: 120),
            in: value
        ) == nil)
        #expect(PlaneGeometryPointDragMapping.hitTest(
            pointID: pointID,
            at: CanvasPoint(x: -1, y: 120),
            in: value
        ) == nil)
        #expect(PlaneGeometryPointDragMapping.hitTest(
            pointID: geometryDragID(3),
            at: CanvasPoint(x: 180, y: 120),
            in: value
        ) == nil)
        #expect(PlaneGeometryPointDragMapping.hitTest(
            pointID: pointID,
            at: CanvasPoint(x: .infinity, y: 120),
            in: value
        ) == nil)
    }

    @Test func dragMappingProducesApproximateScreenDragCoordinates() throws {
        let value = try presentation(pointID: geometryDragID(4))
        let result = try PlaneGeometryPointDragMapping.definition(
            at: CanvasPoint(x: 222, y: 144),
            in: value.viewport,
            preserving: .exact(FreePointDefinition(x: try ExactNumber(numerator: 0), y: try ExactNumber(numerator: 0)))
        )

        #expect(abs(result.x.representative - 2.4) < 1e-12)
        #expect(abs(result.y.representative - 0.2) < 1e-12)
        #expect(result.x.source == .screenDrag)
        #expect(result.y.source == .screenDrag)
        #expect(result.x.uncertainty == .unknown)
        #expect(result.y.uncertainty == .unknown)
        #expect(result.x.localSymbolSlot != result.y.localSymbolSlot)
    }

    @Test func dragMappingPreservesExistingApproximateLocalSlots() throws {
        let value = try presentation(pointID: geometryDragID(5))
        let xSlot = UUID()
        let ySlot = UUID()
        let previous = GeometryPointDefinition.approximate(ApproximateFreePointDefinition(
            x: try ApproximatePlanarCoordinate(representative: 1, source: .numericEditor, localSymbolSlot: xSlot),
            y: try ApproximatePlanarCoordinate(representative: 2, source: .numericEditor, localSymbolSlot: ySlot)
        ))

        let result = try PlaneGeometryPointDragMapping.definition(
            at: CanvasPoint(x: 150, y: 150),
            in: value.viewport,
            preserving: previous
        )

        #expect(result.x.representative == 0)
        #expect(result.y.representative == 0)
        #expect(result.x.localSymbolSlot == xSlot)
        #expect(result.y.localSymbolSlot == ySlot)
        #expect(result.x.source == .screenDrag)
        #expect(result.y.source == .screenDrag)
    }
}
