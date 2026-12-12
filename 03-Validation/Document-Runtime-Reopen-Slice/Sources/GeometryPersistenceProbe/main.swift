import DocumentModel
import DocumentRuntime
import Foundation
import Geometry
import MathSemantics
import Persistence
import ReopenSupport

struct GeometryProof: Codable, Equatable {
    let documentID: String
    let revision: UInt64
    let pointObjectIDs: [String]
    let circleObjectIDs: [String]
    let duplicatePointLabelsRemainDistinct: Bool
    let circleReferencesResolveToPersistedObjects: Bool
    let copiedCircleReferencesCopiedPoints: Bool
    let copiedObjectsHaveFreshIDs: Bool
    let deletingPointPreservesMissingReference: Bool
    let oldCallbackRejectedAfterRuntimeReplacement: Bool
}

struct CrossDocumentCopyProof: Codable, Equatable {
    let sourceDocumentID: String
    let sourceOwnerPartition: String
    let destinationDocumentID: String
    let destinationRevision: UInt64
    let destinationOwnerPartition: String
    let documentOwnersDistinct: Bool
    let partitionOwnerKeysDistinct: Bool
    let copiedCenterReferenceID: String
    let copiedThroughReferenceID: String
    let sourceObjectIDs: [String]
    let copiedPointIDs: [String]
    let copiedCircleIDs: [String]
    let internalReferencesRewritten: Bool
    let sourceObjectsNotPresentInDestination: Bool
    let destinationReopensWithoutSource: Bool
    let deleteKeepsMissingReferenceWithoutNameRebinding: Bool
}

func makeCommittedGeometry() throws -> (DocumentID, DocumentHistory<GeometryContent<EntityID>>) {
    let documentID = DocumentID(rawValue: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!)
    let initial = try GeometryReopenFixture.make()
    var history = DocumentHistory(content: initial, documentID: documentID)
    let extra = GeometryPoint(
        id: EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000014")!),
        label: "D",
        definition: FreePointDefinition(x: try MathSemantics.ExactNumber(numerator: 1),
                                        y: try MathSemantics.ExactNumber(numerator: 2))
    )
    let s1 = try GeometryContent(points: initial.points + [extra], circles: initial.circles)
    let snapshot1 = try history.commit(s1, basedOn: history.current.revision)
    let copiedIDs: [EntityID: EntityID] = [
        EntityID(rawValue: GeometryReopenFixture.ids.a): EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000020")!),
        EntityID(rawValue: GeometryReopenFixture.ids.b): EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000021")!),
        EntityID(rawValue: GeometryReopenFixture.ids.c): EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000022")!),
    ]
    let copied = try snapshot1.content.copying(Set(copiedIDs.keys)) { copiedIDs[$0]! }
    try history.commit(copied.content, basedOn: snapshot1.revision)
    return (documentID, history)
}

func inspect(_ snapshot: DocumentSnapshot<GeometryContent<EntityID>>) throws -> GeometryProof {
    let ids = GeometryReopenFixture.ids
    let originalCircle = EntityID(rawValue: ids.c)
    let copiedCircle = EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000022")!)
    let original = try snapshot.content.resolvedCircle(originalCircle)
    let copied = try snapshot.content.resolvedCircle(copiedCircle)
    let labelsRemainDistinct = original.center.label == original.through.label && original.center.id != original.through.id
    let copiedReferences = copied.center.id == EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000020")!)
        && copied.through.id == EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000021")!)
    let deleted = try snapshot.content.removingPoint(EntityID(rawValue: ids.b))
    let missingReferenceRemains: Bool
    do {
        _ = try deleted.resolvedCircle(originalCircle)
        missingReferenceRemains = false
    } catch GeometryContentError<EntityID>.missingReference(let reference) {
        missingReferenceRemains = reference.key == EntityID(rawValue: ids.b)
    }

    let restoredHistory = DocumentHistory(restoring: snapshot)
    let replacedRuntime = DocumentHistory(restoring: snapshot)
    var oldCallbackRejected = false
    do { try replacedRuntime.validateCallback(restoredHistory.callbackBasis) }
    catch DocumentHistoryError.staleRuntimeInstance { oldCallbackRejected = true }

    return GeometryProof(
        documentID: snapshot.documentID.rawValue.uuidString,
        revision: snapshot.revision.rawValue,
        pointObjectIDs: snapshot.content.points.map { $0.id.rawValue.uuidString }.sorted(),
        circleObjectIDs: snapshot.content.circles.map { $0.id.rawValue.uuidString }.sorted(),
        duplicatePointLabelsRemainDistinct: labelsRemainDistinct,
        circleReferencesResolveToPersistedObjects: original.center.id == EntityID(rawValue: ids.a)
            && original.through.id == EntityID(rawValue: ids.b),
        copiedCircleReferencesCopiedPoints: copiedReferences,
        copiedObjectsHaveFreshIDs: copied.center.id != original.center.id
            && copied.through.id != original.through.id && copied.circle.id != original.circle.id,
        deletingPointPreservesMissingReference: missingReferenceRemains,
        oldCallbackRejectedAfterRuntimeReplacement: oldCallbackRejected
    )
}

func makeCrossDocumentDestination() throws -> DocumentHistory<GeometryContent<EntityID>> {
    let sourceDocumentID = DocumentID(rawValue: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!)
    let source = DocumentHistory(content: try GeometryReopenFixture.make(), documentID: sourceDocumentID)
    let sourceOwner = PersistedGeometryOwnerReference(documentID: sourceDocumentID.rawValue, partitionKey: "geometry.source")
    let destinationDocumentID = DocumentID(rawValue: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!)
    let destinationOwner = PersistedGeometryOwnerReference(documentID: destinationDocumentID.rawValue, partitionKey: "geometry.destination")
    let decoy = GeometryPoint(
        id: EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000030")!),
        label: "P",
        definition: FreePointDefinition(x: try ExactNumber(numerator: 8), y: try ExactNumber(numerator: 8))
    )
    var destination = DocumentHistory(
        content: try GeometryContent(points: [decoy], circles: []),
        documentID: destinationDocumentID
    )
    let sourceIDs = GeometryReopenFixture.ids
    let selected: Set<EntityID> = [
        EntityID(rawValue: sourceIDs.a),
        EntityID(rawValue: sourceIDs.b),
        EntityID(rawValue: sourceIDs.c),
    ]
    let outcome = GeometryCrossDocumentCopier.copy(
        sourceHistory: source,
        basedOn: source.callbackBasis,
        sourceOwner: sourceOwner,
        destinationOwner: destinationOwner,
        destination: destination.current.content,
        selection: selected,
        assigning: { sourceID in
            let raw: UUID
            if sourceID.rawValue == sourceIDs.a {
                raw = UUID(uuidString: "00000000-0000-0000-0000-000000000040")!
            } else if sourceID.rawValue == sourceIDs.b {
                raw = UUID(uuidString: "00000000-0000-0000-0000-000000000041")!
            } else {
                raw = UUID(uuidString: "00000000-0000-0000-0000-000000000042")!
            }
            return EntityID(rawValue: raw)
        }
    )
    guard case .copied(let copied, _, _, _) = outcome else {
        throw GeometryPersistenceError.malformedPayload
    }
    _ = try destination.commit(copied, basedOn: destination.current.revision)
    return destination
}

func inspectCrossDocumentDestination(
    _ snapshot: DocumentSnapshot<GeometryContent<EntityID>>
) throws -> CrossDocumentCopyProof {
    let sourceDocumentID = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
    let sourceOwner = PersistedGeometryOwnerReference(documentID: sourceDocumentID, partitionKey: "geometry.source")
    let destinationOwner = PersistedGeometryOwnerReference(
        documentID: snapshot.documentID.rawValue,
        partitionKey: "geometry.destination"
    )
    let copiedA = EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000040")!)
    let copiedB = EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000041")!)
    let copiedC = EntityID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000042")!)
    let source = GeometryReopenFixture.ids
    let sourceIDs: Set<EntityID> = [
        EntityID(rawValue: source.a),
        EntityID(rawValue: source.b),
        EntityID(rawValue: source.c),
    ]
    let resolved = try snapshot.content.resolvedCircle(copiedC)
    let rewritten = resolved.center.id == copiedA && resolved.through.id == copiedB
    let copiedIDs = Set(snapshot.content.points.map(\.id) + snapshot.content.circles.map(\.id))
    let noSourceObjects = sourceIDs.isDisjoint(with: copiedIDs)
    let afterDelete = try snapshot.content.removingPoint(copiedA)
    let missingWithoutRebinding: Bool
    do {
        _ = try afterDelete.resolvedCircle(copiedC)
        missingWithoutRebinding = false
    } catch GeometryContentError<EntityID>.missingReference(let reference) {
        missingWithoutRebinding = reference.key == copiedA
            && afterDelete.points.contains(where: { $0.label == "P" && $0.id != copiedA })
    }
    return CrossDocumentCopyProof(
        sourceDocumentID: sourceOwner.documentID.uuidString,
        sourceOwnerPartition: sourceOwner.partitionKey,
        destinationDocumentID: snapshot.documentID.rawValue.uuidString,
        destinationRevision: snapshot.revision.rawValue,
        destinationOwnerPartition: destinationOwner.partitionKey,
        documentOwnersDistinct: sourceOwner.documentID != destinationOwner.documentID,
        partitionOwnerKeysDistinct: sourceOwner.partitionKey != destinationOwner.partitionKey,
        copiedCenterReferenceID: resolved.circle.definition.center.key.rawValue.uuidString,
        copiedThroughReferenceID: resolved.circle.definition.through.key.rawValue.uuidString,
        sourceObjectIDs: sourceIDs.map(\.rawValue.uuidString).sorted(),
        copiedPointIDs: snapshot.content.points.map { $0.id.rawValue.uuidString }.sorted(),
        copiedCircleIDs: snapshot.content.circles.map { $0.id.rawValue.uuidString }.sorted(),
        internalReferencesRewritten: rewritten,
        sourceObjectsNotPresentInDestination: noSourceObjects,
        destinationReopensWithoutSource: rewritten && noSourceObjects,
        deleteKeepsMissingReferenceWithoutNameRebinding: missingWithoutRebinding
    )
}

let args = CommandLine.arguments
do {
    switch args[1] {
    case "seed":
        let (documentID, history) = try makeCommittedGeometry()
        let owner = PersistedGeometryOwnerReference(documentID: documentID.rawValue)
        let payload = try GeometryPartitionCodec.encode(history.current.content, owner: owner)
        let bytes = try SnapshotArchive.encode(DocumentSnapshot(
            documentID: documentID, revision: history.current.revision, content: [payload]
        ))
        try Data(bytes).write(to: URL(fileURLWithPath: args[2]))
        print(String(decoding: try JSONEncoder().encode(inspect(history.current)), as: UTF8.self))
    case "cross-copy-seed":
        let destination = try makeCrossDocumentDestination()
        let owner = PersistedGeometryOwnerReference(
            documentID: destination.current.documentID.rawValue,
            partitionKey: "geometry.destination"
        )
        let payload = try GeometryPartitionCodec.encode(destination.current.content, owner: owner)
        let bytes = try SnapshotArchive.encode(DocumentSnapshot(
            documentID: destination.current.documentID,
            revision: destination.current.revision,
            content: [payload]
        ))
        try Data(bytes).write(to: URL(fileURLWithPath: args[2]))
        print(String(decoding: try JSONEncoder().encode(inspectCrossDocumentDestination(destination.current)), as: UTF8.self))
    case "cross-copy-verify":
        let bytes = Array(try Data(contentsOf: URL(fileURLWithPath: args[2])))
        let archive = try SnapshotArchive.decode(bytes)
        guard archive.documentID.rawValue == UUID(uuidString: "20000000-0000-0000-0000-000000000002")!,
              let payload = archive.content.first, archive.content.count == 1 else {
            throw GeometryPersistenceError.malformedPayload
        }
        let owner = PersistedGeometryOwnerReference(documentID: archive.documentID.rawValue, partitionKey: "geometry.destination")
        let content = try GeometryPartitionCodec.decode(payload, expectedOwner: owner)
        let reopened = DocumentHistory(restoring: DocumentSnapshot(
            documentID: archive.documentID,
            revision: archive.revision,
            content: content
        ))
        let proof = try inspectCrossDocumentDestination(reopened.current)
        let encoded = try GeometryPartitionCodec.encode(reopened.current.content, owner: owner)
        let reencoded = try SnapshotArchive.encode(DocumentSnapshot(
            documentID: reopened.current.documentID,
            revision: reopened.current.revision,
            content: [encoded]
        ))
        precondition(reencoded == bytes, "destination Geometry archive changed after reopen")
        print(String(decoding: try JSONEncoder().encode(proof), as: UTF8.self))
    case "verify":
        let bytes = Array(try Data(contentsOf: URL(fileURLWithPath: args[2])))
        let archive = try SnapshotArchive.decode(bytes)
        guard let payload = archive.content.first, archive.content.count == 1 else {
            throw GeometryPersistenceError.malformedPayload
        }
        let owner = PersistedGeometryOwnerReference(documentID: archive.documentID.rawValue)
        let content = try GeometryPartitionCodec.decode(payload, expectedOwner: owner)
        let restored = DocumentHistory(restoring: DocumentSnapshot(
            documentID: archive.documentID, revision: archive.revision, content: content
        ))
        let proof = try inspect(restored.current)
        let encoded = try GeometryPartitionCodec.encode(restored.current.content, owner: owner)
        let reencoded = try SnapshotArchive.encode(DocumentSnapshot(
            documentID: restored.current.documentID, revision: restored.current.revision, content: [encoded]
        ))
        precondition(reencoded == bytes, "restored Geometry archive changed during re-encode")
        print(String(decoding: try JSONEncoder().encode(proof), as: UTF8.self))
    default:
        print("seed PATH | verify PATH | cross-copy-seed PATH | cross-copy-verify PATH")
        exit(2)
    }
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
