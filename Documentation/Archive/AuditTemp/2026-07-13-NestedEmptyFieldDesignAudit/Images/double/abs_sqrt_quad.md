## abs_sqrt_quad
- latex: `\left|\sqrt{\quad}\right|`
- parserSuccess: true
- parserError: nil
- mathListString: `\left| \sqrt{\quad }\right| `
- expectedMarkers: MTRadical
- treeContainsExpected: true
- width: 43.00
- height: 45.00
- baseline: 28.14
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/double/abs_sqrt_quad.png`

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
              MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -16.14, w: 42.97, h: 44.28)
  MTMathListDisplay(x: 0.00, y: -16.14, w: 42.97, h: 44.28)
    MTGlyphDisplay(x: 0.00, y: -16.14, w: 7.68, h: 44.28)
    MTMathListDisplay(x: 10.35, y: -11.76, w: 22.27, h: 31.15)
      MTRadicalDisplay(x: 0.00, y: -11.76, w: 22.27, h: 31.15)
        radicand:
          MTMathListDisplay(x: 22.27, y: 0.00, w: 0.00, h: 0.00)
    MTGlyphDisplay(x: 35.29, y: -16.14, w: 7.68, h: 44.28)
```
