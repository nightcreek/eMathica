import DocumentModel
import DocumentRuntime
import Foundation
import Geometry
import GeometryPersistence
import MathSemantics
import Persistence
import Testing

private func entity(_ suffix: UInt8) -> EntityID {
    EntityID(rawValue: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012X", suffix))!)
}

private func exact(_ value: Int64) throws -> ExactNumber { try ExactNumber(numerator: value) }

private func geometry(documentID: DocumentID) throws -> GeometryContent<EntityID> {
    let a = entity(0xA)
    let b = entity(0xB)
    let c = entity(0xC)
    return try GeometryContent(
        points: [
            GeometryPoint(id: a, label: "A", definition: FreePointDefinition(x: try exact(0), y: try exact(0))),
            GeometryPoint(id: b, label: "B", definition: FreePointDefinition(x: try exact(3), y: try exact(4))),
        ],
        circles: [GeometryCircle(id: c, label: "C", definition: CircleThroughPointsDefinition(
            center: PointReference(a), through: PointReference(b)
        ))]
    )
}

private func archive(
    relationship: GeometryAdmissionRecord.Relationship = .completeIndependent,
    required: [String] = [],
    resources: [String] = ["future.resource"],
    includeResource: Bool = true,
    includeGeometryFutureField: Bool = false,
    includeAdmissionFutureField: Bool = false,
    admissionVersion: UInt32 = GeometryArchiveAdmission.manifestVersion,
    malformedAdmission: Bool = false
) throws -> DocumentSnapshot<[DocumentPartitionPayload]> {
    let documentID = DocumentID(rawValue: UUID(uuidString: "D0400000-0000-4000-8000-000000000001")!)
    var geometryPayload = try GeometryPartitionCodec.encode(geometry(documentID: documentID), ownerDocumentID: documentID)
    if includeGeometryFutureField {
        var object = try JSONSerialization.jsonObject(with: Data(geometryPayload.bytes)) as! [String: Any]
        object["futureField"] = ["opaque": true]
        geometryPayload = DocumentPartitionPayload(identifier: geometryPayload.identifier,
                                           contentType: geometryPayload.contentType,
                                           version: geometryPayload.version,
                                           bytes: Array(try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])))
    }
    let admissionPayload: DocumentPartitionPayload
    if malformedAdmission {
        admissionPayload = DocumentPartitionPayload(
            identifier: GeometryArchiveAdmission.manifestIdentifier,
            contentType: GeometryArchiveAdmission.manifestContentType,
            version: GeometryArchiveAdmission.manifestVersion,
            bytes: Array("{\"relationship\":\"broken\"}".utf8)
        )
    } else {
        let record = GeometryAdmissionRecord(
            requiredPartitionIdentifiers: required,
            relationship: relationship,
            requiredResourceIdentifiers: resources,
            resourceManifestComplete: true
        )
        var payload = try GeometryArchiveAdmission.makeManifestPayload(record)
        if includeAdmissionFutureField {
            var object = try JSONSerialization.jsonObject(with: Data(payload.bytes)) as! [String: Any]
            object["futureRelationshipRule"] = ["kind": "referencesGeometryEntities", "entityIDs": [entity(0xA).rawValue.uuidString]]
            payload = DocumentPartitionPayload(identifier: payload.identifier, contentType: payload.contentType,
                                       version: payload.version,
                                       bytes: Array(try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])))
        }
        admissionPayload = DocumentPartitionPayload(identifier: payload.identifier, contentType: payload.contentType,
                                            version: admissionVersion, bytes: payload.bytes)
    }
    var payloads = [
        geometryPayload,
        DocumentPartitionPayload(identifier: "future.partition", contentType: "org.future.payload", version: 2,
                         bytes: [0x00, 0xFF, 0x81, 0x02]),
        admissionPayload,
    ]
    if includeResource {
        payloads.append(DocumentPartitionPayload(identifier: "future.resource", contentType: "application/octet-stream",
                                         version: 3, bytes: [0xFA, 0x00, 0xFE]))
    }
    return DocumentSnapshot(documentID: documentID, revision: .initial, content: payloads)
}

@Suite("Geometry typed plus opaque compatibility admission")
struct GeometryAdmissionTests {
    @Test func planarPointCircleCreationIsAtomicAndReopensWithStableReferences() throws {
        var session = try GeometryArchiveAdmission.open(archive()).installEditable()
        let d = GeometryPoint(id: entity(0xD), label: "D", definition: FreePointDefinition(
            x: try exact(10), y: try exact(10)
        ))
        let e = GeometryPoint(id: entity(0xE), label: "E", definition: FreePointDefinition(
            x: try exact(11), y: try exact(11)
        ))
        let f = GeometryCircle(id: entity(0xF), label: "F", definition: CircleThroughPointsDefinition(
            center: PointReference(d.id), through: PointReference(e.id)
        ))

        let created = try session.addObjects(points: [d, e], circles: [f], basedOn: .initial)
        #expect(created.revision.rawValue == 1)
        #expect(created.content.geometry.points.suffix(2) == [d, e])
        guard case .regularCircle = try created.content.geometry.evaluateCircle(f.id).state else {
            Issue.record("Expected the newly created circle to have a regular exact state")
            return
        }

        let removed = try session.removePoint(e.id, basedOn: created.revision)
        #expect(removed.revision.rawValue == 2)
        #expect(removed.content.geometry.circles.contains(where: { $0.id == f.id }))
        #expect(try removed.content.geometry.evaluateCircle(f.id).state == .missingReference(PointReference(e.id)))

        let restored = try session.undo(basedOn: removed.revision)
        #expect(restored.content.geometry.points.contains(where: { $0.id == e.id }))
        guard case .regularCircle = try restored.content.geometry.evaluateCircle(f.id).state else {
            Issue.record("Undo should restore the referenced point under its original identity")
            return
        }

        let reopenedArchive = try SnapshotArchive.decodeTransfer(SnapshotArchive.encode(
            session.validateArchiveSnapshotForPublication()
        ))
        let reopened = try GeometryArchiveAdmission.open(reopenedArchive)
        #expect(reopened.geometry?.points.contains(where: { $0.id == e.id }) == true)
        #expect(try reopened.geometry?.resolvedCircle(f.id).through.id == e.id)
    }

    @Test func planarCircleCreationRejectsDanglingReferencesWithoutPublishingPartialContent() throws {
        var session = try GeometryArchiveAdmission.open(archive()).installEditable()
        let point = GeometryPoint(id: entity(0xD), label: "D", definition: FreePointDefinition(
            x: try exact(1), y: try exact(1)
        ))
        let circle = GeometryCircle(id: entity(0xE), label: "E", definition: CircleThroughPointsDefinition(
            center: PointReference(point.id), through: PointReference(entity(0xF))
        ))

        #expect(throws: GeometryContentError<EntityID>.missingReference(PointReference(entity(0xF)))) {
            try session.addObjects(points: [point], circles: [circle], basedOn: .initial)
        }
        #expect(session.history.current.revision == .initial)
        #expect(session.history.current.content.geometry.points.contains(where: { $0.id == point.id }) == false)
        #expect(session.history.current.content.geometry.circles.contains(where: { $0.id == circle.id }) == false)
    }

    @Test func spatialPointCreationCommitsAndReopensThroughDocumentAdmission() throws {
        let source = try archive()
        var session = try GeometryArchiveAdmission.open(source).installEditable()
        let space = SpatialSpace(id: entity(0xE), label: "World",
                                 frame: SpatialCoordinateFrame(unitSymbol: "m"))
        let point = GeometrySpatialPoint(
            id: entity(0xD), label: "P",
            definition: SpatialFreePointDefinition(space: SpatialSpaceReference(space.id),
                                                  x: try exact(1), y: try exact(2), z: try exact(3))
        )

        let committed = try session.addSpatialPoint(point, in: space, basedOn: .initial)
        #expect(committed.revision.rawValue == 1)
        #expect(session.history.canUndo)
        let afterPlanarEdit = try session.updatePoint(entity(0xA), x: exact(9), y: exact(8),
                                                     basedOn: committed.revision)
        #expect(afterPlanarEdit.revision.rawValue == 2)
        #expect(afterPlanarEdit.content.geometry.spatialSpaces == [space])
        #expect(afterPlanarEdit.content.geometry.spatialPoints == [point])
        let publishable = try session.validateArchiveSnapshotForPublication()
        let archiveBytes = try SnapshotArchive.encode(publishable)
        let reopenedSnapshot = try SnapshotArchive.decodeTransfer(archiveBytes)
        let reopened = try GeometryArchiveAdmission.open(reopenedSnapshot)
        #expect(reopened.admission.editableInstallEligibility == .eligible)
        #expect(try reopened.geometry?.resolvedSpatialPoint(SpatialPointReference(entity(0xD))).space == space)
        #expect(reopened.geometry?.spatialPoints.first?.definition.z == (try exact(3)))
        #expect(reopened.geometry?.points.first { $0.id == entity(0xA) }?.definition.x == (try exact(9)))
    }

    @Test func spatialPointDeletionUndoAndRedoStayInOneDocumentHistory() throws {
        var session = try GeometryArchiveAdmission.open(archive()).installEditable()
        let space = SpatialSpace(id: entity(0xE), label: "World",
                                 frame: SpatialCoordinateFrame(unitSymbol: "m"))
        let point = GeometrySpatialPoint(
            id: entity(0xD), label: "P",
            definition: SpatialFreePointDefinition(space: SpatialSpaceReference(space.id),
                                                  x: try exact(1), y: try exact(2), z: try exact(3))
        )

        let added = try session.addSpatialPoint(point, in: space, basedOn: .initial)
        let removed = try session.removeSpatialPoint(point.id, basedOn: added.revision)
        #expect(removed.revision.rawValue == 2)
        #expect(removed.content.geometry.spatialPoints.isEmpty)
        #expect(removed.content.geometry.spatialSpaces == [space])

        let undone = try session.undo(basedOn: removed.revision)
        #expect(undone.revision.rawValue == 3)
        #expect(undone.content.geometry.spatialPoints == [point])
        #expect(session.history.canRedo)

        let redone = try session.redo(basedOn: undone.revision)
        #expect(redone.revision.rawValue == 4)
        #expect(redone.content.geometry.spatialPoints.isEmpty)
        #expect(redone.content.geometry.spatialSpaces == [space])
        let persisted = try SnapshotArchive.decodeTransfer(SnapshotArchive.encode(
            session.validateArchiveSnapshotForPublication()
        ))
        let reopened = try GeometryArchiveAdmission.open(persisted)
        #expect(reopened.admission.editableInstallEligibility == .eligible)
        #expect(reopened.geometry?.spatialPoints.isEmpty == true)
        #expect(reopened.geometry?.spatialSpaces == [space])
    }

    @Test func spatialPointCoordinateEditKeepsIdentityAndSupportsHistoryAndReopen() throws {
        var session = try GeometryArchiveAdmission.open(archive()).installEditable()
        let space = SpatialSpace(id: entity(0xE), label: "World",
                                 frame: SpatialCoordinateFrame(unitSymbol: "m"))
        let point = GeometrySpatialPoint(
            id: entity(0xD), label: "P",
            definition: SpatialFreePointDefinition(space: SpatialSpaceReference(space.id),
                                                  x: try exact(1), y: try exact(2), z: try exact(3))
        )
        let added = try session.addSpatialPoint(point, in: space, basedOn: .initial)
        let moved = try session.updateSpatialPoint(point.id, x: exact(-5), y: exact(7), z: exact(11),
                                                   basedOn: added.revision)
        #expect(moved.revision.rawValue == 2)
        #expect(moved.content.geometry.spatialPoints == [GeometrySpatialPoint(
            id: point.id, label: point.label,
            definition: SpatialFreePointDefinition(space: point.definition.space,
                                                  x: try exact(-5), y: try exact(7), z: try exact(11))
        )])
        #expect(moved.content.geometry.spatialSpaces == [space])

        let undone = try session.undo(basedOn: moved.revision)
        #expect(undone.content.geometry.spatialPoints == [point])
        let redone = try session.redo(basedOn: undone.revision)
        #expect(redone.content.geometry.spatialPoints.first?.id == point.id)
        #expect(redone.content.geometry.spatialPoints.first?.label == point.label)
        #expect(redone.content.geometry.spatialPoints.first?.definition.x == (try exact(-5)))

        let persisted = try SnapshotArchive.decodeTransfer(SnapshotArchive.encode(
            session.validateArchiveSnapshotForPublication()
        ))
        let reopened = try GeometryArchiveAdmission.open(persisted)
        #expect(reopened.admission.editableInstallEligibility == .eligible)
        #expect(reopened.geometry?.spatialPoints.first?.definition.z == (try exact(11)))
        #expect(reopened.geometry?.spatialSpaces == [space])
    }

    @Test func geometryV2CodecRoundTripsSpatialPointAndItsSpace() throws {
        let documentID = DocumentID(rawValue: UUID(uuidString: "D0400000-0000-4000-8000-000000000001")!)
        let planar = try geometry(documentID: documentID)
        let spatialPoint = GeometrySpatialPoint(
            id: entity(0xD), label: "S",
            definition: SpatialFreePointDefinition(
                space: SpatialSpaceReference(entity(0xE)),
                x: try exact(1), y: try exact(2), z: try exact(3)
            )
        )
        let spatialSpace = SpatialSpace(id: entity(0xE), label: "World",
                                        frame: SpatialCoordinateFrame(unitSymbol: "m"))
        let content = try GeometryContent(
            points: planar.points,
            spatialPoints: [spatialPoint],
            spatialSpaces: [spatialSpace],
            circles: planar.circles
        )

        let payload = try GeometryPartitionCodec.encode(content, ownerDocumentID: documentID)
        #expect(payload.version == 3)
        let restored = try GeometryPartitionCodec.decode(payload, ownerDocumentID: documentID)
        #expect(restored == content)
        #expect(try restored.resolvedSpatialPoint(SpatialPointReference(entity(0xD))).space == spatialSpace)
    }

    @Test func geometryCodecStillReadsLegacyV1PlanarPayloads() throws {
        let documentID = DocumentID(rawValue: UUID(uuidString: "D0400000-0000-4000-8000-000000000001")!)
        let legacyJSON: [String: Any] = [
            "ownerDocumentID": documentID.rawValue.uuidString,
            "points": [["id": entity(0xA).rawValue.uuidString, "label": "A",
                        "xNumerator": 2, "xDenominator": 1, "yNumerator": 3, "yDenominator": 1]],
            "circles": [],
        ]
        let payload = DocumentPartitionPayload(identifier: GeometryPartitionCodec.identifier,
                                       contentType: GeometryPartitionCodec.contentType,
                                       version: 1,
                                       bytes: Array(try JSONSerialization.data(withJSONObject: legacyJSON,
                                                                              options: [.sortedKeys])))

        let restored = try GeometryPartitionCodec.decode(payload, ownerDocumentID: documentID)
        #expect(restored.points.count == 1)
        #expect(restored.points[0].definition.x == (try exact(2)))
        #expect(restored.spatialPoints.isEmpty)
        #expect(restored.spatialSpaces.isEmpty)
    }

    @Test func geometryV3PreservesApproximateCoordinateEvidenceAndLocalSlots() throws {
        let documentID = DocumentID(rawValue: entity(0x70).rawValue)
        let xSlot = entity(0x71).rawValue
        let ySlot = entity(0x72).rawValue
        let approximate = ApproximateFreePointDefinition(
            x: try ApproximatePlanarCoordinate(representative: 0.125, uncertainty: .absoluteBound(0.001),
                                               source: .screenDrag, localSymbolSlot: xSlot),
            y: try ApproximatePlanarCoordinate(representative: -4.5, source: .numericEditor,
                                               localSymbolSlot: ySlot)
        )
        let content = try GeometryContent(
            points: [GeometryPoint(id: entity(0x73), label: "A", definition: approximate)],
            circles: []
        )

        let payload = try GeometryPartitionCodec.encode(content, ownerDocumentID: documentID)
        #expect(payload.version == 3)
        let restored = try GeometryPartitionCodec.decode(payload, ownerDocumentID: documentID)
        #expect(restored == content)
        #expect(restored.approximateCoordinateBindings.map(\.localSymbolSlot) == [xSlot, ySlot])
    }

    @Test func geometryCodecStillReadsLegacyV2PlanarAndSpatialPayloads() throws {
        let documentID = DocumentID(rawValue: entity(0x74).rawValue)
        let legacyJSON: [String: Any] = [
            "ownerDocumentID": documentID.rawValue.uuidString,
            "points": [["id": entity(0x75).rawValue.uuidString, "label": "A",
                        "xNumerator": 1, "xDenominator": 2, "yNumerator": 3, "yDenominator": 4]],
            "circles": [], "spatialSpaces": [], "spatialPoints": []
        ]
        let payload = DocumentPartitionPayload(identifier: GeometryPartitionCodec.identifier,
            contentType: GeometryPartitionCodec.contentType, version: 2,
            bytes: Array(try JSONSerialization.data(withJSONObject: legacyJSON, options: [.sortedKeys])))

        let restored = try GeometryPartitionCodec.decode(payload, ownerDocumentID: documentID)
        #expect(restored.points.first?.exactDefinition == FreePointDefinition(
            x: try ExactNumber(numerator: 1, denominator: 2),
            y: try ExactNumber(numerator: 3, denominator: 4)))
    }

    @Test func independentOpaqueContentAllowsTypedEditAndRecomputedFullResave() throws {
        let source = try archive()
        let candidate = try GeometryArchiveAdmission.open(source)
        #expect(candidate.admission.canReadKnownContent)
        #expect(candidate.admission.editableInstallEligibility == .eligible)
        #expect(candidate.admission.decodeEligibility == .eligible)
        #expect(candidate.admission.preserveEligibility == .eligible)
        #expect(candidate.admission.editEligibility == .eligible)
        #expect(candidate.admission.fullResaveEligibility == .eligible)
        #expect(candidate.admission.partitions.first { $0.identifier == "future.partition" }?.kind == .opaquePreserved)
        #expect(candidate.admission.partitions.first { $0.identifier == GeometryArchiveAdmission.manifestIdentifier }?.kind == .typedKnown)
        let oldFuture = try #require(source.content.first { $0.identifier == "future.partition" })
        let oldResource = try #require(source.content.first { $0.identifier == "future.resource" })

        var session = try candidate.installEditable()
        let updated = try session.updatePoint(entity(0xA), x: exact(9), y: exact(7), basedOn: .initial)
        #expect(updated.revision.rawValue == 1)
        #expect(updated.content.geometry.points.first { $0.id == entity(0xA) }?.definition.x == (try exact(9)))
        #expect(updated.content.geometry.circles.first?.definition.center.key == entity(0xA))
        #expect(session.admission.fullResaveEligibility == .eligible)
        let saved = try session.validateArchiveSnapshotForPublication()
        #expect(saved.content.first { $0.identifier == "future.partition" } == oldFuture)
        #expect(saved.content.first { $0.identifier == "future.resource" } == oldResource)
        #expect(try GeometryPartitionCodec.decode(
            try #require(saved.content.first { $0.identifier == "geometry" }), ownerDocumentID: saved.documentID
        ).resolvedCircle(entity(0xC)).center.id == entity(0xA))
    }

    @Test func unknownAdmissionFieldPreservesBytesButDisablesAuthorization() throws {
        let source = try archive(includeAdmissionFutureField: true)
        let sourceManifest = try #require(source.content.first { $0.identifier == GeometryArchiveAdmission.manifestIdentifier })
        let candidate = try GeometryArchiveAdmission.open(source)

        #expect(candidate.geometry != nil)
        #expect(candidate.admission.canReadKnownContent)
        #expect(candidate.admission.partitions.first { $0.identifier == GeometryArchiveAdmission.manifestIdentifier }?.kind == .opaquePreserved)
        #expect(candidate.admission.editEligibility == .denied(.impactUnknown))
        #expect(candidate.admission.fullResaveEligibility != .eligible)
        #expect(candidate.opaquePartitions.first { $0.identifier == GeometryArchiveAdmission.manifestIdentifier } == sourceManifest)

        var session = try candidate.installEditable()
        let before = session.history.current
        #expect(throws: GeometryArchiveAdmissionError.geometryNotEditable) {
            try session.updatePoint(entity(0xA), x: exact(9), y: exact(7), basedOn: .initial)
        }
        #expect(session.history.current == before)
        #expect(session.admission.editEligibility == .denied(.impactUnknown))
        #expect(session.admission.fullResaveEligibility != .eligible)
        #expect(throws: GeometryArchiveAdmissionError.unsafeToResave(.resourceManifestIncomplete)) {
            try session.captureForPublication(to: SaveDestinationIdentity(token: "/documents/unknown-control.emathica"))
        }
        #expect(throws: GeometryArchiveAdmissionError.unsafeToResave(.resourceManifestIncomplete)) {
            try session.validateArchiveSnapshotForPublication()
        }
        #expect(session.archiveSnapshot.content.first { $0.identifier == GeometryArchiveAdmission.manifestIdentifier } == sourceManifest)
    }

    @Test func unsupportedAdmissionSchemaIsPreservedButCannotAuthorize() throws {
        let source = try archive(admissionVersion: GeometryArchiveAdmission.manifestVersion + 1)
        let candidate = try GeometryArchiveAdmission.open(source)
        #expect(candidate.geometry != nil)
        #expect(candidate.admission.canReadKnownContent)
        #expect(candidate.admission.partitions.first { $0.identifier == GeometryArchiveAdmission.manifestIdentifier }?.kind == .opaquePreserved)
        #expect(candidate.admission.editEligibility == .denied(.impactUnknown))
        #expect(candidate.admission.fullResaveEligibility != .eligible)
    }

    @Test func impactUnknownAndKnownAffectedRejectWithoutCommitting() throws {
        let blocked: [(GeometryAdmissionRecord.Relationship, AdmissionDenial)] = [
            (.unknown, .impactUnknown),
            (.referencesGeometryEntities([entity(0xA).rawValue]), .knownAffectedWithoutRewrite),
        ]
        for (relationship, denial) in blocked {
            let source = try archive(relationship: relationship)
            let candidate = try GeometryArchiveAdmission.open(source)
            var session = try candidate.installEditable()
            #expect(candidate.admission.canReadKnownContent)
            #expect(candidate.admission.editEligibility != .eligible)
            let before = session.history.current
            #expect(throws: GeometryArchiveAdmissionError.geometryNotEditable) {
                try session.updatePoint(entity(0xA), x: exact(2), y: exact(2), basedOn: .initial)
            }
            #expect(session.history.current == before)
            #expect(session.admission.fullResaveEligibility != .eligible)
            #expect(throws: GeometryArchiveAdmissionError.unsafeToResave(denial)) {
                try session.captureForPublication(to: SaveDestinationIdentity(token: "/documents/blocked.emathica"))
            }
        }

        let unrelatedReference = try archive(relationship: .referencesGeometryEntities([entity(0xB).rawValue]))
        let candidate = try GeometryArchiveAdmission.open(unrelatedReference)
        var session = try candidate.installEditable()
        let updated = try session.updatePoint(entity(0xA), x: exact(4), y: exact(5), basedOn: .initial)
        #expect(updated.revision.rawValue == 1)
        #expect(session.admission.fullResaveEligibility == .eligible)
    }

    @Test func unknownGeometryFieldMakesWholeGeometryOpaque() throws {
        let source = try archive(includeGeometryFutureField: true)
        let candidate = try GeometryArchiveAdmission.open(source)
        #expect(candidate.geometry == nil)
        #expect(candidate.admission.partitions.first { $0.identifier == "geometry" }?.kind == .opaquePreserved)
        #expect(candidate.opaquePartitions.first { $0.identifier == "geometry" } == source.content.first { $0.identifier == "geometry" })
        // The control record is itself understood; the Geometry domain payload is not installed as typed content.
        #expect(candidate.admission.partitions.first { $0.identifier == GeometryArchiveAdmission.manifestIdentifier }?.kind == .typedKnown)
        #expect(throws: GeometryArchiveAdmissionError.geometryNotEditable) { try candidate.installEditable() }
    }

    @Test func malformedKnownGeometryPayloadIsIncompatibleNotOpaqueOrEmpty() throws {
        let source = try archive()
        let payloads = source.content.map { payload in
            payload.identifier == GeometryPartitionCodec.identifier
                ? DocumentPartitionPayload(identifier: payload.identifier, contentType: payload.contentType,
                                   version: payload.version, bytes: [0xFF])
                : payload
        }
        let malformed = DocumentSnapshot(documentID: source.documentID, revision: source.revision, content: payloads)
        let candidate = try GeometryArchiveAdmission.open(malformed)

        #expect(candidate.geometry == nil)
        #expect(candidate.admission.partitions.first { $0.identifier == GeometryPartitionCodec.identifier }?.kind == .incompatible)
        #expect(throws: GeometryArchiveAdmissionError.geometryNotEditable) { try candidate.installEditable() }
    }

    @Test func malformedAdmissionMetadataIsIncompatible() throws {
        let source = try archive(malformedAdmission: true)
        let candidate = try GeometryArchiveAdmission.open(source)
        #expect(candidate.admission.partitions.first { $0.identifier == GeometryArchiveAdmission.manifestIdentifier }?.kind == .incompatible)
        #expect(candidate.admission.editableInstallEligibility == .denied(.invalidDomainPayload))
        #expect(candidate.admission.fullResaveEligibility == .denied(.invalidDomainPayload))
        #expect(throws: GeometryArchiveAdmissionError.geometryNotEditable) { try candidate.installEditable() }
        #expect(candidate.opaquePartitions.first { $0.identifier == GeometryArchiveAdmission.manifestIdentifier } == source.content.first { $0.identifier == GeometryArchiveAdmission.manifestIdentifier })
    }

    @Test func requiredUnsupportedPartitionBlocksEditableInstall() throws {
        let source = try archive(required: ["future.partition"])
        let candidate = try GeometryArchiveAdmission.open(source)
        #expect(candidate.admission.canReadKnownContent)
        #expect(candidate.admission.partitions.first { $0.identifier == "future.partition" }?.kind == .unsupportedRequired)
        #expect(candidate.admission.editableInstallEligibility == .denied(.requiredPartitionUnsupported))
        #expect(throws: GeometryArchiveAdmissionError.requiredPartitionUnsupported("future.partition")) {
            try candidate.installEditable()
        }
    }

    @Test func missingResourceKeepsKnownReadButDeniesFullResave() throws {
        let source = try archive(includeResource: false)
        let candidate = try GeometryArchiveAdmission.open(source)
        #expect(candidate.admission.canReadKnownContent)
        #expect(candidate.admission.editEligibility == .eligible)
        #expect(candidate.admission.fullResaveEligibility == .denied(.requiredResourceMissing("future.resource")))
        var session = try candidate.installEditable()
        _ = try session.updatePoint(entity(0xA), x: exact(8), y: exact(8), basedOn: .initial)
        #expect(session.admission.fullResaveEligibility == .denied(.requiredResourceMissing("future.resource")))
        #expect(throws: GeometryArchiveAdmissionError.unsafeToResave(.requiredResourceMissing("future.resource"))) {
            try session.validateArchiveSnapshotForPublication()
        }
    }

    @Test func admissionIsBoundToExactPayloadDescriptorAndEvidence() throws {
        let source = try archive()
        let candidate = try GeometryArchiveAdmission.open(source)
        let changedPayloads = source.content.map { payload in
            payload.identifier == "future.partition"
                ? DocumentPartitionPayload(identifier: payload.identifier, contentType: payload.contentType,
                                   version: payload.version + 1, bytes: payload.bytes)
                : payload
        }
        let changed = DocumentSnapshot(documentID: source.documentID, revision: source.revision, content: changedPayloads)
        let evidence = ArchiveAdmissionEvidence(
            impact: .completeKnownIndependent,
            requiredResourceIdentifiers: ["future.resource"],
            resourceManifestComplete: true
        )
        #expect(candidate.admission.validateFreshness(for: persistenceSnapshot(changed), evidence: evidence) == .denied(.staleAdmission))
    }
}

@Suite("Circle semantic state with Document history and reopen")
struct CircleSemanticPersistenceTests {
    private var pointA: EntityID { entity(0xA) }
    private var pointB: EntityID { entity(0xB) }
    private var circleC: EntityID { entity(0xC) }

    private func exact(_ value: Int64) throws -> ExactNumber { try ExactNumber(numerator: value) }

    private func makeCircleContent() throws -> GeometryContent<EntityID> {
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

    private func movedThroughPoint(_ content: GeometryContent<EntityID>, x: Int64, y: Int64) throws -> GeometryContent<EntityID> {
        let points = try content.points.map { point in
            guard point.id == pointB else { return point }
            return GeometryPoint(id: point.id, label: point.label, definition: FreePointDefinition(
                x: try exact(x), y: try exact(y)
            ))
        }
        return try GeometryContent(points: points, circles: content.circles)
    }

    private func roundTrip(_ content: GeometryContent<EntityID>, documentID: DocumentID) throws -> GeometryContent<EntityID> {
        let payload = try GeometryPartitionCodec.encode(content, ownerDocumentID: documentID)
        let archive = try SnapshotArchive.encode(DocumentSnapshot(
            documentID: documentID, revision: DocumentRevision(rawValue: 7), content: [payload]
        ))
        let restoredArchive = try SnapshotArchive.decodeTransfer(archive)
        let restoredPayload = try #require(restoredArchive.content.first)
        return try GeometryPartitionCodec.decode(restoredPayload, ownerDocumentID: restoredArchive.documentID)
    }

    @Test func regularAndDegenerateValuesSurviveReopenAndRecomputeClassification() throws {
        let regular = try makeCircleContent()
        #expect(try regular.evaluateCircle(circleC).state == .regularCircle(radius: .number(ExactNumber(numerator: 5))))
        let regularRestored = try roundTrip(regular, documentID: DocumentID())
        #expect(regularRestored.circles == regular.circles)
        #expect(try regularRestored.evaluateCircle(circleC).state == .regularCircle(radius: .number(ExactNumber(numerator: 5))))

        let degenerate = try movedThroughPoint(regular, x: 0, y: 0)
        #expect(try degenerate.evaluateCircle(circleC).state == .degenerateZeroRadius(radius: ExactNumber(numerator: 0)))
        let degenerateRestored = try roundTrip(degenerate, documentID: DocumentID())
        #expect(degenerateRestored.circles == regular.circles)
        #expect(try degenerateRestored.evaluateCircle(circleC).state == .degenerateZeroRadius(radius: ExactNumber(numerator: 0)))
    }

    @Test func historyMoveUndoRedoRecomputesStateWithoutChangingCircleAuthority() throws {
        let regular = try makeCircleContent()
        var history = DocumentHistory(content: regular)
        let circleDefinition = try #require(regular.circles.first)
        #expect(try history.current.content.evaluateCircle(circleC).state == .regularCircle(radius: .number(ExactNumber(numerator: 5))))

        let degenerate = try movedThroughPoint(regular, x: 0, y: 0)
        let committed = try history.commit(degenerate, basedOn: history.current.revision)
        #expect(committed.revision.rawValue == 1)
        #expect(history.canUndo)
        #expect(committed.content.points.first { $0.id == pointA } == regular.points.first { $0.id == pointA })
        #expect(committed.content.points.first { $0.id == pointB }?.exactDefinition == FreePointDefinition(
            x: try exact(0), y: try exact(0)
        ))
        #expect(committed.content.circles.first == circleDefinition)
        #expect(try committed.content.evaluateCircle(circleC).state == .degenerateZeroRadius(radius: ExactNumber(numerator: 0)))

        let undone = try history.undo(basedOn: history.current.revision)
        #expect(undone.revision.rawValue == 2)
        #expect(!history.canUndo && history.canRedo)
        #expect(try undone.content.evaluateCircle(circleC).state == .regularCircle(radius: .number(ExactNumber(numerator: 5))))
        let redone = try history.redo(basedOn: history.current.revision)
        #expect(redone.revision.rawValue == 3)
        #expect(redone.content.circles.first == circleDefinition)
        #expect(try redone.content.evaluateCircle(circleC).state == .degenerateZeroRadius(radius: ExactNumber(numerator: 0)))
    }

    @Test func missingReferenceSurvivesReopenAndSameNameDoesNotRebind() throws {
        let original = try makeCircleContent()
        let missing = try original.removingPoint(pointB)
        let restoredMissing = try roundTrip(missing, documentID: DocumentID())
        #expect(restoredMissing.circles.first?.id == circleC)
        #expect(restoredMissing.circles.first?.definition.through.key == pointB)
        #expect(try restoredMissing.evaluateCircle(circleC).state == .missingReference(PointReference(pointB)))

        let replacement = GeometryPoint(
            id: entity(0xB1), label: "B",
            definition: FreePointDefinition(x: try exact(3), y: try exact(4))
        )
        let withReplacement = try GeometryContent(points: missing.points + [replacement], circles: missing.circles)
        #expect(try withReplacement.evaluateCircle(circleC).state == .missingReference(PointReference(pointB)))

        let restoredOriginalIdentity = GeometryPoint(
            id: pointB, label: "Restored B",
            definition: FreePointDefinition(x: try exact(3), y: try exact(4))
        )
        let repairedByExplicitIdentity = try GeometryContent(
            points: missing.points + [restoredOriginalIdentity], circles: missing.circles
        )
        #expect(try repairedByExplicitIdentity.evaluateCircle(circleC).state == .regularCircle(radius: .number(ExactNumber(numerator: 5))))
        let reopenedRestoredIdentity = try roundTrip(repairedByExplicitIdentity, documentID: DocumentID())
        #expect(try reopenedRestoredIdentity.evaluateCircle(circleC).state == .regularCircle(radius: .number(ExactNumber(numerator: 5))))
        #expect(try missing.evaluateCircle(circleC).state == .missingReference(PointReference(pointB)))
    }
}

private func persistenceSnapshot(_ snapshot: DocumentSnapshot<[DocumentPartitionPayload]>) -> DocumentSnapshot<[PartitionPayload]> {
    DocumentSnapshot(documentID: snapshot.documentID, revision: snapshot.revision, content: snapshot.content.map {
        PartitionPayload(identifier: $0.identifier, contentType: $0.contentType, version: $0.version, bytes: $0.bytes)
    })
}
