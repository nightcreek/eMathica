import CanvasCore
import DocumentModel
import DocumentRuntime
import Foundation
import Geometry

public enum PlaneGeometryDocumentError: Error, Equatable, Sendable {
    case expectedTwoViews
    case viewIdentityChanged(UUID)
    case duplicateDisplayInstance(UUID)
    case displayInstancesDoNotMatchContent
    case viewRevisionOverflow(UUID)
}

/// One committed Plane geometry value and its two independent Canvas view bindings.
public struct PlaneGeometryDocumentContent: Equatable, Sendable {
    public let geometry: GeometryContent<EntityID>
    public let views: [PlaneGeometryCanvasViewRequest]

    public init(
        geometry: GeometryContent<EntityID>,
        views: [PlaneGeometryCanvasViewRequest]
    ) throws {
        guard views.count == 2 else { throw PlaneGeometryDocumentError.expectedTwoViews }
        guard views[0].viewConfigurationBasis.viewIdentity != views[1].viewConfigurationBasis.viewIdentity else {
            throw PlaneGeometryCanvasProjectionError.viewsShareIdentity(views[0].viewConfigurationBasis.viewIdentity)
        }
        try Self.validate(view: views[0], against: geometry)
        try Self.validate(view: views[1], against: geometry)

        let firstInstances = Set(views[0].pointDisplayInstances.values)
            .union(views[0].circleDisplayInstances.values)
        let secondInstances = Set(views[1].pointDisplayInstances.values)
            .union(views[1].circleDisplayInstances.values)
        if let repeated = firstInstances.intersection(secondInstances).first {
            throw PlaneGeometryDocumentError.duplicateDisplayInstance(repeated)
        }

        self.geometry = geometry
        self.views = views
    }

    private static func validate(
        view: PlaneGeometryCanvasViewRequest,
        against geometry: GeometryContent<EntityID>
    ) throws {
        guard Set(view.pointDisplayInstances.keys).isSubset(of: Set(geometry.points.map(\.id))),
              Set(view.circleDisplayInstances.keys).isSubset(of: Set(geometry.circles.map(\.id))) else {
            throw PlaneGeometryDocumentError.displayInstancesDoNotMatchContent
        }
        let allInstances = Array(view.pointDisplayInstances.values) + Array(view.circleDisplayInstances.values)
        guard Set(allInstances).count == allInstances.count else {
            var seen = Set<UUID>()
            let repeated = allInstances.first { !seen.insert($0).inserted }!
            throw PlaneGeometryDocumentError.duplicateDisplayInstance(repeated)
        }
    }
}

/// Owns Plane's Geometry content and both view bindings in one Document history.
public struct PlaneGeometryDocumentSession: Sendable {
    public private(set) var history: DocumentHistory<PlaneGeometryDocumentContent>

    public var current: DocumentSnapshot<PlaneGeometryDocumentContent> { history.current }
    public var canUndo: Bool { history.canUndo }
    public var canRedo: Bool { history.canRedo }

    public init(
        documentID: DocumentID = DocumentID(),
        firstView: PlaneGeometryCanvasViewRequest,
        secondView: PlaneGeometryCanvasViewRequest
    ) throws {
        let geometry = try GeometryContent<EntityID>(points: [], circles: [])
        let content = try PlaneGeometryDocumentContent(geometry: geometry, views: [firstView, secondView])
        history = DocumentHistory(content: content, documentID: documentID)
    }

    /// Installs a validated archive candidate as a fresh live history runtime.
    public init(restoring snapshot: DocumentSnapshot<PlaneGeometryDocumentContent>) {
        history = DocumentHistory(restoring: snapshot)
    }

    /// Commits A, B, C and all six view-local display identities in one history revision.
    @discardableResult
    public mutating func createCenterThroughCircle(
        _ request: PlaneCenterThroughCircleRequest,
        firstView: PlaneGeometryCanvasViewRequest,
        secondView: PlaneGeometryCanvasViewRequest,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        let existingViews = history.current.content.views
        guard existingViews[0].viewConfigurationBasis.viewIdentity == firstView.viewConfigurationBasis.viewIdentity else {
            throw PlaneGeometryDocumentError.viewIdentityChanged(existingViews[0].viewConfigurationBasis.viewIdentity)
        }
        guard existingViews[1].viewConfigurationBasis.viewIdentity == secondView.viewConfigurationBasis.viewIdentity else {
            throw PlaneGeometryDocumentError.viewIdentityChanged(existingViews[1].viewConfigurationBasis.viewIdentity)
        }

        let objects = PlaneGeometryAuthoring.centerThroughCircleObjects(for: request)
        let geometry = try history.current.content.geometry.adding(
            points: objects.points,
            circles: objects.circles
        )
        let candidate = try PlaneGeometryDocumentContent(
            geometry: geometry,
            views: [firstView, secondView]
        )
        var nextHistory = history
        let committed = try nextHistory.commit(candidate, basedOn: expectedRevision)
        history = nextHistory
        return committed
    }

    /// Commits view-only camera or display-instance configuration without changing Geometry content.
    @discardableResult
    public mutating func updateViews(
        firstView: PlaneGeometryCanvasViewRequest,
        secondView: PlaneGeometryCanvasViewRequest,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        let current = history.current
        guard current.content.views[0].viewConfigurationBasis.viewIdentity == firstView.viewConfigurationBasis.viewIdentity else {
            throw PlaneGeometryDocumentError.viewIdentityChanged(current.content.views[0].viewConfigurationBasis.viewIdentity)
        }
        guard current.content.views[1].viewConfigurationBasis.viewIdentity == secondView.viewConfigurationBasis.viewIdentity else {
            throw PlaneGeometryDocumentError.viewIdentityChanged(current.content.views[1].viewConfigurationBasis.viewIdentity)
        }
        let candidate = try PlaneGeometryDocumentContent(
            geometry: current.content.geometry,
            views: [firstView, secondView]
        )
        guard candidate != current.content else { return current }
        var nextHistory = history
        let committed = try nextHistory.commit(candidate, basedOn: expectedRevision)
        history = nextHistory
        return committed
    }

    /// Commits one point-coordinate edit while retaining its Entity identity and all view bindings.
    @discardableResult
    public mutating func updatePoint(
        _ id: EntityID,
        definition: FreePointDefinition,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        try updatePoint(id, definition: .exact(definition), basedOn: expectedRevision)
    }

    @discardableResult
    public mutating func updatePoint(
        _ id: EntityID,
        definition: ApproximateFreePointDefinition,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        try updatePoint(id, definition: .approximate(definition), basedOn: expectedRevision)
    }

    @discardableResult
    public mutating func updatePoint(
        _ id: EntityID,
        definition: GeometryPointDefinition,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        let current = history.current
        let geometry = try current.content.geometry.updatingPoint(id, definition: definition)
        let candidate = try PlaneGeometryDocumentContent(geometry: geometry, views: current.content.views)
        guard candidate != current.content else { return current }
        var nextHistory = history
        let committed = try nextHistory.commit(candidate, basedOn: expectedRevision)
        history = nextHistory
        return committed
    }

    /// Removes a point and its two view-local display bindings in one revision.
    /// Dependent Geometry definitions remain intact and resolve as missing references.
    @discardableResult
    public mutating func removePoint(
        _ id: EntityID,
        firstView: PlaneGeometryCanvasViewRequest,
        secondView: PlaneGeometryCanvasViewRequest,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        let current = history.current
        let geometry = try current.content.geometry.removingPoint(id)
        let candidate = try PlaneGeometryDocumentContent(
            geometry: geometry,
            views: [firstView, secondView]
        )
        var nextHistory = history
        let committed = try nextHistory.commit(candidate, basedOn: expectedRevision)
        history = nextHistory
        return committed
    }

    /// Removes a circle definition while retaining its referenced points and their view identities.
    @discardableResult
    public mutating func removeCircle(
        _ id: EntityID,
        firstView: PlaneGeometryCanvasViewRequest,
        secondView: PlaneGeometryCanvasViewRequest,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        let current = history.current
        let geometry = try current.content.geometry.removingCircle(id)
        let candidate = try PlaneGeometryDocumentContent(
            geometry: geometry,
            views: [firstView, secondView]
        )
        var nextHistory = history
        let committed = try nextHistory.commit(candidate, basedOn: expectedRevision)
        history = nextHistory
        return committed
    }

    /// Removes one circle and only the existing point objects that no remaining circle references.
    @discardableResult
    public mutating func removeCircleAndUnsharedPoints(
        _ id: EntityID,
        firstView: PlaneGeometryCanvasViewRequest,
        secondView: PlaneGeometryCanvasViewRequest,
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        let current = history.current
        guard let circle = current.content.geometry.circles.first(where: { $0.id == id }) else {
            throw GeometryContentError<EntityID>.missingObject(id)
        }
        let remainingReferences = current.content.geometry.circles
            .filter { $0.id != id }
            .reduce(into: Set<EntityID>()) { references, circle in
                references.insert(circle.definition.center.key)
                references.insert(circle.definition.through.key)
            }
        let existingPointIDs = Set(current.content.geometry.points.map(\.id))
        let candidatePointIDs = Set([circle.definition.center.key, circle.definition.through.key])
            .intersection(existingPointIDs)
            .subtracting(remainingReferences)

        var geometry = try current.content.geometry.removingCircle(id)
        for pointID in candidatePointIDs {
            geometry = try geometry.removingPoint(pointID)
        }
        let candidate = try PlaneGeometryDocumentContent(
            geometry: geometry,
            views: [firstView, secondView]
        )
        var nextHistory = history
        let committed = try nextHistory.commit(candidate, basedOn: expectedRevision)
        history = nextHistory
        return committed
    }

    @discardableResult
    public mutating func undo(
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        try history.undo(basedOn: expectedRevision)
    }

    @discardableResult
    public mutating func redo(
        basedOn expectedRevision: DocumentRevision
    ) throws -> DocumentSnapshot<PlaneGeometryDocumentContent> {
        try history.redo(basedOn: expectedRevision)
    }

    public func captureForPublication(
        to destination: SaveDestinationIdentity
    ) -> DocumentSaveCapture<PlaneGeometryDocumentContent> {
        history.captureCommittedForSave(to: destination)
    }

    @discardableResult
    public mutating func acknowledgePublication(
        _ capture: DocumentSaveCapture<PlaneGeometryDocumentContent>,
        receipt: DocumentSavePublicationReceipt
    ) throws -> SaveAcknowledgement {
        try history.acknowledgeSave(capture, receipt: receipt)
    }
}
