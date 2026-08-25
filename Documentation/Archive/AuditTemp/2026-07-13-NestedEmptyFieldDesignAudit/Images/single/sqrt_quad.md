## sqrt_quad
- latex: `\sqrt{\quad}`
- parserSuccess: true
- parserError: nil
- mathListString: `\sqrt{\quad }`
- expectedMarkers: MTRadical
- treeContainsExpected: true
- width: 23.00
- height: 32.00
- baseline: 19.39
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/single/sqrt_quad.png`

### MathList Tree
```text
MTMathList
  MTRadical(nucleus: ∅)
    radicand:
      MTMathList
        MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -11.76, w: 22.27, h: 31.15)
  MTRadicalDisplay(x: 0.00, y: -11.76, w: 22.27, h: 31.15)
    radicand:
      MTMathListDisplay(x: 22.27, y: 0.00, w: 0.00, h: 0.00)
```
