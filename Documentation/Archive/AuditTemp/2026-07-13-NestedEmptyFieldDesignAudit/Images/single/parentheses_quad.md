## parentheses_quad
- latex: `\left(\quad\right)`
- parserSuccess: true
- parserError: nil
- mathListString: `\left( \quad \right) `
- expectedMarkers: 
- treeContainsExpected: true
- width: 22.00
- height: 21.00
- baseline: 16.24
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/single/parentheses_quad.png`

### MathList Tree
```text
MTMathList
  MTInner(nucleus: ∅)
    boundaries: left=( right=)
    inner:
      MTMathList
        MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -4.24, w: 21.32, h: 20.47)
  MTMathListDisplay(x: 0.00, y: -4.24, w: 21.32, h: 20.47)
    MTGlyphDisplay(x: 0.00, y: -4.24, w: 7.99, h: 20.47)
    MTMathListDisplay(x: 10.66, y: 0.00, w: 0.00, h: 0.00)
    MTGlyphDisplay(x: 13.33, y: -4.24, w: 7.99, h: 20.47)
```
