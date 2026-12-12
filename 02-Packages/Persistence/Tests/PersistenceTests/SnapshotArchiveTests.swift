import DocumentModel
import Persistence
import Testing

struct SnapshotArchiveTests {
    @Test func envelopeRestoresIdentityRevisionAndUnknownBytesExactly() throws {
        let payload = PartitionPayload(identifier: "future", contentType: "unknown", version: 999, bytes: [0, 255, 128, 42])
        let source = DocumentSnapshot(documentID: DocumentID(), revision: DocumentRevision(rawValue: 7), content: [payload])
        let bytes = try SnapshotArchive.encode(source)
        let restored = try SnapshotArchive.decode(bytes)
        #expect(restored == source)
        #expect(try SnapshotArchive.encode(restored) == bytes)
    }

    @Test func corruptedUnknownEnvelopeVersionAndDuplicateIDsReject() throws {
        let payload = PartitionPayload(identifier: "p", contentType: "t", version: 0, bytes: [1])
        let snapshot = DocumentSnapshot(documentID: DocumentID(), revision: .initial, content: [payload])
        let bytes = try SnapshotArchive.encode(snapshot)
        #expect(throws: SnapshotArchiveError.malformedArchive) { try SnapshotArchive.decode(Array(bytes.dropLast())) }
        #expect(throws: SnapshotArchiveError.malformedArchive) { try SnapshotArchive.decode(bytes + [0]) }
        var future = bytes
        future[4] = 1
        #expect(throws: SnapshotArchiveError.unsupportedEnvelopeVersion(1)) { try SnapshotArchive.decode(future) }
        #expect(throws: SnapshotArchiveError.duplicatePartition("p")) {
            try SnapshotArchive.encode(DocumentSnapshot(documentID: snapshot.documentID, revision: .initial, content: [payload, payload]))
        }
    }

    @Test func typedCodecRejectsUnknownTypeOrVersionAndResourceLimit() throws {
        let codec = PersistenceCodec<[UInt8]>(identifier: "p", contentType: "t", version: 0, encode: { $0 }, decode: { $0 })
        let payload = try codec.encode([1, 2])
        #expect(try codec.decode(payload) == [1, 2])
        #expect(throws: SnapshotArchiveError.codecMismatch("p")) {
            try codec.decode(PartitionPayload(identifier: "p", contentType: "future", version: 0, bytes: [1]))
        }
        #expect(throws: SnapshotArchiveError.codecMismatch("p")) {
            try codec.decode(PartitionPayload(identifier: "p", contentType: "t", version: 99, bytes: [1]))
        }
        #expect(throws: SnapshotArchiveError.resourceLimitExceeded) {
            try SnapshotArchive.encode(DocumentSnapshot(documentID: DocumentID(), revision: .initial, content: [PartitionPayload(identifier: String(repeating: "x", count: 513), contentType: "t", version: 0, bytes: [])]))
        }
    }
}
