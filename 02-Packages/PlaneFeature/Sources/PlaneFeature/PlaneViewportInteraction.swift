import CanvasCore
import Foundation

/// Physical input is retained through normalization so device policies stay explicit.
public enum PlaneViewportInputKind: Hashable, Sendable {
    case mouseDrag
    case mouseWheel
    case trackpadScroll
    case trackpadMagnify
    case viewResize
}

public enum PlaneViewportGesturePhase: Hashable, Sendable {
    case began
    case changed
    case ended
    case cancelled
}

public enum PlaneViewportIntent: Hashable, Sendable {
    case pan(source: PlaneViewportInputKind, screenDelta: CanvasPoint)
    case zoom(source: PlaneViewportInputKind, scale: Double, anchor: CanvasPoint?)
}

/// Product input policy. Positive wheel/magnify deltas zoom in; per-event scale is bounded.
public struct PlaneViewportInteractionPolicy: Hashable, Sendable {
    public let wheelSensitivity: Double
    public let magnifySensitivity: Double
    public let trackpadPanSensitivity: Double
    public let minimumEventScale: Double
    public let maximumEventScale: Double

    public init(
        wheelSensitivity: Double = 0.12,
        magnifySensitivity: Double = 2.0,
        trackpadPanSensitivity: Double = 1.5,
        minimumEventScale: Double = 0.85,
        maximumEventScale: Double = 1.18
    ) throws {
        guard wheelSensitivity.isFinite, wheelSensitivity > 0,
              magnifySensitivity.isFinite, magnifySensitivity > 0,
              trackpadPanSensitivity.isFinite, trackpadPanSensitivity > 0, trackpadPanSensitivity <= 4,
              minimumEventScale.isFinite, maximumEventScale.isFinite,
              minimumEventScale > 0, maximumEventScale >= 1,
              minimumEventScale < 1 else { throw PlaneViewportError.invalidZoom }
        self.wheelSensitivity = wheelSensitivity
        self.magnifySensitivity = magnifySensitivity
        self.trackpadPanSensitivity = trackpadPanSensitivity
        self.minimumEventScale = minimumEventScale
        self.maximumEventScale = maximumEventScale
    }

    public static let productDefault = try! PlaneViewportInteractionPolicy()

    /// Precise two-finger scroll pans; traditional wheel input zooms at its pointer.
    public func scrollIntent(
        isPrecise: Bool,
        deltaX: Double,
        deltaY: Double,
        anchor: CanvasPoint
    ) -> PlaneViewportIntent? {
        guard deltaX.isFinite, deltaY.isFinite, anchor.x.isFinite, anchor.y.isFinite else { return nil }
        if isPrecise {
            // Keep AppKit's natural trackpad direction, with enough gain for a responsive canvas.
            return .pan(source: .trackpadScroll, screenDelta: CanvasPoint(x: deltaX * trackpadPanSensitivity, y: deltaY * trackpadPanSensitivity))
        }
        return .zoom(source: .mouseWheel, scale: boundedScale(exp(deltaY * wheelSensitivity)), anchor: anchor)
    }

    public func magnifyIntent(delta: Double, anchor: CanvasPoint) -> PlaneViewportIntent? {
        guard delta.isFinite, anchor.x.isFinite, anchor.y.isFinite else { return nil }
        return .zoom(
            source: .trackpadMagnify,
            scale: boundedScale(exp(delta * magnifySensitivity)),
            anchor: anchor
        )
    }

    private func boundedScale(_ scale: Double) -> Double {
        min(maximumEventScale, max(minimumEventScale, scale))
    }
}

/// Tracks one continuous physical gesture while allowing viewport revisions per event.
public struct PlaneViewportGestureSession: Equatable, Sendable {
    public private(set) var identity: UUID?
    public private(set) var inputKind: PlaneViewportInputKind?
    public private(set) var eventCount = 0

    public init() {}

    public mutating func receive(
        kind: PlaneViewportInputKind,
        phase: PlaneViewportGesturePhase
    ) {
        switch phase {
        case .began:
            identity = UUID()
            inputKind = kind
            eventCount = 1
        case .changed:
            if identity == nil || inputKind != kind {
                identity = UUID()
                inputKind = kind
                eventCount = 0
            }
            eventCount += 1
        case .ended, .cancelled:
            if inputKind == kind {
                eventCount += 1
                identity = nil
                inputKind = nil
            }
        }
    }
}
