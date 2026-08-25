## abs_sqrt_frac_xsup_absquad
- latex: `\left|\sqrt{\frac{x^{\quad}}{\left|\quad\right|}}\right|`
- parserSuccess: true
- parserError: nil
- mathListString: `\left| \sqrt{\frac{x^{\quad }}{\left| \quad \right| }}\right| `
- expectedMarkers: MTRadical, MTFraction, superscript
- treeContainsExpected: true
- width: 69.00
- height: 61.00
- baseline: 35.71
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/quad_plus/abs_sqrt_frac_xsup_absquad.png`

### MathList Tree
```text
MTMathList
  MTInner(nucleus: ∅)
    boundaries: left=| right=|
    inner:
      MTMathList
        MTRadical(nucleus: ∅)
          radicand:
            MTMathList
              MTFraction(nucleus: ∅)
                numerator:
                  MTMathList
                    MTMathAtom(nucleus: x)
                      superscript:
                        MTMathList
                          MTMathSpace(nucleus: ∅)
                denominator:
                  MTMathList
                    MTInner(nucleus: ∅)
                      boundaries: left=| right=|
                      inner:
                        MTMathList
                          MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -24.92, w: 68.36, h: 60.62)
  MTMathListDisplay(x: 0.00, y: -24.92, w: 68.36, h: 60.62)
    MTGlyphDisplay(x: 0.00, y: -23.52, w: 7.68, h: 59.04)
    MTMathListDisplay(x: 10.35, y: -24.92, w: 47.67, h: 60.62)
      MTRadicalDisplay(x: 0.00, y: -24.92, w: 47.67, h: 60.62)
        radicand:
          MTMathListDisplay(x: 26.98, y: -21.35, w: 20.69, h: 45.85)
            MTFractionDisplay(x: 0.00, y: -21.35, w: 20.69, h: 45.85)
              numerator:
                MTMathListDisplay(x: 3.75, y: 13.70, w: 13.20, h: 10.80)
                  MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
                  MTMathListDisplay(x: 13.20, y: 9.60, w: 0.00, h: 0.00)
                    MTMathListDisplay(x: 0.00, y: 0.00, w: 0.00, h: 0.00)
              denominator:
                MTMathListDisplay(x: 0.00, y: -21.35, w: 20.69, h: 21.10)
                  MTMathListDisplay(x: 0.00, y: -4.55, w: 20.69, h: 21.10)
                    MTGlyphDisplay(x: 0.00, y: -4.55, w: 7.68, h: 21.10)
                    MTMathListDisplay(x: 10.35, y: 0.00, w: 0.00, h: 0.00)
                    MTGlyphDisplay(x: 13.01, y: -4.55, w: 7.68, h: 21.10)
    MTGlyphDisplay(x: 60.68, y: -23.52, w: 7.68, h: 59.04)
```
