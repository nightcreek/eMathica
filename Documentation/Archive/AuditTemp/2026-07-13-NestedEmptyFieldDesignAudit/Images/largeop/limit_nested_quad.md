## limit_nested_quad
- latex: `\lim_{x\to\quad}\frac{\sin x}{x}`
- parserSuccess: true
- parserError: nil
- mathListString: `\lim _{x\rightarrow \quad }\frac{\sin x}{x}`
- expectedMarkers: MTFraction, sin
- treeContainsExpected: true
- width: 75.00
- height: 48.00
- baseline: 30.31
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/largeop/limit_nested_quad.png`

### MathList Tree
```text
MTMathList
  MTLargeOperator(nucleus: lim)
    subscript:
      MTMathList
        MTMathAtom(nucleus: x)
        MTMathAtom(nucleus: →)
        MTMathSpace(nucleus: ∅)
  MTFraction(nucleus: ∅)
    numerator:
      MTMathList
        MTLargeOperator(nucleus: sin)
        MTMathAtom(nucleus: x)
    denominator:
      MTMathList
        MTMathAtom(nucleus: x)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -17.02, w: 74.21, h: 47.33)
  MTLargeOpLimitsDisplay(x: 0.00, y: -14.56, w: 32.02, h: 30.95)
    lower:
      MTMathListDisplay(x: 0.22, y: -14.56, w: 31.57, h: 8.23)
        MTCTLineDisplay(x: 0.00, y: -0.16, w: 9.90, h: 8.10)
        MTCTLineDisplay(x: 14.90, y: 0.00, w: 16.67, h: 8.06)
    nucleus:
      MTCTLineDisplay(x: 0.00, y: 0.00, w: 32.02, h: 16.39)
  MTFractionDisplay(x: 33.00, y: -17.02, w: 41.21, h: 47.33)
    numerator:
      MTMathListDisplay(x: 33.00, y: 13.68, w: 41.21, h: 16.63)
        MTCTLineDisplay(x: 0.00, y: -0.24, w: 28.01, h: 16.63)
        MTCTLineDisplay(x: 28.01, y: -0.22, w: 13.20, h: 10.80)
    denominator:
      MTMathListDisplay(x: 47.00, y: -17.02, w: 13.20, h: 10.80)
        MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
```
