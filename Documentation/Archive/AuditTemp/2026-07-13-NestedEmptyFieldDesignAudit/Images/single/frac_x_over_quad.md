## frac_x_over_quad
- latex: `\frac{x}{\quad}`
- parserSuccess: true
- parserError: nil
- mathListString: `\frac{x}{\quad }`
- expectedMarkers: MTFraction
- treeContainsExpected: true
- width: 14.00
- height: 42.00
- baseline: 24.50
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/single/frac_x_over_quad.png`

### MathList Tree
```text
MTMathList
  MTFraction(nucleus: ∅)
    numerator:
      MTMathList
        MTMathAtom(nucleus: x)
    denominator:
      MTMathList
        MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -16.80, w: 13.20, h: 41.30)
  MTFractionDisplay(x: 0.00, y: -16.80, w: 13.20, h: 41.30)
    numerator:
      MTMathListDisplay(x: 0.00, y: 13.70, w: 13.20, h: 10.80)
        MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
    denominator:
      MTMathListDisplay(x: 6.60, y: -16.80, w: 0.00, h: 0.00)
```
