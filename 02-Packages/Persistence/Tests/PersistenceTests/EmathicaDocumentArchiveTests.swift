import DocumentModel
import Foundation
import Testing
@testable import Persistence

@Suite struct EmathicaDocumentArchiveTests {
    @Test func roundTripsVersionedNativeDocumentAndTypedPartitions() throws {
        let source = DocumentSnapshot(
            documentID: DocumentID(rawValue: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!),
            revision: DocumentRevision(rawValue: 7),
            content: [PartitionPayload(identifier: "data.table", contentType: "org.emathica.data.table+json", version: 1, bytes: [1, 2, 3])]
        )
        let encoded = try EmathicaDocumentArchive.encode(source)
        #expect(encoded.prefix(8) == Data("EMATHICA".utf8))
        #expect(try EmathicaDocumentArchive.decode(encoded).documentID == source.documentID)
        let restored = try EmathicaDocumentArchive.decode(encoded)
        #expect(restored.revision == source.revision)
        #expect(restored.content == source.content)
    }

    @Test func rejectsTruncationTrailingBytesDuplicatePartitionsAndFutureVersion() throws {
        let source = DocumentSnapshot(
            documentID: DocumentID(), revision: .initial,
            content: [PartitionPayload(identifier: "p", contentType: "t", version: 1, bytes: [])]
        )
        let encoded = try EmathicaDocumentArchive.encode(source)
        #expect(throws: EmathicaDocumentArchiveError.malformedArchive) {
            try EmathicaDocumentArchive.decode(Data(encoded.dropLast()))
        }
        #expect(throws: EmathicaDocumentArchiveError.malformedArchive) {
            try EmathicaDocumentArchive.decode(encoded + Data([0]))
        }
        #expect(throws: EmathicaDocumentArchiveError.duplicatePartition("p")) {
            try EmathicaDocumentArchive.encode(DocumentSnapshot(
                documentID: source.documentID, revision: .initial,
                content: source.content + source.content
            ))
        }
        var future = encoded
        future[8] = 3
        #expect(throws: EmathicaDocumentArchiveError.unsupportedVersion(3)) {
            try EmathicaDocumentArchive.decode(future)
        }
    }

    @Test func writesSmallDocumentsAsV1AndStreamsOversizedArchiveAsV2() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let small = DocumentSnapshot(
            documentID: DocumentID(), revision: .initial,
            content: [PartitionPayload(identifier: "data.table", contentType: "application/json", version: 1, bytes: [1, 2, 3])]
        )
        let smallURL = directory.appendingPathComponent("small.emathica")
        try EmathicaDocumentArchive.write(small, to: smallURL)
        let smallHeader = try Data(contentsOf: smallURL)
        #expect(smallHeader[8] == UInt8(EmathicaDocumentArchive.legacyVersion))
        #expect(try EmathicaDocumentArchive.decode(from: smallURL) == small)

        let large = DocumentSnapshot(
            documentID: DocumentID(), revision: DocumentRevision(rawValue: 9),
            content: [PartitionPayload(
                identifier: "data.neural-network-training-checkpoint",
                contentType: "application/octet-stream",
                version: 1,
                bytes: Array(repeating: 0xA5, count: EmathicaDocumentArchive.maximumArchiveBytes + 1)
            )]
        )
        let largeURL = directory.appendingPathComponent("large.emathica")
        try EmathicaDocumentArchive.write(large, to: largeURL)
        let largeHandle = try FileHandle(forReadingFrom: largeURL)
        let header = try largeHandle.read(upToCount: 12) ?? Data()
        try largeHandle.close()
        #expect(header[8] == UInt8(EmathicaDocumentArchive.currentVersion))
        #expect(try EmathicaDocumentArchive.decode(from: largeURL) == large)
        let metadata = try EmathicaDocumentArchive.inspect(from: largeURL)
        #expect(metadata.version == EmathicaDocumentArchive.currentVersion)
        #expect(metadata.documentID == large.documentID)
        #expect(metadata.revision == large.revision)
        #expect(metadata.partitions.first?.payloadBytes == UInt64(large.content[0].bytes.count))
    }

    @Test func writesStreamedPartitionsWithV1CompatibilityAndV2Checksum() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let small = DocumentSnapshot(
            documentID: DocumentID(), revision: .initial,
            content: [StreamedPartitionPayload(
                identifier: "small", contentType: "application/octet-stream", version: 1, byteCount: 3
            ) { sink in
                try sink.write(Data([1, 2]))
                try sink.write(Data([3]))
            }]
        )
        let smallURL = directory.appendingPathComponent("small.emathica")
        try EmathicaDocumentArchive.write(small, to: smallURL)
        let smallBytes = try Data(contentsOf: smallURL)
        #expect(smallBytes[8] == UInt8(EmathicaDocumentArchive.legacyVersion))
        #expect(try EmathicaDocumentArchive.decode(from: smallURL).content[0].bytes == [1, 2, 3])
        var smallStreamedBytes = Data()
        let smallStreamed = try EmathicaDocumentArchive.decodeStreaming(
            from: smallURL, streamingPartitionIdentifier: "small"
        ) { _, chunk in smallStreamedBytes.append(chunk) }
        #expect(smallStreamed.partitions.isEmpty)
        #expect(smallStreamed.streamedPartition?.payloadBytes == 3)
        #expect(smallStreamedBytes == Data([1, 2, 3]))

        let payloadByteCount = EmathicaDocumentArchive.maximumPayloadBytes + 1
        let large = DocumentSnapshot(
            documentID: DocumentID(), revision: DocumentRevision(rawValue: 4),
            content: [StreamedPartitionPayload(
                identifier: "large", contentType: "application/octet-stream", version: 1,
                byteCount: UInt64(payloadByteCount)
            ) { sink in
                let fullChunk = Data(repeating: 0x5A, count: 64 * 1024)
                var remaining = payloadByteCount
                while remaining > 0 {
                    let count = min(remaining, fullChunk.count)
                    try sink.write(Data(fullChunk.prefix(count)))
                    remaining -= count
                }
            }]
        )
        let largeURL = directory.appendingPathComponent("large.emathica")
        try EmathicaDocumentArchive.write(large, to: largeURL)
        let metadata = try EmathicaDocumentArchive.inspect(from: largeURL)
        #expect(metadata.version == EmathicaDocumentArchive.currentVersion)
        #expect(metadata.partitions.first?.payloadBytes == UInt64(payloadByteCount))
        var streamedByteCount = 0
        var largestDeliveredChunk = 0
        let streamed = try EmathicaDocumentArchive.decodeStreaming(
            from: largeURL, streamingPartitionIdentifier: "large"
        ) { descriptor, chunk in
            #expect(descriptor.payloadBytes == UInt64(payloadByteCount))
            streamedByteCount += chunk.count
            largestDeliveredChunk = max(largestDeliveredChunk, chunk.count)
        }
        #expect(streamed.partitions.isEmpty)
        #expect(streamed.streamedPartition?.identifier == "large")
        #expect(streamedByteCount == payloadByteCount)
        #expect(largestDeliveredChunk <= 64 * 1024)

        let handle = try FileHandle(forUpdating: largeURL)
        try handle.seek(toOffset: (try FileManager.default.attributesOfItem(atPath: largeURL.path)[.size] as! NSNumber).uint64Value - 1)
        try handle.write(contentsOf: Data([0]))
        try handle.close()
        #expect(throws: EmathicaDocumentArchiveError.checksumMismatch("large")) {
            try EmathicaDocumentArchive.inspect(from: largeURL)
        }
        #expect(throws: EmathicaDocumentArchiveError.checksumMismatch("large")) {
            try EmathicaDocumentArchive.decodeStreaming(
                from: largeURL, streamingPartitionIdentifier: "large", onPartitionChunk: { _, _ in }
            )
        }
    }

    @Test func streamedPartitionsRejectLengthMismatchAndOversizedChunks() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let snapshot = DocumentSnapshot(
            documentID: DocumentID(), revision: .initial,
            content: [StreamedPartitionPayload(
                identifier: "p", contentType: "t", version: 1, byteCount: 2
            ) { sink in try sink.write(Data([1])) }]
        )
        #expect(throws: EmathicaDocumentArchiveError.streamedPayloadLengthMismatch) {
            try EmathicaDocumentArchive.write(snapshot, to: directory.appendingPathComponent("short.emathica"))
        }

        let oversizedChunk = DocumentSnapshot(
            documentID: DocumentID(), revision: .initial,
            content: [StreamedPartitionPayload(
                identifier: "p", contentType: "t", version: 1, byteCount: 64 * 1024 + 1
            ) { sink in try sink.write(Data(repeating: 1, count: 64 * 1024 + 1)) }]
        )
        #expect(throws: EmathicaDocumentArchiveError.invalidStreamedPayloadChunk) {
            try EmathicaDocumentArchive.write(oversizedChunk, to: directory.appendingPathComponent("chunk.emathica"))
        }
    }

    @Test func decodesMultipleSelectedPartitionsAndRetainsTheOthers() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let snapshot = DocumentSnapshot(
            documentID: DocumentID(), revision: DocumentRevision(rawValue: 12),
            content: [
                StreamedPartitionPayload(identifier: "data.table", contentType: "table", version: 2, byteCount: 4) { sink in
                    try sink.write(Data([0x45, 0x4D]))
                    try sink.write(Data([0x44, 0x54]))
                },
                StreamedPartitionPayload(identifier: "study", contentType: "json", version: 1, byteCount: 2) { sink in
                    try sink.write(Data([0x7B, 0x7D]))
                },
                StreamedPartitionPayload(
                    identifier: "data.neural-network-training-checkpoint", contentType: "checkpoint", version: 3,
                    byteCount: 3
                ) { sink in
                    try sink.write(Data([1, 2, 3]))
                },
            ]
        )
        let url = directory.appendingPathComponent("multi.emathica")
        try EmathicaDocumentArchive.write(snapshot, to: url)

        var delivered: [String: Data] = [:]
        let restored = try EmathicaDocumentArchive.decodeStreaming(
            from: url,
            streamingPartitionIdentifiers: ["data.table", "data.neural-network-training-checkpoint", "missing"]
        ) { descriptor, chunk in
            delivered[descriptor.identifier, default: Data()].append(chunk)
        }
        #expect(restored.streamedPartitions.map(\.identifier) == [
            "data.table", "data.neural-network-training-checkpoint",
        ])
        #expect(restored.streamedPartition == nil)
        #expect(restored.partitions.map(\.identifier) == ["study"])
        #expect(delivered["data.table"] == Data([0x45, 0x4D, 0x44, 0x54]))
        #expect(delivered["data.neural-network-training-checkpoint"] == Data([1, 2, 3]))

        let crcURL = directory.appendingPathComponent("multi-crc.emathica")
        let crcSnapshot = DocumentSnapshot(
            documentID: snapshot.documentID, revision: snapshot.revision,
            content: [
                PartitionPayload(identifier: "data.table", contentType: "table", version: 2, bytes: [0x45, 0x4D, 0x44, 0x54]),
                PartitionPayload(identifier: "study", contentType: "json", version: 1, bytes: [0x7B, 0x7D]),
                PartitionPayload(
                    identifier: "data.neural-network-training-checkpoint", contentType: "checkpoint", version: 3,
                    bytes: [1, 2, 3]
                ),
            ]
        )
        try EmathicaDocumentArchive.writeV2(crcSnapshot, to: crcURL)
        var corruptedArchive = try Data(contentsOf: crcURL)
        corruptedArchive[corruptedArchive.count - 5] ^= 0x01
        try corruptedArchive.write(to: crcURL)
        #expect(throws: EmathicaDocumentArchiveError.checksumMismatch("data.neural-network-training-checkpoint")) {
            try EmathicaDocumentArchive.decodeStreaming(
                from: crcURL,
                streamingPartitionIdentifiers: ["data.table", "data.neural-network-training-checkpoint"],
                onPartitionChunk: { _, _ in }
            )
        }

        #expect(throws: EmathicaDocumentArchiveError.emptyStreamingSelection) {
            try EmathicaDocumentArchive.decodeStreaming(
                from: url, streamingPartitionIdentifiers: [], onPartitionChunk: { _, _ in }
            )
        }
    }

    @Test func v2RejectsPayloadChecksumMismatchAndTrailingBytes() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let snapshot = DocumentSnapshot(
            documentID: DocumentID(), revision: .initial,
            content: [PartitionPayload(identifier: "p", contentType: "t", version: 1, bytes: [10, 20, 30])]
        )
        let url = directory.appendingPathComponent("v2.emathica")
        try EmathicaDocumentArchive.writeV2(snapshot, to: url)
        var encoded = try Data(contentsOf: url)
        encoded[encoded.count - 5] ^= 0x01
        try encoded.write(to: url)
        #expect(throws: EmathicaDocumentArchiveError.checksumMismatch("p")) {
            try EmathicaDocumentArchive.decode(from: url)
        }
        #expect(throws: EmathicaDocumentArchiveError.checksumMismatch("p")) {
            try EmathicaDocumentArchive.inspect(from: url)
        }

        try FileManager.default.removeItem(at: url)
        try EmathicaDocumentArchive.writeV2(snapshot, to: url)
        let valid = try Data(contentsOf: url)
        try (valid + Data([0])).write(to: url)
        #expect(throws: EmathicaDocumentArchiveError.malformedArchive) {
            try EmathicaDocumentArchive.decode(from: url)
        }
    }
}
