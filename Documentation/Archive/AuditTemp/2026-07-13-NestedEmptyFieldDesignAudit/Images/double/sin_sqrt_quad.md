## sin_sqrt_quad
- latex: `\sin(\sqrt{\quad})`
- parserSuccess: true
- parserError: nil
- mathListString: `\sin (\sqrt{\quad })`
- expectedMarkers: MTRadical, sin
- treeContainsExpected: true
- width: 67.00
- height: 32.00
- baseline: 19.39
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/double/sin_sqrt_quad.png`

### MathList Tree
```text
MTMathList
  MTLargeOperator(nucleus: sin)
  MTMathAtom(nucleus: ()
  MTRadical(nucleus: ∅)
    radicand:
      MTMathList
        MTMathSpace(nucleus: ∅)
  MTMathAtom(nucleus: ))
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -11.76, w: 66.26, h: 31.15)
  MTCTLineDisplay(x: 0.00, y: -0.24, w: 28.01, h: 16.63)
  MTCTLineDisplay(x: 28.01, y: -4.25, w: 7.99, h: 20.47)
  MTRadicalDisplay(x: 36.00, y: -11.76, w: 22.27, h: 31.15)
    radicand:
      MTMathListDisplay(x: 58.27, y: 0.00, w: 0.00, h: 0.00)
  MTCTLineDisplay(x: 58.27, y: -4.25, w: 7.99, h: 20.47)
```
