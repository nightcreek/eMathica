import Foundation
@testable import DataAnalysis
import Testing

@Test func sinusoidalPositionEncodingMatchesReferencePositionsAndDimensions() throws {
    let result = try SinusoidalPositionEncoding.evaluate(
        tokenVectors: [[0, 0, 0, 0], [0, 0, 0, 0]]
    )

    #expect(result.encodings[0] == [0, 1, 0, 1])
    #expect(abs(result.encodings[1][0] - sin(1)) < 1e-12)
    #expect(abs(result.encodings[1][1] - cos(1)) < 1e-12)
    #expect(abs(result.encodings[1][2] - sin(0.01)) < 1e-12)
    #expect(abs(result.encodings[1][3] - cos(0.01)) < 1e-12)
    #expect(result.positionedTokenVectors == result.encodings)
}

@Test func sinusoidalPositionEncodingSupportsOddWidthAndAddsToInput() throws {
    let result = try SinusoidalPositionEncoding.evaluate(
        tokenVectors: [[1, 2, 3], [4, 5, 6]]
    )

    #expect(result.positionedTokenVectors[0] == [1, 3, 3])
    #expect(abs(result.encodings[1][2] - sin(Foundation.pow(10_000, -2.0 / 3.0))) < 1e-12)
    #expect(result.positionedTokenVectors[1][0] == 4 + sin(1))
}

@Test func sinusoidalPositionEncodingRejectsEmptyRaggedAndNonFiniteInputs() throws {
    #expect(throws: SinusoidalPositionEncodingError.emptyTokenSequence) {
        try SinusoidalPositionEncoding.evaluate(tokenVectors: [])
    }
    #expect(throws: SinusoidalPositionEncodingError.emptyTokenVector(row: 0)) {
        try SinusoidalPositionEncoding.evaluate(tokenVectors: [[]])
    }
    #expect(throws: SinusoidalPositionEncodingError.raggedTokenVectors(row: 1, expected: 2, actual: 1)) {
        try SinusoidalPositionEncoding.evaluate(tokenVectors: [[1, 2], [3]])
    }
    #expect(throws: SinusoidalPositionEncodingError.nonFiniteInput(row: 1, dimension: 0)) {
        try SinusoidalPositionEncoding.evaluate(tokenVectors: [[0], [.infinity]])
    }
}

@Test func sinusoidalPositionEncodingKeepsFiniteBoundaryInputFinite() throws {
    let result = try SinusoidalPositionEncoding.evaluate(
        tokenVectors: [[Double.greatestFiniteMagnitude], [Double.greatestFiniteMagnitude]]
    )

    #expect(result.positionedTokenVectors.allSatisfy { $0.allSatisfy(\.isFinite) })
}
