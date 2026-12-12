@testable import DataFeature
import Testing

@Test func matrixParameterParserAcceptsCommaWhitespaceAndChineseCommaSeparators() {
    #expect(MatrixParameterTextParser.matrix("1, 2\n3 4") == [[1, 2], [3, 4]])
    #expect(MatrixParameterTextParser.vector("1， 2,3") == [1, 2, 3])
    #expect(MatrixParameterTextParser.scalar("  0.001  ") == 0.001)
}

@Test func matrixParameterParserRejectsEmptyCommaSegments() {
    for text in [",1", "1,", "1,,2", "1, ,2", " , "] {
        #expect(MatrixParameterTextParser.vector(text) == nil)
        #expect(MatrixParameterTextParser.matrix(text) == nil)
    }
}

@Test func matrixParameterParserRejectsMalformedNonFiniteAndEmptyRows() {
    for text in ["1 nope", "1 NaN", "1 inf", "1e309", "1\n\n2"] {
        #expect(MatrixParameterTextParser.matrix(text) == nil)
    }
}

@Test func matrixParameterParserPreservesRaggedRowsForBackendValidation() {
    #expect(MatrixParameterTextParser.matrix("1, 2\n3") == [[1, 2], [3]])
    #expect(MatrixParameterTextParser.vector("1\n2") == nil)
}
