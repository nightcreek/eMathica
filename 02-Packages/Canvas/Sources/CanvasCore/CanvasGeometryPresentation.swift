import Foundation

/// Display precision attached to coordinates whose source values were selected by the host.
public enum CanvasDisplayAccuracy: Hashable, Sendable {
    /// An exact mathematical source has been converted to binary floating point for display.
    case exactSourceProjectedToBinary64
    /// A numeric display estimate, with an optional caller-supplied absolute error bound.
    case numericalEstimate(absoluteErrorBound: Double?)
}

/// One host-selected point instance. `sourceIdentifier` and display identity remain distinct.
public struct CanvasGeometryPointPresentation: Hashable, Sendable {
    public let sourceIdentifier: UUID
    public let displayInstanceIdentifier: UUID
    public let point: CanvasPoint
    public let accuracy: CanvasDisplayAccuracy

    public init(
        sourceIdentifier: UUID,
        displayInstanceIdentifier: UUID,
        point: CanvasPoint,
        accuracy: CanvasDisplayAccuracy
    ) {
        self.sourceIdentifier = sourceIdentifier
        self.displayInstanceIdentifier = displayInstanceIdentifier
        self.point = point
        self.accuracy = accuracy
    }
}

/// A renderer-ready circle shape selected by the geometry host.
public enum CanvasGeometryCircleShape: Hashable, Sendable {
    case circle(
        center: CanvasPoint,
        radius: Double,
        centerAccuracy: CanvasDisplayAccuracy,
        radiusAccuracy: CanvasDisplayAccuracy
    )
    case pointMarker(center: CanvasPoint, accuracy: CanvasDisplayAccuracy)
    case unavailable(diagnosticCode: String)
}

/// One host-selected circle display instance; this value does not define a mathematical circle.
public struct CanvasGeometryCirclePresentation: Hashable, Sendable {
    public let sourceIdentifier: UUID
    public let displayInstanceIdentifier: UUID
    public let shape: CanvasGeometryCircleShape

    public init(
        sourceIdentifier: UUID,
        displayInstanceIdentifier: UUID,
        shape: CanvasGeometryCircleShape
    ) {
        self.sourceIdentifier = sourceIdentifier
        self.displayInstanceIdentifier = displayInstanceIdentifier
        self.shape = shape
    }
}

/// Immutable point/circle display data chosen by a host for one view configuration.
public struct CanvasGeometryPresentation: Hashable, Sendable {
    public let sourceRevision: UInt64
    public let viewConfigurationBasis: CanvasViewConfigurationBasis
    public let viewport: CanvasCartesianViewport
    public let points: [CanvasGeometryPointPresentation]
    public let circles: [CanvasGeometryCirclePresentation]

    public init(
        sourceRevision: UInt64,
        viewConfigurationBasis: CanvasViewConfigurationBasis,
        viewport: CanvasCartesianViewport,
        points: [CanvasGeometryPointPresentation],
        circles: [CanvasGeometryCirclePresentation]
    ) throws {
        var identifiers = Set<UUID>()
        for instance in points.map(\.displayInstanceIdentifier)
            + circles.map(\.displayInstanceIdentifier) {
            guard identifiers.insert(instance).inserted else {
                throw CanvasPresentationError.duplicateDisplayInstance(instance)
            }
        }
        for circle in circles {
            switch circle.shape {
            case .circle(let center, let radius, let centerAccuracy, let radiusAccuracy):
                guard center.x.isFinite, center.y.isFinite else { throw CanvasPresentationError.nonFiniteCoordinate }
                guard radius.isFinite, radius > 0 else { throw CanvasPresentationError.invalidGeometryRadius }
                try Self.validate(centerAccuracy)
                try Self.validate(radiusAccuracy)
            case .pointMarker(let center, let accuracy):
                guard center.x.isFinite, center.y.isFinite else { throw CanvasPresentationError.nonFiniteCoordinate }
                try Self.validate(accuracy)
            case .unavailable:
                continue
            }
        }
        for point in points { try Self.validate(point.accuracy) }

        self.sourceRevision = sourceRevision
        self.viewConfigurationBasis = viewConfigurationBasis
        self.viewport = viewport
        self.points = points
        self.circles = circles
    }

    private static func validate(_ accuracy: CanvasDisplayAccuracy) throws {
        guard case .numericalEstimate(let bound) = accuracy, let bound else { return }
        guard bound.isFinite, bound >= 0 else { throw CanvasPresentationError.invalidDisplayAccuracy }
    }
}

public enum CanvasProjectedGeometryShape: Hashable, Sendable {
    case point(CanvasPoint, accuracy: CanvasDisplayAccuracy)
    case circle(
        center: CanvasPoint,
        radiusX: Double,
        radiusY: Double,
        centerAccuracy: CanvasDisplayAccuracy,
        radiusAccuracy: CanvasDisplayAccuracy
    )
    case pointMarker(CanvasPoint, accuracy: CanvasDisplayAccuracy)
    case unavailable(diagnosticCode: String)
}

public struct CanvasProjectedGeometryItem: Hashable, Sendable {
    public let sourceIdentifier: UUID
    public let displayInstanceIdentifier: UUID
    public let shape: CanvasProjectedGeometryShape

    public init(sourceIdentifier: UUID, displayInstanceIdentifier: UUID, shape: CanvasProjectedGeometryShape) {
        self.sourceIdentifier = sourceIdentifier
        self.displayInstanceIdentifier = displayInstanceIdentifier
        self.shape = shape
    }
}

public struct CanvasProjectedGeometry: Hashable, Sendable {
    public let sourceRevision: UInt64
    public let viewConfigurationBasis: CanvasViewConfigurationBasis
    public let viewport: CanvasCartesianViewport
    public let items: [CanvasProjectedGeometryItem]

    public init(
        sourceRevision: UInt64,
        viewConfigurationBasis: CanvasViewConfigurationBasis,
        viewport: CanvasCartesianViewport,
        items: [CanvasProjectedGeometryItem]
    ) {
        self.sourceRevision = sourceRevision
        self.viewConfigurationBasis = viewConfigurationBasis
        self.viewport = viewport
        self.items = items
    }
}

public enum CanvasGeometryProjector {
    public static func project(_ presentation: CanvasGeometryPresentation) throws -> CanvasProjectedGeometry {
        var items: [CanvasProjectedGeometryItem] = try presentation.points.map { point in
            CanvasProjectedGeometryItem(
                sourceIdentifier: point.sourceIdentifier,
                displayInstanceIdentifier: point.displayInstanceIdentifier,
                shape: .point(try presentation.viewport.project(point.point), accuracy: point.accuracy)
            )
        }

        for circle in presentation.circles {
            let shape: CanvasProjectedGeometryShape
            switch circle.shape {
            case .circle(let mathCenter, let radius, let centerAccuracy, let radiusAccuracy):
                let center = try presentation.viewport.project(mathCenter)
                let horizontal = try presentation.viewport.project(
                    CanvasPoint(x: mathCenter.x + radius, y: mathCenter.y)
                )
                let vertical = try presentation.viewport.project(
                    CanvasPoint(x: mathCenter.x, y: mathCenter.y + radius)
                )
                let radiusX = abs(horizontal.x - center.x)
                let radiusY = abs(vertical.y - center.y)
                guard radiusX.isFinite, radiusY.isFinite else {
                    throw CanvasPresentationError.nonFiniteCoordinate
                }
                shape = .circle(center: center, radiusX: radiusX, radiusY: radiusY,
                                centerAccuracy: centerAccuracy, radiusAccuracy: radiusAccuracy)
            case .pointMarker(let mathCenter, let accuracy):
                shape = .pointMarker(try presentation.viewport.project(mathCenter), accuracy: accuracy)
            case .unavailable(let diagnosticCode):
                shape = .unavailable(diagnosticCode: diagnosticCode)
            }
            items.append(CanvasProjectedGeometryItem(
                sourceIdentifier: circle.sourceIdentifier,
                displayInstanceIdentifier: circle.displayInstanceIdentifier,
                shape: shape
            ))
        }

        return CanvasProjectedGeometry(
            sourceRevision: presentation.sourceRevision,
            viewConfigurationBasis: presentation.viewConfigurationBasis,
            viewport: presentation.viewport,
            items: items
        )
    }
}
