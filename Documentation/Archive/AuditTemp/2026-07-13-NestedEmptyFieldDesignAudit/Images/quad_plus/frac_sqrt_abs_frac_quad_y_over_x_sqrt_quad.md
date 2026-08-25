## frac_sqrt_abs_frac_quad_y_over_x_sqrt_quad
- latex: `\frac{\sqrt{\left|\frac{\quad}{y}\right|}}{x^{\sqrt{\quad}}}`
- parserSuccess: true
- parserError: nil
- mathListString: `\frac{\sqrt{\left| \frac{\quad }{y}\right| }}{x^{\sqrt{\quad }}}`
- expectedMarkers: MTRadical, MTFraction, superscript
- treeContainsExpected: true
- width: 59.00
- height: 108.00
- baseline: 86.93
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/quad_plus/frac_sqrt_abs_frac_quad_y_over_x_sqrt_quad.png`

### MathList Tree
```text
MTMathList
  MTFraction(nucleus: ∅)
    numerator:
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
    denominator:
      MTMathList
        MTMathAtom(nucleus: x)
          superscript:
            MTMathList
              MTRadical(nucleus: ∅)
                radicand:
                  MTMathList
                    MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -20.28, w: 58.42, h: 107.21)
  MTFractionDisplay(x: 0.00, y: -20.28, w: 58.42, h: 107.21)
    numerator:
      MTMathListDisplay(x: 0.00, y: 11.54, w: 58.42, h: 75.38)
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
    denominator:
      MTMathListDisplay(x: 16.35, y: -20.28, w: 25.73, h: 20.74)
        MTCTLineDisplay(x: 0.00, y: -0.22, w: 25.73, h: 20.74)
        MTMathListDisplay(x: 13.20, y: 3.00, w: 12.53, h: 17.52)
          MTRadicalDisplay(x: 0.00, y: -7.32, w: 12.53, h: 17.52)
            radicand:
              MTMathListDisplay(x: 12.53, y: 0.00, w: 0.00, h: 0.00)
```
