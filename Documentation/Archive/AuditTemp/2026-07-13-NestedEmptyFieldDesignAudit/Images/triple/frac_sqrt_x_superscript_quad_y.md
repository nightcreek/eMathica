## frac_sqrt_x_superscript_quad_y
- latex: `\frac{\sqrt{x^{\quad}}}{y}`
- parserSuccess: true
- parserError: nil
- mathListString: `\frac{\sqrt{x^{\quad }}}{y}`
- expectedMarkers: MTRadical, MTFraction, superscript
- treeContainsExpected: true
- width: 36.00
- height: 64.00
- baseline: 42.70
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/triple/frac_sqrt_x_superscript_quad_y.png`

### MathList Tree
```text
MTMathList
  MTFraction(nucleus: ∅)
    numerator:
      MTMathList
        MTRadical(nucleus: ∅)
          radicand:
            MTMathList
              MTMathAtom(nucleus: x)
                superscript:
                  MTMathList
                    MTMathSpace(nucleus: ∅)
    denominator:
      MTMathList
        MTMathAtom(nucleus: y)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -21.19, w: 35.47, h: 63.89)
  MTFractionDisplay(x: 0.00, y: -21.19, w: 35.47, h: 63.89)
    numerator:
      MTMathListDisplay(x: 0.00, y: 11.54, w: 35.47, h: 31.15)
        MTRadicalDisplay(x: 0.00, y: -6.58, w: 35.47, h: 31.15)
          radicand:
            MTMathListDisplay(x: 22.27, y: -0.22, w: 13.20, h: 10.80)
              MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
              MTMathListDisplay(x: 13.20, y: 9.60, w: 0.00, h: 0.00)
                MTMathListDisplay(x: 0.00, y: 0.00, w: 0.00, h: 0.00)
    denominator:
      MTMathListDisplay(x: 11.78, y: -21.19, w: 11.90, h: 14.95)
        MTCTLineDisplay(x: 0.00, y: -4.39, w: 11.90, h: 14.95)
```
