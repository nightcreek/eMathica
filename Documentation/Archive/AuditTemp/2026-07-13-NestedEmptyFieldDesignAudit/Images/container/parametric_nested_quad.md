## parametric_nested_quad
- latex: `\begin{cases}x=\sqrt{\quad}\\y=\frac{\quad}{t}\end{cases}`
- parserSuccess: true
- parserError: nil
- mathListString: `\left\{ \, \begin{cases}\textstyle x=\sqrt{\quad }\\ \textstyle y=\frac{\quad }{t}\end{cases}\right. `
- expectedMarkers: MTRadical, MTFraction, MTMathTable
- treeContainsExpected: true
- width: 94.00
- height: 61.00
- baseline: 36.16
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/container/parametric_nested_quad.png`

### MathList Tree
```text
MTMathList
  MTInner(nucleus: ∅)
    boundaries: left={ right=
    inner:
      MTMathList
        MTMathSpace(nucleus: ∅)
        MTMathTable(nucleus: ∅)
          environment: cases
          row[0]:
            cell[0,0]:
              MTMathList
                MTMathStyle(nucleus: ∅)
                MTMathAtom(nucleus: x)
                MTMathAtom(nucleus: =)
                MTRadical(nucleus: ∅)
                  radicand:
                    MTMathList
                      MTMathSpace(nucleus: ∅)
          row[1]:
            cell[1,0]:
              MTMathList
                MTMathStyle(nucleus: ∅)
                MTMathAtom(nucleus: y)
                MTMathAtom(nucleus: =)
                MTFraction(nucleus: ∅)
                  numerator:
                    MTMathList
                      MTMathSpace(nucleus: ∅)
                  denominator:
                    MTMathList
                      MTMathAtom(nucleus: t)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -24.16, w: 93.66, h: 60.31)
  MTMathListDisplay(x: 0.00, y: -24.16, w: 93.66, h: 60.31)
    MTGlyphDisplay(x: 0.00, y: -23.52, w: 21.74, h: 59.04)
    MTMathListDisplay(x: 24.41, y: -24.16, w: 69.25, h: 60.31)
      MTMathListDisplay(x: 4.00, y: -24.16, w: 65.25, h: 60.31)
        MTMathListDisplay(x: 0.00, y: 5.00, w: 65.25, h: 31.15)
          MTMathListDisplay(x: 0.00, y: -13.01, w: 65.25, h: 31.15)
            MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
            MTCTLineDisplay(x: 19.87, y: 0.00, w: 16.44, h: 9.26)
            MTRadicalDisplay(x: 42.97, y: -13.01, w: 22.27, h: 31.15)
              radicand:
                MTMathListDisplay(x: 65.25, y: 0.00, w: 0.00, h: 0.00)
        MTMathListDisplay(x: 0.00, y: -24.16, w: 49.19, h: 24.91)
          MTMathListDisplay(x: 0.00, y: -13.37, w: 49.19, h: 24.91)
            MTCTLineDisplay(x: 0.00, y: -4.39, w: 11.90, h: 14.95)
            MTCTLineDisplay(x: 18.57, y: 0.00, w: 16.44, h: 9.26)
            MTFractionDisplay(x: 41.68, y: -13.37, w: 7.51, h: 24.91)
              numerator:
                MTMathListDisplay(x: 45.43, y: 11.54, w: 0.00, h: 0.00)
              denominator:
                MTMathListDisplay(x: 41.68, y: -13.37, w: 7.51, h: 13.82)
                  MTCTLineDisplay(x: 0.00, y: -0.22, w: 7.51, h: 13.82)
```
