import DataAnalysis
import DocumentModel
import Foundation
import Persistence
import Testing

@Test func tableAndRecomputedStatisticsSurviveArchiveFileReopen() throws {
    let table = try CSVImporter.importTable(
        Data("name,score\nAda,80\nLin,90\nGrace,\nEdsger,not-recorded\nAlan,100\n".utf8),
        options: CSVImportOptions(numericColumns: ["score"])
    )
    let column = try #require(table.columns.first(where: { $0.name == "score" }))
    let before = try DescriptiveStatistics.summarize(
        table, columnID: column.id, missingPolicy: .excludeRows, varianceConvention: .population
    )
    let payload = try codec().encode(table)
    let snapshot = DocumentSnapshot(documentID: DocumentID(), revision: .initial, content: [payload])
    let archive = try SnapshotArchive.encode(snapshot)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("DataAnalysis-\(UUID().uuidString).emd3")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data(archive).write(to: url, options: .atomic)

    let reopened = try SnapshotArchive.decode([UInt8](Data(contentsOf: url)))
    let reopenedTable = try codec().decode(try #require(reopened.content.first))
    let after = try DescriptiveStatistics.summarize(
        reopenedTable, columnID: column.id, missingPolicy: .excludeRows, varianceConvention: .population
    )
    #expect(reopenedTable == table)
    #expect(before == after)
    #expect(before.mean == 90)
    #expect(abs(before.variance - (200.0 / 3.0)) < 1e-12)
}

private func codec() -> PersistenceCodec<DataTable> {
    PersistenceCodec(
        identifier: "emathica.data.table",
        contentType: "application/vnd.emathica.data-table+json",
        version: 1,
        encode: { Array(try JSONEncoder().encode($0)) },
        decode: { try JSONDecoder().decode(DataTable.self, from: Data($0)) }
    )
}
