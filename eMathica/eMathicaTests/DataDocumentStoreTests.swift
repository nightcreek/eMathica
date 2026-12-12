import DataAnalysis
import DataFeature
import Combine
import CanvasCore
import DocumentModel
import Dispatch
import Foundation
import Metal
import Persistence
import PlaneFeatureApple
import SwiftUI
import XCTest
@testable import eMathica

@MainActor
final class DataDocumentStoreTests: XCTestCase {
    func testFilteredAttentionSnapshotSurvivesDocumentReopenAndRecomputes() async throws {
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
        XCTAssertNil(source.importTable(table))
        XCTAssertNil(source.appendNumericRangeFilter(columnID: featureID, minimum: 2, maximum: 4))

        func study(from snapshot: ProjectedAttentionInputSnapshot) throws -> ProjectedAttentionStudy {
            let width = try XCTUnwrap(snapshot.tokenVectors.first?.count)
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
            from: source.analysisTable,
            columnIDs: [contextID, featureID]
        )
        XCTAssertEqual(firstSnapshot.tokenVectors, [[2, 20], [3, 30], [4, 40]])
        XCTAssertEqual(firstSnapshot.source.rowIDs, Array(rows[1 ... 3]))
        XCTAssertEqual(firstSnapshot.source.columnIDs, [featureID, contextID])
        let firstStudy = try study(from: firstSnapshot)
        XCTAssertNil(source.setProjectedAttentionStudy(firstStudy))

        XCTAssertNil(source.edit(rowID: rows[1], columnID: featureID, rawValue: "0"))
        XCTAssertEqual(source.analysisTable.rowIDs, Array(rows[2 ... 3]))
        XCTAssertEqual(source.projectedAttentionStudy, firstStudy)

        let refreshedSnapshot = try ProjectedAttentionStudy.captureInput(
            from: source.analysisTable,
            columnIDs: [contextID, featureID]
        )
        XCTAssertEqual(refreshedSnapshot.tokenVectors, [[3, 30], [4, 40]])
        XCTAssertEqual(refreshedSnapshot.source.rowIDs, Array(rows[2 ... 3]))
        XCTAssertEqual(refreshedSnapshot.source.columnIDs, [featureID, contextID])
        let refreshedStudy = try study(from: refreshedSnapshot)
        XCTAssertNil(source.setProjectedAttentionStudy(refreshedStudy))

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AttentionAnalysisCapture-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.table.rowIDs, rows)
        XCTAssertEqual(reopened.transformPipeline, source.transformPipeline)
        XCTAssertEqual(reopened.analysisTable.rowIDs, Array(rows[2 ... 3]))
        XCTAssertEqual(reopened.projectedAttentionStudy, refreshedStudy)

        for _ in 0 ..< 2_000 where reopened.isEvaluatingAttentionLesson || reopened.attentionLessonResult == nil {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertFalse(reopened.isEvaluatingAttentionLesson)
        let expectedResult = try AttentionLessonEvaluator.evaluate(.projectedStudy(refreshedStudy))
        XCTAssertEqual(reopened.attentionLessonResult, expectedResult)
    }

    func testRemovingCalculatedColumnDependencyPreservesAnalysisSampleAndAttentionStudy() throws {
        let rows = (1 ... 4).map { RowID(rawValue: "calculated-column-attention-row-\($0)") }
        let featureID = ColumnID(rawValue: "calculated-column-attention-feature")
        let table = try DataTable(rowIDs: rows, columns: [
            DataColumn(
                id: featureID,
                name: "study_hours",
                kind: .number,
                cells: rows.indices.map { .number(Double($0 + 1)) }
            )
        ])
        let store = DataDocumentStore()
        XCTAssertNil(store.importTable(table))
        let snapshot = try ProjectedAttentionStudy.captureInput(from: store.analysisTable, columnIDs: [featureID])
        let study = try ProjectedAttentionStudy(
            tokenVectors: snapshot.tokenVectors,
            queryWeights: [[1.0]],
            keyWeights: [[1.0]],
            valueWeights: [[1.0]],
            tokenLabels: snapshot.tokenVectors.indices.map { "样本 \($0 + 1)" },
            selectedQueryRow: 0,
            usesSinusoidalPositionEncoding: false,
            usesCausalVisibility: false,
            inputSource: snapshot.source
        )
        XCTAssertNil(store.setProjectedAttentionStudy(study))
        XCTAssertNil(store.appendComputedNumericColumn(
            name: "调整后时长",
            expression: .add(.column(featureID), .number("1"))
        ))

        let prerequisiteID = try XCTUnwrap(store.transformPipeline.steps.compactMap { step -> ColumnID? in
            guard case let .computedNumericColumn(id, _, _) = step else { return nil }
            return id
        }.first)
        XCTAssertNil(store.appendComputedNumericColumn(
            name: "调整后时长的两倍",
            expression: .multiply(.column(prerequisiteID), .number("2"))
        ))

        let previousPipeline = store.transformPipeline
        let previousAnalysisTable = store.analysisTable
        let previousStudy = try XCTUnwrap(store.projectedAttentionStudy)
        XCTAssertTrue(previousAnalysisTable.columns.contains(where: { $0.id == prerequisiteID }))
        XCTAssertNotNil(store.removeTransformStep(at: 0))
        XCTAssertEqual(store.transformPipeline, previousPipeline)
        XCTAssertEqual(store.analysisTable, previousAnalysisTable)
        XCTAssertEqual(store.projectedAttentionStudy, previousStudy)
        XCTAssertEqual(store.analysisTransformResult?.receipts.count, 2)
    }

    func testTableEditThatInvalidatesGroupedAnalysisIsRejectedWithoutSampleFallback() throws {
        let rows = [
            RowID(rawValue: "grouped-analysis-keep-1"),
            RowID(rawValue: "grouped-analysis-keep-2"),
            RowID(rawValue: "grouped-analysis-drop")
        ]
        let groupID = ColumnID(rawValue: "grouped-analysis-group")
        let valueID = ColumnID(rawValue: "grouped-analysis-value")
        let table = try DataTable(rowIDs: rows, columns: [
            DataColumn(id: groupID, name: "组别", kind: .category, cells: [
                .category("保留"), .category("保留"), .category("排除")
            ]),
            DataColumn(id: valueID, name: "数值", kind: .number, cells: [
                .number(1), .number(2), .number(3)
            ])
        ])
        let store = DataDocumentStore()
        XCTAssertNil(store.importTable(table))
        XCTAssertNil(store.appendCategoryFilter(columnID: groupID, value: "保留"))
        XCTAssertNil(store.appendGroupedNumericSummary(
            groupColumnID: groupID,
            valueColumnID: valueID,
            missingPolicy: .reject,
            varianceConvention: .population
        ))

        let previousTable = store.table
        let previousAnalysisTable = store.analysisTable
        let previousTransformResult = try XCTUnwrap(store.analysisTransformResult)
        XCTAssertEqual(previousAnalysisTable.rowIDs, Array(rows.prefix(2)))
        XCTAssertNotNil(previousTransformResult.groupedNumericSummary)

        let diagnostic = store.edit(rowID: rows[0], columnID: valueID, rawValue: "")
        XCTAssertTrue(diagnostic?.contains("当前分析步骤") == true)
        XCTAssertEqual(store.table, previousTable)
        XCTAssertEqual(store.analysisTable, previousAnalysisTable)
        XCTAssertEqual(store.analysisTransformResult, previousTransformResult)
    }

    func testNonConvergedSVMModelCannotBeSavedWithChineseDiagnostic() async throws {
        let rows = [RowID(rawValue: "svm-localization-negative"), RowID(rawValue: "svm-localization-positive")]
        let featureID = ColumnID(rawValue: "svm-localization-feature")
        let targetID = ColumnID(rawValue: "svm-localization-target")
        let table = try DataTable(rowIDs: rows, columns: [
            DataColumn(id: featureID, name: "特征", kind: .number, cells: [.number(-2), .number(2)]),
            DataColumn(id: targetID, name: "类别", kind: .category, cells: [.category("否"), .category("是")])
        ])
        let data = try LinearSVMTrainingData(
            table: table,
            selectedRowIDs: rows,
            featureColumnIDs: [featureID],
            targetColumnID: targetID,
            negativeLabel: "否",
            positiveLabel: "是"
        )
        let configuration = try LinearSVMConfiguration(
            c: 1,
            maximumIterations: 1,
            gradientTolerance: 1e-12
        )
        let model = try await LinearSVMTrainer.fit(data, configuration: configuration)
        XCTAssertEqual(model.convergence, .iterationLimit)

        let store = DataDocumentStore()
        XCTAssertEqual(store.keepLinearSVMModel(model), "只有已收敛的 SVM 模型才能保存用于预测。")
        XCTAssertNil(store.linearSVMModel)
    }

    func testAddingColumnThatCollidesWithAnalysisColumnIsRejected() throws {
        let rows = [RowID(rawValue: "computed-name-row-1"), RowID(rawValue: "computed-name-row-2")]
        let sourceColumnID = ColumnID(rawValue: "computed-name-source")
        let table = try DataTable(rowIDs: rows, columns: [
            DataColumn(id: sourceColumnID, name: "输入值", kind: .number, cells: [.number(2), .number(4)])
        ])
        let store = DataDocumentStore()
        XCTAssertNil(store.importTable(table))
        XCTAssertNil(store.appendComputedNumericColumn(
            name: "计算结果",
            expression: .add(.column(sourceColumnID), .number("1"))
        ))

        let previousTable = store.table
        let previousAnalysisTable = store.analysisTable
        let diagnostic = store.addColumn(name: "计算结果", kind: .number)
        XCTAssertTrue(diagnostic?.contains("当前分析步骤") == true)
        XCTAssertEqual(store.table, previousTable)
        XCTAssertEqual(store.analysisTable, previousAnalysisTable)
    }

    func testAsyncDocumentOpenBlocksConcurrentAuthorChangesUntilInstall() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataOpenMutationGate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let rowIDs = (0 ..< 80_000).map { RowID(rawValue: "open-row-\($0)") }
        let table = try DataTable(
            rowIDs: rowIDs,
            columns: [DataColumn(
                id: ColumnID(rawValue: "open-value"),
                name: "打开测试值",
                kind: .number,
                cells: rowIDs.indices.map { .number(Double($0)) }
            )]
        )
        let source = DataDocumentStore()
        XCTAssertNil(source.importTable(table))
        let documentURL = directory.appendingPathComponent("LargeOpen.emathica")
        try await source.save(to: documentURL, directoryURL: directory)

        let store = DataDocumentStore()
        let originalTable = store.table
        let saveDuringOpenURL = directory.appendingPathComponent("MustNotBeWritten.emathica")
        let opening = Task { try await store.openAsynchronously(from: documentURL, directoryURL: directory) }
        for _ in 0 ..< 10_000 {
            if store.isOpeningDocument { break }
            await Task.yield()
        }
        XCTAssertTrue(store.isOpeningDocument, "The large archive should keep the async open gate active while decoding.")

        let firstRow = try XCTUnwrap(originalTable.rowIDs.first)
        let firstColumn = try XCTUnwrap(originalTable.columns.first)
        XCTAssertNotNil(store.edit(rowID: firstRow, columnID: firstColumn.id, rawValue: "999"))
        XCTAssertEqual(store.table, originalTable, "A cell edit must not be lost under the incoming document.")
        XCTAssertNotNil(store.importTable(originalTable), "A direct document replacement must honor the same gate.")
        XCTAssertEqual(store.table, originalTable)
        store.createEmptyTable()
        XCTAssertEqual(store.table, originalTable, "Creating an empty table must not replace the document during decode.")

        do {
            try await store.save(to: saveDuringOpenURL, directoryURL: directory)
            XCTFail("Saving during document decode must be rejected.")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("正在打开另一个 Data 文档"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: saveDuringOpenURL.path))

        try await opening.value
        XCTAssertFalse(store.isOpeningDocument)
        XCTAssertEqual(store.table, table)
        let loadedFirstRow = try XCTUnwrap(store.table.rowIDs.first)
        let loadedFirstColumn = try XCTUnwrap(store.table.columns.first)
        XCTAssertNil(store.edit(rowID: loadedFirstRow, columnID: loadedFirstColumn.id, rawValue: "999"))
        XCTAssertEqual(store.table.column(id: loadedFirstColumn.id)?.cells.first, .number(999))
    }

    func testDataTableBinaryV2StreamsAndPreservesTypedCellsAndIdentity() throws {
        let source = try DataTable(
            rowIDs: ["row-1", "行-2", "row-3", "row-4", "row-5", "row-6"].map(RowID.init(rawValue:)),
            columns: [
                DataColumn(id: ColumnID(rawValue: "number"), name: "测量值", kind: .number, cells: [
                    .number(-0.0), .number(Double.leastNonzeroMagnitude), .missing,
                    .invalid(rawValue: "not-a-number", issue: .notNumeric),
                    .number(Double.greatestFiniteMagnitude), .invalid(rawValue: "∞", issue: .nonFiniteNumber),
                ]),
                DataColumn(id: ColumnID(rawValue: "text"), name: "文本", kind: .text, cells: [
                    .text(""), .text("e\u{301}"), .missing,
                    .invalid(rawValue: "line\nbreak", issue: .undefinedExpression), .text("🍎"),
                    .invalid(rawValue: "raw", issue: .expressionEvaluationFailed),
                ]),
                DataColumn(id: ColumnID(rawValue: "category"), name: "类别", kind: .category, cells: [
                    .category("α"), .missing, .category("A"), .invalid(rawValue: "?", issue: .notNumeric),
                    .category("中文"), .category("β"),
                ]),
                DataColumn(id: ColumnID(rawValue: "boolean"), name: "开关", kind: .boolean, cells: [
                    .boolean(true), .boolean(false), .missing, .invalid(rawValue: "perhaps", issue: .notNumeric),
                    .boolean(false), .boolean(true),
                ]),
            ]
        )

        var streamedChunks: [[UInt8]] = []
        try DataTableDocumentBinaryCodec.encode(source) { chunk in
            XCTAssertLessThanOrEqual(chunk.count, 64 * 1024)
            streamedChunks.append(chunk)
        }
        let encoded = streamedChunks.flatMap { $0 }
        XCTAssertEqual(try DataTableDocumentBinaryCodec.encodedByteCount(source), UInt64(encoded.count))
        XCTAssertEqual(try DataTableDocumentBinaryCodec.encode(source), encoded)

        let decoder = DataTableDocumentBinaryCodec.StreamDecoder(expectedByteCount: UInt64(encoded.count))
        for start in stride(from: 0, to: encoded.count, by: 3) {
            try decoder.append(Data(encoded[start ..< min(start + 3, encoded.count)]))
        }
        let restored = try decoder.finish()
        XCTAssertEqual(restored, source)
        let restoredNegativeZero = try XCTUnwrap(restored.column(id: ColumnID(rawValue: "number")))
        guard case let .number(negativeZero) = restoredNegativeZero.cells[0] else {
            return XCTFail("Expected the first value to remain numeric.")
        }
        XCTAssertEqual(negativeZero.bitPattern, (-0.0).bitPattern)

        let firstCellOffset = 8 + 16
            + source.rowIDs.reduce(0) { $0 + 8 + $1.rawValue.utf8.count }
            + 8 + "number".utf8.count + 8 + "测量值".utf8.count + 1
        var unknownCellTag = encoded
        unknownCellTag[firstCellOffset] = 255
        XCTAssertThrowsError(try DataTableDocumentBinaryCodec.decode(unknownCellTag))
        XCTAssertThrowsError(try DataTableDocumentBinaryCodec.decode(Array(encoded.dropLast())))
        XCTAssertThrowsError(try DataTableDocumentBinaryCodec.decode(encoded + [0]))

        var invalidUTF8 = encoded
        let secondRowFirstByte = 8 + 16 + 8 + source.rowIDs[0].rawValue.utf8.count + 8
        invalidUTF8[secondRowFirstByte] = 0xFF
        XCTAssertThrowsError(try DataTableDocumentBinaryCodec.decode(invalidUTF8))

        let zeroColumnTable = try DataTable(rowIDs: [RowID(rawValue: "empty-1"), RowID(rawValue: "empty-2")], columns: [])
        XCTAssertEqual(
            try DataTableDocumentBinaryCodec.decode(DataTableDocumentBinaryCodec.encode(zeroColumnTable)),
            zeroColumnTable
        )
    }

    func testLegacyJSONDataTableOpensAndResavesAsBinaryV2() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LegacyDataTable-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Legacy.emathica")

        let source = DataDocumentStore()
        let legacyTable = PartitionPayload(
            identifier: "data.table", contentType: "org.emathica.data.table+json", version: 1,
            bytes: Array(try JSONEncoder().encode(source.table))
        )
        let legacyArchive = DocumentSnapshot(
            documentID: DocumentID(), revision: .initial, content: [legacyTable]
        )
        try EmathicaDocumentArchive.write(legacyArchive, to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.table, source.table)
        try await reopened.save(to: url, directoryURL: directory)

        let savedArchive = try EmathicaDocumentArchive.decode(from: url)
        let savedTable = try XCTUnwrap(savedArchive.content.first { $0.identifier == "data.table" })
        XCTAssertEqual(savedTable.version, DataTableDocumentBinaryCodec.version)
        XCTAssertEqual(savedTable.contentType, DataTableDocumentBinaryCodec.contentType)
        XCTAssertEqual(try DataTableDocumentBinaryCodec.decode(savedTable), source.table)
    }

    func testLargeDataTableV2StreamsThroughDocumentStoreSaveAndOpen() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LargeDataTableV2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Large.emathica")

        var csv = "id,value,group,note\n"
        csv.reserveCapacity(5_000_000)
        for index in 0 ..< 150_000 {
            csv += "row-\(index),\(index % 10_000),\(index % 3),sample-\(index)\n"
        }
        let table = try CSVImporter.importTable(
            Data(csv.utf8), options: CSVImportOptions(numericColumns: ["value", "group"])
        )
        XCTAssertEqual(table.rowIDs.count, 150_000)

        let archive = DocumentSnapshot(
            documentID: DocumentID(), revision: .initial,
            content: [try DataTableDocumentBinaryCodec.makeStreamedPayload(table)]
        )
        try EmathicaDocumentArchive.write(archive, to: url)

        let store = DataDocumentStore()
        try store.open(from: url, directoryURL: directory)
        XCTAssertEqual(store.table, table)
        try await store.save(to: url, directoryURL: directory)

        let reopened = DataDocumentStore()
        try reopened.open(from: url, directoryURL: directory)
        XCTAssertEqual(reopened.table, table)
    }

    func testArchiveChecksumFailureDoesNotInstallStreamedDataTableCandidate() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CorruptLargeArchive-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Corrupt.emathica")

        let store = DataDocumentStore()
        let originalTable = store.table
        let streamedLargePayload = StreamedPartitionPayload(
            identifier: "unselected.large", contentType: "application/octet-stream", version: 1,
            byteCount: UInt64(32 * 1024 * 1024 + 1)
        ) { sink in
            let chunk = Data(repeating: 0, count: 64 * 1024)
            var remaining = 32 * 1024 * 1024 + 1
            while remaining > 0 {
                let count = min(remaining, chunk.count)
                try sink.write(Data(chunk.prefix(count)))
                remaining -= count
            }
        }
        let archive = DocumentSnapshot(
            documentID: DocumentID(), revision: .initial,
            content: [try DataTableDocumentBinaryCodec.makeStreamedPayload(originalTable), streamedLargePayload]
        )
        try EmathicaDocumentArchive.write(archive, to: url)

        let archiveSize = try XCTUnwrap(
            FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber
        ).uint64Value
        let handle = try FileHandle(forUpdating: url)
        try handle.seek(toOffset: archiveSize - 5)
        try handle.write(contentsOf: Data([0x01]))
        try handle.close()

        XCTAssertThrowsError(try store.open(from: url)) { error in
            XCTAssertEqual(error as? EmathicaDocumentArchiveError, .checksumMismatch("unselected.large"))
        }
        XCTAssertEqual(store.table, originalTable)
        XCTAssertNil(store.currentURL)
    }

    func testLargeDataTableAndCheckpointShareStreamedDocumentLifecycle() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LargeTableCheckpoint-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Training.emathica")

        var csv = "id,value,label,note\n"
        csv.reserveCapacity(5_500_000)
        for index in 0 ..< 150_000 {
            let label = index.isMultiple(of: 2) ? "negative" : "positive"
            csv += "row-\(index),\(index % 10_000),\(label),sample-\(index)\n"
        }
        let table = try CSVImporter.importTable(
            Data(csv.utf8), options: CSVImportOptions(numericColumns: ["value"], categoryColumns: ["label"])
        )
        let initialArchive = DocumentSnapshot(
            documentID: DocumentID(), revision: .initial,
            content: [try DataTableDocumentBinaryCodec.makeStreamedPayload(table)]
        )
        try EmathicaDocumentArchive.write(initialArchive, to: url)

        let store = DataDocumentStore()
        try store.open(from: url, directoryURL: directory)
        try await store.save(to: url, directoryURL: directory)
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(value) = cell { return value }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 91
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 2, epochCount: 2, batchSize: 4, learningRate: 0.02,
            testFraction: 0.25, seed: 91
        )
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, forDocumentSession: store.documentSessionID
        )
        store.pauseNeuralNetworkTraining()
        for _ in 0 ..< 1_000 where store.neuralNetworkTrainingState.phase == .running {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(
            store.neuralNetworkTrainingState.phase, .paused,
            store.neuralNetworkTrainingState.diagnostic ?? "大表训练没有提供暂停诊断。"
        )
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("检查点已写入当前 Data 文档") == true)

        let metadata = try EmathicaDocumentArchive.inspect(from: url)
        XCTAssertTrue(metadata.partitions.contains { $0.identifier == "data.table" })
        XCTAssertTrue(metadata.partitions.contains {
            $0.identifier == "data.neural-network-training-checkpoint"
        })

        let reopened = DataDocumentStore()
        try reopened.open(from: url, directoryURL: directory)
        XCTAssertEqual(reopened.table, table)
        XCTAssertEqual(reopened.neuralNetworkTrainingCheckpoint, store.neuralNetworkTrainingCheckpoint)
        XCTAssertEqual(reopened.neuralNetworkTrainingState.phase, .paused)
        XCTAssertTrue(reopened.neuralNetworkTrainingState.canResume)
    }

    func testCrossAttentionStudySurvivesUndoSaveOpenAndRecomputes() async throws {
        let source = DataDocumentStore()
        let study = try CrossAttentionStudy.makeTeachingExample()
        XCTAssertNil(source.setCrossAttentionStudy(study))
        XCTAssertEqual(source.crossAttentionStudy, study)
        XCTAssertNil(source.undo())
        XCTAssertNil(source.crossAttentionStudy)
        XCTAssertNil(source.redo())
        XCTAssertEqual(source.crossAttentionStudy, study)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataCrossAttention-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.crossAttentionStudy, study)
        for _ in 0 ..< 100 where reopened.isEvaluatingCrossAttention {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertFalse(reopened.isEvaluatingCrossAttention)
        XCTAssertEqual(
            reopened.crossAttentionResult,
            try CrossAttention.evaluate(study),
            "Opening the document restores author parameters and recomputes the derived result."
        )
    }

    func testCrossAttentionEvaluationDoesNotReplaceOrdinaryAttentionResult() async throws {
        let store = DataDocumentStore()
        let sessionID = store.documentSessionID
        let ordinaryRequest = AttentionLessonRequest.singleQuery(
            query: [1, 0], keys: [[1, 0], [0, 1], [1, 1]],
            values: [[2, 0], [0, 4], [1, 2]], tokenLabels: ["词元 1", "词元 2", "词元 3"]
        )
        let expectedOrdinary = try AttentionLessonEvaluator.evaluate(ordinaryRequest)
        store.evaluateAttentionLesson(ordinaryRequest, forDocumentSession: sessionID)
        for _ in 0 ..< 200 where store.isEvaluatingAttentionLesson {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertEqual(store.attentionLessonResult, expectedOrdinary)

        let crossStudy = try CrossAttentionStudy.makeTeachingExample()
        XCTAssertNil(store.setCrossAttentionStudy(crossStudy, forDocumentSession: sessionID))
        store.evaluateAttentionLesson(.crossAttentionStudy(crossStudy), forDocumentSession: sessionID)
        for _ in 0 ..< 200 where store.isEvaluatingCrossAttention {
            try await Task.sleep(nanoseconds: 5_000_000)
        }

        XCTAssertFalse(store.isEvaluatingCrossAttention)
        XCTAssertEqual(store.attentionLessonResult, expectedOrdinary,
                       "A CrossAttention result must not become the ordinary Attention panel result.")
        XCTAssertEqual(store.crossAttentionResult, try CrossAttention.evaluate(crossStudy))
    }

    func testCoexistingAttentionStudiesAllRecomputeSeriallyAfterDocumentOpen() async throws {
        let source = DataDocumentStore()
        let projectedStudy = try ProjectedAttentionStudy(
            tokenVectors: [[1, 0], [0, 1], [1, 1]],
            queryWeights: [[1, 0], [0, 1]], keyWeights: [[1, 0], [0, 1]],
            valueWeights: [[2, 0], [0, 1]], tokenLabels: ["源 1", "源 2", "源 3"],
            selectedQueryRow: 1, usesSinusoidalPositionEncoding: false, usesCausalVisibility: false
        )
        let crossStudy = try CrossAttentionStudy.makeTeachingExample()
        let decoderStudy = try TransformerEncoderDecoderStudy.makeTeachingExample()
        XCTAssertNil(source.setProjectedAttentionStudy(projectedStudy))
        XCTAssertNil(source.setCrossAttentionStudy(crossStudy))
        XCTAssertNil(source.setTransformerEncoderDecoderStudy(decoderStudy, forDocumentSession: source.documentSessionID))

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataCoexistingAttentionStudies-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        let staleDocumentSessionID = reopened.documentSessionID
        try reopened.open(from: url)
        reopened.evaluateAttentionLesson(
            .singleQuery(
                query: [1, 0], keys: [[1, 0], [0, 1], [1, 1]],
                values: [[2, 0], [0, 4], [1, 2]], tokenLabels: ["旧文档查询", "旧位置 2", "旧位置 3"]
            ),
            forDocumentSession: staleDocumentSessionID
        )
        for _ in 0 ..< 2_000 where reopened.isEvaluatingTransformerEncoderDecoder
            || reopened.isEvaluatingCrossAttention || reopened.isEvaluatingAttentionLesson
            || reopened.transformerEncoderDecoderResult == nil
            || reopened.crossAttentionResult == nil || reopened.attentionLessonResult == nil {
            try await Task.sleep(nanoseconds: 5_000_000)
        }

        XCTAssertEqual(reopened.projectedAttentionStudy, projectedStudy)
        XCTAssertEqual(reopened.crossAttentionStudy, crossStudy)
        XCTAssertEqual(reopened.transformerEncoderDecoderStudy, decoderStudy)
        XCTAssertEqual(reopened.attentionLessonResult,
                       try AttentionLessonEvaluator.evaluate(.projectedStudy(projectedStudy)))
        XCTAssertEqual(reopened.crossAttentionResult, try CrossAttention.evaluate(crossStudy))
        XCTAssertEqual(reopened.transformerEncoderDecoderResult,
                       try TransformerEncoderDecoder.evaluate(decoderStudy))
        XCTAssertNil(reopened.activeComputeTaskDescription)
    }

    func testTransformerEncoderDecoderStudySurvivesUndoSaveOpenAndRecomputes() async throws {
        let source = DataDocumentStore()
        let legacyURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataWithoutTransformerEncoderDecoder-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: legacyURL) }
        try await source.save(to: legacyURL)
        let legacyDocument = DataDocumentStore()
        try legacyDocument.open(from: legacyURL)
        XCTAssertNil(legacyDocument.transformerEncoderDecoderStudy)

        let study = try TransformerEncoderDecoderStudy.makeTeachingExample()
        XCTAssertNotNil(study.outputProjection, "The teaching example includes a small manually authored candidate readout.")
        XCTAssertNil(source.setTransformerEncoderDecoderStudy(study, forDocumentSession: source.documentSessionID))
        XCTAssertEqual(source.transformerEncoderDecoderStudy, study)
        XCTAssertNil(source.undo())
        XCTAssertNil(source.transformerEncoderDecoderStudy)
        XCTAssertNil(source.redo())
        XCTAssertEqual(source.transformerEncoderDecoderStudy, study)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataTransformerEncoderDecoder-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformerEncoderDecoderStudy, study)
        for _ in 0 ..< 100 where reopened.isEvaluatingTransformerEncoderDecoder {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertFalse(reopened.isEvaluatingTransformerEncoderDecoder)
        XCTAssertEqual(
            reopened.transformerEncoderDecoderResult,
            try TransformerEncoderDecoder.evaluate(study),
            "Opening the document restores author parameters and recomputes the derived result."
        )
        XCTAssertEqual(
            reopened.transformerEncoderDecoderResult?.outputProjection,
            try TransformerEncoderDecoder.evaluate(study).outputProjection,
            "The optional output mapping is saved as author configuration and recomputed after reopen."
        )
    }

    func testClassificationPracticeCreatesCleanNewDocumentSession() throws {
        let store = DataDocumentStore()
        let previousSessionID = store.documentSessionID

        XCTAssertNil(store.createClassificationPracticeTable())

        XCTAssertNotEqual(store.documentSessionID, previousSessionID)
        XCTAssertEqual(store.documentName, "二分类练习")
        XCTAssertNil(store.currentURL)
        XCTAssertFalse(store.isSaved)
        XCTAssertFalse(store.canUndo)
        XCTAssertFalse(store.canRedo)
        XCTAssertEqual(store.table.rowIDs.count, 8)
        XCTAssertEqual(store.table.columns.map(\.kind), [.number, .number, .category])
        XCTAssertEqual(Set(store.table.columns.map(\.id)).count, 3)
        XCTAssertTrue(store.table.columns.flatMap(\.cells).allSatisfy { cell in
            switch cell {
            case .number, .category: true
            case .text, .boolean, .missing, .invalid: false
            }
        })

        let target = try XCTUnwrap(store.table.columns.last)
        let categoryCounts = Dictionary(grouping: target.cells.compactMap { cell -> String? in
            guard case let .category(label) = cell else { return nil }
            return label
        }, by: \.self).mapValues(\.count)
        XCTAssertEqual(categoryCounts.values.sorted(), [4, 4])
        XCTAssertNil(store.linearSVMModel)
        XCTAssertNil(store.neuralNetworkExperiment)
        XCTAssertNil(store.projectedAttentionStudy)
    }

    func testAttentionPracticeCreatesFiniteNumericVectorTableInNewUnsavedSession() throws {
        let store = DataDocumentStore()
        let previousSessionID = store.documentSessionID

        XCTAssertNil(store.createAttentionPracticeTable())

        XCTAssertNotEqual(store.documentSessionID, previousSessionID)
        XCTAssertEqual(store.documentName, "Attention 向量练习")
        XCTAssertNil(store.currentURL)
        XCTAssertFalse(store.isSaved)
        XCTAssertFalse(store.canUndo)
        XCTAssertFalse(store.canRedo)
        XCTAssertEqual(store.table.rowIDs.count, 4)
        XCTAssertEqual(store.table.columns.map(\.kind), [.number, .number])
        XCTAssertEqual(store.table.columns.map(\.name), ["向量维度 1", "向量维度 2"])
        XCTAssertEqual(Set(store.table.rowIDs).count, 4)
        XCTAssertEqual(Set(store.table.columns.map(\.id)).count, 2)
        XCTAssertEqual(store.table.columns.map(\.cells), [
            [.number(1), .number(0), .number(1), .number(2)],
            [.number(0), .number(1), .number(1), .number(1)]
        ])
        XCTAssertTrue(store.table.columns.flatMap(\.cells).allSatisfy { cell in
            guard case let .number(value) = cell else { return false }
            return value.isFinite
        })
        XCTAssertNil(store.projectedAttentionStudy)

        let snapshot = try ProjectedAttentionStudy.captureInput(
            from: store.table,
            columnIDs: store.table.columns.map(\.id)
        )
        XCTAssertEqual(snapshot.tokenVectors, [[1, 0], [0, 1], [1, 1], [2, 1]])
        XCTAssertEqual(snapshot.source.rowIDs, store.table.rowIDs)
        XCTAssertEqual(snapshot.source.columnIDs, store.table.columns.map(\.id))
        XCTAssertEqual(snapshot.source.columnNames, ["向量维度 1", "向量维度 2"])
    }

    func testAttentionPracticeCreatesFreshRowAndColumnIdentitiesEachTime() throws {
        let store = DataDocumentStore()
        XCTAssertNil(store.createAttentionPracticeTable())
        let firstRowIDs = Set(store.table.rowIDs)
        let firstColumnIDs = Set(store.table.columns.map(\.id))

        XCTAssertNil(store.createAttentionPracticeTable())

        XCTAssertTrue(firstRowIDs.isDisjoint(with: Set(store.table.rowIDs)))
        XCTAssertTrue(firstColumnIDs.isDisjoint(with: Set(store.table.columns.map(\.id))))
    }

    func testAttentionPracticeDoesNotModifyPreviouslySavedDocument() async throws {
        let store = DataDocumentStore()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataAttentionPracticeSource-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await store.save(to: url)
        let savedSource = try Data(contentsOf: url)
        let savedSessionID = store.documentSessionID

        XCTAssertNil(store.createAttentionPracticeTable())

        XCTAssertNotEqual(store.documentSessionID, savedSessionID)
        XCTAssertEqual(try Data(contentsOf: url), savedSource)
        XCTAssertNil(store.currentURL)
        XCTAssertFalse(store.isSaved)
    }

    func testUndoRedoRestoresTableAndAnalysisPipelineAsDocumentContent() throws {
        let store = DataDocumentStore()
        let row = try XCTUnwrap(store.table.rowIDs.first)
        let value = try XCTUnwrap(store.table.columns.first(where: { $0.name == "study_hours" }))
        XCTAssertFalse(store.canUndo)
        XCTAssertFalse(store.canRedo)

        XCTAssertNil(store.edit(rowID: row, columnID: value.id, rawValue: "9"))
        XCTAssertTrue(store.canUndo)
        XCTAssertFalse(store.canRedo)
        XCTAssertEqual(store.table.column(id: value.id)?.cells.first, .number(9))
        XCTAssertNil(store.undo())
        XCTAssertEqual(store.table.column(id: value.id)?.cells.first, .number(1))
        XCTAssertFalse(store.canUndo)
        XCTAssertTrue(store.canRedo)
        XCTAssertNil(store.redo())
        XCTAssertEqual(store.table.column(id: value.id)?.cells.first, .number(9))
        XCTAssertTrue(store.canUndo)
        XCTAssertFalse(store.canRedo)

        let student = try XCTUnwrap(store.table.columns.first(where: { $0.name == "student" }))
        XCTAssertNil(store.appendTextFilter(columnID: student.id, value: "Ada"))
        XCTAssertEqual(store.analysisTable.rowIDs, [row])
        XCTAssertNil(store.undo())
        XCTAssertTrue(store.transformPipeline.isEmpty)
        XCTAssertEqual(store.table.column(id: value.id)?.cells.first, .number(9))
        XCTAssertNil(store.redo())
        XCTAssertEqual(store.transformPipeline.steps, [.textEquals(columnID: student.id, value: "Ada")])
        XCTAssertEqual(store.analysisTable.rowIDs, [row])
    }

    func testTablePasteCommitsOnceAndRejectsInvalidBlockWithoutChangingDocument() throws {
        let store = DataDocumentStore()
        let original = store.table
        let firstRow = try XCTUnwrap(original.rowIDs.last)
        let studyHours = try XCTUnwrap(original.columns.first(where: { $0.name == "study_hours" }))

        let invalidDiagnostic = store.pasteCells(
            rowID: original.rowIDs[3],
            columnID: studyHours.id,
            text: "4\t90\tTuring\nnot-a-number\t100\tHopper"
        )
        XCTAssertEqual(
            invalidDiagnostic,
            "Paste rejected: destination row 5, column ‘study_hours’ cannot accept ‘not-a-number’ as number. No cells were changed."
        )
        XCTAssertEqual(store.table, original)
        XCTAssertFalse(store.canUndo)
        XCTAssertFalse(store.canRedo)

        XCTAssertNil(store.pasteCells(
            rowID: firstRow,
            columnID: studyHours.id,
            text: "4\t90\tTuring\r\n5\t100\tHopper"
        ))
        XCTAssertEqual(store.table.rowIDs.count, original.rowIDs.count + 1)
        XCTAssertEqual(Array(store.table.rowIDs.prefix(original.rowIDs.count)), original.rowIDs)
        XCTAssertEqual(Array(store.table.columns.first(where: { $0.name == "study_hours" })?.cells.suffix(2) ?? []), [.number(4), .number(5)])
        XCTAssertEqual(Array(store.table.columns.first(where: { $0.name == "score" })?.cells.suffix(2) ?? []), [.number(90), .number(100)])
        XCTAssertEqual(Array(store.table.columns.first(where: { $0.name == "student" })?.cells.suffix(2) ?? []), [.text("Turing"), .text("Hopper")])
        XCTAssertTrue(store.canUndo)
        XCTAssertNil(store.undo())
        XCTAssertEqual(store.table, original)
        XCTAssertTrue(store.canRedo)
        XCTAssertNil(store.redo())
        XCTAssertEqual(store.table.rowIDs.count, original.rowIDs.count + 1)
        XCTAssertEqual(Array(store.table.columns.first(where: { $0.name == "student" })?.cells.suffix(2) ?? []), [.text("Turing"), .text("Hopper")])
    }

    func testEditedDataTableSurvivesNativeDocumentSaveAndOpen() async throws {
        let source = DataDocumentStore()
        let rowID = try XCTUnwrap(source.table.rowIDs.first)
        let column = try XCTUnwrap(source.table.columns.first(where: { $0.name == "study_hours" }))
        XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: "1.5"))
        let expected = source.table

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataDocumentStore-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }

        try await source.save(to: url)
        XCTAssertTrue(source.isSaved)
        XCTAssertEqual(source.currentURL, url.standardizedFileURL.resolvingSymlinksInPath())

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.table, expected)
        XCTAssertTrue(reopened.isSaved)
        XCTAssertFalse(reopened.canUndo, "Runtime undo history is not persisted in the document.")
        XCTAssertFalse(reopened.canRedo, "Runtime redo history is not persisted in the document.")
        let restoredColumn = try XCTUnwrap(reopened.table.columns.first(where: { $0.name == "study_hours" }))
        XCTAssertNil(reopened.edit(rowID: rowID, columnID: restoredColumn.id, rawValue: "1.5"))
        XCTAssertTrue(reopened.isSaved, "An unchanged cell submission must not dirty a reopened document.")
        let statistics = try DescriptiveStatistics.summarize(
            reopened.table,
            columnID: restoredColumn.id,
            missingPolicy: .excludeRows,
            varianceConvention: .population
        )
        XCTAssertEqual(statistics.mean, 13.0 / 6.0, accuracy: 1e-12)
        XCTAssertEqual(statistics.validRows, 3)
        XCTAssertEqual(statistics.missingRows, 1)
        XCTAssertEqual(statistics.invalidRows, 1)
    }

    func testProjectedAttentionStudySurvivesSaveOpenAndUndo() async throws {
        let source = DataDocumentStore()
        func identityBlock(_ activation: TransformerFeedForwardActivation) -> TransformerEncoderBlockConfiguration {
            TransformerEncoderBlockConfiguration(
                firstNormalizationScale: [1, 1],
                firstNormalizationBias: [0, 0],
                feedForwardInputWeights: [[1, 0], [0, 1]],
                feedForwardHiddenBias: [0, 0],
                feedForwardOutputWeights: [[1, 0], [0, 1]],
                feedForwardOutputBias: [0, 0],
                secondNormalizationScale: [1, 1],
                secondNormalizationBias: [0, 0],
                feedForwardActivation: activation
            )
        }
        let study = try ProjectedAttentionStudy(
            tokenVectors: [[1, 0], [0, 1], [1, 1]],
            queryWeights: [[1, 0], [0, 1]],
            keyWeights: [[1, 0.5], [0.5, 1]],
            valueWeights: [[2, 0], [0, 1]],
            tokenLabels: ["A", "B", "C"],
            selectedQueryRow: 1,
            usesSinusoidalPositionEncoding: true,
            usesCausalVisibility: true,
            inputSource: ProjectedAttentionInputSource(
                rowIDs: [RowID(rawValue: "row-1"), RowID(rawValue: "row-2"), RowID(rawValue: "row-3")],
                columnIDs: [ColumnID(rawValue: "feature-a"), ColumnID(rawValue: "feature-b")],
                columnNames: ["特征 A", "特征 B"]
            ),
            multiHeadConfiguration: MultiHeadAttentionConfiguration(
                heads: [
                    AttentionHeadWeights(query: [[1, 0], [0, 1]], key: [[1, 0], [0, 1]], value: [[1, 0], [0, 1]]),
                    AttentionHeadWeights(query: [[1, 0], [0, 1]], key: [[0, 1], [1, 0]], value: [[0, 1], [1, 0]])
                ],
                outputWeights: [[0.5, 0], [0, 0.5], [0.5, 0], [0, 0.5]],
                selectedHeadIndex: 1
            ),
            encoderBlockConfiguration: identityBlock(.gelu),
            encoderStackConfiguration: [
                TransformerEncoderLayerConfiguration(
                    heads: [
                        AttentionHeadWeights(query: [[1, 0], [0, 1]], key: [[1, 0], [0, 1]], value: [[1, 0], [0, 1]]),
                        AttentionHeadWeights(query: [[1, 0], [0, 1]], key: [[0, 1], [1, 0]], value: [[0, 1], [1, 0]])
                    ],
                    attentionOutputWeights: [[0.5, 0], [0, 0.5], [0.5, 0], [0, 0.5]],
                    block: identityBlock(.gelu)
                ),
                TransformerEncoderLayerConfiguration(
                    heads: [
                        AttentionHeadWeights(query: [[0, 1], [1, 0]], key: [[1, 0], [0, 1]], value: [[1, 0], [0, 1]]),
                        AttentionHeadWeights(query: [[1, 0], [0, 1]], key: [[0, 1], [1, 0]], value: [[0, 1], [1, 0]])
                    ],
                    attentionOutputWeights: [[0, 0.5], [0.5, 0], [0.5, 0], [0, 0.5]],
                    block: identityBlock(.relu)
                )
            ]
        )
        let expectedStackResult = try TransformerEncoderStack.evaluate(study: study)
        XCTAssertNil(source.setProjectedAttentionStudy(study))
        XCTAssertEqual(source.projectedAttentionStudy, study)
        XCTAssertNil(source.undo())
        XCTAssertNil(source.projectedAttentionStudy)
        XCTAssertNil(source.redo())
        XCTAssertEqual(source.projectedAttentionStudy, study)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataAttentionStudy-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        let restoredStudy = try XCTUnwrap(reopened.projectedAttentionStudy)
        XCTAssertEqual(restoredStudy, study)
        XCTAssertEqual(restoredStudy.encoderBlockConfiguration?.feedForwardActivation, .gelu)
        XCTAssertEqual(restoredStudy.encoderStackConfiguration?[0].block.feedForwardActivation, .gelu)
        XCTAssertEqual(restoredStudy.encoderStackConfiguration?[1].block.feedForwardActivation, .relu)
        XCTAssertEqual(try TransformerEncoderStack.evaluate(study: restoredStudy), expectedStackResult)
        XCTAssertTrue(reopened.isSaved)
        for _ in 0 ..< 100 where reopened.isEvaluatingAttentionLesson {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertFalse(reopened.isEvaluatingAttentionLesson)
        XCTAssertEqual(
            reopened.attentionLessonResult,
            try AttentionLessonEvaluator.evaluate(.multiHeadStudy(restoredStudy)),
            "Opening a document restores author parameters and recomputes derived Attention results."
        )

        let reopenedSessionID = reopened.documentSessionID
        reopened.evaluateTransformerEncoderStack(forDocumentSession: reopenedSessionID)
        for _ in 0..<100 where reopened.isEvaluatingTransformerEncoderStack {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertFalse(reopened.isEvaluatingTransformerEncoderStack)
        XCTAssertEqual(reopened.transformerEncoderStackResult, expectedStackResult)

        reopened.selectTransformerEncoderStackQueryRow(2, forDocumentSession: reopenedSessionID)
        let selectedStudy = try XCTUnwrap(reopened.projectedAttentionStudy)
        XCTAssertEqual(selectedStudy.selectedQueryRow, 2)
        XCTAssertEqual(reopened.transformerEncoderStackResult, try expectedStackResult.selecting(queryRow: 2))
        XCTAssertTrue(reopened.canUndo)
        XCTAssertFalse(reopened.isSaved)

        XCTAssertNil(reopened.undo())
        XCTAssertEqual(reopened.projectedAttentionStudy?.selectedQueryRow, 1)
        XCTAssertNil(reopened.transformerEncoderStackResult, "History changes invalidate derived stack results.")
        XCTAssertNil(reopened.redo())
        XCTAssertEqual(reopened.projectedAttentionStudy?.selectedQueryRow, 2)
        XCTAssertNil(reopened.transformerEncoderStackResult)

        let selectedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataAttentionSelectedQuery-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: selectedURL) }
        try await reopened.save(to: selectedURL)
        let selectedReopen = DataDocumentStore()
        try selectedReopen.open(from: selectedURL)
        XCTAssertEqual(selectedReopen.projectedAttentionStudy?.selectedQueryRow, 2)
        XCTAssertEqual(
            try TransformerEncoderStack.evaluate(study: XCTUnwrap(selectedReopen.projectedAttentionStudy)),
            try expectedStackResult.selecting(queryRow: 2)
        )

        selectedReopen.evaluateTransformerEncoderStack(forDocumentSession: selectedReopen.documentSessionID)
        selectedReopen.cancelTransformerEncoderStackEvaluation()
        XCTAssertFalse(selectedReopen.isEvaluatingTransformerEncoderStack)
        XCTAssertNil(selectedReopen.transformerEncoderStackResult)
        for _ in 0..<20 {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertNil(selectedReopen.transformerEncoderStackResult,
                     "A cancelled request must not publish a late result.")
    }

    func testImportStartsIsolatedDocumentWithoutPriorAttentionHistory() throws {
        let source = DataDocumentStore()
        let originalRow = try XCTUnwrap(source.table.rowIDs.first)
        let originalNumericColumns = source.table.columns.filter { $0.kind == .number }
        let staleRegressionConfiguration = try SimpleLinearRegressionConfiguration(
            predictorColumnID: originalNumericColumns[0].id,
            responseColumnID: originalNumericColumns[1].id,
            missingValuePolicy: .excludeRows,
            confidenceLevel: .ninetyFive
        )
        let study = try ProjectedAttentionStudy(
            tokenVectors: [[1, 0], [0, 1]],
            queryWeights: [[1, 0], [0, 1]],
            keyWeights: [[1, 0], [0, 1]],
            valueWeights: [[1, 0], [0, 1]],
            tokenLabels: ["A", "B"],
            selectedQueryRow: 1,
            usesSinusoidalPositionEncoding: false,
            usesCausalVisibility: false
        )
        XCTAssertNil(source.setProjectedAttentionStudy(study))
        XCTAssertTrue(source.canUndo)

        let imported = try CSVImporter.importTable(
            Data("value\n3\n4\n".utf8),
            options: CSVImportOptions(numericColumns: ["value"])
        )
        let previousSessionID = source.documentSessionID
        XCTAssertNil(source.importTable(imported))

        XCTAssertNotEqual(source.documentSessionID, previousSessionID)
        XCTAssertEqual(source.table, imported)
        XCTAssertNil(source.projectedAttentionStudy)
        XCTAssertFalse(source.canUndo)
        XCTAssertFalse(source.canRedo)

        XCTAssertNotNil(source.setProjectedAttentionStudy(study, forDocumentSession: previousSessionID))
        XCTAssertNil(source.setLinearRegressionConfiguration(
            staleRegressionConfiguration,
            forDocumentSession: previousSessionID
        ))
        XCTAssertNil(source.edit(
            rowID: originalRow,
            columnID: originalNumericColumns[0].id,
            rawValue: "9",
            forDocumentSession: previousSessionID
        ))
        XCTAssertNil(source.pasteCells(
            rowID: originalRow,
            columnID: originalNumericColumns[0].id,
            text: "9\t10",
            forDocumentSession: previousSessionID
        ))
        XCTAssertNil(source.projectedAttentionStudy)
        XCTAssertNil(source.linearRegressionConfiguration)
        XCTAssertFalse(source.canUndo)
        XCTAssertFalse(source.canRedo)
    }

    func testFittedLinearSVMModelSurvivesNativeDocumentRoundTripAndSourceEdits() async throws {
        let rows = (0 ..< 4).map { RowID(rawValue: "persisted-svm-\($0)") }
        let featureID = ColumnID(rawValue: "persisted-svm-feature")
        let targetID = ColumnID(rawValue: "persisted-svm-target")
        let table = try DataTable(rowIDs: rows, columns: [
            DataColumn(id: featureID, name: "signal", kind: .number,
                       cells: [-2, -1, 1, 2].map(TableCell.number)),
            DataColumn(id: targetID, name: "class", kind: .category,
                       cells: ["no", "no", "yes", "yes"].map(TableCell.category))
        ])
        let split = try LinearSVMDataSplit.stratifiedHoldout(
            table: table, targetColumnID: targetID, negativeLabel: "no", positiveLabel: "yes",
            testFraction: 0.5, seed: 17
        )
        let trainingData = try LinearSVMTrainingData(
            table: table,
            selectedRowIDs: split.trainingRowIDs,
            featureColumnIDs: [featureID],
            targetColumnID: targetID,
            negativeLabel: "no",
            positiveLabel: "yes"
        )
        let testData = try LinearSVMTrainingData(
            table: table,
            selectedRowIDs: split.testRowIDs,
            featureColumnIDs: [featureID],
            targetColumnID: targetID,
            negativeLabel: "no",
            positiveLabel: "yes"
        )
        let model = try await LinearSVMTrainer.fit(
            trainingData,
            configuration: LinearSVMConfiguration(c: 1)
        )
        let report = try LinearSVMEvaluator.evaluate(model, testData: testData)
        let experiment = try LinearSVMExperimentRecord(
            split: split, model: model, report: report,
            trainingData: trainingData, testData: testData
        )
        let source = DataDocumentStore()
        let originalBasisRevision = source.analysisBasisRevision
        XCTAssertNil(source.keepLinearSVMExperiment(experiment))
        XCTAssertEqual(source.linearSVMModel, model)
        XCTAssertEqual(source.linearSVMExperiment, experiment)
        XCTAssertEqual(source.analysisBasisRevision, originalBasisRevision,
                       "Saving an experiment must not make the analyzed data basis appear to have changed.")

        XCTAssertNil(source.undo())
        XCTAssertNil(source.linearSVMModel)
        XCTAssertNil(source.linearSVMExperiment)
        XCTAssertEqual(source.analysisBasisRevision, originalBasisRevision,
                       "Undoing the saved experiment must not invalidate the data basis.")
        XCTAssertNil(source.redo())
        XCTAssertEqual(source.linearSVMModel, model)
        XCTAssertEqual(source.linearSVMExperiment, experiment)

        let rowID = try XCTUnwrap(source.table.rowIDs.first)
        let column = try XCTUnwrap(source.table.columns.first(where: { $0.name == "study_hours" }))
        XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: "8"))
        XCTAssertGreaterThan(source.analysisBasisRevision, originalBasisRevision)
        XCTAssertEqual(source.linearSVMModel, model,
                       "A fixed prediction artifact remains available when the source table changes.")

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataDocumentStore-SVM-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        let restoredModel = try XCTUnwrap(reopened.linearSVMModel)
        XCTAssertEqual(restoredModel, model)
        XCTAssertEqual(try restoredModel.predict(features: [2]).label, "yes")
        XCTAssertEqual(reopened.linearSVMExperiment, experiment)
        XCTAssertTrue(try XCTUnwrap(reopened.linearSVMExperiment).canRetrain)
        XCTAssertTrue(reopened.isSaved)
    }

    func testNeuralNetworkExperimentSurvivesNativeDocumentRoundTripAndUndoRedo() async throws {
        let rows = (0 ..< 8).map { RowID(rawValue: "persisted-nn-\($0)") }
        let featureID = ColumnID(rawValue: "persisted-nn-feature")
        let targetID = ColumnID(rawValue: "persisted-nn-target")
        let table = try DataTable(rowIDs: rows, columns: [
            DataColumn(id: featureID, name: "signal", kind: .number,
                       cells: [-4, -3, -2, -1, 1, 2, 3, 4].map(TableCell.number)),
            DataColumn(id: targetID, name: "class", kind: .category,
                       cells: ["no", "no", "no", "no", "yes", "yes", "yes", "yes"].map(TableCell.category))
        ])
        let split = try NeuralBinaryNetworkSplit.make(
            table: table, featureColumnIDs: [featureID], targetColumnID: targetID,
            negativeLabel: "no", positiveLabel: "yes", testFraction: 0.25, seed: 43
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 3, epochCount: 8, batchSize: 2, learningRate: 0.05, testFraction: 0.25, seed: 43
        )
        let model = try await NeuralBinaryNetworkTrainer.fit(split.trainingData, configuration: configuration)
        let report = try NeuralBinaryNetworkEvaluator.evaluate(model, on: split.testData)
        let experiment = try NeuralBinaryNetworkExperimentRecord(split: split, configuration: configuration, model: model, report: report)

        let source = DataDocumentStore()
        XCTAssertNil(source.keepNeuralNetworkExperiment(experiment))
        XCTAssertEqual(source.neuralNetworkExperiment, experiment)
        XCTAssertNil(source.undo())
        XCTAssertNil(source.neuralNetworkExperiment)
        XCTAssertNil(source.redo())
        XCTAssertEqual(source.neuralNetworkExperiment, experiment)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataDocumentStore-NeuralNetwork-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)
        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        let restored = try XCTUnwrap(reopened.neuralNetworkExperiment)
        XCTAssertEqual(restored, experiment)
        XCTAssertEqual(try restored.reevaluate(restored.model), report)
        let retrained = try await restored.retrain()
        XCTAssertEqual(retrained, model)
        XCTAssertTrue(reopened.isSaved)
    }

    func testBernoulliStudyDefinitionAndCompletedResultSurviveNativeDocumentRoundTrip() async throws {
        let source = DataDocumentStore()
        let distribution = try BernoulliDistribution(probabilityOfSuccess: 0.3)
        let definition = try BernoulliStudy(
            distribution: distribution,
            sampleCount: 1_000,
            seed: 12_345,
            confidenceLevel: .ninetyNine
        )
        let sample = try await BernoulliSampler.sample(distribution, sampleCount: 1_000, seed: 12_345)
        let completedStudy = try definition.completed(with: sample)
        XCTAssertNil(source.setBernoulliStudy(completedStudy))
        let expectedTable = source.table

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataBernoulliStudy-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }

        try await source.save(to: url)
        XCTAssertTrue(source.isSaved)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.table, expectedTable)
        XCTAssertEqual(reopened.bernoulliStudy, completedStudy)
        XCTAssertEqual(reopened.bernoulliStudy?.result, sample)
        XCTAssertEqual(reopened.bernoulliStudy?.confidenceLevel, .ninetyNine)
        XCTAssertTrue(reopened.isSaved)
        XCTAssertNil(reopened.setBernoulliStudy(completedStudy))
        XCTAssertTrue(reopened.isSaved, "Re-applying the reopened study must not dirty an unchanged document.")
    }

    func testContinuousUniformStudySurvivesNativeDocumentRoundTrip() async throws {
        let source = DataDocumentStore()
        let distribution = try ContinuousUniformDistribution(lowerBound: -1.5, upperBound: 4.5)
        let study = try ContinuousUniformStudy(distribution: distribution)
        XCTAssertNil(source.setContinuousUniformStudy(study))

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataContinuousUniform-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.continuousUniformStudy, study)
        XCTAssertEqual(reopened.continuousUniformStudy?.distribution.probabilityDensity(at: 1.5), 1.0 / 6.0)
        XCTAssertTrue(reopened.isSaved)
    }

    func testNormalStudySurvivesNativeDocumentRoundTrip() async throws {
        let source = DataDocumentStore()
        let distribution = try NormalDistribution(mean: 2.5, standardDeviation: 3)
        let definition = try NormalStudy(
            distribution: distribution,
            sampleCount: 4_096,
            seed: 72,
            meanConfidenceLevel: .ninety
        )
        let result = try await NormalSampler.sample(distribution, sampleCount: 4_096, seed: 72)
        let study = try definition.completed(with: result)
        XCTAssertNil(source.setNormalStudy(study))

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataNormalStudy-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.normalStudy, study)
        XCTAssertEqual(reopened.normalStudy?.distribution.expectedValue, 2.5)
        XCTAssertEqual(reopened.normalStudy?.distribution.cumulativeProbability(at: 2.5), 0.5)
        XCTAssertEqual(reopened.normalStudy?.result?.mean, result.mean)
        XCTAssertEqual(reopened.normalStudy?.result?.histogramCounts, result.histogramCounts)
        XCTAssertEqual(reopened.normalStudy?.meanConfidenceLevel, .ninety)
        XCTAssertTrue(reopened.isSaved)
        XCTAssertNil(reopened.setNormalStudy(study))
        XCTAssertTrue(reopened.isSaved, "Re-applying the reopened distribution must not dirty an unchanged document.")
    }

    func testExponentialStudySurvivesNativeDocumentRoundTripAndOtherEdits() async throws {
        let source = DataDocumentStore()
        let distribution = try ExponentialDistribution(rate: 0.25)
        let definition = try ExponentialStudy(distribution: distribution, sampleCount: 256, seed: 74)
        let result = try await ExponentialSampler.sample(distribution, sampleCount: 256, seed: 74)
        let completed = try definition.completed(with: result)
        let study = try completed.settingRateConfidenceLevel(.ninety)
        XCTAssertEqual(study.result, result, "Changing the confidence level must not rerun or discard the saved sample.")
        XCTAssertNil(source.setExponentialStudy(study))
        let rowID = try XCTUnwrap(source.table.rowIDs.first)
        let column = try XCTUnwrap(source.table.columns.first(where: { $0.name == "study_hours" }))
        XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: "1.5"))

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataExponentialStudy-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.exponentialStudy, study)
        XCTAssertEqual(reopened.exponentialStudy?.result?.mean, result.mean)
        XCTAssertEqual(reopened.exponentialStudy?.result?.histogramCounts, result.histogramCounts)
        XCTAssertEqual(reopened.exponentialStudy?.rateConfidenceLevel, .ninety)
        XCTAssertEqual(reopened.table.column(id: column.id)?.cells.first, .number(1.5))
        XCTAssertEqual(reopened.exponentialStudy?.distribution.expectedValue, 4)
        XCTAssertEqual(reopened.exponentialStudy?.distribution.cumulativeProbability(at: 4), 1 - exp(-1))
        XCTAssertTrue(reopened.isSaved)
    }

    func testBinomialDistributionSurvivesNativeDocumentRoundTripAndOtherEdits() async throws {
        let source = DataDocumentStore()
        let study = try BinomialDistribution(trialCount: 20, probabilityOfSuccess: 0.35)
        XCTAssertNil(source.setBinomialStudy(study))
        let rowID = try XCTUnwrap(source.table.rowIDs.first)
        let column = try XCTUnwrap(source.table.columns.first(where: { $0.name == "study_hours" }))
        XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: "1.5"))

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataBinomialStudy-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.binomialStudy, study)
        XCTAssertEqual(reopened.binomialStudy?.expectedValue, 7)
        XCTAssertEqual(reopened.binomialStudy?.variance, 4.55)
        XCTAssertEqual(reopened.table.column(id: column.id)?.cells.first, .number(1.5))
        XCTAssertTrue(reopened.isSaved)
    }

    func testPoissonDistributionSurvivesNativeDocumentRoundTripAndOtherEdits() async throws {
        let source = DataDocumentStore()
        let study = try PoissonDistributionStudy(
            distribution: PoissonDistribution(rate: 3.5), selectedCount: 7, windowStart: 1
        )
        XCTAssertNil(source.setPoissonStudy(study))
        let rowID = try XCTUnwrap(source.table.rowIDs.first)
        let column = try XCTUnwrap(source.table.columns.first(where: { $0.name == "study_hours" }))
        XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: "1.5"))
        XCTAssertNil(source.undo())
        XCTAssertEqual(source.poissonStudy, study)
        XCTAssertNil(source.redo())
        XCTAssertEqual(source.poissonStudy, study)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataPoissonStudy-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.poissonStudy, study)
        XCTAssertEqual(reopened.poissonStudy?.distribution.expectedValue, 3.5)
        XCTAssertEqual(reopened.poissonStudy?.distribution.variance, 3.5)
        XCTAssertEqual(reopened.poissonStudy?.selectedCount, 7)
        XCTAssertEqual(reopened.poissonStudy?.windowStart, 1)
        XCTAssertEqual(reopened.table.column(id: column.id)?.cells.first, .number(1.5))
        XCTAssertTrue(reopened.isSaved)
    }

    func testBinomialSamplingSummarySurvivesNativeDocumentRoundTripAndOtherEdits() async throws {
        let source = DataDocumentStore()
        let distribution = try BinomialDistribution(trialCount: 8, probabilityOfSuccess: 0.25)
        XCTAssertNil(source.setBinomialStudy(distribution))
        let definition = try BinomialSamplingStudy(distribution: distribution, sampleCount: 256, seed: 84)
        let result = try await BinomialSampler.sample(distribution, sampleCount: 256, seed: 84)
        XCTAssertNil(source.setBinomialSamplingStudy(try definition.completed(with: result)))

        let rowID = try XCTUnwrap(source.table.rowIDs.first)
        let column = try XCTUnwrap(source.table.columns.first(where: { $0.name == "study_hours" }))
        XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: "2.5"))

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataBinomialSampling-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.binomialStudy, distribution)
        XCTAssertEqual(reopened.binomialSamplingStudy?.result, result)
        XCTAssertEqual(reopened.table.column(id: column.id)?.cells.first, .number(2.5))
        XCTAssertTrue(reopened.isSaved)
    }

    func testPoissonSamplingSummarySurvivesNativeDocumentRoundTripAndOtherEdits() async throws {
        let source = DataDocumentStore()
        let sourceSessionID = source.documentSessionID
        let distribution = try PoissonDistribution(rate: 12)
        let definition = try PoissonSamplingStudy(distribution: distribution, sampleCount: 2_048, seed: 2026)
        let result = try await PoissonSampler.sample(distribution, sampleCount: 2_048, seed: 2026)
        let completed = try definition.completed(with: result)
        XCTAssertNil(source.setPoissonSamplingStudy(completed))

        let rowID = try XCTUnwrap(source.table.rowIDs.first)
        let column = try XCTUnwrap(source.table.columns.first(where: { $0.name == "study_hours" }))
        XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: "2.5"))
        XCTAssertNil(source.undo())
        XCTAssertEqual(source.poissonSamplingStudy, completed)
        XCTAssertNil(source.redo())
        XCTAssertEqual(source.poissonSamplingStudy, completed)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataPoissonSampling-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertNotEqual(reopened.documentSessionID, sourceSessionID)
        XCTAssertEqual(reopened.poissonSamplingStudy, completed)
        XCTAssertEqual(reopened.poissonSamplingStudy?.result, result)
        XCTAssertEqual(reopened.poissonSamplingStudy?.result?.summary?.sampleCount, 2_048)
        XCTAssertEqual(reopened.table.column(id: column.id)?.cells.first, .number(2.5))
        XCTAssertTrue(reopened.isSaved)

        let openedSessionID = reopened.documentSessionID
        XCTAssertNil(reopened.importTable(source.table))
        XCTAssertNotEqual(reopened.documentSessionID, openedSessionID)
        XCTAssertNil(reopened.poissonSamplingStudy)
    }

    func testSimpleLinearRegressionConfigurationSurvivesNativeDocumentRoundTripAndCanBeRefit() async throws {
        let source = DataDocumentStore()
        let predictor = try XCTUnwrap(source.table.columns.first(where: { $0.name == "study_hours" }))
        let response = try XCTUnwrap(source.table.columns.first(where: { $0.name == "score" }))
        let configuration = try SimpleLinearRegressionConfiguration(
            predictorColumnID: predictor.id,
            responseColumnID: response.id,
            missingValuePolicy: .excludeRows,
            confidenceLevel: .ninety
        )
        XCTAssertNil(source.setLinearRegressionConfiguration(configuration))
        let expected = try SimpleLinearRegression.fit(source.analysisTable, configuration: configuration)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataRegression-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.linearRegressionConfiguration, configuration)
        let restoredConfiguration = try XCTUnwrap(reopened.linearRegressionConfiguration)
        let restored = try SimpleLinearRegression.fit(reopened.analysisTable, configuration: restoredConfiguration)
        XCTAssertEqual(restored, expected)
        XCTAssertEqual(restored.slope, 10)
        XCTAssertEqual(restored.intercept, 50)
        XCTAssertEqual(restored.includedRows, 3)
        XCTAssertEqual(restored.missingRows, 1)
        XCTAssertEqual(restored.invalidRows, 1)
    }

    func testLinearRegressionOnChainedCalculatedColumnsSurvivesNativeDocumentRoundTrip() async throws {
        let source = DataDocumentStore()
        let studyHours = try XCTUnwrap(source.table.columns.first(where: { $0.name == "study_hours" }))
        let score = try XCTUnwrap(source.table.columns.first(where: { $0.name == "score" }))
        XCTAssertNil(source.appendComputedNumericColumn(
            name: "Total",
            expression: .add(.column(studyHours.id), .column(score.id))
        ))
        let totalID = try XCTUnwrap(source.transformPipeline.steps.compactMap { step -> ColumnID? in
            guard case let .computedNumericColumn(id, _, _) = step else { return nil }
            return id
        }.first)
        XCTAssertNil(source.appendComputedNumericColumn(
            name: "DoubleTotal",
            expression: .add(.column(totalID), .column(totalID))
        ))
        let doubleTotalID = try XCTUnwrap(source.transformPipeline.steps.compactMap { step -> ColumnID? in
            guard case let .computedNumericColumn(id, _, _) = step else { return nil }
            return id
        }.last)
        let configuration = try SimpleLinearRegressionConfiguration(
            predictorColumnID: totalID,
            responseColumnID: doubleTotalID,
            missingValuePolicy: .excludeRows,
            confidenceLevel: .ninetyFive
        )
        XCTAssertNil(source.setLinearRegressionConfiguration(configuration))
        let expected = try SimpleLinearRegression.fit(source.analysisTable, configuration: configuration)
        XCTAssertEqual(expected.slope, 2)
        XCTAssertEqual(expected.intercept, 0)
        XCTAssertEqual(expected.includedRows, 3)
        XCTAssertEqual(expected.missingRows, 1)
        XCTAssertEqual(expected.invalidRows, 1)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataComputedRegression-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        let restoredConfiguration = try XCTUnwrap(reopened.linearRegressionConfiguration)
        XCTAssertEqual(restoredConfiguration, configuration)
        XCTAssertEqual(reopened.transformPipeline, source.transformPipeline)
        let restored = try SimpleLinearRegression.fit(reopened.analysisTable, configuration: restoredConfiguration)
        XCTAssertEqual(restored, expected)
        XCTAssertEqual(try restored.predict(responseFor: 72), 144)
    }

    func testUpdatingCalculatedColumnPreservesIdentityReplaysDependentsAndSupportsUndoRedo() async throws {
        let store = DataDocumentStore()
        let studyHours = try XCTUnwrap(store.table.columns.first(where: { $0.name == "study_hours" }))
        XCTAssertNil(store.appendComputedNumericColumn(
            name: "DoubleHours",
            expression: .multiply(.column(studyHours.id), .number("2"))
        ))
        let derivedID = try XCTUnwrap(store.transformPipeline.steps.compactMap { step -> ColumnID? in
            guard case let .computedNumericColumn(id, _, _) = step else { return nil }
            return id
        }.first)
        XCTAssertNil(store.appendComputedNumericColumn(
            name: "QuadrupleHours",
            expression: .multiply(.column(derivedID), .number("2"))
        ))
        let dependentID = try XCTUnwrap(store.transformPipeline.steps.compactMap { step -> ColumnID? in
            guard case let .computedNumericColumn(id, _, _) = step else { return nil }
            return id
        }.last)

        XCTAssertNil(store.updateComputedNumericColumn(
            at: 0,
            name: "TripleHours",
            expression: .multiply(.column(studyHours.id), .number("3"))
        ))
        XCTAssertEqual(store.transformPipeline.steps.first, .computedNumericColumn(
            id: derivedID,
            name: "TripleHours",
            expression: .multiply(.column(studyHours.id), .number("3"))
        ))
        XCTAssertEqual(store.analysisTable.column(id: derivedID)?.cells.prefix(3).map(\.self), [.number(3), .number(6), .number(9)])
        XCTAssertEqual(store.analysisTable.column(id: dependentID)?.cells.prefix(3).map(\.self), [.number(6), .number(12), .number(18)])

        XCTAssertNil(store.undo())
        XCTAssertEqual(store.transformPipeline.steps.first, .computedNumericColumn(
            id: derivedID,
            name: "DoubleHours",
            expression: .multiply(.column(studyHours.id), .number("2"))
        ))
        XCTAssertEqual(store.analysisTable.column(id: dependentID)?.cells.prefix(3).map(\.self), [.number(4), .number(8), .number(12)])
        XCTAssertNil(store.redo())
        XCTAssertEqual(store.analysisTable.column(id: dependentID)?.cells.prefix(3).map(\.self), [.number(6), .number(12), .number(18)])

        let priorPipeline = store.transformPipeline
        let failure = store.updateComputedNumericColumn(at: 0, name: "", expression: .column(studyHours.id))
        XCTAssertNotNil(failure)
        XCTAssertEqual(store.transformPipeline, priorPipeline)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataEditedComputedColumn-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await store.save(to: url)
        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformPipeline, priorPipeline)
        XCTAssertEqual(reopened.analysisTable.column(id: derivedID)?.cells.prefix(3).map(\.self), [.number(3), .number(6), .number(9)])
        XCTAssertEqual(reopened.analysisTable.column(id: dependentID)?.cells.prefix(3).map(\.self), [.number(6), .number(12), .number(18)])
        XCTAssertTrue(reopened.isSaved)
    }

    func testCompletedContinuousUniformStudySurvivesNativeDocumentRoundTrip() async throws {
        let source = DataDocumentStore()
        let distribution = try ContinuousUniformDistribution(lowerBound: -2, upperBound: 2)
        let definition = try ContinuousUniformStudy(distribution: distribution, sampleCount: 4, seed: 42)
        let result = try await ContinuousUniformSampler.sample(distribution, sampleCount: 4, seed: 42)
        let completedStudy = try definition.completed(with: result)
        XCTAssertNil(source.setContinuousUniformStudy(completedStudy))

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataContinuousUniformRun-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.continuousUniformStudy, completedStudy)
        XCTAssertEqual(reopened.continuousUniformStudy?.result, result)
        XCTAssertEqual(
            reopened.continuousUniformStudy?.result?.empiricalHistogramCounts?.reduce(0, +),
            result.empiricalHistogramCounts?.reduce(0, +)
        )
        XCTAssertTrue(reopened.isSaved)
    }

    func testManuallyCreatedTypedTableCanBeEditedSavedAndReopened() async throws {
        let store = DataDocumentStore()
        store.createEmptyTable()
        XCTAssertEqual(store.documentName, "New table")
        XCTAssertNil(store.currentURL)
        XCTAssertFalse(store.isSaved)
        XCTAssertTrue(store.table.rowIDs.isEmpty)
        XCTAssertTrue(store.table.columns.isEmpty)

        XCTAssertNil(store.addRow())
        let rowID = try XCTUnwrap(store.table.rowIDs.first)
        XCTAssertNil(store.addColumn(name: "Score", kind: .number))
        XCTAssertNil(store.addColumn(name: "Student", kind: .text))
        let score = try XCTUnwrap(store.table.columns.first(where: { $0.name == "Score" }))
        let student = try XCTUnwrap(store.table.columns.first(where: { $0.name == "Student" }))
        XCTAssertEqual(score.cells, [.missing])
        XCTAssertEqual(student.cells, [.missing])
        XCTAssertNil(store.edit(rowID: rowID, columnID: score.id, rawValue: "91.5"))
        XCTAssertNil(store.edit(rowID: rowID, columnID: student.id, rawValue: "Ada"))
        XCTAssertNil(store.addRow())
        let removedRowID = try XCTUnwrap(store.table.rowIDs.last)
        XCTAssertNil(store.edit(rowID: removedRowID, columnID: score.id, rawValue: "88"))
        XCTAssertNil(store.edit(rowID: removedRowID, columnID: student.id, rawValue: "Lin"))
        XCTAssertNil(store.renameColumn(id: score.id, name: "Points"))
        XCTAssertEqual(store.table.column(id: score.id)?.name, "Points", "Renaming preserves column identity.")
        XCTAssertNil(store.removeRow(id: removedRowID))
        XCTAssertNil(store.removeColumn(id: student.id))
        XCTAssertEqual(store.table.rowIDs, [rowID])
        XCTAssertEqual(store.table.columns.map(\.id), [score.id])

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataManualTable-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await store.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.table, store.table)
        XCTAssertEqual(reopened.table.column(id: score.id)?.cells, [.number(91.5)])
        XCTAssertNil(reopened.table.column(id: student.id))
        XCTAssertTrue(reopened.isSaved)
    }

    func testCategoryFrequenciesRemainAvailableAfterNativeDocumentRoundTrip() async throws {
        let source = DataDocumentStore()
        source.createEmptyTable()
        XCTAssertNil(source.addColumn(name: "Outcome", kind: .category))
        let column = try XCTUnwrap(source.table.columns.first)
        for value in ["Pass", "Fail", "Pass"] {
            XCTAssertNil(source.addRow())
            let rowID = try XCTUnwrap(source.table.rowIDs.last)
            XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: value))
        }
        XCTAssertNil(source.addRow())
        XCTAssertNil(source.appendCategoryFilter(columnID: column.id, value: "Pass"))
        XCTAssertNil(source.appendCategoryFilter(columnID: column.id, value: "Fail"))
        XCTAssertEqual(source.analysisTable.rowIDs.count, 0)
        XCTAssertNil(source.removeTransformStep(at: 1))
        XCTAssertEqual(source.analysisTable.rowIDs.count, 2)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataCategoryFrequencies-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformPipeline.steps, [
            .categoryEquals(columnID: column.id, value: "Pass"),
        ])
        XCTAssertEqual(reopened.analysisTable.rowIDs, [source.table.rowIDs[0], source.table.rowIDs[2]])
        let restoredColumn = try XCTUnwrap(reopened.table.column(id: column.id))
        let summary = try CategoricalStatistics.summarize(
            reopened.table,
            columnID: restoredColumn.id,
            missingPolicy: .excludeRows
        )
        XCTAssertEqual(summary.totalRows, 4)
        XCTAssertEqual(summary.validRows, 3)
        XCTAssertEqual(summary.missingRows, 1)
        XCTAssertEqual(summary.frequencies, [
            CategoryFrequency(category: "Fail", count: 1),
            CategoryFrequency(category: "Pass", count: 2),
        ])
        XCTAssertTrue(reopened.isSaved)
    }

    func testReorderedAnalysisStepsChangeDerivedRowsAndPersistInNativeDocument() async throws {
        let source = DataDocumentStore()
        source.createEmptyTable()
        XCTAssertNil(source.addColumn(name: "Value", kind: .number))
        let value = try XCTUnwrap(source.table.columns.first)
        XCTAssertNil(source.addRow())
        let missingRow = try XCTUnwrap(source.table.rowIDs.last)
        XCTAssertNil(source.edit(rowID: missingRow, columnID: value.id, rawValue: ""))
        XCTAssertNil(source.addRow())
        let secondRow = try XCTUnwrap(source.table.rowIDs.last)
        XCTAssertNil(source.edit(rowID: secondRow, columnID: value.id, rawValue: "2"))

        XCTAssertNil(source.appendMissingNumberReplacement(columnID: value.id, value: 1))
        XCTAssertNil(source.appendNumericRangeFilter(columnID: value.id, minimum: 0, maximum: 1))
        XCTAssertEqual(source.analysisTable.rowIDs, [missingRow])
        XCTAssertNil(source.moveTransformStep(from: 0, to: 1))
        XCTAssertEqual(source.analysisTable.rowIDs, [])
        XCTAssertEqual(source.transformPipeline.steps, [
            .numberBetween(columnID: value.id, minimum: 0, maximum: 1),
            .replaceMissingNumber(columnID: value.id, value: 1),
        ])
        XCTAssertEqual(source.table.column(id: value.id)?.cells, [.missing, .number(2)])

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataReorderedSteps-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformPipeline.steps, source.transformPipeline.steps)
        XCTAssertEqual(reopened.analysisTable.rowIDs, [])
        XCTAssertEqual(reopened.table.column(id: value.id)?.cells, [.missing, .number(2)])
    }

    func testCalculatedColumnSurvivesNativeDocumentSaveAndOpen() async throws {
        let source = DataDocumentStore()
        source.createEmptyTable()
        XCTAssertNil(source.addColumn(name: "Numerator", kind: .number))
        let numerator = try XCTUnwrap(source.table.columns.first)
        XCTAssertNil(source.addColumn(name: "Denominator", kind: .number))
        let denominator = try XCTUnwrap(source.table.columns.last)

        var rows: [RowID] = []
        for pair in [("6", "3"), ("", "2"), ("8", "0")] {
            XCTAssertNil(source.addRow())
            let row = try XCTUnwrap(source.table.rowIDs.last)
            rows.append(row)
            XCTAssertNil(source.edit(rowID: row, columnID: numerator.id, rawValue: pair.0))
            XCTAssertNil(source.edit(rowID: row, columnID: denominator.id, rawValue: pair.1))
        }

        XCTAssertNil(source.appendComputedNumericColumn(
            name: "Ratio",
            expression: .divide(.column(numerator.id), .column(denominator.id))
        ))
        let computedIDs = source.transformPipeline.steps.compactMap { step -> ColumnID? in
            guard case let .computedNumericColumn(id, _, _) = step else { return nil }
            return id
        }
        let computedID = try XCTUnwrap(computedIDs.first)
        XCTAssertNil(source.appendComputedNumericColumn(
            name: "DoubleRatio",
            expression: .multiply(.column(computedID), .number("2"))
        ))
        XCTAssertNil(source.appendComputedNumericColumn(
            name: "MagnitudePlusOne",
            expression: .add(
                .squareRoot(.power(.column(numerator.id), .number("2"))),
                .sine(.divide(.pi, .number("2")))
            )
        ))
        let chainedID = try XCTUnwrap(source.transformPipeline.steps.compactMap { step -> ColumnID? in
            guard case let .computedNumericColumn(id, _, _) = step else { return nil }
            return id
        }.dropLast().last)
        let nestedID = try XCTUnwrap(source.transformPipeline.steps.compactMap { step -> ColumnID? in
            guard case let .computedNumericColumn(id, _, _) = step else { return nil }
            return id
        }.last)
        let expected = source.analysisTable
        XCTAssertEqual(expected.rowIDs, rows)
        XCTAssertEqual(expected.column(id: computedID)?.cells, [
            .number(2), .missing, .invalid(rawValue: "divisionByZero", issue: .undefinedExpression),
        ])
        XCTAssertEqual(expected.column(id: chainedID)?.cells, [
            .number(4), .missing, .invalid(rawValue: "divisionByZero", issue: .undefinedExpression),
        ])
        XCTAssertEqual(expected.column(id: nestedID)?.cells, [
            .number(7), .missing, .number(9),
        ])
        XCTAssertEqual(source.table.columns.count, 2, "A computed column is derived and must not rewrite the author table.")

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataComputedColumn-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformPipeline, source.transformPipeline)
        XCTAssertEqual(reopened.analysisTable, expected)
        XCTAssertEqual(reopened.table.columns.count, 2)
        XCTAssertTrue(reopened.isSaved)
    }

    func testReorderingThatBreaksProjectionDependencyIsRejectedWithoutChangingPipeline() throws {
        let store = DataDocumentStore()
        store.createEmptyTable()
        XCTAssertNil(store.addColumn(name: "Group", kind: .category))
        let group = try XCTUnwrap(store.table.columns.first)
        XCTAssertNil(store.addColumn(name: "Score", kind: .number))
        let score = try XCTUnwrap(store.table.columns.last)
        XCTAssertNil(store.addRow())
        let row = try XCTUnwrap(store.table.rowIDs.first)
        XCTAssertNil(store.edit(rowID: row, columnID: group.id, rawValue: "A"))
        XCTAssertNil(store.edit(rowID: row, columnID: score.id, rawValue: "7"))
        XCTAssertNil(store.appendCategoryFilter(columnID: group.id, value: "A"))
        XCTAssertNil(store.appendColumnProjection(columnIDs: [score.id]))
        let original = store.transformPipeline
        let originalAnalysis = store.analysisTable

        XCTAssertNotNil(store.moveTransformStep(from: 1, to: 0))
        XCTAssertEqual(store.transformPipeline, original)
        XCTAssertEqual(store.analysisTable, originalAnalysis)
        XCTAssertEqual(store.table.column(id: group.id)?.cells, [.category("A")])
    }

    func testTextFilterSurvivesNativeDocumentRoundTripWithoutRewritingSource() async throws {
        let source = DataDocumentStore()
        source.createEmptyTable()
        XCTAssertNil(source.addColumn(name: "Note", kind: .text))
        let column = try XCTUnwrap(source.table.columns.first)
        for value in ["first", "", "last", "first"] {
            XCTAssertNil(source.addRow())
            let rowID = try XCTUnwrap(source.table.rowIDs.last)
            XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: value))
        }
        XCTAssertNil(source.appendTextFilter(columnID: column.id, value: "first"))
        XCTAssertEqual(source.analysisTable.rowIDs, [source.table.rowIDs[0], source.table.rowIDs[3]])
        XCTAssertEqual(source.table.column(id: column.id)?.cells, [
            .text("first"), .missing, .text("last"), .text("first"),
        ])

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataTextFilter-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformPipeline.steps, [.textEquals(columnID: column.id, value: "first")])
        XCTAssertEqual(reopened.analysisTable, source.analysisTable)
        XCTAssertEqual(reopened.table, source.table)
        XCTAssertTrue(reopened.isSaved)
    }

    func testNumericRangeTransformSurvivesNativeDocumentRoundTrip() async throws {
        let source = DataDocumentStore()
        source.createEmptyTable()
        XCTAssertNil(source.addColumn(name: "Score", kind: .number))
        let column = try XCTUnwrap(source.table.columns.first)
        for value in ["-1", "0", "1", "2", "3", "not-recorded"] {
            XCTAssertNil(source.addRow())
            let rowID = try XCTUnwrap(source.table.rowIDs.last)
            XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: value))
        }
        XCTAssertNil(source.addRow())
        XCTAssertNil(source.appendNumericRangeFilter(columnID: column.id, minimum: 0, maximum: 2))
        let expectedRows = Array(source.table.rowIDs[1...3])
        XCTAssertEqual(source.analysisTable.rowIDs, expectedRows)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataNumericRange-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformPipeline.steps, [
            .numberBetween(columnID: column.id, minimum: 0, maximum: 2),
        ])
        XCTAssertEqual(reopened.analysisTable.rowIDs, expectedRows)
        XCTAssertEqual(reopened.table, source.table)
    }

    func testValidValueFilterSurvivesNativeDocumentRoundTripWithoutRewritingSource() async throws {
        let source = DataDocumentStore()
        source.createEmptyTable()
        XCTAssertNil(source.addColumn(name: "Hours", kind: .number))
        let column = try XCTUnwrap(source.table.columns.first)
        for value in ["1", "", "not-recorded", "2"] {
            XCTAssertNil(source.addRow())
            let rowID = try XCTUnwrap(source.table.rowIDs.last)
            XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: value))
        }
        XCTAssertNil(source.appendValidValueFilter(columnID: column.id))
        let expectedRows = [source.table.rowIDs[0], source.table.rowIDs[3]]
        XCTAssertEqual(source.analysisTable.rowIDs, expectedRows)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataValidValueFilter-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformPipeline.steps, [.requireValidValue(columnID: column.id)])
        XCTAssertEqual(reopened.analysisTable.rowIDs, expectedRows)
        XCTAssertEqual(reopened.table, source.table)
        XCTAssertEqual(reopened.table.column(id: column.id)?.cells, [
            .number(1), .missing, .invalid(rawValue: "not-recorded", issue: .notNumeric), .number(2),
        ])
    }

    func testAnalysisTransformResultRefreshesAfterSourceTableEdit() throws {
        let store = DataDocumentStore()
        store.createEmptyTable()
        XCTAssertNil(store.addColumn(name: "Score", kind: .number))
        let column = try XCTUnwrap(store.table.columns.first)

        XCTAssertNil(store.addRow())
        let firstRow = try XCTUnwrap(store.table.rowIDs.last)
        XCTAssertNil(store.edit(rowID: firstRow, columnID: column.id, rawValue: "1"))
        XCTAssertNil(store.addRow())
        let secondRow = try XCTUnwrap(store.table.rowIDs.last)
        XCTAssertNil(store.edit(rowID: secondRow, columnID: column.id, rawValue: "2"))

        XCTAssertNil(store.appendNumericRangeFilter(columnID: column.id, minimum: 1, maximum: 1))
        XCTAssertEqual(store.analysisTable.rowIDs, [firstRow])

        XCTAssertNil(store.edit(rowID: firstRow, columnID: column.id, rawValue: "0"))
        XCTAssertEqual(store.analysisTable.rowIDs, [])
        XCTAssertEqual(store.table.rowIDs, [firstRow, secondRow], "Filtering must leave the source rows untouched.")
    }

    func testMissingNumberReplacementSurvivesNativeDocumentRoundTripWithoutRewritingSource() async throws {
        let source = DataDocumentStore()
        source.createEmptyTable()
        XCTAssertNil(source.addColumn(name: "Score", kind: .number))
        let column = try XCTUnwrap(source.table.columns.first)
        for value in ["1", "", "not-recorded"] {
            XCTAssertNil(source.addRow())
            let rowID = try XCTUnwrap(source.table.rowIDs.last)
            XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: value))
        }
        XCTAssertNil(source.appendMissingNumberReplacement(columnID: column.id, value: 0))
        XCTAssertEqual(source.analysisTable.column(id: column.id)?.cells, [
            .number(1), .number(0), .invalid(rawValue: "not-recorded", issue: .notNumeric),
        ])
        XCTAssertEqual(source.table.column(id: column.id)?.cells, [
            .number(1), .missing, .invalid(rawValue: "not-recorded", issue: .notNumeric),
        ])

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataMissingNumberReplacement-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformPipeline.steps, [
            .replaceMissingNumber(columnID: column.id, value: 0),
        ])
        XCTAssertEqual(reopened.analysisTable, source.analysisTable)
        XCTAssertEqual(reopened.table, source.table)
    }

    func testMissingCategoryReplacementSurvivesNativeDocumentRoundTripWithoutRewritingSource() async throws {
        let source = DataDocumentStore()
        source.createEmptyTable()
        XCTAssertNil(source.addColumn(name: "Group", kind: .category))
        let column = try XCTUnwrap(source.table.columns.first)
        for value in ["A", ""] {
            XCTAssertNil(source.addRow())
            let rowID = try XCTUnwrap(source.table.rowIDs.last)
            XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: value))
        }
        XCTAssertNil(source.appendMissingCategoryReplacement(columnID: column.id, value: "Unknown"))
        XCTAssertEqual(source.analysisTable.column(id: column.id)?.cells, [
            .category("A"), .category("Unknown"),
        ])
        XCTAssertEqual(source.table.column(id: column.id)?.cells, [
            .category("A"), .missing,
        ])

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataMissingCategoryReplacement-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformPipeline.steps, [
            .replaceMissingCategory(columnID: column.id, value: "Unknown"),
        ])
        XCTAssertEqual(reopened.analysisTable, source.analysisTable)
        XCTAssertEqual(reopened.table, source.table)
    }

    func testExplicitCSVCategoryColumnSurvivesNativeDocumentRoundTrip() async throws {
        let csv = Data("Group,Score,Note\nA,1,first\n,2,\nB,3,last\n".utf8)
        let imported = try CSVImporter.importTable(csv, options: CSVImportOptions(
            numericColumns: ["Score"], categoryColumns: ["Group"]
        ))
        let source = DataDocumentStore()
        XCTAssertNil(source.importTable(imported))
        XCTAssertEqual(source.table.columns.map(\.kind), [.category, .number, .text])

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataExplicitCSVCategory-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.table, imported)
        XCTAssertEqual(reopened.table.columns.map(\.kind), [.category, .number, .text])
        let group = try XCTUnwrap(reopened.table.columns.first)
        XCTAssertEqual(reopened.table.column(id: group.id)?.cells, [.category("A"), .missing, .category("B")])
    }

    func testMissingTextReplacementSurvivesNativeDocumentRoundTripWithoutRewritingSource() async throws {
        let source = DataDocumentStore()
        source.createEmptyTable()
        XCTAssertNil(source.addColumn(name: "Note", kind: .text))
        let column = try XCTUnwrap(source.table.columns.first)
        for value in ["first", "", "last"] {
            XCTAssertNil(source.addRow())
            let rowID = try XCTUnwrap(source.table.rowIDs.last)
            XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: value))
        }
        XCTAssertNil(source.appendMissingTextReplacement(columnID: column.id, value: "unknown"))
        XCTAssertEqual(source.analysisTable.column(id: column.id)?.cells, [
            .text("first"), .text("unknown"), .text("last"),
        ])
        XCTAssertEqual(source.table.column(id: column.id)?.cells, [
            .text("first"), .missing, .text("last"),
        ])

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataMissingTextReplacement-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformPipeline.steps, [
            .replaceMissingText(columnID: column.id, value: "unknown"),
        ])
        XCTAssertEqual(reopened.analysisTable, source.analysisTable)
        XCTAssertEqual(reopened.table, source.table)
    }

    func testTextNormalizationPipelineSurvivesNativeDocumentRoundTripWithoutRewritingSource() async throws {
        let source = DataDocumentStore()
        source.createEmptyTable()
        XCTAssertNil(source.addColumn(name: "Label", kind: .text))
        let column = try XCTUnwrap(source.table.columns.first)
        for value in ["  Ada  ", "BOB"] {
            XCTAssertNil(source.addRow())
            let rowID = try XCTUnwrap(source.table.rowIDs.last)
            XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: value))
        }
        XCTAssertNil(source.appendTextNormalization(columnID: column.id, mode: .trimWhitespace))
        XCTAssertNil(source.appendTextNormalization(columnID: column.id, mode: .lowercase))
        XCTAssertEqual(source.analysisTable.column(id: column.id)?.cells, [.text("ada"), .text("bob")])
        XCTAssertEqual(source.table.column(id: column.id)?.cells, [.text("  Ada  "), .text("BOB")])

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataTextNormalization-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformPipeline.steps, [
            .normalizeText(columnID: column.id, mode: .trimWhitespace),
            .normalizeText(columnID: column.id, mode: .lowercase),
        ])
        XCTAssertEqual(reopened.analysisTable, source.analysisTable)
        XCTAssertEqual(reopened.table, source.table)
    }

    func testColumnProjectionSurvivesNativeDocumentRoundTripWithoutRewritingSource() async throws {
        let source = DataDocumentStore()
        source.createEmptyTable()
        XCTAssertNil(source.addColumn(name: "Group", kind: .category))
        XCTAssertNil(source.addColumn(name: "Score", kind: .number))
        XCTAssertNil(source.addColumn(name: "Note", kind: .text))
        let group = try XCTUnwrap(source.table.columns.first(where: { $0.name == "Group" }))
        let score = try XCTUnwrap(source.table.columns.first(where: { $0.name == "Score" }))
        let note = try XCTUnwrap(source.table.columns.first(where: { $0.name == "Note" }))
        for values in [["A", "10", "one"], ["B", "20", "two"]] {
            XCTAssertNil(source.addRow())
            let rowID = try XCTUnwrap(source.table.rowIDs.last)
            for (column, value) in zip([group, score, note], values) {
                XCTAssertNil(source.edit(rowID: rowID, columnID: column.id, rawValue: value))
            }
        }
        XCTAssertNil(source.appendColumnProjection(columnIDs: [score.id, group.id]))
        XCTAssertEqual(source.analysisTable.columns.map(\.id), [score.id, group.id])
        XCTAssertEqual(source.table.columns.map(\.id), [group.id, score.id, note.id])

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataColumnProjection-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformPipeline.steps, [.projectColumns(columnIDs: [score.id, group.id])])
        XCTAssertEqual(reopened.analysisTable, source.analysisTable)
        XCTAssertEqual(reopened.table, source.table)
    }

    func testGroupedNumericSummaryDefinitionSurvivesNativeDocumentRoundTrip() async throws {
        let source = DataDocumentStore()
        source.createEmptyTable()
        XCTAssertNil(source.addColumn(name: "Class", kind: .category))
        XCTAssertNil(source.addColumn(name: "Score", kind: .number))
        let group = try XCTUnwrap(source.table.columns.first(where: { $0.name == "Class" }))
        let score = try XCTUnwrap(source.table.columns.first(where: { $0.name == "Score" }))
        for values in [["A", "2"], ["B", "10"], ["A", "4"], ["B", ""]] {
            XCTAssertNil(source.addRow())
            let rowID = try XCTUnwrap(source.table.rowIDs.last)
            XCTAssertNil(source.edit(rowID: rowID, columnID: group.id, rawValue: values[0]))
            XCTAssertNil(source.edit(rowID: rowID, columnID: score.id, rawValue: values[1]))
        }
        XCTAssertNil(source.appendGroupedNumericSummary(
            groupColumnID: group.id,
            valueColumnID: score.id,
            missingPolicy: .excludeRows,
            varianceConvention: .population
        ))
        let expectedSummary = try XCTUnwrap(source.analysisTransformResult?.groupedNumericSummary)
        XCTAssertEqual(expectedSummary.groups.map(\.category), ["A", "B"])
        XCTAssertEqual(expectedSummary.groups.map(\.mean), [3, 10])
        XCTAssertEqual(expectedSummary.missingRows, 1)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataGroupedNumericSummary-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        try await source.save(to: url)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.transformPipeline, source.transformPipeline)
        XCTAssertEqual(reopened.analysisTransformResult?.groupedNumericSummary, expectedSummary)
        XCTAssertEqual(reopened.table, source.table)
    }

    func testOpenedDocumentRequiresFolderAuthorizationBeforeSavingAgain() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataDirectoryAuthorization-\(UUID().uuidString).emathica")
        defer { try? FileManager.default.removeItem(at: url) }
        let directory = url.deletingLastPathComponent()

        let source = DataDocumentStore()
        try await source.save(to: url, directoryURL: directory)
        XCTAssertFalse(source.requiresDirectoryAuthorization)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertTrue(reopened.requiresDirectoryAuthorization)
        XCTAssertTrue(reopened.isSaved)

        try await reopened.save(to: url, directoryURL: directory)
        XCTAssertFalse(reopened.requiresDirectoryAuthorization)
        XCTAssertTrue(reopened.isSaved)
    }

    func testHostOwnsNeuralTrainingPauseAndResumeLifecycle() async throws {
        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        let features = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [features.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 4, batchSize: 2, learningRate: 0.02, testFraction: 0.25, seed: 73
        )

        store.startNeuralNetworkTraining(split: split, configuration: configuration, forDocumentSession: store.documentSessionID)
        store.pauseNeuralNetworkTraining()
        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running { await Task.yield() }
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
        let checkpoint = try XCTUnwrap(store.neuralNetworkTrainingCheckpoint)
        XCTAssertEqual(store.neuralNetworkTrainingState.progress, NeuralBinaryNetworkProgress(
            completedEpochs: checkpoint.completedEpochs,
            epochCount: configuration.epochCount,
            meanTrainingLoss: checkpoint.finalTrainingLoss
        ))
        XCTAssertTrue(store.neuralNetworkTrainingState.canResume)

        store.startNeuralNetworkTraining(split: split, configuration: configuration, forDocumentSession: store.documentSessionID)
        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running { await Task.yield() }
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .completed, store.neuralNetworkTrainingState.diagnostic ?? "")
        XCTAssertNil(store.neuralNetworkTrainingCheckpoint)
        XCTAssertNotNil(store.neuralNetworkTrainingState.result)
    }

    func testHostRejectsOverlappingAttentionWorkWhileTrainingOwnsComputeSlot() async throws {
        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02, testFraction: 0.25, seed: 73
        )

        store.startNeuralNetworkTraining(split: split, configuration: configuration, forDocumentSession: store.documentSessionID)
        XCTAssertEqual(store.activeComputeTaskDescription, "神经网络训练")

        let svmRequest = LinearSVMExecutionRequest.fit(
            featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73,
            configuration: try LinearSVMConfiguration(c: 1, maximumIterations: 200, gradientTolerance: 1e-6),
            analysisBasisRevision: store.analysisBasisRevision
        )
        store.startLinearSVMExecution(svmRequest, forDocumentSession: store.documentSessionID)
        XCTAssertEqual(store.linearSVMExecutionState.phase, .failed)
        XCTAssertTrue(store.linearSVMExecutionState.diagnostic?.contains("神经网络训练") == true)

        let samplingStudy = try NormalStudy(
            distribution: NormalDistribution(mean: 0, standardDeviation: 1), sampleCount: 10, seed: 73
        )
        store.startSamplingExecution(.normal(samplingStudy), forDocumentSession: store.documentSessionID)
        XCTAssertEqual(store.samplingExecutionState.phase, .failed)
        XCTAssertTrue(store.samplingExecutionState.diagnostic?.contains("神经网络训练") == true)

        store.evaluateAttentionLesson(
            .singleQuery(query: [1], keys: [[1]], values: [[2]], tokenLabels: ["A"]),
            forDocumentSession: store.documentSessionID
        )

        XCTAssertFalse(store.isEvaluatingAttentionLesson)
        guard case let .unexpected(message) = store.attentionLessonError else {
            return XCTFail("The rejected request should return an explicit busy diagnostic.")
        }
        XCTAssertTrue(message.contains("神经网络训练"))
        store.pauseNeuralNetworkTraining()
        for _ in 0 ..< 20_000 where store.activeComputeTaskDescription != nil { await Task.yield() }
        XCTAssertNil(store.activeComputeTaskDescription)
    }

    func testHostRunsLinearSVMAndReturnsValidatedExperiment() async throws {
        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let configuration = try LinearSVMConfiguration(c: 1, maximumIterations: 2_000, gradientTolerance: 1e-6)
        let request = LinearSVMExecutionRequest.fit(
            featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73,
            configuration: configuration,
            analysisBasisRevision: store.analysisBasisRevision
        )

        store.startLinearSVMExecution(request, forDocumentSession: store.documentSessionID)
        for _ in 0 ..< 20_000 where store.linearSVMExecutionState.phase == .running { await Task.yield() }

        XCTAssertEqual(store.linearSVMExecutionState.phase, .completed, store.linearSVMExecutionState.diagnostic ?? "")
        let record = try XCTUnwrap(store.linearSVMExecutionState.experiment)
        XCTAssertTrue(record.canRetrain)
        XCTAssertEqual(record.model.featureColumnIDs, [feature.id])
        XCTAssertEqual(record.split.seed, 73)
        XCTAssertEqual(store.activeComputeTaskDescription, nil)
    }

    func testHostInvalidatesSVMOnAnalysisChangeAndReleasesOnlyAfterCancellation() async throws {
        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let request = LinearSVMExecutionRequest.fit(
            featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73,
            configuration: try LinearSVMConfiguration(c: 1, maximumIterations: 100_000, gradientTolerance: 1e-12),
            analysisBasisRevision: store.analysisBasisRevision
        )

        store.startLinearSVMExecution(request, forDocumentSession: store.documentSessionID)
        XCTAssertEqual(store.activeComputeTaskDescription, "线性 SVM")
        store.invalidateLinearSVMExecution(message: "Data 文档已更改。")
        XCTAssertEqual(store.linearSVMExecutionState.phase, .cancelled)
        XCTAssertEqual(store.linearSVMExecutionState.diagnostic, "Data 文档已更改。")

        for _ in 0 ..< 20_000 where store.activeComputeTaskDescription != nil { await Task.yield() }
        XCTAssertNil(store.activeComputeTaskDescription)
    }

    func testHostRunsAndPersistsBernoulliSamplingResult() async throws {
        let store = DataDocumentStore()
        let study = try BernoulliStudy(
            distribution: BernoulliDistribution(probabilityOfSuccess: 0.37), sampleCount: 5_000,
            seed: 19, confidenceLevel: .ninetyFive
        )
        XCTAssertNil(store.setBernoulliStudy(study))

        store.startSamplingExecution(.bernoulli(study), forDocumentSession: store.documentSessionID)
        for _ in 0 ..< 20_000 where store.samplingExecutionState.phase == .running { await Task.yield() }

        XCTAssertEqual(store.samplingExecutionState.phase, .completed, store.samplingExecutionState.diagnostic ?? "")
        guard case let .bernoulli(result)? = store.samplingExecutionState.result else {
            return XCTFail("The host should return the completed Bernoulli result.")
        }
        XCTAssertEqual(result.sampleCount, 5_000)
        XCTAssertEqual(store.bernoulliStudy?.result, result)
        XCTAssertNil(store.activeComputeTaskDescription)
    }

    func testHostCancellationStopsSamplingAndReleasesComputeSlot() async throws {
        let store = DataDocumentStore()
        let study = try BernoulliStudy(
            distribution: BernoulliDistribution(probabilityOfSuccess: 0.37), sampleCount: 100_000_000,
            seed: 19, confidenceLevel: .ninetyFive
        )
        XCTAssertNil(store.setBernoulliStudy(study))

        store.startSamplingExecution(.bernoulli(study), forDocumentSession: store.documentSessionID)
        XCTAssertEqual(store.activeComputeTaskDescription, "Bernoulli抽样")
        store.cancelSamplingExecution()
        for _ in 0 ..< 20_000 where store.activeComputeTaskDescription != nil { await Task.yield() }

        XCTAssertEqual(store.samplingExecutionState.phase, .cancelled)
        XCTAssertNil(store.samplingExecutionState.result)
        XCTAssertNil(store.activeComputeTaskDescription)
    }

    func testMemoryPressureCancelsSamplingAndPreservesReason() async throws {
        let store = DataDocumentStore()
        let study = try BernoulliStudy(
            distribution: BernoulliDistribution(probabilityOfSuccess: 0.37), sampleCount: 100_000_000,
            seed: 19, confidenceLevel: .ninetyFive
        )
        XCTAssertNil(store.setBernoulliStudy(study))

        store.startSamplingExecution(.bernoulli(study), forDocumentSession: store.documentSessionID)
        XCTAssertEqual(store.activeComputeTaskDescription, "Bernoulli抽样")
        store.handleMemoryPressureChange(.warning)
        for _ in 0 ..< 20_000 where store.activeComputeTaskDescription != nil { await Task.yield() }

        XCTAssertEqual(store.samplingExecutionState.phase, .cancelled)
        XCTAssertTrue(store.samplingExecutionState.diagnostic?.contains("系统内存压力进入警告状态") == true)
        XCTAssertNil(store.samplingExecutionState.result)
        XCTAssertNil(store.activeComputeTaskDescription)
    }

    func testCriticalThermalStatePausesTrainingAtCheckpointBoundary() async throws {
        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 1_000, batchSize: 2, learningRate: 0.02, testFraction: 0.25, seed: 73
        )

        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, forDocumentSession: store.documentSessionID
        )
        store.handleThermalStateChange(.critical)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("热状态达到临界") == true)

        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running { await Task.yield() }
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
        XCTAssertNotNil(store.neuralNetworkTrainingCheckpoint)
        XCTAssertTrue(store.neuralNetworkTrainingState.canResume)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("系统热状态达到临界") == true)
    }

    func testSeriousThermalStatePausesTrainingAtCheckpointBoundary() async throws {
        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 1_000, batchSize: 2, learningRate: 0.02, testFraction: 0.25, seed: 73
        )

        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, forDocumentSession: store.documentSessionID
        )
        store.handleThermalStateChange(.serious)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("热状态偏高") == true)

        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running { await Task.yield() }
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
        XCTAssertNotNil(store.neuralNetworkTrainingCheckpoint)
        XCTAssertTrue(store.neuralNetworkTrainingState.canResume)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("热状态偏高") == true)
    }

    func testMemoryPressureWarningPausesTrainingAtCheckpointBoundary() async throws {
        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 1_000, batchSize: 2, learningRate: 0.02, testFraction: 0.25, seed: 73
        )

        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, forDocumentSession: store.documentSessionID
        )
        store.handleMemoryPressureChange(.warning)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("内存压力进入警告") == true)

        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running { await Task.yield() }
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
        XCTAssertNotNil(store.neuralNetworkTrainingCheckpoint)
        XCTAssertTrue(store.neuralNetworkTrainingState.canResume)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("内存压力进入警告") == true)
    }

    func testLowPowerModePausesTrainingAtCheckpointBoundaryWithoutAutoResume() async throws {
        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 1_000, batchSize: 2, learningRate: 0.02, testFraction: 0.25, seed: 73
        )

        store.handleLowPowerModeChange(true)
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .idle)

        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, forDocumentSession: store.documentSessionID
        )
        store.handleLowPowerModeChange(true)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("低电量模式") == true)

        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running { await Task.yield() }
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
        XCTAssertNotNil(store.neuralNetworkTrainingCheckpoint)
        XCTAssertTrue(store.neuralNetworkTrainingState.canResume)

        store.handleLowPowerModeChange(false)
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
        XCTAssertNotNil(store.neuralNetworkTrainingCheckpoint)
    }

    func testSystemResourceSignalsPauseGPUFloat32WithoutChangingTrainingIdentity() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("This resource-coordination test requires a Metal device.")
        }
        let events: [(name: String, apply: (DataDocumentStore) -> Void, diagnostic: String)] = [
            ("low power", { $0.handleLowPowerModeChange(true) }, "低电量模式"),
            ("thermal", { $0.handleThermalStateChange(.serious) }, "系统热状态偏高"),
            ("memory", { $0.handleMemoryPressureChange(.warning) }, "系统内存压力进入警告状态"),
        ]

        for event in events {
            let store = DataDocumentStore()
            XCTAssertNil(store.createClassificationPracticeTable())
            let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
            let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
            let labels = Array(Set(target.cells.compactMap { cell -> String? in
                if case let .category(label) = cell { return label }
                return nil
            })).sorted()
            let split = try NeuralBinaryNetworkSplit.make(
                table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
                negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
            )
            let configuration = try NeuralBinaryNetworkConfiguration(
                hiddenUnitCount: 4, epochCount: 1_000, batchSize: 2, learningRate: 0.02,
                testFraction: 0.25, seed: 73
            )

            store.startNeuralNetworkTraining(
                split: split, configuration: configuration, profile: .singlePrecisionGPUFloat32,
                forDocumentSession: store.documentSessionID
            )
            event.apply(store)

            for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running {
                try await Task.sleep(for: .milliseconds(5))
            }
            XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused, event.name)
            XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains(event.diagnostic) == true)
            XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, .singlePrecisionGPUFloat32)
            XCTAssertEqual(store.neuralNetworkTrainingState.resumeConfiguration, configuration)
            XCTAssertTrue(store.neuralNetworkTrainingState.canResume)
            guard case let .gpuFloat32(checkpoint)? = store.neuralNetworkTrainingCheckpoint else {
                XCTFail("\(event.name) must preserve an explicitly GPU Float32 checkpoint.")
                continue
            }
            XCTAssertEqual(checkpoint.execution.backend, .mpsGraphGPU)
            XCTAssertEqual(checkpoint.execution.numericType, .float32)
            XCTAssertEqual(checkpoint.configuration, configuration)
            XCTAssertGreaterThan(checkpoint.optimizer.completedUpdates, 0)

            if event.name == "low power" {
                store.handleLowPowerModeChange(false)
                XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
                XCTAssertEqual(store.neuralNetworkTrainingCheckpoint, .gpuFloat32(checkpoint))
            }
        }
    }

    func testPreviouslyObservedMemoryPressurePausesNewTrainingAtFirstBatch() async throws {
        var cases: [(profile: NeuralBinaryNetworkTrainingProfile, pressure: DispatchSource.MemoryPressureEvent)] = [
            (.highPrecisionCPUFloat64, .warning),
        ]
        if MTLCreateSystemDefaultDevice() != nil {
            cases.append((.singlePrecisionGPUFloat32, .critical))
        }

        for testCase in cases {
            let store = DataDocumentStore()
            XCTAssertNil(store.createClassificationPracticeTable())
            let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
            let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
            let labels = Array(Set(target.cells.compactMap { cell -> String? in
                if case let .category(label) = cell { return label }
                return nil
            })).sorted()
            let split = try NeuralBinaryNetworkSplit.make(
                table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
                negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
            )
            let configuration = try NeuralBinaryNetworkConfiguration(
                hiddenUnitCount: 4, epochCount: 1_000, batchSize: 2, learningRate: 0.02,
                testFraction: 0.25, seed: 73
            )

            store.handleMemoryPressureChange(testCase.pressure)
            store.startNeuralNetworkTraining(
                split: split, configuration: configuration, profile: testCase.profile,
                forDocumentSession: store.documentSessionID
            )

            for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running {
                try await Task.sleep(for: .milliseconds(5))
            }
            XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
            XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("训练启动前系统内存压力") == true)
            XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, testCase.profile)
            XCTAssertEqual(store.neuralNetworkTrainingState.resumeConfiguration, configuration)
            XCTAssertTrue(store.neuralNetworkTrainingState.canResume)
            XCTAssertNotNil(store.neuralNetworkTrainingCheckpoint)

            store.handleMemoryPressureChange(.normal)
            XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused,
                           "Returning to normal must not silently resume a paused run.")
            store.cancelNeuralNetworkTraining()
        }
    }

    func testNormalMemoryPressureClearsObservedWarning() async throws {
        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 1_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 73
        )

        store.handleMemoryPressureChange(.warning)
        store.handleMemoryPressureChange(.normal)
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .running)
        XCTAssertFalse(store.neuralNetworkTrainingState.diagnostic?.contains("启动前系统内存压力") == true)
        store.pauseNeuralNetworkTraining()
        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
    }

    func testImmediateTrainingCancellationReleasesComputeSlot() async throws {
        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 10_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 73
        )

        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .running)
        store.cancelNeuralNetworkTraining()

        for _ in 0 ..< 2_000 where store.activeComputeTaskDescription != nil {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertNil(store.activeComputeTaskDescription)
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .idle)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("安全取消") == true)
        XCTAssertNil(store.neuralNetworkTrainingCheckpoint)
    }

    func testCancellationAfterWorkerProgressReleasesComputeSlot() async throws {
        var profiles: [NeuralBinaryNetworkTrainingProfile] = [.highPrecisionCPUFloat64]
        if MTLCreateSystemDefaultDevice() != nil {
            profiles.append(.singlePrecisionGPUFloat32)
        }

        for profile in profiles {
            let store = DataDocumentStore()
            XCTAssertNil(store.createClassificationPracticeTable())
            let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
            let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
            let labels = Array(Set(target.cells.compactMap { cell -> String? in
                if case let .category(label) = cell { return label }
                return nil
            })).sorted()
            let split = try NeuralBinaryNetworkSplit.make(
                table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
                negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
            )
            let configuration = try NeuralBinaryNetworkConfiguration(
                hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
                testFraction: 0.25, seed: 73
            )

            store.startNeuralNetworkTraining(
                split: split, configuration: configuration, profile: profile,
                forDocumentSession: store.documentSessionID
            )
            for _ in 0 ..< 2_000 where (store.neuralNetworkTrainingState.progress?.completedEpochs ?? 0) == 0 {
                try await Task.sleep(for: .milliseconds(5))
            }
            XCTAssertGreaterThan(store.neuralNetworkTrainingState.progress?.completedEpochs ?? 0, 0, "\(profile)")
            XCTAssertEqual(store.activeComputeTaskDescription, "神经网络训练")

            store.cancelNeuralNetworkTraining()
            for _ in 0 ..< 2_000 where store.activeComputeTaskDescription != nil {
                try await Task.sleep(for: .milliseconds(5))
            }
            XCTAssertNil(store.activeComputeTaskDescription, "\(profile)")
            XCTAssertEqual(store.neuralNetworkTrainingState.phase, .idle, "\(profile)")
            XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("安全取消") == true, "\(profile)")
            XCTAssertNil(store.neuralNetworkTrainingCheckpoint, "\(profile)")
        }
    }

    func testCancellationClearsPreviouslyDurableHostYieldCheckpointBeforeReturningIdle() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CancelledHostYieldCheckpoint-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Training.emathica")

        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        try await store.save(to: url, directoryURL: directory)
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 73
        )
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )
        let pauseCompleted = await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "测试资源让渡")
        XCTAssertTrue(pauseCompleted)
        XCTAssertTrue(store.canAutomaticallyResumeNeuralNetworkTraining)
        try await store.save(to: url, directoryURL: directory)

        XCTAssertTrue(store.resumeNeuralNetworkTrainingForResourceAvailability())
        store.cancelNeuralNetworkTraining()
        for _ in 0 ..< 2_000 where store.activeComputeTaskDescription != nil {
            try await Task.sleep(for: .milliseconds(5))
        }

        XCTAssertNil(store.activeComputeTaskDescription)
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .idle)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("恢复检查点已清除") == true)
        XCTAssertNil(store.neuralNetworkTrainingCheckpoint)
        XCTAssertFalse(store.canAutomaticallyResumeNeuralNetworkTraining)

        let reopened = DataDocumentStore()
        try reopened.open(from: url, directoryURL: directory)
        XCTAssertNil(reopened.neuralNetworkTrainingCheckpoint,
                     "A completed user cancellation must not leave a durable host-yield checkpoint.")
        XCTAssertFalse(reopened.canAutomaticallyResumeNeuralNetworkTraining)
    }

    func testCancellationCheckpointClearFailureIsNotReportedAsSafeIdle() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FailedCancelledHostYieldClear-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            try? FileManager.default.removeItem(at: directory)
        }
        let url = directory.appendingPathComponent("Training.emathica")

        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        try await store.save(to: url, directoryURL: directory)
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 79
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 79
        )
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )
        let pauseCompleted = await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "测试资源让渡")
        XCTAssertTrue(pauseCompleted)
        XCTAssertTrue(store.canAutomaticallyResumeNeuralNetworkTraining)
        try await store.save(to: url, directoryURL: directory)
        let durableHostYieldArchive = try Data(contentsOf: url)

        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        XCTAssertTrue(store.resumeNeuralNetworkTrainingForResourceAvailability())
        store.cancelNeuralNetworkTraining()
        for _ in 0 ..< 2_000 where store.activeComputeTaskDescription != nil {
            try await Task.sleep(for: .milliseconds(5))
        }

        XCTAssertNil(store.activeComputeTaskDescription)
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .failed)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("旧检查点仍可能在下次打开时恢复") == true)
        XCTAssertNil(store.neuralNetworkTrainingCheckpoint)
        XCTAssertFalse(store.canAutomaticallyResumeNeuralNetworkTraining)
        XCTAssertEqual(try Data(contentsOf: url), durableHostYieldArchive,
                       "A failed removal must leave the last complete archive untouched.")

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try await store.save(to: url, directoryURL: directory)
        let reopened = DataDocumentStore()
        try reopened.open(from: url, directoryURL: directory)
        XCTAssertNil(reopened.neuralNetworkTrainingCheckpoint,
                     "A successful retry after restoring write access must durably clear the old checkpoint.")
        XCTAssertFalse(reopened.canAutomaticallyResumeNeuralNetworkTraining)
    }

    func testPausedNeuralTrainingCheckpointRoundTripsWithDataDocument() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataCheckpoint-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Training.emathica")

        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        try await store.save(to: url, directoryURL: directory)
        let features = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [features.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 4, batchSize: 2, learningRate: 0.02, testFraction: 0.25, seed: 73
        )
        let uninterruptedModel = try await NeuralBinaryNetworkTrainer.fit(
            split.trainingData, configuration: configuration
        )

        store.startNeuralNetworkTraining(split: split, configuration: configuration, forDocumentSession: store.documentSessionID)
        store.pauseNeuralNetworkTraining()
        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running { await Task.yield() }
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("已写入当前 Data 文档") == true)
        let savedArchive = try EmathicaDocumentArchive.decode(Data(contentsOf: url))
        let checkpointPartition = try XCTUnwrap(savedArchive.content.first {
            $0.identifier == "data.neural-network-training-checkpoint"
        })
        let checkpointRecord = try XCTUnwrap(store.neuralNetworkTrainingCheckpoint)
        XCTAssertEqual(checkpointPartition.version, 3)
        XCTAssertEqual(checkpointPartition.contentType,
                       "org.emathica.data.neural-network-training-checkpoint+binary")
        let savedTablePartition = try XCTUnwrap(savedArchive.content.first { $0.identifier == "data.table" })
        let savedTable = try DataTableDocumentBinaryCodec.decode(savedTablePartition)
        let decodedCompactCheckpoint = try NeuralBinaryNetworkCheckpointDocumentCodec.decode(
            Data(checkpointPartition.bytes), table: savedTable
        )
        XCTAssertEqual(decodedCompactCheckpoint, store.neuralNetworkTrainingCheckpoint)
        let comparisonEncoder = JSONEncoder()
        comparisonEncoder.userInfo[NeuralBinaryNetworkData.archiveTableCodingUserInfoKey] = savedTable
        let boundJSONCheckpoint = try comparisonEncoder.encode(checkpointRecord)
        XCTAssertLessThan(checkpointPartition.bytes.count, boundJSONCheckpoint.count)

        let legacyCheckpointURL = directory.appendingPathComponent("LegacyCheckpoint.emathica")
        let legacyCheckpointBytes: Data
        switch checkpointRecord {
        case let .cpuFloat64(checkpoint):
            legacyCheckpointBytes = try JSONEncoder().encode(checkpoint)
        case .gpuFloat32:
            legacyCheckpointBytes = try JSONEncoder().encode(checkpointRecord)
        }
        let legacyPartitions = try savedArchive.content.map { partition -> PartitionPayload in
            guard partition.identifier == "data.neural-network-training-checkpoint" else { return partition }
            return PartitionPayload(
                identifier: partition.identifier,
                contentType: "org.emathica.data.neural-network-training-checkpoint+json", version: 1,
                bytes: Array(legacyCheckpointBytes)
            )
        }
        try EmathicaDocumentArchive.encode(DocumentSnapshot(
            documentID: savedArchive.documentID, revision: savedArchive.revision, content: legacyPartitions
        )).write(to: legacyCheckpointURL, options: .atomic)
        let legacyReopened = DataDocumentStore()
        try legacyReopened.open(from: legacyCheckpointURL)
        XCTAssertEqual(legacyReopened.neuralNetworkTrainingState.phase, .paused)
        XCTAssertTrue(legacyReopened.neuralNetworkTrainingState.canResume)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.neuralNetworkTrainingState.phase, .paused)
        XCTAssertEqual(reopened.neuralNetworkTrainingCheckpoint, store.neuralNetworkTrainingCheckpoint)
        XCTAssertTrue(reopened.neuralNetworkTrainingState.canResume)

        let firstCheckpoint = try XCTUnwrap(reopened.neuralNetworkTrainingCheckpoint)
        XCTAssertTrue(reopened.requiresDirectoryAuthorization)
        // A reopened document needs an explicit Save Panel authorization before a newly
        // created checkpoint can be durably published to its existing location.
        try await reopened.save(to: url, directoryURL: directory)
        reopened.startNeuralNetworkTraining(
            split: split, configuration: configuration, forDocumentSession: reopened.documentSessionID
        )
        reopened.pauseNeuralNetworkTraining()
        for _ in 0 ..< 2_000 where reopened.neuralNetworkTrainingState.phase == .running { await Task.yield() }
        XCTAssertEqual(
            reopened.neuralNetworkTrainingState.phase, .paused,
            reopened.neuralNetworkTrainingState.diagnostic ?? "恢复后暂停没有提供诊断。"
        )
        XCTAssertNotEqual(reopened.neuralNetworkTrainingCheckpoint, firstCheckpoint)

        // Reopening a document intentionally requires the user to reauthorize its folder.
        // Passing directoryURL models that explicit Save Panel authorization.
        try await reopened.save(to: url, directoryURL: directory)
        let resumedDocument = DataDocumentStore()
        try resumedDocument.open(from: url, directoryURL: directory)
        let secondCheckpoint = try XCTUnwrap(resumedDocument.neuralNetworkTrainingCheckpoint)
        XCTAssertEqual(secondCheckpoint, reopened.neuralNetworkTrainingCheckpoint)
        resumedDocument.startNeuralNetworkTraining(
            split: split, configuration: configuration, forDocumentSession: resumedDocument.documentSessionID
        )
        for _ in 0 ..< 2_000 where resumedDocument.neuralNetworkTrainingState.phase == .running { await Task.yield() }
        XCTAssertEqual(resumedDocument.neuralNetworkTrainingState.phase, .completed,
                       resumedDocument.neuralNetworkTrainingState.diagnostic ?? "")
        XCTAssertEqual(resumedDocument.neuralNetworkTrainingState.result?.model.inputWeights,
                       uninterruptedModel.inputWeights)
        XCTAssertEqual(resumedDocument.neuralNetworkTrainingState.result?.model.hiddenBiases,
                       uninterruptedModel.hiddenBiases)
        XCTAssertEqual(resumedDocument.neuralNetworkTrainingState.result?.model.outputWeights,
                       uninterruptedModel.outputWeights)
        XCTAssertEqual(resumedDocument.neuralNetworkTrainingState.result?.model.outputBias,
                       uninterruptedModel.outputBias)
        XCTAssertEqual(resumedDocument.neuralNetworkTrainingState.result?.model.finalTrainingLoss,
                       uninterruptedModel.finalTrainingLoss)
    }

    func testSavingUnsavedPausedTrainingDocumentUpdatesPersistenceDiagnosticAndReopensCheckpoint() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("UnsavedDataCheckpoint-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Training.emathica")

        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 73
        )

        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )
        store.pauseNeuralNetworkTraining()
        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("检查点暂时只在内存中") == true)
        let pausedCheckpoint = try XCTUnwrap(store.neuralNetworkTrainingCheckpoint)
        XCTAssertEqual(store.neuralNetworkTrainingState.progress, NeuralBinaryNetworkProgress(
            completedEpochs: pausedCheckpoint.completedEpochs,
            epochCount: configuration.epochCount,
            meanTrainingLoss: pausedCheckpoint.finalTrainingLoss
        ))

        try await store.save(to: url, directoryURL: directory)

        XCTAssertTrue(store.isSaved)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("检查点已写入当前 Data 文档") == true)
        XCTAssertFalse(store.neuralNetworkTrainingState.diagnostic?.contains("暂时只在内存中") == true)

        let reopened = DataDocumentStore()
        try reopened.open(from: url, directoryURL: directory)
        XCTAssertEqual(reopened.neuralNetworkTrainingState.phase, .paused)
        XCTAssertEqual(reopened.neuralNetworkTrainingCheckpoint, pausedCheckpoint)
        XCTAssertTrue(reopened.neuralNetworkTrainingState.canResume)
    }

    func testFailedPauseCheckpointPublicationPreservesLastDiskCheckpointAndCanBeRetried() async throws {
        try await assertFailedPauseCheckpointPublicationCanBeRetried(
            profile: .highPrecisionCPUFloat64,
            testName: "CPUFloat64"
        )
    }

    func testFailedGPUFloat32PauseCheckpointPublicationPreservesLastDiskCheckpointAndCanBeRetried() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("A Metal device is required to exercise GPU checkpoint publication failure.")
        }
        try await assertFailedPauseCheckpointPublicationCanBeRetried(
            profile: .singlePrecisionGPUFloat32,
            testName: "GPUFloat32"
        )
    }

    func testHostResourcePauseAutomaticallyResumesWithTheSameTrainingProfile() async throws {
        try await assertHostResourcePauseAutomaticallyResumes(profile: .highPrecisionCPUFloat64)
    }

    func testHostResourcePauseAutomaticallyResumesGPUFloat32WithoutChangingPrecision() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("A Metal device is required to exercise GPU resource arbitration.")
        }
        try await assertHostResourcePauseAutomaticallyResumes(profile: .singlePrecisionGPUFloat32)
    }

    func testPlaneSamplingActivityWaitsForDurableGPUFloat32PauseAndThenAllowsIdleResume() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("A Metal device is required to exercise Plane admission during GPU training.")
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaneGPUAdmission-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = eMathica.DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        try await store.save(to: directory.appendingPathComponent("Training.emathica"), directoryURL: directory)
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 73
        )
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .singlePrecisionGPUFloat32,
            forDocumentSession: store.documentSessionID
        )

        let coordinator = AppComputeResourceCoordinator(
            dataStore: store, stableResourceInterval: .milliseconds(20)
        )
        let planeAdmissionSucceeded = await coordinator.enterPlaneWorkspace()
        XCTAssertTrue(planeAdmissionSucceeded)
        XCTAssertTrue(store.isGPUFloat32TrainingRunning,
                      "Plane visibility alone must not block background GPU training.")

        let activityHandler = coordinator.makePlaneActivityHandler()
        var planeModel: PlaneRealtimePlotModel? = try PlaneRealtimePlotModel(
            resourceActivityObserver: activityHandler
        )
        XCTAssertTrue(coordinator.statusMessage?.contains("前台交互正在进行") == true)
        for _ in 0 ..< 400 where store.isGPUFloat32TrainingRunning {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertFalse(store.isGPUFloat32TrainingRunning)
        XCTAssertFalse(store.isNeuralNetworkTrainingRunning)
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused,
                       store.neuralNetworkTrainingState.diagnostic ?? "没有暂停诊断")
        XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, .singlePrecisionGPUFloat32)
        XCTAssertTrue(store.canAutomaticallyResumeNeuralNetworkTraining,
                      "Plane admission must wait until the paused Float32 checkpoint is durable.")

        for _ in 0 ..< 400 where planeModel?.graphStatus == "sampling" {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertNotEqual(planeModel?.graphStatus, "sampling", "Plane should begin its realtime sampling request after GPU training yields.")
        activityHandler(.sampling(isActive: false))
        for _ in 0 ..< 5 {
            activityHandler(.viewportGesture(isActive: true))
            try await Task.sleep(for: .milliseconds(5))
            activityHandler(.viewportGesture(isActive: false))
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertFalse(store.isGPUFloat32TrainingRunning,
                       "Rapid interaction changes must not resume training before the quiet interval.")
        for _ in 0 ..< 400 where !store.isGPUFloat32TrainingRunning {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(store.isGPUFloat32TrainingRunning,
                      "A visible but idle Plane page must release the resource claim after its stability interval.")
        XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, .singlePrecisionGPUFloat32)

        planeModel = nil
        coordinator.leavePlaneWorkspace()
        _ = await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "测试结束")
    }

    func testDataForegroundInteractionYieldsGPUTrainingAndResumesAfterQuietWindow() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("A Metal device is required to exercise Data foreground interaction arbitration.")
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataGPUInteraction-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = eMathica.DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        try await store.save(to: directory.appendingPathComponent("Training.emathica"), directoryURL: directory)
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { label } else { nil }
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 101
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 101
        )
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .singlePrecisionGPUFloat32,
            forDocumentSession: store.documentSessionID
        )
        let coordinator = AppComputeResourceCoordinator(
            dataStore: store, stableResourceInterval: .milliseconds(150)
        )

        coordinator.setDataWorkspaceActive(true)
        coordinator.reportDataForegroundInteraction()
        try await Task.sleep(for: .milliseconds(40))
        coordinator.reportDataForegroundInteraction()
        for _ in 0 ..< 400 where store.isGPUFloat32TrainingRunning {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertFalse(store.isGPUFloat32TrainingRunning)
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
        XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, .singlePrecisionGPUFloat32)
        XCTAssertTrue(store.canAutomaticallyResumeNeuralNetworkTraining)

        try await Task.sleep(for: .milliseconds(75))
        XCTAssertFalse(store.isGPUFloat32TrainingRunning,
                       "Repeated Data input within the event throttle window must still extend the quiet window.")
        for _ in 0 ..< 400 where !store.isGPUFloat32TrainingRunning {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(store.isGPUFloat32TrainingRunning,
                      "Data foreground activity must release its resource claim after the quiet window.")
        XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, .singlePrecisionGPUFloat32)
        _ = await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "测试结束")
    }

    func testLeavingPlaneDuringGPUPauseWaitAllowsSafeResume() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("A Metal device is required to exercise Plane admission cancellation during GPU training.")
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaneGPUAdmissionCancellation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = eMathica.DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        try await store.save(to: directory.appendingPathComponent("Training.emathica"), directoryURL: directory)
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 89
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 89
        )
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .singlePrecisionGPUFloat32,
            forDocumentSession: store.documentSessionID
        )

        let coordinator = AppComputeResourceCoordinator(
            dataStore: store, stableResourceInterval: .milliseconds(20)
        )
        let planeAdmission = await coordinator.enterPlaneWorkspace()
        XCTAssertTrue(planeAdmission)
        let activityHandler = coordinator.makePlaneActivityHandler()
        activityHandler(.sampling(isActive: true))
        coordinator.leavePlaneWorkspace()
        for _ in 0 ..< 200 where !store.isGPUFloat32TrainingRunning {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(store.isGPUFloat32TrainingRunning,
                      "A resource yield that completes after Plane leaves must be eligible for safe resume.")
        XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, .singlePrecisionGPUFloat32)
        activityHandler(.sampling(isActive: false))
        _ = await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "测试结束")
    }

    func testPlaneAdmissionWaitsForFailedGPUCheckpointPublicationRetry() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("A Metal device is required to exercise Plane admission after GPU checkpoint failure.")
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaneGPUCheckpointRetry-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let documentURL = directory.appendingPathComponent("Training.emathica")

        let store = eMathica.DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        try await store.save(to: documentURL)
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 79
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 79
        )
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .singlePrecisionGPUFloat32,
            forDocumentSession: store.documentSessionID
        )

        let coordinator = AppComputeResourceCoordinator(
            dataStore: store, stableResourceInterval: .milliseconds(20)
        )
        let firstAdmission = await coordinator.enterPlaneWorkspace()
        XCTAssertTrue(firstAdmission, "Plane remains usable when the Data checkpoint cannot be published.")
        let activityHandler = coordinator.makePlaneActivityHandler()
        activityHandler(.sampling(isActive: true))
        for _ in 0 ..< 400 where store.neuralNetworkTrainingState.phase != .failed {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertFalse(store.isGPUFloat32TrainingRunning)
        XCTAssertFalse(store.canAutomaticallyResumeNeuralNetworkTraining)
        XCTAssertEqual(coordinator.statusMessage, "Data 训练无法继续，请在 Data 中查看具体诊断。")
        XCTAssertTrue(store.neuralNetworkTrainingState.canDiscardUnpublishedCheckpoint)

        try await store.save(to: documentURL, directoryURL: directory)
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
        XCTAssertTrue(store.canAutomaticallyResumeNeuralNetworkTraining,
                      "Explicitly saving the paused document should publish a resumable checkpoint.")

        activityHandler(.sampling(isActive: false))
        for _ in 0 ..< 200 where !store.isGPUFloat32TrainingRunning {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(store.isGPUFloat32TrainingRunning)
        XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, .singlePrecisionGPUFloat32)
        coordinator.leavePlaneWorkspace()
        for _ in 0 ..< 200 where !store.isGPUFloat32TrainingRunning {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(store.isGPUFloat32TrainingRunning)
        XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, .singlePrecisionGPUFloat32)
        _ = await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "测试结束")
    }

    func testPlaneAdmissionKeepsCPUFloat64TrainingAvailableAlongsideRealtimeSampling() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaneCPUFloat64-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = eMathica.DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        try await store.save(to: directory.appendingPathComponent("Training.emathica"), directoryURL: directory)
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 83
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 83
        )
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )
        for _ in 0 ..< 400 where (store.neuralNetworkTrainingState.progress?.completedEpochs ?? 0) == 0 {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(store.isNeuralNetworkTrainingRunning)
        XCTAssertGreaterThan(store.neuralNetworkTrainingState.progress?.completedEpochs ?? 0, 0)

        let coordinator = AppComputeResourceCoordinator(
            dataStore: store, stableResourceInterval: .milliseconds(20)
        )
        let planeAdmissionSucceeded = await coordinator.enterPlaneWorkspace()
        XCTAssertTrue(planeAdmissionSucceeded)
        XCTAssertTrue(store.isNeuralNetworkTrainingRunning,
                      "CPU Float64 should coexist at reduced priority unless an interaction impact is measured.")
        XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, .highPrecisionCPUFloat64)

        let activityHandler = coordinator.makePlaneActivityHandler()
        var planeModel: PlaneRealtimePlotModel? = try PlaneRealtimePlotModel(
            resourceActivityObserver: activityHandler
        )
        let plane = try XCTUnwrap(planeModel)
        let formulaFrame = plane.frame.formulaFrameIdentity
        XCTAssertTrue(plane.acceptFormulaRenderInput(formulaFrame))
        plane.markFormulaFrameTransactionCompleted(formulaFrame)
        for _ in 0 ..< 400 where plane.graphStatus != "current" {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(plane.graphStatus, "current",
                       "The Plane definition must produce a current graph while CPU Float64 training continues.")
        XCTAssertEqual(plane.frame.curve.status, .current)
        XCTAssertNotNil(plane.activeSamplingTicket,
                        "A settled current graph must be backed by an accepted Plane sampling ticket.")
        XCTAssertTrue(store.isNeuralNetworkTrainingRunning)
        planeModel = nil
        coordinator.leavePlaneWorkspace()
        _ = await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "测试结束")
        XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, .highPrecisionCPUFloat64)
    }

    func testAppCoordinatorPausesAndResumesForThermalMemoryPowerAndBackgroundSignals() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppResourceSignals-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = eMathica.DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        try await store.save(to: directory.appendingPathComponent("Training.emathica"), directoryURL: directory)
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 89
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 89
        )
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .highPrecisionCPUFloat64,
            forDocumentSession: store.documentSessionID
        )
        let coordinator = AppComputeResourceCoordinator(
            dataStore: store, stableResourceInterval: .milliseconds(20)
        )

        coordinator.handleThermalState(.critical)
        try await assertTrainingReaches(.paused, in: store)
        coordinator.handleThermalState(.nominal)
        try await assertTrainingReaches(.running, in: store)

        coordinator.handleLowPowerMode(true)
        try await assertTrainingReaches(.paused, in: store)
        coordinator.handleLowPowerMode(false)
        try await assertTrainingReaches(.running, in: store)

        coordinator.handleMemoryPressure(.critical)
        try await assertTrainingReaches(.paused, in: store)
        coordinator.handleMemoryPressure(.normal)
        try await assertTrainingReaches(.running, in: store)

        coordinator.applicationSceneChanged(.background)
        try await assertTrainingReaches(.paused, in: store)
        coordinator.applicationSceneChanged(.active)
        try await assertTrainingReaches(.running, in: store)
        XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, .highPrecisionCPUFloat64)
        _ = await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "测试结束")
    }

    private func assertTrainingReaches(
        _ phase: NeuralBinaryNetworkTrainingViewState.Phase,
        in store: eMathica.DataDocumentStore,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        for _ in 0 ..< 400 where store.neuralNetworkTrainingState.phase != phase {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, phase,
                       store.neuralNetworkTrainingState.diagnostic ?? "训练状态未达到预期阶段",
                       file: file, line: line)
        if phase == .running {
            for _ in 0 ..< 200 where !store.isNeuralNetworkTrainingRunning {
                try await Task.sleep(for: .milliseconds(5))
            }
            XCTAssertTrue(store.isNeuralNetworkTrainingRunning, file: file, line: line)
        } else if phase == .paused {
            XCTAssertTrue(store.canAutomaticallyResumeNeuralNetworkTraining,
                          "资源暂停必须留下兼容且持久化的检查点。", file: file, line: line)
        }
    }

    private func assertHostResourcePauseAutomaticallyResumes(
        profile: NeuralBinaryNetworkTrainingProfile
    ) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataResourceResume-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Training.emathica")
        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        try await store.save(to: url, directoryURL: directory)
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 73
        )

        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: profile,
            forDocumentSession: store.documentSessionID
        )
        let pauseCompleted = await store.pauseNeuralNetworkTrainingForResourceDemand(reason: "Plane 实时资源优先")
        XCTAssertTrue(pauseCompleted)
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
        XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, profile)
        XCTAssertTrue(store.canAutomaticallyResumeNeuralNetworkTraining)

        try await store.save(to: url, directoryURL: directory)
        let reopenedStore = DataDocumentStore()
        try reopenedStore.open(from: url, directoryURL: directory)
        XCTAssertEqual(reopenedStore.neuralNetworkTrainingState.phase, .paused)
        XCTAssertEqual(reopenedStore.neuralNetworkTrainingState.executionProfile, profile)
        XCTAssertTrue(reopenedStore.canAutomaticallyResumeNeuralNetworkTraining,
                      "Host-yield pause origin must survive a document reopen.")

        XCTAssertTrue(store.resumeNeuralNetworkTrainingForResourceAvailability())
        XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, profile)

        store.pauseNeuralNetworkTraining()
        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
        XCTAssertFalse(store.canAutomaticallyResumeNeuralNetworkTraining,
                       "An explicit user pause must not be undone by host auto-resume.")

        try await store.save(to: url, directoryURL: directory)
        let reopenedAfterUserPause = DataDocumentStore()
        try reopenedAfterUserPause.open(from: url, directoryURL: directory)
        XCTAssertEqual(reopenedAfterUserPause.neuralNetworkTrainingState.phase, .paused)
        XCTAssertEqual(reopenedAfterUserPause.neuralNetworkTrainingState.executionProfile, profile)
        XCTAssertFalse(reopenedAfterUserPause.canAutomaticallyResumeNeuralNetworkTraining,
                       "An explicit user pause must remain held after reopening its Data document.")
    }

    private func assertFailedPauseCheckpointPublicationCanBeRetried(
        profile: NeuralBinaryNetworkTrainingProfile,
        testName: String
    ) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FailedDataCheckpointPublication-\(testName)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            try? FileManager.default.removeItem(at: directory)
        }
        let url = directory.appendingPathComponent("Training.emathica")

        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        try await store.save(to: url, directoryURL: directory)
        let originalDiskArchive = try Data(contentsOf: url)
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 100_000, batchSize: 2, learningRate: 0.02,
            testFraction: 0.25, seed: 73
        )

        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: profile,
            forDocumentSession: store.documentSessionID
        )
        store.pauseNeuralNetworkTraining()
        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running {
            try await Task.sleep(for: .milliseconds(5))
        }

        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .failed,
                       "A pause whose new checkpoint publication failed must not be advertised as restorable.")
        XCTAssertNotNil(store.neuralNetworkTrainingCheckpoint)
        XCTAssertFalse(store.neuralNetworkTrainingState.canResume)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("检查点暂时只在内存中") == true)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("无法持久化训练检查点") == true)
        XCTAssertEqual(try Data(contentsOf: url), originalDiskArchive,
                       "A failed checkpoint publication must leave the last complete on-disk document intact.")

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try await store.save(to: url, directoryURL: directory)
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)
        XCTAssertTrue(store.neuralNetworkTrainingState.canResume)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("检查点已写入当前 Data 文档") == true)

        let reopened = DataDocumentStore()
        try reopened.open(from: url, directoryURL: directory)
        XCTAssertEqual(reopened.neuralNetworkTrainingCheckpoint, store.neuralNetworkTrainingCheckpoint)
        XCTAssertTrue(reopened.neuralNetworkTrainingState.canResume)
    }

    func testMismatchedDocumentDataRejectsResumeAndPreservesCheckpoint() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataCheckpointMismatch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Training.emathica")

        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        try await store.save(to: url, directoryURL: directory)
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 4, batchSize: 2, learningRate: 0.02, testFraction: 0.25, seed: 73
        )
        store.startNeuralNetworkTraining(split: split, configuration: configuration,
                                         forDocumentSession: store.documentSessionID)
        store.pauseNeuralNetworkTraining()
        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running { await Task.yield() }
        let savedCheckpoint = try XCTUnwrap(store.neuralNetworkTrainingCheckpoint)
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused)

        // Change a source value while keeping stable row/column IDs. The checkpoint partition
        // remains intact, but its bound source digest must prevent a resume.
        let originalArchive = try EmathicaDocumentArchive.decode(Data(contentsOf: url))
        var mixedPartitions = originalArchive.content
        let tableIndex = try XCTUnwrap(mixedPartitions.firstIndex(where: { $0.identifier == "data.table" }))
        let tablePartition = mixedPartitions[tableIndex]
        let table = try DataTableDocumentBinaryCodec.decode(tablePartition)
        let changedFeature = try XCTUnwrap(table.columns.first(where: { $0.kind == .number }))
        let changedTable = try table.replacingCell(at: table.rowIDs[0], columnID: changedFeature.id, with: .number(999))
        mixedPartitions[tableIndex] = PartitionPayload(
            identifier: tablePartition.identifier, contentType: tablePartition.contentType,
            version: tablePartition.version, bytes: try DataTableDocumentBinaryCodec.encode(changedTable)
        )
        let mixedArchive = DocumentSnapshot(
            documentID: originalArchive.documentID,
            revision: originalArchive.revision,
            content: mixedPartitions
        )
        try EmathicaDocumentArchive.encode(mixedArchive).write(to: url, options: .atomic)

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.neuralNetworkTrainingState.phase, .failed)
        XCTAssertTrue(reopened.neuralNetworkTrainingState.diagnostic?.contains("未清除检查点") == true)
        XCTAssertEqual(reopened.neuralNetworkTrainingCheckpoint?.configuration, savedCheckpoint.configuration)
        XCTAssertEqual(reopened.neuralNetworkTrainingCheckpoint?.completedEpochs, savedCheckpoint.completedEpochs)
        XCTAssertEqual(reopened.neuralNetworkTrainingCheckpoint?.finalTrainingLoss, savedCheckpoint.finalTrainingLoss)
        XCTAssertFalse(reopened.neuralNetworkTrainingState.canResume)

        // Saving the edited table must retain the stale checkpoint binding rather than erase or
        // silently rebind it to the changed values.
        try await reopened.save(to: url, directoryURL: directory)
        let reopenedAgain = DataDocumentStore()
        try reopenedAgain.open(from: url, directoryURL: directory)
        XCTAssertEqual(reopenedAgain.neuralNetworkTrainingState.phase, .failed)
        XCTAssertFalse(reopenedAgain.neuralNetworkTrainingState.canResume)
        XCTAssertEqual(reopenedAgain.neuralNetworkTrainingCheckpoint?.configuration, savedCheckpoint.configuration)
    }

    func testGPUFloat32CheckpointRoundTripsAndResumesWithDataDocument() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("This persistence integration test requires a Metal device.")
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataGPUCheckpoint-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Training.emathica")

        let store = DataDocumentStore()
        XCTAssertNil(store.createClassificationPracticeTable())
        try await store.save(to: url, directoryURL: directory)
        let feature = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .number }))
        let target = try XCTUnwrap(store.table.columns.first(where: { $0.kind == .category }))
        let labels = Array(Set(target.cells.compactMap { cell -> String? in
            if case let .category(label) = cell { return label }
            return nil
        })).sorted()
        let split = try NeuralBinaryNetworkSplit.make(
            table: store.analysisTable, featureColumnIDs: [feature.id], targetColumnID: target.id,
            negativeLabel: labels[0], positiveLabel: labels[1], testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 4, epochCount: 4, batchSize: 2, learningRate: 0.02, testFraction: 0.25, seed: 73
        )

        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .singlePrecisionGPUFloat32,
            forDocumentSession: store.documentSessionID
        )
        let memory = try NeuralBinaryNetworkMemoryEstimate.estimate(
            featureCount: split.trainingData.featureNames.count,
            rowCount: split.trainingData.rowIDs.count,
            hiddenUnitCount: configuration.hiddenUnitCount,
            batchSize: configuration.batchSize
        )
        store.handleNeuralNetworkGPUResourceObservation(
            NeuralBinaryNetworkGPUResourceObservation(
                deviceIdentifier: String(try XCTUnwrap(MTLCreateSystemDefaultDevice()).registryID),
                currentAllocatedSize: 101, recommendedMaxWorkingSetSize: 100
            ),
            memory: memory, configuration: configuration, split: split
        )
        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .paused, store.neuralNetworkTrainingState.diagnostic ?? "")
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("GPU Metal 分配量") == true)
        guard case let .gpuFloat32(savedCheckpoint)? = store.neuralNetworkTrainingCheckpoint else {
            return XCTFail("The saved checkpoint must retain its explicit GPU Float32 identity.")
        }
        XCTAssertEqual(savedCheckpoint.execution.numericType, .float32)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("已写入当前 Data 文档") == true)

        let archive = try EmathicaDocumentArchive.decode(Data(contentsOf: url))
        var partitions = archive.content
        let checkpointIndex = try XCTUnwrap(partitions.firstIndex {
            $0.identifier == "data.neural-network-training-checkpoint"
        })
        let checkpointPartition = partitions[checkpointIndex]
        let sourceTablePartition = try XCTUnwrap(partitions.first { $0.identifier == "data.table" })
        let sourceTable = try DataTableDocumentBinaryCodec.decode(sourceTablePartition)
        let legacyJSONEncoder = JSONEncoder()
        legacyJSONEncoder.userInfo[NeuralBinaryNetworkData.archiveTableCodingUserInfoKey] = sourceTable
        let legacyCheckpointBytes = try legacyJSONEncoder.encode(try XCTUnwrap(store.neuralNetworkTrainingCheckpoint))
        var checkpointEnvelope = try XCTUnwrap(
            JSONSerialization.jsonObject(with: legacyCheckpointBytes) as? [String: Any]
        )
        var checkpointPayload = try XCTUnwrap(checkpointEnvelope["payload"] as? [String: Any])
        var execution = try XCTUnwrap(checkpointPayload["execution"] as? [String: Any])
        execution["deviceIdentifier"] = "unavailable-metal-device-for-test"
        checkpointPayload["execution"] = execution
        checkpointEnvelope["payload"] = checkpointPayload
        partitions[checkpointIndex] = PartitionPayload(
            identifier: checkpointPartition.identifier,
            contentType: "org.emathica.data.neural-network-training-checkpoint+json",
            version: 2,
            bytes: Array(try JSONSerialization.data(withJSONObject: checkpointEnvelope, options: [.sortedKeys]))
        )
        let incompatibleDeviceURL = directory.appendingPathComponent("IncompatibleDevice.emathica")
        let incompatibleDeviceArchive = DocumentSnapshot(
            documentID: archive.documentID,
            revision: archive.revision,
            content: partitions
        )
        try EmathicaDocumentArchive.encode(incompatibleDeviceArchive)
            .write(to: incompatibleDeviceURL, options: .atomic)

        let incompatibleDeviceStore = DataDocumentStore()
        try incompatibleDeviceStore.open(from: incompatibleDeviceURL)
        XCTAssertEqual(incompatibleDeviceStore.neuralNetworkTrainingState.phase, .failed)
        XCTAssertTrue(incompatibleDeviceStore.neuralNetworkTrainingState.diagnostic?.contains("GPU 当前不可用") == true)
        XCTAssertFalse(incompatibleDeviceStore.neuralNetworkTrainingState.canResume)
        guard case let .gpuFloat32(incompatibleCheckpoint)? = incompatibleDeviceStore.neuralNetworkTrainingCheckpoint else {
            return XCTFail("An incompatible-device checkpoint must remain available for diagnosis.")
        }
        XCTAssertEqual(incompatibleCheckpoint.execution.deviceIdentifier, "unavailable-metal-device-for-test")

        store.startNeuralNetworkTraining(split: split, configuration: configuration,
                                         profile: .highPrecisionCPUFloat64,
                                         forDocumentSession: store.documentSessionID)
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .failed)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("未自动转换或降级") == true)
        XCTAssertEqual(store.neuralNetworkTrainingCheckpoint, .gpuFloat32(savedCheckpoint))

        let incompatibleConfiguration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 5, epochCount: 4, batchSize: 2, learningRate: 0.02, testFraction: 0.25, seed: 73
        )
        store.startNeuralNetworkTraining(split: split, configuration: incompatibleConfiguration,
                                         forDocumentSession: store.documentSessionID)
        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .failed)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("未覆盖检查点") == true)
        XCTAssertEqual(store.neuralNetworkTrainingCheckpoint, .gpuFloat32(savedCheckpoint))

        let reopened = DataDocumentStore()
        try reopened.open(from: url)
        XCTAssertEqual(reopened.neuralNetworkTrainingCheckpoint, .gpuFloat32(savedCheckpoint))
        XCTAssertTrue(reopened.neuralNetworkTrainingState.canResume)
        reopened.startNeuralNetworkTraining(split: split, configuration: configuration,
                                           forDocumentSession: reopened.documentSessionID)
        for _ in 0 ..< 2_000 where reopened.neuralNetworkTrainingState.phase == .running {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(reopened.neuralNetworkTrainingState.phase, .completed,
                       reopened.neuralNetworkTrainingState.diagnostic ?? "")
        XCTAssertNotNil(reopened.neuralNetworkTrainingState.float32Result)
        XCTAssertEqual(reopened.neuralNetworkTrainingState.gpuResourceObservation?.deviceIdentifier,
                       String(try XCTUnwrap(MTLCreateSystemDefaultDevice()).registryID))
    }

    func testGPUFloat32UnrepresentableFeatureReportsChineseDiagnostic() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("This Store test requires a Metal device.")
        }
        let rows = (0 ..< 8).map { RowID(rawValue: "tiny-store-nn-\($0)") }
        let feature = ColumnID(rawValue: "tiny-store-nn-feature")
        let target = ColumnID(rawValue: "tiny-store-nn-class")
        let values: [Double] = [-4e-46, -3e-46, -2e-46, -1e-46, 1e-46, 2e-46, 3e-46, 4e-46]
        let labels = ["low", "low", "low", "low", "high", "high", "high", "high"]
        let table = try DataTable(rowIDs: rows, columns: [
            DataColumn(id: feature, name: "tiny_feature", kind: .number, cells: values.map(TableCell.number)),
            DataColumn(id: target, name: "class", kind: .category, cells: labels.map(TableCell.category)),
        ])
        let split = try NeuralBinaryNetworkSplit.make(
            table: table, featureColumnIDs: [feature], targetColumnID: target,
            negativeLabel: "low", positiveLabel: "high", testFraction: 0.25, seed: 73
        )
        let configuration = try NeuralBinaryNetworkConfiguration(
            hiddenUnitCount: 2, epochCount: 2, batchSize: 2, seed: 73
        )
        let store = DataDocumentStore()
        store.startNeuralNetworkTraining(
            split: split, configuration: configuration, profile: .singlePrecisionGPUFloat32,
            forDocumentSession: store.documentSessionID
        )
        for _ in 0 ..< 2_000 where store.neuralNetworkTrainingState.phase == .running {
            try await Task.sleep(for: .milliseconds(5))
        }

        XCTAssertEqual(store.neuralNetworkTrainingState.phase, .failed)
        XCTAssertEqual(store.neuralNetworkTrainingState.executionProfile, .singlePrecisionGPUFloat32)
        XCTAssertEqual(store.neuralNetworkTrainingState.resumeConfiguration, configuration)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("单精度 GPU（Float32）") == true)
        XCTAssertTrue(store.neuralNetworkTrainingState.diagnostic?.contains("tiny_feature") == true)
        XCTAssertNotNil(store.neuralNetworkTrainingState.diagnostic?.range(of: "已保存检查点均未改变"))
        XCTAssertNil(store.neuralNetworkTrainingCheckpoint)
        XCTAssertNil(store.activeComputeTaskDescription)
    }

}
