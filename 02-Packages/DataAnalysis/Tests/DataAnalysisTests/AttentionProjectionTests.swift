import XCTest
@testable import DataAnalysis

final class AttentionProjectionTests: XCTestCase {
    func testProjectsEachTokenWithRowVectorMatrixConvention() throws {
        let result = try AttentionProjection.evaluate(
            tokenVectors: [[1, 0], [0, 1], [1, 1]],
            queryWeights: [[1, 0], [0, 1]],
            keyWeights: [[1, 0.5], [0.5, 1]],
            valueWeights: [[2, 0], [0, 1]]
        )

        XCTAssertEqual(result.queries, [[1, 0], [0, 1], [1, 1]])
        XCTAssertEqual(result.keys, [[1, 0.5], [0.5, 1], [1.5, 1.5]])
        XCTAssertEqual(result.values, [[2, 0], [0, 1], [2, 1]])
    }

    func testAllowsValueWidthToDifferFromQueryAndKeyWidth() throws {
        let result = try AttentionProjection.evaluate(
            tokenVectors: [[1, 2]],
            queryWeights: [[1, 0], [0, 1]],
            keyWeights: [[1, 0], [0, 1]],
            valueWeights: [[1, 2, 3], [4, 5, 6]]
        )

        XCTAssertEqual(result.values, [[9, 12, 15]])
    }

    func testProjectedSelfAttentionMatchesReferenceForSelectedToken() throws {
        let projections = try AttentionProjection.evaluate(
            tokenVectors: [[1, 0], [0, 1], [1, 1]],
            queryWeights: [[1, 0], [0, 1]],
            keyWeights: [[1, 0.5], [0.5, 1]],
            valueWeights: [[2, 0], [0, 1]]
        )
        let result = try ScaledDotProductAttention.evaluate(
            query: projections.queries[0], keys: projections.keys, values: projections.values,
            tokenLabels: ["词元 1", "词元 2", "词元 3"]
        )

        XCTAssertEqual(maxAbsoluteDifference(try XCTUnwrap(result.rawDotProducts), [1, 0.5, 1.5]), 0, accuracy: 1e-9)
        XCTAssertEqual(result.scoreDivisor ?? .nan, sqrt(2.0), accuracy: 1e-14)
        XCTAssertEqual(maxAbsoluteDifference(result.scores, [0.7071067812, 0.3535533906, 1.0606601718]), 0, accuracy: 1e-9)
        XCTAssertEqual(maxAbsoluteDifference(result.weights, [0.3198661659, 0.2246063436, 0.4555274905]), 0, accuracy: 1e-9)
        XCTAssertEqual(result.weights.reduce(0, +), 1, accuracy: 1e-12)
        XCTAssertEqual(maxAbsoluteDifference(result.output, [1.5507873127, 0.6801338341]), 0, accuracy: 1e-9)
    }

    func testRejectsRaggedTokenVectors() {
        XCTAssertThrowsError(try AttentionProjection.evaluate(
            tokenVectors: [[1, 2], [3]],
            queryWeights: [[1], [1]], keyWeights: [[1], [1]], valueWeights: [[1], [1]]
        )) {
            XCTAssertEqual($0 as? AttentionProjectionError, .tokenDimensionMismatch(token: 1, expected: 2, actual: 1))
        }
    }

    func testRejectsRaggedProjectionMatrix() {
        XCTAssertThrowsError(try AttentionProjection.evaluate(
            tokenVectors: [[1, 2]],
            queryWeights: [[1, 0], [1]], keyWeights: [[1], [1]], valueWeights: [[1], [1]]
        )) {
            XCTAssertEqual($0 as? AttentionProjectionError, .raggedWeightMatrix(kind: .query, row: 1, expected: 2, actual: 1))
        }
    }

    func testRejectsWeightInputDimensionMismatch() {
        XCTAssertThrowsError(try AttentionProjection.evaluate(
            tokenVectors: [[1, 2]],
            queryWeights: [[1]], keyWeights: [[1], [1]], valueWeights: [[1], [1]]
        )) {
            XCTAssertEqual($0 as? AttentionProjectionError, .weightInputDimensionMismatch(kind: .query, expected: 2, actual: 1))
        }
    }

    func testRejectsUnequalQueryAndKeyWidths() {
        XCTAssertThrowsError(try AttentionProjection.evaluate(
            tokenVectors: [[1, 2]],
            queryWeights: [[1], [1]], keyWeights: [[1, 2], [1, 2]], valueWeights: [[1], [1]]
        )) {
            XCTAssertEqual($0 as? AttentionProjectionError, .queryKeyDimensionMismatch(query: 1, key: 2))
        }
    }

    func testRejectsNonFiniteInputAndWeights() {
        XCTAssertThrowsError(try AttentionProjection.evaluate(
            tokenVectors: [[.infinity]], queryWeights: [[1]], keyWeights: [[1]], valueWeights: [[1]]
        )) {
            XCTAssertEqual($0 as? AttentionProjectionError, .nonFiniteInput)
        }
        XCTAssertThrowsError(try AttentionProjection.evaluate(
            tokenVectors: [[1]], queryWeights: [[.nan]], keyWeights: [[1]], valueWeights: [[1]]
        )) {
            XCTAssertEqual($0 as? AttentionProjectionError, .nonFiniteWeight(kind: .query))
        }
    }

    func testRejectsProjectionOverflow() {
        XCTAssertThrowsError(try AttentionProjection.evaluate(
            tokenVectors: [[Double.greatestFiniteMagnitude]],
            queryWeights: [[2]], keyWeights: [[1]], valueWeights: [[1]]
        )) {
            XCTAssertEqual($0 as? AttentionProjectionError, .nonFiniteOutput(kind: .query, token: 0, dimension: 0))
        }
    }

    private func maxAbsoluteDifference(_ actual: [Double], _ expected: [Double]) -> Double {
        guard actual.count == expected.count else { return .infinity }
        return zip(actual, expected).map { abs($0 - $1) }.max() ?? 0
    }
}
