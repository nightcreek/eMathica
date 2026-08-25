## frac_quad_over_y
- latex: `\frac{\quad}{y}`
- parserSuccess: true
- parserError: nil
- mathListString: `\frac{\quad }{y}`
- expectedMarkers: MTFraction
- treeContainsExpected: true
- width: 12.00
- height: 36.00
- baseline: 13.92
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/single/frac_quad_over_y.png`

### MathList Tree
```text
MTMathList
  MTFraction(nucleus: ∅)
    numerator:
      MTMathList
        MTMathSpace(nucleus: ∅)
    denominator:
      MTMathList
        MTMathAtom(nucleus: y)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -21.19, w: 11.90, h: 35.11)
  MTFractionDisplay(x: 0.00, y: -21.19, w: 11.90, h: 35.11)
    numerator:
      MTMathListDisplay(x: 5.95, y: 13.92, w: 0.00, h: 0.00)
    denominator:
      MTMathListDisplay(x: 0.00, y: -21.19, w: 11.90, h: 14.95)
        MTCTLineDisplay(x: 0.00, y: -4.39, w: 11.90, h: 14.95)
```
