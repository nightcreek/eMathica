import DocumentModel
import DocumentRuntime
import Foundation
import Geometry
import GeometryPersistence
import MathSemantics
import Persistence
import Testing
@testable import PlaneFeature

private func planeGeometryEntity(_ suffix: UInt8) -> EntityID {
    EntityID(rawValue: UUID(uuidString: String(format: "10000000-0000-4000-8000-%012X", suffix))!)
}

private func planeGeometryExact(_ value: Int64) throws -> ExactNumber {
    try ExactNumber(numerator: value)
}

private func emptyGeometryAdmissionSession() throws -> GeometryAdmissionSession {
    let documentID = DocumentID(rawValue: UUID(uuidString: "20000000-0000-4000-8000-000000000001")!)
    let emptyGeometry = try GeometryContent<EntityID>(points: [], circles: [])
    let geometryPayload = try GeometryPartitionCodec.encode(emptyGeometry, ownerDocumentID: documentID)
    let admissionPayload = try GeometryArchiveAdmission.makeManifestPayload(
        GeometryAdmissionRecord(
            requiredPartitionIdentifiers: [],
            relationship: .completeIndependent,
            requiredResourceIdentifiers: [],
            resourceManifestComplete: true
        )
    )
    let snapshot = DocumentSnapshot(
        documentID: documentID,
        revision: .initial,
        content: [geometryPayload, admissionPayload]
    )
    return try GeometryArchiveAdmission.open(snapshot).installEditable()
}

@Suite("Plane Geometry authoring adapter")
struct PlaneGeometryAuthoringTests {
    @Test func approximateCoordinateInputKeepsUnknownDistinctFromZeroAndAcceptsFiniteBounds() throws {
        let slot = UUID()
        let unknown = try PlaneApproximateCoordinateInput.parse(
            representative: " 1.25 ", absoluteErrorBound: "", localSymbolSlot: slot
        )
        #expect(unknown.representative == 1.25)
        #expect(unknown.uncertainty == .unknown)
        #expect(unknown.localSymbolSlot == slot)

        let exactBound = try PlaneApproximateCoordinateInput.parse(
            representative: "1.25", absoluteErrorBound: "0"
        )
        #expect(exactBound.uncertainty == .absoluteBound(0))
        let positiveBound = try PlaneApproximateCoordinateInput.parse(
            representative: "1.25", absoluteErrorBound: "0.001"
        )
        #expect(positiveBound.uncertainty == .absoluteBound(0.001))
    }

    @Test func approximateCoordinateInputRejectsInvalidRepresentativesAndBounds() {
        #expect(throws: PlaneApproximateCoordinateInputError.invalidRepresentative) {
            try PlaneApproximateCoordinateInput.parse(representative: "NaN", absoluteErrorBound: "")
        }
        #expect(throws: PlaneApproximateCoordinateInputError.invalidAbsoluteErrorBound) {
            try PlaneApproximateCoordinateInput.parse(representative: "1", absoluteErrorBound: "-0.1")
        }
        #expect(throws: PlaneApproximateCoordinateInputError.invalidAbsoluteErrorBound) {
            try PlaneApproximateCoordinateInput.parse(representative: "1", absoluteErrorBound: "infinity")
        }
        #expect(throws: PlaneApproximateCoordinateInputError.invalidAbsoluteErrorBound) {
            try PlaneApproximateCoordinateInput.parse(representative: "1", absoluteErrorBound: "NaN")
        }
    }

    @Test func centerThroughCircleCreatesABCInOneDocumentRevision() throws {
        var session = try emptyGeometryAdmissionSession()
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: planeGeometryEntity(1),
            throughPointID: planeGeometryEntity(2),
            circleID: planeGeometryEntity(3),
            center: FreePointDefinition(x: try planeGeometryExact(0), y: try planeGeometryExact(0)),
            through: FreePointDefinition(x: try planeGeometryExact(1), y: try planeGeometryExact(1))
        )

        let created = try PlaneGeometryAuthoring.createCenterThroughCircle(
            request, in: &session, basedOn: .initial
        )

        #expect(created.revision.rawValue == 1)
        #expect(created.content.geometry.points.map(\.label) == ["A", "B"])
        #expect(created.content.geometry.circles.map(\.label) == ["C"])
        let resolved = try created.content.geometry.resolvedCircle(request.circleID)
        #expect(resolved.center.id == request.centerPointID)
        #expect(resolved.through.id == request.throughPointID)
        guard case let .regularCircle(radius) = try created.content.geometry.evaluateCircle(request.circleID).state else {
            Issue.record("Expected the exact center/through circle to be regular")
            return
        }
        #expect(radius == .unary(.squareRoot, .number(try planeGeometryExact(2))))
    }

    @Test func coincidentCenterAndThroughPointsKeepCircleAsZeroRadiusGeometry() throws {
        var session = try emptyGeometryAdmissionSession()
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: planeGeometryEntity(1),
            throughPointID: planeGeometryEntity(2),
            circleID: planeGeometryEntity(3),
            center: FreePointDefinition(x: try planeGeometryExact(4), y: try planeGeometryExact(-2)),
            through: FreePointDefinition(x: try planeGeometryExact(4), y: try planeGeometryExact(-2))
        )

        let created = try PlaneGeometryAuthoring.createCenterThroughCircle(
            request, in: &session, basedOn: .initial
        )
        #expect(try created.content.geometry.evaluateCircle(request.circleID).state ==
            .degenerateZeroRadius(radius: planeGeometryExact(0)))
    }

    @Test func duplicateHostIdentityRejectsTheWholeABCConstruction() throws {
        var session = try emptyGeometryAdmissionSession()
        let sharedPointID = planeGeometryEntity(1)
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: sharedPointID,
            throughPointID: sharedPointID,
            circleID: planeGeometryEntity(3),
            center: FreePointDefinition(x: try planeGeometryExact(0), y: try planeGeometryExact(0)),
            through: FreePointDefinition(x: try planeGeometryExact(1), y: try planeGeometryExact(0))
        )

        #expect(throws: GeometryContentError<EntityID>.duplicateObjectIdentity(sharedPointID)) {
            try PlaneGeometryAuthoring.createCenterThroughCircle(request, in: &session, basedOn: .initial)
        }
        #expect(session.history.current.revision == .initial)
        #expect(session.history.current.content.geometry.points.isEmpty)
        #expect(session.history.current.content.geometry.circles.isEmpty)
    }
}
