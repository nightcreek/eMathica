import XCTest
@testable import DataAnalysis

final class AttentionLessonEvaluationTests: XCTestCase {
    func testManualAndSelectedQueryRequestsMatchExistingAttentionAPI() throws {
        let keys = [[1.0, 0], [0, 1]]
        let values = [[2.0], [4]]
        let manual = try AttentionLessonEvaluator.evaluate(.singleQuery(
            query: [1, 0], keys: keys, values: values, tokenLabels: ["A", "B"]
        ))
        let direct = try ScaledDotProductAttention.evaluate(
            query: [1, 0], keys: keys, values: values, tokenLabels: ["A", "B"]
        )
        XCTAssertEqual(manual.attention, direct)

        let selected = try AttentionLessonEvaluator.evaluate(.selectedQuery(
            queries: [[0, 1], [1, 0]], selectedQueryRow: 1,
            keys: keys, values: values, tokenLabels: ["A", "B"]
        ))
        XCTAssertEqual(selected.attention, direct)
    }

    func testProjectedStudyRequestReturnsPositionEncodingProjectionAndAttention() throws {
        let study = try ProjectedAttentionStudy(
            tokenVectors: [[1.0, 0], [0, 1]],
            queryWeights: [[1.0, 0], [0, 1]],
            keyWeights: [[1.0, 0], [0, 1]],
            valueWeights: [[2.0], [3]],
            tokenLabels: ["词元 1", "词元 2"],
            selectedQueryRow: 1,
            usesSinusoidalPositionEncoding: true,
            usesCausalVisibility: true
        )

        let result = try AttentionLessonEvaluator.evaluate(.projectedStudy(study))
        let positionEncoding = try XCTUnwrap(result.positionEncoding)
        let projection = try XCTUnwrap(result.projection)
        let expected = try ScaledDotProductAttention.evaluate(
            query: projection.queries[1],
            keys: projection.keys,
            values: projection.values,
            tokenLabels: study.tokenLabels,
            visibleKeys: [true, true]
        )

        XCTAssertEqual(positionEncoding.positionedTokenVectors.count, 2)
        XCTAssertEqual(result.attention, expected)
        XCTAssertEqual(result.attention.visibleKeys, [true, true])
    }

    func testMultiHeadStudyRequestIncludesEncoderBlockResult() throws {
        let heads = [
            AttentionHeadWeights(query: [[1.0]], key: [[1.0]], value: [[1.0]]),
            AttentionHeadWeights(query: [[1.0]], key: [[-1.0]], value: [[2.0]])
        ]
        let study = try ProjectedAttentionStudy(
            tokenVectors: [[1.0], [2]],
            queryWeights: [[1.0]], keyWeights: [[1.0]], valueWeights: [[1.0]],
            tokenLabels: ["词元 1", "词元 2"], selectedQueryRow: 0,
            usesSinusoidalPositionEncoding: false, usesCausalVisibility: false,
            multiHeadConfiguration: MultiHeadAttentionConfiguration(
                heads: heads,
                outputWeights: [[1.0], [1]],
                selectedHeadIndex: 1
            ),
            encoderBlockConfiguration: try TransformerEncoderBlockConfiguration.identity(inputWidth: 1)
        )

        let result = try AttentionLessonEvaluator.evaluate(.multiHeadStudy(study))

        XCTAssertEqual(result.multiHead?.heads.count, 2)
        XCTAssertEqual(result.attention, result.multiHead?.heads[1].attention)
        XCTAssertNotNil(result.encoderBlock)
    }

    func testMultiHeadRequestRejectsStudyWithoutMultiHeadConfiguration() throws {
        let study = try ProjectedAttentionStudy(
            tokenVectors: [[1.0]], queryWeights: [[1.0]], keyWeights: [[1.0]], valueWeights: [[1.0]],
            tokenLabels: ["词元 1"], selectedQueryRow: 0,
            usesSinusoidalPositionEncoding: false, usesCausalVisibility: false
        )

        XCTAssertThrowsError(try AttentionLessonEvaluator.evaluate(.multiHeadStudy(study))) {
            XCTAssertEqual($0 as? AttentionLessonEvaluationError, .missingMultiHeadConfiguration)
        }
    }

    func testCancellationIsReportedByTheEvaluationBoundary() async throws {
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try AttentionLessonEvaluator.evaluate(.singleQuery(
                query: [1], keys: [[1]], values: [[1]], tokenLabels: ["词元 1"]
            ))
        }

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertEqual(error as? AttentionLessonEvaluationError, .cancelled)
        }
    }
}
