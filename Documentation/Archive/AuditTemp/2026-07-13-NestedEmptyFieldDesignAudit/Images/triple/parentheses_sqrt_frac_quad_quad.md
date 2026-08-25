## parentheses_sqrt_frac_quad_quad
- latex: `\left(\sqrt{\frac{\quad}{\quad}}\right)`
- parserSuccess: true
- parserError: nil
- mathListString: `\left( \sqrt{\frac{\quad }{\quad }}\right) `
- expectedMarkers: MTRadical, MTFraction
- treeContainsExpected: true
- width: 67.00
- height: 60.00
- baseline: 35.52
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/triple/parentheses_sqrt_frac_quad_quad.png`

### MathList Tree
```text
MTMathList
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
                    MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -23.52, w: 66.70, h: 59.04)
  MTMathListDisplay(x: 0.00, y: -23.52, w: 66.70, h: 59.04)
    MTGlyphDisplay(x: 0.00, y: -23.52, w: 18.00, h: 59.04)
    MTMathListDisplay(x: 20.67, y: -20.58, w: 25.37, h: 45.91)
      MTRadicalDisplay(x: 0.00, y: -20.58, w: 25.37, h: 45.91)
        radicand:
          MTMathListDisplay(x: 25.37, y: -16.80, w: 0.00, h: 30.72)
            MTFractionDisplay(x: 0.00, y: -16.80, w: 0.00, h: 30.72)
              numerator:
                MTMathListDisplay(x: 0.00, y: 13.92, w: 0.00, h: 0.00)
              denominator:
                MTMathListDisplay(x: 0.00, y: -16.80, w: 0.00, h: 0.00)
    MTGlyphDisplay(x: 48.70, y: -23.52, w: 18.00, h: 59.04)
```
