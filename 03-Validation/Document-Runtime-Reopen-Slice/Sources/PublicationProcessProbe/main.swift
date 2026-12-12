import DocumentModel
import DocumentRuntime
import Foundation
import Geometry
import MathSemantics
import Persistence
import ReopenSupport

#if canImport(Darwin) || os(Linux)
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

private let fixedDocumentID = DocumentID(rawValue: UUID(uuidString: "9A1096C0-61A8-4B6A-AC0F-000000000D03")!)
private let owner = PersistedGeometryOwnerReference(documentID: fixedDocumentID.rawValue, partitionKey: "geometry")
private let publisher = DurableFilePublisher()

private func makeTyped(revision: UInt64) throws -> DocumentSnapshot<[PartitionPayload]> {
    var value = try ReopenComparison.fixture(blocks: 100, terms: 100)
    if revision > 0 {
        value = try value.editingFirstFormula().editingExpression()
    }
    var payloads = try ReopenComparison.encode(value)
    payloads.append(try PlaneSymbolFixture.make().payload())
    payloads.append(try GeometryPartitionCodec.encode(GeometryReopenFixture.make(), owner: owner))
    return DocumentSnapshot(
        documentID: fixedDocumentID,
        revision: DocumentRevision(rawValue: revision),
        content: payloads
    )
}

private func jsonLine(_ fields: [String: Any]) {
    if let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]),
       let string = String(data: data, encoding: .utf8) {
        print(string)
    }
}

private func childWrite(path: String, checkpointName: String, markerPath: String, snapshotPath: String) throws -> Never {
    guard let checkpoint = PublicationCheckpoint.allCases.first(where: { $0.rawValue == checkpointName }) else {
        throw DurablePublicationError.failed(stage: .receiptMismatch, systemCode: nil)
    }
    let snapshot = try SnapshotArchive.decode(Array(try Data(contentsOf: URL(fileURLWithPath: snapshotPath))))
    let history = DocumentHistory(restoring: snapshot)
    let destinationURL = URL(fileURLWithPath: path)
    let capture = history.captureCommittedForSave(to: DurableFilePublisher.destinationIdentity(for: destinationURL))
    _ = try publisher.publish(capture, to: destinationURL) { current in
        guard current == checkpoint else { return }
        _ = FileManager.default.createFile(atPath: markerPath, contents: Data(current.rawValue.utf8))
        while true { Thread.sleep(forTimeInterval: 0.01) }
    }
    exit(EXIT_SUCCESS)
}

private func verify(path: String) throws -> Never {
    let url = URL(fileURLWithPath: path)
    let bytes = Array(try Data(contentsOf: url))
    let snapshot = try SnapshotArchive.decode(bytes)
    let typed = try ReopenComparison.decode(snapshot.content.filter {
        $0.identifier == "notebook" || $0.identifier == "plane-expression"
    })
    let symbolPayload = try ReopenComparison.payload("plane-expression-with-scope", in: snapshot.content)
    let symbols = try PlaneSymbolPersistence.decode(
        symbolPayload,
        expectedScope: PlaneSymbolFixture.persistedScopeReference
    )
    let symbolProof = try SymbolReopenProof.inspect(symbols)
    guard symbolProof.expressionBoundToExpectedDeclarations,
          symbolProof.repeatedXUsesSameRuntimeDeclaration,
          symbolProof.sameNameDeclarationsRemainDifferent,
          symbolProof.restoredScopeBasisIsRuntimeOnly else {
        throw SymbolPersistenceError.malformedPayload
    }
    let geometryPayload = try ReopenComparison.payload("validation.geometry", in: snapshot.content)
    let geometry = try GeometryPartitionCodec.decode(geometryPayload, expectedOwner: owner)
    let resolved = try geometry.resolvedCircle(EntityID(rawValue: GeometryReopenFixture.ids.c))
    jsonLine([
        "revision": snapshot.revision.rawValue,
        "documentID": snapshot.documentID.rawValue.uuidString,
        "checksum": String(DurableFilePublisher.checksum(bytes), radix: 16),
        "archiveBytes": bytes.count,
        "notebookBlocks": typed.notebook.blocks.count,
        "expressionValid": (try? SymbolScope().validate(typed.expression)) != nil,
        "symbolIdentityRestored": symbolProof.repeatedXUsesSameRuntimeDeclaration
            && symbolProof.sameNameDeclarationsRemainDifferent,
        "geometryCircleResolved": resolved.center.id == EntityID(rawValue: GeometryReopenFixture.ids.a)
    ])
    exit(EXIT_SUCCESS)
}

private func seed(destinationPath: String, expectedNewPath: String) throws -> Never {
    let destination = URL(fileURLWithPath: destinationPath)
    let d0 = try makeTyped(revision: 0)
    let d1 = try makeTyped(revision: 1)
    try Data(SnapshotArchive.encode(d1)).write(to: URL(fileURLWithPath: expectedNewPath), options: .atomic)
    let history = DocumentHistory(restoring: d0)
    let identity = DurableFilePublisher.destinationIdentity(for: destination)
    _ = try publisher.publish(history.captureCommittedForSave(to: identity), to: destination)
    jsonLine(["seededRevision": 0, "expectedNewRevision": 1])
    exit(EXIT_SUCCESS)
}

private func runProcess(_ arguments: [String], stdout: Pipe? = nil) throws -> Process {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    process.arguments = arguments
    if let stdout { process.standardOutput = stdout }
    else { process.standardOutput = FileHandle.nullDevice }
    process.standardError = FileHandle.nullDevice
    try process.run()
    return process
}

private func runParent() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("publication-kill-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let destination = root.appendingPathComponent("document.emathica")
    let d0 = try makeTyped(revision: 0)
    let d1 = try makeTyped(revision: 1)
    let d1ArchiveURL = root.appendingPathComponent("expected-d1.archive")
    try Data(SnapshotArchive.encode(d1)).write(to: d1ArchiveURL, options: .atomic)
    let identity = DurableFilePublisher.destinationIdentity(for: destination)
    let d0History = DocumentHistory(restoring: d0)
    _ = try publisher.publish(d0History.captureCommittedForSave(to: identity), to: destination)
    let d0Checksum = DurableFilePublisher.checksum(try SnapshotArchive.encode(d0))
    let d1Checksum = DurableFilePublisher.checksum(try SnapshotArchive.encode(d1))

    let cases: [(PublicationCheckpoint, UInt64, UInt64)] = [
        (.duringTempWrite, 0, d0Checksum),
        (.afterFlushBeforeReplace, 0, d0Checksum),
        (.afterAtomicReplace, 1, d1Checksum),
    ]
    for (index, (checkpoint, expectedRevision, expectedChecksum)) in cases.enumerated() {
        // Restore D0 before each attempted D1 publication.
        _ = try publisher.publish(d0History.captureCommittedForSave(to: identity), to: destination)
        let marker = root.appendingPathComponent("checkpoint-\(index)")
        let writer = try runProcess(["--child", destination.path, checkpoint.rawValue, marker.path, d1ArchiveURL.path])
        let deadline = Date().addingTimeInterval(20)
        while !FileManager.default.fileExists(atPath: marker.path), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        guard FileManager.default.fileExists(atPath: marker.path) else {
            writer.terminate()
            throw DurablePublicationError.failed(stage: .write, systemCode: ETIMEDOUT)
        }
        _ = platformKill(writer.processIdentifier, SIGKILL)
        writer.waitUntilExit()
        guard writer.terminationReason == .uncaughtSignal && writer.terminationStatus == SIGKILL else {
            throw DurablePublicationError.failed(stage: .write, systemCode: writer.terminationStatus)
        }

        let output = Pipe()
        let verifier = try runProcess(["--verify", destination.path], stdout: output)
        verifier.waitUntilExit()
        guard verifier.terminationStatus == 0 else {
            throw DurablePublicationError.failed(stage: .reopenDecode, systemCode: verifier.terminationStatus)
        }
        let verifyData = output.fileHandleForReading.readDataToEndOfFile()
        guard let object = try JSONSerialization.jsonObject(with: verifyData) as? [String: Any],
              let revision = object["revision"] as? UInt64,
              let checksumText = object["checksum"] as? String,
              let actualChecksum = UInt64(checksumText, radix: 16),
              revision == expectedRevision,
              actualChecksum == expectedChecksum,
              object["expressionValid"] as? Bool == true,
              object["geometryCircleResolved"] as? Bool == true else {
            throw DurablePublicationError.failed(stage: .reopenDecode, systemCode: nil)
        }
        jsonLine([
            "checkpoint": checkpoint.rawValue,
            "childKilled": true,
            "verifiedRevision": revision,
            "archiveChecksum": checksumText,
            "result": "complete old-or-new archive"
        ])
        try? FileManager.default.removeItem(at: marker)
    }
}

private func platformKill(_ pid: Int32, _ signal: Int32) -> Int32 {
#if canImport(Darwin)
    Darwin.kill(pid, signal)
#else
    Glibc.kill(pid, signal)
#endif
}

do {
    let arguments = CommandLine.arguments
    if arguments.count >= 2, arguments[1] == "--child", arguments.count == 6 {
        try childWrite(path: arguments[2], checkpointName: arguments[3], markerPath: arguments[4], snapshotPath: arguments[5])
    } else if arguments.count == 3, arguments[1] == "--verify" {
        try verify(path: arguments[2])
    } else if arguments.count == 4, arguments[1] == "--seed" {
        try seed(destinationPath: arguments[2], expectedNewPath: arguments[3])
    } else {
#if os(Linux)
        FileHandle.standardError.write(Data("On Linux, run Scripts/run_linux_process_kill_probe.sh to coordinate writer termination.\n".utf8))
        exit(EXIT_FAILURE)
#else
        try runParent()
#endif
    }
} catch {
    FileHandle.standardError.write(Data("publication process probe failed: \(error)\n".utf8))
    exit(EXIT_FAILURE)
}
#else
fputs("Publication process-kill probe requires Darwin; NOT_VERIFIED on this platform.\n", stderr)
exit(EXIT_FAILURE)
#endif
