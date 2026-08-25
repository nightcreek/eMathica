## matrix_nested_quad
- latex: `\begin{bmatrix}\sqrt{\quad} & \frac{\quad}{y}\\x^{\quad} & \left|\quad\right|\end{bmatrix}`
- parserSuccess: true
- parserError: nil
- mathListString: `\left[ \begin{matrix}\sqrt{\quad }&\frac{\quad }{y}\\ x^{\quad }&\left| \quad \right| \end{matrix}\right] `
- expectedMarkers: MTRadical, MTFraction, MTMathTable, superscript
- treeContainsExpected: true
- width: 97.00
- height: 60.00
- baseline: 35.52
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/container/matrix_nested_quad.png`

### MathList Tree
```text
MTMathList
  MTInner(nucleus: ∅)
    boundaries: left=[ right=]
    inner:
      MTMathList
        MTMathTable(nucleus: ∅)
          environment: matrix
          row[0]:
            cell[0,0]:
              MTMathList
                MTRadical(nucleus: ∅)
                  radicand:
                    MTMathList
                      MTMathSpace(nucleus: ∅)
            cell[0,1]:
              MTMathList
                MTFraction(nucleus: ∅)
                  numerator:
                    MTMathList
                      MTMathSpace(nucleus: ∅)
                  denominator:
                    MTMathList
                      MTMathAtom(nucleus: y)
          row[1]:
            cell[1,0]:
              MTMathList
                MTMathAtom(nucleus: x)
                  superscript:
                    MTMathList
                      MTMathSpace(nucleus: ∅)
            cell[1,1]:
              MTMathList
                MTInner(nucleus: ∅)
                  boundaries: left=| right=|
                  inner:
                    MTMathList
                      MTMathSpace(nucleus: ∅)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -30.90, w: 104.03, h: 73.80)
  MTMathListDisplay(x: 0.00, y: -30.90, w: 104.03, h: 73.80)
    MTGlyphDisplay(x: 0.00, y: -30.90, w: 15.86, h: 73.80)
    MTMathListDisplay(x: 18.53, y: -26.04, w: 66.97, h: 64.08)
      MTMathListDisplay(x: 0.00, y: -26.04, w: 66.97, h: 64.08)
        MTMathListDisplay(x: 0.00, y: -2.54, w: 62.57, h: 40.58)
          MTMathListDisplay(x: 0.00, y: -11.76, w: 22.27, h: 31.15)
            MTRadicalDisplay(x: 0.00, y: -11.76, w: 22.27, h: 31.15)
              radicand:
                MTMathListDisplay(x: 22.27, y: 0.00, w: 0.00, h: 0.00)
          MTMathListDisplay(x: 50.67, y: -21.19, w: 11.90, h: 35.11)
            MTFractionDisplay(x: 0.00, y: -21.19, w: 11.90, h: 35.11)
              numerator:
                MTMathListDisplay(x: 5.95, y: 13.92, w: 0.00, h: 0.00)
              denominator:
                MTMathListDisplay(x: 0.00, y: -21.19, w: 11.90, h: 14.95)
                  MTCTLineDisplay(x: 0.00, y: -4.39, w: 11.90, h: 14.95)
        MTMathListDisplay(x: 0.00, y: -26.04, w: 66.97, h: 21.10)
          MTMathListDisplay(x: 4.54, y: -0.22, w: 13.20, h: 10.80)
            MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
            MTMathListDisplay(x: 13.20, y: 9.60, w: 0.00, h: 0.00)
              MTMathListDisplay(x: 0.00, y: 0.00, w: 0.00, h: 0.00)
          MTMathListDisplay(x: 46.27, y: -4.55, w: 20.69, h: 21.10)
            MTMathListDisplay(x: 0.00, y: -4.55, w: 20.69, h: 21.10)
              MTGlyphDisplay(x: 0.00, y: -4.55, w: 7.68, h: 21.10)
              MTMathListDisplay(x: 10.35, y: 0.00, w: 0.00, h: 0.00)
              MTGlyphDisplay(x: 13.01, y: -4.55, w: 7.68, h: 21.10)
    MTGlyphDisplay(x: 88.16, y: -30.90, w: 15.86, h: 73.80)
```
