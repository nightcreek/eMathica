import DataAnalysis
import Foundation
import Testing

@Suite("Data table materialization")
@MainActor
struct DataMaterializationStoreTests {
    @Test func materializedGroupedTableAndSourceProvenanceSurviveNativeDocumentRoundTrip() async throws {
        let source = DataDocumentStore()
        let rows = (0 ..< 4).map { RowID(rawValue: "materialized-store-row-\($0)") }
        let groupID = ColumnID(rawValue: "materialized-store-group")
        let valueID = ColumnID(rawValue: "materialized-store-value")
        let original = try DataTable(rowIDs: rows, columns: [
            DataColumn(id: groupID, name: "Group", kind: .category, cells: [
                .category("A"), .category("A"), .category("B"), .category("B"),
            ]),
            DataColumn(id: valueID, name: "Value", kind: .number, cells: [
                .number(2), .number(4), .invalid(rawValue: "bad", issue: .notNumeric), .missing,
            ]),
        ])
        #expect(source.importTable(original) == nil)
        #expect(source.appendGroupedNumericSummary(
            groupColumnID: groupID,
            valueColumnID: valueID,
            missingPolicy: .excludeRows,
            varianceConvention: .population
        ) == nil)

        #expect(source.materializeAnalysisAsNewDocument() == nil)
        let materializedTable = source.table
        let provenance = try #require(source.materializationProvenance)
        #expect(materializedTable.rowIDs.count == 1)
        #expect(materializedTable.columns.map(\.name) == [
            "Group", "Count", "Minimum Value", "Maximum Value", "Mean Value", "Population variance Value",
        ])
        #expect(materializedTable.columns.map(\.cells[0]) == [
            .category("A"), .number(2), .number(2), .number(4), .number(3), .number(1),
        ])
        #expect(provenance.sourceTable == original)
        #expect(provenance.sourcePipeline == DataTransformPipeline(steps: [
            .groupedNumericSummary(
                groupColumnID: groupID,
                valueColumnID: valueID,
                missingPolicy: .excludeRows,
                varianceConvention: .population
            ),
        ]))
        #expect(provenance.rowOrigins[materializedTable.rowIDs[0]] == .group(
            category: "A",
            sourceRowIDs: [rows[0], rows[1]]
        ))
        #expect(source.transformPipeline.isEmpty)
        #expect(!source.isSaved)
        #expect(source.currentURL == nil)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataMaterialization-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        #expect(reopened.table == materializedTable)
        #expect(reopened.materializationProvenance == provenance)
        #expect(reopened.isSaved)
    }
}
