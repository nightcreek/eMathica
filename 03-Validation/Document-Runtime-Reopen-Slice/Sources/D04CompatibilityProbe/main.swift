import DocumentModel
import DocumentRuntime
import Foundation
import Geometry
import MathSemantics
import Notebook
import Persistence
import ReopenSupport

private let publisher = DurableFilePublisher()
private let fixedDocumentID = DocumentID(rawValue: UUID(uuidString: "D4040000-0000-4000-8000-000000000001")!)

private func require(_ condition: Bool, _ message: String) throws {
    guard condition else { throw ProbeError.assertion(message) }
}

private enum ProbeError: Error { case usage, assertion(String), verify(String) }

private func publish(_ snapshot: DocumentSnapshot<[PartitionPayload]>, to url: URL) throws {
    var history = DocumentHistory(restoring: snapshot)
    let destination = DurableFilePublisher.destinationIdentity(for: url)
    let capture = history.captureCommittedForSave(to: destination)
    let result = try publisher.publish(capture, to: url)
    _ = try publisher.acknowledge(capture, result: result, in: &history)
}

private func payload(_ identifier: String, in snapshot: DocumentSnapshot<[PartitionPayload]>) throws -> PartitionPayload {
    guard let value = snapshot.content.first(where: { $0.identifier == identifier }) else {
        throw ProbeError.verify("missing partition \(identifier)")
    }
    return value
}

private func readIndex(_ snapshot: DocumentSnapshot<[PartitionPayload]>) throws -> [String: Any] {
    let index = try payload("compatibility.index", in: snapshot)
    guard let value = try JSONSerialization.jsonObject(with: Data(index.bytes)) as? [String: Any] else {
        throw ProbeError.verify("malformed compatibility index")
    }
    return value
}

private func seedV2(_ path: String) throws {
    let snapshot = try D04V2Fixture.archive(documentID: fixedDocumentID)
    try publish(snapshot, to: URL(fileURLWithPath: path))
    print("seed-v2 revision=0 document=\(fixedDocumentID.rawValue.uuidString)")
}

/// V1 process: decode only recognized typed partitions, carry opaque bytes, then durable-save.
private func v1OpenEditResave(_ path: String) throws {
    let url = URL(fileURLWithPath: path)
    let source = try publisher.reopen(url)
    let opened = try D04V1CompatibilityReader.open(source)
    try require(opened.assessment.canReadKnownContent, "V1 could not read known content")
    try require(opened.assessment.editablePartitionIdentifiers.contains("notebook"), "independent Notebook edit denied")
    try require(opened.assessment.canResaveEntireArchive, "complete independent archive unexpectedly unsafe")
    var history = DocumentHistory(restoring: source)
    let updated = try opened.editingNotebook()
    let candidate = try history.commit(updated, basedOn: source.revision)
    let capture = history.captureCommittedForSave(to: DurableFilePublisher.destinationIdentity(for: url))
    let result = try publisher.publish(capture, to: url)
    _ = try publisher.acknowledge(capture, result: result, in: &history)
    print("v1-resaved revision=\(candidate.revision.rawValue) bytes=\(result.archiveByteCount) durable=\(result.receipt.status)")
}

/// Fresh verifier process models a V2 reopen after the V1 durable publication completed.
private func verifyV2AfterDowngrade(_ path: String) throws {
    let url = URL(fileURLWithPath: path)
    let snapshot = try publisher.reopen(url)
    try require(snapshot.revision.rawValue == 1, "expected V1 edit revision 1")
    try require(snapshot.documentID == fixedDocumentID, "document identity changed")
    try require(try readIndex(snapshot)["documentSchemaVersion"] as? Int == 2, "V1 implicitly downgraded V2 schema")

    let original = try D04V2Fixture.archive(documentID: fixedDocumentID)
    for id in ["future.partition", "resource.future-1", "validation.geometry", "plane-expression-with-scope"] {
        try require(try payload(id, in: snapshot) == payload(id, in: original), "opaque/identity payload changed: \(id)")
    }
    let notebook = try FixtureCodecs.notebook.decode(payload("notebook", in: snapshot))
    guard let formula = notebook.blocks.first?.formula else { throw ProbeError.verify("Notebook did not reopen") }
    try require(formula.content.last == .number("7"), "known V1 edit missing after reopen")

    let symbols = try PlaneSymbolPersistence.decode(
        payload("plane-expression-with-scope", in: snapshot),
        expectedScope: PlaneSymbolFixture.persistedScopeReference
    )
    let proof = try SymbolReopenProof.inspect(symbols)
    try require(proof.repeatedXUsesSameRuntimeDeclaration && proof.sameNameDeclarationsRemainDifferent,
                 "D01 declaration correspondence changed")
    try require(proof.restoredScopeBasisIsRuntimeOnly, "old runtime ScopeBasis was reused")
    print("v2-reopen revision=1 unknown=preserved field=preserved symbols=restored")
}

private func seedV1(_ path: String) throws {
    try publish(D04V1Fixture.archive(documentID: fixedDocumentID), to: URL(fileURLWithPath: path))
    print("seed-v1 schema=1 revision=0")
}

private func migrateV1ToV2(_ path: String) throws {
    let url = URL(fileURLWithPath: path)
    let source = try publisher.reopen(url)
    let candidate = try D04V1ToV2Migration.migrate(source, from: 1, to: 2)
    try require(candidate.documentID == source.documentID, "migration changed document identity")
    try require(candidate.revision.rawValue == source.revision.rawValue + 1, "migration revision did not advance")
    var history = DocumentHistory(restoring: candidate)
    let capture = history.captureCommittedForSave(to: DurableFilePublisher.destinationIdentity(for: url))
    let result = try publisher.publish(capture, to: url)
    _ = try publisher.acknowledge(capture, result: result, in: &history)
    print("migrated schema=1->2 revision=\(candidate.revision.rawValue) durable=\(result.receipt.status)")
}

private func verifyMigratedV2(_ path: String) throws {
    let snapshot = try publisher.reopen(URL(fileURLWithPath: path))
    try require(try readIndex(snapshot)["documentSchemaVersion"] as? Int == 2, "migration target schema absent")
    let geometry = try payload("validation.geometry", in: snapshot)
    try require(geometry.version == 2, "geometry payload version did not migrate")
    guard let geometryObject = try JSONSerialization.jsonObject(with: Data(geometry.bytes)) as? [String: Any] else {
        throw ProbeError.verify("malformed migrated geometry")
    }
    try require(geometryObject["coordinateModel"] as? String == "exact-rational-v2", "explicit V2 field absent")
    let symbols = try PlaneSymbolPersistence.decode(
        payload("plane-expression-with-scope", in: snapshot),
        expectedScope: PlaneSymbolFixture.persistedScopeReference
    )
    let proof = try SymbolReopenProof.inspect(symbols)
    try require(proof.repeatedXUsesSameRuntimeDeclaration && proof.sameNameDeclarationsRemainDifferent,
                 "migration changed declaration correspondence")
    print("v2-migration-reopen schema=2 geometryVersion=2 symbols=restored")
}

do {
    let args = CommandLine.arguments
    guard args.count == 3 else { throw ProbeError.usage }
    switch args[1] {
    case "seed-v2": try seedV2(args[2])
    case "v1-edit-resave": try v1OpenEditResave(args[2])
    case "verify-v2": try verifyV2AfterDowngrade(args[2])
    case "seed-v1": try seedV1(args[2])
    case "migrate-v1-v2": try migrateV1ToV2(args[2])
    case "verify-migrated-v2": try verifyMigratedV2(args[2])
    default: throw ProbeError.usage
    }
} catch {
    FileHandle.standardError.write(Data("D04 compatibility probe failed: \(error)\n".utf8))
    exit(EXIT_FAILURE)
}
