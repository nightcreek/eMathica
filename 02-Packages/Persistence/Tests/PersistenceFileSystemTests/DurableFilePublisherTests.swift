import DocumentModel
import DocumentRuntime
import Foundation
import Persistence
import PersistenceFileSystem
import Testing

#if canImport(Darwin)
@Suite struct DurableFilePublisherTests {
    @Test func publishReopenAndAcknowledgeCommittedSnapshot() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("points.emathica")
        let destination = DurableFilePublisher.destinationIdentity(for: url)
        let payload = PartitionPayload(identifier: "geometry", contentType: "test/geometry", version: 1, bytes: [1, 2, 3])
        var history = DocumentHistory(content: [payload])
        let capture = history.captureCommittedForSave(to: destination)

        let receipt = try DurableFilePublisher().publish(
            capture, archiveSnapshot: capture.snapshot, expecting: nil, to: url
        )
        let restored = try DurableFilePublisher().reopen(url)
        #expect(restored == capture.snapshot)
        _ = try history.acknowledgeSave(capture, receipt: receipt)
        #expect(!history.hasUnsavedChanges(for: destination))
        let repeatedCapture = history.captureCommittedForSave(to: destination)
        _ = try DurableFilePublisher().publish(
            repeatedCapture,
            archiveSnapshot: repeatedCapture.snapshot,
            expecting: restored,
            to: url
        )
        #expect(try DurableFilePublisher().reopen(url) == restored)
    }

    @Test func olderCaptureCannotReplaceNewerPublishedRevision() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("points.emathica")
        let destination = DurableFilePublisher.destinationIdentity(for: url)
        let first = PartitionPayload(identifier: "geometry", contentType: "test/geometry", version: 1, bytes: [1])
        var history = DocumentHistory(content: [first])
        let oldCapture = history.captureCommittedForSave(to: destination)
        let second = PartitionPayload(identifier: "geometry", contentType: "test/geometry", version: 1, bytes: [2])
        let current = try history.commit([second], basedOn: history.current.revision)
        let newCapture = history.captureCommittedForSave(to: destination)
        let publisher = DurableFilePublisher()

        _ = try publisher.publish(newCapture, archiveSnapshot: current, expecting: nil, to: url)
        #expect(throws: DurableFilePublisherError.staleCapture) {
            try publisher.publish(oldCapture, archiveSnapshot: oldCapture.snapshot, expecting: nil, to: url)
        }
        #expect(try publisher.reopen(url).content == [second])
    }

    @Test func divergentSameRevisionCaptureConflictsInsteadOfOverwriting() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("points.emathica")
        let destination = DurableFilePublisher.destinationIdentity(for: url)
        let documentID = DocumentID()
        let baselinePayload = PartitionPayload(identifier: "geometry", contentType: "test/geometry", version: 1, bytes: [0])
        let firstPayload = PartitionPayload(identifier: "geometry", contentType: "test/geometry", version: 1, bytes: [1])
        let secondPayload = PartitionPayload(identifier: "geometry", contentType: "test/geometry", version: 1, bytes: [2])
        let baselineHistory = DocumentHistory(content: [baselinePayload], documentID: documentID)
        let baselineCapture = baselineHistory.captureCommittedForSave(to: destination)
        let publisher = DurableFilePublisher()
        _ = try publisher.publish(baselineCapture, archiveSnapshot: baselineCapture.snapshot, expecting: nil, to: url)
        let storedBaseline = try publisher.reopen(url)

        var firstHistory = DocumentHistory(content: [baselinePayload], documentID: documentID)
        var secondHistory = DocumentHistory(content: [baselinePayload], documentID: documentID)
        let firstSnapshot = try firstHistory.commit([firstPayload], basedOn: firstHistory.current.revision)
        let secondSnapshot = try secondHistory.commit([secondPayload], basedOn: secondHistory.current.revision)
        let firstCapture = firstHistory.captureCommittedForSave(to: destination)
        let secondCapture = secondHistory.captureCommittedForSave(to: destination)

        _ = try publisher.publish(firstCapture, archiveSnapshot: firstSnapshot, expecting: storedBaseline, to: url)
        #expect(DurableFilePublisherError.conflict.localizedDescription.contains("Save As"))
        #expect(throws: DurableFilePublisherError.conflict) {
            try publisher.publish(
                secondCapture, archiveSnapshot: secondSnapshot, expecting: storedBaseline, to: url
            )
        }
        #expect(try publisher.reopen(url).content == [firstPayload])
    }

    @Test func staleStoredSnapshotConflictsEvenWhenLocalRevisionIsHigher() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("points.emathica")
        let destination = DurableFilePublisher.destinationIdentity(for: url)
        let documentID = DocumentID()
        let baselinePayload = PartitionPayload(identifier: "geometry", contentType: "test/geometry", version: 1, bytes: [0])
        var baselineHistory = DocumentHistory(content: [baselinePayload], documentID: documentID)
        let baselineCapture = baselineHistory.captureCommittedForSave(to: destination)
        let publisher = DurableFilePublisher()
        _ = try publisher.publish(baselineCapture, archiveSnapshot: baselineCapture.snapshot, expecting: nil, to: url)
        let baselineArchive = try publisher.reopen(url)

        let externalPayload = PartitionPayload(identifier: "geometry", contentType: "test/geometry", version: 1, bytes: [1])
        let externalSnapshot = try baselineHistory.commit([externalPayload], basedOn: baselineHistory.current.revision)
        let externalCapture = baselineHistory.captureCommittedForSave(to: destination)
        _ = try publisher.publish(
            externalCapture, archiveSnapshot: externalSnapshot, expecting: baselineArchive, to: url
        )

        let localPayload = PartitionPayload(identifier: "geometry", contentType: "test/geometry", version: 1, bytes: [2])
        var localHistory = DocumentHistory(content: [baselinePayload], documentID: documentID)
        _ = try localHistory.commit([localPayload], basedOn: localHistory.current.revision)
        let localMetadata = PartitionPayload(identifier: "local", contentType: "test/local", version: 1, bytes: [9])
        let localSnapshot = try localHistory.commit(
            [localPayload, localMetadata], basedOn: localHistory.current.revision
        )
        let localCapture = localHistory.captureCommittedForSave(to: destination)
        #expect(localCapture.snapshot.revision > externalSnapshot.revision)
        #expect(throws: DurableFilePublisherError.conflict) {
            try publisher.publish(
                localCapture, archiveSnapshot: localSnapshot, expecting: baselineArchive, to: url
            )
        }
        #expect(try publisher.reopen(url).content == [externalPayload])
    }

    @Test func hardLinkedDestinationIsRejectedWithoutChangingEitherLink() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("points.emathica")
        let aliasURL = directory.appendingPathComponent("points-alias.emathica")
        let publisher = DurableFilePublisher()
        let destination = DurableFilePublisher.destinationIdentity(for: url)
        let originalPayload = PartitionPayload(identifier: "geometry", contentType: "test/geometry", version: 1, bytes: [1])
        var history = DocumentHistory(content: [originalPayload])
        let originalCapture = history.captureCommittedForSave(to: destination)
        _ = try publisher.publish(originalCapture, archiveSnapshot: originalCapture.snapshot, expecting: nil, to: url)
        let originalArchive = try publisher.reopen(url)
        try FileManager.default.linkItem(at: url, to: aliasURL)

        let changedPayload = PartitionPayload(identifier: "geometry", contentType: "test/geometry", version: 1, bytes: [2])
        let changedSnapshot = try history.commit([changedPayload], basedOn: history.current.revision)
        let changedCapture = history.captureCommittedForSave(to: destination)
        #expect(DurableFilePublisherError.targetIdentityUnknown.localizedDescription.contains("multiple hard links"))
        #expect(throws: DurableFilePublisherError.targetIdentityUnknown) {
            try publisher.publish(changedCapture, archiveSnapshot: changedSnapshot, expecting: originalArchive, to: url)
        }

        #expect(try publisher.reopen(url) == originalArchive)
        #expect(try publisher.reopen(aliasURL) == originalArchive)
        #expect(try Data(contentsOf: url) == Data(contentsOf: aliasURL))
    }

    @Test func existingSymbolicLinkDestinationUsesResolvedIdentity() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("points.emathica")
        let aliasURL = directory.appendingPathComponent("points-alias.emathica")
        try Data([1, 2, 3]).write(to: url)
        try FileManager.default.createSymbolicLink(at: aliasURL, withDestinationURL: url)

        #expect(DurableFilePublisher.destinationIdentity(for: aliasURL)
                == DurableFilePublisher.destinationIdentity(for: url))
    }

    @Test func caseVariantOfExistingDestinationUsesResolvedIdentityOnInsensitiveVolumes() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("points.emathica")
        try Data([1, 2, 3]).write(to: url)
        let volume = try directory.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        guard volume.volumeSupportsCaseSensitiveNames == false else { return }
        let caseVariant = directory.appendingPathComponent("POINTS.EMATHICA")
        #expect(FileManager.default.fileExists(atPath: caseVariant.path))

        #expect(DurableFilePublisher.destinationIdentity(for: caseVariant)
                == DurableFilePublisher.destinationIdentity(for: url))
    }
}
#else
@Test func durableFilePublisherReportsUnsupportedPlatform() throws {
    let publisher = DurableFilePublisher()
    #expect(throws: DurableFilePublisherError.unavailablePlatform) {
        try publisher.reopen(URL(fileURLWithPath: "/tmp/unused.emathica"))
    }
}
#endif
