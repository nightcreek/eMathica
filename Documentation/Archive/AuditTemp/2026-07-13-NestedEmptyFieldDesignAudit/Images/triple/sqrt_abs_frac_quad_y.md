## sqrt_abs_frac_quad_y
- latex: `\sqrt{\left|\frac{\quad}{y}\right|}`
- parserSuccess: true
- parserError: nil
- mathListString: `\sqrt{\left| \frac{\quad }{y}\right| }`
- expectedMarkers: MTRadical, MTFraction
- treeContainsExpected: true
- width: 59.00
- height: 76.00
- baseline: 47.51
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/triple/sqrt_abs_frac_quad_y.png`

### MathList Tree
```text
MTMathList
  MTRadical(nucleus: ∅)
    radicand:
      MTMathList
        MTInner(nucleus: ∅)
          boundaries: left=| right=|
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
MTMathListDisplay(x: 0.00, y: -27.88, w: 58.42, h: 75.38)
  MTRadicalDisplay(x: 0.00, y: -27.88, w: 58.42, h: 75.38)
    radicand:
      MTMathListDisplay(x: 25.82, y: -23.52, w: 32.60, h: 59.04)
        MTMathListDisplay(x: 0.00, y: -23.52, w: 32.60, h: 59.04)
          MTGlyphDisplay(x: 0.00, y: -23.52, w: 7.68, h: 59.04)
          MTMathListDisplay(x: 10.35, y: -21.19, w: 11.90, h: 35.11)
            MTFractionDisplay(x: 0.00, y: -21.19, w: 11.90, h: 35.11)
              numerator:
                MTMathListDisplay(x: 5.95, y: 13.92, w: 0.00, h: 0.00)
              denominator:
                MTMathListDisplay(x: 0.00, y: -21.19, w: 11.90, h: 14.95)
                  MTCTLineDisplay(x: 0.00, y: -4.39, w: 11.90, h: 14.95)
          MTGlyphDisplay(x: 24.92, y: -23.52, w: 7.68, h: 59.04)
```
