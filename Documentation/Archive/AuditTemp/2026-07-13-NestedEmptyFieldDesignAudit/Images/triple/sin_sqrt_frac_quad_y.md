## sin_sqrt_frac_quad_y
- latex: `\sin\left(\sqrt{\frac{\quad}{y}}\right)`
- parserSuccess: true
- parserError: nil
- mathListString: `\sin \left( \sqrt{\frac{\quad }{y}}\right) `
- expectedMarkers: MTRadical, MTFraction, sin
- treeContainsExpected: true
- width: 107.00
- height: 60.00
- baseline: 35.52
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/triple/sin_sqrt_frac_quad_y.png`

### MathList Tree
```text
MTMathList
  MTLargeOperator(nucleus: sin)
  MTInner(nucleus: ∅)
    boundaries: left=( right=)
    inner:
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
MTMathListDisplay(x: 0.00, y: -23.52, w: 106.61, h: 59.04)
  MTCTLineDisplay(x: 0.00, y: -0.24, w: 28.01, h: 16.63)
  MTMathListDisplay(x: 28.01, y: -23.52, w: 78.61, h: 59.04)
    MTGlyphDisplay(x: 0.00, y: -23.52, w: 18.00, h: 59.04)
    MTMathListDisplay(x: 20.67, y: -22.78, w: 37.27, h: 45.91)
      MTRadicalDisplay(x: 0.00, y: -22.78, w: 37.27, h: 45.91)
        radicand:
          MTMathListDisplay(x: 25.37, y: -21.19, w: 11.90, h: 35.11)
            MTFractionDisplay(x: 0.00, y: -21.19, w: 11.90, h: 35.11)
              numerator:
                MTMathListDisplay(x: 5.95, y: 13.92, w: 0.00, h: 0.00)
              denominator:
                MTMathListDisplay(x: 0.00, y: -21.19, w: 11.90, h: 14.95)
                  MTCTLineDisplay(x: 0.00, y: -4.39, w: 11.90, h: 14.95)
    MTGlyphDisplay(x: 60.61, y: -23.52, w: 18.00, h: 59.04)
```
