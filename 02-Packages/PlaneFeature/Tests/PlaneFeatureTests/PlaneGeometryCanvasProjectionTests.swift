import CanvasCore
import DocumentModel
import Foundation
import Geometry
import MathSemantics
import Testing
@testable import PlaneFeature

private func geometryCanvasEntity(_ suffix: UInt8) -> EntityID {
    EntityID(rawValue: UUID(uuidString: String(format: "30000000-0000-4000-8000-%012X", suffix))!)
}

private func geometryCanvasExact(_ value: Int64) throws -> ExactNumber {
    try ExactNumber(numerator: value)
}

private func geometryCanvasView(
    identity: UUID,
    revision: UInt64,
    viewport: CanvasCartesianViewport,
    pointIDs: [EntityID],
    circleIDs: [EntityID]
) -> PlaneGeometryCanvasViewRequest {
    PlaneGeometryCanvasViewRequest(
        viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: identity, revision: revision),
        viewport: viewport,
        pointDisplayInstances: Dictionary(uniqueKeysWithValues: pointIDs.map { ($0, UUID()) }),
        circleDisplayInstances: Dictionary(uniqueKeysWithValues: circleIDs.map { ($0, UUID()) })
    )
}

@Suite("Plane Geometry to Canvas projection")
struct PlaneGeometryCanvasProjectionTests {
    @Test func sameGeometryContentProducesViewSpecificInstancesAndApproximateRadius() throws {
        let a = geometryCanvasEntity(1)
        let b = geometryCanvasEntity(2)
        let c = geometryCanvasEntity(3)
        let content = try GeometryContent(
            points: [
                GeometryPoint(id: a, label: "A", definition: FreePointDefinition(
                    x: try geometryCanvasExact(0), y: try geometryCanvasExact(0)
                )),
                GeometryPoint(id: b, label: "B", definition: FreePointDefinition(
                    x: try geometryCanvasExact(1), y: try geometryCanvasExact(1)
                )),
            ],
            circles: [GeometryCircle(id: c, label: "C", definition: CircleThroughPointsDefinition(
                center: PointReference(a), through: PointReference(b)
            ))]
        )
        let viewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: -5, upperBound: 5),
            yRange: try CanvasRange(lowerBound: -5, upperBound: 5),
            size: try CanvasSize(width: 300, height: 300)
        )
        let firstCircleInstance = UUID()
        let secondCircleInstance = UUID()
        let firstViewID = UUID()
        let secondViewID = UUID()
        let pair = try PlaneGeometryCanvasProjection.makeTwoViewPresentation(
            from: content,
            sourceRevision: 7,
            first: PlaneGeometryCanvasViewRequest(
                viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: firstViewID, revision: 2),
                viewport: viewport,
                pointDisplayInstances: [a: UUID(), b: UUID()],
                circleDisplayInstances: [c: firstCircleInstance]
            ),
            second: PlaneGeometryCanvasViewRequest(
                viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: secondViewID, revision: 5),
                viewport: viewport,
                pointDisplayInstances: [a: UUID(), b: UUID()],
                circleDisplayInstances: [c: secondCircleInstance]
            )
        )
        let first = pair.first
        let second = pair.second

        #expect(first.sourceRevision == second.sourceRevision)
        #expect(first.viewConfigurationBasis.viewIdentity == firstViewID)
        #expect(second.viewConfigurationBasis.viewIdentity == secondViewID)
        let firstCircle = try #require(first.circles.first)
        let secondCircle = try #require(second.circles.first)
        #expect(firstCircle.sourceIdentifier == c.rawValue)
        #expect(secondCircle.sourceIdentifier == c.rawValue)
        #expect(firstCircle.displayInstanceIdentifier == firstCircleInstance)
        #expect(secondCircle.displayInstanceIdentifier == secondCircleInstance)
        guard case .circle(let center, let radius, let centerAccuracy, let radiusAccuracy) = firstCircle.shape else {
            Issue.record("Expected the regular exact circle to have a numeric display projection")
            return
        }
        #expect(center == CanvasPoint(x: 0, y: 0))
        #expect(abs(radius - Foundation.sqrt(2)) < 1e-12)
        #expect(centerAccuracy == .exactSourceProjectedToBinary64)
        #expect(radiusAccuracy == .numericalEstimate(absoluteErrorBound: nil))
    }

    @Test func twoViewProjectionRejectsSharedViewOrDisplayIdentity() throws {
        let a = geometryCanvasEntity(1)
        let content = try GeometryContent(
            points: [GeometryPoint(id: a, label: "A", definition: FreePointDefinition(
                x: try geometryCanvasExact(0), y: try geometryCanvasExact(0)
            ))],
            circles: []
        )
        let viewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: -2, upperBound: 2),
            yRange: try CanvasRange(lowerBound: -2, upperBound: 2),
            size: try CanvasSize(width: 200, height: 200)
        )
        let sharedDisplayID = UUID()
        let firstViewID = UUID()
        let secondViewID = UUID()
        func request(viewID: UUID, displayID: UUID) -> PlaneGeometryCanvasViewRequest {
            PlaneGeometryCanvasViewRequest(
                viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: viewID, revision: 0),
                viewport: viewport,
                pointDisplayInstances: [a: displayID],
                circleDisplayInstances: [:]
            )
        }

        #expect(throws: PlaneGeometryCanvasProjectionError.viewsShareIdentity(firstViewID)) {
            try PlaneGeometryCanvasProjection.makeTwoViewPresentation(
                from: content, sourceRevision: 1,
                first: request(viewID: firstViewID, displayID: UUID()),
                second: request(viewID: firstViewID, displayID: UUID())
            )
        }
        #expect(throws: PlaneGeometryCanvasProjectionError.displayInstanceUsedInBothViews(sharedDisplayID)) {
            try PlaneGeometryCanvasProjection.makeTwoViewPresentation(
                from: content, sourceRevision: 1,
                first: request(viewID: firstViewID, displayID: sharedDisplayID),
                second: request(viewID: secondViewID, displayID: sharedDisplayID)
            )
        }
    }

    @Test func removingOneViewDisplayInstanceDoesNotRemoveItsGeometrySource() throws {
        let a = geometryCanvasEntity(21)
        let b = geometryCanvasEntity(22)
        let c = geometryCanvasEntity(23)
        let content = try GeometryContent(
            points: [
                GeometryPoint(id: a, label: "A", definition: FreePointDefinition(
                    x: try geometryCanvasExact(0), y: try geometryCanvasExact(0)
                )),
                GeometryPoint(id: b, label: "B", definition: FreePointDefinition(
                    x: try geometryCanvasExact(3), y: try geometryCanvasExact(4)
                )),
            ],
            circles: [GeometryCircle(id: c, label: "C", definition: CircleThroughPointsDefinition(
                center: PointReference(a), through: PointReference(b)
            ))]
        )
        let viewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: -5, upperBound: 5),
            yRange: try CanvasRange(lowerBound: -5, upperBound: 5),
            size: try CanvasSize(width: 200, height: 200)
        )
        let firstView = geometryCanvasView(identity: UUID(), revision: 1, viewport: viewport,
                                           pointIDs: [a, b], circleIDs: [])
        let secondView = geometryCanvasView(identity: UUID(), revision: 1, viewport: viewport,
                                            pointIDs: [a, b], circleIDs: [c])
        let pair = try PlaneGeometryCanvasProjection.makeTwoViewPresentation(
            from: content, sourceRevision: 9, first: firstView, second: secondView
        )

        #expect(pair.first.circles.isEmpty)
        #expect(pair.second.circles.count == 1)
        #expect(content.circles.map(\.id) == [c])
        guard case .regularCircle = try content.evaluateCircle(c).state else {
            Issue.record("Removing a display instance must not change the Geometry circle state.")
            return
        }
    }

    @Test func zeroRadiusAndMissingReferenceRemainDifferentCanvasStates() throws {
        let a = geometryCanvasEntity(1)
        let b = geometryCanvasEntity(2)
        let zeroCircle = geometryCanvasEntity(3)
        let missingCircle = geometryCanvasEntity(4)
        let content = try GeometryContent(
            points: [GeometryPoint(id: a, label: "A", definition: FreePointDefinition(
                x: try geometryCanvasExact(2), y: try geometryCanvasExact(-1)
            )), GeometryPoint(id: b, label: "B", definition: FreePointDefinition(
                x: try geometryCanvasExact(2), y: try geometryCanvasExact(-1)
            ))],
            circles: [
                GeometryCircle(id: zeroCircle, label: "C", definition: CircleThroughPointsDefinition(
                    center: PointReference(a), through: PointReference(b)
                )),
                GeometryCircle(id: missingCircle, label: "D", definition: CircleThroughPointsDefinition(
                    center: PointReference(a), through: PointReference(geometryCanvasEntity(5))
                )),
            ]
        )
        let presentation = try PlaneGeometryCanvasProjection.makePresentation(
            from: content,
            sourceRevision: 0,
            viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 0),
            viewport: CanvasCartesianViewport(
                xRange: try CanvasRange(lowerBound: -5, upperBound: 5),
                yRange: try CanvasRange(lowerBound: -5, upperBound: 5),
                size: try CanvasSize(width: 100, height: 100)
            ),
            pointDisplayInstances: [a: UUID(), b: UUID()],
            circleDisplayInstances: [zeroCircle: UUID(), missingCircle: UUID()]
        )

        #expect(presentation.circles[0].shape == .pointMarker(
            center: CanvasPoint(x: 2, y: -1), accuracy: .exactSourceProjectedToBinary64
        ))
        #expect(presentation.circles[1].shape == .unavailable(diagnosticCode: "missingReference"))
    }

    @Test func approximatePointsAndUnknownCircleUseEstimateOnlyForPreview() throws {
        let a = geometryCanvasEntity(11)
        let b = geometryCanvasEntity(12)
        let c = geometryCanvasEntity(13)
        let pointA = ApproximateFreePointDefinition(
            x: try ApproximatePlanarCoordinate(representative: 0.1, source: .numericEditor),
            y: try ApproximatePlanarCoordinate(representative: 0.2, source: .numericEditor)
        )
        let pointB = ApproximateFreePointDefinition(
            x: try ApproximatePlanarCoordinate(representative: 3.1, source: .numericEditor),
            y: try ApproximatePlanarCoordinate(representative: 4.2, source: .numericEditor)
        )
        let content = try GeometryContent(
            points: [GeometryPoint(id: a, label: "A", definition: pointA),
                     GeometryPoint(id: b, label: "B", definition: pointB)],
            circles: [GeometryCircle(id: c, label: "C", definition: CircleThroughPointsDefinition(
                center: PointReference(a), through: PointReference(b)))])
        #expect(try content.evaluateCircle(c).state == .classificationUnknown)
        let presentation = try PlaneGeometryCanvasProjection.makePresentation(
            from: content, sourceRevision: 4,
            viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 0),
            viewport: CanvasCartesianViewport(
                xRange: try CanvasRange(lowerBound: -5, upperBound: 5),
                yRange: try CanvasRange(lowerBound: -5, upperBound: 5),
                size: try CanvasSize(width: 200, height: 200)),
            pointDisplayInstances: [a: UUID(), b: UUID()],
            circleDisplayInstances: [c: UUID()])

        #expect(presentation.points[0].point == CanvasPoint(x: 0.1, y: 0.2))
        #expect(presentation.points[0].accuracy == .numericalEstimate(absoluteErrorBound: nil))
        guard case .circle(let center, let radius, let centerAccuracy, let radiusAccuracy) = presentation.circles[0].shape else {
            Issue.record("Unknown geometry may be previewed from representatives but stays separately classified.")
            return
        }
        #expect(center == CanvasPoint(x: 0.1, y: 0.2))
        #expect(abs(radius - hypot(3, 4)) < 1e-12)
        #expect(centerAccuracy == .numericalEstimate(absoluteErrorBound: nil))
        #expect(radiusAccuracy == .numericalEstimate(absoluteErrorBound: nil))
    }
}
