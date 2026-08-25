## sum_nested_quad
- latex: `\sum_{i=1}^{\quad} \sqrt{\quad}`
- parserSuccess: true
- parserError: nil
- mathListString: `\sum ^{\quad }_{i=1}\sqrt{\quad }`
- expectedMarkers: MTRadical, superscript
- treeContainsExpected: true
- width: 61.00
- height: 60.00
- baseline: 31.19
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/largeop/sum_nested_quad.png`

### MathList Tree
```text
MTMathList
  MTLargeOperator(nucleus: ∑)
    superscript:
      MTMathList
        MTMathSpace(nucleus: ∅)
    subscript:
      MTMathList
        MTMathAtom(nucleus: i)
        MTMathAtom(nucleus: =)
        MTMathAtom(nucleus: 1)
  MTRadical(nucleus: ∅)
    radicand:
      MTMathList
        MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -27.95, w: 60.18, h: 59.14)
  MTLargeOpLimitsDisplay(x: 0.00, y: -27.95, w: 36.93, h: 59.14)
    upper:
      MTMathListDisplay(x: 18.46, y: 31.19, w: 0.00, h: 0.00)
    lower:
      MTMathListDisplay(x: 0.00, y: -27.95, w: 36.93, h: 12.37)
        MTCTLineDisplay(x: 0.00, y: -0.20, w: 5.60, h: 11.29)
        MTCTLineDisplay(x: 10.60, y: 0.00, w: 12.33, h: 6.95)
        MTCTLineDisplay(x: 27.93, y: 0.00, w: 9.00, h: 12.17)
    nucleus:
      MTGlyphDisplay(x: 2.96, y: -11.99, w: 31.01, h: 35.98)
  MTRadicalDisplay(x: 37.91, y: -11.76, w: 22.27, h: 31.15)
    radicand:
      MTMathListDisplay(x: 60.18, y: 0.00, w: 0.00, h: 0.00)
```
