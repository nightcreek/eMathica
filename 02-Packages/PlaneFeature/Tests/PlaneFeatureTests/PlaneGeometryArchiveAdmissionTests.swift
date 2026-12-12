import CanvasCore
import DocumentModel
import Foundation
import Geometry
import GeometryPersistence
import MathSemantics
import Persistence
import Testing
@testable import PlaneFeature

private func admissionEntity(_ suffix: UInt8) -> EntityID {
    EntityID(rawValue: UUID(uuidString: String(format: "50000000-0000-4000-8000-%012X", suffix))!)
}

private func admissionExact(_ value: Int64) throws -> ExactNumber {
    try ExactNumber(numerator: value)
}

private func admissionView(
    identity: UUID,
    revision: UInt64,
    pointIDs: [EntityID] = [],
    circleIDs: [EntityID] = [],
    display: (EntityID) -> UUID = { _ in UUID() }
) throws -> PlaneGeometryCanvasViewRequest {
    PlaneGeometryCanvasViewRequest(
        viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: identity, revision: revision),
        viewport: CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: -5, upperBound: 5),
            yRange: try CanvasRange(lowerBound: -5, upperBound: 5),
            size: try CanvasSize(width: 320, height: 240)
        ),
        pointDisplayInstances: Dictionary(uniqueKeysWithValues: pointIDs.map { ($0, display($0)) }),
        circleDisplayInstances: Dictionary(uniqueKeysWithValues: circleIDs.map { ($0, display($0)) })
    )
}

private func admissionArchive(
    relationship: GeometryAdmissionRecord.Relationship = .completeIndependent,
    additionalRequiredPartitions: [String] = [],
    extraPartitions: [DocumentPartitionPayload] = []
) throws -> DocumentSnapshot<[DocumentPartitionPayload]> {
    let documentID = DocumentID()
    let geometry = try GeometryContent<EntityID>(points: [], circles: [])
    let first = try admissionView(identity: UUID(), revision: 0)
    let second = try admissionView(identity: UUID(), revision: 0)
    let content = try PlaneGeometryDocumentContent(geometry: geometry, views: [first, second])
    let initial = DocumentSnapshot(documentID: documentID, revision: .initial, content: content)
    let domainPartitions = try PlaneGeometryDocumentArchiveCodec.encode(initial)
    let manifest = try GeometryArchiveAdmission.makeManifestPayload(GeometryAdmissionRecord(
        requiredPartitionIdentifiers: [
            GeometryPartitionCodec.identifier,
            PlaneGeometryDocumentArchiveCodec.viewsPartitionIdentifier,
        ] + additionalRequiredPartitions,
        relationship: relationship,
        requiredResourceIdentifiers: [],
        resourceManifestComplete: true
    ))
    return DocumentSnapshot(documentID: documentID, revision: .initial,
                            content: domainPartitions + [manifest] + extraPartitions)
}

@Suite("Plane Geometry archive admission")
struct PlaneGeometryArchiveAdmissionTests {
    @Test func circleDeletionPreservesPointsViewsAndArchiveHistory() throws {
        var session = try PlaneGeometryDocumentArchiveAdmission.open(admissionArchive()).installEditable()
        let a = admissionEntity(71)
        let b = admissionEntity(72)
        let c = admissionEntity(73)
        let initialViews = session.current.content.views
        let createdViews = (
            try admissionView(identity: initialViews[0].viewConfigurationBasis.viewIdentity,
                              revision: 1, pointIDs: [a, b], circleIDs: [c]),
            try admissionView(identity: initialViews[1].viewConfigurationBasis.viewIdentity,
                              revision: 1, pointIDs: [a, b], circleIDs: [c])
        )
        let created = try session.createCenterThroughCircle(
            PlaneCenterThroughCircleRequest(
                centerPointID: a, throughPointID: b, circleID: c,
                center: FreePointDefinition(x: try admissionExact(0), y: try admissionExact(0)),
                through: FreePointDefinition(x: try admissionExact(3), y: try admissionExact(4))
            ),
            firstView: createdViews.0,
            secondView: createdViews.1,
            basedOn: session.current.revision
        )
        let viewsWithoutCircle = (
            try admissionView(identity: created.content.views[0].viewConfigurationBasis.viewIdentity,
                              revision: 2, pointIDs: [a, b]),
            try admissionView(identity: created.content.views[1].viewConfigurationBasis.viewIdentity,
                              revision: 2, pointIDs: [a, b])
        )
        let deleted = try session.removeCircle(
            c,
            firstView: viewsWithoutCircle.0,
            secondView: viewsWithoutCircle.1,
            basedOn: created.revision
        )
        let published = try session.validateArchiveSnapshotForPublication()
        let reopened = try PlaneGeometryDocumentArchiveAdmission.open(published).installEditable()

        #expect(deleted.content.geometry.points.map(\.id) == [a, b])
        #expect(deleted.content.geometry.circles.isEmpty)
        #expect(deleted.content.views.allSatisfy { Set($0.pointDisplayInstances.keys) == [a, b] })
        #expect(deleted.content.views.allSatisfy { $0.circleDisplayInstances.isEmpty })
        #expect(reopened.current.content == deleted.content)
        guard case let .referencesGeometryEntities(references) = session.manifest.relationship else {
            Issue.record("The archive manifest must retain the point display identities after circle deletion.")
            return
        }
        #expect(Set(references) == [a.rawValue, b.rawValue])

        let undone = try session.undo(basedOn: deleted.revision)
        #expect(undone.content.geometry.circles.map(\.id) == [c])
        #expect(undone.content.views.allSatisfy { $0.circleDisplayInstances[c] != nil })
        let redone = try session.redo(basedOn: undone.revision)
        #expect(redone.content.geometry.points.map(\.id) == [a, b])
        #expect(redone.content.geometry.circles.isEmpty)
    }

    @Test func deletingCircleConstructionRemovesUnsharedPointsFromAdmittedArchive() throws {
        var session = try PlaneGeometryDocumentArchiveAdmission.open(admissionArchive()).installEditable()
        let a = admissionEntity(91)
        let b = admissionEntity(92)
        let c = admissionEntity(93)
        let initialViews = session.current.content.views
        let createdViews = (
            try admissionView(identity: initialViews[0].viewConfigurationBasis.viewIdentity,
                              revision: 1, pointIDs: [a, b], circleIDs: [c]),
            try admissionView(identity: initialViews[1].viewConfigurationBasis.viewIdentity,
                              revision: 1, pointIDs: [a, b], circleIDs: [c])
        )
        let created = try session.createCenterThroughCircle(
            PlaneCenterThroughCircleRequest(
                centerPointID: a, throughPointID: b, circleID: c,
                center: FreePointDefinition(x: try admissionExact(0), y: try admissionExact(0)),
                through: FreePointDefinition(x: try admissionExact(3), y: try admissionExact(4))
            ),
            firstView: createdViews.0,
            secondView: createdViews.1,
            basedOn: .initial
        )
        let removedViews = (
            try admissionView(identity: created.content.views[0].viewConfigurationBasis.viewIdentity,
                              revision: 2),
            try admissionView(identity: created.content.views[1].viewConfigurationBasis.viewIdentity,
                              revision: 2)
        )

        let removed = try session.removeCircleAndUnsharedPoints(
            c,
            firstView: removedViews.0,
            secondView: removedViews.1,
            basedOn: created.revision
        )
        let published = try session.validateArchiveSnapshotForPublication()
        let reopened = try PlaneGeometryDocumentArchiveAdmission.open(published).installEditable()

        #expect(removed.content.geometry.points.isEmpty)
        #expect(removed.content.geometry.circles.isEmpty)
        #expect(removed.content.views.allSatisfy {
            $0.pointDisplayInstances.isEmpty && $0.circleDisplayInstances.isEmpty
        })
        #expect(reopened.current.content == removed.content)
        #expect(session.manifest.relationship == .completeIndependent)

        let undone = try session.undo(basedOn: removed.revision)
        #expect(undone.content.geometry.points.map(\.id) == [a, b])
        #expect(undone.content.geometry.circles.map(\.id) == [c])
        let redone = try session.redo(basedOn: undone.revision)
        #expect(redone.content == removed.content)
    }

    @Test func multipleCircleConstructionsShareOneHistoryAndArchiveAdmission() throws {
        var session = try PlaneGeometryDocumentArchiveAdmission.open(admissionArchive()).installEditable()
        let a1 = admissionEntity(61)
        let b1 = admissionEntity(62)
        let c1 = admissionEntity(63)
        let a2 = admissionEntity(64)
        let b2 = admissionEntity(65)
        let c2 = admissionEntity(66)

        func views(
            basedOn current: [PlaneGeometryCanvasViewRequest],
            revisionIncrement: UInt64,
            points: [EntityID],
            circles: [EntityID]
        ) throws -> (PlaneGeometryCanvasViewRequest, PlaneGeometryCanvasViewRequest) {
            let firstRevision = current[0].viewConfigurationBasis.revision + revisionIncrement
            let secondRevision = current[1].viewConfigurationBasis.revision + revisionIncrement
            return (
                try admissionView(identity: current[0].viewConfigurationBasis.viewIdentity,
                                  revision: firstRevision, pointIDs: points, circleIDs: circles),
                try admissionView(identity: current[1].viewConfigurationBasis.viewIdentity,
                                  revision: secondRevision, pointIDs: points, circleIDs: circles)
            )
        }

        let firstViews = try views(basedOn: session.current.content.views, revisionIncrement: 1,
                                   points: [a1, b1], circles: [c1])
        let firstConstruction = try session.createCenterThroughCircle(
            PlaneCenterThroughCircleRequest(
                centerPointID: a1, throughPointID: b1, circleID: c1,
                center: FreePointDefinition(x: try admissionExact(0), y: try admissionExact(0)),
                through: FreePointDefinition(x: try admissionExact(3), y: try admissionExact(4))
            ),
            firstView: firstViews.0, secondView: firstViews.1, basedOn: session.current.revision
        )
        let allPoints = [a1, b1, a2, b2]
        let allCircles = [c1, c2]
        let secondViews = try views(basedOn: firstConstruction.content.views, revisionIncrement: 1,
                                    points: allPoints, circles: allCircles)
        let secondConstruction = try session.createCenterThroughCircle(
            PlaneCenterThroughCircleRequest(
                centerPointID: a2, throughPointID: b2, circleID: c2,
                center: FreePointDefinition(x: try admissionExact(1), y: try admissionExact(1)),
                through: FreePointDefinition(x: try admissionExact(4), y: try admissionExact(5))
            ),
            firstView: secondViews.0, secondView: secondViews.1,
            basedOn: firstConstruction.revision
        )
        let published = try session.validateArchiveSnapshotForPublication()
        let reopened = try PlaneGeometryDocumentArchiveAdmission.open(published).installEditable()

        #expect(secondConstruction.content.geometry.points.map(\.id) == allPoints)
        #expect(secondConstruction.content.geometry.circles.map(\.id) == allCircles)
        #expect(secondConstruction.content.views.allSatisfy { $0.pointDisplayInstances.count == 4 })
        #expect(secondConstruction.content.views.allSatisfy { $0.circleDisplayInstances.count == 2 })
        guard case let .referencesGeometryEntities(references) = session.manifest.relationship else {
            Issue.record("The archive manifest must retain references for every construction.")
            return
        }
        #expect(Set(references) == Set(allPoints.map(\.rawValue) + allCircles.map(\.rawValue)))
        #expect(reopened.current.content == secondConstruction.content)

        let undone = try session.undo(basedOn: secondConstruction.revision)
        #expect(undone.content.geometry.points.map(\.id) == [a1, b1])
        #expect(undone.content.geometry.circles.map(\.id) == [c1])
        #expect(undone.content.views.allSatisfy { $0.pointDisplayInstances.count == 2 })
        let redone = try session.redo(basedOn: undone.revision)
        #expect(redone.content == secondConstruction.content)
    }

    @Test func viewLocalCircleInstanceRemovalKeepsGeometryInAdmittedArchive() throws {
        var session = try PlaneGeometryDocumentArchiveAdmission.open(admissionArchive()).installEditable()
        let a = admissionEntity(51)
        let b = admissionEntity(52)
        let c = admissionEntity(53)
        let baseViews = session.current.content.views
        let first = try admissionView(identity: baseViews[0].viewConfigurationBasis.viewIdentity,
                                      revision: 1, pointIDs: [a, b], circleIDs: [c])
        let second = try admissionView(identity: baseViews[1].viewConfigurationBasis.viewIdentity,
                                       revision: 1, pointIDs: [a, b], circleIDs: [c])
        let created = try session.createCenterThroughCircle(
            PlaneCenterThroughCircleRequest(
                centerPointID: a, throughPointID: b, circleID: c,
                center: FreePointDefinition(x: try admissionExact(0), y: try admissionExact(0)),
                through: FreePointDefinition(x: try admissionExact(3), y: try admissionExact(4))
            ),
            firstView: first, secondView: second, basedOn: session.current.revision
        )
        let hiddenFirst = try admissionView(
            identity: first.viewConfigurationBasis.viewIdentity,
            revision: first.viewConfigurationBasis.revision + 1,
            pointIDs: [a, b], circleIDs: []
        )
        let hidden = try session.updateViews(
            firstView: hiddenFirst, secondView: second, basedOn: created.revision
        )
        let archive = try session.validateArchiveSnapshotForPublication()
        let reopened = try PlaneGeometryDocumentArchiveAdmission.open(archive).installEditable()

        #expect(hidden.content.geometry.circles.map(\.id) == [c])
        #expect(hidden.content.views[0].circleDisplayInstances.isEmpty)
        #expect(hidden.content.views[1].circleDisplayInstances[c] != nil)
        #expect(reopened.current.content.geometry.circles.map(\.id) == [c])
        #expect(reopened.current.content.views[0].circleDisplayInstances.isEmpty)
        #expect(reopened.current.content.views[1].circleDisplayInstances[c] != nil)
        #expect(!reopened.canUndo)

        let undone = try session.undo(basedOn: hidden.revision)
        #expect(undone.content.geometry.circles.map(\.id) == [c])
        #expect(undone.content.views[0].circleDisplayInstances[c] != nil)
    }

    @Test func creationUpdatesGeometryViewsAndAdmissionManifestInOneRevision() throws {
        let snapshot = try admissionArchive()
        let candidate = try PlaneGeometryDocumentArchiveAdmission.open(snapshot)
        var session = try candidate.installEditable()
        #expect(!session.canUndo)
        let a = admissionEntity(1)
        let b = admissionEntity(2)
        let c = admissionEntity(3)
        let firstViewID = session.current.content.views[0].viewConfigurationBasis.viewIdentity
        let secondViewID = session.current.content.views[1].viewConfigurationBasis.viewIdentity
        let first = try admissionView(identity: firstViewID, revision: 1,
                                      pointIDs: [a, b], circleIDs: [c])
        let second = try admissionView(identity: secondViewID, revision: 3,
                                       pointIDs: [a, b], circleIDs: [c])
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: a,
            throughPointID: b,
            circleID: c,
            center: FreePointDefinition(x: try admissionExact(0), y: try admissionExact(0)),
            through: FreePointDefinition(x: try admissionExact(3), y: try admissionExact(4))
        )

        let committed = try session.createCenterThroughCircle(
            request, firstView: first, secondView: second, basedOn: .initial
        )
        let admitted = try session.validateArchiveSnapshotForPublication()

        #expect(committed.revision.rawValue == 1)
        #expect(admitted.revision == committed.revision)
        #expect(admitted.content.count == 3)
        #expect(session.admission.editEligibility == .eligible)
        #expect(session.admission.fullResaveEligibility == .eligible)
        #expect(session.canUndo)
        #expect(session.manifest.requiredPartitionIdentifiers.contains(PlaneGeometryDocumentArchiveCodec.viewsPartitionIdentifier))
        guard case let .referencesGeometryEntities(references) = session.manifest.relationship else {
            Issue.record("The view partition must record its Geometry references.")
            return
        }
        #expect(Set(references) == [a.rawValue, b.rawValue, c.rawValue])

        let undone = try session.undo(basedOn: committed.revision)
        #expect(undone.content.geometry.points.isEmpty)
        #expect(undone.content.geometry.circles.isEmpty)
        #expect(try session.validateArchiveSnapshotForPublication().revision == undone.revision)
        #expect(session.manifest.relationship == .completeIndependent)
        #expect(!session.canUndo)
        #expect(session.canRedo)

        let redone = try session.redo(basedOn: undone.revision)
        #expect(redone.content.geometry.points.count == 2)
        #expect(redone.content.geometry.circles.count == 1)
        #expect(try session.validateArchiveSnapshotForPublication().revision == redone.revision)
        #expect(session.canUndo)
        #expect(!session.canRedo)
    }

    @Test func newEmptySessionStartsWithWritableVersionedPartitions() throws {
        let first = try admissionView(identity: UUID(), revision: 0)
        let second = try admissionView(identity: UUID(), revision: 0)
        let session = try PlaneGeometryDocumentArchiveAdmission.makeEmptySession(
            firstView: first, secondView: second
        )

        #expect(session.current.revision == .initial)
        #expect(session.current.content.geometry.points.isEmpty)
        #expect(session.current.content.geometry.circles.isEmpty)
        #expect(try session.validateArchiveSnapshotForPublication().content.count == 3)
    }

    @Test func cameraChangesStayViewLocalAndSurviveArchiveUndoRedo() throws {
        let initial = try admissionArchive()
        var session = try PlaneGeometryDocumentArchiveAdmission.open(initial).installEditable()
        let a = admissionEntity(31)
        let b = admissionEntity(32)
        let c = admissionEntity(33)
        let baseViews = session.current.content.views
        let first = try admissionView(identity: baseViews[0].viewConfigurationBasis.viewIdentity,
                                      revision: 1, pointIDs: [a, b], circleIDs: [c])
        let second = try admissionView(identity: baseViews[1].viewConfigurationBasis.viewIdentity,
                                       revision: 1, pointIDs: [a, b], circleIDs: [c])
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: a,
            throughPointID: b,
            circleID: c,
            center: FreePointDefinition(x: try admissionExact(0), y: try admissionExact(0)),
            through: FreePointDefinition(x: try admissionExact(3), y: try admissionExact(4))
        )
        let created = try session.createCenterThroughCircle(
            request, firstView: first, secondView: second, basedOn: .initial
        )
        let originalFirst = created.content.views[0]
        let originalSecond = created.content.views[1]
        let configuration = PlaneViewportConfiguration(
            viewIdentity: PlaneViewIdentity(rawValue: originalFirst.viewConfigurationBasis.viewIdentity),
            revision: originalFirst.viewConfigurationBasis.revision,
            viewport: originalFirst.viewport
        )
        let zoomed = try configuration.zoomed(
            by: 2,
            aroundScreenPoint: CanvasPoint(x: 160, y: 120)
        )
        let changedFirst = PlaneGeometryCanvasViewRequest(
            viewConfigurationBasis: CanvasViewConfigurationBasis(
                viewIdentity: zoomed.basis.viewIdentity.rawValue,
                revision: zoomed.basis.revision
            ),
            viewport: zoomed.viewport,
            pointDisplayInstances: originalFirst.pointDisplayInstances,
            circleDisplayInstances: originalFirst.circleDisplayInstances
        )
        let zoomedSnapshot = try session.updateViews(
            firstView: changedFirst,
            secondView: originalSecond,
            basedOn: created.revision
        )

        #expect(zoomedSnapshot.revision.rawValue == created.revision.rawValue + 1)
        #expect(zoomedSnapshot.content.views[0].viewport != originalFirst.viewport)
        #expect(zoomedSnapshot.content.views[1] == originalSecond)
        #expect(try session.validateArchiveSnapshotForPublication().revision == zoomedSnapshot.revision)

        let undone = try session.undo(basedOn: zoomedSnapshot.revision)
        #expect(undone.content.views[0].viewport == originalFirst.viewport)
        #expect(undone.content.views[1] == originalSecond)
        #expect(try session.validateArchiveSnapshotForPublication().revision == undone.revision)

        let redone = try session.redo(basedOn: undone.revision)
        #expect(redone.content.views[0].viewport == zoomed.viewport)
        #expect(redone.content.views[1] == originalSecond)
        #expect(try session.validateArchiveSnapshotForPublication().revision == redone.revision)
    }

    @Test func movingExactPointPreservesCircleIdentityAndArchivesOneUndoableRevision() throws {
        var session = try PlaneGeometryDocumentArchiveAdmission.open(admissionArchive()).installEditable()
        let a = admissionEntity(41)
        let b = admissionEntity(42)
        let c = admissionEntity(43)
        let baseViews = session.current.content.views
        let first = try admissionView(identity: baseViews[0].viewConfigurationBasis.viewIdentity,
                                      revision: 1, pointIDs: [a, b], circleIDs: [c])
        let second = try admissionView(identity: baseViews[1].viewConfigurationBasis.viewIdentity,
                                       revision: 1, pointIDs: [a, b], circleIDs: [c])
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: a,
            throughPointID: b,
            circleID: c,
            center: FreePointDefinition(x: try admissionExact(0), y: try admissionExact(0)),
            through: FreePointDefinition(x: try admissionExact(3), y: try admissionExact(4))
        )
        let created = try session.createCenterThroughCircle(
            request, firstView: first, secondView: second, basedOn: .initial
        )
        let originalCircle = try #require(created.content.geometry.circles.first)
        let originalViews = created.content.views
        let originalArchive = try session.validateArchiveSnapshotForPublication()

        let moved = try session.updatePoint(
            b,
            definition: FreePointDefinition(x: try admissionExact(6), y: try admissionExact(8)),
            basedOn: created.revision
        )
        #expect(moved.revision.rawValue == created.revision.rawValue + 1)
        #expect(moved.content.geometry.circles == [originalCircle])
        #expect(try moved.content.geometry.resolvedCircle(c).through.id == b)
        #expect(try moved.content.geometry.evaluateCircle(c).state == .regularCircle(
            radius: .number(try admissionExact(10))
        ))
        #expect(moved.content.views == originalViews)
        #expect(try session.validateArchiveSnapshotForPublication().revision == moved.revision)
        #expect(session.archiveSnapshot.content.first(where: { $0.identifier == GeometryPartitionCodec.identifier })?.bytes
                != originalArchive.content.first(where: { $0.identifier == GeometryPartitionCodec.identifier })?.bytes)

        let undone = try session.undo(basedOn: moved.revision)
        #expect(try undone.content.geometry.point(for: PointReference(b)).definition.x == (try admissionExact(3)))
        #expect(try undone.content.geometry.evaluateCircle(c).state == .regularCircle(
            radius: .number(try admissionExact(5))
        ))
        #expect(try session.validateArchiveSnapshotForPublication().revision == undone.revision)

        let redone = try session.redo(basedOn: undone.revision)
        #expect(try redone.content.geometry.point(for: PointReference(b)).definition.x == (try admissionExact(6)))
        #expect(try redone.content.geometry.evaluateCircle(c).state == .regularCircle(
            radius: .number(try admissionExact(10))
        ))
        #expect(try session.validateArchiveSnapshotForPublication().revision == redone.revision)
    }

    @Test func deletingThroughPointPreservesCircleReferenceAcrossAdmissionUndoRedoAndReopen() throws {
        var session = try PlaneGeometryDocumentArchiveAdmission.open(admissionArchive()).installEditable()
        let a = admissionEntity(61)
        let b = admissionEntity(62)
        let c = admissionEntity(63)
        let initialViews = session.current.content.views
        let first = try admissionView(identity: initialViews[0].viewConfigurationBasis.viewIdentity,
                                      revision: 1, pointIDs: [a, b], circleIDs: [c])
        let second = try admissionView(identity: initialViews[1].viewConfigurationBasis.viewIdentity,
                                       revision: 1, pointIDs: [a, b], circleIDs: [c])
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: a,
            throughPointID: b,
            circleID: c,
            center: FreePointDefinition(x: try admissionExact(0), y: try admissionExact(0)),
            through: FreePointDefinition(x: try admissionExact(3), y: try admissionExact(4))
        )
        let created = try session.createCenterThroughCircle(
            request, firstView: first, secondView: second, basedOn: .initial
        )
        let createdCircle = try #require(created.content.geometry.circles.first)
        let removedViews = created.content.views.map { view in
            var pointInstances = view.pointDisplayInstances
            pointInstances.removeValue(forKey: b)
            return PlaneGeometryCanvasViewRequest(
                viewConfigurationBasis: CanvasViewConfigurationBasis(
                    viewIdentity: view.viewConfigurationBasis.viewIdentity,
                    revision: view.viewConfigurationBasis.revision + 1
                ),
                viewport: view.viewport,
                pointDisplayInstances: pointInstances,
                circleDisplayInstances: view.circleDisplayInstances
            )
        }

        let removed = try session.removePoint(
            b, firstView: removedViews[0], secondView: removedViews[1], basedOn: created.revision
        )
        #expect(removed.revision.rawValue == created.revision.rawValue + 1)
        #expect(removed.content.geometry.points.map(\.id) == [a])
        #expect(removed.content.geometry.circles == [createdCircle])
        #expect(removed.content.views.allSatisfy { !$0.pointDisplayInstances.keys.contains(b) })
        guard case .missingReference(let reference) = try removed.content.geometry.evaluateCircle(c).state else {
            Issue.record("Deleting B must leave C with a missing-reference diagnostic.")
            return
        }
        #expect(reference.key == b)
        guard case let .referencesGeometryEntities(references) = session.manifest.relationship else {
            Issue.record("The archive manifest must preserve the removed point's referenced identity.")
            return
        }
        #expect(references.contains(b.rawValue))
        #expect(try session.validateArchiveSnapshotForPublication().revision == removed.revision)

        #expect(throws: PlaneGeometryArchiveAdmissionError.identityWouldRebind(b)) {
            _ = try session.createCenterThroughCircle(
                request, firstView: first, secondView: second, basedOn: removed.revision
            )
        }

        let undone = try session.undo(basedOn: removed.revision)
        #expect(try undone.content.geometry.point(for: PointReference(b)).id == b)
        #expect(try undone.content.geometry.evaluateCircle(c).state == .regularCircle(
            radius: .number(try admissionExact(5))
        ))
        let redone = try session.redo(basedOn: undone.revision)
        #expect(try redone.content.geometry.evaluateCircle(c).state == .missingReference(PointReference(b)))

        let archive = try session.validateArchiveSnapshotForPublication()
        let reopened = try PlaneGeometryDocumentArchiveAdmission.open(archive).installEditable()
        #expect(try reopened.current.content.geometry.evaluateCircle(c).state == .missingReference(PointReference(b)))
        guard case let .referencesGeometryEntities(reopenedReferences) = reopened.manifest.relationship else {
            Issue.record("Reopen must preserve the missing EntityID relationship.")
            return
        }
        #expect(reopenedReferences.contains(b.rawValue))
    }

    @Test func approximatePointEditUpdatesGeometryAndArchiveAtomicallyWithUndoRedo() throws {
        var session = try PlaneGeometryDocumentArchiveAdmission.open(admissionArchive()).installEditable()
        let a = admissionEntity(51)
        let b = admissionEntity(52)
        let c = admissionEntity(53)
        let views = session.current.content.views
        let first = try admissionView(identity: views[0].viewConfigurationBasis.viewIdentity,
                                      revision: 1, pointIDs: [a, b], circleIDs: [c])
        let second = try admissionView(identity: views[1].viewConfigurationBasis.viewIdentity,
                                       revision: 1, pointIDs: [a, b], circleIDs: [c])
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: a, throughPointID: b, circleID: c,
            center: FreePointDefinition(x: try admissionExact(0), y: try admissionExact(0)),
            through: FreePointDefinition(x: try admissionExact(3), y: try admissionExact(4)))
        let created = try session.createCenterThroughCircle(
            request, firstView: first, secondView: second, basedOn: .initial)
        let before = try session.validateArchiveSnapshotForPublication()
        let xSlot = admissionEntity(54).rawValue
        let ySlot = admissionEntity(55).rawValue
        let approximate = ApproximateFreePointDefinition(
            x: try ApproximatePlanarCoordinate(representative: 0.125, source: .numericEditor,
                                               localSymbolSlot: xSlot),
            y: try ApproximatePlanarCoordinate(representative: 4.5, uncertainty: .absoluteBound(0.01),
                                               source: .numericEditor, localSymbolSlot: ySlot))

        let edited = try session.updatePoint(b, definition: approximate, basedOn: created.revision)
        #expect(edited.revision.rawValue == created.revision.rawValue + 1)
        #expect(try edited.content.geometry.evaluateCircle(c).state == .classificationUnknown)
        #expect(edited.content.geometry.approximateCoordinateBindings.map(\.localSymbolSlot) == [xSlot, ySlot])
        let published = try session.validateArchiveSnapshotForPublication()
        let geometryPayload = try #require(published.content.first { $0.identifier == GeometryPartitionCodec.identifier })
        #expect(geometryPayload.version == 3)
        #expect(geometryPayload.bytes != before.content.first { $0.identifier == GeometryPartitionCodec.identifier }?.bytes)
        let reopened = try GeometryPartitionCodec.decode(geometryPayload, ownerDocumentID: published.documentID)
        #expect(reopened == edited.content.geometry)
        let planePartitions = try PlaneGeometryDocumentArchiveCodec.encode(edited)
        let planeReopened = try PlaneGeometryDocumentArchiveCodec.decode(
            planePartitions, documentID: edited.documentID, revision: edited.revision)
        #expect(planeReopened.content == edited.content)

        let undone = try session.undo(basedOn: edited.revision)
        #expect(try undone.content.geometry.evaluateCircle(c).state == .regularCircle(
            radius: .number(try admissionExact(5))))
        let redone = try session.redo(basedOn: undone.revision)
        #expect(try redone.content.geometry.evaluateCircle(c).state == .classificationUnknown)
        #expect(redone.content.geometry.approximateCoordinateBindings.map(\.localSymbolSlot) == [xSlot, ySlot])
        #expect(try session.validateArchiveSnapshotForPublication().revision == redone.revision)
    }

    @Test func requiredUnknownPartitionBlocksInstallAndOptionalUnknownPartitionIsPreserved() throws {
        let optional = DocumentPartitionPayload(
            identifier: "future.optional",
            contentType: "org.example.future",
            version: 3,
            bytes: [8, 9, 10]
        )
        let optionalCandidate = try PlaneGeometryDocumentArchiveAdmission.open(
            admissionArchive(extraPartitions: [optional])
        )
        var optionalSession = try optionalCandidate.installEditable()
        let a = admissionEntity(11)
        let b = admissionEntity(12)
        let c = admissionEntity(13)
        let firstViewID = optionalSession.current.content.views[0].viewConfigurationBasis.viewIdentity
        let secondViewID = optionalSession.current.content.views[1].viewConfigurationBasis.viewIdentity
        let first = try admissionView(identity: firstViewID, revision: 1, pointIDs: [a, b], circleIDs: [c])
        let second = try admissionView(identity: secondViewID, revision: 1, pointIDs: [a, b], circleIDs: [c])
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: a,
            throughPointID: b,
            circleID: c,
            center: FreePointDefinition(x: try admissionExact(0), y: try admissionExact(0)),
            through: FreePointDefinition(x: try admissionExact(1), y: try admissionExact(1))
        )
        _ = try optionalSession.createCenterThroughCircle(
            request, firstView: first, secondView: second, basedOn: .initial
        )
        #expect(optionalSession.archiveSnapshot.content.contains(where: { $0 == optional }))

        let required = DocumentPartitionPayload(
            identifier: "future.required",
            contentType: "org.example.future-required",
            version: 1,
            bytes: [7]
        )
        let requiredCandidate = try PlaneGeometryDocumentArchiveAdmission.open(
            admissionArchive(additionalRequiredPartitions: [required.identifier], extraPartitions: [required])
        )
        #expect(throws: PlaneGeometryArchiveAdmissionError.admissionDenied(.requiredPartitionUnsupported)) {
            try requiredCandidate.installEditable()
        }
    }

    @Test func unknownImpactRejectsTheWholeAuthoringCandidate() throws {
        let snapshot = try admissionArchive(relationship: .unknown)
        let candidate = try PlaneGeometryDocumentArchiveAdmission.open(snapshot)
        var session = try candidate.installEditable()
        let before = session.archiveSnapshot
        let a = admissionEntity(21)
        let b = admissionEntity(22)
        let c = admissionEntity(23)
        let firstViewID = session.current.content.views[0].viewConfigurationBasis.viewIdentity
        let secondViewID = session.current.content.views[1].viewConfigurationBasis.viewIdentity
        let first = try admissionView(identity: firstViewID, revision: 1, pointIDs: [a, b], circleIDs: [c])
        let second = try admissionView(identity: secondViewID, revision: 1, pointIDs: [a, b], circleIDs: [c])
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: a,
            throughPointID: b,
            circleID: c,
            center: FreePointDefinition(x: try admissionExact(0), y: try admissionExact(0)),
            through: FreePointDefinition(x: try admissionExact(1), y: try admissionExact(1))
        )

        #expect(throws: PlaneGeometryArchiveAdmissionError.admissionDenied(.impactUnknown)) {
            try session.createCenterThroughCircle(
                request, firstView: first, secondView: second, basedOn: .initial
            )
        }
        #expect(session.current.revision == .initial)
        #expect(session.archiveSnapshot == before)
        #expect(session.current.content.geometry.points.isEmpty)
    }
}
