import CanvasCore
import DocumentModel
import Foundation
import Geometry
import MathSemantics
import Testing
@testable import PlaneFeature

private func geometryDocumentEntity(_ suffix: UInt8) -> EntityID {
    EntityID(rawValue: UUID(uuidString: String(format: "40000000-0000-4000-8000-%012X", suffix))!)
}

private func geometryDocumentExact(_ value: Int64) throws -> ExactNumber {
    try ExactNumber(numerator: value)
}

private func geometryDocumentView(
    identity: UUID,
    revision: UInt64,
    pointIDs: [EntityID] = [],
    circleIDs: [EntityID] = [],
    displayIdentity: (EntityID) -> UUID = { _ in UUID() }
) throws -> PlaneGeometryCanvasViewRequest {
    let viewport = CanvasCartesianViewport(
        xRange: try CanvasRange(lowerBound: -5, upperBound: 5),
        yRange: try CanvasRange(lowerBound: -5, upperBound: 5),
        size: try CanvasSize(width: 300, height: 300)
    )
    return PlaneGeometryCanvasViewRequest(
        viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: identity, revision: revision),
        viewport: viewport,
        pointDisplayInstances: Dictionary(uniqueKeysWithValues: pointIDs.map { ($0, displayIdentity($0)) }),
        circleDisplayInstances: Dictionary(uniqueKeysWithValues: circleIDs.map { ($0, displayIdentity($0)) })
    )
}

@Suite("Plane Geometry document session")
struct PlaneGeometryDocumentSessionTests {
    @Test func removingViewLocalCircleInstancePreservesGeometryAndUndoRestoresInstance() throws {
        let a = geometryDocumentEntity(41)
        let b = geometryDocumentEntity(42)
        let c = geometryDocumentEntity(43)
        let firstViewID = UUID()
        let secondViewID = UUID()
        let firstDisplayID = UUID()
        let secondDisplayID = UUID()
        let first = try geometryDocumentView(
            identity: firstViewID, revision: 0, pointIDs: [a, b], circleIDs: [c],
            displayIdentity: { $0 == c ? firstDisplayID : UUID() }
        )
        let second = try geometryDocumentView(
            identity: secondViewID, revision: 0, pointIDs: [a, b], circleIDs: [c],
            displayIdentity: { $0 == c ? secondDisplayID : UUID() }
        )
        let geometry = try GeometryContent(
            points: [
                GeometryPoint(id: a, label: "A", definition: FreePointDefinition(
                    x: try geometryDocumentExact(0), y: try geometryDocumentExact(0)
                )),
                GeometryPoint(id: b, label: "B", definition: FreePointDefinition(
                    x: try geometryDocumentExact(3), y: try geometryDocumentExact(4)
                )),
            ],
            circles: [GeometryCircle(id: c, label: "C", definition: CircleThroughPointsDefinition(
                center: PointReference(a), through: PointReference(b)
            ))]
        )
        let initialContent = try PlaneGeometryDocumentContent(geometry: geometry, views: [first, second])
        var session = PlaneGeometryDocumentSession(restoring: DocumentSnapshot(
            documentID: DocumentID(), revision: .initial, content: initialContent
        ))
        let hiddenFirst = try geometryDocumentView(
            identity: firstViewID, revision: 1, pointIDs: [a, b], circleIDs: [],
            displayIdentity: { $0 == c ? firstDisplayID : UUID() }
        )

        let removed = try session.updateViews(
            firstView: hiddenFirst, secondView: second, basedOn: session.current.revision
        )
        #expect(removed.content.geometry.circles.map(\.id) == [c])
        #expect(removed.content.views[0].circleDisplayInstances.isEmpty)
        #expect(removed.content.views[1].circleDisplayInstances[c] == secondDisplayID)

        let undone = try session.undo(basedOn: removed.revision)
        #expect(undone.content.geometry == geometry)
        #expect(undone.content.views[0].circleDisplayInstances[c] == firstDisplayID)
    }

    @Test func deletingCircleConstructionPreservesPointsSharedByAnotherCircle() throws {
        let a = geometryDocumentEntity(81)
        let b = geometryDocumentEntity(82)
        let d = geometryDocumentEntity(83)
        let firstCircle = geometryDocumentEntity(84)
        let secondCircle = geometryDocumentEntity(85)
        let points = [
            GeometryPoint(id: a, label: "A", definition: FreePointDefinition(
                x: try geometryDocumentExact(0), y: try geometryDocumentExact(0)
            )),
            GeometryPoint(id: b, label: "B", definition: FreePointDefinition(
                x: try geometryDocumentExact(3), y: try geometryDocumentExact(4)
            )),
            GeometryPoint(id: d, label: "D", definition: FreePointDefinition(
                x: try geometryDocumentExact(5), y: try geometryDocumentExact(6)
            )),
        ]
        let circles = [
            GeometryCircle(id: firstCircle, label: "C1", definition: CircleThroughPointsDefinition(
                center: PointReference(a), through: PointReference(b)
            )),
            GeometryCircle(id: secondCircle, label: "C2", definition: CircleThroughPointsDefinition(
                center: PointReference(a), through: PointReference(d)
            )),
        ]
        let geometry = try GeometryContent(points: points, circles: circles)
        let firstViewID = UUID()
        let secondViewID = UUID()
        let originalViews = [
            try geometryDocumentView(identity: firstViewID, revision: 0,
                                     pointIDs: [a, b, d], circleIDs: [firstCircle, secondCircle]),
            try geometryDocumentView(identity: secondViewID, revision: 0,
                                     pointIDs: [a, b, d], circleIDs: [firstCircle, secondCircle]),
        ]
        let content = try PlaneGeometryDocumentContent(geometry: geometry, views: originalViews)
        var session = PlaneGeometryDocumentSession(restoring: DocumentSnapshot(
            documentID: DocumentID(), revision: .initial, content: content
        ))
        let remainingViews = [
            try geometryDocumentView(identity: firstViewID, revision: 1,
                                     pointIDs: [a, d], circleIDs: [secondCircle]),
            try geometryDocumentView(identity: secondViewID, revision: 1,
                                     pointIDs: [a, d], circleIDs: [secondCircle]),
        ]

        let removed = try session.removeCircleAndUnsharedPoints(
            firstCircle,
            firstView: remainingViews[0],
            secondView: remainingViews[1],
            basedOn: session.current.revision
        )
        #expect(removed.content.geometry.points.map(\.id) == [a, d])
        #expect(removed.content.geometry.circles.map(\.id) == [secondCircle])
        #expect(removed.content.views.allSatisfy { Set($0.pointDisplayInstances.keys) == [a, d] })
        #expect(removed.content.views.allSatisfy { Set($0.circleDisplayInstances.keys) == [secondCircle] })

        let undone = try session.undo(basedOn: removed.revision)
        #expect(undone.content == content)
        let redone = try session.redo(basedOn: undone.revision)
        #expect(redone.content == removed.content)
    }

    @Test func constructionAndBothViewBindingsCommitAndUndoAsOneDocumentRevision() throws {
        let a = geometryDocumentEntity(1)
        let b = geometryDocumentEntity(2)
        let c = geometryDocumentEntity(3)
        let firstViewID = UUID()
        let secondViewID = UUID()
        let initialFirst = try geometryDocumentView(identity: firstViewID, revision: 0)
        let initialSecond = try geometryDocumentView(identity: secondViewID, revision: 0)
        var session = try PlaneGeometryDocumentSession(firstView: initialFirst, secondView: initialSecond)

        let firstCircleDisplayID = UUID()
        let secondCircleDisplayID = UUID()
        let first = try geometryDocumentView(
            identity: firstViewID,
            revision: 1,
            pointIDs: [a, b],
            circleIDs: [c],
            displayIdentity: { id in id == c ? firstCircleDisplayID : UUID() }
        )
        let second = try geometryDocumentView(
            identity: secondViewID,
            revision: 4,
            pointIDs: [a, b],
            circleIDs: [c],
            displayIdentity: { id in id == c ? secondCircleDisplayID : UUID() }
        )
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: a,
            throughPointID: b,
            circleID: c,
            center: FreePointDefinition(x: try geometryDocumentExact(0), y: try geometryDocumentExact(0)),
            through: FreePointDefinition(x: try geometryDocumentExact(1), y: try geometryDocumentExact(1))
        )

        let created = try session.createCenterThroughCircle(
            request, firstView: first, secondView: second, basedOn: .initial
        )

        #expect(created.revision == DocumentRevision(rawValue: 1))
        #expect(created.content.geometry.points.map(\.id) == [a, b])
        #expect(created.content.geometry.circles.map(\.id) == [c])
        #expect(created.content.views == [first, second])
        #expect(firstCircleDisplayID != secondCircleDisplayID)

        let undone = try session.undo(basedOn: created.revision)
        #expect(undone.revision == DocumentRevision(rawValue: 2))
        #expect(undone.content.geometry.points.isEmpty)
        #expect(undone.content.geometry.circles.isEmpty)
        #expect(undone.content.views == [initialFirst, initialSecond])

        let redone = try session.redo(basedOn: undone.revision)
        #expect(redone.revision == DocumentRevision(rawValue: 3))
        #expect(redone.content.geometry == created.content.geometry)
        #expect(redone.content.views == created.content.views)
    }

    @Test func invalidViewBindingsDoNotCommitAnyGeometry() throws {
        let a = geometryDocumentEntity(1)
        let b = geometryDocumentEntity(2)
        let c = geometryDocumentEntity(3)
        let firstViewID = UUID()
        let secondViewID = UUID()
        let initialFirst = try geometryDocumentView(identity: firstViewID, revision: 0)
        let initialSecond = try geometryDocumentView(identity: secondViewID, revision: 0)
        var session = try PlaneGeometryDocumentSession(firstView: initialFirst, secondView: initialSecond)
        let sharedDisplayID = UUID()
        let invalidFirst = try geometryDocumentView(
            identity: firstViewID,
            revision: 1,
            pointIDs: [a, b],
            circleIDs: [c],
            displayIdentity: { _ in sharedDisplayID }
        )
        let validSecond = try geometryDocumentView(
            identity: secondViewID,
            revision: 1,
            pointIDs: [a, b],
            circleIDs: [c]
        )
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: a,
            throughPointID: b,
            circleID: c,
            center: FreePointDefinition(x: try geometryDocumentExact(0), y: try geometryDocumentExact(0)),
            through: FreePointDefinition(x: try geometryDocumentExact(1), y: try geometryDocumentExact(1))
        )

        #expect(throws: PlaneGeometryDocumentError.duplicateDisplayInstance(sharedDisplayID)) {
            try session.createCenterThroughCircle(
                request, firstView: invalidFirst, secondView: validSecond, basedOn: .initial
            )
        }
        #expect(session.current.revision == .initial)
        #expect(session.current.content.geometry.points.isEmpty)
        #expect(session.current.content.geometry.circles.isEmpty)
        #expect(session.current.content.views == [initialFirst, initialSecond])
    }

    @Test func viewCannotDisplayAnEntityOutsideItsGeometryContent() throws {
        let unknownEntity = geometryDocumentEntity(44)
        let firstViewID = UUID()
        let secondViewID = UUID()
        let initialFirst = try geometryDocumentView(identity: firstViewID, revision: 0)
        let second = try geometryDocumentView(identity: secondViewID, revision: 0)
        let invalidFirst = PlaneGeometryCanvasViewRequest(
            viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: firstViewID, revision: 1),
            viewport: initialFirst.viewport,
            pointDisplayInstances: [unknownEntity: UUID()],
            circleDisplayInstances: [:]
        )
        let emptyGeometry = try GeometryContent<EntityID>(points: [], circles: [])

        #expect(throws: PlaneGeometryDocumentError.displayInstancesDoNotMatchContent) {
            try PlaneGeometryDocumentContent(geometry: emptyGeometry, views: [invalidFirst, second])
        }
    }

    @Test func archiveCodecReopensExactGeometryAndIndependentViewIdentities() throws {
        let a = geometryDocumentEntity(1)
        let b = geometryDocumentEntity(2)
        let c = geometryDocumentEntity(3)
        let documentID = DocumentID()
        let firstViewID = UUID()
        let secondViewID = UUID()
        let initialFirst = try geometryDocumentView(identity: firstViewID, revision: 0)
        let initialSecond = try geometryDocumentView(identity: secondViewID, revision: 0)
        var session = try PlaneGeometryDocumentSession(
            documentID: documentID,
            firstView: initialFirst,
            secondView: initialSecond
        )
        let first = try geometryDocumentView(identity: firstViewID, revision: 2,
                                              pointIDs: [a, b], circleIDs: [c])
        let second = try geometryDocumentView(identity: secondViewID, revision: 5,
                                               pointIDs: [a, b], circleIDs: [c])
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: a,
            throughPointID: b,
            circleID: c,
            center: FreePointDefinition(x: try geometryDocumentExact(1), y: try geometryDocumentExact(2)),
            through: FreePointDefinition(x: try geometryDocumentExact(4), y: try geometryDocumentExact(6))
        )
        let saved = try session.createCenterThroughCircle(
            request, firstView: first, secondView: second, basedOn: .initial
        )

        let partitions = try PlaneGeometryDocumentArchiveCodec.encode(saved)
        let reopened = try PlaneGeometryDocumentArchiveCodec.decode(
            partitions,
            documentID: documentID,
            revision: saved.revision
        )
        let restoredSession = PlaneGeometryDocumentSession(restoring: reopened)

        #expect(reopened.documentID == documentID)
        #expect(reopened.revision == saved.revision)
        #expect(reopened.content == saved.content)
        guard case let .regularCircle(radius) = try restoredSession.current.content.geometry.evaluateCircle(c).state else {
            Issue.record("The restored circle must remain regular.")
            return
        }
        #expect(radius == .number(try geometryDocumentExact(5)))
        #expect(reopened.content.views[0].viewConfigurationBasis.viewIdentity == firstViewID)
        #expect(reopened.content.views[1].viewConfigurationBasis.viewIdentity == secondViewID)
        #expect(reopened.content.views[0].circleDisplayInstances[c] != reopened.content.views[1].circleDisplayInstances[c])
    }

    @Test func archiveCodecRejectsAnIncompletePartitionSet() throws {
        let first = try geometryDocumentView(identity: UUID(), revision: 0)
        let second = try geometryDocumentView(identity: UUID(), revision: 0)
        let session = try PlaneGeometryDocumentSession(firstView: first, secondView: second)
        let partitions = try PlaneGeometryDocumentArchiveCodec.encode(session.current)

        #expect(throws: PlaneGeometryDocumentArchiveError.missingViewsPartition) {
            try PlaneGeometryDocumentArchiveCodec.decode(
                [partitions[0]],
                documentID: session.current.documentID,
                revision: session.current.revision
            )
        }
    }

    @Test func archiveCodecRejectsUnknownPartitionsInsteadOfDroppingThem() throws {
        let first = try geometryDocumentView(identity: UUID(), revision: 0)
        let second = try geometryDocumentView(identity: UUID(), revision: 0)
        let session = try PlaneGeometryDocumentSession(firstView: first, secondView: second)
        var partitions = try PlaneGeometryDocumentArchiveCodec.encode(session.current)
        partitions.append(DocumentPartitionPayload(
            identifier: "unknown.required",
            contentType: "org.example.unknown",
            version: 1,
            bytes: [1, 2, 3]
        ))

        #expect(throws: PlaneGeometryDocumentArchiveError.unsupportedPartition("unknown.required")) {
            try PlaneGeometryDocumentArchiveCodec.decode(
                partitions,
                documentID: session.current.documentID,
                revision: session.current.revision
            )
        }
    }

    @Test func archiveCodecRejectsUnknownFieldsInsideKnownViewPayload() throws {
        let first = try geometryDocumentView(identity: UUID(), revision: 0)
        let second = try geometryDocumentView(identity: UUID(), revision: 0)
        let session = try PlaneGeometryDocumentSession(firstView: first, secondView: second)
        var partitions = try PlaneGeometryDocumentArchiveCodec.encode(session.current)
        var wire = try #require(JSONSerialization.jsonObject(with: Data(partitions[1].bytes)) as? [String: Any])
        var views = try #require(wire["views"] as? [[String: Any]])
        views[0]["futureField"] = "must not be silently discarded"
        wire["views"] = views
        let bytes = try JSONSerialization.data(withJSONObject: wire, options: [.sortedKeys])
        partitions[1] = DocumentPartitionPayload(
            identifier: partitions[1].identifier,
            contentType: partitions[1].contentType,
            version: partitions[1].version,
            bytes: Array(bytes)
        )

        #expect(throws: PlaneGeometryDocumentArchiveError.invalidViewsPartition) {
            try PlaneGeometryDocumentArchiveCodec.decode(
                partitions,
                documentID: session.current.documentID,
                revision: session.current.revision
            )
        }
    }
}
