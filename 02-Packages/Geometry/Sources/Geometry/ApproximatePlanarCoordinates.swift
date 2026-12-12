import Foundation
import MathSemantics

/// How an approximate planar coordinate value was authored or imported.
public enum ApproximateCoordinateSource: String, Equatable, Sendable {
    case numericEditor
    case screenDrag
    case imported
}

/// Coordinate interpretation is explicit even though this first contract supports one 2D space.
public enum ApproximateCoordinateInterpretation: String, Equatable, Sendable {
    case planeCartesian
}

/// Uncertainty attached to a finite representative value. An unknown bound is not zero error.
public enum ApproximateCoordinateUncertainty: Equatable, Sendable {
    case unknown
    case absoluteBound(Double)

    public var absoluteErrorBound: Double? {
        guard case .absoluteBound(let value) = self else { return nil }
        return value
    }
}

/// One finite binary64 representative plus its provenance and evidence.
public struct ApproximatePlanarCoordinate: Equatable, Sendable {
    public let representative: Double
    public let uncertainty: ApproximateCoordinateUncertainty
    public let source: ApproximateCoordinateSource
    public let interpretation: ApproximateCoordinateInterpretation
    /// Stable local slot used when a composition layer turns this value into a scalar binding.
    /// It is not a Document Entity or an external Geometry dependency.
    public let localSymbolSlot: UUID

    public init(
        representative: Double,
        uncertainty: ApproximateCoordinateUncertainty = .unknown,
        source: ApproximateCoordinateSource,
        interpretation: ApproximateCoordinateInterpretation = .planeCartesian,
        localSymbolSlot: UUID = UUID()
    ) throws {
        guard representative.isFinite else { throw ApproximatePlanarCoordinateError.nonFiniteRepresentative }
        if case .absoluteBound(let bound) = uncertainty, (!bound.isFinite || bound < 0) {
            throw ApproximatePlanarCoordinateError.invalidErrorBound
        }
        self.representative = representative
        self.uncertainty = uncertainty
        self.source = source
        self.interpretation = interpretation
        self.localSymbolSlot = localSymbolSlot
    }
}

public enum ApproximatePlanarCoordinateError: Error, Equatable, Sendable {
    case nonFiniteRepresentative
    case invalidErrorBound
}

/// Approximate coordinates for a free point in Plane's Cartesian mathematical space.
public struct ApproximateFreePointDefinition: Equatable, Sendable {
    public let x: ApproximatePlanarCoordinate
    public let y: ApproximatePlanarCoordinate

    public init(x: ApproximatePlanarCoordinate, y: ApproximatePlanarCoordinate) {
        self.x = x
        self.y = y
    }
}

/// The authored coordinate representation of a planar point.
public enum GeometryPointDefinition: Equatable, Sendable {
    case exact(FreePointDefinition)
    case approximate(ApproximateFreePointDefinition)

    public var exactValue: FreePointDefinition? {
        guard case .exact(let value) = self else { return nil }
        return value
    }

    public var x: ExactNumber? { exactValue?.x }
    public var y: ExactNumber? { exactValue?.y }

    func copyingWithFreshLocalSlots() throws -> Self {
        guard case .approximate(let value) = self else { return self }
        return .approximate(ApproximateFreePointDefinition(
            x: try ApproximatePlanarCoordinate(representative: value.x.representative,
                uncertainty: value.x.uncertainty, source: value.x.source,
                interpretation: value.x.interpretation),
            y: try ApproximatePlanarCoordinate(representative: value.y.representative,
                uncertainty: value.y.uncertainty, source: value.y.source,
                interpretation: value.y.interpretation)))
    }
}

/// A stable local slot and its current numerical value, suitable for an injected scalar adapter.
public struct ApproximateCoordinateBinding: Equatable, Sendable {
    public let localSymbolSlot: UUID
    public let representative: Double
    public let uncertainty: ApproximateCoordinateUncertainty
    public let source: ApproximateCoordinateSource
    public let interpretation: ApproximateCoordinateInterpretation

    public init(_ coordinate: ApproximatePlanarCoordinate) {
        localSymbolSlot = coordinate.localSymbolSlot
        representative = coordinate.representative
        uncertainty = coordinate.uncertainty
        source = coordinate.source
        interpretation = coordinate.interpretation
    }
}
