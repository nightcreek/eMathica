## integral_nested_quad
- latex: `\int_{\quad}^{1} \frac{\quad}{x}\,dx`
- parserSuccess: true
- parserError: nil
- mathListString: `\int ^{1}_{\quad }\frac{\quad }{x}\, dx`
- expectedMarkers: MTFraction, superscript
- treeContainsExpected: true
- width: 81.00
- height: 76.00
- baseline: 38.65
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/largeop/integral_nested_quad.png`

### MathList Tree
```text
MTMathList
  MTLargeOperator(nucleus: ∫)
    superscript:
      MTMathList
        MTMathAtom(nucleus: 1)
    subscript:
      MTMathList
        MTMathSpace(nucleus: ∅)
  MTFraction(nucleus: ∅)
    numerator:
      MTMathList
        MTMathSpace(nucleus: ∅)
    denominator:
      MTMathList
        MTMathAtom(nucleus: x)
  MTMathSpace(nucleus: ∅)
  MTMathAtom(nucleus: d)
  MTMathAtom(nucleus: x)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -36.90, w: 80.39, h: 75.55)
  MTGlyphDisplay(x: 0.00, y: -36.90, w: 36.24, h: 60.77)
  MTMathListDisplay(x: 27.24, y: 26.48, w: 9.00, h: 12.17)
    MTCTLineDisplay(x: 0.00, y: 0.00, w: 9.00, h: 12.17)
  MTMathListDisplay(x: 14.04, y: -22.13, w: 0.00, h: 0.00)
    MTMathListDisplay(x: 0.00, y: 0.00, w: 0.00, h: 0.00)
  MTFractionDisplay(x: 37.22, y: -17.02, w: 13.20, h: 30.94)
    numerator:
      MTMathListDisplay(x: 43.82, y: 13.92, w: 0.00, h: 0.00)
    denominator:
      MTMathListDisplay(x: 37.22, y: -17.02, w: 13.20, h: 10.80)
        MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
  MTCTLineDisplay(x: 54.42, y: -0.29, w: 25.97, h: 16.32)
```
