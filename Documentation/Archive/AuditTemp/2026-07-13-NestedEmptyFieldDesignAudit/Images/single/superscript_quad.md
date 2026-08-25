## superscript_quad
- latex: `x^{\quad}`
- parserSuccess: true
- parserError: nil
- mathListString: `x^{\quad }`
- expectedMarkers: superscript
- treeContainsExpected: true
- width: 14.00
- height: 11.00
- baseline: 10.58
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/single/superscript_quad.png`

### MathList Tree
```text
MTMathList
  MTMathAtom(nucleus: x)
    superscript:
      MTMathList
        MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
  MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
  MTMathListDisplay(x: 13.20, y: 9.60, w: 0.00, h: 0.00)
    MTMathListDisplay(x: 0.00, y: 0.00, w: 0.00, h: 0.00)
```
