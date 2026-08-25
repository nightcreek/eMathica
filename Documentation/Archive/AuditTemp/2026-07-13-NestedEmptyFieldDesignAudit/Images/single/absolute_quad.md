## absolute_quad
- latex: `\left|\quad\right|`
- parserSuccess: true
- parserError: nil
- mathListString: `\left| \quad \right| `
- expectedMarkers: 
- treeContainsExpected: true
- width: 21.00
- height: 22.00
- baseline: 16.55
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/single/absolute_quad.png`

### MathList Tree
```text
MTMathList
  MTInner(nucleus: ∅)
    boundaries: left=| right=|
    inner:
      MTMathList
        MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -4.55, w: 20.69, h: 21.10)
  MTMathListDisplay(x: 0.00, y: -4.55, w: 20.69, h: 21.10)
    MTGlyphDisplay(x: 0.00, y: -4.55, w: 7.68, h: 21.10)
    MTMathListDisplay(x: 10.35, y: 0.00, w: 0.00, h: 0.00)
    MTGlyphDisplay(x: 13.01, y: -4.55, w: 7.68, h: 21.10)
```
