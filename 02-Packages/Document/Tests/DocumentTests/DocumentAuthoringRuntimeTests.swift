import DocumentModel
@_spi(SavePublicationAdapter) import DocumentRuntime
import Foundation
import Testing

@Suite("Document actor-owned author preview")
struct DocumentAuthoringRuntimeTests {
    @Test func acceptedPreviewIsFixedAndRevokedByReplacementCommitAndClose() async throws {
        let runtime = DocumentAuthoringRuntime(content: "committed")
        let session = try await runtime.beginEdit()
        let firstPublication = try await runtime.preview("first", session: session) { _, _ in }
        let first = try requireAccepted(firstPublication)
        let firstCapture = try await runtime.capturePreview(session: session, candidate: first)
        #expect(firstCapture.content == "first")
        try await runtime.validatePreviewCapture(firstCapture)

        let secondPublication = try await runtime.preview("second", session: session) { _, _ in }
        let second = try requireAccepted(secondPublication)
        #expect(firstCapture.content == "first")
        do {
            try await runtime.validatePreviewCapture(firstCapture)
            Issue.record("Expected the prior candidate's permit to be revoked.")
        } catch DocumentAuthoringRuntimeError.previewCaptureRevoked {
            // Replaced by the second accepted candidate.
        }
        let secondCapture = try await runtime.capturePreview(session: session, candidate: second)
        try await runtime.validatePreviewCapture(secondCapture)

        let committed = try await runtime.commit(session: session, candidate: second)
        #expect(committed.content == "second")
        #expect(committed.revision == DocumentRevision(rawValue: 1))
        do {
            try await runtime.validatePreviewCapture(secondCapture)
            Issue.record("Expected commit to revoke the preview permit.")
        } catch DocumentAuthoringRuntimeError.previewCaptureRevoked {
            // Commit closes the author session.
        }
        #expect(try await runtime.undo().content == "committed")

        let newSession = try await runtime.beginEdit()
        let thirdPublication = try await runtime.preview("third", session: newSession) { _, _ in }
        let third = try requireAccepted(thirdPublication)
        let thirdCapture = try await runtime.capturePreview(session: newSession, candidate: third)
        await runtime.close()
        do {
            try await runtime.validatePreviewCapture(thirdCapture)
            Issue.record("Expected document close to revoke the preview permit.")
        } catch DocumentAuthoringRuntimeError.previewCaptureRevoked {
            // Document close revokes active preview captures.
        }
        do {
            _ = try await runtime.beginEdit()
            Issue.record("Expected a closed runtime to reject edits.")
        } catch DocumentAuthoringRuntimeError.documentClosed {
            // Closed runtimes reject further operations.
        }
    }

    @Test func onlyOneSessionCanEditAndRejectedCandidatePreservesAcceptedPreview() async throws {
        let runtime = DocumentAuthoringRuntime(content: 0)
        let session = try await runtime.beginEdit()
        do {
            _ = try await runtime.beginEdit()
            Issue.record("Expected the active session to exclude a second author session.")
        } catch DocumentAuthoringRuntimeError.authorSessionAlreadyActive {
            // One author session per runtime.
        }

        let acceptedPublication = try await runtime.preview(1, session: session) { _, _ in }
        let accepted = try requireAccepted(acceptedPublication)
        let capture = try await runtime.capturePreview(session: session, candidate: accepted)
        do {
            _ = try await runtime.preview(2, session: session) { _, _ in throw FixtureValidationError.rejected }
            Issue.record("Expected candidate validation failure.")
        } catch FixtureValidationError.rejected {
            // Rejection leaves the previous accepted candidate and its permit intact.
        } catch {
            Issue.record("Unexpected candidate validation error: \(error)")
        }
        try await runtime.validatePreviewCapture(capture)

        let gate = AsyncValidationGate()
        let pending = Task {
            try await runtime.preview(3, session: session) { _, _ in await gate.wait() }
        }
        await gate.waitUntilStarted()
        do {
            _ = try await runtime.commit(session: session, candidate: accepted)
            Issue.record("Commit should reject while a newer preview is validating.")
        } catch DocumentAuthoringRuntimeError.previewValidationPending {
            // Do not commit an older candidate while newer input is unresolved.
        }
        pending.cancel()
        await gate.resume()
        #expect(try await pending.value == .cancelled)
        try await runtime.validatePreviewCapture(capture)
        _ = try await runtime.cancel(session: session)
    }

    @Test func lateValidationCannotReplaceNewerPublishedCandidate() async throws {
        let runtime = DocumentAuthoringRuntime(content: "base")
        let session = try await runtime.beginEdit()
        let gate = AsyncValidationGate()
        let olderTask = Task {
            try await runtime.preview("older", session: session) { _, _ in await gate.wait() }
        }
        await gate.waitUntilStarted()

        let newerPublication = try await runtime.preview("newer", session: session) { _, _ in }
        let newer = try requireAccepted(newerPublication)
        await gate.resume()
        #expect(try await olderTask.value == .superseded)
        let capture = try await runtime.capturePreview(session: session, candidate: newer)
        #expect(capture.content == "newer")
        try await runtime.validatePreviewCapture(capture)
    }

    @Test func saveCaptureDuringPreviewContainsOnlyCommittedValue() async throws {
        let runtime = DocumentAuthoringRuntime(content: "committed")
        let destination = SaveDestinationIdentity(token: "notebook://audio")
        let session = try await runtime.beginEdit()
        let publication = try await runtime.preview("uncommitted preview", session: session) { _, _ in }
        let candidate = try requireAccepted(publication)
        let saveCapture = try await runtime.captureCommittedForSave(to: destination)
        #expect(saveCapture.snapshot.content == "committed")

        let committed = try await runtime.commit(session: session, candidate: candidate)
        let receipt = DocumentSavePublicationReceipt(
            destination: destination,
            documentID: saveCapture.snapshot.documentID,
            revision: saveCapture.snapshot.revision,
            operationID: saveCapture.operationID,
            status: .published(.fileAndDirectorySynced)
        )
        let acknowledgement = try await runtime.acknowledgeSave(saveCapture, receipt: receipt)
        #expect(acknowledgement.savedRevision == saveCapture.snapshot.revision)
        #expect(acknowledgement.currentRevision == committed.revision)
        #expect(!acknowledgement.currentRevisionIsSaved)
        #expect(try await runtime.hasUnsavedChanges(for: destination))
    }

    private func requireAccepted(
        _ publication: DocumentPreviewPublication
    ) throws -> DocumentAcceptedCandidateBasis {
        guard case .accepted(let candidate) = publication else {
            Issue.record("Expected a newly accepted candidate, got \(publication).")
            throw DocumentAuthoringRuntimeError.noAcceptedCandidate
        }
        return candidate
    }
}

private enum FixtureValidationError: Error, Sendable {
    case rejected
}

private actor AsyncValidationGate {
    private var hasStarted = false
    private var continuation: CheckedContinuation<Void, Never>?
    private var startWaiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        hasStarted = true
        for waiter in startWaiters { waiter.resume() }
        startWaiters.removeAll()
        await withCheckedContinuation { continuation = $0 }
    }

    func waitUntilStarted() async {
        guard !hasStarted else { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }
}
