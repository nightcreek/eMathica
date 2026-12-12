import CanvasCore
import Foundation
import Testing

private let exactProjectionAccuracy = CanvasDisplayAccuracy.exactSourceProjectedToBinary64

@Suite("Canvas point/circle geometry presentation")
struct CanvasGeometryProjectorTests {
    @Test func sameCircleCanHaveIndependentDisplayInstancesInDifferentViews() throws {
        let source = UUID()
        let firstInstance = UUID()
        let secondInstance = UUID()
        let firstView = CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 4)
        let secondView = CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 9)
        let firstViewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: -5, upperBound: 5),
            yRange: try CanvasRange(lowerBound: -5, upperBound: 5),
            size: try CanvasSize(width: 200, height: 100)
        )
        let secondViewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: -10, upperBound: 10),
            yRange: try CanvasRange(lowerBound: -5, upperBound: 5),
            size: try CanvasSize(width: 400, height: 200)
        )
        let first = try CanvasGeometryPresentation(
            sourceRevision: 12,
            viewConfigurationBasis: firstView,
            viewport: firstViewport,
            points: [],
            circles: [CanvasGeometryCirclePresentation(
                sourceIdentifier: source,
                displayInstanceIdentifier: firstInstance,
                shape: .circle(
                    center: CanvasPoint(x: 1, y: 2), radius: 2,
                    centerAccuracy: exactProjectionAccuracy, radiusAccuracy: exactProjectionAccuracy
                )
            )]
        )
        let second = try CanvasGeometryPresentation(
            sourceRevision: 12,
            viewConfigurationBasis: secondView,
            viewport: secondViewport,
            points: [],
            circles: [CanvasGeometryCirclePresentation(
                sourceIdentifier: source,
                displayInstanceIdentifier: secondInstance,
                shape: .circle(
                    center: CanvasPoint(x: 1, y: 2), radius: 2,
                    centerAccuracy: exactProjectionAccuracy, radiusAccuracy: exactProjectionAccuracy
                )
            )]
        )

        let firstProjection = try CanvasGeometryProjector.project(first)
        let secondProjection = try CanvasGeometryProjector.project(second)
        #expect(firstProjection.sourceRevision == secondProjection.sourceRevision)
        #expect(firstProjection.viewConfigurationBasis == firstView)
        #expect(secondProjection.viewConfigurationBasis == secondView)
        #expect(firstProjection.items[0].sourceIdentifier == source)
        #expect(firstProjection.items[0].displayInstanceIdentifier == firstInstance)
        #expect(secondProjection.items[0].sourceIdentifier == source)
        #expect(secondProjection.items[0].displayInstanceIdentifier == secondInstance)
        assertCircleProjection(
            firstProjection.items[0].shape,
            center: CanvasPoint(x: 120, y: 30), radiusX: 40, radiusY: 20
        )
        assertCircleProjection(
            secondProjection.items[0].shape,
            center: CanvasPoint(x: 220, y: 60), radiusX: 40, radiusY: 40
        )
    }

    @Test func pointMarkerAndUnavailableCircleRemainExplicit() throws {
        let source = UUID()
        let presentation = try CanvasGeometryPresentation(
            sourceRevision: 3,
            viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 1),
            viewport: CanvasCartesianViewport(
                xRange: try CanvasRange(lowerBound: -1, upperBound: 1),
                yRange: try CanvasRange(lowerBound: -1, upperBound: 1),
                size: try CanvasSize(width: 100, height: 100)
            ),
            points: [CanvasGeometryPointPresentation(
                sourceIdentifier: source,
                displayInstanceIdentifier: UUID(),
                point: CanvasPoint(x: 0, y: 0),
                accuracy: exactProjectionAccuracy
            )],
            circles: [CanvasGeometryCirclePresentation(
                sourceIdentifier: source,
                displayInstanceIdentifier: UUID(),
                shape: .pointMarker(center: CanvasPoint(x: 0, y: 0), accuracy: exactProjectionAccuracy)
            ), CanvasGeometryCirclePresentation(
                sourceIdentifier: UUID(),
                displayInstanceIdentifier: UUID(),
                shape: .unavailable(diagnosticCode: "unsupportedRadiusEvaluation")
            )]
        )

        let projected = try CanvasGeometryProjector.project(presentation)
        #expect(projected.items[0].shape == .point(CanvasPoint(x: 50, y: 50), accuracy: exactProjectionAccuracy))
        #expect(projected.items[1].shape == .pointMarker(CanvasPoint(x: 50, y: 50), accuracy: exactProjectionAccuracy))
        #expect(projected.items[2].shape == .unavailable(diagnosticCode: "unsupportedRadiusEvaluation"))
    }

    @Test func invalidDisplayInstancesAndCircleRadiiAreRejected() throws {
        let duplicate = UUID()
        let viewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: -1, upperBound: 1),
            yRange: try CanvasRange(lowerBound: -1, upperBound: 1),
            size: try CanvasSize(width: 100, height: 100)
        )
        #expect(throws: CanvasPresentationError.duplicateDisplayInstance(duplicate)) {
            try CanvasGeometryPresentation(
                sourceRevision: 0,
                viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 0),
                viewport: viewport,
                points: [
                    CanvasGeometryPointPresentation(sourceIdentifier: UUID(), displayInstanceIdentifier: duplicate,
                                                    point: CanvasPoint(x: 0, y: 0), accuracy: exactProjectionAccuracy),
                    CanvasGeometryPointPresentation(sourceIdentifier: UUID(), displayInstanceIdentifier: duplicate,
                                                    point: CanvasPoint(x: 1, y: 1), accuracy: exactProjectionAccuracy),
                ],
                circles: []
            )
        }
        #expect(throws: CanvasPresentationError.invalidGeometryRadius) {
            try CanvasGeometryPresentation(
                sourceRevision: 0,
                viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 0),
                viewport: viewport,
                points: [],
                circles: [CanvasGeometryCirclePresentation(
                    sourceIdentifier: UUID(),
                    displayInstanceIdentifier: UUID(),
                    shape: .circle(
                        center: CanvasPoint(x: 0, y: 0), radius: .infinity,
                        centerAccuracy: exactProjectionAccuracy, radiusAccuracy: exactProjectionAccuracy
                    )
                )]
            )
        }
    }

    private func assertCircleProjection(
        _ shape: CanvasProjectedGeometryShape,
        center expectedCenter: CanvasPoint,
        radiusX expectedRadiusX: Double,
        radiusY expectedRadiusY: Double
    ) {
        guard case .circle(let center, let radiusX, let radiusY, let centerAccuracy, let radiusAccuracy) = shape else {
            Issue.record("Expected a projected ellipse for the circle display primitive")
            return
        }
        #expect(abs(center.x - expectedCenter.x) < 1e-9)
        #expect(abs(center.y - expectedCenter.y) < 1e-9)
        #expect(abs(radiusX - expectedRadiusX) < 1e-9)
        #expect(abs(radiusY - expectedRadiusY) < 1e-9)
        #expect(centerAccuracy == exactProjectionAccuracy)
        #expect(radiusAccuracy == exactProjectionAccuracy)
    }
}
