## sin_quad
- latex: `\sin(\quad)`
- parserSuccess: true
- parserError: nil
- mathListString: `\sin (\quad )`
- expectedMarkers: sin
- treeContainsExpected: true
- width: 48.00
- height: 21.00
- baseline: 16.39
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/single/sin_quad.png`

### MathList Tree
```text
MTMathList
  MTLargeOperator(nucleus: sin)
  MTMathAtom(nucleus: ()
  MTMathSpace(nucleus: ∅)
  MTMathAtom(nucleus: ))
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -4.25, w: 47.99, h: 20.64)
  MTCTLineDisplay(x: 0.00, y: -0.24, w: 28.01, h: 16.63)
  MTCTLineDisplay(x: 28.01, y: -4.25, w: 7.99, h: 20.47)
  MTCTLineDisplay(x: 40.00, y: -4.25, w: 7.99, h: 20.47)
```
