## piecewise_nested_quad
- latex: `f(x)=\begin{cases}\sqrt{\quad}, & x>0\\\left|\frac{\quad}{y}\right|, & x\le0\end{cases}`
- parserSuccess: true
- parserError: nil
- mathListString: `f(x)=\left\{ \, \begin{cases}\textstyle \sqrt{\quad },&\textstyle x>0\\ \textstyle \left| \frac{\quad }{y}\right| ,&\textstyle x\leq 0\end{cases}\right. `
- expectedMarkers: MTRadical, MTFraction, MTMathTable
- treeContainsExpected: true
- width: 223.00
- height: 78.00
- baseline: 44.92
- png: `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/container/piecewise_nested_quad.png`

### MathList Tree
```text
MTMathList
  MTMathAtom(nucleus: f)
  MTMathAtom(nucleus: ()
  MTMathAtom(nucleus: x)
  MTMathAtom(nucleus: ))
  MTMathAtom(nucleus: =)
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
                MTMathAtom(nucleus: >)
                MTMathAtom(nucleus: 0)
          row[1]:
            cell[1,0]:
              MTMathList
                MTMathStyle(nucleus: ∅)
                MTInner(nucleus: ∅)
                  boundaries: left=| right=|
                  inner:
                    MTMathList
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
                MTMathAtom(nucleus: ≤)
                MTMathAtom(nucleus: 0)
```

### Display Tree
```text
MTMathListDisplay(x: 0.00, y: -32.92, w: 222.34, h: 77.83)
  MTCTLineDisplay(x: 0.00, y: -4.49, w: 14.76, h: 20.52)
  MTCTLineDisplay(x: 13.32, y: -4.25, w: 7.99, h: 20.47)
  MTCTLineDisplay(x: 21.31, y: -0.22, w: 13.20, h: 10.80)
  MTCTLineDisplay(x: 34.51, y: -4.25, w: 7.99, h: 20.47)
  MTCTLineDisplay(x: 49.17, y: 0.00, w: 16.44, h: 9.26)
  MTMathListDisplay(x: 72.28, y: -32.92, w: 150.06, h: 77.83)
    MTGlyphDisplay(x: 0.00, y: -30.90, w: 25.82, h: 73.80)
    MTMathListDisplay(x: 28.49, y: -32.92, w: 121.57, h: 77.83)
      MTMathListDisplay(x: 4.00, y: -32.92, w: 117.57, h: 77.83)
        MTMathListDisplay(x: 0.00, y: 13.76, w: 117.57, h: 31.15)
          MTMathListDisplay(x: 0.00, y: -13.01, w: 28.27, h: 31.15)
            MTRadicalDisplay(x: 0.00, y: -13.01, w: 22.27, h: 31.15)
              radicand:
                MTMathListDisplay(x: 22.27, y: 0.00, w: 0.00, h: 0.00)
            MTCTLineDisplay(x: 22.27, y: -3.38, w: 6.00, h: 5.83)
          MTMathListDisplay(x: 62.60, y: -0.58, w: 54.97, h: 16.80)
            MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
            MTCTLineDisplay(x: 19.87, y: -0.58, w: 16.44, h: 13.39)
            MTCTLineDisplay(x: 42.97, y: -0.34, w: 12.00, h: 16.56)
        MTMathListDisplay(x: 0.00, y: -32.92, w: 117.57, h: 44.28)
          MTMathListDisplay(x: 0.00, y: -16.14, w: 38.60, h: 44.28)
            MTMathListDisplay(x: 0.00, y: -16.14, w: 32.60, h: 44.28)
              MTGlyphDisplay(x: 0.00, y: -16.14, w: 7.68, h: 44.28)
              MTMathListDisplay(x: 10.35, y: -15.91, w: 11.90, h: 27.46)
                MTFractionDisplay(x: 0.00, y: -15.91, w: 11.90, h: 27.46)
                  numerator:
                    MTMathListDisplay(x: 5.95, y: 11.54, w: 0.00, h: 0.00)
                  denominator:
                    MTMathListDisplay(x: 0.00, y: -15.91, w: 11.90, h: 14.95)
                      MTCTLineDisplay(x: 0.00, y: -4.39, w: 11.90, h: 14.95)
              MTGlyphDisplay(x: 24.92, y: -16.14, w: 7.68, h: 44.28)
            MTCTLineDisplay(x: 32.60, y: -3.38, w: 6.00, h: 5.83)
          MTMathListDisplay(x: 62.60, y: -2.47, w: 54.97, h: 18.70)
            MTCTLineDisplay(x: 0.00, y: -0.22, w: 13.20, h: 10.80)
            MTCTLineDisplay(x: 19.87, y: -2.47, w: 16.44, h: 17.09)
            MTCTLineDisplay(x: 42.97, y: -0.34, w: 12.00, h: 16.56)
```
