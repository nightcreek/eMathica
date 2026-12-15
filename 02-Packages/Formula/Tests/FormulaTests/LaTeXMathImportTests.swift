import Formula
import Testing

@Test func importsStaticLaTeXAsEditableNotation() throws {
    let input = try Formula(latexMath: #"\frac{x_i^2+\sqrt{2.5}}{\pi}"#)
    #expect(input.content == [
        .fraction(numerator: [
            .scripts(base: [.symbol("x")], subscriptScript: [.symbol("i")], superscriptScript: [.number("2")]),
            .typedOperation(.add), .squareRoot(radicand: [.number("2.5")]),
        ], denominator: [.pi])
    ])
    let markup = input.toMathML()
    #expect(markup.contains("<mfrac>"))
    #expect(markup.contains("<msubsup>"))
    #expect(markup.contains("<msqrt>"))
}

@Test func recognizesScriptAttachmentAndComparison() throws {
    let value = try Formula(latexMath: #"x^23\leq\alpha"#)
    #expect(value.content == [
        .scripts(base: [.symbol("x")], subscriptScript: nil, superscriptScript: [.number("2")]),
        .number("3"), .typedOperation(.lessThanOrEqual), .symbol("α")
    ])
}

@Test func rejectsUnsupportedLaTeXRatherThanSilentlyDroppingContent() throws {
    for text in [#"\input{secret}"#, #"\href{https://example.org}{x}"#, #"\frac{x}{}"#,
                 #"x^^2"#, #"(x+2"#, #"\sqrt[3]{8}"#, #"\newcommand{\x}{a}"#] {
        #expect(throws: LaTeXMathImportError.self) { _ = try Formula(latexMath: text) }
    }
    #expect(throws: LaTeXMathImportError.limitExceeded) {
        _ = try Formula(latexMath: String(repeating: "{", count: 64) + "x" + String(repeating: "}", count: 64))
    }
}
