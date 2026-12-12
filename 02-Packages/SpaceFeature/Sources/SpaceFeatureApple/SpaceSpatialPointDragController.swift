import AppKit
import DocumentModel
import Geometry
import SceneKit
import SpaceFeature

@MainActor
final class SpaceSpatialPointDragController {
    private struct Failure: Error {
        let message: String
    }

    private struct ActiveDrag {
        let id: UUID
        let originalPosition: SCNVector3
        let constraint: SpatialPointMoveConstraint
        let constraintPlane: SpatialPlane3D
        let xyScale: Double
        let zScale: Double
        let documentRevision: DocumentRevision
        var hasMoved = false
    }

    private var activeDrag: ActiveDrag?
    private weak var overlay: SpaceSpatialPointSceneOverlay?
    private var constraint: SpatialPointMoveConstraint?
    private var xyScale = 1.0
    private var zScale = 1.0
    private var documentRevision = DocumentRevision.initial
    private var onCommit: ((UUID, SpatialPoint3D, SpatialPoint3DErrorRadius?, SpatialPointMoveConstraint, DocumentRevision) -> Bool)?
    private var onFailure: ((String) -> Void)?

    func connect(
        to view: SpaceControlledSceneView,
        overlay: SpaceSpatialPointSceneOverlay,
        constraint: SpatialPointMoveConstraint?,
        enabled: Bool,
        xyScale: Double,
        zScale: Double,
        documentRevision: DocumentRevision,
        onCommit: @escaping (UUID, SpatialPoint3D, SpatialPoint3DErrorRadius?, SpatialPointMoveConstraint, DocumentRevision) -> Bool,
        onFailure: @escaping (String) -> Void
    ) {
        self.overlay = overlay
        self.constraint = constraint
        self.xyScale = xyScale
        self.zScale = zScale
        self.documentRevision = documentRevision
        self.onCommit = onCommit
        self.onFailure = onFailure
        view.spatialPointMoveModeEnabled = enabled && constraint != nil
        view.onSpatialPointDrag = { [weak self] sceneView, phase, location in
            self?.handle(sceneView, phase: phase, location: location) ?? false
        }
        if !view.spatialPointMoveModeEnabled { restoreActiveDrag() }
    }

    private func handle(
        _ view: SpaceControlledSceneView,
        phase: SpaceSpatialPointDragPhase,
        location: NSPoint
    ) -> Bool {
        switch phase {
        case .began:
            guard let overlay,
                  let hit = view.hitTest(location, options: [.searchMode: SCNHitTestSearchMode.all.rawValue])
                    .first(where: { overlay.pointID(for: $0.node) != nil }),
                  let id = overlay.pointID(for: hit.node),
                  let node = overlay.node(for: id) else {
                onFailure?("drag directly from a shared point marker.")
                return false
            }
            guard let constraint,
                  let anchor = SpatialPoint3D(
                    x: Double(node.position.x),
                    y: Double(node.position.y),
                    z: Double(node.position.z)
                  ),
                  let constraintPlane = SpaceSpatialPointDragConstraintPlane.make(
                    through: anchor,
                    constraint: constraint
                  ) else {
                onFailure?("choose an XY, XZ, or YZ constraint plane first.")
                return false
            }
            activeDrag = ActiveDrag(
                id: id,
                originalPosition: node.position,
                constraint: constraint,
                constraintPlane: constraintPlane,
                xyScale: xyScale,
                zScale: zScale,
                documentRevision: documentRevision
            )
            return true

        case .changed:
            guard var drag = activeDrag else { return false }
            drag.hasMoved = true
            activeDrag = drag
            guard case .success(let intersection) = intersection(at: location, in: view, drag: drag) else {
                overlay?.node(for: drag.id)?.position = drag.originalPosition
                return true
            }
            overlay?.node(for: drag.id)?.position = intersection.scenePoint
            return true

        case .ended:
            guard let drag = activeDrag else { return false }
            defer { activeDrag = nil }
            guard drag.hasMoved else {
                overlay?.node(for: drag.id)?.position = drag.originalPosition
                return true
            }
            switch intersection(at: location, in: view, drag: drag) {
            case .success(let hit):
                if onCommit?(drag.id, hit.mathPoint, hit.mathErrorRadius, drag.constraint, drag.documentRevision) != true {
                    overlay?.node(for: drag.id)?.position = drag.originalPosition
                }
            case .failure(let failure):
                onFailure?(failure.message)
                overlay?.node(for: drag.id)?.position = drag.originalPosition
            }
            return true
        }
    }

    private func intersection(
        at location: NSPoint,
        in view: SpaceControlledSceneView,
        drag: ActiveDrag
    ) -> Result<(scenePoint: SCNVector3, mathPoint: SpatialPoint3D, mathErrorRadius: SpatialPoint3DErrorRadius?), Failure> {
        guard drag.xyScale.isFinite, drag.xyScale > 0, drag.zScale.isFinite, drag.zScale > 0 else {
            return .failure(Failure(message: "the selected spatial constraint is unavailable."))
        }
        let screenX = Float(location.x)
        let screenY = Float(location.y)
        guard screenX.isFinite, screenY.isFinite else {
            return .failure(Failure(message: "the pointer could not be mapped to a spatial ray."))
        }
        let near = view.unprojectPoint(SCNVector3(screenX, screenY, 0))
        let far = view.unprojectPoint(SCNVector3(screenX, screenY, 1))
        guard let ray = SpaceSpatialPointDragRayBuilder.make(near: near, far: far) else {
            return .failure(Failure(message: "the pointer could not be mapped to a spatial ray."))
        }
        let intersection: SpatialRayPlaneIntersection
        switch SpatialInteractionSolver.intersect(ray: ray, plane: drag.constraintPlane) {
        case .success(let hit):
            guard SpaceSpatialPointDragPolicy.accepts(incidence: hit.incidence) else {
                return .failure(Failure(
                    message: SpaceSpatialPointDragPolicy.rejectionMessage
                ))
            }
            intersection = hit
        case .failure(.parallel): return .failure(Failure(message: "the pointer ray is parallel to the selected plane."))
        case .failure(.containedInPlane):
            return .failure(Failure(message: "the pointer ray lies within the selected plane, so there is no unique hit."))
        case .failure(.behindRay): return .failure(Failure(message: "the selected plane lies behind the pointer ray."))
        case .failure(.nonFiniteResult):
            return .failure(Failure(message: "the pointer intersection is outside the finite display range."))
        }
        let world = intersection.point
        guard let mathPoint = SpatialPoint3D(
            x: world.x / drag.xyScale,
            y: world.z / drag.xyScale,
            z: world.y / drag.zScale
        ) else {
            return .failure(Failure(message: "the pointer intersection is outside the finite display range."))
        }
        let scenePoint = SCNVector3(Float(world.x), Float(world.y), Float(world.z))
        guard [mathPoint.x, mathPoint.y, mathPoint.z, scenePoint.x, scenePoint.y, scenePoint.z].allSatisfy(\.isFinite) else {
            return .failure(Failure(message: "the pointer intersection is outside the finite display range."))
        }
        let mathErrorRadius: SpatialPoint3DErrorRadius?
        if let radius = intersection.arithmeticErrorBound?.point,
           let x = SpaceSpatialPointDragPolicy.mappedRadius(radius.x, center: world.x, scale: drag.xyScale),
           let y = SpaceSpatialPointDragPolicy.mappedRadius(radius.z, center: world.z, scale: drag.xyScale),
           let z = SpaceSpatialPointDragPolicy.mappedRadius(radius.y, center: world.y, scale: drag.zScale) {
            mathErrorRadius = SpatialPoint3DErrorRadius(x: x, y: y, z: z)
        } else {
            mathErrorRadius = nil
        }
        return .success((scenePoint, mathPoint, mathErrorRadius))
    }

    private func restoreActiveDrag() {
        guard let activeDrag else { return }
        overlay?.node(for: activeDrag.id)?.position = activeDrag.originalPosition
        self.activeDrag = nil
    }
}
