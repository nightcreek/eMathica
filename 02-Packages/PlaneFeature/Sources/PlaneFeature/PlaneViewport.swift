import CanvasCore
import Foundation
import Sampling

/// Stable identity for one independent Plane view/session configuration.
public struct PlaneViewIdentity: Hashable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

/// Revision of one view's presentation configuration; it is not a function or sampling revision.
public struct ViewConfigurationBasis: Hashable, Sendable {
    public let viewIdentity: PlaneViewIdentity
    public let revision: UInt64

    public init(viewIdentity: PlaneViewIdentity, revision: UInt64) {
        self.viewIdentity = viewIdentity
        self.revision = revision
    }
}

public enum PlaneViewportError: Error, Equatable, Sendable {
    case invalidPan
    case invalidZoom
    case invalidSamplingDomainPolicy
    case revisionExhausted
}

/// Safety limits for view-only zoom. They constrain the camera, never the mathematical definition.
public struct PlaneViewportLimits: Hashable, Sendable {
    public let minimumVisibleSpan: Double
    public let maximumVisibleSpan: Double

    public init(minimumVisibleSpan: Double = 1e-6, maximumVisibleSpan: Double = 1e6) throws {
        guard minimumVisibleSpan.isFinite, maximumVisibleSpan.isFinite,
              minimumVisibleSpan > 0, maximumVisibleSpan >= minimumVisibleSpan else {
            throw PlaneViewportError.invalidZoom
        }
        self.minimumVisibleSpan = minimumVisibleSpan
        self.maximumVisibleSpan = maximumVisibleSpan
    }

    public static let standard = try! PlaneViewportLimits()
}

/// Immutable presentation-only configuration for one mathematical view.
public struct PlaneViewportConfiguration: Hashable, Sendable {
    public let basis: ViewConfigurationBasis
    public let viewport: CanvasCartesianViewport

    public init(
        viewIdentity: PlaneViewIdentity = PlaneViewIdentity(),
        revision: UInt64 = 0,
        viewport: CanvasCartesianViewport
    ) {
        basis = ViewConfigurationBasis(viewIdentity: viewIdentity, revision: revision)
        self.viewport = viewport
    }

    public var visibleXRange: CanvasRange { viewport.xRange }
    public var visibleYRange: CanvasRange { viewport.yRange }

    /// Screen location of the mathematical origin, even when it falls beyond a viewport edge.
    public func screenOrigin() throws -> CanvasPoint {
        try viewport.project(CanvasPoint(x: 0, y: 0))
    }

    /// Dragging content by a screen delta translates the visible mathematical range oppositely.
    public func panned(byScreenDelta delta: CanvasPoint) throws -> PlaneViewportConfiguration {
        guard delta.x.isFinite, delta.y.isFinite else { throw PlaneViewportError.invalidPan }
        let xSpan = viewport.xRange.upperBound - viewport.xRange.lowerBound
        let ySpan = viewport.yRange.upperBound - viewport.yRange.lowerBound
        let xShift = -(delta.x / viewport.size.width) * xSpan
        let yShift = (delta.y / viewport.size.height) * ySpan
        guard xShift.isFinite, yShift.isFinite else { throw PlaneViewportError.invalidPan }
        return try replacing(
            xRange: shifted(viewport.xRange, by: xShift),
            yRange: shifted(viewport.yRange, by: yShift),
            size: viewport.size
        )
    }

    /// Changes scale around a viewport-relative screen anchor; the anchor's math point remains fixed.
    public func zoomed(
        by scale: Double,
        aroundScreenPoint anchor: CanvasPoint,
        limits: PlaneViewportLimits = .standard
    ) throws -> PlaneViewportConfiguration {
        guard scale.isFinite, scale > 0,
              anchor.x.isFinite, anchor.y.isFinite else { throw PlaneViewportError.invalidZoom }
        let anchorMath = try viewport.unproject(anchor)
        let xSpan = min(limits.maximumVisibleSpan, max(limits.minimumVisibleSpan,
            (viewport.xRange.upperBound - viewport.xRange.lowerBound) / scale))
        let ySpan = min(limits.maximumVisibleSpan, max(limits.minimumVisibleSpan,
            (viewport.yRange.upperBound - viewport.yRange.lowerBound) / scale))
        guard xSpan.isFinite, ySpan.isFinite, xSpan > 0, ySpan > 0 else {
            throw PlaneViewportError.invalidZoom
        }
        let xFraction = anchor.x / viewport.size.width
        let yFractionFromBottom = (viewport.size.height - anchor.y) / viewport.size.height
        let xLower = anchorMath.x - xFraction * xSpan
        let yLower = anchorMath.y - yFractionFromBottom * ySpan
        guard xLower.isFinite, yLower.isFinite else { throw PlaneViewportError.invalidZoom }
        return try replacing(
            xRange: CanvasRange(lowerBound: xLower, upperBound: xLower + xSpan),
            yRange: CanvasRange(lowerBound: yLower, upperBound: yLower + ySpan),
            size: viewport.size
        )
    }

    public func resized(to size: CanvasSize) throws -> PlaneViewportConfiguration {
        try replacing(xRange: viewport.xRange, yRange: viewport.yRange, size: size)
    }

    /// Keeps the workspace camera centered and preserves its common units-per-pixel scale.
    package func resizedWithEqualUnits(to size: CanvasSize) throws -> PlaneViewportConfiguration {
        let x = viewport.xRange
        let y = viewport.yRange
        let xSpan = x.upperBound - x.lowerBound
        let ySpan = y.upperBound - y.lowerBound
        let units = max(xSpan / viewport.size.width, ySpan / viewport.size.height)
        let xCenter = x.lowerBound + xSpan / 2
        let yCenter = y.lowerBound + ySpan / 2
        let halfWidth = units * size.width / 2
        let halfHeight = units * size.height / 2
        return try replacing(
            xRange: CanvasRange(lowerBound: xCenter - halfWidth, upperBound: xCenter + halfWidth),
            yRange: CanvasRange(lowerBound: yCenter - halfHeight, upperBound: yCenter + halfHeight),
            size: size
        )
    }

    private func replacing(
        xRange: CanvasRange,
        yRange: CanvasRange,
        size: CanvasSize
    ) throws -> PlaneViewportConfiguration {
        let (nextRevision, overflow) = basis.revision.addingReportingOverflow(1)
        guard !overflow else { throw PlaneViewportError.revisionExhausted }
        return PlaneViewportConfiguration(
            viewIdentity: basis.viewIdentity,
            revision: nextRevision,
            viewport: CanvasCartesianViewport(xRange: xRange, yRange: yRange, size: size)
        )
    }

    private func shifted(_ range: CanvasRange, by delta: Double) throws -> CanvasRange {
        let lower = range.lowerBound + delta
        let upper = range.upperBound + delta
        guard lower.isFinite, upper.isFinite else { throw PlaneViewportError.invalidPan }
        return try CanvasRange(lowerBound: lower, upperBound: upper)
    }
}

/// Explicit bounded horizontal overscan used to avoid resampling after small pans.
public struct PlaneSamplingDomainPolicy: Hashable, Sendable {
    public let overscanFraction: Double

    public init(overscanFraction: Double = 0.2) throws {
        guard overscanFraction.isFinite, overscanFraction >= 0, overscanFraction <= 1.5 else {
            throw PlaneViewportError.invalidSamplingDomainPolicy
        }
        self.overscanFraction = overscanFraction
    }

    public func domain(for visibleRange: CanvasRange) throws -> SamplingDomain {
        let span = visibleRange.upperBound - visibleRange.lowerBound
        let margin = span * overscanFraction
        let lower = visibleRange.lowerBound - margin
        let upper = visibleRange.upperBound + margin
        guard span.isFinite, margin.isFinite, lower.isFinite, upper.isFinite else {
            throw SamplingRequestError.invalidDomain
        }
        return try SamplingDomain(lowerBound: lower, upperBound: upper)
    }

    public func covers(_ visibleRange: CanvasRange, with domain: SamplingDomain) -> Bool {
        domain.lowerBound <= visibleRange.lowerBound && domain.upperBound >= visibleRange.upperBound
    }
}
