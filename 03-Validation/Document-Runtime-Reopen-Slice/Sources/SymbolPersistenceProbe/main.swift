import DocumentModel
import DocumentRuntime
import Foundation
import MathSemantics
import Persistence
import ReopenSupport

struct DiskProof: Codable, Equatable {
    let documentID: String
    let revision: UInt64
    let expressionBoundToExpectedDeclarations: Bool
    let singleXBoundToRestoredDeclaration: Bool
    let sineXBoundToRestoredDeclaration: Bool
    let repeatedXUsesSameRuntimeDeclaration: Bool
    let sameNameDeclarationsRemainDifferent: Bool
    let lookupStillReportsAmbiguousXAndUniqueA: Bool
    let conditionReferenceRestored: Bool
    let restoredScopeBasisIsRuntimeOnly: Bool
    let semanticHistoryHasNoPriorUndo: Bool
}

func proof(documentID: DocumentID, revision: DocumentRevision,
           value: RestoredSymbolExpressions, history: DocumentHistory<Expr>) throws -> DiskProof {
    let inspection = try SymbolReopenProof.inspect(value)
    return DiskProof(documentID: documentID.rawValue.uuidString, revision: revision.rawValue,
                     expressionBoundToExpectedDeclarations: inspection.expressionBoundToExpectedDeclarations,
                     singleXBoundToRestoredDeclaration: inspection.singleXBoundToRestoredDeclaration,
                     sineXBoundToRestoredDeclaration: inspection.sineXBoundToRestoredDeclaration,
                     repeatedXUsesSameRuntimeDeclaration: inspection.repeatedXUsesSameRuntimeDeclaration,
                     sameNameDeclarationsRemainDifferent: inspection.sameNameDeclarationsRemainDifferent,
                     lookupStillReportsAmbiguousXAndUniqueA: inspection.lookupStillReportsAmbiguousXAndUniqueA,
                     conditionReferenceRestored: inspection.conditionReferenceRestored,
                     restoredScopeBasisIsRuntimeOnly: inspection.restoredScopeBasisIsRuntimeOnly,
                     semanticHistoryHasNoPriorUndo: !history.canUndo && !history.canRedo)
}

let args = CommandLine.arguments
do {
    switch args[1] {
    case "seed":
        let fixture = try PlaneSymbolFixture.make()
        let payload = try fixture.payload()
        let documentID = DocumentID()
        let snapshot = DocumentSnapshot(documentID: documentID,
                                        revision: DocumentRevision(rawValue: 7),
                                        content: [payload])
        let bytes = try SnapshotArchive.encode(snapshot)
        try Data(bytes).write(to: URL(fileURLWithPath: args[2]))
        let value = try PlaneSymbolPersistence.decode(payload,
                                                      expectedScope: PlaneSymbolFixture.persistedScopeReference)
        let history = DocumentHistory(restoring: DocumentSnapshot(documentID: documentID,
                                                                   revision: snapshot.revision,
                                                                   content: value.expression))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        print(String(decoding: try encoder.encode(proof(documentID: documentID,
                                                        revision: snapshot.revision,
                                                        value: value, history: history)), as: UTF8.self))
    case "verify":
        let url = URL(fileURLWithPath: args[2])
        let bytes = Array(try Data(contentsOf: url))
        let archive = try SnapshotArchive.decode(bytes)
        guard archive.content.count == 1, let payload = archive.content.first else {
            throw SymbolPersistenceError.malformedPayload
        }
        let value = try PlaneSymbolPersistence.decode(payload,
                                                      expectedScope: PlaneSymbolFixture.persistedScopeReference)
        let history = DocumentHistory(restoring: DocumentSnapshot(documentID: archive.documentID,
                                                                   revision: archive.revision,
                                                                   content: value.expression))
        let verified = try proof(documentID: archive.documentID, revision: archive.revision,
                                 value: value, history: history)
        let reencodedPayload = try PlaneSymbolPersistence.encode(
            scopeRecord: value.scopeRecord, runtimeScope: value.scope,
            declarations: value.runtimeDeclarations, singleX: value.singleX,
            expression: value.expression, sineX: value.sineX,
            repeated: value.repeated, sameNameDistinct: value.sameNameDistinct,
            condition: value.condition
        )
        let reencodedSnapshot = DocumentSnapshot(documentID: archive.documentID,
                                                 revision: archive.revision,
                                                 content: [reencodedPayload])
        let reencodedBytes = try SnapshotArchive.encode(reencodedSnapshot)
        precondition(reencodedBytes == bytes,
                     "restored semantic correspondence did not re-encode identically")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        print(String(decoding: try encoder.encode(verified), as: UTF8.self))
    default:
        print("seed PATH | verify PATH")
        exit(2)
    }
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
