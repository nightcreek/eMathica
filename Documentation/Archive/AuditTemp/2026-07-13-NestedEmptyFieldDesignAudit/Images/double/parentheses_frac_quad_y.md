## parentheses_frac_quad_y
- latex: `\left(\frac{\quad}{y}\right)`
- parserSuccess: true
- parserError: nil
- mathListString: `\left( \frac{\quad }{y}\right) `
- expectedMarkers: MTFraction
- treeContainsExpected: true
- width: 54.00
- height: 60.00
- baseline: 35.52
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/double/parentheses_frac_quad_y.png`

### MathList Tree
```text
MTMathList
  MTInner(nucleus: ∅)
    boundaries: left=( right=)
    inner:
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
MTMathListDisplay(x: 0.00, y: -23.52, w: 53.24, h: 59.04)
  MTMathListDisplay(x: 0.00, y: -23.52, w: 53.24, h: 59.04)
    MTGlyphDisplay(x: 0.00, y: -23.52, w: 18.00, h: 59.04)
    MTMathListDisplay(x: 20.67, y: -21.19, w: 11.90, h: 35.11)
      MTFractionDisplay(x: 0.00, y: -21.19, w: 11.90, h: 35.11)
        numerator:
          MTMathListDisplay(x: 5.95, y: 13.92, w: 0.00, h: 0.00)
        denominator:
          MTMathListDisplay(x: 0.00, y: -21.19, w: 11.90, h: 14.95)
            MTCTLineDisplay(x: 0.00, y: -4.39, w: 11.90, h: 14.95)
    MTGlyphDisplay(x: 35.24, y: -23.52, w: 18.00, h: 59.04)
```
