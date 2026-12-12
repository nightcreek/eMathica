import DataAnalysis
import Foundation
import Testing
@testable import eMathica

@Suite("Attention capture from the current analysis table")
@MainActor
struct AttentionAnalysisCaptureIntegrationTests {
    @Test func transformedRowsRefreshOnlyAfterExplicitRecaptureAndSurviveReopen() async throws {
        let rows = (1 ... 4).map { RowID(rawValue: "attention-analysis-row-\($0)") }
        let featureID = ColumnID(rawValue: "attention-analysis-feature")
        let contextID = ColumnID(rawValue: "attention-analysis-context")
        let table = try DataTable(rowIDs: rows, columns: [
            DataColumn(
                id: featureID,
                name: "特征",
                kind: .number,
                cells: rows.indices.map { .number(Double($0 + 1)) }
            ),
            DataColumn(
                id: contextID,
                name: "上下文",
                kind: .number,
                cells: rows.indices.map { .number(Double(($0 + 1) * 10)) }
            ),
        ])
        let source = DataDocumentStore()
        #expect(source.importTable(table) == nil)
        #expect(source.appendNumericRangeFilter(columnID: featureID, minimum: 2, maximum: 4) == nil)

        let firstAnalysisTable = source.analysisTable
        #expect(firstAnalysisTable.rowIDs == Array(rows[1 ... 3]))

        func study(from snapshot: ProjectedAttentionInputSnapshot) throws -> ProjectedAttentionStudy {
            let width = try #require(snapshot.tokenVectors.first?.count)
            let identity = (0 ..< width).map { row in
                (0 ..< width).map { column in row == column ? 1.0 : 0.0 }
            }
            return try ProjectedAttentionStudy(
                tokenVectors: snapshot.tokenVectors,
                queryWeights: identity,
                keyWeights: identity,
                valueWeights: identity,
                tokenLabels: snapshot.tokenVectors.indices.map { "样本 \($0 + 1)" },
                selectedQueryRow: 0,
                usesSinusoidalPositionEncoding: false,
                usesCausalVisibility: false,
                inputSource: snapshot.source
            )
        }

        let firstSnapshot = try ProjectedAttentionStudy.captureInput(
            from: firstAnalysisTable,
            columnIDs: [contextID, featureID]
        )
        let firstStudy = try study(from: firstSnapshot)
        #expect(firstSnapshot.tokenVectors == [[2, 20], [3, 30], [4, 40]])
        #expect(firstSnapshot.source.rowIDs == Array(rows[1 ... 3]))
        #expect(firstSnapshot.source.columnIDs == [featureID, contextID])
        #expect(firstSnapshot.source.columnNames == ["特征", "上下文"])
        #expect(source.setProjectedAttentionStudy(firstStudy) == nil)

        #expect(source.edit(rowID: rows[1], columnID: featureID, rawValue: "0") == nil)
        #expect(source.analysisTable.rowIDs == Array(rows[2 ... 3]))
        #expect(source.projectedAttentionStudy == firstStudy,
                "Changing the analysis basis must not silently replace the captured X snapshot.")

        let refreshedSnapshot = try ProjectedAttentionStudy.captureInput(
            from: source.analysisTable,
            columnIDs: [contextID, featureID]
        )
        let refreshedStudy = try study(from: refreshedSnapshot)
        #expect(refreshedSnapshot.tokenVectors == [[3, 30], [4, 40]])
        #expect(refreshedSnapshot.source.rowIDs == Array(rows[2 ... 3]))
        #expect(refreshedSnapshot.source.columnIDs == [featureID, contextID])
        #expect(source.setProjectedAttentionStudy(refreshedStudy) == nil)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AttentionAnalysisCapture-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        #expect(reopened.table.rowIDs == rows)
        #expect(reopened.transformPipeline == source.transformPipeline)
        #expect(reopened.analysisTable.rowIDs == Array(rows[2 ... 3]))
        #expect(reopened.projectedAttentionStudy == refreshedStudy)

        for _ in 0 ..< 2_000 where reopened.isEvaluatingAttentionLesson
            || reopened.attentionLessonResult == nil {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        #expect(reopened.isEvaluatingAttentionLesson == false)
        let expectedResult = try AttentionLessonEvaluator.evaluate(.projectedStudy(refreshedStudy))
        #expect(reopened.attentionLessonResult == expectedResult)
    }
}
