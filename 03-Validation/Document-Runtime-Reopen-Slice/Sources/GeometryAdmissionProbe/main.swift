import DocumentModel
import DocumentRuntime
import Foundation
import Geometry
import GeometryPersistence
import MathSemantics
import Persistence
import ReopenSupport

private let publisher = DurableFilePublisher()
private let documentID = DocumentID(rawValue: UUID(uuidString: "D0400000-0000-4000-8000-000000000001")!)
private let pointA = EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!)
private let pointB = EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!)
private let circleC = EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!)
private let futureBytes: [UInt8] = [0x00, 0xFF, 0x81, 0x02]
private let resourceBytes: [UInt8] = [0xFA, 0x00, 0xFE]

private enum ProbeError: Error { case usage, assertion(String) }

private func exact(_ value: Int64) throws -> ExactNumber { try ExactNumber(numerator: value) }

private func fixtureGeometry() throws -> GeometryContent<EntityID> {
    try GeometryContent(
        points: [
            GeometryPoint(id: pointA, label: "A", definition: FreePointDefinition(x: try exact(0), y: try exact(0))),
            GeometryPoint(id: pointB, label: "B", definition: FreePointDefinition(x: try exact(3), y: try exact(4))),
        ],
        circles: [GeometryCircle(id: circleC, label: "C", definition: CircleThroughPointsDefinition(
            center: PointReference(pointA), through: PointReference(pointB)
        ))]
    )
}

private func manifestPayload(withFutureRelationshipRule: Bool = false) throws -> PartitionPayload {
    let record = GeometryAdmissionRecord(
        requiredPartitionIdentifiers: [],
        relationship: .completeIndependent,
        requiredResourceIdentifiers: ["future.resource"],
        resourceManifestComplete: true
    )
    var payload = try GeometryArchiveAdmission.makeManifestPayload(record)
    if withFutureRelationshipRule {
        var object = try JSONSerialization.jsonObject(with: Data(payload.bytes)) as! [String: Any]
        object["futureRelationshipRule"] = [
            "kind": "referencesGeometryEntities",
            "entityIDs": [pointA.rawValue.uuidString],
        ]
        payload = PartitionPayload(identifier: payload.identifier, contentType: payload.contentType,
                                   version: payload.version,
                                   bytes: Array(try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])))
    }
    return payload
}

private func sourceSnapshot(withFutureRelationshipRule: Bool = false) throws -> DocumentSnapshot<[PartitionPayload]> {
    DocumentSnapshot(documentID: documentID, revision: .initial, content: [
        try GeometryPartitionCodec.encode(fixtureGeometry(), ownerDocumentID: documentID),
        PartitionPayload(identifier: "future.partition", contentType: "org.future.payload", version: 2, bytes: futureBytes),
        PartitionPayload(identifier: "future.resource", contentType: "application/octet-stream", version: 3, bytes: resourceBytes),
        try manifestPayload(withFutureRelationshipRule: withFutureRelationshipRule),
    ])
}

private enum CircleFixtureState: String {
    case regular
    case degenerate
    case missing
}

private func circleStateSnapshot(_ state: CircleFixtureState) throws -> DocumentSnapshot<[PartitionPayload]> {
    let through: GeometryPoint<EntityID>? = state == .missing ? nil : GeometryPoint(
        id: pointB,
        label: "B",
        definition: FreePointDefinition(
            x: try exact(state == .degenerate ? 0 : 3),
            y: try exact(state == .degenerate ? 0 : 4)
        )
    )
    let points = [GeometryPoint(
        id: pointA, label: "A",
        definition: FreePointDefinition(x: try exact(0), y: try exact(0))
    )] + (through.map { [$0] } ?? [])
    let geometry = try GeometryContent(
        points: points,
        circles: [GeometryCircle(id: circleC, label: "C", definition: CircleThroughPointsDefinition(
            center: PointReference(pointA), through: PointReference(pointB)
        ))]
    )
    let admission = GeometryAdmissionRecord(
        requiredPartitionIdentifiers: [], relationship: .completeIndependent,
        requiredResourceIdentifiers: ["future.resource"], resourceManifestComplete: true
    )
    return DocumentSnapshot(documentID: documentID, revision: .initial, content: [
        try GeometryPartitionCodec.encode(geometry, ownerDocumentID: documentID),
        PartitionPayload(identifier: "future.partition", contentType: "org.future.payload", version: 2, bytes: futureBytes),
        PartitionPayload(identifier: "future.resource", contentType: "application/octet-stream", version: 3, bytes: resourceBytes),
        try GeometryArchiveAdmission.makeManifestPayload(admission),
    ])
}

private func seedCircleState(_ stateName: String, _ path: String) throws {
    guard let state = CircleFixtureState(rawValue: stateName) else { throw ProbeError.usage }
    try publishSeed(circleStateSnapshot(state), to: URL(fileURLWithPath: path))
    print("seed-circle-state state=\(state.rawValue) revision=0")
}

private func verifyCircleState(_ stateName: String, _ path: String) throws {
    guard let expected = CircleFixtureState(rawValue: stateName) else { throw ProbeError.usage }
    let snapshot = try publisher.reopen(URL(fileURLWithPath: path))
    let candidate = try GeometryArchiveAdmission.open(snapshot)
    guard let geometry = candidate.geometry, candidate.admission.fullResaveEligibility == .eligible else {
        throw ProbeError.assertion("reopened circle fixture was not admitted as typed Geometry")
    }
    let evaluation = try geometry.evaluateCircle(circleC)
    let futurePartition = try payload("future.partition", snapshot)
    let futureResource = try payload("future.resource", snapshot)
    let expectedState: CircleSemanticState<EntityID>
    switch expected {
    case .regular:
        expectedState = .regularCircle(radius: .number(try exact(5)))
    case .degenerate:
        expectedState = .degenerateZeroRadius(radius: try exact(0))
    case .missing:
        expectedState = .missingReference(PointReference(pointB))
    }
    guard evaluation.circle.id == circleC,
          evaluation.circle.definition.center.key == pointA,
          evaluation.circle.definition.through.key == pointB,
          evaluation.state == expectedState,
          futurePartition.contentType == "org.future.payload",
          futurePartition.version == 2,
          futurePartition.bytes == futureBytes,
          futureResource.contentType == "application/octet-stream",
          futureResource.version == 3,
          futureResource.bytes == resourceBytes else {
        throw ProbeError.assertion("fresh reopen changed circle authority/state, opaque bytes, or resource")
    }
    print("verified-circle-state state=\(expected.rawValue) circle=\(circleC.rawValue.uuidString) refs=stable runtime=fresh")
}

private func payload(_ id: String, _ snapshot: DocumentSnapshot<[PartitionPayload]>) throws -> PartitionPayload {
    guard let value = snapshot.content.first(where: { $0.identifier == id }) else { throw ProbeError.assertion("missing (id)") }
    return value
}

private func publishSeed(_ snapshot: DocumentSnapshot<[PartitionPayload]>, to url: URL) throws {
    var history = DocumentHistory(restoring: snapshot)
    let capture = history.captureCommittedForSave(to: DurableFilePublisher.destinationIdentity(for: url))
    let result = try publisher.publish(capture, to: url)
    _ = try publisher.acknowledge(capture, result: result, in: &history)
}

private func seed(_ path: String) throws {
    let snapshot = try sourceSnapshot()
    try publishSeed(snapshot, to: URL(fileURLWithPath: path))
    print("seed document=\(documentID.rawValue.uuidString) revision=0 future=opaque")
}

private func seedUnknownAdmissionMetadata(_ path: String) throws {
    let snapshot = try sourceSnapshot(withFutureRelationshipRule: true)
    try publishSeed(snapshot, to: URL(fileURLWithPath: path))
    print("seed-unknown document=\(documentID.rawValue.uuidString) revision=0 controlMetadata=future-field")
}

private func refuseUnknownAdmissionMetadataEdit(_ path: String) throws {
    let url = URL(fileURLWithPath: path)
    let originalBytes = try Data(contentsOf: url)
    let source = try publisher.reopen(url)
    let candidate = try GeometryArchiveAdmission.open(source)
    guard candidate.geometry != nil,
          candidate.admission.canReadKnownContent,
          candidate.admission.editEligibility == .denied(.impactUnknown),
          candidate.admission.fullResaveEligibility != .eligible,
          candidate.admission.partitions.first(where: { $0.identifier == GeometryArchiveAdmission.manifestIdentifier })?.kind == .opaquePreserved else {
        throw ProbeError.assertion("future admission metadata was not read as preserved but untrusted")
    }
    var session = try candidate.installEditable()
    let before = session.history.current
    do {
        _ = try session.updatePoint(pointA, x: exact(9), y: exact(7), basedOn: source.revision)
        throw ProbeError.assertion("Geometry edit was accepted with unknown admission metadata")
    } catch GeometryArchiveAdmissionError.geometryNotEditable {
        // Expected: unknown control metadata cannot authorize this edit.
    }
    guard session.history.current == before,
          session.history.current.revision == source.revision,
          session.admission.fullResaveEligibility != .eligible else {
        throw ProbeError.assertion("unknown metadata changed the committed snapshot or allowed resave")
    }
    do {
        _ = try session.captureForPublication(to: DurableFilePublisher.destinationIdentity(for: url))
        throw ProbeError.assertion("publication capture was allowed with unknown admission metadata")
    } catch GeometryArchiveAdmissionError.unsafeToResave {
        // Expected: there is no publication capture for an unsafe full resave.
    }
    guard try Data(contentsOf: url) == originalBytes else {
        throw ProbeError.assertion("refused edit changed the source archive")
    }
    print("refused-unknown edit=denied impact=unknown revision=\(session.history.current.revision.rawValue) publication=capture-denied source=unchanged")
}

private func verifyUnknownAdmissionMetadataUnchanged(_ path: String) throws {
    let reopened = try publisher.reopen(URL(fileURLWithPath: path))
    let expected = try sourceSnapshot(withFutureRelationshipRule: true)
    guard reopened == expected else {
        throw ProbeError.assertion("refused operation changed source descriptors, bytes, resources, or revision")
    }
    let candidate = try GeometryArchiveAdmission.open(reopened)
    guard let geometry = candidate.geometry,
          try geometry.point(for: PointReference(pointA)).definition.x == exact(0),
          try geometry.point(for: PointReference(pointA)).definition.y == exact(0),
          candidate.admission.editEligibility == .denied(.impactUnknown),
          candidate.admission.partitions.first(where: { $0.identifier == GeometryArchiveAdmission.manifestIdentifier })?.kind == .opaquePreserved else {
        throw ProbeError.assertion("fresh verifier did not observe unchanged readable Geometry and opaque control metadata")
    }
    print("verified-unknown revision=0 geometry=A(0,0) controlMetadata=exact futureRule=preserved runtime=restored")
}

private func editAndResave(_ path: String) throws {
    let url = URL(fileURLWithPath: path)
    let source = try publisher.reopen(url)
    let candidate = try GeometryArchiveAdmission.open(source)
    guard candidate.admission.editableInstallEligibility == .eligible,
          candidate.admission.fullResaveEligibility == .eligible,
          candidate.admission.partitions.first(where: { $0.identifier == "future.partition" })?.kind == .opaquePreserved else {
        throw ProbeError.assertion("safe typed+opaque admission failed")
    }
    var session = try candidate.installEditable()
    _ = try session.updatePoint(pointA, x: exact(9), y: exact(7), basedOn: source.revision)
    guard session.admission.fullResaveEligibility == .eligible else {
        throw ProbeError.assertion("full-resave eligibility was not recomputed after the edit")
    }
    let destination = DurableFilePublisher.destinationIdentity(for: url)
    let capture = try session.captureForPublication(to: destination)
    let archive = try session.validateArchiveSnapshotForPublication()
    let result = try publisher.publish(capture, archiveSnapshot: archive, to: url)
    _ = try session.acknowledgePublication(capture, receipt: result.receipt)
    print("edited revision=\(session.history.current.revision.rawValue) durable=\(result.receipt.status)")
}

private func moveCircleIntoDegeneracy(_ path: String) throws {
    let url = URL(fileURLWithPath: path)
    let source = try publisher.reopen(url)
    let candidate = try GeometryArchiveAdmission.open(source)
    guard candidate.admission.editEligibility == .eligible,
          candidate.admission.fullResaveEligibility == .eligible,
          let sourceGeometry = candidate.geometry else {
        throw ProbeError.assertion("D04 admission did not permit the exact point move")
    }
    let originalCircle = try sourceGeometry.evaluateCircle(circleC).circle
    guard case .regularCircle(radius: .number(let radius)) = try sourceGeometry.evaluateCircle(circleC).state,
          radius == (try exact(5)) else {
        throw ProbeError.assertion("source circle was not regular with exact radius 5")
    }

    var session = try candidate.installEditable()
    _ = try session.updatePoint(pointB, x: exact(0), y: exact(0), basedOn: source.revision)
    let editedGeometry = session.history.current.content.geometry
    guard
          try editedGeometry.evaluateCircle(circleC).state == .degenerateZeroRadius(radius: exact(0)),
          editedGeometry.circles.first == originalCircle,
          session.admission.fullResaveEligibility == .eligible else {
        throw ProbeError.assertion("point move did not retain the circle definition and safe admission")
    }
    let capture = try session.captureForPublication(to: DurableFilePublisher.destinationIdentity(for: url))
    let archive = try session.validateArchiveSnapshotForPublication()
    let publication = try publisher.publish(capture, archiveSnapshot: archive, to: url)
    _ = try session.acknowledgePublication(capture, receipt: publication.receipt)
    print("edited-circle state=degenerate revision=\(session.history.current.revision.rawValue) opaque=retained durable=published")
}

private func verify(_ path: String) throws {
    let reopened = try publisher.reopen(URL(fileURLWithPath: path))
    let candidate = try GeometryArchiveAdmission.open(reopened)
    guard reopened.revision.rawValue == 1,
          candidate.admission.canReadKnownContent,
          candidate.admission.fullResaveEligibility == .eligible,
          let geometry = candidate.geometry else {
        throw ProbeError.assertion("fresh process could not restore typed Geometry admission")
    }
    let restoredA = try geometry.point(for: PointReference(pointA))
    guard restoredA.definition.x == (try exact(9)), restoredA.definition.y == (try exact(7)) else {
        throw ProbeError.assertion("edited Geometry value was not restored")
    }
    let resolved = try geometry.resolvedCircle(circleC)
    guard resolved.center.id == pointA, resolved.through.id == pointB else {
        throw ProbeError.assertion("Geometry reference identities changed")
    }
    let future = try payload("future.partition", reopened)
    let resource = try payload("future.resource", reopened)
    guard future.contentType == "org.future.payload", future.version == 2, future.bytes == futureBytes,
          resource.contentType == "application/octet-stream", resource.version == 3, resource.bytes == resourceBytes else {
        throw ProbeError.assertion("opaque descriptor, bytes, or resource changed")
    }
    print("verified revision=1 geometry=A(9,7) refs=stable future=exact resource=exact runtime=restored")
}

do {
    guard CommandLine.arguments.count >= 3 else { throw ProbeError.usage }
    switch CommandLine.arguments[1] {
    case "seed":
        guard CommandLine.arguments.count == 3 else { throw ProbeError.usage }
        try seed(CommandLine.arguments[2])
    case "seed-circle-state":
        guard CommandLine.arguments.count == 4 else { throw ProbeError.usage }
        try seedCircleState(CommandLine.arguments[2], CommandLine.arguments[3])
    case "verify-circle-state":
        guard CommandLine.arguments.count == 4 else { throw ProbeError.usage }
        try verifyCircleState(CommandLine.arguments[2], CommandLine.arguments[3])
    case "seed-unknown": try seedUnknownAdmissionMetadata(CommandLine.arguments[2])
    case "edit-resave": try editAndResave(CommandLine.arguments[2])
    case "move-circle-degenerate":
        guard CommandLine.arguments.count == 3 else { throw ProbeError.usage }
        try moveCircleIntoDegeneracy(CommandLine.arguments[2])
    case "verify": try verify(CommandLine.arguments[2])
    case "refuse-unknown-edit": try refuseUnknownAdmissionMetadataEdit(CommandLine.arguments[2])
    case "verify-unknown": try verifyUnknownAdmissionMetadataUnchanged(CommandLine.arguments[2])
    default: throw ProbeError.usage
    }
} catch {
    FileHandle.standardError.write(Data("Geometry admission probe failed: \(error)\n".utf8))
    exit(EXIT_FAILURE)
}
