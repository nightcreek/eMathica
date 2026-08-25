## sqrt_frac_quad_y
- latex: `\sqrt{\frac{\quad}{y}}`
- parserSuccess: true
- parserError: nil
- mathListString: `\sqrt{\frac{\quad }{y}}`
- expectedMarkers: MTRadical, MTFraction
- treeContainsExpected: true
- width: 38.00
- height: 46.00
- baseline: 23.14
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/double/sqrt_frac_quad_y.png`

### MathList Tree
```text
MTMathList
  MTRadical(nucleus: ∅)
    radicand:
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
MTMathListDisplay(x: 0.00, y: -22.78, w: 37.27, h: 45.91)
  MTRadicalDisplay(x: 0.00, y: -22.78, w: 37.27, h: 45.91)
    radicand:
      MTMathListDisplay(x: 25.37, y: -21.19, w: 11.90, h: 35.11)
        MTFractionDisplay(x: 0.00, y: -21.19, w: 11.90, h: 35.11)
          numerator:
            MTMathListDisplay(x: 5.95, y: 13.92, w: 0.00, h: 0.00)
          denominator:
            MTMathListDisplay(x: 0.00, y: -21.19, w: 11.90, h: 14.95)
              MTCTLineDisplay(x: 0.00, y: -4.39, w: 11.90, h: 14.95)
```
