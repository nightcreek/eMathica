import DocumentModel
import DocumentRuntime
import Foundation
import Geometry
import GeometryPersistence
import MathSemantics

public enum PlaneApproximateCoordinateInputError: Error, Equatable, Sendable {
    case invalidRepresentative
    case invalidAbsoluteErrorBound
}

/// Converts the Plane numeric editor's representative and optional absolute error bound.
/// An empty bound is preserved as unknown; it never means zero error.
public enum PlaneApproximateCoordinateInput {
    public static func parse(
        representative text: String,
        absoluteErrorBound boundText: String,
        localSymbolSlot: UUID = UUID()
    ) throws -> ApproximatePlanarCoordinate {
        guard let representative = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              representative.isFinite else {
            throw PlaneApproximateCoordinateInputError.invalidRepresentative
        }

        let trimmedBound = boundText.trimmingCharacters(in: .whitespacesAndNewlines)
        let uncertainty: ApproximateCoordinateUncertainty
        if trimmedBound.isEmpty {
            uncertainty = .unknown
        } else {
            guard let bound = Double(trimmedBound), bound.isFinite, bound >= 0 else {
                throw PlaneApproximateCoordinateInputError.invalidAbsoluteErrorBound
            }
            uncertainty = .absoluteBound(bound)
        }
        return try ApproximatePlanarCoordinate(
            representative: representative,
            uncertainty: uncertainty,
            source: .numericEditor,
            localSymbolSlot: localSymbolSlot
        )
    }
}

/// Host-allocated identities and typed coordinates for the first Plane circle construction.
/// Screen coordinates are deliberately not accepted by this API.
public struct PlaneCenterThroughCircleRequest: Sendable {
    public let centerPointID: EntityID
    public let throughPointID: EntityID
    public let circleID: EntityID
    public let center: GeometryPointDefinition
    public let through: GeometryPointDefinition

    public init(
        centerPointID: EntityID,
        throughPointID: EntityID,
        circleID: EntityID,
        center: FreePointDefinition,
        through: FreePointDefinition
    ) {
        self.init(centerPointID: centerPointID, throughPointID: throughPointID, circleID: circleID,
                  center: .exact(center), through: .exact(through))
    }

    public init(
        centerPointID: EntityID,
        throughPointID: EntityID,
        circleID: EntityID,
        center: ApproximateFreePointDefinition,
        through: ApproximateFreePointDefinition
    ) {
        self.init(centerPointID: centerPointID, throughPointID: throughPointID, circleID: circleID,
                  center: .approximate(center), through: .approximate(through))
    }

    public init(
        centerPointID: EntityID,
        throughPointID: EntityID,
        circleID: EntityID,
        center: GeometryPointDefinition,
        through: GeometryPointDefinition
    ) {
        self.centerPointID = centerPointID
        self.throughPointID = throughPointID
        self.circleID = circleID
        self.center = center
        self.through = through
    }
}

/// Plane use-case adapter from a center/through construction to Geometry's admitted transaction.
public enum PlaneGeometryAuthoring {
    static func centerThroughCircleObjects(for request: PlaneCenterThroughCircleRequest) -> (
        points: [GeometryPoint<EntityID>],
        circles: [GeometryCircle<EntityID>]
    ) {
        let center = GeometryPoint(
            id: request.centerPointID,
            label: "A",
            definition: request.center
        )
        let through = GeometryPoint(
            id: request.throughPointID,
            label: "B",
            definition: request.through
        )
        let circle = GeometryCircle(
            id: request.circleID,
            label: "C",
            definition: CircleThroughPointsDefinition(
                center: PointReference(request.centerPointID),
                through: PointReference(request.throughPointID)
            )
        )
        return ([center, through], [circle])
    }

    @discardableResult
    public static func createCenterThroughCircle(
        _ request: PlaneCenterThroughCircleRequest,
        in session: inout GeometryAdmissionSession,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<GeometryAdmissionContent> {
        let objects = centerThroughCircleObjects(for: request)
        return try session.addObjects(
            points: objects.points,
            circles: objects.circles,
            basedOn: expectedRevision
        )
    }
}
