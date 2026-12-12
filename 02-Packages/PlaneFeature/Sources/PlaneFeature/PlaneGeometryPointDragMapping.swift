import CanvasCore
import DocumentModel
import Foundation
import Geometry

/// A point hit tied to the Geometry revision and Canvas view configuration that produced it.
public struct PlaneGeometryPointDragHit: Equatable, Sendable {
    public let pointID: EntityID
    public let displayInstanceIdentifier: UUID
    public let sourceRevision: UInt64
    public let viewConfigurationBasis: CanvasViewConfigurationBasis
    public let screenDistance: Double

    public init(
        pointID: EntityID,
        displayInstanceIdentifier: UUID,
        sourceRevision: UInt64,
        viewConfigurationBasis: CanvasViewConfigurationBasis,
        screenDistance: Double
    ) {
        self.pointID = pointID
        self.displayInstanceIdentifier = displayInstanceIdentifier
        self.sourceRevision = sourceRevision
        self.viewConfigurationBasis = viewConfigurationBasis
        self.screenDistance = screenDistance
    }
}

/// Maps a current projected free-point hit to a screen-authored approximate coordinate.
public enum PlaneGeometryPointDragMapping {
    /// Default hit radius in viewport logical points.
    public static let defaultHitRadius: Double = 12

    /// Returns a hit only when the requested current point lies within the visible viewport
    /// and the pointer is within `hitRadius` logical points of its projected marker.
    public static func hitTest(
        pointID: EntityID,
        at screenPoint: CanvasPoint,
        in presentation: CanvasGeometryPresentation,
        hitRadius: Double = defaultHitRadius
    ) -> PlaneGeometryPointDragHit? {
        guard screenPoint.x.isFinite, screenPoint.y.isFinite,
              hitRadius.isFinite, hitRadius >= 0,
              screenPoint.x >= 0, screenPoint.y >= 0,
              screenPoint.x <= presentation.viewport.size.width,
              screenPoint.y <= presentation.viewport.size.height,
              let point = presentation.points.first(where: { $0.sourceIdentifier == pointID.rawValue }),
              let projected = try? presentation.viewport.project(point.point) else {
            return nil
        }

        let dx = projected.x - screenPoint.x
        let dy = projected.y - screenPoint.y
        let distanceSquared = dx * dx + dy * dy
        let radiusSquared = hitRadius * hitRadius
        guard distanceSquared.isFinite, distanceSquared <= radiusSquared else { return nil }

        return PlaneGeometryPointDragHit(
            pointID: pointID,
            displayInstanceIdentifier: point.displayInstanceIdentifier,
            sourceRevision: presentation.sourceRevision,
            viewConfigurationBasis: presentation.viewConfigurationBasis,
            screenDistance: distanceSquared.squareRoot()
        )
    }

    /// Chooses the nearest visible free-point marker, with EntityID as a stable tie-breaker.
    public static func hitTestNearestPoint(
        at screenPoint: CanvasPoint,
        in presentation: CanvasGeometryPresentation,
        hitRadius: Double = defaultHitRadius
    ) -> PlaneGeometryPointDragHit? {
        presentation.points
            .compactMap { point -> PlaneGeometryPointDragHit? in
                hitTest(
                    pointID: EntityID(rawValue: point.sourceIdentifier),
                    at: screenPoint,
                    in: presentation,
                    hitRadius: hitRadius
                )
            }
            .min { lhs, rhs in
                if lhs.screenDistance == rhs.screenDistance {
                    return lhs.pointID.rawValue.uuidString < rhs.pointID.rawValue.uuidString
                }
                return lhs.screenDistance < rhs.screenDistance
            }
    }

    /// Converts a viewport-relative logical point into an explicitly approximate Geometry value.
    /// Existing approximate local Symbol slots remain stable across a drag; exact points receive
    /// fresh slots because this is their first approximate authoring operation.
    public static func definition(
        at screenPoint: CanvasPoint,
        in viewport: CanvasCartesianViewport,
        preserving previous: GeometryPointDefinition
    ) throws -> ApproximateFreePointDefinition {
        let location = try viewport.unproject(screenPoint)
        let slots: (x: UUID, y: UUID)
        switch previous {
        case .exact:
            slots = (UUID(), UUID())
        case .approximate(let value):
            slots = (value.x.localSymbolSlot, value.y.localSymbolSlot)
        }
        return ApproximateFreePointDefinition(
            x: try ApproximatePlanarCoordinate(
                representative: location.x,
                source: .screenDrag,
                localSymbolSlot: slots.x
            ),
            y: try ApproximatePlanarCoordinate(
                representative: location.y,
                source: .screenDrag,
                localSymbolSlot: slots.y
            )
        )
    }
}
