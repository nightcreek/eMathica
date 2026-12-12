import XCTest
@testable import DataAnalysis

final class CrossAttentionTests: XCTestCase {
    func testTeachingExampleProjectsIndependentQueryAndContextSequences() throws {
        let study = try CrossAttentionStudy.makeTeachingExample()
        let result = try CrossAttention.evaluate(study)

        XCTAssertEqual(result.queryProjections, study.queryVectors)
        XCTAssertEqual(result.keyProjections, study.contextVectors)
        XCTAssertEqual(result.valueProjections, study.contextVectors)
        XCTAssertEqual(result.outputs.count, 2)
        XCTAssertEqual(result.selectedQueryRow, 0)
        XCTAssertEqual(result.selectedQueryTrace.weights.count, study.contextLabels.count)
        XCTAssertEqual(result.selectedQueryTrace.weights.reduce(0, +), 1, accuracy: 1e-12)
    }

    func testAllowsDifferentQueryContextAndValueWidths() throws {
        let study = try CrossAttentionStudy(
            queryVectors: [[2, 1, 0]], contextVectors: [[1, 2], [0, 1]],
            queryWeights: [[1, 0], [0, 1], [1, 1]],
            keyWeights: [[1, 0], [0, 1]], valueWeights: [[2], [3]],
            queryLabels: ["q"], contextLabels: ["c1", "c2"], selectedQueryRow: 0
        )
        let result = try CrossAttention.evaluate(study)
        XCTAssertEqual(result.queryProjections, [[2, 1]])
        XCTAssertEqual(result.keyProjections, [[1, 2], [0, 1]])
        XCTAssertEqual(result.valueProjections, [[8], [3]])
        XCTAssertEqual(result.outputs.count, 1)
        XCTAssertEqual(result.outputs[0].count, 1)
    }

    func testCodableRoundTripRevalidatesConfiguration() throws {
        let study = try CrossAttentionStudy.makeTeachingExample()
        let encoded = try JSONEncoder().encode(study)
        XCTAssertEqual(try JSONDecoder().decode(CrossAttentionStudy.self, from: encoded), study)
    }

    func testRejectsQueryKeyWidthMismatch() {
        XCTAssertThrowsError(try CrossAttentionStudy(
            queryVectors: [[1, 0]], contextVectors: [[1, 0]],
            queryWeights: [[1], [0]], keyWeights: [[1, 0], [0, 1]], valueWeights: [[1], [0]],
            queryLabels: ["q"], contextLabels: ["c"], selectedQueryRow: 0
        )) {
            XCTAssertEqual($0 as? CrossAttentionError, .queryKeyWidthMismatch(query: 1, key: 2))
        }
    }

    func testRejectsInvalidSelectedQueryRow() {
        XCTAssertThrowsError(try CrossAttentionStudy(
            queryVectors: [[1]], contextVectors: [[1]],
            queryWeights: [[1]], keyWeights: [[1]], valueWeights: [[1]],
            queryLabels: ["q"], contextLabels: ["c"], selectedQueryRow: 1
        )) {
            XCTAssertEqual($0 as? CrossAttentionError, .selectedQueryRowOutOfRange)
        }
    }
}
