import XCTest
@testable import DataAnalysis

final class ScaledDotProductAttentionTests: XCTestCase {
    func testComputesScaledScoresSoftmaxAndWeightedValue() throws {
        let result = try ScaledDotProductAttention.evaluate(
            query: [1, 0], keys: [[1, 0], [0, 1]], values: [[2, 0], [0, 4]], tokenLabels: ["A", "B"]
        )
        let firstWeight = exp(1 / sqrt(2.0)) / (exp(1 / sqrt(2.0)) + 1)
        XCTAssertEqual(try XCTUnwrap(result.rawDotProducts), [1, 0])
        XCTAssertEqual(result.scoreDivisor ?? .nan, sqrt(2.0), accuracy: 1e-14)
        XCTAssertEqual(result.visibleKeys, [true, true])
        XCTAssertEqual(result.scores[0], 1 / sqrt(2.0), accuracy: 1e-14)
        XCTAssertEqual(result.scores[1], 0, accuracy: 1e-14)
        XCTAssertEqual(result.weights[0], firstWeight, accuracy: 1e-14)
        XCTAssertEqual(result.weights.reduce(0, +), 1, accuracy: 1e-14)
        XCTAssertEqual(result.output[0], 2 * firstWeight, accuracy: 1e-14)
        XCTAssertEqual(result.output[1], 4 * (1 - firstWeight), accuracy: 1e-14)
    }

    func testStableSoftmaxForLargeFiniteScores() throws {
        let result = try ScaledDotProductAttention.evaluate(
            query: [1], keys: [[1_000], [999]], values: [[1], [0]], tokenLabels: ["A", "B"]
        )
        XCTAssertTrue(result.weights.allSatisfy(\.isFinite))
        XCTAssertEqual(result.weights.reduce(0, +), 1, accuracy: 1e-14)
        XCTAssertEqual(result.weights[0], 1 / (1 + exp(-1)), accuracy: 1e-14)
    }

    func testRejectsShapeMismatchAndNonFiniteInput() {
        XCTAssertThrowsError(try ScaledDotProductAttention.evaluate(
            query: [1, 2], keys: [[1]], values: [[1]], tokenLabels: ["A"]
        )) { XCTAssertEqual($0 as? ScaledDotProductAttentionError, .keyDimensionMismatch(token: 0, expected: 2, actual: 1)) }
        XCTAssertThrowsError(try ScaledDotProductAttention.evaluate(
            query: [1], keys: [[1]], values: [[1], [2]], tokenLabels: ["A"]
        )) { XCTAssertEqual($0 as? ScaledDotProductAttentionError, .valueRowCountMismatch(expected: 1, actual: 2)) }
        XCTAssertThrowsError(try ScaledDotProductAttention.evaluate(
            query: [.infinity], keys: [[1]], values: [[1]], tokenLabels: ["A"]
        )) { XCTAssertEqual($0 as? ScaledDotProductAttentionError, .nonFiniteInput) }
    }

    func testRejectsDotProductOverflow() {
        XCTAssertThrowsError(try ScaledDotProductAttention.evaluate(
            query: [Double.greatestFiniteMagnitude],
            keys: [[Double.greatestFiniteMagnitude]], values: [[1]], tokenLabels: ["A"]
        )) { XCTAssertEqual($0 as? ScaledDotProductAttentionError, .nonFiniteScore) }
    }

    func testManuallyAssembledResultDoesNotInventCalculationTrace() {
        let result = ScaledDotProductAttentionResult(scores: [1], weights: [1], output: [2])
        XCTAssertNil(result.rawDotProducts)
        XCTAssertNil(result.scoreDivisor)
    }

    func testVisibleKeyMaskExcludesMaskedScoresFromSoftmaxAndOutput() throws {
        let result = try ScaledDotProductAttention.evaluate(
            query: [1],
            keys: [[1], [2], [1_000]],
            values: [[1], [2], [100]],
            tokenLabels: ["过去", "当前", "未来"],
            visibleKeys: [true, true, false]
        )

        XCTAssertEqual(result.scores, [1, 2, 1_000])
        XCTAssertEqual(result.weights[0], 1 / (1 + exp(1)), accuracy: 1e-14)
        XCTAssertEqual(result.weights[1], exp(1) / (1 + exp(1)), accuracy: 1e-14)
        XCTAssertEqual(result.weights[2], 0)
        XCTAssertEqual(result.output[0], result.weights[0] + 2 * result.weights[1], accuracy: 1e-14)
        XCTAssertEqual(result.visibleKeys, [true, true, false])
    }

    func testRejectsVisibleKeyMaskWithWrongCountOrNoVisibleKeys() {
        XCTAssertThrowsError(try ScaledDotProductAttention.evaluate(
            query: [1], keys: [[1], [2]], values: [[1], [2]], tokenLabels: ["A", "B"],
            visibleKeys: [true]
        )) {
            XCTAssertEqual($0 as? ScaledDotProductAttentionError, .visibleKeyCountMismatch(expected: 2, actual: 1))
        }
        XCTAssertThrowsError(try ScaledDotProductAttention.evaluate(
            query: [1], keys: [[1]], values: [[1]], tokenLabels: ["A"], visibleKeys: [false]
        )) {
            XCTAssertEqual($0 as? ScaledDotProductAttentionError, .noVisibleKeys)
        }
    }

    func testCancellationIsCheckedDuringAttentionScoreComputation() {
        var cancellationCheckCount = 0
        let rows = Array(repeating: [1.0], count: 3_000)

        XCTAssertThrowsError(try ScaledDotProductAttention.evaluateCore(
            query: [1],
            keys: rows,
            values: rows,
            expectedLabelCount: nil,
            visibleKeys: nil,
            cancellationCheck: {
                cancellationCheckCount += 1
                if cancellationCheckCount == 16 { throw CancellationError() }
            }
        )) {
            XCTAssertTrue($0 is CancellationError)
        }
        XCTAssertEqual(cancellationCheckCount, 16)
    }

    func testProjectedAttentionStudyRoundTripsAndRejectsInvalidShape() throws {
        let study = try ProjectedAttentionStudy(
            tokenVectors: [[1, 0], [0, 1]], queryWeights: [[1, 0], [0, 1]],
            keyWeights: [[1, 0], [0, 1]], valueWeights: [[2], [3]],
            tokenLabels: ["A", "B"], selectedQueryRow: 1,
            usesSinusoidalPositionEncoding: true, usesCausalVisibility: true,
            inputSource: ProjectedAttentionInputSource(
                rowIDs: [RowID(rawValue: "row-1"), RowID(rawValue: "row-2")],
                columnIDs: [ColumnID(rawValue: "x"), ColumnID(rawValue: "y")],
                columnNames: ["X", "Y"]
            )
        )
        let data = try JSONEncoder().encode(study)
        XCTAssertEqual(try JSONDecoder().decode(ProjectedAttentionStudy.self, from: data), study)
        XCTAssertThrowsError(try ProjectedAttentionStudy(
            tokenVectors: [[1, 0], [0, 1]], queryWeights: [[1], [1, 2]],
            keyWeights: [[1], [1]], valueWeights: [[1], [1]], tokenLabels: ["A", "B"],
            selectedQueryRow: 0, usesSinusoidalPositionEncoding: false, usesCausalVisibility: false
        )) { error in
            XCTAssertEqual(error as? ScaledDotProductAttentionError, .invalidStudyConfiguration)
        }
        XCTAssertThrowsError(try ProjectedAttentionStudy(
            tokenVectors: [[1, 0], [0, 1]], queryWeights: [[1, 0], [0, 1]],
            keyWeights: [[1, 0], [0, 1]], valueWeights: [[1, 0], [0, 1]], tokenLabels: ["A", "B"],
            selectedQueryRow: 0, usesSinusoidalPositionEncoding: false, usesCausalVisibility: false,
            inputSource: ProjectedAttentionInputSource(
                rowIDs: [RowID(rawValue: "row-1")], columnIDs: [ColumnID(rawValue: "x")], columnNames: ["X"]
            )
        )) { error in
            XCTAssertEqual(error as? ScaledDotProductAttentionError, .invalidStudyConfiguration)
        }
    }

    func testAnalysisSampleCaptureUsesSelectedColumnAndRowOrderWithStableIdentity() throws {
        let first = ColumnID(rawValue: "feature-b")
        let second = ColumnID(rawValue: "feature-a")
        let row1 = RowID(rawValue: "sample-1")
        let row2 = RowID(rawValue: "sample-2")
        let table = try DataTable(rowIDs: [row2, row1], columns: [
            DataColumn(id: first, name: "B", kind: .number, cells: [.number(20), .number(10)]),
            DataColumn(id: second, name: "A", kind: .number, cells: [.number(2), .number(1)])
        ])

        let snapshot = try ProjectedAttentionStudy.captureInput(from: table, columnIDs: [second, first])

        XCTAssertEqual(snapshot.tokenVectors, [[20, 2], [10, 1]])
        XCTAssertEqual(snapshot.source.rowIDs, [row2, row1])
        XCTAssertEqual(snapshot.source.columnIDs, [first, second])
        XCTAssertEqual(snapshot.source.columnNames, ["B", "A"])
    }

    func testAnalysisSampleInspectionReportsBoundedIssuesInRowAndColumnOrder() throws {
        let first = ColumnID(rawValue: "feature-a")
        let second = ColumnID(rawValue: "feature-b")
        let rows = (0..<8).map { RowID(rawValue: "sample-\($0)") }
        let table = try DataTable(rowIDs: rows, columns: [
            DataColumn(id: first, name: "A", kind: .number, cells: Array(repeating: .missing, count: rows.count)),
            DataColumn(id: second, name: "B", kind: .number, cells: rows.map { _ in
                .invalid(rawValue: "bad", issue: .notNumeric)
            })
        ])

        let report = ProjectedAttentionStudy.inspectInputCapture(from: table, columnIDs: [second, first])

        XCTAssertNil(report.snapshot)
        XCTAssertEqual(report.missingCellCount, 8)
        XCTAssertEqual(report.invalidCellCount, 8)
        XCTAssertEqual(report.totalCellIssueCount, 16)
        XCTAssertEqual(report.cellIssues.count, ProjectedAttentionInputCaptureReport.maximumReportedCellIssues)
        XCTAssertEqual(report.omittedCellIssueCount, 4)
        XCTAssertEqual(report.cellIssues.map { $0.rowID }, Array(rows.prefix(6)).flatMap { [$0, $0] })
        XCTAssertEqual(report.cellIssues.map { $0.columnID }, Array(repeating: [first, second], count: 6).flatMap { $0 })
        XCTAssertEqual(report.cellIssues[0].kind, .missing)
        XCTAssertEqual(report.cellIssues[1].kind, .invalid(.notNumeric))
        XCTAssertEqual(report.rejection, .missingValue(row: rows[0], column: first))

        XCTAssertThrowsError(try ProjectedAttentionStudy.captureInput(from: table, columnIDs: [second, first])) {
            XCTAssertEqual($0 as? ProjectedAttentionInputCaptureError, .missingValue(row: rows[0], column: first))
        }
    }

    func testAnalysisSampleInspectionReturnsSnapshotWithStableSourceIdentity() throws {
        let row = RowID(rawValue: "sample-1")
        let column = ColumnID(rawValue: "feature")
        let table = try DataTable(rowIDs: [row], columns: [
            DataColumn(id: column, name: "Feature", kind: .number, cells: [.number(2.5)])
        ])

        let report = ProjectedAttentionStudy.inspectInputCapture(from: table, columnIDs: [column])

        XCTAssertEqual(report.snapshot?.tokenVectors, [[2.5]])
        XCTAssertEqual(report.snapshot?.source.rowIDs, [row])
        XCTAssertEqual(report.snapshot?.source.columnIDs, [column])
        XCTAssertEqual(report.snapshot?.source.columnNames, ["Feature"])
        XCTAssertNil(report.rejection)
        XCTAssertEqual(report.totalCellIssueCount, 0)
    }

    func testAnalysisSampleCaptureRejectsMissingAndInvalidCellsWithIdentity() throws {
        let columnID = ColumnID(rawValue: "score")
        let missingRow = RowID(rawValue: "missing-row")
        let invalidRow = RowID(rawValue: "invalid-row")
        let table = try DataTable(rowIDs: [missingRow, invalidRow], columns: [
            DataColumn(id: columnID, name: "Score", kind: .number, cells: [
                .missing,
                .invalid(rawValue: "bad", issue: .notNumeric)
            ])
        ])

        XCTAssertThrowsError(try ProjectedAttentionStudy.captureInput(from: table, columnIDs: [columnID])) {
            XCTAssertEqual($0 as? ProjectedAttentionInputCaptureError, .missingValue(row: missingRow, column: columnID))
        }

        let invalidTable = try DataTable(rowIDs: [invalidRow], columns: [
            DataColumn(id: columnID, name: "Score", kind: .number, cells: [
                .invalid(rawValue: "bad", issue: .notNumeric)
            ])
        ])
        XCTAssertThrowsError(try ProjectedAttentionStudy.captureInput(from: invalidTable, columnIDs: [columnID])) {
            XCTAssertEqual($0 as? ProjectedAttentionInputCaptureError,
                           .invalidValue(row: invalidRow, column: columnID, issue: .notNumeric))
        }
    }

    func testProjectedAttentionStudyDecodesLegacyDocumentWithoutInputSource() throws {
        let study = try ProjectedAttentionStudy(
            tokenVectors: [[1]], queryWeights: [[1]], keyWeights: [[1]], valueWeights: [[1]],
            tokenLabels: ["样本 1"], selectedQueryRow: 0,
            usesSinusoidalPositionEncoding: false, usesCausalVisibility: false
        )
        let encoded = try JSONEncoder().encode(study)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacy.removeValue(forKey: "inputSource")
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)

        let decoded = try JSONDecoder().decode(ProjectedAttentionStudy.self, from: legacyData)
        XCTAssertNil(decoded.inputSource)
        XCTAssertEqual(decoded, study)
    }

    func testMultiHeadAttentionUsesIndependentHeadsAndOutputProjection() throws {
        let identity = [[1.0, 0.0], [0.0, 1.0]]
        let swap = [[0.0, 1.0], [1.0, 0.0]]
        let result = try MultiHeadAttention.evaluate(
            tokenVectors: [[1, 0], [0, 1]],
            heads: [
                AttentionHeadWeights(query: identity, key: identity, value: identity),
                AttentionHeadWeights(query: identity, key: swap, value: identity)
            ],
            outputWeights: [
                [0.5, 0], [0, 0.5],
                [0.5, 0], [0, 0.5]
            ],
            tokenLabels: ["A", "B"],
            selectedQueryRow: 0
        )

        let p = exp(1 / sqrt(2.0)) / (exp(1 / sqrt(2.0)) + 1)
        XCTAssertEqual(result.heads.count, 2)
        XCTAssertEqual(result.heads[0].attention.weights[0], p, accuracy: 1e-14)
        XCTAssertEqual(result.heads[0].attention.weights[1], 1 - p, accuracy: 1e-14)
        XCTAssertEqual(result.heads[1].attention.weights[0], 1 - p, accuracy: 1e-14)
        XCTAssertEqual(result.heads[1].attention.weights[1], p, accuracy: 1e-14)
        XCTAssertEqual(result.concatenatedOutput.count, 4)
        XCTAssertEqual(result.output[0], 0.5, accuracy: 1e-14)
        XCTAssertEqual(result.output[1], 0.5, accuracy: 1e-14)
    }

    func testMultiHeadAttentionAppliesSharedCausalVisibilityToEveryHead() throws {
        let identity = [[1.0]]
        let heads = [
            AttentionHeadWeights(query: identity, key: identity, value: identity),
            AttentionHeadWeights(query: identity, key: [[-1]], value: identity)
        ]
        let result = try MultiHeadAttention.evaluate(
            tokenVectors: [[1], [2], [100]],
            heads: heads,
            outputWeights: [[1, 0], [0, 1]],
            tokenLabels: ["过去", "当前", "未来"],
            selectedQueryRow: 1,
            visibleKeys: [true, true, false]
        )

        XCTAssertEqual(result.heads[0].attention.visibleKeys, [true, true, false])
        XCTAssertEqual(result.heads[1].attention.visibleKeys, [true, true, false])
        XCTAssertEqual(result.heads.map(\.attention.weights).map { $0[2] }, [0, 0])
    }

    func testMultiHeadAttentionRejectsInvalidHeadsAndOutputProjection() {
        let identity = [[1.0]]
        let head = AttentionHeadWeights(query: identity, key: identity, value: identity)
        XCTAssertThrowsError(try MultiHeadAttention.evaluate(
            tokenVectors: [[1]], heads: [head], outputWeights: [[1]],
            tokenLabels: ["A"], selectedQueryRow: 0
        )) { XCTAssertEqual($0 as? MultiHeadAttentionError, .tooFewHeads) }

        XCTAssertThrowsError(try MultiHeadAttention.evaluate(
            tokenVectors: [[1]], heads: [head, head], outputWeights: [[1]],
            tokenLabels: ["A"], selectedQueryRow: 0
        )) {
            XCTAssertEqual($0 as? MultiHeadAttentionError,
                           .outputProjectionRowCountMismatch(expected: 2, actual: 1))
        }

        let widerValue = AttentionHeadWeights(query: identity, key: identity, value: [[1, 2]])
        XCTAssertThrowsError(try MultiHeadAttention.evaluate(
            tokenVectors: [[1]], heads: [head, widerValue], outputWeights: [[1], [1], [1]],
            tokenLabels: ["A"], selectedQueryRow: 0
        )) {
            XCTAssertEqual($0 as? MultiHeadAttentionError,
                           .valueWidthMismatch(head: 1, expected: 1, actual: 2))
        }
    }

    func testMultiHeadAttentionRejectsNonFiniteOutputProjection() {
        let identity = [[1.0]]
        let head = AttentionHeadWeights(query: identity, key: identity, value: identity)
        XCTAssertThrowsError(try MultiHeadAttention.evaluate(
            tokenVectors: [[1]], heads: [head, head], outputWeights: [[1], [.infinity]],
            tokenLabels: ["A"], selectedQueryRow: 0
        )) { XCTAssertEqual($0 as? MultiHeadAttentionError, .invalidOutputProjection) }
    }

    func testMultiHeadAttentionDetectsOutputProjectionOverflow() {
        let identity = [[Double.greatestFiniteMagnitude]]
        let head = AttentionHeadWeights(query: [[0]], key: [[0]], value: identity)
        XCTAssertThrowsError(try MultiHeadAttention.evaluate(
            tokenVectors: [[1]], heads: [head, head],
            outputWeights: [[Double.greatestFiniteMagnitude], [Double.greatestFiniteMagnitude]],
            tokenLabels: ["A"], selectedQueryRow: 0
        )) {
            XCTAssertEqual($0 as? MultiHeadAttentionError, .outputProjectionOverflow(row: 0, column: 0))
        }
    }

    func testProjectedAttentionStudyRoundTripsMultiHeadConfigurationAndDecodesLegacyShape() throws {
        let identity = [[1.0, 0.0], [0.0, 1.0]]
        let configuration = MultiHeadAttentionConfiguration(
            heads: [
                AttentionHeadWeights(query: identity, key: identity, value: identity),
                AttentionHeadWeights(query: identity, key: [[0, 1], [1, 0]], value: identity)
            ],
            outputWeights: [
                [0.5, 0], [0, 0.5], [0.5, 0], [0, 0.5]
            ]
        )
        let block = try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)
        let stackConfiguration = [
            TransformerEncoderLayerConfiguration(
                heads: configuration.heads,
                attentionOutputWeights: configuration.outputWeights,
                block: block
            ),
            TransformerEncoderLayerConfiguration(
                heads: configuration.heads.map {
                    AttentionHeadWeights(query: $0.key, key: $0.query, value: $0.value)
                },
                attentionOutputWeights: configuration.outputWeights,
                block: block
            )
        ]
        let study = try ProjectedAttentionStudy(
            tokenVectors: [[1, 0], [0, 1]],
            queryWeights: identity, keyWeights: identity, valueWeights: identity,
            tokenLabels: ["A", "B"], selectedQueryRow: 0,
            usesSinusoidalPositionEncoding: false, usesCausalVisibility: false,
            multiHeadConfiguration: configuration,
            encoderBlockConfiguration: block,
            encoderStackConfiguration: stackConfiguration
        )
        let encoded = try JSONEncoder().encode(study)
        XCTAssertEqual(try JSONDecoder().decode(ProjectedAttentionStudy.self, from: encoded), study)

        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacy.removeValue(forKey: "multiHeadConfiguration")
        legacy.removeValue(forKey: "encoderBlockConfiguration")
        legacy.removeValue(forKey: "encoderStackConfiguration")
        legacy.removeValue(forKey: "inputSource")
        let decoded = try JSONDecoder().decode(
            ProjectedAttentionStudy.self,
            from: JSONSerialization.data(withJSONObject: legacy)
        )
        XCTAssertNil(decoded.multiHeadConfiguration)
        XCTAssertNil(decoded.encoderBlockConfiguration)
        XCTAssertNil(decoded.encoderStackConfiguration)
        XCTAssertNil(decoded.inputSource)
    }

    func testProjectedAttentionStudyRejectsEmptyOrInvalidEncoderStack() throws {
        let identity = [[1.0, 0.0], [0.0, 1.0]]
        let block = try TransformerEncoderBlockConfiguration.identity(inputWidth: 2)
        let head = AttentionHeadWeights(query: identity, key: identity, value: identity)
        let validLayer = TransformerEncoderLayerConfiguration(
            heads: [head, head],
            attentionOutputWeights: [[1, 0], [0, 1], [1, 0], [0, 1]],
            block: block
        )
        let validArguments: (tokenVectors: [[Double]], queryWeights: [[Double]], keyWeights: [[Double]], valueWeights: [[Double]], tokenLabels: [String]) = (
            [[1, 0], [0, 1]], identity, identity, identity, ["A", "B"]
        )

        XCTAssertThrowsError(try ProjectedAttentionStudy(
            tokenVectors: validArguments.tokenVectors,
            queryWeights: validArguments.queryWeights,
            keyWeights: validArguments.keyWeights,
            valueWeights: validArguments.valueWeights,
            tokenLabels: validArguments.tokenLabels,
            selectedQueryRow: 0,
            usesSinusoidalPositionEncoding: false,
            usesCausalVisibility: false,
            encoderStackConfiguration: []
        )) { XCTAssertEqual($0 as? ScaledDotProductAttentionError, .invalidStudyConfiguration) }

        let invalidLayer = TransformerEncoderLayerConfiguration(
            heads: [head, head],
            attentionOutputWeights: [[1], [1], [1], [1]],
            block: block
        )
        XCTAssertThrowsError(try ProjectedAttentionStudy(
            tokenVectors: validArguments.tokenVectors,
            queryWeights: validArguments.queryWeights,
            keyWeights: validArguments.keyWeights,
            valueWeights: validArguments.valueWeights,
            tokenLabels: validArguments.tokenLabels,
            selectedQueryRow: 0,
            usesSinusoidalPositionEncoding: false,
            usesCausalVisibility: false,
            encoderStackConfiguration: [validLayer, invalidLayer]
        )) { XCTAssertEqual($0 as? ScaledDotProductAttentionError, .invalidStudyConfiguration) }
    }

    func testProjectedAttentionStudyRejectsMalformedMultiHeadConfiguration() {
        let identity = [[1.0]]
        let head = AttentionHeadWeights(query: identity, key: identity, value: identity)
        XCTAssertThrowsError(try ProjectedAttentionStudy(
            tokenVectors: [[1]], queryWeights: identity, keyWeights: identity, valueWeights: identity,
            tokenLabels: ["A"], selectedQueryRow: 0,
            usesSinusoidalPositionEncoding: false, usesCausalVisibility: false,
            multiHeadConfiguration: MultiHeadAttentionConfiguration(
                heads: [head, head], outputWeights: [[1]]
            )
        )) { XCTAssertEqual($0 as? ScaledDotProductAttentionError, .invalidStudyConfiguration) }
    }
}
