## sqrt_x_superscript_quad
- latex: `\sqrt{x^{\quad}}`
- parserSuccess: true
- parserError: nil
- mathListString: `\sqrt{x^{\quad }}`
- expectedMarkers: MTRadical, superscript
- treeContainsExpected: true
- width: 36.00
- height: 32.00
- baseline: 24.58
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/double/sqrt_x_superscript_quad.png`

### MathList Tree
```text
MTMathList
  MTRadical(nucleus: ∅)
    radicand:
      MTMathList
        MTMathAtom(nucleus: x)
          superscript:
            MTMathList
              MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -6.58, w: 35.47, h: 31.15)
  MTRadicalDisplay(x: 0.00, y: -6.58, w: 35.47, h: 31.15)
    radicand:
      MTMathListDisplay(x: 22.27, y: -0.22, w: 13.20, h: 10.80)
        MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
        MTMathListDisplay(x: 13.20, y: 9.60, w: 0.00, h: 0.00)
          MTMathListDisplay(x: 0.00, y: 0.00, w: 0.00, h: 0.00)
```
