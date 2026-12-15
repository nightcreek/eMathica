import Formula
import Testing

private func math(_ content: String) -> String {
    "<math xmlns=\"http://www.w3.org/1998/Math/MathML\">\(content)</math>"
}

@Test func presentationMathMLKeepsNestedEditableNotation() throws {
    let input = try Formula(presentationMathML: math("""
    <semantics><mstyle displaystyle="true"><mfrac>
      <msubsup><mi>x</mi><mi>i</mi><mn>2</mn></msubsup>
      <msqrt><mrow><mn>3</mn><mo>+</mo><mi>π</mi></mrow></msqrt>
    </mfrac></mstyle><annotation encoding="application/x-tex">not executed</annotation></semantics>
    """))
    #expect(input.content == [.fraction(
        numerator: [.scripts(base: [.symbol("x")], subscriptScript: [.symbol("i")], superscriptScript: [.number("2")])],
        denominator: [.squareRoot(radicand: [.number("3"), .typedOperation(.add), .pi])]
    )])
    #expect(try Formula(presentationMathML: input.toMathML()).content == input.content)
}

@Test func mathMLReadsPrefixedNamespacesAndExactComparisons() throws {
    let input = try Formula(presentationMathML: """
    <m:math xmlns:m="http://www.w3.org/1998/Math/MathML"><m:mi>α</m:mi><m:mo>&lt;</m:mo><m:mn>1.25</m:mn></m:math>
    """)
    #expect(input.content == [.symbol("α"), .typedOperation(.lessThan), .number("1.25")])
}

@Test func refusesUnknownOrUnsafeMathMLWithoutPartialResults() {
    for invalid in [
        "<!DOCTYPE math []>" + math("<mi>x</mi>"),
        "<math xmlns=\"urn:other\"><mi>x</mi></math>",
        math("<mi>x</mi><mfenced><mi>y</mi></mfenced>"),
        math("<mfrac><mi>x</mi></mfrac>"),
        math("<mfrac linethickness=\"0\"><mi>x</mi><mi>y</mi></mfrac>"),
        math("<mrow>literal<mi>x</mi></mrow>"),
        math("<mi href=\"https://example.invalid\">x</mi>"),
        math("<semantics><mi>x</mi><annotation><mi>y</mi></annotation></semantics>"),
        math("<?processing instruction?><mi>x</mi>"),
        math(String(repeating: "<mrow>", count: 26) + "<mi>x</mi>" + String(repeating: "</mrow>", count: 26))
    ] {
        #expect(throws: MathMLImportError.self) { _ = try Formula(presentationMathML: invalid) }
    }
}
