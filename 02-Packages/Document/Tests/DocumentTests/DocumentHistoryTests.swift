@_spi(SavePublicationAdapter) import DocumentRuntime
import DocumentModel
import Testing

@Suite("Document committed history first slice")
struct DocumentHistoryTests {
    @Test func commitUndoRedoAdvanceRevisionAndRestoreImmutableValues() throws {
        var history = DocumentHistory(content: ["F0"])
        let f0Revision = history.current.revision

        let f1 = try history.commit(["F1"], basedOn: f0Revision)
        #expect(f1.content == ["F1"])
        #expect(f1.revision > f0Revision)
        #expect(history.canUndo)
        #expect(history.canRedo == false)

        let f2 = try history.commit(["F2"], basedOn: f1.revision)
        #expect(f2.content == ["F2"])

        let undone = try history.undo(basedOn: f2.revision)
        #expect(undone.content == ["F1"])
        #expect(undone.revision > f2.revision)
        #expect(history.canRedo)

        let redone = try history.redo(basedOn: undone.revision)
        #expect(redone.content == ["F2"])
        #expect(redone.revision > undone.revision)
    }

    @Test func retainedContentsIncludesCurrentUndoAndRedoValues() throws {
        var history = DocumentHistory(content: ["initial"])
        let first = try history.commit(["edited"], basedOn: history.current.revision)
        let undone = try history.undo(basedOn: first.revision)
        #expect(history.retainedContents.contains(["initial"]))
        #expect(history.retainedContents.contains(["edited"]))
        #expect(history.retainedContents.contains(undone.content))

        let branched = try history.commit(["branch"], basedOn: undone.revision)
        #expect(history.retainedContents == [["initial"], ["branch"]])
    }

    @Test func staleAndNoChangeOperationsDoNotCreateHistory() throws {
        var history = DocumentHistory(content: ["accepted"])
        let original = history.current

        let noChange = try history.commit(["accepted"], basedOn: original.revision)
        #expect(noChange == original)
        #expect(history.canUndo == false)

        #expect(throws: DocumentHistoryError.staleRevision(
            expected: DocumentRevision(rawValue: 1),
            actual: original.revision
        )) {
            try history.commit(["stale"], basedOn: DocumentRevision(rawValue: 1))
        }
        #expect(history.current == original)
        #expect(history.canUndo == false)
    }

    @Test func restoredSnapshotStartsEmptyHistoryAndRetainsSavedRevision() throws {
        let snapshot = DocumentSnapshot(documentID: DocumentID(), revision: DocumentRevision(rawValue: 42), content: ["saved"])
        var history = DocumentHistory(restoring: snapshot)
        let destination = SaveDestinationIdentity(token: "/documents/restored.emathica")
        #expect(history.current == snapshot)
        #expect(!history.canUndo && !history.canRedo)
        history.recordRestoredSnapshot(from: destination)
        #expect(!history.hasUnsavedChanges(for: destination))
        let next = try history.commit(["edited"], basedOn: snapshot.revision)
        #expect(next.revision.rawValue == 43)
        #expect(next.documentID == snapshot.documentID)
        #expect(snapshot.content == ["saved"])
        #expect(history.hasUnsavedChanges(for: destination))
    }

    @Test func restoredRuntimeRejectsOldCallbackEvenWhenSavedIDAndRevisionMatch() throws {
        var oldRuntime = DocumentHistory(content: "before", documentID: DocumentID())
        let beforeSave = oldRuntime.callbackBasis
        let saved = try oldRuntime.commit("saved", basedOn: oldRuntime.current.revision)

        // A saved snapshot can be reinstalled with the same persistent-looking ID/revision.
        let restoredSnapshot = DocumentSnapshot(documentID: saved.documentID,
                                                revision: saved.revision,
                                                content: saved.content)
        let newRuntime = DocumentHistory(restoring: restoredSnapshot)
        #expect(newRuntime.current.documentID == saved.documentID)
        #expect(newRuntime.current.revision == saved.revision)
        #expect(newRuntime.runtimeInstanceID != oldRuntime.runtimeInstanceID)
        #expect(throws: DocumentHistoryError.staleRuntimeInstance) {
            try newRuntime.validateCallback(beforeSave)
        }
        #expect(throws: DocumentHistoryError.staleRuntimeInstance) {
            try newRuntime.validateCallback(oldRuntime.callbackBasis)
        }
        #expect(throws: DocumentHistoryError.staleRevision(
            expected: beforeSave.revision,
            actual: saved.revision
        )) {
            try oldRuntime.validateCallback(beforeSave)
        }
        try newRuntime.validateCallback(newRuntime.callbackBasis)
    }

    @Test func newCommitAfterUndoClearsRedoBranch() throws {
        var history = DocumentHistory(content: 0)
        let first = try history.commit(1, basedOn: history.current.revision)
        let second = try history.commit(2, basedOn: first.revision)
        let undone = try history.undo(basedOn: second.revision)
        let branched = try history.commit(3, basedOn: undone.revision)

        #expect(branched.content == 3)
        #expect(history.canRedo == false)
    }

    @Test func saveAcknowledgementIsBoundToCaptureDestinationAndDurability() throws {
        var history = DocumentHistory(content: "D0")
        let destination = SaveDestinationIdentity(token: "/documents/math.emathica")
        let capture = history.captureCommittedForSave(to: destination)
        let incomplete = DocumentSavePublicationReceipt(
            destination: destination,
            documentID: capture.snapshot.documentID,
            revision: capture.snapshot.revision,
            operationID: capture.operationID,
            status: .published(.atomicVisibilityOnly)
        )
        #expect(throws: DocumentHistoryError.saveNotDurable) {
            try history.acknowledgeSave(capture, receipt: incomplete)
        }
        #expect(history.hasUnsavedChanges(for: destination))

        let wrongDestination = DocumentSavePublicationReceipt(
            destination: SaveDestinationIdentity(token: "/documents/other.emathica"),
            documentID: capture.snapshot.documentID,
            revision: capture.snapshot.revision,
            operationID: capture.operationID,
            status: .published(.fileAndDirectorySynced)
        )
        #expect(throws: DocumentHistoryError.saveReceiptMismatch) {
            try history.acknowledgeSave(capture, receipt: wrongDestination)
        }

        let durable = DocumentSavePublicationReceipt(
            destination: destination,
            documentID: capture.snapshot.documentID,
            revision: capture.snapshot.revision,
            operationID: capture.operationID,
            status: .published(.fileAndDirectorySynced)
        )
        let ack = try history.acknowledgeSave(capture, receipt: durable)
        #expect(ack.currentRevisionIsSaved)
        #expect(!history.hasUnsavedChanges(for: destination))
    }

    @Test func lateOldSaveReceiptCannotClearNewerDirtyStateOrRegressSavedRevision() throws {
        var history = DocumentHistory(content: "D0")
        let destination = SaveDestinationIdentity(token: "/documents/math.emathica")
        let d0 = history.captureCommittedForSave(to: destination)
        let d0Receipt = DocumentSavePublicationReceipt(
            destination: destination, documentID: d0.snapshot.documentID,
            revision: d0.snapshot.revision, operationID: d0.operationID,
            status: .published(.fileAndDirectorySynced)
        )
        _ = try history.acknowledgeSave(d0, receipt: d0Receipt)

        let d1Snapshot = try history.commit("D1", basedOn: history.current.revision)
        #expect(history.hasUnsavedChanges(for: destination))
        // A delayed D0 receipt may record D0 as saved, but must leave current D1 dirty.
        let oldCapture = d0
        let staleAck = try history.acknowledgeSave(oldCapture, receipt: d0Receipt)
        #expect(!staleAck.currentRevisionIsSaved)
        #expect(history.hasUnsavedChanges(for: destination))
        let d1 = history.captureCommittedForSave(to: destination)
        let d1Receipt = DocumentSavePublicationReceipt(
            destination: destination, documentID: d1.snapshot.documentID,
            revision: d1.snapshot.revision, operationID: d1.operationID,
            status: .published(.fileAndDirectorySynced)
        )
        _ = try history.acknowledgeSave(d1, receipt: d1Receipt)
        #expect(!history.hasUnsavedChanges(for: destination))
        #expect(throws: DocumentHistoryError.supersededSaveReceipt) {
            try history.acknowledgeSave(oldCapture, receipt: d0Receipt)
        }
        #expect(history.savedRevision(for: destination) == d1Snapshot.revision)
    }

    @Test func saveCaptureFromOldRuntimeCannotBeAcknowledgedAfterRestore() throws {
        let destination = SaveDestinationIdentity(token: "/documents/math.emathica")
        let producer = DocumentHistory(content: "saved")
        let capture = producer.captureCommittedForSave(to: destination)
        let receipt = DocumentSavePublicationReceipt(
            destination: destination, documentID: capture.snapshot.documentID,
            revision: capture.snapshot.revision, operationID: capture.operationID,
            status: .published(.fileAndDirectorySynced)
        )
        let restored = DocumentHistory(restoring: capture.snapshot)
        var consumer = restored
        #expect(throws: DocumentHistoryError.saveCaptureFromDifferentRuntime) {
            try consumer.acknowledgeSave(capture, receipt: receipt)
        }
        #expect(consumer.hasUnsavedChanges(for: destination))
    }
}
