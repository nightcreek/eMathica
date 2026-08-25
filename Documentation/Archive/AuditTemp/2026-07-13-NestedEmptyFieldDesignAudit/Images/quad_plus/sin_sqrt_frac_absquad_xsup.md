## sin_sqrt_frac_absquad_xsup
- latex: `\sin\left(\sqrt{\frac{\left|\quad\right|}{x^{\quad}}}\right)`
- parserSuccess: true
- parserError: nil
- mathListString: `\sin \left( \sqrt{\frac{\left| \quad \right| }{x^{\quad }}}\right) `
- expectedMarkers: MTRadical, MTFraction, sin, superscript
- treeContainsExpected: true
- width: 120.00
- height: 74.00
- baseline: 42.90
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/quad_plus/sin_sqrt_frac_absquad_xsup.png`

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
                    MTInner(nucleus: ∅)
                      boundaries: left=| right=|
                      inner:
                        MTMathList
                          MTMathSpace(nucleus: ∅)
                denominator:
                  MTMathList
                    MTMathAtom(nucleus: x)
                      superscript:
                        MTMathList
                          MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -30.90, w: 119.79, h: 73.80)
  MTCTLineDisplay(x: 0.00, y: -0.24, w: 28.01, h: 16.63)
  MTMathListDisplay(x: 28.01, y: -30.90, w: 91.79, h: 73.80)
    MTGlyphDisplay(x: 0.00, y: -30.90, w: 19.39, h: 73.80)
    MTMathListDisplay(x: 22.06, y: -18.68, w: 47.67, h: 60.62)
      MTRadicalDisplay(x: 0.00, y: -18.68, w: 47.67, h: 60.62)
        radicand:
          MTMathListDisplay(x: 26.98, y: -17.02, w: 20.69, h: 49.66)
            MTFractionDisplay(x: 0.00, y: -17.02, w: 20.69, h: 49.66)
              numerator:
                MTMathListDisplay(x: 0.00, y: 11.54, w: 20.69, h: 21.10)
                  MTMathListDisplay(x: 0.00, y: -4.55, w: 20.69, h: 21.10)
                    MTGlyphDisplay(x: 0.00, y: -4.55, w: 7.68, h: 21.10)
                    MTMathListDisplay(x: 10.35, y: 0.00, w: 0.00, h: 0.00)
                    MTGlyphDisplay(x: 13.01, y: -4.55, w: 7.68, h: 21.10)
              denominator:
                MTMathListDisplay(x: 3.75, y: -17.02, w: 13.20, h: 10.80)
                  MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
                  MTMathListDisplay(x: 13.20, y: 9.60, w: 0.00, h: 0.00)
                    MTMathListDisplay(x: 0.00, y: 0.00, w: 0.00, h: 0.00)
    MTGlyphDisplay(x: 72.39, y: -30.90, w: 19.39, h: 73.80)
```
