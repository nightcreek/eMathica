import Foundation
import Testing
import DocumentIdentityPrototype
import IdentityGeometryIntegration

@Test func identityIsDocumentScopedAndGeometryUsesGenericReferences() throws {
    let sharedID = EntityID(UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
    let firstDocument = try IdentitySnapshot(
        documentID: DocumentID(UUID(uuidString: "10000000-0000-0000-0000-000000000001")!),
        records: [IdentityRecord(id: sharedID)]
    )
    let secondDocument = try IdentitySnapshot(
        documentID: DocumentID(UUID(uuidString: "20000000-0000-0000-0000-000000000001")!),
        records: [IdentityRecord(id: sharedID)]
    )

    #expect(firstDocument.documentID != secondDocument.documentID)
    #expect(firstDocument.record(for: sharedID)?.id == secondDocument.record(for: sharedID)?.id)
    let circle = IdentityGeometryAdapter.circle(center: sharedID, through: sharedID)
    #expect(circle.center.key == sharedID)
}

@Test func copyingRemapsInternalReferencesAndPreservesExternalAndMissingReferences() throws {
    let a = EntityID(UUID(uuidString: "00000000-0000-0000-0000-00000000000a")!)
    let b = EntityID(UUID(uuidString: "00000000-0000-0000-0000-00000000000b")!)
    let outside = EntityID(UUID(uuidString: "00000000-0000-0000-0000-00000000000c")!)
    let missing = EntityID(UUID(uuidString: "00000000-0000-0000-0000-00000000000d")!)
    let newA = EntityID(UUID(uuidString: "10000000-0000-0000-0000-00000000000a")!)
    let newB = EntityID(UUID(uuidString: "10000000-0000-0000-0000-00000000000b")!)
    let snapshot = try IdentitySnapshot(
        documentID: DocumentID(),
        records: [
            IdentityRecord(id: a, references: [b, outside, missing]),
            IdentityRecord(id: b),
            IdentityRecord(id: outside)
        ]
    )

    let copied = try snapshot.copying([a, b]) { id in id == a ? newA : newB }
    #expect(copied.mapping[a] == newA)
    #expect(copied.mapping[b] == newB)
    #expect(copied.snapshot.record(for: newA)?.references == [newB, outside, missing])
    #expect(copied.snapshot.unresolvedReferences(from: newA) == [missing])
}

@Test func missingReferenceSurvivesArchiveReopenAndBecomesResolvableLater() throws {
    let owner = EntityID(UUID(uuidString: "00000000-0000-0000-0000-000000000021")!)
    let absent = EntityID(UUID(uuidString: "00000000-0000-0000-0000-000000000022")!)
    let documentID = DocumentID()
    let initial = try IdentitySnapshot(
        documentID: documentID,
        records: [IdentityRecord(id: owner, references: [absent])]
    )
    #expect(initial.unresolvedReferences(from: owner) == [absent])

    let bytes = try JSONEncoder().encode(initial.archive(formatVersion: 1))
    let archive = try JSONDecoder().decode(IdentityArchive.self, from: bytes)
    let reopened = try IdentitySnapshot(archive: archive)
    #expect(reopened.documentID == documentID)
    #expect(reopened.unresolvedReferences(from: owner) == [absent])

    let repaired = reopened.replacing(IdentityRecord(id: absent))
    #expect(repaired.unresolvedReferences(from: owner).isEmpty)
}

@Test func undoRestoresTheSameIdentityAfterDeletion() throws {
    let a = EntityID(UUID(uuidString: "00000000-0000-0000-0000-000000000031")!)
    let b = EntityID(UUID(uuidString: "00000000-0000-0000-0000-000000000032")!)
    let initial = try IdentitySnapshot(
        documentID: DocumentID(),
        records: [IdentityRecord(id: a, references: [b]), IdentityRecord(id: b)]
    )
    var history = IdentityHistory(current: initial)
    try history.commit(initial.removing(b), basedOn: initial.revision)
    #expect(history.current.record(for: b) == nil)

    let maybeRestored = try history.undo()
    let restored = try #require(maybeRestored)
    #expect(restored.record(for: b)?.id == b)
    #expect(restored.record(for: a)?.references == [b])
    #expect(restored.revision == 2)
}

@Test func copyRejectsCollidingGeneratedIdentity() throws {
    let a = EntityID(UUID(uuidString: "00000000-0000-0000-0000-000000000041")!)
    let b = EntityID(UUID(uuidString: "00000000-0000-0000-0000-000000000042")!)
    let snapshot = try IdentitySnapshot(documentID: DocumentID(), records: [IdentityRecord(id: a), IdentityRecord(id: b)])
    #expect(throws: IdentityError.generatedIDCollision(a)) {
        _ = try snapshot.copying([a]) { _ in a }
    }
}

@Test func historyRejectsSnapshotFromAnotherDocument() throws {
    let original = try IdentitySnapshot(documentID: DocumentID(), records: [])
    let foreign = try IdentitySnapshot(documentID: DocumentID(), records: [])
    var history = IdentityHistory(current: original)
    #expect(throws: IdentityError.wrongDocument(expected: original.documentID, actual: foreign.documentID)) {
        try history.commit(foreign, basedOn: original.revision)
    }
}
