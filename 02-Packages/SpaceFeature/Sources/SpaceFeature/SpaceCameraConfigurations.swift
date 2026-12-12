import CanvasCore

/// Stable author-view identity for committed Space camera presentation state.
public enum SpaceCameraViewKey: String, CaseIterable, Codable, Hashable, Sendable {
    case explicitSurface
    case explicitSurfaceComparison
    case parametricCurve
    case parametricSurface
    case implicitSurface
}

/// Committed camera values owned by the Space document host and keyed by author view.
public struct SpaceCameraConfigurationsDocument: Codable, Equatable, Sendable {
    public let explicitSurface: CanvasCameraConfiguration3D?
    public let explicitSurfaceComparison: CanvasCameraConfiguration3D?
    public let parametricCurve: CanvasCameraConfiguration3D?
    public let parametricSurface: CanvasCameraConfiguration3D?
    public let implicitSurface: CanvasCameraConfiguration3D?

    public init(
        explicitSurface: CanvasCameraConfiguration3D? = nil,
        explicitSurfaceComparison: CanvasCameraConfiguration3D? = nil,
        parametricCurve: CanvasCameraConfiguration3D? = nil,
        parametricSurface: CanvasCameraConfiguration3D? = nil,
        implicitSurface: CanvasCameraConfiguration3D? = nil
    ) {
        self.explicitSurface = explicitSurface
        self.explicitSurfaceComparison = explicitSurfaceComparison
        self.parametricCurve = parametricCurve
        self.parametricSurface = parametricSurface
        self.implicitSurface = implicitSurface
    }

    public func configuration(for view: SpaceCameraViewKey) -> CanvasCameraConfiguration3D? {
        switch view {
        case .explicitSurface: explicitSurface
        case .explicitSurfaceComparison: explicitSurfaceComparison
        case .parametricCurve: parametricCurve
        case .parametricSurface: parametricSurface
        case .implicitSurface: implicitSurface
        }
    }

    public func replacing(
        _ configuration: CanvasCameraConfiguration3D?,
        for view: SpaceCameraViewKey
    ) -> Self {
        switch view {
        case .explicitSurface:
            Self(explicitSurface: configuration, explicitSurfaceComparison: explicitSurfaceComparison,
                 parametricCurve: parametricCurve,
                 parametricSurface: parametricSurface, implicitSurface: implicitSurface)
        case .explicitSurfaceComparison:
            Self(explicitSurface: explicitSurface, explicitSurfaceComparison: configuration,
                 parametricCurve: parametricCurve,
                 parametricSurface: parametricSurface, implicitSurface: implicitSurface)
        case .parametricCurve:
            Self(explicitSurface: explicitSurface, explicitSurfaceComparison: explicitSurfaceComparison,
                 parametricCurve: configuration,
                 parametricSurface: parametricSurface, implicitSurface: implicitSurface)
        case .parametricSurface:
            Self(explicitSurface: explicitSurface, explicitSurfaceComparison: explicitSurfaceComparison,
                 parametricCurve: parametricCurve,
                 parametricSurface: configuration, implicitSurface: implicitSurface)
        case .implicitSurface:
            Self(explicitSurface: explicitSurface, explicitSurfaceComparison: explicitSurfaceComparison,
                 parametricCurve: parametricCurve,
                 parametricSurface: parametricSurface, implicitSurface: configuration)
        }
    }
}
