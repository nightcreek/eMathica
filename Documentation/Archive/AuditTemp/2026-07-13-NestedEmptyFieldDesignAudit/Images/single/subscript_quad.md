## subscript_quad
- latex: `x_{\quad}`
- parserSuccess: true
- parserError: nil
- mathListString: `x_{\quad }`
- expectedMarkers: 
- treeContainsExpected: true
- width: 14.00
- height: 17.00
- baseline: 10.58
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/single/subscript_quad.png`

### MathList Tree
```text
MTMathList
  MTMathAtom(nucleus: x)
    subscript:
      MTMathList
        MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -6.00, w: 13.20, h: 16.58)
  MTCTLineDisplay(x: 0.00, y: -6.00, w: 13.20, h: 16.58)
  MTMathListDisplay(x: 13.20, y: -6.00, w: 0.00, h: 0.00)
    MTMathListDisplay(x: 0.00, y: 0.00, w: 0.00, h: 0.00)
```
