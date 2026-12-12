import Foundation
import Testing
@testable import DocumentPartitionPrototype

private struct GeometryDefinitions: Codable, Sendable, Equatable {
    let pointCount: Int
}

private struct NotebookContent: Codable, Sendable, Equatable {
    let blockCount: Int
}

private let geometryCodec = PartitionCodec<GeometryDefinitions>(
    encode: { try JSONEncoder().encode($0) },
    decode: { try JSONDecoder().decode(GeometryDefinitions.self, from: $0) }
)

private let notebookCodec = PartitionCodec<NotebookContent>(
    encode: { try JSONEncoder().encode($0) },
    decode: { try JSONDecoder().decode(NotebookContent.self, from: $0) }
)

private let geometryKey = PartitionKey<GeometryDefinitions>(
    identifier: "org.emathica.geometry",
    typeIdentifier: "emathica.geometry.definitions",
    schemaVersion: 1,
    codec: geometryCodec
)

private let notebookKey = PartitionKey<NotebookContent>(
    identifier: "org.emathica.notebook",
    typeIdentifier: "emathica.notebook.content",
    schemaVersion: 3,
    codec: notebookCodec
)

@Test func typedValuesRoundTripAndOldSnapshotsStayUnchanged() throws {
    let initial = try PartitionSnapshot(archive: PartitionArchive(formatVersion: 1, partitions: []))
    let candidate = try initial
        .replacing(GeometryDefinitions(pointCount: 2), for: geometryKey)
        .replacing(NotebookContent(blockCount: 4), for: notebookKey)

    #expect(try candidate.value(for: geometryKey) == GeometryDefinitions(pointCount: 2))
    #expect(try candidate.value(for: notebookKey) == NotebookContent(blockCount: 4))
    #expect(throws: PartitionError.missingPartition(geometryKey.identifier)) {
        try initial.value(for: geometryKey)
    }
}

@Test func typedReadRejectsWrongDomainTypeAndSchema() throws {
    let archive = PartitionArchive(formatVersion: 1, partitions: [
        OpaquePartition(
            identifier: geometryKey.identifier,
            typeIdentifier: geometryKey.typeIdentifier,
            schemaVersion: geometryKey.schemaVersion,
            payload: try JSONEncoder().encode(GeometryDefinitions(pointCount: 3))
        )
    ])
    let snapshot = try PartitionSnapshot(archive: archive)
    let wrongType = PartitionKey<GeometryDefinitions>(
        identifier: geometryKey.identifier,
        typeIdentifier: "emathica.other.definitions",
        schemaVersion: 1,
        codec: geometryCodec
    )
    let wrongSchema = PartitionKey<GeometryDefinitions>(
        identifier: geometryKey.identifier,
        typeIdentifier: geometryKey.typeIdentifier,
        schemaVersion: 2,
        codec: geometryCodec
    )

    #expect(throws: PartitionError.typeMismatch(
        identifier: geometryKey.identifier,
        expected: wrongType.typeIdentifier,
        actual: geometryKey.typeIdentifier
    )) {
        try snapshot.value(for: wrongType)
    }
    #expect(throws: PartitionError.schemaMismatch(
        identifier: geometryKey.identifier,
        expected: wrongSchema.schemaVersion,
        actual: geometryKey.schemaVersion
    )) {
        try snapshot.value(for: wrongSchema)
    }
}

@Test func unknownPartitionsSurviveDecodeAndReencode() throws {
    let unknown = OpaquePartition(
        identifier: "org.thirdparty.future-content",
        typeIdentifier: "vendor.extension.v7",
        schemaVersion: 7,
        payload: Data([0x00, 0x01, 0x02, 0xFE, 0xFF])
    )
    let source = PartitionArchive(formatVersion: 1, partitions: [unknown])
    let bytes = try JSONEncoder().encode(source)
    let decoded = try JSONDecoder().decode(PartitionArchive.self, from: bytes)
    let snapshot = try PartitionSnapshot(archive: decoded)
    let reencoded = try JSONEncoder().encode(snapshot.archive(formatVersion: decoded.formatVersion))
    let restored = try JSONDecoder().decode(PartitionArchive.self, from: reencoded)

    #expect(restored.partitions == [unknown])
}

@Test func actorSerializesCommitAndRejectsStaleCandidate() async throws {
    let initial = try PartitionSnapshot(archive: PartitionArchive(formatVersion: 1, partitions: []))
    let document = PartitionDocument(snapshot: initial)
    let first = try initial.replacing(GeometryDefinitions(pointCount: 1), for: geometryKey)
    let stale = try initial.replacing(GeometryDefinitions(pointCount: 2), for: geometryKey)

    let committed = try await document.commit(first, basedOn: initial.revision)
    #expect(committed.revision == initial.revision + 1)
    #expect(try await document.read().value(for: geometryKey) == GeometryDefinitions(pointCount: 1))
    await #expect(throws: PartitionError.staleRevision(expected: 0, actual: 1)) {
        try await document.commit(stale, basedOn: initial.revision)
    }
}

@Test func duplicatePartitionIdentifiersAreRejectedOnRestore() {
    let duplicate = OpaquePartition(
        identifier: "duplicate",
        typeIdentifier: "sample.type",
        schemaVersion: 1,
        payload: Data()
    )
    let archive = PartitionArchive(formatVersion: 1, partitions: [duplicate, duplicate])

    #expect(throws: PartitionError.duplicateIdentifier("duplicate")) {
        try PartitionSnapshot(archive: archive)
    }
}
