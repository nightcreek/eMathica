## superscript_sqrt_quad
- latex: `x^{\sqrt{\quad}}`
- parserSuccess: true
- parserError: nil
- mathListString: `x^{\sqrt{\quad }}`
- expectedMarkers: MTRadical, superscript
- treeContainsExpected: true
- width: 26.00
- height: 21.00
- baseline: 20.52
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/double/superscript_sqrt_quad.png`

### MathList Tree
```text
MTMathList
  MTMathAtom(nucleus: x)
    superscript:
      MTMathList
        MTRadical(nucleus: ∅)
          radicand:
            MTMathList
              MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -0.22, w: 25.73, h: 20.74)
  MTCTLineDisplay(x: 0.00, y: -0.22, w: 25.73, h: 20.74)
  MTMathListDisplay(x: 13.20, y: 3.00, w: 12.53, h: 17.52)
    MTRadicalDisplay(x: 0.00, y: -7.32, w: 12.53, h: 17.52)
      radicand:
        MTMathListDisplay(x: 12.53, y: 0.00, w: 0.00, h: 0.00)
```
