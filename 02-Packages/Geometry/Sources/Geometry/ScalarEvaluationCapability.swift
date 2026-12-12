import MathSemantics

/// Bounded scalar observation supplied by a composition-layer numerical implementation.
public enum GeometryScalarObservation: Equatable, Sendable {
    case value(Double)
    case undefined
    case unsupported
    case numericalFailure
    case budgetExceeded
}

/// Geometry's narrow scalar port. Geometry does not depend on a numerical engine package.
public protocol GeometryScalarEvaluationCapability: Sendable {
    func evaluate(_ expression: Expr, bindings: [Symbol: Double]) -> GeometryScalarObservation
}

/// A numerical circle preview derived from representatives. It carries no classification proof.
public struct ApproximateCirclePreview: Equatable, Sendable {
    public let centerX: Double
    public let centerY: Double
    public let radius: Double

    public init(centerX: Double, centerY: Double, radius: Double) throws {
        guard centerX.isFinite, centerY.isFinite, radius.isFinite, radius > 0 else {
            throw ApproximateCirclePreviewError.invalidRepresentative
        }
        self.centerX = centerX
        self.centerY = centerY
        self.radius = radius
    }
}

public enum ApproximateCirclePreviewError: Error, Equatable, Sendable {
    case invalidRepresentative
}
