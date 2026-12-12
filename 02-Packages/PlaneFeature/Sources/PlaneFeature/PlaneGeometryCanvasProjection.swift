import CanvasCore
import DocumentModel
import Foundation
import Geometry
import MathSemantics
import NumericalComputation

/// Describes why Plane could not form a valid Geometry projection for Canvas.
public enum PlaneGeometryCanvasProjectionError: Error, Equatable, Sendable {
    /// An exact Geometry point could not be represented by the display evaluator.
    case pointCoordinateNotRepresentable(EntityID)
    /// Both view requests refer to the same Canvas view identity.
    case viewsShareIdentity(UUID)
    /// A display-instance identity was reused in both Canvas views.
    case displayInstanceUsedInBothViews(UUID)
    /// The display-instance maps do not cover exactly the objects in the Geometry value.
    case displayInstancesDoNotMatchContent
}

/// The host's persisted identity and view-local projection inputs for one Canvas view.
public struct PlaneGeometryCanvasViewRequest: Equatable, Sendable {
    /// The identity and revision of this view's presentation configuration.
    public let viewConfigurationBasis: CanvasViewConfigurationBasis
    /// The viewport used only for projecting this view.
    public let viewport: CanvasCartesianViewport
    /// View-local display instances keyed by source point identity; omitted points are not displayed.
    public let pointDisplayInstances: [EntityID: UUID]
    /// View-local display instances keyed by source circle identity; omitted circles are not displayed.
    public let circleDisplayInstances: [EntityID: UUID]

    /// Creates a view request from host-owned view and display-instance identities.
    public init(
        viewConfigurationBasis: CanvasViewConfigurationBasis,
        viewport: CanvasCartesianViewport,
        pointDisplayInstances: [EntityID: UUID],
        circleDisplayInstances: [EntityID: UUID]
    ) {
        self.viewConfigurationBasis = viewConfigurationBasis
        self.viewport = viewport
        self.pointDisplayInstances = pointDisplayInstances
        self.circleDisplayInstances = circleDisplayInstances
    }
}

/// Both view projections from the same Geometry content value and revision.
public struct PlaneGeometryCanvasTwoViewPresentation: Sendable {
    /// The first view's independent projection.
    public let first: CanvasGeometryPresentation
    /// The second view's independent projection.
    public let second: CanvasGeometryPresentation

    fileprivate init(first: CanvasGeometryPresentation, second: CanvasGeometryPresentation) {
        self.first = first
        self.second = second
    }
}

/// Projects fixed Geometry content into one or two host-configured Canvas views.
public enum PlaneGeometryCanvasProjection {
    /// Builds both view presentations as one result. If either view is invalid, neither is returned.
    public static func makeTwoViewPresentation(
        from content: GeometryContent<EntityID>,
        sourceRevision: UInt64,
        first: PlaneGeometryCanvasViewRequest,
        second: PlaneGeometryCanvasViewRequest,
        evaluator: RealScalarEvaluator = RealScalarEvaluator()
    ) throws -> PlaneGeometryCanvasTwoViewPresentation {
        guard first.viewConfigurationBasis.viewIdentity != second.viewConfigurationBasis.viewIdentity else {
            throw PlaneGeometryCanvasProjectionError.viewsShareIdentity(first.viewConfigurationBasis.viewIdentity)
        }

        let pointIDs = Set(content.points.map(\.id))
        let circleIDs = Set(content.circles.map(\.id))
        guard Set(first.pointDisplayInstances.keys).isSubset(of: pointIDs),
              Set(second.pointDisplayInstances.keys).isSubset(of: pointIDs),
              Set(first.circleDisplayInstances.keys).isSubset(of: circleIDs),
              Set(second.circleDisplayInstances.keys).isSubset(of: circleIDs) else {
            throw PlaneGeometryCanvasProjectionError.displayInstancesDoNotMatchContent
        }

        let firstIDs = Set(first.pointDisplayInstances.values).union(first.circleDisplayInstances.values)
        let secondIDs = Set(second.pointDisplayInstances.values).union(second.circleDisplayInstances.values)
        if let repeated = firstIDs.intersection(secondIDs).first {
            throw PlaneGeometryCanvasProjectionError.displayInstanceUsedInBothViews(repeated)
        }

        let firstPresentation = try makePresentation(
            from: content,
            sourceRevision: sourceRevision,
            viewConfigurationBasis: first.viewConfigurationBasis,
            viewport: first.viewport,
            pointDisplayInstances: first.pointDisplayInstances,
            circleDisplayInstances: first.circleDisplayInstances,
            evaluator: evaluator
        )
        let secondPresentation = try makePresentation(
            from: content,
            sourceRevision: sourceRevision,
            viewConfigurationBasis: second.viewConfigurationBasis,
            viewport: second.viewport,
            pointDisplayInstances: second.pointDisplayInstances,
            circleDisplayInstances: second.circleDisplayInstances,
            evaluator: evaluator
        )
        return PlaneGeometryCanvasTwoViewPresentation(first: firstPresentation, second: secondPresentation)
    }

    public static func makePresentation(
        from content: GeometryContent<EntityID>,
        sourceRevision: UInt64,
        viewConfigurationBasis: CanvasViewConfigurationBasis,
        viewport: CanvasCartesianViewport,
        pointDisplayInstances: [EntityID: UUID],
        circleDisplayInstances: [EntityID: UUID],
        evaluator: RealScalarEvaluator = RealScalarEvaluator()
    ) throws -> CanvasGeometryPresentation {
        let pointIDs = Set(content.points.map(\.id))
        let circleIDs = Set(content.circles.map(\.id))
        guard Set(pointDisplayInstances.keys).isSubset(of: pointIDs),
              Set(circleDisplayInstances.keys).isSubset(of: circleIDs) else {
            throw PlaneGeometryCanvasProjectionError.displayInstancesDoNotMatchContent
        }
        let exactDisplayAccuracy = CanvasDisplayAccuracy.exactSourceProjectedToBinary64
        let points = try content.points.compactMap { point -> CanvasGeometryPointPresentation? in
            guard let displayInstance = pointDisplayInstances[point.id] else { return nil }
            let (location, accuracy) = try displayLocation(for: point, using: evaluator)
            return CanvasGeometryPointPresentation(
                sourceIdentifier: point.id.rawValue,
                displayInstanceIdentifier: displayInstance,
                point: location,
                accuracy: accuracy
            )
        }

        let circles = try content.circles.compactMap { circle -> CanvasGeometryCirclePresentation? in
            guard let displayInstance = circleDisplayInstances[circle.id] else { return nil }
            let resolved = try content.evaluateCircle(circle.id,
                using: PlaneGeometryScalarCapabilityAdapter(evaluator: evaluator))

            let shape: CanvasGeometryCircleShape
            switch resolved.state {
            case .regularCircle(let radius):
                switch evaluator.evaluate(radius, bindings: [:]) {
                case .value(let value) where value > 0:
                    shape = .circle(center: try displayCenter(for: circle, in: content, using: evaluator),
                                    radius: value,
                                    centerAccuracy: exactDisplayAccuracy,
                                    radiusAccuracy: .numericalEstimate(absoluteErrorBound: nil))
                case .value:
                    shape = .unavailable(diagnosticCode: "radiusNotRepresentable")
                case .undefined:
                    shape = .unavailable(diagnosticCode: "radiusUndefined")
                case .unsupported:
                    shape = .unavailable(diagnosticCode: "radiusUnsupported")
                case .budgetExceeded:
                    shape = .unavailable(diagnosticCode: "radiusBudgetExceeded")
                case .numericalFailure:
                    shape = .unavailable(diagnosticCode: "radiusNumericalFailure")
                }
            case .degenerateZeroRadius:
                shape = .pointMarker(
                    center: try displayCenter(for: circle, in: content, using: evaluator),
                    accuracy: exactDisplayAccuracy
                )
            case .missingReference:
                shape = .unavailable(diagnosticCode: "missingReference")
            case .classificationUnknown:
                if let preview = resolved.approximatePreview {
                    shape = .circle(center: CanvasPoint(x: preview.centerX, y: preview.centerY), radius: preview.radius,
                                    centerAccuracy: .numericalEstimate(absoluteErrorBound: nil),
                                    radiusAccuracy: .numericalEstimate(absoluteErrorBound: nil))
                } else {
                    shape = .unavailable(diagnosticCode: "classificationUnknown")
                }
            case .undefinedCoordinate:
                shape = .unavailable(diagnosticCode: "undefinedCoordinate")
            case .unsupported:
                shape = .unavailable(diagnosticCode: "unsupportedGeometry")
            }

            return CanvasGeometryCirclePresentation(
                sourceIdentifier: circle.id.rawValue,
                displayInstanceIdentifier: displayInstance,
                shape: shape
            )
        }

        return try CanvasGeometryPresentation(
            sourceRevision: sourceRevision,
            viewConfigurationBasis: viewConfigurationBasis,
            viewport: viewport,
            points: points,
            circles: circles
        )
    }

    private static func displayCenter(
        for circle: GeometryCircle<EntityID>,
        in content: GeometryContent<EntityID>,
        using evaluator: RealScalarEvaluator
    ) throws -> CanvasPoint {
        let point = try content.point(for: circle.definition.center)
        return try displayLocation(for: point, using: evaluator).0
    }

    private static func displayLocation(
        for point: GeometryPoint<EntityID>,
        using evaluator: RealScalarEvaluator
    ) throws -> (CanvasPoint, CanvasDisplayAccuracy) {
        switch point.definition {
        case .exact(let definition):
            guard case .value(let x) = evaluator.evaluate(.number(definition.x), bindings: [:]),
                  case .value(let y) = evaluator.evaluate(.number(definition.y), bindings: [:]) else {
                throw PlaneGeometryCanvasProjectionError.pointCoordinateNotRepresentable(point.id)
            }
            return (CanvasPoint(x: x, y: y), .exactSourceProjectedToBinary64)
        case .approximate(let definition):
            let bounds = [definition.x.uncertainty.absoluteErrorBound,
                          definition.y.uncertainty.absoluteErrorBound]
            let combinedBound: Double? = bounds.allSatisfy { $0 != nil }
                ? hypot(bounds[0]!, bounds[1]!) : nil
            return (CanvasPoint(x: definition.x.representative, y: definition.y.representative),
                    .numericalEstimate(absoluteErrorBound: combinedBound))
        }
    }
}

private struct PlaneGeometryScalarCapabilityAdapter: GeometryScalarEvaluationCapability {
    let evaluator: RealScalarEvaluator

    func evaluate(_ expression: Expr, bindings: [Symbol: Double]) -> GeometryScalarObservation {
        switch evaluator.evaluate(expression, bindings: bindings) {
        case .value(let value): .value(value)
        case .undefined: .undefined
        case .unsupported: .unsupported
        case .numericalFailure: .numericalFailure
        case .budgetExceeded: .budgetExceeded
        }
    }
}
