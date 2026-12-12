import Dispatch
import Foundation
import DocumentFoundationModel
import GeometryFixtureDomain
import NotebookFixtureDomain
import DocumentFoundationIntegration

private struct Measurement: Codable {
    let iterations: Int
    let totalNanoseconds: UInt64

    var averageNanoseconds: UInt64 {
        totalNanoseconds / UInt64(iterations)
    }
}

private struct Report: Codable {
    let geometryEntityCount: Int
    let notebookBlockCount: Int
    let encodedBytes: Int
    let bytesBasedRead: Measurement
    let valueBasedRead: Measurement
    let bytesBasedReplacement: Measurement
    let valueBasedReplacement: Measurement
    let checksum: Int
}

private func measure(iterations: Int, _ operation: () throws -> Int) rethrows -> (Measurement, Int) {
    let start = DispatchTime.now().uptimeNanoseconds
    var checksum = 0
    for _ in 0..<iterations {
        checksum &+= try operation()
    }
    let elapsed = DispatchTime.now().uptimeNanoseconds - start
    return (Measurement(iterations: iterations, totalNanoseconds: elapsed), checksum)
}

@main
private enum DocumentFoundationBenchmark {
    static func main() throws {
        let pointCount = 4_000
        let circleCount = 1_000
        let blockCount = 1_000
        var definitions: [EntityID: GeometryDefinition<EntityID>] = [:]
        definitions.reserveCapacity(pointCount + circleCount)
        for index in 0..<pointCount {
            definitions[EntityID(rawValue: "point.\(index)")] = .point(
                PointDefinition(x: Double(index), y: Double(index % 97))
            )
        }
        for index in 0..<circleCount {
            definitions[EntityID(rawValue: "circle.\(index)")] = .circle(
                CircleDefinition(
                    center: EntityID(rawValue: "point.\(index)"),
                    through: EntityID(rawValue: "point.\(index + 1)")
                )
            )
        }
        var blocks: [EntityID: NotebookBlock<EntityID>] = [:]
        blocks.reserveCapacity(blockCount)
        for index in 0..<blockCount {
            blocks[EntityID(rawValue: "block.\(index)")] = .entityEmbed(
                EntityID(rawValue: "circle.\(index)")
            )
        }

        let geometry = GeometryDocumentPartition(graph: GeometryGraph(definitions: definitions))
        let notebook = NotebookDocumentPartition(content: NotebookContent(blocks: blocks))
        let geometryBytes = try JSONEncoder().encode(geometry)
        let notebookBytes = try JSONEncoder().encode(notebook)
        let snapshot = try FixtureDocumentSchema.makeSnapshot(
            documentID: DocumentID(rawValue: "benchmark"),
            geometry: geometry,
            notebook: notebook
        )

        let readIterations = 50
        let (bytesRead, bytesReadChecksum) = try measure(iterations: readIterations) {
            let decodedGeometry = try JSONDecoder().decode(
                GeometryDocumentPartition.self,
                from: geometryBytes
            )
            let decodedNotebook = try JSONDecoder().decode(
                NotebookDocumentPartition.self,
                from: notebookBytes
            )
            return decodedGeometry.graph.definitions.count + decodedNotebook.content.blocks.count
        }
        let (valueRead, valueReadChecksum) = try measure(iterations: readIterations) {
            let readGeometry = try snapshot.partitions.value(for: FixtureDocumentSchema.geometryKey)
            let readNotebook = try snapshot.partitions.value(for: FixtureDocumentSchema.notebookKey)
            return readGeometry.graph.definitions.count + readNotebook.content.blocks.count
        }

        var changedGeometry = geometry
        changedGeometry.graph.definitions[EntityID(rawValue: "point.0")] = .point(
            PointDefinition(x: 10, y: 20)
        )
        let writeIterations = 50
        let (bytesWrite, bytesWriteChecksum) = try measure(iterations: writeIterations) {
            try JSONEncoder().encode(changedGeometry).count
        }
        let (valueWrite, valueWriteChecksum) = try measure(iterations: writeIterations) {
            var edit = DocumentEdit(snapshot: snapshot)
            try edit.replace(changedGeometry, using: FixtureDocumentSchema.geometryCapability)
            return changedGeometry.graph.definitions.count
        }

        let report = Report(
            geometryEntityCount: definitions.count,
            notebookBlockCount: blocks.count,
            encodedBytes: geometryBytes.count + notebookBytes.count,
            bytesBasedRead: bytesRead,
            valueBasedRead: valueRead,
            bytesBasedReplacement: bytesWrite,
            valueBasedReplacement: valueWrite,
            checksum: bytesReadChecksum &+ valueReadChecksum &+ bytesWriteChecksum &+ valueWriteChecksum
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(report), as: UTF8.self))
    }
}
