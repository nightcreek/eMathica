## cases_nested_quad
- latex: `\begin{cases}\sqrt{\quad}, & x\ge0\\\frac{\quad}{y}, & x<0\end{cases}`
- parserSuccess: true
- parserError: nil
- mathListString: `\left\{ \, \begin{cases}\textstyle \sqrt{\quad },&\textstyle x\geq 0\\ \textstyle \frac{\quad }{y},&\textstyle x<0\end{cases}\right. `
- expectedMarkers: MTRadical, MTFraction, MTMathTable
- treeContainsExpected: true
- width: 140.00
- height: 74.00
- baseline: 42.90
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/container/cases_nested_quad.png`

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
                MTRadical(nucleus: ∅)
                  radicand:
                    MTMathList
                      MTMathSpace(nucleus: ∅)
                MTMathAtom(nucleus: ,)
            cell[0,1]:
              MTMathList
                MTMathStyle(nucleus: ∅)
                MTMathAtom(nucleus: x)
                MTMathAtom(nucleus: ≥)
                MTMathAtom(nucleus: 0)
          row[1]:
            cell[1,0]:
              MTMathList
                MTMathStyle(nucleus: ∅)
                MTFraction(nucleus: ∅)
                  numerator:
                    MTMathList
                      MTMathSpace(nucleus: ∅)
                  denominator:
                    MTMathList
                      MTMathAtom(nucleus: y)
                MTMathAtom(nucleus: ,)
            cell[1,1]:
              MTMathList
                MTMathStyle(nucleus: ∅)
                MTMathAtom(nucleus: x)
                MTMathAtom(nucleus: <)
                MTMathAtom(nucleus: 0)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -30.90, w: 139.74, h: 73.80)
  MTMathListDisplay(x: 0.00, y: -30.90, w: 139.74, h: 73.80)
    MTGlyphDisplay(x: 0.00, y: -30.90, w: 25.82, h: 73.80)
    MTMathListDisplay(x: 28.49, y: -26.84, w: 111.25, h: 65.69)
      MTMathListDisplay(x: 4.00, y: -26.84, w: 107.25, h: 65.69)
        MTMathListDisplay(x: 0.00, y: 7.69, w: 107.25, h: 31.15)
          MTMathListDisplay(x: 0.00, y: -13.01, w: 28.27, h: 31.15)
            MTRadicalDisplay(x: 0.00, y: -13.01, w: 22.27, h: 31.15)
              radicand:
                MTMathListDisplay(x: 22.27, y: 0.00, w: 0.00, h: 0.00)
            MTCTLineDisplay(x: 22.27, y: -3.38, w: 6.00, h: 5.83)
          MTMathListDisplay(x: 52.27, y: -2.47, w: 54.97, h: 18.70)
            MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
            MTCTLineDisplay(x: 19.87, y: -2.47, w: 16.44, h: 17.09)
            MTCTLineDisplay(x: 42.97, y: -0.34, w: 12.00, h: 16.56)
        MTMathListDisplay(x: 0.00, y: -26.84, w: 107.25, h: 32.14)
          MTMathListDisplay(x: 0.00, y: -15.91, w: 17.90, h: 27.46)
            MTFractionDisplay(x: 0.00, y: -15.91, w: 11.90, h: 27.46)
              numerator:
                MTMathListDisplay(x: 5.95, y: 11.54, w: 0.00, h: 0.00)
              denominator:
                MTMathListDisplay(x: 0.00, y: -15.91, w: 11.90, h: 14.95)
                  MTCTLineDisplay(x: 0.00, y: -4.39, w: 11.90, h: 14.95)
            MTCTLineDisplay(x: 11.90, y: -3.38, w: 6.00, h: 5.83)
          MTMathListDisplay(x: 52.27, y: -0.58, w: 54.97, h: 16.80)
            MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
            MTCTLineDisplay(x: 19.87, y: -0.58, w: 16.44, h: 13.39)
            MTCTLineDisplay(x: 42.97, y: -0.34, w: 12.00, h: 16.56)
```
