## frac_sqrt_quad_y
- latex: `\frac{\sqrt{\quad}}{y}`
- parserSuccess: true
- parserError: nil
- mathListString: `\frac{\sqrt{\quad }}{y}`
- expectedMarkers: MTRadical, MTFraction
- treeContainsExpected: true
- width: 23.00
- height: 64.00
- baseline: 42.70
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/double/frac_sqrt_quad_y.png`

### MathList Tree
```text
MTMathList
  MTFraction(nucleus: ∅)
    numerator:
      MTMathList
        MTRadical(nucleus: ∅)
          radicand:
            MTMathList
              MTMathSpace(nucleus: ∅)
    denominator:
      MTMathList
        MTMathAtom(nucleus: y)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -21.19, w: 22.27, h: 63.89)
  MTFractionDisplay(x: 0.00, y: -21.19, w: 22.27, h: 63.89)
    numerator:
      MTMathListDisplay(x: 0.00, y: 11.54, w: 22.27, h: 31.15)
        MTRadicalDisplay(x: 0.00, y: -11.76, w: 22.27, h: 31.15)
          radicand:
            MTMathListDisplay(x: 22.27, y: 0.00, w: 0.00, h: 0.00)
    denominator:
      MTMathListDisplay(x: 5.18, y: -21.19, w: 11.90, h: 14.95)
        MTCTLineDisplay(x: 0.00, y: -4.39, w: 11.90, h: 14.95)
```
